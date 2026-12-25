import 'package:material_ui/material_ui.dart';

import '../../models/game_models.dart';
import '../../services/match_controller.dart';
import '../../theme/app_theme.dart';
import '../widgets/arcade_background.dart';
import '../widgets/glow_button.dart';
import 'bluetooth_lobby_screen.dart';
import 'match_arena_screen.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.controller});

  final MatchController controller;

  void _editPlayerName(BuildContext context) {
    final textCtrl = TextEditingController(text: controller.localName);
    showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: AppColors.bgCard,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
            side: const BorderSide(color: AppColors.borderSubtle),
          ),
          title: const Text(
            'اسمك في التحدي',
            style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w800),
          ),
          content: TextField(
            controller: textCtrl,
            maxLength: 14,
            autofocus: true,
            style: const TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w700),
            decoration: const InputDecoration(hintText: 'اكتب اسمك هنا...'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء', style: TextStyle(color: AppColors.textSecondary)),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.p1,
                foregroundColor: AppColors.bgDeep,
              ),
              onPressed: () {
                controller.updateLocalName(textCtrl.text);
                Navigator.pop(ctx);
              },
              child: const Text('حفظ', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      ),
    );
  }

  void _openBotDifficultySheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.bgSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AnimatedBuilder(
          animation: controller,
          builder: (context, _) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 44,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    'اختر مستوى البوت الذكي',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: Colors.white),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: Difficulty.values.map((diff) {
                      final selected = controller.difficulty == diff;
                      return Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: ChoiceChip(
                            label: Text(diff.label),
                            selected: selected,
                            onSelected: (_) => controller.setDifficulty(diff),
                            selectedColor: AppColors.gold,
                            backgroundColor: AppColors.bgCard,
                            labelStyle: TextStyle(
                              color: selected ? AppColors.bgDeep : Colors.white,
                              fontWeight: FontWeight.w800,
                            ),
                            side: BorderSide(
                              color: selected ? AppColors.gold : AppColors.borderSubtle,
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 20),
                  GlowButton(
                    label: 'ابدأ البطولة الآن',
                    icon: Icons.play_arrow_rounded,
                    color: AppColors.gold,
                    onPressed: () {
                      Navigator.pop(ctx);
                      controller.playlist = List.of(MiniGameType.values);
                      controller.targetWins = 3;
                      controller.startMatch(mode: PlayMode.vsBot);
                      Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => MatchArenaScreen(controller: controller),
                        ),
                      );
                    },
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        return Scaffold(
          body: ArcadeBackground(
            child: SafeArea(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
                children: [
                  // Top bar: Player chip + haptics toggle
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      InkWell(
                        borderRadius: BorderRadius.circular(999),
                        onTap: () => _editPlayerName(context),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          decoration: BoxDecoration(
                            color: AppColors.bgCard,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: AppColors.p1.withValues(alpha: 0.5)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.person_rounded, size: 18, color: AppColors.p1),
                              const SizedBox(width: 6),
                              Text(
                                controller.localName,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13,
                                ),
                              ),
                              const SizedBox(width: 4),
                              const Icon(Icons.edit_rounded, size: 14, color: AppColors.textMuted),
                            ],
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: controller.toggleHaptics,
                        icon: Icon(
                          controller.soundHapticsEnabled
                              ? Icons.vibration_rounded
                              : Icons.phone_android_rounded,
                          color: controller.soundHapticsEnabled
                              ? AppColors.p1
                              : AppColors.textMuted,
                        ),
                        tooltip: 'الاهتزاز التفاعلي',
                      ),
                    ],
                  ),
                  const SizedBox(height: 22),

                  // Hero Logo & Title
                  Center(
                    child: Container(
                      width: 84,
                      height: 84,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: const LinearGradient(
                          colors: [AppColors.p1, AppColors.p2],
                          begin: Alignment.topRight,
                          end: Alignment.bottomLeft,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.p1.withValues(alpha: 0.35),
                            blurRadius: 24,
                            offset: const Offset(8, -4),
                          ),
                          BoxShadow(
                            color: AppColors.p2.withValues(alpha: 0.35),
                            blurRadius: 24,
                            offset: const Offset(-8, 6),
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.bluetooth_connected_rounded,
                        color: Colors.white,
                        size: 44,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'مبارزة البلوتوث',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 34,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.5,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'تحدي سرعة وذكاء مباشر بين جهازين بدون إنترنت',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 28),

                  // Primary Mode: Real Bluetooth P2P
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(24),
                      gradient: LinearGradient(
                        begin: Alignment.topRight,
                        end: Alignment.bottomLeft,
                        colors: [
                          AppColors.p1.withValues(alpha: 0.2),
                          AppColors.bgCard,
                          AppColors.p2.withValues(alpha: 0.14),
                        ],
                      ),
                      border: Border.all(color: AppColors.p1.withValues(alpha: 0.65), width: 1.5),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.p1.withValues(alpha: 0.18),
                          blurRadius: 22,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: AppColors.p1.withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: const Icon(
                                Icons.bluetooth_searching_rounded,
                                color: AppColors.p1,
                                size: 28,
                              ),
                            ),
                            const SizedBox(width: 12),
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'تحدي بالبلوتوث (1 ضد 1)',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 18,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                  SizedBox(height: 2),
                                  Text(
                                    'اربط موبايلك بموبايل صاحبك أندرويد أو آيفون',
                                    style: TextStyle(
                                      color: AppColors.textSecondary,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        GlowButton(
                          label: 'ابدأ مبارزة البلوتوث',
                          icon: Icons.bolt_rounded,
                          color: AppColors.p1,
                          onPressed: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute<void>(
                                builder: (_) => BluetoothLobbyScreen(controller: controller),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Secondary Modes Row
                  Row(
                    children: [
                      Expanded(
                        child: _ModeCard(
                          title: 'نفس الجهاز',
                          subtitle: 'شاشة مقسومة للاعبين',
                          icon: Icons.screen_rotation_rounded,
                          accent: AppColors.p2,
                          onTap: () {
                            controller.playlist = List.of(MiniGameType.values);
                            controller.targetWins = 3;
                            controller.startMatch(mode: PlayMode.sameDevice);
                            Navigator.push(
                              context,
                              MaterialPageRoute<void>(
                                builder: (_) => MatchArenaScreen(controller: controller),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _ModeCard(
                          title: 'ضد البوت',
                          subtitle: 'درّب سرعتك وتحدّى AI',
                          icon: Icons.smart_toy_rounded,
                          accent: AppColors.gold,
                          onTap: () => _openBotDifficultySheet(context),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 26),

                  // Mini-games showcase / quick practice
                  const Text(
                    'التحديات الـ 8 (اضغط للتدريب السريع)',
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 12),
                  GridView.count(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    crossAxisCount: 2,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    childAspectRatio: 1.32,
                    children: MiniGameType.values.map((game) {
                      return InkWell(
                        borderRadius: BorderRadius.circular(20),
                        onTap: () {
                          controller.startMatch(
                            mode: PlayMode.vsBot,
                            singleGame: game,
                          );
                          Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => MatchArenaScreen(controller: controller),
                            ),
                          );
                        },
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: AppColors.bgCard,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: game.accent.withValues(alpha: 0.35)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(game.emoji, style: const TextStyle(fontSize: 26)),
                                  Icon(
                                    Icons.play_circle_fill_rounded,
                                    color: game.accent.withValues(alpha: 0.85),
                                    size: 24,
                                  ),
                                ],
                              ),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    game.title,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'جرّبها الآن',
                                    style: TextStyle(
                                      color: game.accent,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ModeCard extends StatelessWidget {
  const _ModeCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.accent,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.bgCard,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: accent.withValues(alpha: 0.45)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: accent, size: 24),
            ),
            const SizedBox(height: 12),
            Text(
              title,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              subtitle,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
