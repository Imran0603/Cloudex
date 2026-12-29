package com.bytex.cloudex

import androidx.media3.common.C
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.audio.BaseAudioProcessor
import androidx.media3.common.util.UnstableApi
import java.nio.ByteBuffer
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.math.sqrt
import kotlin.math.tanh

/**
 * 64-bit floating-point 3-Band Phase-Coherent Multiband Acoustic DSP processor running inside
 * Media3's decoded PCM-16 chain before Android AudioTrack (bypasses system EQ locks).
 *
 * Signal Flow:
 * 1. Subsonic Butterworth HPF (28 Hz, Q = 0.7071) & subtle -1.2 dB internal headroom trim.
 * 2. Phase-coherent 3-Band Linkwitz-Riley (LR4, 24 dB/oct) crossover @ 170 Hz & 3400 Hz
 *    with 3400 Hz 2nd-order all-pass alignment on the Low band.
 * 3. Isolated per-band 10-band Constant-Q EQ + Dynamic 235 Hz mud-carve filter.
 * 4. LOW band only: Clear-Bass harmonic generator (88..215 Hz clean window), kick transient
 *    punch shaper, upward/downward Active EQ low compressor, and warm 0.78 tanh ceiling.
 * 5. MID band only: M/S Center vocal presence (2.65 kHz) & body (880 Hz), Side width control,
 *    and dedicated Mid leveller so bass impacts never duck vocals.
 * 6. HIGH band only: Air brilliance shelf (10.5 kHz), high-frequency stereo width, and de-esser.
 * 7. Phase-coherent band recombination + transparent stereo-linked safety true-peak limiter.
 */
@UnstableApi
class SubwooferAudioProcessor : BaseAudioProcessor() {

