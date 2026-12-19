// Yamabiko Android client — the 运行 (run) page.
//
// 概览 | 流量. The overview is the screen the iOS client opens on: the node
// card with a big round connect button and the state pill, the split-strategy
// switch, the up / down speed cards, and 链路详情 (loss / FEC, counters, the
// track panel) folded away until asked for.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../design.dart';
import '../models.dart';
import '../theme.dart';
import '../update_ui.dart';
import '../widgets.dart';
import 'traffic_page.dart';

class RunPage extends StatefulWidget {
  const RunPage({super.key});

  @override
  State<RunPage> createState() => _RunPageState();
}

class _RunPageState extends State<RunPage> {
  int _tab = 0; // 0 概览 · 1 流量
  bool _details = false;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppState.instance,
      builder: (context, _) {
        final s = AppState.instance;
        final node = s.activeNode;
        final stats = s.stats;
        final dark = Theme.of(context).brightness == Brightness.dark;
        return SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (s.switchingTo.isNotEmpty)
                Center(
                  child: Container(
                    margin: const EdgeInsets.only(top: 4),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: dark
                          ? YamabikoColors.cardDark
                          : const Color(0xFFE4E4E9),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      '正在切换到「${s.switchingTo}」...',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ),
              const PageHeader(title: 'Yamabiko', trailing: ThemeToggle()),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                child: SegmentedControl<int>(
                  values: const [0, 1],
                  labels: const ['概览', '流量'],
                  value: _tab,
                  onChanged: (v) => setState(() => _tab = v),
                ),
              ),
              Expanded(
                child: _tab == 1
                    ? const TrafficPage(embedded: true)
                    : _overview(s, node, stats),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _overview(AppState s, NodeConfig? node, StatsSnapshot? stats) {
    return ListView(
      padding: const EdgeInsets.only(top: 4, bottom: 28),
      children: [
        if (s.updateAvailable != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
            child: GestureDetector(
              onTap: () => onUpdateTap(context),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: YamabikoColors.greenSoft,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.system_update_outlined,
                      size: 18,
                      color: YamabikoColors.green,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        s.updatePhase == 'ready'
                            ? '新版本 ${s.updateAvailable!.version} 已下载 · 点击安装'
                            : '发现新版本 ${s.updateAvailable!.version} · 点击更新',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right,
                      size: 18,
                      color: YamabikoColors.greyText,
                    ),
                  ],
                ),
              ),
            ),
          ),
        if (node == null)
          const _NoNodeCard()
        else ...[
          _StatusCard(s: s, stats: stats),
          if (s.conn == ConnState.error && s.lastError.isNotEmpty)
            _ErrorCard(s: s),
          _ConfigCard(s: s, node: node),
          _SpeedCards(s: s),
          _DetailsToggle(
            open: _details,
            summary: _detailsSummary(s, stats),
            onTap: () => setState(() => _details = !_details),
          ),
          if (_details) ...[
            _StatsRow(s: s, stats: stats),
            _LossCard(s: s, stats: stats),
            _TracksCard(
              stats: stats,
              connected: s.isConnected,
              singlePath: node.paths <= 1,
              paths: s.paths,
            ),
          ],
        ],
      ],
    );
  }
}

String _detailsSummary(AppState s, StatsSnapshot? stats) {
  if (!s.isConnected || stats == null) return '未运行';
  final active = s.paths.where((p) => p.active).length;
  return '${stats.rttMs.toStringAsFixed(0)} ms · $active/${s.paths.length} 活跃';
}

class _NoNodeCard extends StatelessWidget {
  const _NoNodeCard();

