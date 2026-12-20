import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'ladybug_colors.dart';

/// Reusable Background Widget with Polka Dots & Faint Red Curves
class LadybugBackground extends StatelessWidget {
  final Widget child;

  const LadybugBackground({
    super.key,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            LadybugColors.bgGradientStart,
            LadybugColors.bgGradientEnd,
          ],
        ),
      ),
      child: CustomPaint(
        painter: _LadybugBackgroundPatternPainter(),
        child: child,
      ),
    );
  }
}

class _LadybugBackgroundPatternPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final double spacing = 48.0;
    final double dotRadius = 14.0;

    final Paint dotPaint = Paint()
      ..color = LadybugColors.polkaDot
      ..style = PaintingStyle.fill;

    // 1. Polka Dot Grid
    int col = 0;
    for (double x = 0; x < size.width + spacing; x += spacing) {
      final double offset = (col % 2 == 1) ? spacing / 2 : 0;
      for (double y = 0; y < size.height + spacing; y += spacing) {
        canvas.drawCircle(Offset(x, y + offset), dotRadius, dotPaint);
      }
      col++;
    }

    // 2. Faint Red Curved Arc Lines
    final Paint redCurvePaint = Paint()
      ..color = LadybugColors.faintRedCurve.withValues(alpha: 0.12)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;

    // Top-Right Outer Arc
    final Path topRightArc1 = Path();
    topRightArc1.addArc(
      Rect.fromCircle(center: Offset(size.width * 1.1, size.height * 0.15), radius: size.width * 0.65),
      math.pi * 0.8,
      math.pi * 0.9,
    );
    canvas.drawPath(topRightArc1, redCurvePaint);

    final Path topRightArc2 = Path();
    topRightArc2.addArc(
      Rect.fromCircle(center: Offset(size.width * 1.1, size.height * 0.15), radius: size.width * 0.85),
      math.pi * 0.8,
      math.pi * 0.9,
    );
    canvas.drawPath(topRightArc2, redCurvePaint);

    // Bottom-Left Outer Arc
    final Path bottomLeftArc1 = Path();
    bottomLeftArc1.addArc(
      Rect.fromCircle(center: Offset(-size.width * 0.2, size.height * 0.85), radius: size.width * 0.7),
      -math.pi * 0.3,
      math.pi * 0.8,
    );
    canvas.drawPath(bottomLeftArc1, redCurvePaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
