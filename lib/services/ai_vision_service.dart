import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'account_service.dart';
import 'backend_gateway_service.dart';

enum VisionProfile {
  fast('FAST', 768, 68, 140),
  balanced('BALANCED', 1280, 82, 240),
  highDetail('HIGH_DETAIL', 2048, 92, 420);

  final String apiValue;
  final int maxDimensionPx;
  final int jpegQuality;
  final int estimatedNeuronsPerImage;

  const VisionProfile(
    this.apiValue,
    this.maxDimensionPx,
    this.jpegQuality,
    this.estimatedNeuronsPerImage,
  );

  static VisionProfile fromString(String? raw) {
    switch ((raw ?? '').toUpperCase()) {
      case 'FAST':
        return VisionProfile.fast;
      case 'HIGH_DETAIL':
        return VisionProfile.highDetail;
      case 'BALANCED':
      default:
        return VisionProfile.balanced;
    }
  }
}

class ProcessedVisionImage {
  final String filename;
  final String mimeType;
  final String base64Data;
  final int width;
  final int height;
  final int originalBytes;
  final int processedBytes;
  final String sha256Hex;
  final String? localPreviewPath;

  const ProcessedVisionImage({
    required this.filename,
    required this.mimeType,
    required this.base64Data,
    required this.width,
    required this.height,
    required this.originalBytes,
    required this.processedBytes,
    required this.sha256Hex,
    this.localPreviewPath,
  });

  double get savedPercent {
    if (originalBytes <= 0 || processedBytes >= originalBytes) return 0.0;
    return (((originalBytes - processedBytes) / originalBytes) * 100.0)
        .clamp(0.0, 99.0);
  }

  Map<String, dynamic> toPayload() => {
        'base64': base64Data,
        'mimeType': mimeType,
        'width': width,
        'height': height,
        'sha256': sha256Hex,
      };
}

class VisionModelInfo {
  final String modelId;
  final String displayName;
  final bool supportsMultiImage;
  final int maxImages;
  final bool freeTierEligible;
  final bool verified;

  const VisionModelInfo({
    required this.modelId,
    required this.displayName,
    this.supportsMultiImage = false,
    this.maxImages = 1,
    this.freeTierEligible = true,
    this.verified = true,
  });

  factory VisionModelInfo.fromJson(Map<String, dynamic> j) => VisionModelInfo(
        modelId: (j['model_id'] ?? j['modelId'] ?? '').toString(),
        displayName: (j['display_name'] ?? j['displayName'] ?? '').toString(),
        supportsMultiImage:
            j['supports_multi_image'] == true || j['supports_multi_image'] == 1,
        maxImages: (j['max_images'] as num?)?.toInt() ?? 1,
        freeTierEligible:
            j['free_tier_eligible'] != 0 && j['free_tier_eligible'] != false,
        verified: j['verified'] != 0 && j['verified'] != false,
      );
}

class VisionAnalysisResult {
  final String id;
  final String resultText;
  final String provider;
  final String modelId;
  final String profile;
  final bool cached;
  final String cacheNote;
  final int estimatedNeurons;
  final int neuronsConsumed;
  final int processingMs;
  final Map<String, dynamic> structured;

  const VisionAnalysisResult({
    required this.id,
    required this.resultText,
    required this.provider,
    required this.modelId,
    required this.profile,
    this.cached = false,
    this.cacheNote = '',
    this.estimatedNeurons = 0,
    this.neuronsConsumed = 0,
    this.processingMs = 0,
    this.structured = const {},
  });

  factory VisionAnalysisResult.fromJson(Map<String, dynamic> j) =>
      VisionAnalysisResult(
        id: (j['id'] ?? '').toString(),
        resultText: (j['resultText'] ?? '').toString(),
        provider: (j['provider'] ?? 'cloudflare_workers_ai').toString(),
        modelId: (j['modelId'] ?? '').toString(),
        profile: (j['profile'] ?? 'BALANCED').toString(),
        cached: j['cached'] == true,
        cacheNote: (j['cacheNote'] ?? '').toString(),
        estimatedNeurons: (j['estimatedNeurons'] as num?)?.toInt() ?? 0,
        neuronsConsumed: (j['neuronsConsumed'] as num?)?.toInt() ?? 0,
        processingMs: (j['processingMs'] as num?)?.toInt() ?? 0,
        structured:
            (j['structured'] as Map<String, dynamic>?) ?? const {},
      );
}

