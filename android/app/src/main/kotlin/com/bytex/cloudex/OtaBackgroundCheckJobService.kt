package com.bytex.cloudex

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import androidx.core.content.pm.PackageInfoCompat
import org.json.JSONObject
import java.io.BufferedReader
import java.io.InputStreamReader
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors

/**
 * Native Android JobService that periodically checks CloudeX OTA endpoint even when
 * the app is completely closed, posting a high-priority Android notification whenever
 * a newer release is available.
 */
class OtaBackgroundCheckJobService : JobService() {

    private val executor = Executors.newSingleThreadExecutor()

    override fun onStartJob(params: JobParameters?): Boolean {
        executor.execute {
            try {
                checkForOtaUpdateAndNotify(applicationContext)
            } catch (e: Exception) {
                Log.w(TAG, "Background OTA check skipped: ${e.message}")
            } finally {
                jobFinished(params, false)
            }
        }
        return true
    }

    override fun onStopJob(params: JobParameters?): Boolean {
        return true
    }

    companion object {
        private const val TAG = "CloudeXOtaJob"
        private const val JOB_ID = 7401
        private const val OTA_CHANNEL_ID = "cloudex_ota_updates_v2"
        private const val OTA_CHANNEL_NAME = "CloudeX Updates (OTA)"
        private const val OTA_NOTIFICATION_ID = 9991
        private const val FLUTTER_PREFS = "FlutterSharedPreferences"
        private const val PREF_NOTIFY_OTA = "flutter.pref_notify_ota"
        private const val PREF_LAST_NOTIFIED_CODE = "flutter.last_notified_ota_version_code"

        private val ENDPOINTS = arrayOf(
            "https://cloudex.bytex.work/api/ota/version",
            "https://huggingface.co/datasets/6002-30-90/8472916304/resolve/main/app_updates/version.json"
        )

        fun schedule(context: Context) {
            try {
                val appCtx = context.applicationContext
                val scheduler =
                    appCtx.getSystemService(Context.JOB_SCHEDULER_SERVICE) as? JobScheduler
                        ?: return
                val existing = scheduler.getPendingJob(JOB_ID)
                if (existing != null) return

                val component = ComponentName(appCtx, OtaBackgroundCheckJobService::class.java)
                val info = JobInfo.Builder(JOB_ID, component)
                    .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                    .setPeriodic(15L * 60L * 1000L) // Every 15 minutes
                    .setPersisted(true) // Survives device reboot
                    .build()
                scheduler.schedule(info)
            } catch (e: Exception) {
                Log.w(TAG, "Unable to schedule OTA background job: ${e.message}")
            }
        }

        private fun readLongPrefSafe(prefs: android.content.SharedPreferences, key: String): Long {
            return try {
                prefs.getLong(key, 0L)
            } catch (_: ClassCastException) {
                try {
                    prefs.getInt(key, 0).toLong()
                } catch (_: Exception) {
                    prefs.getString(key, null)?.toLongOrNull() ?: 0L
                }
            }
        }

        private fun checkForOtaUpdateAndNotify(context: Context) {
            val prefs = context.getSharedPreferences(FLUTTER_PREFS, Context.MODE_PRIVATE)
            val notifyEnabled = try {
                prefs.getBoolean(PREF_NOTIFY_OTA, true)
            } catch (_: Exception) {
                true
            }
            if (!notifyEnabled) {
                return
            }

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                val granted = ContextCompat.checkSelfPermission(
                    context,
                    Manifest.permission.POST_NOTIFICATIONS
                ) == PackageManager.PERMISSION_GRANTED
                if (!granted) return
            }

            val pkgInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                context.packageManager.getPackageInfo(
                    context.packageName,
                    PackageManager.PackageInfoFlags.of(0)
                )
            } else {
                @Suppress("DEPRECATION")
                context.packageManager.getPackageInfo(context.packageName, 0)
            }
            val installedCode = PackageInfoCompat.getLongVersionCode(pkgInfo)
            val lastNotifiedCode = readLongPrefSafe(prefs, PREF_LAST_NOTIFIED_CODE)

