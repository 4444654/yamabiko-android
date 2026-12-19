// Yamabiko Android client — 流量 (traffic): the day's ledger as the core
// keeps it — totals, the hours, the destinations, the candidates worth
// sending direct, and what direct has saved.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../app_state.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets.dart';

class TrafficPage extends StatefulWidget {
  /// When true the page is shown inside another page's body (the 运行 page's
  /// 流量 segment): no SafeArea, no page header.
  final bool embedded;
  const TrafficPage({super.key, this.embedded = false});

  @override
  State<TrafficPage> createState() => _TrafficPageState();
}

class _TrafficPageState extends State<TrafficPage> {
  int _tab = 0;
  Set<String> _picks = {};

  @override
  void initState() {
    super.initState();
    _loadPicks();
  }

  Future<void> _loadPicks() async {
    final sp = await SharedPreferences.getInstance();
    final l = sp.getStringList('trafficPicks') ?? const [];
    if (!mounted) return;
    setState(() => _picks = l.toSet());
  }

  Future<void> _togglePick(String host) async {
    setState(() {
      if (!_picks.remove(host)) _picks.add(host);
    });
    final sp = await SharedPreferences.getInstance();
    await sp.setStringList('trafficPicks', _picks.toList()..sort());
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppState.instance,
      builder: (context, _) {
        final t = AppState.instance.traffic;
        final body = ListView(
          padding: const EdgeInsets.only(bottom: 28),
          children: [
            if (!widget.embedded) const PageHeader(title: '流量'),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: SegmentedControl<int>(
                values: const [0, 1, 2],
                labels: const ['流量概览', '直连候选', '节省量追踪'],
                value: _tab,
                onChanged: (v) => setState(() => _tab = v),
              ),
            ),
            if (t == null)
              _emptyCard('还没有流量数据', '连接一次后，这里会按小时、按域名记账。')
            else if (_tab == 0)
              ..._overview(t)
            else if (_tab == 1)
              ..._candidates(t)
            else
              ..._savings(t),
          ],
        );
        if (widget.embedded) return body;
        return SafeArea(bottom: false, child: body);
      },
    );
  }

  // ---- 流量概览 ----

  List<Widget> _overview(TrafficSnapshot t) {
    final hosts = t.hosts.take(12).toList();
    return [
      AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '今日流量',
              style: TextStyle(fontSize: 13, color: YamabikoColors.greyText),
            ),
            const SizedBox(height: 4),
            Text(
              formatBytes(t.total),
              style: const TextStyle(
                fontSize: 36,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.8,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '↓ ${formatBytes(t.down)}   ↑ ${formatBytes(t.up)}',
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: YamabikoColors.greyText,
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: _Pill(
                    label: '代理',
                    value: formatBytes(t.proxyTotal),
                    color: YamabikoColors.green,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _Pill(
                    label: '直连',
                    value: formatBytes(t.directTotal),
                    color: YamabikoColors.greyText,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionHeader('时段分布', trailing: '按小时'),
            const SizedBox(height: 10),
            SizedBox(
              height: 118,
              width: double.infinity,
              child: CustomPaint(painter: _HourBarsPainter(t.hours)),
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final h in const ['0', '6', '12', '18', '23'])
                  Text(
                    h,
                    style: const TextStyle(
                      fontSize: 10,
                      color: YamabikoColors.greyText,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
      AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionHeader('流量分布', trailing: '代理 / 直连'),
            const SizedBox(height: 12),
            Row(
              children: [
                SizedBox(
                  width: 124,
                  height: 124,
                  child: CustomPaint(
                    painter: _DonutPainter(
                      proxy: t.proxyTotal,
                      direct: t.directTotal,
                    ),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            t.total == 0
                                ? '0%'
                                : '${(t.proxyTotal * 100 / t.total).round()}%',
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const Text(
                            '代理',
                            style: TextStyle(
                              fontSize: 11,
                              color: YamabikoColors.greyText,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 18),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _Legend(
                        color: YamabikoColors.green,
                        label: '代理',
                        value: formatBytes(t.proxyTotal),
                        share: t.total == 0 ? 0 : t.proxyTotal / t.total,
                      ),
                      const SizedBox(height: 10),
                      _Legend(
                        color: YamabikoColors.greyText,
                        label: '直连',
                        value: formatBytes(t.directTotal),
                        share: t.total == 0 ? 0 : t.directTotal / t.total,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionHeader('域名排行', trailing: '按流量'),
            const SizedBox(height: 6),
            if (hosts.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  '今天还没有目的地记录。',
                  style: TextStyle(
                    fontSize: 13,
                    color: YamabikoColors.greyText,
                  ),
                ),
              )
            else
              for (final h in hosts)
                _HostRow(
                  host: h,
                  share: t.total == 0 ? 0 : h.total / t.total,
                  showPick: false,
                ),
          ],
        ),
      ),
      if (t.apps.isNotEmpty)
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionHeader('应用排行', trailing: '系统归属'),
              const SizedBox(height: 6),
              for (final a in t.apps)
                _AppRow(app: a, share: t.total == 0 ? 0 : a.total / t.total),
            ],
          ),
        ),
    ];
  }

  // ---- 直连候选 ----

  List<Widget> _candidates(TrafficSnapshot t) {
    final cand =
        t.hosts
            .where((h) => h.cn && h.total > h.directTotal && h.total > 0)
            .toList()
          ..sort((a, b) => b.total.compareTo(a.total));
    return [
      AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '直连候选',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            const Text(
              '正在走代理、但地址在国内段的目的地。合并到规则模式或单独加一条直连规则后，这部分流量可以省下。点「加入推荐」标记，下次合并时优先处理。',
              style: TextStyle(
                fontSize: 12,
                height: 1.45,
                color: YamabikoColors.greyText,
              ),
            ),
          ],
        ),
      ),
      if (cand.isEmpty)
        _emptyCard('暂无可推荐', '没有走代理的国内段域名 —— 分流规则已经把它们送进直连了。')
      else
        AppCard(
          child: Column(
            children: [
              for (final h in cand)
                _HostRow(
                  host: h,
                  share: t.total == 0 ? 0 : h.total / t.total,
                  picked: _picks.contains(h.host),
                  onPick: () => _togglePick(h.host),
                  pickLabel: _picks.contains(h.host) ? '取消推荐' : '加入推荐',
                ),
            ],
          ),
        ),
    ];
  }

  // ---- 节省量追踪 ----

  List<Widget> _savings(TrafficSnapshot t) {
    final days = t.days;
    var totalSaved = 0;
    for (final d in days) {
      totalSaved += d.directTotal;
    }
    return [
      AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '直连节省（近 7 天）',
              style: TextStyle(fontSize: 13, color: YamabikoColors.greyText),
            ),
            const SizedBox(height: 4),
            Text(
              formatBytes(totalSaved),
              style: const TextStyle(
                fontSize: 36,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.8,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '今日已省 ${formatBytes(t.directTotal)} · 直连流量不经代理，等量省下',
              style: const TextStyle(
                fontSize: 12,
                color: YamabikoColors.greyText,
              ),
            ),
          ],
        ),
      ),
      AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionHeader('按天'),
            const SizedBox(height: 12),
            SizedBox(
              height: 120,
              width: double.infinity,
              child: CustomPaint(painter: _DayBarsPainter(days)),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final d in days)
                  Text(
                    d.day.length >= 5 ? d.day.substring(5) : d.day,
                    style: const TextStyle(
                      fontSize: 10,
                      color: YamabikoColors.greyText,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    ];
  }

  Widget _emptyCard(String title, String body) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            body,
            style: const TextStyle(
              fontSize: 12,
              height: 1.45,
              color: YamabikoColors.greyText,
            ),
          ),
        ],
      ),
    );
  }
}

