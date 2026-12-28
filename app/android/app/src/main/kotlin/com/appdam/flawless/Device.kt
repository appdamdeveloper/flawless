package com.appdam.flawless

import android.content.Context
import android.net.wifi.WifiManager
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** The phone's name, and hearing the computers on the Wi-Fi. */
class Device(engine: FlutterEngine, context: Context) {
    private val lock = (context.applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager)
        .createMulticastLock("flawless")
        .apply { setReferenceCounted(false) }

    init {
        MethodChannel(engine.dartExecutor.binaryMessenger, "flawless/device")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "name" -> {
                        runCatching { lock.acquire() }
                        val resolver = context.applicationContext.contentResolver
                        result.success(
                            Settings.Global.getString(resolver, "device_name") ?: Build.MODEL,
                        )
                    }
                    "quiet" -> {
                        runCatching { if (lock.isHeld) lock.release() }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
