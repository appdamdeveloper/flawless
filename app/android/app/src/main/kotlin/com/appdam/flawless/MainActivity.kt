package com.appdam.flawless

import android.Manifest
import android.app.Activity
import android.content.ComponentName
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.media.MediaScannerConnection
import android.media.projection.MediaProjectionConfig
import android.media.projection.MediaProjectionManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.InputStream
import java.io.OutputStream
import java.util.concurrent.Executors

private const val PICK_FILE = 1001
private const val PICK_FOLDER = 1002
private const val SHARE_SCREEN = 1003

class MainActivity : FlutterActivity() {
    // Files are read here, away from the UI thread.
    private val io = Executors.newSingleThreadExecutor()
    // Thumbnails must not wait for a file transfer.
    private val thumbs = Executors.newSingleThreadExecutor()
    private var input: InputStream? = null
    private var picking: MethodChannel.Result? = null

    // The file that is being received. Android 10+ uses a Uri, older a File.
    private var output: OutputStream? = null
    private var savingUri: Uri? = null
    private var savingFile: File? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (savedInstanceState == null) updateFromPlay(this, resumeOnly = false)
    }

    override fun onResume() {
        super.onResume()
        updateFromPlay(this, resumeOnly = true)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        setUpScreen(flutterEngine)
        setUpControl(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "flawless/access")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "has" -> result.success(hasAccess())
                    "ask" -> {
                        askAccess()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "flawless/thumbs")
            .setMethodCallHandler { call, result ->
                if (call.method != "make") {
                    result.notImplemented()
                } else {
                    val path = call.arguments as String
                    thumbs.execute {
                        // Also catches OutOfMemoryError on a huge picture.
                        val data = runCatching {
                            if (hasAccess()) makeThumbnail(path) else null
                        }.getOrNull()
                        runOnUiThread { result.success(data) }
                    }
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "flawless/service")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "start" -> {
                        startKeepAlive()
                        result.success(null)
                    }
                    "stop" -> {
                        stopKeepAlive()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "flawless/files")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "pick" -> pick(result)
                    "pickFolder" -> pickFolder(result)
                    "open" -> {
                        val uri = Uri.parse(call.arguments as String)
                        background(result) { open(uri) }
                    }
                    "read" -> {
                        val max = call.arguments as Int
                        background(result) { read(max) }
                    }
                    "close" -> background(result) {
                        input?.close()
                        input = null
                        null
                    }
                    "create" -> {
                        val name = call.arguments as String
                        background(result) { create(name) }
                    }
                    "write" -> {
                        val data = call.arguments as ByteArray
                        background(result) {
                            output!!.write(data)
                            null
                        }
                    }
                    "finish" -> background(result) { finishSaving() }
                    "discard" -> background(result) { discard() }
                    else -> result.notImplemented()
                }
            }
    }

    private fun setUpScreen(flutterEngine: FlutterEngine) {
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(messenger, "flawless/screen").setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    askScreen()
                    result.success(null)
                }
                "stop" -> {
                    stopService(Intent(this, ScreenService::class.java))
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

    private fun setUpControl(flutterEngine: FlutterEngine) {
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(messenger, "flawless/control").setMethodCallHandler { call, result ->
            when (call.method) {
                "enabled" -> result.success(controlEnabled())
                "ask" -> {
                    startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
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

    private fun controlEnabled(): Boolean {
        val enabled = Settings.Secure.getString(
            contentResolver,
            Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES,
        ) ?: return false
        val mine = ComponentName(this, ControlService::class.java)
        return enabled.split(':').any { ComponentName.unflattenFromString(it) == mine }
    }

    // Android asks for consent every time.
    private fun askScreen() {
        val manager = getSystemService(MediaProjectionManager::class.java)
        val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            // The whole screen, not a single app.
            manager.createScreenCaptureIntent(MediaProjectionConfig.createConfigForDefaultDisplay())
        } else {
            manager.createScreenCaptureIntent()
        }
        startActivityForResult(intent, SHARE_SCREEN)
    }

    private fun shareScreen(resultCode: Int, data: Intent?) {
        if (resultCode != Activity.RESULT_OK || data == null) {
            ScreenService.listener?.onStopped("Screen sharing was not allowed.")
            return
        }
        val intent = Intent(this, ScreenService::class.java).putExtra("data", data)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            startForegroundService(intent)
        } else {
            startService(intent)
        }
    }

    private fun hasAccess(): Boolean =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            Environment.isExternalStorageManager()
        } else {
            checkSelfPermission(Manifest.permission.READ_EXTERNAL_STORAGE) ==
                PackageManager.PERMISSION_GRANTED
        }

    private fun askAccess() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            startActivity(
                Intent(
                    Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION,
                    Uri.parse("package:$packageName"),
                ),
            )
        } else {
            requestPermissions(arrayOf(Manifest.permission.READ_EXTERNAL_STORAGE), 2002)
        }
    }

    private fun startKeepAlive() {
        val intent = Intent(this, KeepAliveService::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            startForegroundService(intent)
        } else {
            startService(intent)
        }
        // The service works without it; only the notification is hidden.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 2001)
        }
    }

    private fun stopKeepAlive() {
        stopService(Intent(this, KeepAliveService::class.java))
    }

    override fun onDestroy() {
        stopKeepAlive()
        stopService(Intent(this, ScreenService::class.java))
        super.onDestroy()
    }

    private fun pick(result: MethodChannel.Result) {
        if (picking != null) {
            result.error("busy", "The file picker is already open", null)
            return
        }
        picking = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType("*/*")
            .putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
        startActivityForResult(intent, PICK_FILE)
    }

    private fun pickFolder(result: MethodChannel.Result) {
        if (picking != null) {
            result.error("busy", "The file picker is already open", null)
            return
        }
        picking = result
        startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT_TREE), PICK_FOLDER)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == SHARE_SCREEN) {
            shareScreen(resultCode, data)
            return
        }
        if (requestCode == PICK_FOLDER) {
            val result = picking ?: return
            picking = null
            val tree = data?.data
            if (resultCode != Activity.RESULT_OK || tree == null) {
                result.success(null)
            } else {
                background(result) { listFolder(contentResolver, tree) }
            }
            return
        }
        if (requestCode != PICK_FILE) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val result = picking ?: return
        picking = null
        if (resultCode != Activity.RESULT_OK || data == null) {
            result.success(emptyList<Any>())
            return
        }
        // Many files arrive in clipData, a single one in data.
        val clip = data.clipData
        val uris = if (clip != null) {
            (0 until clip.itemCount).map { clip.getItemAt(it).uri }
        } else {
            listOfNotNull(data.data)
        }
        result.success(uris.map { mapOf("uri" to it.toString()) })
    }

    private fun open(uri: Uri): Map<String, Any> {
        var name = "file"
        var size = -1L
        contentResolver.query(uri, null, null, null, null)?.use { cursor ->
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
        input = contentResolver.openInputStream(uri)!!
        return mapOf("name" to name, "size" to size)
    }

    private fun read(max: Int): ByteArray {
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

    private fun create(name: String): Any? {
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
            check(hasAccess()) { "File access is not allowed" }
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
            val uri = contentResolver.insert(
                MediaStore.Downloads.EXTERNAL_CONTENT_URI,
                values,
            )!!
            savingUri = uri
            output = contentResolver.openOutputStream(uri)!!
        } else {
            // No storage permission: the app's own download folder.
            val downloads = getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS)!!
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

    private fun finishSaving(): String {
        output!!.close()
        output = null
        var name = savingFile?.name ?: "file"
        val uri = savingUri
        if (uri != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.Downloads.IS_PENDING, 0)
            }
            contentResolver.update(uri, values, null, null)
            // Android can rename a file that has the same name as another.
            val column = arrayOf(MediaStore.Downloads.DISPLAY_NAME)
            contentResolver.query(uri, column, null, null, null)?.use {
                if (it.moveToFirst()) name = it.getString(0) ?: name
            }
        }
        // So the gallery and other apps see the new file.
        savingFile?.let {
            MediaScannerConnection.scanFile(this, arrayOf(it.path), null, null)
        }
        savingUri = null
        savingFile = null
        return name
    }

    private fun discard(): Any? {
        output?.close()
        output = null
        savingUri?.let { contentResolver.delete(it, null, null) }
        savingFile?.delete()
        savingUri = null
        savingFile = null
        return null
    }

    private fun background(result: MethodChannel.Result, work: () -> Any?) {
        io.execute {
            try {
                val value = work()
                runOnUiThread { result.success(value) }
            } catch (e: Exception) {
                runOnUiThread { result.error("io", e.message, null) }
            }
        }
    }
}
