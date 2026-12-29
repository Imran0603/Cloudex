import AVFoundation
import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, FlutterStreamHandler {

    private var eventSink: FlutterEventSink?
    private var pendingBtxFilePath: String?
    private var btxChannel: FlutterMethodChannel?

    override func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        IosMusicStudioEngine.registerBackgroundOtaRefresh()
        IosMusicStudioEngine.scheduleBackgroundOtaRefresh()
        UNUserNotificationCenter.current().delegate = self
        return super.application(application, didFinishLaunchingWithOptions: launchOptions)
    }

    override func applicationDidEnterBackground(_ application: UIApplication) {
        IosMusicStudioEngine.scheduleBackgroundOtaRefresh()
        super.applicationDidEnterBackground(application)
    }

    override func application(
        _ app: UIApplication,
        open url: URL,
        options: [UIApplication.OpenURLOptionsKey: Any] = [:]
    ) -> Bool {
        if url.pathExtension.lowercased() == "btx" {
            pendingBtxFilePath = url.path
            btxChannel?.invokeMethod("onBtxFileReceived", arguments: url.path)
            return true
        }
        return super.application(app, open: url, options: options)
    }

    func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
        GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

        let messenger = engineBridge.applicationRegistrar.messenger()

        let audioChannel = FlutterMethodChannel(
            name: "com.imran0603.cloudex/audio_player",
            binaryMessenger: messenger
        )
        audioChannel.setMethodCallHandler { [weak self] call, result in
            self?.handleMethodCall(call, result: result)
        }

        let audioEvents = FlutterEventChannel(
            name: "com.imran0603.cloudex/audio_events",
            binaryMessenger: messenger
        )
        audioEvents.setStreamHandler(self)

        btxChannel = FlutterMethodChannel(
            name: "com.imran0603.cloudex/btx_intent",
            binaryMessenger: messenger
        )
        btxChannel?.setMethodCallHandler { [weak self] call, result in
            if call.method == "getInitialBtxFile" {
                let p = self?.pendingBtxFilePath
                self?.pendingBtxFilePath = nil
                result(p)
            } else {
                result(FlutterMethodNotImplemented)
            }
        }

        IosMusicStudioEngine.shared.onEvent = { [weak self] payload in
            self?.eventSink?(payload)
        }
    }

    // MARK: - FlutterStreamHandler

    func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
        self.eventSink = events
        return nil
    }

    func onCancel(withArguments arguments: Any?) -> FlutterError? {
        self.eventSink = nil
        return nil
    }

    // MARK: - MethodChannel Dispatcher (Full Android/iOS Parity)

    private func handleMethodCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        let args = (call.arguments as? [String: Any]) ?? [:]
        let engine = IosMusicStudioEngine.shared

        switch call.method {
        case "getDeviceModel":
            result("Apple \(UIDevice.current.model) (iOS \(UIDevice.current.systemVersion))")

        case "getAppVersion":
            let vName = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.11"
            let vCode = Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "75") ?? 75
            result(["versionName": vName, "versionCode": vCode])

        case "play":
            let url = args["url"] as? String ?? ""
            let trackId = args["trackId"] as? String ?? ""
            let title = args["title"] as? String ?? "CloudeX Music"
            let artist = args["artist"] as? String ?? "Bytex Music Studio"
            let album = args["album"] as? String ?? ""
            let coverUrl = args["coverUrl"] as? String
            let coverPath = args["coverPath"] as? String
            let headers = args["headers"] as? [String: String]
            engine.play(
                url: url,
                trackId: trackId,
                title: title,
                artist: artist,
                album: album,
                coverUrl: coverUrl,
                coverPath: coverPath,
                headers: headers
            )
            result(true)

        case "pause":
            engine.pause()
            result(true)

        case "resume":
            engine.resume()
            result(true)

        case "stop":
            engine.stop()
            result(true)

        case "seek":
            let pos = (args["positionMs"] as? NSNumber)?.int64Value ?? 0
            engine.seek(positionMs: pos)
            result(true)

        case "setLyricsSnippet":
            engine.setLyricsSnippet(args["snippet"] as? String ?? "")
            result(true)

        case "updateMetadata":
            engine.updateMetadata(
                title: args["title"] as? String,
                artist: args["artist"] as? String,
                album: args["album"] as? String,
                coverPath: args["coverPath"] as? String
            )
            result(true)

        case "getPlaybackState":
            result(engine.getPlaybackState())

        case "setAudioDsp":
            engine.setAudioDsp(
                enabled: args["enabled"] as? Bool ?? false,
                bandsDb: (args["bandsDb"] as? [NSNumber])?.map { $0.doubleValue } ?? Array(repeating: 0.0, count: 10),
                bassPunch: (args["bassPunch"] as? NSNumber)?.doubleValue ?? 0.0,
                vocalClarity: (args["vocalClarity"] as? NSNumber)?.doubleValue ?? 0.0,
                soundstage: (args["soundstage"] as? NSNumber)?.doubleValue ?? 0.0,
                preampDb: (args["preampDb"] as? NSNumber)?.doubleValue ?? 0.0,
                subsonicFilter: args["subsonicFilter"] as? Bool ?? true
            )
            result(true)

        case "getAudioDsp":
            result(engine.getAudioDsp())

        case "setBeatSync":
            engine.setBeatSync(
                hapticEnabled: args["hapticEnabled"] as? Bool ?? false,
                flashlightEnabled: args["flashlightEnabled"] as? Bool ?? false,
                hapticIntensity: (args["hapticIntensity"] as? NSNumber)?.doubleValue ?? 0.75,
                flashlightIntensity: (args["flashlightIntensity"] as? NSNumber)?.doubleValue ?? 0.80,
                syncDelayMs: (args["syncDelayMs"] as? NSNumber)?.intValue ?? 0,
                syncMode: args["syncMode"] as? String ?? "melody"
            )
            result(true)

        case "getBeatSync":
            result(engine.getBeatSync())

        case "getBeatSyncCapabilities":
            result(engine.getBeatSyncCapabilities())

        case "requestNotificationPermission":
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) { granted, _ in
                DispatchQueue.main.async { result(granted) }
            }

        case "openNotificationSettings", "openChannelSettings", "openHyperOsPermissionSettings":
            if let settingsUrl = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(settingsUrl, options: [:], completionHandler: nil)
            }
            result(true)

        case "getHyperOsStatus":
            result([
                "isXiaomi": false,
                "isHyperOs": false,
                "hasNotificationPermission": true,
                "hasOverlayPermission": false,
                "ignoringBatteryOptimizations": true,
            ])

        case "openExternalUrl":
            if let urlStr = args["url"] as? String, let url = URL(string: urlStr) {
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
                result(true)
            } else {
                result(false)
            }

        case "requestCallPermissions":
            let needVideo = args["video"] as? Bool ?? false
            AVAudioSession.sharedInstance().requestRecordPermission { micGranted in
                if !needVideo {
                    DispatchQueue.main.async { result(micGranted) }
                    return
                }
                AVCaptureDevice.requestAccess(for: .video) { camGranted in
                    DispatchQueue.main.async { result(micGranted && camGranted) }
                }
            }

        case "startVoiceRecord":
            result(engine.startVoiceRecord())

        case "stopVoiceRecord":
            result(engine.stopVoiceRecord())

        case "cancelVoiceRecord":
            engine.cancelVoiceRecord()
            result(true)

        case "getVoiceAmplitude":
            result(engine.getVoiceAmplitude())

        case "preprocessAudioForAiLyrics":
            let inputPath = args["inputPath"] as? String ?? ""
            let chunkSec = (args["chunkDurationSec"] as? NSNumber)?.doubleValue ?? 24.0
            let overlapSec = (args["overlapSec"] as? NSNumber)?.doubleValue ?? 4.0
            engine.preprocessAudioForAiLyrics(
                inputPath: inputPath,
                chunkDurationSec: chunkSec,
                overlapSec: overlapSec
            ) { payload, error in
                DispatchQueue.main.async {
                    if let payload = payload {
                        result(payload)
                    } else {
                        result(FlutterError(code: "IOS_PREPROCESS_ERR", message: error ?? "Preprocess failed", details: nil))
                    }
                }
            }

        case "cleanupAiLyricsChunks":
            if let dir = args["sessionDir"] as? String, !dir.isEmpty {
                try? FileManager.default.removeItem(atPath: dir)
            }
            result(true)

        case "installApk", "prepareDowngrade":
            result(FlutterError(code: "IOS_UNSUPPORTED", message: "iOS updates are delivered via TestFlight/App Store and Shorebird Code Push.", details: nil))

        case "openFileExternal", "pickGoogleAccount":
            result(nil)

        case "pdfGetPageCount":
            let filePath = args["filePath"] as? String ?? ""
            DispatchQueue.global(qos: .userInitiated).async {
                guard !filePath.isEmpty,
                      let doc = CGPDFDocument(URL(fileURLWithPath: filePath) as CFURL) else {
                    DispatchQueue.main.async {
                        result(FlutterError(code: "PDF_ERROR", message: "Unable to open PDF", details: nil))
                    }
                    return
                }
                let count = doc.numberOfPages
                DispatchQueue.main.async { result(count) }
            }

        case "pdfRenderPage":
            let filePath = args["filePath"] as? String ?? ""
            let pageIndex = (args["pageIndex"] as? NSNumber)?.intValue ?? 0
            let targetWidth = max(320, min(2200, (args["width"] as? NSNumber)?.intValue ?? 1080))
            DispatchQueue.global(qos: .userInitiated).async {
                guard !filePath.isEmpty,
                      let doc = CGPDFDocument(URL(fileURLWithPath: filePath) as CFURL),
                      let page = doc.page(at: pageIndex + 1) else {
                    DispatchQueue.main.async {
                        result(FlutterError(code: "PDF_RENDER_ERROR", message: "Invalid PDF page", details: nil))
                    }
                    return
                }
                let mediaBox = page.getBoxRect(.mediaBox)
                let scale = CGFloat(targetWidth) / max(1.0, mediaBox.width)
                let targetSize = CGSize(
                    width: CGFloat(targetWidth),
                    height: max(1.0, mediaBox.height * scale)
                )
                let renderer = UIGraphicsImageRenderer(size: targetSize)
                let image = renderer.image { ctx in
                    UIColor.white.set()
                    ctx.fill(CGRect(origin: .zero, size: targetSize))
                    ctx.cgContext.translateBy(x: 0, y: targetSize.height)
                    ctx.cgContext.scaleBy(x: scale, y: -scale)
                    ctx.cgContext.drawPDFPage(page)
                }
                if let pngData = image.pngData() {
                    DispatchQueue.main.async { result(FlutterStandardTypedData(bytes: pngData)) }
                } else {
                    DispatchQueue.main.async {
                        result(FlutterError(code: "PDF_ENCODE_ERROR", message: "Failed to encode PDF page", details: nil))
                    }
                }
            }

        default:
            result(FlutterMethodNotImplemented)
        }
    }
}
