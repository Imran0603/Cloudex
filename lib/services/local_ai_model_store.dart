import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:cloudex_ai_core/cloudex_ai_core.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'backend_gateway_service.dart';
import 'cloudex_ai_hub.dart';
import 'device_performance_service.dart';

enum LocalAiModelCategory {
  ultraLight,
  dailyAllRounder,
  smartReasoning,
  codingTech,
  multilingual,
}

class LocalAiDeviceRecommendation {
  final int ramGb;
  final int cpuCores;
  final String tierTitle;
  final String advice;
  final Set<String> recommendedModelIds;

  const LocalAiDeviceRecommendation({
    required this.ramGb,
    required this.cpuCores,
    required this.tierTitle,
    required this.advice,
    required this.recommendedModelIds,
  });
}

class LocalAiModelSpec {
  final String id;
  final String name;
  final String publisher;
  final LocalAiModelCategory category;
  final String repoId;
  final String? fallbackRepoId;
  final String? preferredFilename;
  final String approxSizeLabel;
  final String minRamLabel;
  final int intelligenceScore; // 1..5
  final String speedLabel;
  final String summary;
  final List<String> capabilities;
  final bool recommended;
  final bool usesSharedProxy;

  const LocalAiModelSpec({
    required this.id,
    required this.name,
    required this.publisher,
    required this.category,
    required this.repoId,
    this.fallbackRepoId,
    this.preferredFilename,
    required this.approxSizeLabel,
    required this.minRamLabel,
    required this.intelligenceScore,
    required this.speedLabel,
    required this.summary,
    required this.capabilities,
    this.recommended = false,
    this.usesSharedProxy = false,
  });

  int get minRamGb {
    final m = RegExp(r'(\d+)\s*GB', caseSensitive: false).firstMatch(minRamLabel);
    return int.tryParse(m?.group(1) ?? '') ?? 6;
  }

  String get huggingFacePageUrl => 'https://huggingface.co/$repoId';
}

class LocalAiDownloadProgress {
  final String modelId;
  final int receivedBytes;
  final int totalBytes;
  final String statusText;

  const LocalAiDownloadProgress({
    required this.modelId,
    required this.receivedBytes,
    required this.totalBytes,
    required this.statusText,
  });

  double? get fraction =>
      totalBytes > 0 ? (receivedBytes / totalBytes).clamp(0.0, 1.0) : null;
}

/// Curated catalog & in-app downloader for Universal On-Device Offline LLMs
/// (`.litertlm`, `.task`, `.bin`) powered by dual native engines:
/// Google LiteRT-LM (`.litertlm`) + Google MediaPipe Tasks GenAI (`.task`/`.bin`).
///
/// Download routing:
/// - Public repos download directly from Hugging Face (or via CloudeX Worker
///   shared proxy `/api/ai/local-models/download` using server-side `HF_BYTEX_TOKEN`).
/// - Gated repos automatically fall back to the CloudeX Worker shared proxy so
///   every user can download without putting any secret token in the APK.
class LocalAiModelStore extends ChangeNotifier {
  LocalAiModelStore._();
  static final LocalAiModelStore instance = LocalAiModelStore._();

