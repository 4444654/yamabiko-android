// Yamabiko Android client — application state.
//
// One ChangeNotifier the whole UI listens to. It owns the node list (persisted
// with shared_preferences), the connection lifecycle (start/stop the Go core
// through the yamabiko_core plugin), the chnRoute rule book, and a poller that
// reads the core's local metrics endpoint to drive the run page's figures.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yamabiko_core/yamabiko_core.dart';

import 'config.dart';
import 'models.dart';

/// One sample of the throughput curve the run page draws.
class SpeedPoint {
  final double t; // seconds since epoch
  final double downKbps;
  final double upKbps;
  const SpeedPoint(this.t, this.downKbps, this.upKbps);
}

/// One sample of the anti-loss counters, kept for the 60-second window.
class LossSample {
  final DateTime at;
  final int recovered;
  final int delivered;
  const LossSample(this.at, this.recovered, this.delivered);
}

enum ConnState { stopped, starting, connected, error }

class AppState extends ChangeNotifier {
  AppState._();
  static final AppState instance = AppState._();

  // ---- persisted user state ----
  List<NodeConfig> nodes = [];
  int activeIndex = 0;
  SplitMode split = SplitMode.rule;
  String themeMode = 'auto'; // auto | light | dark
  String palette = 'yamabiko';

  // ---- rule book ----
  String chnrouteDate = '';
  int chnrouteCount = 0;

  // ---- live connection state ----
  ConnState conn = ConnState.stopped;
  String lastError = '';
  String errorLogs = ''; // what the core logged while the last start failed
  String listening = ''; // e.g. "127.0.0.1:31980"
  String version = '';
  String logBuf = ''; // 诊断日志 accumulated from the core's ring
  String switchingTo = ''; // node name while a 正在切换 banner is up
  DateTime? connectedAt;
  final List<LossSample> lossHistory = []; // last 60s of loss counters

  // ---- metrics ----
  StatsSnapshot? stats;
  List<PathStat> paths = const []; // multi-path session paths (control /status)
  double downKbps = 0;
  double upKbps = 0;
  final List<SpeedPoint> speedHistory = [];
  static const int _historyMax = 90; // ~3 minutes at a 2s poll

  Timer? _pollTimer;
  Timer? _hopTimer;
  List<String> _hopNames = const [];
  int _hopIndex = 0;
  bool _vpnExpected = false;
  int _lastBytesUp = 0;
  int _lastBytesDown = 0;
  DateTime? _lastSample;
  bool _polling = false;

  NodeConfig? get activeNode => (activeIndex >= 0 && activeIndex < nodes.length)
      ? nodes[activeIndex]
      : null;

  bool get isConnected => conn == ConnState.connected;
  bool get isBusy => conn == ConnState.starting;

  /// How long the current connection has been up.
  Duration get uptime => connectedAt == null
      ? Duration.zero
      : DateTime.now().difference(connectedAt!);

  // ---------------------------------------------------------------- lifecycle

  Future<void> load() async {
    final sp = await SharedPreferences.getInstance();
    final raw = sp.getString('nodes');
    if (raw != null && raw.isNotEmpty) {
      try {
        final list = jsonDecode(raw) as List;
        nodes = list
            .map((e) => NodeConfig.fromJson(e as Map<String, dynamic>))
            .toList();
      } catch (_) {
        nodes = <NodeConfig>[];
      }
    } else {
      nodes = <NodeConfig>[];
    }
    activeIndex = sp.getInt('active') ?? 0;
    if (activeIndex >= nodes.length) activeIndex = 0;
    split = (sp.getString('split') ?? 'rule') == 'global'
        ? SplitMode.global
        : SplitMode.rule;
    themeMode = sp.getString('theme') ?? 'auto';
    palette = sp.getString('palette') ?? 'yamabiko';
    await _loadRuleBook();
    _autoRefreshRuleBook();
    notifyListeners();
    try {
      version = await YamabikoCore.version();
    } catch (_) {
      version = '';
    }
  }

  Future<void> _persist([SharedPreferences? sp]) async {
    sp ??= await SharedPreferences.getInstance();
    await sp.setString(
      'nodes',
      jsonEncode(nodes.map((n) => n.toJson()).toList()),
    );
    await sp.setInt('active', activeIndex);
    await sp.setString('split', split == SplitMode.global ? 'global' : 'rule');
    await sp.setString('theme', themeMode);
    await sp.setString('palette', palette);
  }

