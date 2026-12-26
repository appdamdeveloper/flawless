package com.appdam.flawless

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.projection.MediaProjectionConfig
import android.media.projection.MediaProjectionManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

private const val PICK_FILE = 1001
private const val PICK_FOLDER = 1002
private const val SHARE_SCREEN = 1003

// Kept outside the activity: Android can replace it while the picker is open.
private var picking: MethodChannel.Result? = null

/** The screen of the app. The engine behind it is in [FlawlessEngine]. */
class MainActivity : FlutterActivity() {
    override fun provideFlutterEngine(context: Context): FlutterEngine =
        FlawlessEngine.get(context)

    override fun shouldDestroyEngineWithHost(): Boolean = false

    override fun onCreate(savedInstanceState: Bundle?) {
        FlawlessEngine.activity = this
        super.onCreate(savedInstanceState)
        if (savedInstanceState == null) updateFromPlay(this, resumeOnly = false)
    }

    override fun onResume() {
        super.onResume()
        FlawlessEngine.activity = this
        updateFromPlay(this, resumeOnly = true)
    }

    override fun onDestroy() {
        super.onDestroy()
        if (FlawlessEngine.activity !== this) return
        FlawlessEngine.activity = null
        // Connected: the connection and the screen sharing go on.
        if (FlawlessEngine.keep) return
        stopService(Intent(this, ScreenService::class.java))
        FlawlessEngine.releaseIfUnused()
    }

    fun askNotifications() {
        // The service works without it; only the notification is hidden.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 2001)
        }
    }

    // Android asks for consent every time.
    fun askScreen() {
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

    fun askAccess() {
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

    fun pick(result: MethodChannel.Result) {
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

    fun pickFolder(result: MethodChannel.Result) {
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
                // The activity can be gone before the folder is read.
                val resolver = applicationContext.contentResolver
                val main = Handler(Looper.getMainLooper())
                Thread {
                    try {
                        val list = listFolder(resolver, tree)
                        main.post { result.success(list) }
                    } catch (e: Exception) {
                        main.post { result.error("io", e.message, null) }
                    }
                }.start()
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
}
