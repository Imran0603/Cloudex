package com.bytex.cloudex

import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.util.Log
import org.json.JSONObject
import java.io.BufferedReader
import java.io.InputStreamReader
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors

/**
 * Native Android JobService that checks for unread CloudeX chats and incoming calls
 * even when CloudeX is completely closed or after device reboot.
 */
class MessengerBackgroundJobService : JobService() {

    private val executor = Executors.newSingleThreadExecutor()

    override fun onStartJob(params: JobParameters?): Boolean {
        executor.execute {
            try {
                checkMessengerBootstrap(applicationContext)
            } catch (e: Exception) {
                Log.w(TAG, "Background messenger check skipped: ${e.message}")
            } finally {
                jobFinished(params, false)
            }
        }
        return true
    }

    override fun onStopJob(params: JobParameters?): Boolean = true

    companion object {
        private const val TAG = "CloudeXMsgJob"
        private const val JOB_ID = 7402
        private const val FLUTTER_PREFS = "FlutterSharedPreferences"
        private const val PREF_ACCOUNT = "flutter.cloudex_account_v1"
        private const val PREF_ID_TOKEN = "flutter.cloudex_bg_id_token_v1"
        private const val PREF_LAST_MSG_TS = "cloudex_bg_last_notified_msg_ts"
        private const val PREF_LAST_CALL_ID = "cloudex_bg_last_notified_call_id"

        fun schedule(context: Context) {
            try {
                val appCtx = context.applicationContext
                val scheduler =
                    appCtx.getSystemService(Context.JOB_SCHEDULER_SERVICE) as? JobScheduler
                        ?: return
                if (scheduler.getPendingJob(JOB_ID) != null) return

                val component = ComponentName(appCtx, MessengerBackgroundJobService::class.java)
                val info = JobInfo.Builder(JOB_ID, component)
                    .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                    .setPeriodic(15L * 60L * 1000L)
                    .setPersisted(true)
                    .setBackoffCriteria(60L * 1000L, JobInfo.BACKOFF_POLICY_EXPONENTIAL)
                    .build()
                scheduler.schedule(info)
            } catch (e: Exception) {
                Log.w(TAG, "Unable to schedule messenger job: ${e.message}")
            }
        }

        fun triggerImmediateCheck(context: Context) {
            Executors.newSingleThreadExecutor().execute {
                try {
                    checkMessengerBootstrap(context.applicationContext)
                } catch (_: Exception) {}
            }
        }

        private fun checkMessengerBootstrap(context: Context) {
            val prefs = context.getSharedPreferences(FLUTTER_PREFS, Context.MODE_PRIVATE)
            val accRaw = prefs.getString(PREF_ACCOUNT, null) ?: return
            val myId = JSONObject(accRaw).optString("cloudexId", "").trim()
            if (myId.isEmpty()) return
            val idToken = prefs.getString(PREF_ID_TOKEN, "")?.trim() ?: ""
            val fcmToken = prefs.getString(CloudexFcmService.PREF_FCM_TOKEN, "")?.trim() ?: ""

            val conn = (URL("https://cloudex.bytex.work/messenger/bootstrap?userId=$myId")
                .openConnection() as HttpURLConnection).apply {
                requestMethod = "GET"
                connectTimeout = 8000
                readTimeout = 8000
                setRequestProperty("X-CloudeX-Id", myId)
                if (fcmToken.isNotEmpty()) {
                    setRequestProperty("X-FCM-Token", fcmToken)
                }
                if (idToken.isNotEmpty()) {
                    setRequestProperty("Authorization", "Bearer $idToken")
                }
                setRequestProperty("Cache-Control", "no-cache")
            }
            try {
                if (conn.responseCode != HttpURLConnection.HTTP_OK) return
                val body = BufferedReader(InputStreamReader(conn.inputStream)).use { it.readText() }
                val root = JSONObject(body)

                // 1. Check active incoming call
                val incomingCall = root.optJSONObject("activeIncomingCall")
                    ?: root.optJSONObject("incomingCall")
                if (incomingCall != null) {
                    val callId = incomingCall.optString("callId", "")
                    val callerId = incomingCall.optString("callerId", "")
                    val callerName = incomingCall.optString("callerName", "CloudeX Caller")
                    val isVideo = incomingCall.optString("callType", "audio") == "video"
                    val lastCallId = prefs.getString(PREF_LAST_CALL_ID, "")
                    if (callId.isNotEmpty() && callId != lastCallId && callerId != myId) {
                        prefs.edit().putString(PREF_LAST_CALL_ID, callId).apply()
                        CloudexCallAndChatNotifier.showSystemIncomingCall(
                            context = context,
                            callId = callId,
                            callerId = callerId,
                            callerName = callerName,
                            isVideo = isVideo
                        )
                    }
                }

                // 2. Check new unread messages across threads
                val threads = root.optJSONArray("threads") ?: return
                val lastNotifiedTs = prefs.getLong(PREF_LAST_MSG_TS, 0L)
                var maxTs = lastNotifiedTs

                for (i in 0 until threads.length()) {
                    val t = threads.optJSONObject(i) ?: continue
                    val unread = t.optInt("unreadCount", 0)
                    if (unread <= 0) continue
                    val lastMsg = t.optJSONObject("lastMessage") ?: continue
                    val senderId = lastMsg.optString("senderId", "")
                    // Server serializes timestamp under `createdAt`; keep `createdAtMs` as fallback
                    val createdAt = lastMsg.optLong("createdAt", lastMsg.optLong("createdAtMs", 0L))
                    if (senderId == myId || createdAt <= lastNotifiedTs) continue

                    val peer = t.optJSONObject("peer")
                    val senderName = t.optString("name", "").ifBlank {
                        peer?.optString("displayName", "New Message") ?: "New Message"
                    }
                    val senderAvatarUrl = peer?.optString("avatarUrl", "")?.trim().orEmpty()
                    val previewRaw = lastMsg.optString("body", "").trim()
                    val msgType = lastMsg.optString("msgType", "text")
                    val preview = when {
                        previewRaw.isNotEmpty() -> previewRaw
                        msgType == "image" -> "Sent a photo"
                        msgType == "video" -> "Sent a video"
                        msgType == "audio" || msgType == "voice" -> "Sent an audio message"
                        msgType == "location" -> "Shared a location"
                        msgType == "document" || msgType == "file" -> "Sent a document"
                        else -> "New message"
                    }
                    val threadId = t.optString("threadId", "t_$i")

                    CloudexCallAndChatNotifier.showChatNotification(
                        context = context,
                        senderName = senderName,
                        messageBody = preview,
                        threadId = threadId,
                        senderAvatarUrl = senderAvatarUrl
                    )
                    if (createdAt > maxTs) maxTs = createdAt
                }

                if (maxTs > lastNotifiedTs) {
                    prefs.edit().putLong(PREF_LAST_MSG_TS, maxTs).apply()
                }
            } finally {
                conn.disconnect()
            }
        }
    }
}