  static const List<LocalAiModelSpec> catalog = [
    // =========================================================================
    // 1. ULTRA-RINGAN & LAJU (3GB–4GB RAM) — Verified .litertlm & .task
    // =========================================================================
    LocalAiModelSpec(
      id: 'smollm_135m',
      name: 'SmolLM 135M Instruct',
      publisher: 'HuggingFaceTB · MediaPipe',
      category: LocalAiModelCategory.ultraLight,
      repoId: 'litert-community/SmolLM-135M-Instruct',
      approxSizeLabel: '~140 MB',
      minRamLabel: '3GB+ RAM',
      intelligenceScore: 2,
      speedLabel: 'Sangat Laju',
      summary:
          'Model paling ringan untuk phone spec rendah. Sesuai untuk nota pendek, draf mesej ringkas & ujian pantas.',
      capabilities: ['Nota Ringkas', 'Draf Cepat', 'Jimat Bateri'],
    ),
    LocalAiModelSpec(
      id: 'gemma3_270m',
      name: 'Google Gemma 3 270M IT',
      publisher: 'Google · MediaPipe',
      category: LocalAiModelCategory.ultraLight,
      repoId: 'litert-community/gemma-3-270m-it',
      approxSizeLabel: '~280 MB',
      minRamLabel: '4GB+ RAM',
      intelligenceScore: 3,
      speedLabel: 'Sangat Laju',
      summary:
          'Versi mikro Gemma 3 rasmi dari Google. Pantas untuk klasifikasi task, ringkasan pendek & jawapan segera.',
      capabilities: ['Ringkasan Pantas', 'Klasifikasi Task', 'Google Gemma'],
    ),
    LocalAiModelSpec(
      id: 'qwen3_06b',
      name: 'Qwen 3 0.6B (LiteRT-LM)',
      publisher: 'Alibaba Qwen · LiteRT-LM',
      category: LocalAiModelCategory.ultraLight,
      repoId: 'litert-community/Qwen3-0.6B',
      preferredFilename: 'Qwen3-0.6B_dynamic_wi4b32_afp32.litertlm',
      approxSizeLabel: '~328 MB',
      minRamLabel: '4GB+ RAM',
      intelligenceScore: 3,
      speedLabel: 'Sangat Laju',
      summary:
          'Generasi terbaru Qwen 3 versi ultra-ringan (.litertlm). Sangat laju untuk chat pantas, BM/EN & draf task.',
      capabilities: ['Qwen 3 Baru', 'BM & EN', 'Sangat Ringan'],
      recommended: true,
    ),
    LocalAiModelSpec(
      id: 'smollm2_360m',
      name: 'SmolLM2 360M Instruct',
      publisher: 'HuggingFaceTB · LiteRT-LM',
      category: LocalAiModelCategory.ultraLight,
      repoId: 'litert-community/SmolLM2-360M-Instruct',
      preferredFilename: 'SmolLM2_360M_instruct.litertlm',
      approxSizeLabel: '~356 MB',
      minRamLabel: '4GB+ RAM',
      intelligenceScore: 3,
      speedLabel: 'Sangat Laju',
      summary:
          'Naik taraf SmolLM generasi ke-2 (.litertlm). Lebih kemas & pintar dari 135M tetapi masih sangat ringan.',
      capabilities: ['Ultra-Ringan', 'Ringkasan', 'Jimat RAM'],
    ),
    LocalAiModelSpec(
      id: 'qwen25_05b',
      name: 'Qwen 2.5 0.5B Instruct',
      publisher: 'Alibaba Qwen · MediaPipe',
      category: LocalAiModelCategory.ultraLight,
      repoId: 'litert-community/Qwen2.5-0.5B-Instruct',
      approxSizeLabel: '~500 MB',
      minRamLabel: '4GB+ RAM',
      intelligenceScore: 3,
      speedLabel: 'Laju',
      summary:
          'Ringan tetapi sudah faham Bahasa Melayu & Inggeris dengan baik. Sesuai untuk chat & draf task cepat.',
      capabilities: ['Chat Offline', 'BM & EN', 'Draf Task'],
    ),
    LocalAiModelSpec(
      id: 'falcon_h1_05b',
      name: 'Falcon-H1 0.5B Instruct',
      publisher: 'TII Falcon · LiteRT-LM',
      category: LocalAiModelCategory.ultraLight,
      repoId: 'litert-community/Falcon-H1-0.5B-Instruct',
      preferredFilename: 'Falcon-H1-0.5B-Instruct_int8.litertlm',
      approxSizeLabel: '~620 MB',
      minRamLabel: '4GB+ RAM',
      intelligenceScore: 3,
      speedLabel: 'Laju',
      summary:
          'Seni bina hibrid Falcon-H1 (.litertlm) yang laju & efisien untuk jawapan ringkas dan pemahaman konteks.',
      capabilities: ['Falcon Hybrid', 'Laju', 'Chat Ringkas'],
    ),

    // =========================================================================
    // 2. HARIAN & SERBA BOLEH (6GB+ RAM) — Verified .litertlm & .task
    // =========================================================================
    LocalAiModelSpec(
      id: 'gemma3_1b',
      name: 'Google Gemma 3 1B IT (INT4)',
      publisher: 'Google · MediaPipe',
      category: LocalAiModelCategory.dailyAllRounder,
      repoId: 'aquhm/gemma3-1b-it-int4-litert',
      fallbackRepoId: 'litert-community/Gemma3-1B-IT',
      preferredFilename: 'gemma3-1b-it-int4.task',
      approxSizeLabel: '~554 MB',
      minRamLabel: '6GB+ RAM',
      intelligenceScore: 4,
      speedLabel: 'Laju & Seimbang',
      summary:
          'Pilihan #1 untuk kegunaan harian. Saiz kecil (~554 MB) tapi pintar untuk Chat, CloudeX Task & CloudeX Learn.',
      capabilities: ['Chat Harian', 'CloudeX Task', 'Ringkasan', 'Google Gemma'],
      recommended: true,
    ),
    LocalAiModelSpec(
      id: 'olmo2_1b',
      name: 'AllenAI OLMo 2 1B Instruct',
      publisher: 'AllenAI · LiteRT-LM',
      category: LocalAiModelCategory.dailyAllRounder,
      repoId: 'litert-community/OLMo-2-1B-Instruct',
      preferredFilename: 'OLMo-2-1B-Instruct_q4_block32_ekv4096.litertlm',
      approxSizeLabel: '~891 MB',
      minRamLabel: '6GB+ RAM',
      intelligenceScore: 4,
      speedLabel: 'Laju',
      summary:
          'Model 100% open-source dari AllenAI dengan konteks 4K (.litertlm). Bagus untuk nota belajar & bacaan panjang.',
      capabilities: ['Open Source', 'Konteks 4K', 'Nota Belajar'],
    ),
    LocalAiModelSpec(
      id: 'qwen3_17b',
      name: 'Qwen 3 1.7B (LiteRT-LM)',
      publisher: 'Alibaba Qwen · LiteRT-LM',
      category: LocalAiModelCategory.dailyAllRounder,
      repoId: 'litert-community/Qwen3-1.7B',
      preferredFilename: 'Qwen3-1.7B_dynamic_wi4b32_afp32.litertlm',
      approxSizeLabel: '~932 MB',
      minRamLabel: '6GB+ RAM',
      intelligenceScore: 4,
      speedLabel: 'Laju & Pintar',
      summary:
          'Antara model offline terbaik bawah 1GB! Sangat faham Bahasa Melayu, logik tajam & hebat untuk Chat & Task.',
      capabilities: ['Qwen 3 Baru', 'BM & EN Pro', 'Chat & Task'],
      recommended: true,
    ),
    LocalAiModelSpec(
      id: 'tinyllama_11b',
      name: 'TinyLlama 1.1B Chat',
      publisher: 'TinyLlama · MediaPipe',
      category: LocalAiModelCategory.dailyAllRounder,
      repoId: 'litert-community/TinyLlama-1.1B-Chat-v1.0',
      approxSizeLabel: '~1.1 GB',
      minRamLabel: '4GB–6GB RAM',
      intelligenceScore: 3,
      speedLabel: 'Laju',
      summary:
          'Model open-source klasik 1.1B yang ringan dan stabil di hampir semua phone Android untuk soal jawab harian.',
      capabilities: ['Chat Offline', 'Stabil', 'Semua Phone'],
    ),
    LocalAiModelSpec(
      id: 'qwen25_15b',
      name: 'Qwen 2.5 1.5B Instruct',
      publisher: 'Alibaba Qwen · MediaPipe',
      category: LocalAiModelCategory.dailyAllRounder,
      repoId: 'litert-community/Qwen2.5-1.5B-Instruct',
      approxSizeLabel: '~1.5 GB',
      minRamLabel: '6GB+ RAM',
      intelligenceScore: 4,
      speedLabel: 'Seimbang',
      summary:
          'Sangat kuat untuk JSON berstruktur (AI Task Auto-Project & Subtask), coding asas dan faham BM/EN dengan baik.',
      capabilities: ['Task & JSON', 'BM & EN', 'Coding Asas', 'Auto-Project'],
      recommended: true,
    ),
    LocalAiModelSpec(
      id: 'gemma2_2b',
      name: 'Google Gemma 2 2B IT',
      publisher: 'Google · MediaPipe',
      category: LocalAiModelCategory.dailyAllRounder,
      repoId: 'litert-community/Gemma2-2B-IT',
      approxSizeLabel: '~1.6 GB',
      minRamLabel: '6GB–8GB RAM',
      intelligenceScore: 4,
      speedLabel: 'Seimbang',
      summary:
          'Model Google Gemma 2 2B yang sangat terbukti stabil di MediaPipe Android untuk penulisan, chat & CloudeX Learn.',
      capabilities: ['Google Gemma', 'CloudeX Learn', 'Penulisan', 'Stabil'],
    ),
    LocalAiModelSpec(
      id: 'smollm2_17b',
      name: 'SmolLM2 1.7B Instruct',
      publisher: 'HuggingFaceTB · LiteRT-LM',
      category: LocalAiModelCategory.dailyAllRounder,
      repoId: 'litert-community/SmolLM2-1.7B-Instruct',
      preferredFilename: 'SmolLM2-1_7B-Instruct_dynamic_wi8_afp32.litertlm',
      approxSizeLabel: '~1.65 GB',
      minRamLabel: '6GB–8GB RAM',
      intelligenceScore: 4,
      speedLabel: 'Seimbang',
      summary:
          'Versi besar SmolLM2 (INT8) untuk penulisan teks yang kemas, ringkasan dokumen & perbualan harian.',
      capabilities: ['Penulisan Kemas', 'INT8 Tepat', 'Chat Harian'],
    ),

    // =========================================================================
    // 3. PENAAKULAN & PINTAR (FLAGSHIP — 8GB+ RAM)
    // =========================================================================
    LocalAiModelSpec(
      id: 'deepseek_r1_15b',
      name: 'DeepSeek-R1 Distill Qwen 1.5B',
      publisher: 'DeepSeek · MediaPipe',
      category: LocalAiModelCategory.smartReasoning,
      repoId: 'litert-community/DeepSeek-R1-Distill-Qwen-1.5B',
      approxSizeLabel: '~1.6 GB',
      minRamLabel: '8GB+ RAM',
      intelligenceScore: 5,
      speedLabel: 'Sederhana',
      summary:
          'Berfikir langkah demi langkah (Chain-of-Thought) sebelum menjawab. Hebat untuk matematik, coding & analisis.',
      capabilities: ['Reasoning (CoT)', 'Matematik', 'Coding', 'Analisis'],
    ),
    LocalAiModelSpec(
      id: 'gemma4_e2b',
      name: 'Google Gemma 4 E2B IT',
      publisher: 'Google · MediaPipe',
      category: LocalAiModelCategory.smartReasoning,
      repoId: 'litert-community/gemma-4-E2B-it-litert-lm',
      approxSizeLabel: '~1.8 GB',
      minRamLabel: '8GB+ RAM',
      intelligenceScore: 5,
      speedLabel: 'Sederhana',
      summary:
          'Generasi terbaru Google Gemma untuk phone flagship. Kualiti jawapan, pemahaman & tutor pembelajaran sangat tinggi.',
      capabilities: ['Gemma Terbaru', 'Tutor Learn', 'Penulisan Pro'],
    ),
    LocalAiModelSpec(
      id: 'smollm3_3b',
      name: 'SmolLM3 3B (LiteRT-LM)',
      publisher: 'HuggingFaceTB · LiteRT-LM',
      category: LocalAiModelCategory.smartReasoning,
      repoId: 'litert-community/SmolLM3-3B',
      preferredFilename: 'SmolLM3-3B_q4_block32_ekv4096_long_prompt_fix.litertlm',
      approxSizeLabel: '~1.9 GB',
      minRamLabel: '8GB+ RAM',
      intelligenceScore: 5,
      speedLabel: 'Sederhana',
      summary:
          'Model 3B generasi baharu dari HuggingFace (.litertlm, konteks 4K) dengan penaakulan mantap & jawapan terperinci.',
      capabilities: ['Reasoning 3B', 'Konteks 4K', 'BM & EN'],
      recommended: true,
    ),
    LocalAiModelSpec(
      id: 'lfm3_vl_2b',
      name: 'Liquid LFM3 2B (LiteRT-LM)',
      publisher: 'Liquid AI · LiteRT-LM',
      category: LocalAiModelCategory.smartReasoning,
      repoId: 'litert-community/LFM3-VL-2B-LiteRT',
      preferredFilename: 'LFM3-VL-2B_int4.litertlm',
      approxSizeLabel: '~1.95 GB',
      minRamLabel: '8GB+ RAM',
      intelligenceScore: 5,
      speedLabel: 'Sederhana',
      summary:
          'Seni bina hibrid Liquid AI 2B (.litertlm) yang sangat pintar berfikir langkah demi langkah untuk analisis kompleks.',
      capabilities: ['Liquid AI', 'Vision', 'Reasoning', 'Flagship 2B'],
    ),
    LocalAiModelSpec(
      id: 'qwen3_4b',
      name: 'Qwen 3 4B (INT4 · LiteRT-LM)',
      publisher: 'Alibaba Qwen · LiteRT-LM',
      category: LocalAiModelCategory.smartReasoning,
      repoId: 'litert-community/Qwen3-4B',
      preferredFilename: 'qwen3_4b_mixed_int4.litertlm',
      approxSizeLabel: '~2.15 GB',
      minRamLabel: '8GB–12GB RAM',
      intelligenceScore: 5,
      speedLabel: 'Flagship',
      summary:
          'Raja model offline 4B (.litertlm)! Sangat pintar dalam Bahasa Melayu, penaakulan mendalam, penulisan & analisis.',
      capabilities: ['Qwen 3 4B', 'BM & EN Pro', 'Reasoning Pro'],
      recommended: true,
    ),
    LocalAiModelSpec(
      id: 'gemma3_4b',
      name: 'Google Gemma 3 4B IT',
      publisher: 'Google · MediaPipe',
      category: LocalAiModelCategory.smartReasoning,
      repoId: 'litert-community/Gemma3-4B-IT',
      approxSizeLabel: '~2.9 GB',
      minRamLabel: '8GB–12GB RAM',
      intelligenceScore: 5,
      speedLabel: 'Flagship',
      summary:
          'Model 4B berprestasi tinggi dari Google untuk phone flagship. Jawapan panjang, BM/EN & analisis sangat pintar.',
      capabilities: ['Flagship 4B', 'Penulisan Panjang', 'BM & EN'],
    ),

    // =========================================================================
    // 4. CODING & TEKNIKAL (6GB–12GB RAM)
    // =========================================================================
    LocalAiModelSpec(
      id: 'qwen25_coder_15b',
      name: 'Qwen 2.5 Coder 1.5B',
      publisher: 'Alibaba Qwen · LiteRT-LM',
      category: LocalAiModelCategory.codingTech,
      repoId: 'litert-community/Qwen2.5-Coder-1.5B-Instruct',
      preferredFilename: 'Qwen2.5-Coder-1.5B-Instruct_int4_long_prompt_fix.litertlm',
      approxSizeLabel: '~1.05 GB',
      minRamLabel: '6GB+ RAM',
      intelligenceScore: 4,
      speedLabel: 'Laju & Tepat',
      summary:
          'Model pakar coding 1.5B (.litertlm) — laju untuk tulis kod Dart/Flutter, Python, JS, SQL & debug error offline.',
      capabilities: ['Pakar Coding', 'Flutter/Python', 'Debug Error'],
      recommended: true,
    ),
    LocalAiModelSpec(
      id: 'phi4_mini',
      name: 'Microsoft Phi-4 Mini Instruct',
      publisher: 'Microsoft · MediaPipe',
      category: LocalAiModelCategory.codingTech,
      repoId: 'litert-community/Phi-4-mini-instruct',
      approxSizeLabel: '~2.5 GB',
      minRamLabel: '8GB+ RAM',
      intelligenceScore: 5,
      speedLabel: 'Sederhana',
      summary:
          'Model padat berkuasa tinggi dari Microsoft. Cemerlang dalam coding, logik, sains, matematik & perancangan projek.',
      capabilities: ['Coding & Debug', 'Logik & Sains', 'Matematik'],
    ),
    LocalAiModelSpec(
      id: 'qwen25_coder_3b',
      name: 'Qwen 2.5 Coder 3B Pro',
      publisher: 'Alibaba Qwen · LiteRT-LM',
      category: LocalAiModelCategory.codingTech,
      repoId: 'litert-community/Qwen2.5-Coder-3B-Instruct',
      preferredFilename: 'Qwen2.5_Coder_3B_It.litertlm',
      approxSizeLabel: '~3.2 GB',
      minRamLabel: '12GB+ RAM',
      intelligenceScore: 5,
      speedLabel: 'Flagship',
      summary:
          'Pakar coding 3B paling berkuasa (.litertlm) untuk phone flagship 12GB RAM. Refactoring, seni bina & debug kompleks.',
      capabilities: ['Coding Pro 3B', 'Refactor', 'Flagship 12GB'],
    ),

    // =========================================================================
    // 5. BAHASA & TERJEMAHAN
    // =========================================================================
    LocalAiModelSpec(
      id: 'translategemma_4b',
      name: 'Google TranslateGemma 4B IT',
      publisher: 'Google · MediaPipe',
      category: LocalAiModelCategory.multilingual,
      repoId: 'litert-community/TranslateGemma-4B-IT',
      approxSizeLabel: '~3.2 GB',
      minRamLabel: '12GB+ RAM',
      intelligenceScore: 5,
      speedLabel: 'Flagship',
      summary:
          'Model terjemahan khusus dari Google Gemma untuk terjemahan tepat pelbagai bahasa dunia 100% offline.',
      capabilities: ['Terjemahan Tepat', 'Google Gemma', 'Flagship 12GB'],
    ),
  ];