  @override
  Widget build(BuildContext context) {
    return const AppCard(
      child: Column(
        children: [
          Text(
            '尚未添加节点',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
          SizedBox(height: 6),
          Text(
            '前往「节点」导入链接或手动添加',
            style: TextStyle(color: YamabikoColors.greyText),
          ),
        ],
      ),
    );
  }
}

/// The status card, after ClashMetaForAndroid's large action card: a filled
/// card — the accent while running, grey while stopped — with a 30pt icon,
/// a title and a line of subtext. The whole card is the switch.
class _StatusCard extends StatelessWidget {
  final AppState s;
  final StatsSnapshot? stats;
  const _StatusCard({required this.s, required this.stats});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final connected = s.isConnected;
    final busy = s.isBusy;
    final st = connected ? stats : null;
    final activePaths = s.paths.where((p) => p.active).length;
    final title = connected ? '运行中' : (busy ? '连接中…' : '已停止');
    final sub = connected
        ? '已转发 ${formatBytes(s.totalBytesDown + s.totalBytesUp)}'
              '${st != null ? ' · ${st.rttMs.toStringAsFixed(0)} ms · $activePaths/${s.paths.length} 路活跃' : ''}'
        : (busy ? '正在建立隧道…' : '点此启动');
    final bg = connected
        ? YamabikoColors.green
        : (dark ? YamabikoColors.cardDark : YamabikoColors.stopped);
    final shadow = Design.instance.tokens.shadow;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: busy
          ? null
          : () {
              HapticFeedback.mediumImpact();
              connected ? s.stop() : s.start();
            },
      child: Container(
        margin: const EdgeInsets.fromLTRB(16, 7, 16, 7),
        constraints: const BoxConstraints(minHeight: 85),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(Design.instance.r(8)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: dark ? 0.35 : 0.16),
              blurRadius: 10 * shadow,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          children: [
            busy
                ? const SizedBox(
                    width: 26,
                    height: 26,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : Icon(
                    connected
                        ? Icons.check_circle_outline
                        : Icons.block_outlined,
                    size: 30,
                    color: Colors.white.withValues(
                      alpha: connected ? 0.95 : 0.72,
                    ),
                  ),
            const SizedBox(width: 20),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    sub,
                    style: TextStyle(
                      fontSize: 14,
                      color: Colors.white.withValues(alpha: 0.78),
                    ),
                  ),
                ],
              ),
            ),
            if (connected)
              Text(
                '点此断开',
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.white.withValues(alpha: 0.65),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The last start error and the way into the core's log, shown under the
/// status card.
class _ErrorCard extends StatelessWidget {
  final AppState s;
  const _ErrorCard({required this.s});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            s.lastError,
            style: const TextStyle(fontSize: 12, color: YamabikoColors.red),
          ),
          if (s.errorLogs.isNotEmpty) ...[
            const SizedBox(height: 2),
            GestureDetector(
              onTap: () => _showErrorLogs(context, s.errorLogs),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(
                  '查看核心日志（${s.errorLogs.split('\n').length} 行）',
                  style: const TextStyle(
                    fontSize: 12,
                    color: YamabikoColors.greyText,
                    decoration: TextDecoration.underline,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 配置: the node in use — name, address, feature pills — and the split
/// switch right under it.
class _ConfigCard extends StatelessWidget {
  final AppState s;
  final NodeConfig node;
  const _ConfigCard({required this.s, required this.node});

  @override
  Widget build(BuildContext context) {
    final tags = node.featureTags;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.view_list_outlined,
                size: 30,
                color: YamabikoColors.greyText,
              ),
              const SizedBox(width: 20),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '配置',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      '已激活 · ${node.name}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        color: YamabikoColors.greyText,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            node.server,
            style: const TextStyle(
              fontFamily: 'monospace',
              fontSize: 13,
              color: YamabikoColors.greyText,
            ),
          ),
          if (tags.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final t in tags) FeatureTag(t, green: t == 'QUIC 伪装'),
              ],
            ),
          ],
          const SizedBox(height: 14),
          const SplitControl(),
          const SizedBox(height: 8),
          Text(
            s.split == SplitMode.global ? '所有公网流量均经隧道传输' : '智能分流本地直连与远端隧道流量',
            style: const TextStyle(
              fontSize: 12,
              color: YamabikoColors.greyText,
            ),
          ),
        ],
      ),
    );
  }
}

