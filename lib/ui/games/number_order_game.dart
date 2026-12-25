import 'package:material_ui/material_ui.dart';

import '../../models/game_models.dart';
import '../../services/match_controller.dart';
import '../../theme/app_theme.dart';

class NumberOrderGame extends StatelessWidget {
  const NumberOrderGame({super.key, required this.controller});

  final MatchController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    if (c.orderBoard.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (c.playMode == PlayMode.sameDevice) {
      return Column(
        children: [
          Expanded(
            child: Transform.rotate(
              angle: 3.14159265,
              child: _OrderGridPanel(controller: c, side: MatchSide.guest, compact: true),
            ),
          ),
          Container(height: 4, color: AppColors.borderSubtle),
          Expanded(
            child: _OrderGridPanel(controller: c, side: MatchSide.host, compact: true),
          ),
        ],
      );
    }

    return _OrderGridPanel(controller: c, side: c.mySide, compact: false);
  }
}

class _OrderGridPanel extends StatelessWidget {
  const _OrderGridPanel({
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
    final nextNum = isHostSide ? c.hostOrderNext : c.guestOrderNext;
    final oppNext = isHostSide ? c.guestOrderNext : c.hostOrderNext;
    final wrongFlash = isHostSide ? c.hostOrderWrong : c.guestOrderWrong;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 110),
      color: wrongFlash ? AppColors.danger.withValues(alpha: 0.18) : Colors.transparent,
      padding: EdgeInsets.symmetric(horizontal: 14, vertical: compact ? 8 : 18),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: accent),
                ),
                child: Text(
                  nextNum <= MatchController.orderMaxNumber
                      ? 'ابحث عن: $nextNum'
                      : 'اكتمل! 🎉',
                  style: TextStyle(color: accent, fontWeight: FontWeight.w900, fontSize: compact ? 12 : 14),
                ),
              ),
              Text(
                'الخصم: ${(oppNext - 1).clamp(0, MatchController.orderMaxNumber)}/${MatchController.orderMaxNumber}',
                style: const TextStyle(color: AppColors.textSecondary, fontWeight: FontWeight.w700, fontSize: 12),
              ),
            ],
          ),
          SizedBox(height: compact ? 8 : 16),
          Expanded(
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: GridView.builder(
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  mainAxisSpacing: compact ? 6 : 10,
                  crossAxisSpacing: compact ? 6 : 10,
                  childAspectRatio: compact ? 1.85 : 1.08,
                ),
                itemCount: c.orderBoard.length,
                itemBuilder: (context, index) {
                  final number = c.orderBoard[index];
                  final cleared = number < nextNum;
                  return Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(compact ? 12 : 18),
                      onTap: cleared ? null : () => c.tapOrderNumber(side, number),
                      child: Ink(
                        decoration: BoxDecoration(
                          color: cleared
                              ? AppColors.emerald.withValues(alpha: 0.16)
                              : AppColors.bgCardAlt,
                          borderRadius: BorderRadius.circular(compact ? 12 : 18),
                          border: Border.all(
                            color: cleared
                                ? AppColors.emerald.withValues(alpha: 0.45)
                                : accent.withValues(alpha: 0.55),
                            width: 1.8,
                          ),
                        ),
                        child: Center(
                          child: cleared
                              ? const Icon(Icons.check_rounded, color: AppColors.emerald, size: 26)
                              : Text(
                                  '$number',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: compact ? 22 : 32,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
