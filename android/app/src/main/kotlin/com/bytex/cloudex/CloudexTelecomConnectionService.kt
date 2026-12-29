package com.bytex.cloudex

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.telecom.Connection
import android.telecom.ConnectionRequest
import android.telecom.ConnectionService
import android.telecom.DisconnectCause
import android.telecom.PhoneAccount
import android.telecom.PhoneAccountHandle
import android.telecom.TelecomManager
import android.telecom.VideoProfile
import androidx.annotation.RequiresApi

/**
 * Registers CloudeX as a free self-managed Calling Account with Android TelecomManager
 * so CloudeX / Cloudhat virtual-number calls integrate with the system Phone Dialler
 * (Recents log, Bluetooth headset call controls, and "Call with CloudeX" intents).
 */
@RequiresApi(Build.VERSION_CODES.O)
class CloudexTelecomConnectionService : ConnectionService() {

    companion object {
        const val ACCOUNT_ID = "cloudex_free_webrtc"
        private var currentConnection: CloudexVoipConnection? = null
        var onDiallerOutgoingCallback: ((targetNumber: String, isVideo: Boolean) -> Unit)? = null

        fun getAccountHandle(context: Context): PhoneAccountHandle {
            val component = ComponentName(context, CloudexTelecomConnectionService::class.java)
            return PhoneAccountHandle(component, ACCOUNT_ID)
        }

        fun registerCallingAccount(
            context: Context,
            label: String = "CloudeX (Free)",
            virtualNumber: String = ""
        ): Map<String, Any> {
            val tm = context.getSystemService(Context.TELECOM_SERVICE) as? TelecomManager
                ?: return mapOf("supported" to false, "registered" to false)
            return try {
                val handle = getAccountHandle(context)
                val builder = PhoneAccount.builder(handle, label)
                    .setCapabilities(
                        PhoneAccount.CAPABILITY_SELF_MANAGED or
                            PhoneAccount.CAPABILITY_VIDEO_CALLING or
                            PhoneAccount.CAPABILITY_SUPPORTS_VIDEO_CALLING
                    )
                    .addSupportedUriScheme("cloudex")
                    .addSupportedUriScheme(PhoneAccount.SCHEME_TEL)
                    .setShortDescription(
                        if (virtualNumber.isNotBlank()) {
                            "Virtual $virtualNumber · Free WebRTC"
                        } else {
                            "Free Internet Calling (WebRTC)"
                        }
                    )
                if (virtualNumber.isNotBlank()) {
                    builder.setAddress(Uri.fromParts("cloudex", virtualNumber.replace(" ", ""), null))
                }
                val extras = Bundle().apply {
                    putBoolean("android.telecom.extra.LOG_SELF_MANAGED_CALLS", true)
                }
                builder.setExtras(extras)
                tm.registerPhoneAccount(builder.build())
                getStatus(context)
            } catch (e: Exception) {
                mapOf(
                    "supported" to true,
                    "registered" to false,
                    "error" to (e.localizedMessage ?: "Registration failed")
                )
            }
        }

        fun getStatus(context: Context): Map<String, Any> {
            val tm = context.getSystemService(Context.TELECOM_SERVICE) as? TelecomManager
                ?: return mapOf("supported" to false, "registered" to false)
            return try {
                val handle = getAccountHandle(context)
                val account = tm.getPhoneAccount(handle)
                mapOf(
                    "supported" to true,
                    "registered" to (account != null),
                    "enabled" to (account?.isEnabled == true),
                    "label" to (account?.label?.toString() ?: "CloudeX (Free)")
                )
            } catch (_: Exception) {
                mapOf("supported" to false, "registered" to false)
            }
        }

        fun reportIncomingCall(
            context: Context,
            callId: String,
            callerName: String,
            callerNumberOrId: String,
            isVideo: Boolean
        ): Boolean {
            val tm = context.getSystemService(Context.TELECOM_SERVICE) as? TelecomManager
                ?: return false
            return try {
                val handle = getAccountHandle(context)
                if (tm.getPhoneAccount(handle) == null) {
                    registerCallingAccount(context)
                }
                val extras = Bundle().apply {
                    putString("call_id", callId)
                    putString("caller_name", callerName)
                    putString("caller_number", callerNumberOrId)
                    putBoolean("is_video", isVideo)
                    putInt(
                        TelecomManager.EXTRA_INCOMING_VIDEO_STATE,
                        if (isVideo) VideoProfile.STATE_BIDIRECTIONAL else VideoProfile.STATE_AUDIO_ONLY
                    )
                }
                tm.addNewIncomingCall(handle, extras)
                true
            } catch (_: Exception) {
                false
            }
        }

        fun placeOutgoingCall(
            context: Context,
            targetNumber: String,
            displayName: String,
            isVideo: Boolean
        ): Boolean {
            val tm = context.getSystemService(Context.TELECOM_SERVICE) as? TelecomManager
                ?: return false
            return try {
                val handle = getAccountHandle(context)
                if (tm.getPhoneAccount(handle) == null) {
                    registerCallingAccount(context)
                }
                val extras = Bundle().apply {
                    putParcelable(TelecomManager.EXTRA_PHONE_ACCOUNT_HANDLE, handle)
                    putString("display_name", displayName)
                    putBoolean("is_video", isVideo)
                    putInt(
                        TelecomManager.EXTRA_START_CALL_WITH_VIDEO_STATE,
                        if (isVideo) VideoProfile.STATE_BIDIRECTIONAL else VideoProfile.STATE_AUDIO_ONLY
                    )
                }
                val uri = Uri.fromParts("cloudex", targetNumber, null)
                @Suppress("MissingPermission")
                tm.placeCall(uri, extras)
                true
            } catch (_: Exception) {
                false
            }
        }

        fun markActiveCallConnected() {
            currentConnection?.setActive()
        }

        fun markCallDisconnected(local: Boolean = true) {
            val conn = currentConnection ?: return
            conn.setDisconnected(
                DisconnectCause(if (local) DisconnectCause.LOCAL else DisconnectCause.REMOTE)
            )
            conn.destroy()
            currentConnection = null
        }
    }

