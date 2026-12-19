// Yamabiko Android client — the 运行 (run) page.
//
// The screen the iOS client opens on: the node card with its connect button,
// the split-strategy switch, the loss / FEC figures, the throughput chart and
// the latency / channel row. Everything here is driven by AppState.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../glass.dart';
import '../models.dart';
import '../theme.dart';
import '../update_ui.dart';
import '../widgets.dart';

class RunPage extends StatelessWidget {
  const RunPage({super.key});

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
              Expanded(
                child: ListView(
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
                      _NodeCard(s: s, node: node),
                      _SplitCard(s: s),
                      _LossCard(s: s, stats: stats),
                      _SpeedCard(s: s),
                      _StatsRow(s: s, stats: stats),
                      _TracksCard(
                        stats: stats,
                        connected: s.isConnected,
                        singlePath: node.paths <= 1,
                        paths: s.paths,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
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

class _NodeCard extends StatelessWidget {
  final AppState s;
  final NodeConfig node;
  const _NodeCard({required this.s, required this.node});

  @override
  Widget build(BuildContext context) {
    final tags = node.featureTags;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      node.name,
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      node.server,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 14,
                        color: YamabikoColors.greyText,
                      ),
                    ),
                  ],
                ),
              ),
              StatusBadge(s.conn),
            ],
          ),
          if (tags.isNotEmpty) ...[
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: tags
                  .map((t) => FeatureTag(t, green: t == 'QUIC 伪装'))
                  .toList(),
            ),
          ],
          if (s.conn == ConnState.error && s.lastError.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: YamabikoColors.redSoft,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.lastError,
                    style: const TextStyle(
                      fontSize: 12,
                      color: YamabikoColors.red,
                    ),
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
            ),
          ],
          const SizedBox(height: 16),
          Swell(child: _ConnectButton(s: s)),
        ],
      ),
    );
  }
}

/// The big pill: green 连接 (bolt) when idle, soft 断开连接 once up.
class _ConnectButton extends StatelessWidget {
  final AppState s;
  const _ConnectButton({required this.s});

  @override
  Widget build(BuildContext context) {
    final connected = s.isConnected;
    final busy = s.isBusy;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
    );
    final dark = Theme.of(context).brightness == Brightness.dark;
    if (connected) {
      return SizedBox(
        width: double.infinity,
        height: 50,
        child: FilledButton.icon(
          onPressed: s.stop,
          style: FilledButton.styleFrom(
            backgroundColor: dark
                ? const Color(0xFF3A1C1C)
                : YamabikoColors.redSoft,
            foregroundColor: YamabikoColors.red,
            shape: shape,
          ),
          icon: const Icon(Icons.stop_circle, size: 18),
          label: const Text(
            '断开连接',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
        ),
      );
    }
    return SizedBox(
      width: double.infinity,
      height: 50,
      child: FilledButton.icon(
        onPressed: busy ? null : s.start,
        style: FilledButton.styleFrom(
          backgroundColor: YamabikoColors.green,
          foregroundColor: Colors.white,
          disabledBackgroundColor: YamabikoColors.greenSoft,
          shape: shape,
        ),
        icon: busy
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.bolt),
        label: Text(
          busy ? '正在连接…' : '连接',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}

class _SplitCard extends StatelessWidget {
  final AppState s;
  const _SplitCard({required this.s});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(
            '分流策略',
            trailing: s.split == SplitMode.global ? '全局模式' : '规则模式',
          ),
          const SizedBox(height: 14),
          const SplitControl(),
          const SizedBox(height: 10),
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

String _fmtRate(double kbps) {
  if (kbps <= 0) return '0 Kbps';
  if (kbps < 1000) return '${kbps.toStringAsFixed(0)} Kbps';
  return '${(kbps / 1000).toStringAsFixed(1)} Mbps';
}

class _SpeedCard extends StatelessWidget {
  final AppState s;
  const _SpeedCard({required this.s});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  '实时速率',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
              ),
              Text(
                '↓ ${_fmtRate(s.downKbps)}',
                style: TextStyle(
                  color: YamabikoColors.green,
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
              const SizedBox(width: 12),
              Text(
                '↑ ${_fmtRate(s.upKbps)}',
                style: const TextStyle(
                  color: YamabikoColors.greyText,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SpeedChart(history: s.speedHistory, connected: s.isConnected),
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
    final channel = st != null ? st.transportChannel : '--';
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
