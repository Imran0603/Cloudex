package com.bytex.cloudex

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import androidx.annotation.OptIn
import androidx.core.app.NotificationCompat
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.Format
import androidx.media3.common.ForwardingPlayer
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.PlaybackException
import androidx.media3.common.PlaybackParameters
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.audio.AudioSink
import androidx.media3.exoplayer.audio.DefaultAudioSink
import androidx.media3.exoplayer.audio.ForwardingAudioSink
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import java.nio.ByteBuffer
import androidx.media3.session.CommandButton
import androidx.media3.session.DefaultMediaNotificationProvider
import androidx.media3.session.MediaNotification
import androidx.media3.session.MediaSession
import androidx.media3.session.MediaSessionService
import androidx.media3.session.SessionCommand
import androidx.media3.session.SessionResult
import com.google.common.collect.ImmutableList
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.ListenableFuture
import androidx.media3.session.MediaStyleNotificationHelper
import io.github.d4viddf.hyperisland_kit.HyperIslandNotification
import io.github.d4viddf.hyperisland_kit.HyperPicture

/**
 * Media3 MediaSessionService for Bytex Music Studio.
 *
 * Provides:
 * - Persistent Android background music playback
 * - MediaSession integration recognized by Android SystemUI and Xiaomi HyperOS Super Island
 * - MediaStyle notifications on lock screen, status bar, and Xiaomi Focus Notification
 * - Bluetooth headset & car controls (Play, Pause, Skip Next, Skip Previous, Seek)
 * - Android Audio Focus handling (incoming calls, ducking, interruptions)
 * - ACTION_AUDIO_BECOMING_NOISY headset disconnection auto-pause
 * - Compatibility with Xiaomi system audio processing, Mi Sound, and Dolby Atmos
 */
class BytexMediaSessionService : MediaSessionService() {

    companion object {
        const val TAG = "BytexMediaSession"
        const val CHANNEL_ID = "bytex_music_super_island_v3"
        const val CHANNEL_NAME = "Bytex Music & Super Island"
        const val NOTIFICATION_ID = 1001

        const val ACTION_PREVIOUS = "com.bytex.cloudex.ACTION_PREVIOUS"
        const val ACTION_TOGGLE_PLAY = "com.bytex.cloudex.ACTION_TOGGLE_PLAY"
        const val ACTION_NEXT = "com.bytex.cloudex.ACTION_NEXT"
        const val ACTION_PAUSE = "com.bytex.cloudex.ACTION_PAUSE"
        const val ACTION_STOP = "com.bytex.cloudex.ACTION_STOP"
        const val DSP_PREFS = "bytex_audio_dsp_v1"

        var instance: BytexMediaSessionService? = null
            private set

        // Callback interface for Flutter communication
        var eventListener: PlaybackEventListener? = null
    }

    interface PlaybackEventListener {
        fun onPlaybackStateChanged(isPlaying: Boolean, isBuffering: Boolean, isCompleted: Boolean)
        fun onPositionUpdate(positionMs: Long, durationMs: Long)
        fun onMediaAction(action: String)
        fun onTrackChanged(mediaId: String)
        fun onPlaybackError(message: String)
    }

    private var player: ExoPlayer? = null
    private var mediaSession: MediaSession? = null
    private var subwooferDsp = SubwooferAudioProcessor()
    private var lastDspEnabled = false
    private var lastDspBandsDb = DoubleArray(SubwooferAudioProcessor.BAND_COUNT)
    private var lastDspBassPunch = 0.0
    private var lastDspVocalClarity = 0.0
    private var lastDspSoundstage = 0.0
    private var lastDspPreampDb = 0.0
    private var lastDspSubsonicFilter = true
    private var beatSyncController: MusicBeatSyncController? = null
    private var hasPlaybackError = false
    private var lastErrorMessage: String? = null

    private val handler = Handler(Looper.getMainLooper())
    private var isPositionPolling = false
    private var crossfadeGeneration = 0
    private var crossfadeOutTask: Runnable? = null
    private var crossfadeInTask: Runnable? = null
    private var outgoingPlayer: ExoPlayer? = null
    private var pendingIncomingPlayer: ExoPlayer? = null

    private fun releaseQuietly(p: ExoPlayer?) {
        if (p == null) return
        try {
            p.stop()
            p.release()
        } catch (_: Exception) {}
    }

    private fun cancelCrossfade() {
        crossfadeGeneration++
        crossfadeOutTask?.let(handler::removeCallbacks)
        crossfadeInTask?.let(handler::removeCallbacks)
        crossfadeOutTask = null
        crossfadeInTask = null
        releaseQuietly(outgoingPlayer)
        outgoingPlayer = null
        releaseQuietly(pendingIncomingPlayer)
        pendingIncomingPlayer = null
    }

    private val isLowSpecDevice: Boolean by lazy {
        try {
            val am = getSystemService(Context.ACTIVITY_SERVICE) as? android.app.ActivityManager
            val memInfo = android.app.ActivityManager.MemoryInfo()
            am?.getMemoryInfo(memInfo)
            val totalRamMb = (memInfo.totalMem / (1024L * 1024L)).toInt()
            (am?.isLowRamDevice == true) || (totalRamMb in 1..4608)
        } catch (_: Exception) {
            false
        }
    }

    private val isHyperOsDevice: Boolean by lazy {
        if (isLowSpecDevice || Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            false
        } else {
            val mfr = Build.MANUFACTURER.lowercase()
            val brand = Build.BRAND.lowercase()
            mfr.contains("xiaomi") || mfr.contains("redmi") || mfr.contains("poco") ||
                brand.contains("xiaomi") || brand.contains("redmi") || brand.contains("poco")
        }
    }

    private var lastNotificationPostMs: Long = 0L
    private var lastNotificationForeground: Boolean? = null
    private var pendingNotifRefresh: Runnable? = null

    private val positionPollRunnable = object : Runnable {
        override fun run() {
            player?.let { p ->
                val pos = p.currentPosition
                val dur = if (p.duration > 0) p.duration else 0L
                eventListener?.onPositionUpdate(pos, dur)
                if (p.isPlaying) {
                    // 80ms on mid/high devices; 200ms on low-spec devices to keep UI & Binder calm
                    val delayMs = if (isLowSpecDevice) 200L else 80L
                    handler.postDelayed(this, delayMs)
                } else {
                    isPositionPolling = false
                }
            } ?: run {
                isPositionPolling = false
            }
        }
    }

    private fun startPositionPolling() {
        if (!isPositionPolling) {
            isPositionPolling = true
            handler.post(positionPollRunnable)
        }
    }

    private fun stopPositionPolling() {
        isPositionPolling = false
        handler.removeCallbacks(positionPollRunnable)
    }

