import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:cloudex_ai_core/cloudex_ai_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'account_service.dart';
import 'backend_gateway_service.dart';
import 'hf_service.dart';
import 'local_ai_model_store.dart';

/// App-level singleton host for the independent [CloudexAiCore] library.
///
/// Responsibilities:
/// - Persists the local AI Vault in hardware-backed [FlutterSecureStorage]
///   (never plaintext SharedPreferences or logs).
/// - Synchronizes ONLY zero-knowledge encrypted envelopes (`CLDXAIV1`) to
///   `system/ai_vault_v1.enc.json` in the user's Hugging Face dataset so
///   authorized devices can share AI provider configs securely.
/// - Exposes the single shared [CloudexAiCore] SDK to CloudeX Cloud, Cloudearn,
///   Cloudhat, and CloudeX Task.
class CloudexAiHub extends ChangeNotifier {
  CloudexAiHub._();
  static final CloudexAiHub instance = CloudexAiHub._();

  static const _secureVaultKey = 'cloudex_ai_core_vault_v1';
  static const _usagePrefsKey = 'cloudex_ai_core_usage_v1';
  static const _quotasPrefsKey = 'cloudex_ai_core_quotas_v1';
  static const _sharedBrainPrefsKey = 'cloudex_ai_core_shared_brain_v1';
  static const _deviceIdKey = 'cloudex_ai_core_device_id_v1';
  static const String cloudVaultPath = 'system/ai_vault_v1.enc.json';

  static const FlutterSecureStorage _secure = FlutterSecureStorage();
  static const MethodChannel _localLlmChannel =
      MethodChannel('com.bytex.cloudex/local_llm');
  static const EventChannel _localLlmStreamChannel =
      EventChannel('com.bytex.cloudex/local_llm_stream');

  Stream<Map<String, dynamic>>? _localLlmTokenStream;

  /// Live token-by-token stream emitted by Android LiteRT-LM (`sendMessageStream`).
  /// Events: `{'type': 'chunk', 'text': '...'}` and `{'type': 'done'}`.
  Stream<Map<String, dynamic>> get localLlmTokenStream {
    if (kIsWeb || !Platform.isAndroid) {
      return const Stream.empty();
    }
    _localLlmTokenStream ??= _localLlmStreamChannel
        .receiveBroadcastStream()
        .where((e) => e is Map)
        .map((e) => Map<String, dynamic>.from(e as Map));
    return _localLlmTokenStream!;
  }

  /// Returns true when the active local model file is a multimodal `.litertlm`
  /// vision model (aligned with Android `LocalOnDeviceLlmEngine.isLikelyVisionModel`).
  bool get activeLocalModelSupportsVision {
    final activeCred = core.vault.allCredentials
        .where((c) => c.providerId == 'local_on_device' && c.isEnabled)
        .firstOrNull;
    final path = ((activeCred?.customEndpoint ?? '').trim().isNotEmpty
            ? activeCred!.customEndpoint!
            : (activeCred?.apiKey ?? ''))
        .toLowerCase();
    if (!path.endsWith('.litertlm')) return false;
    return path.contains('-vl') ||
        path.contains('_vl') ||
        path.contains('vision') ||
        path.contains('lfm3') ||
        path.contains('gemma-3n') ||
        path.contains('gemma3-4b') ||
        path.contains('gemma_3n') ||
        path.contains('gemma-4') ||
        path.contains('gemma4') ||
        path.contains('e2b') ||
        path.contains('e4b');
  }

  final CloudexAiCore core = CloudexAiCore();
  bool _initialized = false;
  Future<void>? _initFuture;
  String _deviceId = '';
  DateTime? _lastCloudSyncAt;

  bool get isInitialized => _initialized;
  String get deviceId => _deviceId;
  DateTime? get lastCloudSyncAt => _lastCloudSyncAt;

  Future<void> ensureInitialized() {
    if (_initialized) return Future.value();
    return _initFuture ??= _doInitialize();
  }

