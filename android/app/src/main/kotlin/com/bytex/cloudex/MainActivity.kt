package com.bytex.cloudex

import android.content.Context
import android.content.Intent
import android.app.DownloadManager
import android.database.Cursor
import android.graphics.Bitmap
import android.media.MediaRecorder
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import android.util.Base64
import android.view.ViewGroup
import android.webkit.CookieManager
import android.webkit.JavascriptInterface
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.annotation.NonNull
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream

class MainActivity : FlutterFragmentActivity(), MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    companion object {
        private const val METHOD_CHANNEL_NAME = "com.bytex.cloudex/audio_player"
        private const val EVENT_CHANNEL_NAME = "com.bytex.cloudex/audio_events"
        private const val BTX_INTENT_CHANNEL_NAME = "com.bytex.cloudex/btx_intent"
        private const val YT_WEBVIEW_CHANNEL_NAME = "com.bytex.cloudex/youtube_webview"
        @Volatile
        private var cachedGpuRenderer: String? = null
    }

    private var activeYtWebView: WebView? = null

    private var eventSink: EventChannel.EventSink? = null
    private val mainHandler = Handler(Looper.getMainLooper())
    private var pendingGooglePickResult: MethodChannel.Result? = null
    private val GOOGLE_PICK_REQUEST_CODE = 9001
    private var pendingCameraResult: MethodChannel.Result? = null
    private var pendingCameraOutputFile: File? = null
    private val CAMERA_CAPTURE_REQUEST_CODE = 9003
    private var btxChannel: MethodChannel? = null
    private var pendingBtxFilePath: String? = null
    private var pendingOpenOtaScreen: Boolean = false
    private var pendingOpenMusicPlayer: Boolean = false
    private var pendingVirtualCallDial: Map<String, Any>? = null
    private var pendingOpenThreadId: String? = null
    private var pendingOpenChatMeta: Map<String, String>? = null
    private var pendingCallAction: Map<String, Any>? = null
    private var pendingPermissionResult: MethodChannel.Result? = null
    private val CALL_PERMS_REQUEST_CODE = 9002
    private var pendingMediaPermResult: MethodChannel.Result? = null
    private var pendingMediaPermMode: String? = null
    private var pendingMediaPermLimit: Int = 240
    private val MEDIA_GALLERY_PERMS_REQUEST_CODE = 9004
    private val MEDIA_AUDIO_PERMS_REQUEST_CODE = 9005
    private var voiceRecorder: MediaRecorder? = null
    private var voiceRecordPath: String? = null
    private var voiceRecordStartedAt: Long = 0L
    private var pendingTelegramWebResult: MethodChannel.Result? = null
    private val TELEGRAM_WEB_REQUEST_CODE = 42191

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        applyImmersiveFullscreen()
        handleIncomingBtxIntent(intent, notifyFlutter = false)
        handleIncomingOtaIntent(intent, notifyFlutter = false)
        handleIncomingMusicPlayerIntent(intent, notifyFlutter = false)
        handleIncomingCallDialIntent(intent, notifyFlutter = false)
        handleIncomingMessengerIntent(intent, notifyFlutter = false)
        OtaBackgroundCheckJobService.schedule(applicationContext)
        CloudexCallAndChatNotifier.ensureChannels(applicationContext)
        MessengerBackgroundJobService.schedule(applicationContext)
        CloudexFcmService.ensureTopicAndSyncToken(applicationContext)
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) {
            applyImmersiveFullscreen()
        }
    }

    private fun applyImmersiveFullscreen() {
        androidx.core.view.WindowCompat.setDecorFitsSystemWindows(window, false)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            window.attributes = window.attributes.apply {
                layoutInDisplayCutoutMode =
                    android.view.WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
            }
        }
        val controller = androidx.core.view.WindowInsetsControllerCompat(window, window.decorView)
        controller.systemBarsBehavior =
            androidx.core.view.WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        controller.hide(androidx.core.view.WindowInsetsCompat.Type.systemBars())
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIncomingBtxIntent(intent, notifyFlutter = true)
        handleIncomingOtaIntent(intent, notifyFlutter = true)
        handleIncomingMusicPlayerIntent(intent, notifyFlutter = true)
        handleIncomingCallDialIntent(intent, notifyFlutter = true)
        handleIncomingMessengerIntent(intent, notifyFlutter = true)
    }

    override fun configureFlutterEngine(@NonNull flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // Ensure POST_NOTIFICATIONS is requested on launch for HyperOS Super Island and media controls
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            if (androidx.core.content.ContextCompat.checkSelfPermission(
                    this,
                    android.Manifest.permission.POST_NOTIFICATIONS
                ) != android.content.pm.PackageManager.PERMISSION_GRANTED
            ) {
                androidx.core.app.ActivityCompat.requestPermissions(
                    this,
                    arrayOf(android.Manifest.permission.POST_NOTIFICATIONS),
                    101
                )
            }
        }

        // Interactive Inline WebView Preview for AI-generated Web Apps, 3D Scenes, Games & SVG
        flutterEngine.platformViewsController.registry.registerViewFactory(
            "com.bytex.cloudex/inline_web_preview",
            InlineWebPreviewViewFactory()
        )

        // MethodChannel for playback commands
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, METHOD_CHANNEL_NAME)
            .setMethodCallHandler(this)

        // EventChannel for playback stream events (state, position, remote actions)
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, EVENT_CHANNEL_NAME)
            .setStreamHandler(this)

        // On-Device GPU Hardware Video Transcoder (Media3 Transformer + MediaCodec)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.bytex.cloudex/gpu_transcoder")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "transcode" -> {
                        val inputPath = call.argument<String>("inputPath") ?: ""
                        val targetHeight = call.argument<Int>("targetHeight") ?: 720
                        val label = call.argument<String>("label") ?: "${targetHeight}p"
                        GpuVideoTranscoder.transcode(this, inputPath, targetHeight, label, result)
                    }
                    "cancel" -> {
                        GpuVideoTranscoder.cancel()
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }

        // CloudeX AI Device Agent (Live GPS Location + Safe Android Phone Control)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.bytex.cloudex/device_agent")
            .setMethodCallHandler { call, result ->
                DeviceAgentController.handle(this, call, result)
            }

        // On-Device Local AI (MediaPipe Tasks GenAI .task / .bin offline LLM)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.bytex.cloudex/local_llm")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "validate" -> {
                        val modelPath = call.argument<String>("modelPath") ?: ""
                        result.success(LocalOnDeviceLlmEngine.isModelFileValid(modelPath))
                    }
                    "status" -> {
                        result.success(LocalOnDeviceLlmEngine.getStatus())
                    }
                    "load" -> {
                        val modelPath = call.argument<String>("modelPath") ?: ""
                        val maxTokens = call.argument<Int>("maxTokens") ?: 1024
                        LocalOnDeviceLlmEngine.loadModel(this, modelPath, maxTokens, result)
                    }
                    "generate" -> {
                        val modelPath = call.argument<String>("modelPath") ?: ""
                        val prompt = call.argument<String>("prompt") ?: ""
                        val systemPrompt = call.argument<String>("systemPrompt")
                        val rawHistory = call.argument<List<Map<String, Any?>>>("history")
                        val imagePath = call.argument<String>("imagePath")
                        val temperature = (call.argument<Number>("temperature"))?.toDouble() ?: 0.72
                        val maxTokens = call.argument<Int>("maxTokens") ?: 1024
                        LocalOnDeviceLlmEngine.generate(
                            this,
                            modelPath,
                            prompt,
                            systemPrompt,
                            rawHistory,
                            imagePath,
                            temperature,
                            maxTokens,
                            result
                        )
                    }
                    "unload" -> {
                        LocalOnDeviceLlmEngine.unload(result)
                    }
                    "ocrImage" -> {
                        val imagePath = call.argument<String>("imagePath") ?: ""
                        LocalOnDeviceOcrEngine.ocrImage(this, imagePath, result)
                    }
                    "ocrPdf" -> {
                        val pdfPath = call.argument<String>("pdfPath") ?: ""
                        val maxPages = call.argument<Int>("maxPages") ?: 3
                        LocalOnDeviceOcrEngine.ocrPdf(this, pdfPath, maxPages, result)
                    }
                    else -> result.notImplemented()
                }
            }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "com.bytex.cloudex/local_llm_stream")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    LocalOnDeviceLlmEngine.streamEventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    LocalOnDeviceLlmEngine.streamEventSink = null
                }
            })

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "com.bytex.cloudex/gpu_transcoder_events")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    GpuVideoTranscoder.progressEventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    GpuVideoTranscoder.progressEventSink = null
                }
            })

        // MethodChannel for in-app Telegram Web login, logout & private link media capture
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.bytex.cloudex/telegram_web")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "openLogin" -> {
                        pendingTelegramWebResult?.success(null)
                        pendingTelegramWebResult = result
                        val intent = Intent(this, TelegramWebActivity::class.java).apply {
                            putExtra(TelegramWebActivity.EXTRA_MODE, "login")
                        }
                        startActivityForResult(intent, TELEGRAM_WEB_REQUEST_CODE)
                    }
                    "downloadPrivateHeadless" -> {
                        val url = call.argument<String>("url") ?: ""
                        TelegramHeadlessDownloader.download(this, url, result)
                    }
                    "openPrivateDownload" -> {
                        val url = call.argument<String>("url") ?: ""
                        pendingTelegramWebResult?.success(null)
                        pendingTelegramWebResult = result
                        val intent = Intent(this, TelegramWebActivity::class.java).apply {
                            putExtra(TelegramWebActivity.EXTRA_MODE, "download")
                            putExtra(TelegramWebActivity.EXTRA_TARGET_URL, url)
                        }
                        startActivityForResult(intent, TELEGRAM_WEB_REQUEST_CODE)
                    }
                    "openExternalUrl" -> {
                        val url = call.argument<String>("url")?.trim() ?: ""
                        if (url.isNotEmpty()) {
                            try {
                                val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                startActivity(intent)
                                result.success(true)
                            } catch (e: Exception) {
                                result.success(false)
                            }
                        } else {
                            result.success(false)
                        }
                    }
                    "logout" -> {
                        TelegramWebActivity.clearSessionCookies()
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }

        // MethodChannel for hidden WebView BotGuard / PO-Token YouTube stream extraction
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, YT_WEBVIEW_CHANNEL_NAME)
            .setMethodCallHandler { call, result ->
                if (call.method == "resolveStream") {
                    val videoId = call.argument<String>("videoId")?.trim() ?: ""
                    val audioOnly = call.argument<Boolean>("audioOnly") ?: false
                    if (videoId.isEmpty()) {
                        result.success(null)
                    } else {
                        resolveYouTubeViaWebView(videoId, result, audioOnly = audioOnly)
                    }
                } else {
                    result.notImplemented()
                }
            }

        // MethodChannel for incoming .btx / .zip file intents via ContentResolver
        btxChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, BTX_INTENT_CHANNEL_NAME).apply {
            setMethodCallHandler { call, result ->
                if (call.method == "getInitialBtxFile") {
                    val path = pendingBtxFilePath
                    pendingBtxFilePath = null
                    result.success(path)
                } else if (call.method == "getInitialOtaOpen") {
                    val shouldOpen = pendingOpenOtaScreen
                    pendingOpenOtaScreen = false
                    result.success(shouldOpen)
                } else if (call.method == "getInitialMusicPlayerOpen") {
                    val shouldOpen = pendingOpenMusicPlayer
                    pendingOpenMusicPlayer = false
                    result.success(shouldOpen)
                } else if (call.method == "getInitialVirtualCallDial") {
                    val dial = pendingVirtualCallDial
                    pendingVirtualCallDial = null
                    result.success(dial)
                } else if (call.method == "getInitialMessengerLaunch") {
                    val tid = pendingOpenThreadId
                    val chatMeta = pendingOpenChatMeta
                    val callAct = pendingCallAction
                    pendingOpenThreadId = null
                    pendingOpenChatMeta = null
                    pendingCallAction = null
                    result.success(mapOf(
                        "threadId" to tid,
                        "chatMeta" to chatMeta,
                        "callAction" to callAct
                    ))
                } else {
                    result.notImplemented()
                }
            }
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            CloudexTelecomConnectionService.onDiallerOutgoingCallback = { targetNumber, isVideo ->
                val payload = mapOf("number" to targetNumber, "isVideo" to isVideo)
                mainHandler.post {
                    if (btxChannel != null) {
                        btxChannel?.invokeMethod("onIncomingVirtualCallDial", payload)
                    } else {
                        pendingVirtualCallDial = payload
                    }
                }
            }
        }

        // Connect Service listener to Flutter EventSink
        BytexMediaSessionService.eventListener = object : BytexMediaSessionService.PlaybackEventListener {
            override fun onPlaybackStateChanged(isPlaying: Boolean, isBuffering: Boolean, isCompleted: Boolean) {
                sendEvent(mapOf(
                    "event" to "stateChange",
                    "isPlaying" to isPlaying,
                    "isBuffering" to isBuffering,
                    "isCompleted" to isCompleted
                ))
            }

            override fun onPositionUpdate(positionMs: Long, durationMs: Long) {
                sendEvent(mapOf(
                    "event" to "position",
                    "positionMs" to positionMs,
                    "durationMs" to durationMs
                ))
            }

            override fun onMediaAction(action: String) {
                sendEvent(mapOf(
                    "event" to "action",
                    "action" to action
                ))
            }

            override fun onTrackChanged(mediaId: String) {
                sendEvent(mapOf(
                    "event" to "trackChanged",
                    "id" to mediaId
                ))
            }

            override fun onPlaybackError(message: String) {
                sendEvent(mapOf(
                    "event" to "error",
                    "message" to message
                ))
            }
        }
    }

    private fun sendEvent(data: Map<String, Any>) {
        mainHandler.post {
            try {
                eventSink?.success(data)
            } catch (_: Exception) {}
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "getDeviceModel" -> {
                    val manufacturer = Build.MANUFACTURER.replaceFirstChar { it.uppercase() }
                    val model = Build.MODEL
                    val deviceName = if (model.startsWith(manufacturer, ignoreCase = true)) model else "$manufacturer $model"
                    result.success(deviceName)
                }
                "getDevicePerformanceTier" -> {
                    try {
                        val am = getSystemService(Context.ACTIVITY_SERVICE) as android.app.ActivityManager
                        val memInfo = android.app.ActivityManager.MemoryInfo()
                        am.getMemoryInfo(memInfo)
                        val totalRamMb = (memInfo.totalMem / (1024L * 1024L)).toInt()
                        val availRamMb = (memInfo.availMem / (1024L * 1024L)).toInt()
                        val isLowRam = am.isLowRamDevice
                        val memoryClassMb = am.memoryClass
                        val largeMemoryClassMb = am.largeMemoryClass
                        val cpuCores = Runtime.getRuntime().availableProcessors()
                        val maxCpuMhz = readMaxCpuFreqMhz(cpuCores)
                        val glEsVersion = am.deviceConfigurationInfo?.reqGlEsVersion ?: 0
                        val mediaPerfClass = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                            Build.VERSION.MEDIA_PERFORMANCE_CLASS
                        } else {
                            0
                        }
                        val socModel = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                            Build.SOC_MODEL
                        } else {
                            Build.HARDWARE
                        }
                        val gpuRenderer = probeGpuRendererOnce()
                        val isLowEnd = isLowRam || (totalRamMb in 1..4608)
                        result.success(
                            mapOf(
                                "isLowRamDevice" to isLowRam,
                                "totalRamMb" to totalRamMb,
                                "availRamMb" to availRamMb,
                                "memoryClassMb" to memoryClassMb,
                                "largeMemoryClassMb" to largeMemoryClassMb,
                                "cpuCores" to cpuCores,
                                "maxCpuMhz" to maxCpuMhz,
                                "glEsVersion" to glEsVersion,
                                "mediaPerformanceClass" to mediaPerfClass,
                                "socModel" to socModel,
                                "gpuRenderer" to gpuRenderer,
                                "isLowEnd" to isLowEnd
                            )
                        )
                    } catch (_: Exception) {
                        result.success(
                            mapOf(
                                "isLowRamDevice" to false,
                                "totalRamMb" to 0,
                                "availRamMb" to 0,
                                "memoryClassMb" to 0,
                                "largeMemoryClassMb" to 0,
                                "cpuCores" to Runtime.getRuntime().availableProcessors(),
                                "maxCpuMhz" to 0,
                                "glEsVersion" to 0,
                                "mediaPerformanceClass" to 0,
                                "socModel" to Build.HARDWARE,
                                "gpuRenderer" to "",
                                "isLowEnd" to false
                            )
                        )
                    }
                }
                "setActiveChatThread" -> {
                    val threadId = call.argument<String>("threadId")
                    CloudexCallAndChatNotifier.setActiveOpenThread(applicationContext, threadId)
                    result.success(true)
                }
                "clearChatNotificationsForThread" -> {
                    val threadId = call.argument<String>("threadId") ?: ""
                    CloudexCallAndChatNotifier.clearUnreadForThread(applicationContext, threadId)
                    result.success(true)
                }
                "play" -> {
                    val url = call.argument<String>("url") ?: ""
                    val id = call.argument<String>("id") ?: ""
                    val title = call.argument<String>("title") ?: "Audio"
                    val artist = call.argument<String>("artist") ?: "Bytex Music Studio"
                    val album = call.argument<String>("album") ?: "Bytex Cloud"
                    val artworkUrl = call.argument<String>("artworkUrl")
                    val positionMs = call.argument<Number>("positionMs")?.toLong() ?: 0L
                    val headers = call.argument<Map<String, String>>("headers")
                    val artworkHeaders = call.argument<Map<String, String>>("artworkHeaders")

                    if (url.isNotEmpty()) {
                        val serviceIntent = Intent(this, BytexMediaSessionService::class.java).apply {
                            action = "ACTION_PLAY"
                            putExtra("url", url)
                            putExtra("id", id)
                            putExtra("title", title)
                            putExtra("artist", artist)
                            putExtra("album", album)
                            putExtra("artworkUrl", artworkUrl)
                            putExtra("positionMs", positionMs)
                            if (headers != null) {
                                val bundle = android.os.Bundle()
                                for ((k, v) in headers) {
                                    bundle.putString(k, v)
                                }
                                putExtra("headers", bundle)
                            }
                            if (artworkHeaders != null) {
                                val artBundle = android.os.Bundle()
                                for ((k, v) in artworkHeaders) {
                                    artBundle.putString(k, v)
                                }
                                putExtra("artworkHeaders", artBundle)
                            }
                        }

                        val crossfade = call.argument<Boolean>("crossfade") ?: false
                        val crossfadeDurationMs =
                            (call.argument<Number>("crossfadeDurationMs")?.toLong() ?: 5000L)
                                .coerceIn(300L, 12000L)
                        val existingService = BytexMediaSessionService.instance
                        if (existingService != null) {
                            // Service is already alive — play directly ONCE (supports dual-deck overlapping DJ crossfade)
                            try {
                                existingService.playTrack(
                                    url = url,
                                    id = id,
                                    title = title,
                                    artist = artist,
                                    album = album,
                                    artworkUrl = artworkUrl,
                                    startPositionMs = positionMs,
                                    headers = headers,
                                    artworkHeaders = artworkHeaders,
                                    crossfade = crossfade,
                                    crossfadeDurationMs = crossfadeDurationMs
                                )
                                existingService.refreshNotification()
                            } catch (_: Exception) {}
                        } else {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                try {
                                    startForegroundService(serviceIntent)
                                } catch (_: Exception) {
                                    try {
                                        startService(serviceIntent)
                                    } catch (_: Exception) {}
                                }
                            } else {
                                try {
                                    startService(serviceIntent)
                                } catch (_: Exception) {}
                            }
                        }

                        result.success(true)
                    } else {
                        result.error("INVALID_URL", "Audio streaming URL cannot be empty", null)
                    }
                }
                "pause" -> {
                    BytexMediaSessionService.instance?.pause()
                    result.success(true)
                }
                "resume" -> {
                    BytexMediaSessionService.instance?.resume()
                    result.success(true)
                }
                "stop" -> {
                    BytexMediaSessionService.instance?.stop()
                    result.success(true)
                }
                "seek" -> {
                    val positionMs = call.argument<Number>("positionMs")?.toLong() ?: 0L
                    BytexMediaSessionService.instance?.seekTo(positionMs)
                    result.success(true)
                }
                "setLyricsSnippet" -> {
                    val lyricText = call.argument<String>("lyricText") ?: ""
                    BytexMediaSessionService.instance?.setLyricsSnippet(lyricText)
                    result.success(true)
                }
                "getPlaybackState" -> {
                    // Safe polling: do not launch a foreground service when just querying state on launch
                    val service = BytexMediaSessionService.instance
                    val state = service?.getPlaybackState() ?: mapOf(
                        "isPlaying" to false,
                        "positionMs" to 0L,
                        "durationMs" to 0L,
                        "audioSessionId" to 0
                    )
                    result.success(state)
                }
                "openNotificationSettings" -> {
                    try {
                        val intent = Intent().apply {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                action = android.provider.Settings.ACTION_APP_NOTIFICATION_SETTINGS
                                putExtra(android.provider.Settings.EXTRA_APP_PACKAGE, packageName)
                            } else {
                                action = android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS
                                data = android.net.Uri.fromParts("package", packageName, null)
                            }
                            flags = Intent.FLAG_ACTIVITY_NEW_TASK
                        }
                        startActivity(intent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("SETTINGS_ERROR", e.localizedMessage, null)
                    }
                }
                "openChannelSettings" -> {
                    try {
                        val intent = Intent().apply {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                action = android.provider.Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS
                                putExtra(android.provider.Settings.EXTRA_APP_PACKAGE, packageName)
                                putExtra(android.provider.Settings.EXTRA_CHANNEL_ID, BytexMediaSessionService.CHANNEL_ID)
                            } else {
                                action = android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS
                                data = android.net.Uri.fromParts("package", packageName, null)
                            }
                            flags = Intent.FLAG_ACTIVITY_NEW_TASK
                        }
                        startActivity(intent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("SETTINGS_ERROR", e.localizedMessage, null)
                    }
                }
                "requestNotificationPermission" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        if (androidx.core.content.ContextCompat.checkSelfPermission(
                                this,
                                android.Manifest.permission.POST_NOTIFICATIONS
                            ) != android.content.pm.PackageManager.PERMISSION_GRANTED
                        ) {
                            androidx.core.app.ActivityCompat.requestPermissions(
                                this,
                                arrayOf(android.Manifest.permission.POST_NOTIFICATIONS),
                                101
                            )
                            result.success(false)
                        } else {
                            result.success(true)
                        }
                    } else {
                        result.success(true)
                    }
                }
                "getHyperOsStatus" -> {
                    val isXiaomi = Build.MANUFACTURER.equals("Xiaomi", ignoreCase = true) ||
                                   Build.BRAND.equals("Xiaomi", ignoreCase = true) ||
                                   Build.BRAND.equals("Redmi", ignoreCase = true) ||
                                   Build.BRAND.equals("POCO", ignoreCase = true)

                    var hasFocus = false
                    try {
                        val uri = android.net.Uri.parse("content://miui.statusbar.notification.public")
                        val bundle = android.os.Bundle().apply {
                            putString("package", packageName)
                        }
                        val res = contentResolver.call(uri, "canShowFocus", null, bundle)
                        hasFocus = res?.getBoolean("canShowFocus", false) ?: false
                    } catch (_: Exception) {}

                    val notificationsEnabled = androidx.core.app.NotificationManagerCompat.from(this).areNotificationsEnabled()

                    result.success(mapOf(
                        "isXiaomi" to isXiaomi,
                        "hasFocusPermission" to hasFocus,
                        "notificationsEnabled" to notificationsEnabled
                    ))
                }
                "updateMetadata" -> {
                    val title = call.argument<String>("title") ?: "Bytex Music Studio"
                    val artist = call.argument<String>("artist") ?: "Bytex Cloud"
                    val album = call.argument<String>("album") ?: "Bytex Cloud Lossless"
                    val artworkUrl = call.argument<String>("artworkUrl")
                    BytexMediaSessionService.instance?.updateMetadata(title, artist, album, artworkUrl)
                    result.success(true)
                }
                "setAudioDsp" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    val rawBands = call.argument<List<Any>>("bandsDb") ?: emptyList()
                    val bands = DoubleArray(SubwooferAudioProcessor.BAND_COUNT)
                    for (i in 0 until minOf(rawBands.size, bands.size)) {
                        bands[i] = (rawBands[i] as? Number)?.toDouble() ?: 0.0
                    }
                    val bassPunch = (call.argument<Number>("bassPunch")
                        ?: call.argument<Number>("subHarmonics"))?.toDouble() ?: 0.0
                    val vocalClarity = call.argument<Number>("vocalClarity")?.toDouble() ?: 0.0
                    val soundstage = call.argument<Number>("soundstage")?.toDouble() ?: 0.0
                    val preampDb = call.argument<Number>("preampDb")?.toDouble() ?: 0.0
                    val subsonicFilter = call.argument<Boolean>("subsonicFilter") ?: true
                    val bandsCsv = bands.joinToString(",") { it.toString() }

                    getSharedPreferences(BytexMediaSessionService.DSP_PREFS, Context.MODE_PRIVATE)
                        .edit()
                        .putBoolean("v3_enabled", enabled)
                        .putString("v3_bands", bandsCsv)
                        .putFloat("v3_bassPunch", bassPunch.toFloat())
                        .putFloat("v3_vocalClarity", vocalClarity.toFloat())
                        .putFloat("v3_soundstage", soundstage.toFloat())
                        .putFloat("v3_preampDb", preampDb.toFloat())
                        .putBoolean("v3_subsonicFilter", subsonicFilter)
                        .apply()

                    BytexMediaSessionService.instance?.applyDspSettings(
                        enabled,
                        bands,
                        bassPunch,
                        vocalClarity,
                        soundstage,
                        preampDb,
                        subsonicFilter
                    )
                    result.success(true)
                }
                "getAudioDsp" -> {
                    val prefs = getSharedPreferences(BytexMediaSessionService.DSP_PREFS, Context.MODE_PRIVATE)
                    val useV3 = prefs.contains("v3_enabled")
                    val rawBands = if (useV3) {
                        prefs.getString("v3_bands", "") ?: ""
                    } else {
                        prefs.getString("v2_bands", "") ?: ""
                    }
                    val bandsList = MutableList(SubwooferAudioProcessor.BAND_COUNT) { 0.0 }
                    if (rawBands.isNotBlank()) {
                        val parts = rawBands.split(",")
                        for (i in 0 until minOf(parts.size, bandsList.size)) {
                            bandsList[i] = parts[i].trim().toDoubleOrNull() ?: 0.0
                        }
                    }
                    val bassPunch = if (useV3) {
                        prefs.getFloat("v3_bassPunch", 0f).toDouble()
                    } else {
                        prefs.getFloat("v2_subHarmonics", 0f).toDouble()
                    }
                    result.success(
                        mapOf(
                            "enabled" to prefs.getBoolean(if (useV3) "v3_enabled" else "v2_enabled", false),
                            "bandsDb" to bandsList,
                            "bassPunch" to bassPunch,
                            "subHarmonics" to bassPunch,
                            "vocalClarity" to (if (useV3) prefs.getFloat("v3_vocalClarity", 0f).toDouble() else 0.0),
                            "soundstage" to (if (useV3) prefs.getFloat("v3_soundstage", 0f).toDouble() else 0.0),
                            "preampDb" to prefs.getFloat(if (useV3) "v3_preampDb" else "v2_preampDb", 0f).toDouble(),
                            "subsonicFilter" to prefs.getBoolean(if (useV3) "v3_subsonicFilter" else "v2_subsonicFilter", true)
                        )
                    )
                }
                "setBeatSync" -> {
                    val hapticEnabled = call.argument<Boolean>("hapticEnabled") ?: false
                    val flashlightEnabled = call.argument<Boolean>("flashlightEnabled") ?: false
                    val hapticIntensity = (call.argument<Number>("hapticIntensity")?.toDouble() ?: 0.75)
                        .coerceIn(0.15, 1.0)
                    val flashlightIntensity = (call.argument<Number>("flashlightIntensity")?.toDouble() ?: 0.80)
                        .coerceIn(0.15, 1.0)
                    val syncDelayMs = (call.argument<Number>("syncDelayMs")?.toInt() ?: 0)
                        .coerceIn(-200, 200)
                    val rawMode = call.argument<String>("syncMode") ?: MusicBeatSyncController.SYNC_MODE_MELODY
                    val syncMode = MusicBeatSyncController.normalizeSyncMode(rawMode)

                    getSharedPreferences(BytexMediaSessionService.DSP_PREFS, Context.MODE_PRIVATE)
                        .edit()
                        .putBoolean("bs_haptic", hapticEnabled)
                        .putBoolean("bs_flashlight", flashlightEnabled)
                        .putFloat("bs_hapticIntensity", hapticIntensity.toFloat())
                        .putFloat("bs_flashlightIntensity", flashlightIntensity.toFloat())
                        .putInt("bs_v2_syncOffsetMs", syncDelayMs)
                        .putString("bs_syncMode", syncMode)
                        .apply()

                    BytexMediaSessionService.instance?.applyBeatSyncSettings(
                        hapticEnabled,
                        flashlightEnabled,
                        hapticIntensity,
                        flashlightIntensity,
                        syncDelayMs,
                        syncMode
                    )
                    result.success(true)
                }
                "getBeatSync" -> {
                    val prefs = getSharedPreferences(BytexMediaSessionService.DSP_PREFS, Context.MODE_PRIVATE)
                    result.success(
                        mapOf(
                            "hapticEnabled" to prefs.getBoolean("bs_haptic", false),
                            "flashlightEnabled" to prefs.getBoolean("bs_flashlight", false),
                            "hapticIntensity" to prefs.getFloat("bs_hapticIntensity", 0.75f).toDouble(),
                            "flashlightIntensity" to prefs.getFloat("bs_flashlightIntensity", 0.80f).toDouble(),
                            "syncDelayMs" to prefs.getInt("bs_v2_syncOffsetMs", 0),
                            "syncMode" to (prefs.getString("bs_syncMode", MusicBeatSyncController.SYNC_MODE_MELODY)
                                ?: MusicBeatSyncController.SYNC_MODE_MELODY)
                        )
                    )
                }
                "getBeatSyncCapabilities" -> {
                    result.success(MusicBeatSyncController.queryCapabilities(applicationContext))
                }
                "openHyperOsPermissionSettings" -> {
                    try {
                        val miuiIntent = Intent("miui.intent.action.APP_NOTIFICATION_SETTINGS").apply {
                            putExtra("app_package", packageName)
                            putExtra("package", packageName)
                            putExtra("extra_package_uid", applicationInfo.uid)
                            flags = Intent.FLAG_ACTIVITY_NEW_TASK
                        }
                        try {
                            startActivity(miuiIntent)
                            result.success(true)
                        } catch (_: Exception) {
                            val intent = Intent(android.provider.Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                                putExtra(android.provider.Settings.EXTRA_APP_PACKAGE, packageName)
                                flags = Intent.FLAG_ACTIVITY_NEW_TASK
                            }
                            startActivity(intent)
                            result.success(true)
                        }
                    } catch (e: Exception) {
                        result.error("SETTINGS_ERROR", e.localizedMessage, null)
                    }
                }
                "installApk" -> {
                    val filePath = call.argument<String>("filePath") ?: ""
                    if (filePath.isNotEmpty()) {
                        installApk(filePath)
                        result.success(true)
                    } else {
                        result.error("INVALID_PATH", "File path is empty", null)
                    }
                }
                "prepareDowngrade" -> {
                    val filePath = call.argument<String>("filePath") ?: ""
                    val versionName = call.argument<String>("versionName") ?: "old"
                    if (filePath.isNotEmpty()) {
                        prepareDowngrade(filePath, versionName)
                        result.success(true)
                    } else {
                        result.error("INVALID_PATH", "File path is empty", null)
                    }
                }
                "openFileExternal" -> {
                    val filePath = call.argument<String>("filePath") ?: ""
                    val mimeType = call.argument<String>("mimeType") ?: "*/*"
                    if (filePath.isNotEmpty()) {
                        val opened = openFileExternal(filePath, mimeType)
                        result.success(opened)
                    } else {
                        result.error("INVALID_PATH", "File path is empty", null)
                    }
                }
                "showSystemIncomingCall" -> {
                    val callId = call.argument<String>("callId") ?: ""
                    val callerId = call.argument<String>("callerId") ?: ""
                    val callerName = call.argument<String>("callerName") ?: "CloudeX Caller"
                    val isVideo = call.argument<Boolean>("isVideo") ?: false
                    if (callId.isNotEmpty()) {
                        CloudexCallAndChatNotifier.showSystemIncomingCall(
                            context = applicationContext,
                            callId = callId,
                            callerId = callerId,
                            callerName = callerName,
                            isVideo = isVideo
                        )
                    }
                    result.success(true)
                }
                "dismissSystemIncomingCall" -> {
                    CloudexCallAndChatNotifier.dismissSystemIncomingCall(applicationContext)
                    result.success(true)
                }
                "showNativeChatNotification" -> {
                    val senderName = call.argument<String>("senderName") ?: "CloudeX"
                    val body = call.argument<String>("body") ?: ""
                    val threadId = call.argument<String>("threadId") ?: "chat"
                    val senderAvatarUrl = call.argument<String>("senderAvatarUrl") ?: ""
                    CloudexCallAndChatNotifier.showChatNotification(
                        context = applicationContext,
                        senderName = senderName,
                        messageBody = body,
                        threadId = threadId,
                        senderAvatarUrl = senderAvatarUrl
                    )
                    result.success(true)
                }
                "startScreenShareService" -> {
                    // Android 14-17 forbids starting FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION
                    // before the user grants createScreenCaptureIntent(). We arm a flag here
                    // and start the service in onActivityResult() RIGHT BEFORE super.onActivityResult().
                    pendingScreenShareFgs = true
                    result.success(true)
                }
                "stopScreenShareService" -> {
                    pendingScreenShareFgs = false
                    try {
                        CloudexScreenShareService.stop(applicationContext)
                    } catch (_: Exception) {}
                    result.success(true)
                }
                "sendFirebasePhoneOtp" -> {
                    val rawPhone = call.argument<String>("phoneNumber")?.trim().orEmpty()
                    if (rawPhone.length < 8) {
                        result.success(mapOf("ok" to false, "error" to "Enter a valid phone number with country code (e.g. +60123456789)."))
                        return
                    }
                    try {
                        if (com.google.firebase.FirebaseApp.getApps(applicationContext).isEmpty()) {
                            com.google.firebase.FirebaseApp.initializeApp(applicationContext)
                        }
                        val auth = com.google.firebase.auth.FirebaseAuth.getInstance()
                        var replied = false
                        val callbacks = object : com.google.firebase.auth.PhoneAuthProvider.OnVerificationStateChangedCallbacks() {
                            override fun onVerificationCompleted(credential: com.google.firebase.auth.PhoneAuthCredential) {
                                auth.signInWithCredential(credential).addOnCompleteListener { task ->
                                    if (!replied) {
                                        replied = true
                                        if (task.isSuccessful) {
                                            val user = task.result?.user
                                            user?.getIdToken(false)?.addOnCompleteListener { tokTask ->
                                                val idTok = if (tokTask.isSuccessful) tokTask.result?.token ?: "" else ""
                                                result.success(mapOf(
                                                    "ok" to true,
                                                    "autoVerified" to true,
                                                    "delivery" to "firebase_sms",
                                                    "idToken" to idTok,
                                                    "uid" to (user.uid),
                                                    "phoneNumber" to (user.phoneNumber ?: rawPhone),
                                                    "message" to "Phone number verified automatically via SMS."
                                                ))
                                            } ?: result.success(mapOf(
                                                "ok" to true,
                                                "autoVerified" to true,
                                                "delivery" to "firebase_sms",
                                                "phoneNumber" to rawPhone,
                                                "message" to "Phone number verified automatically via SMS."
                                            ))
                                        } else {
                                            result.success(mapOf(
                                                "ok" to false,
                                                "error" to (task.exception?.localizedMessage ?: "Auto verification failed.")
                                            ))
                                        }
                                    }
                                }
                            }

                            override fun onVerificationFailed(e: com.google.firebase.FirebaseException) {
                                if (!replied) {
                                    replied = true
                                    result.success(mapOf(
                                        "ok" to false,
                                        "error" to (e.localizedMessage ?: "Firebase SMS OTP failed. Make sure Phone Sign-In is enabled in Firebase Console.")
                                    ))
                                }
                            }

                            override fun onCodeSent(
                                verificationId: String,
                                token: com.google.firebase.auth.PhoneAuthProvider.ForceResendingToken
                            ) {
                                lastFirebasePhoneVerificationId = verificationId
                                if (!replied) {
                                    replied = true
                                    result.success(mapOf(
                                        "ok" to true,
                                        "delivery" to "firebase_sms",
                                        "verificationId" to verificationId,
                                        "expiresInSeconds" to 60,
                                        "message" to "Real SMS verification code sent to $rawPhone"
                                    ))
                                }
                            }
                        }
                        val options = com.google.firebase.auth.PhoneAuthOptions.newBuilder(auth)
                            .setPhoneNumber(rawPhone)
                            .setTimeout(60L, java.util.concurrent.TimeUnit.SECONDS)
                            .setActivity(this)
                            .setCallbacks(callbacks)
                            .build()
                        com.google.firebase.auth.PhoneAuthProvider.verifyPhoneNumber(options)
                    } catch (e: Exception) {
                        result.success(mapOf("ok" to false, "error" to (e.localizedMessage ?: "Could not start Firebase Phone Auth.")))
                    }
                }
                "verifyFirebasePhoneOtp" -> {
                    val smsCode = call.argument<String>("otpCode")?.trim().orEmpty()
                    val vid = call.argument<String>("verificationId")?.trim().orEmpty()
                        .ifEmpty { lastFirebasePhoneVerificationId }
                    if (vid.isEmpty() || smsCode.length != 6) {
                        result.success(mapOf("ok" to false, "error" to "Please request a new 6-digit SMS code first."))
                        return
                    }
                    try {
                        val auth = com.google.firebase.auth.FirebaseAuth.getInstance()
                        val credential = com.google.firebase.auth.PhoneAuthProvider.getCredential(vid, smsCode)
                        auth.signInWithCredential(credential).addOnCompleteListener { task ->
                            if (task.isSuccessful) {
                                val user = task.result?.user
                                user?.getIdToken(false)?.addOnCompleteListener { tokTask ->
                                    val idTok = if (tokTask.isSuccessful) tokTask.result?.token ?: "" else ""
                                    result.success(mapOf(
                                        "ok" to true,
                                        "idToken" to idTok,
                                        "uid" to (user.uid),
                                        "phoneNumber" to (user.phoneNumber ?: "")
                                    ))
                                } ?: result.success(mapOf("ok" to true, "uid" to (user?.uid ?: "")))
                            } else {
                                result.success(mapOf(
                                    "ok" to false,
                                    "error" to (task.exception?.localizedMessage ?: "Invalid 6-digit SMS verification code.")
                                ))
                            }
                        }
                    } catch (e: Exception) {
                        result.success(mapOf("ok" to false, "error" to (e.localizedMessage ?: "Verification failed.")))
                    }
                }
                "captureMediaWithCamera" -> {
                    val mode = call.argument<String>("mode") ?: "photo" // photo | video | video_note
                    try {
                        val ext = if (mode == "photo") "jpg" else "mp4"
                        val outFile = File(cacheDir, "cloudex_cam_${System.currentTimeMillis()}.$ext")
                        val uri = androidx.core.content.FileProvider.getUriForFile(
                            this,
                            "${applicationContext.packageName}.fileprovider",
                            outFile
                        )
                        pendingCameraResult = result
                        pendingCameraOutputFile = outFile
                        val action = if (mode == "photo") {
                            android.provider.MediaStore.ACTION_IMAGE_CAPTURE
                        } else {
                            android.provider.MediaStore.ACTION_VIDEO_CAPTURE
                        }
                        val capIntent = Intent(action).apply {
                            putExtra(android.provider.MediaStore.EXTRA_OUTPUT, uri)
                            addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION or Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            if (mode == "video_note") {
                                putExtra(android.provider.MediaStore.EXTRA_DURATION_LIMIT, 60)
                                putExtra(android.provider.MediaStore.EXTRA_VIDEO_QUALITY, 1)
                            }
                        }
                        @Suppress("DEPRECATION")
                        startActivityForResult(capIntent, CAMERA_CAPTURE_REQUEST_CODE)
                    } catch (e: Exception) {
                        pendingCameraResult = null
                        pendingCameraOutputFile = null
                        result.error("CAMERA_ERROR", e.localizedMessage ?: e.toString(), null)
                    }
                }
                "getCurrentDeviceLocation" -> {
                    try {
                        val lm = getSystemService(Context.LOCATION_SERVICE) as? android.location.LocationManager
                        val fineOk = androidx.core.content.ContextCompat.checkSelfPermission(
                            this, android.Manifest.permission.ACCESS_FINE_LOCATION
                        ) == android.content.pm.PackageManager.PERMISSION_GRANTED
                        val coarseOk = androidx.core.content.ContextCompat.checkSelfPermission(
                            this, android.Manifest.permission.ACCESS_COARSE_LOCATION
                        ) == android.content.pm.PackageManager.PERMISSION_GRANTED
                        if (lm == null || (!fineOk && !coarseOk)) {
                            result.success(null)
                        } else {
                            @Suppress("MissingPermission")
                            val loc = lm.getLastKnownLocation(android.location.LocationManager.GPS_PROVIDER)
                                ?: lm.getLastKnownLocation(android.location.LocationManager.NETWORK_PROVIDER)
                            if (loc != null) {
                                result.success(mapOf("lat" to loc.latitude, "lng" to loc.longitude))
                            } else {
                                result.success(null)
                            }
                        }
                    } catch (_: Exception) {
                        result.success(null)
                    }
                }
                "pdfGetPageCount" -> {
                    val filePath = call.argument<String>("filePath") ?: ""
                    if (filePath.isEmpty()) {
                        result.error("INVALID_PATH", "PDF path is empty", null)
                    } else Thread {
                        try {
                            val file = java.io.File(filePath)
                            val pfd = android.os.ParcelFileDescriptor.open(
                                file,
                                android.os.ParcelFileDescriptor.MODE_READ_ONLY
                            )
                            pfd.use {
                                android.graphics.pdf.PdfRenderer(it).use { renderer ->
                                    val count = renderer.pageCount
                                    runOnUiThread { result.success(count) }
                                }
                            }
                        } catch (e: Exception) {
                            runOnUiThread {
                                result.error("PDF_ERROR", e.localizedMessage ?: e.toString(), null)
                            }
                        }
                    }.start()
                }
                "pdfRenderPage" -> {
                    val filePath = call.argument<String>("filePath") ?: ""
                    val pageIndex = call.argument<Int>("pageIndex") ?: 0
                    val targetWidth = (call.argument<Int>("width") ?: 1080).coerceIn(320, 2200)
                    if (filePath.isEmpty()) {
                        result.error("INVALID_PATH", "PDF path is empty", null)
                    } else Thread {
                        try {
                            val file = java.io.File(filePath)
                            val pfd = android.os.ParcelFileDescriptor.open(
                                file,
                                android.os.ParcelFileDescriptor.MODE_READ_ONLY
                            )
                            pfd.use {
                                android.graphics.pdf.PdfRenderer(it).use { renderer ->
                                    if (pageIndex < 0 || pageIndex >= renderer.pageCount) {
                                        throw IndexOutOfBoundsException("Invalid PDF page index $pageIndex")
                                    }
                                    renderer.openPage(pageIndex).use { page ->
                                        val scale = targetWidth.toFloat() / page.width.coerceAtLeast(1).toFloat()
                                        val height = (page.height * scale).toInt().coerceAtLeast(1)
                                        val bmp = android.graphics.Bitmap.createBitmap(
                                            targetWidth,
                                            height,
                                            android.graphics.Bitmap.Config.ARGB_8888
                                        )
                                        bmp.eraseColor(android.graphics.Color.WHITE)
                                        page.render(
                                            bmp,
                                            null,
                                            null,
                                            android.graphics.pdf.PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY
                                        )
                                        val baos = java.io.ByteArrayOutputStream()
                                        bmp.compress(android.graphics.Bitmap.CompressFormat.PNG, 92, baos)
                                        bmp.recycle()
                                        val bytes = baos.toByteArray()
                                        runOnUiThread { result.success(bytes) }
                                    }
                                }
                            }
                        } catch (e: Exception) {
                            runOnUiThread {
                                result.error("PDF_RENDER_ERROR", e.localizedMessage ?: e.toString(), null)
                            }
                        }
                    }.start()
                }
                "processImageForVision" -> {
                    val filePath = call.argument<String>("filePath") ?: ""
                    val maxDim = (call.argument<Int>("maxDim") ?: 1280).coerceIn(256, 2048)
                    val quality = (call.argument<Int>("quality") ?: 82).coerceIn(40, 96)
                    if (filePath.isEmpty()) {
                        result.error("INVALID_PATH", "Image file path is empty", null)
                    } else Thread {
                        try {
                            val srcFile = java.io.File(filePath)
                            if (!srcFile.exists() || !srcFile.canRead() || srcFile.length() == 0L) {
                                throw IllegalArgumentException("Image file missing or unreadable")
                            }
                            val origBytesCount = srcFile.length()

                            val decodedBmp: android.graphics.Bitmap = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                                val src = android.graphics.ImageDecoder.createSource(srcFile)
                                android.graphics.ImageDecoder.decodeBitmap(src) { decoder, info, _ ->
                                    decoder.allocator = android.graphics.ImageDecoder.ALLOCATOR_SOFTWARE
                                    val w = info.size.width
                                    val h = info.size.height
                                    val longest = maxOf(w, h)
                                    if (longest > maxDim) {
                                        val scale = maxDim.toFloat() / longest.toFloat()
                                        decoder.setTargetSize(
                                            maxOf(1, (w * scale).toInt()),
                                            maxOf(1, (h * scale).toInt())
                                        )
                                    }
                                }
                            } else {
                                val bounds = android.graphics.BitmapFactory.Options().apply { inJustDecodeBounds = true }
                                android.graphics.BitmapFactory.decodeFile(srcFile.absolutePath, bounds)
                                if (bounds.outWidth <= 0 || bounds.outHeight <= 0) {
                                    throw IllegalArgumentException("Corrupted or invalid image file")
                                }
                                var sample = 1
                                val longest = maxOf(bounds.outWidth, bounds.outHeight)
                                while (longest / sample > maxDim * 2) {
                                    sample *= 2
                                }
                                val opts = android.graphics.BitmapFactory.Options().apply { inSampleSize = sample }
                                android.graphics.BitmapFactory.decodeFile(srcFile.absolutePath, opts)
                                    ?: throw IllegalArgumentException("Failed to decode image")
                            }

                            val origW = decodedBmp.width
                            val origH = decodedBmp.height
                            val longestNow = maxOf(origW, origH)
                            val finalBmp = if (longestNow > maxDim) {
                                val scale = maxDim.toFloat() / longestNow.toFloat()
                                val nw = maxOf(1, (origW * scale).toInt())
                                val nh = maxOf(1, (origH * scale).toInt())
                                android.graphics.Bitmap.createScaledBitmap(decodedBmp, nw, nh, true)
                            } else {
                                decodedBmp
                            }

                            val baos = java.io.ByteArrayOutputStream()
                            finalBmp.compress(android.graphics.Bitmap.CompressFormat.JPEG, quality, baos)
                            val outBytes = baos.toByteArray()
                            val finalW = finalBmp.width
                            val finalH = finalBmp.height
                            if (finalBmp != decodedBmp) finalBmp.recycle()
                            decodedBmp.recycle()

                            val shaHex = java.security.MessageDigest.getInstance("SHA-256")
                                .digest(outBytes)
                                .joinToString("") { "%02x".format(it) }
                            val b64 = android.util.Base64.encodeToString(outBytes, android.util.Base64.NO_WRAP)

                            runOnUiThread {
                                result.success(mapOf(
                                    "base64" to b64,
                                    "mimeType" to "image/jpeg",
                                    "width" to finalW,
                                    "height" to finalH,
                                    "originalWidth" to origW,
                                    "originalHeight" to origH,
                                    "originalBytes" to origBytesCount,
                                    "processedBytes" to outBytes.size,
                                    "sha256" to shaHex
                                ))
                            }
                        } catch (e: Exception) {
                            runOnUiThread {
                                result.error("IMAGE_PROCESS_ERROR", e.localizedMessage ?: e.toString(), null)
                            }
                        }
                    }.start()
                }
                "getFcmToken" -> {
                    try {
                        if (com.google.firebase.FirebaseApp.getApps(applicationContext).isEmpty()) {
                            com.google.firebase.FirebaseApp.initializeApp(applicationContext)
                        }
                        com.google.firebase.messaging.FirebaseMessaging.getInstance()
                            .subscribeToTopic(CloudexFcmService.OTA_TOPIC)
                        com.google.firebase.messaging.FirebaseMessaging.getInstance().token
                            .addOnSuccessListener { token ->
                                if (!token.isNullOrBlank()) {
                                    getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                                        .edit()
                                        .putString("cloudex_fcm_token", token)
                                        .apply()
                                    CloudexFcmService.syncTokenToGatewayAsync(applicationContext, token)
                                }
                                result.success(token)
                            }
                            .addOnFailureListener {
                                val fallback = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                                    .getString("cloudex_fcm_token", null)
                                result.success(fallback)
                            }
                    } catch (e: Exception) {
                        val fallback = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                            .getString("cloudex_fcm_token", null)
                        result.success(fallback)
                    }
                }
                "getAppVersion" -> {
                    try {
                        val pInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                            packageManager.getPackageInfo(packageName, android.content.pm.PackageManager.PackageInfoFlags.of(0))
                        } else {
                            @Suppress("DEPRECATION")
                            packageManager.getPackageInfo(packageName, 0)
                        }
                        val vCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                            pInfo.longVersionCode.toInt()
                        } else {
                            @Suppress("DEPRECATION")
                            pInfo.versionCode
                        }
                        result.success(mapOf(
                            "versionName" to (pInfo.versionName ?: "1.0.4"),
                            "versionCode" to vCode
                        ))
                    } catch (e: Exception) {
                        result.error("VERSION_ERROR", e.localizedMessage, null)
                    }
                }
                "getInstalledApkInfo" -> {
                    Thread {
                        try {
                            val srcPath = applicationInfo.sourceDir
                            val srcFile = java.io.File(srcPath)
                            if (!srcFile.exists() || !srcFile.canRead()) {
                                runOnUiThread {
                                    result.error("APK_UNREADABLE", "Installed APK cannot be read", null)
                                }
                                return@Thread
                            }
                            val digest = java.security.MessageDigest.getInstance("SHA-256")
                            val buf = ByteArray(65536)
                            java.io.FileInputStream(srcFile).use { fis ->
                                while (true) {
                                    val n = fis.read(buf)
                                    if (n <= 0) break
                                    digest.update(buf, 0, n)
                                }
                            }
                            val shaHex = digest.digest().joinToString("") { "%02x".format(it) }
                            runOnUiThread {
                                result.success(mapOf(
                                    "apkPath" to srcPath,
                                    "sha256" to shaHex,
                                    "size" to srcFile.length()
                                ))
                            }
                        } catch (e: Exception) {
                            runOnUiThread {
                                result.error("APK_INFO_ERROR", e.localizedMessage ?: e.toString(), null)
                            }
                        }
                    }.start()
                }
                "applyApkDeltaPatch" -> {
                    val patchPath = call.argument<String>("patchPath") ?: ""
                    val outputPath = call.argument<String>("outputPath") ?: ""
                    val baseApkPath = call.argument<String>("baseApkPath")?.takeIf { it.isNotEmpty() }
                        ?: applicationInfo.sourceDir
                    val expectedSha256 = call.argument<String>("expectedSha256")?.trim()?.lowercase() ?: ""
                    if (patchPath.isEmpty() || outputPath.isEmpty()) {
                        result.error("INVALID_ARGS", "patchPath and outputPath are required", null)
                    } else Thread {
                        val outFile = java.io.File(outputPath)
                        try {
                            val baseFile = java.io.File(baseApkPath)
                            val patchFile = java.io.File(patchPath)
                            if (!baseFile.exists() || !patchFile.exists()) {
                                throw java.io.FileNotFoundException("Base APK or delta patch file missing")
                            }
                            if (outFile.exists()) outFile.delete()

                            val digest = java.security.MessageDigest.getInstance("SHA-256")
                            val copyBuf = ByteArray(65536)
                            var totalWritten = 0L
                            var expectedSize = 0L

                            java.io.RandomAccessFile(baseFile, "r").use { baseRaf ->
                                java.io.DataInputStream(
                                    java.util.zip.GZIPInputStream(
                                        java.io.BufferedInputStream(java.io.FileInputStream(patchFile), 65536)
                                    )
                                ).use { dis ->
                                    val magic = ByteArray(8)
                                    dis.readFully(magic)
                                    if (String(magic, Charsets.US_ASCII) != "CDXDLTA1") {
                                        throw IllegalArgumentException("Invalid CDXDELTA header")
                                    }
                                    expectedSize = dis.readInt().toLong() and 0xFFFFFFFFL

                                    java.io.BufferedOutputStream(java.io.FileOutputStream(outFile), 65536).use { bos ->
                                        var sawEof = false
                                        while (true) {
                                            val op = dis.read()
                                            if (op < 0) break
                                            when (op) {
                                                0x00 -> {
                                                    sawEof = true
                                                    break
                                                }
                                                0x01 -> { // OP_COPY
                                                    val oldOffset = dis.readInt().toLong() and 0xFFFFFFFFL
                                                    var remaining = dis.readInt().toLong() and 0xFFFFFFFFL
                                                    baseRaf.seek(oldOffset)
                                                    while (remaining > 0L) {
                                                        val toRead = minOf(remaining, copyBuf.size.toLong()).toInt()
                                                        baseRaf.readFully(copyBuf, 0, toRead)
                                                        bos.write(copyBuf, 0, toRead)
                                                        digest.update(copyBuf, 0, toRead)
                                                        remaining -= toRead
                                                        totalWritten += toRead
                                                    }
                                                }
                                                0x02 -> { // OP_INSERT
                                                    var remaining = dis.readInt().toLong() and 0xFFFFFFFFL
                                                    while (remaining > 0L) {
                                                        val toRead = minOf(remaining, copyBuf.size.toLong()).toInt()
                                                        dis.readFully(copyBuf, 0, toRead)
                                                        bos.write(copyBuf, 0, toRead)
                                                        digest.update(copyBuf, 0, toRead)
                                                        remaining -= toRead
                                                        totalWritten += toRead
                                                    }
                                                }
                                                else -> throw IllegalArgumentException("Unknown CDXDELTA opcode: $op")
                                            }
                                        }
                                        if (!sawEof) {
                                            throw IllegalArgumentException("CDXDELTA stream missing EOF marker")
                                        }
                                        bos.flush()
                                    }
                                }
                            }

                            if (totalWritten != expectedSize) {
                                throw IllegalStateException("Reconstructed APK size mismatch: $totalWritten != $expectedSize")
                            }
                            val actualSha = digest.digest().joinToString("") { "%02x".format(it) }
                            if (expectedSha256.isNotEmpty() && actualSha != expectedSha256) {
                                throw SecurityException("Reconstructed APK SHA-256 mismatch")
                            }

                            runOnUiThread {
                                result.success(mapOf(
                                    "outputPath" to outFile.absolutePath,
                                    "sha256" to actualSha,
                                    "size" to totalWritten
                                ))
                            }
                        } catch (e: Exception) {
                            try { if (outFile.exists()) outFile.delete() } catch (_: Exception) {}
                            runOnUiThread {
                                result.error("DELTA_PATCH_ERROR", e.localizedMessage ?: e.toString(), null)
                            }
                        }
                    }.start()
                }
                "pickGoogleAccount" -> {
                    try {
                        pendingGooglePickResult = result
                        val intent = android.accounts.AccountManager.newChooseAccountIntent(
                            null,
                            null,
                            arrayOf("com.google"),
                            null,
                            null,
                            null,
                            null
                        )
                        @Suppress("DEPRECATION")
                        startActivityForResult(intent, GOOGLE_PICK_REQUEST_CODE)
                    } catch (e: Exception) {
                        pendingGooglePickResult = null
                        result.error("GOOGLE_PICK_ERROR", e.localizedMessage, null)
                    }
                }
                "openExternalUrl" -> {
                    val url = call.argument<String>("url") ?: ""
                    if (url.isNotEmpty()) {
                        val intent = Intent(Intent.ACTION_VIEW, android.net.Uri.parse(url)).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(intent)
                        result.success(true)
                    } else {
                        result.success(false)
                    }
                }
                "requestCallPermissions" -> {
                    val needVideo = call.argument<Boolean>("video") ?: false
                    val wanted = mutableListOf(android.Manifest.permission.RECORD_AUDIO)
                    if (needVideo) {
                        wanted.add(android.Manifest.permission.CAMERA)
                    }
                    val missing = wanted.filter {
                        androidx.core.content.ContextCompat.checkSelfPermission(
                            this,
                            it
                        ) != android.content.pm.PackageManager.PERMISSION_GRANTED
                    }
                    if (missing.isEmpty()) {
                        result.success(true)
                    } else {
                        pendingPermissionResult?.success(false)
                        pendingPermissionResult = result
                        androidx.core.app.ActivityCompat.requestPermissions(
                            this,
                            missing.toTypedArray(),
                            CALL_PERMS_REQUEST_CODE
                        )
                    }
                }
                "startVoiceRecord" -> {
                    val granted = androidx.core.content.ContextCompat.checkSelfPermission(
                        this,
                        android.Manifest.permission.RECORD_AUDIO
                    ) == android.content.pm.PackageManager.PERMISSION_GRANTED
                    if (!granted) {
                        result.success(mapOf("ok" to false, "needsPermission" to true))
                        return
                    }
                    releaseVoiceRecorder(deleteFile = true)
                    val dir = File(cacheDir, "voice_notes").apply { mkdirs() }
                    val outFile = File(dir, "vn_${System.currentTimeMillis()}.m4a")
                    val recorder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                        MediaRecorder(this)
                    } else {
                        @Suppress("DEPRECATION")
                        MediaRecorder()
                    }
                    recorder.apply {
                        setAudioSource(MediaRecorder.AudioSource.MIC)
                        setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
                        setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
                        setAudioSamplingRate(44100)
                        setAudioEncodingBitRate(64000)
                        setOutputFile(outFile.absolutePath)
                        prepare()
                        start()
                    }
                    voiceRecorder = recorder
                    voiceRecordPath = outFile.absolutePath
                    voiceRecordStartedAt = System.currentTimeMillis()
                    result.success(mapOf("ok" to true, "path" to outFile.absolutePath))
                }
                "stopVoiceRecord" -> {
                    val path = voiceRecordPath
                    val durationMs = (System.currentTimeMillis() - voiceRecordStartedAt).coerceAtLeast(0L)
                    var stoppedCleanly = false
                    try {
                        voiceRecorder?.stop()
                        stoppedCleanly = true
                    } catch (_: Exception) {
                        stoppedCleanly = false
                    }
                    releaseVoiceRecorder(deleteFile = false)
                    val outFile = if (path != null) File(path) else null
                    if (stoppedCleanly && outFile != null && outFile.exists() && outFile.length() > 512 && durationMs >= 350L) {
                        result.success(mapOf(
                            "ok" to true,
                            "path" to outFile.absolutePath,
                            "durationMs" to durationMs,
                            "sizeBytes" to outFile.length()
                        ))
                    } else {
                        try { outFile?.delete() } catch (_: Exception) {}
                        result.success(mapOf("ok" to false, "tooShort" to true))
                    }
                }
                "cancelVoiceRecord" -> {
                    releaseVoiceRecorder(deleteFile = true)
                    result.success(true)
                }
                "getVoiceAmplitude" -> {
                    val amp = try {
                        voiceRecorder?.maxAmplitude ?: 0
                    } catch (_: Exception) {
                        0
                    }
                    result.success((amp / 32767.0).coerceIn(0.0, 1.0))
                }
                "preprocessAudioForAiLyrics" -> {
                    val inputPath = call.argument<String>("inputPath") ?: ""
                    val chunkDurationSec = call.argument<Number>("chunkDurationSec")?.toDouble() ?: 28.0
                    val overlapSec = call.argument<Number>("overlapSec")?.toDouble() ?: 2.0
                    val vocalIsolation = call.argument<Boolean>("vocalIsolation") ?: true
                    if (inputPath.isEmpty()) {
                        result.error("INVALID_PATH", "Audio input path is required", null)
                        return
                    }
                    Thread {
                        try {
                            val processed = AiVocalPreProcessor.processToVocalChunks(
                                context = applicationContext,
                                inputPath = inputPath,
                                chunkDurationSec = chunkDurationSec,
                                overlapSec = overlapSec,
                                vocalIsolation = vocalIsolation,
                            )
                            mainHandler.post { result.success(processed) }
                        } catch (e: Exception) {
                            mainHandler.post {
                                result.error(
                                    "VOCAL_EQ_ERROR",
                                    e.message ?: e.localizedMessage ?: "Vocal EQ failed",
                                    null
                                )
                            }
                        }
                    }.start()
                }
                "cleanupAiLyricsChunks" -> {
                    val sessionDir = call.argument<String>("sessionDir")
                    AiVocalPreProcessor.cleanupSession(applicationContext, sessionDir)
                    result.success(true)
                }
                "registerPhoneDiallerAccount" -> {
                    val label = call.argument<String>("label") ?: "CloudeX (Free)"
                    val virtualNumber = call.argument<String>("virtualNumber") ?: ""
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        result.success(CloudexTelecomConnectionService.registerCallingAccount(applicationContext, label, virtualNumber))
                    } else {
                        result.success(mapOf("supported" to false, "registered" to false))
                    }
                }
                "getPhoneDiallerStatus" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        result.success(CloudexTelecomConnectionService.getStatus(applicationContext))
                    } else {
                        result.success(mapOf("supported" to false, "registered" to false))
                    }
                }
                "openPhoneCallingAccounts" -> {
                    try {
                        val telecomIntent = Intent("android.telecom.action.CHANGE_PHONE_ACCOUNTS").apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(telecomIntent)
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }
                "saveVirtualNumberContact" -> {
                    val displayName = call.argument<String>("displayName") ?: "CloudeX Alias"
                    val virtualNumber = call.argument<String>("virtualNumber") ?: ""
                    val callUrl = call.argument<String>("callUrl") ?: ""
                    try {
                        val insertIntent = Intent(android.provider.ContactsContract.Intents.Insert.ACTION).apply {
                            type = android.provider.ContactsContract.RawContacts.CONTENT_TYPE
                            putExtra(android.provider.ContactsContract.Intents.Insert.NAME, "$displayName (CloudeX Free)")
                            if (virtualNumber.isNotBlank()) {
                                putExtra(android.provider.ContactsContract.Intents.Insert.PHONE, virtualNumber)
                            }
                            if (callUrl.isNotBlank()) {
                                putExtra(
                                    android.provider.ContactsContract.Intents.Insert.NOTES,
                                    "Free Internet Call (WebRTC): $callUrl"
                                )
                            }
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(insertIntent)
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }
                "reportNativeIncomingCall" -> {
                    val callId = call.argument<String>("callId") ?: ""
                    val callerName = call.argument<String>("callerName") ?: "CloudeX Caller"
                    val callerNumber = call.argument<String>("callerNumber") ?: "cloudex"
                    val isVideo = call.argument<Boolean>("isVideo") ?: false
                    val ok = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        CloudexTelecomConnectionService.reportIncomingCall(
                            applicationContext, callId, callerName, callerNumber, isVideo
                        )
                    } else false
                    result.success(ok)
                }
                "placeNativeOutgoingCall" -> {
                    val targetNumber = call.argument<String>("targetNumber") ?: ""
                    val displayName = call.argument<String>("displayName") ?: targetNumber
                    val isVideo = call.argument<Boolean>("isVideo") ?: false
                    val ok = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        CloudexTelecomConnectionService.placeOutgoingCall(
                            applicationContext, targetNumber, displayName, isVideo
                        )
                    } else false
                    result.success(ok)
                }
                "markNativeCallConnected" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        CloudexTelecomConnectionService.markActiveCallConnected()
                    }
                    result.success(true)
                }
                "markNativeCallDisconnected" -> {
                    val local = call.argument<Boolean>("local") ?: true
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        CloudexTelecomConnectionService.markCallDisconnected(local)
                    }
                    result.success(true)
                }
                "isIgnoringBatteryOptimizations" -> {
                    val pm = getSystemService(Context.POWER_SERVICE) as? android.os.PowerManager
                    result.success(pm?.isIgnoringBatteryOptimizations(packageName) == true)
                }
                "requestBatteryOptimizationExemption" -> {
                    try {
                        val pm = getSystemService(Context.POWER_SERVICE) as? android.os.PowerManager
                        if (pm?.isIgnoringBatteryOptimizations(packageName) == true) {
                            result.success(true)
                        } else {
                            val batIntent = Intent(
                                android.provider.Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
                                Uri.parse("package:$packageName")
                            ).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(batIntent)
                            result.success(true)
                        }
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }
                "openExternalUrl" -> {
                    val urlStr = call.argument<String>("url") ?: ""
                    try {
                        val intent = Intent(Intent.ACTION_VIEW, Uri.parse(urlStr)).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(intent)
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }
                "listDeviceGalleryMedia" -> {
                    val limit = call.argument<Number>("limit")?.toInt() ?: 240
                    val requestPerm = call.argument<Boolean>("requestPermission") ?: true
                    if (hasGalleryPermissions()) {
                        queryDeviceGalleryMediaAsync(limit, result)
                    } else if (requestPerm) {
                        pendingMediaPermResult = result
                        pendingMediaPermMode = "gallery"
                        pendingMediaPermLimit = limit
                        val perms = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                            arrayOf(
                                android.Manifest.permission.READ_MEDIA_IMAGES,
                                android.Manifest.permission.READ_MEDIA_VIDEO
                            )
                        } else {
                            arrayOf(android.Manifest.permission.READ_EXTERNAL_STORAGE)
                        }
                        androidx.core.app.ActivityCompat.requestPermissions(
                            this,
                            perms,
                            MEDIA_GALLERY_PERMS_REQUEST_CODE
                        )
                    } else {
                        result.success(mapOf("permissionDenied" to true, "items" to emptyList<Any>()))
                    }
                }
                "listDeviceAudioFiles" -> {
                    val limit = call.argument<Number>("limit")?.toInt() ?: 240
                    val requestPerm = call.argument<Boolean>("requestPermission") ?: true
                    if (hasAudioPermissions()) {
                        queryDeviceAudioFilesAsync(limit, result)
                    } else if (requestPerm) {
                        pendingMediaPermResult = result
                        pendingMediaPermMode = "audio"
                        pendingMediaPermLimit = limit
                        val perms = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                            arrayOf(android.Manifest.permission.READ_MEDIA_AUDIO)
                        } else {
                            arrayOf(android.Manifest.permission.READ_EXTERNAL_STORAGE)
                        }
                        androidx.core.app.ActivityCompat.requestPermissions(
                            this,
                            perms,
                            MEDIA_AUDIO_PERMS_REQUEST_CODE
                        )
                    } else {
                        result.success(mapOf("permissionDenied" to true, "items" to emptyList<Any>()))
                    }
                }
                "getMediaThumbnail" -> {
                    val uriStr = call.argument<String>("uri") ?: ""
                    val pathStr = call.argument<String>("path") ?: ""
                    val isVideo = call.argument<Boolean>("isVideo") ?: false
                    val sizePx = (call.argument<Number>("size")?.toInt() ?: 240).coerceIn(96, 512)
                    loadMediaThumbnailAsync(uriStr, pathStr, isVideo, sizePx, result)
                }
                "copyContentUriToCache" -> {
                    val uriStr = call.argument<String>("uri") ?: ""
                    val fileName = call.argument<String>("name") ?: "media_${System.currentTimeMillis()}"
                    copyContentUriToCacheAsync(uriStr, fileName, result)
                }
                "trimVideoClip" -> {
                    val sourcePath = call.argument<String>("sourcePath") ?: ""
                    val startMs = call.argument<Number>("startMs")?.toLong() ?: 0L
                    val endMs = call.argument<Number>("endMs")?.toLong() ?: 0L
                    trimVideoClipAsync(sourcePath, startMs, endMs, result)
                }
                "muxVideoAndAudio" -> {
                    val videoPath = call.argument<String>("videoPath") ?: ""
                    val audioPath = call.argument<String>("audioPath") ?: ""
                    val outputPath = call.argument<String>("outputPath") ?: ""
                    muxVideoAndAudioAsync(videoPath, audioPath, outputPath, result)
                }
                "setCloudSyncNotification" -> {
                    val active = call.argument<Boolean>("active") ?: false
                    val title = call.argument<String>("title") ?: "CloudeX Cloud Sync"
                    val body = call.argument<String>("body") ?: "Syncing file changes in background…"
                    try {
                        val svcIntent = Intent(this, CloudSyncForegroundService::class.java).apply {
                            action = if (active) {
                                CloudSyncForegroundService.ACTION_START_OR_UPDATE
                            } else {
                                CloudSyncForegroundService.ACTION_STOP
                            }
                            putExtra(CloudSyncForegroundService.EXTRA_TITLE, title)
                            putExtra(CloudSyncForegroundService.EXTRA_BODY, body)
                        }
                        if (active) {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                startForegroundService(svcIntent)
                            } else {
                                startService(svcIntent)
                            }
                        } else {
                            stopService(svcIntent)
                            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as android.app.NotificationManager
                            nm.cancel(CloudSyncForegroundService.NOTIFICATION_ID)
                        }
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }
                "downloadWithSystemManager" -> {
                    downloadWithSystemManager(call, result)
                }
                "saveToPublicDownloads" -> {
                    saveToPublicDownloads(call, result)
                }
                "forgetSystemDownload" -> {
                    forgetSystemDownload(call, result)
                }
                else -> result.notImplemented()
            }
        } catch (e: Exception) {
            result.error("NATIVE_ERROR", e.localizedMessage, null)
        }
    }

    /** Android owns the HTTP transfer so it can survive Flutter activity/process teardown. */
    private fun downloadWithSystemManager(call: MethodCall, result: MethodChannel.Result) {
        val transferKey = call.argument<String>("transferKey")?.takeIf { it.isNotBlank() }
            ?: return result.error("BAD_ARGS", "Missing transfer key", null)
        val url = call.argument<String>("url")?.takeIf { it.startsWith("https://") || it.startsWith("http://") }
            ?: return result.error("BAD_URL", "Invalid download URL", null)
        val requestedName = call.argument<String>("fileName") ?: "download.bin"
        val safeName = requestedName.replace(Regex("[^A-Za-z0-9._-]"), "_").take(100)
        val prefs = applicationContext.getSharedPreferences("cdx_system_downloads_v1", Context.MODE_PRIVATE)
        val idKey = "id_$transferKey"
        val manager = getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
        val root = getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS) ?: cacheDir
        val directory = File(root, "cloudex_background").apply { mkdirs() }
        val output = File(directory, "${transferKey.take(32)}_$safeName")

        var existingId = prefs.getLong(idKey, -1L)
        if (existingId >= 0L) {
            val existing = querySystemDownload(manager, existingId)
            if (existing != null) {
                val status = existing["status"] as String
                if (status == "complete" || status == "running" || status == "queued" || status == "paused") {
                    result.success(existing + mapOf("path" to output.absolutePath))
                    return
                }
                manager.remove(existingId)
                prefs.edit().remove(idKey).apply()
                if (output.exists()) output.delete()
                result.success(existing + mapOf("path" to output.absolutePath))
                return
            }
        }

        try {
            val request = DownloadManager.Request(Uri.parse(url))
                .setTitle(safeName)
                .setDescription("Downloading for CloudeX")
                .setAllowedOverMetered(true)
                .setAllowedOverRoaming(true)
                .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED)
                .setDestinationInExternalFilesDir(
                    applicationContext,
                    Environment.DIRECTORY_DOWNLOADS,
                    "cloudex_background/${transferKey.take(32)}_$safeName"
                )
            @Suppress("UNCHECKED_CAST")
            val headers = call.argument<Map<String, String>>("headers") ?: emptyMap()
            headers.forEach { (name, value) ->
                if (name.isNotBlank() && value.isNotBlank() && !name.equals("Range", true)) {
                    request.addRequestHeader(name, value)
                }
            }
            val downloadId = manager.enqueue(request)
            prefs.edit().putLong(idKey, downloadId).apply()
            val initial = querySystemDownload(manager, downloadId)
                ?: mapOf("status" to "queued", "received" to 0L, "total" to -1L)
            result.success(initial + mapOf("path" to output.absolutePath))
        } catch (e: Exception) {
            result.error("DOWNLOAD_MANAGER_ERROR", e.localizedMessage, null)
        }
    }

    private fun saveToPublicDownloads(call: MethodCall, result: MethodChannel.Result) {
        val url = call.argument<String>("url")?.takeIf { it.startsWith("https://") || it.startsWith("http://") }
            ?: return result.error("BAD_URL", "Invalid download URL", null)
        val requestedName = call.argument<String>("fileName") ?: "download.bin"
        val safeName = requestedName
            .replace(Regex("[\\\\/:*?\"<>|]"), "_")
            .trim()
            .ifBlank { "download.bin" }
            .take(120)
        val mimeType = call.argument<String>("mimeType")?.takeIf { it.isNotBlank() }
        val manager = getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager

        try {
            val publicDir = File(
                Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS),
                "CloudeX"
            )
            try { publicDir.mkdirs() } catch (_: Exception) {}

            val request = DownloadManager.Request(Uri.parse(url))
                .setTitle(safeName)
                .setDescription("Downloading to CloudeX Downloads")
                .setAllowedOverMetered(true)
                .setAllowedOverRoaming(true)
                .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED)
            if (mimeType != null) {
                request.setMimeType(mimeType)
            }

            var targetPath: String
            try {
                request.setDestinationInExternalPublicDir(
                    Environment.DIRECTORY_DOWNLOADS,
                    "CloudeX/$safeName"
                )
                targetPath = File(publicDir, safeName).absolutePath
            } catch (_: Exception) {
                val appRoot = getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS) ?: cacheDir
                val sub = File(appRoot, "CloudeX").apply { mkdirs() }
                request.setDestinationInExternalFilesDir(
                    applicationContext,
                    Environment.DIRECTORY_DOWNLOADS,
                    "CloudeX/$safeName"
                )
                targetPath = File(sub, safeName).absolutePath
            }

            @Suppress("UNCHECKED_CAST")
            val headers = call.argument<Map<String, String>>("headers") ?: emptyMap()
            headers.forEach { (name, value) ->
                if (name.isNotBlank() && value.isNotBlank() && !name.equals("Range", true)) {
                    request.addRequestHeader(name, value)
                }
            }

            val downloadId = manager.enqueue(request)
            result.success(mapOf(
                "ok" to true,
                "downloadId" to downloadId,
                "path" to targetPath,
                "fileName" to safeName
            ))
        } catch (e: Exception) {
            result.error("DOWNLOAD_MANAGER_ERROR", e.localizedMessage, null)
        }
    }

    private fun querySystemDownload(manager: DownloadManager, downloadId: Long): Map<String, Any>? {
        var cursor: Cursor? = null
        return try {
            cursor = manager.query(DownloadManager.Query().setFilterById(downloadId))
            if (cursor == null || !cursor.moveToFirst()) return null
            val statusValue = cursor.getInt(cursor.getColumnIndexOrThrow(DownloadManager.COLUMN_STATUS))
            val received = cursor.getLong(cursor.getColumnIndexOrThrow(DownloadManager.COLUMN_BYTES_DOWNLOADED_SO_FAR))
            val total = cursor.getLong(cursor.getColumnIndexOrThrow(DownloadManager.COLUMN_TOTAL_SIZE_BYTES))
            val mimeColumn = cursor.getColumnIndex(DownloadManager.COLUMN_MEDIA_TYPE)
            val mime = if (mimeColumn >= 0) cursor.getString(mimeColumn) ?: "" else ""
            val reason = cursor.getInt(cursor.getColumnIndexOrThrow(DownloadManager.COLUMN_REASON))
            val status = when (statusValue) {
                DownloadManager.STATUS_SUCCESSFUL -> "complete"
                DownloadManager.STATUS_RUNNING -> "running"
                DownloadManager.STATUS_PAUSED -> "paused"
                DownloadManager.STATUS_PENDING -> "queued"
                DownloadManager.STATUS_FAILED -> "failed"
                else -> "queued"
            }
            mapOf("status" to status, "received" to received, "total" to total, "mimeType" to mime, "reason" to reason)
        } catch (_: Exception) {
            null
        } finally {
            cursor?.close()
        }
    }

    private fun forgetSystemDownload(call: MethodCall, result: MethodChannel.Result) {
        val transferKey = call.argument<String>("transferKey") ?: return result.success(false)
        val prefs = applicationContext.getSharedPreferences("cdx_system_downloads_v1", Context.MODE_PRIVATE)
        val idKey = "id_$transferKey"
        val downloadId = prefs.getLong(idKey, -1L)
        if (downloadId >= 0L) {
            try { (getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager).remove(downloadId) } catch (_: Exception) {}
        }
        prefs.edit().remove(idKey).apply()
        result.success(true)
    }

    private fun installApk(filePath: String) {
        val file = java.io.File(filePath)
        if (!file.exists()) return
        val uri = androidx.core.content.FileProvider.getUriForFile(
            this,
            "${applicationContext.packageName}.fileprovider",
            file
        )
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        startActivity(intent)
    }

    private fun prepareDowngrade(filePath: String, versionName: String) {
        val srcFile = java.io.File(filePath)
        if (!srcFile.exists()) return

        val fileName = "CloudeX-v$versionName.apk"
        // Copy APK into public Downloads so it survives uninstalling the current newer app
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val resolver = contentResolver
                val values = android.content.ContentValues().apply {
                    put(android.provider.MediaStore.Downloads.DISPLAY_NAME, fileName)
                    put(android.provider.MediaStore.Downloads.MIME_TYPE, "application/vnd.android.package-archive")
                    put(android.provider.MediaStore.Downloads.RELATIVE_PATH, android.os.Environment.DIRECTORY_DOWNLOADS)
                }
                val uri = resolver.insert(android.provider.MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                if (uri != null) {
                    resolver.openOutputStream(uri)?.use { out ->
                        srcFile.inputStream().use { input -> input.copyTo(out) }
                    }
                }
            } else {
                @Suppress("DEPRECATION")
                val dlDir = android.os.Environment.getExternalStoragePublicDirectory(
                    android.os.Environment.DIRECTORY_DOWNLOADS
                )
                if (!dlDir.exists()) dlDir.mkdirs()
                srcFile.copyTo(java.io.File(dlDir, fileName), overwrite = true)
            }
        } catch (_: Exception) {}

        // Trigger Android system uninstall dialog for current newer version
        val uninstallIntent = Intent(Intent.ACTION_DELETE).apply {
            data = android.net.Uri.parse("package:$packageName")
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        startActivity(uninstallIntent)
    }

    private fun openFileExternal(filePath: String, mimeType: String): Boolean {
        return try {
            val file = java.io.File(filePath)
            if (!file.exists()) return false
            val uri = androidx.core.content.FileProvider.getUriForFile(
                this,
                "${applicationContext.packageName}.fileprovider",
                file
            )
            val resolvedMime = if (mimeType.isNotBlank() && mimeType != "*/*") {
                mimeType
            } else {
                android.webkit.MimeTypeMap.getSingleton()
                    .getMimeTypeFromExtension(file.extension.lowercase()) ?: "*/*"
            }
            val viewIntent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, resolvedMime)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            val chooser = Intent.createChooser(viewIntent, "Open with").apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(chooser)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun ensureServiceStarted(isForPlayback: Boolean = false) {
        if (BytexMediaSessionService.instance == null) {
            try {
                val serviceIntent = Intent(this, BytexMediaSessionService::class.java)
                if (isForPlayback && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    try {
                        startForegroundService(serviceIntent)
                    } catch (_: Exception) {
                        startService(serviceIntent)
                    }
                } else {
                    startService(serviceIntent)
                }
            } catch (_: Exception) {
                // Ignore any service startup constraint when in background
            }
        }
    }

    @Volatile
    private var pendingScreenShareFgs: Boolean = false

    @Volatile
    private var lastFirebasePhoneVerificationId: String = ""

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (pendingScreenShareFgs) {
            pendingScreenShareFgs = false
            if (resultCode == android.app.Activity.RESULT_OK && data != null) {
                try {
                    CloudexScreenShareService.startAndAwait(applicationContext, 450L)
                } catch (_: Exception) {}
            }
        }
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == GOOGLE_PICK_REQUEST_CODE) {
            val pending = pendingGooglePickResult
            pendingGooglePickResult = null
            if (resultCode == android.app.Activity.RESULT_OK && data != null) {
                val accountName = data.getStringExtra(android.accounts.AccountManager.KEY_ACCOUNT_NAME)
                if (!accountName.isNullOrEmpty()) {
                    pending?.success(mapOf("email" to accountName))
                    return
                }
            }
            pending?.success(null)
        } else if (requestCode == CAMERA_CAPTURE_REQUEST_CODE) {
            val pending = pendingCameraResult
            val outFile = pendingCameraOutputFile
            pendingCameraResult = null
            pendingCameraOutputFile = null
            if (resultCode == android.app.Activity.RESULT_OK) {
                if (outFile != null && outFile.exists() && outFile.length() > 0L) {
                    pending?.success(outFile.absolutePath)
                    return
                }
                val fallbackUri = data?.data
                if (fallbackUri != null) {
                    try {
                        val copyFile = File(cacheDir, "cloudex_cam_pick_${System.currentTimeMillis()}.mp4")
                        contentResolver.openInputStream(fallbackUri)?.use { input ->
                            FileOutputStream(copyFile).use { output -> input.copyTo(output) }
                        }
                        if (copyFile.exists() && copyFile.length() > 0L) {
                            pending?.success(copyFile.absolutePath)
                            return
                        }
                    } catch (_: Exception) {}
                }
            }
            pending?.success(null)
        } else if (requestCode == TELEGRAM_WEB_REQUEST_CODE) {
            val pending = pendingTelegramWebResult
            pendingTelegramWebResult = null
            if (resultCode == android.app.Activity.RESULT_OK && data != null) {
                pending?.success(
                    mapOf(
                        "connected" to data.getBooleanExtra(TelegramWebActivity.RESULT_CONNECTED, false),
                        "filePath" to (data.getStringExtra(TelegramWebActivity.RESULT_FILE_PATH) ?: ""),
                        "filename" to (data.getStringExtra(TelegramWebActivity.RESULT_FILE_NAME) ?: ""),
                        "mimeType" to (data.getStringExtra(TelegramWebActivity.RESULT_MIME_TYPE) ?: ""),
                    )
                )
            } else {
                pending?.success(null)
            }
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == CALL_PERMS_REQUEST_CODE) {
            val pending = pendingPermissionResult
            pendingPermissionResult = null
            val granted = grantResults.isNotEmpty() &&
                grantResults.all { it == android.content.pm.PackageManager.PERMISSION_GRANTED }
            pending?.success(granted)
        } else if (requestCode == MEDIA_GALLERY_PERMS_REQUEST_CODE) {
            val pending = pendingMediaPermResult
            val limit = pendingMediaPermLimit
            pendingMediaPermResult = null
            pendingMediaPermMode = null
            if (pending != null) {
                if (hasGalleryPermissions()) {
                    queryDeviceGalleryMediaAsync(limit, pending)
                } else {
                    pending.success(mapOf("permissionDenied" to true, "items" to emptyList<Any>()))
                }
            }
        } else if (requestCode == MEDIA_AUDIO_PERMS_REQUEST_CODE) {
            val pending = pendingMediaPermResult
            val limit = pendingMediaPermLimit
            pendingMediaPermResult = null
            pendingMediaPermMode = null
            if (pending != null) {
                if (hasAudioPermissions()) {
                    queryDeviceAudioFilesAsync(limit, pending)
                } else {
                    pending.success(mapOf("permissionDenied" to true, "items" to emptyList<Any>()))
                }
            }
        }
    }

    private fun hasGalleryPermissions(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val img = androidx.core.content.ContextCompat.checkSelfPermission(
                this, android.Manifest.permission.READ_MEDIA_IMAGES
            ) == android.content.pm.PackageManager.PERMISSION_GRANTED
            val vid = androidx.core.content.ContextCompat.checkSelfPermission(
                this, android.Manifest.permission.READ_MEDIA_VIDEO
            ) == android.content.pm.PackageManager.PERMISSION_GRANTED
            img || vid
        } else {
            androidx.core.content.ContextCompat.checkSelfPermission(
                this, android.Manifest.permission.READ_EXTERNAL_STORAGE
            ) == android.content.pm.PackageManager.PERMISSION_GRANTED
        }
    }

    private fun hasAudioPermissions(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            androidx.core.content.ContextCompat.checkSelfPermission(
                this, android.Manifest.permission.READ_MEDIA_AUDIO
            ) == android.content.pm.PackageManager.PERMISSION_GRANTED
        } else {
            androidx.core.content.ContextCompat.checkSelfPermission(
                this, android.Manifest.permission.READ_EXTERNAL_STORAGE
            ) == android.content.pm.PackageManager.PERMISSION_GRANTED
        }
    }

    private fun classifyGalleryFolder(bucket: String, relPath: String, dataPath: String, isVideo: Boolean): String {
        val combined = "$bucket $relPath $dataPath".lowercase()
        return when {
            combined.contains("dcim/camera") || bucket.equals("camera", ignoreCase = true) -> "camera"
            combined.contains("download") -> "download"
            combined.contains("screenshot") -> "screenshots"
            isVideo -> "videos"
            else -> "photos"
        }
    }

    private fun queryDeviceGalleryMediaAsync(limit: Int, result: MethodChannel.Result) {
        Thread {
            try {
                val items = mutableListOf<Map<String, Any?>>()
                val perTypeLimit = (limit / 2).coerceAtLeast(100)

                // 1. Images
                val imgProj = arrayOf(
                    android.provider.MediaStore.Images.Media._ID,
                    android.provider.MediaStore.Images.Media.DISPLAY_NAME,
                    android.provider.MediaStore.Images.Media.MIME_TYPE,
                    android.provider.MediaStore.Images.Media.SIZE,
                    android.provider.MediaStore.Images.Media.DATE_MODIFIED,
                    android.provider.MediaStore.Images.Media.BUCKET_DISPLAY_NAME,
                    android.provider.MediaStore.Images.Media.DATA
                )
                contentResolver.query(
                    android.provider.MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
                    imgProj,
                    null,
                    null,
                    "${android.provider.MediaStore.Images.Media.DATE_MODIFIED} DESC"
                )?.use { cursor ->
                    val idCol = cursor.getColumnIndexOrThrow(android.provider.MediaStore.Images.Media._ID)
                    val nameCol = cursor.getColumnIndex(android.provider.MediaStore.Images.Media.DISPLAY_NAME)
                    val mimeCol = cursor.getColumnIndex(android.provider.MediaStore.Images.Media.MIME_TYPE)
                    val sizeCol = cursor.getColumnIndex(android.provider.MediaStore.Images.Media.SIZE)
                    val dateCol = cursor.getColumnIndex(android.provider.MediaStore.Images.Media.DATE_MODIFIED)
                    val bucketCol = cursor.getColumnIndex(android.provider.MediaStore.Images.Media.BUCKET_DISPLAY_NAME)
                    val dataCol = cursor.getColumnIndex(android.provider.MediaStore.Images.Media.DATA)
                    var count = 0
                    while (cursor.moveToNext() && count < perTypeLimit) {
                        val id = cursor.getLong(idCol)
                        val name = if (nameCol >= 0) cursor.getString(nameCol) ?: "IMG_$id.jpg" else "IMG_$id.jpg"
                        val mime = if (mimeCol >= 0) cursor.getString(mimeCol) ?: "image/jpeg" else "image/jpeg"
                        val size = if (sizeCol >= 0) cursor.getLong(sizeCol) else 0L
                        val modSec = if (dateCol >= 0) cursor.getLong(dateCol) else 0L
                        val bucket = if (bucketCol >= 0) cursor.getString(bucketCol) ?: "" else ""
                        val dataPath = if (dataCol >= 0) cursor.getString(dataCol) ?: "" else ""
                        val contentUri = android.content.ContentUris.withAppendedId(
                            android.provider.MediaStore.Images.Media.EXTERNAL_CONTENT_URI, id
                        ).toString()
                        val lowerName = name.lowercase()
                        val isLive = lowerName.contains("mvimg") || lowerName.contains("live") || lowerName.contains(".mp.")
                        items.add(mapOf(
                            "id" to "img_$id",
                            "uri" to contentUri,
                            "path" to dataPath,
                            "name" to name,
                            "mimeType" to mime,
                            "isVideo" to false,
                            "isLivePhoto" to isLive,
                            "durationMs" to 0L,
                            "size" to size,
                            "dateModifiedMs" to (modSec * 1000L),
                            "bucketName" to bucket,
                            "folderTag" to classifyGalleryFolder(bucket, "", dataPath, false)
                        ))
                        count++
                    }
                }

                // 2. Videos
                val vidProj = arrayOf(
                    android.provider.MediaStore.Video.Media._ID,
                    android.provider.MediaStore.Video.Media.DISPLAY_NAME,
                    android.provider.MediaStore.Video.Media.MIME_TYPE,
                    android.provider.MediaStore.Video.Media.SIZE,
                    android.provider.MediaStore.Video.Media.DURATION,
                    android.provider.MediaStore.Video.Media.DATE_MODIFIED,
                    android.provider.MediaStore.Video.Media.BUCKET_DISPLAY_NAME,
                    android.provider.MediaStore.Video.Media.DATA
                )
                contentResolver.query(
                    android.provider.MediaStore.Video.Media.EXTERNAL_CONTENT_URI,
                    vidProj,
                    null,
                    null,
                    "${android.provider.MediaStore.Video.Media.DATE_MODIFIED} DESC"
                )?.use { cursor ->
                    val idCol = cursor.getColumnIndexOrThrow(android.provider.MediaStore.Video.Media._ID)
                    val nameCol = cursor.getColumnIndex(android.provider.MediaStore.Video.Media.DISPLAY_NAME)
                    val mimeCol = cursor.getColumnIndex(android.provider.MediaStore.Video.Media.MIME_TYPE)
                    val sizeCol = cursor.getColumnIndex(android.provider.MediaStore.Video.Media.SIZE)
                    val durCol = cursor.getColumnIndex(android.provider.MediaStore.Video.Media.DURATION)
                    val dateCol = cursor.getColumnIndex(android.provider.MediaStore.Video.Media.DATE_MODIFIED)
                    val bucketCol = cursor.getColumnIndex(android.provider.MediaStore.Video.Media.BUCKET_DISPLAY_NAME)
                    val dataCol = cursor.getColumnIndex(android.provider.MediaStore.Video.Media.DATA)
                    var count = 0
                    while (cursor.moveToNext() && count < perTypeLimit) {
                        val id = cursor.getLong(idCol)
                        val name = if (nameCol >= 0) cursor.getString(nameCol) ?: "VID_$id.mp4" else "VID_$id.mp4"
                        val mime = if (mimeCol >= 0) cursor.getString(mimeCol) ?: "video/mp4" else "video/mp4"
                        val size = if (sizeCol >= 0) cursor.getLong(sizeCol) else 0L
                        val dur = if (durCol >= 0) cursor.getLong(durCol) else 0L
                        val modSec = if (dateCol >= 0) cursor.getLong(dateCol) else 0L
                        val bucket = if (bucketCol >= 0) cursor.getString(bucketCol) ?: "" else ""
                        val dataPath = if (dataCol >= 0) cursor.getString(dataCol) ?: "" else ""
                        val contentUri = android.content.ContentUris.withAppendedId(
                            android.provider.MediaStore.Video.Media.EXTERNAL_CONTENT_URI, id
                        ).toString()
                        items.add(mapOf(
                            "id" to "vid_$id",
                            "uri" to contentUri,
                            "path" to dataPath,
                            "name" to name,
                            "mimeType" to mime,
                            "isVideo" to true,
                            "isLivePhoto" to false,
                            "durationMs" to dur,
                            "size" to size,
                            "dateModifiedMs" to (modSec * 1000L),
                            "bucketName" to bucket,
                            "folderTag" to classifyGalleryFolder(bucket, "", dataPath, true)
                        ))
                        count++
                    }
                }

                items.sortByDescending { (it["dateModifiedMs"] as? Long) ?: 0L }
                val trimmed = if (items.size > limit) items.subList(0, limit) else items
                mainHandler.post {
                    result.success(mapOf("permissionDenied" to false, "items" to trimmed))
                }
            } catch (e: Exception) {
                mainHandler.post {
                    result.success(mapOf("permissionDenied" to false, "error" to e.localizedMessage, "items" to emptyList<Any>()))
                }
            }
        }.start()
    }

    private fun queryDeviceAudioFilesAsync(limit: Int, result: MethodChannel.Result) {
        Thread {
            try {
                val items = mutableListOf<Map<String, Any?>>()
                val proj = arrayOf(
                    android.provider.MediaStore.Audio.Media._ID,
                    android.provider.MediaStore.Audio.Media.TITLE,
                    android.provider.MediaStore.Audio.Media.ARTIST,
                    android.provider.MediaStore.Audio.Media.ALBUM,
                    android.provider.MediaStore.Audio.Media.DISPLAY_NAME,
                    android.provider.MediaStore.Audio.Media.MIME_TYPE,
                    android.provider.MediaStore.Audio.Media.DURATION,
                    android.provider.MediaStore.Audio.Media.SIZE,
                    android.provider.MediaStore.Audio.Media.DATE_MODIFIED,
                    android.provider.MediaStore.Audio.Media.DATA
                )
                contentResolver.query(
                    android.provider.MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
                    proj,
                    "${android.provider.MediaStore.Audio.Media.SIZE} > 0",
                    null,
                    "${android.provider.MediaStore.Audio.Media.DATE_MODIFIED} DESC"
                )?.use { cursor ->
                    val idCol = cursor.getColumnIndexOrThrow(android.provider.MediaStore.Audio.Media._ID)
                    val titleCol = cursor.getColumnIndex(android.provider.MediaStore.Audio.Media.TITLE)
                    val artistCol = cursor.getColumnIndex(android.provider.MediaStore.Audio.Media.ARTIST)
                    val albumCol = cursor.getColumnIndex(android.provider.MediaStore.Audio.Media.ALBUM)
                    val nameCol = cursor.getColumnIndex(android.provider.MediaStore.Audio.Media.DISPLAY_NAME)
                    val mimeCol = cursor.getColumnIndex(android.provider.MediaStore.Audio.Media.MIME_TYPE)
                    val durCol = cursor.getColumnIndex(android.provider.MediaStore.Audio.Media.DURATION)
                    val sizeCol = cursor.getColumnIndex(android.provider.MediaStore.Audio.Media.SIZE)
                    val dateCol = cursor.getColumnIndex(android.provider.MediaStore.Audio.Media.DATE_MODIFIED)
                    val dataCol = cursor.getColumnIndex(android.provider.MediaStore.Audio.Media.DATA)
                    var count = 0
                    while (cursor.moveToNext() && count < limit) {
                        val id = cursor.getLong(idCol)
                        val name = if (nameCol >= 0) cursor.getString(nameCol) ?: "audio_$id.mp3" else "audio_$id.mp3"
                        val title = if (titleCol >= 0) cursor.getString(titleCol)?.takeIf { it.isNotBlank() } ?: name else name
                        val artist = if (artistCol >= 0) cursor.getString(artistCol)?.takeIf { it.isNotBlank() && it != "<unknown>" } ?: "Unknown Artist" else "Unknown Artist"
                        val album = if (albumCol >= 0) cursor.getString(albumCol) ?: "" else ""
                        val mime = if (mimeCol >= 0) cursor.getString(mimeCol) ?: "audio/mpeg" else "audio/mpeg"
                        val dur = if (durCol >= 0) cursor.getLong(durCol) else 0L
                        val size = if (sizeCol >= 0) cursor.getLong(sizeCol) else 0L
                        val modSec = if (dateCol >= 0) cursor.getLong(dateCol) else 0L
                        val dataPath = if (dataCol >= 0) cursor.getString(dataCol) ?: "" else ""
                        val lower = "$dataPath $album $name".lowercase()
                        val folderTag = when {
                            lower.contains("record") || lower.contains("voice") -> "recordings"
                            lower.contains("download") -> "download"
                            lower.contains("whatsapp") || lower.contains("telegram") -> "voice_notes"
                            else -> "music"
                        }
                        val contentUri = android.content.ContentUris.withAppendedId(
                            android.provider.MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, id
                        ).toString()
                        items.add(mapOf(
                            "id" to "aud_$id",
                            "uri" to contentUri,
                            "path" to dataPath,
                            "name" to name,
                            "title" to title,
                            "artist" to artist,
                            "album" to album,
                            "mimeType" to mime,
                            "durationMs" to dur,
                            "size" to size,
                            "dateModifiedMs" to (modSec * 1000L),
                            "folderTag" to folderTag
                        ))
                        count++
                    }
                }
                mainHandler.post {
                    result.success(mapOf("permissionDenied" to false, "items" to items))
                }
            } catch (e: Exception) {
                mainHandler.post {
                    result.success(mapOf("permissionDenied" to false, "error" to e.localizedMessage, "items" to emptyList<Any>()))
                }
            }
        }.start()
    }

    private fun loadMediaThumbnailAsync(
        uriStr: String,
        pathStr: String,
        isVideo: Boolean,
        sizePx: Int,
        result: MethodChannel.Result
    ) {
        Thread {
            try {
                var bmp: android.graphics.Bitmap? = null
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && uriStr.isNotEmpty()) {
                    try {
                        bmp = contentResolver.loadThumbnail(
                            Uri.parse(uriStr),
                            android.util.Size(sizePx, sizePx),
                            null
                        )
                    } catch (_: Exception) {}
                }
                if (bmp == null && pathStr.isNotEmpty() && File(pathStr).exists()) {
                    if (isVideo) {
                        val retriever = android.media.MediaMetadataRetriever()
                        try {
                            retriever.setDataSource(pathStr)
                            bmp = retriever.getFrameAtTime(0)
                        } catch (_: Exception) {} finally {
                            try { retriever.release() } catch (_: Exception) {}
                        }
                    } else {
                        val opts = android.graphics.BitmapFactory.Options().apply {
                            inSampleSize = 4
                        }
                        bmp = android.graphics.BitmapFactory.decodeFile(pathStr, opts)
                    }
                }
                if (bmp != null) {
                    val out = java.io.ByteArrayOutputStream()
                    bmp.compress(android.graphics.Bitmap.CompressFormat.JPEG, 78, out)
                    val bytes = out.toByteArray()
                    bmp.recycle()
                    mainHandler.post { result.success(bytes) }
                } else {
                    mainHandler.post { result.success(null) }
                }
            } catch (_: Exception) {
                mainHandler.post { result.success(null) }
            }
        }.start()
    }

    private fun copyContentUriToCacheAsync(uriStr: String, fileName: String, result: MethodChannel.Result) {
        Thread {
            try {
                val uri = Uri.parse(uriStr)
                val safeName = fileName.replace(Regex("[^a-zA-Z0-9._-]"), "_")
                val dir = File(cacheDir, "device_media_picks")
                if (!dir.exists()) dir.mkdirs()
                val outFile = File(dir, "${System.currentTimeMillis()}_$safeName")
                contentResolver.openInputStream(uri)?.use { input ->
                    FileOutputStream(outFile).use { output ->
                        input.copyTo(output)
                    }
                }
                mainHandler.post { result.success(outFile.absolutePath) }
            } catch (e: Exception) {
                mainHandler.post { result.success(null) }
            }
        }.start()
    }

    private fun trimVideoClipAsync(
        sourcePath: String,
        startMs: Long,
        endMs: Long,
        result: MethodChannel.Result
    ) {
        Thread {
            var extractor: android.media.MediaExtractor? = null
            var muxer: android.media.MediaMuxer? = null
            try {
                val srcFile = File(sourcePath)
                if (!srcFile.exists()) {
                    mainHandler.post { result.success(null) }
                    return@Thread
                }
                val outDir = File(filesDir, "custom_stickers")
                if (!outDir.exists()) outDir.mkdirs()
                val outFile = File(outDir, "stk_vid_${System.currentTimeMillis()}.mp4")

                extractor = android.media.MediaExtractor()
                extractor.setDataSource(sourcePath)
                muxer = android.media.MediaMuxer(
                    outFile.absolutePath,
                    android.media.MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4
                )

                val trackIndexMap = HashMap<Int, Int>()
                var maxBufferSize = 1024 * 1024
                for (i in 0 until extractor.trackCount) {
                    val format = extractor.getTrackFormat(i)
                    val mime = format.getString(android.media.MediaFormat.KEY_MIME) ?: continue
                    if (mime.startsWith("video/") || mime.startsWith("audio/")) {
                        extractor.selectTrack(i)
                        val dstIndex = muxer.addTrack(format)
                        trackIndexMap[i] = dstIndex
                        if (format.containsKey(android.media.MediaFormat.KEY_MAX_INPUT_SIZE)) {
                            val sz = format.getInteger(android.media.MediaFormat.KEY_MAX_INPUT_SIZE)
                            if (sz > maxBufferSize) maxBufferSize = sz
                        }
                    }
                }

                // Preserve rotation metadata if present
                try {
                    val mmr = android.media.MediaMetadataRetriever()
                    mmr.setDataSource(sourcePath)
                    val rot = mmr.extractMetadata(android.media.MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull()
                    if (rot != null && rot != 0) muxer.setOrientationHint(rot)
                    mmr.release()
                } catch (_: Exception) {}

                if (trackIndexMap.isEmpty()) {
                    mainHandler.post { result.success(null) }
                    return@Thread
                }

                muxer.start()
                val startUs = (startMs.coerceAtLeast(0L)) * 1000L
                val endUs = if (endMs > startMs) endMs * 1000L else Long.MAX_VALUE
                if (startUs > 0L) {
                    extractor.seekTo(startUs, android.media.MediaExtractor.SEEK_TO_CLOSEST_SYNC)
                }

                val buffer = java.nio.ByteBuffer.allocate(maxBufferSize)
                val info = android.media.MediaCodec.BufferInfo()
                var baseTimeUs = -1L

                while (true) {
                    info.offset = 0
                    info.size = extractor.readSampleData(buffer, 0)
                    if (info.size < 0) break
                    val sampleTimeUs = extractor.sampleTime
                    if (sampleTimeUs > endUs) break
                    if (sampleTimeUs < startUs && baseTimeUs < 0L) {
                        // Wait until we enter window (or accept sync frame right before startUs)
                        if (startUs - sampleTimeUs > 2_000_000L) {
                            extractor.advance()
                            continue
                        }
                    }
                    if (baseTimeUs < 0L) baseTimeUs = sampleTimeUs
                    info.presentationTimeUs = (sampleTimeUs - baseTimeUs).coerceAtLeast(0L)
                    info.flags = extractor.sampleFlags
                    val srcTrack = extractor.sampleTrackIndex
                    val dstTrack = trackIndexMap[srcTrack]
                    if (dstTrack != null) {
                        muxer.writeSampleData(dstTrack, buffer, info)
                    }
                    extractor.advance()
                }

                muxer.stop()
                mainHandler.post { result.success(outFile.absolutePath) }
            } catch (e: Exception) {
                mainHandler.post { result.success(null) }
            } finally {
                try { muxer?.release() } catch (_: Exception) {}
                try { extractor?.release() } catch (_: Exception) {}
            }
        }.start()
    }

    private fun muxVideoAndAudioAsync(
        videoPath: String,
        audioPath: String,
        outputPath: String,
        result: MethodChannel.Result
    ) {
        Thread {
            var vExtractor: android.media.MediaExtractor? = null
            var aExtractor: android.media.MediaExtractor? = null
            var muxer: android.media.MediaMuxer? = null
            try {
                vExtractor = android.media.MediaExtractor().apply { setDataSource(videoPath) }
                aExtractor = android.media.MediaExtractor().apply { setDataSource(audioPath) }
                muxer = android.media.MediaMuxer(
                    outputPath,
                    android.media.MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4
                )

                var vTrackSrc = -1
                var vTrackDst = -1
                var maxBuf = 1024 * 1024
                for (i in 0 until vExtractor.trackCount) {
                    val fmt = vExtractor.getTrackFormat(i)
                    val mime = fmt.getString(android.media.MediaFormat.KEY_MIME) ?: continue
                    if (mime.startsWith("video/")) {
                        vExtractor.selectTrack(i)
                        vTrackSrc = i
                        vTrackDst = muxer.addTrack(fmt)
                        if (fmt.containsKey(android.media.MediaFormat.KEY_MAX_INPUT_SIZE)) {
                            val sz = fmt.getInteger(android.media.MediaFormat.KEY_MAX_INPUT_SIZE)
                            if (sz > maxBuf) maxBuf = sz
                        }
                        break
                    }
                }

                var aTrackSrc = -1
                var aTrackDst = -1
                for (i in 0 until aExtractor.trackCount) {
                    val fmt = aExtractor.getTrackFormat(i)
                    val mime = fmt.getString(android.media.MediaFormat.KEY_MIME) ?: continue
                    if (mime.startsWith("audio/")) {
                        aExtractor.selectTrack(i)
                        aTrackSrc = i
                        aTrackDst = muxer.addTrack(fmt)
                        if (fmt.containsKey(android.media.MediaFormat.KEY_MAX_INPUT_SIZE)) {
                            val sz = fmt.getInteger(android.media.MediaFormat.KEY_MAX_INPUT_SIZE)
                            if (sz > maxBuf) maxBuf = sz
                        }
                        break
                    }
                }

                if (vTrackSrc < 0 || aTrackSrc < 0) {
                    mainHandler.post { result.success(false) }
                    return@Thread
                }

                muxer.start()
                val buf = java.nio.ByteBuffer.allocate(maxBuf)
                val info = android.media.MediaCodec.BufferInfo()
                var vSamples = 0
                var aSamples = 0

                vExtractor.seekTo(0L, android.media.MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
                while (true) {
                    buf.clear()
                    info.offset = 0
                    info.size = vExtractor.readSampleData(buf, 0)
                    if (info.size < 0) break
                    info.presentationTimeUs = vExtractor.sampleTime.coerceAtLeast(0L)
                    info.flags = vExtractor.sampleFlags
                    muxer.writeSampleData(vTrackDst, buf, info)
                    vSamples++
                    vExtractor.advance()
                }

                aExtractor.seekTo(0L, android.media.MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
                while (true) {
                    buf.clear()
                    info.offset = 0
                    info.size = aExtractor.readSampleData(buf, 0)
                    if (info.size < 0) break
                    info.presentationTimeUs = aExtractor.sampleTime.coerceAtLeast(0L)
                    info.flags = aExtractor.sampleFlags
                    muxer.writeSampleData(aTrackDst, buf, info)
                    aSamples++
                    aExtractor.advance()
                }

                muxer.stop()
                mainHandler.post { result.success(vSamples > 0 && aSamples > 0) }
            } catch (_: Exception) {
                mainHandler.post { result.success(false) }
            } finally {
                try { muxer?.release() } catch (_: Exception) {}
                try { vExtractor?.release() } catch (_: Exception) {}
                try { aExtractor?.release() } catch (_: Exception) {}
            }
        }.start()
    }

    private fun releaseVoiceRecorder(deleteFile: Boolean) {
        try {
            voiceRecorder?.reset()
        } catch (_: Exception) {}
        try {
            voiceRecorder?.release()
        } catch (_: Exception) {}
        voiceRecorder = null
        if (deleteFile) {
            val p = voiceRecordPath
            if (p != null) {
                try { File(p).delete() } catch (_: Exception) {}
            }
        }
        voiceRecordPath = null
        voiceRecordStartedAt = 0L
    }

    override fun onDestroy() {
        cleanupActiveYtWebView()
        releaseVoiceRecorder(deleteFile = true)
        super.onDestroy()
    }

    private fun cleanupActiveYtWebView() {
        val wv = activeYtWebView ?: return
        activeYtWebView = null
        try {
            wv.stopLoading()
            wv.loadUrl("about:blank")
            (wv.parent as? ViewGroup)?.removeView(wv)
            wv.destroy()
        } catch (_: Exception) {}
    }

    private fun stripTransientYtQueryParams(rawUrl: String): String {
        val uri = Uri.parse(rawUrl)
        val sparams = (uri.getQueryParameter("sparams") ?: "")
            .split(',')
            .map { it.trim().lowercase() }
            .filter { it.isNotEmpty() }
            .toSet()
        val drop = setOf("range", "rn", "rbuf", "ump", "srfvp", "alr")
        val builder = uri.buildUpon().clearQuery()
        for (name in uri.queryParameterNames) {
            if (drop.contains(name.lowercase()) && !sparams.contains(name.lowercase())) {
                continue
            }
            for (v in uri.getQueryParameters(name)) {
                builder.appendQueryParameter(name, v)
            }
        }
        return builder.build().toString()
    }

    private fun extractSabrPoTokenLength(raw: ByteArray): Int {
        var i = 0
        fun readVarint(): Long {
            var v = 0L
            var s = 0
            while (i < raw.size) {
                val b = raw[i++].toInt() and 0xFF
                v = v or ((b and 0x7F).toLong() shl s)
                if ((b and 0x80) == 0) return v
                s += 7
            }
            return -1L
        }
        fun walk(buf: ByteArray, targetFn: Int): ByteArray? {
            var p = 0
            fun rv(): Long {
                var v = 0L
                var s = 0
                while (p < buf.size) {
                    val b = buf[p++].toInt() and 0xFF
                    v = v or ((b and 0x7F).toLong() shl s)
                    if ((b and 0x80) == 0) return v
                    s += 7
                }
                return -1L
            }
            while (p < buf.size) {
                val tag = rv()
                if (tag <= 0L) break
                val fn = (tag shr 3).toInt()
                val wt = (tag and 7L).toInt()
                when (wt) {
                    0 -> rv()
                    1 -> p += 8
                    5 -> p += 4
                    2 -> {
                        val len = rv().toInt()
                        if (len < 0 || p + len > buf.size) return null
                        if (fn == targetFn) return buf.copyOfRange(p, p + len)
                        p += len
                    }
                    else -> return null
                }
            }
            return null
        }
        return try {
            val f19 = walk(raw, 19) ?: return 0
            val f2 = walk(f19, 2) ?: return 0
            f2.size
        } catch (_: Exception) {
            0
        }
    }

    private fun resolveYouTubeViaWebView(
        videoId: String,
        result: MethodChannel.Result,
        audioOnly: Boolean = false
    ) {
        mainHandler.post {
            cleanupActiveYtWebView()
            var finished = false
            val lock = Any()
            var bestVideoUrl: String? = null
            var bestVideoMime: String = ""
            var bestAudioUrl: String? = null
            var bestAudioMime: String = ""
            var capturedPot: String? = null
            var pageTitle: String? = null
            var sabrUrl: String? = null
            var sabrPostBase64: String? = null
            var sabrDurationSec: Int = 0
            var sabrFormatsJson: String? = null
            var fallbackSabrUrl: String? = null
            var fallbackSabrPostBase64: String? = null
            var prServerAbrEi: String? = null
            var settleScheduled = false
            val startedAtMs = System.currentTimeMillis()

            val defaultUa = try {
                WebSettings.getDefaultUserAgent(applicationContext)
                    .replace("; wv)", ")")
                    .replace("; wv ", " ")
            } catch (_: Exception) {
                "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36"
            }

            fun finishWithCurrent(wv: WebView) {
                synchronized(lock) {
                    if (finished) return
                    finished = true
                }
                val cookies = try {
                    CookieManager.getInstance().getCookie("https://m.youtube.com")
                        ?: CookieManager.getInstance().getCookie("https://www.youtube.com")
                        ?: ""
                } catch (_: Exception) {
                    ""
                }
                val finalSabrUrl = sabrUrl ?: fallbackSabrUrl
                val finalSabrPost = sabrPostBase64 ?: fallbackSabrPostBase64
                val hasSabr = !finalSabrUrl.isNullOrEmpty() && !finalSabrPost.isNullOrEmpty()
                val payload = if (hasSabr || bestVideoUrl != null || bestAudioUrl != null) {
                    mapOf<String, Any?>(
                        "sabrUrl" to finalSabrUrl,
                        "sabrPostBase64" to finalSabrPost,
                        "sabrDurationSec" to sabrDurationSec,
                        "sabrFormatsJson" to sabrFormatsJson,
                        "videoUrl" to bestVideoUrl,
                        "videoMime" to bestVideoMime,
                        "audioUrl" to bestAudioUrl,
                        "audioMime" to bestAudioMime,
                        "pot" to capturedPot,
                        "userAgent" to defaultUa,
                        "cookie" to cookies,
                        "title" to pageTitle,
                    )
                } else {
                    null
                }
                mainHandler.post {
                    if (activeYtWebView === wv) {
                        cleanupActiveYtWebView()
                    } else {
                        try {
                            wv.stopLoading()
                            (wv.parent as? ViewGroup)?.removeView(wv)
                            wv.destroy()
                        } catch (_: Exception) {}
                    }
                    try {
                        result.success(payload)
                    } catch (_: Exception) {}
                }
            }

            val hookJs = """
                (function() {
                  if (window.__bytexSabrHookInstalled) return;
                  window.__bytexSabrHookInstalled = true;
                  try {
                    if (window.MediaSource && MediaSource.isTypeSupported) {
                      var origIs = MediaSource.isTypeSupported.bind(MediaSource);
                      MediaSource.isTypeSupported = function(t) {
                        var s = String(t || '').toLowerCase();
                        if (s.indexOf('webm') !== -1 || s.indexOf('vp9') !== -1 || s.indexOf('vp09') !== -1 || s.indexOf('vp8') !== -1 || s.indexOf('av01') !== -1 || s.indexOf('opus') !== -1) {
                          return false;
                        }
                        return origIs(t);
                      };
                    }
                  } catch (e) {}
                  function bytesToB64(bytes) {
                    var bin = '';
                    var chunk = 8192;
                    for (var i = 0; i < bytes.length; i += chunk) {
                      bin += String.fromCharCode.apply(null, bytes.subarray(i, i + chunk));
                    }
                    return btoa(bin);
                  }
                  function emitSabr(url, ab) {
                    try {
                      if (!ab || ab.byteLength < 200) return;
                      var b64 = bytesToB64(new Uint8Array(ab));
                      if (window.BytexYtBridge && window.BytexYtBridge.onSabrPost) {
                        window.BytexYtBridge.onSabrPost(String(url), b64);
                      }
                    } catch (e) {}
                  }
                  function emitMeta() {
                    try {
                      var pr = window.ytInitialPlayerResponse;
                      if (!pr || !pr.streamingData) return;
                      var fmts = [].concat(pr.streamingData.formats || [], pr.streamingData.adaptiveFormats || []).map(function(f) {
                        return {
                          itag: f.itag || 0,
                          mime: f.mimeType || '',
                          lmt: f.lastModified || '0',
                          len: Number(f.contentLength || 0),
                          q: f.qualityLabel || '',
                          h: f.height || 0,
                          w: f.width || 0
                        };
                      });
                      var title = (pr.videoDetails && pr.videoDetails.title) || document.title || '';
                      var dur = Number((pr.videoDetails && pr.videoDetails.lengthSeconds) || 0);
                      var su = pr.streamingData.serverAbrStreamingUrl || '';
                      if (window.BytexYtBridge && window.BytexYtBridge.onPlayerMeta) {
                        window.BytexYtBridge.onPlayerMeta(String(title), dur, String(su), JSON.stringify(fmts));
                      }
                    } catch (e) {}
                  }
                  var origFetch = window.fetch;
                  if (origFetch) {
                    window.fetch = function(input, init) {
                      try {
                        var url = typeof input === 'string' ? input : (input && input.url) || '';
                        if (url.indexOf('googlevideo.com/videoplayback') !== -1) {
                          if (init && init.body && init.body.byteLength > 200) {
                            emitSabr(url, init.body);
                          } else if (input && typeof input.clone === 'function') {
                            input.clone().arrayBuffer().then(function(ab) { emitSabr(url, ab); }).catch(function(){});
                          }
                        }
                      } catch (e) {}
                      return origFetch.apply(this, arguments);
                    };
                  }
                  var origOpen = XMLHttpRequest.prototype.open;
                  var origSend = XMLHttpRequest.prototype.send;
                  XMLHttpRequest.prototype.open = function(m, u) { this.__bytexU = u; return origOpen.apply(this, arguments); };
                  XMLHttpRequest.prototype.send = function(body) {
                    try {
                      if (this.__bytexU && String(this.__bytexU).indexOf('googlevideo.com/videoplayback') !== -1 && body && body.byteLength > 200) {
                        emitSabr(this.__bytexU, body);
                      }
                    } catch (e) {}
                    return origSend.apply(this, arguments);
                  };
                  setTimeout(emitMeta, 300);
                  setTimeout(emitMeta, 1000);
                  setTimeout(emitMeta, 2500);
                  setTimeout(emitMeta, 4500);
                })();
            """.trimIndent()

            try {
                val wv = WebView(applicationContext)
                activeYtWebView = wv
                // Keep 1x1 at 0.01 alpha on-screen so Chromium does not throttle MSE/video playback.
                wv.alpha = 0.01f
                wv.isClickable = false
                wv.isFocusable = false
                wv.settings.apply {
                    javaScriptEnabled = true
                    domStorageEnabled = true
                    mediaPlaybackRequiresUserGesture = false
                    userAgentString = defaultUa
                    mixedContentMode = WebSettings.MIXED_CONTENT_COMPATIBILITY_MODE
                }
                try {
                    CookieManager.getInstance().setAcceptCookie(true)
                    CookieManager.getInstance().setAcceptThirdPartyCookies(wv, true)
                } catch (_: Exception) {}

                wv.addJavascriptInterface(object {
                    @JavascriptInterface
                    fun onPlayerMeta(title: String?, durSec: Int, serverAbrUrl: String?, formatsJson: String?) {
                        synchronized(lock) {
                            if (finished) return
                            val cleanT = title?.replace(" - YouTube", "")?.trim()
                            if (!cleanT.isNullOrEmpty() && cleanT != "null") pageTitle = cleanT
                            if (durSec > 0) sabrDurationSec = durSec
                            if (!formatsJson.isNullOrEmpty()) sabrFormatsJson = formatsJson
                            if (!serverAbrUrl.isNullOrEmpty()) {
                                prServerAbrEi = try {
                                    Uri.parse(serverAbrUrl).getQueryParameter("ei")
                                } catch (_: Exception) { null }
                            }
                        }
                    }

                    @JavascriptInterface
                    fun onSabrPost(url: String?, b64Body: String?) {
                        if (url.isNullOrEmpty() || b64Body.isNullOrEmpty()) return
                        val raw = try { Base64.decode(b64Body, Base64.DEFAULT) } catch (_: Exception) { return }
                        val potLen = extractSabrPoTokenLength(raw)
                        val urlEi = try { Uri.parse(url).getQueryParameter("ei") } catch (_: Exception) { null }
                        synchronized(lock) {
                            if (finished) return
                            val matchesMain = prServerAbrEi != null && urlEi == prServerAbrEi
                            if (potLen >= 32) {
                                if (matchesMain) {
                                    sabrUrl = url
                                    sabrPostBase64 = b64Body
                                    if (!settleScheduled) {
                                        settleScheduled = true
                                        mainHandler.postDelayed({ finishWithCurrent(wv) }, 750)
                                    }
                                } else {
                                    fallbackSabrUrl = url
                                    fallbackSabrPostBase64 = b64Body
                                    if (prServerAbrEi == null &&
                                        System.currentTimeMillis() - startedAtMs > 3000L &&
                                        !settleScheduled
                                    ) {
                                        settleScheduled = true
                                        mainHandler.postDelayed({ finishWithCurrent(wv) }, 900)
                                    }
                                }
                            } else if (fallbackSabrPostBase64 == null) {
                                fallbackSabrUrl = url
                                fallbackSabrPostBase64 = b64Body
                            }
                        }
                    }
                }, "BytexYtBridge")

                wv.webViewClient = object : WebViewClient() {
                    override fun onPageStarted(view: WebView?, url: String?, favicon: Bitmap?) {
                        super.onPageStarted(view, url, favicon)
                        try { view?.evaluateJavascript(hookJs, null) } catch (_: Exception) {}
                    }

                    override fun shouldInterceptRequest(
                        view: WebView?,
                        request: WebResourceRequest?
                    ): WebResourceResponse? {
                        val rawUrl = request?.url?.toString() ?: return null
                        if (request.isForMainFrame &&
                            rawUrl.contains("youtube.com/watch")
                        ) {
                            try {
                                val conn = (java.net.URL(rawUrl).openConnection() as java.net.HttpURLConnection).apply {
                                    instanceFollowRedirects = true
                                    connectTimeout = 7000
                                    readTimeout = 7000
                                    setRequestProperty("User-Agent", defaultUa)
                                    setRequestProperty("Accept", "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8")
                                    setRequestProperty("Accept-Language", "en-US,en;q=0.9")
                                    val ck = CookieManager.getInstance().getCookie(rawUrl)
                                    if (!ck.isNullOrEmpty()) setRequestProperty("Cookie", ck)
                                }
                                if (conn.responseCode in 200..299) {
                                    val html = conn.inputStream.bufferedReader(Charsets.UTF_8).use { it.readText() }
                                    val headMatch = Regex("<head[^>]*>", RegexOption.IGNORE_CASE).find(html)
                                    val injected = if (headMatch != null) {
                                        html.replaceRange(headMatch.range, "${headMatch.value}<script>$hookJs</script>")
                                    } else {
                                        "<script>$hookJs</script>$html"
                                    }
                                    return WebResourceResponse(
                                        "text/html",
                                        "utf-8",
                                        200,
                                        "OK",
                                        mapOf("Cache-Control" to "no-store"),
                                        java.io.ByteArrayInputStream(injected.toByteArray(Charsets.UTF_8))
                                    )
                                }
                            } catch (_: Exception) {}
                        }
                        if (rawUrl.contains("googlevideo.com/videoplayback")) {
                            val uri = request.url
                            val expireSec = uri.getQueryParameter("expire")?.toLongOrNull() ?: 0L
                            val nowSec = System.currentTimeMillis() / 1000L
                            // Ignore YouTube's fake prewarm decoy requests (which carry expired timestamps).
                            if (expireSec <= nowSec || expireSec > nowSec + 86400L * 7L) {
                                return super.shouldInterceptRequest(view, request)
                            }
                            if ((uri.getQueryParameter("sabr") ?: "") == "1") {
                                return super.shouldInterceptRequest(view, request)
                            }
                            val mime = (uri.getQueryParameter("mime") ?: "").lowercase()
                            val itag = uri.getQueryParameter("itag") ?: ""
                            val pot = uri.getQueryParameter("pot")
                            val cleaned = stripTransientYtQueryParams(rawUrl)

                            synchronized(lock) {
                                if (!finished) {
                                    if (!pot.isNullOrEmpty()) {
                                        capturedPot = pot
                                    }
                                    val h264Itags = setOf("18", "22", "134", "135", "136", "137", "298", "299")
                                    val isAudio = mime.startsWith("audio/") ||
                                        itag in setOf("139", "140", "141", "249", "250", "251")
                                    val isVideo = mime.startsWith("video/") ||
                                        itag in h264Itags ||
                                        itag in setOf("133", "160", "242", "243", "244", "247", "248", "394", "395", "396", "397", "398", "399")
                                    if (isAudio) {
                                        val isMp4Audio = mime.contains("mp4") || itag in setOf("139", "140", "141")
                                        val curIsMp4 = bestAudioMime.contains("mp4")
                                        if (bestAudioUrl == null || (isMp4Audio && !curIsMp4)) {
                                            bestAudioUrl = cleaned
                                            bestAudioMime = mime
                                        }
                                    } else if (isVideo) {
                                        val isH264 = itag in h264Itags || (mime.contains("mp4") && !itag.startsWith("39") && itag != "160")
                                        val isMp4Vid = mime.contains("mp4") || itag in h264Itags
                                        val curIsH264 = bestVideoMime.contains("h264")
                                        if (bestVideoUrl == null || (isH264 && !curIsH264) || (isMp4Vid && !bestVideoMime.contains("mp4"))) {
                                            bestVideoUrl = cleaned
                                            bestVideoMime = if (isH264) "video/mp4;h264" else mime
                                        }
                                    }
                                    val hasMp4Pair = bestVideoMime.contains("mp4") && bestAudioMime.contains("mp4") && bestVideoMime.contains("h264")
                                    if (audioOnly && bestAudioUrl != null) {
                                        mainHandler.post { finishWithCurrent(wv) }
                                    } else if (hasMp4Pair) {
                                        mainHandler.post { finishWithCurrent(wv) }
                                    } else if ((bestVideoUrl != null && bestAudioUrl != null) && !settleScheduled) {
                                        settleScheduled = true
                                        mainHandler.postDelayed({ finishWithCurrent(wv) }, 1100)
                                    }
                                }
                            }
                        }
                        return super.shouldInterceptRequest(view, request)
                    }

                    override fun onPageFinished(view: WebView?, url: String?) {
                        super.onPageFinished(view, url)
                        try {
                            view?.evaluateJavascript(hookJs, null)
                            view?.evaluateJavascript(
                                """
                                (function() {
                                  try {
                                    var t = document.title || '';
                                    var v = document.querySelector('video');
                                    if (v) { v.muted = true; v.volume = 0; v.play().catch(function(){}); }
                                    var btn = document.querySelector('.ytp-large-play-button, button[aria-label="Play"]');
                                    if (btn && (!v || v.paused)) { btn.click(); }
                                    return t;
                                  } catch (e) { return ''; }
                                })();
                                """.trimIndent()
                            ) { titleRes ->
                                val cleanTitle = titleRes?.trim('"')
                                    ?.replace(" - YouTube", "")
                                    ?.trim()
                                if (!cleanTitle.isNullOrEmpty() && cleanTitle != "null") {
                                    pageTitle = cleanTitle
                                }
                            }
                        } catch (_: Exception) {}
                    }
                }

                (window.decorView as? ViewGroup)?.addView(
                    wv,
                    ViewGroup.LayoutParams(1, 1)
                )
                mainHandler.postDelayed({
                    val stillRunning = synchronized(lock) { !finished }
                    if (stillRunning) {
                        try {
                            wv.evaluateJavascript(hookJs, null)
                            wv.evaluateJavascript(
                                "try{var v=document.querySelector('video');if(v){v.muted=true;v.play().catch(function(){});}}catch(e){}",
                                null
                            )
                        } catch (_: Exception) {}
                    }
                }, 2800)

                val maxWaitMs = if (audioOnly) 5500L else 14000L
                mainHandler.postDelayed({ finishWithCurrent(wv) }, maxWaitMs)
                wv.loadUrl("https://m.youtube.com/watch?v=$videoId")
            } catch (_: Exception) {
                if (!finished) {
                    finished = true
                    try { result.success(null) } catch (_: Exception) {}
                }
            }
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }

    override fun onResume() {
        super.onResume()
        CloudexCallAndChatNotifier.setAppForeground(applicationContext, true)
    }

    override fun onPause() {
        super.onPause()
        CloudexCallAndChatNotifier.setAppForeground(applicationContext, false)
        BytexMediaSessionService.instance?.refreshNotification()
    }

    @Suppress("DEPRECATION")
    override fun onTrimMemory(level: Int) {
        super.onTrimMemory(level)
        // NEVER treat TRIM_MEMORY_UI_HIDDEN (20) or TRIM_MEMORY_BACKGROUND (40) as OOM pressure —
        // Android fires UI_HIDDEN every time the user switches apps, even on 16GB flagships.
        val isRealMemoryPressure =
            level == android.content.ComponentCallbacks2.TRIM_MEMORY_RUNNING_LOW ||
                level == android.content.ComponentCallbacks2.TRIM_MEMORY_RUNNING_CRITICAL ||
                level >= android.content.ComponentCallbacks2.TRIM_MEMORY_COMPLETE
        if (isRealMemoryPressure) {
            mainHandler.post {
                try {
                    btxChannel?.invokeMethod("onMemoryTrim", level)
                } catch (_: Exception) {}
            }
        }
    }

    private fun readMaxCpuFreqMhz(cpuCores: Int): Int {
        var maxKhz = 0L
        val limit = cpuCores.coerceIn(1, 16)
        for (i in 0 until limit) {
            try {
                val f = File("/sys/devices/system/cpu/cpu$i/cpufreq/cpuinfo_max_freq")
                if (f.exists()) {
                    val v = f.readText().trim().toLongOrNull() ?: 0L
                    if (v > maxKhz) maxKhz = v
                }
            } catch (_: Exception) {}
        }
        return (maxKhz / 1000L).toInt()
    }

    private fun probeGpuRendererOnce(): String {
        cachedGpuRenderer?.let { return it }
        var renderer = ""
        try {
            val display = android.opengl.EGL14.eglGetDisplay(android.opengl.EGL14.EGL_DEFAULT_DISPLAY)
            if (display != android.opengl.EGL14.EGL_NO_DISPLAY) {
                val version = IntArray(2)
                if (android.opengl.EGL14.eglInitialize(display, version, 0, version, 1)) {
                    val attribList = intArrayOf(
                        android.opengl.EGL14.EGL_RENDERABLE_TYPE, android.opengl.EGL14.EGL_OPENGL_ES2_BIT,
                        android.opengl.EGL14.EGL_SURFACE_TYPE, android.opengl.EGL14.EGL_PBUFFER_BIT,
                        android.opengl.EGL14.EGL_NONE
                    )
                    val configs = arrayOfNulls<android.opengl.EGLConfig>(1)
                    val numConfigs = IntArray(1)
                    if (android.opengl.EGL14.eglChooseConfig(display, attribList, 0, configs, 0, 1, numConfigs, 0) &&
                        numConfigs[0] > 0 && configs[0] != null
                    ) {
                        val pbufferAttribs = intArrayOf(
                            android.opengl.EGL14.EGL_WIDTH, 1,
                            android.opengl.EGL14.EGL_HEIGHT, 1,
                            android.opengl.EGL14.EGL_NONE
                        )
                        val surface = android.opengl.EGL14.eglCreatePbufferSurface(display, configs[0], pbufferAttribs, 0)
                        val ctxAttribs = intArrayOf(
                            android.opengl.EGL14.EGL_CONTEXT_CLIENT_VERSION, 2,
                            android.opengl.EGL14.EGL_NONE
                        )
                        val context = android.opengl.EGL14.eglCreateContext(
                            display,
                            configs[0],
                            android.opengl.EGL14.EGL_NO_CONTEXT,
                            ctxAttribs,
                            0
                        )
                        if (surface != android.opengl.EGL14.EGL_NO_SURFACE &&
                            context != android.opengl.EGL14.EGL_NO_CONTEXT
                        ) {
                            try {
                                if (android.opengl.EGL14.eglMakeCurrent(display, surface, surface, context)) {
                                    renderer = android.opengl.GLES20.glGetString(android.opengl.GLES20.GL_RENDERER)?.trim().orEmpty()
                                }
                            } finally {
                                android.opengl.EGL14.eglMakeCurrent(
                                    display,
                                    android.opengl.EGL14.EGL_NO_SURFACE,
                                    android.opengl.EGL14.EGL_NO_SURFACE,
                                    android.opengl.EGL14.EGL_NO_CONTEXT
                                )
                                android.opengl.EGL14.eglDestroySurface(display, surface)
                                android.opengl.EGL14.eglDestroyContext(display, context)
                            }
                        }
                    }
                }
            }
        } catch (_: Exception) {}
        cachedGpuRenderer = renderer
        return renderer
    }

    override fun onStop() {
        super.onStop()
        BytexMediaSessionService.instance?.refreshNotification()
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        BytexMediaSessionService.instance?.refreshNotification()
    }

    private fun handleIncomingMessengerIntent(intent: Intent?, notifyFlutter: Boolean) {
        if (intent == null) return
        val uriThreadId = if (intent.data?.scheme == "cloudex" && intent.data?.host == "chat") {
            intent.data?.lastPathSegment?.trim().orEmpty()
        } else {
            ""
        }
        val rawThreadId = (intent.getStringExtra("extra_open_thread_id")
            ?: intent.getStringExtra("threadId")
            ?: uriThreadId).trim()
        if (rawThreadId.isNotEmpty() && rawThreadId != "social_event") {
            val senderName = (intent.getStringExtra("extra_open_sender_name")
                ?: intent.getStringExtra("senderName")
                ?: "").trim()
            val senderAvatar = (intent.getStringExtra("extra_open_sender_avatar")
                ?: intent.getStringExtra("senderAvatarUrl")
                ?: "").trim()
            intent.removeExtra("extra_open_thread_id")
            intent.removeExtra("threadId")
            intent.removeExtra("extra_open_sender_name")
            intent.removeExtra("extra_open_sender_avatar")
            if (uriThreadId.isNotEmpty()) {
                intent.data = null
            }
            CloudexCallAndChatNotifier.clearUnreadForThread(applicationContext, rawThreadId)
            val payload = mapOf(
                "threadId" to rawThreadId,
                "senderName" to senderName,
                "senderAvatarUrl" to senderAvatar
            )
            if (notifyFlutter && btxChannel != null) {
                mainHandler.post {
                    btxChannel?.invokeMethod("onOpenChatThread", payload)
                }
            } else {
                pendingOpenThreadId = rawThreadId
                pendingOpenChatMeta = payload
            }
        }
        val callId = (intent.getStringExtra(CloudexCallAndChatNotifier.EXTRA_CALL_ID)
            ?: intent.getStringExtra("callId"))?.trim().orEmpty()
        if (callId.isNotEmpty()) {
            val isVideo = if (intent.hasExtra(CloudexCallAndChatNotifier.EXTRA_IS_VIDEO)) {
                intent.getBooleanExtra(CloudexCallAndChatNotifier.EXTRA_IS_VIDEO, false)
            } else {
                intent.getStringExtra("callType") == "video"
            }
            val autoAnswer = intent.getBooleanExtra("extra_auto_answer", false)
            if (autoAnswer) {
                CloudexCallAndChatNotifier.dismissSystemIncomingCall(applicationContext)
            }
            val payload = mapOf<String, Any>(
                "callId" to callId,
                "callerId" to (intent.getStringExtra(CloudexCallAndChatNotifier.EXTRA_CALLER_ID)
                    ?: intent.getStringExtra("callerId") ?: ""),
                "callerName" to (intent.getStringExtra(CloudexCallAndChatNotifier.EXTRA_CALLER_NAME)
                    ?: intent.getStringExtra("callerName") ?: "CloudeX Caller"),
                "isVideo" to isVideo,
                "autoAnswer" to autoAnswer
            )
            intent.removeExtra(CloudexCallAndChatNotifier.EXTRA_CALL_ID)
            intent.removeExtra("callId")
            intent.removeExtra("extra_auto_answer")
            if (notifyFlutter && btxChannel != null) {
                mainHandler.post {
                    btxChannel?.invokeMethod("onIncomingCallAction", payload)
                }
            } else {
                pendingCallAction = payload
            }
        }
    }

    private fun handleIncomingOtaIntent(intent: Intent?, notifyFlutter: Boolean) {
        if (intent == null) return
        val isOtaOpen = intent.getBooleanExtra("open_ota_update", false) ||
            intent.getStringExtra("open_ota_update") == "true" ||
            intent.getStringExtra("type") == "ota_update"
        if (!isOtaOpen) return
        intent.removeExtra("open_ota_update")
        if (intent.getStringExtra("type") == "ota_update") {
            intent.removeExtra("type")
        }
        if (notifyFlutter && btxChannel != null) {
            mainHandler.post {
                btxChannel?.invokeMethod("onOpenOtaUpdate", null)
            }
        } else {
            pendingOpenOtaScreen = true
        }
    }

    private fun handleIncomingMusicPlayerIntent(intent: Intent?, notifyFlutter: Boolean) {
        if (intent == null) return
        val shouldOpen = intent.getBooleanExtra("open_music_player", false)
        if (!shouldOpen) return
        intent.removeExtra("open_music_player")
        if (notifyFlutter && btxChannel != null) {
            mainHandler.post {
                btxChannel?.invokeMethod("onOpenMusicPlayer", null)
            }
        } else {
            pendingOpenMusicPlayer = true
        }
    }

    private fun handleIncomingCallDialIntent(intent: Intent?, notifyFlutter: Boolean) {
        if (intent == null) return
        val uri: Uri = intent.data ?: return
        val isCustomCall = uri.scheme == "cloudex" && uri.host == "call"
        val isHttpsCall = (uri.scheme == "https" || uri.scheme == "http") &&
            uri.host == "cloudex.bytex.work" &&
            (uri.path ?: "").startsWith("/call")
        if (!isCustomCall && !isHttpsCall) return

        var number = uri.getQueryParameter("number").orEmpty().trim()
        if (number.isEmpty() && isHttpsCall) {
            number = uri.lastPathSegment.orEmpty().trim()
        }
        if (number.isEmpty()) return
        val isVideo = uri.getQueryParameter("video") == "true"
        val payload = mapOf<String, Any>("number" to number, "isVideo" to isVideo)
        if (notifyFlutter && btxChannel != null) {
            mainHandler.post {
                btxChannel?.invokeMethod("onIncomingVirtualCallDial", payload)
            }
        } else {
            pendingVirtualCallDial = payload
        }
    }

    private fun handleIncomingBtxIntent(intent: Intent?, notifyFlutter: Boolean) {
        if (intent == null) return
        val action = intent.action ?: return
        if (action != Intent.ACTION_VIEW) return

        val uri: Uri = intent.data ?: return
        if (uri.scheme == "cloudex" || uri.host == "cloudex.bytex.work") return
        try {
            val fileName = resolveDisplayName(uri) ?: "package.btx"
            val targetDir = File(cacheDir, "incoming_btx").apply { mkdirs() }
            val safeName = fileName.replace(Regex("[^a-zA-Z0-9._-]"), "_")
            val destFile = File(targetDir, "${System.currentTimeMillis()}_$safeName")

            contentResolver.openInputStream(uri)?.use { input ->
                FileOutputStream(destFile).use { output ->
                    input.copyTo(output)
                }
            } ?: return

            if (notifyFlutter && btxChannel != null) {
                mainHandler.post {
                    btxChannel?.invokeMethod("onBtxFileReceived", destFile.absolutePath)
                }
            } else {
                pendingBtxFilePath = destFile.absolutePath
            }
        } catch (_: Exception) {
            // Ignore malformed or unreadable URIs
        }
    }

    private fun resolveDisplayName(uri: Uri): String? {
        if (uri.scheme == "content") {
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (idx >= 0) {
                        val name = cursor.getString(idx)
                        if (!name.isNullOrBlank()) return name
                    }
                }
            }
        }
        return uri.lastPathSegment
    }
}
