import 'package:bt_duel/models/game_models.dart';
import 'package:bt_duel/models/protocol.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('GamePacket protocol', () {
    test('encodes and decodes Arabic player names cleanly with newline framing', () {
      const packet = GamePacket(
        type: PacketTypes.hello,
        payload: {'n': 'أحمد البطل', 'tw': 3, 'g': ['quickReflex', 'tugOfWar']},
      );
      final encoded = packet.encode();
      expect(encoded.endsWith('\n'), isTrue);

      final decoded = GamePacket.tryDecode(encoded);
      expect(decoded, isNotNull);
      expect(decoded!.type, PacketTypes.hello);
      expect(decoded.payload['n'], 'أحمد البطل');
      expect(decoded.payload['tw'], 3);
      expect(decoded.payload['g'], ['quickReflex', 'tugOfWar']);
    });

    test('rejects malformed or empty lines gracefully', () {
      expect(GamePacket.tryDecode(''), isNull);
      expect(GamePacket.tryDecode('   \n'), isNull);
      expect(GamePacket.tryDecode('{bad json'), isNull);
      expect(GamePacket.tryDecode('{"p":{}}'), isNull);
      expect(GamePacket.tryDecode('[1,2,3]'), isNull);
    });

    test('RoundResult round-trips through JSON', () {
      const original = RoundResult(
        roundNumber: 2,
        game: MiniGameType.fastMath,
        winner: MatchSide.guest,
        reason: 'فوز سريع',
        hostDetail: '3/5',
        guestDetail: '5/5',
      );
      final parsed = RoundResult.fromJson(original.toJson());
      expect(parsed.roundNumber, 2);
      expect(parsed.game, MiniGameType.fastMath);
      expect(parsed.winner, MatchSide.guest);
      expect(parsed.reason, 'فوز سريع');
      expect(parsed.hostDetail, '3/5');
      expect(parsed.guestDetail, '5/5');
    });

    test('MathQuestion round-trips through JSON', () {
      const q = MathQuestion(expression: '7 × 8', answer: 56, options: [54, 56, 58, 60]);
      final parsed = MathQuestion.fromJson(q.toJson());
      expect(parsed.expression, '7 × 8');
      expect(parsed.answer, 56);
      expect(parsed.options, [54, 56, 58, 60]);
    });
  });
}
