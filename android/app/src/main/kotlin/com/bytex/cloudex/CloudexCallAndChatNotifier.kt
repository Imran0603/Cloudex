package com.bytex.cloudex

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.Person
import androidx.core.app.RemoteInput
import androidx.core.content.ContextCompat
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL

/**
 * Fires Android System Incoming Call UI (NotificationCompat.CallStyle.forIncomingCall
 * + FullScreenIntent over Lock Screen + system ringtone & vibration + Answer/Decline buttons)
 * and actionable Chat notifications (Inline Reply + Mark as Read) even when CloudeX is closed.
 */
object CloudexCallAndChatNotifier {
    private const val TAG = "CloudeXCallNotifier"
    const val CALL_CHANNEL_ID = "cloudex_incoming_calls_v3"
    const val CHAT_CHANNEL_ID = "cloudex_chat_messages_v3"
    const val QUIET_CHAT_CHANNEL_ID = "cloudex_chat_silent_v1"
    const val OTA_CHANNEL_ID = "cloudex_ota_updates_v2"
    const val CALL_NOTIFICATION_ID = 9801

    const val ACTION_ANSWER_CALL = "com.bytex.cloudex.ACTION_ANSWER_CALL"
    const val ACTION_DECLINE_CALL = "com.bytex.cloudex.ACTION_DECLINE_CALL"
    const val ACTION_CHAT_INLINE_REPLY = "com.bytex.cloudex.ACTION_CHAT_INLINE_REPLY"
    const val ACTION_CHAT_MARK_READ = "com.bytex.cloudex.ACTION_CHAT_MARK_READ"
    const val KEY_TEXT_REPLY = "key_cloudex_inline_reply"

    const val EXTRA_CALL_ID = "extra_call_id"
    const val EXTRA_CALLER_ID = "extra_caller_id"
    const val EXTRA_CALLER_NAME = "extra_caller_name"
    const val EXTRA_IS_VIDEO = "extra_is_video"
    const val EXTRA_THREAD_ID = "extra_open_thread_id"
    const val EXTRA_SENDER_NAME = "extra_sender_name"
    const val EXTRA_NOTIF_ID = "extra_notif_id"

    private const val NOTIF_STATE_PREFS = "cloudex_chat_notif_state_v1"
    private const val KEY_UNREAD_PREFIX = "unread_msgs_"
    private const val MAX_STACKED_UNREAD_MESSAGES = 12

    @Volatile
    private var appInForeground: Boolean = false

    @Volatile
    private var activeOpenThreadId: String = ""

    fun setActiveOpenThread(context: Context, threadId: String?) {
        val clean = threadId?.trim().orEmpty()
        activeOpenThreadId = clean
        if (clean.isNotEmpty()) {
            clearUnreadForThread(context, clean)
        }
    }

    fun setAppForeground(context: Context, isForeground: Boolean) {
        appInForeground = isForeground
        if (isForeground) {
            val active = activeOpenThreadId
            if (active.isNotEmpty()) {
                clearUnreadForThread(context, active)
            }
        }
    }

    fun isThreadActivelyViewed(context: Context, threadId: String): Boolean {
        val clean = threadId.trim()
        if (clean.isEmpty() || clean == "social_event" || clean == "fcm_chat" || clean == "chat") {
            return false
        }
        return appInForeground && activeOpenThreadId.isNotEmpty() && activeOpenThreadId == clean
    }

    fun clearUnreadForThread(context: Context, threadId: String) {
        val clean = threadId.trim()
        if (clean.isEmpty()) return
        val prefs = context.applicationContext.getSharedPreferences(
            NOTIF_STATE_PREFS,
            Context.MODE_PRIVATE
        )
        prefs.edit().remove("$KEY_UNREAD_PREFIX$clean").apply()
        val nm = context.applicationContext.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
        nm?.cancel(clean, 0)
        nm?.cancel(notificationIdForThread(clean))
    }

