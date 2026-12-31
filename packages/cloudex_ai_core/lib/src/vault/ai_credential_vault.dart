import '../models/ai_models.dart';
import '../security/ai_vault_crypto.dart';

/// Encrypted AI Credential Vault & Cross-Device Sync Manager.
/// Manages multiple providers, multiple keys per provider, primary selection,
/// key rotation, revocation, device authorization, and auditable security logs.
class AiCredentialVault {
  final List<AiProviderCredential> _credentials = [];
  final List<AiAuthorizedDevice> _devices = [];
  final List<AiSecurityEvent> _auditLog = [];
  AiBudgetConfig _budgetConfig = const AiBudgetConfig();
  int _credSeq = 0;

  List<AiProviderCredential> get allCredentials =>
      List.unmodifiable(_credentials);
  List<AiAuthorizedDevice> get authorizedDevices => List.unmodifiable(_devices);
  List<AiSecurityEvent> get securityEvents => List.unmodifiable(_auditLog);
  AiBudgetConfig get budgetConfig => _budgetConfig;

  void _log(String action, String detail, {String? deviceId}) {
    _auditLog.insert(
      0,
      AiSecurityEvent(
        timestamp: DateTime.now(),
        action: action,
        detail: AiEndpointSecurity.redactSecrets(detail),
        deviceId: deviceId,
      ),
    );
    if (_auditLog.length > 200) {
      _auditLog.removeRange(200, _auditLog.length);
    }
  }

  void updateBudgetConfig(AiBudgetConfig config) {
    _budgetConfig = config;
    _log(
      'config_updated',
      'Mode=${config.connectionMode.name}, limit=\$${config.monthlyBudgetLimitUsd.toStringAsFixed(2)}, paid=${config.allowPaidProviders}',
    );
  }

  List<AiProviderCredential> credentialsForProvider(String providerId) =>
      _credentials.where((c) => c.providerId == providerId).toList(growable: false);

  List<AiProviderCredential> usableCredentialsForProvider(String providerId) {
    final list = _credentials
        .where((c) => c.providerId == providerId && c.isUsable)
        .toList();
    list.sort((a, b) {
      if (a.isPrimary != b.isPrimary) return a.isPrimary ? -1 : 1;
      return a.consecutiveFailures.compareTo(b.consecutiveFailures);
    });
    return list;
  }

  AiProviderCredential addCredential({
    required String providerId,
    required String label,
    required String apiKey,
    String? customEndpoint,
    String? preferredModelId,
    bool makePrimary = false,
  }) {
    if (customEndpoint != null && customEndpoint.trim().isNotEmpty) {
      final trimmedEp = customEndpoint.trim();
      final isLocalModelFile = providerId == 'local_on_device';
      final isCloudflareAccountId = providerId == 'cloudflare_ai' &&
          !trimmedEp.startsWith('http://') &&
          !trimmedEp.startsWith('https://');
      if (isLocalModelFile) {
        if (trimmedEp.contains('..')) {
          throw const AiCoreException(
            AiFailureKind.ssrfBlocked,
            'Invalid local model file path.',
          );
        }
      } else if (!isCloudflareAccountId) {
        final err = AiEndpointSecurity.validateEndpointUrl(
          trimmedEp,
          allowLocalhost: providerId == 'ollama',
        );
        if (err != null) {
          throw AiCoreException(AiFailureKind.ssrfBlocked, err);
        }
      }
    }

    final existingForProvider = credentialsForProvider(providerId);
    final shouldBePrimary = makePrimary || existingForProvider.isEmpty;
    if (shouldBePrimary) {
      for (int i = 0; i < _credentials.length; i++) {
        if (_credentials[i].providerId == providerId && _credentials[i].isPrimary) {
          _credentials[i] = _credentials[i].copyWith(isPrimary: false);
        }
      }
    }

    final cred = AiProviderCredential(
      id: 'cred_${providerId}_${DateTime.now().microsecondsSinceEpoch}_${++_credSeq}',
      providerId: providerId,
      label: label.trim().isEmpty ? '$providerId Key' : label.trim(),
      apiKey: apiKey.trim(),
      customEndpoint:
          customEndpoint?.trim().isEmpty == true ? null : customEndpoint?.trim(),
      preferredModelId: preferredModelId,
      isPrimary: shouldBePrimary,
      isEnabled: true,
      createdAt: DateTime.now(),
    );
    _credentials.add(cred);
    _log('credential_added', 'Added ${cred.label} for $providerId (${cred.maskedKey})');
    return cred;
  }

  void setPrimaryCredential(String credentialId) {
    final idx = _credentials.indexWhere((c) => c.id == credentialId);
    if (idx < 0) return;
    final targetProvider = _credentials[idx].providerId;
    for (int i = 0; i < _credentials.length; i++) {
      if (_credentials[i].providerId == targetProvider) {
        _credentials[i] = _credentials[i].copyWith(isPrimary: i == idx);
      }
    }
    _log('primary_changed', 'Set primary key for $targetProvider');
  }

  void setCredentialEnabled(String credentialId, bool enabled) {
    final idx = _credentials.indexWhere((c) => c.id == credentialId);
    if (idx < 0) return;
    _credentials[idx] = _credentials[idx].copyWith(isEnabled: enabled);
    _log('credential_toggled',
        '${enabled ? "Enabled" : "Disabled"} ${_credentials[idx].label}');
  }

