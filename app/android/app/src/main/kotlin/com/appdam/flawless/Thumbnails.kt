package com.appdam.flawless

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.media.ExifInterface
import android.media.MediaMetadataRetriever
import java.io.ByteArrayOutputStream

private const val SIDE = 96
private val VIDEOS = setOf("mp4", "mkv", "mov", "webm", "3gp")

/** A small JPEG of a picture or video, or null. */
fun makeThumbnail(path: String): ByteArray? {
    val video = path.substringAfterLast('.').lowercase() in VIDEOS
    val source = (if (video) videoFrame(path) else picture(path)) ?: return null
    val scale = SIDE.toFloat() / minOf(source.width, source.height)
    val matrix = Matrix()
    if (scale < 1) matrix.postScale(scale, scale)
    if (!video) matrix.postRotate(rotation(path))
    val small = Bitmap.createBitmap(source, 0, 0, source.width, source.height, matrix, true)
    val out = ByteArrayOutputStream()
    small.compress(Bitmap.CompressFormat.JPEG, 70, out)
    return out.toByteArray()
}

// Decoded at a reduced size, so a large photo does not fill the memory.
private fun picture(path: String): Bitmap? {
    val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
    BitmapFactory.decodeFile(path, bounds)
    var sample = 1
    while (minOf(bounds.outWidth, bounds.outHeight) / (sample * 2) >= SIDE) sample *= 2
    return BitmapFactory.decodeFile(path, BitmapFactory.Options().apply { inSampleSize = sample })
}

private fun videoFrame(path: String): Bitmap? {
    val retriever = MediaMetadataRetriever()
    return try {
        retriever.setDataSource(path)
        retriever.frameAtTime
    } finally {
        retriever.release()
    }
}

private fun rotation(path: String): Float =
    when (ExifInterface(path).getAttributeInt(ExifInterface.TAG_ORIENTATION, 1)) {
        ExifInterface.ORIENTATION_ROTATE_90 -> 90f
        ExifInterface.ORIENTATION_ROTATE_180 -> 180f
        ExifInterface.ORIENTATION_ROTATE_270 -> 270f
        else -> 0f
    }