  Future<void> _doInitialize() async {
    core.onSharedBrainChanged = () => unawaited(persistSharedBrain());
    CloudflareWorkersAiAdapter.crpBaseUrlProvider =
        () => BackendGatewayService.instance.cloudflareWorkerUrl;
    CloudflareWorkersAiAdapter.crpAuthHeadersProvider = (cfAccountId) {
      final acc = AccountService.instance.account;
      final token = BackendGatewayService.instance.firebaseIdToken ?? '';
      return {
        if (acc.cloudexId.isNotEmpty) 'X-CloudeX-Id': acc.cloudexId,
        if (token.isNotEmpty) 'Authorization': 'Bearer $token',
        if (cfAccountId != null && cfAccountId.trim().isNotEmpty)
          'X-CRP-CF-Account-Id': cfAccountId.trim(),
      };
    };
    if (!kIsWeb && Platform.isAndroid) {
      LocalOnDeviceAiAdapter.localModelValidator = (modelPath) async {
        try {
          final ok = await _localLlmChannel.invokeMethod<bool>(
            'validate',
            {'modelPath': modelPath},
          );
          return ok == true;
        } catch (_) {
          return false;
        }
      };
      LocalOnDeviceAiAdapter.localInferenceInvoker = ({
        required String modelPath,
        required String prompt,
        String? systemPrompt,
        List<Map<String, String>> history = const [],
        String? imagePath,
        double temperature = 0.3,
        int maxTokens = 1024,
      }) async {
        final response = await _localLlmChannel.invokeMethod<String>(
          'generate',
          {
            'modelPath': modelPath,
            'prompt': prompt,
            'systemPrompt': systemPrompt,
            'history': history,
            if (imagePath != null && imagePath.trim().isNotEmpty)
              'imagePath': imagePath.trim(),
            'temperature': temperature,
            'maxTokens': maxTokens,
          },
        );
        return response ?? '';
      };
      LocalOnDeviceAiAdapter.localModelAutoSelector = ({
        required AiTaskType taskType,
        required String prompt,
        String? systemPrompt,
        required String fallbackModelPath,
      }) async {
        if (!core.vault.budgetConfig.autoRouteByTaskSpecialty) {
          return null;
        }
        return LocalAiModelStore.instance.selectBestDownloadedModelForTask(
          taskType: taskType,
          prompt: prompt,
          systemPrompt: systemPrompt,
          fallbackModelPath: fallbackModelPath,
        );
      };
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      _deviceId = prefs.getString(_deviceIdKey) ?? '';
      if (_deviceId.isEmpty) {
        _deviceId = 'dev_${DateTime.now().millisecondsSinceEpoch}';
        await prefs.setString(_deviceIdKey, _deviceId);
      }

      final rawVault = await _secure.read(key: _secureVaultKey);
      if (rawVault != null && rawVault.trim().isNotEmpty) {
        final decoded = jsonDecode(rawVault);
        if (decoded is Map<String, dynamic>) {
          core.vault.loadFromPlainMap(decoded);
        }
      }

      if (!core.vault.authorizedDevices.any((d) => d.deviceId == _deviceId)) {
        core.vault.authorizeDevice(
          deviceId: _deviceId,
          deviceName: kIsWeb
              ? 'CloudeX Web'
              : 'CloudeX ${Platform.operatingSystem.toUpperCase()}',
        );
      }

      final rawUsage = prefs.getString(_usagePrefsKey);
      if (rawUsage != null && rawUsage.isNotEmpty) {
        final decoded = jsonDecode(rawUsage);
        if (decoded is List) {
          core.usageTracker.loadFromJsonList(decoded);
        }
      }
      final rawQuotas = prefs.getString(_quotasPrefsKey);
      if (rawQuotas != null && rawQuotas.isNotEmpty) {
        final decoded = jsonDecode(rawQuotas);
        if (decoded is Map<String, dynamic>) {
          core.usageTracker.loadQuotasFromJsonMap(decoded);
        }
      }
      final rawBrain = prefs.getString(_sharedBrainPrefsKey);
      if (rawBrain != null && rawBrain.isNotEmpty) {
        final decoded = jsonDecode(rawBrain);
        if (decoded is Map<String, dynamic>) {
          core.sharedBrain.loadFromJsonMap(decoded);
        }
      }
    } catch (e) {
      debugPrint('CloudexAiHub init warning: $e');
    } finally {
      _initialized = true;
    }
    notifyListeners();
  }

