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
        return SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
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
                      _TracksCard(stats: stats, connected: s.isConnected),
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
          Text('导入链接或手动添加', style: TextStyle(color: YamabikoColors.greyText)),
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
          if (s.isConnected && s.listening.isNotEmpty) ...[
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.check_circle_outline,
                  size: 14,
                  color: YamabikoColors.green,
                ),
                const SizedBox(width: 4),
                Text(
                  'SOCKS 代理 ${s.listening}',
                  style: const TextStyle(
                    fontSize: 12,
                    color: YamabikoColors.greyText,
                  ),
                ),
              ],
            ),
          ],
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
    if (connected) {
      return SizedBox(
        width: double.infinity,
        height: 50,
        child: FilledButton(
          onPressed: s.stop,
          style: FilledButton.styleFrom(
            backgroundColor: YamabikoColors.greenSoft,
            foregroundColor: YamabikoColors.green,
            shape: shape,
          ),
          child: const Text(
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
            s.split == SplitMode.global ? '全部流量走远端隧道' : '智能分流本地直连与远端隧道流量',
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
    final connected = s.isConnected;
    // 公网丢包: the path loss before FEC recovery, from the per-hop figures.
    String publicLoss = '--';
    if (stats != null && stats!.hops.isNotEmpty) {
      double worst = 0;
      for (final h in stats!.hops) {
        worst = worst > h.lossPct ? worst : h.lossPct;
      }
      publicLoss = '${worst.toStringAsFixed(1)}%';
    }
    final recoveredPkts = stats != null ? stats!.recovered : 0;
    final total = stats != null ? stats!.delivered + stats!.recovered : 0;
    final recoveredPct = total > 0
        ? '${(recoveredPkts * 100 / total).toStringAsFixed(1)}%'
        : '0.0%';
    final recovered = stats != null ? recoveredPct : '--';
    final residual = stats != null
        ? '${stats!.lossPct.toStringAsFixed(2)}%'
        : '--';
    final score = stats != null && connected ? '${stats!.score} 分' : '-- 分';
    final dark = Theme.of(context).brightness == Brightness.dark;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader('抗丢包成效', trailing: connected ? '实时' : '未连接'),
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
                child: MetricTile('应用层残余', value: residual, sub: '目标 ≤ 0.1%'),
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
                    color: connected
                        ? YamabikoColors.greenSoft
                        : YamabikoColors.tile,
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Text(
                    connected ? (stats != null ? '${stats!.score}' : '-') : '-',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: connected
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
                    connected ? '链路质量实时评估' : '连接后实时评估链路质量',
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
    final latency = st != null ? '${st.rttMs.toStringAsFixed(0)} ms' : '-- ms';
    final channel = st != null ? st.transportChannel : '--';
    final pmtu = st != null && st.maxWire > 0
        ? 'PMTU ${st.maxWire} B'
        : 'PMTU -- B';
    final down = st != null ? formatBytes(st.bytesDown) : '0 B';
    final up = st != null ? formatBytes(st.bytesUp) : '0 B';
    final on = s.isConnected;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: _statTile('当前延迟', latency, on ? '实时测量' : '等待测速…'),
              ),
              const SizedBox(width: 12),
              Expanded(child: _statTile('传输通道', channel, pmtu)),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: _statTile('累计下行', down, on ? '已连接' : '未运行')),
              const SizedBox(width: 12),
              Expanded(child: _statTile('累计上行', up, on ? '已连接' : '未运行')),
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

/// 多路径轨道: one row per multipath track the metrics endpoint reports.
class _TracksCard extends StatelessWidget {
  final StatsSnapshot? stats;
  final bool connected;
  const _TracksCard({required this.stats, required this.connected});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final hops = connected && stats != null ? stats!.hops : const <HopStat>[];
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(
            '多路径轨道',
            trailing: connected
                ? (hops.isEmpty ? '已连接' : '${hops.length} 路')
                : '未运行',
          ),
          const SizedBox(height: 10),
          if (hops.isEmpty)
            Container(
              height: 60,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: dark ? YamabikoColors.tileDark : YamabikoColors.tile,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                connected ? '正在采样…' : '连接后展示各路径实时延迟与丢包',
                style: const TextStyle(
                  fontSize: 12,
                  color: YamabikoColors.greyText,
                ),
              ),
            )
          else
            for (final h in hops)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: [
                    Text(
                      '轨道 ${h.hop}',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '${h.minRttMs.toStringAsFixed(0)} ms',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      '丢包 ${h.lossPct.toStringAsFixed(1)}%',
                      style: const TextStyle(
                        fontSize: 12,
                        color: YamabikoColors.greyText,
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
