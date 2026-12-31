package com.bytex.cloudex

import android.content.Context
import android.os.Handler
import android.os.Looper
import com.google.ai.edge.litertlm.Backend
import com.google.ai.edge.litertlm.Contents
import com.google.ai.edge.litertlm.ConversationConfig
import com.google.ai.edge.litertlm.Engine
import com.google.ai.edge.litertlm.EngineConfig
import com.google.ai.edge.litertlm.Message
import com.google.ai.edge.litertlm.SamplerConfig
import com.google.mediapipe.tasks.genai.llminference.LlmInference
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

/**
 * Universal On-Device Local AI Engine for CloudeX Android.
 *
 * Dual-runtime architecture:
 * - `.litertlm` -> Google LiteRT-LM (`com.google.ai.edge.litertlm:litertlm-android`),
 *   which includes built-in tokenizers and chat templates (Qwen 3, Qwen 2.5 Coder,
 *   SmolLM2/3, Falcon-H1, OLMo-2, LFM3-VL, etc.).
 * - `.task` / `.bin` -> Google MediaPipe Tasks GenAI (`com.google.mediapipe:tasks-genai`),
 *   for classic MediaPipe LLM bundles (Gemma 3/2, Qwen 2.5, DeepSeek-R1, Phi-4, TinyLlama).
 *
 * All initialization, inference, and closing strictly run on a single background
 * executor so the UI thread never blocks and AutoCloseable engines are closed once.
 */
object LocalOnDeviceLlmEngine {
    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    @Volatile
    private var llmInference: LlmInference? = null

    @Volatile
    private var litertEngine: Engine? = null

    @Volatile
    private var loadedModelPath: String? = null

    private fun isLiteRtLmFile(path: String): Boolean {
        return path.trim().lowercase().endsWith(".litertlm")
    }

    fun isModelFileValid(path: String): Boolean {
        val trimmed = path.trim()
        if (trimmed.isEmpty()) return false
        val lower = trimmed.lowercase()
        if (!lower.endsWith(".litertlm") && !lower.endsWith(".task") && !lower.endsWith(".bin")) {
            return false
        }
        val file = File(trimmed)
        return file.exists() && file.isFile && file.canRead() && file.length() > 1024 * 1024
    }

