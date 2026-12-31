package com.bytex.cloudex

import android.content.Context
import android.os.Handler
import android.os.Looper
import com.google.mediapipe.tasks.genai.llminference.LlmInference
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

/**
 * On-Device Local AI Engine powered by Google MediaPipe Tasks GenAI (LiteRT).
 *
 * Runs open-source `.task` / `.bin` LLM models (Gemma 3 1B, Gemma 2 2B,
 * Qwen 2.5 0.5B/1.5B, Phi-3, etc.) 100% offline on Android without blocking
 * the UI thread.
 */
object LocalOnDeviceLlmEngine {
    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    @Volatile
    private var llmInference: LlmInference? = null

    @Volatile
    private var loadedModelPath: String? = null

    fun isModelFileValid(path: String): Boolean {
        val trimmed = path.trim()
        if (trimmed.isEmpty()) return false
        val lower = trimmed.lowercase()
        if (!lower.endsWith(".task") && !lower.endsWith(".bin")) return false
        val file = File(trimmed)
        return file.exists() && file.isFile && file.canRead() && file.length() > 1024 * 1024
    }

    fun getStatus(): Map<String, Any?> {
        val path = loadedModelPath
        val file = if (!path.isNullOrBlank()) File(path) else null
        return mapOf(
            "loaded" to (llmInference != null && !path.isNullOrBlank()),
            "modelPath" to path,
            "modelName" to (file?.name ?: ""),
            "sizeMb" to if (file != null && file.exists()) {
                (file.length() / (1024.0 * 1024.0))
            } else {
                0.0
            }
        )
    }

    fun loadModel(
        context: Context,
        modelPath: String,
        maxTokens: Int,
        result: MethodChannel.Result
    ) {
        executor.execute {
            try {
                ensureLoadedLocked(context.applicationContext, modelPath, maxTokens)
                val status = getStatus()
                mainHandler.post { result.success(status) }
            } catch (e: Throwable) {
                mainHandler.post {
                    result.error(
                        "LOCAL_LLM_LOAD_ERROR",
                        e.message ?: "Failed to load local AI model.",
                        null
                    )
                }
            }
        }
    }

    fun generate(
        context: Context,
        modelPath: String,
        prompt: String,
        systemPrompt: String?,
        maxTokens: Int,
        result: MethodChannel.Result
    ) {
        executor.execute {
            try {
                val engine = ensureLoadedLocked(
                    context.applicationContext,
                    modelPath,
                    maxTokens.coerceIn(256, 2048)
                )
                val fullPrompt = buildString {
                    if (!systemPrompt.isNullOrBlank()) {
                        append("System instructions:\n")
                        append(systemPrompt.trim())
                        append("\n\n")
                    }
                    append("User:\n")
                    append(prompt.trim())
                    append("\n\nAssistant:\n")
                }
                val output = engine.generateResponse(fullPrompt)?.trim() ?: ""
                mainHandler.post { result.success(output) }
            } catch (e: Throwable) {
                mainHandler.post {
                    result.error(
                        "LOCAL_LLM_INFER_ERROR",
                        e.message ?: "Local AI inference failed.",
                        null
                    )
                }
            }
        }
    }

    fun unload(result: MethodChannel.Result? = null) {
        executor.execute {
            try {
                llmInference?.close()
            } catch (_: Throwable) {
            } finally {
                llmInference = null
                loadedModelPath = null
            }
            if (result != null) {
                mainHandler.post { result.success(true) }
            }
        }
    }

    private fun ensureLoadedLocked(
        appContext: Context,
        modelPath: String,
        maxTokens: Int
    ): LlmInference {
        val cleanPath = modelPath.trim()
        if (!isModelFileValid(cleanPath)) {
            throw IllegalArgumentException(
                "Invalid model file. Please pick a valid .task or .bin MediaPipe/LiteRT LLM file."
            )
        }
        val existing = llmInference
        if (existing != null && loadedModelPath == cleanPath) {
            return existing
        }
        try {
            existing?.close()
        } catch (_: Throwable) {
        }
        llmInference = null
        loadedModelPath = null

        val options = LlmInference.LlmInferenceOptions.builder()
            .setModelPath(cleanPath)
            .setMaxTokens(maxTokens.coerceIn(256, 2048))
            .build()
        val created = LlmInference.createFromOptions(appContext, options)
        llmInference = created
        loadedModelPath = cleanPath
        return created
    }
}
