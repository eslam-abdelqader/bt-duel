import 'dart:convert';

/// Compact newline-delimited JSON packet protocol exchanged over BLE GATT.
/// Keys are intentionally short (`t`, `p`) to minimize BLE payload size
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
  static const String hello = 'hi'; // { n, tw, g }
  static const String ready = 'rd'; // { r: bool }
  static const String config = 'cf'; // { tw, g: [name] }
  static const String ping = 'pg'; // { ts }
  static const String pong = 'po'; // { ts }

  // Match & round orchestration (Host -> Guest)
  static const String matchStart = 'ms'; // { tw, g }
  static const String roundPrep = 'rp'; // { r, g, d }
  static const String roundGo = 'rg'; // { r, ts }
  static const String roundResult = 'rr'; // { res, hs, gs }
  static const String matchOver = 'mo'; // { w, hs, gs, h }
  static const String rematchReq = 'rm'; // { s }
  static const String leaveMatch = 'lv';

  // Quick Reflex
  static const String reflexSignal = 'rxs';
  static const String reflexTap = 'rxt';

  // Fast Math
  static const String mathAnswer = 'ma';
  static const String mathState = 'mst';

  // Tug of War
  static const String tugPull = 'tp';
  static const String tugState = 'ts';

  // Color Memory
  static const String memProgress = 'mp';
  static const String memState = 'mems';

  // Stroop Clash
  static const String stroopProgress = 'sp'; // { sc, qi }
  static const String stroopState = 'sst'; // { hs, gs }

  // Target Hunt
  static const String targetProgress = 'tg'; // { sc }
  static const String targetState = 'tgst'; // { hs, gs }

  // Number Order (1..12)
  static const String orderProgress = 'op'; // { nx, done, ms }
  static const String orderState = 'ost'; // { hn, gn }

  // Higher or Lower
  static const String compareProgress = 'cp'; // { sc, qi }
  static const String compareState = 'cst'; // { hs, gs }
}
