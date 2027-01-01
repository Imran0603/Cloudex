package com.bytex.cloudex

import android.content.Context
import android.os.Handler
import android.os.Looper
import com.google.ai.edge.litertlm.Backend
import com.google.ai.edge.litertlm.Content
import com.google.ai.edge.litertlm.Contents
import com.google.ai.edge.litertlm.ConversationConfig
import com.google.ai.edge.litertlm.Engine
import com.google.ai.edge.litertlm.EngineConfig
import com.google.ai.edge.litertlm.Message
import com.google.ai.edge.litertlm.MessageCallback
import com.google.ai.edge.litertlm.SamplerConfig
import com.google.mediapipe.tasks.genai.llminference.LlmInference
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/**
 * Universal On-Device Local AI Engine for CloudeX Android.
 *
 * Dual-runtime architecture:
 * - `.litertlm` -> Google LiteRT-LM (`com.google.ai.edge.litertlm:litertlm-android`),
 *   with GPU-first + CPU fallback, native multi-turn history, True Multimodal Vision
 *   (`Content.ImageFile` + `visionBackend`), and Live Token-by-Token Streaming.
 * - `.task` / `.bin` -> Google MediaPipe Tasks GenAI (`com.google.mediapipe:tasks-genai`),
 *   for classic MediaPipe LLM bundles (Gemma 3/2, Qwen 2.5, DeepSeek-R1, Phi-4, TinyLlama).
 */
object LocalOnDeviceLlmEngine {
    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    @Volatile
    var streamEventSink: EventChannel.EventSink? = null

    @Volatile
    private var llmInference: LlmInference? = null

    @Volatile
    private var litertEngine: Engine? = null

    @Volatile
    private var litertHasVision: Boolean = false

    @Volatile
    private var loadedModelPath: String? = null

    private fun isLiteRtLmFile(path: String): Boolean {
        return path.trim().lowercase().endsWith(".litertlm")
    }

