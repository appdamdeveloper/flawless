package com.appdam.flawless

import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.content.res.Configuration
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.util.DisplayMetrics
import android.view.Display

private const val CHANNEL = "screen"
private const val NOTIFICATION = 2
private const val SHORT_SIDE = 720
private const val BIT_RATE = 8_000_000
// While files are moving.
private const val LOW_BIT_RATE = 2_000_000
private const val FPS = 60

/** Where the frames go. Always called on the main thread. */
interface ScreenListener {
    fun onFrame(data: ByteArray, key: Boolean, width: Int, height: Int)
    fun onStopped(error: String?)
}

/** The real screen, and the video made from it. */
class SharedScreen(val width: Int, val height: Int, val videoWidth: Int, val videoHeight: Int)

/** Captures the screen and encodes it to H.264 (Annex B). */
class ScreenService : Service() {
    companion object {
        var listener: ScreenListener? = null
        private var running: ScreenService? = null
        private var lowRate = false

        /** Kept for a sharing that has not started yet. */
        fun setLowRate(low: Boolean) {
            lowRate = low
            running?.applyRate()
        }

        private fun rate() = if (lowRate) LOW_BIT_RATE else BIT_RATE

        /** Null when the screen is not shared. */
        fun screen(): SharedScreen? {
            val service = running ?: return null
            val metrics = service.metrics()
            return SharedScreen(
                metrics.widthPixels,
                metrics.heightPixels,
                service.width,
                service.height,
            )
        }

        fun requestKeyFrame() {
            running?.keyFrame()
        }
    }

    private val main = Handler(Looper.getMainLooper())
    private var projection: MediaProjection? = null
    private var display: VirtualDisplay? = null
    private var codec: MediaCodec? = null
    private var width = 0
    private var height = 0
    private var error: String? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (projection != null) return START_NOT_STICKY
        try {
            // Android 14 wants the service in front before getMediaProjection.
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    NOTIFICATION,
                    notification(),
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION,
                )
            } else {
                startForeground(NOTIFICATION, notification())
            }
            @Suppress("DEPRECATION")
            val consent = intent!!.getParcelableExtra<Intent>("data")!!
            val manager = getSystemService(MediaProjectionManager::class.java)
            val granted = manager.getMediaProjection(Activity.RESULT_OK, consent)!!
            projection = granted
            granted.registerCallback(object : MediaProjection.Callback() {
                override fun onStop() {
                    stopSelf()
                }
            }, main)
            running = this
            encode()
        } catch (e: Exception) {
            error = e.message ?: "Screen capture failed"
            stopSelf()
        }
        return START_NOT_STICKY
    }

    private fun metrics(): DisplayMetrics {
        val metrics = DisplayMetrics()
        @Suppress("DEPRECATION")
        getSystemService(DisplayManager::class.java)
            .getDisplay(Display.DEFAULT_DISPLAY)
            .getRealMetrics(metrics)
        return metrics
    }

    /** The short side is at most 720; encoders like multiples of 16. */
    private fun size(metrics: DisplayMetrics): Pair<Int, Int> {
        val short = minOf(metrics.widthPixels, metrics.heightPixels)
        val scale = minOf(1.0, SHORT_SIDE.toDouble() / short)
        fun fit(side: Int) = (side * scale / 16).toInt() * 16
        return fit(metrics.widthPixels) to fit(metrics.heightPixels)
    }

    private fun encode() {
        val metrics = metrics()
        val (w, h) = size(metrics)
        width = w
        height = h
        val format = MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, w, h).apply {
            setInteger(
                MediaFormat.KEY_COLOR_FORMAT,
                MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface,
            )
            setInteger(MediaFormat.KEY_BIT_RATE, rate())
            setInteger(MediaFormat.KEY_FRAME_RATE, FPS)
            setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 2)
            // A still screen sends no new frames by itself.
            setLong(MediaFormat.KEY_REPEAT_PREVIOUS_FRAME_AFTER, 100_000L)
            setFloat("max-fps-to-encoder", FPS.toFloat())
            setInteger(MediaFormat.KEY_PRIORITY, 0)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                setInteger(MediaFormat.KEY_LATENCY, 0)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                setInteger(MediaFormat.KEY_MAX_B_FRAMES, 0)
            }
        }
        val encoder = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
        codec = encoder
        encoder.setCallback(callback(w, h), main)
        encoder.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
        val surface = encoder.createInputSurface()
        encoder.start()
        val existing = display
        if (existing == null) {
            // Allowed only once for each consent.
            display = projection!!.createVirtualDisplay(
                "flawless", w, h, metrics.densityDpi,
                DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR, surface, null, null,
            )
        } else {
            existing.resize(w, h, metrics.densityDpi)
            existing.surface = surface
        }
    }

    private fun callback(w: Int, h: Int) = object : MediaCodec.Callback() {
        // SPS and PPS: sent again before every key frame.
        private var config = ByteArray(0)

        override fun onInputBufferAvailable(codec: MediaCodec, index: Int) {}

        override fun onOutputBufferAvailable(
            codec: MediaCodec,
            index: Int,
            info: MediaCodec.BufferInfo,
        ) {
            if (codec !== this@ScreenService.codec) return
            val buffer = codec.getOutputBuffer(index) ?: return
            buffer.position(info.offset)
            buffer.limit(info.offset + info.size)
            val bytes = ByteArray(info.size)
            buffer.get(bytes)
            codec.releaseOutputBuffer(index, false)
            if (info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0) {
                config = bytes
            } else if (bytes.isNotEmpty()) {
                val key = info.flags and MediaCodec.BUFFER_FLAG_KEY_FRAME != 0
                listener?.onFrame(if (key) config + bytes else bytes, key, w, h)
            }
        }

        override fun onOutputFormatChanged(codec: MediaCodec, format: MediaFormat) {}

        override fun onError(codec: MediaCodec, e: MediaCodec.CodecException) {
            if (codec !== this@ScreenService.codec) return
            error = "Video encoder failed"
            stopSelf()
        }
    }

    private fun keyFrame() {
        runCatching {
            codec?.setParameters(
                Bundle().apply { putInt(MediaCodec.PARAMETER_KEY_REQUEST_SYNC_FRAME, 0) },
            )
        }
    }

    private fun applyRate() {
        runCatching {
            codec?.setParameters(
                Bundle().apply { putInt(MediaCodec.PARAMETER_KEY_VIDEO_BITRATE, rate()) },
            )
        }
    }

    private fun releaseCodec() {
        val old = codec ?: return
        codec = null
        runCatching { old.stop() }
        old.release()
    }

    // The phone was rotated: a new encoder with the new size.
    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        if (display == null || size(metrics()) == width to height) return
        try {
            releaseCodec()
            encode()
        } catch (e: Exception) {
            error = "Video encoder failed"
            stopSelf()
        }
    }

    private fun notification(): Notification {
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel(CHANNEL, "Screen", NotificationManager.IMPORTANCE_LOW),
            )
            Notification.Builder(this, CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        return builder
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle("Flawless")
            .setContentText("Sharing your screen")
            .setOngoing(true)
            .build()
    }

    // Swiped from the recents: the sharing goes on only while connected.
    override fun onTaskRemoved(rootIntent: Intent?) {
        if (!FlawlessEngine.keep) stopSelf()
    }

    override fun onDestroy() {
        running = null
        releaseCodec()
        display?.release()
        display = null
        projection?.stop()
        projection = null
        listener?.onStopped(error)
        super.onDestroy()
    }
}
