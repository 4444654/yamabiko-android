// Yamabiko Android client — data models.
//
// NodeConfig is one tsubasa exit the user can connect to. StatsSnapshot is one
// reading from the core's local metrics endpoint (the JSON that tsubasa's
// metrics package serves). The two together drive the run page.

import 'dart:convert';

enum ConnState { stopped, starting, connected, error }

enum SplitMode { rule, global }

/// One server the app can tunnel to. Mirrors the fields a tsubasa share-link
/// carries, so a `tsubasa://` link can be pasted in and parsed.
class NodeConfig {
  final String name;
  final String server; // host:port
  final String password;
  final bool obfs;
  final String obfsPrefix; // "none" | "tls"
  final int paths; // multipath sockets (端口跳跃 / 多路并发)
  final String transport; // udp | tcp | auto
  final String hop; // e.g. "15000-15999", shown as 端口跳跃
  final bool fec;
  final String sni; // TLS SNI to present (tcp-sni), "" = none
  final String tunAddr; // inner address, e.g. "10.9.0.2/24", "" = default

  const NodeConfig({
    required this.name,
    required this.server,
    required this.password,
    this.obfs = true,
    this.obfsPrefix = 'none',
    this.paths = 4,
    this.transport = 'auto',
    this.hop = '',
    this.fec = true,
    this.sni = '',
    this.tunAddr = '',
  });

  /// The feature chips the run page shows for this node.
  List<String> get featureTags {
    final tags = <String>[];
    if (obfs) tags.add('QUIC 伪装');
    if (paths > 1) tags.add('$paths 路并发');
    if (hop.isNotEmpty) tags.add('端口跳跃');
    if (fec) tags.add('FEC');
    return tags;
  }

  static String _normTransport(String? v) {
    final s = (v ?? '').trim().toLowerCase();
    return (s == 'udp' || s == 'tcp' || s == 'auto') ? s : 'auto';
  }

  /// Parse a `tsubasa://password@host:port?obfs=..&transport=..&hop=..#name`
  /// link. Returns null when it is not one.
  static NodeConfig? fromLink(String link) {
    link = link.trim();
    if (!link.startsWith('tsubasa://')) return null;
    try {
      final u = Uri.parse(link);
      if (u.host.isEmpty) return null;
      // Uri.userInfo is percent-encoded (an "…" comes back as "%E2%80%A6"):
      // decode it, or the tunnel is tried with the wrong password, the exit
      // never answers, and Start ends in the 20-second timeout.
      var password = '';
      try {
        password = Uri.decodeComponent(u.userInfo);
      } catch (_) {
        password = u.userInfo;
      }
      final q = u.queryParameters;
      final obfsRaw = (q['obfs'] ?? '').toLowerCase();
      final obfs = obfsRaw.isNotEmpty && obfsRaw != 'none';
      final prefix = obfs ? (obfsRaw == 'tls' ? 'tls' : 'none') : 'none';
      var name = u.fragment;
      if (name.isEmpty) name = u.host;
      return NodeConfig(
        name: name,
        server: '${u.host}:${u.port}',
        password: password,
        obfs: obfs,
        obfsPrefix: prefix,
        paths: int.tryParse(q['paths'] ?? '') ?? 4,
        transport: _normTransport(q['transport']),
        hop: q['hop'] ?? '',
        fec: (q['fec'] ?? 'true').toLowerCase() != 'false',
        sni: q['sni'] ?? '',
      );
    } catch (_) {
      return null;
    }
  }

  /// The share-link form, password included.
  String toLink() {
    final q = <String, String>{'transport': transport};
    if (obfs) q['obfs'] = obfsPrefix == 'tls' ? 'tls' : 'quic';
    if (hop.isNotEmpty) q['hop'] = hop;
    if (paths > 1) q['paths'] = '$paths';
    if (sni.isNotEmpty) q['sni'] = sni;
    final colon = server.lastIndexOf(':');
    final host = colon > 0 ? server.substring(0, colon) : server;
    final port = colon > 0 ? int.tryParse(server.substring(colon + 1)) : null;
    return Uri(
      scheme: 'tsubasa',
      userInfo: password,
      host: host,
      port: port,
      queryParameters: q,
      fragment: name,
    ).toString();
  }

  Map<String, dynamic> toJson() => {
    'name': name,
    'server': server,
    'password': password,
    'obfs': obfs,
    'obfsPrefix': obfsPrefix,
    'paths': paths,
    'transport': transport,
    'hop': hop,
    'fec': fec,
    'sni': sni,
    'tunAddr': tunAddr,
  };

  factory NodeConfig.fromJson(Map<String, dynamic> j) => NodeConfig(
    name: j['name'] as String? ?? '',
    server: j['server'] as String? ?? '',
    password: j['password'] as String? ?? '',
    obfs: j['obfs'] as bool? ?? true,
    obfsPrefix: j['obfsPrefix'] as String? ?? 'none',
    paths: j['paths'] as int? ?? 4,
    transport: _normTransport(j['transport'] as String?),
    hop: j['hop'] as String? ?? '',
    fec: j['fec'] as bool? ?? true,
    sni: j['sni'] as String? ?? '',
    tunAddr: j['tunAddr'] as String? ?? '',
  );