    private fun appendUnreadMessage(
        context: Context,
        threadId: String,
        senderName: String,
        text: String
    ): List<Triple<String, String, Long>> {
        val prefs = context.applicationContext.getSharedPreferences(
            NOTIF_STATE_PREFS,
            Context.MODE_PRIVATE
        )
        val key = "$KEY_UNREAD_PREFIX$threadId"
        val now = System.currentTimeMillis()
        val arr = try {
            JSONArray(prefs.getString(key, "[]") ?: "[]")
        } catch (_: Exception) {
            JSONArray()
        }

        val items = mutableListOf<Triple<String, String, Long>>()
        for (i in 0 until arr.length()) {
            val obj = arr.optJSONObject(i) ?: continue
            val s = obj.optString("s", "").trim()
            val t = obj.optString("t", "").trim()
            val ts = obj.optLong("ts", now)
            if (t.isNotEmpty()) {
                items.add(Triple(s.ifEmpty { senderName }, t, ts))
            }
        }

        val last = items.lastOrNull()
        val isDuplicateBurst = last != null &&
            last.first == senderName &&
            last.second == text &&
            (now - last.third) in 0..4000L
        if (!isDuplicateBurst) {
            items.add(Triple(senderName, text, now))
        }
        val trimmed = if (items.size > MAX_STACKED_UNREAD_MESSAGES) {
            items.takeLast(MAX_STACKED_UNREAD_MESSAGES)
        } else {
            items
        }

        val out = JSONArray()
        for ((s, t, ts) in trimmed) {
            out.put(JSONObject().put("s", s).put("t", t).put("ts", ts))
        }
        prefs.edit().putString(key, out.toString()).apply()
        return trimmed
    }

    fun ensureChannels(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            ?: return

        // 1. Real System Incoming Call channel (Ringtone audio + high priority + lock screen)
        if (nm.getNotificationChannel(CALL_CHANNEL_ID) == null) {
            val ringtoneUri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
            val audioAttrs = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
            val callChannel = NotificationChannel(
                CALL_CHANNEL_ID,
                "CloudeX Incoming Calls",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "Full-screen incoming voice and video calls with system ringtone"
                enableVibration(true)
                vibrationPattern = longArrayOf(0, 800, 500, 800, 500, 800)
                setSound(ringtoneUri, audioAttrs)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                setBypassDnd(true)
            }
            nm.createNotificationChannel(callChannel)
        }

        // 2. High-priority Chat Messages channel with explicit sound & heads-up alert
        if (nm.getNotificationChannel(CHAT_CHANNEL_ID) == null) {
            val chatSoundUri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
            val chatAudioAttrs = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_NOTIFICATION)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
            val chatChannel = NotificationChannel(
                CHAT_CHANNEL_ID,
                "CloudeX Messages",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "Instant notifications for new chat messages and requests"
                enableVibration(true)
                vibrationPattern = longArrayOf(0, 220, 120, 220)
                setSound(chatSoundUri, chatAudioAttrs)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            }
            nm.createNotificationChannel(chatChannel)
        }

        // 3. Quiet channel for messages sent with "Send Without Sound"
        if (nm.getNotificationChannel(QUIET_CHAT_CHANNEL_ID) == null) {
            val quietChannel = NotificationChannel(
                QUIET_CHAT_CHANNEL_ID,
                "CloudeX Silent Messages",
                NotificationManager.IMPORTANCE_DEFAULT
            ).apply {
                description = "Quiet notifications sent without sound"
                enableVibration(false)
                setSound(null, null)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            }
            nm.createNotificationChannel(quietChannel)
        }

