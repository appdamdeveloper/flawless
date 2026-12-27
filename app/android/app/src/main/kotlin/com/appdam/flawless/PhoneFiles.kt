package com.appdam.flawless

import android.content.ContentValues
import android.content.Context
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.provider.OpenableColumns
import java.io.File
import java.io.InputStream
import java.io.OutputStream

/** Reads the file that is sent and writes the one that is received. */
class PhoneFiles(private val context: Context) {
    private var input: InputStream? = null

    // The file that is being received. Android 10+ uses a Uri, older a File.
    private var output: OutputStream? = null
    private var savingUri: Uri? = null
    private var savingFile: File? = null

    fun write(data: ByteArray): Any? {
        output!!.write(data)
        return null
    }

    fun close(): Any? {
        input?.close()
        input = null
        return null
    }

    fun open(uri: Uri): Map<String, Any> {
        var name = "file"
        var size = -1L
        context.contentResolver.query(uri, null, null, null, null)?.use { cursor ->
            if (cursor.moveToFirst()) {
                val nameColumn = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                val sizeColumn = cursor.getColumnIndex(OpenableColumns.SIZE)
                if (nameColumn >= 0) name = cursor.getString(nameColumn) ?: name
                if (sizeColumn >= 0 && !cursor.isNull(sizeColumn)) {
                    size = cursor.getLong(sizeColumn)
                }
            }
        }
        input?.close()
        input = context.contentResolver.openInputStream(uri)!!
        return mapOf("name" to name, "size" to size)
    }

    fun read(max: Int): ByteArray {
        val stream = input!!
        val buffer = ByteArray(max)
        var filled = 0
        while (filled < max) {
            val count = stream.read(buffer, filled, max - filled)
            if (count < 0) break
            filled += count
        }
        return if (filled == max) buffer else buffer.copyOf(filled)
    }

    fun create(name: String): Any? {
        discard()
        // "folder/sub/file": every part is cleaned on its own.
        val parts = name.split('/')
            .filter { it.isNotEmpty() }
            .map { clean(it) }
            .ifEmpty { listOf("file") }
        val safe = parts.last()
        val sub = parts.dropLast(1).joinToString("") { "/$it" }
        // "/..." is a folder that the computer chose in the phone's storage.
        if (name.startsWith("/")) {
            check(hasAccess(context)) { "File access is not allowed" }
            val folder = File(Environment.getExternalStorageDirectory(), sub.removePrefix("/"))
            folder.mkdirs()
            var file = File(folder, safe)
            var i = 1
            while (file.exists()) file = File(folder, "($i) $safe").also { i++ }
            // Opened first: a failure must not leave a file to be deleted.
            output = file.outputStream()
            savingFile = file
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, safe)
                put(
                    MediaStore.Downloads.RELATIVE_PATH,
                    Environment.DIRECTORY_DOWNLOADS + "/Flawless" + sub,
                )
                put(MediaStore.Downloads.IS_PENDING, 1)
            }
            val uri = context.contentResolver.insert(
                MediaStore.Downloads.EXTERNAL_CONTENT_URI,
                values,
            )!!
            savingUri = uri
            output = context.contentResolver.openOutputStream(uri)!!
        } else {
            // No storage permission: the app's own download folder.
            val downloads = context.getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS)!!
            val folder = File(downloads, sub.removePrefix("/"))
            folder.mkdirs()
            var file = File(folder, safe)
            var i = 1
            while (file.exists()) file = File(folder, "($i) $safe").also { i++ }
            savingFile = file
            output = file.outputStream()
        }
        return null
    }

    private fun clean(part: String): String =
        part.replace(Regex("[\\\\/:*?\"<>|\\x00-\\x1f]"), "_")
            .trimStart('.')
            .ifEmpty { "file" }

    fun finishSaving(): String {
        output!!.close()
        output = null
        var name = savingFile?.name ?: "file"
        val uri = savingUri
        if (uri != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.Downloads.IS_PENDING, 0)
            }
            context.contentResolver.update(uri, values, null, null)
            // Android can rename a file that has the same name as another.
            val column = arrayOf(MediaStore.Downloads.DISPLAY_NAME)
            context.contentResolver.query(uri, column, null, null, null)?.use {
                if (it.moveToFirst()) name = it.getString(0) ?: name
            }
        }
        // So the gallery and other apps see the new file.
        val file = savingFile
        if (file != null) {
            val size = file.length()
            MediaScannerConnection.scanFile(context, arrayOf(file.path), null) { _, scanned ->
                showReceived(context, name, size, scanned)
            }
        } else if (uri != null) {
            val size = runCatching {
                context.contentResolver.openFileDescriptor(uri, "r")?.use { it.statSize }
            }.getOrNull() ?: 0L
            showReceived(context, name, size, uri)
        }
        savingUri = null
        savingFile = null
        return name
    }

    fun discard(): Any? {
        output?.close()
        output = null
        savingUri?.let { context.contentResolver.delete(it, null, null) }
        savingFile?.delete()
        savingUri = null
        savingFile = null
        return null
    }
}
