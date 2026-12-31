import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'cloudex_ai_hub.dart';

enum LocalAiModelCategory {
  ultraLight,
  dailyAllRounder,
  smartReasoning,
  codingTech,
  multilingual,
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
  final bool requiresHfLicense;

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
    this.requiresHfLicense = false,
  });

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

/// Curated catalog & in-app downloader for On-Device Offline LLMs (.task / .bin)
/// powered by Google MediaPipe Tasks GenAI (LiteRT).
class LocalAiModelStore extends ChangeNotifier {
  LocalAiModelStore._();
  static final LocalAiModelStore instance = LocalAiModelStore._();

  static const List<LocalAiModelSpec> catalog = [
    // 1. ULTRA-RINGAN & LAJU
    LocalAiModelSpec(
      id: 'smollm_135m',
      name: 'SmolLM 135M Instruct',
      publisher: 'HuggingFaceTB · LiteRT',
      category: LocalAiModelCategory.ultraLight,
      repoId: 'litert-community/SmolLM-135M-Instruct',
      approxSizeLabel: '~140 MB',
      minRamLabel: '3GB+ RAM',
      intelligenceScore: 2,
      speedLabel: 'Sangat Laju',
      summary:
          'Model paling ringan untuk phone spec rendah. Sesuai untuk nota pendek, draf mesej ringkas & ujian pantas.',
      capabilities: ['Nota Ringkas', 'Draf Cepat', 'Jimat Bateri', 'Phone Spec Rendah'],
    ),
    LocalAiModelSpec(
      id: 'gemma3_270m',
      name: 'Google Gemma 3 270M IT',
      publisher: 'Google · LiteRT',
      category: LocalAiModelCategory.ultraLight,
      repoId: 'litert-community/gemma-3-270m-it',
      approxSizeLabel: '~280 MB',
      minRamLabel: '4GB+ RAM',
      intelligenceScore: 3,
      speedLabel: 'Sangat Laju',
      summary:
          'Versi mikro Gemma 3 rasmi dari Google. Pantas untuk klasifikasi task, ringkasan pendek & jawapan segera.',
      capabilities: ['Ringkasan Pantas', 'Klasifikasi Task', 'Google Gemma', 'Jimat RAM'],
      requiresHfLicense: true,
    ),
    LocalAiModelSpec(
      id: 'qwen25_05b',
      name: 'Qwen 2.5 0.5B Instruct',
      publisher: 'Alibaba Qwen · LiteRT',
      category: LocalAiModelCategory.ultraLight,
      repoId: 'litert-community/Qwen2.5-0.5B-Instruct',
      approxSizeLabel: '~500 MB',
      minRamLabel: '4GB+ RAM',
      intelligenceScore: 3,
      speedLabel: 'Laju',
      summary:
          'Ringan tetapi sudah faham Bahasa Melayu & Inggeris dengan baik. Terus download tanpa perlu lesen.',
      capabilities: ['Chat Offline', 'BM & EN', 'Draf Task', 'Tanpa Lesen'],
    ),

    // 2. HARIAN & SERBA BOLEH (DISYORKAN)
    LocalAiModelSpec(
      id: 'gemma3_1b',
      name: 'Google Gemma 3 1B IT (INT4)',
      publisher: 'Google · LiteRT',
      category: LocalAiModelCategory.dailyAllRounder,
      repoId: 'aquhm/gemma3-1b-it-int4-litert',
      fallbackRepoId: 'litert-community/Gemma3-1B-IT',
      preferredFilename: 'gemma3-1b-it-int4.task',
      approxSizeLabel: '~554 MB',
      minRamLabel: '6GB+ RAM',
      intelligenceScore: 4,
      speedLabel: 'Laju & Seimbang',
      summary:
          'Pilihan terbaik untuk kegunaan harian. Saiz kecil (~554 MB) tapi pintar untuk Chat, CloudeX Task & CloudeX Learn.',
      capabilities: ['Chat Harian', 'CloudeX Task', 'Ringkasan', 'CloudeX Learn', 'Google Gemma'],
      recommended: true,
    ),
    LocalAiModelSpec(
      id: 'qwen25_15b',
      name: 'Qwen 2.5 1.5B Instruct',
      publisher: 'Alibaba Qwen · LiteRT',
      category: LocalAiModelCategory.dailyAllRounder,
      repoId: 'litert-community/Qwen2.5-1.5B-Instruct',
      approxSizeLabel: '~1.5 GB',
      minRamLabel: '6GB+ RAM',
      intelligenceScore: 4,
      speedLabel: 'Seimbang',
      summary:
          'Sangat kuat menghasilkan output JSON berstruktur (terbaik untuk AI Task Auto-Project & Subtask) dan faham BM/EN.',
      capabilities: ['Task & JSON', 'BM & EN', 'Auto-Project', 'Matematik Asas', 'Tanpa Lesen'],
      recommended: true,
    ),
    LocalAiModelSpec(
      id: 'llama32_1b',
      name: 'Meta Llama 3.2 1B Instruct',
      publisher: 'Meta · LiteRT',
      category: LocalAiModelCategory.dailyAllRounder,
      repoId: 'litert-community/Llama-3.2-1B-Instruct',
      approxSizeLabel: '~1.2 GB',
      minRamLabel: '6GB+ RAM',
      intelligenceScore: 4,
      speedLabel: 'Laju',
      summary:
          'Model mobile rasmi Meta. Gaya bahasa sangat natural untuk brainstorming idea, penulisan & ringkasan mesyuarat.',
      capabilities: ['Brainstorming', 'Penulisan Natural', 'Ringkasan Nota'],
      requiresHfLicense: true,
    ),

    // 3. PENAAKULAN & PINTAR (FLAGSHIP)
    LocalAiModelSpec(
      id: 'deepseek_r1_15b',
      name: 'DeepSeek-R1 Distill Qwen 1.5B',
      publisher: 'DeepSeek · LiteRT',
      category: LocalAiModelCategory.smartReasoning,
      repoId: 'litert-community/DeepSeek-R1-Distill-Qwen-1.5B',
      approxSizeLabel: '~1.6 GB',
      minRamLabel: '8GB+ RAM',
      intelligenceScore: 5,
      speedLabel: 'Sederhana',
      summary:
          'Berfikir langkah demi langkah (Chain-of-Thought) sebelum menjawab. Hebat untuk soalan matematik, logik & analisis.',
      capabilities: ['Reasoning (CoT)', 'Matematik', 'Analisis Masalah', 'Tanpa Lesen'],
    ),
    LocalAiModelSpec(
      id: 'gemma4_e2b',
      name: 'Google Gemma 4 E2B IT',
      publisher: 'Google · LiteRT',
      category: LocalAiModelCategory.smartReasoning,
      repoId: 'litert-community/gemma-4-E2B-it-litert-lm',
      approxSizeLabel: '~1.8 GB',
      minRamLabel: '8GB+ RAM',
      intelligenceScore: 5,
      speedLabel: 'Sederhana',
      summary:
          'Generasi terbaru Google Gemma untuk phone flagship. Kualiti jawapan, pemahaman & tutor pembelajaran sangat tinggi.',
      capabilities: ['Gemma Terbaru', 'Tutor Learn', 'Penulisan Pro', 'Analisis Mendalam'],
    ),
    LocalAiModelSpec(
      id: 'phi4_mini',
      name: 'Microsoft Phi-4 Mini Instruct',
      publisher: 'Microsoft · LiteRT',
      category: LocalAiModelCategory.smartReasoning,
      repoId: 'litert-community/Phi-4-mini-instruct',
      approxSizeLabel: '~2.5 GB',
      minRamLabel: '8GB+ RAM',
      intelligenceScore: 5,
      speedLabel: 'Sederhana',
      summary:
          'Model padat berkuasa tinggi dari Microsoft. Cemerlang dalam logik, sains, matematik & perancangan kompleks.',
      capabilities: ['Logik & Sains', 'Matematik', 'Perancangan Projek', 'Tanpa Lesen'],
    ),
    LocalAiModelSpec(
      id: 'llama32_3b',
      name: 'Meta Llama 3.2 3B Instruct',
      publisher: 'Meta · LiteRT',
      category: LocalAiModelCategory.smartReasoning,
      repoId: 'litert-community/Llama-3.2-3B-Instruct',
      approxSizeLabel: '~2.8 GB',
      minRamLabel: '8GB–12GB RAM',
      intelligenceScore: 5,
      speedLabel: 'Sederhana',
      summary:
          'Model 3B berprestasi tinggi untuk phone flagship. Hasil penulisan panjang & perbualan hampir setaraf AI cloud.',
      capabilities: ['Penulisan Panjang', 'Analisis Kerja', 'Chat Berkualiti Tinggi'],
      requiresHfLicense: true,
    ),

    // 4. CODING & TEKNIKAL
    LocalAiModelSpec(
      id: 'qwen25_coder_15b',
      name: 'Qwen 2.5 Coder 1.5B Instruct',
      publisher: 'Alibaba Qwen · LiteRT',
      category: LocalAiModelCategory.codingTech,
      repoId: 'litert-community/Qwen2.5-Coder-1.5B-Instruct',
      approxSizeLabel: '~1.5 GB',
      minRamLabel: '6GB+ RAM',
      intelligenceScore: 4,
      speedLabel: 'Seimbang',
      summary:
          'Dikhaskan untuk pengaturcaraan: tulis kod Dart/Flutter, Python, JS, SQL, debug error & terangkan fungsi offline.',
      capabilities: ['Coding (Dart/Py/JS)', 'Debug Error', 'SQL & Skrip', 'Tanpa Lesen'],
    ),

    // 5. BAHASA & TERJEMAHAN
    LocalAiModelSpec(
      id: 'qwen25_3b',
      name: 'Qwen 2.5 3B Instruct',
      publisher: 'Alibaba Qwen · LiteRT',
      category: LocalAiModelCategory.multilingual,
      repoId: 'litert-community/Qwen2.5-3B-Instruct',
      approxSizeLabel: '~2.9 GB',
      minRamLabel: '8GB–12GB RAM',
      intelligenceScore: 5,
      speedLabel: 'Sederhana',
      summary:
          'Sokong 29+ bahasa termasuk Bahasa Melayu, Inggeris, Arab & Cina. Terbaik untuk terjemahan, karangan & ringkasan.',
      capabilities: ['29+ Bahasa', 'Terjemahan BM/EN', 'Karangan & Ringkasan', 'Tanpa Lesen'],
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

  final Map<String, String> _downloadedPaths = {};
  LocalAiDownloadProgress? _activeDownload;
  http.Client? _activeClient;
  bool _cancelled = false;

  LocalAiDownloadProgress? get activeDownload => _activeDownload;
  bool get isDownloading => _activeDownload != null;

  String? downloadedPathFor(String modelId) => _downloadedPaths[modelId];
  bool isDownloaded(String modelId) => _downloadedPaths.containsKey(modelId);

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
            return (lower.endsWith('.task') || lower.endsWith('.bin')) &&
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

  Future<({String repoId, String filename, int? size})?> _resolveTaskFileInRepo(
    String repoId, {
    String? preferredFilename,
    String? hfToken,
  }) async {
    final headers = <String, String>{
      'Accept': 'application/json',
      if (hfToken != null && hfToken.trim().isNotEmpty)
        'Authorization': 'Bearer ${hfToken.trim()}',
    };
    final res = await http
        .get(
          Uri.parse('https://huggingface.co/api/models/$repoId/tree/main'),
          headers: headers,
        )
        .timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) {
      return null;
    }
    final decoded = jsonDecode(res.body);
    if (decoded is! List) return null;

    final entries = decoded.whereType<Map>().toList();
    if (preferredFilename != null && preferredFilename.isNotEmpty) {
      for (final e in entries) {
        final p = (e['path'] ?? '').toString();
        if (p == preferredFilename) {
          return (
            repoId: repoId,
            filename: p,
            size: (e['size'] as num?)?.toInt(),
          );
        }
      }
    }

    // Prefer `.task` files (int4/q4/q8 mobile-friendly) over `.bin`
    final taskFiles = entries.where((e) {
      final p = (e['path'] ?? '').toString().toLowerCase();
      return p.endsWith('.task') || p.endsWith('.bin');
    }).toList();

    if (taskFiles.isEmpty) return null;

    // Sort: prefer `.task`, prefer int4/q4/q8, prefer smaller mobile-safe files
    taskFiles.sort((a, b) {
      final pa = (a['path'] ?? '').toString().toLowerCase();
      final pb = (b['path'] ?? '').toString().toLowerCase();
      int score(String p) {
        int s = 0;
        if (p.endsWith('.task')) s += 50;
        if (p.contains('int4') || p.contains('q4')) s += 20;
        if (p.contains('q8') || p.contains('int8')) s += 10;
        if (p.contains('ekv1280') || p.contains('ekv2048')) s += 8;
        if (p.contains('web')) s -= 30;
        return s;
      }

      return score(pb).compareTo(score(pa));
    });

    final chosen = taskFiles.first;
    return (
      repoId: repoId,
      filename: (chosen['path'] ?? '').toString(),
      size: (chosen['size'] as num?)?.toInt(),
    );
  }

  /// Downloads the model `.task` / `.bin` directly from Hugging Face into app
  /// storage and auto-registers it in CloudeX AI Core (`local_on_device`).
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
      statusText: 'Menyemak fail model di Hugging Face...',
    );
    notifyListeners();