  NodeConfig copyWith({
    String? name,
    String? server,
    String? password,
    bool? obfs,
    String? obfsPrefix,
    int? paths,
    String? transport,
    String? hop,
    bool? fec,
    String? sni,
    String? tunAddr,
  }) => NodeConfig(
    name: name ?? this.name,
    server: server ?? this.server,
    password: password ?? this.password,
    obfs: obfs ?? this.obfs,
    obfsPrefix: obfsPrefix ?? this.obfsPrefix,
    paths: paths ?? this.paths,
    transport: transport ?? this.transport,
    hop: hop ?? this.hop,
    fec: fec ?? this.fec,
    sni: sni ?? this.sni,
    tunAddr: tunAddr ?? this.tunAddr,
  );
}

/// One hop's measurement, from the metrics endpoint's `hops` array.
class HopStat {
  final int hop;
  final double minRttMs;
  final double lossPct;
  final double btlBwMbps;
  const HopStat({
    required this.hop,
    required this.minRttMs,
    required this.lossPct,
    required this.btlBwMbps,
  });
  factory HopStat.fromJson(Map<String, dynamic> j) => HopStat(
    hop: (j['hop'] as num?)?.toInt() ?? 0,
    minRttMs: (j['min_rtt_ms'] as num?)?.toDouble() ?? 0,
    lossPct: (j['loss_pct'] as num?)?.toDouble() ?? 0,
    btlBwMbps: (j['btlbw_mbps'] as num?)?.toDouble() ?? 0,
  );
}

/// A reading from the core's metrics endpoint. Field names are exactly the JSON
/// tsubasa's metrics package serves (see its `snapshot` struct).
class StatsSnapshot {
  final double rttMs;
  final double minRttMs;
  final double btlBwMbps;
  final double lossPct; // residual loss after FEC, percent
  final int delivered;
  final int recovered; // packets FEC rebuilt
  final int bytesUp;
  final int bytesDown;
  final bool secured;
  final int maxWire; // largest wire packet seen, bytes (PMTU)
  final List<HopStat> hops;
  final DateTime at;

  const StatsSnapshot({
    required this.rttMs,
    required this.minRttMs,
    required this.btlBwMbps,
    required this.lossPct,
    required this.delivered,
    required this.recovered,
    required this.bytesUp,
    required this.bytesDown,
    required this.secured,
    this.maxWire = 0,
    required this.hops,
    required this.at,
  });

  factory StatsSnapshot.fromJson(Map<String, dynamic> j) {
    final hopsRaw = j['hops'];
    final hops = <HopStat>[];
    if (hopsRaw is List) {
      for (final h in hopsRaw) {
        if (h is Map<String, dynamic>) hops.add(HopStat.fromJson(h));
      }
    }
    return StatsSnapshot(
      rttMs: (j['rtt_ms'] as num?)?.toDouble() ?? 0,
      minRttMs: (j['min_rtt_ms'] as num?)?.toDouble() ?? 0,
      btlBwMbps: (j['btlbw_mbps'] as num?)?.toDouble() ?? 0,
      lossPct: (j['loss_pct'] as num?)?.toDouble() ?? 0,
      delivered: (j['delivered'] as num?)?.toInt() ?? 0,
      recovered: (j['recovered'] as num?)?.toInt() ?? 0,
      bytesUp: (j['bytes_up'] as num?)?.toInt() ?? 0,
      bytesDown: (j['bytes_down'] as num?)?.toInt() ?? 0,
      secured: j['secured'] as bool? ?? false,
      maxWire: (j['max_wire'] as num?)?.toInt() ?? 0,
      hops: hops,
      at: DateTime.now(),
    );
  }

  /// A 0..100 link-quality score from residual loss and RTT, the figure the
  /// run page shows as 「N 分」. Lower loss and lower RTT score higher.
  int get score {
    if (lossPct <= 0 && rttMs <= 0) return 0;
    double lossPart = (1 - (lossPct / 5.0)).clamp(0.0, 1.0); // 0% loss -> 1
    double rttPart = (1 - (rttMs / 400.0)).clamp(0.0, 1.0); // 0ms -> 1
    final s = (0.6 * lossPart + 0.4 * rttPart) * 100;
    return s.clamp(0, 100).round();
  }

  /// Transport channel label: the wire protocol and obfuscation in use.
  String get transportChannel {
    final proto = secured ? 'UDP · 已加密' : 'UDP';
    return hops.isEmpty ? proto : '$proto · ${hops.length} 跳';
  }

  static StatsSnapshot? tryDecode(String body) {
    try {
      final j = jsonDecode(body);
      if (j is Map<String, dynamic>) return StatsSnapshot.fromJson(j);
    } catch (_) {}
    return null;
  }
}
