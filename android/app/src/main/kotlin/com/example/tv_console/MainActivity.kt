package com.example.tv_console

import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothHidDevice
import android.bluetooth.BluetoothHidDeviceAppSdpSettings
import android.bluetooth.BluetoothProfile
import android.content.Intent
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/**
 * Registers the phone as a Bluetooth HID device: keyboard (id 1),
 * media keys (id 2), gamepad (id 3) and mouse (id 4). Needs Android 9+ (API 28).
 */
@SuppressLint("MissingPermission")
class MainActivity : FlutterActivity() {
    private var hid: BluetoothHidDevice? = null
    private var host: BluetoothDevice? = null
    private val exec = Executors.newSingleThreadExecutor()
    private val ui = Handler(Looper.getMainLooper())

    private val descriptor: ByteArray = intArrayOf(
        // Keyboard, report id 1
        0x05, 0x01, 0x09, 0x06, 0xA1, 0x01, 0x85, 0x01,
        0x05, 0x07, 0x19, 0xE0, 0x29, 0xE7, 0x15, 0x00, 0x25, 0x01, 0x75, 0x01, 0x95, 0x08, 0x81, 0x02,
        0x95, 0x01, 0x75, 0x08, 0x81, 0x01,
        0x95, 0x06, 0x75, 0x08, 0x15, 0x00, 0x25, 0x65, 0x05, 0x07, 0x19, 0x00, 0x29, 0x65, 0x81, 0x00,
        0xC0,
        // Consumer control, report id 2
        0x05, 0x0C, 0x09, 0x01, 0xA1, 0x01, 0x85, 0x02, 0x15, 0x00, 0x26, 0xFF, 0x03,
        0x19, 0x00, 0x2A, 0xFF, 0x03, 0x75, 0x10, 0x95, 0x01, 0x81, 0x00,
        0xC0,
        // Gamepad, report id 3: 16 buttons, hat, 4 axes
        0x05, 0x01, 0x09, 0x05, 0xA1, 0x01, 0x85, 0x03,
        0x05, 0x09, 0x19, 0x01, 0x29, 0x10, 0x15, 0x00, 0x25, 0x01, 0x75, 0x01, 0x95, 0x10, 0x81, 0x02,
        0x05, 0x01, 0x09, 0x39, 0x15, 0x01, 0x25, 0x08, 0x35, 0x00, 0x46, 0x3B, 0x01, 0x65, 0x14,
        0x75, 0x04, 0x95, 0x01, 0x81, 0x42,
        0x75, 0x04, 0x95, 0x01, 0x81, 0x01,
        0x35, 0x00, 0x45, 0x00, 0x65, 0x00,
        0x05, 0x01, 0x09, 0x30, 0x09, 0x31, 0x09, 0x32, 0x09, 0x35,
        0x15, 0x81, 0x25, 0x7F, 0x75, 0x08, 0x95, 0x04, 0x81, 0x02,
        0xC0,
        // Mouse, report id 4: 3 buttons, relative x, y, wheel
        0x05, 0x01, 0x09, 0x02, 0xA1, 0x01, 0x85, 0x04, 0x09, 0x01, 0xA1, 0x00,
        0x05, 0x09, 0x19, 0x01, 0x29, 0x03, 0x15, 0x00, 0x25, 0x01, 0x95, 0x03, 0x75, 0x01, 0x81, 0x02,
        0x95, 0x01, 0x75, 0x05, 0x81, 0x01,
        0x05, 0x01, 0x09, 0x30, 0x09, 0x31, 0x09, 0x38, 0x15, 0x81, 0x25, 0x7F, 0x75, 0x08, 0x95, 0x03, 0x81, 0x06,
        0xC0, 0xC0
    ).map { it.toByte() }.toByteArray()

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        MethodChannel(engine.dartExecutor.binaryMessenger, "tvconsole/bt")
            .setMethodCallHandler { call, res ->
                val adapter = BluetoothAdapter.getDefaultAdapter()
                when (call.method) {
                    "init" -> init(adapter, res)
                    "bonded" -> res.success(adapter?.bondedDevices?.map {
                        mapOf("name" to (it.name ?: it.address), "address" to it.address)
                    } ?: emptyList<Map<String, String>>())
                    "discoverable" -> {
                        startActivity(
                            Intent(BluetoothAdapter.ACTION_REQUEST_DISCOVERABLE)
                                .putExtra(BluetoothAdapter.EXTRA_DISCOVERABLE_DURATION, 300)
                        )
                        res.success(true)
                    }
                    "connect" -> {
                        val d = adapter?.getRemoteDevice(call.argument<String>("address"))
                        res.success(if (d != null) hid?.connect(d) ?: false else false)
                    }
                    "connected" -> res.success(host != null)
                    "key" -> {
                        val mod = (call.argument<Int>("mod") ?: 0).toByte()
                        val code = (call.argument<Int>("code") ?: 0).toByte()
                        send(1, byteArrayOf(mod, 0, code, 0, 0, 0, 0, 0))
                        ui.postDelayed({ send(1, ByteArray(8)) }, 40)
                        res.success(true)
                    }
                    "consumer" -> {
                        val u = call.argument<Int>("usage") ?: 0
                        send(2, byteArrayOf((u and 0xFF).toByte(), ((u shr 8) and 0xFF).toByte()))
                        ui.postDelayed({ send(2, ByteArray(2)) }, 40)
                        res.success(true)
                    }
                    "mouse" -> {
                        val b = (call.argument<Int>("buttons") ?: 0).toByte()
                        val dx = (call.argument<Int>("dx") ?: 0).toByte()
                        val dy = (call.argument<Int>("dy") ?: 0).toByte()
                        val w = (call.argument<Int>("wheel") ?: 0).toByte()
                        send(4, byteArrayOf(b, dx, dy, w))
                        res.success(true)
                    }
                    "pad" -> {
                        call.argument<ByteArray>("report")?.let { send(3, it) }
                        res.success(true)
                    }
                    else -> res.notImplemented()
                }
            }
    }

    private fun send(id: Int, data: ByteArray) {
        val h = host ?: return
        hid?.sendReport(h, id, data)
    }

    private fun init(adapter: BluetoothAdapter?, res: MethodChannel.Result) {
        if (adapter == null) return res.success(false)
        if (hid != null) return res.success(true)
        var replied = false
        fun reply(v: Boolean) {
            if (!replied) { replied = true; ui.post { res.success(v) } }
        }
        val ok = adapter.getProfileProxy(this, object : BluetoothProfile.ServiceListener {
            override fun onServiceConnected(profile: Int, proxy: BluetoothProfile) {
                val h = proxy as BluetoothHidDevice
                hid = h
                val sdp = BluetoothHidDeviceAppSdpSettings(
                    "TV Console", "Remote, keyboard and gamepad", "TV Console",
                    BluetoothHidDevice.SUBCLASS1_COMBO, descriptor
                )
                h.registerApp(sdp, null, null, exec, object : BluetoothHidDevice.Callback() {
                    override fun onAppStatusChanged(device: BluetoothDevice?, registered: Boolean) {
                        reply(registered)
                    }

                    override fun onConnectionStateChanged(device: BluetoothDevice, state: Int) {
                        if (state == BluetoothProfile.STATE_CONNECTED) host = device
                        else if (state == BluetoothProfile.STATE_DISCONNECTED &&
                            host?.address == device.address) host = null
                    }
                })
            }

            override fun onServiceDisconnected(profile: Int) {
                hid = null
                host = null
            }
        }, BluetoothProfile.HID_DEVICE)
        if (!ok) reply(false)
    }
}
