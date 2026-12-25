import 'dart:async';

import 'package:bt_duel/models/game_models.dart';
import 'package:bt_duel/models/protocol.dart';
import 'package:bt_duel/services/bluetooth_service.dart';
import 'package:bt_duel/services/match_controller.dart';
import 'package:flutter_test/flutter_test.dart';

/// In-memory loopback transport connecting two MatchControllers directly.
class FakeP2pTransport implements P2pTransport {
  FakeP2pTransport({FakeP2pTransport? peer}) : _peer = peer {
    if (peer != null) peer._peer = this;
  }

  FakeP2pTransport? _peer;
  final _stateCtrl = StreamController<BleStateEvent>.broadcast();
  final _deviceCtrl = StreamController<DiscoveredPeer>.broadcast();
  final _packetCtrl = StreamController<GamePacket>.broadcast();
  final _btCtrl = StreamController<bool>.broadcast();
  BleConnectionState _state = BleConnectionState.idle;
  String? _peerName;

  @override
  Stream<BleStateEvent> get stateStream => _stateCtrl.stream;
  @override
  Stream<DiscoveredPeer> get deviceStream => _deviceCtrl.stream;
  @override
  Stream<GamePacket> get packetStream => _packetCtrl.stream;
  @override
  Stream<bool> get bluetoothEnabledStream => _btCtrl.stream;
  @override
  BleConnectionState get currentState => _state;
  @override
  String? get peerName => _peerName;
  @override
  bool get isConnected => _state == BleConnectionState.connected;

  void simulateConnected(String peerName) {
    _state = BleConnectionState.connected;
    _peerName = peerName;
    _stateCtrl.add(BleStateEvent(state: BleConnectionState.connected, peerName: peerName));
  }

  @override
  Future<BlePermissionStatus> checkPermissions() async =>
      const BlePermissionStatus(supported: true, granted: true, bluetoothOn: true);
  @override
  Future<bool> requestPermissions() async => true;
  @override
  Future<bool> startHosting(String playerName) async {
    _state = BleConnectionState.hosting;
    _stateCtrl.add(const BleStateEvent(state: BleConnectionState.hosting));
    return true;
  }

  @override
  Future<bool> startScanning() async {
    _state = BleConnectionState.scanning;
    _stateCtrl.add(const BleStateEvent(state: BleConnectionState.scanning));
    return true;
  }

  @override
  Future<void> stopDiscovery() async {}
  @override
  Future<bool> connect(String deviceId) async => true;

  @override
  Future<bool> send(GamePacket packet) async {
    if (!isConnected || _peer == null) return false;
    final decoded = GamePacket.tryDecode(packet.encode());
    if (decoded != null) {
      _peer!._packetCtrl.add(decoded);
    }
    return true;
  }

  @override
  Future<void> disconnect() async {
    _state = BleConnectionState.idle;
    _stateCtrl.add(const BleStateEvent(state: BleConnectionState.idle));
  }

