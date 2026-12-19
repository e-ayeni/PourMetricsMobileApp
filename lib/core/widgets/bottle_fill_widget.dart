import 'package:flutter/material.dart';
import '../design/pm_colors.dart';

/// The brand's drop-gauge idea applied to a bottle: an outlined vessel, an
/// amber fill and three tick marks. The number is always printed next to it
/// by the caller; the picture is a glance aid, not the data.
class BottleFillWidget extends StatelessWidget {
  const BottleFillWidget({
    super.key,
    required this.fillPercent,
    this.width = 32,
    this.height = 72,
    this.isRetired = false,
    this.onInverse = false,
  });

  /// 0.0–1.0
  final double fillPercent;
  final double width;
  final double height;
  final bool isRetired;

  /// Drawn on the dark dock.
  final bool onInverse;

  @override
  Widget build(BuildContext context) {
    final c = context.pm;
    final fill = fillPercent.clamp(0.0, 1.0);
    return Semantics(
      label:
          isRetired ? 'Retired bottle' : '${(fill * 100).round()} percent full',
      child: SizedBox(
        width: width,
        height: height,
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: isRetired ? 0 : fill),
          duration: MediaQuery.maybeDisableAnimationsOf(context) == true
              ? Duration.zero
              : const Duration(milliseconds: 250),
          curve: Curves.easeOut,
          builder: (_, value, __) => CustomPaint(
            painter: _BottlePainter(
              fill: value,
              dashed: isRetired || fill <= 0,
              glass: onInverse ? c.surfaceInverse : c.surfaceSunken,
              liquid: c.action,
              line: onInverse
                  ? c.onInverse
                  : (isRetired || fill <= 0 ? c.inkMuted : c.ink),
            ),
          ),
        ),
      ),
    );
  }
}

/// The design system name for [BottleFillWidget].
typedef BottleLevel = BottleFillWidget;

class _BottlePainter extends CustomPainter {
  _BottlePainter({
    required this.fill,
    required this.dashed,
    required this.glass,
    required this.liquid,
    required this.line,
  });

  final double fill;
  final bool dashed;
  final Color glass;
  final Color liquid;
  final Color line;

  /// The same silhouette as the design system (44 × 112 viewBox).
  Path _shape(Size s) {
    final sx = s.width / 44, sy = s.height / 112;
    Offset p(double x, double y) => Offset(x * sx, y * sy);
    return Path()
      ..moveTo(p(16, 2).dx, p(16, 2).dy)
      ..lineTo(p(28, 2).dx, p(28, 2).dy)
      ..lineTo(p(28, 20).dx, p(28, 20).dy)
      ..cubicTo(p(28, 26).dx, p(28, 26).dy, p(38, 28).dx, p(38, 28).dy,
          p(38, 38).dx, p(38, 38).dy)
      ..lineTo(p(38, 102).dx, p(38, 102).dy)
      ..quadraticBezierTo(
          p(38, 110).dx, p(38, 110).dy, p(30, 110).dx, p(30, 110).dy)
      ..lineTo(p(14, 110).dx, p(14, 110).dy)
      ..quadraticBezierTo(
          p(6, 110).dx, p(6, 110).dy, p(6, 102).dx, p(6, 102).dy)
      ..lineTo(p(6, 38).dx, p(6, 38).dy)
      ..cubicTo(p(6, 28).dx, p(6, 28).dy, p(16, 26).dx, p(16, 26).dy,
          p(16, 20).dx, p(16, 20).dy)
      ..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final shape = _shape(size);
    canvas.drawPath(shape, Paint()..color = glass);
    if (fill > 0) {
      final sy = size.height / 112;
      final top = (30 + 74 * (1 - fill)) * sy;
      canvas.save();
      canvas.clipPath(shape);
      canvas.drawRect(Rect.fromLTRB(0, top, size.width, size.height),
          Paint()..color = liquid);
      canvas.restore();
    }
    final stroke = Paint()
      ..color = line
      ..style = PaintingStyle.stroke
      ..strokeWidth = (size.width / 22).clamp(1.2, 2.5)
      ..strokeJoin = StrokeJoin.round;
    if (dashed) {
      for (final m in shape.computeMetrics()) {
        var d = 0.0;
        while (d < m.length) {
          canvas.drawPath(m.extractPath(d, d + 4), stroke);
          d += 7;
        }
      }
    } else {
      canvas.drawPath(shape, stroke);
    }
    final tick = Paint()
      ..color = line
      ..strokeWidth = stroke.strokeWidth * 0.75
      ..strokeCap = StrokeCap.round;
    final sx = size.width / 44, sy = size.height / 112;
    for (final (y, len) in [(50.0, 6.0), (68.0, 4.0), (86.0, 6.0)]) {
      canvas.drawLine(
          Offset(10 * sx, y * sy), Offset((10 + len) * sx, y * sy), tick);
    }
  }

  @override
  bool shouldRepaint(_BottlePainter old) =>
      old.fill != fill ||
      old.dashed != dashed ||
      old.glass != glass ||
      old.liquid != liquid ||
      old.line != line;
}