  Future<void> start() async {
    final node = activeNode;
    if (node == null) return;
    if (conn == ConnState.starting || conn == ConnState.connected) return;
    conn = ConnState.starting;
    lastError = '';
    errorLogs = '';
    notifyListeners();
    // 端口跳跃: with a range the exit port is drawn at random from it, and a
    // timed-out attempt is tried once more with a fresh port — the path may
    // drop just the port that was tried.
    final tries = node.hopRange == null ? 1 : 2;
    try {
      for (var i = 0; i < tries; i++) {
        final toml = buildConfig(node, split: split);
        // A previous attempt may have left the system VPN up: the core's own
        // tunnel would then loop back into it. Take it down first.
        try {
          await YamabikoCore.stopVpn();
        } catch (_) {}
        // A failed VPN hand-off leaves the core alive holding its listen
        // port; end whatever is left so this start is a clean one.
        try {
          await YamabikoCore.stop();
        } catch (_) {}
        try {
          await YamabikoCore.start(toml);
          break;
        } catch (e) {
          final timedOut = e.toString().contains('did not come up');
          if (!timedOut || i == tries - 1) rethrow;
        }
      }
      listening = await YamabikoCore.listening();
      conn = ConnState.connected;
      connectedAt = DateTime.now();
      _resetMetrics();
      _startPolling();
      // Feed the proxy all of the phone's traffic through the system VPN.
      var up = false;
      try {
        up = await YamabikoCore.startVpn(
          CoreAddresses.socksListen,
          rule: split == SplitMode.rule,
        );
      } catch (_) {
        up = false;
      }
      if (!up) {
        _vpnExpected = false;
        // No system VPN, no tunnel: end the core (it holds its port) so a
        // retry starts from a clean state, and drop any VPN that still came up.
        try {
          await YamabikoCore.stopVpn();
        } catch (_) {}
        try {
          await YamabikoCore.stop();
        } catch (_) {}
        conn = ConnState.error;
        lastError = '系统 VPN 未获授权（或另一 VPN 正在运行）—— 再点「连接」并在弹窗里允许';
      }
      if (up) {
        _vpnExpected = true;
        _startHop(node);
      }
    } catch (e) {
      _vpnExpected = false;
      _stopHop();
      conn = ConnState.error;
      lastError = _cleanError(e.toString());
      // Keep what the core logged up to the failure (handshake retries and
      // the reason it gave up): the error box opens it for reading back.
      try {
        errorLogs = await YamabikoCore.logs();
      } catch (_) {
        errorLogs = '';
      }
      try {
        await YamabikoCore.stopVpn();
      } catch (_) {}
    }
    switchingTo = '';
    notifyListeners();
  }

  Future<void> stop() async {
    _stopPolling();
    _stopHop();
    _vpnExpected = false;
    try {
      await YamabikoCore.stopVpn();
    } catch (_) {}
    try {
      await YamabikoCore.stop();
    } catch (_) {}
    conn = ConnState.stopped;
    connectedAt = null;
    switchingTo = '';
    lastError = '';
    errorLogs = '';
    listening = '';
    stats = null;
    paths = const [];
    downKbps = 0;
    upKbps = 0;
    speedHistory.clear();
    notifyListeners();
  }

  Future<void> restart() async {
    if (conn == ConnState.connected || conn == ConnState.starting) {
      await stop();
      await start();
    }
  }

  // ---------------------------------------------------------------- node edits

  Future<void> addNode(NodeConfig n) async {
    nodes.add(n);
    if (nodes.length == 1) activeIndex = 0;
    await _persist();
    notifyListeners();
  }

  Future<void> updateNode(int index, NodeConfig n) async {
    if (index < 0 || index >= nodes.length) return;
    nodes[index] = n;
    await _persist();
    notifyListeners();
    if (index == activeIndex && conn == ConnState.connected) restart();
  }

  Future<void> removeNode(int index) async {
    if (index < 0 || index >= nodes.length) return;
    nodes.removeAt(index);
    if (activeIndex >= nodes.length) {
      activeIndex = nodes.isEmpty ? 0 : nodes.length - 1;
    }
    await _persist();
    notifyListeners();
  }

