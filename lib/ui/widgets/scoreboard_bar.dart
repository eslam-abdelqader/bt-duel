import 'package:material_ui/material_ui.dart';

import '../../models/game_models.dart';
import '../../services/match_controller.dart';
import '../../theme/app_theme.dart';

class ScoreboardBar extends StatelessWidget {
  const ScoreboardBar({
    super.key,
    required this.controller,
    required this.onExit,
  });

  final MatchController controller;
  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.bgSurface.withValues(alpha: 0.92),
        border: const Border(bottom: BorderSide(color: AppColors.borderSubtle)),
      ),
      child: Row(
        children: [
          IconButton(
            onPressed: onExit,
            icon: const Icon(Icons.close_rounded, color: AppColors.textSecondary),
            visualDensity: VisualDensity.compact,
            tooltip: 'خروج',
          ),
          Expanded(
            child: _PlayerScoreChip(
              name: c.hostDisplayName,
              score: c.hostScore,
              targetWins: c.targetWins,
              color: AppColors.p1,
              alignStart: true,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${c.currentGame.emoji} ${c.currentGame.shortTitle}',
                  style: TextStyle(
                    color: c.currentGame.accent,
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                  ),
                ),
                if (c.playMode == PlayMode.bluetooth && c.pingMs != null)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.bluetooth_connected, size: 11, color: AppColors.emerald),
                      const SizedBox(width: 2),
                      Text(
                        '${c.pingMs} ms',
                        style: const TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          Expanded(
            child: _PlayerScoreChip(
              name: c.guestDisplayName,
              score: c.guestScore,
              targetWins: c.targetWins,
              color: AppColors.p2,
              alignStart: false,
            ),
          ),
        ],
      ),
    );
  }
}

class _PlayerScoreChip extends StatelessWidget {
  const _PlayerScoreChip({
    required this.name,
    required this.score,
    required this.targetWins,
    required this.color,
    required this.alignStart,
  });

  final String name;
  final int score;
  final int targetWins;
  final Color color;
  final bool alignStart;

  @override
  Widget build(BuildContext context) {
    final dots = List.generate(targetWins, (idx) {
      final filled = idx < score;
      return Container(
        width: 8,
        height: 8,
        margin: const EdgeInsets.symmetric(horizontal: 1.5),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: filled ? color : Colors.white.withValues(alpha: 0.12),
          boxShadow: filled
              ? [BoxShadow(color: color.withValues(alpha: 0.7), blurRadius: 5)]
              : const [],
        ),
      );
    });

    return Column(
      crossAxisAlignment: alignStart ? CrossAxisAlignment.start : CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: color,
            fontSize: 12,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 3),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: alignStart ? dots : dots.reversed.toList(),
        ),
      ],
    );
  }
}