  @override
  void dispose() {
    _stateCtrl.close();
    _deviceCtrl.close();
    _packetCtrl.close();
    _btCtrl.close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('generateMathQuestions produces valid unique 4-option questions', () {
    final qs = generateMathQuestions(10);
    expect(qs.length, 10);
    for (final q in qs) {
      expect(q.options.length, 4);
      expect(q.options.toSet().length, 4);
      expect(q.options.contains(q.answer), isTrue);
    }
  });

  test('Same-device quick reflex false start awards round to opponent', () {
    final transport = FakeP2pTransport();
    final c = MatchController(ble: transport);
    c.playMode = PlayMode.sameDevice;
    c.currentGame = MiniGameType.quickReflex;
    c.phase = MatchPhase.playing;
    c.reflexGreen = false;
    c.roundNumber = 1;

    c.tapReflex(MatchSide.host);
    expect(c.phase, MatchPhase.roundOver);
    expect(c.guestScore, 1);
    expect(c.hostScore, 0);
    expect(c.lastRoundResult?.winner, MatchSide.guest);

    c.dispose();
    transport.dispose();
  });

  test('Tug of War reaches instant victory at -100 threshold', () {
    final transport = FakeP2pTransport();
    final c = MatchController(ble: transport);
    c.playMode = PlayMode.sameDevice;
    c.currentGame = MiniGameType.tugOfWar;
    c.phase = MatchPhase.playing;
    c.roundNumber = 1;
    c.tugPosition = 0;

    for (var i = 0; i < 20; i++) {
      c.pullTug(MatchSide.host);
    }
    expect(c.phase, MatchPhase.roundOver);
    expect(c.hostScore, 1);
    expect(c.lastRoundResult?.winner, MatchSide.host);

    c.dispose();
    transport.dispose();
  });

  test('Color Memory wrong pad immediately awards opponent the round', () {
    final transport = FakeP2pTransport();
    final c = MatchController(ble: transport);
    c.playMode = PlayMode.sameDevice;
    c.currentGame = MiniGameType.colorMemory;
    c.phase = MatchPhase.playing;
    c.roundNumber = 1;
    c.memorySequence = [0, 1, 2, 3, 0, 1, 2];
    c.hostMemShowing = false;
    c.guestMemShowing = false;

    c.tapMemoryPad(MatchSide.guest, 3); // Wrong! Expected 0
    expect(c.phase, MatchPhase.roundOver);
    expect(c.hostScore, 1);
    expect(c.lastRoundResult?.winner, MatchSide.host);

    c.dispose();
    transport.dispose();
  });

  test('Bluetooth loopback syncs handshake, ready check, and config between Host and Guest', () async {
    final hostBt = FakeP2pTransport();
    final guestBt = FakeP2pTransport(peer: hostBt);

    final host = MatchController(ble: hostBt);
    final guest = MatchController(ble: guestBt);
    host.updateLocalName('أحمد');
    guest.updateLocalName('سارة');

    await host.startHostingRoom();
    await guest.startScanningRooms();
    hostBt.simulateConnected('سارة');
    guestBt.simulateConnected('أحمد');
    await Future<void>.delayed(Duration.zero);

    expect(host.remoteName, 'سارة');
    expect(guest.remoteName, 'أحمد');

    host.setTargetWins(4);
    guest.toggleReady();
    await Future<void>.delayed(Duration.zero);

    expect(guest.targetWins, 4);
    expect(host.remoteReady, isTrue);

    host.dispose();
    guest.dispose();
    hostBt.dispose();
    guestBt.dispose();
  });

  test('All 4 new game generators return valid deterministic data', () {
    final stroop = generateStroopQuestions(10);
    expect(stroop.length, 10);
    for (final q in stroop) {
      expect(q.wordIndex, inInclusiveRange(0, 3));
      expect(q.inkIndex, inInclusiveRange(0, 3));
    }

    final spawns = generateTargetSpawns(15);
    expect(spawns.length, 15);
    for (final s in spawns) {
      expect(s.cell, inInclusiveRange(0, 11));
    }

    final board = generateNumberOrderBoard();
    expect(board.length, 12);
    expect(board.toSet().length, 12);

    final compares = generateCompareQuestions(10);
    expect(compares.length, 10);
    for (final cq in compares) {
      expect(cq.winner, inInclusiveRange(-1, 1));
    }
  });

  test('Stroop Clash awards round to first player hitting 6 correct ink taps', () {
    final transport = FakeP2pTransport();
    final c = MatchController(ble: transport);
    c.playMode = PlayMode.sameDevice;
    c.currentGame = MiniGameType.stroopClash;
    c.phase = MatchPhase.playing;
    c.roundNumber = 1;
    c.stroopQuestions = List.generate(8, (i) => StroopQuestion(wordIndex: 0, inkIndex: i % 4));

    for (var i = 0; i < MatchController.stroopTargetScore; i++) {
      c.answerStroop(MatchSide.host, i % 4);
    }
    expect(c.phase, MatchPhase.roundOver);
    expect(c.hostScore, 1);
    expect(c.lastRoundResult?.winner, MatchSide.host);

    c.dispose();
    transport.dispose();
  });

  test('Target Hunt awards +2 for star and -1 for bomb', () {
    final transport = FakeP2pTransport();
    final c = MatchController(ble: transport);
    c.playMode = PlayMode.sameDevice;
    c.currentGame = MiniGameType.targetHunt;
    c.phase = MatchPhase.playing;
    c.roundNumber = 1;
    c.targetSpawns = const [
      TargetSpawn(cell: 2, kind: TargetKind.star),
      TargetSpawn(cell: 5, kind: TargetKind.bomb),
      TargetSpawn(cell: 7, kind: TargetKind.normal),
    ];

    c.tapTargetCell(MatchSide.host, 2);
    expect(c.hostTargetScore, 2);
    c.tapTargetCell(MatchSide.host, 5);
    expect(c.hostTargetScore, 1);
    c.tapTargetCell(MatchSide.host, 7);
    expect(c.hostTargetScore, 2);

    c.dispose();
    transport.dispose();
  });

  test('Number Order completes and wins when 1..12 tapped in order', () {
    final transport = FakeP2pTransport();
    final c = MatchController(ble: transport);
    c.playMode = PlayMode.sameDevice;
    c.currentGame = MiniGameType.numberOrder;
    c.phase = MatchPhase.playing;
    c.roundNumber = 1;
    c.orderBoard = generateNumberOrderBoard();

    for (var n = 1; n <= 12; n++) {
      c.tapOrderNumber(MatchSide.guest, n);
    }
    expect(c.phase, MatchPhase.roundOver);
    expect(c.guestScore, 1);
    expect(c.lastRoundResult?.winner, MatchSide.guest);

    c.dispose();
    transport.dispose();
  });

  test('Higher or Lower wins round after 6 correct comparisons', () {
    final transport = FakeP2pTransport();
    final c = MatchController(ble: transport);
    c.playMode = PlayMode.sameDevice;
    c.currentGame = MiniGameType.higherOrLower;
    c.phase = MatchPhase.playing;
    c.roundNumber = 1;
    c.compareQuestions = List.generate(
      8,
      (_) => const CompareQuestion(leftLabel: '10', rightLabel: '15', leftValue: 10, rightValue: 15),
    );

    for (var i = 0; i < MatchController.compareTargetScore; i++) {
      c.answerCompare(MatchSide.host, 1);
    }
    expect(c.phase, MatchPhase.roundOver);
    expect(c.hostScore, 1);

    c.dispose();
    transport.dispose();
  });
}
