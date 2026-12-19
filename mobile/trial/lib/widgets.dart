// Yamabiko Android client — small shared widgets.

import 'package:flutter/material.dart';

import 'app_state.dart';
import 'design.dart';
import 'glass.dart';
import 'models.dart';
import 'theme.dart';

/// The status pill beside a node name: 「● 已连接」 / 「• 未连接」.
class StatusBadge extends StatelessWidget {
  final ConnState state;
  const StatusBadge(this.state, {super.key});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final connected = state == ConnState.connected;
    final starting = state == ConnState.starting;
    final label = connected ? '● 已连接' : (starting ? '● 连接中…' : '• 未连接');
    final color = connected
        ? YamabikoColors.green
        : (starting ? YamabikoColors.orange : YamabikoColors.greyText);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: connected
            ? YamabikoColors.greenSoft
            : (starting
                  ? YamabikoColors.orangeSoft
                  : (dark ? YamabikoColors.tileDark : YamabikoColors.tile)),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

/// A page's big title with an optional trailing widget (e.g. the moon).
class PageHeader extends StatelessWidget {
  final String title;
  final Widget? trailing;
  const PageHeader({super.key, required this.title, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 14, 16, 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// A rounded card: 12pt radius, 18pt padding and 16pt side margins — the
/// Material card the Android look is built on (the glass material in
/// lib/glass.dart is one setting away in 设置 → 设计参数).
class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final EdgeInsets margin;
  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.margin = const EdgeInsets.fromLTRB(16, 7, 16, 7),
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Design.instance,
      builder: (context, _) => GlassSurface(
        padding: scaleInsets(padding, Design.instance.tokens.density),
        margin: margin,
        radius: 12,
        child: child,
      ),
    );
  }
}

/// A card's heading: bold title on the left, small grey note on the right.
class SectionHeader extends StatelessWidget {
  final String title;
  final String trailing;
  final Color? trailingColor;
  const SectionHeader(
    this.title, {
    super.key,
    this.trailing = '',
    this.trailingColor,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
        ),
        if (trailing.isNotEmpty)
          Text(
            trailing,
            style: TextStyle(
              fontSize: 13,
              color: trailingColor ?? YamabikoColors.greyText,
              fontWeight: FontWeight.w500,
            ),
          ),
      ],
    );
  }
}

/// A small pill tag, e.g. "QUIC 伪装" under a node name.
class FeatureTag extends StatelessWidget {
  final String text;
  final bool green;
  const FeatureTag(this.text, {super.key, this.green = false});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: green
            ? YamabikoColors.greenSoft
            : (dark ? YamabikoColors.tileDark : YamabikoColors.tile),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: green ? YamabikoColors.green : YamabikoColors.greyText,
        ),
      ),
    );
  }
}

/// A metric tile: small label, big value, small note underneath.
class MetricTile extends StatelessWidget {
  final String label;
  final String value;
  final String sub;
  final bool highlight;
  const MetricTile(
    this.label, {
    super.key,
    required this.value,
    this.sub = '',
    this.highlight = false,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: highlight
            ? (dark ? const Color(0xFF17301F) : YamabikoColors.greenSoft)
            : (dark ? YamabikoColors.cardDark : YamabikoColors.card),
        borderRadius: BorderRadius.circular(18),
      ),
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
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: highlight ? YamabikoColors.green : null,
              ),
              maxLines: 1,
            ),
          ),
          if (sub.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              sub,
              style: const TextStyle(
                fontSize: 11,
                color: YamabikoColors.greyText,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ],
      ),
    );
  }
}

/// A segmented control: a glass track whose selected segment carries a glass
/// lens that travels to the choice with a spring (GlassTabs, in miniature).
class SegmentedControl<T> extends StatelessWidget {
  final List<T> values;
  final List<String> labels;
  final T value;
  final ValueChanged<T> onChanged;