        // 4. OTA Updates channel pre-registered so Google Play Services renders topic pushes immediately
        if (nm.getNotificationChannel(OTA_CHANNEL_ID) == null) {
            val otaChannel = NotificationChannel(
                OTA_CHANNEL_ID,
                "CloudeX Updates (OTA)",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "Instant notifications for new CloudeX OTA releases"
                enableVibration(true)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            }
            nm.createNotificationChannel(otaChannel)
        }
    }

    private fun hasNotifyPermission(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return true
        return ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.POST_NOTIFICATIONS
        ) == PackageManager.PERMISSION_GRANTED
    }

    fun showSystemIncomingCall(
        context: Context,
        callId: String,
        callerId: String,
        callerName: String,
        isVideo: Boolean
    ) {
        if (!hasNotifyPermission(context)) return
        ensureChannels(context)
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            ?: return

        val safeName = callerName.ifBlank { "CloudeX Caller" }
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE

        val fullScreenIntent = Intent(context, MainActivity::class.java).apply {
            action = Intent.ACTION_VIEW
            addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP
            )
            putExtra(EXTRA_CALL_ID, callId)
            putExtra(EXTRA_CALLER_ID, callerId)
            putExtra(EXTRA_CALLER_NAME, safeName)
            putExtra(EXTRA_IS_VIDEO, isVideo)
        }
        val fullScreenPending = PendingIntent.getActivity(context, 9802, fullScreenIntent, flags)

        val answerIntent = Intent(context, CloudexCallActionReceiver::class.java).apply {
            action = ACTION_ANSWER_CALL
            putExtra(EXTRA_CALL_ID, callId)
            putExtra(EXTRA_CALLER_ID, callerId)
            putExtra(EXTRA_CALLER_NAME, safeName)
            putExtra(EXTRA_IS_VIDEO, isVideo)
        }
        val answerPending = PendingIntent.getBroadcast(context, 9803, answerIntent, flags)

        val declineIntent = Intent(context, CloudexCallActionReceiver::class.java).apply {
            action = ACTION_DECLINE_CALL
            putExtra(EXTRA_CALL_ID, callId)
            putExtra(EXTRA_CALLER_ID, callerId)
        }
        val declinePending = PendingIntent.getBroadcast(context, 9804, declineIntent, flags)

        val callerPerson = Person.Builder()
            .setName(safeName)
            .setImportant(true)
            .build()

        val callStyle = NotificationCompat.CallStyle.forIncomingCall(
            callerPerson,
            declinePending,
            answerPending
        ).setIsVideo(isVideo)

        val notification = NotificationCompat.Builder(context, CALL_CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_cloudex)
            .setContentTitle(safeName)
            .setContentText(if (isVideo) "Incoming CloudeX Video Call" else "Incoming CloudeX Voice Call")
            .setStyle(callStyle)
            .setCategory(NotificationCompat.CATEGORY_CALL)
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setOngoing(true)
            .setAutoCancel(false)
            .setFullScreenIntent(fullScreenPending, true)
            .setContentIntent(fullScreenPending)
            .build()

        notification.flags = notification.flags or Notification.FLAG_INSISTENT

        nm.notify(CALL_NOTIFICATION_ID, notification)
    }

    fun dismissSystemIncomingCall(context: Context) {
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            ?: return
        nm.cancel(CALL_NOTIFICATION_ID)
    }

    fun notificationIdForThread(threadId: String): Int {
        return 9850 + (threadId.hashCode() and 0x3FF)
    }

    fun showChatNotification(
        context: Context,
        senderName: String,
        messageBody: String,
        threadId: String,
        silent: Boolean = false,
        allowInlineReply: Boolean = true
    ) {
        if (!hasNotifyPermission(context)) return
        ensureChannels(context)
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            ?: return

        val safeThreadId = threadId.trim()
        if (isThreadActivelyViewed(context, safeThreadId)) {
            return
        }
        val notifId = notificationIdForThread(safeThreadId.ifEmpty { "chat" })
        val openIntent = Intent(context, MainActivity::class.java).apply {
            action = Intent.ACTION_VIEW
            addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP
            )
            if (safeThreadId.isNotEmpty() && safeThreadId != "social_event") {
                putExtra(EXTRA_THREAD_ID, safeThreadId)
            }
        }
        val immutableFlags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        val pending = PendingIntent.getActivity(
            context,
            safeThreadId.hashCode(),
            openIntent,
            immutableFlags
        )

        val preview = when {
            messageBody.startsWith("[CDX_STICKER]") -> "Sent a sticker"
            messageBody.startsWith("[CDX_LIVE_PHOTO]") -> "Sent a Live Photo"
            else -> messageBody
        }

        val safeTitle = senderName.ifBlank { "CloudeX Message" }
        val channelId = if (silent) QUIET_CHAT_CHANNEL_ID else CHAT_CHANNEL_ID
        val isStackableThread = safeThreadId.isNotEmpty() &&
            safeThreadId != "social_event" &&
            safeThreadId != "fcm_chat" &&
            safeThreadId != "chat"

        val builder = NotificationCompat.Builder(context, channelId)
            .setSmallIcon(R.drawable.ic_stat_cloudex)
            .setContentTitle(safeTitle)
            .setContentText(preview)
            .setCategory(NotificationCompat.CATEGORY_MESSAGE)
            .setPriority(if (silent) NotificationCompat.PRIORITY_DEFAULT else NotificationCompat.PRIORITY_MAX)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setAutoCancel(true)
            .setOnlyAlertOnce(silent)
            .setSilent(silent)
            .setContentIntent(pending)

        if (isStackableThread) {
            val unreadStack = appendUnreadMessage(context, safeThreadId, safeTitle, preview)
            val mePerson = Person.Builder().setName("You").build()
            val messagingStyle = NotificationCompat.MessagingStyle(mePerson)
            if (safeThreadId.startsWith("grp_")) {
                messagingStyle.isGroupConversation = true
                messagingStyle.conversationTitle = safeTitle
            }
            for ((sender, text, ts) in unreadStack) {
                val senderPerson = Person.Builder().setName(sender).build()
                messagingStyle.addMessage(text, ts, senderPerson)
            }
            builder.setStyle(messagingStyle)
            builder.setNumber(unreadStack.size)
        } else {
            builder.setStyle(NotificationCompat.BigTextStyle().bigText(preview))
        }

        if (!silent) {
            builder.setDefaults(NotificationCompat.DEFAULT_ALL)
        }

        if (allowInlineReply &&
            safeThreadId.isNotEmpty() &&
            safeThreadId != "social_event" &&
            safeThreadId != "fcm_chat" &&
            safeThreadId != "chat"
        ) {
            val mutableFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
            } else {
                PendingIntent.FLAG_UPDATE_CURRENT
            }
            val remoteInput = RemoteInput.Builder(KEY_TEXT_REPLY)
                .setLabel("Reply to $safeTitle")
                .build()
            val replyIntent = Intent(context, CloudexChatActionReceiver::class.java).apply {
                action = ACTION_CHAT_INLINE_REPLY
                putExtra(EXTRA_THREAD_ID, safeThreadId)
                putExtra(EXTRA_SENDER_NAME, safeTitle)
                putExtra(EXTRA_NOTIF_ID, notifId)
            }
            val replyPending = PendingIntent.getBroadcast(
                context,
                safeThreadId.hashCode() xor 0x1357,
                replyIntent,
                mutableFlags
            )
            val replyAction = NotificationCompat.Action.Builder(
                R.drawable.ic_stat_cloudex,
                "Reply",
                replyPending
            )
                .addRemoteInput(remoteInput)
                .setAllowGeneratedReplies(true)
                .build()
            builder.addAction(replyAction)

            val readIntent = Intent(context, CloudexChatActionReceiver::class.java).apply {
                action = ACTION_CHAT_MARK_READ
                putExtra(EXTRA_THREAD_ID, safeThreadId)
                putExtra(EXTRA_NOTIF_ID, notifId)
            }
            val readPending = PendingIntent.getBroadcast(
                context,
                safeThreadId.hashCode() xor 0x2468,
                readIntent,
                immutableFlags
            )
            val readAction = NotificationCompat.Action.Builder(
                R.drawable.ic_stat_cloudex,
                "Mark as Read",
                readPending
            ).build()
            builder.addAction(readAction)
        }

        // Tag matches FCM AndroidNotification.tag = threadId so system and native updates coalesce cleanly
        if (safeThreadId.isNotEmpty() && safeThreadId != "social_event") {
            nm.notify(safeThreadId, 0, builder.build())
        } else {
            nm.notify(notifId, builder.build())
        }
    }
}

class CloudexChatActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val threadId = intent.getStringExtra(CloudexCallAndChatNotifier.EXTRA_THREAD_ID)?.trim().orEmpty()
        val notifId = intent.getIntExtra(CloudexCallAndChatNotifier.EXTRA_NOTIF_ID, 0)
        if (threadId.isEmpty()) return

        val pendingResult = goAsync()
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager

        when (intent.action) {
            CloudexCallAndChatNotifier.ACTION_CHAT_MARK_READ -> {
                CloudexCallAndChatNotifier.clearUnreadForThread(context, threadId)
                nm?.cancel(threadId, 0)
                if (notifId != 0) nm?.cancel(notifId)
                Thread {
                    try {
                        postMessengerJson(
                            context = context,
                            path = "/messenger/messages/read",
                            buildBody = { myId, _ ->
                                JSONObject()
                                    .put("threadId", threadId)
                                    .put("userId", myId)
                            }
                        )
                    } catch (e: Exception) {
                        Log.w("CloudeXChatAction", "Mark read failed: ${e.message}")
                    } finally {
                        pendingResult.finish()
                    }
                }.start()
            }

            CloudexCallAndChatNotifier.ACTION_CHAT_INLINE_REPLY -> {
                val replyText = RemoteInput.getResultsFromIntent(intent)
                    ?.getCharSequence(CloudexCallAndChatNotifier.KEY_TEXT_REPLY)
                    ?.toString()
                    ?.trim()
                    .orEmpty()
                if (replyText.isEmpty()) {
                    pendingResult.finish()
                    return
                }
                Thread {
                    try {
                        val ok = postMessengerJson(
                            context = context,
                            path = "/messenger/messages/send",
                            buildBody = { myId, myName ->
                                val recipientId = resolveRecipientFromThread(threadId, myId)
                                JSONObject()
                                    .put("senderId", myId)
                                    .put("senderName", myName)
                                    .put("threadId", threadId)
                                    .put("recipientId", recipientId)
                                    .put("msgType", "text")
                                    .put("body", replyText)
                            }
                        )
                        if (ok) {
                            postMessengerJson(
                                context = context,
                                path = "/messenger/messages/read",
                                buildBody = { myId, _ ->
                                    JSONObject()
                                        .put("threadId", threadId)
                                        .put("userId", myId)
                                }
                            )
                        }
                        CloudexCallAndChatNotifier.clearUnreadForThread(context, threadId)
                        nm?.cancel(threadId, 0)
                        if (notifId != 0) nm?.cancel(notifId)
                    } catch (e: Exception) {
                        Log.w("CloudeXChatAction", "Inline reply failed: ${e.message}")
                    } finally {
                        pendingResult.finish()
                    }
                }.start()
            }

            else -> pendingResult.finish()
        }
    }

    private fun resolveRecipientFromThread(threadId: String, myId: String): String {
        if (threadId.startsWith("grp_")) return threadId
        if (threadId.startsWith("saved__")) return myId
        val parts = threadId.split("__")
        if (parts.size == 2) {
            return if (parts[0] == myId) parts[1] else parts[0]
        }
        return threadId
    }

    private fun postMessengerJson(
        context: Context,
        path: String,
        buildBody: (myId: String, myName: String) -> JSONObject
    ): Boolean {
        val prefs = context.getSharedPreferences(
            CloudexFcmService.FLUTTER_PREFS,
            Context.MODE_PRIVATE
        )
        val accRaw = prefs.getString(CloudexFcmService.PREF_ACCOUNT, null) ?: return false
        val accJson = JSONObject(accRaw)
        val myId = accJson.optString("cloudexId", "").trim()
        if (myId.isEmpty()) return false
        val myName = accJson.optString("displayName", myId).trim().ifEmpty { myId }
        val idToken = prefs.getString("flutter.cloudex_bg_id_token_v1", "")?.trim().orEmpty()
        val fcmToken = prefs.getString(CloudexFcmService.PREF_FCM_TOKEN, "")?.trim().orEmpty()

        val conn = (URL("https://cloudex.bytex.work$path")
            .openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"
            connectTimeout = 8000
            readTimeout = 8000
            doOutput = true
            setRequestProperty("Content-Type", "application/json")
            setRequestProperty("X-CloudeX-Id", myId)
            if (fcmToken.isNotEmpty()) {
                setRequestProperty("X-FCM-Token", fcmToken)
            }
            if (idToken.isNotEmpty()) {
                setRequestProperty("Authorization", "Bearer $idToken")
            }
        }
        return try {
            val payload = buildBody(myId, myName).toString()
            conn.outputStream.use { it.write(payload.toByteArray(Charsets.UTF_8)) }
            conn.responseCode in 200..299
        } finally {
            conn.disconnect()
        }
    }
}

class CloudexBootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        val appCtx = context.applicationContext
        try {
            CloudexCallAndChatNotifier.ensureChannels(appCtx)
            OtaBackgroundCheckJobService.schedule(appCtx)
            MessengerBackgroundJobService.schedule(appCtx)
            CloudexFcmService.ensureTopicAndSyncToken(appCtx)
        } catch (e: Exception) {
            Log.w("CloudeXBoot", "Boot initialization skipped: ${e.message}")
        }
    }
}

class CloudexCallActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val callId = intent.getStringExtra(CloudexCallAndChatNotifier.EXTRA_CALL_ID) ?: ""
        val callerId = intent.getStringExtra(CloudexCallAndChatNotifier.EXTRA_CALLER_ID) ?: ""
        val callerName = intent.getStringExtra(CloudexCallAndChatNotifier.EXTRA_CALLER_NAME) ?: "Caller"
        val isVideo = intent.getBooleanExtra(CloudexCallAndChatNotifier.EXTRA_IS_VIDEO, false)

        CloudexCallAndChatNotifier.dismissSystemIncomingCall(context)

        when (intent.action) {
            CloudexCallAndChatNotifier.ACTION_ANSWER_CALL -> {
                val launch = Intent(context, MainActivity::class.java).apply {
                    action = Intent.ACTION_VIEW
                    addFlags(
                        Intent.FLAG_ACTIVITY_NEW_TASK or
                            Intent.FLAG_ACTIVITY_SINGLE_TOP or
                            Intent.FLAG_ACTIVITY_CLEAR_TOP
                    )
                    putExtra(CloudexCallAndChatNotifier.EXTRA_CALL_ID, callId)
                    putExtra(CloudexCallAndChatNotifier.EXTRA_CALLER_ID, callerId)
                    putExtra(CloudexCallAndChatNotifier.EXTRA_CALLER_NAME, callerName)
                    putExtra(CloudexCallAndChatNotifier.EXTRA_IS_VIDEO, isVideo)
                    putExtra("extra_auto_answer", true)
                }
                context.startActivity(launch)
            }
            CloudexCallAndChatNotifier.ACTION_DECLINE_CALL -> {
                if (callId.isNotEmpty()) {
                    Thread {
                        try {
                            val prefs = context.getSharedPreferences(
                                "FlutterSharedPreferences",
                                Context.MODE_PRIVATE
                            )
                            val accRaw = prefs.getString("flutter.cloudex_account_v1", null) ?: return@Thread
                            val myId = JSONObject(accRaw).optString("cloudexId", "")
                            if (myId.isEmpty()) return@Thread
                            val idToken = prefs.getString("flutter.cloudex_bg_id_token_v1", "")?.trim() ?: ""
                            val conn = (URL("https://cloudex.bytex.work/messenger/calls/end")
                                .openConnection() as HttpURLConnection).apply {
                                requestMethod = "POST"
                                connectTimeout = 6000
                                readTimeout = 6000
                                doOutput = true
                                setRequestProperty("Content-Type", "application/json")
                                setRequestProperty("x-cloudex-id", myId)
                                if (idToken.isNotEmpty()) {
                                    setRequestProperty("Authorization", "Bearer $idToken")
                                }
                            }
                            val body = JSONObject()
                                .put("callId", callId)
                                .put("userId", myId)
                                .put("reason", "declined")
                                .put("durationSec", 0)
                                .toString()
                            conn.outputStream.use { it.write(body.toByteArray(Charsets.UTF_8)) }
                            conn.responseCode
                            conn.disconnect()
                        } catch (e: Exception) {
                            Log.w("CloudeXCallAction", "Decline call failed: ${e.message}")
                        }
                    }.start()
                }
            }
        }
    }
}
