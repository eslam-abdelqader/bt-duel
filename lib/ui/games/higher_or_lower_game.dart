import 'package:material_ui/material_ui.dart';

import '../../models/game_models.dart';
import '../../services/match_controller.dart';
import '../../theme/app_theme.dart';

class HigherOrLowerGame extends StatelessWidget {
  const HigherOrLowerGame({super.key, required this.controller});

  final MatchController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    if (c.compareQuestions.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (c.playMode == PlayMode.sameDevice) {
      return Column(
        children: [
          Expanded(
            child: Transform.rotate(
              angle: 3.14159265,
              child: _ComparePanel(controller: c, side: MatchSide.guest, compact: true),
            ),
          ),
          Container(
            height: 30,
            width: double.infinity,
            color: AppColors.bgSurface,
            alignment: Alignment.center,
            child: Text(
              '⏱ ${c.compareSecondsLeft}s • اضغط على الأكبر قيمة!',
              style: TextStyle(
                color: c.compareSecondsLeft <= 7 ? AppColors.danger : AppColors.amber,
                fontWeight: FontWeight.w900,
                fontSize: 12,
              ),
            ),
          ),
          Expanded(
            child: _ComparePanel(controller: c, side: MatchSide.host, compact: true),
          ),
        ],
      );
    }

    return _ComparePanel(controller: c, side: c.mySide, compact: false);
  }
}

class _ComparePanel extends StatelessWidget {
  const _ComparePanel({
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
    final myScore = isHostSide ? c.hostCompareScore : c.guestCompareScore;
    final oppScore = isHostSide ? c.guestCompareScore : c.hostCompareScore;
    final qIdx = isHostSide ? c.hostCompareIndex : c.guestCompareIndex;
    final locked = isHostSide ? c.hostCompareLocked : c.guestCompareLocked;
    final q = c.compareQuestions[qIdx % c.compareQuestions.length];
    final urgent = c.compareSecondsLeft <= 7;

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 16, vertical: compact ? 8 : 18),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '${isHostSide ? c.hostDisplayName : c.guestDisplayName}: $myScore/${MatchController.compareTargetScore}',
                style: TextStyle(color: accent, fontWeight: FontWeight.w800, fontSize: 12),
              ),
              if (!compact)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  decoration: BoxDecoration(
                    color: (urgent ? AppColors.danger : AppColors.amber).withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: urgent ? AppColors.danger : AppColors.amber),
                  ),
                  child: Text(
                    '${c.compareSecondsLeft}s',
                    style: TextStyle(
                      color: urgent ? AppColors.danger : AppColors.amber,
                      fontWeight: FontWeight.w900,
                      fontSize: 13,
                    ),
                  ),
                ),
              Text(
                'الخصم: $oppScore/${MatchController.compareTargetScore}',
                style: const TextStyle(color: AppColors.textSecondary, fontWeight: FontWeight.w700, fontSize: 12),
              ),
            ],
          ),
          SizedBox(height: compact ? 8 : 16),
          Text(
            locked ? 'خطأ! انتظر لحظة...' : 'أيهما أكبر قيمة؟',
            style: TextStyle(
              color: locked ? AppColors.danger : Colors.white,
              fontSize: compact ? 15 : 20,
              fontWeight: FontWeight.w900,
            ),
          ),
          SizedBox(height: compact ? 10 : 20),
          Expanded(
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Row(
                children: [
                  Expanded(
                    child: _ValueChoiceCard(
                      label: q.leftLabel,
                      color: AppColors.p1,
                      locked: locked,
                      compact: compact,
                      onTap: () => c.answerCompare(side, -1),
                    ),
                  ),
                  SizedBox(width: compact ? 8 : 12),
                  Expanded(
                    child: _ValueChoiceCard(
                      label: q.rightLabel,
                      color: AppColors.p2,
                      locked: locked,
                      compact: compact,
                      onTap: () => c.answerCompare(side, 1),
                    ),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(height: compact ? 8 : 14),
          SizedBox(
            width: double.infinity,
            height: compact ? 42 : 54,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                side: BorderSide(color: locked ? AppColors.danger : AppColors.gold, width: 2),
                backgroundColor: AppColors.gold.withValues(alpha: 0.12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
              onPressed: locked ? null : () => c.answerCompare(side, 0),
              child: Text(
                'متساويان  =',
                style: TextStyle(
                  color: locked ? AppColors.textMuted : AppColors.gold,
                  fontSize: compact ? 15 : 18,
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

class _ValueChoiceCard extends StatelessWidget {
  const _ValueChoiceCard({
    required this.label,
    required this.color,
    required this.locked,
    required this.compact,
    required this.onTap,
  });

  final String label;
  final Color color;
  final bool locked;
  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: locked ? null : onTap,
        child: Ink(
          decoration: BoxDecoration(
            color: locked ? AppColors.bgCard.withValues(alpha: 0.45) : color.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: locked ? AppColors.danger : color,
              width: 2.2,
            ),
          ),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  style: TextStyle(
                    color: locked ? AppColors.textMuted : Colors.white,
                    fontSize: compact ? 28 : 38,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
