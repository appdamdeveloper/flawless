package com.appdam.flawless

import android.app.DownloadManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/**
 * What Dart can ask from Android. These work without an activity, except the
 * dialogs and pickers, which are in MainActivity.
 */
class Channels(private val context: Context, messenger: BinaryMessenger) {
    private val main = Handler(Looper.getMainLooper())
    // Files are read here, away from the UI thread.
    private val io = Executors.newSingleThreadExecutor()
    // Thumbnails must not wait for a file transfer.
    private val thumbs = Executors.newSingleThreadExecutor()
    private val files = PhoneFiles(context)

    init {
        setUpScreen(messenger)
        setUpControl(messenger)
        setUpFiles(messenger)
        ShareInbox.channel(context, messenger)
        MethodChannel(messenger, "flawless/access").setMethodCallHandler { call, result ->
            when (call.method) {
                "has" -> result.success(hasAccess(context))
                "ask" -> {
                    FlawlessEngine.activity?.askAccess()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(messenger, "flawless/thumbs")
            .setMethodCallHandler { call, result ->
                if (call.method != "make") {
                    result.notImplemented()
                } else {
                    val path = call.arguments as String
                    thumbs.execute {
                        // Also catches OutOfMemoryError on a huge picture.
                        val data = runCatching {
                            if (hasAccess(context)) makeThumbnail(path) else null
                        }.getOrNull()
                        main.post { result.success(data) }
                    }
                }
            }
        MethodChannel(messenger, "flawless/service").setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> try {
                    FlawlessEngine.keep = true
                    startKeepAlive()
                    result.success(null)
                } catch (e: Exception) {
                    result.error("service", e.message, null)
                }
                "online" -> {
                    KeepAliveService.setOnline(call.arguments as Boolean)
                    result.success(null)
                }
                "stop" -> {
                    FlawlessEngine.keep = false
                    context.stopService(Intent(context, KeepAliveService::class.java))
                    if (FlawlessEngine.activity == null) {
                        context.stopService(Intent(context, ScreenService::class.java))
                        FlawlessEngine.releaseSoon()
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    /** Deletes a half received file and ends the threads. */
    fun close() {
        io.execute {
            runCatching { files.close() }
            runCatching { files.discard() }
        }
        io.shutdown()
        thumbs.shutdown()
    }

    private fun startKeepAlive() {
        val intent = Intent(context, KeepAliveService::class.java)
        ShareInbox.grant(intent)
        val start = {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }
        try {
            start()
        } catch (e: SecurityException) {
            // The permission of an old share is gone: start without it.
            intent.clipData = null
            intent.flags = 0
            start()
        }
        ShareInbox.granted()
        FlawlessEngine.activity?.askNotifications()
    }

    private fun setUpScreen(messenger: BinaryMessenger) {
        MethodChannel(messenger, "flawless/screen").setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    val activity = FlawlessEngine.activity
                    if (activity != null) {
                        activity.askScreen()
                    } else {
                        ScreenService.listener?.onStopped("Open Flawless to share the screen.")
                    }
                    result.success(null)
                }
                "stop" -> {
                    context.stopService(Intent(context, ScreenService::class.java))
                    result.success(null)
                }
                "lowRate" -> {
                    ScreenService.setLowRate(call.arguments as Boolean)
                    result.success(null)
                }
                "keyFrame" -> {
                    ScreenService.requestKeyFrame()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        EventChannel(messenger, "flawless/screen_frames").setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                    ScreenService.listener = object : ScreenListener {
                        override fun onFrame(
                            data: ByteArray,
                            key: Boolean,
                            width: Int,
                            height: Int,
                        ) = events.success(
                            mapOf("data" to data, "key" to key, "w" to width, "h" to height),
                        )

                        override fun onStopped(error: String?) =
                            events.success(mapOf("stopped" to (error ?: "")))
                    }
                }

                override fun onCancel(arguments: Any?) {
                    ScreenService.listener = null
                }
            },
        )
    }

    private fun setUpControl(messenger: BinaryMessenger) {
        MethodChannel(messenger, "flawless/control").setMethodCallHandler { call, result ->
            when (call.method) {
                "enabled" -> result.success(controlEnabled(context))
                "ask" -> {
                    FlawlessEngine.activity?.startActivity(
                        Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS),
                    )
                    result.success(null)
                }
                "input" -> {
                    ControlService.input(
                        call.argument<String>("action")!!,
                        call.argument<List<Double>>("points")!!,
                        call.argument<Int>("ms")!!,
                    )
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun history() = context.getSharedPreferences("history", Context.MODE_PRIVATE)

    private fun setUpFiles(messenger: BinaryMessenger) {
        MethodChannel(messenger, "flawless/files").setMethodCallHandler { call, result ->
            when (call.method) {
                "pick", "pickFolder" -> {
                    val activity = FlawlessEngine.activity
                    when {
                        activity == null -> result.error("io", "The app is closed", null)
                        call.method == "pick" -> activity.pick(result)
                        else -> activity.pickFolder(result)
                    }
                }
                "loadHistory" -> result.success(history().getString("received", null))
                "saveHistory" -> {
                    history().edit().putString("received", call.arguments as String).apply()
                    result.success(null)
                }
                "showDownloads" -> {
                    runCatching {
                        FlawlessEngine.activity?.startActivity(
                            Intent(DownloadManager.ACTION_VIEW_DOWNLOADS),
                        )
                    }
                    result.success(null)
                }
                "open" -> {
                    val uri = Uri.parse(call.arguments as String)
                    background(result) { files.open(uri) }
                }
                "read" -> {
                    val max = call.arguments as Int
                    background(result) { files.read(max) }
                }
                "close" -> background(result) { files.close() }
                "create" -> {
                    val name = call.arguments as String
                    background(result) { files.create(name) }
                }
                "write" -> {
                    val data = call.arguments as ByteArray
                    background(result) { files.write(data) }
                }
                "finish" -> background(result) { files.finishSaving() }
                "discard" -> background(result) { files.discard() }
                else -> result.notImplemented()
            }
        }
    }

    fun background(result: MethodChannel.Result, work: () -> Any?) {
        io.execute {
            try {
                val value = work()
                main.post { result.success(value) }
            } catch (e: Exception) {
                main.post { result.error("io", e.message, null) }
            }
        }
    }
}
