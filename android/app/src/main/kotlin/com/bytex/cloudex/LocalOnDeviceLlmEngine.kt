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
                // Keep engine maxTokens <= 1024 so ekv1280 mobile models never overflow KV cache
                val safeMaxTokens = maxTokens.coerceIn(256, 1024)
                val engine = ensureLoadedLocked(
                    context.applicationContext,
                    modelPath,
                    safeMaxTokens
                )
                val formattedPrompt = formatPromptForModel(
                    modelPath = modelPath,
                    systemPrompt = systemPrompt,
                    userPrompt = prompt
                )
                val rawOutput = engine.generateResponse(formattedPrompt) ?: ""
                val cleaned = sanitizeOutput(rawOutput)
                mainHandler.post { result.success(cleaned) }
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

    /**
     * Wraps user/system prompts in the exact chat template expected by each
     * model family so EOS stop tokens trigger cleanly (no runaway \n loops)
     * and clamps total input length to prevent native C++ KV-cache SIGABRT.
     */
    private fun formatPromptForModel(
        modelPath: String,
        systemPrompt: String?,
        userPrompt: String
    ): String {
        val lower = modelPath.lowercase()
        val safeSys = (systemPrompt ?: "")
            .trim()
            .take(360)
        // Strict clamp (~350-450 tokens max input) so ekv1280 models never crash
        val safeUser = userPrompt
            .trim()
            .take(1400)

        return when {
            lower.contains("gemma") -> buildString {
                append("<start_of_turn>user\n")
                if (safeSys.isNotEmpty()) {
                    append(safeSys)
                    append("\n\n")
                }
                append(safeUser)
                append("<end_of_turn>\n<start_of_turn>model\n")
            }
            lower.contains("llama") -> buildString {
                if (safeSys.isNotEmpty()) {
                    append("<|start_header_id|>system<|end_header_id|>\n\n")
                    append(safeSys)
                    append("<|eot_id|>")
                }
                append("<|start_header_id|>user<|end_header_id|>\n\n")
                append(safeUser)
                append("<|eot_id|><|start_header_id|>assistant<|end_header_id|>\n\n")
            }
            else -> buildString {
                // Qwen 2.5, DeepSeek-R1-Distill-Qwen, SmolLM, Phi-4, Falcon (ChatML)
                if (safeSys.isNotEmpty()) {
                    append("<|im_start|>system\n")
                    append(safeSys)
                    append("<|im_end|>\n")
                }
                append("<|im_start|>user\n")
                append(safeUser)
                append("<|im_end|>\n<|im_start|>assistant\n")
            }
        }
    }

    /**
     * Removes leaked special tokens and cuts off any runaway newline/escaped-\n
     * repetition loops from small quantized mobile models.
     */
    private fun sanitizeOutput(raw: String): String {
        var text = raw
            .replace("<|im_end|>", "")
            .replace("<|im_start|>", "")
            .replace("<end_of_turn>", "")
            .replace("<|eot_id|>", "")
            .replace("<|endoftext|>", "")

        // Cut off runaway literal "\n\n\n" loops if a small model emits escaped newlines
        val literalLoopIdx = text.indexOf("\\n\\n\\n")
        if (literalLoopIdx > 0) {
            text = text.substring(0, literalLoopIdx)
        }
        // Cut off runaway literal "\n\nAI\n" self-continuation
        val aiLoopIdx = text.indexOf("\\n\\nAI")
        if (aiLoopIdx > 0) {
            text = text.substring(0, aiLoopIdx)
        }
        // Replace remaining literal "\n" sequences with real newlines
        text = text.replace("\\n", "\n")
        // Collapse 3+ consecutive newlines
        text = text.replace(Regex("\n{3,}"), "\n\n")
        return text.trim()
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
            .setMaxTokens(maxTokens.coerceIn(256, 1024))
            .build()
        val created = LlmInference.createFromOptions(appContext, options)
        llmInference = created
        loadedModelPath = cleanPath
        return created
    }
}
