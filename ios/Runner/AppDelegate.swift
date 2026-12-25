import CoreBluetooth
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var bleManager: BleP2pManager?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "BleP2pPlugin") {
      bleManager = BleP2pManager(messenger: registrar.messenger())
    }
  }
}

/// Bidirectional CoreBluetooth BLE GATT Peer-to-Peer manager supporting both:
/// - Host mode (CBPeripheralManager + GATT Server + Advertising)
/// - Guest mode (CBCentralManager + Scanner + GATT Client)
///
/// Matches Android BleP2pManager UUIDs and newline-delimited UTF-8 chunk framing.
final class BleP2pManager: NSObject, FlutterStreamHandler, CBPeripheralManagerDelegate, CBCentralManagerDelegate, CBPeripheralDelegate {
  static let methodChannelName = "com.btduel.bt_duel/ble"
  static let eventChannelName = "com.btduel.bt_duel/ble_events"

  static let serviceUUID = CBUUID(string: "8e4c0001-7b3a-4f9e-9c12-5d6f7a8b9c00")
  static let rxCharUUID = CBUUID(string: "8e4c0002-7b3a-4f9e-9c12-5d6f7a8b9c00")
  static let txCharUUID = CBUUID(string: "8e4c0003-7b3a-4f9e-9c12-5d6f7a8b9c00")
  private static let defaultChunkSize = 20

  private enum Role {
    case none
    case host
    case guest
  }

  private let methodChannel: FlutterMethodChannel
  private let eventChannel: FlutterEventChannel
  private var eventSink: FlutterEventSink?

  private var role: Role = .none
  private var chunkSize: Int = BleP2pManager.defaultChunkSize
  private var rxBuffer = Data()
  private var sendQueue: [Data] = []
  private var isWaitingWriteResponse = false

  // Host
  private var peripheralManager: CBPeripheralManager?
  private var txCharacteristic: CBMutableCharacteristic?
  private var subscribedCentral: CBCentral?
  private var pendingHostName: String?

  // Guest
  private var centralManager: CBCentralManager?
  private var discoveredPeripherals: [String: CBPeripheral] = [:]
  private var connectedPeripheral: CBPeripheral?
  private var clientRxCharacteristic: CBCharacteristic?
  private var pendingScan = false

  init(messenger: FlutterBinaryMessenger) {
    methodChannel = FlutterMethodChannel(name: BleP2pManager.methodChannelName, binaryMessenger: messenger)
    eventChannel = FlutterEventChannel(name: BleP2pManager.eventChannelName, binaryMessenger: messenger)
    super.init()
    methodChannel.setMethodCallHandler(handle)
    eventChannel.setStreamHandler(self)
  }

