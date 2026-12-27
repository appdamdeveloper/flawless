package com.appdam.flawless

import android.app.DownloadManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.text.format.Formatter
import android.webkit.MimeTypeMap

private const val RECEIVED = "received"
private var nextId = 100

/** The popup about a file from the computer; a tap opens the file. */
fun showReceived(context: Context, name: String, size: Long, uri: Uri?) {
    val manager = context.getSystemService(NotificationManager::class.java)
    val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
        manager.createNotificationChannel(
            NotificationChannel(RECEIVED, "Received files", NotificationManager.IMPORTANCE_HIGH),
        )
        Notification.Builder(context, RECEIVED)
    } else {
        @Suppress("DEPRECATION")
        Notification.Builder(context).setPriority(Notification.PRIORITY_HIGH)
    }
    val id = nextId++
    val extension = name.substringAfterLast('.', "").lowercase()
    val type = MimeTypeMap.getSingleton().getMimeTypeFromExtension(extension)
    // Installing needs its own permission: those are opened from Downloads.
    val open = if (uri != null && type != null && extension != "apk") {
        Intent(Intent.ACTION_VIEW)
            .setDataAndType(uri, type)
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
    } else {
        Intent(DownloadManager.ACTION_VIEW_DOWNLOADS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    }
    try {
        builder.setSmallIcon(R.drawable.ic_notification)
            .setContentTitle("File received: $name")
            .setContentText("${Formatter.formatShortFileSize(context, size)} · Tap to open")
            .setContentIntent(
                PendingIntent.getActivity(context, id, open, PendingIntent.FLAG_IMMUTABLE),
            )
            .setAutoCancel(true)
        manager.notify(id, builder.build())
    } catch (e: SecurityException) {
        // The file is saved; only the popup is missing.
    }
}
