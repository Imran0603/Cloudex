package com.bytex.cloudex

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat

/**
 * Android Foreground Service (dataSync) that keeps active CloudeX transfers
 * eligible to continue while the user switches apps or removes the activity task.
 */
class CloudSyncForegroundService : Service() {

    companion object {
        private const val CHANNEL_ID = "cloudex_cloud_sync_bg"
        const val NOTIFICATION_ID = 7310
        const val ACTION_START_OR_UPDATE = "com.bytex.cloudex.CLOUD_SYNC_START"
        const val ACTION_STOP = "com.bytex.cloudex.CLOUD_SYNC_STOP"
        const val EXTRA_TITLE = "title"
        const val EXTRA_BODY = "body"
    }

    private val watchdogHandler = android.os.Handler(android.os.Looper.getMainLooper())
    private val watchdogStopRunnable = Runnable {
        stopForegroundCompat()
        stopSelf()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        ensureChannel()
    }

    override fun onDestroy() {
        watchdogHandler.removeCallbacks(watchdogStopRunnable)
        stopForegroundCompat()
        try {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.cancel(NOTIFICATION_ID)
        } catch (_: Exception) {}
        super.onDestroy()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            watchdogHandler.removeCallbacks(watchdogStopRunnable)
            stopForegroundCompat()
            stopSelf()
            return START_NOT_STICKY
        }

        // Keep long, slow-network transfers alive; completion/cancellation stops
        // this service explicitly. The watchdog only clears orphaned services.
        watchdogHandler.removeCallbacks(watchdogStopRunnable)
        watchdogHandler.postDelayed(watchdogStopRunnable, 4 * 60 * 60 * 1000L)

        val title = intent?.getStringExtra(EXTRA_TITLE)?.takeIf { it.isNotBlank() }
            ?: "CloudeX Cloud Sync"
        val body = intent?.getStringExtra(EXTRA_BODY)?.takeIf { it.isNotBlank() }
            ?: "Syncing file changes in background…"

        val notification = buildNotification(title, body)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
                )
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
        } catch (_: Exception) {
            try {
                startForeground(NOTIFICATION_ID, notification)
            } catch (_: Exception) {}
        }
        return START_STICKY
    }

    private fun stopForegroundCompat() {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(true)
            }
        } catch (_: Exception) {}
    }

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (nm.getNotificationChannel(CHANNEL_ID) == null) {
                val ch = NotificationChannel(
                    CHANNEL_ID,
                    "Cloud Background Sync",
                    NotificationManager.IMPORTANCE_LOW
                ).apply {
                    description = "Keeps file moves, deletes, and Private Vault transfers syncing in background"
                    setShowBadge(false)
                }
                nm.createNotificationChannel(ch)
            }
        }
    }

    private fun buildNotification(title: String, body: String): Notification {
        val launchIntent = packageManager.getLaunchIntentForPackage(packageName)
        val pendingIntent = if (launchIntent != null) {
            PendingIntent.getActivity(
                this,
                0,
                launchIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
        } else {
            null
        }
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText(body)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setProgress(0, 0, true)
            .setContentIntent(pendingIntent)
            .build()
    }
}
