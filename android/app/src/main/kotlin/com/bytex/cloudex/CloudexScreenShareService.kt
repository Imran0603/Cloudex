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
import androidx.core.content.ContextCompat

/**
 * Android 14+ (API 34+) compliant MediaProjection foreground service.
 * Must be running before flutter_webrtc invokes getDisplayMedia() so Android
 * does not throw SecurityException and terminate the app during screen sharing.
 */
class CloudexScreenShareService : Service() {

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
            return START_NOT_STICKY
        }

        ensureChannel()
        val notification = buildNotification()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
        isRunning = true
        readyLatch?.countDown()
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        isRunning = false
        readyLatch?.countDown()
        super.onDestroy()
    }

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        if (nm.getNotificationChannel(CHANNEL_ID) == null) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "CloudeX Screen Sharing",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Active while sharing your screen in a CloudeX call"
                setShowBadge(false)
            }
            nm.createNotificationChannel(channel)
        }
    }

    private fun buildNotification(): Notification {
        val openIntent = Intent(this, MainActivity::class.java).apply {
            action = Intent.ACTION_MAIN
            addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        }
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        val pending = PendingIntent.getActivity(this, 9840, openIntent, flags)

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_cloudex)
            .setContentTitle("Sharing screen in CloudeX")
            .setContentText("Tap to return to your call")
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setOngoing(true)
            .setSilent(true)
            .setContentIntent(pending)
            .build()
    }

    companion object {
        private const val CHANNEL_ID = "cloudex_screen_share_v1"
        private const val NOTIFICATION_ID = 9841
        private const val ACTION_STOP = "com.bytex.cloudex.ACTION_STOP_SCREEN_SHARE"

        @Volatile
        var isRunning: Boolean = false
            private set

        @Volatile
        private var readyLatch: java.util.concurrent.CountDownLatch? = null

        fun start(context: Context) {
            val appCtx = context.applicationContext
            val intent = Intent(appCtx, CloudexScreenShareService::class.java)
            ContextCompat.startForegroundService(appCtx, intent)
        }

        fun startAndAwait(context: Context, timeoutMs: Long = 450L) {
            val latch = java.util.concurrent.CountDownLatch(1)
            readyLatch = latch
            start(context)
            try {
                latch.await(timeoutMs, java.util.concurrent.TimeUnit.MILLISECONDS)
            } catch (_: Exception) {}
        }

        fun stop(context: Context) {
            val appCtx = context.applicationContext
            val intent = Intent(appCtx, CloudexScreenShareService::class.java).apply {
                action = ACTION_STOP
            }
            try {
                appCtx.stopService(intent)
            } catch (_: Exception) {}
            isRunning = false
        }
    }
}