String _fmtRate(double kbps) {
  if (kbps <= 0) return '0 Kbps';
  if (kbps < 1000) return '${kbps.toStringAsFixed(0)} Kbps';
  return '${(kbps / 1000).toStringAsFixed(1)} Mbps';
}

/// Two cards side by side: ↓ 下载 and ↑ 上传, each with the rate in big digits,
/// the running total and a mini area chart of the last minute.
class _SpeedCards extends StatelessWidget {
  final AppState s;
  const _SpeedCards({required this.s});

  @override
  Widget build(BuildContext context) {
    final hist = s.speedHistory;
    final recent = hist.length > 60 ? hist.sublist(hist.length - 60) : hist;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
      child: Row(
        children: [
          Expanded(
            child: _SpeedMini(
              label: '↓ 下载',
              kbps: s.downKbps,
              total: formatBytes(s.totalBytesDown),
              points: [for (final p in recent) p.downKbps],
              color: YamabikoColors.green,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _SpeedMini(
              label: '↑ 上传',
              kbps: s.upKbps,
              total: formatBytes(s.totalBytesUp),
              points: [for (final p in recent) p.upKbps],
              color: YamabikoColors.greyText,
            ),
          ),
        ],
      ),
    );
  }
}

class _SpeedMini extends StatelessWidget {
  final String label;
  final double kbps;
  final String total;
  final List<double> points;
  final Color color;
  const _SpeedMini({
    required this.label,
    required this.kbps,
    required this.total,
    required this.points,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return AppCard(
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              color: YamabikoColors.greyText,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            _fmtRate(kbps),
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 2),
          Text(
            '累计 $total',
            style: const TextStyle(
              fontSize: 11,
              color: YamabikoColors.greyText,
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 34,
            width: double.infinity,
            child: CustomPaint(painter: _SparkPainter(points, color)),
          ),
        ],
      ),
    );
  }
}

class _SparkPainter extends CustomPainter {
  final List<double> points;
  final Color color;
  const _SparkPainter(this.points, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;
    var maxV = 0.0;
    for (final v in points) {
      if (v > maxV) maxV = v;
    }
    final n = points.length;
    final line = Path();
    for (var i = 0; i < n; i++) {
      final x = size.width * i / (n - 1);
      final y = maxV <= 0 ? size.height : size.height * (1 - points[i] / maxV);
      if (i == 0) {
        line.moveTo(x, y);
      } else {
        line.lineTo(x, y);
      }
    }
    final fill = Path.from(line)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(fill, Paint()..color = color.withValues(alpha: 0.14));
    canvas.drawPath(
      line,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_SparkPainter old) =>
      old.color != color || old.points != points;
}

/// The row that opens 链路详情 — the loss / FEC card, the counters and the
/// track panel — a line of summary stays on the row while it is folded.
class _DetailsToggle extends StatelessWidget {
  final bool open;
  final String summary;
  final VoidCallback onTap;
  const _DetailsToggle({
    required this.open,
    required this.summary,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        child: Row(
          children: [
            const Icon(Icons.tune, size: 18, color: YamabikoColors.greyText),
            const SizedBox(width: 8),
            const Text(
              '链路详情',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
            const Spacer(),
            Text(
              summary,
              style: const TextStyle(
                fontSize: 12,
                color: YamabikoColors.greyText,
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              open ? Icons.expand_less : Icons.expand_more,
              size: 20,
              color: YamabikoColors.greyText,
            ),
          ],
        ),
      ),
    );
  }
}

class _LossCard extends StatelessWidget {
  final AppState s;
  final StatsSnapshot? stats;
  const _LossCard({required this.s, required this.stats});

