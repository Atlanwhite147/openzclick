package app.openzclick.openzclick

import android.Manifest
import android.app.Activity
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothGattDescriptor
import android.bluetooth.BluetoothGattServer
import android.bluetooth.BluetoothGattServerCallback
import android.bluetooth.BluetoothGattService
import android.bluetooth.BluetoothManager
import android.bluetooth.le.AdvertiseCallback
import android.bluetooth.le.AdvertiseData
import android.bluetooth.le.AdvertiseSettings
import android.bluetooth.le.BluetoothLeAdvertiser
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.ParcelUuid
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.UUID

/**
 * Serves the OpenBikeControl GATT service, and advertises it.
 *
 * The service layout is decided by Dart ([BleGattService] in the transports
 * package): this class only translates it into `BluetoothGattServer` objects, so
 * the UUIDs and the properties have one source. Two things this class does that
 * the platform does not do for us:
 *
 *  * **Reads are answered from a cache.** `onCharacteristicReadRequest` must
 *    answer synchronously, and the value lives in Dart; the cache is seeded at
 *    advertisement time and refreshed on every notification, so a read returns
 *    the last state the bridge sent.
 *  * **Subscriptions are tracked by device.** Android notifies only the centrals
 *    that wrote the Client Characteristic Configuration descriptor, and the
 *    notification call wants the device: without this set, a notification goes
 *    nowhere and reports no error.
 */
