package com.btduel.bt_duel

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.bluetooth.*
import android.bluetooth.le.*
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelUuid
import android.util.Log
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.nio.charset.StandardCharsets
import java.util.ArrayDeque
import java.util.UUID

/**
 * Bidirectional BLE GATT Peer-to-Peer manager supporting both:
 * - Host mode (GATT Server + BLE Advertiser)
 * - Guest mode (BLE Scanner + GATT Client)
 *
 * Compatible with Android <-> Android and Android <-> iOS using the same
 * service/characteristic UUIDs and newline-delimited UTF-8 chunk framing.
 */
class BleP2pManager(
    private val activity: Activity,
    messenger: BinaryMessenger
) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    companion object {
        private const val TAG = "BleP2pManager"
        const val METHOD_CHANNEL = "com.btduel.bt_duel/ble"
        const val EVENT_CHANNEL = "com.btduel.bt_duel/ble_events"
        const val PERMISSION_REQUEST_CODE = 4207

        val SERVICE_UUID: UUID = UUID.fromString("8e4c0001-7b3a-4f9e-9c12-5d6f7a8b9c00")
        val RX_CHAR_UUID: UUID = UUID.fromString("8e4c0002-7b3a-4f9e-9c12-5d6f7a8b9c00") // Guest -> Host
        val TX_CHAR_UUID: UUID = UUID.fromString("8e4c0003-7b3a-4f9e-9c12-5d6f7a8b9c00") // Host -> Guest
        val CCCD_UUID: UUID = UUID.fromString("00002902-0000-1000-8000-00805f9b34fb")
        private const val DEFAULT_CHUNK_SIZE = 20
        private const val REQUESTED_MTU = 247
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val methodChannel = MethodChannel(messenger, METHOD_CHANNEL)
    private val eventChannel = EventChannel(messenger, EVENT_CHANNEL)
    private var eventSink: EventChannel.EventSink? = null

    private val bluetoothManager: BluetoothManager? =
        activity.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
    private val bluetoothAdapter: BluetoothAdapter?
        get() = bluetoothManager?.adapter

    private var pendingPermissionResult: MethodChannel.Result? = null
    private var receiverRegistered = false

    // Role state
    private enum class Role { NONE, HOST, GUEST }
    private var role = Role.NONE
    private var negotiatedChunkSize = DEFAULT_CHUNK_SIZE
    private val rxByteBuffer = java.io.ByteArrayOutputStream()

    // Outgoing chunk queue (serialized to avoid dropped GATT packets)
    private val sendQueue: ArrayDeque<ByteArray> = ArrayDeque()
    private var isSendingChunk = false

    // Host (Peripheral / GATT Server)
    private var gattServer: BluetoothGattServer? = null
    private var advertiser: BluetoothLeAdvertiser? = null
    private var txCharacteristic: BluetoothGattCharacteristic? = null
    private var connectedGuest: BluetoothDevice? = null
    private var isAdvertising = false

    // Guest (Central / Scanner / GATT Client)
    private var scanner: BluetoothLeScanner? = null
    private var gattClient: BluetoothGatt? = null
    private var clientRxCharacteristic: BluetoothGattCharacteristic? = null
    private var isScanning = false
    private val discoveredDevices = mutableMapOf<String, BluetoothDevice>()

    private val btStateReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action == BluetoothAdapter.ACTION_STATE_CHANGED) {
                val state = intent.getIntExtra(BluetoothAdapter.EXTRA_STATE, BluetoothAdapter.ERROR)
                val enabled = state == BluetoothAdapter.STATE_ON
                emit(mapOf("type" to "bluetoothState", "enabled" to enabled))
                if (!enabled) {
                    cleanupConnection()
                    emitState("error", "البلوتوث اتقفل، شغّله تاني")
                }
            }
        }
    }

    init {
        methodChannel.setMethodCallHandler(this)
        eventChannel.setStreamHandler(this)
        registerBtReceiver()
    }

    private fun registerBtReceiver() {
        if (!receiverRegistered) {
            val filter = IntentFilter(BluetoothAdapter.ACTION_STATE_CHANGED)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                activity.registerReceiver(btStateReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
            } else {
                activity.registerReceiver(btStateReceiver, filter)
            }
            receiverRegistered = true
        }
    }

    fun dispose() {
        cleanupConnection()
        if (receiverRegistered) {
            try {
                activity.unregisterReceiver(btStateReceiver)
            } catch (_: Exception) {
            }
            receiverRegistered = false
        }
        methodChannel.setMethodCallHandler(null)
        eventChannel.setStreamHandler(null)
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }

    private fun emit(payload: Map<String, Any?>) {
        mainHandler.post {
            eventSink?.success(payload)
        }
    }

    private fun emitState(
        state: String,
        message: String? = null,
        peerName: String? = null,
        peerId: String? = null
    ) {
        val map = mutableMapOf<String, Any?>("type" to "state", "state" to state)
        if (message != null) map["message"] = message
        if (peerName != null) map["peerName"] = peerName
        if (peerId != null) map["peerId"] = peerId
        emit(map)
    }

    private fun requiredPermissions(): Array<String> {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            arrayOf(
                Manifest.permission.BLUETOOTH_SCAN,
                Manifest.permission.BLUETOOTH_ADVERTISE,
                Manifest.permission.BLUETOOTH_CONNECT
            )
        } else {
            arrayOf(
                Manifest.permission.ACCESS_FINE_LOCATION
            )
        }
    }

    private fun hasPermissions(): Boolean {
        return requiredPermissions().all {
            ContextCompat.checkSelfPermission(activity, it) == PackageManager.PERMISSION_GRANTED
        }
    }

    fun onRequestPermissionsResult(requestCode: Int, grantResults: IntArray): Boolean {
        if (requestCode != PERMISSION_REQUEST_CODE) return false
        val granted = grantResults.isNotEmpty() && grantResults.all { it == PackageManager.PERMISSION_GRANTED }
        pendingPermissionResult?.success(granted)
        pendingPermissionResult = null
        return true
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "checkPermissions" -> {
                val adapter = bluetoothAdapter
                val supported = adapter != null &&
                    activity.packageManager.hasSystemFeature(PackageManager.FEATURE_BLUETOOTH_LE)
                result.success(
                    mapOf(
                        "supported" to supported,
                        "granted" to hasPermissions(),
                        "bluetoothOn" to (adapter?.isEnabled == true)
                    )
                )
            }
            "requestPermissions" -> {
                if (hasPermissions()) {
                    result.success(true)
                    return
                }
                pendingPermissionResult = result
                ActivityCompat.requestPermissions(activity, requiredPermissions(), PERMISSION_REQUEST_CODE)
            }
            "startHosting" -> {
                val playerName = call.argument<String>("playerName") ?: "BT Duel"
                result.success(startHosting(playerName))
            }
            "startScanning" -> {
                result.success(startScanning())
            }
            "stopDiscovery" -> {
                stopAdvertising()
                stopScanning()
                result.success(null)
            }
            "connect" -> {
                val deviceId = call.argument<String>("deviceId")
                if (deviceId == null) {
                    result.success(false)
                } else {
                    result.success(connectToDevice(deviceId))
                }
            }
            "send" -> {
                val data = call.argument<String>("data")
                if (data == null) {
                    result.success(false)
                } else {
                    result.success(enqueueMessage(data))
                }
            }
            "disconnect" -> {
                cleanupConnection()
                emitState("idle")
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    // region Host (GATT Server + Advertiser)

    @SuppressLint("MissingPermission")
    private fun startHosting(playerName: String): Boolean {
        if (!hasPermissions()) {
            emitState("error", "محتاج إذن البلوتوث الأول")
            return false
        }
        val adapter = bluetoothAdapter
        if (adapter == null || !adapter.isEnabled) {
            emitState("error", "من فضلك شغّل البلوتوث")
            return false
        }
        if (!adapter.isMultipleAdvertisementSupported) {
            emitState("error", "جهازك لا يدعم استضافة البلوتوث، جرّب الانضمام لغرفة")
            return false
        }

        cleanupConnection()
        role = Role.HOST
        negotiatedChunkSize = DEFAULT_CHUNK_SIZE

        try {
            val safeName = playerName.trim().take(12).ifEmpty { "BT Duel" }
            try {
                adapter.name = "BTD-$safeName"
            } catch (_: Exception) {
                // Some OEM builds disallow programmatically changing adapter name
            }

            gattServer = bluetoothManager?.openGattServer(activity, gattServerCallback)
            if (gattServer == null) {
                emitState("error", "تعذر فتح سيرفر البلوتوث")
                return false
            }

            val service = BluetoothGattService(SERVICE_UUID, BluetoothGattService.SERVICE_TYPE_PRIMARY)

            val rxChar = BluetoothGattCharacteristic(
                RX_CHAR_UUID,
                BluetoothGattCharacteristic.PROPERTY_WRITE or
                    BluetoothGattCharacteristic.PROPERTY_WRITE_NO_RESPONSE,
                BluetoothGattCharacteristic.PERMISSION_WRITE
            )

            val txChar = BluetoothGattCharacteristic(
                TX_CHAR_UUID,
                BluetoothGattCharacteristic.PROPERTY_NOTIFY or
                    BluetoothGattCharacteristic.PROPERTY_READ,
                BluetoothGattCharacteristic.PERMISSION_READ
            )
            val cccd = BluetoothGattDescriptor(
                CCCD_UUID,
                BluetoothGattDescriptor.PERMISSION_READ or BluetoothGattDescriptor.PERMISSION_WRITE
            )
            txChar.addDescriptor(cccd)
            txCharacteristic = txChar

            service.addCharacteristic(rxChar)
            service.addCharacteristic(txChar)
            gattServer?.addService(service)

            advertiser = adapter.bluetoothLeAdvertiser
            if (advertiser == null) {
                emitState("error", "تعذر بدء البث عبر البلوتوث")
                return false
            }

            val settings = AdvertiseSettings.Builder()
                .setAdvertiseMode(AdvertiseSettings.ADVERTISE_MODE_LOW_LATENCY)
                .setTxPowerLevel(AdvertiseSettings.ADVERTISE_TX_POWER_HIGH)
                .setConnectable(true)
                .build()

            // Keep 128-bit UUID in main advertisement and device name in scan response
            // to stay strictly under the 31-byte legacy BLE advertisement payload limit.
            val advData = AdvertiseData.Builder()
                .setIncludeDeviceName(false)
                .setIncludeTxPowerLevel(false)
                .addServiceUuid(ParcelUuid(SERVICE_UUID))
                .build()

            val scanResponse = AdvertiseData.Builder()
                .setIncludeDeviceName(true)
                .build()

            advertiser?.startAdvertising(settings, advData, scanResponse, advertiseCallback)
            return true
        } catch (e: Exception) {
            Log.e(TAG, "startHosting failed", e)
            emitState("error", "حدث خطأ أثناء إنشاء الغرفة: ${e.message}")
            cleanupConnection()
            return false
        }
    }

    private val advertiseCallback = object : AdvertiseCallback() {
        override fun onStartSuccess(settingsInEffect: AdvertiseSettings?) {
            isAdvertising = true
            emitState("hosting", "الغرفة جاهزة — في انتظار خصمك...")
        }

        override fun onStartFailure(errorCode: Int) {
            isAdvertising = false
            val msg = when (errorCode) {
                ADVERTISE_FAILED_DATA_TOO_LARGE -> "بيانات البث أكبر من الحد المسموح"
                ADVERTISE_FAILED_TOO_MANY_ADVERTISERS -> "عدد الإعلانات كثير، حاول مرة أخرى"
                ADVERTISE_FAILED_FEATURE_UNSUPPORTED -> "جهازك لا يدعم استضافة البلوتوث"
                else -> "فشل بث الغرفة (كود $errorCode)"
            }
            emitState("error", msg)
        }
    }

    @SuppressLint("MissingPermission")
    private fun stopAdvertising() {
        if (isAdvertising) {
            try {
                advertiser?.stopAdvertising(advertiseCallback)
            } catch (_: Exception) {
            }
            isAdvertising = false
        }
    }

    private val gattServerCallback = object : BluetoothGattServerCallback() {
        @SuppressLint("MissingPermission")
        override fun onConnectionStateChange(device: BluetoothDevice, status: Int, newState: Int) {
            if (newState == BluetoothProfile.STATE_CONNECTED) {
                if (connectedGuest != null && connectedGuest?.address != device.address) {
                    // Only allow 1 opponent in a 1v1 duel
                    gattServer?.cancelConnection(device)
                    return
                }
                connectedGuest = device
                mainHandler.post {
                    sendQueue.clear()
                    isSendingChunk = false
                }
                synchronized(rxByteBuffer) { rxByteBuffer.reset() }
                stopAdvertising()
                emitState(
                    state = "connecting",
                    message = "جاري تجهيز الاتصال...",
                    peerName = device.name ?: "لاعب",
                    peerId = device.address
                )
            } else if (newState == BluetoothProfile.STATE_DISCONNECTED) {
                if (connectedGuest?.address == device.address) {
                    connectedGuest = null
                    mainHandler.post {
                        sendQueue.clear()
                        isSendingChunk = false
                    }
                    synchronized(rxByteBuffer) { rxByteBuffer.reset() }
                    emitState("disconnected", "انقطع الاتصال مع الخصم")
                }
            }
        }

        override fun onMtuChanged(device: BluetoothDevice, mtu: Int) {
            negotiatedChunkSize = (mtu - 3).coerceIn(DEFAULT_CHUNK_SIZE, 240)
            Log.d(TAG, "Host MTU changed to $mtu (chunk=$negotiatedChunkSize)")
        }

        @SuppressLint("MissingPermission")
        override fun onDescriptorWriteRequest(
            device: BluetoothDevice,
            requestId: Int,
            descriptor: BluetoothGattDescriptor,
            preparedWrite: Boolean,
            responseNeeded: Boolean,
            offset: Int,
            value: ByteArray?
        ) {
            if (responseNeeded) {
                gattServer?.sendResponse(device, requestId, BluetoothGatt.GATT_SUCCESS, offset, value)
            }
            if (descriptor.uuid == CCCD_UUID && value != null &&
                value.contentEquals(BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE)
            ) {
                connectedGuest = device
                emitState(
                    state = "connected",
                    message = "تم الاتصال بالخصم!",
                    peerName = device.name ?: "لاعب",
                    peerId = device.address
                )
            }
        }

        @SuppressLint("MissingPermission")
        override fun onCharacteristicWriteRequest(
            device: BluetoothDevice,
            requestId: Int,
            characteristic: BluetoothGattCharacteristic,
            preparedWrite: Boolean,
            responseNeeded: Boolean,
            offset: Int,
            value: ByteArray?
        ) {
            if (characteristic.uuid == RX_CHAR_UUID && value != null) {
                appendIncomingBytes(value)
                if (responseNeeded) {
                    gattServer?.sendResponse(device, requestId, BluetoothGatt.GATT_SUCCESS, offset, value)
                }
            } else if (responseNeeded) {
                gattServer?.sendResponse(device, requestId, BluetoothGatt.GATT_FAILURE, offset, null)
            }
        }

        override fun onNotificationSent(device: BluetoothDevice, status: Int) {
            mainHandler.post {
                isSendingChunk = false
                pumpSendQueue()
            }
        }
    }

    // endregion

    // region Guest (Scanner + GATT Client)

    @SuppressLint("MissingPermission")
    private fun startScanning(): Boolean {
        if (!hasPermissions()) {
            emitState("error", "محتاج إذن البلوتوث الأول")
            return false
        }
        val adapter = bluetoothAdapter
        if (adapter == null || !adapter.isEnabled) {
            emitState("error", "من فضلك شغّل البلوتوث")
            return false
        }

        cleanupConnection()
        role = Role.GUEST
        discoveredDevices.clear()
        scanner = adapter.bluetoothLeScanner
        if (scanner == null) {
            emitState("error", "تعذر البحث بالبلوتوث")
            return false
        }

        val filter = ScanFilter.Builder()
            .setServiceUuid(ParcelUuid(SERVICE_UUID))
            .build()
        val settings = ScanSettings.Builder()
            .setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY)
            .build()

        return try {
            scanner?.startScan(listOf(filter), settings, scanCallback)
            isScanning = true
            emitState("scanning", "جاري البحث عن غرف قريبة...")
            true
        } catch (e: Exception) {
            Log.e(TAG, "startScanning failed", e)
            emitState("error", "فشل البحث: ${e.message}")
            false
        }
    }

    @SuppressLint("MissingPermission")
    private fun stopScanning() {
        if (isScanning) {
            try {
                scanner?.stopScan(scanCallback)
            } catch (_: Exception) {
            }
            isScanning = false
        }
    }

    private val scanCallback = object : ScanCallback() {
        @SuppressLint("MissingPermission")
        override fun onScanResult(callbackType: Int, result: ScanResult) {
            val device = result.device ?: return
            val address = device.address ?: return
            val rawName = result.scanRecord?.deviceName ?: device.name ?: "منافس BT Duel"
            val displayName = rawName.removePrefix("BTD-").ifBlank { "منافس" }
            discoveredDevices[address] = device
            emit(
                mapOf(
                    "type" to "deviceFound",
                    "id" to address,
                    "name" to displayName,
                    "rssi" to result.rssi
                )
            )
        }

        override fun onScanFailed(errorCode: Int) {
            isScanning = false
            emitState("error", "توقف البحث بالبلوتوث (كود $errorCode)")
        }
    }

    @SuppressLint("MissingPermission")
    private fun connectToDevice(deviceId: String): Boolean {
        val device = discoveredDevices[deviceId] ?: return false
        stopScanning()
        role = Role.GUEST
        negotiatedChunkSize = DEFAULT_CHUNK_SIZE
        sendQueue.clear()
        isSendingChunk = false
        synchronized(rxByteBuffer) { rxByteBuffer.reset() }

        emitState(
            state = "connecting",
            message = "جاري الاتصال بالغرفة...",
            peerName = (device.name ?: "مضيف").removePrefix("BTD-"),
            peerId = deviceId
        )

        gattClient = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            device.connectGatt(activity, false, gattClientCallback, BluetoothDevice.TRANSPORT_LE)
        } else {
            device.connectGatt(activity, false, gattClientCallback)
        }
        return gattClient != null
    }

    private val gattClientCallback = object : BluetoothGattCallback() {
        @SuppressLint("MissingPermission")
        override fun onConnectionStateChange(gatt: BluetoothGatt, status: Int, newState: Int) {
            if (status != BluetoothGatt.GATT_SUCCESS && newState == BluetoothProfile.STATE_DISCONNECTED) {
                emitState("error", "فشل الاتصال بالجهاز، جرّب تاني")
                cleanupConnection()
                return
            }
            if (newState == BluetoothProfile.STATE_CONNECTED) {
                // Request higher MTU for ultra-low-latency full JSON packets
                val requested = gatt.requestMtu(REQUESTED_MTU)
                if (!requested) {
                    gatt.discoverServices()
                }
            } else if (newState == BluetoothProfile.STATE_DISCONNECTED) {
                mainHandler.post {
                    sendQueue.clear()
                    isSendingChunk = false
                }
                synchronized(rxByteBuffer) { rxByteBuffer.reset() }
                emitState("disconnected", "انقطع الاتصال مع المضيف")
            }
        }

        @SuppressLint("MissingPermission")
        override fun onMtuChanged(gatt: BluetoothGatt, mtu: Int, status: Int) {
            if (status == BluetoothGatt.GATT_SUCCESS) {
                negotiatedChunkSize = (mtu - 3).coerceIn(DEFAULT_CHUNK_SIZE, 240)
            }
            gatt.discoverServices()
        }

        @SuppressLint("MissingPermission")
        override fun onServicesDiscovered(gatt: BluetoothGatt, status: Int) {
            if (status != BluetoothGatt.GATT_SUCCESS) {
                emitState("error", "تعذر العثور على خدمة اللعبة")
                cleanupConnection()
                return
            }
            val service = gatt.getService(SERVICE_UUID)
            if (service == null) {
                emitState("error", "الجهاز لا يشغل نفس اللعبة")
                cleanupConnection()
                return
            }
            clientRxCharacteristic = service.getCharacteristic(RX_CHAR_UUID)
            val txChar = service.getCharacteristic(TX_CHAR_UUID)
            if (clientRxCharacteristic == null || txChar == null) {
                emitState("error", "قنوات الاتصال غير مكتملة")
                cleanupConnection()
                return
            }
            gatt.setCharacteristicNotification(txChar, true)
            val cccd = txChar.getDescriptor(CCCD_UUID)
            if (cccd != null) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    gatt.writeDescriptor(cccd, BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE)
                } else {
                    @Suppress("DEPRECATION")
                    cccd.value = BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE
                    @Suppress("DEPRECATION")
                    gatt.writeDescriptor(cccd)
                }
            } else {
                emitState(
                    state = "connected",
                    message = "تم الاتصال بالمضيف!",
                    peerName = (gatt.device.name ?: "مضيف").removePrefix("BTD-"),
                    peerId = gatt.device.address
                )
            }
        }

        @SuppressLint("MissingPermission")
        override fun onDescriptorWrite(
            gatt: BluetoothGatt,
            descriptor: BluetoothGattDescriptor,
            status: Int
        ) {
            if (status == BluetoothGatt.GATT_SUCCESS && descriptor.uuid == CCCD_UUID) {
                emitState(
                    state = "connected",
                    message = "تم الاتصال بالمضيف!",
                    peerName = (gatt.device.name ?: "مضيف").removePrefix("BTD-"),
                    peerId = gatt.device.address
                )
            } else {
                emitState("error", "فشل تفعيل الإشعارات")
                cleanupConnection()
            }
        }

        @Deprecated("Deprecated in API 33")
        override fun onCharacteristicChanged(
            gatt: BluetoothGatt,
            characteristic: BluetoothGattCharacteristic
        ) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU &&
                characteristic.uuid == TX_CHAR_UUID
            ) {
                @Suppress("DEPRECATION")
                characteristic.value?.let { appendIncomingBytes(it) }
            }
        }

        override fun onCharacteristicChanged(
            gatt: BluetoothGatt,
            characteristic: BluetoothGattCharacteristic,
            value: ByteArray
        ) {
            if (characteristic.uuid == TX_CHAR_UUID) {
                appendIncomingBytes(value)
            }
        }

        override fun onCharacteristicWrite(
            gatt: BluetoothGatt,
            characteristic: BluetoothGattCharacteristic,
            status: Int
        ) {
            mainHandler.post {
                isSendingChunk = false
                pumpSendQueue()
            }
        }
    }

    // endregion

    // region Framing & Queued Transmission

    private fun appendIncomingBytes(bytes: ByteArray) {
        synchronized(rxByteBuffer) {
            for (b in bytes) {
                if (b == 0x0A.toByte()) {
                    val lineBytes = rxByteBuffer.toByteArray()
                    rxByteBuffer.reset()
                    val line = String(lineBytes, StandardCharsets.UTF_8).trim()
                    if (line.isNotEmpty()) {
                        emit(mapOf("type" to "message", "data" to line))
                    }
                } else if (b != 0x0D.toByte()) {
                    rxByteBuffer.write(b.toInt())
                }
            }
        }
    }

    private fun enqueueMessage(raw: String): Boolean {
        val normalized = if (raw.endsWith("\n")) raw else "$raw\n"
        val bytes = normalized.toByteArray(StandardCharsets.UTF_8)
        val chunkSize = negotiatedChunkSize.coerceAtLeast(DEFAULT_CHUNK_SIZE)

        val ready = when (role) {
            Role.HOST -> connectedGuest != null && txCharacteristic != null && gattServer != null
            Role.GUEST -> gattClient != null && clientRxCharacteristic != null
            Role.NONE -> false
        }
        if (!ready) return false

        mainHandler.post {
            var offset = 0
            while (offset < bytes.size) {
                val end = (offset + chunkSize).coerceAtMost(bytes.size)
                sendQueue.addLast(bytes.copyOfRange(offset, end))
                offset = end
            }
            pumpSendQueue()
        }
        return true
    }

    @SuppressLint("MissingPermission")
    private fun pumpSendQueue() {
        if (isSendingChunk || sendQueue.isEmpty()) return
        val chunk = sendQueue.pollFirst() ?: return

        val ok = when (role) {
            Role.HOST -> {
                val device = connectedGuest
                val char = txCharacteristic
                val server = gattServer
                if (device == null || char == null || server == null) {
                    sendQueue.clear()
                    return
                }
                isSendingChunk = true
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    server.notifyCharacteristicChanged(device, char, false, chunk) ==
                        BluetoothStatusCodes.SUCCESS
                } else {
                    @Suppress("DEPRECATION")
                    char.value = chunk
                    @Suppress("DEPRECATION")
                    server.notifyCharacteristicChanged(device, char, false)
                }
            }
            Role.GUEST -> {
                val gatt = gattClient
                val char = clientRxCharacteristic
                if (gatt == null || char == null) {
                    sendQueue.clear()
                    return
                }
                isSendingChunk = true
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    gatt.writeCharacteristic(
                        char,
                        chunk,
                        BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT
                    ) == BluetoothStatusCodes.SUCCESS
                } else {
                    @Suppress("DEPRECATION")
                    char.writeType = BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT
                    @Suppress("DEPRECATION")
                    char.value = chunk
                    @Suppress("DEPRECATION")
                    gatt.writeCharacteristic(char)
                }
            }
            Role.NONE -> false
        }

        if (!ok) {
            isSendingChunk = false
            // Schedule a short retry for transient BLE busy state
            sendQueue.addFirst(chunk)
            mainHandler.postDelayed({ pumpSendQueue() }, 15)
        }
    }

    @SuppressLint("MissingPermission")
    private fun cleanupConnection() {
        stopAdvertising()
        stopScanning()
        sendQueue.clear()
        isSendingChunk = false
        synchronized(rxByteBuffer) { rxByteBuffer.reset() }

        try {
            gattClient?.disconnect()
            gattClient?.close()
        } catch (_: Exception) {
        }
        gattClient = null
        clientRxCharacteristic = null

        try {
            connectedGuest?.let { gattServer?.cancelConnection(it) }
            gattServer?.close()
        } catch (_: Exception) {
        }
        connectedGuest = null
        gattServer = null
        txCharacteristic = null
        role = Role.NONE
    }

    // endregion
}
