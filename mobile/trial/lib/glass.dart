// Yamabiko Android client — liquid glass materials.
//
// The look follows iOS 26's Liquid Glass: frosted surfaces that let the page
// colour show through, a bright 1 px rim on the lit side, a soft sheen along
// the top edge, and a lens that travels between segments with a spring.
// (After bilalgursen/liquid-glass — the same ideas, rebuilt in Flutter.)

import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'design.dart';
import 'theme.dart';

/// Blur sigma behind every frosted surface.
const double kGlassBlur = 18;

/// The page's backdrop behind the glass: a soft vertical wash with two
/// accent-tinted glows, so the frosted surfaces have colour to bend.
class GlassBackdrop extends StatelessWidget {
  final Widget child;
  const GlassBackdrop({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Design.instance,
      builder: (context, _) {
        final t = Design.instance.tokens;
        final dark = Theme.of(context).brightness == Brightness.dark;
        final accent = YamabikoColors.green;
        if (!t.glass) {
          // Flat: one calm tone behind white cards, no glows to bend.
          return ColoredBox(
            color: dark ? YamabikoColors.fieldDark : YamabikoColors.field,
            child: child,
          );
        }
        return Stack(
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: dark
                        ? const [Color(0xFF12141A), Color(0xFF0B0D11)]
                        : const [Color(0xFFF7F8FC), Color(0xFFE9EBF2)],
                  ),
                ),
              ),
            ),
            Positioned(
              top: -140,
              right: -90,
              child: _Glow(
                color: accent.withValues(alpha: dark ? 0.30 : 0.20),
                size: 340,
              ),
            ),
            Positioned(
              top: 200,
              left: -130,
              child: _Glow(
                color: accent.withValues(alpha: dark ? 0.18 : 0.10),
                size: 300,
              ),
            ),
            Positioned.fill(child: child),
          ],
        );
      },
    );
  }
}

class _Glow extends StatelessWidget {
  final Color color;
  final double size;
  const _Glow({required this.color, required this.size});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(colors: [color, color.withValues(alpha: 0)]),
        ),
      ),
    );
  }
}

/// A frosted glass surface: backdrop blur, translucent tint, a 1 px gradient
/// rim (bright top-left, dim bottom-right) and a soft drop shadow.
class GlassSurface extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final double radius;

  /// When set, the glass is tinted with this colour (accent glass) instead of
  /// the neutral white / near-black body.
  final Color? tint;

  const GlassSurface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.margin = const EdgeInsets.fromLTRB(16, 7, 16, 7),
    this.radius = 22,
    this.tint,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Design.instance,
      builder: (context, _) {
        final t = Design.instance.tokens;
        final dark = Theme.of(context).brightness == Brightness.dark;
        final rr = radius * t.radius;
        final r = BorderRadius.circular(rr);
        // The soft two-layer lift of the reference cards: a tight contact
        // shadow and a wide, quiet one — never a hard drop shadow.
        final shadow = t.shadow <= 0
            ? const <BoxShadow>[]
            : dark
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.50 * t.shadow),
                  offset: const Offset(0, 1),
                  blurRadius: 1,
                ),
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.55 * t.shadow),
                  offset: const Offset(0, 10),
                  blurRadius: 23,
                  spreadRadius: -4,
                ),
              ]
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.05 * t.shadow),
                  offset: const Offset(0, 1),
                  blurRadius: 1,
                ),
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.05 * t.shadow),
                  offset: const Offset(0, 2),
                  blurRadius: 4.3,
                ),
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.09 * t.shadow),
                  offset: const Offset(0, 12),
                  blurRadius: 27,
                  spreadRadius: -6,
                ),
              ];
        if (!t.glass) {
          // Flat surface: tone alone separates the card from the page. The
          // body is a Material so ListTiles inside keep their ink on it.
          return Padding(
            padding: margin,
            child: DecoratedBox(
              decoration: BoxDecoration(borderRadius: r, boxShadow: shadow),
              child: Material(
                color: tint ?? (dark ? YamabikoColors.cardDark : Colors.white),
                borderRadius: r,
                clipBehavior: Clip.antiAlias,
                child: Container(
                  padding: padding,
                  decoration: BoxDecoration(
                    borderRadius: r,
                    border: dark
                        ? Border.all(color: const Color(0x14FFFFFF), width: 1)
                        : null,
                  ),
                  child: child,
                ),
              ),
            ),
          );
        }
        final fill =
            tint ?? (dark ? const Color(0xB31A1D24) : const Color(0xB8FFFFFF));
        return Container(
          margin: margin,
          decoration: BoxDecoration(borderRadius: r, boxShadow: shadow),
          child: ClipRRect(
            borderRadius: r,
            child: BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: t.blur, sigmaY: t.blur),
              child: CustomPaint(
                foregroundPainter: GlassRimPainter(dark: dark, radius: rr),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: r,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        fill,
                        dark
                            ? const Color(0x99181B21)
                            : const Color(0x99F7F8FC),
                      ],
                    ),
                  ),
                  child: Padding(padding: padding, child: child),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The 1 px rim and top sheen of a glass surface, drawn over its child.
