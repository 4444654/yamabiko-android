// Yamabiko Android client — application state.
//
// One ChangeNotifier the whole UI listens to. It owns the node list (persisted
// with shared_preferences), the connection lifecycle (start/stop the Go core
// through the yamabiko_core plugin), and a poller that reads the core's local
// metrics endpoint to drive the run page's loss / FEC / speed / latency figures.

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

class AppState extends ChangeNotifier {
  AppState._();
  static final AppState instance = AppState._();

  // ---- persisted user state ----
  List<NodeConfig> nodes = [];
  int activeIndex = 0;
  SplitMode split = SplitMode.rule;
  String themeMode = 'auto'; // auto | light | dark
  String palette = 'yamabiko';
  String chnrouteDate = '';
  int chnrouteCount = 0;
  bool vpnEnabled = false; // whether the VpnService should run while connected

  // ---- live connection state ----
  ConnState conn = ConnState.stopped;
  String lastError = '';
  String errorLogs = ''; // what the core logged while the last start failed
  String listening = '';
  String version = '';

  // ---- metrics ----
  StatsSnapshot? stats;
  double downKbps = 0;
  double upKbps = 0;
  final List<SpeedPoint> speedHistory = [];
  static const int _historyMax = 90; // ~3 minutes at a 2s poll

  Timer? _pollTimer;
  int _lastBytesUp = 0;
  int _lastBytesDown = 0;
  DateTime? _lastSample;
  bool _polling = false;
  int _misses = 0;

  NodeConfig? get activeNode => (activeIndex >= 0 && activeIndex < nodes.length)
      ? nodes[activeIndex]
      : null;

  bool get isConnected => conn == ConnState.connected;
  bool get isBusy => conn == ConnState.starting;

  // ---------------------------------------------------------------- lifecycle

  /// Load persisted state. A fresh install starts with no nodes; the user
  /// adds them (tsubasa:// link or the editor) on the 节点 page.
  Future<void> load() async {
    final sp = await SharedPreferences.getInstance();
    final raw = sp.getString('nodes');
    if (raw != null && raw.isNotEmpty) {
      try {
        final list = jsonDecode(raw) as List;
        nodes = list
            .map((e) => NodeConfig.fromJson(e as Map<String, dynamic>))
            .toList();
        // "udp" was the old default for every imported link. "auto" keeps
        // UDP first and falls back to TCP, so a network that drops UDP does
        // not end in a 20-second timeout.
        nodes = nodes
            .map(
              (n) => n.transport == 'udp' ? n.copyWith(transport: 'auto') : n,
            )
            .toList();
        // Links parsed before userInfo was decoded left the password
        // percent-encoded ("%E2%80%A6" instead of "…"): put it back.
        nodes = nodes.map((n) {
          if (!n.password.contains('%')) return n;
          try {
            final d = Uri.decodeComponent(n.password);
            return d.isEmpty ? n : n.copyWith(password: d);
          } catch (_) {
            return n;
          }
        }).toList();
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
    themeMode =
        sp.getString('theme') ??
        ((sp.getBool('dark') ?? false) ? 'dark' : 'auto');
    palette = sp.getString('palette') ?? 'yamabiko';
    vpnEnabled = sp.getBool('vpn') ?? true;
    await _loadRuleBook();
    _autoRefreshRuleBook();
    // Write the repairs above (auto transport, decoded passwords) back so the
    // next launch starts from a clean file.
    await _persist(sp);
    try {
      version = await YamabikoCore.version();
    } catch (_) {
      version = '';
    }
    notifyListeners();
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
    await sp.setBool('vpn', vpnEnabled);
  }

  // ---------------------------------------------------------------- connection

  Future<void> start() async {
    final node = activeNode;
    if (node == null) return;
    if (conn == ConnState.starting || conn == ConnState.connected) return;
    conn = ConnState.starting;
    lastError = '';
    errorLogs = '';
    notifyListeners();
    final toml = buildConfig(node, split: split);
    try {
      // A previous attempt may have left the system VPN up: the core's own
      // tunnel would then loop back into it. Take it down first.
      try {
        await YamabikoCore.stopVpn();
      } catch (_) {}
      // A failed VPN hand-off leaves the core alive holding its listen port;
      // end whatever is left so this start is a clean one.
      try {
        await YamabikoCore.stop();
      } catch (_) {}
      await YamabikoCore.start(toml);
      listening = await YamabikoCore.listening();
      conn = ConnState.connected;
      _resetMetrics();
      _startPolling();
      // Feed the proxy all of the phone's traffic when the VPN is on.
      if (vpnEnabled) {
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
          // No system VPN, no tunnel: end the core (it holds its port) so
          // 重新连接 starts from a clean state.
          try {
            await YamabikoCore.stop();
          } catch (_) {}
          conn = ConnState.error;
          lastError = '系统 VPN 未获授权 —— 再点「重新连接」并在弹窗里允许';
        }
      }
    } catch (e) {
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
    notifyListeners();
  }

  Future<void> stop() async {
    _stopPolling();
    try {
      await YamabikoCore.stopVpn();
    } catch (_) {}
    try {
      await YamabikoCore.stop();
    } catch (_) {}
    conn = ConnState.stopped;
    lastError = '';
    errorLogs = '';
    listening = '';
    stats = null;
    downKbps = 0;
    upKbps = 0;
    speedHistory.clear();
    notifyListeners();
  }

  /// Restart the core with a new node or a new split mode.
  Future<void> restart() async {
    if (conn == ConnState.connected || conn == ConnState.starting) {
      await stop();
      await start();
    }
  }

  void setActive(int index) {
    if (index < 0 || index >= nodes.length || index == activeIndex) return;
    activeIndex = index;
    _persist();
    notifyListeners();
    if (conn == ConnState.connected) restart();
  }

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

  void setVpn(bool v) {
    vpnEnabled = v;
    _persist();
    notifyListeners();
  }

  // ---------------------------------------------------------------- node edits

  Future<void> addNode(NodeConfig n) async {
    nodes.add(n);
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
    if (activeIndex >= nodes.length)
      activeIndex = nodes.isEmpty ? 0 : nodes.length - 1;
    await _persist();
    notifyListeners();
  }

  // ---------------------------------------------------------------- metrics

  void _resetMetrics() {
    _lastBytesUp = 0;
    _lastBytesDown = 0;
    _lastSample = null;
    _misses = 0;
    downKbps = 0;
    upKbps = 0;
    speedHistory.clear();
  }

  void _startPolling() {
    _stopPolling();
    _polling = true;
    _pollTimer = Timer.periodic(const Duration(seconds: 2), (_) => _poll());
    _poll(); // first sample immediately
  }

  void _stopPolling() {
    _pollTimer?.cancel();
    _pollTimer = null;
    _polling = false;
  }

  Future<void> _poll() async {
    if (!_polling) return;
    // Detect the core having ended on its own.
    try {
      final running = await YamabikoCore.running();
      if (!running) {
        final err = await YamabikoCore.lastError();
        _stopPolling();
        try {
          await YamabikoCore.stopVpn();
        } catch (_) {}
        conn = ConnState.error;
        lastError = err.isNotEmpty ? _cleanError(err) : '连接已断开';
        notifyListeners();
        return;
      }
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
      // The metrics endpoint may not be up for a moment after start; tolerate a
      // few misses before giving up on readings.
      _misses++;
      if (_misses > 6 && conn == ConnState.connected) {
        // stay connected, just no figures yet
      }
      notifyListeners();
      return;
    }
    _misses = 0;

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
    notifyListeners();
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
