import 'dart:async';

import 'package:flutter/services.dart';

import '../models/game_models.dart';
import '../models/protocol.dart';

class BlePermissionStatus {
  const BlePermissionStatus({
    required this.supported,
    required this.granted,
    required this.bluetoothOn,
  });

  final bool supported;
  final bool granted;
  final bool bluetoothOn;
}

class BleStateEvent {
  const BleStateEvent({
    required this.state,
    this.message,
    this.peerName,
    this.peerId,
  });

  final BleConnectionState state;
  final String? message;
  final String? peerName;
  final String? peerId;
}

/// Abstract transport interface so game logic can run on real BLE or unit-test loopback.
abstract class P2pTransport {
  Stream<BleStateEvent> get stateStream;
  Stream<DiscoveredPeer> get deviceStream;
  Stream<GamePacket> get packetStream;
  Stream<bool> get bluetoothEnabledStream;

  BleConnectionState get currentState;
  String? get peerName;
  bool get isConnected;

  Future<BlePermissionStatus> checkPermissions();
  Future<bool> requestPermissions();
  Future<bool> startHosting(String playerName);
  Future<bool> startScanning();
  Future<void> stopDiscovery();
  Future<bool> connect(String deviceId);
  Future<bool> send(GamePacket packet);
  Future<void> disconnect();
  void dispose();
}

/// Production BLE GATT transport backed by native Kotlin (Android) and Swift (iOS).
class NativeBleP2pService implements P2pTransport {
  NativeBleP2pService() {
    _eventSubscription = _eventChannel.receiveBroadcastStream().listen(
      _onNativeEvent,
      onError: (Object err) {
        _setState(BleConnectionState.error, message: 'خطأ في قناة البلوتوث: $err');
      },
    );
  }

  static const MethodChannel _methodChannel = MethodChannel('com.btduel.bt_duel/ble');
  static const EventChannel _eventChannel = EventChannel('com.btduel.bt_duel/ble_events');

  final _stateController = StreamController<BleStateEvent>.broadcast();
  final _deviceController = StreamController<DiscoveredPeer>.broadcast();
  final _packetController = StreamController<GamePacket>.broadcast();
  final _btEnabledController = StreamController<bool>.broadcast();

  StreamSubscription<dynamic>? _eventSubscription;
  BleConnectionState _state = BleConnectionState.idle;
  String? _peerName;

  @override
  Stream<BleStateEvent> get stateStream => _stateController.stream;

  @override
  Stream<DiscoveredPeer> get deviceStream => _deviceController.stream;

  @override
  Stream<GamePacket> get packetStream => _packetController.stream;

  @override
  Stream<bool> get bluetoothEnabledStream => _btEnabledController.stream;

  @override
  BleConnectionState get currentState => _state;

  @override
  String? get peerName => _peerName;

  @override
  bool get isConnected => _state == BleConnectionState.connected;

  void _setState(BleConnectionState next, {String? message, String? peerName, String? peerId}) {
    _state = next;
    if (peerName != null && peerName.isNotEmpty) {
      _peerName = peerName;
    } else if (next == BleConnectionState.idle || next == BleConnectionState.disconnected) {
      _peerName = null;
    }
    _stateController.add(
      BleStateEvent(state: next, message: message, peerName: _peerName, peerId: peerId),
    );
  }

  void _onNativeEvent(dynamic raw) {
    if (raw is! Map) return;
    final type = raw['type'] as String?;
    switch (type) {
      case 'state':
        final stateStr = raw['state'] as String? ?? 'idle';
        final next = BleConnectionState.values.firstWhere(
          (e) => e.name == stateStr,
          orElse: () => BleConnectionState.idle,
        );
        _setState(
          next,
          message: raw['message'] as String?,
          peerName: raw['peerName'] as String?,
          peerId: raw['peerId'] as String?,
        );
        break;
      case 'deviceFound':
        final id = raw['id'] as String?;
        if (id == null) return;
        _deviceController.add(
          DiscoveredPeer(
            id: id,
            name: (raw['name'] as String?) ?? 'منافس',
            rssi: (raw['rssi'] as num?)?.toInt() ?? -85,
          ),
        );
        break;
      case 'message':
        final data = raw['data'] as String?;
        if (data == null) return;
        final packet = GamePacket.tryDecode(data);
        if (packet != null) {
          _packetController.add(packet);
        }
        break;
      case 'bluetoothState':
        final enabled = raw['enabled'] == true;
        _btEnabledController.add(enabled);
        break;
    }
  }

  @override
  Future<BlePermissionStatus> checkPermissions() async {
    try {
      final res = await _methodChannel.invokeMapMethod<String, dynamic>('checkPermissions');
      return BlePermissionStatus(
        supported: res?['supported'] == true,
        granted: res?['granted'] == true,
        bluetoothOn: res?['bluetoothOn'] == true,
      );
    } on MissingPluginException {
      return const BlePermissionStatus(supported: false, granted: false, bluetoothOn: false);
    }
  }

  @override
  Future<bool> requestPermissions() async {
    try {
      final ok = await _methodChannel.invokeMethod<bool>('requestPermissions');
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> startHosting(String playerName) async {
    try {
      final ok = await _methodChannel.invokeMethod<bool>(
        'startHosting',
        {'playerName': playerName},
      );
      return ok == true;
    } catch (e) {
      _setState(BleConnectionState.error, message: 'تعذر تشغيل استضافة البلوتوث');
      return false;
    }
  }

  @override
  Future<bool> startScanning() async {
    try {
      final ok = await _methodChannel.invokeMethod<bool>('startScanning');
      return ok == true;
    } catch (_) {
      _setState(BleConnectionState.error, message: 'تعذر البحث عبر البلوتوث');
      return false;
    }
  }

  @override
  Future<void> stopDiscovery() async {
    try {
      await _methodChannel.invokeMethod<void>('stopDiscovery');
    } catch (_) {}
  }

  @override
  Future<bool> connect(String deviceId) async {
    try {
      final ok = await _methodChannel.invokeMethod<bool>(
        'connect',
        {'deviceId': deviceId},
      );
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> send(GamePacket packet) async {
    if (!isConnected) return false;
    try {
      final ok = await _methodChannel.invokeMethod<bool>(
        'send',
        {'data': packet.encode()},
      );
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> disconnect() async {
    try {
      await _methodChannel.invokeMethod<void>('disconnect');
    } catch (_) {}
  }

  @override
  void dispose() {
    _eventSubscription?.cancel();
    _stateController.close();
    _deviceController.close();
    _packetController.close();
    _btEnabledController.close();
  }
}
