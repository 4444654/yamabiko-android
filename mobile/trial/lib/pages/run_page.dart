// Yamabiko Android client — the 运行 (run) page.
//
// The screen the iOS client opens on: the node card with its connect button,
// the split-strategy switch, the loss / FEC figures, the throughput chart and
// the latency / channel row. Everything here is driven by AppState.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../models.dart';
import '../theme.dart';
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
          _ConnectButton(s: s),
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

    final delivered = st?.delivered ?? 0;
    final recoveredPkts = st?.recovered ?? 0;
    final recovered = st != null
        ? (delivered > 0
              ? '${(recoveredPkts * 100 / delivered).toStringAsFixed(1)}%'
              : '0.0%')
        : '--';
    final residual = st != null ? '${st.lossPct.toStringAsFixed(2)}%' : '--';
    final residualOk = st != null && st.lossPct <= 0.1;

    // The header note: a 60-second window once there is one, the running
    // total before that.
    String note;
    if (st == null) {
      note = '未连接';
    } else if (s.uptime.inSeconds >= 60 && s.lossHistory.length >= 2) {
      final first = s.lossHistory.first;
      final dR = (st.recovered - first.recovered).clamp(0, 1 << 30);
      final dD = (st.delivered - first.delivered).clamp(0, 1 << 30);
      note = '60s Δ$dR/$dD';
    } else {
      note = '累计 ${st.recovered}/${st.delivered}';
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
                  sub: '$recoveredPkts 包',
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
    final down = st != null ? formatBytes(st.bytesDown) : '0 B';
    final up = st != null ? formatBytes(st.bytesUp) : '0 B';
    final downSub = st != null ? '交付 ${st.delivered} 包' : '未运行';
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
  const _TracksCard({
    required this.stats,
    required this.connected,
    required this.singlePath,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final hops = connected && stats != null ? stats!.hops : const <HopStat>[];
    // The busiest track is the active one.
    var activeIdx = -1;
    var bestBw = 0.0;
    for (var i = 0; i < hops.length; i++) {
      if (hops[i].btlBwMbps > bestBw) {
        bestBw = hops[i].btlBwMbps;
        activeIdx = i;
      }
    }
    if (activeIdx < 0 && hops.isNotEmpty) activeIdx = 0;
    final maxBw = hops.fold<double>(
      0,
      (m, h) => h.btlBwMbps > m ? h.btlBwMbps : m,
    );
    final trailing = connected
        ? '${hops.isEmpty ? 0 : 1}/${hops.length} 条活跃'
        : '未运行';
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader('多路径轨道', trailing: trailing),
          const SizedBox(height: 10),
          if (singlePath || hops.isEmpty)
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
            for (var i = 0; i < hops.length; i++)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Text(
                      '轨道 ${hops[i].hop}',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(
                      Icons.circle,
                      size: 6,
                      color: i == activeIdx
                          ? YamabikoColors.green
                          : YamabikoColors.greyText,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      i == activeIdx ? '活跃' : '待命',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: i == activeIdx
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
                          widthFactor: maxBw > 0
                              ? (hops[i].btlBwMbps / maxBw).clamp(0.05, 1.0)
                              : 0.2,
                          child: Container(
                            decoration: BoxDecoration(
                              color: i == activeIdx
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
                      '${hops[i].minRttMs.toStringAsFixed(0)} ms',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 42,
                      child: Text(
                        i == activeIdx
                            ? '${hops[i].lossPct.toStringAsFixed(1)}%'
                            : '--',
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
