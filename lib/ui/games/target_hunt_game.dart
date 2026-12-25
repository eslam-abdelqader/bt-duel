import 'package:material_ui/material_ui.dart';

import '../../models/game_models.dart';
import '../../services/match_controller.dart';
import '../../theme/app_theme.dart';

class TargetHuntGame extends StatelessWidget {
  const TargetHuntGame({super.key, required this.controller});

  final MatchController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    if (c.targetSpawns.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (c.playMode == PlayMode.sameDevice) {
      return Column(
        children: [
          Expanded(
            child: Transform.rotate(
              angle: 3.14159265,
              child: _TargetGridPanel(controller: c, side: MatchSide.guest, compact: true),
            ),
          ),
          Container(
            height: 30,
            width: double.infinity,
            color: AppColors.bgSurface,
            alignment: Alignment.center,
            child: Text(
              '⏱ ${c.targetSecondsLeft}s • 🎯 +1  ⭐ +2  💣 -1',
              style: TextStyle(
                color: c.targetSecondsLeft <= 5 ? AppColors.danger : AppColors.gold,
                fontWeight: FontWeight.w900,
                fontSize: 12,
              ),
            ),
          ),
          Expanded(
            child: _TargetGridPanel(controller: c, side: MatchSide.host, compact: true),
          ),
        ],
      );
    }

    return _TargetGridPanel(controller: c, side: c.mySide, compact: false);
  }
}

class _TargetGridPanel extends StatelessWidget {
  const _TargetGridPanel({
    required this.controller,
    required this.side,
    required this.compact,
  });

  final MatchController controller;
  final MatchSide side;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final isHostSide = side == MatchSide.host;
    final accent = isHostSide ? AppColors.p1 : AppColors.p2;
    final myScore = isHostSide ? c.hostTargetScore : c.guestTargetScore;
    final oppScore = isHostSide ? c.guestTargetScore : c.hostTargetScore;
    final idx = isHostSide ? c.hostTargetIdx : c.guestTargetIdx;
    final badFlash = isHostSide ? c.hostTargetFlashBad : c.guestTargetFlashBad;
    final spawn = c.targetSpawns[idx % c.targetSpawns.length];
    final isBomb = spawn.kind == TargetKind.bomb;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      color: badFlash ? AppColors.danger.withValues(alpha: 0.2) : Colors.transparent,
      padding: EdgeInsets.symmetric(horizontal: 14, vertical: compact ? 8 : 16),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '${isHostSide ? c.hostDisplayName : c.guestDisplayName}: $myScore/${MatchController.targetGoalScore}',
                style: TextStyle(color: accent, fontWeight: FontWeight.w800, fontSize: 12),
              ),
              if (!compact)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  decoration: BoxDecoration(
                    color: (c.targetSecondsLeft <= 5 ? AppColors.danger : const Color(0xFFFF7043))
                        .withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: c.targetSecondsLeft <= 5 ? AppColors.danger : const Color(0xFFFF7043),
                    ),
                  ),
                  child: Text(
                    '⏱ ${c.targetSecondsLeft}s',
                    style: TextStyle(
                      color: c.targetSecondsLeft <= 5 ? AppColors.danger : const Color(0xFFFF7043),
                      fontWeight: FontWeight.w900,
                      fontSize: 13,
                    ),
                  ),
                ),
              Text(
                'الخصم: $oppScore/${MatchController.targetGoalScore}',
                style: const TextStyle(color: AppColors.textSecondary, fontWeight: FontWeight.w700, fontSize: 12),
              ),
            ],
          ),
          SizedBox(height: compact ? 6 : 12),
          Expanded(
            child: GridView.builder(
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 4,
                mainAxisSpacing: compact ? 6 : 10,
                crossAxisSpacing: compact ? 6 : 10,
                childAspectRatio: compact ? 1.4 : 0.95,
              ),
              itemCount: 12,
              itemBuilder: (context, cell) {
                final active = cell == spawn.cell;
                final bg = !active
                    ? AppColors.bgCard
                    : switch (spawn.kind) {
                        TargetKind.normal => AppColors.emerald.withValues(alpha: 0.3),
                        TargetKind.star => AppColors.gold.withValues(alpha: 0.35),
                        TargetKind.bomb => AppColors.danger.withValues(alpha: 0.35),
                      };
                final border = !active
                    ? AppColors.borderSubtle
                    : switch (spawn.kind) {
                        TargetKind.normal => AppColors.emerald,
                        TargetKind.star => AppColors.gold,
                        TargetKind.bomb => AppColors.danger,
                      };
                final emoji = !active
                    ? ''
                    : switch (spawn.kind) {
                        TargetKind.normal => '🎯',
                        TargetKind.star => '⭐',
                        TargetKind.bomb => '💣',
                      };
                return GestureDetector(
                  onTap: active ? () => c.tapTargetCell(side, cell) : null,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 90),
                    decoration: BoxDecoration(
                      color: bg,
                      borderRadius: BorderRadius.circular(compact ? 12 : 18),
                      border: Border.all(color: border, width: active ? 2.5 : 1),
                      boxShadow: active
                          ? [BoxShadow(color: border.withValues(alpha: 0.45), blurRadius: 16)]
                          : const [],
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      emoji,
                      style: TextStyle(fontSize: compact ? 22 : 34),
                    ),
                  ),
                );
              },
            ),
          ),
          SizedBox(height: compact ? 6 : 12),
          SizedBox(
            width: double.infinity,
            height: compact ? 38 : 50,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: isBomb ? AppColors.gold : AppColors.bgCardAlt,
                foregroundColor: isBomb ? AppColors.bgDeep : AppColors.textMuted,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: isBomb ? () => c.skipTargetBomb(side) : null,
              icon: Icon(isBomb ? Icons.shield_rounded : Icons.gps_fixed_rounded, size: 18),
              label: Text(
                isBomb ? 'تفادي القنبلة! 🛡' : 'اضغط الهدف المضيء (⭐ = +2)',
                style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
