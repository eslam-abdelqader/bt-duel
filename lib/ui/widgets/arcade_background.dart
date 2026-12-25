import 'package:material_ui/material_ui.dart';

import '../../theme/app_theme.dart';

class ArcadeBackground extends StatelessWidget {
  const ArcadeBackground({
    super.key,
    required this.child,
    this.topAura = AppColors.p1,
    this.bottomAura = AppColors.p2,
  });

  final Widget child;
  final Color topAura;
  final Color bottomAura;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Container(color: AppColors.bgDeep),
        Positioned.fill(
          child: CustomPaint(
            painter: _GridAuraPainter(topAura: topAura, bottomAura: bottomAura),
          ),
        ),
        child,
      ],
    );
  }
}

class _GridAuraPainter extends CustomPainter {
  const _GridAuraPainter({required this.topAura, required this.bottomAura});

  final Color topAura;
  final Color bottomAura;

  @override
  void paint(Canvas canvas, Size size) {
    // Top-right radial glow
    final topPaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(0.85, -0.85),
        radius: 0.95,
        colors: [
          topAura.withValues(alpha: 0.16),
          Colors.transparent,
        ],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, topPaint);

    // Bottom-left radial glow
    final bottomPaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.85, 0.9),
        radius: 0.95,
        colors: [
          bottomAura.withValues(alpha: 0.15),
          Colors.transparent,
        ],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, bottomPaint);

    // Subtle geometric grid
    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.025)
      ..strokeWidth = 1;
    const step = 42.0;
    for (var x = 0.0; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (var y = 0.0; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _GridAuraPainter oldDelegate) =>
      oldDelegate.topAura != topAura || oldDelegate.bottomAura != bottomAura;
}
