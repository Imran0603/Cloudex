import AVFoundation
import BackgroundTasks
import CoreHaptics
import Foundation
import MediaPlayer
import UIKit
import UserNotifications

/// Native iOS engine for Bytex Cloud Music Studio:
/// - Background playback via AVAudioEngine (with 10-band AVAudioUnitEQ) for local files
///   and AVPlayer for remote HTTP streams
/// - Lock Screen, Control Center, AirPods & Dynamic Island via MPNowPlayingInfoCenter
/// - Real-time iPhone Taptic Engine (CoreHaptics) + variable brightness Flashlight sync
/// - Constant-memory AVAssetReader streaming chunker for 20+ min AI Enhanced LRC
/// - Voice note recorder (AVAudioRecorder) & BGTaskScheduler closed-app OTA update alerts
final class IosMusicStudioEngine: NSObject {

    static let shared = IosMusicStudioEngine()

    private let audioEngine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private let eqNode = AVAudioUnitEQ(numberOfBands: 10)
    private var audioFile: AVAudioFile?
    private var streamPlayer: AVPlayer?
    private var streamEndObserver: NSObjectProtocol?
    private var usingStreamPlayer = false

    private var currentTrackId: String = ""
    private var currentTitle: String = "CloudeX Music"
    private var currentArtist: String = "Bytex Music Studio"
    private var currentAlbum: String = ""
    private var currentLyricsSnippet: String = ""
    private var currentDurationMs: Int64 = 0
    private var seekOffsetFrames: AVAudioFramePosition = 0
    private var isPlayingState: Bool = false
    private var positionTimer: Timer?

    // DSP State
    private var dspEnabled: Bool = false
    private var dspBandsDb: [Float] = Array(repeating: 0.0, count: 10)
    private var dspBassPunch: Float = 0.0
    private var dspVocalClarity: Float = 0.0
    private var dspSoundstage: Float = 0.0
    private var dspPreampDb: Float = 0.0
    private var dspSubsonicFilter: Bool = true

    // Beat Sync (CoreHaptics + Variable Flashlight) State
    private var hapticEnabled: Bool = false
    private var flashlightEnabled: Bool = false
    private var hapticIntensity: Float = 0.75
    private var flashlightIntensity: Float = 0.80
    private var syncDelayMs: Int = 0
    private var syncMode: String = "melody"
    private var hapticEngine: CHHapticEngine?
    private var tapInstalled: Bool = false
    private var lastHapticTime: CFAbsoluteTime = 0
    private var lastFlashTime: CFAbsoluteTime = 0
    private var lowEnergyAvg: Float = 0.02
    private var midEnergyAvg: Float = 0.02
    private var torchDecayTimer: Timer?
    private var currentTorchLevel: Float = 0.0

    // Voice Note Recorder
    private var voiceRecorder: AVAudioRecorder?
    private var voiceRecordPath: String?
    private var voiceRecordStartedAt: TimeInterval = 0

    // Event callback to Flutter EventChannel
    var onEvent: (([String: Any]) -> Void)?