class GlassRimPainter extends CustomPainter {
  final bool dark;
  final double radius;
  const GlassRimPainter({required this.dark, required this.radius});

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rr = RRect.fromRectAndRadius(
      rect.deflate(0.5),
      Radius.circular(radius - 0.5),
    );
    final hi = dark ? const Color(0x4DFFFFFF) : const Color(0xE6FFFFFF);
    final lo = dark ? const Color(0x14FFFFFF) : const Color(0x33FFFFFF);
    final rim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [hi, lo],
      ).createShader(rect);
    canvas.drawRRect(rr, rim);

    // The lit top edge: a white band that fades out a third of the way down.
    final sheen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          dark ? const Color(0x33FFFFFF) : const Color(0xFFFFFFFF),
          const Color(0x00FFFFFF),
        ],
        stops: const [0.0, 0.38],
      ).createShader(rect);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect.deflate(1.2), Radius.circular(radius - 1.2)),
      sheen,
    );
  }

  @override
  bool shouldRepaint(GlassRimPainter old) =>
      old.dark != dark || old.radius != radius;
}

/// The glass lens that slides over the selected segment of a segmented
/// control (GlassTabs' travelling lens, in miniature).
class GlassLens extends StatelessWidget {
  final BorderRadius radius;
  const GlassLens({
    super.key,
    this.radius = const BorderRadius.all(Radius.circular(11)),
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: dark
              ? const [Color(0x59FFFFFF), Color(0x14FFFFFF)]
              : const [Colors.white, Color(0xFFEDEFF4)],
        ),
        border: Border.all(
          color: dark ? const Color(0x33FFFFFF) : const Color(0xFFFFFFFF),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: dark ? const Color(0x55000000) : const Color(0x24000000),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
          BoxShadow(
            color: const Color(0x0FFFFFFF),
            blurRadius: 0.5,
            offset: const Offset(0, -1),
          ),
        ],
      ),
    );
  }
}

/// A press that swells: the child grows a little under the finger and springs
/// back on release (the kit's GlassButton).
class Swell extends StatefulWidget {
  final Widget child;
  final double scale;
  const Swell({super.key, required this.child, this.scale = 1.035});

  @override
  State<Swell> createState() => _SwellState();
}

class _SwellState extends State<Swell> {
  bool _down = false;

  void _set(bool v) {
    if (_down == v) return;
    setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => _set(true),
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: AnimatedScale(
        scale: _down ? widget.scale : 1.0,
        duration: Duration(milliseconds: _down ? 90 : 260),
        curve: _down ? Curves.easeOut : Curves.easeOutBack,
        child: widget.child,
      ),
    );
  }
}