  void rotateCredentialKey(String credentialId, String newApiKey) {
    final idx = _credentials.indexWhere((c) => c.id == credentialId);
    if (idx < 0) return;
    _credentials[idx] = _credentials[idx].copyWith(
      apiKey: newApiKey.trim(),
      status: AiCredentialStatus.unverified,
      consecutiveFailures: 0,
      clearCooldown: true,
    );
    _log('credential_rotated',
        'Rotated key for ${_credentials[idx].label} (${_credentials[idx].maskedKey})');
  }

  void revokeCredential(String credentialId) {
    final idx = _credentials.indexWhere((c) => c.id == credentialId);
    if (idx < 0) return;
    final label = _credentials[idx].label;
    _credentials[idx] = _credentials[idx].copyWith(
      apiKey: '',
      isEnabled: false,
      isPrimary: false,
      status: AiCredentialStatus.revoked,
    );
    _log('credential_revoked', 'Revoked $label');
  }

  void deleteCredential(String credentialId) {
    final idx = _credentials.indexWhere((c) => c.id == credentialId);
    if (idx < 0) return;
    final label = _credentials[idx].label;
    _credentials.removeAt(idx);
    _log('credential_deleted', 'Deleted $label');
  }

  void markValidationResult(String credentialId, bool valid) {
    final idx = _credentials.indexWhere((c) => c.id == credentialId);
    if (idx < 0) return;
    _credentials[idx] = _credentials[idx].copyWith(
      status: valid ? AiCredentialStatus.valid : AiCredentialStatus.invalid,
      lastValidatedAt: DateTime.now(),
      consecutiveFailures: valid ? 0 : _credentials[idx].consecutiveFailures + 1,
      clearCooldown: valid,
    );
  }

  void markSuccess(String credentialId) {
    final idx = _credentials.indexWhere((c) => c.id == credentialId);
    if (idx < 0) return;
    _credentials[idx] = _credentials[idx].copyWith(
      status: AiCredentialStatus.valid,
      consecutiveFailures: 0,
      clearCooldown: true,
    );
  }

  void markRateLimited(String credentialId,
      {Duration cooldown = const Duration(seconds: 45)}) {
    final idx = _credentials.indexWhere((c) => c.id == credentialId);
    if (idx < 0) return;
    _credentials[idx] = _credentials[idx].copyWith(
      status: AiCredentialStatus.rateLimited,
      cooldownUntil: DateTime.now().add(cooldown),
      consecutiveFailures: _credentials[idx].consecutiveFailures + 1,
    );
  }

  void markFailure(String credentialId, {bool invalidAuth = false}) {
    final idx = _credentials.indexWhere((c) => c.id == credentialId);
    if (idx < 0) return;
    _credentials[idx] = _credentials[idx].copyWith(
      status: invalidAuth ? AiCredentialStatus.invalid : _credentials[idx].status,
      consecutiveFailures: _credentials[idx].consecutiveFailures + 1,
    );
  }

  void authorizeDevice({required String deviceId, required String deviceName}) {
    final idx = _devices.indexWhere((d) => d.deviceId == deviceId);
    if (idx >= 0) {
      _devices[idx] = AiAuthorizedDevice(
        deviceId: deviceId,
        deviceName: deviceName,
        authorizedAt: DateTime.now(),
        revoked: false,
      );
    } else {
      _devices.add(AiAuthorizedDevice(
        deviceId: deviceId,
        deviceName: deviceName,
        authorizedAt: DateTime.now(),
      ));
    }
    _log('device_authorized', 'Authorized $deviceName', deviceId: deviceId);
  }

  void revokeDevice(String deviceId) {
    final idx = _devices.indexWhere((d) => d.deviceId == deviceId);
    if (idx < 0) return;
    _devices[idx] = _devices[idx].copyWith(revoked: true);
    _log('device_revoked', 'Revoked device ${_devices[idx].deviceName}',
        deviceId: deviceId);
  }

  void wipeAllCredentials() {
    _credentials.clear();
    _log('vault_wiped', 'Deleted all stored AI credentials');
  }

  Map<String, dynamic> toPlainMap() => {
        'version': 1,
        'credentials': _credentials.map((c) => c.toJson()).toList(),
        'budgetConfig': _budgetConfig.toJson(),
        'devices': _devices.map((d) => d.toJson()).toList(),
        'auditLog': _auditLog.take(80).map((e) => e.toJson()).toList(),
      };

  void loadFromPlainMap(Map<String, dynamic> map) {
    _credentials
      ..clear()
      ..addAll(((map['credentials'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(AiProviderCredential.fromJson));
    if (map['budgetConfig'] is Map<String, dynamic>) {
      _budgetConfig =
          AiBudgetConfig.fromJson(map['budgetConfig'] as Map<String, dynamic>);
    }
    _devices
      ..clear()
      ..addAll(((map['devices'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(AiAuthorizedDevice.fromJson));
    _auditLog
      ..clear()
      ..addAll(((map['auditLog'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(AiSecurityEvent.fromJson));
  }

  /// Zero-knowledge encrypted export for cross-device cloud sync.
  String exportEncryptedEnvelope(String passphrase) {
    return AiVaultCrypto.encryptJson(
      payload: toPlainMap(),
      passphrase: passphrase,
    );
  }

  /// Decrypts and restores a synced encrypted vault envelope.
  void importEncryptedEnvelope(String envelopeJson, String passphrase) {
    final plain = AiVaultCrypto.decryptJson(
      envelopeJson: envelopeJson,
      passphrase: passphrase,
    );
    loadFromPlainMap(plain);
    _log('vault_synced', 'Restored encrypted AI Vault');
  }
}
