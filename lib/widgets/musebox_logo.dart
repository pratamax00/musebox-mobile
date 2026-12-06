import 'package:flutter/material.dart';

/// Flagship solid geometric folded 3D M-ribbon monogram for MuseBox.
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
        color: const Color(0xFF0D0D0D),
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(
          color: isDark ? const Color(0xFF2A2A2A) : const Color(0xFF1E293B),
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

    final whitePaint = Paint()..color = const Color(0xFFFFFFFF);
    final midPaint = Paint()..color = const Color(0xFFA3A3A3);
    final lightPaint = Paint()..color = const Color(0xFFE5E5E5);

    // Left vertical isometric pillar
    final leftPillar = Path()
      ..moveTo(15 * sx, 23 * sy)
      ..lineTo(25 * sx, 17 * sy)
      ..lineTo(25 * sx, 49 * sy)
      ..lineTo(15 * sx, 55 * sy)
      ..close();
    canvas.drawPath(leftPillar, whitePaint);

    // Right vertical isometric pillar
    final rightPillar = Path()
      ..moveTo(47 * sx, 17 * sy)
      ..lineTo(57 * sx, 23 * sy)
      ..lineTo(57 * sx, 55 * sy)
      ..lineTo(47 * sx, 49 * sy)
      ..close();
    canvas.drawPath(rightPillar, whitePaint);

    // Left folded diagonal ribbon (shadow facet)
    final leftRibbon = Path()
      ..moveTo(22 * sx, 18 * sy)
      ..lineTo(36 * sx, 32 * sy)
      ..lineTo(36 * sx, 42 * sy)
      ..lineTo(22 * sx, 28 * sy)
      ..close();
    canvas.drawPath(leftRibbon, midPaint);

    // Right folded diagonal ribbon (lit facet)
    final rightRibbon = Path()
      ..moveTo(50 * sx, 18 * sy)
      ..lineTo(50 * sx, 28 * sy)
      ..lineTo(36 * sx, 42 * sy)
      ..lineTo(36 * sx, 32 * sy)
      ..close();
    canvas.drawPath(rightRibbon, lightPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