    @UnstableApi
    private inner class BeatSyncAudioSink(delegate: AudioSink) : ForwardingAudioSink(delegate) {
        private var needsTimelineInit = true
        private var needsTimelineSync = false

        override fun configure(
            inputFormat: Format,
            specifiedBufferSize: Int,
            outputChannels: IntArray?
        ) {
            needsTimelineInit = true
            needsTimelineSync = false
            super.configure(inputFormat, specifiedBufferSize, outputChannels)
        }

        override fun handleDiscontinuity() {
            needsTimelineSync = true
            super.handleDiscontinuity()
        }

        override fun handleBuffer(
            buffer: ByteBuffer,
            presentationTimeUs: Long,
            encodedAccessUnitCount: Int
        ): Boolean {
            if (needsTimelineInit) {
                subwooferDsp.syncTimelineOriginUs(presentationTimeUs)
                needsTimelineInit = false
                needsTimelineSync = false
            } else if (needsTimelineSync) {
                subwooferDsp.resyncTimelineUs(presentationTimeUs)
                needsTimelineSync = false
            }
            return super.handleBuffer(buffer, presentationTimeUs, encodedAccessUnitCount)
        }

        override fun getCurrentPositionUs(sourceEnded: Boolean): Long {
            val posUs = super.getCurrentPositionUs(sourceEnded)
            if (posUs != AudioSink.CURRENT_POSITION_NOT_SET) {
                beatSyncController?.updatePlaybackClock(posUs, SystemClock.elapsedRealtime())
            }
            return posUs
        }

        override fun setPlaybackParameters(playbackParameters: PlaybackParameters) {
            beatSyncController?.setPlaybackSpeed(playbackParameters.speed)
            super.setPlaybackParameters(playbackParameters)
        }

        override fun play() {
            beatSyncController?.setPlaying(true)
            super.play()
        }

        override fun pause() {
            beatSyncController?.setPlaying(false)
            super.pause()
        }

        override fun flush() {
            needsTimelineInit = true
            needsTimelineSync = false
            subwooferDsp.resetTimeline()
            beatSyncController?.onFlush()
            super.flush()
        }

        override fun reset() {
            needsTimelineInit = true
            needsTimelineSync = false
            subwooferDsp.resetTimeline()
            beatSyncController?.onFlush()
            super.reset()
        }
    }

