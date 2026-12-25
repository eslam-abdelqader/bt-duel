import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/game_models.dart';
import '../models/protocol.dart';
import 'bluetooth_service.dart';

/// Generates escalating mental math questions with plausible close distractors.
List<MathQuestion> generateMathQuestions(int count, {Random? random}) {
  final rng = random ?? Random();
  final list = <MathQuestion>[];
  for (var i = 0; i < count; i++) {
    final opRoll = rng.nextInt(i < 2 ? 2 : 3); // Start with +/-, introduce × quickly
    late final String expr;
    late final int answer;

    if (opRoll == 0) {
      final a = 8 + rng.nextInt(25 + i * 4);
      final b = 5 + rng.nextInt(20 + i * 3);
      expr = '$a + $b';
      answer = a + b;
    } else if (opRoll == 1) {
      final a = 18 + rng.nextInt(30 + i * 4);
      final b = 5 + rng.nextInt(a - 8);
      expr = '$a - $b';
      answer = a - b;
    } else {
      final a = 3 + rng.nextInt(6 + (i ~/ 2).clamp(0, 4));
      final b = 3 + rng.nextInt(7 + (i ~/ 3).clamp(0, 3));
      expr = '$a × $b';
      answer = a * b;
    }

    final options = <int>{answer};
    while (options.length < 4) {
      final deltaChoices = [-10, -4, -3, -2, -1, 1, 2, 3, 4, 10];
      final candidate = answer + deltaChoices[rng.nextInt(deltaChoices.length)];
      if (candidate >= 0) {
        options.add(candidate);
      }
    }
    final shuffled = options.toList()..shuffle(rng);
    list.add(MathQuestion(expression: expr, answer: answer, options: shuffled));
  }
  return list;
}

/// Generates Stroop color-clash prompts where the ink color usually conflicts with the word.
List<StroopQuestion> generateStroopQuestions(int count, {Random? random}) {
  final rng = random ?? Random();
  final list = <StroopQuestion>[];
  for (var i = 0; i < count; i++) {
    final word = rng.nextInt(4);
    var ink = rng.nextInt(4);
    // 85% chance of conflicting ink so it stays genuinely tricky
    if (ink == word && rng.nextDouble() < 0.85) {
      ink = (ink + 1 + rng.nextInt(3)) % 4;
    }
    list.add(StroopQuestion(wordIndex: word, inkIndex: ink));
  }
  return list;
}

/// Generates a deterministic list of Target Hunt spawns on a 12-cell (4x3) grid.
List<TargetSpawn> generateTargetSpawns(int count, {Random? random}) {
  final rng = random ?? Random();
  final list = <TargetSpawn>[];
  int? lastCell;
  for (var i = 0; i < count; i++) {
    var cell = rng.nextInt(12);
    if (cell == lastCell) {
      cell = (cell + 1 + rng.nextInt(11)) % 12;
    }
    lastCell = cell;
    final roll = rng.nextDouble();
    final kind = roll < 0.22
        ? TargetKind.bomb
        : (roll < 0.42 ? TargetKind.star : TargetKind.normal);
    list.add(TargetSpawn(cell: cell, kind: kind));
  }
  return list;
}

/// Generates a shuffled 1..12 grid for the Number Order speed race.
List<int> generateNumberOrderBoard({Random? random}) {
  final rng = random ?? Random();
  final board = List<int>.generate(12, (i) => i + 1);
  board.shuffle(rng);
  return board;
}

/// Generates comparison pairs mixing numbers and quick mental-math expressions.
List<CompareQuestion> generateCompareQuestions(int count, {Random? random}) {
  final rng = random ?? Random();
  final list = <CompareQuestion>[];

  (String, int) makeTerm(int level) {
    final roll = rng.nextInt(level < 2 ? 2 : 3);
    if (roll == 0) {
      final a = 8 + rng.nextInt(25 + level * 2);
      final b = 6 + rng.nextInt(20 + level * 2);
      return ('$a + $b', a + b);
    } else if (roll == 1) {
      final a = 24 + rng.nextInt(35 + level * 3);
      final b = 5 + rng.nextInt(18 + level * 2);
      return ('$a - $b', a - b);
    } else {
      final a = 3 + rng.nextInt(7);
      final b = 3 + rng.nextInt(8);
      return ('$a × $b', a * b);
    }
  }

  for (var i = 0; i < count; i++) {
    final left = makeTerm(i);
    var right = makeTerm(i);
    // Keep values close for excitement; allow ~12% true equal pairs as a trap!
    final wantEqual = i >= 2 && rng.nextDouble() < 0.12;
    if (wantEqual) {
      final split = 3 + rng.nextInt((left.$2 ~/ 2).clamp(2, 20));
      right = ('$split + ${left.$2 - split}', left.$2);
    } else if (left.$2 == right.$2) {
      right = ('${right.$1} + 1', right.$2 + 1);
    }
    list.add(CompareQuestion(
      leftLabel: left.$1,
      rightLabel: right.$1,
      leftValue: left.$2,
      rightValue: right.$2,
    ));
  }
  return list;
}

/// Authoritative match state machine coordinating Bluetooth P2P, Same-Device, and Bot duels
/// across all 8 competitive mini-games.
class MatchController extends ChangeNotifier {
  MatchController({
    required this.ble,
    Random? random,
  }) : _rng = random ?? Random() {
    _bleStateSub = ble.stateStream.listen(_onBleState);
    _blePacketSub = ble.packetStream.listen(_onPacket);
    _bleDeviceSub = ble.deviceStream.listen(_onDeviceFound);
  }

  final P2pTransport ble;
  final Random _rng;

  StreamSubscription<BleStateEvent>? _bleStateSub;
  StreamSubscription<GamePacket>? _blePacketSub;
  StreamSubscription<DiscoveredPeer>? _bleDeviceSub;

  // Player & session config
  String localName = 'لاعب 1';
  String remoteName = 'المنافس';
  PlayMode playMode = PlayMode.vsBot;
  PlayerRole localRole = PlayerRole.host;
  Difficulty difficulty = Difficulty.medium;
  int targetWins = 3; // First to 3 wins (Best of 5)
  List<MiniGameType> playlist = List.of(MiniGameType.values);
  bool soundHapticsEnabled = true;

  // Lobby & Bluetooth state
  BleConnectionState bleState = BleConnectionState.idle;
  String bleStatusMessage = '';
  final List<DiscoveredPeer> discoveredPeers = [];
  bool localReady = false;
  bool remoteReady = false;
  int? pingMs;
  String? errorBanner;
  bool opponentDisconnected = false;
  bool remoteRematchRequested = false;
  bool localRematchRequested = false;

  // Match scoreboard
  MatchPhase phase = MatchPhase.idle;
  int roundNumber = 0;
  MiniGameType currentGame = MiniGameType.quickReflex;
  int hostScore = 0;
  int guestScore = 0;
  final List<RoundResult> history = [];
  RoundResult? lastRoundResult;
  MatchSide? matchWinner;
  int countdownValue = 3;

  // Timers
  Timer? _countdownTimer;
  Timer? _roundAdvanceTimer;
  Timer? _pingTimer;
  Timer? _gameLoopTimer;
  Timer? _reflexTimer;
  Timer? _botTimer;
  Timer? _tugFlushTimer;

  // --- 1) Quick Reflex state ---
  bool reflexGreen = false;
  int? _reflexGreenEpochMs;
  int? hostReflexMs;
  int? guestReflexMs;
  bool hostReflexEarly = false;
  bool guestReflexEarly = false;
  bool _reflexResolved = false;

  // --- 2) Fast Math state ---
  static const int mathTargetScore = 5;
  static const int mathDurationSec = 25;
  List<MathQuestion> mathQuestions = [];
  int hostMathIndex = 0;
  int guestMathIndex = 0;
  int hostMathScore = 0;
  int guestMathScore = 0;
  int mathSecondsLeft = mathDurationSec;
  bool hostMathLocked = false;
  bool guestMathLocked = false;

  // --- 3) Tug of War state ---
  static const double tugDurationSec = 18.0;
  double tugPosition = 0; // -100 = host wins, +100 = guest wins
  double tugSecondsLeft = tugDurationSec;
  bool tugSurgeActive = false;
  int _pendingGuestTugDelta = 0;

  // --- 4) Color Memory state ---
  static const int memoryStartLen = 3;
  static const int memoryMaxLen = 7;
  List<int> memorySequence = [];
  int hostMemTargetLen = memoryStartLen;
  int guestMemTargetLen = memoryStartLen;
  int hostMemStep = 0;
  int guestMemStep = 0;
  bool hostMemFailed = false;
  bool guestMemFailed = false;
  bool hostMemShowing = false;
  bool guestMemShowing = false;
  int? hostMemLitPad;
  int? guestMemLitPad;
  Timer? _hostMemSeqTimer;
  Timer? _guestMemSeqTimer;

  // --- 5) Stroop Color Clash state ---
  static const int stroopTargetScore = 6;
  static const int stroopDurationSec = 24;
  List<StroopQuestion> stroopQuestions = [];
  int hostStroopIndex = 0;
  int guestStroopIndex = 0;
  int hostStroopScore = 0;
  int guestStroopScore = 0;
  int stroopSecondsLeft = stroopDurationSec;
  bool hostStroopLocked = false;
  bool guestStroopLocked = false;

  // --- 6) Target Hunt state ---
  static const int targetGoalScore = 12;
  static const int targetDurationSec = 20;
  List<TargetSpawn> targetSpawns = [];
  int hostTargetIdx = 0;
  int guestTargetIdx = 0;
  int hostTargetScore = 0;
  int guestTargetScore = 0;
  int targetSecondsLeft = targetDurationSec;
  bool hostTargetFlashBad = false;
  bool guestTargetFlashBad = false;

  // --- 7) Number Order (1..12) state ---
  static const int orderMaxNumber = 12;
  List<int> orderBoard = [];
  int hostOrderNext = 1;
  int guestOrderNext = 1;
  bool hostOrderWrong = false;
  bool guestOrderWrong = false;
  int? _orderStartEpochMs;

