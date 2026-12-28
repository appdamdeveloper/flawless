package com.appdam.flawless

import android.Manifest
import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothManager
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanFilter
import android.bluetooth.le.ScanResult
import android.bluetooth.le.ScanSettings
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.wifi.WifiManager
import android.net.wifi.WifiNetworkSpecifier
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

private const val COMPANY = 0xFFFF

/** Finds computers over Bluetooth LE and joins their Wi-Fi Direct network. */
@SuppressLint("MissingPermission")
class Radio(engine: FlutterEngine, private val context: Context) {
    private class Found(val name: String, val port: Int, val seen: Long)

    private val main = Handler(Looper.getMainLooper())
    private val bluetooth = context.getSystemService(BluetoothManager::class.java)
    private val wifi = context.getSystemService(WifiManager::class.java)
    private val networks = context.getSystemService(ConnectivityManager::class.java)
    private val found = HashMap<String, Found>()
    private var scanning = false
    private var joined: ConnectivityManager.NetworkCallback? = null

    private val scan = object : ScanCallback() {
        override fun onScanResult(callbackType: Int, result: ScanResult) {
            val data = result.scanRecord?.getManufacturerSpecificData(COMPANY) ?: return
            if (data.size < 9 || data[0] != 'F'.code.toByte() || data[1] != 'L'.code.toByte()) return
            val seed = data.copyOfRange(2, 6).joinToString("") { "%02x".format(it) }
            val port = (data[6].toInt() and 255 shl 8) or (data[7].toInt() and 255)
            val name = String(data, 8, data.size - 8, Charsets.UTF_8)
            main.post { found[seed] = Found(name, port, SystemClock.elapsedRealtime()) }
        }

        override fun onScanFailed(errorCode: Int) {
            main.post { scanning = false }
        }
    }

    private val permissions: Array<String>
        get() = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            arrayOf(Manifest.permission.BLUETOOTH_SCAN, Manifest.permission.BLUETOOTH_CONNECT)
        } else {
            arrayOf(Manifest.permission.ACCESS_FINE_LOCATION)
        }

    private fun missing(): String? = when {
        Build.VERSION.SDK_INT < Build.VERSION_CODES.Q -> null
        permissions.any {
            context.checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED
        } -> "permission"
        bluetooth?.adapter?.isEnabled != true -> "bluetooth"
        wifi?.isWifiEnabled != true -> "wifi"
        else -> null
    }

    init {
        MethodChannel(engine.dartExecutor.binaryMessenger, "flawless/radio")
            .setMethodCallHandler { call, result ->
                runCatching {
                    when (call.method) {
                        "state" -> result.success(state())
                        "ask" -> {
                            ask()
                            result.success(null)
                        }
                        "join" -> join(call.argument<String>("seed")!!, result)
                        "leave" -> {
                            leave()
                            result.success(null)
                        }
                        "stop" -> {
                            stop()
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                }.onFailure { result.error("radio", it.message, null) }
            }
    }

    private fun state(): Map<String, Any?> {
        val missing = missing()
        // Finding needs no Wi-Fi.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q &&
            (missing == null || missing == "wifi")
        ) {
            start()
        } else {
            scanning = false
        }
        val old = SystemClock.elapsedRealtime() - 12_000
        found.values.removeAll { it.seen < old }
        return mapOf(
            "missing" to missing,
            "peers" to found.map { (seed, it) ->
                mapOf("seed" to seed, "name" to it.name, "port" to it.port)
            },
        )
    }

    private fun start() {
        if (scanning) return
        val scanner = bluetooth?.adapter?.bluetoothLeScanner ?: return
        val filter = ScanFilter.Builder()
            .setManufacturerData(COMPANY, byteArrayOf('F'.code.toByte(), 'L'.code.toByte()))
            .build()
        val settings = ScanSettings.Builder()
            .setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY)
            .build()
        scanner.startScan(listOf(filter), settings, scan)
        scanning = true
    }

    private fun stop() {
        if (!scanning) return
        runCatching { bluetooth?.adapter?.bluetoothLeScanner?.stopScan(scan) }
        scanning = false
    }

    private fun ask() {
        val activity = FlawlessEngine.activity ?: return
        when (missing()) {
            "permission" -> activity.requestPermissions(permissions, 2003)
            "bluetooth" -> activity.startActivity(Intent(BluetoothAdapter.ACTION_REQUEST_ENABLE))
            "wifi" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                activity.startActivity(Intent(Settings.Panel.ACTION_WIFI))
            }
        }
    }

    /** Answers with the computer's address, or null. */
    private fun join(seed: String, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return result.success(null)
        leave()
        val specifier = WifiNetworkSpecifier.Builder()
            .setSsid("DIRECT-FL-$seed")
            .setWpa2Passphrase("flawless$seed")
            .build()
        val request = NetworkRequest.Builder()
            .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
            .removeCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .setNetworkSpecifier(specifier)
            .build()
        var answered = false
        fun answer(host: String?) = main.post {
            if (!answered) {
                answered = true
                result.success(host)
            }
        }
        val callback = object : ConnectivityManager.NetworkCallback() {
            override fun onLinkPropertiesChanged(network: Network, link: LinkProperties) {
                // This network has no internet: send the app's traffic here.
                networks.bindProcessToNetwork(network)
                val server = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    link.dhcpServerAddress?.hostAddress
                } else {
                    null
                }
                val gateway = link.routes.firstNotNullOfOrNull { route ->
                    route.gateway?.takeIf { !it.isAnyLocalAddress }?.hostAddress
                }
                // Windows gives itself this address.
                answer(server ?: gateway ?: "192.168.137.1")
            }

            override fun onUnavailable() {
                answer(null)
            }
        }
        joined = callback
        networks.requestNetwork(request, callback, 40_000)
    }

    private fun leave() {
        val callback = joined ?: return
        joined = null
        networks.bindProcessToNetwork(null)
        runCatching { networks.unregisterNetworkCallback(callback) }
    }

    fun close() {
        stop()
        leave()
    }
}
