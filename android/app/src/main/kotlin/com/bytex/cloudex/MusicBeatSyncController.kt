package com.bytex.cloudex

import android.content.Context
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.media.AudioAttributes
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.Process
import android.os.SystemClock
import android.os.VibrationAttributes
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import java.util.ArrayDeque
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.roundToInt

/**
 * Hardware musical sync scheduler for Bytex Music Studio.
 *
 * Consumes 40 Hz (25 ms) separated melody, bass kick, and snare frames from [SubwooferAudioProcessor],
 * locks them to Media3's AudioTrack speaker clock, and synthesizes physically distinct tactile
 * gestures (hardware VibrationEffect primitives + multi-shape waveforms) and high-contrast,
 * dark-gated flashlight choreography on the rear camera torch.
 */
class MusicBeatSyncController(context: Context) {

    private class MusicalFrame(
        val mediaTimeUs: Long,
        val bassEnv: Double,
        val melodyEnv: Double,
        val percEnv: Double,
        val melodyOnset: Double,
        val melodyPitchNorm: Double,
        val kickStrength: Double,
        val snareStrength: Double,
        val isKick: Boolean,
        val isSnare: Boolean,
        val isMelodyNote: Boolean,
        val melodyNoteStrength: Double,
        val bassDominance: Double,
        var hapticDone: Boolean = false,
        var flashDone: Boolean = false
    )

    private val appContext = context.applicationContext
    private val handlerThread =
        HandlerThread("BytexBeatSync", Process.THREAD_PRIORITY_MORE_FAVORABLE).apply { start() }
    private val syncHandler = Handler(handlerThread.looper)

    private val queueLock = Any()
    private val frameQueue = ArrayDeque<MusicalFrame>(MAX_QUEUED_FRAMES)
    private var loopScheduled = false

    private val clockLock = Any()
    private var clockMediaPosUs: Long = Long.MIN_VALUE
    private var clockRealtimeMs: Long = 0L
    private var clockSpeed: Float = 1.0f

    @Volatile
    private var hapticEnabled = false

    @Volatile
    private var flashlightEnabled = false

    @Volatile
    private var hapticIntensity = 0.75

    @Volatile
    private var flashlightIntensity = 0.80

    @Volatile
    private var syncOffsetMs = DEFAULT_SYNC_OFFSET_MS

    @Volatile
    private var syncMode = SYNC_MODE_BEAT

    @Volatile
    private var isPlaying = false

    @Volatile
    private var released = false

    private val vibrator: Vibrator? = resolveVibrator(appContext)
    private val hasVibrator: Boolean = try {
        vibrator?.hasVibrator() == true
    } catch (_: Exception) {
        false
    }
    private val hasAmplitudeControl: Boolean = if (!hasVibrator) {
        false
    } else {
        try {
            vibrator?.hasAmplitudeControl() == true
        } catch (_: Exception) {
            false
        }
    }
    private val supportsClick: Boolean = hasVibrator &&
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.R &&
        checkPrimitivesR(vibrator, VibrationEffect.Composition.PRIMITIVE_CLICK)
    private val supportsTick: Boolean = hasVibrator &&
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.R &&
        checkPrimitivesR(vibrator, VibrationEffect.Composition.PRIMITIVE_TICK)
    private val supportsQuickRise: Boolean = hasVibrator &&
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.R &&
        checkPrimitivesR(vibrator, VibrationEffect.Composition.PRIMITIVE_QUICK_RISE)
    private val supportsSlowRise: Boolean = hasVibrator &&
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.R &&
        checkPrimitivesR(vibrator, VibrationEffect.Composition.PRIMITIVE_SLOW_RISE)
    private val supportsQuickFall: Boolean = hasVibrator &&
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.R &&
        checkPrimitivesR(vibrator, VibrationEffect.Composition.PRIMITIVE_QUICK_FALL)
    private val supportsThud: Boolean = hasVibrator &&
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
        checkPrimitivesS(vibrator, VibrationEffect.Composition.PRIMITIVE_THUD)
    private val supportsLowTick: Boolean = hasVibrator &&
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
        checkPrimitivesS(vibrator, VibrationEffect.Composition.PRIMITIVE_LOW_TICK)
    private val supportsSpin: Boolean = hasVibrator &&
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
        checkPrimitivesS(vibrator, VibrationEffect.Composition.PRIMITIVE_SPIN)

    private val cameraManager: CameraManager? = try {
        appContext.getSystemService(Context.CAMERA_SERVICE) as? CameraManager
    } catch (_: Exception) {
        null
    }
    private val torchInfo = resolveTorchInfo(cameraManager)
    private val flashCameraId: String? = torchInfo.cameraId
    private val maxTorchLevel: Int = torchInfo.maxLevel

    // Accessed strictly on handlerThread
    private var lastHapticMediaUs: Long = Long.MIN_VALUE
    private var lastFlashMediaUs: Long = Long.MIN_VALUE
    private var lastTorchLevel = 0
    private var torchOn = false
    private var hapticsActiveNow = false
    private var hapticBusyUntilRtMs = 0L
    private var lastHapticVoice = VOICE_NONE
    private var lastMelodyNoteRtMs = 0L
    private var lastKickRtMs = 0L
    private var lastSustainPulseRtMs = 0L
    private var lastMelodyPitch = 0.45
    private var lastSliderPreviewRtMs = 0L

    // 60 Hz smooth bright-to-dim torch animation envelope state
    private var torchAnimActive = false
    private var torchAnimStartLevel = 0
    private var torchAnimPeakLevel = 0
    private var torchAnimStartRtMs = 0L
    private var torchAnimAttackMs = 24L
    private var torchAnimHoldMs = 24L
    private var torchAnimDecayMs = 150L
    private var torchAnimHoldFloorLevel = 0
    private var torchDarkUntilRtMs = 0L
    private var dutyWindowStartRtMs = 0L
    private var dutyOnMs = 0L

    private val torchOffRunnable = Runnable {
        turnTorchOffOnWorker()
    }

