// Yamabiko Android client — shared widgets.
//
// The building blocks the three pages are assembled from: cards, the status
// badge, feature chips, the split-mode segmented control, the loss/FEC metric
// tiles, the throughput chart, and the connect/disconnect button.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'app_state.dart';
import 'main.dart';
import 'models.dart';

/// A white (or dark) rounded card with the soft shadow the iOS client uses.
class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry margin;
  final EdgeInsetsGeometry padding;
  const AppCard({
    super.key,
    required this.child,
    this.margin = const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    this.padding = const EdgeInsets.all(18),
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      margin: margin,
      padding: padding,
      decoration: BoxDecoration(
        color: dark ? YamabikoColors.cardDark : YamabikoColors.card,
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(dark ? 0.3 : 0.05),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: child,
    );
  }
}

/// Bold section title with an optional grey trailing label, the header row the
/// cards use.
class SectionHeader extends StatelessWidget {
  final String title;
  final String? trailing;
  final Color? trailingColor;
  const SectionHeader(
    this.title, {
    super.key,
    this.trailing,
    this.trailingColor,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
        ),
        if (trailing != null)
          Text(
            trailing!,
            style: TextStyle(
              fontSize: 13,
              color: trailingColor ?? YamabikoColors.greyText,
            ),
          ),
      ],
    );
  }
}

/// The pill at the top-right of the node card: a coloured dot and a word.
class StatusBadge extends StatelessWidget {
  final ConnState state;
  const StatusBadge(this.state, {super.key});

  @override
  Widget build(BuildContext context) {
    final (Color bg, Color fg, String label, bool pulse) = switch (state) {
      ConnState.stopped => (
        YamabikoColors.tile,
        YamabikoColors.greyText,
        '未连接',
        false,
      ),
      ConnState.starting => (
        YamabikoColors.orangeSoft,
        YamabikoColors.orange,
        '连接中…',
        true,
      ),
      ConnState.connected => (
        YamabikoColors.greenSoft,
        YamabikoColors.green,
        '已连接',
        false,
      ),
      ConnState.error => (
        YamabikoColors.redSoft,
        YamabikoColors.red,
        '连接失败',
        false,
      ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _PulsingDot(color: fg, pulse: pulse),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              color: fg,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _PulsingDot extends StatefulWidget {
  final Color color;
  final bool pulse;
  const _PulsingDot({required this.color, required this.pulse});
  @override
  State<_PulsingDot> createState() => _PulsingDotState();
}

class _PulsingDotState extends State<_PulsingDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void didUpdateWidget(covariant _PulsingDot old) {
    super.didUpdateWidget(old);
    if (widget.pulse && !_c.isAnimating) {
      _c.repeat(reverse: true);
    } else if (!widget.pulse && _c.isAnimating) {
      _c.stop();
      _c.value = 1;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, __) => Opacity(
        opacity: widget.pulse ? 0.4 + 0.6 * _c.value : 1.0,
        child: Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: widget.color,
            shape: BoxShape.circle,
          ),
        ),
      ),
    );
  }
}

/// A small rounded chip — green for QUIC obfuscation, grey for the rest.
class FeatureTag extends StatelessWidget {
  final String label;
  final bool green;
  const FeatureTag(this.label, {super.key, this.green = false});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bg = green
        ? YamabikoColors.greenSoft
        : (dark ? YamabikoColors.tileDark : YamabikoColors.tile);
    final fg = green ? YamabikoColors.green : YamabikoColors.greyText;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// The 规则模式 / 全局模式 segmented control.
class SegmentedControl extends StatelessWidget {
  final SplitMode value;
  final ValueChanged<SplitMode> onChanged;
  const SegmentedControl({
    super.key,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      height: 44,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: dark ? YamabikoColors.tileDark : const Color(0xFFE3E3E8),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          _seg('规则模式', SplitMode.rule, dark),
          _seg('全局模式', SplitMode.global, dark),
        ],
      ),
    );
  }

  Widget _seg(String label, SplitMode mode, bool dark) {
    final selected = value == mode;
    return Expanded(
      child: GestureDetector(
        onTap: () => onChanged(mode),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          decoration: BoxDecoration(
            color: selected
                ? (dark ? YamabikoColors.cardDark : Colors.white)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.12),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? Colors.black87 : YamabikoColors.greyText,
            ),
          ),
        ),
      ),
    );
  }
}

/// One grey metric tile: a grey label, a bold value, a small sub-caption.
class MetricTile extends StatelessWidget {
  final String label;
  final String value;
  final String sub;
  const MetricTile({
    super.key,
    required this.label,
    required this.value,
    required this.sub,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
      decoration: BoxDecoration(
        color: dark ? YamabikoColors.tileDark : YamabikoColors.tile,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              color: YamabikoColors.greyText,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            sub,
            style: const TextStyle(
              fontSize: 11,
              color: YamabikoColors.greyText,
            ),
          ),
        ],
      ),
    );
  }
}