  // --- 8) Higher or Lower state ---
  static const int compareTargetScore = 6;
  static const int compareDurationSec = 24;
  List<CompareQuestion> compareQuestions = [];
  int hostCompareIndex = 0;
  int guestCompareIndex = 0;
  int hostCompareScore = 0;
  int guestCompareScore = 0;
  int compareSecondsLeft = compareDurationSec;
  bool hostCompareLocked = false;
  bool guestCompareLocked = false;

  bool get isHost => playMode != PlayMode.bluetooth || localRole == PlayerRole.host;
  bool get isGuest => playMode == PlayMode.bluetooth && localRole == PlayerRole.guest;

  String get hostDisplayName =>
      playMode == PlayMode.bluetooth
          ? (localRole == PlayerRole.host ? localName : remoteName)
          : localName;

  String get guestDisplayName =>
      playMode == PlayMode.bluetooth
          ? (localRole == PlayerRole.guest ? localName : remoteName)
          : (playMode == PlayMode.vsBot ? 'البوت الذكي (${difficulty.label})' : 'لاعب 2');

  MatchSide get mySide => localRole == PlayerRole.host ? MatchSide.host : MatchSide.guest;

  int get myScore => mySide == MatchSide.host ? hostScore : guestScore;
  int get opponentScore => mySide == MatchSide.host ? guestScore : hostScore;

  // region Setup & Lobby

  void updateLocalName(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    localName = trimmed.length > 14 ? trimmed.substring(0, 14) : trimmed;
    notifyListeners();
  }

  void setTargetWins(int wins) {
    targetWins = wins.clamp(2, 5);
    if (playMode == PlayMode.bluetooth && isHost && ble.isConnected) {
      ble.send(GamePacket(type: PacketTypes.config, payload: {
        'tw': targetWins,
        'g': playlist.map((g) => g.name).toList(),
      }));
    }
    notifyListeners();
  }

  void toggleGameInPlaylist(MiniGameType game) {
    if (playlist.contains(game)) {
      if (playlist.length <= 1) return;
      playlist.remove(game);
    } else {
      playlist.add(game);
    }
    if (playMode == PlayMode.bluetooth && isHost && ble.isConnected) {
      ble.send(GamePacket(type: PacketTypes.config, payload: {
        'tw': targetWins,
        'g': playlist.map((g) => g.name).toList(),
      }));
    }
    notifyListeners();
  }

  void setDifficulty(Difficulty diff) {
    difficulty = diff;
    notifyListeners();
  }

  void toggleHaptics() {
    soundHapticsEnabled = !soundHapticsEnabled;
    notifyListeners();
  }

  void clearError() {
    errorBanner = null;
    notifyListeners();
  }

  void _hapticLight() {
    if (soundHapticsEnabled) HapticFeedback.lightImpact();
  }

  void _hapticMedium() {
    if (soundHapticsEnabled) HapticFeedback.mediumImpact();
  }

  void _hapticHeavy() {
    if (soundHapticsEnabled) HapticFeedback.heavyImpact();
  }

  Future<void> startHostingRoom() async {
    playMode = PlayMode.bluetooth;
    localRole = PlayerRole.host;
    opponentDisconnected = false;
    localReady = false;
    remoteReady = false;
    discoveredPeers.clear();
    bleStatusMessage = 'جاري إنشاء الغرفة...';
    notifyListeners();
    await ble.startHosting(localName);
  }

  Future<void> startScanningRooms() async {
    playMode = PlayMode.bluetooth;
    localRole = PlayerRole.guest;
    opponentDisconnected = false;
    localReady = false;
    remoteReady = false;
    discoveredPeers.clear();
    bleStatusMessage = 'جاري البحث عن غرف قريبة...';
    notifyListeners();
    await ble.startScanning();
  }

  Future<void> connectToPeer(DiscoveredPeer peer) async {
    remoteName = peer.name;
    bleStatusMessage = 'جاري الاتصال بـ ${peer.name}...';
    notifyListeners();
    await ble.connect(peer.id);
  }

  void toggleReady() {
    localReady = !localReady;
    _hapticLight();
    if (playMode == PlayMode.bluetooth && ble.isConnected) {
      ble.send(GamePacket(type: PacketTypes.ready, payload: {'r': localReady}));
    }
    notifyListeners();
  }

  Future<void> disconnectBluetooth() async {
    _stopPing();
    _cancelRoundTimers();
    await ble.disconnect();
    bleState = BleConnectionState.idle;
    bleStatusMessage = '';
    discoveredPeers.clear();
    localReady = false;
    remoteReady = false;
    pingMs = null;
    phase = MatchPhase.idle;
    notifyListeners();
  }

  void _onDeviceFound(DiscoveredPeer peer) {
    final idx = discoveredPeers.indexWhere((p) => p.id == peer.id);
    if (idx >= 0) {
      discoveredPeers[idx] = peer;
    } else {
      discoveredPeers.add(peer);
    }
    discoveredPeers.sort((a, b) => b.rssi.compareTo(a.rssi));
    notifyListeners();
  }

  void _onBleState(BleStateEvent event) {
    bleState = event.state;
    if (event.message != null) {
      bleStatusMessage = event.message!;
    }
    if (event.peerName != null && event.peerName!.isNotEmpty) {
      remoteName = event.peerName!;
    }

    if (event.state == BleConnectionState.connected) {
      opponentDisconnected = false;
      localReady = false;
      remoteReady = false;
      ble.send(GamePacket(type: PacketTypes.hello, payload: {
        'n': localName,
        'tw': targetWins,
        'g': playlist.map((g) => g.name).toList(),
      }));
      _startPing();
    } else if (event.state == BleConnectionState.disconnected) {
      _stopPing();
      if (phase != MatchPhase.idle && phase != MatchPhase.matchOver) {
        opponentDisconnected = true;
        _cancelRoundTimers();
      }
      localReady = false;
      remoteReady = false;
      pingMs = null;
    } else if (event.state == BleConnectionState.error) {
      errorBanner = event.message ?? 'حدث خطأ في البلوتوث';
    }
    notifyListeners();
  }

