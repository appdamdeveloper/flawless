package com.appdam.flawless

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.IBinder
import android.os.PowerManager

private const val CHANNEL = "connection"
private const val NOTIFICATION = 1
private const val DISCONNECT = "com.appdam.flawless.DISCONNECT"

/** Keeps the app, the CPU and Wi-Fi awake while a computer is connected. */
class KeepAliveService : Service() {
    companion object {
        private var online = true
        private var running: KeepAliveService? = null

        /** Changes what the notification says while the service runs. */
        fun setOnline(value: Boolean) {
            online = value
            val service = running ?: return
            service.getSystemService(NotificationManager::class.java)
                .notify(NOTIFICATION, service.notification())
        }
    }

    private var cpu: PowerManager.WakeLock? = null
    private var wifi: WifiManager.WifiLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == DISCONNECT) {
            // Dart closes the connection, then stops this service.
            if (!FlawlessEngine.disconnect(this)) stopSelf()
            return START_NOT_STICKY
        }
        // Only here to keep the permission to read the shared files.
        if (intent?.action == ACTION_HOLD) return START_NOT_STICKY
        if (intent?.action == ACTION_CANCEL) {
            FlawlessEngine.tell("flawless/share", "cancel")
            return START_NOT_STICKY
        }
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    NOTIFICATION,
                    notification(),
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE,
                )
            } else {
                startForeground(NOTIFICATION, notification())
            }
            running = this
            lock()
        } catch (e: Exception) {
            stopSelf()
        }
        // The connection lives in the Dart code: nothing to restart alone.
        return START_NOT_STICKY
    }

    private fun notification(): Notification {
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel(CHANNEL, "Connection", NotificationManager.IMPORTANCE_LOW),
            )
            Notification.Builder(this, CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val open = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE,
        )
        val disconnect = PendingIntent.getService(
            this,
            1,
            Intent(this, KeepAliveService::class.java).setAction(DISCONNECT),
            PendingIntent.FLAG_IMMUTABLE,
        )
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        }
        @Suppress("DEPRECATION")
        builder.addAction(
            Notification.Action.Builder(R.drawable.ic_notification, "Disconnect", disconnect)
                .build(),
        )
        return builder
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle("Flawless")
            .setContentText(
                if (online) "Connected to your computer"
                else "Not connected. Trying to reconnect…",
            )
            .setContentIntent(open)
            .setOngoing(true)
            .build()
    }

    private fun lock() {
        if (cpu != null) return
        cpu = (getSystemService(Context.POWER_SERVICE) as PowerManager)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "flawless:transfer")
            .apply { acquire() }
        @Suppress("DEPRECATION")
        wifi = (applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager)
            .createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "flawless:transfer")
            .apply { acquire() }
    }

    override fun onDestroy() {
        running = null
        cpu?.release()
        wifi?.release()
        cpu = null
        wifi = null
        super.onDestroy()
    }
}