/// The big connect / disconnect button. Pink with a spinner while connecting or
/// disconnecting; a calm green "断开连接" once connected.
class ConnectButton extends StatelessWidget {
  final ConnState state;
  final bool busy;
  final VoidCallback onPressed;
  const ConnectButton({
    super.key,
    required this.state,
    required this.busy,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final connected = state == ConnState.connected;
    final bg = connected ? YamabikoColors.greenSoft : YamabikoColors.redSoft;
    final fg = connected ? YamabikoColors.green : YamabikoColors.red;
    final label = connected
        ? '断开连接'
        : (busy ? '连接中…' : (state == ConnState.error ? '重新连接' : '连接'));
    return SizedBox(
      height: 54,
      child: TextButton(
        onPressed: busy ? null : onPressed,
        style: TextButton.styleFrom(
          backgroundColor: bg,
          foregroundColor: fg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (busy) ...[
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2.4, color: fg),
              ),
              const SizedBox(width: 10),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: fg,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The throughput curve. Draws the recent down/up samples as filled lines, or a
/// placeholder note when there is nothing to draw yet.
class SpeedChart extends StatelessWidget {
  final List<SpeedPoint> history;
  final bool connected;
  const SpeedChart({super.key, required this.history, required this.connected});

  @override
  Widget build(BuildContext context) {
    if (history.length < 2) {
      return Container(
        height: 140,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Theme.of(context).brightness == Brightness.dark
              ? YamabikoColors.tileDark
              : YamabikoColors.tile,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Text(
          connected ? '正在采样…' : '连接后绘制实时吞吐曲线',
          style: const TextStyle(color: YamabikoColors.greyText, fontSize: 13),
        ),
      );
    }
    return Container(
      height: 140,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Theme.of(context).brightness == Brightness.dark
            ? YamabikoColors.tileDark
            : YamabikoColors.tile,
        borderRadius: BorderRadius.circular(14),
      ),
      child: CustomPaint(
        size: const Size(double.infinity, 124),
        painter: _ChartPainter(history),
      ),
    );
  }
}

class _ChartPainter extends CustomPainter {
  final List<SpeedPoint> data;
  _ChartPainter(this.data);

  @override
  void paint(Canvas canvas, Size size) {
    if (data.length < 2) return;
    double maxKbps = 1;
    for (final p in data) {
      maxKbps = math.max(maxKbps, math.max(p.downKbps, p.upKbps));
    }
    maxKbps *= 1.15;
    final t0 = data.first.t;
    final t1 = data.last.t;
    final span = math.max(1.0, t1 - t0);
    Offset pt(SpeedPoint p, double v) => Offset(
      (p.t - t0) / span * size.width,
      size.height - (v / maxKbps).clamp(0.0, 1.0) * size.height,
    );
    Path line(double Function(SpeedPoint) sel) {
      final path = Path();
      for (int i = 0; i < data.length; i++) {
        final o = pt(data[i], sel(data[i]));
        if (i == 0) {
          path.moveTo(o.dx, o.dy);
        } else {
          path.lineTo(o.dx, o.dy);
        }
      }
      return path;
    }

    Path fill(double Function(SpeedPoint) sel, Color color) {
      final l = line(sel);
      final f = Path.from(l)
        ..lineTo(size.width, size.height)
        ..lineTo(0, size.height)
        ..close();
      canvas.drawPath(f, Paint()..color = color);
      canvas.drawPath(
        l,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round,
      );
      return f;
    }

    fill((p) => p.downKbps, YamabikoColors.green.withOpacity(0.55));
    fill((p) => p.upKbps, YamabikoColors.orange.withOpacity(0.45));
  }

  @override
  bool shouldRepaint(covariant _ChartPainter old) =>
      old.data.length != data.length;
}

/// The crescent-moon theme toggle that floats at the top-right.
class ThemeToggle extends StatelessWidget {
  const ThemeToggle({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppState.instance,
      builder: (context, _) {
        final dark = Theme.of(context).brightness == Brightness.dark;
        return IconButton(
          onPressed: () =>
              AppState.instance.setThemeMode(dark ? 'light' : 'dark'),
          icon: Icon(
            dark ? Icons.light_mode : Icons.dark_mode,
            color: YamabikoColors.green,
          ),
          tooltip: '切换主题',
        );
      },
    );
  }
}

/// The large "Yamabiko" title with the theme toggle beside it.
class PageHeader extends StatelessWidget {
  final String title;
  final Widget? trailing;
  const PageHeader({super.key, this.title = 'Yamabiko', this.trailing});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 8, 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                fontSize: 34,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.5,
              ),
            ),
          ),
          trailing ?? const ThemeToggle(),
        ],
      ),
    );
  }
}
