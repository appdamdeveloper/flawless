package com.appdam.flawless

import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * The one Flutter engine of the app. The Dart code (and the connection) lives
 * in it, so it must outlive the activity while a computer is connected.
 * Everything here runs on the main thread.
 */
object FlawlessEngine {
    private var engine: FlutterEngine? = null
    private var channels: Channels? = null
    private var video: ComputerVideo? = null
    private var radio: Radio? = null
    private val main = Handler(Looper.getMainLooper())

    /** Null while the app has no screen. */
    var activity: MainActivity? = null

    /** True while connected: the engine stays without an activity. */
    var keep = false

    private val release = Runnable { releaseIfUnused() }

    fun get(context: Context): FlutterEngine {
        main.removeCallbacks(release)
        return engine ?: FlutterEngine(context.applicationContext).also {
            engine = it
            channels = Channels(context.applicationContext, it.dartExecutor.binaryMessenger)
            video = ComputerVideo(it)
            Device(it, context)
            radio = Radio(it, context.applicationContext)
        }
    }

    /** A moment later, so that Dart can finish closing the connection. */
    fun releaseSoon() {
        main.removeCallbacks(release)
        main.postDelayed(release, 1000)
    }

    fun releaseIfUnused() {
        val old = engine ?: return
        if (activity != null || keep) return
        ScreenService.listener = null
        channels?.close()
        channels = null
        video?.close()
        video = null
        radio?.close()
        radio = null
        engine = null
        ShareInbox.clear()
        old.destroy()
    }

    /** Tells Dart, if it runs, that files were shared. */
    fun shared() = tell("flawless/share", "added")

    fun tell(channel: String, method: String) {
        val running = engine ?: return
        MethodChannel(running.dartExecutor.binaryMessenger, channel).invokeMethod(method, null)
    }

    /** The button in the notification. Returns false if there is no Dart code. */
    fun disconnect(context: Context): Boolean {
        val running = engine ?: return false
        context.stopService(Intent(context, ScreenService::class.java))
        MethodChannel(running.dartExecutor.binaryMessenger, "flawless/service")
            .invokeMethod("disconnect", null)
        return true
    }
}