class VisionHistoryItem {
  final String id;
  final String mode;
  final String prompt;
  final String provider;
  final String modelId;
  final String profile;
  final int imageCount;
  final int neuronsConsumed;
  final int processingMs;
  final bool cached;
  final String status;
  final String resultText;
  final String errorInfo;
  final int createdAtMs;

  const VisionHistoryItem({
    required this.id,
    required this.mode,
    required this.prompt,
    required this.provider,
    required this.modelId,
    required this.profile,
    required this.imageCount,
    required this.neuronsConsumed,
    required this.processingMs,
    required this.cached,
    required this.status,
    required this.resultText,
    required this.errorInfo,
    required this.createdAtMs,
  });

  factory VisionHistoryItem.fromJson(Map<String, dynamic> j) =>
      VisionHistoryItem(
        id: (j['id'] ?? '').toString(),
        mode: (j['mode'] ?? 'analyze').toString(),
        prompt: (j['prompt'] ?? '').toString(),
        provider: (j['provider'] ?? '').toString(),
        modelId: (j['model_id'] ?? '').toString(),
        profile: (j['profile'] ?? 'BALANCED').toString(),
        imageCount: (j['image_count'] as num?)?.toInt() ?? 1,
        neuronsConsumed: (j['neurons_consumed'] as num?)?.toInt() ?? 0,
        processingMs: (j['processing_ms'] as num?)?.toInt() ?? 0,
        cached: j['cached'] == 1 || j['cached'] == true,
        status: (j['status'] ?? 'completed').toString(),
        resultText: (j['result_text'] ?? '').toString(),
        errorInfo: (j['error_info'] ?? '').toString(),
        createdAtMs: (j['created_at'] as num?)?.toInt() ?? 0,
      );
}

class AiVisionService extends ChangeNotifier {
  AiVisionService({http.Client? client})
      : _client = client ?? http.Client(),
        _ownsClient = client == null;

  static final AiVisionService instance = AiVisionService();
  static const MethodChannel _nativeChannel =
      MethodChannel('com.bytex.cloudex/audio_player');

  final http.Client _client;
  final bool _ownsClient;

  bool _loading = false;
  String? _error;
  List<VisionModelInfo> _models = const [];
  List<VisionHistoryItem> _history = const [];
  int _dailyNeuronsUsed = 0;
  int _dailyNeuronLimit = 10000;
  String _selectedModel = '@cf/meta/llama-3.2-11b-vision-instruct';
  VisionProfile _defaultProfile = VisionProfile.balanced;
  int _maxUploadBytes = 6 * 1024 * 1024;
  int _maxDimensionPx = 2048;
  bool _fallbackEnabled = false;
  bool _fallbackConsent = false;
  String _fallbackEndpoint = '';
  int _totalRequests = 0;
  int _successfulRequests = 0;
  int _failedRequests = 0;
  int _cacheHits = 0;
  int _avgProcessingMs = 0;
  int _totalImagesProcessed = 0;
  int _queuedCount = 0;
  bool _workerAiAvailable = true;

  bool get isLoading => _loading;
  String? get errorMessage => _error;
  List<VisionModelInfo> get models => _models;
  List<VisionHistoryItem> get history => _history;
  int get dailyNeuronsUsed => _dailyNeuronsUsed;
  int get dailyNeuronLimit => _dailyNeuronLimit;
  String get selectedModel => _selectedModel;
  VisionProfile get defaultProfile => _defaultProfile;
  int get maxUploadBytes => _maxUploadBytes;
  int get maxDimensionPx => _maxDimensionPx;
  bool get fallbackEnabled => _fallbackEnabled;
  bool get fallbackConsent => _fallbackConsent;
  String get fallbackEndpoint => _fallbackEndpoint;
  int get totalRequests => _totalRequests;
  int get successfulRequests => _successfulRequests;
  int get failedRequests => _failedRequests;
  int get cacheHits => _cacheHits;
  int get avgProcessingMs => _avgProcessingMs;
  int get totalImagesProcessed => _totalImagesProcessed;
  int get queuedCount => _queuedCount;
  bool get workerAiAvailable => _workerAiAvailable;

