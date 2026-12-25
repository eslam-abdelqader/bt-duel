import 'package:material_ui/material_ui.dart';

import '../../models/game_models.dart';
import '../../theme/app_theme.dart';

class CountdownOverlay extends StatelessWidget {
  const CountdownOverlay({
    super.key,
    required this.roundNumber,
    required this.game,
    required this.value,
  });

  final int roundNumber;
  final MiniGameType game;
  final int value;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.bgDeep.withValues(alpha: 0.92),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            decoration: BoxDecoration(
              color: game.accent.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: game.accent.withValues(alpha: 0.6)),
            ),
            child: Text(
              'الجولة $roundNumber • ${game.emoji} ${game.title}',
              style: TextStyle(
                color: game.accent,
                fontWeight: FontWeight.w800,
                fontSize: 15,
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            game.subtitle,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 36),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            transitionBuilder: (child, anim) => ScaleTransition(scale: anim, child: child),
            child: Container(
              key: ValueKey<int>(value),
              width: 136,
              height: 136,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: game.accent.withValues(alpha: 0.15),
                border: Border.all(color: game.accent, width: 4),
                boxShadow: [
                  BoxShadow(
                    color: game.accent.withValues(alpha: 0.4),
                    blurRadius: 28,
                    spreadRadius: 2,
                  ),
                ],
              ),
              child: Text(
                value > 0 ? '$value' : 'انطلق!',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: value > 0 ? 64 : 28,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