    File? partFile;
    try {
      var resolved = await _resolveTaskFileInRepo(
        spec.repoId,
        preferredFilename: spec.preferredFilename,
        hfToken: hfToken,
      );
      if (resolved == null && spec.fallbackRepoId != null) {
        resolved = await _resolveTaskFileInRepo(
          spec.fallbackRepoId!,
          preferredFilename: spec.preferredFilename,
          hfToken: hfToken,
        );
      }
      if (resolved == null) {
        throw StateError(
          spec.requiresHfLicense
              ? 'Fail .task tidak dapat diakses terus. Model ini perlukan HF Token di Settings (selepas klik Agree lesen di Hugging Face).'
              : 'Fail .task tidak ditemui dalam repo ${spec.repoId}. Cuba model lain seperti Gemma 3 1B atau Qwen 2.5 1.5B.',
        );
      }

      final url =
          'https://huggingface.co/${resolved.repoId}/resolve/main/${Uri.encodeComponent(resolved.filename)}?download=true';
      final client = http.Client();
      _activeClient = client;

      final req = http.Request('GET', Uri.parse(url));
      if (hfToken != null && hfToken.trim().isNotEmpty) {
        req.headers['Authorization'] = 'Bearer ${hfToken.trim()}';
      }

      final response = await client.send(req);
      if (response.statusCode == 401 || response.statusCode == 403) {
        throw StateError(
          'Akses disekat (HTTP ${response.statusCode}). Pastikan HF API Key disimpan di Settings & lesen model sudah dipersetujui di Hugging Face.',
        );
      }
      if (response.statusCode != 200) {
        throw StateError('Gagal muat turun (HTTP ${response.statusCode}).');
      }

      final total = response.contentLength ?? resolved.size ?? 0;
      final dir = await _modelsDir();
      final safeBase = resolved.filename
          .replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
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
    }
    await CloudexAiHub.instance.unloadLocalLlm();
    notifyListeners();
  }
}