    @OptIn(UnstableApi::class)
    override fun onCreate() {
        super.onCreate()
        instance = this

        try {
            createNotificationChannel()
            beatSyncController = MusicBeatSyncController(applicationContext)
            subwooferDsp.beatSyncListener = object : SubwooferAudioProcessor.BeatSyncListener {
                override fun onMusicalFrame(
                    mediaTimeUs: Long,
                    bassEnv: Double,
                    melodyEnv: Double,
                    percEnv: Double,
                    melodyOnset: Double,
                    melodyPitchNorm: Double,
                    kickStrength: Double,
                    snareStrength: Double,
                    isKick: Boolean,
                    isSnare: Boolean,
                    isMelodyNote: Boolean,
                    melodyNoteStrength: Double,
                    bassDominance: Double
                ) {
                    beatSyncController?.onMusicalFrame(
                        mediaTimeUs,
                        bassEnv,
                        melodyEnv,
                        percEnv,
                        melodyOnset,
                        melodyPitchNorm,
                        kickStrength,
                        snareStrength,
                        isKick,
                        isSnare,
                        isMelodyNote,
                        melodyNoteStrength,
                        bassDominance
                    )
                }
            }
            loadSavedDspSettings()
            loadSavedBeatSyncSettings()

            // 1. Build ExoPlayer with low-latency startup buffer (800ms playback start!) & cross-protocol redirects
            val audioAttributes = AudioAttributes.Builder()
                .setContentType(C.AUDIO_CONTENT_TYPE_MUSIC)
                .setUsage(C.USAGE_MEDIA)
                .build()

            val fastStartLoadControl = androidx.media3.exoplayer.DefaultLoadControl.Builder()
                .setBufferDurationsMs(
                    /* minBufferMs = */ 10000,
                    /* maxBufferMs = */ 45000,
                    /* bufferForPlaybackMs = */ 450,
                    /* bufferForPlaybackAfterRebufferMs = */ 1000
                )
                .build()

            val httpDataSourceFactory = DefaultHttpDataSource.Factory()
                .setAllowCrossProtocolRedirects(true)
                .setUserAgent("BytexCloud/1.0 (Android; ExoPlayer)")
                .setConnectTimeoutMs(8000)
                .setReadTimeoutMs(12000)

            val dataSourceFactory = DefaultDataSource.Factory(this, httpDataSourceFactory)
            val mediaSourceFactory = DefaultMediaSourceFactory(this)
                .setDataSourceFactory(dataSourceFactory)
                .setLoadErrorHandlingPolicy(
                    androidx.media3.exoplayer.upstream.DefaultLoadErrorHandlingPolicy(1)
                )

            // Route decoded PCM-16 through our in-app DSP before Android AudioTrack so
            // Xiaomi HyperOS Immersive Sound / Dolby Atmos locks cannot disable our EQ,
            // and wrap DefaultAudioSink to lock Beat Sync to actual AudioTrack speaker clock.
            val renderersFactory = object : DefaultRenderersFactory(this) {
                override fun buildAudioSink(
                    context: android.content.Context,
                    enableFloatOutput: Boolean,
                    enableAudioTrackPlaybackParams: Boolean
                ): AudioSink {
                    val delegateSink = DefaultAudioSink.Builder(context)
                        .setAudioProcessors(arrayOf(subwooferDsp))
                        .setEnableFloatOutput(enableFloatOutput)
                        .setEnableAudioTrackPlaybackParams(enableAudioTrackPlaybackParams)
                        .build()
                    return BeatSyncAudioSink(delegateSink)
                }
            }

            val exoPlayer = ExoPlayer.Builder(this, renderersFactory)
                .setMediaSourceFactory(mediaSourceFactory)
                .setLoadControl(fastStartLoadControl)
                .setAudioAttributes(audioAttributes, /* handleAudioFocus = */ true)
                .setHandleAudioBecomingNoisy(true)
                .setWakeMode(C.WAKE_MODE_NETWORK)
                .build()

            exoPlayer.addListener(object : Player.Listener {
                override fun onIsPlayingChanged(isPlaying: Boolean) {
                    beatSyncController?.setPlaying(isPlaying)
                    if (isPlaying) {
                        startPositionPolling()
                    } else {
                        stopPositionPolling()
                    }
                    notifyState()
                    refreshNotification()
                }

                override fun onPlaybackStateChanged(playbackState: Int) {
                    notifyState()
                    refreshNotification()
                }

                override fun onPlayerError(error: PlaybackException) {
                    Log.e(TAG, "ExoPlayer error occurred: ${error.message}", error)
                    hasPlaybackError = true
                    lastErrorMessage = error.message ?: "Playback error"
                    beatSyncController?.stopAll()
                    stopPositionPolling()
                    eventListener?.onPlaybackError(lastErrorMessage ?: "Playback error")
                    notifyState()
                    refreshNotification()
                }

                override fun onPositionDiscontinuity(
                    oldPosition: Player.PositionInfo,
                    newPosition: Player.PositionInfo,
                    reason: Int
                ) {
                    val p = player ?: return
                    eventListener?.onPositionUpdate(p.currentPosition, if (p.duration > 0) p.duration else 0L)
                }

                override fun onMediaItemTransition(mediaItem: MediaItem?, reason: Int) {
                    mediaItem?.mediaId?.let { id ->
                        eventListener?.onTrackChanged(id)
                    }
                }
            })

            player = exoPlayer

            // 2. Open MainActivity directly into Music Player on notification / HyperIsland click
            val openAppIntent = Intent(this, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
                putExtra("open_music_player", true)
            }
            val pendingIntent = PendingIntent.getActivity(
                this,
                41002,
                openAppIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

            // 3. Build MediaSession for Android SystemUI and Xiaomi HyperOS Super Island
            // Wrap ExoPlayer in a ForwardingPlayer so Android SystemUI & HyperIsland ALWAYS
            // see both Previous and Next commands as available (even when ExoPlayer holds 1 item
            // and the playlist queue is managed in Flutter).
            val sessionPlayer = createSessionForwardingPlayer(exoPlayer)

            mediaSession = MediaSession.Builder(this, sessionPlayer)
                .setSessionActivity(pendingIntent)
                .setCallback(object : MediaSession.Callback {
                    override fun onConnect(
                        session: MediaSession,
                        controller: MediaSession.ControllerInfo
                    ): MediaSession.ConnectionResult {
                        return MediaSession.ConnectionResult.AcceptedResultBuilder(session)
                            .setAvailableSessionCommands(
                                MediaSession.ConnectionResult.DEFAULT_SESSION_COMMANDS
                            )
                            .setAvailablePlayerCommands(
                                MediaSession.ConnectionResult.DEFAULT_PLAYER_COMMANDS
                            )
                            .build()
                    }

                    override fun onPlayerCommandRequest(
                        session: MediaSession,
                        controller: MediaSession.ControllerInfo,
                        playerCommand: Int
                    ): Int {
                        when (playerCommand) {
                            Player.COMMAND_SEEK_TO_NEXT,
                            Player.COMMAND_SEEK_TO_NEXT_MEDIA_ITEM -> {
                                eventListener?.onMediaAction("next")
                                return SessionResult.RESULT_SUCCESS
                            }
                            Player.COMMAND_SEEK_TO_PREVIOUS,
                            Player.COMMAND_SEEK_TO_PREVIOUS_MEDIA_ITEM -> {
                                eventListener?.onMediaAction("previous")
                                return SessionResult.RESULT_SUCCESS
                            }
                            Player.COMMAND_PLAY_PAUSE -> {
                                if (player?.isPlaying == true) {
                                    pause()
                                } else {
                                    resume()
                                }
                                return SessionResult.RESULT_SUCCESS
                            }
                        }
                        return super.onPlayerCommandRequest(session, controller, playerCommand)
                    }

                    override fun onCustomCommand(
                        session: MediaSession,
                        controller: MediaSession.ControllerInfo,
                        customCommand: SessionCommand,
                        args: Bundle
                    ): ListenableFuture<SessionResult> {
                        when (customCommand.customAction) {
                            "ACTION_PREVIOUS", ACTION_PREVIOUS -> eventListener?.onMediaAction("previous")
                            "ACTION_NEXT", ACTION_NEXT -> eventListener?.onMediaAction("next")
                            "ACTION_TOGGLE_PLAY", ACTION_TOGGLE_PLAY -> {
                                if (player?.isPlaying == true) pause() else resume()
                            }
                            "ACTION_PAUSE", ACTION_PAUSE -> pause()
                            "ACTION_STOP", ACTION_STOP -> stop()
                        }
                        return Futures.immediateFuture(SessionResult(SessionResult.RESULT_SUCCESS))
                    }
                })
                .build()

            // 4. Configure HyperOS Super Island MediaNotificationProvider
            val defaultProvider = DefaultMediaNotificationProvider.Builder(this)
                .setChannelId(CHANNEL_ID)
                .setChannelName(R.string.default_notification_channel_name)
                .build()

            val hyperOsProvider = object : MediaNotification.Provider {
                override fun createNotification(
                    session: MediaSession,
                    customLayout: ImmutableList<CommandButton>,
                    actionFactory: MediaNotification.ActionFactory,
                    onNotificationChangedCallback: MediaNotification.Provider.Callback
                ): MediaNotification {
                    val currentMeta = session.player.currentMediaItem?.mediaMetadata
                    val title = currentMeta?.title?.toString() ?: currentTitle
                    val artist = currentMeta?.artist?.toString() ?: currentArtist
                    val notification = buildMediaNotification(title, artist)
                    return MediaNotification(NOTIFICATION_ID, notification)
                }

                override fun handleCustomCommand(
                    session: MediaSession,
                    action: String,
                    extras: Bundle
                ): Boolean {
                    return defaultProvider.handleCustomCommand(session, action, extras)
                }
            }

            setMediaNotificationProvider(hyperOsProvider)
        } catch (e: Exception) {
            Log.e(TAG, "Error initializing BytexMediaSessionService: ${e.message}", e)
        }
    }

    private var currentTitle: String = "Bytex Music Studio"
    private var currentArtist: String = "Bytex Cloud"
    private var currentArtworkPath: String? = null
    private var cachedArtworkBitmap: android.graphics.Bitmap? = null
    private var cachedArtworkSource: String? = null
    private var currentHeaders: Map<String, String>? = null
    private var currentArtworkHeaders: Map<String, String>? = null
    private val artworkExecutor = java.util.concurrent.Executors.newSingleThreadExecutor()

    private fun decodeScaledBitmapFromBytes(bytes: ByteArray, maxDim: Int = 256): android.graphics.Bitmap? {
        if (bytes.isEmpty()) return null
        val bounds = android.graphics.BitmapFactory.Options().apply { inJustDecodeBounds = true }
        android.graphics.BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null
        var sample = 1
        while (bounds.outWidth / (sample * 2) >= maxDim && bounds.outHeight / (sample * 2) >= maxDim) {
            sample *= 2
        }
        val opts = android.graphics.BitmapFactory.Options().apply { inSampleSize = sample }
        val decoded = android.graphics.BitmapFactory.decodeByteArray(bytes, 0, bytes.size, opts) ?: return null
        if (decoded.width <= maxDim && decoded.height <= maxDim) return decoded
        val scale = maxDim.toFloat() / maxOf(decoded.width, decoded.height).toFloat()
        val targetW = maxOf(1, (decoded.width * scale).toInt())
        val targetH = maxOf(1, (decoded.height * scale).toInt())
        val scaled = android.graphics.Bitmap.createScaledBitmap(decoded, targetW, targetH, true)
        if (scaled != decoded) decoded.recycle()
        return scaled
    }

    private fun fetchArtworkBytesFollowingRedirects(
        startUrl: String,
        authHeaders: Map<String, String>?
    ): ByteArray? {
        var currentUrl = startUrl
        for (hop in 0 until 6) {
            val url = java.net.URL(currentUrl)
            val conn = (url.openConnection() as? java.net.HttpURLConnection) ?: return null
            conn.instanceFollowRedirects = false
            conn.connectTimeout = 15000
            conn.readTimeout = 15000
            conn.setRequestProperty("User-Agent", "BytexCloud/1.0 (Android)")
            val host = url.host.lowercase()
            // Only send HF Bearer Authorization to huggingface.co hosts; never leak to S3/CloudFront redirects
            if (authHeaders != null && (host == "huggingface.co" || host.endsWith(".huggingface.co"))) {
                for ((k, v) in authHeaders) {
                    conn.setRequestProperty(k, v)
                }
            }
            try {
                val code = conn.responseCode
                if (code in listOf(301, 302, 303, 307, 308)) {
                    val loc = conn.getHeaderField("Location") ?: return null
                    currentUrl = java.net.URL(url, loc).toString()
                    continue
                }
                if (code in 200..299) {
                    return conn.inputStream.use { it.readBytes() }
                }
                return null
            } finally {
                conn.disconnect()
            }
        }
        return null
    }

    fun refreshNotification(immediate: Boolean = false) {
        val isActivePlayback = player?.isPlaying == true ||
            (player?.playWhenReady == true &&
                player?.playbackState == Player.STATE_BUFFERING)
        val wantsForeground = isActivePlayback && !hasPlaybackError
        val now = SystemClock.elapsedRealtime()
        val stateChanged = lastNotificationForeground != wantsForeground
        val minGapMs = if (isLowSpecDevice) 320L else 140L

        if (!immediate && !stateChanged && (now - lastNotificationPostMs) < minGapMs) {
            if (pendingNotifRefresh == null) {
                val runnable = Runnable {
                    pendingNotifRefresh = null
                    refreshNotification(immediate = true)
                }
                pendingNotifRefresh = runnable
                handler.postDelayed(runnable, minGapMs)
            }
            return
        }

        pendingNotifRefresh?.let(handler::removeCallbacks)
        pendingNotifRefresh = null
        lastNotificationPostMs = now
        lastNotificationForeground = wantsForeground

        try {
            val notification = buildMediaNotification(currentTitle, currentArtist)
            val notificationManager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (wantsForeground) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK)
                } else {
                    startForeground(NOTIFICATION_ID, notification)
                }
                // Double post ONLY on HyperOS so Focus Notification captures the island update
                if (isHyperOsDevice) {
                    notificationManager.notify(NOTIFICATION_ID, notification)
                }
            } else {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                    stopForeground(STOP_FOREGROUND_DETACH)
                } else {
                    @Suppress("DEPRECATION")
                    stopForeground(false)
                }
                notificationManager.notify(NOTIFICATION_ID, notification)
            }
        } catch (_: Exception) {}
    }

    private fun buildMediaNotification(title: String, subtitle: String): Notification {
        val openAppIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra("open_music_player", true)
        }
        val pendingIntent = PendingIntent.getActivity(
            this,
            41002,
            openAppIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val p = player
        val isPlaying = p?.isPlaying == true
        val isBufferingActive = p?.playWhenReady == true &&
            p.playbackState == Player.STATE_BUFFERING
        val showInIsland = (isPlaying || isBufferingActive) && !hasPlaybackError

        // Playback Action PendingIntents for notification shade, lock screen, and Bluetooth
        val prevIntent = Intent(this, BytexMediaSessionService::class.java).apply {
            action = ACTION_PREVIOUS
        }
        val prevPendingIntent = PendingIntent.getService(
            this,
            1,
            prevIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val playPauseIntent = Intent(this, BytexMediaSessionService::class.java).apply {
            action = ACTION_TOGGLE_PLAY
        }
        val playPausePendingIntent = PendingIntent.getService(
            this,
            2,
            playPauseIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val nextIntent = Intent(this, BytexMediaSessionService::class.java).apply {
            action = ACTION_NEXT
        }
        val nextPendingIntent = PendingIntent.getService(
            this,
            3,
            nextIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val builder = NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle(title)
            .setContentText(subtitle)
            .setSmallIcon(R.drawable.ic_music_note)
            .setContentIntent(pendingIntent)
            .setOngoing((isPlaying || isBufferingActive) && !hasPlaybackError)
            .setOnlyAlertOnce(true)
            .setCategory(NotificationCompat.CATEGORY_TRANSPORT)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setPriority(NotificationCompat.PRIORITY_MAX)

        // Add explicit NotificationCompat Actions (Prev, Play/Pause, Next)
        builder.addAction(
            android.R.drawable.ic_media_previous,
            "Previous",
            prevPendingIntent
        )
        builder.addAction(
            if (isPlaying && !hasPlaybackError) android.R.drawable.ic_media_pause else android.R.drawable.ic_media_play,
            if (isPlaying && !hasPlaybackError) "Pause" else "Play",
            playPausePendingIntent
        )
        builder.addAction(
            android.R.drawable.ic_media_next,
            "Next",
            nextPendingIntent
        )

        // Attach artwork bitmap asynchronously (NEVER block main thread with disk I/O or BitmapFactory)
        if (!currentArtworkPath.isNullOrEmpty()) {
            if (currentArtworkPath != cachedArtworkSource) {
                cachedArtworkSource = currentArtworkPath
                cachedArtworkBitmap = null
                val artSrc = currentArtworkPath!!
                val artHeaders = currentArtworkHeaders ?: currentHeaders
                val maxArtDim = if (isLowSpecDevice) 128 else 256
                artworkExecutor.execute {
                    var bm: android.graphics.Bitmap? = null
                    if (artSrc.startsWith("/")) {
                        try {
                            val file = java.io.File(artSrc)
                            if (file.exists()) {
                                bm = decodeScaledBitmapFromBytes(file.readBytes(), maxArtDim)
                            }
                        } catch (_: Exception) {}
                    } else if (artSrc.startsWith("http://") || artSrc.startsWith("https://")) {
                        val cacheDir = java.io.File(cacheDir, "hyperisland_covers").apply { mkdirs() }
                        val cacheKey = artSrc.hashCode().toUInt().toString(16)
                        val diskCache = java.io.File(cacheDir, "art_$cacheKey.img")
                        if (diskCache.exists() && diskCache.length() > 64) {
                            try {
                                bm = decodeScaledBitmapFromBytes(diskCache.readBytes(), maxArtDim)
                            } catch (_: Exception) {}
                        }
                        if (bm == null) {
                            for (attempt in 0 until 2) {
                                try {
                                    val bytes = fetchArtworkBytesFollowingRedirects(artSrc, artHeaders)
                                    if (bytes != null && bytes.size > 64) {
                                        bm = decodeScaledBitmapFromBytes(bytes, maxArtDim)
                                        if (bm != null) {
                                            try { diskCache.writeBytes(bytes) } catch (_: Exception) {}
                                            break
                                        }
                                    }
                                } catch (_: Exception) {}
                                if (attempt == 0) {
                                    try { Thread.sleep(600) } catch (_: Exception) {}
                                }
                            }
                        }
                    }
                    if (bm != null && cachedArtworkSource == artSrc) {
                        cachedArtworkBitmap = bm
                        handler.post { refreshNotification() }
                    }
                }
            }
            cachedArtworkBitmap?.let { bm ->
                builder.setLargeIcon(bm)
            }
        } else {
            cachedArtworkSource = null
            cachedArtworkBitmap = null
        }

        // Attach Media3 MediaStyle session token and configure compact actions
        mediaSession?.let { session ->
            builder.setStyle(
                MediaStyleNotificationHelper.MediaStyle(session)
                    .setShowActionsInCompactView(0, 1, 2)
            )
        }

        if (isHyperOsDevice) {
            val islandExtras = Bundle()
            applyHyperOsIslandExtras(islandExtras, title, subtitle, showInIsland)
            builder.addExtras(islandExtras)
        }

        val notification = builder.build()
        if (isPlaying && !hasPlaybackError) {
            notification.flags = notification.flags or Notification.FLAG_ONGOING_EVENT
        }
        return notification
    }

    private fun applyHyperOsIslandExtras(islandExtras: Bundle, title: String, artist: String, showInIsland: Boolean) {
        if (!showInIsland) {
            try {
                val islandBuilder = HyperIslandNotification.Companion.Builder(this, "music", "bytex_media")
                    .setCancel(true)
                islandExtras.putAll(islandBuilder.buildCustomExtras())
            } catch (e: Exception) {
                Log.w(TAG, "HyperIsland cancel fallback: ${e.message}")
            }

            islandExtras.putBoolean("miui.showFloating", false)
            islandExtras.putBoolean("miui.showInIsland", false)
            islandExtras.putBoolean("miui.enableFloat", false)
            islandExtras.putBoolean("showFloating", false)
            islandExtras.putBoolean("showInIsland", false)
            islandExtras.putInt("miui.focus.state", 0)
            islandExtras.putInt("miui.focus.type", 0)

            val inactiveJson = """{"param_v2":{"business":"music","updatable":false,"orderId":"bytex_media","param_island":{"islandProperty":0}}}"""
            islandExtras.putString("miui.focus.param", inactiveJson)
            islandExtras.putString("miui.focus.param.v2", inactiveJson)
            islandExtras.putString("param_v2", inactiveJson)
            return
        }

        val hasCustomArt = cachedArtworkBitmap != null
        val picKey = if (hasCustomArt) "cover_art" else "ic_music_note"

        // Active Playback: build full HyperIsland notification
        var generatedJson: String? = null
        try {
            val islandBuilder = HyperIslandNotification.Companion.Builder(this, "music", "bytex_media")
                .setIconTextInfo(picKey, title, artist, "Bytex Cloud")
                .setSmallIsland(picKey)
                .setIslandFirstFloat(true)
                .setShowSmallIcon(true)

            if (hasCustomArt && cachedArtworkBitmap != null) {
                try {
                    islandBuilder.addPicture(HyperPicture(picKey, cachedArtworkBitmap!!))
                } catch (e: Exception) {
                    Log.w(TAG, "HyperPicture add failed: ${e.message}")
                }
            }

            val bundle = islandBuilder.buildCustomExtras()
            islandExtras.putAll(bundle)
            try {
                islandExtras.putAll(islandBuilder.buildResourceBundle())
            } catch (e: Exception) {
                Log.w(TAG, "HyperIsland resource bundle fallback: ${e.message}")
            }
            generatedJson = islandBuilder.buildJsonParam()
        } catch (e: Exception) {
            Log.w(TAG, "HyperIslandNotification kit fallback: ${e.message}")
        }

        islandExtras.putBoolean("miui.showFloating", true)
        islandExtras.putBoolean("miui.showInIsland", true)
        islandExtras.putBoolean("miui.enableFloat", true)
        islandExtras.putBoolean("showFloating", true)
        islandExtras.putBoolean("showInIsland", true)
        islandExtras.putInt("miui.subType", 1) // 1: Media player
        islandExtras.putString("miui.subTypeStr", "music")
        islandExtras.putString("miui.category", "music")

        islandExtras.putString("miui.island_title", title)
        islandExtras.putString("miui.island_subtitle", artist)
        islandExtras.putString("island_title", title)
        islandExtras.putString("island_subtitle", artist)

        val cleanTitle = title.replace("\"", "\\\"").replace("\n", " ")
        val cleanArtist = artist.replace("\"", "\\\"").replace("\n", " ")

        val picType = if (hasCustomArt) 2 else 1
        val focusJson = generatedJson ?: """{"param_v2":{"business":"music","updatable":true,"orderId":"bytex_media","param_island":{"islandProperty":1,"bigIslandArea":{"imageTextInfoLeft":{"type":1,"picInfo":{"type":$picType,"pic":"$picKey"},"textInfo":{"title":"$cleanTitle","content":"$cleanArtist"}}},"smallIslandArea":{"type":1,"picInfo":{"type":$picType,"pic":"$picKey"}}}}}"""

        islandExtras.putString("miui.focus.param", focusJson)
        islandExtras.putString("miui.focus.param.v2", focusJson)
        islandExtras.putString("param_v2", focusJson)
        islandExtras.putInt("miui.focus.state", 1)
        islandExtras.putInt("miui.focus.type", 1)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        try {
            when (intent?.action) {
                ACTION_PREVIOUS -> {
                    eventListener?.onMediaAction("previous")
                    return START_STICKY
                }
                ACTION_NEXT -> {
                    eventListener?.onMediaAction("next")
                    return START_STICKY
                }
                ACTION_TOGGLE_PLAY -> {
                    if (player?.isPlaying == true) {
                        pause()
                    } else {
                        resume()
                    }
                    return START_STICKY
                }
                ACTION_PAUSE -> {
                    pause()
                    return START_STICKY
                }
                ACTION_STOP -> {
                    stop()
                    return START_NOT_STICKY
                }
                "ACTION_PLAY" -> {
                    val url = intent.getStringExtra("url") ?: ""
                    val id = intent.getStringExtra("id") ?: ""
                    val title = intent.getStringExtra("title") ?: "Audio"
                    val artist = intent.getStringExtra("artist") ?: "Bytex Music Studio"
                    val album = intent.getStringExtra("album") ?: "Bytex Cloud"
                    val artworkUrl = intent.getStringExtra("artworkUrl")
                    val positionMs = intent.getLongExtra("positionMs", 0L)
                    val headersBundle = intent.getBundleExtra("headers")
                    val headers = mutableMapOf<String, String>()
                    headersBundle?.let { b ->
                        for (k in b.keySet()) {
                            b.getString(k)?.let { v -> headers[k] = v }
                        }
                    }
                    val artHeadersBundle = intent.getBundleExtra("artworkHeaders")
                    val artworkHeaders = mutableMapOf<String, String>()
                    artHeadersBundle?.let { b ->
                        for (k in b.keySet()) {
                            b.getString(k)?.let { v -> artworkHeaders[k] = v }
                        }
                    }

                    // Android 8+ requires startForeground() immediately after startForegroundService()
                    // or the system kills the app with ForegroundServiceDidNotStartInTimeException.
                    try {
                        val fgNotification = buildMediaNotification(title, artist)
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                            startForeground(
                                NOTIFICATION_ID,
                                fgNotification,
                                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
                            )
                        } else {
                            startForeground(NOTIFICATION_ID, fgNotification)
                        }
                    } catch (fgErr: Exception) {
                        Log.w(TAG, "ACTION_PLAY startForeground warning: ${fgErr.message}")
                    }

                    if (url.isNotEmpty()) {
                        playTrack(
                            url, id, title, artist, album, artworkUrl, positionMs,
                            headers.ifEmpty { null },
                            artworkHeaders.ifEmpty { null }
                        )
                    }
                    return START_STICKY
                }
            }

            val initialTitle = intent?.getStringExtra("title") ?: currentTitle
            val initialArtist = intent?.getStringExtra("artist") ?: currentArtist
            val initialNotification = buildMediaNotification(initialTitle, initialArtist)

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(NOTIFICATION_ID, initialNotification, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK)
            } else {
                startForeground(NOTIFICATION_ID, initialNotification)
            }
            return START_STICKY
        } catch (e: Exception) {
            Log.e(TAG, "onStartCommand exception handled safely: ${e.message}", e)
            return START_STICKY
        }
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        super.onTaskRemoved(rootIntent)
        val p = player
        if (p != null && p.isPlaying) {
            Log.d(TAG, "onTaskRemoved: Playback active, keeping service alive in foreground.")
            refreshNotification()
        } else {
            Log.d(TAG, "onTaskRemoved: Playback inactive, stopping service.")
            stopSelf()
        }
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

            // Delete old lower priority channels if present to ensure clean Super Island high importance
            try {
                manager.deleteNotificationChannel("bytex_music_playback")
                manager.deleteNotificationChannel("bytex_music_super_island")
                manager.deleteNotificationChannel("bytex_music_super_island_v2")
            } catch (_: Exception) {}

            val channel = NotificationChannel(
                CHANNEL_ID,
                CHANNEL_NAME,
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "Bytex Cloud Hi-Fi Lossless Music Playback & HyperOS Super Island Controls"
                setShowBadge(true)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                setSound(null, null)
                enableVibration(false)
            }
            manager.createNotificationChannel(channel)
        }
    }

    private fun notifyState() {
        val p = player ?: return
        val isPlaying = p.isPlaying
        val isBuffering = p.playbackState == Player.STATE_BUFFERING
        // Suppress STATE_ENDED while a crossfade incoming deck is already preparing,
        // so the outgoing deck finishing does not double-skip the next track.
        val isCompleted = p.playbackState == Player.STATE_ENDED && pendingIncomingPlayer == null

        eventListener?.onPlaybackStateChanged(isPlaying, isBuffering, isCompleted)
        eventListener?.onPositionUpdate(p.currentPosition, if (p.duration > 0) p.duration else 0L)
    }

    override fun onGetSession(controllerInfo: MediaSession.ControllerInfo): MediaSession? {
        return mediaSession
    }

    private fun createSessionForwardingPlayer(exoPlayer: ExoPlayer): ForwardingPlayer {
        return object : ForwardingPlayer(exoPlayer) {
            override fun getAvailableCommands(): Player.Commands {
                return super.getAvailableCommands().buildUpon()
                    .add(Player.COMMAND_SEEK_TO_NEXT)
                    .add(Player.COMMAND_SEEK_TO_NEXT_MEDIA_ITEM)
                    .add(Player.COMMAND_SEEK_TO_PREVIOUS)
                    .add(Player.COMMAND_SEEK_TO_PREVIOUS_MEDIA_ITEM)
                    .build()
            }

            override fun isCommandAvailable(command: Int): Boolean {
                return when (command) {
                    Player.COMMAND_SEEK_TO_NEXT,
                    Player.COMMAND_SEEK_TO_NEXT_MEDIA_ITEM,
                    Player.COMMAND_SEEK_TO_PREVIOUS,
                    Player.COMMAND_SEEK_TO_PREVIOUS_MEDIA_ITEM -> true
                    else -> super.isCommandAvailable(command)
                }
            }

            override fun hasNextMediaItem(): Boolean = true
            override fun hasPreviousMediaItem(): Boolean = true

            override fun seekToNext() {
                eventListener?.onMediaAction("next")
            }

            override fun seekToNextMediaItem() {
                eventListener?.onMediaAction("next")
            }

            override fun seekToPrevious() {
                eventListener?.onMediaAction("previous")
            }

            override fun seekToPreviousMediaItem() {
                eventListener?.onMediaAction("previous")
            }
        }
    }

    @OptIn(UnstableApi::class)
    private fun attachMainPlayerListener(exoPlayer: ExoPlayer) {
        exoPlayer.addListener(object : Player.Listener {
            override fun onIsPlayingChanged(isPlaying: Boolean) {
                if (player !== exoPlayer) return
                beatSyncController?.setPlaying(isPlaying)
                if (isPlaying) {
                    startPositionPolling()
                } else {
                    stopPositionPolling()
                }
                notifyState()
                refreshNotification()
            }

            override fun onPlaybackStateChanged(playbackState: Int) {
                if (player !== exoPlayer) return
                notifyState()
                refreshNotification()
            }

            override fun onPlayerError(error: PlaybackException) {
                if (player !== exoPlayer) return
                Log.e(TAG, "ExoPlayer error occurred: ${error.message}", error)
                hasPlaybackError = true
                lastErrorMessage = error.message ?: "Playback error"
                beatSyncController?.stopAll()
                stopPositionPolling()
                eventListener?.onPlaybackError(lastErrorMessage ?: "Playback error")
                notifyState()
                refreshNotification()
            }

            override fun onPositionDiscontinuity(
                oldPosition: Player.PositionInfo,
                newPosition: Player.PositionInfo,
                reason: Int
            ) {
                if (player !== exoPlayer) return
                eventListener?.onPositionUpdate(
                    exoPlayer.currentPosition,
                    if (exoPlayer.duration > 0) exoPlayer.duration else 0L
                )
            }

            override fun onMediaItemTransition(mediaItem: MediaItem?, reason: Int) {
                if (player !== exoPlayer) return
                mediaItem?.mediaId?.let { id ->
                    eventListener?.onTrackChanged(id)
                }
            }
        })
    }

    @OptIn(UnstableApi::class)
    private fun buildFreshDeck(handleAudioFocus: Boolean): Pair<ExoPlayer, SubwooferAudioProcessor> {
        val deckDsp = SubwooferAudioProcessor()
        deckDsp.updateSettings(
            lastDspEnabled,
            lastDspBandsDb.copyOf(),
            lastDspBassPunch,
            lastDspVocalClarity,
            lastDspSoundstage,
            lastDspPreampDb,
            lastDspSubsonicFilter
        )
        val fastStartLoadControl = androidx.media3.exoplayer.DefaultLoadControl.Builder()
            .setBufferDurationsMs(15_000, 50_000, 650, 1_400)
            .setPrioritizeTimeOverSizeThresholds(true)
            .build()
        val audioAttributes = AudioAttributes.Builder()
            .setContentType(C.AUDIO_CONTENT_TYPE_MUSIC)
            .setUsage(C.USAGE_MEDIA)
            .build()
        val httpDataSourceFactory = DefaultHttpDataSource.Factory()
            .setAllowCrossProtocolRedirects(true)
            .setUserAgent("BytexCloud/1.0 (Android; ExoPlayer)")
            .setConnectTimeoutMs(10000)
            .setReadTimeoutMs(15000)
        val dataSourceFactory = DefaultDataSource.Factory(this, httpDataSourceFactory)
        val mediaSourceFactory = DefaultMediaSourceFactory(this)
            .setDataSourceFactory(dataSourceFactory)
            .setLoadErrorHandlingPolicy(
                androidx.media3.exoplayer.upstream.DefaultLoadErrorHandlingPolicy(1)
            )
        val renderersFactory = object : DefaultRenderersFactory(this) {
            override fun buildAudioSink(
                context: Context,
                enableFloatOutput: Boolean,
                enableAudioTrackPlaybackParams: Boolean
            ): AudioSink {
                return DefaultAudioSink.Builder(context)
                    .setAudioProcessors(arrayOf(deckDsp))
                    .setEnableFloatOutput(enableFloatOutput)
                    .setEnableAudioTrackPlaybackParams(enableAudioTrackPlaybackParams)
                    .build()
            }
        }
        val exo = ExoPlayer.Builder(this, renderersFactory)
            .setMediaSourceFactory(mediaSourceFactory)
            .setLoadControl(fastStartLoadControl)
            .setAudioAttributes(audioAttributes, handleAudioFocus)
            .setHandleAudioBecomingNoisy(handleAudioFocus)
            .setWakeMode(C.WAKE_MODE_NETWORK)
            .build()
        return Pair(exo, deckDsp)
    }

    @OptIn(UnstableApi::class)
    private fun createTrackMediaSource(
        url: String,
        id: String,
        title: String,
        artist: String,
        album: String,
        artworkUrl: String?,
        headers: Map<String, String>?
    ): androidx.media3.exoplayer.source.MediaSource {
        val metadataBuilder = MediaMetadata.Builder()
            .setTitle(title)
            .setArtist(artist)
            .setAlbumTitle(album)
            .setDisplayTitle(title)

        if (!artworkUrl.isNullOrEmpty()) {
            try {
                metadataBuilder.setArtworkUri(Uri.parse(artworkUrl))
            } catch (_: Exception) {}
        }

        val parsedUri = if (url.startsWith("/")) {
            Uri.fromFile(java.io.File(url))
        } else {
            Uri.parse(url)
        }

        val customUa = headers?.entries
            ?.firstOrNull { it.key.equals("User-Agent", ignoreCase = true) }
            ?.value
            ?.takeIf { it.isNotBlank() }
        val effectiveUa = customUa ?: "BytexCloud/1.0 (Android; ExoPlayer)"
        val httpDataSourceFactory = DefaultHttpDataSource.Factory()
            .setAllowCrossProtocolRedirects(true)
            .setUserAgent(effectiveUa)
            .setConnectTimeoutMs(10000)
            .setReadTimeoutMs(15000)

        if (!headers.isNullOrEmpty()) {
            val extraHeaders = headers.filterKeys { !it.equals("User-Agent", ignoreCase = true) }
            if (extraHeaders.isNotEmpty()) {
                httpDataSourceFactory.setDefaultRequestProperties(extraHeaders)
            }
        }

        val dataSourceFactory = DefaultDataSource.Factory(this, httpDataSourceFactory)
        val mediaSourceFactory = DefaultMediaSourceFactory(this)
            .setDataSourceFactory(dataSourceFactory)
            .setLoadErrorHandlingPolicy(
                androidx.media3.exoplayer.upstream.DefaultLoadErrorHandlingPolicy(1)
            )

        val lowerUrl = url.lowercase()
        val mediaItemBuilder = MediaItem.Builder()
            .setMediaId(id)
            .setUri(parsedUri)
            .setMediaMetadata(metadataBuilder.build())
        if (lowerUrl.contains(".m3u8") ||
            lowerUrl.contains("manifest.googlevideo.com/api/manifest/hls")
        ) {
            mediaItemBuilder.setMimeType(androidx.media3.common.MimeTypes.APPLICATION_M3U8)
        }
        return mediaSourceFactory.createMediaSource(mediaItemBuilder.build())
    }

    // --- Public Playback Controls called via MainActivity MethodChannel ---

    @OptIn(UnstableApi::class)
    fun playTrack(
        url: String,
        id: String,
        title: String,
        artist: String,
        album: String,
        artworkUrl: String?,
        startPositionMs: Long,
        headers: Map<String, String>? = null,
        artworkHeaders: Map<String, String>? = null,
        crossfade: Boolean = false,
        crossfadeDurationMs: Long = 5000L
    ) {
        val currentDeck = player ?: return
        if (artworkHeaders != null) {
            currentArtworkHeaders = artworkHeaders
        }
        cancelCrossfade()
        val generation = crossfadeGeneration

        // True Dual-Deck Overlapping Equal-Power Crossfade (skip on low-spec/low-RAM devices)
        if (!isLowSpecDevice && crossfade && currentDeck.isPlaying && crossfadeDurationMs >= 300L) {
            try {
                val (incomingDeck, incomingDsp) = buildFreshDeck(handleAudioFocus = false)
                pendingIncomingPlayer = incomingDeck
                incomingDeck.volume = 0.0f
                val mediaSource = createTrackMediaSource(
                    url, id, title, artist, album, artworkUrl, headers
                )
                incomingDeck.setMediaSource(mediaSource)
                if (startPositionMs > 0) incomingDeck.seekTo(startPositionMs)

                var mixStarted = false
                incomingDeck.addListener(object : Player.Listener {
                    override fun onPlaybackStateChanged(playbackState: Int) {
                        if (generation != crossfadeGeneration) return
                        if (playbackState == Player.STATE_READY && !mixStarted) {
                            mixStarted = true
                            pendingIncomingPlayer = null
                            val oldDeck = player
                            val oldDsp = subwooferDsp
                            incomingDsp.beatSyncEnabled = oldDsp.beatSyncEnabled
                            incomingDsp.beatSyncListener = oldDsp.beatSyncListener
                            oldDsp.beatSyncEnabled = false
                            oldDsp.beatSyncListener = null
                            subwooferDsp = incomingDsp
                            player = incomingDeck
                            outgoingPlayer = oldDeck
                            attachMainPlayerListener(incomingDeck)
                            currentHeaders = headers
                            currentTitle = title
                            currentArtist = artist
                            currentArtworkPath = artworkUrl
                            hasPlaybackError = false
                            lastErrorMessage = null
                            try {
                                mediaSession?.player = createSessionForwardingPlayer(incomingDeck)
                            } catch (_: Exception) {}
                            startPositionPolling()
                            notifyState()
                            refreshNotification()

                            // True DJ Overlap S-Curve Crossfade at 60fps:
                            // Incoming track rises cleanly over first 68% while outgoing track stays warm
                            // for the first 28% then glides smoothly to 0 so both tracks genuinely ride together!
                            val totalMs = crossfadeDurationMs.coerceIn(400L, 12000L)
                            val startMs = android.os.SystemClock.elapsedRealtime()
                            val startOldVol = oldDeck?.volume ?: 1.0f
                            val mixRunnable = object : Runnable {
                                override fun run() {
                                    if (generation != crossfadeGeneration) return
                                    val elapsed = android.os.SystemClock.elapsedRealtime() - startMs
                                    val t = (elapsed.toFloat() / totalMs.toFloat()).coerceIn(0.0f, 1.0f)

                                    val inPhase = (t / 0.68f).coerceIn(0.0f, 1.0f)
                                    val volIn = kotlin.math.sin(inPhase * (Math.PI / 2.0)).toFloat().coerceIn(0.0f, 1.0f)

                                    val outPhase = ((t - 0.24f) / 0.76f).coerceIn(0.0f, 1.0f)
                                    val volOut = (startOldVol * kotlin.math.cos(outPhase * (Math.PI / 2.0))).toFloat().coerceIn(0.0f, 1.0f)

                                    try { oldDeck?.volume = volOut } catch (_: Exception) {}
                                    try { incomingDeck.volume = volIn } catch (_: Exception) {}
                                    if (t < 1.0f) {
                                        handler.postDelayed(this, 16L)
                                    } else {
                                        try { incomingDeck.volume = 1.0f } catch (_: Exception) {}
                                        releaseQuietly(oldDeck)
                                        if (outgoingPlayer === oldDeck) outgoingPlayer = null
                                        crossfadeOutTask = null
                                    }
                                }
                            }
                            crossfadeOutTask = mixRunnable
                            handler.post(mixRunnable)
                        }
                    }

                    override fun onPlayerError(error: PlaybackException) {
                        if (generation != crossfadeGeneration || mixStarted) return
                        releaseQuietly(incomingDeck)
                        if (pendingIncomingPlayer === incomingDeck) pendingIncomingPlayer = null
                        _executePlay(url, id, title, artist, album, artworkUrl, startPositionMs, headers)
                        player?.volume = 1.0f
                    }
                })

                incomingDeck.prepare()
                incomingDeck.play()
                return
            } catch (e: Exception) {
                Log.w(TAG, "Dual-deck crossfade fallback to direct play: ${e.message}")
                cancelCrossfade()
            }
        }

        _executePlay(url, id, title, artist, album, artworkUrl, startPositionMs, headers)
        player?.volume = 1.0f
    }

    private fun _executePlay(
        url: String,
        id: String,
        title: String,
        artist: String,
        album: String,
        artworkUrl: String?,
        startPositionMs: Long,
        headers: Map<String, String>? = null
    ) {
        val p = player ?: return
        currentHeaders = headers

        try {
            hasPlaybackError = false
            lastErrorMessage = null
            currentTitle = title
            currentArtist = artist
            currentArtworkPath = artworkUrl

            val mediaSource = createTrackMediaSource(
                url, id, title, artist, album, artworkUrl, headers
            )
            p.setMediaSource(mediaSource)
            p.prepare()
            if (startPositionMs > 0) {
                p.seekTo(startPositionMs)
            }
            p.play()

            // Explicitly update notification immediately upon play
            refreshNotification()
        } catch (e: Exception) {
            Log.e(TAG, "playTrack exception: ${e.message}", e)
        }
    }

    fun updateMetadata(title: String, artist: String, album: String, artworkUrl: String?) {
        currentTitle = title
        currentArtist = artist
        currentArtworkPath = artworkUrl

        try {
            val p = player
            if (p != null) {
                val meta = MediaMetadata.Builder()
                    .setTitle(title)
                    .setArtist(artist)
                    .setAlbumTitle(album)
                    .setDisplayTitle(title)
                if (!artworkUrl.isNullOrEmpty()) {
                    try {
                        meta.setArtworkUri(Uri.parse(artworkUrl))
                    } catch (_: Exception) {}
                }
                val item = p.currentMediaItem?.buildUpon()?.setMediaMetadata(meta.build())?.build()
                if (item != null) {
                    p.replaceMediaItem(p.currentMediaItemIndex, item)
                }
            }
        } catch (_: Exception) {}

        refreshNotification()
    }

    fun resume() {
        try {
            cancelCrossfade()
            player?.volume = 1.0f
            hasPlaybackError = false
            lastErrorMessage = null
            player?.play()
        } catch (e: Exception) {
            Log.e(TAG, "resume exception: ${e.message}", e)
        }
    }

    fun pause() {
        try {
            cancelCrossfade()
            beatSyncController?.stopAll()
            player?.pause()
        } catch (e: Exception) {
            Log.e(TAG, "pause exception: ${e.message}", e)
        }
    }

    fun stop() {
        try {
            cancelCrossfade()
            beatSyncController?.stopAll()
            player?.volume = 1.0f
            player?.pause()
            player?.stop()
            player?.clearMediaItems()
            stopPositionPolling()
            hasPlaybackError = false
            lastErrorMessage = null
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                    stopForeground(STOP_FOREGROUND_REMOVE)
                } else {
                    @Suppress("DEPRECATION")
                    stopForeground(true)
                }
            } catch (_: Exception) {}
            try {
                val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                nm.cancel(NOTIFICATION_ID)
            } catch (_: Exception) {}
            eventListener?.onPlaybackStateChanged(false, false, false)
            stopSelf()
        } catch (e: Exception) {
            Log.e(TAG, "stop exception: ${e.message}", e)
        }
    }

    fun seekTo(positionMs: Long) {
        try {
            beatSyncController?.onSeek()
            player?.seekTo(positionMs)
        } catch (e: Exception) {
            Log.e(TAG, "seekTo exception: ${e.message}", e)
        }
    }

    fun setLyricsSnippet(lyricText: String) {
        try {
            val p = player ?: return
            val currentMeta = p.currentMediaItem?.mediaMetadata
            currentTitle = currentMeta?.title?.toString() ?: "Bytex Music Studio"
            currentArtist = if (lyricText.isNotBlank()) lyricText else (currentMeta?.artist?.toString() ?: "Bytex Cloud")
            refreshNotification()
        } catch (_: Exception) {}
    }

    @OptIn(UnstableApi::class)
    fun loadSavedDspSettings() {
        try {
            val prefs = getSharedPreferences(DSP_PREFS, android.content.Context.MODE_PRIVATE)
            val enabled: Boolean
            val bands: DoubleArray
            val bassPunch: Double
            val vocalClarity: Double
            val soundstage: Double
            val preampDb: Double
            val subsonicFilter: Boolean

            if (prefs.contains("v3_enabled")) {
                enabled = prefs.getBoolean("v3_enabled", false)
                bands = parseBandsCsv(prefs.getString("v3_bands", "") ?: "")
                bassPunch = prefs.getFloat("v3_bassPunch", 0f).toDouble()
                vocalClarity = prefs.getFloat("v3_vocalClarity", 0f).toDouble()
                soundstage = prefs.getFloat("v3_soundstage", 0f).toDouble()
                preampDb = prefs.getFloat("v3_preampDb", 0f).toDouble()
                subsonicFilter = prefs.getBoolean("v3_subsonicFilter", true)
            } else if (prefs.getBoolean("v2_enabled", false)) {
                enabled = true
                bands = doubleArrayOf(2.5, 4.5, 1.0, -1.2, 0.5, 1.0, 2.0, 1.8, 2.0, 1.5)
                bassPunch = 0.55
                vocalClarity = 0.55
                soundstage = 0.35
                preampDb = 0.5
                subsonicFilter = true
            } else {
                enabled = false
                bands = DoubleArray(SubwooferAudioProcessor.BAND_COUNT)
                bassPunch = 0.0
                vocalClarity = 0.0
                soundstage = 0.0
                preampDb = 0.0
                subsonicFilter = true
            }

            subwooferDsp.updateSettings(
                enabled,
                bands,
                bassPunch,
                vocalClarity,
                soundstage,
                preampDb,
                subsonicFilter
            )
        } catch (e: Exception) {
            Log.e(TAG, "loadSavedDspSettings exception: ${e.message}", e)
        }
    }

    @OptIn(UnstableApi::class)
    fun applyDspSettings(
        enabled: Boolean,
        bandsDb: DoubleArray,
        bassPunch: Double,
        vocalClarity: Double,
        soundstage: Double,
        preampDb: Double,
        subsonicFilter: Boolean
    ) {
        lastDspEnabled = enabled
        lastDspBandsDb = bandsDb.copyOf()
        lastDspBassPunch = bassPunch
        lastDspVocalClarity = vocalClarity
        lastDspSoundstage = soundstage
        lastDspPreampDb = preampDb
        lastDspSubsonicFilter = subsonicFilter
        subwooferDsp.updateSettings(
            enabled,
            bandsDb,
            bassPunch,
            vocalClarity,
            soundstage,
            preampDb,
            subsonicFilter
        )
    }

    @OptIn(UnstableApi::class)
    fun loadSavedBeatSyncSettings() {
        try {
            val prefs = getSharedPreferences(DSP_PREFS, android.content.Context.MODE_PRIVATE)
            val hapticEnabled = prefs.getBoolean("bs_haptic", false)
            val flashlightEnabled = prefs.getBoolean("bs_flashlight", false)
            val hapticIntensity = prefs.getFloat("bs_hapticIntensity", 0.75f).toDouble()
            val flashlightIntensity = prefs.getFloat("bs_flashlightIntensity", 0.80f).toDouble()
            val syncDelayMs = prefs.getInt("bs_v2_syncOffsetMs", 0).coerceIn(-200, 200)
            val syncMode = prefs.getString("bs_syncMode", MusicBeatSyncController.SYNC_MODE_MELODY)
                ?: MusicBeatSyncController.SYNC_MODE_MELODY
            applyBeatSyncSettings(
                hapticEnabled,
                flashlightEnabled,
                hapticIntensity,
                flashlightIntensity,
                syncDelayMs,
                syncMode
            )
        } catch (e: Exception) {
            Log.e(TAG, "loadSavedBeatSyncSettings exception: ${e.message}", e)
        }
    }

    @OptIn(UnstableApi::class)
    fun applyBeatSyncSettings(
        hapticEnabled: Boolean,
        flashlightEnabled: Boolean,
        hapticIntensity: Double,
        flashlightIntensity: Double,
        syncDelayMs: Int,
        syncMode: String = MusicBeatSyncController.SYNC_MODE_MELODY
    ) {
        subwooferDsp.beatSyncEnabled = hapticEnabled || flashlightEnabled
        beatSyncController?.updateSettings(
            hapticEnabled,
            flashlightEnabled,
            hapticIntensity,
            flashlightIntensity,
            syncDelayMs,
            syncMode
        )
    }

    private fun parseBandsCsv(raw: String): DoubleArray {
        val out = DoubleArray(SubwooferAudioProcessor.BAND_COUNT)
        if (raw.isBlank()) return out
        val parts = raw.split(",")
        for (i in 0 until minOf(parts.size, out.size)) {
            out[i] = parts[i].trim().toDoubleOrNull() ?: 0.0
        }
        return out
    }

    fun getPlaybackState(): Map<String, Any> {
        val p = player ?: return mapOf(
            "isPlaying" to false,
            "positionMs" to 0L,
            "durationMs" to 0L,
            "audioSessionId" to 0
        )
        return mapOf(
            "isPlaying" to p.isPlaying,
            "positionMs" to p.currentPosition,
            "durationMs" to (if (p.duration > 0) p.duration else 0L),
            "audioSessionId" to p.audioSessionId
        )
    }

    @OptIn(UnstableApi::class)
    override fun onDestroy() {
        pendingNotifRefresh?.let(handler::removeCallbacks)
        pendingNotifRefresh = null
        cancelCrossfade()
        stopPositionPolling()
        subwooferDsp.beatSyncEnabled = false
        subwooferDsp.beatSyncListener = null
        try {
            beatSyncController?.release()
            beatSyncController = null
        } catch (_: Exception) {}
        try {
            player?.release()
            player = null
            mediaSession?.run {
                player.release()
                release()
                mediaSession = null
            }
        } catch (e: Exception) {
            Log.e(TAG, "onDestroy exception: ${e.message}", e)
        }
        instance = null
        super.onDestroy()
    }
}
