import 'package:material_ui/material_ui.dart';

import '../../models/game_models.dart';
import '../../services/match_controller.dart';
import '../../theme/app_theme.dart';

class ColorMemoryGame extends StatelessWidget {
  const ColorMemoryGame({super.key, required this.controller});

  final MatchController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    if (c.playMode == PlayMode.sameDevice) {
      return Column(
        children: [
          Expanded(
            child: Transform.rotate(
              angle: 3.14159265,
              child: _MemoryBoard(
                controller: c,
                side: MatchSide.guest,
                compact: true,
              ),
            ),
          ),
          Container(height: 4, color: AppColors.borderSubtle),
          Expanded(
            child: _MemoryBoard(
              controller: c,
              side: MatchSide.host,
              compact: true,
            ),
          ),
        ],
      );
    }

    return _MemoryBoard(
      controller: c,
      side: c.mySide,
      compact: false,
    );
  }
}

class _MemoryBoard extends StatelessWidget {
  const _MemoryBoard({
    required this.controller,
    required this.side,
    required this.compact,
  });

  final MatchController controller;
  final MatchSide side;
  final bool compact;

  static const _padColors = [
    Color(0xFF00E5FF), // 0: Cyan
    Color(0xFFFF3D81), // 1: Coral/Magenta
    Color(0xFFFFD54F), // 2: Gold
    Color(0xFF00E676), // 3: Emerald
  ];

  static const _padLabels = ['أزرق', 'وردي', 'ذهبي', 'أخضر'];

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final isHostSide = side == MatchSide.host;
    final showing = isHostSide ? c.hostMemShowing : c.guestMemShowing;
    final failed = isHostSide ? c.hostMemFailed : c.guestMemFailed;
    final litPad = isHostSide ? c.hostMemLitPad : c.guestMemLitPad;
    final targetLen = isHostSide ? c.hostMemTargetLen : c.guestMemTargetLen;
    final oppLen = isHostSide ? c.guestMemTargetLen : c.hostMemTargetLen;
    final step = isHostSide ? c.hostMemStep : c.guestMemStep;
    final accent = isHostSide ? AppColors.p1 : AppColors.p2;

    final statusText = failed
        ? 'أخطأت! ❌'
        : (showing ? 'ركّز واحفظ الترتيب...' : 'دورك! كرّر الترتيب ($step/$targetLen)');

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 18, vertical: compact ? 10 : 18),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: accent),
                ),
                child: Text(
                  'مستواك: $targetLen/${MatchController.memoryMaxLen}',
                  style: TextStyle(color: accent, fontWeight: FontWeight.w800, fontSize: 12),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(
                  color: AppColors.bgCard,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: AppColors.borderSubtle),
                ),
                child: Text(
                  'الخصم: $oppLen/${MatchController.memoryMaxLen}',
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: compact ? 8 : 16),
          Text(
            statusText,
            style: TextStyle(
              color: failed
                  ? AppColors.danger
                  : (showing ? AppColors.gold : Colors.white),
              fontSize: compact ? 16 : 20,
              fontWeight: FontWeight.w900,
            ),
          ),
          SizedBox(height: compact ? 10 : 20),
          Expanded(
            child: GridView.count(
              physics: const NeverScrollableScrollPhysics(),
              crossAxisCount: 2,
              mainAxisSpacing: compact ? 10 : 14,
              crossAxisSpacing: compact ? 10 : 14,
              childAspectRatio: compact ? 1.55 : 1.0,
              children: List.generate(4, (i) {
                final color = _padColors[i];
                final isLit = litPad == i;
                return GestureDetector(
                  onTap: showing || failed ? null : () => c.tapMemoryPad(side, i),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 90),
                    decoration: BoxDecoration(
                      color: isLit ? color : color.withValues(alpha: showing ? 0.16 : 0.28),
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(
                        color: isLit ? Colors.white : color.withValues(alpha: 0.75),
                        width: isLit ? 3.5 : 2,
                      ),
                      boxShadow: isLit
                          ? [
                              BoxShadow(
                                color: color.withValues(alpha: 0.85),
                                blurRadius: 28,
                                spreadRadius: 3,
                              ),
                            ]
                          : const [],
                    ),
                    child: Center(
                      child: Text(
                        _padLabels[i],
                        style: TextStyle(
                          color: isLit ? AppColors.bgDeep : Colors.white.withValues(alpha: 0.9),
                          fontSize: compact ? 15 : 18,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),
        ],
      ),
    );
  }
}
