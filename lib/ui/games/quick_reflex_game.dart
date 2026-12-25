import 'package:material_ui/material_ui.dart';

import '../../models/game_models.dart';
import '../../services/match_controller.dart';
import '../../theme/app_theme.dart';

class QuickReflexGame extends StatelessWidget {
  const QuickReflexGame({super.key, required this.controller});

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
              child: _ReflexPad(
                label: c.guestDisplayName,
                accent: AppColors.p2,
                isGreen: c.reflexGreen,
                onTap: () => c.tapReflex(MatchSide.guest),
              ),
            ),
          ),
          Container(height: 4, color: AppColors.bgDeep),
          Expanded(
            child: _ReflexPad(
              label: c.hostDisplayName,
              accent: AppColors.p1,
              isGreen: c.reflexGreen,
              onTap: () => c.tapReflex(MatchSide.host),
            ),
          ),
        ],
      );
    }

    final mySide = c.mySide;
    final myAccent = mySide == MatchSide.host ? AppColors.p1 : AppColors.p2;
    return _ReflexPad(
      label: mySide == MatchSide.host ? c.hostDisplayName : c.guestDisplayName,
      accent: myAccent,
      isGreen: c.reflexGreen,
      fullScreen: true,
      onTap: () => c.tapReflex(mySide),
    );
  }
}

class _ReflexPad extends StatelessWidget {
  const _ReflexPad({
    required this.label,
    required this.accent,
    required this.isGreen,
    required this.onTap,
    this.fullScreen = false,
  });

  final String label;
  final Color accent;
  final bool isGreen;
  final VoidCallback onTap;
  final bool fullScreen;

  @override
  Widget build(BuildContext context) {
    final bgColor = isGreen ? const Color(0xFF00C853) : const Color(0xFF2B1220);
    final ringColor = isGreen ? Colors.white : AppColors.danger;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => onTap(),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 90),
        width: double.infinity,
        decoration: BoxDecoration(
          gradient: RadialGradient(
            radius: 1.0,
            colors: isGreen
                ? [const Color(0xFF00E676), const Color(0xFF00A14A)]
                : [const Color(0xFF3A1627), AppColors.bgDeep],
          ),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (!fullScreen)
              Positioned(
                top: 14,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: accent.withValues(alpha: 0.7)),
                  ),
                  child: Text(
                    label,
                    style: TextStyle(color: accent, fontWeight: FontWeight.w800, fontSize: 13),
                  ),
                ),
              ),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: fullScreen ? 150 : 108,
                  height: fullScreen ? 150 : 108,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: bgColor.withValues(alpha: 0.4),
                    border: Border.all(color: ringColor, width: 5),
                    boxShadow: [
                      BoxShadow(
                        color: ringColor.withValues(alpha: isGreen ? 0.65 : 0.3),
                        blurRadius: isGreen ? 40 : 18,
                      ),
                    ],
                  ),
                  child: Icon(
                    isGreen ? Icons.touch_app_rounded : Icons.hourglass_top_rounded,
                    size: fullScreen ? 72 : 52,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  isGreen ? 'اضغط الآن!' : 'استعد... لا تضغط بدري!',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: fullScreen ? 32 : 22,
                    fontWeight: FontWeight.w900,
                    shadows: [
                      Shadow(
                        color: Colors.black.withValues(alpha: 0.45),
                        blurRadius: 10,
                      ),
                    ],
                  ),
                ),
                if (fullScreen) ...[
                  const SizedBox(height: 8),
                  Text(
                    isGreen ? 'أسرع لمسة تكسب الجولة' : 'أول ما تتحول للأخضر المس الشاشة فوراً',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.85),
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
