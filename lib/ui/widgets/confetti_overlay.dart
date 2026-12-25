import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../theme/app_theme.dart';

class ConfettiOverlay extends StatefulWidget {
  const ConfettiOverlay({super.key, this.active = true});

  final bool active;

  @override
  State<ConfettiOverlay> createState() => _ConfettiOverlayState();
}

class _ConfettiOverlayState extends State<ConfettiOverlay> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final List<_Particle> _particles;

  @override
  void initState() {
    super.initState();
    final rng = Random(42);
    const palette = [
      AppColors.p1,
      AppColors.p2,
      AppColors.gold,
      AppColors.emerald,
      AppColors.violet,
    ];
    _particles = List.generate(55, (i) {
      return _Particle(
        x: rng.nextDouble(),
        yOffset: rng.nextDouble(),
        speed: 0.35 + rng.nextDouble() * 0.55,
        size: 5 + rng.nextDouble() * 7,
        swayAmp: 0.02 + rng.nextDouble() * 0.05,
        swayFreq: 2 + rng.nextDouble() * 3,
        angle: rng.nextDouble() * pi * 2,
        color: palette[i % palette.length],
      );
    });
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 4),
    );
    if (widget.active) _controller.repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.active) return const SizedBox.shrink();
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          return CustomPaint(
            painter: _ConfettiPainter(
              progress: _controller.value,
              particles: _particles,
            ),
            size: Size.infinite,
          );
        },
      ),
    );
  }
}

class _Particle {
  const _Particle({
    required this.x,
    required this.yOffset,
    required this.speed,
    required this.size,
    required this.swayAmp,
    required this.swayFreq,
    required this.angle,
    required this.color,
  });

  final double x;
  final double yOffset;
  final double speed;
  final double size;
  final double swayAmp;
  final double swayFreq;
  final double angle;
  final Color color;
}

class _ConfettiPainter extends CustomPainter {
  const _ConfettiPainter({required this.progress, required this.particles});

  final double progress;
  final List<_Particle> particles;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    for (final p in particles) {
      final t = (progress * p.speed + p.yOffset) % 1.0;
      final dx = (p.x + sin(t * pi * 2 * p.swayFreq) * p.swayAmp) * size.width;
      final dy = t * size.height;
      paint.color = p.color.withValues(alpha: (1 - t * 0.4).clamp(0.2, 0.95));
      canvas.save();
      canvas.translate(dx, dy);
      canvas.rotate(p.angle + progress * pi * 2);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset.zero, width: p.size, height: p.size * 0.55),
          const Radius.circular(2),
        ),
        paint,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _ConfettiPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