  const SegmentedControl({
    super.key,
    required this.values,
    required this.labels,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Design.instance,
      builder: (context, _) {
        final dark = Theme.of(context).brightness == Brightness.dark;
        final index = values.indexOf(value);
        final radius = Design.instance.r(14);
        return Container(
          height: 42,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: dark ? const Color(0x40000000) : const Color(0x12000000),
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(
              color: dark ? const Color(0x1FFFFFFF) : const Color(0x14000000),
              width: 0.5,
            ),
          ),
          child: LayoutBuilder(
            builder: (context, c) {
              final seg = c.maxWidth / values.length;
              return Stack(
                children: [
                  AnimatedPositioned(
                    duration: const Duration(milliseconds: 320),
                    curve: Curves.easeOutBack,
                    left: seg * (index < 0 ? 0 : index),
                    top: 0,
                    bottom: 0,
                    width: seg,
                    child: GlassLens(
                      radius: BorderRadius.circular(Design.instance.r(11)),
                    ),
                  ),
                  Row(
                    children: [
                      for (var i = 0; i < values.length; i++)
                        Expanded(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => onChanged(values[i]),
                            child: Center(
                              child: Text(
                                labels[i],
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: values[i] == value
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: values[i] == value
                                      ? (dark ? Colors.white : Colors.black)
                                      : YamabikoColors.greyText,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }
}

/// The 分流策略 control (规则模式 / 全局模式), shared by run and settings.
///
/// It listens to the state itself: it is placed as `const SplitControl()`,
/// and Flutter skips a child whose widget instance is identical on a parent
/// rebuild — so it would never pick up a switch made elsewhere (or its own).
class SplitControl extends StatelessWidget {
  const SplitControl({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppState.instance,
      builder: (context, _) {
        final s = AppState.instance;
        return SegmentedControl<SplitMode>(
          values: const [SplitMode.rule, SplitMode.global],
          labels: const ['规则模式', '全局模式'],
          value: s.split,
          onChanged: s.setSplit,
        );
      },
    );
  }
}

/// The moon button that cycles light/dark (leaf of themeMode = auto).
class ThemeToggle extends StatelessWidget {
  const ThemeToggle({super.key});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return IconButton(
      tooltip: '切换浅色与深色模式',
      icon: Icon(
        dark ? Icons.wb_sunny_outlined : Icons.nightlight_round,
        color: YamabikoColors.green,
        size: 22,
      ),
      onPressed: () {
        final s = AppState.instance;
        s.setThemeMode(dark ? 'light' : 'dark');
      },
    );
  }
}

/// The throughput chart: two lines (download accent, upload grey) across the
/// card with dashed grid lines and a right-hand axis (e.g. 200K / 100K / 0).
class SpeedChart extends StatelessWidget {
  final List<SpeedPoint> history;
  final bool connected;
  const SpeedChart({super.key, required this.history, required this.connected});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      height: 150,
      width: double.infinity,
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF12151B) : YamabikoColors.tile,
        borderRadius: BorderRadius.circular(18),
      ),
      alignment: Alignment.center,
      child: history.length < 2
          ? Text(
              connected ? '正在采样实时吞吐…' : '连接后绘制实时吞吐曲线',
              style: const TextStyle(
                fontSize: 12,
                color: YamabikoColors.greyText,
              ),
            )
          : CustomPaint(
              size: Size.infinite,
              painter: _ChartPainter(
                history,
                YamabikoColors.green,
                YamabikoColors.greyText,
                YamabikoColors.greyText,
              ),
            ),
    );
  }
}

/// Round v up to 1, 2 or 5 times a power of ten.
double _niceCeil(double v) {
  if (v <= 1) return 1;
  var mag = 1.0;
  while (mag * 10 < v) {
    mag *= 10;
  }
  for (final m in const [1.0, 2.0, 5.0, 10.0]) {
    if (m * mag >= v) return m * mag;
  }
  return 10 * mag;
}

String _axisLabel(double kbps) {
  if (kbps >= 1000) return '${(kbps / 1000).toStringAsFixed(0)}M';
  return '${kbps.round()}K';
}

class _ChartPainter extends CustomPainter {
  final List<SpeedPoint> points;
  final Color down;
  final Color up;
  final Color labelColor;
  _ChartPainter(this.points, this.down, this.up, this.labelColor);

  void _dash(Canvas canvas, Paint paint, Offset a, Offset b) {
    const dash = 4.0, gap = 4.0;
    final total = (b - a).distance;
    var t = 0.0;
    while (t < total) {
      final e = (t + dash).clamp(0.0, total);
      canvas.drawLine(
        a + (b - a) * (t / total),
        a + (b - a) * (e / total),
        paint,
      );
      t += dash + gap;
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;
    const labelW = 30.0;
    final plotW = size.width - labelW - 6;
    const padTop = 6.0, padBottom = 6.0;
    final plotH = size.height - padTop - padBottom;

    var maxV = 0.0;
    for (final p in points) {
      if (p.downKbps > maxV) maxV = p.downKbps;
      if (p.upKbps > maxV) maxV = p.upKbps;
    }
    final top = _niceCeil(maxV * 1.6);

    final grid = Paint()
      ..color = labelColor.withValues(alpha: 0.25)
      ..strokeWidth = 1;
    for (final f in const [0.0, 0.5, 1.0]) {
      final y = padTop + plotH * f;
      _dash(canvas, grid, Offset(0, y), Offset(plotW, y));
      final tp = TextPainter(
        text: TextSpan(
          text: _axisLabel(top * (1 - f)),
          style: TextStyle(fontSize: 10, color: labelColor),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(plotW + 6, y - tp.height / 2));
    }

    final dx = plotW / (points.length - 1);
    Offset at(int i, double v) =>
        Offset(i * dx, padTop + plotH * (1 - (v / top).clamp(0.0, 1.0)));

    void line(double Function(SpeedPoint) pick, Color color) {
      final path = Path();
      for (var i = 0; i < points.length; i++) {
        final o = at(i, pick(points[i]));
        if (i == 0) {
          path.moveTo(o.dx, o.dy);
        } else {
          path.lineTo(o.dx, o.dy);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8
          ..strokeJoin = StrokeJoin.round,
      );
    }

    line((p) => p.upKbps, up.withValues(alpha: 0.55));
    line((p) => p.downKbps, down);
  }

  @override
  bool shouldRepaint(covariant _ChartPainter old) =>
      old.points.length != points.length || old.down != down;
}

/// Formats bytes as e.g. "1.2 MB".
String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
  }
  return '${(bytes / 1024 / 1024 / 1024).toStringAsFixed(2)} GB';
}

/// A plain count with the suffix iOS uses on its run page: 999 -> "999",
/// 444839 -> "444.8K", 1234567 -> "1.2M". One decimal, and no trailing ".0".
String formatCount(int n) {
  if (n < 1000) return '$n';
  String one(double v, String unit) {
    final s = v.toStringAsFixed(1);
    return '${s.endsWith('.0') ? s.substring(0, s.length - 2) : s}$unit';
  }

  // The cut-offs leave room for the one decimal: 999,950 would round to
  // "1000.0K", so it goes to the next unit as "1M".
  if (n < 999950) return one(n / 1000, 'K');
  if (n < 999950000) return one(n / 1000000, 'M');
  return one(n / 1000000000, 'G');
}

/// Formats a rate in kbps as e.g. "0 Kbps" / "1.2 Mbps".
String formatRate(double kbps) {
  if (kbps >= 1000) return '${(kbps / 1000).toStringAsFixed(1)} Mbps';
  return '${kbps.round()} Kbps';
}
