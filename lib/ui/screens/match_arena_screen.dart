import 'package:material_ui/material_ui.dart';

import '../../models/game_models.dart';
import '../../services/match_controller.dart';
import '../../theme/app_theme.dart';
import '../games/color_memory_game.dart';
import '../games/fast_math_game.dart';
import '../games/higher_or_lower_game.dart';
import '../games/number_order_game.dart';
import '../games/quick_reflex_game.dart';
import '../games/stroop_clash_game.dart';
import '../games/target_hunt_game.dart';
import '../games/tug_of_war_game.dart';
import '../widgets/countdown_overlay.dart';
import '../widgets/scoreboard_bar.dart';
import 'results_screen.dart';

class MatchArenaScreen extends StatefulWidget {
  const MatchArenaScreen({super.key, required this.controller});

  final MatchController controller;

  @override
  State<MatchArenaScreen> createState() => _MatchArenaScreenState();
}

class _MatchArenaScreenState extends State<MatchArenaScreen> {
  bool _pushedResults = false;

  MatchController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    c.addListener(_onChanged);
  }

  @override
  void dispose() {
    c.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (!mounted) return;
    if (c.phase == MatchPhase.matchOver && !_pushedResults) {
      _pushedResults = true;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute<void>(
          builder: (_) => ResultsScreen(controller: c),
        ),
      );
    }
  }

  Future<void> _confirmExit() async {
    final shouldExit = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: AppColors.bgCard,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Text('الخروج من المباراة؟', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
          content: const Text(
            'سيتم إنهاء الجولة الحالية والعودة.',
            style: TextStyle(color: AppColors.textSecondary),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('متابعة اللعب', style: TextStyle(color: AppColors.p1)),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('خروج', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      ),
    );
    if (shouldExit == true && mounted) {
      c.leaveMatch();
      Navigator.pop(context);
    }
  }

  Widget _buildGameBody() {
    switch (c.currentGame) {
      case MiniGameType.quickReflex:
        return QuickReflexGame(controller: c);
      case MiniGameType.fastMath:
        return FastMathGame(controller: c);
      case MiniGameType.tugOfWar:
        return TugOfWarGame(controller: c);
      case MiniGameType.colorMemory:
        return ColorMemoryGame(controller: c);
      case MiniGameType.stroopClash:
        return StroopClashGame(controller: c);
      case MiniGameType.targetHunt:
        return TargetHuntGame(controller: c);
      case MiniGameType.numberOrder:
        return NumberOrderGame(controller: c);
      case MiniGameType.higherOrLower:
        return HigherOrLowerGame(controller: c);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmExit();
      },
      child: AnimatedBuilder(
        animation: c,
        builder: (context, _) {
          return Scaffold(
            backgroundColor: AppColors.bgDeep,
            body: SafeArea(
              child: Stack(
                children: [
                  Column(
                    children: [
                      ScoreboardBar(controller: c, onExit: _confirmExit),
                      Expanded(child: _buildGameBody()),
                    ],
                  ),
                  if (c.phase == MatchPhase.countdown)
                    Positioned.fill(
                      child: CountdownOverlay(
                        roundNumber: c.roundNumber,
                        game: c.currentGame,
                        value: c.countdownValue,
                      ),
                    ),
                  if (c.phase == MatchPhase.roundOver && c.lastRoundResult != null)
                    Positioned.fill(
                      child: _RoundResultBanner(
                        result: c.lastRoundResult!,
                        controller: c,
                      ),
                    ),
                  if (c.opponentDisconnected)
                    Positioned.fill(
                      child: Container(
                        color: Colors.black.withValues(alpha: 0.85),
                        alignment: Alignment.center,
                        padding: const EdgeInsets.all(24),
                        child: Container(
                          padding: const EdgeInsets.all(24),
                          decoration: BoxDecoration(
                            color: AppColors.bgCard,
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(color: AppColors.danger),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.bluetooth_disabled_rounded, color: AppColors.danger, size: 52),
                              const SizedBox(height: 12),
                              const Text(
                                'انقطع الاتصال بالخصم',
                                style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900),
                              ),
                              const SizedBox(height: 8),
                              const Text(
                                'تأكد إن الجهاز التاني قريب والبلوتوث شغال.',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: AppColors.textSecondary),
                              ),
                              const SizedBox(height: 20),
                              FilledButton(
                                style: FilledButton.styleFrom(
                                  backgroundColor: AppColors.p1,
                                  foregroundColor: AppColors.bgDeep,
                                ),
                                onPressed: () {
                                  c.leaveMatch();
                                  Navigator.pop(context);
                                },
                                child: const Text('العودة للغرفة', style: TextStyle(fontWeight: FontWeight.w800)),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _RoundResultBanner extends StatelessWidget {
  const _RoundResultBanner({required this.result, required this.controller});

  final RoundResult result;
  final MatchController controller;

  @override
  Widget build(BuildContext context) {
    final isDraw = result.winner == MatchSide.draw;
    final color = isDraw
        ? AppColors.gold
        : (result.winner == MatchSide.host ? AppColors.p1 : AppColors.p2);
    final winnerTitle = isDraw
        ? 'تعادل!'
        : (result.winner == MatchSide.host
            ? 'فاز ${controller.hostDisplayName}!'
            : 'فاز ${controller.guestDisplayName}!');

    return Container(
      color: AppColors.bgDeep.withValues(alpha: 0.88),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(24),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
        decoration: BoxDecoration(
          color: AppColors.bgCard,
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: color, width: 2.5),
          boxShadow: [
            BoxShadow(color: color.withValues(alpha: 0.35), blurRadius: 32),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              result.game.emoji,
              style: const TextStyle(fontSize: 48),
            ),
            const SizedBox(height: 10),
            Text(
              winnerTitle,
              textAlign: TextAlign.center,
              style: TextStyle(color: color, fontSize: 26, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 8),
            Text(
              result.reason,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  '${controller.hostScore}',
                  style: const TextStyle(color: AppColors.p1, fontSize: 38, fontWeight: FontWeight.w900),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: Text('-', style: TextStyle(color: AppColors.textMuted, fontSize: 32, fontWeight: FontWeight.w900)),
                ),
                Text(
                  '${controller.guestScore}',
                  style: const TextStyle(color: AppColors.p2, fontSize: 38, fontWeight: FontWeight.w900),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'الجولة القادمة تبدأ بعد لحظات...',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}
