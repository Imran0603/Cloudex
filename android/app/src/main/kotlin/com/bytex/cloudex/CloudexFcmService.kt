package com.bytex.cloudex

import android.content.Context
import android.os.PowerManager
import android.util.Log
import com.google.firebase.FirebaseApp
import com.google.firebase.messaging.FirebaseMessaging
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage
import org.json.JSONObject
import java.io.OutputStreamWriter
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors

/**
 * High-priority FCM receiver so chat messages, calls, social events, and OTA updates
 * wake up and notify immediately (<1s) even when CloudeX is swiped closed or in Doze mode.
 */
class CloudexFcmService : FirebaseMessagingService() {

    override fun onNewToken(token: String) {
        super.onNewToken(token)
        val appCtx = applicationContext
        val prefs = appCtx.getSharedPreferences(FLUTTER_PREFS, Context.MODE_PRIVATE)
        prefs.edit().putString(PREF_FCM_TOKEN, token).apply()
        subscribeToOtaTopic(appCtx)
        syncTokenToGatewayAsync(appCtx, token)
    }

    override fun onMessageReceived(remoteMessage: RemoteMessage) {
        val data = remoteMessage.data
        val notif = remoteMessage.notification
        if (data.isEmpty() && notif == null) return

        val pm = applicationContext.getSystemService(Context.POWER_SERVICE) as? PowerManager
        val wakeLock = pm?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "CloudeX:FcmPush")
        try {
            wakeLock?.acquire(6000L)
            CloudexCallAndChatNotifier.ensureChannels(applicationContext)
            val type = data["type"]?.trim().orEmpty()

            if (type == "call_incoming") {
                val callId = data["callId"]?.trim().orEmpty()
                if (callId.isEmpty()) return
                val callerId = data["callerId"] ?: ""
                val callerName = data["callerName"] ?: "CloudeX Caller"
                val isVideo = (data["callType"] ?: "audio") == "video"
                CloudexCallAndChatNotifier.showSystemIncomingCall(
                    context = applicationContext,
                    callId = callId,
                    callerId = callerId,
                    callerName = callerName,
                    isVideo = isVideo
                )
                return
            }

            if (type == "call_ended" || type == "call_cancelled") {
                CloudexCallAndChatNotifier.dismissSystemIncomingCall(applicationContext)
                return
            }

            if (type == "ota_update" || data["open_ota_update"] == "true") {
                val version = data["version"]?.trim().orEmpty()
                val versionCode = data["versionCode"]?.toLongOrNull() ?: 0L
                val notes = data["releaseNotes"] ?: notif?.body.orEmpty()
                OtaBackgroundCheckJobService.notifyFromFcmPush(
                    context = applicationContext,
                    versionName = version,
                    versionCode = versionCode,
                    notes = notes
                )
                return
            }

            val silent = data["silent"] == "true" || data["silent"] == "1"
            val senderName = data["senderName"]
                ?: notif?.title
                ?: "CloudeX"
            val body = data["body"]
                ?: notif?.body
                ?: "New notification"
            val threadId = data["threadId"]?.trim().orEmpty()
            val allowInlineActions = (type == "chat_message" || type.isEmpty()) &&
                threadId.isNotEmpty() &&
                threadId != "social_event"

            val senderAvatarUrl = data["senderAvatarUrl"]?.trim().orEmpty()
            CloudexCallAndChatNotifier.showChatNotification(
                context = applicationContext,
                senderName = senderName,
                messageBody = body,
                threadId = threadId.ifEmpty { "social_event" },
                silent = silent,
                allowInlineReply = allowInlineActions,
                senderAvatarUrl = senderAvatarUrl
            )
        } finally {
            try {
                if (wakeLock?.isHeld == true) wakeLock.release()
            } catch (_: Exception) {}
        }
    }

    companion object {
        private const val TAG = "CloudeXFcm"
        const val OTA_TOPIC = "cloudex_ota_updates"
        const val FLUTTER_PREFS = "FlutterSharedPreferences"
        const val PREF_ACCOUNT = "flutter.cloudex_account_v1"
        const val PREF_FCM_TOKEN = "cloudex_fcm_token"
        private val bgExecutor = Executors.newSingleThreadExecutor()

        fun subscribeToOtaTopic(context: Context) {
            try {
                val appCtx = context.applicationContext
                if (FirebaseApp.getApps(appCtx).isEmpty()) {
                    FirebaseApp.initializeApp(appCtx)
                }
                FirebaseMessaging.getInstance().subscribeToTopic(OTA_TOPIC)
            } catch (e: Exception) {
                Log.w(TAG, "OTA topic subscribe skipped: ${e.message}")
            }
        }

        fun ensureTopicAndSyncToken(context: Context) {
            try {
                val appCtx = context.applicationContext
                if (FirebaseApp.getApps(appCtx).isEmpty()) {
                    FirebaseApp.initializeApp(appCtx)
                }
                FirebaseMessaging.getInstance().subscribeToTopic(OTA_TOPIC)
                FirebaseMessaging.getInstance().token
                    .addOnSuccessListener { token ->
                        if (!token.isNullOrBlank()) {
                            appCtx.getSharedPreferences(FLUTTER_PREFS, Context.MODE_PRIVATE)
                                .edit()
                                .putString(PREF_FCM_TOKEN, token)
                                .apply()
                            syncTokenToGatewayAsync(appCtx, token)
                        }
                    }
            } catch (e: Exception) {
                Log.w(TAG, "ensureTopicAndSyncToken skipped: ${e.message}")
            }
        }

        fun syncTokenToGatewayAsync(context: Context, token: String) {
            val cleanToken = token.trim()
            if (cleanToken.isEmpty()) return
            val appCtx = context.applicationContext
            bgExecutor.execute {
                var conn: HttpURLConnection? = null
                try {
                    val prefs = appCtx.getSharedPreferences(FLUTTER_PREFS, Context.MODE_PRIVATE)
                    val accRaw = prefs.getString(PREF_ACCOUNT, null) ?: return@execute
                    val myId = JSONObject(accRaw).optString("cloudexId", "").trim()
                    if (myId.isEmpty()) return@execute
                    val idToken = prefs.getString("flutter.cloudex_bg_id_token_v1", "")?.trim() ?: ""

                    conn = (URL("https://cloudex.bytex.work/messenger/device-token")
                        .openConnection() as HttpURLConnection).apply {
                        requestMethod = "POST"
                        doOutput = true
                        connectTimeout = 8000
                        readTimeout = 8000
                        setRequestProperty("Content-Type", "application/json")
                        setRequestProperty("X-CloudeX-Id", myId)
                        setRequestProperty("X-FCM-Token", cleanToken)
                        if (idToken.isNotEmpty()) {
                            setRequestProperty("Authorization", "Bearer $idToken")
                        }
                    }
                    val payload = JSONObject().apply {
                        put("userId", myId)
                        put("fcmToken", cleanToken)
                        put("platform", "android")
                    }.toString()
                    OutputStreamWriter(conn.outputStream, Charsets.UTF_8).use { it.write(payload) }
                    conn.responseCode
                } catch (e: Exception) {
                    Log.w(TAG, "FCM token sync skipped: ${e.message}")
                } finally {
                    conn?.disconnect()
                }
            }
        }
    }
}