  @override
  Widget build(BuildContext context) {
    final st = s.isConnected ? stats : null;
    final dark = Theme.of(context).brightness == Brightness.dark;

    // 公网丢包: the worst hop's loss before FEC recovery.
    String publicLoss = '--';
    if (st != null && st.hops.isNotEmpty) {
      double worst = 0;
      for (final h in st.hops) {
        if (h.lossPct > worst) worst = h.lossPct;
      }
      publicLoss = '${worst.toStringAsFixed(2)}%';
    }

    final delivered = st != null ? s.totalDelivered : 0;
    final recoveredPkts = st != null ? s.totalRecovered : 0;
    final recovered = st != null
        ? (delivered > 0
              ? '${(recoveredPkts * 100 / delivered).toStringAsFixed(1)}%'
              : '0.0%')
        : '--';
    // 应用层残余: what the application still loses after FEC put the
    // reconstructed datagrams back: the channel's loss less the share FEC won
    // back. Without repairs it equals the channel loss.
    final masked = delivered > 0 ? recoveredPkts * 100 / delivered : 0.0;
    final residualPct = ((st?.lossPct ?? 0) - masked).clamp(0.0, 100.0);
    final residual = st != null ? '${residualPct.toStringAsFixed(2)}%' : '--';
    final residualOk = st != null && residualPct <= 0.1;

    // The header note: a 60-second window once there is one, the running
    // total before that. Both come from the app's accumulated counters, which
    // keep counting across exit moves.
    String note;
    if (st == null) {
      note = '未连接';
    } else if (s.uptime.inSeconds >= 60 && s.lossHistory.length >= 2) {
      final first = s.lossHistory.first;
      final dR = (s.totalRecovered - first.recovered).clamp(0, 1 << 30);
      final dD = (s.totalDelivered - first.delivered).clamp(0, 1 << 30);
      note = '60s Δ${formatCount(dR)}/${formatCount(dD)}';
    } else {
      note =
          '累计 ${formatCount(s.totalRecovered)}/${formatCount(s.totalDelivered)}';
    }

    final score = st != null ? '${st.score} 分' : '-- 分';
    final grade = st != null ? st.grade : '-';
    final stripRight = st != null
        ? '链路健康 · 抖动 +${st.jitterMs} ms'
        : '连接后实时评估链路质量';
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader('抗丢包成效', trailing: note),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: MetricTile('公网丢包', value: publicLoss, sub: '下行恢复前'),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: MetricTile(
                  'FEC 补回',
                  value: recovered,
                  sub: '${formatCount(recoveredPkts)} 包',
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: MetricTile(
                  '应用层残余',
                  value: residual,
                  sub: '目标 ≤ 0.1%',
                  highlight: residualOk,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            decoration: BoxDecoration(
              color: dark ? YamabikoColors.tileDark : YamabikoColors.tile,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Container(
                  width: 26,
                  height: 26,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: st != null
                        ? (dark
                              ? const Color(0xFF17301F)
                              : YamabikoColors.greenSoft)
                        : (dark
                              ? YamabikoColors.tileDark
                              : YamabikoColors.tile),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Text(
                    grade,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: st != null
                          ? YamabikoColors.green
                          : YamabikoColors.greyText,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  score,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
                const Spacer(),
                Flexible(
                  child: Text(
                    stripRight,
                    style: const TextStyle(
                      fontSize: 11,
                      color: YamabikoColors.greyText,
                    ),
                    textAlign: TextAlign.right,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StatsRow extends StatelessWidget {
  final AppState s;
  final StatsSnapshot? stats;
  const _StatsRow({required this.s, required this.stats});

  @override
  Widget build(BuildContext context) {
    final st = s.isConnected ? stats : null;
    final on = s.isConnected;
    final latency = st != null ? '${st.rttMs.toStringAsFixed(0)} ms' : '-- ms';
    final latencySub = st != null
        ? '最低 ${st.minRttMs.toStringAsFixed(0)} ms'
        : (on ? '最低 -- ms' : '等待测速…');
    final channel = st != null
        ? (s.wireTransport == 'tcp' ? 'TCP/TLS' : st.transportChannel)
        : '--';
    final pmtu = st != null && st.maxWire > 0
        ? 'PMTU ${st.maxWire} B'
        : 'PMTU -- B';
    final down = st != null ? formatBytes(s.totalBytesDown) : '0 B';
    final up = st != null ? formatBytes(s.totalBytesUp) : '0 B';
    final downSub = st != null
        ? '交付 ${formatCount(s.totalDelivered)} 包'
        : '未运行';
    final upSub = st != null ? '运行 ${s.uptime.inSeconds}s' : '未运行';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(child: _statTile('当前延迟', latency, latencySub)),
              const SizedBox(width: 12),
              Expanded(child: _statTile('传输通道', channel, pmtu)),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: _statTile('累计下行', down, downSub)),
              const SizedBox(width: 12),
              Expanded(child: _statTile('累计上行', up, upSub)),
            ],
          ),
        ],
      ),
    );
  }
}

Widget _statTile(String label, String value, String sub) {
  return AppCard(
    margin: EdgeInsets.zero,
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 12, color: YamabikoColors.greyText),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 2),
        Text(
          sub,
          style: const TextStyle(fontSize: 11, color: YamabikoColors.greyText),
        ),
      ],
    ),
  );
}

/// 多路径轨道: one row per track — the one carrying traffic is 活跃, the
/// others 待命.
class _TracksCard extends StatelessWidget {
  final StatsSnapshot? stats;
  final bool connected;
  final bool singlePath;
  final List<PathStat> paths;
  const _TracksCard({
    required this.stats,
    required this.connected,
    required this.singlePath,
    this.paths = const [],
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    // One row per path of a multi-path session, from the control plane; the
    // hops in the metrics snapshot are per hop, not per path (always 1 here).
    final list = connected ? paths : const <PathStat>[];
    final activeCount = list.where((p) => p.active).length;
    final trailing = connected
        ? '${list.isEmpty ? 0 : activeCount}/${list.length} 条活跃'
        : '未运行';
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader('多路径轨道', trailing: trailing),
          const SizedBox(height: 10),
          if (singlePath || list.isEmpty)
            Container(
              height: 60,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: dark ? YamabikoColors.tileDark : YamabikoColors.tile,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                singlePath
                    ? '当前为单路径连接'
                    : (connected ? '正在采样…' : '连接后展示各路径实时延迟与丢包'),
                style: const TextStyle(
                  fontSize: 12,
                  color: YamabikoColors.greyText,
                ),
              ),
            )
          else
            for (final p in list)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Text(
                      '轨道 ${p.id + 1}',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(
                      Icons.circle,
                      size: 6,
                      color: p.active
                          ? YamabikoColors.green
                          : YamabikoColors.greyText,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      p.active ? '活跃' : '待命',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: p.active
                            ? YamabikoColors.green
                            : YamabikoColors.greyText,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Container(
                        height: 4,
                        alignment: Alignment.centerLeft,
                        decoration: BoxDecoration(
                          color: dark
                              ? YamabikoColors.tileDark
                              : YamabikoColors.tile,
                          borderRadius: BorderRadius.circular(2),
                        ),
                        child: FractionallySizedBox(
                          widthFactor: p.rttMs > 0
                              ? ((500 - p.rttMs) / 500).clamp(0.08, 1.0)
                              : 0.2,
                          child: Container(
                            decoration: BoxDecoration(
                              color: p.active
                                  ? YamabikoColors.green
                                  : YamabikoColors.greyText.withValues(
                                      alpha: 0.55,
                                    ),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      '${p.rttMs} ms',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 42,
                      child: Text(
                        p.loss == null
                            ? '--'
                            : '${(p.loss! * 100).toStringAsFixed(1)}%',
                        textAlign: TextAlign.right,
                        style: const TextStyle(
                          fontSize: 12,
                          color: YamabikoColors.greyText,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}

/// The lines the core logged while the last start failed (handshake retries
/// and the reason it gave up), with a copy button for reporting them.
void _showErrorLogs(BuildContext context, String logs) {
  showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('核心日志'),
      content: SizedBox(
        width: double.maxFinite,
        height: 360,
        child: SingleChildScrollView(
          child: SelectableText(
            logs,
            style: const TextStyle(
              fontSize: 11,
              fontFamily: 'monospace',
              height: 1.4,
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: logs));
            if (ctx.mounted) Navigator.of(ctx).pop();
          },
          child: const Text('复制并关闭'),
        ),
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('关闭'),
        ),
      ],
    ),
  );
}