            val manifest = fetchManifestJson() ?: return
            val remoteCode = manifest.optLong("versionCode", 0L)
            val remoteVersion = manifest.optString("version", "").trim()
            val releaseNotes = manifest.optString("releaseNotes", "").trim()

            if (remoteCode <= installedCode || remoteCode <= lastNotifiedCode || remoteVersion.isEmpty()) {
                return
            }

            postUpdateNotification(context, remoteVersion, releaseNotes)
            prefs.edit().putLong(PREF_LAST_NOTIFIED_CODE, remoteCode).apply()
        }

        private fun fetchManifestJson(): JSONObject? {
            for (endpoint in ENDPOINTS) {
                var conn: HttpURLConnection? = null
                try {
                    conn = (URL(endpoint).openConnection() as HttpURLConnection).apply {
                        requestMethod = "GET"
                        connectTimeout = 8000
                        readTimeout = 8000
                        setRequestProperty("Cache-Control", "no-cache")
                    }
                    if (conn.responseCode == 200) {
                        val body = BufferedReader(InputStreamReader(conn.inputStream)).use {
                            it.readText()
                        }
                        return JSONObject(body)
                    }
                } catch (_: Exception) {
                } finally {
                    conn?.disconnect()
                }
            }
            return null
        }

        fun notifyFromFcmPush(
            context: Context,
            versionName: String,
            versionCode: Long,
            notes: String
        ) {
            try {
                val prefs = context.getSharedPreferences(FLUTTER_PREFS, Context.MODE_PRIVATE)
                val notifyEnabled = try {
                    prefs.getBoolean(PREF_NOTIFY_OTA, true)
                } catch (_: Exception) {
                    true
                }
                if (!notifyEnabled) return

                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    val granted = ContextCompat.checkSelfPermission(
                        context,
                        Manifest.permission.POST_NOTIFICATIONS
                    ) == PackageManager.PERMISSION_GRANTED
                    if (!granted) return
                }

                val pkgInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    context.packageManager.getPackageInfo(
                        context.packageName,
                        PackageManager.PackageInfoFlags.of(0)
                    )
                } else {
                    @Suppress("DEPRECATION")
                    context.packageManager.getPackageInfo(context.packageName, 0)
                }
                val installedCode = PackageInfoCompat.getLongVersionCode(pkgInfo)
                if (versionCode > 0L && versionCode <= installedCode) return

                val label = versionName.ifBlank {
                    if (versionCode > 0L) "build $versionCode" else "latest"
                }
                postUpdateNotification(context, label, notes)
                if (versionCode > 0L) {
                    prefs.edit().putLong(PREF_LAST_NOTIFIED_CODE, versionCode).apply()
                }
            } catch (e: Exception) {
                Log.w(TAG, "FCM OTA notify skipped: ${e.message}")
            }
        }

        private fun postUpdateNotification(
            context: Context,
            versionName: String,
            notes: String
        ) {
            val nm =
                context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                    ?: return

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val channel = NotificationChannel(
                    OTA_CHANNEL_ID,
                    OTA_CHANNEL_NAME,
                    NotificationManager.IMPORTANCE_HIGH
                ).apply {
                    description = "Notifications and background downloads for CloudeX OTA updates"
                    enableVibration(true)
                }
                nm.createNotificationChannel(channel)
            }

            val openIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
                putExtra("open_ota_update", true)
            }
            val pendingIntent = PendingIntent.getActivity(
                context,
                OTA_NOTIFICATION_ID,
                openIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

            val expandedText = if (notes.isNotEmpty()) {
                "$notes\n\nTap to update CloudeX now."
            } else {
                "CloudeX v$versionName is ready. Tap to download and install."
            }

            val notification = NotificationCompat.Builder(context, OTA_CHANNEL_ID)
                .setSmallIcon(R.drawable.ic_stat_cloudex)
                .setContentTitle("CloudeX Update Available (v$versionName)")
                .setContentText("New version v$versionName is ready. Tap to update.")
                .setStyle(NotificationCompat.BigTextStyle().bigText(expandedText))
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setCategory(NotificationCompat.CATEGORY_STATUS)
                .setAutoCancel(true)
                .setContentIntent(pendingIntent)
                .build()

            nm.notify(OTA_NOTIFICATION_ID, notification)
        }
    }
}