    private fun isLikelyVisionModel(path: String): Boolean {
        val lower = path.trim().lowercase()
        return lower.contains("-vl") ||
            lower.contains("_vl") ||
            lower.contains("vision") ||
            lower.contains("gemma-4") ||
            lower.contains("gemma4") ||
            lower.contains("gemma-3n") ||
            lower.contains("gemma3n") ||
            lower.contains("gemma3-4b") ||
            lower.contains("lfm3")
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
            "visionEnabled" to litertHasVision,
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
        imagePath: String?,
        temperature: Double = 0.72,
        maxTokens: Int,
        result: MethodChannel.Result
    ) {
        executor.execute {
            try {
                val cleanPath = modelPath.trim()
                val rawOutput = if (isLiteRtLmFile(cleanPath)) {
                    val engine = ensureLiteRtLoadedLocked(context.applicationContext, cleanPath)
                    val safeSys = (systemPrompt ?: "").trim().take(1600)
                    val rawTrim = prompt.trim()
                    // Preserve BOTH leading context (extracted PDF/file text) AND trailing user question if > 4800 chars
                    val safeUser = if (rawTrim.length <= 4800) {
                        rawTrim
                    } else {
                        rawTrim.take(3600) + "\n...\n" + rawTrim.takeLast(1100)
                    }
                    val safeMaxOut = maxTokens.coerceIn(192, 1536)
                    // Official Qwen3/LiteRT anti-loop rule: avoid greedy decoding (< 0.48) which causes endless repetition!
                    val safeTemp = temperature.coerceIn(0.48, 1.05)

                    // Build real native multi-turn initialMessages (like ChatGPT/Gemini)
                    val initialMsgs = mutableListOf<Message>()
                    if (!history.isNullOrEmpty()) {
                        for (turn in history.takeLast(8)) {
                            val role = (turn["role"] ?: "").toString().lowercase()
                            val text = (turn["text"] ?: "").toString().trim().take(480)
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
                            topK = 24,
                            topP = 0.88,
                            temperature = safeTemp
                        )
                    )

                    val cleanImg = imagePath?.trim()
                    val useNativeVision = litertHasVision &&
                        !cleanImg.isNullOrEmpty() &&
                        File(cleanImg).exists()

                    fun runStream(withVision: Boolean): String {
                        val sb = StringBuilder()
                        val latch = CountDownLatch(1)
                        var streamErr: Throwable? = null
                        val cb = object : MessageCallback {
                            override fun onMessage(message: Message) {
                                if (message.finishReason == null) {
                                    val chunk = message.toString()
                                    if (chunk.isNotEmpty()) {
                                        sb.append(chunk)
                                        mainHandler.post {
                                            streamEventSink?.success(
                                                mapOf("type" to "chunk", "text" to chunk)
                                            )
                                        }
                                    }
                                }
                            }

                            override fun onDone() {
                                mainHandler.post {
                                    streamEventSink?.success(mapOf("type" to "done"))
                                }
                                latch.countDown()
                            }

                            override fun onError(throwable: Throwable) {
                                streamErr = throwable
                                mainHandler.post {
                                    streamEventSink?.success(mapOf("type" to "done"))
                                }
                                latch.countDown()
                            }
                        }

                        engine.createConversation(convConfig).use { conv ->
                            if (withVision && !cleanImg.isNullOrEmpty()) {
                                conv.sendMessageStream(
                                    contents = Contents.of(
                                        Content.ImageFile(cleanImg),
                                        Content.Text(safeUser)
                                    ),
                                    callback = cb,
                                    extraContext = mapOf("enable_thinking" to false),
                                    maxOutputToken = safeMaxOut
                                )
                            } else {
                                conv.sendMessageStream(
                                    text = safeUser,
                                    callback = cb,
                                    extraContext = mapOf("enable_thinking" to false),
                                    maxOutputToken = safeMaxOut
                                )
                            }
                            val finished = latch.await(90, TimeUnit.SECONDS)
                            if (!finished && sb.isEmpty()) {
                                mainHandler.post {
                                    streamEventSink?.success(mapOf("type" to "done"))
                                }
                                throw RuntimeException("Local AI generation timed out after 90s.")
                            }
                        }
                        if (streamErr != null && sb.isEmpty()) {
                            throw streamErr!!
                        }
                        return sb.toString()
                    }

                    if (useNativeVision) {
                        try {
                            runStream(withVision = true)
                        } catch (_: Throwable) {
                            // Clear any partial streamed chunks before falling back to text-only
                            mainHandler.post {
                                streamEventSink?.success(mapOf("type" to "reset"))
                            }
                            runStream(withVision = false)
                        }
                    } else {
                        runStream(withVision = false)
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
        litertHasVision = false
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

        val wantsVision = isLikelyVisionModel(cleanPath)
        var created: Engine? = null
        var visionReady = false

        // 1. If model supports vision (.litertlm VL / Gemma 3 / Gemma 4), try GPU+Vision then CPU+Vision
        if (wantsVision) {
            created = try {
                val e = Engine(
                    EngineConfig(
                        modelPath = cleanPath,
                        backend = Backend.GPU(),
                        visionBackend = Backend.CPU(),
                        cacheDir = appContext.cacheDir.path
                    )
                )
                e.initialize()
                visionReady = true
                e
            } catch (_: Throwable) {
                try {
                    val e = Engine(
                        EngineConfig(
                            modelPath = cleanPath,
                            backend = Backend.CPU(),
                            visionBackend = Backend.CPU(),
                            cacheDir = appContext.cacheDir.path
                        )
                    )
                    e.initialize()
                    visionReady = true
                    e
                } catch (_: Throwable) {
                    null
                }
            }
        }

        // 2. Standard text-only path: GPU first (5x-10x faster), then CPU fallback
        if (created == null) {
            created = try {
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
        }

        // Store engine ONLY after initialize() succeeds
        litertEngine = created
        loadedModelPath = cleanPath
        litertHasVision = visionReady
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