  DateTime? _lastCloudBrainSyncAt;

  Future<void> persistSharedBrain({bool syncCloud = true}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _sharedBrainPrefsKey,
        jsonEncode(core.sharedBrain.toJsonMap()),
      );
      if (syncCloud && AccountService.instance.account.isSignedIn) {
        final now = DateTime.now();
        final shouldSync = _lastCloudBrainSyncAt == null ||
            now.difference(_lastCloudBrainSyncAt!) >=
                const Duration(seconds: 20);
        if (shouldSync) {
          _lastCloudBrainSyncAt = now;
          final payload = <String, dynamic>{
            ...core.vault.toPlainMap(),
            'sharedBrain': core.sharedBrain.toPortableSyncMap(),
          };
          unawaited(BackendGatewayService.instance
              .syncPcVaultKey(aiVaultJson: jsonEncode(payload)));
        }
      }
    } catch (e) {
      debugPrint('CloudexAiHub persistSharedBrain error: $e');
    }
    notifyListeners();
  }

  Future<void> recordAiFeedback({
    required String providerId,
    required String modelId,
    required bool isPositive,
  }) async {
    await ensureInitialized();
    core.sharedBrain.behaviorProfile.recordFeedback(
      providerId: providerId,
      modelId: modelId,
      isPositive: isPositive,
    );
    _lastCloudBrainSyncAt = null; // sync feedback promptly
    await persistSharedBrain(syncCloud: true);
  }

  Future<void> setAdaptiveLearningEnabled(bool enabled) async {
    await ensureInitialized();
    core.sharedBrain.behaviorProfile.enabled = enabled;
    _lastCloudBrainSyncAt = null;
    await persistSharedBrain(syncCloud: true);
  }

  Future<void> resetAdaptiveLearning() async {
    await ensureInitialized();
    core.sharedBrain.resetAdaptiveLearning();
    _lastCloudBrainSyncAt = null;
    await persistSharedBrain(syncCloud: true);
  }

  Future<void> teachAiExample({
    required String prompt,
    required String idealResponse,
    String source = 'correction',
  }) async {
    await ensureInitialized();
    core.sharedBrain.addTrainingExample(
      prompt: prompt,
      idealResponse: idealResponse,
      source: source,
    );
    _lastCloudBrainSyncAt = null;
    await persistSharedBrain(syncCloud: true);
  }

  Future<void> deleteTrainingExample(String id) async {
    await ensureInitialized();
    core.sharedBrain.deleteTrainingExample(id);
    _lastCloudBrainSyncAt = null;
    await persistSharedBrain(syncCloud: true);
  }

  String exportTrainingDatasetJsonl() {
    return core.sharedBrain.exportTrainingDatasetJsonl();
  }

  Future<void> addSharedMemory({
    required String topic,
    required String content,
    bool pinned = true,
  }) async {
    await ensureInitialized();
    core.sharedBrain.remember(
      topic: topic,
      content: content,
      pinned: pinned,
    );
    _lastCloudBrainSyncAt = null;
    await persistSharedBrain(syncCloud: true);
  }

  Future<void> toggleSharedMemoryPin(String id) async {
    await ensureInitialized();
    core.sharedBrain.togglePin(id);
    await persistSharedBrain(syncCloud: true);
  }

  Future<void> deleteSharedMemory(String id) async {
    await ensureInitialized();
    core.sharedBrain.deleteMemory(id);
    _lastCloudBrainSyncAt = null;
    await persistSharedBrain(syncCloud: true);
  }

  Future<void> clearSharedResponseCache() async {
    await ensureInitialized();
    core.sharedBrain.clearCache();
    await persistSharedBrain(syncCloud: false);
  }

  Future<void> persistLocal({bool syncCloud = true}) async {
    try {
      final plainMap = core.vault.toPlainMap();
      final plainJson = jsonEncode(plainMap);
      await _secure.write(
        key: _secureVaultKey,
        value: plainJson,
      );
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _usagePrefsKey,
        jsonEncode(core.usageTracker.toJsonList()),
      );
      await prefs.setString(
        _quotasPrefsKey,
        jsonEncode(core.usageTracker.quotasToJsonMap()),
      );
      if (syncCloud && AccountService.instance.account.isSignedIn) {
        final cloudPayload = <String, dynamic>{
          ...plainMap,
          'sharedBrain': core.sharedBrain.toPortableSyncMap(),
        };
        if (core.vault.allCredentials.isNotEmpty ||
            core.sharedBrain.memories.isNotEmpty ||
            core.sharedBrain.behaviorProfile.totalInteractions > 0) {
          unawaited(BackendGatewayService.instance
              .syncPcVaultKey(aiVaultJson: jsonEncode(cloudPayload)));
        }
      }
    } catch (e) {
      debugPrint('CloudexAiHub persistLocal error: $e');
    }
    notifyListeners();
  }

  /// Restores AI Core provider API keys, settings, and Adaptive Learning Brain
  /// recovered from the user's bound encrypted `.pc_vault` after login or reinstall.
  Future<bool> restoreFromBoundAccountJson(String rawJson) async {
    final trimmed = rawJson.trim();
    if (trimmed.isEmpty) return false;
    await ensureInitialized();
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map<String, dynamic>) {
        core.vault.loadFromPlainMap(decoded);
        final rawBrain = decoded['sharedBrain'];
        if (rawBrain is Map) {
          core.sharedBrain
              .mergeFromPortableSyncMap(Map<String, dynamic>.from(rawBrain));
          await persistSharedBrain(syncCloud: false);
        }
        await persistLocal(syncCloud: false);
        return true;
      }
    } catch (e) {
      debugPrint('CloudexAiHub restoreFromBoundAccountJson skipped: $e');
    }
    return false;
  }

  Future<AiProviderCredential> addProviderKey({
    required String providerId,
    required String label,
    required String apiKey,
    String? customEndpoint,
    String? preferredModelId,
    bool makePrimary = false,
  }) async {
    await ensureInitialized();
    final cred = core.vault.addCredential(
      providerId: providerId,
      label: label,
      apiKey: apiKey,
      customEndpoint: customEndpoint,
      preferredModelId: preferredModelId,
      makePrimary: makePrimary,
    );
    await persistLocal();
    return cred;
  }

  /// Automatically mirrors a Cloudflare account bound in CRP into AI Core
  /// (`providerId = 'cloudflare_ai'`) so it is immediately usable across
  /// CloudeX Cloud, Cloudearn, Cloudhat, and CloudeX Task.
  Future<void> syncCloudflareFromCrp({
    required String label,
    required String cfAccountId,
    String? apiToken,
    bool enabled = true,
  }) async {
    final cleanCfId = cfAccountId.trim();
    if (cleanCfId.isEmpty) return;
    await ensureInitialized();

    final cleanLabel =
        label.trim().isEmpty ? 'Cloudflare CRP' : '${label.trim()} (CRP)';
    final cleanToken = (apiToken ?? '').trim();
    final crpKey = '${CloudflareWorkersAiAdapter.crpKeyPrefix}$cleanCfId';

    final existing = core.vault.allCredentials.where((c) {
      if (c.providerId != 'cloudflare_ai') return false;
      final ep = (c.customEndpoint ?? '').trim();
      return ep == cleanCfId ||
          ep.contains('/accounts/$cleanCfId/') ||
          c.apiKey.trim() == crpKey;
    }).firstOrNull;

    if (existing != null) {
      // If a direct token just arrived from CRP connect, upgrade the placeholder key
      if (cleanToken.isNotEmpty &&
          existing.apiKey.trim().startsWith(CloudflareWorkersAiAdapter.crpKeyPrefix)) {
        core.vault.rotateCredentialKey(existing.id, cleanToken);
        core.vault.markValidationResult(existing.id, true);
      }
      core.vault.setCredentialEnabled(existing.id, enabled);
      await persistLocal();
      return;
    }

    if (!enabled) return;

    final hasAnyPrimary = core.vault.allCredentials.any((c) => c.isPrimary);
    final cred = core.vault.addCredential(
      providerId: 'cloudflare_ai',
      label: cleanLabel,
      apiKey: cleanToken.isNotEmpty ? cleanToken : crpKey,
      customEndpoint: cleanToken.isNotEmpty
          ? cleanCfId
          : '${BackendGatewayService.instance.cloudflareWorkerUrl.replaceAll(RegExp(r'/+$'), '')}/api/crp/ai/v1',
      preferredModelId: '@cf/meta/llama-3.3-70b-instruct-fp8-fast',
      makePrimary: !hasAnyPrimary,
    );
    core.vault.markValidationResult(cred.id, true);
    await persistLocal();
  }

  /// Syncs all Cloudflare accounts currently bound in CRP into AI Core.
  Future<void> syncCrpBoundCloudflareAccounts(
    List<({String label, String cfAccountId, bool enabled})> accounts,
  ) async {
    if (accounts.isEmpty) return;
    await ensureInitialized();
    for (final acc in accounts) {
      await syncCloudflareFromCrp(
        label: acc.label,
        cfAccountId: acc.cfAccountId,
        enabled: acc.enabled,
      );
    }
  }

  /// Registers a local open-source `.task` / `.bin` LLM file from phone storage
  /// into CloudeX AI Core (`providerId = 'local_on_device'`) for 100% offline AI.
  Future<AiProviderCredential> registerLocalLlmModel({
    required String modelPath,
    String? label,
    bool makePrimary = false,
  }) async {
    await ensureInitialized();
    final cleanPath = modelPath.trim();
    final fileName = cleanPath.split('/').last;
    final cleanLabel = (label ?? '').trim().isNotEmpty
        ? label!.trim()
        : 'Local AI · $fileName';

    final existing = core.vault.allCredentials
        .where((c) => c.providerId == 'local_on_device')
        .firstOrNull;
    if (existing != null) {
      core.vault.deleteCredential(existing.id);
    }

    final cred = core.vault.addCredential(
      providerId: 'local_on_device',
      label: cleanLabel,
      apiKey: 'local_file',
      customEndpoint: cleanPath,
      preferredModelId: 'local-on-device-llm',
      makePrimary: makePrimary || core.vault.allCredentials.isEmpty,
    );
    final valid = await core.validateAndUpdateCredential(cred.id);
    if (!valid) {
      core.vault.markValidationResult(cred.id, false);
    }
    await persistLocal();
    return cred;
  }

  Future<Map<String, dynamic>> getLocalLlmStatus() async {
    if (kIsWeb || !Platform.isAndroid) {
      return const {'loaded': false, 'modelPath': null, 'modelName': '', 'sizeMb': 0.0};
    }
    try {
      final raw = await _localLlmChannel.invokeMethod<Map>('status');
      if (raw != null) {
        return raw.map((k, v) => MapEntry(k.toString(), v));
      }
    } catch (_) {}
    return const {'loaded': false, 'modelPath': null, 'modelName': '', 'sizeMb': 0.0};
  }

  Future<bool> loadLocalLlmModel(String modelPath, {int maxTokens = 1024}) async {
    if (kIsWeb || !Platform.isAndroid) return false;
    try {
      await _localLlmChannel.invokeMethod('load', {
        'modelPath': modelPath,
        'maxTokens': maxTokens,
      });
      notifyListeners();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> unloadLocalLlm() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _localLlmChannel.invokeMethod('unload');
    } catch (_) {}
    notifyListeners();
  }

  Future<bool> validateKey(String credentialId) async {
    await ensureInitialized();
    final ok = await core.validateAndUpdateCredential(credentialId);
    await persistLocal();
    return ok;
  }

  Future<AiQuotaSnapshot?> refreshQuota(String credentialId) async {
    await ensureInitialized();
    final snap = await core.fetchQuotaForCredential(credentialId);
    await persistLocal();
    return snap;
  }

  AiQuotaSnapshot? quotaFor(String credentialId) =>
      core.usageTracker.quotaForCredential(credentialId);

  Future<void> setPrimaryKey(String credentialId) async {
    await ensureInitialized();
    core.vault.setPrimaryCredential(credentialId);
    await persistLocal();
  }

  Future<void> setKeyEnabled(String credentialId, bool enabled) async {
    await ensureInitialized();
    core.vault.setCredentialEnabled(credentialId, enabled);
    await persistLocal();
  }

  Future<void> rotateKey(String credentialId, String newApiKey) async {
    await ensureInitialized();
    core.vault.rotateCredentialKey(credentialId, newApiKey);
    await persistLocal();
  }

  Future<void> revokeKey(String credentialId) async {
    await ensureInitialized();
    core.vault.revokeCredential(credentialId);
    await persistLocal();
  }

  Future<void> deleteKey(String credentialId) async {
    await ensureInitialized();
    core.vault.deleteCredential(credentialId);
    await persistLocal();
  }

  Future<void> updateBudgetConfig(AiBudgetConfig config) async {
    await ensureInitialized();
    core.vault.updateBudgetConfig(config);
    await persistLocal();
  }

  Future<void> revokeDevice(String targetDeviceId) async {
    await ensureInitialized();
    core.vault.revokeDevice(targetDeviceId);
    await persistLocal();
  }

  Future<void> wipeAllCredentials() async {
    await ensureInitialized();
    core.vault.wipeAllCredentials();
    await persistLocal();
  }

  /// Encrypts the AI Vault locally with [passphrase] (zero-knowledge `CLDXAIV1`)
  /// and uploads ONLY the ciphertext envelope to the user's HF dataset.
  Future<bool> syncEncryptedVaultToCloud({
    required String repoId,
    required String hfToken,
    required String passphrase,
  }) async {
    await ensureInitialized();
    if (repoId.trim().isEmpty || hfToken.trim().isEmpty) {
      throw StateError('Connect your CloudeX Cloud dataset first.');
    }
    final envelope = core.vault.exportEncryptedEnvelope(passphrase);
    final ok = await HfService.uploadTextContent(
      repoId: repoId.trim(),
      token: hfToken.trim(),
      targetPath: cloudVaultPath,
      content: envelope,
      commitMessage: 'Sync encrypted CloudeX AI Vault (CLDXAIV1)',
    );
    if (ok) {
      _lastCloudSyncAt = DateTime.now();
      notifyListeners();
    }
    return ok;
  }

  /// Downloads the encrypted `CLDXAIV1` envelope from the user's HF dataset
  /// and decrypts it locally using [passphrase].
  Future<bool> restoreEncryptedVaultFromCloud({
    required String repoId,
    required String hfToken,
    required String passphrase,
  }) async {
    await ensureInitialized();
    if (repoId.trim().isEmpty || hfToken.trim().isEmpty) {
      throw StateError('Connect your CloudeX Cloud dataset first.');
    }
    final envelope = await HfService.readTextFile(
      repoId: repoId.trim(),
      token: hfToken.trim(),
      path: cloudVaultPath,
    );
    if (envelope == null || envelope.trim().isEmpty) {
      return false;
    }
    core.vault.importEncryptedEnvelope(envelope, passphrase);
    _lastCloudSyncAt = DateTime.now();
    await persistLocal();
    return true;
  }

  /// Extracts text from an image/screenshot 100% offline via Android ML Kit OCR.
  Future<String> ocrImageOffline(String imagePath) async {
    if (kIsWeb || !Platform.isAndroid || imagePath.trim().isEmpty) return '';
    try {
      final text = await _localLlmChannel.invokeMethod<String>(
        'ocrImage',
        {'imagePath': imagePath.trim()},
      );
      return (text ?? '').trim();
    } catch (e) {
      debugPrint('CloudexAiHub ocrImageOffline warning: $e');
      return '';
    }
  }

  /// Renders up to [maxPages] of a scanned image-only PDF and extracts text
  /// 100% offline via Android PdfRenderer + ML Kit OCR.
  Future<String> ocrPdfOffline(String pdfPath, {int maxPages = 3}) async {
    if (kIsWeb || !Platform.isAndroid || pdfPath.trim().isEmpty) return '';
    try {
      final text = await _localLlmChannel.invokeMethod<String>(
        'ocrPdf',
        {'pdfPath': pdfPath.trim(), 'maxPages': maxPages},
      );
      return (text ?? '').trim();
    } catch (e) {
      debugPrint('CloudexAiHub ocrPdfOffline warning: $e');
      return '';
    }
  }
}