    interface BeatSyncListener {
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
        )
    }

    @Volatile
    var beatSyncEnabled: Boolean = false

    @Volatile
    var beatSyncListener: BeatSyncListener? = null

    private class DspParams(
        val enabled: Boolean = false,
        val bandsDb: DoubleArray = DoubleArray(BAND_COUNT),
        val bassPunch: Double = 0.0,
        val vocalClarity: Double = 0.0,
        val soundstage: Double = 0.0,
        val preampDb: Double = 0.0,
        val subsonicFilter: Boolean = true
    ) {
        val isBypassed: Boolean
            get() = !enabled || (
                bandsDb.all { abs(it) < 0.05 } &&
                    bassPunch < 0.01 &&
                    vocalClarity < 0.01 &&
                    soundstage < 0.01 &&
                    abs(preampDb) < 0.05
                )

        override fun equals(other: Any?): Boolean {
            if (this === other) return true
            if (other !is DspParams) return false
            return enabled == other.enabled &&
                abs(bassPunch - other.bassPunch) < 1e-6 &&
                abs(vocalClarity - other.vocalClarity) < 1e-6 &&
                abs(soundstage - other.soundstage) < 1e-6 &&
                abs(preampDb - other.preampDb) < 1e-6 &&
                subsonicFilter == other.subsonicFilter &&
                bandsDb.contentEquals(other.bandsDb)
        }

        override fun hashCode(): Int {
            var res = enabled.hashCode()
            res = 31 * res + bandsDb.contentHashCode()
            res = 31 * res + bassPunch.hashCode()
            res = 31 * res + vocalClarity.hashCode()
            res = 31 * res + soundstage.hashCode()
            res = 31 * res + preampDb.hashCode()
            res = 31 * res + subsonicFilter.hashCode()
            return res
        }
    }

    private class BiquadFilter {
        var b0 = 1.0
        var b1 = 0.0
        var b2 = 0.0
        var a1 = 0.0
        var a2 = 0.0

        private val z1 = DoubleArray(MAX_CHANNELS)
        private val z2 = DoubleArray(MAX_CHANNELS)

        fun setHighPass(sampleRate: Double, freqHz: Double, q: Double) {
            val safeFreq = min(freqHz, sampleRate * 0.45)
            val w0 = 2.0 * PI * safeFreq / sampleRate
            val cosW0 = cos(w0)
            val alpha = sin(w0) / (2.0 * q)

            val rawB0 = (1.0 + cosW0) * 0.5
            val rawB1 = -(1.0 + cosW0)
            val rawB2 = (1.0 + cosW0) * 0.5
            val rawA0 = 1.0 + alpha
            val rawA1 = -2.0 * cosW0
            val rawA2 = 1.0 - alpha

            normalize(rawB0, rawB1, rawB2, rawA0, rawA1, rawA2)
        }

        fun setLowPass(sampleRate: Double, freqHz: Double, q: Double) {
            val safeFreq = min(freqHz, sampleRate * 0.45)
            val w0 = 2.0 * PI * safeFreq / sampleRate
            val cosW0 = cos(w0)
            val alpha = sin(w0) / (2.0 * q)

            val rawB0 = (1.0 - cosW0) * 0.5
            val rawB1 = 1.0 - cosW0
            val rawB2 = (1.0 - cosW0) * 0.5
            val rawA0 = 1.0 + alpha
            val rawA1 = -2.0 * cosW0
            val rawA2 = 1.0 - alpha

            normalize(rawB0, rawB1, rawB2, rawA0, rawA1, rawA2)
        }

        fun setAllPass(sampleRate: Double, freqHz: Double, q: Double) {
            val safeFreq = min(freqHz, sampleRate * 0.45)
            val w0 = 2.0 * PI * safeFreq / sampleRate
            val cosW0 = cos(w0)
            val alpha = sin(w0) / (2.0 * q)

            val rawB0 = 1.0 - alpha
            val rawB1 = -2.0 * cosW0
            val rawB2 = 1.0 + alpha
            val rawA0 = 1.0 + alpha
            val rawA1 = -2.0 * cosW0
            val rawA2 = 1.0 - alpha

            normalize(rawB0, rawB1, rawB2, rawA0, rawA1, rawA2)
        }

        fun setBandPassZeroDbPeak(sampleRate: Double, freqHz: Double, q: Double) {
            val safeFreq = min(freqHz, sampleRate * 0.45)
            val w0 = 2.0 * PI * safeFreq / sampleRate
            val cosW0 = cos(w0)
            val alpha = sin(w0) / (2.0 * q)

            normalize(alpha, 0.0, -alpha, 1.0 + alpha, -2.0 * cosW0, 1.0 - alpha)
        }

        fun setLowShelf(sampleRate: Double, freqHz: Double, slope: Double, gainDb: Double) {
            if (abs(gainDb) < 0.01) {
                setIdentity()
                return
            }
            val safeFreq = min(freqHz, sampleRate * 0.45)
            val a = 10.0.pow(gainDb / 40.0)
            val w0 = 2.0 * PI * safeFreq / sampleRate
            val sinW0 = sin(w0)
            val cosW0 = cos(w0)
            val alpha = (sinW0 * 0.5) * sqrt((a + 1.0 / a) * (1.0 / slope - 1.0) + 2.0)
            val twoSqrtAAlpha = 2.0 * sqrt(a) * alpha

            val rawB0 = a * ((a + 1.0) - (a - 1.0) * cosW0 + twoSqrtAAlpha)
            val rawB1 = 2.0 * a * ((a - 1.0) - (a + 1.0) * cosW0)
            val rawB2 = a * ((a + 1.0) - (a - 1.0) * cosW0 - twoSqrtAAlpha)
            val rawA0 = (a + 1.0) + (a - 1.0) * cosW0 + twoSqrtAAlpha
            val rawA1 = -2.0 * ((a - 1.0) + (a + 1.0) * cosW0)
            val rawA2 = (a + 1.0) + (a - 1.0) * cosW0 - twoSqrtAAlpha

            normalize(rawB0, rawB1, rawB2, rawA0, rawA1, rawA2)
        }

        fun setPeaking(sampleRate: Double, freqHz: Double, q: Double, gainDb: Double) {
            if (abs(gainDb) < 0.01) {
                setIdentity()
                return
            }
            val safeFreq = min(freqHz, sampleRate * 0.45)
            val a = 10.0.pow(gainDb / 40.0)
            val w0 = 2.0 * PI * safeFreq / sampleRate
            val sinW0 = sin(w0)
            val cosW0 = cos(w0)
            val alpha = sinW0 / (2.0 * q)

            val rawB0 = 1.0 + alpha * a
            val rawB1 = -2.0 * cosW0
            val rawB2 = 1.0 - alpha * a
            val rawA0 = 1.0 + alpha / a
            val rawA1 = -2.0 * cosW0
            val rawA2 = 1.0 - alpha / a

            normalize(rawB0, rawB1, rawB2, rawA0, rawA1, rawA2)
        }

        fun setHighShelf(sampleRate: Double, freqHz: Double, slope: Double, gainDb: Double) {
            if (abs(gainDb) < 0.01) {
                setIdentity()
                return
            }
            val safeFreq = min(freqHz, sampleRate * 0.45)
            val a = 10.0.pow(gainDb / 40.0)
            val w0 = 2.0 * PI * safeFreq / sampleRate
            val sinW0 = sin(w0)
            val cosW0 = cos(w0)
            val alpha = (sinW0 * 0.5) * sqrt((a + 1.0 / a) * (1.0 / slope - 1.0) + 2.0)
            val twoSqrtAAlpha = 2.0 * sqrt(a) * alpha

            val rawB0 = a * ((a + 1.0) + (a - 1.0) * cosW0 + twoSqrtAAlpha)
            val rawB1 = -2.0 * a * ((a - 1.0) + (a + 1.0) * cosW0)
            val rawB2 = a * ((a + 1.0) + (a - 1.0) * cosW0 - twoSqrtAAlpha)
            val rawA0 = (a + 1.0) - (a - 1.0) * cosW0 + twoSqrtAAlpha
            val rawA1 = 2.0 * ((a - 1.0) - (a + 1.0) * cosW0)
            val rawA2 = (a + 1.0) - (a - 1.0) * cosW0 - twoSqrtAAlpha

            normalize(rawB0, rawB1, rawB2, rawA0, rawA1, rawA2)
        }

        fun setIdentity() {
            b0 = 1.0
            b1 = 0.0
            b2 = 0.0
            a1 = 0.0
            a2 = 0.0
        }

        private fun normalize(
            rawB0: Double,
            rawB1: Double,
            rawB2: Double,
            rawA0: Double,
            rawA1: Double,
            rawA2: Double
        ) {
            val invA0 = if (abs(rawA0) > 1e-12) 1.0 / rawA0 else 1.0
            b0 = rawB0 * invA0
            b1 = rawB1 * invA0
            b2 = rawB2 * invA0
            a1 = rawA1 * invA0
            a2 = rawA2 * invA0
        }

        fun process(channel: Int, x: Double): Double {
            val y = b0 * x + z1[channel]
            val nextZ1 = b1 * x - a1 * y + z2[channel]
            val nextZ2 = b2 * x - a2 * y
            z1[channel] = if (abs(nextZ1) < 1e-15) 0.0 else nextZ1
            z2[channel] = if (abs(nextZ2) < 1e-15) 0.0 else nextZ2
            return y
        }

        fun resetState() {
            z1.fill(0.0)
            z2.fill(0.0)
        }
    }

    private class LinkwitzRiley4 {
        private val stage1 = BiquadFilter()
        private val stage2 = BiquadFilter()

        fun setLowPass(sampleRate: Double, freqHz: Double) {
            stage1.setLowPass(sampleRate, freqHz, BUTTERWORTH_Q)
            stage2.setLowPass(sampleRate, freqHz, BUTTERWORTH_Q)
        }

        fun setHighPass(sampleRate: Double, freqHz: Double) {
            stage1.setHighPass(sampleRate, freqHz, BUTTERWORTH_Q)
            stage2.setHighPass(sampleRate, freqHz, BUTTERWORTH_Q)
        }

        fun setIdentity() {
            stage1.setIdentity()
            stage2.setIdentity()
        }

        fun process(channel: Int, x: Double): Double {
            return stage2.process(channel, stage1.process(channel, x))
        }

        fun resetState() {
            stage1.resetState()
            stage2.resetState()
        }
    }

    @Volatile
    private var targetParams = DspParams()
    private var appliedParams = DspParams()
    private var sampleRateHz = 48000.0
    private var channelCount = 2
    private var inputGainLinear = 1.0

    // Pre-stage: 28 Hz subsonic speaker protection
    private val subsonicHpf = BiquadFilter()

    // Stage 1: Phase-coherent 3-Band Linkwitz-Riley (LR4) Crossover
    private val lrLow1 = LinkwitzRiley4()
    private val lrHigh1 = LinkwitzRiley4()
    private val lrLow2 = LinkwitzRiley4()
    private val lrHigh2 = LinkwitzRiley4()
    private val lowPhaseAlignApf = BiquadFilter()

    // Stage 2: Per-band 10-band EQ cascade + Dynamic mud carve
    private val eqFilters = Array(BAND_COUNT) { BiquadFilter() }
    private val bandActive = BooleanArray(BAND_COUNT)
    private val mudCarveFilter = BiquadFilter()
    private var mudCarveActive = false

    // Stage 3: LOW band Sub-Bass / Upper-Bass separation, Clear Bass harmonics & Active EQ
    private val subSplitLpf = BiquadFilter()
    private val subExtractBpf = BiquadFilter()
    private val harmonicHpf = BiquadFilter()
    private val harmonicLpf = LinkwitzRiley4()
    private val harmonic3Bpf = BiquadFilter()
    private var subStemEnv = 0.0
    private var upperBassStemEnv = 0.0
    private var lowFastEnv = 0.0
    private var lowSlowEnv = 0.0
    private var lowCompEnv = 0.0
    private var lowFastAttackCoeff = 0.9
    private var lowFastReleaseCoeff = 0.999
    private var lowSlowAttackCoeff = 0.99
    private var lowSlowReleaseCoeff = 0.999
    private var lowCompAttackCoeff = 0.95
    private var lowCompReleaseCoeff = 0.999

    // Stage 4: MID band M/S Vocal Warmth (Center), Harmony Shaper (Side) & Adaptive Stem Mixer
    private val vocalWarmthFilter = BiquadFilter()
    private val vocalPresenceFilter = BiquadFilter()
    private val vocalBodyFilter = BiquadFilter()
    private val harmonySideFilter = BiquadFilter()
    private var midCenterStemEnv = 0.0
    private var midSideStemEnv = 0.0
    private var adaptiveVocalLift = 1.0
    private var adaptiveHarmonyLift = 1.0
    private var midEnv = 0.0
    private var midAttackCoeff = 0.98
    private var midReleaseCoeff = 0.999

    // Stage 5: HIGH band Air Brilliance, Symphony Side Shimmer & De-Esser
    private val highAirFilter = BiquadFilter()
    private val symphonySideAir = BiquadFilter()
    private var highEnv = 0.0
    private var highAttackCoeff = 0.9
    private var highReleaseCoeff = 0.999

    // Stage 6: Recombination & True-Peak Safety Limiter (pre-allocated work buffers)
    private val lowBuf = DoubleArray(MAX_CHANNELS)
    private val midBuf = DoubleArray(MAX_CHANNELS)
    private val highBuf = DoubleArray(MAX_CHANNELS)
    private val frameBuffer = DoubleArray(MAX_CHANNELS)
    private var limiterEnv = 0.0
    private var limAttackCoeff = 0.0
    private var limReleaseCoeff = 0.999

    // Pre-EQ real-time 3-band melody & beat analyzer (zero allocations on audio thread)
    private val beatKickHpf = BiquadFilter()
    private val beatLowFilter = BiquadFilter()
    private val beatMelodyLowHpf = BiquadFilter()
    private val beatMelodyLowLpf = BiquadFilter()
    private val beatMelodyHighHpf = BiquadFilter()
    private val beatMelodyHighLpf = BiquadFilter()
    private val beatSideMidHpf = BiquadFilter()
    private val beatSideMidLpf = BiquadFilter()
    private val beatMidFilter = BiquadFilter()
    private val beatHiHatHpf = BiquadFilter()
    private var beatSubHopFrames = 600
    private var beatSubHopCount = 0
    private var beatFrameAccum = 0
    private var beatRawSumSq = 0.0
    private var beatLowSumSq = 0.0
    private var beatMelLowSumSq = 0.0
    private var beatMelHighSumSq = 0.0
    private var beatMelodySumSq = 0.0
    private var beatSideMidSumSq = 0.0
    private var beatPercSumSq = 0.0
    private var beatMelodyZcrCount = 0
    private var beatPrevMelodySample = 0.0
    private var beatPrevSubRaw = 0.0
    private var beatPrevSubLow = 0.0
    private var beatPrevSubMelLow = 0.0
    private var beatPrevSubMelHigh = 0.0
    private var beatPrevSubMelody = 0.0
    private var beatPrevSubSideMid = 0.0
    private var beatPrevSubPerc = 0.0
    private var beatLowFloor = 0.022
    private var beatLowSlowPeak = 0.16
    private var beatMelodyFloor = 0.016
    private var beatMelodySlowPeak = 0.14
    private var beatPercFloor = 0.012
    private var beatPercSlowPeak = 0.10
    private var beatPrevLowRms = 0.0
    private var beatPrevMelodyRms = 0.0
    private var beatPrevPercRms = 0.0
    private var beatKickFluxAvg = 0.010
    private var beatKickFluxPeak = 0.06
    private var beatKickFluxPrev2 = 0.0
    private var beatKickFluxPrev1 = 0.0
    private var beatKickRmsPrev1 = 0.0
    private var beatSnareFluxAvg = 0.008
    private var beatSnareFluxPeak = 0.05
    private var beatSnareFluxPrev2 = 0.0
    private var beatSnareFluxPrev1 = 0.0
    private var beatSnareRmsPrev1 = 0.0
    private var beatMelodyFluxAvg = 0.007
    private var beatMelodyFluxPeak = 0.045
    private var beatMelodyFluxPrev2 = 0.0
    private var beatMelodyFluxPrev1 = 0.0
    private var beatMelodyRmsPrev1 = 0.0
    private var beatMelodyPurityPrev1 = 1.0
    private var beatSmoothBass = 0.0
    private var beatSmoothMelody = 0.0
    private var beatSmoothPerc = 0.0
    private var beatSmoothPitch = 0.45
    private var beatSmoothBassDom = 0.35
    private var beatPendingKick = false
    private var beatPendingKickStrength = 0.0
    private var beatPendingSnare = false
    private var beatPendingSnareStrength = 0.0
    private var beatPendingMelodyNote = false
    private var beatPendingMelodyNoteStrength = 0.0
    private var beatPendingMelodyOnset = 0.0
    private var beatPendingTimeUs: Long = C.TIME_UNSET
    private var beatPrev1TimeUs: Long = C.TIME_UNSET
    private var lastKickMediaUs: Long = Long.MIN_VALUE
    private var lastSnareMediaUs: Long = Long.MIN_VALUE
    private var lastMelodyNoteMediaUs: Long = Long.MIN_VALUE

    @Volatile
    private var streamStartMediaTimeUs: Long = C.TIME_UNSET

    @Volatile
    private var processedInputFrames: Long = 0L
    private var wasBeatSyncRunning: Boolean = false

    fun syncTimelineOriginUs(presentationTimeUs: Long) {
        streamStartMediaTimeUs = presentationTimeUs
        processedInputFrames = 0L
        resetBeatAnalyzerStates()
    }

    fun resyncTimelineUs(presentationTimeUs: Long) {
        if (sampleRateHz > 0.0 && presentationTimeUs != C.TIME_UNSET) {
            val offsetUs = ((processedInputFrames * 1_000_000.0) / sampleRateHz).toLong()
            streamStartMediaTimeUs = presentationTimeUs - offsetUs
        }
    }

    fun resetTimeline() {
        streamStartMediaTimeUs = C.TIME_UNSET
        processedInputFrames = 0L
        resetBeatAnalyzerStates()
    }

    fun updateSettings(
        enabled: Boolean,
        bandsDb: DoubleArray,
        bassPunch: Double,
        vocalClarity: Double,
        soundstage: Double,
        preampDb: Double,
        subsonicFilter: Boolean
    ) {
        val cleanBands = DoubleArray(BAND_COUNT)
        for (i in 0 until min(BAND_COUNT, bandsDb.size)) {
            cleanBands[i] = bandsDb[i].coerceIn(-12.0, 12.0)
        }
        targetParams = DspParams(
            enabled = enabled,
            bandsDb = cleanBands,
            bassPunch = bassPunch.coerceIn(0.0, 1.0),
            vocalClarity = vocalClarity.coerceIn(0.0, 1.0),
            soundstage = soundstage.coerceIn(0.0, 1.0),
            preampDb = preampDb.coerceIn(-6.0, 6.0),
            subsonicFilter = subsonicFilter
        )
    }

    @Throws(AudioProcessor.UnhandledAudioFormatException::class)
    override fun onConfigure(
        inputAudioFormat: AudioProcessor.AudioFormat
    ): AudioProcessor.AudioFormat {
        if (inputAudioFormat.encoding != C.ENCODING_PCM_16BIT ||
            inputAudioFormat.channelCount <= 0 ||
            inputAudioFormat.channelCount > MAX_CHANNELS ||
            inputAudioFormat.sampleRate <= 0
        ) {
            throw AudioProcessor.UnhandledAudioFormatException(inputAudioFormat)
        }

        sampleRateHz = inputAudioFormat.sampleRate.toDouble()
        channelCount = inputAudioFormat.channelCount

        lowFastAttackCoeff = exp(-1.0 / (sampleRateHz * 0.0015))
        lowFastReleaseCoeff = exp(-1.0 / (sampleRateHz * 0.022))
        lowSlowAttackCoeff = exp(-1.0 / (sampleRateHz * 0.028))
        lowSlowReleaseCoeff = exp(-1.0 / (sampleRateHz * 0.130))
        lowCompAttackCoeff = exp(-1.0 / (sampleRateHz * 0.005))
        lowCompReleaseCoeff = exp(-1.0 / (sampleRateHz * 0.085))
        midAttackCoeff = exp(-1.0 / (sampleRateHz * 0.010))
        midReleaseCoeff = exp(-1.0 / (sampleRateHz * 0.110))
        highAttackCoeff = exp(-1.0 / (sampleRateHz * 0.0015))
        highReleaseCoeff = exp(-1.0 / (sampleRateHz * 0.050))
        limAttackCoeff = exp(-1.0 / (sampleRateHz * 0.0002))
        limReleaseCoeff = exp(-1.0 / (sampleRateHz * 0.065))

        // Haptic & Flashlight Beat Bands (audio output DSP stays 100% rich with Sub Bass & Bass Guitar):
        // - 58..135 Hz: crisp 808 punch & Kick Drum attack (excludes slow sub-bass <55 Hz & bass guitar)
        // - 2.4 kHz BPF + 6.8 kHz HPF: Snare/Clap crack + Treble/Hi-Hat crisp ticks
        beatKickHpf.setHighPass(sampleRateHz, 58.0, BUTTERWORTH_Q)
        beatLowFilter.setLowPass(sampleRateHz, 135.0, BUTTERWORTH_Q)
        beatMelodyLowHpf.setHighPass(sampleRateHz, 260.0, BUTTERWORTH_Q)
        beatMelodyLowLpf.setLowPass(sampleRateHz, 780.0, BUTTERWORTH_Q)
        beatMelodyHighHpf.setHighPass(sampleRateHz, 780.0, BUTTERWORTH_Q)
        beatMelodyHighLpf.setLowPass(sampleRateHz, 2400.0, BUTTERWORTH_Q)
        beatSideMidHpf.setHighPass(sampleRateHz, 260.0, BUTTERWORTH_Q)
        beatSideMidLpf.setLowPass(sampleRateHz, 2400.0, BUTTERWORTH_Q)
        beatMidFilter.setBandPassZeroDbPeak(sampleRateHz, 2400.0, 1.05)
        beatHiHatHpf.setHighPass(sampleRateHz, 6800.0, BUTTERWORTH_Q)
        beatSubHopFrames = max(160, (sampleRateHz * 0.0125).roundToInt())

        recalculateCoefficients(targetParams)
        resetFilterStates()
        resetBeatAnalyzerStates()
        return inputAudioFormat
    }

    override fun queueInput(inputBuffer: ByteBuffer) {
        val remaining = inputBuffer.remaining()
        if (remaining == 0) {
            return
        }

        val current = targetParams
        if (current != appliedParams) {
            val wasBypassed = appliedParams.isBypassed
            recalculateCoefficients(current)
            if (wasBypassed && !current.isBypassed) {
                resetFilterStates()
            }
        }

        val runBeatSync = beatSyncEnabled && beatSyncListener != null
        if (runBeatSync && !wasBeatSyncRunning) {
            resetBeatAnalyzerStates()
        }
        wasBeatSyncRunning = runBeatSync

        val bytesPerFrame = channelCount * 2
        val frameCount = remaining / bytesPerFrame
        val invChannels = 1.0 / channelCount

        val outputBuffer = replaceOutputBuffer(remaining)
        if (appliedParams.isBypassed) {
            if (runBeatSync && frameCount > 0) {
                val readView = inputBuffer.duplicate()
                outputBuffer.put(inputBuffer)
                outputBuffer.flip()
                for (frame in 0 until frameCount) {
                    var rawMonoSum = 0.0
                    var rawL = 0.0
                    var rawR = 0.0
                    for (ch in 0 until channelCount) {
                        val lo = readView.get().toInt() and 0xFF
                        val hi = readView.get().toInt()
                        val sampleInt = (hi shl 8) or lo
                        val s = sampleInt / 32768.0
                        rawMonoSum += s
                        if (ch == 0) rawL = s else if (ch == 1) rawR = s
                    }
                    processedInputFrames++
                    val mono = rawMonoSum * invChannels
                    val center: Double
                    val side: Double
                    if (channelCount >= 2) {
                        val mid = 0.5 * (rawL + rawR)
                        side = 0.5 * (rawL - rawR)
                        center = if (abs(mid) < 0.25 * max(abs(rawL), abs(rawR))) mono else 0.78 * mid + 0.22 * mono
                    } else {
                        center = mono
                        side = 0.0
                    }
                    analyzeBeatSample(mono, center, side)
                }
                return
            }
            processedInputFrames += frameCount.toLong()
            outputBuffer.put(inputBuffer)
            outputBuffer.flip()
            return
        }

        val gain = inputGainLinear
        val useSubsonic = appliedParams.subsonicFilter
        val bassPunch = appliedParams.bassPunch
        val vocalClarity = appliedParams.vocalClarity
        val soundstage = appliedParams.soundstage
        val useBassPunch = bassPunch >= 0.01
        val useVocal = vocalClarity >= 0.01
        val useSoundstage = soundstage >= 0.01

        for (frame in 0 until frameCount) {
            var rawMonoSum = 0.0
            var rawL = 0.0
            var rawR = 0.0
            // Decode, subsonic HPF, LR4 3-band split, and per-band EQ
            for (ch in 0 until channelCount) {
                val lo = inputBuffer.get().toInt() and 0xFF
                val hi = inputBuffer.get().toInt()
                val sampleInt = (hi shl 8) or lo
                val rawSample = sampleInt / 32768.0
                if (runBeatSync) {
                    rawMonoSum += rawSample
                    if (ch == 0) rawL = rawSample else if (ch == 1) rawR = rawSample
                }
                var x = rawSample * gain

                if (useSubsonic) {
                    x = subsonicHpf.process(ch, x)
                }

                // Stage 1: LR4 Split @ 170 Hz & 3400 Hz
                var low = lowPhaseAlignApf.process(ch, lrLow1.process(ch, x))
                val midHigh = lrHigh1.process(ch, x)
                var mid = lrLow2.process(ch, midHigh)
                var high = lrHigh2.process(ch, midHigh)

                // Stage 2: Isolated per-band 10-band Parametric EQ
                if (bandActive[0]) low = eqFilters[0].process(ch, low)
                if (bandActive[1]) low = eqFilters[1].process(ch, low)
                if (bandActive[2]) low = eqFilters[2].process(ch, low)

                if (bandActive[3]) mid = eqFilters[3].process(ch, mid)
                if (bandActive[4]) mid = eqFilters[4].process(ch, mid)
                if (bandActive[5]) mid = eqFilters[5].process(ch, mid)
                if (bandActive[6]) mid = eqFilters[6].process(ch, mid)

                if (bandActive[7]) high = eqFilters[7].process(ch, high)
                if (bandActive[8]) high = eqFilters[8].process(ch, high)
                if (bandActive[9]) high = eqFilters[9].process(ch, high)

                // Stage 3a: Multi-Bass Separation (Sub 28..82 Hz vs Upper-Bass 82..170 Hz)
                // + Clean Harmonic Synthesis (LOW band only)
                val subLow = subSplitLpf.process(ch, low)
                val upperBass = low - subLow
                subStemEnv = updateEnv(subStemEnv, abs(subLow), lowCompAttackCoeff, lowCompReleaseCoeff)
                upperBassStemEnv = updateEnv(upperBassStemEnv, abs(upperBass), lowCompAttackCoeff, lowCompReleaseCoeff)
                val subControlGain = if (subStemEnv > 0.34) {
                    val target = 0.34 + (subStemEnv - 0.34) / 2.6
                    (target / subStemEnv).coerceIn(0.66, 1.0)
                } else {
                    1.0
                }
                low = subLow * subControlGain + upperBass

                if (useBassPunch) {
                    val sub = subExtractBpf.process(ch, low)
                    val h2Raw = sqrt(sub * sub + 0.0025) - 0.05
                    val h2 = harmonicLpf.process(ch, harmonicHpf.process(ch, h2Raw))
                    var synth = h2 * (bassPunch * 0.50)
                    if (bassPunch > 0.20) {
                        val h3Raw = tanh(2.4 * sub) - 2.4 * sub
                        val h3 = harmonic3Bpf.process(ch, h3Raw)
                        synth += h3 * ((bassPunch - 0.20) * 0.12)
                    }
                    low += synth
                }

                lowBuf[ch] = low
                midBuf[ch] = mid
                highBuf[ch] = high
            }

            processedInputFrames++
            if (runBeatSync) {
                val mono = rawMonoSum * invChannels
                val center: Double
                val side: Double
                if (channelCount >= 2) {
                    val mid = 0.5 * (rawL + rawR)
                    side = 0.5 * (rawL - rawR)
                    center = if (abs(mid) < 0.25 * max(abs(rawL), abs(rawR))) mono else 0.78 * mid + 0.22 * mono
                } else {
                    center = mono
                    side = 0.0
                }
                analyzeBeatSample(mono, center, side)
            }

            // Stage 3b: Kick Transient Punch Shaper (LOW band only, stereo-linked)
            if (useBassPunch) {
                val lowPrePeak = maxPeak(lowBuf, channelCount)
                lowFastEnv = updateEnv(lowFastEnv, lowPrePeak, lowFastAttackCoeff, lowFastReleaseCoeff)
                lowSlowEnv = updateEnv(lowSlowEnv, lowPrePeak, lowSlowAttackCoeff, lowSlowReleaseCoeff)
                val kickDelta = max(0.0, lowFastEnv - lowSlowEnv)
                if (kickDelta > 1e-6) {
                    val transientGain = 1.0 + (bassPunch * 0.55) * min(1.0, kickDelta * 4.2)
                    for (ch in 0 until channelCount) {
                        lowBuf[ch] *= transientGain
                    }
                }
            }

            // Stage 3c: Bose Active EQ Dynamic Low Compressor + Warm Saturation Ceiling
            val lowPostPeak = maxPeak(lowBuf, channelCount)
            lowCompEnv = updateEnv(lowCompEnv, lowPostPeak, lowCompAttackCoeff, lowCompReleaseCoeff)
            var lowDynGain = 1.0
            if (lowCompEnv > 0.012 && lowCompEnv < 0.18 && bassPunch > 0.05) {
                val maxUpGain = 10.0.pow((bassPunch * 2.6) / 20.0)
                val fadeIn = ((lowCompEnv - 0.012) / 0.023).coerceIn(0.0, 1.0)
                val fadeOut = ((0.18 - lowCompEnv) / (0.18 - 0.035)).coerceIn(0.0, 1.0)
                lowDynGain = 1.0 + (maxUpGain - 1.0) * (fadeIn * fadeOut)
            } else if (lowCompEnv > 0.42) {
                val target = 0.42 + (lowCompEnv - 0.42) / 3.2
                lowDynGain = target / lowCompEnv
            }
            for (ch in 0 until channelCount) {
                val shaped = lowBuf[ch] * lowDynGain
                lowBuf[ch] = 0.78 * tanh(shaped / 0.78)
            }

            // Stage 4: Adaptive Multi-Stem MID Mixer (Center Vocal Warmth + Side Harmony + Mud Carve)
            if (channelCount == 2) {
                var midCenter = 0.5 * (midBuf[0] + midBuf[1])
                var midSide = 0.5 * (midBuf[0] - midBuf[1])

                // Keep mud-carve strictly on Stereo Side so centered vocals retain warm chest bass
                if (mudCarveActive) {
                    midSide = mudCarveFilter.process(0, midSide)
                }
                if (useVocal || useBassPunch) {
                    midCenter = vocalWarmthFilter.process(0, midCenter)
                }
                if (useVocal) {
                    midCenter = vocalPresenceFilter.process(0, midCenter)
                    midCenter = vocalBodyFilter.process(0, midCenter)
                }
                if (useSoundstage) {
                    midSide = harmonySideFilter.process(0, midSide)
                }

                // Real-time 5-stem adaptive balance (smooth EMA, max +/- 1.5 dB, zero pumping)
                midCenterStemEnv = updateEnv(midCenterStemEnv, abs(midCenter), midAttackCoeff, midReleaseCoeff)
                midSideStemEnv = updateEnv(midSideStemEnv, abs(midSide), midAttackCoeff, midReleaseCoeff)
                val bassCombined = subStemEnv + upperBassStemEnv * 0.85
                val targetVocalLift = if (bassCombined > midCenterStemEnv * 1.45 && midCenterStemEnv > 0.015) {
                    val ratio = ((bassCombined / (midCenterStemEnv + 1e-4)) - 1.45).coerceIn(0.0, 2.5)
                    1.0 + 0.072 * ratio // up to ~+1.4 dB warm vocal anchor during heavy bass drops
                } else {
                    1.0
                }
                adaptiveVocalLift = 0.9992 * adaptiveVocalLift + 0.0008 * targetVocalLift

                val targetHarmonyLift = if (useSoundstage && midSideStemEnv > 0.012 && midSideStemEnv < midCenterStemEnv * 0.65) {
                    1.0 + 0.065 * soundstage
                } else {
                    1.0
                }
                adaptiveHarmonyLift = 0.9992 * adaptiveHarmonyLift + 0.0008 * targetHarmonyLift

                val widthScale = (1.0 + soundstage * 0.34 - vocalClarity * 0.06).coerceIn(0.86, 1.38) * adaptiveHarmonyLift
                midCenter *= adaptiveVocalLift
                midSide *= widthScale
                midBuf[0] = midCenter + midSide
                midBuf[1] = midCenter - midSide
            } else {
                for (ch in 0 until channelCount) {
                    var m = midBuf[ch]
                    if (useVocal || useBassPunch) {
                        m = vocalWarmthFilter.process(ch, m)
                    }
                    if (useVocal) {
                        m = vocalBodyFilter.process(ch, vocalPresenceFilter.process(ch, m))
                    }
                    midBuf[ch] = m
                }
            }

            val midPeak = maxPeak(midBuf, channelCount)
            midEnv = updateEnv(midEnv, midPeak, midAttackCoeff, midReleaseCoeff)
            var midLevelGain = 1.0
            if (midEnv > 0.02 && midEnv < 0.25 && vocalClarity > 0.05) {
                val maxLift = 10.0.pow((vocalClarity * 1.6) / 20.0)
                val fadeIn = ((midEnv - 0.02) / 0.03).coerceIn(0.0, 1.0)
                val fadeOut = ((0.25 - midEnv) / 0.20).coerceIn(0.0, 1.0)
                midLevelGain = 1.0 + (maxLift - 1.0) * (fadeIn * fadeOut)
            } else if (midEnv > 0.62) {
                val target = 0.62 + (midEnv - 0.62) / 2.0
                midLevelGain = target / midEnv
            }
            if (abs(midLevelGain - 1.0) > 1e-6) {
                for (ch in 0 until channelCount) {
                    midBuf[ch] *= midLevelGain
                }
            }

            // Stage 5: HIGH band Air Brilliance, Symphony Side Shimmer & De-Esser
            if (useVocal) {
                for (ch in 0 until channelCount) {
                    highBuf[ch] = highAirFilter.process(ch, highBuf[ch])
                }
            }
            if (channelCount == 2 && useSoundstage) {
                val highCenter = 0.5 * (highBuf[0] + highBuf[1])
                var highSide = 0.5 * (highBuf[0] - highBuf[1])
                highSide = symphonySideAir.process(0, highSide) * (1.0 + soundstage * 0.28)
                highBuf[0] = highCenter + highSide
                highBuf[1] = highCenter - highSide
            }
            val highPeak = maxPeak(highBuf, channelCount)
            highEnv = updateEnv(highEnv, highPeak, highAttackCoeff, highReleaseCoeff)
            if (highEnv > 0.42) {
                val deEssGain = (0.42 + (highEnv - 0.42) / 2.8) / highEnv
                for (ch in 0 until channelCount) {
                    highBuf[ch] *= deEssGain
                }
            }

            // Stage 6: Phase-coherent recombination & transparent safety limiter
            var framePeak = 0.0
            for (ch in 0 until channelCount) {
                val combined = lowBuf[ch] + midBuf[ch] + highBuf[ch]
                frameBuffer[ch] = combined
                val absCombined = abs(combined)
                if (absCombined > framePeak) {
                    framePeak = absCombined
                }
            }

            limiterEnv = updateEnv(limiterEnv, framePeak, limAttackCoeff, limReleaseCoeff)
            val control = max(limiterEnv, framePeak)
            val vcaGain = if (control > VCA_THRESHOLD) {
                val ceiling = VCA_THRESHOLD +
                    VCA_HEADROOM * (1.0 - exp(-(control - VCA_THRESHOLD) / 0.14))
                min(1.0, ceiling / control)
            } else {
                1.0
            }

            for (ch in 0 until channelCount) {
                val limited = frameBuffer[ch] * vcaGain
                val outSample = (limited * 32767.0).roundToInt().coerceIn(-32768, 32767)
                outputBuffer.put((outSample and 0xFF).toByte())
                outputBuffer.put(((outSample shr 8) and 0xFF).toByte())
            }
        }

        while (inputBuffer.hasRemaining()) {
            outputBuffer.put(inputBuffer.get())
        }

        outputBuffer.flip()
    }

    override fun onFlush() {
        resetFilterStates()
        resetBeatAnalyzerStates()
    }

    override fun onReset() {
        resetFilterStates()
        resetTimeline()
        wasBeatSyncRunning = false
        appliedParams = DspParams()
        subsonicHpf.setIdentity()
        lrLow1.setIdentity()
        lrHigh1.setIdentity()
        lrLow2.setIdentity()
        lrHigh2.setIdentity()
        lowPhaseAlignApf.setIdentity()
        mudCarveFilter.setIdentity()
        mudCarveActive = false
        subSplitLpf.setIdentity()
        subExtractBpf.setIdentity()
        harmonicHpf.setIdentity()
        harmonicLpf.setIdentity()
        harmonic3Bpf.setIdentity()
        vocalWarmthFilter.setIdentity()
        vocalPresenceFilter.setIdentity()
        vocalBodyFilter.setIdentity()
        harmonySideFilter.setIdentity()
        highAirFilter.setIdentity()
        symphonySideAir.setIdentity()
        beatKickHpf.setIdentity()
        beatLowFilter.setIdentity()
        beatMelodyLowHpf.setIdentity()
        beatMelodyLowLpf.setIdentity()
        beatMelodyHighHpf.setIdentity()
        beatMelodyHighLpf.setIdentity()
        beatSideMidHpf.setIdentity()
        beatSideMidLpf.setIdentity()
        beatMidFilter.setIdentity()
        beatHiHatHpf.setIdentity()
        for (i in 0 until BAND_COUNT) {
            eqFilters[i].setIdentity()
            bandActive[i] = false
        }
        inputGainLinear = 1.0
    }

    private fun recalculateCoefficients(params: DspParams) {
        appliedParams = params
        if (params.isBypassed) {
            subsonicHpf.setIdentity()
            lrLow1.setIdentity()
            lrHigh1.setIdentity()
            lrLow2.setIdentity()
            lrHigh2.setIdentity()
            lowPhaseAlignApf.setIdentity()
            mudCarveFilter.setIdentity()
            mudCarveActive = false
            subSplitLpf.setIdentity()
            subExtractBpf.setIdentity()
            harmonicHpf.setIdentity()
            harmonicLpf.setIdentity()
            harmonic3Bpf.setIdentity()
            vocalWarmthFilter.setIdentity()
            vocalPresenceFilter.setIdentity()
            vocalBodyFilter.setIdentity()
            harmonySideFilter.setIdentity()
            highAirFilter.setIdentity()
            symphonySideAir.setIdentity()
            for (i in 0 until BAND_COUNT) {
                eqFilters[i].setIdentity()
                bandActive[i] = false
            }
            inputGainLinear = 1.0
            return
        }

        if (params.subsonicFilter) {
            subsonicHpf.setHighPass(sampleRateHz, 28.0, BUTTERWORTH_Q)
        } else {
            subsonicHpf.setIdentity()
        }

        // Exact LR4 3-band crossover & 3400 Hz phase alignment on Low band
        lrLow1.setLowPass(sampleRateHz, CROSSOVER_LOW_HZ)
        lrHigh1.setHighPass(sampleRateHz, CROSSOVER_LOW_HZ)
        lrLow2.setLowPass(sampleRateHz, CROSSOVER_HIGH_HZ)
        lrHigh2.setHighPass(sampleRateHz, CROSSOVER_HIGH_HZ)
        lowPhaseAlignApf.setAllPass(sampleRateHz, CROSSOVER_HIGH_HZ, BUTTERWORTH_Q)

        for (i in 0 until BAND_COUNT) {
            val gain = params.bandsDb[i]
            bandActive[i] = abs(gain) >= 0.05
            if (!bandActive[i]) {
                eqFilters[i].setIdentity()
            } else if (i == 0) {
                eqFilters[i].setLowShelf(sampleRateHz, BAND_FREQS_HZ[i], 0.78, gain)
            } else if (i == BAND_COUNT - 1) {
                eqFilters[i].setHighShelf(sampleRateHz, BAND_FREQS_HZ[i], 0.75, gain)
            } else {
                eqFilters[i].setPeaking(sampleRateHz, BAND_FREQS_HZ[i], BAND_Q[i], gain)
            }
        }

        val lowBoostAvg = (params.bandsDb[0] + params.bandsDb[1] + params.bandsDb[2]) / 3.0
        val mudCarveDb = -min(1.8, max(0.0, lowBoostAvg) * 0.22 + params.vocalClarity * 0.75)
        mudCarveActive = abs(mudCarveDb) >= 0.05
        if (mudCarveActive) {
            mudCarveFilter.setPeaking(sampleRateHz, 240.0, 1.55, mudCarveDb)
        } else {
            mudCarveFilter.setIdentity()
        }

        // Sub-bass vs Upper-bass split @ 82 Hz so 808 sub boom never drowns kick punch or vocals
        subSplitLpf.setLowPass(sampleRateHz, 82.0, BUTTERWORTH_Q)

        if (params.bassPunch >= 0.01) {
            subExtractBpf.setBandPassZeroDbPeak(sampleRateHz, 58.0, 0.95)
            harmonicHpf.setHighPass(sampleRateHz, 88.0, BUTTERWORTH_Q)
            harmonicLpf.setLowPass(sampleRateHz, 215.0)
            harmonic3Bpf.setBandPassZeroDbPeak(sampleRateHz, 155.0, 1.35)
        } else {
            subExtractBpf.setIdentity()
            harmonicHpf.setIdentity()
            harmonicLpf.setIdentity()
            harmonic3Bpf.setIdentity()
        }

        // Center-channel vocal chest warmth (205 Hz) prevents thin/bass-less vocals
        if (params.vocalClarity >= 0.01 || params.bassPunch >= 0.01) {
            val warmthDb = (1.0 + params.vocalClarity * 1.3 + params.bassPunch * 0.35).coerceIn(0.8, 2.4)
            vocalWarmthFilter.setPeaking(sampleRateHz, 205.0, 0.90, warmthDb)
        } else {
            vocalWarmthFilter.setIdentity()
        }

        if (params.vocalClarity >= 0.01) {
            vocalPresenceFilter.setPeaking(sampleRateHz, 2650.0, 1.10, params.vocalClarity * 3.4)
            vocalBodyFilter.setPeaking(sampleRateHz, 880.0, 0.95, params.vocalClarity * 1.3)
            highAirFilter.setHighShelf(sampleRateHz, 10500.0, 0.75, params.vocalClarity * 1.4)
        } else {
            vocalPresenceFilter.setIdentity()
            vocalBodyFilter.setIdentity()
            highAirFilter.setIdentity()
        }

        if (params.soundstage >= 0.01) {
            harmonySideFilter.setPeaking(sampleRateHz, 1250.0, 1.00, 0.5 + params.soundstage * 1.2)
            symphonySideAir.setHighShelf(sampleRateHz, 6500.0, 0.75, 0.4 + params.soundstage * 1.1)
        } else {
            harmonySideFilter.setIdentity()
            symphonySideAir.setIdentity()
        }

        // Fixed -1.2 dB internal bus margin: keeps vocals full without wideband ducking
        inputGainLinear = 10.0.pow((params.preampDb - 1.2) / 20.0)
    }

    private fun resetFilterStates() {
        subsonicHpf.resetState()
        lrLow1.resetState()
        lrHigh1.resetState()
        lrLow2.resetState()
        lrHigh2.resetState()
        lowPhaseAlignApf.resetState()
        for (i in 0 until BAND_COUNT) {
            eqFilters[i].resetState()
        }
        mudCarveFilter.resetState()
        subSplitLpf.resetState()
        subExtractBpf.resetState()
        harmonicHpf.resetState()
        harmonicLpf.resetState()
        harmonic3Bpf.resetState()
        vocalWarmthFilter.resetState()
        vocalPresenceFilter.resetState()
        vocalBodyFilter.resetState()
        harmonySideFilter.resetState()
        highAirFilter.resetState()
        symphonySideAir.resetState()

        lowBuf.fill(0.0)
        midBuf.fill(0.0)
        highBuf.fill(0.0)
        frameBuffer.fill(0.0)
        subStemEnv = 0.0
        upperBassStemEnv = 0.0
        midCenterStemEnv = 0.0
        midSideStemEnv = 0.0
        adaptiveVocalLift = 1.0
        adaptiveHarmonyLift = 1.0
        lowFastEnv = 0.0
        lowSlowEnv = 0.0
        lowCompEnv = 0.0
        midEnv = 0.0
        highEnv = 0.0
        limiterEnv = 0.0
    }

    private fun resetBeatAnalyzerStates() {
        beatKickHpf.resetState()
        beatLowFilter.resetState()
        beatMelodyLowHpf.resetState()
        beatMelodyLowLpf.resetState()
        beatMelodyHighHpf.resetState()
        beatMelodyHighLpf.resetState()
        beatSideMidHpf.resetState()
        beatSideMidLpf.resetState()
        beatMidFilter.resetState()
        beatHiHatHpf.resetState()
        beatSubHopCount = 0
        beatFrameAccum = 0
        beatRawSumSq = 0.0
        beatLowSumSq = 0.0
        beatMelLowSumSq = 0.0
        beatMelHighSumSq = 0.0
        beatMelodySumSq = 0.0
        beatSideMidSumSq = 0.0
        beatPercSumSq = 0.0
        beatMelodyZcrCount = 0
        beatPrevMelodySample = 0.0
        beatPrevSubRaw = 0.0
        beatPrevSubLow = 0.0
        beatPrevSubMelLow = 0.0
        beatPrevSubMelHigh = 0.0
        beatPrevSubMelody = 0.0
        beatPrevSubSideMid = 0.0
        beatPrevSubPerc = 0.0
        beatLowFloor = 0.022
        beatLowSlowPeak = 0.16
        beatMelodyFloor = 0.016
        beatMelodySlowPeak = 0.14
        beatPercFloor = 0.012
        beatPercSlowPeak = 0.10
        beatPrevLowRms = 0.0
        beatPrevMelodyRms = 0.0
        beatPrevPercRms = 0.0
        beatKickFluxAvg = 0.010
        beatKickFluxPeak = 0.06
        beatKickFluxPrev2 = 0.0
        beatKickFluxPrev1 = 0.0
        beatKickRmsPrev1 = 0.0
        beatSnareFluxAvg = 0.008
        beatSnareFluxPeak = 0.05
        beatSnareFluxPrev2 = 0.0
        beatSnareFluxPrev1 = 0.0
        beatSnareRmsPrev1 = 0.0
        beatMelodyFluxAvg = 0.007
        beatMelodyFluxPeak = 0.045
        beatMelodyFluxPrev2 = 0.0
        beatMelodyFluxPrev1 = 0.0
        beatMelodyRmsPrev1 = 0.0
        beatMelodyPurityPrev1 = 1.0
        beatSmoothBass = 0.0
        beatSmoothMelody = 0.0
        beatSmoothPerc = 0.0
        beatSmoothPitch = 0.45
        beatSmoothBassDom = 0.35
        beatPendingKick = false
        beatPendingKickStrength = 0.0
        beatPendingSnare = false
        beatPendingSnareStrength = 0.0
        beatPendingMelodyNote = false
        beatPendingMelodyNoteStrength = 0.0
        beatPendingMelodyOnset = 0.0
        beatPendingTimeUs = C.TIME_UNSET
        beatPrev1TimeUs = C.TIME_UNSET
        lastKickMediaUs = Long.MIN_VALUE
        lastSnareMediaUs = Long.MIN_VALUE
        lastMelodyNoteMediaUs = Long.MIN_VALUE
    }

    private fun expandContrast(norm: Double, gate: Double, gamma: Double): Double {
        if (norm <= gate) return 0.0
        return ((norm - gate) / (1.0 - gate)).coerceIn(0.0, 1.0).pow(gamma)
    }

    private fun analyzeBeatSample(mono: Double, center: Double, side: Double) {
        val hp = beatKickHpf.process(0, mono)
        val low = beatLowFilter.process(0, hp)
        val melLow = beatMelodyLowLpf.process(0, beatMelodyLowHpf.process(0, center))
        val melHigh = beatMelodyHighLpf.process(0, beatMelodyHighHpf.process(0, center))
        val melody = melLow + melHigh
        val sideMid = beatSideMidLpf.process(0, beatSideMidHpf.process(0, side))
        // Combine Snare/Clap crack (2.4kHz) + crisp Treble/Hi-Hat (>6.8kHz)
        val snareBand = beatMidFilter.process(0, mono)
        val hiHatBand = beatHiHatHpf.process(0, mono) * 0.72
        val perc = snareBand + hiHatBand

        if ((beatPrevMelodySample >= 0.0 && melody < 0.0) ||
            (beatPrevMelodySample < 0.0 && melody >= 0.0)
        ) {
            beatMelodyZcrCount++
        }
        beatPrevMelodySample = melody

        beatRawSumSq += mono * mono
        beatLowSumSq += low * low
        beatMelLowSumSq += melLow * melLow
        beatMelHighSumSq += melHigh * melHigh
        beatMelodySumSq += melLow * melLow + melHigh * melHigh
        beatSideMidSumSq += sideMid * sideMid
        beatPercSumSq += perc * perc
        beatFrameAccum++

        if (beatFrameAccum < beatSubHopFrames) return

        val count = beatFrameAccum.toDouble()
        val currRaw = beatRawSumSq / count
        val currLow = beatLowSumSq / count
        val currMelLow = beatMelLowSumSq / count
        val currMelHigh = beatMelHighSumSq / count
        val currMelody = beatMelodySumSq / count
        val currSideMid = beatSideMidSumSq / count
        val currPerc = beatPercSumSq / count
        val zcrCrossings = beatMelodyZcrCount

        val rawRms = sqrt(0.5 * (currRaw + beatPrevSubRaw))
        val lowRms = sqrt(0.5 * (currLow + beatPrevSubLow))
        val melLowRms = sqrt(0.5 * (currMelLow + beatPrevSubMelLow))
        val melHighRms = sqrt(0.5 * (currMelHigh + beatPrevSubMelHigh))
        val melMeanSq = 0.5 * (currMelody + beatPrevSubMelody)
        val rawMelodyRms = sqrt(melMeanSq)
        val sideMidSq = 0.5 * (currSideMid + beatPrevSubSideMid)
        val percRms = sqrt(0.5 * (currPerc + beatPrevSubPerc))

        // Track bass dominance so bass-heavy / 808 tracks don't flood kick or leak into melody
        val bassDominance = (lowRms / (lowRms + rawMelodyRms + percRms + 1e-6)).coerceIn(0.0, 1.0)
        beatSmoothBassDom = 0.85 * beatSmoothBassDom + 0.15 * bassDominance
        val melodyRms = if (bassDominance > 0.55) {
            val bleedFactor = ((bassDominance - 0.55) / 0.45).coerceIn(0.0, 1.0)
            max(0.0, rawMelodyRms - lowRms * 0.22 * bleedFactor)
        } else {
            rawMelodyRms
        }

        val centerPurity = if (sideMidSq < 1e-8) {
            1.0
        } else {
            (melMeanSq / (melMeanSq + sideMidSq * 0.75 + 1e-9)).coerceIn(0.0, 1.0)
        }

        beatPrevSubRaw = currRaw
        beatPrevSubLow = currLow
        beatPrevSubMelLow = currMelLow
        beatPrevSubMelHigh = currMelHigh
        beatPrevSubMelody = currMelody
        beatPrevSubSideMid = currSideMid
        beatPrevSubPerc = currPerc
        beatFrameAccum = 0
        beatRawSumSq = 0.0
        beatLowSumSq = 0.0
        beatMelLowSumSq = 0.0
        beatMelHighSumSq = 0.0
        beatMelodySumSq = 0.0
        beatSideMidSumSq = 0.0
        beatPercSumSq = 0.0
        beatMelodyZcrCount = 0

        val startUs = streamStartMediaTimeUs
        val hopMidUs = if (startUs != C.TIME_UNSET && sampleRateHz > 0.0) {
            val midFrame = processedInputFrames - (beatSubHopFrames shr 1)
            startUs + ((midFrame.coerceAtLeast(0L) * 1_000_000.0) / sampleRateHz).toLong()
        } else {
            C.TIME_UNSET
        }

        // Track adaptive floors (faster upward adaptation on melody suppresses continuous accompaniment wash)
        beatLowFloor = if (lowRms < beatLowFloor) {
            0.88 * beatLowFloor + 0.12 * lowRms
        } else {
            0.992 * beatLowFloor + 0.008 * lowRms
        }
        beatLowSlowPeak = max(lowRms, beatLowSlowPeak * 0.994)

        beatMelodyFloor = if (melodyRms < beatMelodyFloor) {
            0.88 * beatMelodyFloor + 0.12 * melodyRms
        } else {
            0.985 * beatMelodyFloor + 0.015 * melodyRms
        }
        beatMelodySlowPeak = max(melodyRms, beatMelodySlowPeak * 0.994)

        beatPercFloor = if (percRms < beatPercFloor) {
            0.88 * beatPercFloor + 0.12 * percRms
        } else {
            0.992 * beatPercFloor + 0.008 * percRms
        }
        beatPercSlowPeak = max(percRms, beatPercSlowPeak * 0.994)

        val kickFlux = max(0.0, lowRms - beatPrevLowRms)
        val snareFlux = max(0.0, percRms - beatPrevPercRms)
        val melodyFlux = max(0.0, melodyRms - beatPrevMelodyRms)

        beatKickFluxAvg = 0.94 * beatKickFluxAvg + 0.06 * kickFlux
        beatKickFluxPeak = max(kickFlux, beatKickFluxPeak * 0.990)
        beatSnareFluxAvg = 0.94 * beatSnareFluxAvg + 0.06 * snareFlux
        beatSnareFluxPeak = max(snareFlux, beatSnareFluxPeak * 0.990)
        beatMelodyFluxAvg = 0.92 * beatMelodyFluxAvg + 0.08 * melodyFlux
        beatMelodyFluxPeak = max(melodyFlux, beatMelodyFluxPeak * 0.990)

        val peakTimeUs = beatPrev1TimeUs
        var isKick = false
        var kickStrength = 0.0
        var isSnare = false
        var snareStrength = 0.0
        var isMelodyNote = false
        var melodyNoteStrength = 0.0

        if (peakTimeUs != C.TIME_UNSET) {
            val heavyBassExtra = max(0.0, beatSmoothBassDom - 0.58)
            // Require sharp positive transient flux so slow sustained bass guitar never triggers
            val kickFluxRatio = 1.95 + heavyBassExtra * 1.65
            val kickRefractoryUs = if (beatSmoothBassDom > 0.62) 235_000L else 175_000L
            val isKickPeak = beatKickFluxPrev1 > 0.0 &&
                beatKickFluxPrev1 >= beatKickFluxPrev2 &&
                beatKickFluxPrev1 > kickFlux
            val kickPasses = isKickPeak &&
                beatKickRmsPrev1 > max(0.055, beatLowFloor * (1.45 + heavyBassExtra * 0.65)) &&
                beatKickFluxPrev1 > max(0.024, beatKickFluxAvg * kickFluxRatio)
            val kickRefractoryOk = lastKickMediaUs == Long.MIN_VALUE ||
                (peakTimeUs - lastKickMediaUs) >= kickRefractoryUs
            if (kickPasses && kickRefractoryOk) {
                isKick = true
                lastKickMediaUs = peakTimeUs
                kickStrength = (
                    (beatKickFluxPrev1 / max(0.050, beatKickFluxPeak)) * 0.55 +
                        (beatKickRmsPrev1 / max(0.18, beatLowSlowPeak)) * 0.45
                    ).coerceIn(0.30, 1.0)
            }

            if (!isKick) {
                val isSnarePeak = beatSnareFluxPrev1 > 0.0 &&
                    beatSnareFluxPrev1 >= beatSnareFluxPrev2 &&
                    beatSnareFluxPrev1 > snareFlux
                val snarePasses = isSnarePeak &&
                    beatSnareRmsPrev1 > max(0.042, beatPercFloor * 1.55) &&
                    beatSnareFluxPrev1 > max(0.024, beatSnareFluxAvg * 2.20)
                val snareRefractoryOk =
                    (lastSnareMediaUs == Long.MIN_VALUE || (peakTimeUs - lastSnareMediaUs) >= 190_000L) &&
                        (lastKickMediaUs == Long.MIN_VALUE || abs(peakTimeUs - lastKickMediaUs) >= 95_000L)
                if (snarePasses && snareRefractoryOk) {
                    isSnare = true
                    lastSnareMediaUs = peakTimeUs
                    snareStrength = (
                        beatSnareFluxPrev1 / max(0.04, beatSnareFluxPeak)
                        ).coerceIn(0.25, 1.0)
                }
            }

            val isMelodyPeak = beatMelodyFluxPrev1 > 0.0 &&
                beatMelodyFluxPrev1 >= beatMelodyFluxPrev2 &&
                beatMelodyFluxPrev1 > melodyFlux
            val melodyPasses = isMelodyPeak &&
                beatMelodyRmsPrev1 > max(0.018, beatMelodyFloor * 1.38) &&
                beatMelodyFluxPrev1 > max(0.010, beatMelodyFluxAvg * 1.55) &&
                beatMelodyPurityPrev1 >= 0.34
            val melodyRefractoryOk = lastMelodyNoteMediaUs == Long.MIN_VALUE ||
                (peakTimeUs - lastMelodyNoteMediaUs) >= 115_000L
            if (melodyPasses && melodyRefractoryOk) {
                isMelodyNote = true
                lastMelodyNoteMediaUs = peakTimeUs
                melodyNoteStrength = (
                    (beatMelodyFluxPrev1 / max(0.032, beatMelodyFluxPeak)) * 0.60 +
                        (beatMelodyRmsPrev1 / max(0.10, beatMelodySlowPeak)) * 0.40
                    ).coerceIn(0.25, 1.0)
            }
        }

        val melodyOnsetRaw = if (melodyRms > max(0.018, beatMelodyFloor * 1.32) && centerPurity >= 0.34) {
            ((melodyFlux - beatMelodyFluxAvg * 1.35) / max(0.028, beatMelodyFluxPeak)).coerceIn(0.0, 1.0)
        } else {
            0.0
        }

        if (isKick) {
            beatPendingKick = true
            beatPendingKickStrength = max(beatPendingKickStrength, kickStrength)
        }
        if (isSnare) {
            beatPendingSnare = true
            beatPendingSnareStrength = max(beatPendingSnareStrength, snareStrength)
        }
        if (isMelodyNote) {
            beatPendingMelodyNote = true
            beatPendingMelodyNoteStrength = max(beatPendingMelodyNoteStrength, melodyNoteStrength)
        }
        if (melodyOnsetRaw > beatPendingMelodyOnset) {
            beatPendingMelodyOnset = melodyOnsetRaw
        }
        if (hopMidUs != C.TIME_UNSET) {
            beatPendingTimeUs = if (beatPendingTimeUs == C.TIME_UNSET) hopMidUs else beatPendingTimeUs
        }

        beatKickFluxPrev2 = beatKickFluxPrev1
        beatKickFluxPrev1 = kickFlux
        beatKickRmsPrev1 = lowRms

        beatSnareFluxPrev2 = beatSnareFluxPrev1
        beatSnareFluxPrev1 = snareFlux
        beatSnareRmsPrev1 = percRms

        beatMelodyFluxPrev2 = beatMelodyFluxPrev1
        beatMelodyFluxPrev1 = melodyFlux
        beatMelodyRmsPrev1 = melodyRms
        beatMelodyPurityPrev1 = centerPurity

        beatPrev1TimeUs = hopMidUs
        beatPrevLowRms = lowRms
        beatPrevMelodyRms = melodyRms
        beatPrevPercRms = percRms

        beatSubHopCount++
        if (beatSubHopCount < 2) return
        beatSubHopCount = 0

        val emitTimeUs = if (beatPendingTimeUs != C.TIME_UNSET) beatPendingTimeUs else hopMidUs
        beatPendingTimeUs = C.TIME_UNSET

        val kickOut = beatPendingKick
        val kickStrOut = beatPendingKickStrength
        val snareOut = beatPendingSnare
        val snareStrOut = beatPendingSnareStrength
        val melNoteOut = beatPendingMelodyNote
        val melNoteStrOut = beatPendingMelodyNoteStrength
        val onsetOut = beatPendingMelodyOnset
        beatPendingKick = false
        beatPendingKickStrength = 0.0
        beatPendingSnare = false
        beatPendingSnareStrength = 0.0
        beatPendingMelodyNote = false
        beatPendingMelodyNoteStrength = 0.0
        beatPendingMelodyOnset = 0.0

        if (emitTimeUs == C.TIME_UNSET) return

        val silent = rawRms < 0.0055
        val targetBass: Double
        val targetMelody: Double
        val targetPerc: Double
        val pitchNorm: Double

        if (silent) {
            targetBass = 0.0
            targetMelody = 0.0
            targetPerc = 0.0
            pitchNorm = beatSmoothPitch
        } else {
            val bassNorm = ((lowRms - beatLowFloor * 0.90) / max(0.05, beatLowSlowPeak - beatLowFloor * 0.90)).coerceIn(0.0, 1.0)
            val melActive = melodyRms > max(0.018, beatMelodyFloor * 1.42) && centerPurity >= 0.36
            val melNorm = if (melActive) {
                ((melodyRms - beatMelodyFloor * 1.05) / max(0.04, beatMelodySlowPeak - beatMelodyFloor * 1.05)).coerceIn(0.0, 1.0)
            } else {
                0.0
            }
            val percNorm = ((percRms - beatPercFloor * 0.85) / max(0.03, beatPercSlowPeak - beatPercFloor * 0.85)).coerceIn(0.0, 1.0)

            targetBass = expandContrast(bassNorm, 0.16, 1.30)
            targetMelody = if (melActive) {
                expandContrast(melNorm, 0.24, 1.45) * (0.45 + 0.55 * centerPurity)
            } else {
                0.0
            }
            targetPerc = expandContrast(percNorm, 0.18, 1.25)

            val durSec = max(0.004, count / max(8000.0, sampleRateHz))
            val estHz = (zcrCrossings * 0.5) / durSec
            pitchNorm = if (melodyRms > 0.012) {
                val highRatio = (melHighRms / (melLowRms + melHighRms + 1e-6)).coerceIn(0.0, 1.0)
                val zcrNorm = ((estHz - 240.0) / 1500.0).coerceIn(0.0, 1.0)
                (0.70 * highRatio + 0.30 * zcrNorm).coerceIn(0.0, 1.0)
            } else {
                beatSmoothPitch
            }
        }

        // Fast attack / crisp release smoothing preserves syllable edges while letting rests breathe cleanly
        beatSmoothBass = if (targetBass > beatSmoothBass) {
            0.30 * beatSmoothBass + 0.70 * targetBass
        } else {
            0.52 * beatSmoothBass + 0.48 * targetBass
        }
        beatSmoothMelody = if (targetMelody > beatSmoothMelody) {
            0.18 * beatSmoothMelody + 0.82 * targetMelody
        } else {
            0.42 * beatSmoothMelody + 0.58 * targetMelody
        }
        beatSmoothPerc = if (targetPerc > beatSmoothPerc) {
            0.25 * beatSmoothPerc + 0.75 * targetPerc
        } else {
            0.48 * beatSmoothPerc + 0.52 * targetPerc
        }
        beatSmoothPitch = 0.58 * beatSmoothPitch + 0.42 * pitchNorm

        beatSyncListener?.onMusicalFrame(
            mediaTimeUs = emitTimeUs,
            bassEnv = if (beatSmoothBass < 0.04) 0.0 else beatSmoothBass,
            melodyEnv = if (beatSmoothMelody < 0.06) 0.0 else beatSmoothMelody,
            percEnv = if (beatSmoothPerc < 0.04) 0.0 else beatSmoothPerc,
            melodyOnset = if (silent) 0.0 else onsetOut,
            melodyPitchNorm = beatSmoothPitch,
            kickStrength = kickStrOut,
            snareStrength = snareStrOut,
            isKick = kickOut,
            isSnare = snareOut,
            isMelodyNote = melNoteOut,
            melodyNoteStrength = melNoteStrOut,
            bassDominance = beatSmoothBassDom
        )
    }

    private fun maxPeak(buf: DoubleArray, count: Int): Double {
        var peak = 0.0
        for (ch in 0 until count) {
            val a = abs(buf[ch])
            if (a > peak) peak = a
        }
        return peak
    }

    private fun updateEnv(
        prev: Double,
        peak: Double,
        attackCoeff: Double,
        releaseCoeff: Double
    ): Double {
        val c = if (peak > prev) attackCoeff else releaseCoeff
        val next = c * prev + (1.0 - c) * peak
        return if (next < 1e-12) 0.0 else next
    }

    companion object {
        const val BAND_COUNT = 10
        private val BAND_FREQS_HZ = doubleArrayOf(
            32.0, 64.0, 125.0, 250.0, 500.0, 1000.0, 2000.0, 4000.0, 8000.0, 16000.0
        )
        private val BAND_Q = doubleArrayOf(
            0.78, 1.25, 1.45, 1.50, 1.35, 1.30, 1.25, 1.30, 1.35, 0.75
        )
        private const val CROSSOVER_LOW_HZ = 170.0
        private const val CROSSOVER_HIGH_HZ = 3400.0
        private const val BUTTERWORTH_Q = 0.7071067811865476
        private const val MAX_CHANNELS = 8
        private const val VCA_THRESHOLD = 0.89
        private const val VCA_HEADROOM = 0.07 // ceiling 0.96 (-0.35 dBFS)
    }
}
