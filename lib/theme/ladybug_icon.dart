import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Reusable Vector Ladybug Icon Widget
class LadybugIconWidget extends StatelessWidget {
  final double size;
  final bool showGlow;

  const LadybugIconWidget({
    super.key,
    this.size = 64.0,
    this.showGlow = true,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: showGlow
          ? BoxDecoration(
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFFE5392B).withValues(alpha: 0.4),
                  blurRadius: size * 0.35,
                  spreadRadius: size * 0.05,
                ),
              ],
            )
          : null,
      child: CustomPaint(
        size: Size(size, size),
        painter: _LadybugVectorPainter(),
      ),
    );
  }
}

class _LadybugVectorPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final double cx = size.width / 2;
    final double cy = size.height / 2;
    final double radius = size.width * 0.42;

    // 1. Black Legs / Legs Shadow
    final Paint legPaint = Paint()
      ..color = const Color(0xFF15151A)
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.05
      ..strokeCap = StrokeCap.round;

    final double legLength = radius * 0.45;
    for (int i = -1; i <= 1; i++) {
      final double angleLeft = math.pi + (i * 0.4);
      final double angleRight = 0.0 - (i * 0.4);

      final Offset startLeft = Offset(cx - radius * 0.7, cy + (i * radius * 0.4));
      final Offset endLeft = startLeft + Offset(math.cos(angleLeft) * legLength, math.sin(angleLeft) * legLength);
      canvas.drawLine(startLeft, endLeft, legPaint);

      final Offset startRight = Offset(cx + radius * 0.7, cy + (i * radius * 0.4));
      final Offset endRight = startRight + Offset(math.cos(angleRight) * legLength, math.sin(angleRight) * legLength);
      canvas.drawLine(startRight, endRight, legPaint);
    }

    // 2. Black Head
    final Paint headPaint = Paint()..color = const Color(0xFF15151A);
    final Offset headCenter = Offset(cx, cy - radius * 0.65);
    canvas.drawCircle(headCenter, radius * 0.38, headPaint);

    // Antennae
    final Paint antennaPaint = Paint()
      ..color = const Color(0xFF15151A)
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.04
      ..strokeCap = StrokeCap.round;

    final Offset antLeftStart = headCenter + Offset(-radius * 0.15, -radius * 0.2);
    final Offset antLeftEnd = antLeftStart + Offset(-radius * 0.25, -radius * 0.35);
    canvas.drawLine(antLeftStart, antLeftEnd, antennaPaint);
    canvas.drawCircle(antLeftEnd, size.width * 0.03, headPaint);

    final Offset antRightStart = headCenter + Offset(radius * 0.15, -radius * 0.2);
    final Offset antRightEnd = antRightStart + Offset(radius * 0.25, -radius * 0.35);
    canvas.drawLine(antRightStart, antRightEnd, antennaPaint);
    canvas.drawCircle(antRightEnd, size.width * 0.03, headPaint);

    // White Eye Dots
    final Paint eyePaint = Paint()..color = Colors.white;
    canvas.drawCircle(headCenter + Offset(-radius * 0.16, -radius * 0.15), size.width * 0.035, eyePaint);
    canvas.drawCircle(headCenter + Offset(radius * 0.16, -radius * 0.15), size.width * 0.035, eyePaint);

    // 3. Shiny Red Wing Shell
    final Rect shellRect = Rect.fromCircle(center: Offset(cx, cy + radius * 0.1), radius: radius * 0.85);
    final Gradient shellGradient = RadialGradient(
      center: const Alignment(-0.3, -0.4),
      radius: 0.85,
      colors: const [
        Color(0xFFFF5247), // Top specular highlight
        Color(0xFFE5392B), // Main red
        Color(0xFFB71C1C), // Deep shadow edge
      ],
      stops: const [0.0, 0.6, 1.0],
    );

    final Paint shellPaint = Paint()
      ..shader = shellGradient.createShader(shellRect)
      ..style = PaintingStyle.fill;

    canvas.drawCircle(Offset(cx, cy + radius * 0.1), radius * 0.85, shellPaint);

    // Center Divide Line
    final Paint dividePaint = Paint()
      ..color = const Color(0xFF15151A)
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.045;

    canvas.drawLine(
      Offset(cx, cy - radius * 0.75),
      Offset(cx, cy + radius * 0.95),
      dividePaint,
    );

    // Black Spots on Wings (3 per side)
    final Paint spotPaint = Paint()..color = const Color(0xFF15151A);
    final double spotR = radius * 0.16;

    // Left Wing Spots
    canvas.drawCircle(Offset(cx - radius * 0.42, cy - radius * 0.25), spotR, spotPaint);
    canvas.drawCircle(Offset(cx - radius * 0.52, cy + radius * 0.2), spotR, spotPaint);
    canvas.drawCircle(Offset(cx - radius * 0.22, cy + radius * 0.55), spotR * 0.85, spotPaint);

    // Right Wing Spots
    canvas.drawCircle(Offset(cx + radius * 0.42, cy - radius * 0.25), spotR, spotPaint);
    canvas.drawCircle(Offset(cx + radius * 0.52, cy + radius * 0.2), spotR, spotPaint);
    canvas.drawCircle(Offset(cx + radius * 0.22, cy + radius * 0.55), spotR * 0.85, spotPaint);

    // Top Gloss Arc Highlight
    final Path glossPath = Path();
    glossPath.addArc(
      Rect.fromCircle(center: Offset(cx, cy + radius * 0.1), radius: radius * 0.75),
      math.pi * 1.1,
      math.pi * 0.8,
    );

    final Paint glossPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.35)
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.08
      ..strokeCap = StrokeCap.round;

    canvas.drawPath(glossPath, glossPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