  void setActive(int index) {
    if (index < 0 || index >= nodes.length || index == activeIndex) return;
    activeIndex = index;
    _persist();
    if (conn == ConnState.connected) {
      switchingTo = nodes[index].name;
      restart();
    }
    notifyListeners();
  }

  // ------------------------------------------------------------- preferences

  void setSplit(SplitMode mode) {
    if (mode == split) return;
    split = mode;
    _persist();
    notifyListeners();
    if (conn == ConnState.connected) restart();
  }

  void setThemeMode(String v) {
    if (themeMode == v) return;
    themeMode = v;
    _persist();
    notifyListeners();
  }

  void setPalette(String v) {
    if (palette == v) return;
    palette = v;
    _persist();
    notifyListeners();
  }

  // --------------------------------------------------------------- rule book

  Future<void> _loadRuleBook() async {
    try {
      final info = await YamabikoCore.chnrouteInfo(); // "date|count"
      final p = info.split('|');
      chnrouteDate = p.isNotEmpty ? p[0] : '';
      chnrouteCount = p.length > 1 ? (int.tryParse(p[1]) ?? 0) : 0;
    } catch (_) {
      chnrouteDate = '';
      chnrouteCount = 0;
    }
  }

  /// Fetch a fresh China IPv4 list from Loyalsoldier/geoip's cn.txt (the
  /// iOS client's source). Returns "" on success, else the reason it failed.
  Future<String> refreshRuleBook() async {
    try {
      await YamabikoCore.updateChnroute();
    } catch (e) {
      return _cleanError(e.toString());
    }
    await _loadRuleBook();
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setInt('ruleCheckedAt', DateTime.now().millisecondsSinceEpoch);
    } catch (_) {}
    notifyListeners();
    return '';
  }

  /// The rule book refreshes itself every 7 days: when a launch finds the
  /// last successful fetch older than that, pull a new list quietly.
  Future<void> _autoRefreshRuleBook() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final last = sp.getInt('ruleCheckedAt') ?? 0;
      final now = DateTime.now().millisecondsSinceEpoch;
      if (last != 0 && now - last < const Duration(days: 7).inMilliseconds) {
        return;
      }
      // A failed refresh stays silent and is retried on the next launch.
      await refreshRuleBook();
    } catch (_) {}
  }

  // ---------------------------------------------------------------- 端口跳跃

  /// Arm the hop timer: every hopInterval seconds the core is switched to the
  /// next exit of the spread through the control plane (relay.Client's
  /// SwitchTo is make-before-break: the TUN and routes never drop).
  void _startHop(NodeConfig node) {
    _stopHop();
    _hopNames = hopExitNames(node);
    _hopIndex = 0;
    if (_hopNames.length < 2) return;
    final secs = node.hopInterval < 1 ? 1 : node.hopInterval;
    _hopTimer = Timer.periodic(Duration(seconds: secs), (_) => _hop());
  }

  void _stopHop() {
    _hopTimer?.cancel();
    _hopTimer = null;
    _hopNames = const [];
    _hopIndex = 0;
  }

  Future<void> _hop() async {
    if (_hopNames.length < 2) return;
    _hopIndex = (_hopIndex + 1) % _hopNames.length;
    final name = _hopNames[_hopIndex];
    try {
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 3);
      final req = await client.postUrl(
        Uri.parse(
          'http://${CoreAddresses.control}/switch'
          '?exit=${Uri.encodeQueryComponent(name)}',
        ),
      );
      final res = await req.close();
      await res.drain<void>();
      client.close(force: true);
    } catch (_) {}
  }

  // ---------------------------------------------------------------- log book

  /// Pulls what the core logged since the last call into [logBuf], the
  /// buffer the 诊断日志 page shows.
  Future<String> pullLogs() async {
    try {
      final fresh = await YamabikoCore.logs();
      if (fresh.trim().isNotEmpty) {
        final joined = logBuf.isEmpty ? fresh : '$logBuf\n$fresh';
        final lines = joined.split('\n');
        logBuf = lines.length <= 500
            ? joined
            : lines.sublist(lines.length - 500).join('\n');
      }
    } catch (_) {}
    notifyListeners();
    return logBuf;
  }

  // ------------------------------------------------------------------ metrics

  void _startPolling() {
    _stopPolling();
    _polling = true;
    _pollTimer = Timer.periodic(const Duration(seconds: 2), (_) => _poll());
    _poll(); // first sample immediately
  }

  void _stopPolling() {
    _polling = false;
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  Future<void> _poll() async {
    if (!_polling) return;
    // Detect the core having ended on its own.
    try {
      final running = await YamabikoCore.running();
      if (!running) {
        final err = await YamabikoCore.lastError();
        _stopPolling();
        _stopHop();
        _vpnExpected = false;
        try {
          await YamabikoCore.stopVpn();
        } catch (_) {}
        conn = ConnState.error;
        paths = const [];
        lastError = err.isNotEmpty ? _cleanError(err) : '连接已断开';
        notifyListeners();
        return;
      }
    } catch (_) {}

    // The system can take the VPN down under us (revoked, another VPN
    // raised): stop saying connected when the interface is gone.
    if (_vpnExpected) {
      try {
        final v = await YamabikoCore.vpnActive();
        if (!v) {
          _stopPolling();
          _stopHop();
          _vpnExpected = false;
          try {
            await YamabikoCore.stop();
          } catch (_) {}
          conn = ConnState.error;
          paths = const [];
          lastError = '系统 VPN 已断开 —— 再点「连接」重试';
          notifyListeners();
          return;
        }
      } catch (_) {}
    }

    // The per-path table (multi-path sessions only) lives in the control
    // plane's /status, not the metrics snapshot: fetch it alongside.
    try {
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 2);
      final req = await client.getUrl(
        Uri.parse('http://${CoreAddresses.control}/status'),
      );
      final res = await req.close();
      if (res.statusCode == 200) {
        final body = await res.transform(utf8.decoder).join();
        paths = PathStat.listFromStatus(body);
      }
      client.close(force: true);
    } catch (_) {}

    StatsSnapshot? s;
    try {
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 2);
      final req = await client.getUrl(
        Uri.parse('http://${CoreAddresses.metrics}/'),
      );
      final res = await req.close();
      if (res.statusCode == 200) {
        final body = await res.transform(utf8.decoder).join();
        s = StatsSnapshot.tryDecode(body);
      }
      client.close(force: true);
    } catch (_) {}

    if (s == null) {
      notifyListeners();
      return;
    }

    final now = DateTime.now();
    if (_lastSample != null && _lastBytesUp > 0 || _lastBytesDown > 0) {
      final dt = now.difference(_lastSample ?? now).inMilliseconds / 1000.0;
      if (dt > 0.2) {
        final dUp = (s.bytesUp - _lastBytesUp).clamp(0, 1 << 40);
        final dDown = (s.bytesDown - _lastBytesDown).clamp(0, 1 << 40);
        // smooth toward the new instant value rather than jumping
        final newUp = dUp * 8 / 1000 / dt;
        final newDown = dDown * 8 / 1000 / dt;
        upKbps = upKbps * 0.4 + newUp * 0.6;
        downKbps = downKbps * 0.4 + newDown * 0.6;
        speedHistory.add(
          SpeedPoint(now.millisecondsSinceEpoch / 1000, downKbps, upKbps),
        );
        if (speedHistory.length > _historyMax) {
          speedHistory.removeRange(0, speedHistory.length - _historyMax);
        }
      }
    }
    _lastBytesUp = s.bytesUp;
    _lastBytesDown = s.bytesDown;
    _lastSample = now;
    stats = s;
    lossHistory.add(LossSample(now, s.recovered, s.delivered));
    lossHistory.removeWhere(
      (e) => now.difference(e.at) > const Duration(seconds: 61),
    );
    notifyListeners();
  }

  void _resetMetrics() {
    lossHistory.clear();
    _lastBytesUp = 0;
    _lastBytesDown = 0;
    _lastSample = null;
    downKbps = 0;
    upKbps = 0;
    speedHistory.clear();
  }

  String _cleanError(String e) {
    e = e.replaceAll(RegExp(r'^PlatformException[^:]*:\s*'), '');
    e = e.replaceAll(RegExp(r'\[yamabiko_core\]\s*'), '');
    return e.trim();
  }

  void dispose() {
    _stopPolling();
    super.dispose();
  }
}