  static String categoryTitle(LocalAiModelCategory cat) {
    switch (cat) {
      case LocalAiModelCategory.ultraLight:
        return '⚡ Ultra-Ringan';
      case LocalAiModelCategory.dailyAllRounder:
        return '🌟 Harian';
      case LocalAiModelCategory.smartReasoning:
        return '🧠 Pintar & Logik';
      case LocalAiModelCategory.codingTech:
        return '💻 Coding';
      case LocalAiModelCategory.multilingual:
        return '🌍 Bahasa';
    }
  }

  /// Evaluates the user's real device RAM, CPU cores, and render tier via
  /// [DevicePerformanceService] to recommend the smartest safe offline models.
  static LocalAiDeviceRecommendation getDeviceRecommendation() {
    final perf = DevicePerformanceService.instance;
    final profile = perf.profile;
    final ramGb = profile.totalRamMb > 0
        ? (profile.totalRamMb / 1024.0).round().clamp(2, 32)
        : 6;
    final cores = profile.cpuCores > 0 ? profile.cpuCores : 8;
    final isHighTier = perf.renderTier == DeviceRenderTier.high;

    if (ramGb >= 11 || (ramGb >= 8 && isHighTier && cores >= 8)) {
      return LocalAiDeviceRecommendation(
        ramGb: ramGb,
        cpuCores: cores,
        tierTitle: ramGb >= 11
            ? 'Flagship (${ramGb}GB RAM)'
            : 'Flagship Killer (${ramGb}GB RAM)',
        advice:
            'Phone kau berkuasa tinggi! Boleh jalankan model pintar 1.7B–4B (Qwen 3 4B, SmolLM3 3B, Qwen Coder, Phi-4 Mini) dengan lancar.',
        recommendedModelIds: ramGb >= 11
            ? const {'qwen3_4b', 'smollm3_3b', 'qwen25_coder_3b', 'phi4_mini', 'gemma3_4b', 'qwen3_17b'}
            : const {'qwen3_17b', 'smollm3_3b', 'qwen25_coder_15b', 'qwen3_4b', 'deepseek_r1_15b', 'gemma3_1b'},
      );
    }

    if (ramGb >= 6) {
      return LocalAiDeviceRecommendation(
        ramGb: ramGb,
        cpuCores: cores,
        tierTitle: 'Pertengahan (${ramGb}GB RAM)',
        advice:
            'Disyorkan model 1B–1.7B (Qwen 3 1.7B, Google Gemma 3 1B atau Qwen Coder 1.5B) untuk keseimbangan terbaik antara pintar dan laju.',
        recommendedModelIds: const {'qwen3_17b', 'gemma3_1b', 'qwen25_coder_15b', 'qwen25_15b', 'olmo2_1b'},
      );
    }

    return LocalAiDeviceRecommendation(
      ramGb: ramGb,
      cpuCores: cores,
      tierTitle: 'Spec Ringan (${ramGb}GB RAM)',
      advice:
          'Disyorkan model Ultra-Ringan (bawah 600 MB) seperti Qwen 3 0.6B, Gemma 3 1B INT4 atau SmolLM2 360M supaya phone kekal lancar & tidak force-close.',
      recommendedModelIds: const {'qwen3_06b', 'gemma3_1b', 'smollm2_360m', 'gemma3_270m', 'smollm_135m'},
    );
  }

