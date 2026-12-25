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

/// Difficulty levels for Bot mode and question scaling.
enum Difficulty {
  easy('سهل', 1.0),
  medium('متوسط', 1.3),
  hard('نار 🔥', 1.6);

  const Difficulty(this.label, this.factor);
  final String label;
  final double factor;
}

/// The 8 competitive mini-games.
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
  ),
  stroopClash(
    title: 'الألوان المخادعة',
    shortTitle: 'المخادع',
    subtitle: 'اضغط على «لون الحبر» مش الكلمة المكتوبة! أول 6 صح يفوز',
    emoji: '🧠',
    icon: Icons.psychology_rounded,
    accent: Color(0xFF9D7BFF),
  ),
  targetHunt(
    title: 'اصطياد الهدف',
    shortTitle: 'الأهداف',
    subtitle: 'اضغط الأهداف المضيئة والنجوم (⭐=2) وابعد عن القنابل (💣)!',
    emoji: '🎯',
    icon: Icons.gps_fixed_rounded,
    accent: Color(0xFFFF7043),
  ),
  numberOrder(
    title: 'أسرع ترتيب',
    shortTitle: 'الترتيب',
    subtitle: 'اضغط الأرقام من 1 إلى 12 بالترتيب أسرع من خصمك!',
    emoji: '🔢',
    icon: Icons.grid_view_rounded,
    accent: Color(0xFF26C6DA),
  ),
  higherOrLower(
    title: 'أكبر قيمة',
    shortTitle: 'المقارنة',
    subtitle: 'اختار الجهة الأكبر قيمة بسرعة (أو يساوي لو متساويين)!',
    emoji: '⚖️',
    icon: Icons.balance_rounded,
    accent: Color(0xFFFFB300),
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
        answer: (json['a'] as num).toInt(),
        options: (json['o'] as List).map((v) => (v as num).toInt()).toList(),
      );
}

/// Represents one Stroop Color Clash prompt: word index vs actual ink color index (0..3).
class StroopQuestion {
  const StroopQuestion({
    required this.wordIndex,
    required this.inkIndex,
  });

  final int wordIndex;
  final int inkIndex;

  Map<String, dynamic> toJson() => {'w': wordIndex, 'i': inkIndex};

  factory StroopQuestion.fromJson(Map<String, dynamic> json) => StroopQuestion(
        wordIndex: (json['w'] as num).toInt(),
        inkIndex: (json['i'] as num).toInt(),
      );
}

/// Kind of spawned cell inside Target Hunt.
enum TargetKind {
  normal, // +1
  star, // +2
  bomb, // -1
}

/// One deterministic spawn step for Target Hunt so both players see the exact same targets.
class TargetSpawn {
  const TargetSpawn({
    required this.cell,
    required this.kind,
  });

  final int cell; // 0..11 (4x3 grid)
  final TargetKind kind;

  Map<String, dynamic> toJson() => {'c': cell, 'k': kind.index};

  factory TargetSpawn.fromJson(Map<String, dynamic> json) => TargetSpawn(
        cell: (json['c'] as num).toInt(),
        kind: TargetKind.values[(json['k'] as num).toInt().clamp(0, TargetKind.values.length - 1)],
      );
}

/// One comparison pair for Higher or Lower Duel.
class CompareQuestion {
  const CompareQuestion({
    required this.leftLabel,
    required this.rightLabel,
    required this.leftValue,
    required this.rightValue,
  });

  final String leftLabel;
  final String rightLabel;
  final int leftValue;
  final int rightValue;

  /// -1 => left is greater, 1 => right is greater, 0 => equal.
  int get winner => leftValue > rightValue ? -1 : (rightValue > leftValue ? 1 : 0);

  Map<String, dynamic> toJson() => {
        'll': leftLabel,
        'rl': rightLabel,
        'lv': leftValue,
        'rv': rightValue,
      };

  factory CompareQuestion.fromJson(Map<String, dynamic> json) => CompareQuestion(
        leftLabel: json['ll'] as String,
        rightLabel: json['rl'] as String,
        leftValue: (json['lv'] as num).toInt(),
        rightValue: (json['rv'] as num).toInt(),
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