  void _startPing() {
    _stopPing();
    _pingTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (ble.isConnected) {
        ble.send(GamePacket(
          type: PacketTypes.ping,
          payload: {'ts': DateTime.now().millisecondsSinceEpoch},
        ));
      }
    });
  }

  void _stopPing() {
    _pingTimer?.cancel();
    _pingTimer = null;
  }

  // endregion

  // region Match Orchestration

  void startMatch({PlayMode? mode, MiniGameType? singleGame}) {
    if (mode != null) playMode = mode;
    if (mode == PlayMode.sameDevice || mode == PlayMode.vsBot) {
      localRole = PlayerRole.host;
    }
    if (singleGame != null) {
      playlist = [singleGame];
      targetWins = 2;
    } else if (playlist.isEmpty) {
      playlist = List.of(MiniGameType.values);
    }

    _resetMatchStats();
    opponentDisconnected = false;

    if (playMode == PlayMode.bluetooth) {
      if (!isHost) return;
      ble.send(GamePacket(type: PacketTypes.matchStart, payload: {
        'tw': targetWins,
        'g': playlist.map((g) => g.name).toList(),
      }));
    }

    _startNextRoundAsHost();
  }

  void _resetMatchStats() {
    _cancelRoundTimers();
    hostScore = 0;
    guestScore = 0;
    roundNumber = 0;
    history.clear();
    lastRoundResult = null;
    matchWinner = null;
    localRematchRequested = false;
    remoteRematchRequested = false;
  }

  void requestRematch() {
    _hapticLight();
    if (playMode != PlayMode.bluetooth) {
      startMatch();
      return;
    }
    localRematchRequested = true;
    ble.send(GamePacket(type: PacketTypes.rematchReq, payload: {'s': mySide.name}));
    if (isHost && remoteRematchRequested) {
      startMatch();
    } else {
      notifyListeners();
    }
  }

  void leaveMatch() {
    _cancelRoundTimers();
    if (playMode == PlayMode.bluetooth && ble.isConnected) {
      ble.send(const GamePacket(type: PacketTypes.leaveMatch));
    }
    phase = MatchPhase.idle;
    localReady = false;
    remoteReady = false;
    notifyListeners();
  }

  List<MiniGameType> _shuffledMatchOrder = [];

  MiniGameType _pickGameForRound(int roundIdx) {
    final pool = playlist.isEmpty ? MiniGameType.values : playlist;
    if (roundIdx == 1 || _shuffledMatchOrder.isEmpty) {
      _shuffledMatchOrder = List.of(pool)..shuffle(_rng);
    }
    if (hostScore == targetWins - 1 &&
        guestScore == targetWins - 1 &&
        pool.contains(MiniGameType.quickReflex)) {
      return MiniGameType.quickReflex;
    }
    return _shuffledMatchOrder[(roundIdx - 1) % _shuffledMatchOrder.length];
  }

  void _startNextRoundAsHost() {
    _cancelRoundTimers();
    roundNumber += 1;
    currentGame = _pickGameForRound(roundNumber);
    lastRoundResult = null;

    final prepData = <String, dynamic>{};
    switch (currentGame) {
      case MiniGameType.fastMath:
        mathQuestions = generateMathQuestions(14, random: _rng);
        prepData['qs'] = mathQuestions.map((q) => q.toJson()).toList();
        break;
      case MiniGameType.colorMemory:
        memorySequence = List.generate(memoryMaxLen, (_) => _rng.nextInt(4));
        prepData['seq'] = memorySequence;
        break;
      case MiniGameType.stroopClash:
        stroopQuestions = generateStroopQuestions(16, random: _rng);
        prepData['sq'] = stroopQuestions.map((q) => q.toJson()).toList();
        break;
      case MiniGameType.targetHunt:
        targetSpawns = generateTargetSpawns(30, random: _rng);
        prepData['tg'] = targetSpawns.map((s) => s.toJson()).toList();
        break;
      case MiniGameType.numberOrder:
        orderBoard = generateNumberOrderBoard(random: _rng);
        prepData['ob'] = orderBoard;
        break;
      case MiniGameType.higherOrLower:
        compareQuestions = generateCompareQuestions(16, random: _rng);
        prepData['cq'] = compareQuestions.map((q) => q.toJson()).toList();
        break;
      case MiniGameType.quickReflex:
      case MiniGameType.tugOfWar:
        break;
    }

    _resetStateForCurrentGame();
    phase = MatchPhase.countdown;
    countdownValue = 3;

    if (playMode == PlayMode.bluetooth) {
      ble.send(GamePacket(type: PacketTypes.roundPrep, payload: {
        'r': roundNumber,
        'g': currentGame.name,
        'd': prepData,
      }));
    }

    notifyListeners();
    _runCountdown(() {
      phase = MatchPhase.playing;
      if (playMode == PlayMode.bluetooth) {
        ble.send(GamePacket(type: PacketTypes.roundGo, payload: {
          'r': roundNumber,
          'ts': DateTime.now().millisecondsSinceEpoch,
        }));
      }
      _beginPlayingCurrentGame();
      notifyListeners();
    });
  }

  void _runCountdown(VoidCallback onDone) {
    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(milliseconds: 800), (timer) {
      countdownValue -= 1;
      _hapticLight();
      if (countdownValue <= 0) {
        timer.cancel();
        _hapticMedium();
        onDone();
      } else {
        notifyListeners();
      }
    });
  }

  void _resetStateForCurrentGame() {
    // 1) Reflex
    reflexGreen = false;
    _reflexGreenEpochMs = null;
    hostReflexMs = null;
    guestReflexMs = null;
    hostReflexEarly = false;
    guestReflexEarly = false;
    _reflexResolved = false;

    // 2) Math
    hostMathIndex = 0;
    guestMathIndex = 0;
    hostMathScore = 0;
    guestMathScore = 0;
    mathSecondsLeft = mathDurationSec;
    hostMathLocked = false;
    guestMathLocked = false;

    // 3) Tug
    tugPosition = 0;
    tugSecondsLeft = tugDurationSec;
    tugSurgeActive = false;
    _pendingGuestTugDelta = 0;

    // 4) Memory
    hostMemTargetLen = memoryStartLen;
    guestMemTargetLen = memoryStartLen;
    hostMemStep = 0;
    guestMemStep = 0;
    hostMemFailed = false;
    guestMemFailed = false;
    hostMemShowing = false;
    guestMemShowing = false;
    hostMemLitPad = null;
    guestMemLitPad = null;

    // 5) Stroop
    hostStroopIndex = 0;
    guestStroopIndex = 0;
    hostStroopScore = 0;
    guestStroopScore = 0;
    stroopSecondsLeft = stroopDurationSec;
    hostStroopLocked = false;
    guestStroopLocked = false;

    // 6) Target Hunt
    hostTargetIdx = 0;
    guestTargetIdx = 0;
    hostTargetScore = 0;
    guestTargetScore = 0;
    targetSecondsLeft = targetDurationSec;
    hostTargetFlashBad = false;
    guestTargetFlashBad = false;

    // 7) Number Order
    hostOrderNext = 1;
    guestOrderNext = 1;
    hostOrderWrong = false;
    guestOrderWrong = false;
    _orderStartEpochMs = null;

    // 8) Higher or Lower
    hostCompareIndex = 0;
    guestCompareIndex = 0;
    hostCompareScore = 0;
    guestCompareScore = 0;
    compareSecondsLeft = compareDurationSec;
    hostCompareLocked = false;
    guestCompareLocked = false;
  }

  void _beginPlayingCurrentGame() {
    switch (currentGame) {
      case MiniGameType.quickReflex:
        if (isHost) _startReflexTimer();
        break;
      case MiniGameType.fastMath:
        _startMathTimer();
        if (playMode == PlayMode.vsBot) _scheduleBotMath();
        break;
      case MiniGameType.tugOfWar:
        _startTugLoop();
        if (playMode == PlayMode.vsBot) _startBotTug();
        if (playMode == PlayMode.bluetooth && isGuest) {
          _tugFlushTimer = Timer.periodic(const Duration(milliseconds: 60), (_) {
            if (_pendingGuestTugDelta > 0) {
              final d = _pendingGuestTugDelta;
              _pendingGuestTugDelta = 0;
              ble.send(GamePacket(type: PacketTypes.tugPull, payload: {'d': d}));
            }
          });
        }
        break;
      case MiniGameType.colorMemory:
        _playMemorySequenceFor(MatchSide.host);
        if (playMode == PlayMode.sameDevice) {
          _playMemorySequenceFor(MatchSide.guest);
        } else if (playMode == PlayMode.vsBot) {
          _scheduleBotMemoryLevel();
        }
        break;
      case MiniGameType.stroopClash:
        _startStroopTimer();
        if (playMode == PlayMode.vsBot) _scheduleBotStroop();
        break;
      case MiniGameType.targetHunt:
        _startTargetTimer();
        if (playMode == PlayMode.vsBot) _scheduleBotTarget();
        break;
      case MiniGameType.numberOrder:
        _orderStartEpochMs = DateTime.now().millisecondsSinceEpoch;
        if (playMode == PlayMode.vsBot) _scheduleBotOrder();
        break;
      case MiniGameType.higherOrLower:
        _startCompareTimer();
        if (playMode == PlayMode.vsBot) _scheduleBotCompare();
        break;
    }
  }

  void _finishRound(RoundResult result) {
    if (phase == MatchPhase.roundOver || phase == MatchPhase.matchOver) return;
    _cancelRoundTimers();

    if (result.winner == MatchSide.host) {
      hostScore += 1;
    } else if (result.winner == MatchSide.guest) {
      guestScore += 1;
    }

    lastRoundResult = result;
    history.add(result);
    _hapticHeavy();

    if (playMode == PlayMode.bluetooth && isHost) {
      ble.send(GamePacket(type: PacketTypes.roundResult, payload: {
        'res': result.toJson(),
        'hs': hostScore,
        'gs': guestScore,
      }));
    }

    phase = MatchPhase.roundOver;
    notifyListeners();

    if (isHost) {
      _roundAdvanceTimer = Timer(const Duration(milliseconds: 2600), () {
        if (hostScore >= targetWins || guestScore >= targetWins) {
          _finishMatch();
        } else {
          _startNextRoundAsHost();
        }
      });
    }
  }

  void _finishMatch() {
    _cancelRoundTimers();
    matchWinner = hostScore > guestScore
        ? MatchSide.host
        : (guestScore > hostScore ? MatchSide.guest : MatchSide.draw);
    phase = MatchPhase.matchOver;
    localRematchRequested = false;
    remoteRematchRequested = false;

    if (playMode == PlayMode.bluetooth && isHost) {
      ble.send(GamePacket(type: PacketTypes.matchOver, payload: {
        'w': matchWinner!.name,
        'hs': hostScore,
        'gs': guestScore,
        'h': history.map((r) => r.toJson()).toList(),
      }));
    }
    notifyListeners();
  }

  // endregion

  // region 1) Quick Reflex

  void _startReflexTimer() {
    final delayMs = 1700 + _rng.nextInt(2800);
    _reflexTimer?.cancel();
    _reflexTimer = Timer(Duration(milliseconds: delayMs), () {
      if (phase != MatchPhase.playing || currentGame != MiniGameType.quickReflex) return;
      reflexGreen = true;
      _reflexGreenEpochMs = DateTime.now().millisecondsSinceEpoch;
      _hapticMedium();
      if (playMode == PlayMode.bluetooth) {
        ble.send(const GamePacket(type: PacketTypes.reflexSignal));
      }
      if (playMode == PlayMode.vsBot) {
        final baseMs = switch (difficulty) {
          Difficulty.easy => 460 + _rng.nextInt(260),
          Difficulty.medium => 300 + _rng.nextInt(180),
          Difficulty.hard => 205 + _rng.nextInt(125),
        };
        _botTimer = Timer(Duration(milliseconds: baseMs), () {
          if (phase == MatchPhase.playing && currentGame == MiniGameType.quickReflex) {
            _handleReflexTap(MatchSide.guest, reactionMs: baseMs, early: false);
          }
        });
      }
      notifyListeners();
    });
  }

  void tapReflex(MatchSide side) {
    if (phase != MatchPhase.playing || currentGame != MiniGameType.quickReflex) return;
    if (_reflexResolved) return;

    final early = !reflexGreen;
    final reactionMs = early
        ? 0
        : (DateTime.now().millisecondsSinceEpoch - (_reflexGreenEpochMs ?? DateTime.now().millisecondsSinceEpoch))
            .clamp(50, 9999);

    _hapticMedium();

    if (playMode == PlayMode.bluetooth && isGuest) {
      if (early) {
        guestReflexEarly = true;
      } else {
        guestReflexMs = reactionMs;
      }
      _reflexResolved = true;
      ble.send(GamePacket(type: PacketTypes.reflexTap, payload: {
        'ms': reactionMs,
        'e': early,
      }));
      notifyListeners();
      return;
    }

    _handleReflexTap(side, reactionMs: reactionMs, early: early);
  }

  void _handleReflexTap(MatchSide side, {required int reactionMs, required bool early}) {
    if (_reflexResolved) return;
    _reflexResolved = true;

    if (early) {
      if (side == MatchSide.host) {
        hostReflexEarly = true;
      } else {
        guestReflexEarly = true;
      }
      final winner = side == MatchSide.host ? MatchSide.guest : MatchSide.host;
      final loserName = side == MatchSide.host ? hostDisplayName : guestDisplayName;
      _finishRound(RoundResult(
        roundNumber: roundNumber,
        game: MiniGameType.quickReflex,
        winner: winner,
        reason: '$loserName ضغط قبل الإشارة الخضراء! ❌',
        hostDetail: side == MatchSide.host ? 'ضغط مبكر' : 'فاز بالخطأ',
        guestDetail: side == MatchSide.guest ? 'ضغط مبكر' : 'فاز بالخطأ',
      ));
      return;
    }

    if (side == MatchSide.host) {
      hostReflexMs = reactionMs;
    } else {
      guestReflexMs = reactionMs;
    }

    final winnerName = side == MatchSide.host ? hostDisplayName : guestDisplayName;
    _finishRound(RoundResult(
      roundNumber: roundNumber,
      game: MiniGameType.quickReflex,
      winner: side,
      reason: '$winnerName أسرع في $reactionMs مللي ثانية! ⚡',
      hostDetail: hostReflexMs != null ? '$hostReflexMs ms' : '—',
      guestDetail: guestReflexMs != null ? '$guestReflexMs ms' : '—',
    ));
  }

  // endregion

  // region 2) Fast Math

  void _startMathTimer() {
    _gameLoopTimer?.cancel();
    _gameLoopTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (phase != MatchPhase.playing || currentGame != MiniGameType.fastMath) {
        timer.cancel();
        return;
      }
      mathSecondsLeft -= 1;
      if (mathSecondsLeft <= 0) {
        timer.cancel();
        if (isHost) {
          final winner = hostMathScore > guestMathScore
              ? MatchSide.host
              : (guestMathScore > hostMathScore ? MatchSide.guest : MatchSide.draw);
          _finishRound(RoundResult(
            roundNumber: roundNumber,
            game: MiniGameType.fastMath,
            winner: winner,
            reason: winner == MatchSide.draw
                ? 'تعادل في الحساب السريع ($hostMathScore - $guestMathScore)!'
                : 'انتهى الوقت! النتيجة $hostMathScore - $guestMathScore',
            hostDetail: '$hostMathScore صح',
            guestDetail: '$guestMathScore صح',
          ));
        }
      } else {
        notifyListeners();
      }
    });
  }

  void _scheduleBotMath() {
    final delayMs = switch (difficulty) {
      Difficulty.easy => 3200 + _rng.nextInt(1800),
      Difficulty.medium => 2100 + _rng.nextInt(1200),
      Difficulty.hard => 1300 + _rng.nextInt(900),
    };
    _botTimer?.cancel();
    _botTimer = Timer(Duration(milliseconds: delayMs), () {
      if (phase != MatchPhase.playing || currentGame != MiniGameType.fastMath) return;
      final q = mathQuestions[guestMathIndex % mathQuestions.length];
      final correctChance = switch (difficulty) {
        Difficulty.easy => 0.65,
        Difficulty.medium => 0.80,
        Difficulty.hard => 0.92,
      };
      final ok = _rng.nextDouble() < correctChance;
      answerMath(MatchSide.guest, ok ? q.answer : q.answer + 1);
      if (phase == MatchPhase.playing && currentGame == MiniGameType.fastMath) {
        _scheduleBotMath();
      }
    });
  }

  void answerMath(MatchSide side, int value) {
    if (phase != MatchPhase.playing || currentGame != MiniGameType.fastMath) return;
    final isLocked = side == MatchSide.host ? hostMathLocked : guestMathLocked;
    if (isLocked) return;

    final qIdx = side == MatchSide.host ? hostMathIndex : guestMathIndex;
    if (qIdx >= mathQuestions.length) return;
    final q = mathQuestions[qIdx];
    final ok = value == q.answer;

    if (ok) {
      _hapticLight();
      if (side == MatchSide.host) {
        hostMathScore += 1;
        hostMathIndex = (hostMathIndex + 1) % mathQuestions.length;
      } else {
        guestMathScore += 1;
        guestMathIndex = (guestMathIndex + 1) % mathQuestions.length;
      }
    } else {
      _hapticHeavy();
      if (side == MatchSide.host) {
        hostMathLocked = true;
        Timer(const Duration(milliseconds: 1050), () {
          hostMathLocked = false;
          notifyListeners();
        });
      } else {
        guestMathLocked = true;
        Timer(const Duration(milliseconds: 1050), () {
          guestMathLocked = false;
          notifyListeners();
        });
      }
    }

    if (playMode == PlayMode.bluetooth && isGuest) {
      ble.send(GamePacket(type: PacketTypes.mathAnswer, payload: {
        'ok': ok,
        'sc': guestMathScore,
        'qi': guestMathIndex,
      }));
      notifyListeners();
      return;
    }

    if (playMode == PlayMode.bluetooth && isHost) {
      ble.send(GamePacket(type: PacketTypes.mathState, payload: {
        'hs': hostMathScore,
        'gs': guestMathScore,
      }));
    }

    _checkMathWinner();
    notifyListeners();
  }

  void _checkMathWinner() {
    if (!isHost) return;
    if (hostMathScore >= mathTargetScore) {
      _finishRound(RoundResult(
        roundNumber: roundNumber,
        game: MiniGameType.fastMath,
        winner: MatchSide.host,
        reason: '$hostDisplayName وصل لـ $mathTargetScore إجابات أولاً! 🧮',
        hostDetail: '$hostMathScore / $mathTargetScore',
        guestDetail: '$guestMathScore / $mathTargetScore',
      ));
    } else if (guestMathScore >= mathTargetScore) {
      _finishRound(RoundResult(
        roundNumber: roundNumber,
        game: MiniGameType.fastMath,
        winner: MatchSide.guest,
        reason: '$guestDisplayName وصل لـ $mathTargetScore إجابات أولاً! 🧮',
        hostDetail: '$hostMathScore / $mathTargetScore',
        guestDetail: '$guestMathScore / $mathTargetScore',
      ));
    }
  }

  // endregion

  // region 3) Tug of War

  void _startTugLoop() {
    _gameLoopTimer?.cancel();
    _gameLoopTimer = Timer.periodic(const Duration(milliseconds: 100), (timer) {
      if (phase != MatchPhase.playing || currentGame != MiniGameType.tugOfWar) {
        timer.cancel();
        return;
      }
      tugSecondsLeft = (tugSecondsLeft - 0.1).clamp(0, tugDurationSec);
      final elapsed = tugDurationSec - tugSecondsLeft;
      tugSurgeActive = (elapsed >= 4.5 && elapsed <= 7.5) || (elapsed >= 11.0 && elapsed <= 14.0);

      if (isHost && playMode == PlayMode.bluetooth) {
        ble.send(GamePacket(type: PacketTypes.tugState, payload: {
          'p': tugPosition.round(),
          's': tugSurgeActive,
          'l': double.parse(tugSecondsLeft.toStringAsFixed(1)),
        }));
      }

      if (tugSecondsLeft <= 0 && isHost) {
        timer.cancel();
        final winner = tugPosition < -2
            ? MatchSide.host
            : (tugPosition > 2 ? MatchSide.guest : MatchSide.draw);
        final winnerName = winner == MatchSide.host ? hostDisplayName : guestDisplayName;
        _finishRound(RoundResult(
          roundNumber: roundNumber,
          game: MiniGameType.tugOfWar,
          winner: winner,
          reason: winner == MatchSide.draw
              ? 'تعادل تام في شد الحبل!'
              : '$winnerName سحب الحبل لصالحه مع صفارة النهاية! 🪢',
          hostDetail: tugPosition <= 0 ? 'سحب ${tugPosition.abs().round()}%' : 'خلف ${tugPosition.round()}%',
          guestDetail: tugPosition >= 0 ? 'سحب ${tugPosition.round()}%' : 'خلف ${tugPosition.abs().round()}%',
        ));
        return;
      }
      notifyListeners();
    });
  }

  void _startBotTug() {
    final intervalMs = switch (difficulty) {
      Difficulty.easy => 210,
      Difficulty.medium => 145,
      Difficulty.hard => 105,
    };
    _botTimer?.cancel();
    _botTimer = Timer.periodic(Duration(milliseconds: intervalMs), (timer) {
      if (phase != MatchPhase.playing || currentGame != MiniGameType.tugOfWar) {
        timer.cancel();
        return;
      }
      if (_rng.nextDouble() < 0.85) {
        _applyTugPull(MatchSide.guest, 1);
      }
    });
  }

  void pullTug(MatchSide side) {
    if (phase != MatchPhase.playing || currentGame != MiniGameType.tugOfWar) return;
    _hapticLight();
    if (playMode == PlayMode.bluetooth && isGuest) {
      final step = tugSurgeActive ? 2 : 1;
      _pendingGuestTugDelta += step;
      tugPosition = (tugPosition + step * 5.0).clamp(-100.0, 100.0);
      notifyListeners();
      return;
    }
    _applyTugPull(side, tugSurgeActive ? 2 : 1);
  }

  void _applyTugPull(MatchSide side, int units) {
    final delta = units * 5.0;
    tugPosition = (tugPosition + (side == MatchSide.host ? -delta : delta)).clamp(-100.0, 100.0);
    if (isHost && tugPosition <= -100) {
      _finishRound(RoundResult(
        roundNumber: roundNumber,
        game: MiniGameType.tugOfWar,
        winner: MatchSide.host,
        reason: '$hostDisplayName اكتسح الجولة وسحب الحبل للنهاية! 🪢',
        hostDetail: '100%',
        guestDetail: '—',
      ));
    } else if (isHost && tugPosition >= 100) {
      _finishRound(RoundResult(
        roundNumber: roundNumber,
        game: MiniGameType.tugOfWar,
        winner: MatchSide.guest,
        reason: '$guestDisplayName اكتسح الجولة وسحب الحبل للنهاية! 🪢',
        hostDetail: '—',
        guestDetail: '100%',
      ));
    } else {
      notifyListeners();
    }
  }

  // endregion

  // region 4) Color Memory

  void _playMemorySequenceFor(MatchSide side) {
    final isHostSide = side == MatchSide.host;
    final targetLen = isHostSide ? hostMemTargetLen : guestMemTargetLen;
    final speedMs = (480 - (targetLen - memoryStartLen) * 45).clamp(260, 480);

    if (isHostSide) {
      _hostMemSeqTimer?.cancel();
      hostMemShowing = true;
      hostMemStep = 0;
      hostMemLitPad = null;
    } else {
      _guestMemSeqTimer?.cancel();
      guestMemShowing = true;
      guestMemStep = 0;
      guestMemLitPad = null;
    }
    notifyListeners();

    var index = 0;
    var showingLit = false;
    final timer = Timer.periodic(Duration(milliseconds: speedMs), (t) {
      if (phase != MatchPhase.playing || currentGame != MiniGameType.colorMemory) {
        t.cancel();
        return;
      }
      if (!showingLit) {
        if (index >= targetLen) {
          t.cancel();
          if (isHostSide) {
            hostMemLitPad = null;
            hostMemShowing = false;
          } else {
            guestMemLitPad = null;
            guestMemShowing = false;
          }
          notifyListeners();
          return;
        }
        if (isHostSide) {
          hostMemLitPad = memorySequence[index];
        } else {
          guestMemLitPad = memorySequence[index];
        }
        showingLit = true;
      } else {
        if (isHostSide) {
          hostMemLitPad = null;
        } else {
          guestMemLitPad = null;
        }
        showingLit = false;
        index += 1;
      }
      notifyListeners();
    });

    if (isHostSide) {
      _hostMemSeqTimer = timer;
    } else {
      _guestMemSeqTimer = timer;
    }
  }

  void _scheduleBotMemoryLevel() {
    _botTimer?.cancel();
    final levelTime = guestMemTargetLen * 950 + 700;
    final variance = switch (difficulty) {
      Difficulty.easy => 1400,
      Difficulty.medium => 650,
      Difficulty.hard => 180,
    };
    _botTimer = Timer(Duration(milliseconds: levelTime + _rng.nextInt(variance)), () {
      if (phase != MatchPhase.playing || currentGame != MiniGameType.colorMemory) return;
      final failChance = switch (difficulty) {
        Difficulty.easy => 0.30,
        Difficulty.medium => 0.16,
        Difficulty.hard => 0.06,
      };
      if (_rng.nextDouble() < failChance) {
        guestMemFailed = true;
        _evaluateMemoryOutcome();
      } else if (guestMemTargetLen >= memoryMaxLen) {
        _finishRound(RoundResult(
          roundNumber: roundNumber,
          game: MiniGameType.colorMemory,
          winner: MatchSide.guest,
          reason: '$guestDisplayName أنهى كل مستويات الذاكرة! 🎨',
          hostDetail: 'مستوى $hostMemTargetLen',
          guestDetail: 'مكتمل $memoryMaxLen/$memoryMaxLen',
        ));
      } else {
        guestMemTargetLen += 1;
        notifyListeners();
        _scheduleBotMemoryLevel();
      }
    });
  }

  void tapMemoryPad(MatchSide side, int padIndex) {
    if (phase != MatchPhase.playing || currentGame != MiniGameType.colorMemory) return;
    final showing = side == MatchSide.host ? hostMemShowing : guestMemShowing;
    final failed = side == MatchSide.host ? hostMemFailed : guestMemFailed;
    if (showing || failed) return;

    final step = side == MatchSide.host ? hostMemStep : guestMemStep;
    final targetLen = side == MatchSide.host ? hostMemTargetLen : guestMemTargetLen;
    final expected = memorySequence[step];

    if (side == MatchSide.host) {
      hostMemLitPad = padIndex;
      Timer(const Duration(milliseconds: 150), () {
        if (hostMemLitPad == padIndex) {
          hostMemLitPad = null;
          notifyListeners();
        }
      });
    } else {
      guestMemLitPad = padIndex;
      Timer(const Duration(milliseconds: 150), () {
        if (guestMemLitPad == padIndex) {
          guestMemLitPad = null;
          notifyListeners();
        }
      });
    }

    if (padIndex != expected) {
      _hapticHeavy();
      if (side == MatchSide.host) {
        hostMemFailed = true;
      } else {
        guestMemFailed = true;
      }
      if (playMode == PlayMode.bluetooth && isGuest) {
        ble.send(GamePacket(type: PacketTypes.memProgress, payload: {
          'l': guestMemTargetLen,
          'f': true,
          'd': false,
        }));
      } else {
        _evaluateMemoryOutcome();
      }
      notifyListeners();
      return;
    }

    _hapticLight();
    final nextStep = step + 1;
    if (nextStep >= targetLen) {
      final completedAll = targetLen >= memoryMaxLen;
      if (side == MatchSide.host) {
        hostMemStep = 0;
        if (!completedAll) {
          hostMemTargetLen += 1;
        }
      } else {
        guestMemStep = 0;
        if (!completedAll) {
          guestMemTargetLen += 1;
        }
      }

      if (playMode == PlayMode.bluetooth && isGuest) {
        ble.send(GamePacket(type: PacketTypes.memProgress, payload: {
          'l': guestMemTargetLen,
          'f': false,
          'd': completedAll,
        }));
        if (!completedAll) {
          Timer(const Duration(milliseconds: 550), () {
            if (phase == MatchPhase.playing && currentGame == MiniGameType.colorMemory) {
              _playMemorySequenceFor(MatchSide.guest);
            }
          });
        }
        notifyListeners();
        return;
      }

      if (playMode == PlayMode.bluetooth && isHost) {
        ble.send(GamePacket(type: PacketTypes.memState, payload: {
          'hl': hostMemTargetLen,
          'gl': guestMemTargetLen,
          'hf': hostMemFailed,
          'gf': guestMemFailed,
        }));
      }

      if (completedAll) {
        final winnerName = side == MatchSide.host ? hostDisplayName : guestDisplayName;
        _finishRound(RoundResult(
          roundNumber: roundNumber,
          game: MiniGameType.colorMemory,
          winner: side,
          reason: '$winnerName أكمل كل تسلسل الألوان بنجاح! 🎨',
          hostDetail: 'مستوى $hostMemTargetLen',
          guestDetail: 'مستوى $guestMemTargetLen',
        ));
        return;
      }

      Timer(const Duration(milliseconds: 550), () {
        if (phase == MatchPhase.playing && currentGame == MiniGameType.colorMemory) {
          _playMemorySequenceFor(side);
        }
      });
    } else {
      if (side == MatchSide.host) {
        hostMemStep = nextStep;
      } else {
        guestMemStep = nextStep;
      }
    }
    notifyListeners();
  }

  void _evaluateMemoryOutcome() {
    if (!isHost) return;
    if (hostMemFailed && !guestMemFailed) {
      _finishRound(RoundResult(
        roundNumber: roundNumber,
        game: MiniGameType.colorMemory,
        winner: MatchSide.guest,
        reason: '$hostDisplayName أخطأ في ترتيب الألوان! ❌',
        hostDetail: 'خطأ (مستوى $hostMemTargetLen)',
        guestDetail: 'مستوى $guestMemTargetLen',
      ));
    } else if (guestMemFailed && !hostMemFailed) {
      _finishRound(RoundResult(
        roundNumber: roundNumber,
        game: MiniGameType.colorMemory,
        winner: MatchSide.host,
        reason: '$guestDisplayName أخطأ في ترتيب الألوان! ❌',
        hostDetail: 'مستوى $hostMemTargetLen',
        guestDetail: 'خطأ (مستوى $guestMemTargetLen)',
      ));
    } else if (hostMemFailed && guestMemFailed) {
      _finishRound(RoundResult(
        roundNumber: roundNumber,
        game: MiniGameType.colorMemory,
        winner: MatchSide.draw,
        reason: 'كلا اللاعبين أخطأ في نفس اللحظة!',
        hostDetail: 'مستوى $hostMemTargetLen',
        guestDetail: 'مستوى $guestMemTargetLen',
      ));
    }
  }

  // endregion

  // region 5) Stroop Color Clash

  void _startStroopTimer() {
    _gameLoopTimer?.cancel();
    _gameLoopTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (phase != MatchPhase.playing || currentGame != MiniGameType.stroopClash) {
        timer.cancel();
        return;
      }
      stroopSecondsLeft -= 1;
      if (stroopSecondsLeft <= 0) {
        timer.cancel();
        if (isHost) {
          final winner = hostStroopScore > guestStroopScore
              ? MatchSide.host
              : (guestStroopScore > hostStroopScore ? MatchSide.guest : MatchSide.draw);
          _finishRound(RoundResult(
            roundNumber: roundNumber,
            game: MiniGameType.stroopClash,
            winner: winner,
            reason: winner == MatchSide.draw
                ? 'تعادل في الألوان المخادعة ($hostStroopScore - $guestStroopScore)!'
                : 'انتهى الوقت! النتيجة $hostStroopScore - $guestStroopScore',
            hostDetail: '$hostStroopScore صح',
            guestDetail: '$guestStroopScore صح',
          ));
        }
      } else {
        notifyListeners();
      }
    });
  }

  void _scheduleBotStroop() {
    final delayMs = switch (difficulty) {
      Difficulty.easy => 2400 + _rng.nextInt(1200),
      Difficulty.medium => 1550 + _rng.nextInt(800),
      Difficulty.hard => 950 + _rng.nextInt(550),
    };
    _botTimer?.cancel();
    _botTimer = Timer(Duration(milliseconds: delayMs), () {
      if (phase != MatchPhase.playing || currentGame != MiniGameType.stroopClash) return;
      final q = stroopQuestions[guestStroopIndex % stroopQuestions.length];
      final okChance = switch (difficulty) {
        Difficulty.easy => 0.7,
        Difficulty.medium => 0.84,
        Difficulty.hard => 0.94,
      };
      final chosen = _rng.nextDouble() < okChance ? q.inkIndex : (q.inkIndex + 1) % 4;
      answerStroop(MatchSide.guest, chosen);
      if (phase == MatchPhase.playing && currentGame == MiniGameType.stroopClash) {
        _scheduleBotStroop();
      }
    });
  }

  void answerStroop(MatchSide side, int inkColorIndex) {
    if (phase != MatchPhase.playing || currentGame != MiniGameType.stroopClash) return;
    final locked = side == MatchSide.host ? hostStroopLocked : guestStroopLocked;
    if (locked || stroopQuestions.isEmpty) return;

    final idx = side == MatchSide.host ? hostStroopIndex : guestStroopIndex;
    final q = stroopQuestions[idx % stroopQuestions.length];
    final ok = inkColorIndex == q.inkIndex;

    if (ok) {
      _hapticLight();
      if (side == MatchSide.host) {
        hostStroopScore += 1;
        hostStroopIndex = (hostStroopIndex + 1) % stroopQuestions.length;
      } else {
        guestStroopScore += 1;
        guestStroopIndex = (guestStroopIndex + 1) % stroopQuestions.length;
      }
    } else {
      _hapticHeavy();
      if (side == MatchSide.host) {
        hostStroopLocked = true;
        Timer(const Duration(milliseconds: 900), () {
          hostStroopLocked = false;
          notifyListeners();
        });
      } else {
        guestStroopLocked = true;
        Timer(const Duration(milliseconds: 900), () {
          guestStroopLocked = false;
          notifyListeners();
        });
      }
    }

    if (playMode == PlayMode.bluetooth && isGuest) {
      ble.send(GamePacket(type: PacketTypes.stroopProgress, payload: {
        'sc': guestStroopScore,
        'qi': guestStroopIndex,
      }));
      notifyListeners();
      return;
    }

    if (playMode == PlayMode.bluetooth && isHost) {
      ble.send(GamePacket(type: PacketTypes.stroopState, payload: {
        'hs': hostStroopScore,
        'gs': guestStroopScore,
      }));
    }

    _checkStroopWinner();
    notifyListeners();
  }

  void _checkStroopWinner() {
    if (!isHost) return;
    if (hostStroopScore >= stroopTargetScore) {
      _finishRound(RoundResult(
        roundNumber: roundNumber,
        game: MiniGameType.stroopClash,
        winner: MatchSide.host,
        reason: '$hostDisplayName تفوّق في الألوان المخادعة! 🧠',
        hostDetail: '$hostStroopScore/$stroopTargetScore',
        guestDetail: '$guestStroopScore/$stroopTargetScore',
      ));
    } else if (guestStroopScore >= stroopTargetScore) {
      _finishRound(RoundResult(
        roundNumber: roundNumber,
        game: MiniGameType.stroopClash,
        winner: MatchSide.guest,
        reason: '$guestDisplayName تفوّق في الألوان المخادعة! 🧠',
        hostDetail: '$hostStroopScore/$stroopTargetScore',
        guestDetail: '$guestStroopScore/$stroopTargetScore',
      ));
    }
  }

  // endregion

  // region 6) Target Hunt

  void _startTargetTimer() {
    _gameLoopTimer?.cancel();
    _gameLoopTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (phase != MatchPhase.playing || currentGame != MiniGameType.targetHunt) {
        timer.cancel();
        return;
      }
      targetSecondsLeft -= 1;
      if (targetSecondsLeft <= 0) {
        timer.cancel();
        if (isHost) {
          final winner = hostTargetScore > guestTargetScore
              ? MatchSide.host
              : (guestTargetScore > hostTargetScore ? MatchSide.guest : MatchSide.draw);
          _finishRound(RoundResult(
            roundNumber: roundNumber,
            game: MiniGameType.targetHunt,
            winner: winner,
            reason: winner == MatchSide.draw
                ? 'تعادل في اصطياد الأهداف ($hostTargetScore - $guestTargetScore)!'
                : 'انتهى الوقت! النتيجة $hostTargetScore - $guestTargetScore',
            hostDetail: '$hostTargetScore نقطة',
            guestDetail: '$guestTargetScore نقطة',
          ));
        }
      } else {
        notifyListeners();
      }
    });
  }

  void _scheduleBotTarget() {
    final delayMs = switch (difficulty) {
      Difficulty.easy => 1450 + _rng.nextInt(700),
      Difficulty.medium => 950 + _rng.nextInt(500),
      Difficulty.hard => 620 + _rng.nextInt(330),
    };
    _botTimer?.cancel();
    _botTimer = Timer(Duration(milliseconds: delayMs), () {
      if (phase != MatchPhase.playing || currentGame != MiniGameType.targetHunt) return;
      if (targetSpawns.isNotEmpty) {
        final spawn = targetSpawns[guestTargetIdx % targetSpawns.length];
        if (spawn.kind == TargetKind.bomb) {
          // Bot usually skips bombs cleanly
          if (_rng.nextDouble() < 0.15) {
            tapTargetCell(MatchSide.guest, spawn.cell);
          } else {
            guestTargetIdx = (guestTargetIdx + 1) % targetSpawns.length;
            notifyListeners();
          }
        } else {
          tapTargetCell(MatchSide.guest, spawn.cell);
        }
      }
      if (phase == MatchPhase.playing && currentGame == MiniGameType.targetHunt) {
        _scheduleBotTarget();
      }
    });
  }

  void skipTargetBomb(MatchSide side) {
    if (phase != MatchPhase.playing || currentGame != MiniGameType.targetHunt) return;
    if (targetSpawns.isEmpty) return;
    final idx = side == MatchSide.host ? hostTargetIdx : guestTargetIdx;
    final spawn = targetSpawns[idx % targetSpawns.length];
    if (spawn.kind != TargetKind.bomb) return;
    _hapticLight();
    if (side == MatchSide.host) {
      hostTargetIdx = (hostTargetIdx + 1) % targetSpawns.length;
    } else {
      guestTargetIdx = (guestTargetIdx + 1) % targetSpawns.length;
    }
    notifyListeners();
  }

  void tapTargetCell(MatchSide side, int cellIndex) {
    if (phase != MatchPhase.playing || currentGame != MiniGameType.targetHunt) return;
    if (targetSpawns.isEmpty) return;
    final idx = side == MatchSide.host ? hostTargetIdx : guestTargetIdx;
    final spawn = targetSpawns[idx % targetSpawns.length];
    if (cellIndex != spawn.cell) return;

    final delta = switch (spawn.kind) {
      TargetKind.normal => 1,
      TargetKind.star => 2,
      TargetKind.bomb => -1,
    };

    if (delta < 0) {
      _hapticHeavy();
      if (side == MatchSide.host) {
        hostTargetFlashBad = true;
        Timer(const Duration(milliseconds: 300), () {
          hostTargetFlashBad = false;
          notifyListeners();
        });
      } else {
        guestTargetFlashBad = true;
        Timer(const Duration(milliseconds: 300), () {
          guestTargetFlashBad = false;
          notifyListeners();
        });
      }
    } else {
      _hapticLight();
    }

    if (side == MatchSide.host) {
      hostTargetScore = (hostTargetScore + delta).clamp(0, 99);
      hostTargetIdx = (hostTargetIdx + 1) % targetSpawns.length;
    } else {
      guestTargetScore = (guestTargetScore + delta).clamp(0, 99);
      guestTargetIdx = (guestTargetIdx + 1) % targetSpawns.length;
    }

    if (playMode == PlayMode.bluetooth && isGuest) {
      ble.send(GamePacket(type: PacketTypes.targetProgress, payload: {'sc': guestTargetScore}));
      notifyListeners();
      return;
    }

    if (playMode == PlayMode.bluetooth && isHost) {
      ble.send(GamePacket(type: PacketTypes.targetState, payload: {
        'hs': hostTargetScore,
        'gs': guestTargetScore,
      }));
    }

    _checkTargetWinner();
    notifyListeners();
  }

  void _checkTargetWinner() {
    if (!isHost) return;
    if (hostTargetScore >= targetGoalScore) {
      _finishRound(RoundResult(
        roundNumber: roundNumber,
        game: MiniGameType.targetHunt,
        winner: MatchSide.host,
        reason: '$hostDisplayName جمع $hostTargetScore نقطة أولاً! 🎯',
        hostDetail: '$hostTargetScore/$targetGoalScore',
        guestDetail: '$guestTargetScore/$targetGoalScore',
      ));
    } else if (guestTargetScore >= targetGoalScore) {
      _finishRound(RoundResult(
        roundNumber: roundNumber,
        game: MiniGameType.targetHunt,
        winner: MatchSide.guest,
        reason: '$guestDisplayName جمع $guestTargetScore نقطة أولاً! 🎯',
        hostDetail: '$hostTargetScore/$targetGoalScore',
        guestDetail: '$guestTargetScore/$targetGoalScore',
      ));
    }
  }

  // endregion

  // region 7) Number Order (1..12)

  void _scheduleBotOrder() {
    final stepMs = switch (difficulty) {
      Difficulty.easy => 1250 + _rng.nextInt(550),
      Difficulty.medium => 850 + _rng.nextInt(380),
      Difficulty.hard => 530 + _rng.nextInt(260),
    };
    _botTimer?.cancel();
    _botTimer = Timer(Duration(milliseconds: stepMs), () {
      if (phase != MatchPhase.playing || currentGame != MiniGameType.numberOrder) return;
      tapOrderNumber(MatchSide.guest, guestOrderNext);
      if (phase == MatchPhase.playing && currentGame == MiniGameType.numberOrder) {
        _scheduleBotOrder();
      }
    });
  }

  void tapOrderNumber(MatchSide side, int number) {
    if (phase != MatchPhase.playing || currentGame != MiniGameType.numberOrder) return;
    final expected = side == MatchSide.host ? hostOrderNext : guestOrderNext;
    if (number != expected) {
      _hapticHeavy();
      if (side == MatchSide.host) {
        hostOrderWrong = true;
        Timer(const Duration(milliseconds: 280), () {
          hostOrderWrong = false;
          notifyListeners();
        });
      } else {
        guestOrderWrong = true;
        Timer(const Duration(milliseconds: 280), () {
          guestOrderWrong = false;
          notifyListeners();
        });
      }
      notifyListeners();
      return;
    }

    _hapticLight();
    final finished = expected >= orderMaxNumber;
    final elapsedMs = ((DateTime.now().millisecondsSinceEpoch - (_orderStartEpochMs ?? DateTime.now().millisecondsSinceEpoch)))
        .clamp(100, 99999);

    if (side == MatchSide.host) {
      hostOrderNext = expected + 1;
    } else {
      guestOrderNext = expected + 1;
    }

    if (playMode == PlayMode.bluetooth && isGuest) {
      ble.send(GamePacket(type: PacketTypes.orderProgress, payload: {
        'nx': guestOrderNext,
        'd': finished,
        'ms': elapsedMs,
      }));
      notifyListeners();
      return;
    }

    if (playMode == PlayMode.bluetooth && isHost) {
      ble.send(GamePacket(type: PacketTypes.orderState, payload: {
        'hn': hostOrderNext,
        'gn': guestOrderNext,
      }));
    }

    if (finished && isHost) {
      final secs = (elapsedMs / 1000).toStringAsFixed(1);
      final name = side == MatchSide.host ? hostDisplayName : guestDisplayName;
      _finishRound(RoundResult(
        roundNumber: roundNumber,
        game: MiniGameType.numberOrder,
        winner: side,
        reason: '$name رتّب من 1 لـ 12 في $secs ثانية! 🔢',
        hostDetail: side == MatchSide.host ? '${secs}s' : '${hostOrderNext - 1}/12',
        guestDetail: side == MatchSide.guest ? '${secs}s' : '${guestOrderNext - 1}/12',
      ));
      return;
    }
    notifyListeners();
  }

  // endregion

  // region 8) Higher or Lower

  void _startCompareTimer() {
    _gameLoopTimer?.cancel();
    _gameLoopTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (phase != MatchPhase.playing || currentGame != MiniGameType.higherOrLower) {
        timer.cancel();
        return;
      }
      compareSecondsLeft -= 1;
      if (compareSecondsLeft <= 0) {
        timer.cancel();
        if (isHost) {
          final winner = hostCompareScore > guestCompareScore
              ? MatchSide.host
              : (guestCompareScore > hostCompareScore ? MatchSide.guest : MatchSide.draw);
          _finishRound(RoundResult(
            roundNumber: roundNumber,
            game: MiniGameType.higherOrLower,
            winner: winner,
            reason: winner == MatchSide.draw
                ? 'تعادل في أكبر قيمة ($hostCompareScore - $guestCompareScore)!'
                : 'انتهى الوقت! النتيجة $hostCompareScore - $guestCompareScore',
            hostDetail: '$hostCompareScore صح',
            guestDetail: '$guestCompareScore صح',
          ));
        }
      } else {
        notifyListeners();
      }
    });
  }

  void _scheduleBotCompare() {
    final delayMs = switch (difficulty) {
      Difficulty.easy => 2700 + _rng.nextInt(1300),
      Difficulty.medium => 1750 + _rng.nextInt(900),
      Difficulty.hard => 1100 + _rng.nextInt(600),
    };
    _botTimer?.cancel();
    _botTimer = Timer(Duration(milliseconds: delayMs), () {
      if (phase != MatchPhase.playing || currentGame != MiniGameType.higherOrLower) return;
      final q = compareQuestions[guestCompareIndex % compareQuestions.length];
      final okChance = switch (difficulty) {
        Difficulty.easy => 0.68,
        Difficulty.medium => 0.82,
        Difficulty.hard => 0.92,
      };
      final choice = _rng.nextDouble() < okChance ? q.winner : (q.winner == 1 ? -1 : 1);
      answerCompare(MatchSide.guest, choice);
      if (phase == MatchPhase.playing && currentGame == MiniGameType.higherOrLower) {
        _scheduleBotCompare();
      }
    });
  }

  /// [choice]: -1 = left greater, 0 = equal, 1 = right greater.
  void answerCompare(MatchSide side, int choice) {
    if (phase != MatchPhase.playing || currentGame != MiniGameType.higherOrLower) return;
    final locked = side == MatchSide.host ? hostCompareLocked : guestCompareLocked;
    if (locked || compareQuestions.isEmpty) return;

    final idx = side == MatchSide.host ? hostCompareIndex : guestCompareIndex;
    final q = compareQuestions[idx % compareQuestions.length];
    final ok = choice == q.winner;

    if (ok) {
      _hapticLight();
      if (side == MatchSide.host) {
        hostCompareScore += 1;
        hostCompareIndex = (hostCompareIndex + 1) % compareQuestions.length;
      } else {
        guestCompareScore += 1;
        guestCompareIndex = (guestCompareIndex + 1) % compareQuestions.length;
      }
    } else {
      _hapticHeavy();
      if (side == MatchSide.host) {
        hostCompareLocked = true;
        Timer(const Duration(milliseconds: 950), () {
          hostCompareLocked = false;
          notifyListeners();
        });
      } else {
        guestCompareLocked = true;
        Timer(const Duration(milliseconds: 950), () {
          guestCompareLocked = false;
          notifyListeners();
        });
      }
    }

    if (playMode == PlayMode.bluetooth && isGuest) {
      ble.send(GamePacket(type: PacketTypes.compareProgress, payload: {
        'sc': guestCompareScore,
        'qi': guestCompareIndex,
      }));
      notifyListeners();
      return;
    }

    if (playMode == PlayMode.bluetooth && isHost) {
      ble.send(GamePacket(type: PacketTypes.compareState, payload: {
        'hs': hostCompareScore,
        'gs': guestCompareScore,
      }));
    }

    _checkCompareWinner();
    notifyListeners();
  }

  void _checkCompareWinner() {
    if (!isHost) return;
    if (hostCompareScore >= compareTargetScore) {
      _finishRound(RoundResult(
        roundNumber: roundNumber,
        game: MiniGameType.higherOrLower,
        winner: MatchSide.host,
        reason: '$hostDisplayName حسم تحدي أكبر قيمة! ⚖️',
        hostDetail: '$hostCompareScore/$compareTargetScore',
        guestDetail: '$guestCompareScore/$compareTargetScore',
      ));
    } else if (guestCompareScore >= compareTargetScore) {
      _finishRound(RoundResult(
        roundNumber: roundNumber,
        game: MiniGameType.higherOrLower,
        winner: MatchSide.guest,
        reason: '$guestDisplayName حسم تحدي أكبر قيمة! ⚖️',
        hostDetail: '$hostCompareScore/$compareTargetScore',
        guestDetail: '$guestCompareScore/$compareTargetScore',
      ));
    }
  }

  // endregion

  // region Incoming BLE Packets

  void _onPacket(GamePacket packet) {
    final p = packet.payload;
    switch (packet.type) {
      case PacketTypes.hello:
        final peer = p['n'] as String?;
        if (peer != null && peer.isNotEmpty) {
          remoteName = peer;
        }
        if (isGuest) {
          _applyConfigPayload(p);
        }
        notifyListeners();
        break;

      case PacketTypes.config:
        if (isGuest) {
          _applyConfigPayload(p);
          notifyListeners();
        }
        break;

      case PacketTypes.ready:
        remoteReady = p['r'] == true;
        _hapticLight();
        notifyListeners();
        break;

      case PacketTypes.ping:
        ble.send(GamePacket(type: PacketTypes.pong, payload: {'ts': p['ts']}));
        break;

      case PacketTypes.pong:
        final ts = (p['ts'] as num?)?.toInt();
        if (ts != null) {
          pingMs = (DateTime.now().millisecondsSinceEpoch - ts).clamp(1, 999);
          notifyListeners();
        }
        break;

      case PacketTypes.matchStart:
        if (isGuest) {
          _applyConfigPayload(p);
          _resetMatchStats();
          opponentDisconnected = false;
          notifyListeners();
        }
        break;

      case PacketTypes.roundPrep:
        if (isGuest) {
          _cancelRoundTimers();
          roundNumber = (p['r'] as num?)?.toInt() ?? (roundNumber + 1);
          currentGame = MiniGameType.values.firstWhere(
            (g) => g.name == p['g'],
            orElse: () => MiniGameType.quickReflex,
          );
          final data = (p['d'] as Map?)?.cast<String, dynamic>() ?? const {};
          _resetStateForCurrentGame();
          if (currentGame == MiniGameType.fastMath && data['qs'] is List) {
            mathQuestions = (data['qs'] as List)
                .map((e) => MathQuestion.fromJson((e as Map).cast<String, dynamic>()))
                .toList();
          } else if (currentGame == MiniGameType.colorMemory && data['seq'] is List) {
            memorySequence = (data['seq'] as List).map((e) => (e as num).toInt()).toList();
          } else if (currentGame == MiniGameType.stroopClash && data['sq'] is List) {
            stroopQuestions = (data['sq'] as List)
                .map((e) => StroopQuestion.fromJson((e as Map).cast<String, dynamic>()))
                .toList();
          } else if (currentGame == MiniGameType.targetHunt && data['tg'] is List) {
            targetSpawns = (data['tg'] as List)
                .map((e) => TargetSpawn.fromJson((e as Map).cast<String, dynamic>()))
                .toList();
          } else if (currentGame == MiniGameType.numberOrder && data['ob'] is List) {
            orderBoard = (data['ob'] as List).map((e) => (e as num).toInt()).toList();
          } else if (currentGame == MiniGameType.higherOrLower && data['cq'] is List) {
            compareQuestions = (data['cq'] as List)
                .map((e) => CompareQuestion.fromJson((e as Map).cast<String, dynamic>()))
                .toList();
          }
          lastRoundResult = null;
          phase = MatchPhase.countdown;
          countdownValue = 3;
          notifyListeners();
          _runCountdown(() {});
        }
        break;

      case PacketTypes.roundGo:
        if (isGuest) {
          _countdownTimer?.cancel();
          countdownValue = 0;
          phase = MatchPhase.playing;
          if (currentGame == MiniGameType.colorMemory) {
            _playMemorySequenceFor(MatchSide.guest);
          } else {
            _beginPlayingCurrentGame();
          }
          notifyListeners();
        }
        break;

      case PacketTypes.reflexSignal:
        if (isGuest && currentGame == MiniGameType.quickReflex) {
          reflexGreen = true;
          _reflexGreenEpochMs = DateTime.now().millisecondsSinceEpoch;
          _hapticMedium();
          notifyListeners();
        }
        break;

      case PacketTypes.reflexTap:
        if (isHost && currentGame == MiniGameType.quickReflex) {
          final ms = (p['ms'] as num?)?.toInt() ?? 999;
          final early = p['e'] == true;
          _handleReflexTap(MatchSide.guest, reactionMs: ms, early: early);
        }
        break;

      case PacketTypes.mathAnswer:
        if (isHost && currentGame == MiniGameType.fastMath) {
          guestMathScore = (p['sc'] as num?)?.toInt() ?? guestMathScore;
          guestMathIndex = (p['qi'] as num?)?.toInt() ?? guestMathIndex;
          ble.send(GamePacket(type: PacketTypes.mathState, payload: {
            'hs': hostMathScore,
            'gs': guestMathScore,
          }));
          _checkMathWinner();
          notifyListeners();
        }
        break;

      case PacketTypes.mathState:
        if (isGuest) {
          hostMathScore = (p['hs'] as num?)?.toInt() ?? hostMathScore;
          notifyListeners();
        }
        break;

      case PacketTypes.tugPull:
        if (isHost && currentGame == MiniGameType.tugOfWar) {
          final d = ((p['d'] as num?)?.toInt() ?? 1).clamp(1, 10);
          _applyTugPull(MatchSide.guest, d);
        }
        break;

      case PacketTypes.tugState:
        if (isGuest && currentGame == MiniGameType.tugOfWar) {
          tugPosition = ((p['p'] as num?)?.toDouble() ?? tugPosition).clamp(-100.0, 100.0);
          tugSurgeActive = p['s'] == true;
          tugSecondsLeft = (p['l'] as num?)?.toDouble() ?? tugSecondsLeft;
          notifyListeners();
        }
        break;

      case PacketTypes.memProgress:
        if (isHost && currentGame == MiniGameType.colorMemory) {
          guestMemTargetLen = (p['l'] as num?)?.toInt() ?? guestMemTargetLen;
          final failed = p['f'] == true;
          final done = p['d'] == true;
          if (failed) {
            guestMemFailed = true;
            _evaluateMemoryOutcome();
          } else if (done) {
            _finishRound(RoundResult(
              roundNumber: roundNumber,
              game: MiniGameType.colorMemory,
              winner: MatchSide.guest,
              reason: '$guestDisplayName أكمل كل تسلسل الألوان بنجاح! 🎨',
              hostDetail: 'مستوى $hostMemTargetLen',
              guestDetail: 'مكتمل $memoryMaxLen/$memoryMaxLen',
            ));
          } else {
            ble.send(GamePacket(type: PacketTypes.memState, payload: {
              'hl': hostMemTargetLen,
              'gl': guestMemTargetLen,
              'hf': hostMemFailed,
              'gf': guestMemFailed,
            }));
          }
          notifyListeners();
        }
        break;

      case PacketTypes.memState:
        if (isGuest) {
          hostMemTargetLen = (p['hl'] as num?)?.toInt() ?? hostMemTargetLen;
          hostMemFailed = p['hf'] == true;
          notifyListeners();
        }
        break;

      case PacketTypes.stroopProgress:
        if (isHost && currentGame == MiniGameType.stroopClash) {
          guestStroopScore = (p['sc'] as num?)?.toInt() ?? guestStroopScore;
          guestStroopIndex = (p['qi'] as num?)?.toInt() ?? guestStroopIndex;
          ble.send(GamePacket(type: PacketTypes.stroopState, payload: {
            'hs': hostStroopScore,
            'gs': guestStroopScore,
          }));
          _checkStroopWinner();
          notifyListeners();
        }
        break;

      case PacketTypes.stroopState:
        if (isGuest) {
          hostStroopScore = (p['hs'] as num?)?.toInt() ?? hostStroopScore;
          notifyListeners();
        }
        break;

      case PacketTypes.targetProgress:
        if (isHost && currentGame == MiniGameType.targetHunt) {
          guestTargetScore = (p['sc'] as num?)?.toInt() ?? guestTargetScore;
          ble.send(GamePacket(type: PacketTypes.targetState, payload: {
            'hs': hostTargetScore,
            'gs': guestTargetScore,
          }));
          _checkTargetWinner();
          notifyListeners();
        }
        break;

      case PacketTypes.targetState:
        if (isGuest) {
          hostTargetScore = (p['hs'] as num?)?.toInt() ?? hostTargetScore;
          notifyListeners();
        }
        break;

      case PacketTypes.orderProgress:
        if (isHost && currentGame == MiniGameType.numberOrder) {
          guestOrderNext = (p['nx'] as num?)?.toInt() ?? guestOrderNext;
          final done = p['d'] == true;
          final ms = (p['ms'] as num?)?.toInt() ?? 0;
          if (done) {
            final secs = (ms / 1000).toStringAsFixed(1);
            _finishRound(RoundResult(
              roundNumber: roundNumber,
              game: MiniGameType.numberOrder,
              winner: MatchSide.guest,
              reason: '$guestDisplayName رتّب من 1 لـ 12 في $secs ثانية! 🔢',
              hostDetail: '${hostOrderNext - 1}/12',
              guestDetail: '${secs}s',
            ));
          } else {
            ble.send(GamePacket(type: PacketTypes.orderState, payload: {
              'hn': hostOrderNext,
              'gn': guestOrderNext,
            }));
          }
          notifyListeners();
        }
        break;

      case PacketTypes.orderState:
        if (isGuest) {
          hostOrderNext = (p['hn'] as num?)?.toInt() ?? hostOrderNext;
          notifyListeners();
        }
        break;

      case PacketTypes.compareProgress:
        if (isHost && currentGame == MiniGameType.higherOrLower) {
          guestCompareScore = (p['sc'] as num?)?.toInt() ?? guestCompareScore;
          guestCompareIndex = (p['qi'] as num?)?.toInt() ?? guestCompareIndex;
          ble.send(GamePacket(type: PacketTypes.compareState, payload: {
            'hs': hostCompareScore,
            'gs': guestCompareScore,
          }));
          _checkCompareWinner();
          notifyListeners();
        }
        break;

      case PacketTypes.compareState:
        if (isGuest) {
          hostCompareScore = (p['hs'] as num?)?.toInt() ?? hostCompareScore;
          notifyListeners();
        }
        break;

      case PacketTypes.roundResult:
        if (isGuest) {
          _cancelRoundTimers();
          final resMap = (p['res'] as Map?)?.cast<String, dynamic>();
          if (resMap != null) {
            final res = RoundResult.fromJson(resMap);
            lastRoundResult = res;
            history.add(res);
          }
          hostScore = (p['hs'] as num?)?.toInt() ?? hostScore;
          guestScore = (p['gs'] as num?)?.toInt() ?? guestScore;
          phase = MatchPhase.roundOver;
          _hapticHeavy();
          notifyListeners();
        }
        break;

      case PacketTypes.matchOver:
        if (isGuest) {
          _cancelRoundTimers();
          matchWinner = MatchSide.values.firstWhere(
            (w) => w.name == p['w'],
            orElse: () => MatchSide.draw,
          );
          hostScore = (p['hs'] as num?)?.toInt() ?? hostScore;
          guestScore = (p['gs'] as num?)?.toInt() ?? guestScore;
          if (p['h'] is List) {
            history
              ..clear()
              ..addAll(
                (p['h'] as List).map((e) => RoundResult.fromJson((e as Map).cast<String, dynamic>())),
              );
          }
          localRematchRequested = false;
          remoteRematchRequested = false;
          phase = MatchPhase.matchOver;
          notifyListeners();
        }
        break;

      case PacketTypes.rematchReq:
        remoteRematchRequested = true;
        if (isHost && localRematchRequested && phase == MatchPhase.matchOver) {
          startMatch();
        } else {
          notifyListeners();
        }
        break;

      case PacketTypes.leaveMatch:
        _cancelRoundTimers();
        opponentDisconnected = true;
        notifyListeners();
        break;
    }
  }

  void _applyConfigPayload(Map<String, dynamic> p) {
    final tw = (p['tw'] as num?)?.toInt();
    if (tw != null) targetWins = tw.clamp(2, 5);
    if (p['g'] is List) {
      final parsed = (p['g'] as List)
          .map((e) => MiniGameType.values.where((g) => g.name == e).firstOrNull)
          .whereType<MiniGameType>()
          .toList();
      if (parsed.isNotEmpty) {
        playlist = parsed;
      }
    }
  }

  // endregion

  void _cancelRoundTimers() {
    _countdownTimer?.cancel();
    _countdownTimer = null;
    _roundAdvanceTimer?.cancel();
    _roundAdvanceTimer = null;
    _gameLoopTimer?.cancel();
    _gameLoopTimer = null;
    _reflexTimer?.cancel();
    _reflexTimer = null;
    _botTimer?.cancel();
    _botTimer = null;
    _tugFlushTimer?.cancel();
    _tugFlushTimer = null;
    _hostMemSeqTimer?.cancel();
    _hostMemSeqTimer = null;
    _guestMemSeqTimer?.cancel();
    _guestMemSeqTimer = null;
  }

  @override
  void dispose() {
    _stopPing();
    _cancelRoundTimers();
    _bleStateSub?.cancel();
    _blePacketSub?.cancel();
    _bleDeviceSub?.cancel();
    super.dispose();
  }
}
