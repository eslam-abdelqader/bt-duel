import 'package:material_ui/material_ui.dart';

import '../../models/game_models.dart';
import '../../services/match_controller.dart';
import '../../theme/app_theme.dart';

class StroopClashGame extends StatelessWidget {
  const StroopClashGame({super.key, required this.controller});

  final MatchController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    if (c.stroopQuestions.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (c.playMode == PlayMode.sameDevice) {
      return Column(
        children: [
          Expanded(
            child: Transform.rotate(
              angle: 3.14159265,
              child: _StroopPanel(controller: c, side: MatchSide.guest, compact: true),
            ),
          ),
          Container(
            height: 34,
            width: double.infinity,
            color: AppColors.bgSurface,
            alignment: Alignment.center,
            child: Text(
              '⏱ ${c.stroopSecondsLeft}s • اختار لون الحبر مش الكلمة!',
              style: TextStyle(
                color: c.stroopSecondsLeft <= 7 ? AppColors.danger : AppColors.violet,
                fontWeight: FontWeight.w900,
                fontSize: 12,
              ),
            ),
          ),
          Expanded(
            child: _StroopPanel(controller: c, side: MatchSide.host, compact: true),
          ),
        ],
      );
    }

    return _StroopPanel(controller: c, side: c.mySide, compact: false);
  }
}

class _StroopPanel extends StatelessWidget {
  const _StroopPanel({
    required this.controller,
    required this.side,
    required this.compact,
  });

  final MatchController controller;
  final MatchSide side;
  final bool compact;

  static const _names = ['أزرق', 'أحمر', 'أصفر', 'أخضر'];
  static const _colors = [
    Color(0xFF00E5FF),
    Color(0xFFFF3D81),
    Color(0xFFFFD54F),
    Color(0xFF00E676),
  ];

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final isHostSide = side == MatchSide.host;
    final accent = isHostSide ? AppColors.p1 : AppColors.p2;
    final myScore = isHostSide ? c.hostStroopScore : c.guestStroopScore;
    final oppScore = isHostSide ? c.guestStroopScore : c.hostStroopScore;
    final qIdx = isHostSide ? c.hostStroopIndex : c.guestStroopIndex;
    final locked = isHostSide ? c.hostStroopLocked : c.guestStroopLocked;
    final q = c.stroopQuestions[qIdx % c.stroopQuestions.length];
    final wordText = _names[q.wordIndex];
    final inkColor = _colors[q.inkIndex];
    final urgent = c.stroopSecondsLeft <= 7;

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 16, vertical: compact ? 8 : 16),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '${isHostSide ? c.hostDisplayName : c.guestDisplayName}: $myScore/${MatchController.stroopTargetScore}',
                style: TextStyle(color: accent, fontWeight: FontWeight.w800, fontSize: 12),
              ),
              if (!compact)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  decoration: BoxDecoration(
                    color: (urgent ? AppColors.danger : AppColors.violet).withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: urgent ? AppColors.danger : AppColors.violet),
                  ),
                  child: Text(
                    '${c.stroopSecondsLeft}s',
                    style: TextStyle(
                      color: urgent ? AppColors.danger : AppColors.violet,
                      fontWeight: FontWeight.w900,
                      fontSize: 13,
                    ),
                  ),
                ),
              Text(
                'الخصم: $oppScore/${MatchController.stroopTargetScore}',
                style: const TextStyle(color: AppColors.textSecondary, fontWeight: FontWeight.w700, fontSize: 12),
              ),
            ],
          ),
          Expanded(
            child: Center(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                width: double.infinity,
                padding: EdgeInsets.symmetric(vertical: compact ? 14 : 30, horizontal: 16),
                decoration: BoxDecoration(
                  color: locked ? AppColors.danger.withValues(alpha: 0.18) : AppColors.bgCard,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: locked ? AppColors.danger : AppColors.violet.withValues(alpha: 0.55),
                    width: 2,
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      locked ? 'خطأ! ركّز على لون الحبر...' : 'اضغط على لون الحبر مش الكلمة!',
                      style: TextStyle(
                        color: locked ? AppColors.danger : AppColors.textSecondary,
                        fontSize: compact ? 12 : 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    SizedBox(height: compact ? 6 : 12),
                    Text(
                      wordText,
                      style: TextStyle(
                        color: inkColor,
                        fontSize: compact ? 42 : 60,
                        fontWeight: FontWeight.w900,
                        shadows: [
                          Shadow(color: inkColor.withValues(alpha: 0.55), blurRadius: 18),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          GridView.count(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisCount: 2,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: compact ? 2.6 : 1.9,
            children: List.generate(4, (i) {
              return Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: locked ? null : () => c.answerStroop(side, i),
                  child: Ink(
                    decoration: BoxDecoration(
                      color: locked
                          ? AppColors.bgCard.withValues(alpha: 0.5)
                          : _colors[i].withValues(alpha: 0.24),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: _colors[i], width: 2),
                    ),
                    child: Center(
                      child: Text(
                        _names[i],
                        style: TextStyle(
                          color: locked ? AppColors.textMuted : Colors.white,
                          fontSize: compact ? 18 : 22,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),
        ],
      ),
    );
  }
}