    private val torchAnimRunnable: Runnable = object : Runnable {
        override fun run() {
            if (released || !flashlightEnabled || !torchAnimActive) {
                torchAnimActive = false
                return
            }
            val camId = flashCameraId ?: run {
                torchAnimActive = false
                return
            }
            val mgr = cameraManager ?: run {
                torchAnimActive = false
                return
            }
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU || maxTorchLevel <= 1) {
                torchAnimActive = false
                return
            }

            val now = SystemClock.elapsedRealtime()
            val elapsed = now - torchAnimStartRtMs
            val effectiveMax = effectiveTorchCeiling()
            val peak = torchAnimPeakLevel.coerceIn(1, effectiveMax)
            val attackEnd = torchAnimAttackMs
            val holdEnd = attackEnd + torchAnimHoldMs
            val totalEnd = holdEnd + torchAnimDecayMs

            val targetLevel: Int = when {
                elapsed < attackEnd && attackEnd > 0L -> {
                    val t = (elapsed.toDouble() / attackEnd.toDouble()).coerceIn(0.0, 1.0)
                    val eased = 1.0 - (1.0 - t) * (1.0 - t)
                    (torchAnimStartLevel + (peak - torchAnimStartLevel) * eased).roundToInt().coerceIn(1, effectiveMax)
                }
                elapsed < holdEnd -> {
                    peak
                }
                elapsed < totalEnd && torchAnimDecayMs > 0L -> {
                    val t = ((elapsed - holdEnd).toDouble() / torchAnimDecayMs.toDouble()).coerceIn(0.0, 1.0)
                    // Smooth cosine fade: bright -> warm -> dim -> dark
                    val cosine = 0.5 * (1.0 + cos(PI * t))
                    val floor = torchAnimHoldFloorLevel.coerceIn(0, effectiveMax)
                    (floor + (peak - floor) * cosine).roundToInt().coerceIn(0, effectiveMax)
                }
                else -> {
                    torchAnimHoldFloorLevel.coerceIn(0, effectiveMax)
                }
            }

            if (targetLevel <= 0) {
                torchAnimActive = false
                turnTorchOffOnWorker()
                return
            }

            if (targetLevel != lastTorchLevel || !torchOn) {
                try {
                    mgr.turnOnTorchWithStrengthLevel(camId, targetLevel)
                    torchOn = true
                    lastTorchLevel = targetLevel
                } catch (_: Exception) {
                    torchAnimActive = false
                    torchOn = false
                    lastTorchLevel = 0
                    return
                }
            }

            if (elapsed < totalEnd) {
                syncHandler.postDelayed(this, TORCH_ANIM_STEP_MS)
            } else {
                torchAnimActive = false
                if (torchAnimHoldFloorLevel <= 0) {
                    turnTorchOffOnWorker()
                }
            }
        }
    }

    private val clockTickRunnable: Runnable = object : Runnable {
        override fun run() {
            if (released || !isPlaying || !isAnyEnabled) {
                synchronized(queueLock) {
                    loopScheduled = false
                }
                return
            }

            val basePosUs: Long
            val baseRtMs: Long
            val speed: Float
            synchronized(clockLock) {
                basePosUs = clockMediaPosUs
                baseRtMs = clockRealtimeMs
                speed = clockSpeed
            }

            if (basePosUs == Long.MIN_VALUE) {
                val hasMore = synchronized(queueLock) {
                    if (frameQueue.isEmpty() || !isPlaying || !isAnyEnabled || released) {
                        loopScheduled = false
                        false
                    } else {
                        true
                    }
                }
                if (hasMore) {
                    syncHandler.postDelayed(this, 10L)
                }
                return
            }

            val dtMs = (SystemClock.elapsedRealtime() - baseRtMs).coerceIn(0L, 120L)
            val speakerPosUs = basePosUs + (dtMs * 1000.0 * speed).toLong()
            val offsetUs = syncOffsetMs * 1000L
            val mode = syncMode
            val isBeatOnly = mode == SYNC_MODE_BEAT
            val flashLeadUs = if (!isBeatOnly && maxTorchLevel > 1) VAR_FLASH_LEAD_US else FLASH_LEAD_US

            var nextTargetUs = Long.MAX_VALUE
            var latestFlashFrame: MusicalFrame? = null
            var flashPeakKick = false
            var flashPeakKickStr = 0.0
            var flashPeakSnare = false
            var flashPeakSnareStr = 0.0
            var flashPeakMelNote = false
            var flashPeakMelNoteStr = 0.0
            var flashPeakOnset = 0.0

            var latestHapticFrame: MusicalFrame? = null
            var bestMelNoteFrame: MusicalFrame? = null
            var bestKickFrame: MusicalFrame? = null
            var bestSnareFrame: MusicalFrame? = null

            synchronized(queueLock) {
                val it = frameQueue.iterator()
                while (it.hasNext()) {
                    val f = it.next()
                    val hapticTargetUs = f.mediaTimeUs + offsetUs - HAPTIC_LEAD_US
                    val flashTargetUs = f.mediaTimeUs + offsetUs - flashLeadUs

                    if (!f.flashDone) {
                        if (!flashlightEnabled) {
                            f.flashDone = true
                        } else if (speakerPosUs >= flashTargetUs) {
                            f.flashDone = true
                            if (speakerPosUs - flashTargetUs <= STALE_DROP_US) {
                                latestFlashFrame = f
                                if (f.isKick && f.kickStrength >= flashPeakKickStr) {
                                    flashPeakKick = true
                                    flashPeakKickStr = f.kickStrength
                                }
                                if (f.isSnare && f.snareStrength >= flashPeakSnareStr) {
                                    flashPeakSnare = true
                                    flashPeakSnareStr = f.snareStrength
                                }
                                if (f.isMelodyNote && f.melodyNoteStrength >= flashPeakMelNoteStr) {
                                    flashPeakMelNote = true
                                    flashPeakMelNoteStr = f.melodyNoteStrength
                                }
                                if (f.melodyOnset > flashPeakOnset) {
                                    flashPeakOnset = f.melodyOnset
                                }
                            }
                        } else if (flashTargetUs < nextTargetUs) {
                            nextTargetUs = flashTargetUs
                        }
                    }

                    if (!f.hapticDone) {
                        if (!hapticEnabled) {
                            f.hapticDone = true
                        } else if (speakerPosUs >= hapticTargetUs) {
                            f.hapticDone = true
                            if (speakerPosUs - hapticTargetUs <= STALE_DROP_US) {
                                latestHapticFrame = f
                                if (f.isMelodyNote &&
                                    (bestMelNoteFrame == null || f.melodyNoteStrength >= bestMelNoteFrame!!.melodyNoteStrength)
                                ) {
                                    bestMelNoteFrame = f
                                }
                                if (f.isKick &&
                                    (bestKickFrame == null || f.kickStrength >= bestKickFrame!!.kickStrength)
                                ) {
                                    bestKickFrame = f
                                }
                                if (f.isSnare &&
                                    (bestSnareFrame == null || f.snareStrength >= bestSnareFrame!!.snareStrength)
                                ) {
                                    bestSnareFrame = f
                                }
                            }
                        } else if (hapticTargetUs < nextTargetUs) {
                            nextTargetUs = hapticTargetUs
                        }
                    }
                }

                while (frameQueue.isNotEmpty()) {
                    val head = frameQueue.peekFirst()
                    if (head != null && head.hapticDone && head.flashDone) {
                        frameQueue.removeFirst()
                    } else {
                        break
                    }
                }

                for (f in frameQueue) {
                    if (!f.flashDone && flashlightEnabled) {
                        val t = f.mediaTimeUs + offsetUs - flashLeadUs
                        if (t < nextTargetUs) nextTargetUs = t
                    }
                    if (!f.hapticDone && hapticEnabled) {
                        val t = f.mediaTimeUs + offsetUs - HAPTIC_LEAD_US
                        if (t < nextTargetUs) nextTargetUs = t
                    }
                }
            }

            if (flashlightEnabled && latestFlashFrame != null) {
                dispatchExpressiveFlashlight(
                    mode = mode,
                    f = latestFlashFrame!!,
                    kick = flashPeakKick,
                    kickStr = flashPeakKickStr,
                    snare = flashPeakSnare,
                    snareStr = flashPeakSnareStr,
                    melodyNote = flashPeakMelNote,
                    melodyNoteStr = flashPeakMelNoteStr
                )
            }

            if (hapticEnabled && latestHapticFrame != null) {
                dispatchExpressiveHaptics(
                    mode = mode,
                    latest = latestHapticFrame!!,
                    melNote = bestMelNoteFrame,
                    kick = bestKickFrame,
                    snare = bestSnareFrame
                )
            }

            val keepGoing = synchronized(queueLock) {
                if (frameQueue.isEmpty() || !isPlaying || !isAnyEnabled || released) {
                    loopScheduled = false
                    false
                } else {
                    true
                }
            }
            if (!keepGoing) return

            val waitMs = if (nextTargetUs == Long.MAX_VALUE) {
                14L
            } else {
                val deltaUs = nextTargetUs - speakerPosUs
                val scaledMs = if (speed > 0.1f) {
                    (deltaUs / (1000.0 * speed)).toLong()
                } else {
                    14L
                }
                scaledMs.coerceIn(4L, 20L)
            }
            syncHandler.postDelayed(this, waitMs)
        }
    }

    val isAnyEnabled: Boolean
        get() = hapticEnabled || flashlightEnabled

    fun updateSettings(
        hapticEnabled: Boolean,
        flashlightEnabled: Boolean,
        hapticIntensity: Double,
        flashlightIntensity: Double,
        syncDelayMs: Int,
        syncMode: String = SYNC_MODE_MELODY
    ) {
        if (released) return
        val wasFlashlight = this.flashlightEnabled
        val wasHaptic = this.hapticEnabled
        val prevFlashIntensity = this.flashlightIntensity
        val prevHapticIntensity = this.hapticIntensity

        val nextHapticInt = hapticIntensity.coerceIn(0.15, 1.0)
        val nextFlashInt = flashlightIntensity.coerceIn(0.15, 1.0)

        this.hapticEnabled = hapticEnabled
        this.flashlightEnabled = flashlightEnabled
        this.hapticIntensity = nextHapticInt
        this.flashlightIntensity = nextFlashInt
        this.syncOffsetMs = syncDelayMs.coerceIn(-200, 200)
        this.syncMode = normalizeSyncMode(syncMode)

        if (!isAnyEnabled) {
            stopAll()
            return
        }
        if (wasFlashlight && !flashlightEnabled) {
            syncHandler.post {
                syncHandler.removeCallbacks(torchOffRunnable)
                syncHandler.removeCallbacks(torchAnimRunnable)
                torchAnimActive = false
                turnTorchOffOnWorker()
            }
        }
        if (wasHaptic && !hapticEnabled) {
            syncHandler.post {
                hapticBusyUntilRtMs = 0L
                lastHapticVoice = VOICE_NONE
                cancelVibratorSafely()
            }
        }

        // Immediate live physical preview when user adjusts brightness or haptic slider
        val flashSliderMoved = flashlightEnabled && abs(nextFlashInt - prevFlashIntensity) >= 0.04
        val hapticSliderMoved = hapticEnabled && abs(nextHapticInt - prevHapticIntensity) >= 0.04
        if (flashSliderMoved || hapticSliderMoved) {
            syncHandler.post {
                val nowRt = SystemClock.elapsedRealtime()
                if (nowRt - lastSliderPreviewRtMs >= 160L) {
                    lastSliderPreviewRtMs = nowRt
                    if (flashSliderMoved) {
                        previewFlashlightBrightnessOnWorker()
                    }
                    if (hapticSliderMoved && hasVibrator) {
                        vibrator?.let { playMelodyNoteTexture(it, 0.72, 0.55) }
                    }
                }
            }
        }

        if (isPlaying) {
            wakeClockLoopIfNeeded()
        }
    }

    fun updatePlaybackClock(mediaPosUs: Long, elapsedRealtimeMs: Long) {
        if (released || mediaPosUs == Long.MIN_VALUE) return
        synchronized(clockLock) {
            clockMediaPosUs = mediaPosUs
            clockRealtimeMs = elapsedRealtimeMs
        }
    }

    fun setPlaybackSpeed(speed: Float) {
        if (released) return
        synchronized(clockLock) {
            clockSpeed = speed.coerceIn(0.25f, 3.0f)
        }
    }

    fun setPlaying(playing: Boolean) {
        if (released) return
        isPlaying = playing
        if (!playing) {
            stopAll()
        } else if (isAnyEnabled) {
            wakeClockLoopIfNeeded()
        }
    }

    fun onSeek() {
        onFlush()
    }

    fun onFlush() {
        synchronized(queueLock) {
            frameQueue.clear()
            loopScheduled = false
        }
        synchronized(clockLock) {
            clockMediaPosUs = Long.MIN_VALUE
            clockRealtimeMs = 0L
        }
        syncHandler.removeCallbacksAndMessages(null)
        if (!released) {
            syncHandler.post {
                lastHapticMediaUs = Long.MIN_VALUE
                lastFlashMediaUs = Long.MIN_VALUE
                lastTorchLevel = 0
                hapticBusyUntilRtMs = 0L
                lastHapticVoice = VOICE_NONE
                lastMelodyNoteRtMs = 0L
                lastKickRtMs = 0L
                lastSustainPulseRtMs = 0L
                torchAnimActive = false
                torchAnimStartLevel = 0
                torchAnimPeakLevel = 0
                torchAnimStartRtMs = 0L
                torchAnimHoldFloorLevel = 0
                torchDarkUntilRtMs = 0L
                cancelHardwareOnWorker()
            }
        }
    }

    fun stopAll() {
        onFlush()
    }

    fun onMusicalFrame(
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
        if (released || !isAnyEnabled || mediaTimeUs == Long.MIN_VALUE) return
        if (syncMode == SYNC_MODE_BEAT && !isKick && !isSnare) return

        val frame = MusicalFrame(
            mediaTimeUs = mediaTimeUs,
            bassEnv = bassEnv,
            melodyEnv = melodyEnv,
            percEnv = percEnv,
            melodyOnset = melodyOnset,
            melodyPitchNorm = melodyPitchNorm,
            kickStrength = kickStrength,
            snareStrength = snareStrength,
            isKick = isKick,
            isSnare = isSnare,
            isMelodyNote = isMelodyNote,
            melodyNoteStrength = melodyNoteStrength,
            bassDominance = bassDominance,
            hapticDone = !hapticEnabled,
            flashDone = !flashlightEnabled
        )

        var shouldPost = false
        synchronized(queueLock) {
            val tail = frameQueue.peekLast()
            if (tail != null && mediaTimeUs + 50_000L < tail.mediaTimeUs) {
                frameQueue.clear()
            }
            while (frameQueue.size >= MAX_QUEUED_FRAMES) {
                frameQueue.removeFirst()
            }
            frameQueue.addLast(frame)
            if (isPlaying && !loopScheduled) {
                loopScheduled = true
                shouldPost = true
            }
        }
        if (shouldPost) {
            syncHandler.post(clockTickRunnable)
        }
    }

    private fun wakeClockLoopIfNeeded() {
        var shouldPost = false
        synchronized(queueLock) {
            if (frameQueue.isNotEmpty() && isPlaying && isAnyEnabled && !released && !loopScheduled) {
                loopScheduled = true
                shouldPost = true
            }
        }
        if (shouldPost) {
            syncHandler.post(clockTickRunnable)
        }
    }

    private fun dispatchExpressiveHaptics(
        mode: String,
        latest: MusicalFrame,
        melNote: MusicalFrame?,
        kick: MusicalFrame?,
        snare: MusicalFrame?
    ) {
        if (!hapticEnabled || !hasVibrator) return
        val vib = vibrator ?: return
        val nowRt = SystemClock.elapsedRealtime()

        if (mode == SYNC_MODE_BEAT) {
            if (kick != null && kick.kickStrength >= 0.55) {
                val minKickGap = if (kick.bassDominance >= 0.62) 235L else 150L
                val canPreemptSnare = lastHapticVoice != VOICE_KICK && nowRt >= lastMelodyNoteRtMs + 50L
                if ((nowRt >= hapticBusyUntilRtMs || canPreemptSnare) && (nowRt - lastKickRtMs >= minKickGap)) {
                    val durMs = playKickTexture(vib, kick.kickStrength, kick.bassDominance)
                    if (durMs > 0L) {
                        hapticBusyUntilRtMs = nowRt + durMs + 34L
                        lastKickRtMs = nowRt
                        lastHapticVoice = VOICE_KICK
                        lastHapticMediaUs = kick.mediaTimeUs
                    }
                }
                return
            }
            if (snare != null && snare.snareStrength >= 0.58 && nowRt >= hapticBusyUntilRtMs) {
                val durMs = playSnareTexture(vib, snare.snareStrength)
                if (durMs > 0L) {
                    hapticBusyUntilRtMs = nowRt + durMs + 28L
                    lastHapticVoice = VOICE_SNARE
                    lastHapticMediaUs = snare.mediaTimeUs
                }
            }
            return
        }

        val vocalOnly = mode == SYNC_MODE_VOCAL

        // Priority 1: Distinct melodic note onset (zero mixing with kick/snare)
        if (melNote != null && melNote.melodyNoteStrength >= 0.25) {
            val allow = nowRt >= hapticBusyUntilRtMs ||
                (lastHapticVoice == VOICE_SUSTAIN && nowRt >= lastMelodyNoteRtMs + 85L)
            if (allow) {
                val durMs = playMelodyNoteTexture(vib, melNote.melodyNoteStrength, melNote.melodyPitchNorm)
                if (durMs > 0L) {
                    hapticBusyUntilRtMs = nowRt + durMs + 28L
                    lastMelodyNoteRtMs = nowRt
                    lastHapticVoice = VOICE_MELODY
                    lastHapticMediaUs = melNote.mediaTimeUs
                    return
                }
            }
        }

        if (!vocalOnly) {
            // Priority 2: Deep bass kick (bass-heavy guarded so 808s never drown melody/vocals)
            if (kick != null) {
                val minKickStrength = if (kick.bassDominance >= 0.62) 0.52 else 0.42
                val minKickGap = if (kick.bassDominance >= 0.62) 250L else 170L
                val allow = (nowRt >= hapticBusyUntilRtMs ||
                    (lastHapticVoice == VOICE_SUSTAIN && nowRt >= lastMelodyNoteRtMs + 65L)) &&
                    (nowRt - lastKickRtMs >= minKickGap)
                if (kick.kickStrength >= minKickStrength && allow) {
                    val durMs = playKickTexture(vib, kick.kickStrength, kick.bassDominance)
                    if (durMs > 0L) {
                        hapticBusyUntilRtMs = nowRt + durMs + 36L
                        lastKickRtMs = nowRt
                        lastHapticVoice = VOICE_KICK
                        lastHapticMediaUs = kick.mediaTimeUs
                        return
                    }
                }
            }

            // Priority 3: Crisp snare/clap rimshot
            if (snare != null && snare.snareStrength >= 0.46 && nowRt >= hapticBusyUntilRtMs) {
                val durMs = playSnareTexture(vib, snare.snareStrength)
                if (durMs > 0L) {
                    hapticBusyUntilRtMs = nowRt + durMs + 28L
                    lastHapticVoice = VOICE_SNARE
                    lastHapticMediaUs = snare.mediaTimeUs
                    return
                }
            }
        }

        // Priority 4: Held vocal sustain phrase (pitch-coded cadence breath, never constant buzz)
        if (latest.melodyEnv >= 0.36 && nowRt >= hapticBusyUntilRtMs) {
            val cadenceMs = (136.0 - 52.0 * latest.melodyPitchNorm).roundToInt().toLong().coerceIn(82L, 138L)
            if (nowRt - lastSustainPulseRtMs >= cadenceMs) {
                val durMs = playVocalSustainTexture(vib, latest.melodyEnv, latest.melodyPitchNorm)
                if (durMs > 0L) {
                    lastSustainPulseRtMs = nowRt
                    hapticBusyUntilRtMs = nowRt + durMs + 22L
                    lastHapticVoice = VOICE_SUSTAIN
                    lastHapticMediaUs = latest.mediaTimeUs
                    return
                }
            }
        }

        // Priority 5: Instant rest silence when melody phrase ends
        if (latest.melodyEnv < 0.14 &&
            lastHapticVoice == VOICE_SUSTAIN &&
            hapticsActiveNow &&
            (vocalOnly || (!latest.isKick && !latest.isSnare))
        ) {
            lastHapticVoice = VOICE_NONE
            hapticBusyUntilRtMs = 0L
            cancelVibratorSafely()
        }
    }

    private fun playKickTexture(vib: Vibrator, strength: Double, bassDominance: Double = 0.40): Long {
        val scaled = (strength * hapticIntensity).coerceIn(0.0, 1.0)
        if (scaled < 0.12) return 0L
        val isSubDrop = bassDominance >= 0.58

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && supportsThud) {
            val primScale = (0.50f + 0.50f * scaled.toFloat()).coerceIn(0.35f, 1.0f)
            val comp = VibrationEffect.startComposition()
                .addPrimitive(VibrationEffect.Composition.PRIMITIVE_THUD, primScale)
            if (isSubDrop && supportsLowTick) {
                // Deep 808 Sub-Bass Drop: resonant two-stage thud + low after-bloom
                comp.addPrimitive(
                    VibrationEffect.Composition.PRIMITIVE_LOW_TICK,
                    (0.34f + 0.36f * scaled.toFloat()).coerceIn(0.26f, 0.72f),
                    34
                )
                vibrateWithMediaUsage(vib, comp.compose())
                hapticsActiveNow = true
                return 74L
            }
            vibrateWithMediaUsage(vib, comp.compose())
            hapticsActiveNow = true
            return 44L
        }

        if (hasAmplitudeControl) {
            val peak = (95 + (scaled * 160.0).roundToInt()).coerceIn(60, 255)
            val mid = (peak * 0.62).roundToInt().coerceIn(22, 255)
            val tail = (peak * 0.28).roundToInt().coerceIn(10, 255)
            if (isSubDrop) {
                val subBloom = (peak * 0.44).roundToInt().coerceIn(16, 255)
                val timings = longArrayOf(0L, 16L, 20L, 18L, 20L, 16L)
                val amps = intArrayOf(0, peak, mid, subBloom, tail, 0)
                vibrateWithMediaUsage(vib, VibrationEffect.createWaveform(timings, amps, -1))
                hapticsActiveNow = true
                return 76L
            }
            val timings = longArrayOf(0L, 18L, 22L, 16L, 14L)
            val amps = intArrayOf(0, peak, mid, tail, 0)
            vibrateWithMediaUsage(vib, VibrationEffect.createWaveform(timings, amps, -1))
            hapticsActiveNow = true
            return 56L
        }

        vibrateWithMediaUsage(vib, VibrationEffect.createOneShot(if (isSubDrop) 52L else 40L, VibrationEffect.DEFAULT_AMPLITUDE))
        hapticsActiveNow = true
        return if (isSubDrop) 52L else 40L
    }

    private fun playSnareTexture(vib: Vibrator, strength: Double): Long {
        val scaled = (strength * hapticIntensity).coerceIn(0.0, 1.0)
        if (scaled < 0.12) return 0L

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && supportsClick && supportsTick) {
            val s1 = (0.55f + 0.40f * scaled.toFloat()).coerceIn(0.40f, 0.95f)
            val s2 = (0.35f + 0.30f * scaled.toFloat()).coerceIn(0.25f, 0.65f)
            val effect = VibrationEffect.startComposition()
                .addPrimitive(VibrationEffect.Composition.PRIMITIVE_CLICK, s1)
                .addPrimitive(VibrationEffect.Composition.PRIMITIVE_TICK, s2, 12)
                .compose()
            vibrateWithMediaUsage(vib, effect)
            hapticsActiveNow = true
            return 32L
        }

        if (hasAmplitudeControl) {
            val peak = (88 + (scaled * 167.0).roundToInt()).coerceIn(55, 255)
            val echo = (peak * 0.62).roundToInt().coerceIn(25, 255)
            val timings = longArrayOf(0L, 9L, 12L, 7L, 12L)
            val amps = intArrayOf(0, peak, 0, echo, 0)
            vibrateWithMediaUsage(vib, VibrationEffect.createWaveform(timings, amps, -1))
            hapticsActiveNow = true
            return 28L
        }

        vibrateWithMediaUsage(vib, VibrationEffect.createOneShot(18L, VibrationEffect.DEFAULT_AMPLITUDE))
        hapticsActiveNow = true
        return 18L
    }

    private fun playMelodyNoteTexture(vib: Vibrator, strength: Double, pitchNorm: Double): Long {
        val scaled = (strength * hapticIntensity).coerceIn(0.0, 1.0)
        if (scaled < 0.12) return 0L

        val pitchDelta = pitchNorm - lastMelodyPitch
        lastMelodyPitch = pitchNorm
        val peak = (68 + (scaled * 187.0).roundToInt()).coerceIn(45, 255)

        // 1. Rising Melody Arc (upward swell + crisp top sparkle)
        if (pitchDelta >= 0.08 && pitchNorm >= 0.32) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && (supportsQuickRise || supportsSlowRise)) {
                val risePrim = if (pitchDelta >= 0.18 && supportsSlowRise) {
                    VibrationEffect.Composition.PRIMITIVE_SLOW_RISE
                } else if (supportsQuickRise) {
                    VibrationEffect.Composition.PRIMITIVE_QUICK_RISE
                } else {
                    VibrationEffect.Composition.PRIMITIVE_SLOW_RISE
                }
                val riseScale = (0.42f + 0.53f * scaled.toFloat()).coerceIn(0.35f, 0.95f)
                val comp = VibrationEffect.startComposition()
                    .addPrimitive(risePrim, riseScale)
                if (supportsTick) {
                    comp.addPrimitive(
                        VibrationEffect.Composition.PRIMITIVE_TICK,
                        (0.42f + 0.38f * scaled.toFloat()).coerceIn(0.32f, 0.85f),
                        16
                    )
                    vibrateWithMediaUsage(vib, comp.compose())
                    hapticsActiveNow = true
                    return 48L
                }
                vibrateWithMediaUsage(vib, comp.compose())
                hapticsActiveNow = true
                return 34L
            }
            if (hasAmplitudeControl) {
                val a1 = (peak * 0.32).roundToInt().coerceIn(18, 255)
                val a2 = (peak * 0.68).roundToInt().coerceIn(30, 255)
                vibrateWithMediaUsage(
                    vib,
                    VibrationEffect.createWaveform(
                        longArrayOf(0L, 12L, 14L, 16L, 12L),
                        intArrayOf(0, a1, a2, peak, 0),
                        -1
                    )
                )
                hapticsActiveNow = true
                return 42L
            }
        }

        // 2. Falling Melody Glide (smooth downward taper + gentle low landing)
        if (pitchDelta <= -0.08) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && supportsQuickFall) {
                val fallScale = (0.40f + 0.48f * scaled.toFloat()).coerceIn(0.32f, 0.88f)
                val comp = VibrationEffect.startComposition()
                    .addPrimitive(VibrationEffect.Composition.PRIMITIVE_QUICK_FALL, fallScale)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && supportsLowTick) {
                    comp.addPrimitive(
                        VibrationEffect.Composition.PRIMITIVE_LOW_TICK,
                        (0.28f + 0.32f * scaled.toFloat()).coerceIn(0.22f, 0.62f),
                        16
                    )
                    vibrateWithMediaUsage(vib, comp.compose())
                    hapticsActiveNow = true
                    return 48L
                }
                vibrateWithMediaUsage(vib, comp.compose())
                hapticsActiveNow = true
                return 34L
            }
            if (hasAmplitudeControl) {
                val mid = (peak * 0.54).roundToInt().coerceIn(22, 255)
                val tail = (peak * 0.22).roundToInt().coerceIn(10, 255)
                vibrateWithMediaUsage(
                    vib,
                    VibrationEffect.createWaveform(
                        longArrayOf(0L, 14L, 16L, 16L, 12L),
                        intArrayOf(0, peak, mid, tail, 0),
                        -1
                    )
                )
                hapticsActiveNow = true
                return 46L
            }
        }

        // 3. High Bright Vocal Sparkle (triple crystal shimmer)
        if (pitchNorm >= 0.68) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && supportsTick) {
                val s1 = (0.50f + 0.50f * scaled.toFloat()).coerceIn(0.40f, 1.0f)
                val s2 = (0.38f + 0.32f * scaled.toFloat()).coerceIn(0.30f, 0.72f)
                val s3 = (0.24f + 0.22f * scaled.toFloat()).coerceIn(0.20f, 0.48f)
                val effect = VibrationEffect.startComposition()
                    .addPrimitive(VibrationEffect.Composition.PRIMITIVE_TICK, s1)
                    .addPrimitive(VibrationEffect.Composition.PRIMITIVE_TICK, s2, 16)
                    .addPrimitive(VibrationEffect.Composition.PRIMITIVE_TICK, s3, 20)
                    .compose()
                vibrateWithMediaUsage(vib, effect)
                hapticsActiveNow = true
                return 48L
            }
            if (hasAmplitudeControl) {
                val a1 = (peak * 0.85).roundToInt().coerceIn(32, 255)
                val a3 = (peak * 0.48).roundToInt().coerceIn(20, 255)
                vibrateWithMediaUsage(
                    vib,
                    VibrationEffect.createWaveform(
                        longArrayOf(0L, 8L, 12L, 8L, 12L, 7L, 10L),
                        intArrayOf(0, a1, 0, peak, 0, a3, 0),
                        -1
                    )
                )
                hapticsActiveNow = true
                return 47L
            }
            vibrateWithMediaUsage(vib, VibrationEffect.createOneShot(14L, VibrationEffect.DEFAULT_AMPLITUDE))
            hapticsActiveNow = true
            return 14L
        }

        // 4. Warm Low Vocal Chest Note (velvety double low-tick)
        if (pitchNorm < 0.35) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && supportsLowTick) {
                val s1 = (0.44f + 0.48f * scaled.toFloat()).coerceIn(0.35f, 0.92f)
                val s2 = (0.26f + 0.28f * scaled.toFloat()).coerceIn(0.22f, 0.56f)
                val effect = VibrationEffect.startComposition()
                    .addPrimitive(VibrationEffect.Composition.PRIMITIVE_LOW_TICK, s1)
                    .addPrimitive(VibrationEffect.Composition.PRIMITIVE_LOW_TICK, s2, 22)
                    .compose()
                vibrateWithMediaUsage(vib, effect)
                hapticsActiveNow = true
                return 44L
            }
            if (hasAmplitudeControl) {
                val body = (peak * 0.80).roundToInt().coerceIn(30, 255)
                val tail = (peak * 0.38).roundToInt().coerceIn(14, 255)
                vibrateWithMediaUsage(
                    vib,
                    VibrationEffect.createWaveform(
                        longArrayOf(0L, 22L, 16L, 14L, 12L),
                        intArrayOf(0, body, tail, (tail * 0.6).roundToInt(), 0),
                        -1
                    )
                )
                hapticsActiveNow = true
                return 52L
            }
            vibrateWithMediaUsage(vib, VibrationEffect.createOneShot(26L, VibrationEffect.DEFAULT_AMPLITUDE))
            hapticsActiveNow = true
            return 26L
        }

        // 5. Focused Mid Vocal Syllable (crisp articulate tap)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && supportsClick) {
            val clickScale = (0.38f + 0.47f * scaled.toFloat()).coerceIn(0.32f, 0.85f)
            val effect = VibrationEffect.startComposition()
                .addPrimitive(VibrationEffect.Composition.PRIMITIVE_CLICK, clickScale)
                .compose()
            vibrateWithMediaUsage(vib, effect)
            hapticsActiveNow = true
            return 24L
        }
        if (hasAmplitudeControl) {
            val tail = (peak * 0.40).roundToInt().coerceIn(16, 255)
            vibrateWithMediaUsage(
                vib,
                VibrationEffect.createWaveform(
                    longArrayOf(0L, 15L, 12L, 12L),
                    intArrayOf(0, peak, tail, 0),
                    -1
                )
            )
            hapticsActiveNow = true
            return 27L
        }
        vibrateWithMediaUsage(vib, VibrationEffect.createOneShot(20L, VibrationEffect.DEFAULT_AMPLITUDE))
        hapticsActiveNow = true
        return 20L
    }

    private fun playVocalSustainTexture(vib: Vibrator, sustainEnv: Double, pitchNorm: Double): Long {
        val scaled = (sustainEnv * hapticIntensity).coerceIn(0.0, 1.0)
        if (scaled < 0.14) return 0L

        if (pitchNorm >= 0.68) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && supportsSpin) {
                val spinScale = (0.25f + 0.30f * scaled.toFloat()).coerceIn(0.22f, 0.55f)
                val effect = VibrationEffect.startComposition()
                    .addPrimitive(VibrationEffect.Composition.PRIMITIVE_SPIN, spinScale)
                    .compose()
                vibrateWithMediaUsage(vib, effect)
                hapticsActiveNow = true
                return 26L
            }
            if (hasAmplitudeControl) {
                val amp = (52 + (scaled * 82.0).roundToInt()).coerceIn(36, 134)
                val echo = (amp * 0.75).roundToInt().coerceIn(28, 110)
                vibrateWithMediaUsage(
                    vib,
                    VibrationEffect.createWaveform(
                        longArrayOf(0L, 7L, 14L, 7L, 12L),
                        intArrayOf(0, amp, 0, echo, 0),
                        -1
                    )
                )
                hapticsActiveNow = true
                return 28L
            }
        } else {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && supportsSlowRise && sustainEnv >= 0.60) {
                val riseScale = (0.28f + 0.27f * scaled.toFloat()).coerceIn(0.24f, 0.55f)
                val effect = VibrationEffect.startComposition()
                    .addPrimitive(VibrationEffect.Composition.PRIMITIVE_SLOW_RISE, riseScale)
                    .compose()
                vibrateWithMediaUsage(vib, effect)
                hapticsActiveNow = true
                return 30L
            }
            if (hasAmplitudeControl) {
                val amp = (44 + (scaled * 78.0).roundToInt()).coerceIn(32, 124)
                vibrateWithMediaUsage(
                    vib,
                    VibrationEffect.createWaveform(
                        longArrayOf(0L, 18L, 12L),
                        intArrayOf(0, amp, 0),
                        -1
                    )
                )
                hapticsActiveNow = true
                return 20L
            }
        }
        return 0L
    }

    private fun vibrateWithMediaUsage(vib: Vibrator, effect: VibrationEffect) {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                val attrs = VibrationAttributes.Builder()
                    .setUsage(VibrationAttributes.USAGE_MEDIA)
                    .build()
                vib.vibrate(effect, attrs)
            } else {
                @Suppress("DEPRECATION")
                val attrs = AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                    .build()
                @Suppress("DEPRECATION")
                vib.vibrate(effect, attrs)
            }
        } catch (_: Exception) {
            try {
                vib.vibrate(effect)
            } catch (_: Exception) {}
        }
    }

    private fun effectiveTorchCeiling(): Int {
        if (maxTorchLevel <= 1) return 1
        // Perceptual gamma curve (1.45) so 15%..100% slider visibly dims and brightens the LED
        return max(1, (maxTorchLevel * flashlightIntensity.pow(1.45)).roundToInt())
            .coerceIn(1, maxTorchLevel)
    }

    private fun startSmoothTorchAnimation(
        peakLevel: Int,
        attackMs: Long,
        holdMs: Long,
        decayMs: Long,
        holdFloorLevel: Int = 0
    ) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU || maxTorchLevel <= 1) return
        val ceiling = effectiveTorchCeiling()
        torchAnimStartLevel = if (torchOn) lastTorchLevel.coerceIn(0, ceiling) else 0
        torchAnimPeakLevel = peakLevel.coerceIn(1, ceiling)
        torchAnimStartRtMs = SystemClock.elapsedRealtime()
        torchAnimAttackMs = attackMs.coerceIn(0L, 90L)
        torchAnimHoldMs = holdMs.coerceIn(0L, 90L)
        torchAnimDecayMs = decayMs.coerceIn(36L, 280L)
        torchAnimHoldFloorLevel = holdFloorLevel.coerceIn(0, ceiling)
        torchAnimActive = true
        syncHandler.removeCallbacks(torchOffRunnable)
        syncHandler.removeCallbacks(torchAnimRunnable)
        syncHandler.post(torchAnimRunnable)
    }

    private fun previewFlashlightBrightnessOnWorker() {
        val camId = flashCameraId ?: return
        val mgr = cameraManager ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && maxTorchLevel > 1) {
            val ceiling = effectiveTorchCeiling()
            startSmoothTorchAnimation(
                peakLevel = ceiling,
                attackMs = 20L,
                holdMs = 55L,
                decayMs = 110L,
                holdFloorLevel = 0
            )
            return
        }
        // Binary torch preview: pulse width scales clearly from 18 ms (dim) to 95 ms (bright)
        val previewMs = (18 + (flashlightIntensity * 77.0).roundToInt()).coerceIn(18, 95).toLong()
        try {
            mgr.setTorchMode(camId, true)
            torchOn = true
            syncHandler.removeCallbacks(torchOffRunnable)
            syncHandler.postDelayed(torchOffRunnable, previewMs)
        } catch (_: Exception) {
            torchOn = false
        }
    }

    private fun dispatchExpressiveFlashlight(
        mode: String,
        f: MusicalFrame,
        kick: Boolean,
        kickStr: Double,
        snare: Boolean,
        snareStr: Double,
        melodyNote: Boolean,
        melodyNoteStr: Double
    ) {
        if (!flashlightEnabled) return
        val camId = flashCameraId ?: return
        val mgr = cameraManager ?: return
        val nowRt = SystemClock.elapsedRealtime()
        val vocalOnly = mode == SYNC_MODE_VOCAL
        val beatOnly = mode == SYNC_MODE_BEAT
        val heavyBass = f.bassDominance >= 0.62

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && maxTorchLevel > 1) {
            val ceiling = effectiveTorchCeiling()
            var triggerWeight = 0.0
            var attackMs = 22L
            var holdMs = 24L
            var decayMs = 150L
            var floorLevel = 0

            val prevUs = lastFlashMediaUs
            val elapsedUs = if (prevUs == Long.MIN_VALUE || f.mediaTimeUs < prevUs) {
                Long.MAX_VALUE
            } else {
                f.mediaTimeUs - prevUs
            }

            if (vocalOnly) {
                if (melodyNote && melodyNoteStr >= 0.24) {
                    triggerWeight = (0.40 + 0.60 * f.melodyPitchNorm) * (0.55 + 0.45 * melodyNoteStr)
                    attackMs = 26L
                    holdMs = (24.0 + 30.0 * f.melodyEnv).toLong()
                    decayMs = (130.0 + 100.0 * f.melodyPitchNorm).toLong()
                    floorLevel = if (f.melodyEnv >= 0.40 && ceiling >= 3) max(1, (ceiling * 0.22).roundToInt()) else 0
                }
            } else if (beatOnly) {
                val kickCooldown = if (heavyBass) 235_000L else 170_000L
                if (kick && kickStr >= 0.55 && elapsedUs >= kickCooldown) {
                    triggerWeight = 0.66 + 0.34 * kickStr
                    attackMs = 16L
                    holdMs = 26L
                    decayMs = 135L
                } else if (snare && snareStr >= 0.45) {
                    triggerWeight = 0.56 + 0.28 * snareStr
                    attackMs = 10L
                    holdMs = 14L
                    decayMs = 68L
                }
            } else {
                val kickThreshold = if (heavyBass) 0.52 else 0.44
                val kickCooldown = if (heavyBass) 250_000L else 185_000L
                if (melodyNote && melodyNoteStr >= 0.26) {
                    triggerWeight = (0.46 + 0.50 * f.melodyPitchNorm) * (0.55 + 0.45 * melodyNoteStr)
                    attackMs = 28L
                    holdMs = (20.0 + 28.0 * f.melodyEnv).toLong()
                    decayMs = (145.0 + 90.0 * f.melodyPitchNorm).toLong()
                    floorLevel = if (f.melodyEnv >= 0.42 && ceiling >= 3) max(1, (ceiling * 0.20).roundToInt()) else 0
                } else if (kick && kickStr >= kickThreshold && elapsedUs >= kickCooldown) {
                    triggerWeight = 0.70 + 0.30 * kickStr
                    attackMs = 16L
                    holdMs = 24L
                    decayMs = 145L
                } else if (snare && snareStr >= 0.50) {
                    triggerWeight = 0.60 + 0.26 * snareStr
                    attackMs = 10L
                    holdMs = 14L
                    decayMs = 70L
                }
            }

            if (triggerWeight > 0.0) {
                val targetPeak = max(1, (ceiling * triggerWeight.coerceIn(0.20, 1.0)).roundToInt())
                    .coerceIn(1, ceiling)
                lastFlashMediaUs = f.mediaTimeUs
                startSmoothTorchAnimation(
                    peakLevel = targetPeak,
                    attackMs = attackMs,
                    holdMs = holdMs,
                    decayMs = decayMs,
                    holdFloorLevel = floorLevel
                )
                return
            }

            // Gentle breathing glow during held vocal/symphony sustain when no new note fired
            if (!beatOnly && !torchAnimActive && f.melodyEnv >= 0.36 && elapsedUs >= 120_000L) {
                val breathNorm = (0.28 + 0.62 * f.melodyEnv) * (0.45 + 0.55 * f.melodyPitchNorm)
                val breathLevel = max(1, (ceiling * breathNorm.coerceIn(0.18, 0.85)).roundToInt())
                    .coerceIn(1, ceiling)
                lastFlashMediaUs = f.mediaTimeUs
                startSmoothTorchAnimation(
                    peakLevel = breathLevel,
                    attackMs = 45L,
                    holdMs = 30L,
                    decayMs = 165L,
                    holdFloorLevel = 0
                )
                return
            }

            // Clean darkness during musical rests
            if (f.melodyEnv < 0.16 && !torchAnimActive && torchOn) {
                syncHandler.removeCallbacks(torchOffRunnable)
                turnTorchOffOnWorker()
                lastFlashMediaUs = f.mediaTimeUs
            }
            return
        }

        // Binary torch (maxTorchLevel == 1): wide intensity-scaled pulse shaping + clean dark rests
        if (torchOn || nowRt < torchDarkUntilRtMs) return

        if (nowRt - dutyWindowStartRtMs > 4000L) {
            dutyWindowStartRtMs = nowRt
            dutyOnMs = 0L
        }
        val windowElapsed = max(400L, nowRt - dutyWindowStartRtMs)
        if (dutyOnMs.toDouble() / windowElapsed.toDouble() > 0.52) {
            return
        }

        val prevUs = lastFlashMediaUs
        val elapsedUs = if (prevUs == Long.MIN_VALUE || f.mediaTimeUs < prevUs) {
            Long.MAX_VALUE
        } else {
            f.mediaTimeUs - prevUs
        }

        val intensityScale = flashlightIntensity.pow(1.25)
        val pulseMs: Long
        if (vocalOnly) {
            if (!melodyNote || melodyNoteStr < 0.28 || elapsedUs < 130_000L) return
            val sustainFactor = max(melodyNoteStr, f.melodyEnv)
            pulseMs = (16 + (sustainFactor * intensityScale * 78.0).roundToInt()).coerceIn(16, 94).toLong()
        } else if (beatOnly) {
            val kickCooldown = if (heavyBass) 250_000L else FLASH_KICK_COOLDOWN_US
            if (kick && kickStr >= 0.55 && elapsedUs >= kickCooldown) {
                pulseMs = (20 + (kickStr * intensityScale * 88.0).roundToInt()).coerceIn(20, 108).toLong()
            } else if (snare && snareStr >= 0.58 && elapsedUs >= FLASH_SNARE_COOLDOWN_US) {
                pulseMs = (16 + (intensityScale * 26.0).roundToInt()).coerceIn(16, 42).toLong()
            } else {
                return
            }
        } else {
            val kickThreshold = if (heavyBass) 0.54 else 0.46
            val kickCooldown = if (heavyBass) 260_000L else FLASH_KICK_COOLDOWN_US
            if (melodyNote && melodyNoteStr >= 0.28 && elapsedUs >= 135_000L) {
                pulseMs = (16 + (melodyNoteStr * intensityScale * 68.0).roundToInt()).coerceIn(16, 84).toLong()
            } else if (kick && kickStr >= kickThreshold && elapsedUs >= kickCooldown) {
                pulseMs = (20 + (kickStr * intensityScale * 86.0).roundToInt()).coerceIn(20, 106).toLong()
            } else if (snare && snareStr >= 0.52 && elapsedUs >= FLASH_SNARE_COOLDOWN_US) {
                pulseMs = (16 + (intensityScale * 24.0).roundToInt()).coerceIn(16, 40).toLong()
            } else {
                return
            }
        }

        try {
            mgr.setTorchMode(camId, true)
            torchOn = true
            lastFlashMediaUs = f.mediaTimeUs
            dutyOnMs += pulseMs
            torchDarkUntilRtMs = nowRt + pulseMs + BINARY_TORCH_DARK_GAP_MS
            syncHandler.removeCallbacks(torchOffRunnable)
            syncHandler.postDelayed(torchOffRunnable, pulseMs)
        } catch (_: Exception) {
            torchOn = false
        }
    }

    private fun cancelHardwareOnWorker() {
        cancelVibratorSafely()
        turnTorchOffOnWorker()
    }

    private fun cancelVibratorSafely() {
        hapticsActiveNow = false
        try {
            vibrator?.cancel()
        } catch (_: Exception) {}
    }

    private fun turnTorchOffOnWorker() {
        val camId = flashCameraId ?: return
        val mgr = cameraManager ?: return
        syncHandler.removeCallbacks(torchAnimRunnable)
        torchAnimActive = false
        if (!torchOn) return
        torchOn = false
        lastTorchLevel = 0
        torchAnimPeakLevel = 0
        try {
            mgr.setTorchMode(camId, false)
        } catch (_: Exception) {}
    }

    fun release() {
        if (released) return
        released = true
        isPlaying = false
        synchronized(queueLock) {
            frameQueue.clear()
            loopScheduled = false
        }
        syncHandler.removeCallbacksAndMessages(null)

        val latch = CountDownLatch(1)
        val posted = syncHandler.post {
            try {
                torchOn = true
                cancelVibratorSafely()
                val camId = flashCameraId
                val mgr = cameraManager
                if (camId != null && mgr != null) {
                    torchOn = false
                    lastTorchLevel = 0
                    try {
                        mgr.setTorchMode(camId, false)
                    } catch (_: Exception) {}
                }
            } finally {
                latch.countDown()
            }
        }
        if (posted) {
            try {
                latch.await(250, TimeUnit.MILLISECONDS)
            } catch (_: InterruptedException) {}
        } else {
            cancelHardwareOnWorker()
        }
        handlerThread.quitSafely()
    }

    private data class TorchHardwareInfo(
        val cameraId: String?,
        val maxLevel: Int
    )

    companion object {
        const val SYNC_MODE_VOCAL = "vocal"
        const val SYNC_MODE_MELODY = "melody"
        const val SYNC_MODE_BEAT = "beat"

        fun normalizeSyncMode(raw: String?): String = when (raw) {
            SYNC_MODE_VOCAL -> SYNC_MODE_VOCAL
            SYNC_MODE_MELODY -> SYNC_MODE_MELODY
            else -> SYNC_MODE_BEAT
        }

        private const val VOICE_NONE = 0
        private const val VOICE_SUSTAIN = 1
        private const val VOICE_MELODY = 2
        private const val VOICE_SNARE = 3
        private const val VOICE_KICK = 4

        private const val DEFAULT_SYNC_OFFSET_MS = 0
        private const val MAX_QUEUED_FRAMES = 220
        private const val HAPTIC_LEAD_US = 14_000L
        private const val FLASH_LEAD_US = 42_000L
        private const val VAR_FLASH_LEAD_US = 32_000L
        private const val STALE_DROP_US = 120_000L
        private const val BINARY_TORCH_DARK_GAP_MS = 65L
        private const val TORCH_ANIM_STEP_MS = 16L
        private const val FLASH_KICK_COOLDOWN_US = 200_000L
        private const val FLASH_SNARE_COOLDOWN_US = 260_000L

        private fun resolveVibrator(context: Context): Vibrator? {
            return try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    val vm = context.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager
                    vm?.defaultVibrator
                } else {
                    @Suppress("DEPRECATION")
                    context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
                }
            } catch (_: Exception) {
                null
            }
        }

        private fun checkPrimitivesR(vibrator: Vibrator?, primitiveId: Int): Boolean {
            if (vibrator == null || Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return false
            return try {
                vibrator.areAllPrimitivesSupported(primitiveId)
            } catch (_: Exception) {
                false
            }
        }

        private fun checkPrimitivesS(vibrator: Vibrator?, primitiveId: Int): Boolean {
            if (vibrator == null || Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return false
            return try {
                vibrator.areAllPrimitivesSupported(primitiveId)
            } catch (_: Exception) {
                false
            }
        }

        private fun resolveTorchInfo(manager: CameraManager?): TorchHardwareInfo {
            if (manager == null) return TorchHardwareInfo(null, 1)
            return try {
                var fallbackId: String? = null
                var fallbackMax = 1
                for (id in manager.cameraIdList) {
                    val chars = manager.getCameraCharacteristics(id)
                    val hasFlash = chars.get(CameraCharacteristics.FLASH_INFO_AVAILABLE) == true
                    if (!hasFlash) continue

                    val maxLevel = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        (chars.get(CameraCharacteristics.FLASH_INFO_STRENGTH_MAXIMUM_LEVEL) ?: 1)
                            .coerceAtLeast(1)
                    } else {
                        1
                    }
                    val facing = chars.get(CameraCharacteristics.LENS_FACING)
                    if (facing == CameraCharacteristics.LENS_FACING_BACK) {
                        return TorchHardwareInfo(id, maxLevel)
                    }
                    if (fallbackId == null) {
                        fallbackId = id
                        fallbackMax = maxLevel
                    }
                }
                TorchHardwareInfo(fallbackId, fallbackMax)
            } catch (_: Exception) {
                TorchHardwareInfo(null, 1)
            }
        }

        fun queryCapabilities(context: Context): Map<String, Boolean> {
            val appCtx = context.applicationContext
            val vib = resolveVibrator(appCtx)
            val hasVib = try {
                vib?.hasVibrator() == true
            } catch (_: Exception) {
                false
            }
            val hasAmp = if (!hasVib) {
                false
            } else {
                try {
                    vib?.hasAmplitudeControl() == true
                } catch (_: Exception) {
                    false
                }
            }
            val camMgr = try {
                appCtx.getSystemService(Context.CAMERA_SERVICE) as? CameraManager
            } catch (_: Exception) {
                null
            }
            val torch = resolveTorchInfo(camMgr)
            return mapOf(
                "hasVibrator" to hasVib,
                "hasAmplitudeControl" to hasAmp,
                "hasFlashlight" to (torch.cameraId != null),
                "hasVariableTorch" to (torch.maxLevel > 1)
            )
        }
    }
}
