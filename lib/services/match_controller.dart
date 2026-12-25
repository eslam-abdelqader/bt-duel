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

/// Authoritative match state machine coordinating Bluetooth P2P, Same-Device, and Bot duels.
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

  // --- Quick Reflex state ---
  bool reflexGreen = false;
  int? _reflexGreenEpochMs;
  int? hostReflexMs;
  int? guestReflexMs;
  bool hostReflexEarly = false;
  bool guestReflexEarly = false;
  bool _reflexResolved = false;

  // --- Fast Math state ---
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

  // --- Tug of War state ---
  static const double tugDurationSec = 18.0;
  double tugPosition = 0; // -100 = host wins, +100 = guest wins
  double tugSecondsLeft = tugDurationSec;
  bool tugSurgeActive = false;
  int _pendingGuestTugDelta = 0;

  // --- Color Memory state ---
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
      if (playlist.length <= 1) return; // Always keep at least 1 game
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

  /// Starts a new match in Same-Device or Bot mode, or Host-initiated BT mode.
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

  MiniGameType _pickGameForRound(int roundIdx) {
    final pool = playlist.isEmpty ? MiniGameType.values : playlist;
    // Rotate cleanly through chosen mini-games; if tied at match point, pick Reflex!
    if (hostScore == targetWins - 1 &&
        guestScore == targetWins - 1 &&
        pool.contains(MiniGameType.quickReflex)) {
      return MiniGameType.quickReflex;
    }
    return pool[(roundIdx - 1) % pool.length];
  }

  void _startNextRoundAsHost() {
    _cancelRoundTimers();
    roundNumber += 1;
    currentGame = _pickGameForRound(roundNumber);
    lastRoundResult = null;

    final prepData = <String, dynamic>{};
    if (currentGame == MiniGameType.fastMath) {
      mathQuestions = generateMathQuestions(14, random: _rng);
      prepData['qs'] = mathQuestions.map((q) => q.toJson()).toList();
    } else if (currentGame == MiniGameType.colorMemory) {
      memorySequence = List.generate(memoryMaxLen, (_) => _rng.nextInt(4));
      prepData['seq'] = memorySequence;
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
    // Reflex
    reflexGreen = false;
    _reflexGreenEpochMs = null;
    hostReflexMs = null;
    guestReflexMs = null;
    hostReflexEarly = false;
    guestReflexEarly = false;
    _reflexResolved = false;

    // Math
    hostMathIndex = 0;
    guestMathIndex = 0;
    hostMathScore = 0;
    guestMathScore = 0;
    mathSecondsLeft = mathDurationSec;
    hostMathLocked = false;
    guestMathLocked = false;

    // Tug
    tugPosition = 0;
    tugSecondsLeft = tugDurationSec;
    tugSurgeActive = false;
    _pendingGuestTugDelta = 0;

    // Memory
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
    var ticks = 0;
    _gameLoopTimer = Timer.periodic(const Duration(milliseconds: 100), (timer) {
      if (phase != MatchPhase.playing || currentGame != MiniGameType.tugOfWar) {
        timer.cancel();
        return;
      }
      ticks += 1;
      tugSecondsLeft = (tugSecondsLeft - 0.1).clamp(0, tugDurationSec);
      final elapsed = tugDurationSec - tugSecondsLeft;
      tugSurgeActive = (elapsed >= 4.5 && elapsed <= 7.5) || (elapsed >= 11.0 && elapsed <= 14.0);

      if (isHost && playMode == PlayMode.bluetooth && ticks % 1 == 0) {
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
      // Optimistic local feedback for snappy feel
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

    // Flash pad briefly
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
          final sc = (p['sc'] as num?)?.toInt() ?? guestMathScore;
          final qi = (p['qi'] as num?)?.toInt() ?? guestMathIndex;
          guestMathScore = sc;
          guestMathIndex = qi;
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