    override fun onCreateIncomingConnection(
        connectionManagerPhoneAccount: PhoneAccountHandle?,
        request: ConnectionRequest?
    ): Connection {
        val extras = request?.extras ?: Bundle()
        val callerName = extras.getString("caller_name").orEmpty().ifBlank { "CloudeX Call" }
        val callerNum = extras.getString("caller_number").orEmpty().ifBlank { "cloudex" }
        val conn = CloudexVoipConnection(
            context = applicationContext,
            targetNumber = callerNum,
            displayName = callerName,
            isIncoming = true
        )
        conn.setRinging()
        currentConnection = conn
        return conn
    }

    override fun onCreateOutgoingConnection(
        connectionManagerPhoneAccount: PhoneAccountHandle?,
        request: ConnectionRequest?
    ): Connection {
        val address = request?.address
        val targetNumber = address?.schemeSpecificPart.orEmpty()
        val displayName = request?.extras?.getString("display_name").orEmpty().ifBlank { targetNumber }
        val videoState = request?.videoState ?: VideoProfile.STATE_AUDIO_ONLY
        val isVideo = VideoProfile.isVideo(videoState)

        val conn = CloudexVoipConnection(
            context = applicationContext,
            targetNumber = targetNumber,
            displayName = displayName,
            isIncoming = false
        )
        conn.setDialing()
        currentConnection = conn

        val cb = onDiallerOutgoingCallback
        if (cb != null && targetNumber.isNotBlank()) {
            cb.invoke(targetNumber, isVideo)
        } else if (targetNumber.isNotBlank()) {
            val launch = Intent(applicationContext, MainActivity::class.java).apply {
                action = Intent.ACTION_VIEW
                data = Uri.parse("cloudex://call?number=${Uri.encode(targetNumber)}&video=$isVideo")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            }
            applicationContext.startActivity(launch)
        }
        return conn
    }
}

@RequiresApi(Build.VERSION_CODES.O)
class CloudexVoipConnection(
    private val context: Context,
    private val targetNumber: String,
    private val displayName: String,
    private val isIncoming: Boolean
) : Connection() {

    init {
        connectionProperties = PROPERTY_SELF_MANAGED
        connectionCapabilities = CAPABILITY_MUTE or CAPABILITY_SUPPORT_HOLD or CAPABILITY_HOLD
        setAddress(Uri.fromParts("cloudex", targetNumber, null), TelecomManager.PRESENTATION_ALLOWED)
        setCallerDisplayName(displayName, TelecomManager.PRESENTATION_ALLOWED)
        audioModeIsVoip = true
    }

    override fun onShowIncomingCallUi() {
        // CloudexCallAndChatNotifier & IncomingCallOverlay render CloudeX UI over lock screen.
    }

    override fun onAnswer(videoState: Int) {
        setActive()
    }

    override fun onReject() {
        setDisconnected(DisconnectCause(DisconnectCause.REJECTED))
        destroy()
    }

    override fun onDisconnect() {
        setDisconnected(DisconnectCause(DisconnectCause.LOCAL))
        destroy()
    }

    override fun onAbort() {
        setDisconnected(DisconnectCause(DisconnectCause.CANCELED))
        destroy()
    }
}