class BlePeripheralServer(private val activity: Activity) : MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL = "openzclick/ble_peripheral"
        private const val PERMISSION_REQUEST = 4711
        private const val CCCD_UUID = "00002902-0000-1000-8000-00805f9b34fb"
    }

    private val context: Context = activity.applicationContext
    private var channel: MethodChannel? = null
    private var gattServer: BluetoothGattServer? = null
    private var advertiser: BluetoothLeAdvertiser? = null

    private val devices = mutableSetOf<BluetoothDevice>()
    private val subscribed = mutableSetOf<String>()
    private val readCache = mutableMapOf<String, ByteArray>()
    private val characteristics = mutableMapOf<String, BluetoothGattCharacteristic>()

    private var pendingCall: MethodCall? = null
    private var pendingResult: MethodChannel.Result? = null

    fun attach(messenger: BinaryMessenger) {
        channel = MethodChannel(messenger, CHANNEL).also { it.setMethodCallHandler(this) }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "advertise" -> {
                if (!hasPermissions()) {
                    pendingCall = call
                    pendingResult = result
                    requestPermissions()
                    return
                }
                start(call.arguments as Map<*, *>, result)
            }
            "notify" -> {
                val uuid = call.argument<String>("uuid")
                val value = call.argument<List<Int>>("value")
                if (uuid == null || value == null) {
                    result.success(false)
                } else {
                    notifyCharacteristic(uuid, value.map { it.toByte() }.toByteArray())
                    result.success(true)
                }
            }
            "stop" -> {
                stop()
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }

    fun onRequestPermissionsResult(requestCode: Int, grantResults: IntArray) {
        if (requestCode != PERMISSION_REQUEST) return
        val call = pendingCall
        val result = pendingResult
        pendingCall = null
        pendingResult = null
        if (call == null || result == null) return
        if (hasPermissions()) {
            start(call.arguments as Map<*, *>, result)
        } else {
            result.success(false)
        }
    }

    private fun hasPermissions(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return true
        return activity.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) ==
            PackageManager.PERMISSION_GRANTED &&
            activity.checkSelfPermission(Manifest.permission.BLUETOOTH_ADVERTISE) ==
            PackageManager.PERMISSION_GRANTED
    }

    private fun requestPermissions() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return
        activity.requestPermissions(
            arrayOf(Manifest.permission.BLUETOOTH_CONNECT, Manifest.permission.BLUETOOTH_ADVERTISE),
            PERMISSION_REQUEST
        )
    }

    /** Builds the server from the description Dart sent, then advertises it. */
    private fun start(arguments: Map<*, *>, result: MethodChannel.Result) {
        val manager = context.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
        val adapter: BluetoothAdapter? = manager?.adapter
        if (adapter == null || !adapter.isEnabled) {
            result.success(false)
            return
        }
        stop()
        val callback = ServerCallback()
        val server = try {
            manager.openGattServer(context, callback)
        } catch (e: SecurityException) {
            null
        }
        if (server == null) {
            result.success(false)
            return
        }
        gattServer = server

        val serviceUuids = mutableListOf<UUID>()
        val rawServices = arguments["services"] as? List<*> ?: emptyList<Any>()
        for (rawService in rawServices) {
            val serviceMap = rawService as? Map<*, *> ?: continue
            val serviceUuid = UUID.fromString(serviceMap["uuid"] as String)
            val service = BluetoothGattService(serviceUuid, BluetoothGattService.SERVICE_TYPE_PRIMARY)
            val rawCharacteristics = serviceMap["characteristics"] as? List<*> ?: emptyList<Any>()
            for (rawCharacteristic in rawCharacteristics) {
                val characteristicMap = rawCharacteristic as? Map<*, *> ?: continue
                val characteristic = buildCharacteristic(characteristicMap)
                service.addCharacteristic(characteristic)
                characteristics[characteristic.uuid.toString()] = characteristic
            }
            if (!server.addService(service)) {
                stop()
                result.success(false)
                return
            }
            serviceUuids.add(serviceUuid)
        }

        // The announcement carries the service UUID and nothing else: the
        // specification asks for it, and iOS cannot advertise manufacturer data.
        val settings = AdvertiseSettings.Builder()
            .setAdvertiseMode(AdvertiseSettings.ADVERTISE_MODE_LOW_LATENCY)
            .setTxPowerLevel(AdvertiseSettings.ADVERTISE_TX_POWER_MEDIUM)
            .setConnectable(true)
            .build()
        val data = AdvertiseData.Builder()
            .setIncludeDeviceName(false)
            .apply { serviceUuids.firstOrNull()?.let { addServiceUuid(ParcelUuid(it)) } }
            .build()

        val leAdvertiser = adapter.bluetoothLeAdvertiser
        if (leAdvertiser == null) {
            stop()
            result.success(false)
            return
        }
        advertiser = leAdvertiser
        leAdvertiser.startAdvertising(settings, data, object : AdvertiseCallback() {
            override fun onStartSuccess(settingsInEffect: AdvertiseSettings) {
                result.success(true)
            }

            override fun onStartFailure(errorCode: Int) {
                stop()
                result.success(false)
            }
        })
    }

    private fun buildCharacteristic(raw: Map<*, *>): BluetoothGattCharacteristic {
        val uuid = UUID.fromString(raw["uuid"] as String)
        val properties = (raw["properties"] as? List<*>)?.map { it.toString() } ?: emptyList()
        var flags = 0
        var permissions = 0
        if (properties.contains("read")) {
            flags = flags or BluetoothGattCharacteristic.PROPERTY_READ
            permissions = permissions or BluetoothGattCharacteristic.PERMISSION_READ
        }
        if (properties.contains("write")) {
            flags = flags or BluetoothGattCharacteristic.PROPERTY_WRITE
            permissions = permissions or BluetoothGattCharacteristic.PERMISSION_WRITE
        }
        if (properties.contains("writeWithoutResponse")) {
            flags = flags or BluetoothGattCharacteristic.PROPERTY_WRITE_NO_RESPONSE
            permissions = permissions or BluetoothGattCharacteristic.PERMISSION_WRITE
        }
        if (properties.contains("notify")) {
            flags = flags or BluetoothGattCharacteristic.PROPERTY_NOTIFY
            permissions = permissions or BluetoothGattCharacteristic.PERMISSION_READ
        }
        val characteristic = BluetoothGattCharacteristic(uuid, flags, permissions)
        val value = (raw["value"] as? List<*>)?.mapNotNull { (it as? Number)?.toInt()?.toByte() }
            ?.toByteArray() ?: ByteArray(0)
        characteristic.value = value
        readCache[uuid.toString()] = value
        if (properties.contains("notify")) {
            characteristic.addDescriptor(
                BluetoothGattDescriptor(
                    UUID.fromString(CCCD_UUID),
                    BluetoothGattDescriptor.PERMISSION_READ or BluetoothGattDescriptor.PERMISSION_WRITE
                )
            )
        }
        return characteristic
    }

    private fun notifyCharacteristic(uuid: String, value: ByteArray) {
        readCache[uuid] = value
        val server = gattServer ?: return
        val characteristic = characteristics[uuid] ?: return
        for (device in devices) {
            if (!subscribed.contains(device.address)) continue
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    server.notifyCharacteristicChanged(device, characteristic, false, value)
                } else {
                    characteristic.value = value
                    @Suppress("DEPRECATION")
                    server.notifyCharacteristicChanged(device, characteristic, false)
                }
            } catch (e: SecurityException) {
                // The link went away between the state and the call.
            }
        }
    }

    private fun stop() {
        advertiser?.stopAdvertising(object : AdvertiseCallback() {})
        advertiser = null
        gattServer?.let { server ->
            for (device in devices) {
                try {
                    server.cancelConnection(device)
                } catch (e: SecurityException) {
                    // Already gone.
                }
            }
            server.close()
        }
        gattServer = null
        devices.clear()
        subscribed.clear()
        characteristics.clear()
        readCache.clear()
    }

    private inner class ServerCallback : BluetoothGattServerCallback() {
        override fun onConnectionStateChange(device: BluetoothDevice, status: Int, newState: Int) {
            if (newState == BluetoothGatt.STATE_CONNECTED) {
                devices.add(device)
                channel?.invokeMethod("connected", device.address)
            } else {
                devices.remove(device)
                subscribed.remove(device.address)
                channel?.invokeMethod("disconnected", device.address)
            }
        }

        override fun onCharacteristicReadRequest(
            device: BluetoothDevice,
            requestId: Int,
            offset: Int,
            characteristic: BluetoothGattCharacteristic
        ) {
            val value = readCache[characteristic.uuid.toString()] ?: ByteArray(0)
            val slice = if (offset < value.size) value.copyOfRange(offset, value.size) else ByteArray(0)
            gattServer?.sendResponse(device, requestId, BluetoothGatt.GATT_SUCCESS, offset, slice)
        }

        override fun onCharacteristicWriteRequest(
            device: BluetoothDevice,
            requestId: Int,
            characteristic: BluetoothGattCharacteristic,
            preparedWrite: Boolean,
            responseNeeded: Boolean,
            offset: Int,
            value: ByteArray
        ) {
            channel?.invokeMethod(
                "write",
                mapOf(
                    "centralId" to device.address,
                    "uuid" to characteristic.uuid.toString(),
                    "value" to value.map { it.toInt() and 0xFF }
                )
            )
            if (responseNeeded) {
                gattServer?.sendResponse(device, requestId, BluetoothGatt.GATT_SUCCESS, offset, value)
            }
        }

        override fun onDescriptorWriteRequest(
            device: BluetoothDevice,
            requestId: Int,
            descriptor: BluetoothGattDescriptor,
            preparedWrite: Boolean,
            responseNeeded: Boolean,
            offset: Int,
            value: ByteArray
        ) {
            if (descriptor.uuid.toString().equals(CCCD_UUID, ignoreCase = true)) {
                val enabling = value.isNotEmpty() && value[0].toInt() != 0
                if (enabling) {
                    subscribed.add(device.address)
                } else {
                    subscribed.remove(device.address)
                }
            }
            if (responseNeeded) {
                gattServer?.sendResponse(device, requestId, BluetoothGatt.GATT_SUCCESS, offset, value)
            }
        }
    }
}