/// A small label/value pill (代理 / 直连).
class _Pill extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  const _Pill({required this.label, required this.value, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  final Color color;
  final String label;
  final String value;
  final double share;
  const _Legend({
    required this.color,
    required this.label,
    required this.value,
    required this.share,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                label,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Text(
              '${(share * 100).toStringAsFixed(1)}%',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(fontSize: 12, color: YamabikoColors.greyText),
        ),
      ],
    );
  }
}

/// A destination is shown by its name: a domain as is; a bare address with a
/// lookup label (e.g. Telegram Messenger Network · AS62014) shows the label
/// first and the address beneath.
bool _isAddress(String h) =>
    h.contains(':') || RegExp(r'^[0-9.]+$').hasMatch(h);

String _hostTitle(TrafficHost h) =>
    _isAddress(h.host) && h.label.isNotEmpty ? h.label : h.host;

String _hostSub(TrafficHost h) =>
    _isAddress(h.host) && h.label.isNotEmpty ? h.host : h.label;

/// One destination line: name, share bar, bytes, route tag, pick button.
class _HostRow extends StatelessWidget {
  final TrafficHost host;
  final double share;
  final bool picked;
  final VoidCallback? onPick;
  final String pickLabel;

  /// Whether to show the 加入推荐 button. The 直连候选 page passes true and
  /// wires onPick; the overview list drops it (the candidate page is where
  /// picks are made) so the host name has the full width to wrap.
  final bool showPick;
  const _HostRow({
    required this.host,
    required this.share,
    this.picked = false,
    this.onPick,
    this.pickLabel = '',
    this.showPick = true,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final direct = host.directTotal * 2 > host.up + host.down;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        _hostTitle(host),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    FeatureTag(direct ? '直连' : '代理', green: !direct),
                  ],
                ),
                if (_hostSub(host).isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    _hostSub(host),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 10,
                      color: YamabikoColors.greyText,
                    ),
                  ),
                ],
                const SizedBox(height: 5),
                ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: Stack(
                    children: [
                      Container(
                        height: 3,
                        color: dark
                            ? YamabikoColors.tileDark
                            : YamabikoColors.tile,
                      ),
                      FractionallySizedBox(
                        widthFactor: share.clamp(0.0, 1.0),
                        child: Container(
                          height: 3,
                          color: YamabikoColors.green,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 64,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  formatBytes(host.total),
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  '${(share * 100).toStringAsFixed(1)}%',
                  style: const TextStyle(
                    fontSize: 10,
                    color: YamabikoColors.greyText,
                  ),
                ),
              ],
            ),
          ),
          if (showPick) ...[
            const SizedBox(width: 6),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onPick,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(
                  color: picked
                      ? YamabikoColors.greenSoft
                      : (dark ? YamabikoColors.tileDark : YamabikoColors.tile),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  pickLabel.isNotEmpty ? pickLabel : (picked ? '已推荐' : '加入推荐'),
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: picked
                        ? YamabikoColors.green
                        : YamabikoColors.greyText,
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

/// 24 bars: one per hour, the direct part in a lighter tone.
class _HourBarsPainter extends CustomPainter {
  final List<TrafficHour> hours;
  _HourBarsPainter(this.hours);

  @override
  void paint(Canvas canvas, Size size) {
    if (hours.isEmpty) return;
    var maxV = 0;
    for (final h in hours) {
      if (h.total > maxV) maxV = h.total;
    }
    if (maxV == 0) return;
    final n = hours.length;
    final gap = 4.0;
    final w = (size.width - gap * (n - 1)) / n;
    final accent = YamabikoColors.green;
    final soft = accent.withValues(alpha: 0.28);
    for (var i = 0; i < n; i++) {
      final h = hours[i];
      final full = h.total / maxV * (size.height - 4);
      final direct = (h.directUp + h.directDown) / maxV * (size.height - 4);
      final x = i * (w + gap);
      final r = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, size.height - full, w, full),
        const Radius.circular(4),
      );
      canvas.drawRRect(r, Paint()..color = accent);
      if (direct > 0) {
        final dr = RRect.fromRectAndRadius(
          Rect.fromLTWH(x, size.height - direct, w, direct),
          const Radius.circular(4),
        );
        canvas.drawRRect(dr, Paint()..color = soft);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _HourBarsPainter old) => old.hours != hours;
}

/// The proxy/direct donut.
class _DonutPainter extends CustomPainter {
  final int proxy;
  final int direct;
  _DonutPainter({required this.proxy, required this.direct});

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = 14.0;
    final rect = Rect.fromLTWH(
      stroke / 2,
      stroke / 2,
      size.width - stroke,
      size.height - stroke,
    );
    final total = proxy + direct;
    bg(canvas, rect, stroke);
    if (total <= 0) return;
    _arc(
      canvas,
      rect,
      stroke,
      -math.pi / 2,
      total == 0 ? 0 : proxy / total * 2 * math.pi,
      YamabikoColors.green,
    );
    _arc(
      canvas,
      rect,
      stroke,
      -math.pi / 2 + proxy / total * 2 * math.pi,
      direct / total * 2 * math.pi,
      YamabikoColors.greyText.withValues(alpha: 0.45),
    );
  }

  void bg(Canvas canvas, Rect rect, double stroke) {
    canvas.drawArc(
      rect,
      0,
      2 * math.pi,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = YamabikoColors.greyText.withValues(alpha: 0.14),
    );
  }

  void _arc(
    Canvas canvas,
    Rect rect,
    double stroke,
    double start,
    double sweep,
    Color c,
  ) {
    if (sweep <= 0) return;
    canvas.drawArc(
      rect,
      start,
      sweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.butt
        ..color = c,
    );
  }

  @override
  bool shouldRepaint(covariant _DonutPainter old) =>
      old.proxy != proxy || old.direct != direct;
}

/// The days' saved bytes: one bar per day.
class _DayBarsPainter extends CustomPainter {
  final List<TrafficDay> days;
  _DayBarsPainter(this.days);

  @override
  void paint(Canvas canvas, Size size) {
    if (days.isEmpty) return;
    var maxV = 0;
    for (final d in days) {
      if (d.directTotal > maxV) maxV = d.directTotal;
    }
    if (maxV == 0) maxV = 1;
    final n = days.length;
    final gap = 10.0;
    final w = (size.width - gap * (n - 1)) / n;
    for (var i = 0; i < n; i++) {
      final h = days[i].directTotal / maxV * (size.height - 4);
      final x = i * (w + gap);
      final r = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, size.height - h, w, h),
        const Radius.circular(6),
      );
      canvas.drawRRect(r, Paint()..color = YamabikoColors.green);
    }
  }

  @override
  bool shouldRepaint(covariant _DayBarsPainter old) => old.days != days;
}

/// One application's line: name, share bar, bytes, share.
class _AppRow extends StatelessWidget {
  final TrafficApp app;
  final double share;
  const _AppRow({required this.app, required this.share});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  app.app,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 5),
                ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: Stack(
                    children: [
                      Container(
                        height: 3,
                        color: dark
                            ? YamabikoColors.tileDark
                            : YamabikoColors.tile,
                      ),
                      FractionallySizedBox(
                        widthFactor: share.clamp(0.0, 1.0),
                        child: Container(
                          height: 3,
                          color: YamabikoColors.green,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 64,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  formatBytes(app.total),
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  '${(share * 100).toStringAsFixed(1)}%',
                  style: const TextStyle(
                    fontSize: 10,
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