  // MARK: - Flutter Channels

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    eventSink = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    eventSink = nil
    return nil
  }

  private func emit(_ payload: [String: Any?]) {
    DispatchQueue.main.async { [weak self] in
      self?.eventSink?(payload)
    }
  }

  private func emitState(_ state: String, message: String? = nil, peerName: String? = nil, peerId: String? = nil) {
    var map: [String: Any?] = ["type": "state", "state": state]
    if let message { map["message"] = message }
    if let peerName { map["peerName"] = peerName }
    if let peerId { map["peerId"] = peerId }
    emit(map)
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "checkPermissions":
      let auth = CBManager.authorization
      let granted = (auth == .allowedAlways) || (auth == .notDetermined)
      let btOn = (centralManager?.state == .poweredOn) || (peripheralManager?.state == .poweredOn) || (auth == .notDetermined)
      result([
        "supported": true,
        "granted": granted,
        "bluetoothOn": btOn,
      ])
    case "requestPermissions":
      // CoreBluetooth triggers the system permission prompt lazily on manager init.
      if centralManager == nil {
        centralManager = CBCentralManager(delegate: self, queue: nil)
      }
      result(true)
    case "startHosting":
      let args = call.arguments as? [String: Any]
      let name = (args?["playerName"] as? String) ?? "BT Duel"
      result(startHosting(playerName: name))
    case "startScanning":
      result(startScanning())
    case "stopDiscovery":
      peripheralManager?.stopAdvertising()
      centralManager?.stopScan()
      result(nil)
    case "connect":
      let args = call.arguments as? [String: Any]
      if let deviceId = args?["deviceId"] as? String {
        result(connect(deviceId: deviceId))
      } else {
        result(false)
      }
    case "send":
      let args = call.arguments as? [String: Any]
      if let data = args?["data"] as? String {
        result(enqueueMessage(data))
      } else {
        result(false)
      }
    case "disconnect":
      cleanupConnection()
      emitState("idle")
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: - Host (Peripheral / GATT Server)

  private func startHosting(playerName: String) -> Bool {
    cleanupConnection()
    role = .host
    pendingHostName = "BTD-" + String(playerName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(12))
    if peripheralManager == nil {
      peripheralManager = CBPeripheralManager(delegate: self, queue: nil)
    }
    if peripheralManager?.state == .poweredOn {
      setupHostServiceAndAdvertise()
    }
    return true
  }

  private func setupHostServiceAndAdvertise() {
    guard let pm = peripheralManager, pm.state == .poweredOn else { return }
    pm.removeAllServices()

    let rxChar = CBMutableCharacteristic(
      type: BleP2pManager.rxCharUUID,
      properties: [.write, .writeWithoutResponse],
      value: nil,
      permissions: [.writeable]
    )
    let txChar = CBMutableCharacteristic(
      type: BleP2pManager.txCharUUID,
      properties: [.notify, .read],
      value: nil,
      permissions: [.readable]
    )
    txCharacteristic = txChar

    let service = CBMutableService(type: BleP2pManager.serviceUUID, primary: true)
    service.characteristics = [rxChar, txChar]
    pm.add(service)

    let name = pendingHostName ?? "BTD-Player"
    pm.startAdvertising([
      CBAdvertisementDataServiceUUIDsKey: [BleP2pManager.serviceUUID],
      CBAdvertisementDataLocalNameKey: name,
    ])
  }

  func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
    let enabled = peripheral.state == .poweredOn
    emit(["type": "bluetoothState", "enabled": enabled])
    if role == .host {
      if enabled {
        setupHostServiceAndAdvertise()
      } else if peripheral.state == .unauthorized {
        emitState("error", message: "محتاج إذن البلوتوث من الإعدادات")
      } else if peripheral.state == .poweredOff {
        emitState("error", message: "من فضلك شغّل البلوتوث")
      }
    }
  }

  func peripheralManagerDidStartAdvertising(_ peripheral: CBPeripheralManager, error: Error?) {
    if let error {
      emitState("error", message: "فشل بث الغرفة: \(error.localizedDescription)")
    } else {
      emitState("hosting", message: "الغرفة جاهزة — في انتظار خصمك...")
    }
  }

  func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didSubscribeTo characteristic: CBCharacteristic) {
    guard characteristic.uuid == BleP2pManager.txCharUUID else { return }
    subscribedCentral = central
    chunkSize = max(BleP2pManager.defaultChunkSize, min(central.maximumUpdateValueLength, 180))
    peripheral.stopAdvertising()
    sendQueue.removeAll()
    rxBuffer.removeAll()
    emitState("connected", message: "تم الاتصال بالخصم!", peerName: "منافس", peerId: central.identifier.uuidString)
  }

  func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didUnsubscribeFrom characteristic: CBCharacteristic) {
    if subscribedCentral?.identifier == central.identifier {
      subscribedCentral = nil
      sendQueue.removeAll()
      emitState("disconnected", message: "انقطع الاتصال مع الخصم")
    }
  }

  func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
    for request in requests {
      if request.characteristic.uuid == BleP2pManager.rxCharUUID, let value = request.value {
        appendIncomingBytes(value)
      }
      peripheral.respond(to: request, withResult: .success)
    }
  }

  func peripheralManagerIsReady(toUpdateSubscribers peripheral: CBPeripheralManager) {
    pumpSendQueue()
  }

  // MARK: - Guest (Central / Scanner)

  private func startScanning() -> Bool {
    cleanupConnection()
    role = .guest
    discoveredPeripherals.removeAll()
    pendingScan = true
    if centralManager == nil {
      centralManager = CBCentralManager(delegate: self, queue: nil)
    }
    if centralManager?.state == .poweredOn {
      beginScan()
    }
    return true
  }

  private func beginScan() {
    guard let cm = centralManager, cm.state == .poweredOn else { return }
    pendingScan = false
    cm.scanForPeripherals(
      withServices: [BleP2pManager.serviceUUID],
      options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
    )
    emitState("scanning", message: "جاري البحث عن غرف قريبة...")
  }

  private func connect(deviceId: String) -> Bool {
    guard let cm = centralManager, let peripheral = discoveredPeripherals[deviceId] else {
      return false
    }
    cm.stopScan()
    role = .guest
    connectedPeripheral = peripheral
    peripheral.delegate = self
    let cleanName = (peripheral.name ?? "مضيف").replacingOccurrences(of: "BTD-", with: "")
    emitState("connecting", message: "جاري الاتصال بالغرفة...", peerName: cleanName, peerId: deviceId)
    cm.connect(peripheral, options: nil)
    return true
  }

  func centralManagerDidUpdateState(_ central: CBCentralManager) {
    let enabled = central.state == .poweredOn
    emit(["type": "bluetoothState", "enabled": enabled])
    if role == .guest {
      if enabled && pendingScan {
        beginScan()
      } else if central.state == .unauthorized {
        emitState("error", message: "محتاج إذن البلوتوث من الإعدادات")
      } else if central.state == .poweredOff {
        emitState("error", message: "من فضلك شغّل البلوتوث")
      }
    }
  }

  func centralManager(
    _ central: CBCentralManager,
    didDiscover peripheral: CBPeripheral,
    advertisementData: [String: Any],
    rssi RSSI: NSNumber
  ) {
    let id = peripheral.identifier.uuidString
    discoveredPeripherals[id] = peripheral
    let rawName = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name ?? "منافس"
    let cleanName = rawName.replacingOccurrences(of: "BTD-", with: "")
    emit([
      "type": "deviceFound",
      "id": id,
      "name": cleanName.isEmpty ? "منافس" : cleanName,
      "rssi": RSSI.intValue,
    ])
  }

  func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
    chunkSize = max(BleP2pManager.defaultChunkSize, min(peripheral.maximumWriteValueLength(for: .withResponse), 180))
    peripheral.discoverServices([BleP2pManager.serviceUUID])
  }

  func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
    emitState("error", message: "فشل الاتصال بالجهاز، جرّب تاني")
    cleanupConnection()
  }

  func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
    if connectedPeripheral?.identifier == peripheral.identifier {
      connectedPeripheral = nil
      clientRxCharacteristic = nil
      sendQueue.removeAll()
      emitState("disconnected", message: "انقطع الاتصال مع المضيف")
    }
  }

  func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
    guard error == nil, let services = peripheral.services else {
      emitState("error", message: "تعذر العثور على خدمة اللعبة")
      cleanupConnection()
      return
    }
    for service in services where service.uuid == BleP2pManager.serviceUUID {
      peripheral.discoverCharacteristics([BleP2pManager.rxCharUUID, BleP2pManager.txCharUUID], for: service)
    }
  }

  func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
    guard error == nil, let chars = service.characteristics else {
      emitState("error", message: "قنوات الاتصال غير مكتملة")
      cleanupConnection()
      return
    }
    for char in chars {
      if char.uuid == BleP2pManager.rxCharUUID {
        clientRxCharacteristic = char
      } else if char.uuid == BleP2pManager.txCharUUID {
        peripheral.setNotifyValue(true, for: char)
      }
    }
  }

  func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
    if error == nil && characteristic.uuid == BleP2pManager.txCharUUID && characteristic.isNotifying {
      let cleanName = (peripheral.name ?? "مضيف").replacingOccurrences(of: "BTD-", with: "")
      emitState("connected", message: "تم الاتصال بالمضيف!", peerName: cleanName, peerId: peripheral.identifier.uuidString)
    }
  }

  func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
    guard error == nil, characteristic.uuid == BleP2pManager.txCharUUID, let value = characteristic.value else {
      return
    }
    appendIncomingBytes(value)
  }

  func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
    isWaitingWriteResponse = false
    pumpSendQueue()
  }

  // MARK: - Framing & Queueing

  private func appendIncomingBytes(_ data: Data) {
    rxBuffer.append(data)
    while let nlIndex = rxBuffer.firstIndex(of: 0x0A) {
      let frameData = rxBuffer.subdata(in: rxBuffer.startIndex..<nlIndex)
      rxBuffer.removeSubrange(rxBuffer.startIndex...nlIndex)
      if let line = String(data: frameData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
         !line.isEmpty {
        emit(["type": "message", "data": line])
      }
    }
  }

  private func enqueueMessage(_ raw: String) -> Bool {
    let normalized = raw.hasSuffix("\n") ? raw : raw + "\n"
    guard let bytes = normalized.data(using: .utf8) else { return false }

    switch role {
    case .host:
      guard subscribedCentral != nil, txCharacteristic != nil else { return false }
    case .guest:
      guard connectedPeripheral != nil, clientRxCharacteristic != nil else { return false }
    case .none:
      return false
    }

    var offset = 0
    while offset < bytes.count {
      let end = min(offset + chunkSize, bytes.count)
      sendQueue.append(bytes.subdata(in: offset..<end))
      offset = end
    }
    pumpSendQueue()
    return true
  }

  private func pumpSendQueue() {
    while !sendQueue.isEmpty {
      let chunk = sendQueue[0]
      switch role {
      case .host:
        guard let pm = peripheralManager, let tx = txCharacteristic, let central = subscribedCentral else {
          sendQueue.removeAll()
          return
        }
        let sent = pm.updateValue(chunk, for: tx, onSubscribedCentrals: [central])
        if sent {
          sendQueue.removeFirst()
        } else {
          // Wait for peripheralManagerIsReady(toUpdateSubscribers:)
          return
        }
      case .guest:
        if isWaitingWriteResponse { return }
        guard let peripheral = connectedPeripheral, let rx = clientRxCharacteristic else {
          sendQueue.removeAll()
          return
        }
        sendQueue.removeFirst()
        isWaitingWriteResponse = true
        peripheral.writeValue(chunk, for: rx, type: .withResponse)
        return
      case .none:
        sendQueue.removeAll()
        return
      }
    }
  }

  private func cleanupConnection() {
    pendingScan = false
    peripheralManager?.stopAdvertising()
    centralManager?.stopScan()
    sendQueue.removeAll()
    isWaitingWriteResponse = false
    rxBuffer.removeAll()

    if let p = connectedPeripheral {
      centralManager?.cancelPeripheralConnection(p)
    }
    connectedPeripheral = nil
    clientRxCharacteristic = nil
    subscribedCentral = nil
    txCharacteristic = nil
    role = .none
  }
}