    private let eqFrequencies: [Float] = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]

    private override init() {
        super.init()
        setupAudioEngine()
        setupRemoteCommandCenter()
        prepareHaptics()
    }

    private func setupAudioEngine() {
        audioEngine.attach(playerNode)
        audioEngine.attach(eqNode)

        for i in 0..<min(eqNode.bands.count, eqFrequencies.count) {
            let band = eqNode.bands[i]
            band.filterType = (i == 0) ? .lowShelf : ((i == 9) ? .highShelf : .parametric)
            band.frequency = eqFrequencies[i]
            band.bandwidth = 1.15
            band.gain = 0.0
            band.bypass = false
        }
        eqNode.bypass = true

        audioEngine.connect(playerNode, to: eqNode, format: nil)
        audioEngine.connect(eqNode, to: audioEngine.mainMixerNode, format: nil)
    }

    private func activateAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, options: [.allowAirPlay, .allowBluetoothA2DP])
            try session.setActive(true)
        } catch {
            NSLog("[CloudeX iOS Audio] AudioSession error: \(error.localizedDescription)")
        }
    }

    private func setupRemoteCommandCenter() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.isEnabled = true
        center.playCommand.addTarget { [weak self] _ in
            self?.resume()
            return .success
        }
        center.pauseCommand.isEnabled = true
        center.pauseCommand.addTarget { [weak self] _ in
            self?.pause()
            return .success
        }
        center.togglePlayPauseCommand.isEnabled = true
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            guard let self = self else { return .commandFailed }
            if self.isPlayingState { self.pause() } else { self.resume() }
            return .success
        }
        center.nextTrackCommand.isEnabled = true
        center.nextTrackCommand.addTarget { [weak self] _ in
            self?.emitEvent(["event": "mediaAction", "action": "next"])
            return .success
        }
        center.previousTrackCommand.isEnabled = true
        center.previousTrackCommand.addTarget { [weak self] _ in
            self?.emitEvent(["event": "mediaAction", "action": "previous"])
            return .success
        }
        center.changePlaybackPositionCommand.isEnabled = true
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let posEvent = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            self?.seek(positionMs: Int64(posEvent.positionTime * 1000.0))
            return .success
        }
    }

    // MARK: - Playback Controls

    func play(
        url: String,
        trackId: String,
        title: String,
        artist: String,
        album: String,
        coverUrl: String?,
        coverPath: String?,
        headers: [String: String]?
    ) {
        stopInternal(emitState: false)
        activateAudioSession()

        currentTrackId = trackId
        currentTitle = title.isEmpty ? "CloudeX Music" : title
        currentArtist = artist.isEmpty ? "Bytex Music Studio" : artist
        currentAlbum = album
        currentLyricsSnippet = ""
        seekOffsetFrames = 0

        let isRemote = url.hasPrefix("http://") || url.hasPrefix("https://")
        if !isRemote {
            let fileURL = url.hasPrefix("file://") ? URL(string: url)! : URL(fileURLWithPath: url)
            do {
                let file = try AVAudioFile(forReading: fileURL)
                audioFile = file
                usingStreamPlayer = false
                let sr = file.processingFormat.sampleRate
                currentDurationMs = sr > 0 ? Int64((Double(file.length) / sr) * 1000.0) : 0

                audioEngine.disconnectNodeInput(eqNode)
                audioEngine.disconnectNodeInput(audioEngine.mainMixerNode)
                audioEngine.connect(playerNode, to: eqNode, format: file.processingFormat)
                audioEngine.connect(eqNode, to: audioEngine.mainMixerNode, format: file.processingFormat)

                applyEqParameters()
                updateBeatSyncTap()

                if !audioEngine.isRunning {
                    try audioEngine.start()
                }
                playerNode.scheduleFile(file, at: nil) { [weak self] in
                    DispatchQueue.main.async {
                        guard let self = self, self.isPlayingState else { return }
                        let pos = self.currentPositionMs()
                        if self.currentDurationMs > 0 && pos >= self.currentDurationMs - 400 {
                            self.isPlayingState = false
                            self.setTorchLevel(0.0)
                            self.emitState(isPlaying: false, isBuffering: false, isCompleted: true)
                        }
                    }
                }
                playerNode.play()
                isPlayingState = true
                startPositionTimer()
                updateNowPlayingInfo(coverPath: coverPath)
                emitState(isPlaying: true, isBuffering: false, isCompleted: false)
                return
            } catch {
                NSLog("[CloudeX iOS Audio] AVAudioFile fallback to AVPlayer: \(error.localizedDescription)")
            }
        }

        // Remote HTTP stream (or format fallback) via AVPlayer
        guard let mediaURL = isRemote ? URL(string: url) : URL(fileURLWithPath: url) else {
            emitState(isPlaying: false, isBuffering: false, isCompleted: false)
            return
        }
        usingStreamPlayer = true
        var options: [String: Any] = [:]
        if let hdrs = headers, !hdrs.isEmpty {
            options["AVURLAssetHTTPHeaderFieldsKey"] = hdrs
        }
        let asset = AVURLAsset(url: mediaURL, options: options)
        let item = AVPlayerItem(asset: asset)
        let player = AVPlayer(playerItem: item)
        streamPlayer = player

        streamEndObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            guard let self = self else { return }
            self.isPlayingState = false
            self.setTorchLevel(0.0)
            self.emitState(isPlaying: false, isBuffering: false, isCompleted: true)
        }

        player.play()
        isPlayingState = true
        startPositionTimer()
        updateNowPlayingInfo(coverPath: coverPath)
        emitState(isPlaying: true, isBuffering: false, isCompleted: false)
    }

    func pause() {
        isPlayingState = false
        if usingStreamPlayer {
            streamPlayer?.pause()
        } else {
            playerNode.pause()
        }
        setTorchLevel(0.0)
        updateNowPlayingInfo(coverPath: nil)
        emitState(isPlaying: false, isBuffering: false, isCompleted: false)
    }

    func resume() {
        activateAudioSession()
        if usingStreamPlayer {
            streamPlayer?.play()
        } else {
            if !audioEngine.isRunning {
                try? audioEngine.start()
            }
            playerNode.play()
        }
        isPlayingState = true
        updateNowPlayingInfo(coverPath: nil)
        emitState(isPlaying: true, isBuffering: false, isCompleted: false)
    }

    func stop() {
        stopInternal(emitState: true)
    }

    private func stopInternal(emitState shouldEmit: Bool) {
        positionTimer?.invalidate()
        positionTimer = nil
        isPlayingState = false
        setTorchLevel(0.0)

        if let obs = streamEndObserver {
            NotificationCenter.default.removeObserver(obs)
            streamEndObserver = nil
        }
        streamPlayer?.pause()
        streamPlayer = nil

        playerNode.stop()
        audioFile = nil
        seekOffsetFrames = 0
        currentDurationMs = 0

        if shouldEmit {
            emitState(isPlaying: false, isBuffering: false, isCompleted: false)
        }
    }

    func seek(positionMs: Int64) {
        let clampedMs = max(0, positionMs)
        if usingStreamPlayer {
            let target = CMTime(value: clampedMs, timescale: 1000)
            streamPlayer?.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
        } else if let file = audioFile {
            let sr = file.processingFormat.sampleRate
            let targetFrame = AVAudioFramePosition((Double(clampedMs) / 1000.0) * sr)
            let safeFrame = min(max(0, targetFrame), max(0, file.length - 1))
            let remainingFrames = AVAudioFrameCount(max(0, file.length - safeFrame))
            let wasPlaying = isPlayingState
            playerNode.stop()
            seekOffsetFrames = safeFrame
            if remainingFrames > 0 {
                playerNode.scheduleSegment(
                    file,
                    startingFrame: safeFrame,
                    frameCount: remainingFrames,
                    at: nil,
                    completionHandler: nil
                )
                if wasPlaying {
                    playerNode.play()
                }
            }
        }
        emitPosition()
        updateNowPlayingInfo(coverPath: nil)
    }

    func setLyricsSnippet(_ snippet: String) {
        currentLyricsSnippet = snippet
        updateNowPlayingInfo(coverPath: nil)
    }

    func updateMetadata(title: String?, artist: String?, album: String?, coverPath: String?) {
        if let t = title, !t.isEmpty { currentTitle = t }
        if let a = artist, !a.isEmpty { currentArtist = a }
        if let al = album { currentAlbum = al }
        updateNowPlayingInfo(coverPath: coverPath)
    }

    func currentPositionMs() -> Int64 {
        if usingStreamPlayer {
            guard let player = streamPlayer else { return 0 }
            let sec = CMTimeGetSeconds(player.currentTime())
            return sec.isFinite ? Int64(max(0.0, sec) * 1000.0) : 0
        }
        guard let file = audioFile,
              let nodeTime = playerNode.lastRenderTime,
              let playerTime = playerNode.playerTime(forNodeTime: nodeTime) else {
            return Int64((Double(seekOffsetFrames) / max(1.0, audioFile?.processingFormat.sampleRate ?? 44100.0)) * 1000.0)
        }
        let frames = seekOffsetFrames + playerTime.sampleTime
        let sec = Double(frames) / max(1.0, file.processingFormat.sampleRate)
        return Int64(max(0.0, sec) * 1000.0)
    }

    func getPlaybackState() -> [String: Any] {
        var dur = currentDurationMs
        if usingStreamPlayer, let item = streamPlayer?.currentItem {
            let dSec = CMTimeGetSeconds(item.duration)
            if dSec.isFinite && dSec > 0 {
                dur = Int64(dSec * 1000.0)
                currentDurationMs = dur
            }
        }
        return [
            "isPlaying": isPlayingState,
            "positionMs": currentPositionMs(),
            "durationMs": dur,
            "trackId": currentTrackId,
        ]
    }

    private func startPositionTimer() {
        positionTimer?.invalidate()
        positionTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            self?.emitPosition()
        }
    }

    private func emitPosition() {
        let st = getPlaybackState()
        emitEvent([
            "event": "position",
            "positionMs": st["positionMs"] ?? 0,
            "durationMs": st["durationMs"] ?? 0,
        ])
    }

    private func emitState(isPlaying: Bool, isBuffering: Bool, isCompleted: Bool) {
        emitEvent([
            "event": "stateChange",
            "isPlaying": isPlaying,
            "isBuffering": isBuffering,
            "isCompleted": isCompleted,
        ])
    }

    private func emitEvent(_ payload: [String: Any]) {
        DispatchQueue.main.async { [weak self] in
            self?.onEvent?(payload)
        }
    }

    private func updateNowPlayingInfo(coverPath: String?) {
        var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
        info[MPMediaItemPropertyTitle] = currentTitle
        info[MPMediaItemPropertyArtist] = currentLyricsSnippet.isEmpty ? currentArtist : currentLyricsSnippet
        if !currentAlbum.isEmpty {
            info[MPMediaItemPropertyAlbumTitle] = currentAlbum
        }
        info[MPMediaItemPropertyPlaybackDuration] = Double(currentDurationMs) / 1000.0
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = Double(currentPositionMs()) / 1000.0
        info[MPNowPlayingInfoPropertyPlaybackRate] = isPlayingState ? 1.0 : 0.0

        if let path = coverPath, !path.isEmpty, let img = UIImage(contentsOfFile: path) {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    // MARK: - 10-Band EQ & Multi-Stem Warmth

    func setAudioDsp(
        enabled: Bool,
        bandsDb: [Double],
        bassPunch: Double,
        vocalClarity: Double,
        soundstage: Double,
        preampDb: Double,
        subsonicFilter: Bool
    ) {
        dspEnabled = enabled
        for i in 0..<10 {
            let v = i < bandsDb.count ? Float(bandsDb[i]) : 0.0
            dspBandsDb[i] = max(-12.0, min(12.0, v))
        }
        dspBassPunch = max(0.0, min(1.0, Float(bassPunch)))
        dspVocalClarity = max(0.0, min(1.0, Float(vocalClarity)))
        dspSoundstage = max(0.0, min(1.0, Float(soundstage)))
        dspPreampDb = max(-6.0, min(6.0, Float(preampDb)))
        dspSubsonicFilter = subsonicFilter
        applyEqParameters()
    }

    func getAudioDsp() -> [String: Any] {
        return [
            "enabled": dspEnabled,
            "bandsDb": dspBandsDb.map { Double($0) },
            "bassPunch": Double(dspBassPunch),
            "vocalClarity": Double(dspVocalClarity),
            "soundstage": Double(dspSoundstage),
            "preampDb": Double(dspPreampDb),
            "subsonicFilter": dspSubsonicFilter,
        ]
    }

    private func applyEqParameters() {
        eqNode.bypass = !dspEnabled
        eqNode.globalGain = dspEnabled ? dspPreampDb : 0.0
        for i in 0..<min(eqNode.bands.count, 10) {
            var g = dspBandsDb[i]
            // Preserve warm vocal chest & presence without muddying lows
            if i == 1 { g += dspBassPunch * 2.2 }
            if i == 2 { g += dspVocalClarity * 0.9 }
            if i == 6 { g += dspVocalClarity * 2.4 }
            if i == 8 { g += dspSoundstage * 1.4 }
            eqNode.bands[i].gain = max(-12.0, min(12.0, g))
        }
    }

    // MARK: - CoreHaptics (Taptic Engine) & Smooth Variable Flashlight Sync

    private func prepareHaptics() {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        do {
            hapticEngine = try CHHapticEngine()
            hapticEngine?.resetHandler = { [weak self] in
                try? self?.hapticEngine?.start()
            }
            try hapticEngine?.start()
        } catch {
            hapticEngine = nil
        }
    }

    func setBeatSync(
        hapticEnabled: Bool,
        flashlightEnabled: Bool,
        hapticIntensity: Double,
        flashlightIntensity: Double,
        syncDelayMs: Int,
        syncMode: String
    ) {
        let prevFlash = self.flashlightIntensity
        let prevHaptic = self.hapticIntensity
        self.hapticEnabled = hapticEnabled
        self.flashlightEnabled = flashlightEnabled
        self.hapticIntensity = Float(max(0.15, min(1.0, hapticIntensity)))
        self.flashlightIntensity = Float(max(0.15, min(1.0, flashlightIntensity)))
        self.syncDelayMs = max(-200, min(200, syncDelayMs))
        self.syncMode = syncMode

        if !flashlightEnabled {
            setTorchLevel(0.0)
        } else if abs(self.flashlightIntensity - prevFlash) >= 0.04 {
            // Live brightness slider preview
            triggerSmoothTorchFlash(peakNormalized: 1.0)
        }
        if hapticEnabled && abs(self.hapticIntensity - prevHaptic) >= 0.04 {
            playHapticPulse(intensity: self.hapticIntensity, sharpness: 0.55)
        }
        updateBeatSyncTap()
    }

    func getBeatSync() -> [String: Any] {
        return [
            "hapticEnabled": hapticEnabled,
            "flashlightEnabled": flashlightEnabled,
            "hapticIntensity": Double(hapticIntensity),
            "flashlightIntensity": Double(flashlightIntensity),
            "syncDelayMs": syncDelayMs,
            "syncMode": syncMode,
        ]
    }

    func getBeatSyncCapabilities() -> [String: Bool] {
        let hasTorch = AVCaptureDevice.default(for: .video)?.hasTorch ?? false
        let supportsHaptics = CHHapticEngine.capabilitiesForHardware().supportsHaptics
        return [
            "hasVibrator": supportsHaptics,
            "hasAmplitudeControl": supportsHaptics,
            "hasFlashlight": hasTorch,
            "hasVariableTorch": hasTorch,
        ]
    }

    private func updateBeatSyncTap() {
        let needTap = (hapticEnabled || flashlightEnabled) && !usingStreamPlayer
        if needTap && !tapInstalled {
            let format = audioEngine.mainMixerNode.outputFormat(forBus: 0)
            guard format.sampleRate > 0 else { return }
            audioEngine.mainMixerNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
                self?.analyzeAudioBufferForSync(buffer)
            }
            tapInstalled = true
        } else if !needTap && tapInstalled {
            audioEngine.mainMixerNode.removeTap(onBus: 0)
            tapInstalled = false
        }
    }

    private func analyzeAudioBufferForSync(_ buffer: AVAudioPCMBuffer) {
        guard isPlayingState, let channelData = buffer.floatChannelData else { return }
        let frameCount = Int(buffer.frameLength)
        guard frameCount > 0 else { return }
        let samples = channelData[0]

        var lowAcc: Float = 0
        var midAcc: Float = 0
        var lpState: Float = 0
        let alpha: Float = 0.035

        for i in 0..<frameCount {
            let s = samples[i]
            lpState += alpha * (s - lpState)
            let hp = s - lpState
            lowAcc += lpState * lpState
            midAcc += hp * hp
        }

        let lowRms = sqrt(lowAcc / Float(frameCount))
        let midRms = sqrt(midAcc / Float(frameCount))
        lowEnergyAvg = 0.90 * lowEnergyAvg + 0.10 * lowRms
        midEnergyAvg = 0.90 * midEnergyAvg + 0.10 * midRms

        let bassDom = lowRms / (lowRms + midRms + 1e-5)
        let now = CFAbsoluteTimeGetCurrent()
        let kickThreshold: Float = bassDom > 0.62 ? 1.85 : 1.55
        let isKick = lowRms > max(0.035, lowEnergyAvg * kickThreshold)
        let isMelody = midRms > max(0.025, midEnergyAvg * 1.45)

        if hapticEnabled && (now - lastHapticTime) >= (bassDom > 0.62 ? 0.23 : 0.15) {
            if syncMode == "beat" && isKick {
                lastHapticTime = now
                playHapticPulse(intensity: min(1.0, hapticIntensity * (lowRms / max(0.08, lowEnergyAvg * 2.2))), sharpness: 0.22)
            } else if syncMode != "beat" && isMelody {
                lastHapticTime = now
                playHapticPulse(intensity: min(1.0, hapticIntensity * (midRms / max(0.06, midEnergyAvg * 2.0))), sharpness: 0.72)
            } else if syncMode == "melody" && isKick {
                lastHapticTime = now
                playHapticPulse(intensity: min(1.0, hapticIntensity * 0.85), sharpness: 0.25)
            }
        }

        if flashlightEnabled && (now - lastFlashTime) >= (bassDom > 0.62 ? 0.24 : 0.16) {
            if (syncMode == "beat" && isKick) || (syncMode != "beat" && (isMelody || isKick)) {
                lastFlashTime = now
                let weight: Float = isMelody ? 0.85 : 1.0
                DispatchQueue.main.async { [weak self] in
                    self?.triggerSmoothTorchFlash(peakNormalized: weight)
                }
            }
        }
    }

    private func playHapticPulse(intensity: Float, sharpness: Float) {
        guard let engine = hapticEngine else {
            DispatchQueue.main.async {
                UIImpactFeedbackGenerator(style: sharpness < 0.4 ? .heavy : .light).impactOccurred(intensity: CGFloat(intensity))
            }
            return
        }
        let intParam = CHHapticEventParameter(parameterID: .hapticIntensity, value: max(0.15, min(1.0, intensity)))
        let sharpParam = CHHapticEventParameter(parameterID: .hapticSharpness, value: max(0.05, min(1.0, sharpness)))
        let event = CHHapticEvent(eventType: .hapticTransient, parameters: [intParam, sharpParam], relativeTime: 0)
        do {
            let pattern = try CHHapticPattern(events: [event], parameters: [])
            let player = try engine.makePlayer(withPattern: pattern)
            try player.start(atTime: CHHapticTimeImmediate)
        } catch {}
    }

    private func triggerSmoothTorchFlash(peakNormalized: Float) {
        let perceptualCeiling = max(0.04, powf(flashlightIntensity, 1.45))
        let peak = max(0.02, min(1.0, perceptualCeiling * peakNormalized))
        currentTorchLevel = peak
        setTorchLevel(peak)

        torchDecayTimer?.invalidate()
        torchDecayTimer = Timer.scheduledTimer(withTimeInterval: 0.022, repeats: true) { [weak self] timer in
            guard let self = self else {
                timer.invalidate()
                return
            }
            self.currentTorchLevel *= 0.72
            if self.currentTorchLevel < 0.025 {
                self.currentTorchLevel = 0.0
                self.setTorchLevel(0.0)
                timer.invalidate()
            } else {
                self.setTorchLevel(self.currentTorchLevel)
            }
        }
    }

    private func setTorchLevel(_ level: Float) {
        guard let device = AVCaptureDevice.default(for: .video), device.hasTorch else { return }
        do {
            try device.lockForConfiguration()
            if level <= 0.01 {
                if device.torchMode != .off {
                    device.torchMode = .off
                }
            } else {
                try device.setTorchModeOn(level: max(0.01, min(1.0, level)))
            }
            device.unlockForConfiguration()
        } catch {}
    }

    // MARK: - Voice Note Recorder (iMessage)

    func startVoiceRecord() -> String? {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth])
        try? session.setActive(true)

        let path = NSTemporaryDirectory() + "cloudex_voice_\(Int(Date().timeIntervalSince1970 * 1000)).m4a"
        let url = URL(fileURLWithPath: path)
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 44100,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
        ]
        do {
            let recorder = try AVAudioRecorder(url: url, settings: settings)
            recorder.isMeteringEnabled = true
            recorder.record()
            voiceRecorder = recorder
            voiceRecordPath = path
            voiceRecordStartedAt = Date().timeIntervalSince1970
            return path
        } catch {
            return nil
        }
    }

    func stopVoiceRecord() -> [String: Any]? {
        guard let rec = voiceRecorder, let path = voiceRecordPath else { return nil }
        rec.stop()
        voiceRecorder = nil
        let durMs = Int((Date().timeIntervalSince1970 - voiceRecordStartedAt) * 1000.0)
        return ["path": path, "durationMs": max(0, durMs)]
    }

    func cancelVoiceRecord() {
        voiceRecorder?.stop()
        voiceRecorder = nil
        if let path = voiceRecordPath {
            try? FileManager.default.removeItem(atPath: path)
        }
        voiceRecordPath = nil
    }

    func getVoiceAmplitude() -> Double {
        guard let rec = voiceRecorder else { return 0.0 }
        rec.updateMeters()
        let db = rec.averagePower(forChannel: 0)
        return Double(max(0.0, min(1.0, (db + 55.0) / 55.0)))
    }

    // MARK: - Constant-Memory Streaming AVAssetReader Chunker (20+ min Safe AI LRC)

    func preprocessAudioForAiLyrics(
        inputPath: String,
        chunkDurationSec: Double,
        overlapSec: Double,
        completion: @escaping ([String: Any]?, String?) -> Void
    ) {
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let url = URL(fileURLWithPath: inputPath)
                let asset = AVURLAsset(url: url)
                guard let track = asset.tracks(withMediaType: .audio).first else {
                    completion(nil, "No audio track found in file.")
                    return
                }

                let reader = try AVAssetReader(asset: asset)
                let outputSettings: [String: Any] = [
                    AVFormatIDKey: kAudioFormatLinearPCM,
                    AVSampleRateKey: 16000,
                    AVNumberOfChannelsKey: 1,
                    AVLinearPCMBitDepthKey: 16,
                    AVLinearPCMIsBigEndianKey: false,
                    AVLinearPCMIsFloatKey: false,
                    AVLinearPCMIsNonInterleaved: false,
                ]
                let output = AVAssetReaderTrackOutput(track: track, outputSettings: outputSettings)
                reader.add(output)
                guard reader.startReading() else {
                    completion(nil, "Unable to decode audio track.")
                    return
                }

                let sessionDir = NSTemporaryDirectory() + "ai_lrc_\(Int(Date().timeIntervalSince1970 * 1000))"
                try FileManager.default.createDirectory(atPath: sessionDir, withIntermediateDirectories: true)

                let sampleRate = 16000
                let chunkSamples = max(sampleRate * 4, Int(chunkDurationSec * Double(sampleRate)))
                let overlapSamples = min(chunkSamples / 3, max(0, Int(overlapSec * Double(sampleRate))))
                let envHopSamples = sampleRate / 20 // 20 Hz envelope (50 ms bins)

                var ringBuffer = [Int16]()
                ringBuffer.reserveCapacity(chunkSamples + 4096)
                var totalDecodedSamples: Int64 = 0
                var chunkStartSample: Int64 = 0
                var chunkIdx = 0
                var chunksOut = [[String: Any]]()
                var vocalEnvelope = [Int]()
                var envAccSq: Double = 0
                var envCount = 0

                func flushChunk(_ samples: [Int16], startSample: Int64) throws {
                    guard !samples.isEmpty else { return }
                    let wavPath = "\(sessionDir)/chunk_\(String(format: "%03d", chunkIdx)).wav"
                    var sumSq: Double = 0
                    for s in samples {
                        let f = Double(s) / 32768.0
                        sumSq += f * f
                    }
                    let rms = sqrt(sumSq / Double(samples.count))
                    try Self.writePcm16MonoWav(samples: samples, sampleRate: sampleRate, toPath: wavPath)
                    let startSec = Double(startSample) / Double(sampleRate)
                    let durSec = Double(samples.count) / Double(sampleRate)
                    chunksOut.append([
                        "index": chunkIdx,
                        "path": wavPath,
                        "rawPath": wavPath,
                        "eqPath": wavPath,
                        "startSec": startSec,
                        "durationSec": durSec,
                        "rawRms": rms,
                        "vocalRms": rms,
                    ])
                    chunkIdx += 1
                }

                while let sampleBuffer = output.copyNextSampleBuffer() {
                    if let block = CMSampleBufferGetDataBuffer(sampleBuffer) {
                        var length = 0
                        var dataPtr: UnsafeMutablePointer<Int8>?
                        if CMBlockBufferGetDataPointer(block, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: &length, dataPointerOut: &dataPtr) == kCMBlockBufferNoErr,
                           let ptr = dataPtr, length > 1 {
                            let count = length / 2
                            ptr.withMemoryRebound(to: Int16.self, capacity: count) { int16Ptr in
                                for i in 0..<count {
                                    let s = int16Ptr[i]
                                    ringBuffer.append(s)
                                    let f = Double(s) / 32768.0
                                    envAccSq += f * f
                                    envCount += 1
                                    if envCount >= envHopSamples {
                                        let rms = sqrt(envAccSq / Double(envCount))
                                        vocalEnvelope.append(min(100, Int((rms * 420.0).rounded())))
                                        envAccSq = 0
                                        envCount = 0
                                    }
                                }
                            }
                            totalDecodedSamples += Int64(count)
                            while ringBuffer.count >= chunkSamples {
                                let slice = Array(ringBuffer.prefix(chunkSamples))
                                try flushChunk(slice, startSample: chunkStartSample)
                                let step = chunkSamples - overlapSamples
                                ringBuffer.removeFirst(step)
                                chunkStartSample += Int64(step)
                            }
                        }
                    }
                }

                if ringBuffer.count >= sampleRate {
                    try flushChunk(ringBuffer, startSample: chunkStartSample)
                }

                let durationSec = Double(totalDecodedSamples) / Double(sampleRate)
                completion([
                    "sessionDir": sessionDir,
                    "durationSec": durationSec,
                    "sampleRate": sampleRate,
                    "envelopeHopSec": 0.05,
                    "vocalEnvelope": vocalEnvelope,
                    "chunks": chunksOut,
                ], nil)
            } catch {
                completion(nil, error.localizedDescription)
            }
        }
    }

    private static func writePcm16MonoWav(samples: [Int16], sampleRate: Int, toPath: String) throws {
        let dataSize = UInt32(samples.count * 2)
        var data = Data(capacity: 44 + Int(dataSize))
        func appendLE<T: FixedWidthInteger>(_ v: T) {
            var le = v.littleEndian
            withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
        }
        data.append(contentsOf: "RIFF".utf8)
        appendLE(UInt32(36) + dataSize)
        data.append(contentsOf: "WAVEfmt ".utf8)
        appendLE(UInt32(16))
        appendLE(UInt16(1)) // PCM
        appendLE(UInt16(1)) // Mono
        appendLE(UInt32(sampleRate))
        appendLE(UInt32(sampleRate * 2))
        appendLE(UInt16(2))
        appendLE(UInt16(16))
        data.append(contentsOf: "data".utf8)
        appendLE(dataSize)
        samples.withUnsafeBufferPointer { buf in
            data.append(buf)
        }
        try data.write(to: URL(fileURLWithPath: toPath), options: .atomic)
    }

    // MARK: - Closed-App iOS Background OTA Check (BGTaskScheduler)

    static let otaBgTaskId = "com.imran0603.cloudex.ota_check"

    static func registerBackgroundOtaRefresh() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: otaBgTaskId, using: nil) { task in
            guard let refreshTask = task as? BGAppRefreshTask else { return }
            scheduleBackgroundOtaRefresh()
            checkOtaManifestAndNotify { success in
                refreshTask.setTaskCompleted(success: success)
            }
        }
    }

    static func scheduleBackgroundOtaRefresh() {
        let req = BGAppRefreshTaskRequest(identifier: otaBgTaskId)
        req.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(req)
    }

    static func checkOtaManifestAndNotify(completion: @escaping (Bool) -> Void) {
        guard let url = URL(string: "https://cloudex.bytex.work/api/ota/version") else {
            completion(false)
            return
        }
        let installedCode = Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0") ?? 0
        let lastNotified = UserDefaults.standard.integer(forKey: "flutter.last_notified_ota_version_code")

        URLSession.shared.dataTask(with: url) { data, response, _ in
            guard let data = data,
                  let httpRes = response as? HTTPURLResponse,
                  httpRes.statusCode == 200,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let remoteCode = json["versionCode"] as? Int,
                  let remoteVer = json["version"] as? String else {
                completion(false)
                return
            }
            if remoteCode > installedCode && remoteCode > lastNotified {
                let content = UNMutableNotificationContent()
                content.title = "CloudeX Update Available (v\(remoteVer))"
                content.body = (json["releaseNotes"] as? String)?.isEmpty == false
                    ? (json["releaseNotes"] as! String)
                    : "A new CloudeX version v\(remoteVer) is ready."
                content.sound = .default
                let req = UNNotificationRequest(identifier: "cloudex_ota_\(remoteCode)", content: content, trigger: nil)
                UNUserNotificationCenter.current().add(req, withCompletionHandler: nil)
                UserDefaults.standard.set(remoteCode, forKey: "flutter.last_notified_ota_version_code")
            }
            completion(true)
        }.resume()
    }
}
