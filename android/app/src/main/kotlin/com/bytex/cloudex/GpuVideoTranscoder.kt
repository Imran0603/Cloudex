package com.bytex.cloudex

import android.content.Context
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.annotation.OptIn
import androidx.media3.common.Effect
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.Presentation
import androidx.media3.transformer.Composition
import androidx.media3.transformer.DefaultEncoderFactory
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.ProgressHolder
import androidx.media3.transformer.Transformer
import androidx.media3.transformer.VideoEncoderSettings
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * On-Device Android GPU Hardware Video Transcoder powered by Media3 Transformer.
 * Uses OpenGL ES GPU scaling + hardware MediaCodec H.264/AAC encoding directly
 * on the user's device (zero Docker, zero external server).
 */
@OptIn(UnstableApi::class)
object GpuVideoTranscoder {
    private val mainHandler = Handler(Looper.getMainLooper())
    private var activeTransformer: Transformer? = null
    private var progressRunnable: Runnable? = null
    @Volatile
    var progressEventSink: EventChannel.EventSink? = null

    fun cancel() {
        mainHandler.post {
            stopProgressPolling()
            try {
                activeTransformer?.cancel()
            } catch (_: Exception) {
            }
            activeTransformer = null
        }
    }

    private fun stopProgressPolling() {
        progressRunnable?.let { mainHandler.removeCallbacks(it) }
        progressRunnable = null
    }

    private fun targetBitrateForHeight(height: Int): Int {
        return when {
            height >= 1080 -> 4_500_000
            height >= 720 -> 2_200_000
            height >= 480 -> 1_100_000
            else -> 650_000
        }
    }

    fun transcode(
        context: Context,
        inputPath: String,
        targetHeight: Int,
        label: String,
        result: MethodChannel.Result
    ) {
        val inputFile = File(inputPath)
        if (!inputFile.exists() || inputFile.length() <= 0L) {
            result.error("FILE_NOT_FOUND", "Video source file not found on device.", null)
            return
        }

        // Inspect source dimensions & rotation so we don't accidentally upscale small videos
        var srcWidth = 0
        var srcHeight = 0
        try {
            val mmr = MediaMetadataRetriever()
            mmr.setDataSource(inputPath)
            val w = mmr.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull() ?: 0
            val h = mmr.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull() ?: 0
            val rot = mmr.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull() ?: 0
            mmr.release()
            if (rot == 90 || rot == 270) {
                srcWidth = h
                srcHeight = w
            } else {
                srcWidth = w
                srcHeight = h
            }
        } catch (_: Exception) {
        }

        val effectiveHeight = if (srcHeight > 0 && srcHeight < targetHeight) srcHeight else targetHeight
        val outDir = File(context.cacheDir, "gpu_transcode").apply { mkdirs() }
        val baseName = inputFile.nameWithoutExtension.replace(Regex("[^a-zA-Z0-9._-]"), "_")
        val outputFile = File(outDir, "${baseName}_${label}_${System.currentTimeMillis()}.mp4")
        if (outputFile.exists()) outputFile.delete()

        mainHandler.post {
            stopProgressPolling()
            try {
                activeTransformer?.cancel()
            } catch (_: Exception) {
            }

            var finished = false
            val encoderFactory = DefaultEncoderFactory.Builder(context.applicationContext)
                .setEnableFallback(true)
                .setRequestedVideoEncoderSettings(
                    VideoEncoderSettings.Builder()
                        .setBitrate(targetBitrateForHeight(effectiveHeight))
                        .build()
                )
                .build()

            val transformer = Transformer.Builder(context.applicationContext)
                .setVideoMimeType(MimeTypes.VIDEO_H264)
                .setAudioMimeType(MimeTypes.AUDIO_AAC)
                .setEncoderFactory(encoderFactory)
                .addListener(object : Transformer.Listener {
                    override fun onCompleted(composition: Composition, exportResult: ExportResult) {
                        if (finished) return
                        finished = true
                        stopProgressPolling()
                        activeTransformer = null
                        progressEventSink?.success(
                            mapOf(
                                "label" to label,
                                "progress" to 100,
                                "state" to "completed"
                            )
                        )
                        result.success(
                            mapOf(
                                "outputPath" to outputFile.absolutePath,
                                "sizeBytes" to outputFile.length(),
                                "width" to exportResult.width,
                                "height" to exportResult.height,
                                "durationMs" to exportResult.durationMs,
                                "videoEncoder" to (exportResult.videoEncoderName ?: "Hardware MediaCodec"),
                                "hardwareAccelerated" to true,
                                "sourceWidth" to srcWidth,
                                "sourceHeight" to srcHeight
                            )
                        )
                    }

                    override fun onError(
                        composition: Composition,
                        exportResult: ExportResult,
                        exportException: ExportException
                    ) {
                        if (finished) return
                        finished = true
                        stopProgressPolling()
                        activeTransformer = null
                        try {
                            if (outputFile.exists()) outputFile.delete()
                        } catch (_: Exception) {
                        }
                        progressEventSink?.success(
                            mapOf(
                                "label" to label,
                                "progress" to 0,
                                "state" to "error",
                                "message" to (exportException.message ?: "GPU transcode failed")
                            )
                        )
                        result.error(
                            "GPU_TRANSCODE_ERROR",
                            exportException.message ?: "On-device GPU transcoding failed.",
                            null
                        )
                    }
                })
                .build()

            activeTransformer = transformer

            val videoEffects = ArrayList<Effect>()
            if (effectiveHeight > 0) {
                videoEffects.add(Presentation.createForHeight(effectiveHeight))
            }
            val editedMediaItem = EditedMediaItem.Builder(MediaItem.fromUri(Uri.fromFile(inputFile)))
                .setEffects(Effects(emptyList(), videoEffects))
                .build()

            val holder = ProgressHolder()
            val poller = object : Runnable {
                override fun run() {
                    if (finished) return
                    val t = activeTransformer ?: return
                    val state = t.getProgress(holder)
                    if (state == Transformer.PROGRESS_STATE_AVAILABLE) {
                        progressEventSink?.success(
                            mapOf(
                                "label" to label,
                                "progress" to holder.progress.coerceIn(0, 99),
                                "state" to "running"
                            )
                        )
                    }
                    mainHandler.postDelayed(this, 180L)
                }
            }
            progressRunnable = poller

            try {
                transformer.start(editedMediaItem, outputFile.absolutePath)
                mainHandler.postDelayed(poller, 180L)
            } catch (e: Exception) {
                if (!finished) {
                    finished = true
                    stopProgressPolling()
                    activeTransformer = null
                    result.error("GPU_TRANSCODE_START_ERROR", e.message ?: "Could not start GPU transcoder", null)
                }
            }
        }
    }
}
