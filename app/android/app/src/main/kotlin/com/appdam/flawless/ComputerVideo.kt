package com.appdam.flawless

import android.media.MediaCodec
import android.media.MediaFormat
import android.os.Build
import android.view.Surface
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry

/** Decodes the computer's screen (H.264) into a Flutter texture. */
class ComputerVideo(private val engine: FlutterEngine) {
    private var texture: TextureRegistry.SurfaceTextureEntry? = null
    private var surface: Surface? = null
    private var codec: MediaCodec? = null
    private var width = 0
    private var height = 0
    private var time = 0L

    init {
        MethodChannel(engine.dartExecutor.binaryMessenger, "flawless/pcvideo")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "frame" -> result.success(
                        runCatching {
                            frame(
                                call.argument<ByteArray>("data")!!,
                                call.argument<Int>("width")!!,
                                call.argument<Int>("height")!!,
                            )
                        }.getOrElse {
                            close()
                            null
                        },
                    )
                    "close" -> {
                        close()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /** The texture's id, or null if the picture could not be taken. */
    private fun frame(data: ByteArray, w: Int, h: Int): Long? {
        if (codec == null || w != width || h != height) start(w, h)
        val decoder = codec!!
        drain(decoder)
        val index = decoder.dequeueInputBuffer(20_000)
        if (index < 0) return null
        decoder.getInputBuffer(index)!!.put(data)
        time += 33_000
        decoder.queueInputBuffer(index, 0, data.size, time, 0)
        drain(decoder)
        return texture!!.id()
    }

    private fun drain(decoder: MediaCodec) {
        val info = MediaCodec.BufferInfo()
        while (true) {
            val index = decoder.dequeueOutputBuffer(info, 5_000)
            if (index >= 0) {
                decoder.releaseOutputBuffer(index, true)
            } else if (index != MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                return
            }
        }
    }

    private fun start(w: Int, h: Int) {
        close()
        val entry = engine.renderer.createSurfaceTexture()
        texture = entry
        entry.surfaceTexture().setDefaultBufferSize(w, h)
        val target = Surface(entry.surfaceTexture())
        surface = target
        val format = MediaFormat.createVideoFormat("video/avc", w, h)
        if (Build.VERSION.SDK_INT >= 30) format.setInteger(MediaFormat.KEY_LOW_LATENCY, 1)
        codec = MediaCodec.createDecoderByType("video/avc").apply {
            configure(format, target, null, 0)
            start()
        }
        width = w
        height = h
    }

    fun close() {
        runCatching { codec?.release() }
        codec = null
        surface?.release()
        surface = null
        texture?.release()
        texture = null
    }
}
