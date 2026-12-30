import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:cloudex_ai_core/cloudex_ai_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'account_service.dart';
import 'backend_gateway_service.dart';
import 'hf_service.dart';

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
  static const _deviceIdKey = 'cloudex_ai_core_device_id_v1';
  static const String cloudVaultPath = 'system/ai_vault_v1.enc.json';

  static const FlutterSecureStorage _secure = FlutterSecureStorage();

  final CloudexAiCore core = CloudexAiCore();
  bool _initialized = false;
  String _deviceId = '';
  DateTime? _lastCloudSyncAt;

  bool get isInitialized => _initialized;
  String get deviceId => _deviceId;
  DateTime? get lastCloudSyncAt => _lastCloudSyncAt;

  Future<void> ensureInitialized() async {
    if (_initialized) return;
    _initialized = true;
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
    } catch (e) {
      debugPrint('CloudexAiHub init warning: $e');
    }
    notifyListeners();
  }

  Future<void> persistLocal({bool syncCloud = true}) async {
    try {
      final plainJson = jsonEncode(core.vault.toPlainMap());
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
      if (syncCloud &&
          AccountService.instance.account.isSignedIn &&
          core.vault.allCredentials.isNotEmpty) {
        unawaited(BackendGatewayService.instance
            .syncPcVaultKey(aiVaultJson: plainJson));
      }
    } catch (e) {
      debugPrint('CloudexAiHub persistLocal error: $e');
    }
    notifyListeners();
  }

  /// Restores AI Core provider API keys & settings recovered from the user's
  /// bound encrypted `.pc_vault` after login or app reinstall.
  Future<bool> restoreFromBoundAccountJson(String rawJson) async {
    final trimmed = rawJson.trim();
    if (trimmed.isEmpty) return false;
    await ensureInitialized();
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map<String, dynamic>) {
        core.vault.loadFromPlainMap(decoded);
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
}
