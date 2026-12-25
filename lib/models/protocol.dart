import 'dart:convert';

/// Compact newline-delimited JSON packet protocol exchanged over BLE GATT.
/// Keys are intentionally short (`t`, `p`, `s`) to minimize BLE payload size
/// and keep round-trip latency ultra-low.
class GamePacket {
  const GamePacket({
    required this.type,
    this.payload = const {},
  });

  final String type;
  final Map<String, dynamic> payload;

  /// Encodes packet to a single UTF-8 JSON line terminated with `\n`.
  String encode() {
    final map = <String, dynamic>{'t': type};
    if (payload.isNotEmpty) {
      map['p'] = payload;
    }
    return '${jsonEncode(map)}\n';
  }

  /// Decodes a JSON line into a [GamePacket], returning null if malformed.
  static GamePacket? tryDecode(String rawLine) {
    final trimmed = rawLine.trim();
    if (trimmed.isEmpty) return null;
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is! Map<String, dynamic>) return null;
      final type = decoded['t'];
      if (type is! String || type.isEmpty) return null;
      final payload = decoded['p'];
      return GamePacket(
        type: type,
        payload: payload is Map<String, dynamic> ? payload : const {},
      );
    } catch (_) {
      return null;
    }
  }
}

/// Packet type constants shared by Host and Guest.
class PacketTypes {
  // Handshake & lobby
  static const String hello = 'hi'; // { name, targetWins }
  static const String ready = 'rd'; // { ready: bool }
  static const String config = 'cf'; // { targetWins, games: [name] }
  static const String ping = 'pg'; // { ts }
  static const String pong = 'po'; // { ts }

  // Match & round orchestration (Host -> Guest)
  static const String matchStart = 'ms'; // { games, targetWins }
  static const String roundPrep = 'rp'; // { round, game, countdownMs, data }
  static const String roundGo = 'rg'; // { round, ts }
  static const String roundResult = 'rr'; // RoundResult JSON + scores
  static const String matchOver = 'mo'; // { winner, hostScore, guestScore, history }
  static const String rematchReq = 'rm'; // { side }
  static const String leaveMatch = 'lv';

  // Quick Reflex
  static const String reflexSignal = 'rxs'; // Host -> Guest: GREEN NOW!
  static const String reflexTap = 'rxt'; // { ms, early: bool }

  // Fast Math
  static const String mathAnswer = 'ma'; // { ok: bool, score: int, qIdx: int }
  static const String mathState = 'mst'; // Host -> Guest: { hs, gs }

  // Tug of War
  static const String tugPull = 'tp'; // Guest -> Host: { d: int }
  static const String tugState = 'ts'; // Host -> Guest: { pos, surge, left }

  // Color Memory
  static const String memProgress = 'mp'; // { step, len, failed: bool, done: bool, ms }
  static const String memState = 'mems'; // Host -> Guest: { hLen, gLen, hFail, gFail }
}
