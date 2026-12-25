import 'package:material_ui/material_ui.dart';

/// How the two players compete.
enum PlayMode {
  /// Real peer-to-peer Bluetooth Low Energy between two phones.
  bluetooth,

  /// Two players on the same screen (top half rotated 180°).
  sameDevice,

  /// Solo practice & challenge against an adaptive AI bot.
  vsBot,
}

/// Role inside a match.
enum PlayerRole {
  /// Authoritative game coordinator (Host in BT, bottom player in local/bot).
  host,

  /// Remote peer (Guest in BT).
  guest,
}

/// Which player won a round or the match.
enum MatchSide {
  host, // Player 1 (Cyan)
  guest, // Player 2 (Magenta/Coral)
  draw,
}

/// Difficulty levels for Bot mode and math scaling.
enum Difficulty {
  easy('سهل', 1.0),
  medium('متوسط', 1.3),
  hard('نار 🔥', 1.6);

  const Difficulty(this.label, this.factor);
  final String label;
  final double factor;
}

/// The 4 competitive mini-games.
enum MiniGameType {
  quickReflex(
    title: 'سرعة البرق',
    shortTitle: 'البرق',
    subtitle: 'اضغط أول ما تتحول الشاشة للأخضر! الضغط بدري = خسارة',
    emoji: '⚡',
    icon: Icons.flash_on_rounded,
    accent: Color(0xFF00E676),
  ),
  fastMath(
    title: 'الحساب السريع',
    shortTitle: 'حساب',
    subtitle: 'حل 5 مسائل أسرع من خصمك قبل انتهاء الوقت!',
    emoji: '🧮',
    icon: Icons.calculate_rounded,
    accent: Color(0xFF00E5FF),
  ),
  tugOfWar(
    title: 'شد الحبل',
    shortTitle: 'الحبل',
    subtitle: 'اضغط بأقصى سرعة واسحب الحبل لناحيتك (وانتظر المضاعفة ×2!)',
    emoji: '🪢',
    icon: Icons.compare_arrows_rounded,
    accent: Color(0xFFFF3D81),
  ),
  colorMemory(
    title: 'ذاكرة الألوان',
    shortTitle: 'الألوان',
    subtitle: 'احفظ التسلسل وكرّره صح — أول غلطة تخسر الجولة!',
    emoji: '🎨',
    icon: Icons.palette_rounded,
    accent: Color(0xFFFFD54F),
  );

  const MiniGameType({
    required this.title,
    required this.shortTitle,
    required this.subtitle,
    required this.emoji,
    required this.icon,
    required this.accent,
  });

  final String title;
  final String shortTitle;
  final String subtitle;
  final String emoji;
  final IconData icon;
  final Color accent;
}

/// Lifecycle phase of the whole match.
enum MatchPhase {
  idle,
  countdown, // 3..2..1..انطلق
  playing,
  roundOver,
  matchOver,
}

/// Represents a single fast-math question sent simultaneously to both players.
class MathQuestion {
  const MathQuestion({
    required this.expression,
    required this.answer,
    required this.options,
  });

  final String expression;
  final int answer;
  final List<int> options;

  Map<String, dynamic> toJson() => {
        'e': expression,
        'a': answer,
        'o': options,
      };

  factory MathQuestion.fromJson(Map<String, dynamic> json) => MathQuestion(
        expression: json['e'] as String,
        answer: json['a'] as int,
        options: (json['o'] as List).map((v) => (v as num).toInt()).toList(),
      );
}

/// Summary of one completed round.
class RoundResult {
  const RoundResult({
    required this.roundNumber,
    required this.game,
    required this.winner,
    required this.reason,
    this.hostDetail = '',
    this.guestDetail = '',
  });

  final int roundNumber;
  final MiniGameType game;
  final MatchSide winner;
  final String reason;
  final String hostDetail;
  final String guestDetail;

  Map<String, dynamic> toJson() => {
        'r': roundNumber,
        'g': game.name,
        'w': winner.name,
        'rs': reason,
        'hd': hostDetail,
        'gd': guestDetail,
      };

  factory RoundResult.fromJson(Map<String, dynamic> json) => RoundResult(
        roundNumber: (json['r'] as num).toInt(),
        game: MiniGameType.values.firstWhere(
          (g) => g.name == json['g'],
          orElse: () => MiniGameType.quickReflex,
        ),
        winner: MatchSide.values.firstWhere(
          (w) => w.name == json['w'],
          orElse: () => MatchSide.draw,
        ),
        reason: (json['rs'] as String?) ?? '',
        hostDetail: (json['hd'] as String?) ?? '',
        guestDetail: (json['gd'] as String?) ?? '',
      );
}

/// Discovered nearby Bluetooth peer room.
class DiscoveredPeer {
  const DiscoveredPeer({
    required this.id,
    required this.name,
    required this.rssi,
  });

  final String id;
  final String name;
  final int rssi;

  int get signalBars {
    if (rssi >= -60) return 3;
    if (rssi >= -78) return 2;
    return 1;
  }

  String get signalLabel {
    if (rssi >= -60) return 'ممتاز';
    if (rssi >= -78) return 'جيد';
    return 'ضعيف';
  }
}

/// High-level Bluetooth transport state.
enum BleConnectionState {
  idle,
  hosting,
  scanning,
  connecting,
  connected,
  disconnected,
  error,
}
