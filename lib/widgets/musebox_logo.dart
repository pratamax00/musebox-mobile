import 'package:flutter/material.dart';

/// Custom geometric MuseBox logo mark (Hex-Box + M Prism + Live Emerald Node).
class MuseBoxLogo extends StatelessWidget {
  final double size;
  final double borderRadius;

  const MuseBoxLogo({
    super.key,
    this.size = 44,
    this.borderRadius = 12,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF141414) : const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(
          color: isDark ? const Color(0xFF262626) : const Color(0xFF1E293B),
          width: 1,
        ),
      ),
      child: CustomPaint(
        painter: _MuseBoxLogoPainter(),
      ),
    );
  }
}

class _MuseBoxLogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 72.0;
    final sy = size.height / 72.0;

    // Outer hexagonal box wireframe
    final hexPaint = Paint()
      ..color = const Color(0xFF4A4A4A)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4 * sx
      ..strokeJoin = StrokeJoin.miter;

    final hex = Path()
      ..moveTo(39 * sx, 17 * sy)
      ..lineTo(58 * sx, 27 * sy)
      ..lineTo(58 * sx, 49 * sy)
      ..lineTo(39 * sx, 59 * sy)
      ..lineTo(20 * sx, 49 * sy)
      ..lineTo(20 * sx, 27 * sy)
      ..close();
    canvas.drawPath(hex, hexPaint);

    // Inner bold white geometric M prism (matching Adit's live alignment)
    final mPaint = Paint()
      ..color = const Color(0xFFFFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.4 * sx
      ..strokeCap = StrokeCap.square
      ..strokeJoin = StrokeJoin.miter;

    final mPath = Path()
      ..moveTo(29 * sx, 56 * sy)
      ..lineTo(29 * sx, 34 * sy)
      ..lineTo(42 * sx, 45 * sy)
      ..lineTo(55 * sx, 34 * sy)
      ..lineTo(55 * sx, 56 * sy);
    canvas.drawPath(mPath, mPaint);

    // Emerald live node dot perched at top vertex
    final dotPaint = Paint()
      ..color = const Color(0xFF22C55E)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(Offset(39 * sx, 16.5 * sy), 4.0 * sx, dotPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