  String get _baseUrl =>
      '${BackendGatewayService.instance.cloudflareWorkerUrl.replaceAll(RegExp(r'/+$'), '')}/api/ai/vision';

  Map<String, String> _headers() {
    final acc = AccountService.instance.account;
    final token = BackendGatewayService.instance.firebaseIdToken ?? '';
    return {
      'Content-Type': 'application/json',
      if (acc.cloudexId.isNotEmpty) 'X-CloudeX-Id': acc.cloudexId,
      if (token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  /// Validates magic bytes of an image buffer across JPEG, PNG, WEBP, GIF & HEIC.
  static String? detectImageMimeFromBytes(Uint8List bytes, {String? pathHint}) {
    if (bytes.length < 12) return null;
    if (bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) {
      return 'image/jpeg';
    }
    if (bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return 'image/png';
    }
    if (bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return 'image/webp';
    }
    if (bytes[0] == 0x47 && bytes[1] == 0x49 && bytes[2] == 0x46) {
      return 'image/gif';
    }
    if (bytes[4] == 0x66 &&
        bytes[5] == 0x74 &&
        bytes[6] == 0x79 &&
        bytes[7] == 0x70) {
      final brand = String.fromCharCodes(bytes.sublist(8, 12)).toLowerCase();
      if (brand == 'heic' ||
          brand == 'heix' ||
          brand == 'mif1' ||
          brand == 'msf1') {
        return 'image/heic';
      }
    }
    final low = (pathHint ?? '').toLowerCase();
    if (low.endsWith('.jpg') || low.endsWith('.jpeg')) return 'image/jpeg';
    if (low.endsWith('.png')) return 'image/png';
    if (low.endsWith('.webp')) return 'image/webp';
    if (low.endsWith('.gif')) return 'image/gif';
    if (low.endsWith('.heic') || low.endsWith('.heif')) return 'image/heic';
    return null;
  }

  /// Estimates Cloudflare Workers AI Neurons before sending an inference request.
  static int estimateNeurons({
    required VisionProfile profile,
    required int imageCount,
  }) {
    return profile.estimatedNeuronsPerImage * (imageCount < 1 ? 1 : imageCount);
  }

  /// Non-destructive Image Processing Pipeline:
  /// Validates MIME/corruption, preserves original file, resizes & compresses
  /// on Android using native Bitmap/ImageDecoder, or validates raw bytes fallback.
  Future<ProcessedVisionImage> processImageFile(
    File originalFile, {
    VisionProfile profile = VisionProfile.balanced,
  }) async {
    if (!await originalFile.exists()) {
      throw Exception('Image file not found.');
    }
    final rawBytes = await originalFile.readAsBytes();
    if (rawBytes.isEmpty) {
      throw Exception('Image file is empty or corrupted.');
    }
    if (rawBytes.length > _maxUploadBytes * 2) {
      throw Exception('Original file is too large for safe processing.');
    }

    final detectedMime =
        detectImageMimeFromBytes(rawBytes, pathHint: originalFile.path);
    if (detectedMime == null) {
      throw Exception(
          'Unsupported or corrupted image file. Supported: JPEG, PNG, WEBP, GIF, HEIC.');
    }

    final maxDim = profile.maxDimensionPx.clamp(256, _maxDimensionPx);
    final filename = originalFile.path.split(Platform.pathSeparator).last;

    if (!kIsWeb && Platform.isAndroid) {
      try {
        final nativeRes = await _nativeChannel
            .invokeMapMethod<String, dynamic>('processImageForVision', {
          'filePath': originalFile.path,
          'maxDim': maxDim,
          'quality': profile.jpegQuality,
        });
        if (nativeRes != null && (nativeRes['base64'] ?? '').toString().isNotEmpty) {
          return ProcessedVisionImage(
            filename: filename,
            mimeType: (nativeRes['mimeType'] ?? 'image/jpeg').toString(),
            base64Data: nativeRes['base64'].toString(),
            width: (nativeRes['width'] as num?)?.toInt() ?? 0,
            height: (nativeRes['height'] as num?)?.toInt() ?? 0,
            originalBytes:
                (nativeRes['originalBytes'] as num?)?.toInt() ?? rawBytes.length,
            processedBytes:
                (nativeRes['processedBytes'] as num?)?.toInt() ?? rawBytes.length,
            sha256Hex: (nativeRes['sha256'] ?? '').toString(),
            localPreviewPath: originalFile.path,
          );
        }
      } catch (_) {
        // Fall through cleanly to byte-level fallback validation if native decoder skipped
      }
    }

    if (rawBytes.length > _maxUploadBytes) {
      throw Exception(
        'Image exceeds maximum allowed upload size (${(_maxUploadBytes / (1024 * 1024)).toStringAsFixed(1)} MB).',
      );
    }
    final shaHex = sha256.convert(rawBytes).toString();
    return ProcessedVisionImage(
      filename: filename,
      mimeType: detectedMime,
      base64Data: base64Encode(rawBytes),
      width: 0,
      height: 0,
      originalBytes: rawBytes.length,
      processedBytes: rawBytes.length,
      sha256Hex: shaHex,
      localPreviewPath: originalFile.path,
    );
  }

  Future<ProcessedVisionImage> processImageBytes({
    required Uint8List bytes,
    required String filename,
    VisionProfile profile = VisionProfile.balanced,
  }) async {
    if (bytes.isEmpty) throw Exception('Image bytes empty');
    final mime = detectImageMimeFromBytes(bytes, pathHint: filename);
    if (mime == null) {
      throw Exception('Unsupported or corrupted image bytes');
    }
    if (bytes.length > _maxUploadBytes) {
      throw Exception('Image exceeds maximum upload limit');
    }
    return ProcessedVisionImage(
      filename: filename,
      mimeType: mime,
      base64Data: base64Encode(bytes),
      width: 0,
      height: 0,
      originalBytes: bytes.length,
      processedBytes: bytes.length,
      sha256Hex: sha256.convert(bytes).toString(),
    );
  }

  Future<Map<String, dynamic>> _callApi(
    String method,
    String path, {
    Map<String, dynamic>? body,
  }) async {
    await BackendGatewayService.instance.ensureInitialized();
    final uri = Uri.parse('$_baseUrl$path');
    final h = _headers();
    late http.Response res;
    if (method == 'GET') {
      res = await _client.get(uri, headers: h).timeout(const Duration(seconds: 30));
    } else if (method == 'DELETE') {
      res = await _client.delete(uri, headers: h).timeout(const Duration(seconds: 25));
    } else {
      res = await _client
          .post(uri, headers: h, body: jsonEncode(body ?? const {}))
          .timeout(const Duration(seconds: 55));
    }
    final decoded = jsonDecode(utf8.decode(res.bodyBytes));
    if (decoded is! Map<String, dynamic>) {
      throw Exception('Unexpected AI Vision response (${res.statusCode})');
    }
    if (res.statusCode < 200 || res.statusCode >= 300 || decoded['ok'] == false) {
      throw Exception(
          (decoded['error'] ?? 'Vision HTTP ${res.statusCode}').toString());
    }
    return decoded;
  }

  Future<void> refreshStatusAndModels() async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      final results = await Future.wait([
        _callApi('GET', '/models'),
        _callApi('GET', '/usage'),
      ]);
      _models = (results[0]['models'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(VisionModelInfo.fromJson)
          .toList();

      final u = results[1];
      _workerAiAvailable = u['workerAiAvailable'] != false;
      _dailyNeuronsUsed = (u['dailyNeuronsUsed'] as num?)?.toInt() ?? 0;

      final s = (u['settings'] as Map<String, dynamic>?) ?? const {};
      _selectedModel = (s['selectedModel'] ?? _selectedModel).toString();
      _defaultProfile =
          VisionProfile.fromString(s['defaultProfile']?.toString());
      _maxUploadBytes =
          (s['maxUploadBytes'] as num?)?.toInt() ?? _maxUploadBytes;
      _maxDimensionPx =
          (s['maxDimensionPx'] as num?)?.toInt() ?? _maxDimensionPx;
      _dailyNeuronLimit =
          (s['dailyNeuronLimit'] as num?)?.toInt() ?? _dailyNeuronLimit;
      _fallbackEnabled = s['fallbackEnabled'] == true;
      _fallbackConsent = s['fallbackConsent'] == true;
      _fallbackEndpoint = (s['fallbackEndpoint'] ?? '').toString();

      final st = (u['stats'] as Map<String, dynamic>?) ?? const {};
      _totalRequests = (st['totalRequests'] as num?)?.toInt() ?? 0;
      _successfulRequests = (st['successfulRequests'] as num?)?.toInt() ?? 0;
      _failedRequests = (st['failedRequests'] as num?)?.toInt() ?? 0;
      _cacheHits = (st['cacheHits'] as num?)?.toInt() ?? 0;
      _avgProcessingMs = (st['avgProcessingMs'] as num?)?.toInt() ?? 0;
      _totalImagesProcessed = (st['totalImagesProcessed'] as num?)?.toInt() ?? 0;
      _queuedCount = (st['queuedCount'] as num?)?.toInt() ?? 0;

      _history = (u['history'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(VisionHistoryItem.fromJson)
          .toList();
    } catch (e) {
      _error = e.toString().replaceFirst('Exception: ', '');
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<VisionAnalysisResult> analyze({
    required List<ProcessedVisionImage> images,
    required String prompt,
    VisionProfile? profile,
    String? modelId,
    bool bypassCache = false,
  }) async {
    final p = profile ?? _defaultProfile;
    final res = await _callApi('POST', '/analyze', body: {
      'prompt': prompt,
      'profile': p.apiValue,
      if (modelId != null && modelId.isNotEmpty) 'modelId': modelId,
      'bypassCache': bypassCache,
      'images': images.map((i) => i.toPayload()).toList(),
    });
    final parsed = VisionAnalysisResult.fromJson(res);
    if (!parsed.cached) {
      _dailyNeuronsUsed += parsed.neuronsConsumed;
    }
    notifyListeners();
    return parsed;
  }

  Future<VisionAnalysisResult> compare({
    required List<ProcessedVisionImage> images,
    required String prompt,
    VisionProfile? profile,
    String? modelId,
  }) async {
    final p = profile ?? _defaultProfile;
    final res = await _callApi('POST', '/compare', body: {
      'prompt': prompt,
      'profile': p.apiValue,
      if (modelId != null && modelId.isNotEmpty) 'modelId': modelId,
      'images': images.map((i) => i.toPayload()).toList(),
    });
    return VisionAnalysisResult.fromJson(res);
  }

  Future<VisionAnalysisResult> runOcr({
    required List<ProcessedVisionImage> images,
    String prompt = '',
    VisionProfile? profile,
  }) async {
    final p = profile ?? VisionProfile.highDetail;
    final res = await _callApi('POST', '/ocr', body: {
      'prompt': prompt,
      'profile': p.apiValue,
      'images': images.map((i) => i.toPayload()).toList(),
    });
    return VisionAnalysisResult.fromJson(res);
  }

  Future<void> updateAdminSettings({
    required String selectedModel,
    required VisionProfile defaultProfile,
    required int maxUploadBytes,
    required int maxDimensionPx,
    required int dailyNeuronLimit,
    required bool fallbackEnabled,
    required bool fallbackConsent,
    required String fallbackEndpoint,
  }) async {
    await _callApi('POST', '/settings', body: {
      'selectedModel': selectedModel,
      'defaultProfile': defaultProfile.apiValue,
      'maxUploadBytes': maxUploadBytes,
      'maxDimensionPx': maxDimensionPx,
      'dailyNeuronLimit': dailyNeuronLimit,
      'fallbackEnabled': fallbackEnabled,
      'fallbackConsent': fallbackConsent,
      'fallbackEndpoint': fallbackEndpoint,
    });
    await refreshStatusAndModels();
  }

  Future<void> deleteHistoryItem(String id) async {
    await _callApi('DELETE', '/history/$id');
    _history = _history.where((h) => h.id != id).toList();
    notifyListeners();
  }

  @override
  void dispose() {
    if (_ownsClient) _client.close();
    super.dispose();
  }
}