    fun getStatus(): Map<String, Any?> {
        val path = loadedModelPath
        val file = if (!path.isNullOrBlank()) File(path) else null
        val isLoaded = (llmInference != null || litertEngine != null) && !path.isNullOrBlank()
        val backendName = when {
            litertEngine != null -> "litert-lm"
            llmInference != null -> "mediapipe"
            else -> "none"
        }
        return mapOf(
            "loaded" to isLoaded,
            "backend" to backendName,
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
                val cleanPath = modelPath.trim()
                if (isLiteRtLmFile(cleanPath)) {
                    ensureLiteRtLoadedLocked(context.applicationContext, cleanPath)
                } else {
                    ensureMediaPipeLoadedLocked(context.applicationContext, cleanPath, maxTokens)
                }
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
        history: List<Map<String, Any?>>?,
        maxTokens: Int,
        result: MethodChannel.Result
    ) {
        executor.execute {
            try {
                val cleanPath = modelPath.trim()
                val rawOutput = if (isLiteRtLmFile(cleanPath)) {
                    val engine = ensureLiteRtLoadedLocked(context.applicationContext, cleanPath)
                    val safeSys = (systemPrompt ?: "").trim().take(480)
                    val safeUser = prompt.trim().take(2400)
                    val safeMaxOut = maxTokens.coerceIn(128, 512)

                    // Build real native multi-turn initialMessages (like ChatGPT/Gemini)
                    val initialMsgs = mutableListOf<Message>()
                    if (!history.isNullOrEmpty()) {
                        for (turn in history.takeLast(6)) {
                            val role = (turn["role"] ?: "").toString().lowercase()
                            val text = (turn["text"] ?: "").toString().trim().take(220)
                            if (text.isEmpty()) continue
                            if (role == "user") {
                                initialMsgs.add(Message.user(text))
                            } else {
                                initialMsgs.add(Message.model(text))
                            }
                        }
                    }

                    val convConfig = ConversationConfig(
                        systemInstruction = if (safeSys.isNotEmpty()) Contents.of(safeSys) else null,
                        initialMessages = initialMsgs,
                        samplerConfig = SamplerConfig(
                            topK = 40,
                            topP = 0.92,
                            temperature = 0.72
                        )
                    )
                    engine.createConversation(convConfig).use { conv ->
                        // Disable hidden <think> monologue by default so replies take seconds instead of 60-90s
                        conv.sendMessage(
                            text = safeUser,
                            extraContext = mapOf("enable_thinking" to false),
                            maxOutputToken = safeMaxOut
                        ).toString()
                    }
                } else {
                    // Keep MediaPipe maxTokens <= 1024 so ekv1280 mobile models never overflow KV cache
                    val safeMaxTokens = maxTokens.coerceIn(256, 1024)
                    val engine = ensureMediaPipeLoadedLocked(
                        context.applicationContext,
                        cleanPath,
                        safeMaxTokens
                    )
                    val formattedPrompt = formatPromptForModel(
                        modelPath = cleanPath,
                        systemPrompt = systemPrompt,
                        history = history,
                        userPrompt = prompt
                    )
                    engine.generateResponse(formattedPrompt) ?: ""
                }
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
     * Wraps system prompt, native multi-turn history, and current user prompt in
     * the exact chat template expected by each MediaPipe `.task`/`.bin` model family
     * so the model remembers recent turns cleanly without echoing or KV-cache overflow.
     */
    private fun formatPromptForModel(
        modelPath: String,
        systemPrompt: String?,
        history: List<Map<String, Any?>>?,
        userPrompt: String
    ): String {
        val lower = modelPath.lowercase()
        val safeSys = (systemPrompt ?: "")
            .trim()
            .take(320)
        // Strict clamp so ekv1280 models never crash
        val safeUser = userPrompt
            .trim()
            .take(1000)
        val recentTurns = (history ?: emptyList()).takeLast(4)

        return when {
            lower.contains("gemma") -> buildString {
                var sysInjected = false
                for (turn in recentTurns) {
                    val role = (turn["role"] ?: "").toString().lowercase()
                    val text = (turn["text"] ?: "").toString().trim().take(160)
                    if (text.isEmpty()) continue
                    if (role == "user") {
                        append("<start_of_turn>user\n")
                        if (!sysInjected && safeSys.isNotEmpty()) {
                            append(safeSys)
                            append("\n\n")
                            sysInjected = true
                        }
                        append(text)
                        append("<end_of_turn>\n")
                    } else {
                        append("<start_of_turn>model\n")
                        append(text)
                        append("<end_of_turn>\n")
                    }
                }
                append("<start_of_turn>user\n")
                if (!sysInjected && safeSys.isNotEmpty()) {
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
                for (turn in recentTurns) {
                    val role = if ((turn["role"] ?: "").toString().lowercase() == "user") "user" else "assistant"
                    val text = (turn["text"] ?: "").toString().trim().take(160)
                    if (text.isEmpty()) continue
                    append("<|start_header_id|>$role<|end_header_id|>\n\n")
                    append(text)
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
                for (turn in recentTurns) {
                    val role = if ((turn["role"] ?: "").toString().lowercase() == "user") "user" else "assistant"
                    val text = (turn["text"] ?: "").toString().trim().take(160)
                    if (text.isEmpty()) continue
                    append("<|im_start|>$role\n")
                    append(text)
                    append("<|im_end|>\n")
                }
                append("<|im_start|>user\n")
                append(safeUser)
                append("<|im_end|>\n<|im_start|>assistant\n")
            }
        }
    }

    /**
     * Removes leaked special tokens, hides raw `<think>...</think>` reasoning
     * blocks when a final answer follows, and cuts off runaway newline loops.
     */
    private fun sanitizeOutput(raw: String): String {
        var text = raw
            .replace("<|im_end|>", "")
            .replace("<|im_start|>", "")
            .replace("<end_of_turn>", "")
            .replace("<|eot_id|>", "")
            .replace("<|endoftext|>", "")

        // Strip <think>...</think> reasoning wrapper if the model produced a final answer after it
        val thinkEndIdx = text.indexOf("</think>")
        if (thinkEndIdx >= 0) {
            val afterThink = text.substring(thinkEndIdx + "</think>".length).trim()
            if (afterThink.isNotEmpty()) {
                text = afterThink
            } else {
                text = text.replace("<think>", "").replace("</think>", "")
            }
        }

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
            closeAllEnginesLocked()
            if (result != null) {
                mainHandler.post { result.success(true) }
            }
        }
    }

    private fun closeAllEnginesLocked() {
        val mp = llmInference
        llmInference = null
        if (mp != null) {
            try {
                mp.close()
            } catch (_: Throwable) {
            }
        }
        val lt = litertEngine
        litertEngine = null
        if (lt != null) {
            try {
                lt.close()
            } catch (_: Throwable) {
            }
        }
        loadedModelPath = null
    }

    private fun ensureLiteRtLoadedLocked(
        appContext: Context,
        cleanPath: String
    ): Engine {
        if (!isModelFileValid(cleanPath)) {
            throw IllegalArgumentException(
                "Fail model tidak sah. Pilih fail .litertlm, .task, atau .bin yang sah."
            )
        }
        val existing = litertEngine
        if (existing != null && loadedModelPath == cleanPath) {
            return existing
        }
        closeAllEnginesLocked()

        // Try GPU backend first (5x-10x faster on Android), then gracefully fall back to CPU
        val created = try {
            val gpuEngine = Engine(
                EngineConfig(
                    modelPath = cleanPath,
                    backend = Backend.GPU(),
                    cacheDir = appContext.cacheDir.path
                )
            )
            gpuEngine.initialize()
            gpuEngine
        } catch (_: Throwable) {
            val cpuEngine = Engine(
                EngineConfig(
                    modelPath = cleanPath,
                    backend = Backend.CPU(),
                    cacheDir = appContext.cacheDir.path
                )
            )
            cpuEngine.initialize()
            cpuEngine
        }

        // Store engine ONLY after initialize() succeeds
        litertEngine = created
        loadedModelPath = cleanPath
        return created
    }

    private fun ensureMediaPipeLoadedLocked(
        appContext: Context,
        cleanPath: String,
        maxTokens: Int
    ): LlmInference {
        if (!isModelFileValid(cleanPath)) {
            throw IllegalArgumentException(
                "Fail model tidak sah. Pilih fail .litertlm, .task, atau .bin yang sah."
            )
        }
        val existing = llmInference
        if (existing != null && loadedModelPath == cleanPath) {
            return existing
        }
        closeAllEnginesLocked()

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
