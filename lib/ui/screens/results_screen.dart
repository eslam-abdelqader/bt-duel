import 'package:material_ui/material_ui.dart';

import '../../models/game_models.dart';
import '../../services/match_controller.dart';
import '../../theme/app_theme.dart';
import '../widgets/arcade_background.dart';
import '../widgets/confetti_overlay.dart';
import '../widgets/glow_button.dart';
import 'match_arena_screen.dart';

class ResultsScreen extends StatefulWidget {
  const ResultsScreen({super.key, required this.controller});

  final MatchController controller;

  @override
  State<ResultsScreen> createState() => _ResultsScreenState();
}

class _ResultsScreenState extends State<ResultsScreen> {
  bool _rematchNavigated = false;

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
    if (!_rematchNavigated &&
        (c.phase == MatchPhase.countdown || c.phase == MatchPhase.playing)) {
      _rematchNavigated = true;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute<void>(
          builder: (_) => MatchArenaScreen(controller: c),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: c,
      builder: (context, _) {
        final winner = c.matchWinner ?? MatchSide.draw;
        final isDraw = winner == MatchSide.draw;
        final iWon = !isDraw && (c.playMode == PlayMode.sameDevice || winner == c.mySide);
        final winnerName = winner == MatchSide.host ? c.hostDisplayName : c.guestDisplayName;
        final accent = isDraw
            ? AppColors.gold
            : (winner == MatchSide.host ? AppColors.p1 : AppColors.p2);

        return Scaffold(
          body: ArcadeBackground(
            topAura: accent,
            bottomAura: AppColors.gold,
            child: Stack(
              children: [
                if (iWon || isDraw) const ConfettiOverlay(),
                SafeArea(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 28, 20, 28),
                    children: [
                      Center(
                        child: Container(
                          width: 96,
                          height: 96,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: accent.withValues(alpha: 0.2),
                            border: Border.all(color: accent, width: 3),
                            boxShadow: [
                              BoxShadow(color: accent.withValues(alpha: 0.45), blurRadius: 30),
                            ],
                          ),
                          child: Icon(
                            isDraw ? Icons.handshake_rounded : Icons.emoji_events_rounded,
                            color: AppColors.gold,
                            size: 52,
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        isDraw
                            ? 'تعادل ملحمي!'
                            : (c.playMode == PlayMode.sameDevice
                                ? 'البطل: $winnerName!'
                                : (iWon ? 'مبروك، إنت كسبت! 🏆' : 'حظ أوفر المرة الجاية!')),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 30,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 6),
                      if (!isDraw)
                        Text(
                          'الفائز: $winnerName',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: accent, fontSize: 16, fontWeight: FontWeight.w800),
                        ),
                      const SizedBox(height: 24),

                      // Final Scoreboard Card
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 22),
                        decoration: BoxDecoration(
                          color: AppColors.bgCard,
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(color: AppColors.borderSubtle),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                children: [
                                  Text(
                                    c.hostDisplayName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(color: AppColors.p1, fontWeight: FontWeight.w800),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '${c.hostScore}',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 44,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Text(
                              'VS',
                              style: TextStyle(
                                color: AppColors.gold,
                                fontSize: 20,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            Expanded(
                              child: Column(
                                children: [
                                  Text(
                                    c.guestDisplayName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(color: AppColors.p2, fontWeight: FontWeight.w800),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '${c.guestScore}',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 44,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),

                      // Round breakdown
                      if (c.history.isNotEmpty) ...[
                        const Text(
                          'تفاصيل الجولات',
                          style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 10),
                        ...c.history.map((r) {
                          final rColor = r.winner == MatchSide.draw
                              ? AppColors.gold
                              : (r.winner == MatchSide.host ? AppColors.p1 : AppColors.p2);
                          return Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            decoration: BoxDecoration(
                              color: AppColors.bgCard,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: rColor.withValues(alpha: 0.4)),
                            ),
                            child: Row(
                              children: [
                                Text(r.game.emoji, style: const TextStyle(fontSize: 22)),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'الجولة ${r.roundNumber} • ${r.game.title}',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w800,
                                          fontSize: 13,
                                        ),
                                      ),
                                      Text(
                                        r.reason,
                                        style: const TextStyle(
                                          color: AppColors.textSecondary,
                                          fontSize: 11.5,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Container(
                                  width: 10,
                                  height: 10,
                                  decoration: BoxDecoration(shape: BoxShape.circle, color: rColor),
                                ),
                              ],
                            ),
                          );
                        }),
                        const SizedBox(height: 18),
                      ],

                      if (c.playMode == PlayMode.bluetooth && c.remoteRematchRequested)
                        Container(
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: AppColors.emerald.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: AppColors.emerald),
                          ),
                          child: const Text(
                            'خصمك يطلب تحدي إعادة! اضغط "تحدي تاني" للبدء فوراً',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: AppColors.emerald, fontWeight: FontWeight.w800, fontSize: 13),
                          ),
                        ),

                      GlowButton(
                        label: c.playMode == PlayMode.bluetooth && c.localRematchRequested
                            ? 'في انتظار موافقة الخصم...'
                            : 'تحدي تاني! 🔥',
                        icon: Icons.replay_rounded,
                        color: AppColors.gold,
                        onPressed: c.playMode == PlayMode.bluetooth && c.localRematchRequested
                            ? null
                            : c.requestRematch,
                      ),
                      const SizedBox(height: 12),
                      GlowButton(
                        label: 'العودة للرئيسية',
                        icon: Icons.home_rounded,
                        color: AppColors.p1,
                        outlined: true,
                        onPressed: () {
                          c.leaveMatch();
                          Navigator.popUntil(context, (route) => route.isFirst);
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
