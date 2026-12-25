import 'package:material_ui/material_ui.dart';

import '../../models/game_models.dart';
import '../../services/match_controller.dart';
import '../../theme/app_theme.dart';

class FastMathGame extends StatelessWidget {
  const FastMathGame({super.key, required this.controller});

  final MatchController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    if (c.mathQuestions.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (c.playMode == PlayMode.sameDevice) {
      return Column(
        children: [
          Expanded(
            child: Transform.rotate(
              angle: 3.14159265,
              child: _MathPanel(
                controller: c,
                side: MatchSide.guest,
                compact: true,
              ),
            ),
          ),
          _CenterTimerStrip(secondsLeft: c.mathSecondsLeft),
          Expanded(
            child: _MathPanel(
              controller: c,
              side: MatchSide.host,
              compact: true,
            ),
          ),
        ],
      );
    }

    return _MathPanel(
      controller: c,
      side: c.mySide,
      compact: false,
    );
  }
}

class _CenterTimerStrip extends StatelessWidget {
  const _CenterTimerStrip({required this.secondsLeft});

  final int secondsLeft;

  @override
  Widget build(BuildContext context) {
    final urgent = secondsLeft <= 7;
    return Container(
      height: 36,
      width: double.infinity,
      color: AppColors.bgSurface,
      alignment: Alignment.center,
      child: Text(
        '⏱ $secondsLeft ثانية',
        style: TextStyle(
          color: urgent ? AppColors.danger : AppColors.gold,
          fontWeight: FontWeight.w900,
          fontSize: 14,
        ),
      ),
    );
  }
}

class _MathPanel extends StatelessWidget {
  const _MathPanel({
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
    final opponentAccent = isHostSide ? AppColors.p2 : AppColors.p1;
    final myScore = isHostSide ? c.hostMathScore : c.guestMathScore;
    final oppScore = isHostSide ? c.guestMathScore : c.hostMathScore;
    final qIdx = isHostSide ? c.hostMathIndex : c.guestMathIndex;
    final locked = isHostSide ? c.hostMathLocked : c.guestMathLocked;
    final question = c.mathQuestions[qIdx % c.mathQuestions.length];
    final urgent = c.mathSecondsLeft <= 7;

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 16, vertical: compact ? 10 : 18),
      child: Column(
        children: [
          // Progress bars for both players
          Row(
            children: [
              Expanded(
                child: _ScoreProgress(
                  label: isHostSide ? c.hostDisplayName : c.guestDisplayName,
                  score: myScore,
                  target: MatchController.mathTargetScore,
                  color: accent,
                ),
              ),
              if (!compact) ...[
                Container(
                  margin: const EdgeInsets.symmetric(horizontal: 10),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: (urgent ? AppColors.danger : AppColors.gold).withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: urgent ? AppColors.danger : AppColors.gold),
                  ),
                  child: Text(
                    '${c.mathSecondsLeft}s',
                    style: TextStyle(
                      color: urgent ? AppColors.danger : AppColors.gold,
                      fontWeight: FontWeight.w900,
                      fontSize: 15,
                    ),
                  ),
                ),
              ] else
                const SizedBox(width: 10),
              Expanded(
                child: _ScoreProgress(
                  label: isHostSide ? c.guestDisplayName : c.hostDisplayName,
                  score: oppScore,
                  target: MatchController.mathTargetScore,
                  color: opponentAccent,
                ),
              ),
            ],
          ),
          Expanded(
            child: Center(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                width: double.infinity,
                padding: EdgeInsets.symmetric(vertical: compact ? 14 : 28, horizontal: 16),
                decoration: BoxDecoration(
                  color: locked
                      ? AppColors.danger.withValues(alpha: 0.18)
                      : AppColors.bgCard,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: locked ? AppColors.danger : accent.withValues(alpha: 0.55),
                    width: 2,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: (locked ? AppColors.danger : accent).withValues(alpha: 0.16),
                      blurRadius: 20,
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (locked)
                      const Text(
                        'خطأ! انتظر لحظة...',
                        style: TextStyle(
                          color: AppColors.danger,
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      )
                    else
                      Text(
                        'اختر الإجابة الصحيحة',
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: compact ? 12 : 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    const SizedBox(height: 6),
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: Text(
                        '${question.expression} = ?',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: compact ? 32 : 44,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          // 2x2 answer options grid
          GridView.count(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisCount: 2,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: compact ? 2.5 : 1.9,
            children: question.options.map((opt) {
              return Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: locked ? null : () => c.answerMath(side, opt),
                  child: Ink(
                    decoration: BoxDecoration(
                      color: locked
                          ? AppColors.bgCard.withValues(alpha: 0.5)
                          : AppColors.bgCardAlt,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: locked
                            ? AppColors.borderSubtle
                            : accent.withValues(alpha: 0.45),
                        width: 1.6,
                      ),
                    ),
                    child: Center(
                      child: Text(
                        '$opt',
                        style: TextStyle(
                          color: locked ? AppColors.textMuted : Colors.white,
                          fontSize: compact ? 24 : 30,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }
}

class _ScoreProgress extends StatelessWidget {
  const _ScoreProgress({
    required this.label,
    required this.score,
    required this.target,
    required this.color,
  });

  final String label;
  final int score;
  final int target;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final progress = (score / target).clamp(0.0, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w800),
              ),
            ),
            Text(
              '$score/$target',
              style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w900),
            ),
          ],
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: progress,
            minHeight: 7,
            backgroundColor: Colors.white.withValues(alpha: 0.1),
            valueColor: AlwaysStoppedAnimation<Color>(color),
          ),
        ),
      ],
    );
  }
}