  final Map<String, String> _downloadedPaths = {};
  LocalAiDownloadProgress? _activeDownload;
  http.Client? _activeClient;
  bool _cancelled = false;

  LocalAiDownloadProgress? get activeDownload => _activeDownload;
  bool get isDownloading => _activeDownload != null;

  String? downloadedPathFor(String modelId) => _downloadedPaths[modelId];
  bool isDownloaded(String modelId) => _downloadedPaths.containsKey(modelId);

  String get _workerBaseUrl =>
      BackendGatewayService.instance.cloudflareWorkerUrl
          .replaceAll(RegExp(r'/+$'), '');

  Future<Directory> _modelsDir() async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}/local_ai_models');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Scans `<appDocuments>/local_ai_models` to detect already-downloaded models.
  Future<void> refreshDownloadedModels() async {
    if (kIsWeb) return;
    try {
      final dir = await _modelsDir();
      final files = dir
          .listSync()
          .whereType<File>()
          .where((f) {
            final lower = f.path.toLowerCase();
            return (lower.endsWith('.litertlm') ||
                    lower.endsWith('.task') ||
                    lower.endsWith('.bin')) &&
                f.lengthSync() > 1024 * 1024;
          })
          .toList();

      _downloadedPaths.clear();
      for (final spec in catalog) {
        final prefix = '${spec.id}__';
        final match = files.where((f) {
          final name = f.uri.pathSegments.last;
          return name.startsWith(prefix) ||
              (spec.preferredFilename != null && name == spec.preferredFilename);
        }).firstOrNull;
        if (match != null) {
          _downloadedPaths[spec.id] = match.path;
        }
      }
      notifyListeners();
    } catch (e) {
      debugPrint('LocalAiModelStore scan warning: $e');
    }
  }

  void cancelDownload() {
    _cancelled = true;
    try {
      _activeClient?.close();
    } catch (_) {}
    _activeClient = null;
    _activeDownload = null;
    notifyListeners();
  }

  Future<({String repoId, String filename, int? size, bool viaWorker})?>
      _resolveTaskFileInRepo(
    String repoId, {
    String? preferredFilename,
    String? hfToken,
    bool preferWorkerProxy = false,
  }) async {
    Future<List<Map>?> fetchTree({required bool viaWorker}) async {
      final uri = viaWorker
          ? Uri.parse(
              '$_workerBaseUrl/api/ai/local-models/tree?repo=${Uri.encodeQueryComponent(repoId)}',
            )
          : Uri.parse('https://huggingface.co/api/models/$repoId/tree/main');
      final headers = <String, String>{
        'Accept': 'application/json',
        if (!viaWorker && hfToken != null && hfToken.trim().isNotEmpty)
          'Authorization': 'Bearer ${hfToken.trim()}',
      };
      try {
        final res = await http
            .get(uri, headers: headers)
            .timeout(const Duration(seconds: 15));
        if (res.statusCode != 200) return null;
        final decoded = jsonDecode(res.body);
        if (decoded is List) return decoded.whereType<Map>().toList();
      } catch (_) {}
      return null;
    }

    bool usedWorker = preferWorkerProxy;
    var entries = await fetchTree(viaWorker: preferWorkerProxy);
    if (entries == null) {
      usedWorker = !preferWorkerProxy;
      entries = await fetchTree(viaWorker: usedWorker);
    }
    if (entries == null || entries.isEmpty) return null;

    if (preferredFilename != null && preferredFilename.isNotEmpty) {
      for (final e in entries) {
        final p = (e['path'] ?? '').toString();
        if (p == preferredFilename) {
          return (
            repoId: repoId,
            filename: p,
            size: (e['size'] as num?)?.toInt(),
            viaWorker: usedWorker,
          );
        }
      }
    }

    final modelFiles = entries.where((e) {
      final p = (e['path'] ?? '').toString().toLowerCase();
      return p.endsWith('.litertlm') ||
          p.endsWith('.task') ||
          p.endsWith('.bin');
    }).toList();

    if (modelFiles.isEmpty) return null;

    modelFiles.sort((a, b) {
      final pa = (a['path'] ?? '').toString().toLowerCase();
      final pb = (b['path'] ?? '').toString().toLowerCase();
      int score(String p) {
        int s = 0;
        if (p.endsWith('.litertlm')) s += 55;
        if (p.endsWith('.task')) s += 50;
        if (p.contains('int4') || p.contains('q4') || p.contains('wi4')) s += 20;
        if (p.contains('q8') || p.contains('int8') || p.contains('wi8')) s += 10;
        if (p.contains('long_prompt_fix')) s += 6;
        if (p.contains('ekv1280') || p.contains('ekv2048') || p.contains('ekv4096')) s += 8;
        if (p.contains('web')) s -= 40;
        if (p.contains('f16') || p.contains('fp16')) s -= 25;
        // Penalize SoC-specific NPU bundles so CPU/universal builds win
        if (p.contains('mediatek') ||
            p.contains('qualcomm') ||
            p.contains('google_tensor') ||
            p.contains('mt699') ||
            p.contains('sm885')) {
          s -= 50;
        }
        return s;
      }

      return score(pb).compareTo(score(pa));
    });

    final chosen = modelFiles.first;
    return (
      repoId: repoId,
      filename: (chosen['path'] ?? '').toString(),
      size: (chosen['size'] as num?)?.toInt(),
      viaWorker: usedWorker,
    );
  }

  /// Downloads any curated [LocalAiModelSpec] (automatically using CloudeX
  /// Worker's shared `HF_BYTEX_TOKEN` proxy when needed so every user can
  /// download without setting up personal Hugging Face credentials).
  Future<String> downloadAndActivate(
    LocalAiModelSpec spec, {
    String? hfToken,
  }) async {
    if (_activeDownload != null) {
      throw StateError('Satu muat turun model sedang berjalan.');
    }
    _cancelled = false;
    _activeDownload = LocalAiDownloadProgress(
      modelId: spec.id,
      receivedBytes: 0,
      totalBytes: 0,
      statusText: 'Menyemak fail model...',
    );
    notifyListeners();

    File? partFile;
    try {
      final hasUserToken = hfToken != null && hfToken.trim().isNotEmpty;
      final preferWorker = spec.usesSharedProxy && !hasUserToken;

      var resolved = await _resolveTaskFileInRepo(
        spec.repoId,
        preferredFilename: spec.preferredFilename,
        hfToken: hfToken,
        preferWorkerProxy: preferWorker,
      );
      if (resolved == null && spec.fallbackRepoId != null) {
        resolved = await _resolveTaskFileInRepo(
          spec.fallbackRepoId!,
          preferredFilename: spec.preferredFilename,
          hfToken: hfToken,
          preferWorkerProxy: true,
        );
      }
      if (resolved == null) {
        throw StateError('Fail .litertlm/.task tiada di repo ini.');
      }

      final directUrl =
          'https://huggingface.co/${resolved.repoId}/resolve/main/${Uri.encodeComponent(resolved.filename)}?download=true';
      final workerUrl =
          '$_workerBaseUrl/api/ai/local-models/download?repo=${Uri.encodeQueryComponent(resolved.repoId)}&file=${Uri.encodeQueryComponent(resolved.filename)}';

      final client = http.Client();
      _activeClient = client;

      Future<http.StreamedResponse> openStream({required bool viaWorker}) async {
        final req = http.Request('GET', Uri.parse(viaWorker ? workerUrl : directUrl));
        if (!viaWorker && hasUserToken) {
          req.headers['Authorization'] = 'Bearer ${hfToken.trim()}';
        }
        return client.send(req);
      }

      var response = await openStream(viaWorker: resolved.viaWorker);
      if ((response.statusCode == 401 || response.statusCode == 403) &&
          !resolved.viaWorker) {
        // Automatic fallback to CloudeX Worker shared HF_BYTEX_TOKEN proxy
        await response.stream.drain();
        response = await openStream(viaWorker: true);
      }

      if (response.statusCode == 401 || response.statusCode == 403) {
        throw StateError(
          'Akses repo berlesen disekat (HTTP ${response.statusCode}). Pastikan lesen model sudah dipersetujui pada akaun Hugging Face.',
        );
      }
      if (response.statusCode != 200) {
        throw StateError('Gagal muat turun (HTTP ${response.statusCode}).');
      }

      final total = response.contentLength ?? resolved.size ?? 0;
      final dir = await _modelsDir();
      final safeBase =
          resolved.filename.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
      final finalPath = '${dir.path}/${spec.id}__$safeBase';
      partFile = File('$finalPath.part');
      if (await partFile.exists()) {
        await partFile.delete();
      }

      final sink = partFile.openWrite();
      int received = 0;
      int lastNotifyMs = 0;

      await for (final chunk in response.stream) {
        if (_cancelled) {
          await sink.close();
          if (await partFile.exists()) await partFile.delete();
          throw StateError('Muat turun dibatalkan.');
        }
        sink.add(chunk);
        received += chunk.length;
        final nowMs = DateTime.now().millisecondsSinceEpoch;
        if (nowMs - lastNotifyMs >= 200) {
          lastNotifyMs = nowMs;
          final recMb = (received / (1024 * 1024)).toStringAsFixed(1);
          final totMb =
              total > 0 ? (total / (1024 * 1024)).toStringAsFixed(1) : '?';
          _activeDownload = LocalAiDownloadProgress(
            modelId: spec.id,
            receivedBytes: received,
            totalBytes: total,
            statusText: '$recMb / $totMb MB',
          );
          notifyListeners();
        }
      }

      await sink.flush();
      await sink.close();
      client.close();
      _activeClient = null;

      final finalFile = File(finalPath);
      if (await finalFile.exists()) {
        await finalFile.delete();
      }
      await partFile.rename(finalPath);
      partFile = null;

      _downloadedPaths[spec.id] = finalPath;
      await CloudexAiHub.instance.registerLocalLlmModel(
        modelPath: finalPath,
        label: 'Local AI · ${spec.name}',
        makePrimary: false,
      );

      _activeDownload = null;
      notifyListeners();
      return finalPath;
    } catch (e) {
      try {
        if (partFile != null && await partFile.exists()) {
          await partFile.delete();
        }
      } catch (_) {}
      _activeClient?.close();
      _activeClient = null;
      _activeDownload = null;
      notifyListeners();
      rethrow;
    }
  }

  /// Downloads any arbitrary Hugging Face `owner/repo` containing a `.task` or `.bin` file.
  Future<String> downloadCustomRepo(
    String repoId, {
    String? hfToken,
  }) async {
    final clean = repoId.trim();
    if (!RegExp(r'^[a-zA-Z0-9._-]+/[a-zA-Z0-9._-]+$').hasMatch(clean)) {
      throw StateError('Format repo tidak sah. Contoh: litert-community/Gemma3-1B-IT');
    }
    final customSpec = LocalAiModelSpec(
      id: 'custom_${clean.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '_')}',
      name: clean.split('/').last,
      publisher: clean.split('/').first,
      category: LocalAiModelCategory.dailyAllRounder,
      repoId: clean,
      approxSizeLabel: 'Custom',
      minRamLabel: '6GB+ RAM',
      intelligenceScore: 4,
      speedLabel: 'Custom',
      summary: 'Model tersuai dari Hugging Face ($clean).',
      capabilities: const ['Custom Repo'],
      usesSharedProxy: true,
    );
    return downloadAndActivate(customSpec, hfToken: hfToken);
  }

  Future<void> activateDownloaded(LocalAiModelSpec spec) async {
    final path = _downloadedPaths[spec.id];
    if (path == null || path.isEmpty) return;
    await CloudexAiHub.instance.registerLocalLlmModel(
      modelPath: path,
      label: 'Local AI · ${spec.name}',
      makePrimary: false,
    );
    notifyListeners();
  }

  Future<void> deleteDownloaded(LocalAiModelSpec spec) async {
    final path = _downloadedPaths.remove(spec.id);
    if (path != null) {
      try {
        final f = File(path);
        if (await f.exists()) {
          await f.delete();
        }
      } catch (_) {}
      // Clear stale vault credential if it pointed to the deleted file
      final hub = CloudexAiHub.instance;
      final staleIds = hub.core.vault.allCredentials
          .where((c) =>
              c.providerId == 'local_on_device' &&
              ((c.customEndpoint ?? '').trim() == path ||
                  c.apiKey.trim() == path))
          .map((c) => c.id)
          .toList();
      if (staleIds.isNotEmpty) {
        for (final id in staleIds) {
          hub.core.vault.deleteCredential(id);
        }
        await hub.persistLocal();
      }
    }
    await CloudexAiHub.instance.unloadLocalLlm();
    notifyListeners();
  }

  /// Automatically selects the smartest downloaded local `.task`/`.bin` model
  /// for the incoming task (Coding, Reasoning, Multilingual, Structured Task/JSON,
  /// or Fast Summary) when the user has downloaded multiple offline models.
  Future<({String modelPath, String modelName, String reason})?>
      selectBestDownloadedModelForTask({
    required AiTaskType taskType,
    required String prompt,
    String? systemPrompt,
    required String fallbackModelPath,
  }) async {
    if (_downloadedPaths.isEmpty) {
      await refreshDownloadedModels();
    }
    if (_downloadedPaths.length <= 1) return null;

    final downloadedSpecs = catalog
        .where((m) => _downloadedPaths.containsKey(m.id))
        .toList(growable: false);
    if (downloadedSpecs.length <= 1) return null;

    final text = '${systemPrompt ?? ''} $prompt'.toLowerCase();

    final isCoding = taskType == AiTaskType.codeAnalysis ||
        RegExp(r'\b(code|coding|bug|debug|flutter|dart|python|javascript|kotlin|sql|html|css|refactor|compile|stacktrace|function|script)\b')
            .hasMatch(text);

    final isTranslate = RegExp(
            r'\b(translate|terjemah|terjemahkan|translation|bahasa|karangan|essay|grammar|tatabahasa)\b')
        .hasMatch(text);

    final isReasoning = taskType == AiTaskType.reason ||
        taskType == AiTaskType.executeWorkflow ||
        RegExp(r'\b(math|matematik|logic|logik|prove|analyze|analisis|plan my day|risk|strategy|compare|step by step)\b')
            .hasMatch(text);

    final isStructured = taskType == AiTaskType.generateStructuredData ||
        taskType == AiTaskType.generateQuiz;

    final isFastLight = taskType == AiTaskType.summarize ||
        taskType == AiTaskType.classify;

    LocalAiModelSpec? pickFromCategory(LocalAiModelCategory cat,
        {bool preferSmallest = false}) {
      final matches =
          downloadedSpecs.where((m) => m.category == cat).toList();
      if (matches.isEmpty) return null;
      matches.sort((a, b) => preferSmallest
          ? a.intelligenceScore.compareTo(b.intelligenceScore)
          : b.intelligenceScore.compareTo(a.intelligenceScore));
      return matches.first;
    }

    LocalAiModelSpec? chosen;
    String reason = 'Auto-selected local model';

    if (isCoding) {
      chosen = pickFromCategory(LocalAiModelCategory.codingTech) ??
          pickFromCategory(LocalAiModelCategory.smartReasoning) ??
          pickFromCategory(LocalAiModelCategory.dailyAllRounder);
      reason = 'Auto-selected for Coding task';
    } else if (isTranslate) {
      chosen = pickFromCategory(LocalAiModelCategory.multilingual) ??
          downloadedSpecs.where((m) => m.id == 'qwen25_15b').firstOrNull ??
          pickFromCategory(LocalAiModelCategory.dailyAllRounder);
      reason = 'Auto-selected for Translation / Language task';
    } else if (isReasoning) {
      chosen = pickFromCategory(LocalAiModelCategory.smartReasoning) ??
          pickFromCategory(LocalAiModelCategory.dailyAllRounder);
      reason = 'Auto-selected for Reasoning / Planning task';
    } else if (isStructured) {
      chosen = downloadedSpecs
              .where((m) => m.id == 'qwen3_17b' || m.id == 'qwen25_15b')
              .firstOrNull ??
          pickFromCategory(LocalAiModelCategory.dailyAllRounder) ??
          pickFromCategory(LocalAiModelCategory.smartReasoning);
      reason = 'Auto-selected for Structured JSON / Task generation';
    } else if (isFastLight) {
      chosen = pickFromCategory(LocalAiModelCategory.ultraLight) ??
          downloadedSpecs.where((m) => m.id == 'gemma3_1b').firstOrNull ??
          pickFromCategory(LocalAiModelCategory.dailyAllRounder,
              preferSmallest: true);
      reason = 'Auto-selected fast local model for quick summary';
    } else {
      chosen = pickFromCategory(LocalAiModelCategory.dailyAllRounder) ??
          pickFromCategory(LocalAiModelCategory.smartReasoning) ??
          downloadedSpecs.first;
      reason = 'Auto-selected balanced local model';
    }

    if (chosen == null) return null;
    final path = _downloadedPaths[chosen.id];
    if (path == null || path.isEmpty) return null;
    return (modelPath: path, modelName: chosen.name, reason: reason);
  }
}
