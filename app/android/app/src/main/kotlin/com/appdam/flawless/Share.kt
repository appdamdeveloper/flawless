package com.appdam.flawless

import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.widget.Toast
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

private const val TRANSFERS = "transfers"
private const val PROGRESS = 2
private const val REQUESTS = "requests"
private const val REQUEST = 3
const val ACTION_HOLD = "com.appdam.flawless.HOLD"
const val ACTION_CANCEL = "com.appdam.flawless.CANCEL"

/** The files from Android's Share that Dart has not taken yet. */
object ShareInbox {
    private val pending = mutableListOf<Uri>()
    // Their read permission has to move to the service when it starts.
    private val held = mutableListOf<Uri>()

    fun add(uris: List<Uri>) {
        pending.addAll(uris)
        held.addAll(uris)
    }

    fun take(): List<String> = pending.map { it.toString() }.also { pending.clear() }

    /** Lets whoever gets [intent] read the shared files. */
    fun grant(intent: Intent, uris: List<Uri> = held) {
        if (uris.isEmpty()) return
        val clip = ClipData.newRawUri("", uris[0])
        uris.drop(1).forEach { clip.addItem(ClipData.Item(it)) }
        intent.clipData = clip
        intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    }

    /** The service has the permission now. */
    fun granted() = held.clear()

    fun clear() {
        pending.clear()
        held.clear()
    }

    fun channel(context: Context, messenger: BinaryMessenger) {
        MethodChannel(messenger, "flawless/share").setMethodCallHandler { call, result ->
            when (call.method) {
                "take" -> result.success(take())
                "notice" -> {
                    notice(
                        context,
                        call.argument<String>("title"),
                        call.argument<String>("body") ?: "",
                        call.argument<Int>("percent"),
                    )
                    result.success(null)
                }
                "ask" -> {
                    askForScreen(context)
                    result.success(null)
                }
                "asked" -> {
                    context.getSystemService(NotificationManager::class.java).cancel(REQUEST)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    /** A tap opens the app, where the question waits. */
    private fun askForScreen(context: Context) {
        val manager = context.getSystemService(NotificationManager::class.java)
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(
                NotificationChannel(REQUESTS, "Requests", NotificationManager.IMPORTANCE_HIGH),
            )
            Notification.Builder(context, REQUESTS)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context).setPriority(Notification.PRIORITY_HIGH)
        }
        val open = PendingIntent.getActivity(
            context,
            3,
            Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE,
        )
        builder.setSmallIcon(R.drawable.ic_notification)
            .setContentTitle("Your computer wants to see the screen")
            .setContentText("Tap to answer")
            .setContentIntent(open)
            .setAutoCancel(true)
        manager.notify(REQUEST, builder.build())
    }

    private fun notice(context: Context, title: String?, body: String, percent: Int?) {
        val manager = context.getSystemService(NotificationManager::class.java)
        if (title == null) return manager.cancel(PROGRESS)
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(
                NotificationChannel(TRANSFERS, "Transfers", NotificationManager.IMPORTANCE_LOW),
            )
            Notification.Builder(context, TRANSFERS)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }
        builder.setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(title)
            .setContentText(body)
            .setOnlyAlertOnce(true)
        if (percent != null) {
            val cancel = PendingIntent.getService(
                context,
                2,
                Intent(context, KeepAliveService::class.java).setAction(ACTION_CANCEL),
                PendingIntent.FLAG_IMMUTABLE,
            )
            @Suppress("DEPRECATION")
            builder.setProgress(100, percent, false)
                .setOngoing(true)
                .addAction(
                    Notification.Action.Builder(R.drawable.ic_notification, "Cancel", cancel)
                        .build(),
                )
        }
        manager.notify(PROGRESS, builder.build())
    }
}

/** What Share opens. It has no screen of its own. */
class ShareActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val uris = shared()
        if (uris.isEmpty()) {
            Toast.makeText(this, "Flawless can only send files.", Toast.LENGTH_LONG).show()
        } else {
            ShareInbox.add(uris)
            if (FlawlessEngine.keep) {
                // Connected: send without opening the app.
                val hold = Intent(this, KeepAliveService::class.java).setAction(ACTION_HOLD)
                ShareInbox.grant(hold, uris)
                startService(hold)
                FlawlessEngine.shared()
                Toast.makeText(this, "Added to Flawless", Toast.LENGTH_SHORT).show()
            } else {
                val open = Intent(this, MainActivity::class.java)
                    .setAction(ACTION_HOLD)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                ShareInbox.grant(open, uris)
                startActivity(open)
                FlawlessEngine.shared()
            }
        }
        finish()
    }

    @Suppress("DEPRECATION")
    private fun shared(): List<Uri> {
        val list = when (intent.action) {
            Intent.ACTION_SEND ->
                listOfNotNull(intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM))
            Intent.ACTION_SEND_MULTIPLE ->
                intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM) ?: arrayListOf()
            else -> emptyList<Uri>()
        }
        // Never a file path: it could name this app's private files.
        return list.filter { it.scheme == "content" }
    }
}
