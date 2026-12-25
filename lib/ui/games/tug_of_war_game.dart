import 'package:material_ui/material_ui.dart';

import '../../models/game_models.dart';
import '../../services/match_controller.dart';
import '../../theme/app_theme.dart';

class TugOfWarGame extends StatelessWidget {
  const TugOfWarGame({super.key, required this.controller});

  final MatchController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    if (c.playMode == PlayMode.sameDevice) {
      return Column(
        children: [
          Expanded(
            flex: 3,
            child: Transform.rotate(
              angle: 3.14159265,
              child: _PullButton(
                label: c.guestDisplayName,
                color: AppColors.p2,
                surge: c.tugSurgeActive,
                onTap: () => c.pullTug(MatchSide.guest),
              ),
            ),
          ),
          _RopeArena(controller: c),
          Expanded(
            flex: 3,
            child: _PullButton(
              label: c.hostDisplayName,
              color: AppColors.p1,
              surge: c.tugSurgeActive,
              onTap: () => c.pullTug(MatchSide.host),
            ),
          ),
        ],
      );
    }

    final mySide = c.mySide;
    final myColor = mySide == MatchSide.host ? AppColors.p1 : AppColors.p2;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _BadgePill(
                text: '⏱ ${c.tugSecondsLeft.toStringAsFixed(1)}s',
                color: c.tugSecondsLeft <= 5 ? AppColors.danger : AppColors.textPrimary,
              ),
              if (c.tugSurgeActive)
                const _BadgePill(
                  text: '🔥 مضاعفة ×2!',
                  color: AppColors.gold,
                  filled: true,
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _RopeArena(controller: c),
        const SizedBox(height: 20),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
            child: _PullButton(
              label: c.tugSurgeActive ? 'اسحب الآن ×2!!' : 'اضغط بسرعة لشد الحبل!',
              color: myColor,
              surge: c.tugSurgeActive,
              rounded: true,
              onTap: () => c.pullTug(mySide),
            ),
          ),
        ),
      ],
    );
  }
}

class _BadgePill extends StatelessWidget {
  const _BadgePill({required this.text, required this.color, this.filled = false});

  final String text;
  final Color color;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
        color: filled ? color : color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: filled ? AppColors.bgDeep : color,
          fontWeight: FontWeight.w900,
          fontSize: 14,
        ),
      ),
    );
  }
}

class _RopeArena extends StatelessWidget {
  const _RopeArena({required this.controller});

  final MatchController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    // Normalized 0..1 where 0 = Host wins (cyan), 1 = Guest wins (coral), 0.5 = center
    final normalized = ((c.tugPosition + 100) / 200).clamp(0.0, 1.0);

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      decoration: BoxDecoration(
        color: AppColors.bgCard,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: c.tugSurgeActive ? AppColors.gold : AppColors.borderSubtle,
          width: c.tugSurgeActive ? 2.2 : 1.2,
        ),
        boxShadow: c.tugSurgeActive
            ? [BoxShadow(color: AppColors.gold.withValues(alpha: 0.25), blurRadius: 18)]
            : const [],
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  c.hostDisplayName,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: AppColors.p1, fontWeight: FontWeight.w800, fontSize: 13),
                ),
              ),
              Text(
                '${c.tugSecondsLeft.toStringAsFixed(0)}s',
                style: TextStyle(
                  color: c.tugSurgeActive ? AppColors.gold : AppColors.textSecondary,
                  fontWeight: FontWeight.w900,
                  fontSize: 13,
                ),
              ),
              Flexible(
                child: Text(
                  c.guestDisplayName,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: AppColors.p2, fontWeight: FontWeight.w800, fontSize: 13),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Directionality(
            textDirection: TextDirection.ltr,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final w = constraints.maxWidth;
                final knotX = (w - 30) * normalized;
                return SizedBox(
                  height: 46,
                  child: Stack(
                    alignment: Alignment.centerLeft,
                    children: [
                      // Split colored bar
                      ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: SizedBox(
                          height: 20,
                          width: w,
                          child: Row(
                            children: [
                              Expanded(
                                flex: ((normalized * 1000).round()).clamp(1, 999),
                                child: Container(color: AppColors.p1.withValues(alpha: 0.32)),
                              ),
                              Expanded(
                                flex: (((1 - normalized) * 1000).round()).clamp(1, 999),
                                child: Container(color: AppColors.p2.withValues(alpha: 0.32)),
                              ),
                            ],
                          ),
                        ),
                      ),
                      // Center marker
                      Positioned(
                        left: w / 2 - 1.5,
                        child: Container(
                          width: 3,
                          height: 36,
                          color: Colors.white.withValues(alpha: 0.4),
                        ),
                      ),
                      // Rope knot
                      AnimatedPositioned(
                        duration: const Duration(milliseconds: 65),
                        left: knotX,
                        child: Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: c.tugSurgeActive ? AppColors.gold : Colors.white,
                            border: Border.all(
                              color: normalized < 0.5 ? AppColors.p1 : AppColors.p2,
                              width: 4,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: (c.tugSurgeActive
                                        ? AppColors.gold
                                        : (normalized < 0.5 ? AppColors.p1 : AppColors.p2))
                                    .withValues(alpha: 0.7),
                                blurRadius: 14,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _PullButton extends StatefulWidget {
  const _PullButton({
    required this.label,
    required this.color,
    required this.surge,
    required this.onTap,
    this.rounded = false,
  });

  final String label;
  final Color color;
  final bool surge;
  final VoidCallback onTap;
  final bool rounded;

  @override
  State<_PullButton> createState() => _PullButtonState();
}

class _PullButtonState extends State<_PullButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final activeColor = widget.surge ? AppColors.gold : widget.color;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) {
        setState(() => _down = true);
        widget.onTap();
      },
      onTapUp: (_) => setState(() => _down = false),
      onTapCancel: () => setState(() => _down = false),
      child: AnimatedScale(
        scale: _down ? 0.97 : 1.0,
        duration: const Duration(milliseconds: 55),
        child: Container(
          width: double.infinity,
          decoration: BoxDecoration(
            borderRadius: widget.rounded ? BorderRadius.circular(28) : BorderRadius.zero,
            gradient: RadialGradient(
              radius: 0.95,
              colors: [
                activeColor.withValues(alpha: _down ? 0.65 : 0.42),
                activeColor.withValues(alpha: 0.14),
              ],
            ),
            border: Border.all(
              color: activeColor,
              width: widget.surge ? 3.5 : 2,
            ),
            boxShadow: [
              BoxShadow(
                color: activeColor.withValues(alpha: _down ? 0.45 : 0.2),
                blurRadius: 24,
              ),
            ],
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                widget.surge ? Icons.local_fire_department_rounded : Icons.touch_app_rounded,
                size: 56,
                color: Colors.white,
              ),
              const SizedBox(height: 12),
              Text(
                widget.label,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                ),
              ),
              if (widget.surge)
                const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text(
                    'كل ضغطة تساوي ضربتين!',
                    style: TextStyle(color: AppColors.gold, fontWeight: FontWeight.w800),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
