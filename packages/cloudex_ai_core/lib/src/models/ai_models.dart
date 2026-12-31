/// Core versioned data contracts for CloudeX AI Core.
/// All ecosystem products communicate exclusively using these models.

enum AiConnectionMode {
  /// App calls provider APIs directly from the device/client runtime.
  /// Server does not need plaintext API keys, though keys exist in local runtime.
  clientSideByok,

  /// Requests route through a managed CloudeX backend gateway where credentials
  /// are encrypted at rest and decrypted only in memory per authorized request.
  hostedGateway,

  /// Requests route through a user-operated gateway so credentials remain
  /// within the user's own infrastructure.
  selfHostedGateway,
}

enum AiModality {
  text,
  image,
  document,
  audio,
  structuredJson,
}

enum AiTaskType {
  generateText,
  summarize,
  classify,
  reason,
  analyzeImage,
  analyzeDocument,
  generateStructuredData,
  generateQuiz,
  codeAnalysis,
  executeWorkflow,
}

enum AiQualityTier {
  efficient,
  balanced,
  reasoning,
}

enum AiCredentialStatus {
  unverified,
  valid,
  invalid,
  rateLimited,
  revoked,
}

enum AiFailureKind {
  none,
  unauthorized,
  rateLimited,
  timeout,
  network,
  budgetExceeded,
  capabilityMismatch,
  providerError,
  ssrfBlocked,
  invalidResponse,
}

class AiModelSpec {
  final String modelId;
  final String providerId;
  final String displayName;
  final int contextWindow;
  final int maxOutputTokens;
  final Set<AiModality> supportedModalities;
  final bool supportsStructuredOutput;
  final bool supportsToolCalling;
  final bool supportsStreaming;
  final double estimatedInputCostPer1MUsd;
  final double estimatedOutputCostPer1MUsd;
  final AiQualityTier qualityTier;
  final bool isFreeTier;
  final int? requestsPerMinuteLimit;

  const AiModelSpec({
    required this.modelId,
    required this.providerId,
    required this.displayName,
    required this.contextWindow,
    required this.maxOutputTokens,
    required this.supportedModalities,
    this.supportsStructuredOutput = false,
    this.supportsToolCalling = false,
    this.supportsStreaming = true,
    this.estimatedInputCostPer1MUsd = 0.0,
    this.estimatedOutputCostPer1MUsd = 0.0,
    this.qualityTier = AiQualityTier.balanced,
    this.isFreeTier = false,
    this.requestsPerMinuteLimit,
  });

  bool get isPaid =>
      !isFreeTier &&
      (estimatedInputCostPer1MUsd > 0 || estimatedOutputCostPer1MUsd > 0);

  double estimateCostUsd(int inputTokens, int outputTokens) {
    final inCost = (inputTokens / 1000000.0) * estimatedInputCostPer1MUsd;
    final outCost = (outputTokens / 1000000.0) * estimatedOutputCostPer1MUsd;
    return inCost + outCost;
  }

  Map<String, dynamic> toJson() => {
        'modelId': modelId,
        'providerId': providerId,
        'displayName': displayName,
        'contextWindow': contextWindow,
        'maxOutputTokens': maxOutputTokens,
        'supportedModalities':
            supportedModalities.map((m) => m.name).toList(growable: false),
        'supportsStructuredOutput': supportsStructuredOutput,
        'supportsToolCalling': supportsToolCalling,
        'supportsStreaming': supportsStreaming,
        'estimatedInputCostPer1MUsd': estimatedInputCostPer1MUsd,
        'estimatedOutputCostPer1MUsd': estimatedOutputCostPer1MUsd,
        'qualityTier': qualityTier.name,
        'isFreeTier': isFreeTier,
        if (requestsPerMinuteLimit != null)
          'requestsPerMinuteLimit': requestsPerMinuteLimit,
      };
}

class AiProviderCredential {
  final String id;
  final String providerId;
  final String label;
  final String apiKey;
  final String? customEndpoint;
  final bool isPrimary;
  final bool isEnabled;
  final AiCredentialStatus status;
  final String? preferredModelId;
  final DateTime createdAt;
  final DateTime? lastValidatedAt;
  final DateTime? cooldownUntil;
  final int consecutiveFailures;

  const AiProviderCredential({
    required this.id,
    required this.providerId,
    required this.label,
    required this.apiKey,
    this.customEndpoint,
    this.isPrimary = false,
    this.isEnabled = true,
    this.status = AiCredentialStatus.unverified,
    this.preferredModelId,
    required this.createdAt,
    this.lastValidatedAt,
    this.cooldownUntil,
    this.consecutiveFailures = 0,
  });

  bool get isUsable =>
      isEnabled &&
      status != AiCredentialStatus.revoked &&
      status != AiCredentialStatus.invalid &&
      (cooldownUntil == null || DateTime.now().isAfter(cooldownUntil!));

  String get maskedKey {
    final k = apiKey.trim();
    if (k.isEmpty) return '(no key)';
    if (k.length <= 8) return '••••${k.substring(k.length - 2)}';
    return '${k.substring(0, 4)}••••${k.substring(k.length - 4)}';
  }

  AiProviderCredential copyWith({
    String? label,
    String? apiKey,
    String? customEndpoint,
    bool? isPrimary,
    bool? isEnabled,
    AiCredentialStatus? status,
    String? preferredModelId,
    DateTime? lastValidatedAt,
    DateTime? cooldownUntil,
    bool clearCooldown = false,
    int? consecutiveFailures,
  }) {
    return AiProviderCredential(
      id: id,
      providerId: providerId,
      label: label ?? this.label,
      apiKey: apiKey ?? this.apiKey,
      customEndpoint: customEndpoint ?? this.customEndpoint,
      isPrimary: isPrimary ?? this.isPrimary,
      isEnabled: isEnabled ?? this.isEnabled,
      status: status ?? this.status,
      preferredModelId: preferredModelId ?? this.preferredModelId,
      createdAt: createdAt,
      lastValidatedAt: lastValidatedAt ?? this.lastValidatedAt,
      cooldownUntil:
          clearCooldown ? null : (cooldownUntil ?? this.cooldownUntil),
      consecutiveFailures: consecutiveFailures ?? this.consecutiveFailures,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'providerId': providerId,
        'label': label,
        'apiKey': apiKey,
        if (customEndpoint != null) 'customEndpoint': customEndpoint,
        'isPrimary': isPrimary,
        'isEnabled': isEnabled,
        'status': status.name,
        if (preferredModelId != null) 'preferredModelId': preferredModelId,
        'createdAt': createdAt.toIso8601String(),
        if (lastValidatedAt != null)
          'lastValidatedAt': lastValidatedAt!.toIso8601String(),
        if (cooldownUntil != null)
          'cooldownUntil': cooldownUntil!.toIso8601String(),
        'consecutiveFailures': consecutiveFailures,
      };

  factory AiProviderCredential.fromJson(Map<String, dynamic> j) {
    return AiProviderCredential(
      id: (j['id'] ?? '').toString(),
      providerId: (j['providerId'] ?? '').toString(),
      label: (j['label'] ?? 'Default Key').toString(),
      apiKey: (j['apiKey'] ?? '').toString(),
      customEndpoint: j['customEndpoint']?.toString(),
      isPrimary: j['isPrimary'] == true,
      isEnabled: j['isEnabled'] != false,
      status: AiCredentialStatus.values.firstWhere(
        (s) => s.name == j['status'],
        orElse: () => AiCredentialStatus.unverified,
      ),
      preferredModelId: j['preferredModelId']?.toString(),
      createdAt: DateTime.tryParse((j['createdAt'] ?? '').toString()) ??
          DateTime.now(),
      lastValidatedAt: j['lastValidatedAt'] != null
          ? DateTime.tryParse(j['lastValidatedAt'].toString())
          : null,
      cooldownUntil: j['cooldownUntil'] != null
          ? DateTime.tryParse(j['cooldownUntil'].toString())
          : null,
      consecutiveFailures: (j['consecutiveFailures'] as num?)?.toInt() ?? 0,
    );
  }
}

class AiAttachment {
  final String mimeType;
  final String base64Data;
  final String? filename;

  const AiAttachment({
    required this.mimeType,
    required this.base64Data,
    this.filename,
  });
}

class AiRequest {
  final String requestId;
  final String productId; // cloud | cloudearn | cloudhat | task | external
  final String taskId;
  final AiTaskType taskType;
  final String prompt;
  final String? systemPrompt;
  final List<Map<String, String>> conversationHistory;
  final List<AiAttachment> attachments;
  final String? localImagePath;
  final Set<AiModality> requiredModalities;
  final bool requireStructuredOutput;
  final bool requireToolCalling;
  final AiQualityTier? preferredQuality;
  final int estimatedInputTokens;
  final int maxOutputTokens;
  final double temperature;
  final String? preferredProviderId;
  final String? preferredModelId;
  final Set<String>? allowedProviderIds;
  final bool allowPaidProviders;
  final bool allowFallback;
  final bool localOnlyPrivacy;
  final bool bypassCache;
  final double? maxRequestBudgetUsd;

  AiRequest({
    String? requestId,
    required this.productId,
    required this.taskId,
    required this.taskType,
    required this.prompt,
    this.systemPrompt,
    this.conversationHistory = const [],
    this.attachments = const [],
    this.localImagePath,
    this.requiredModalities = const {AiModality.text},
    this.requireStructuredOutput = false,
    this.requireToolCalling = false,
    this.preferredQuality,
    int? estimatedInputTokens,
    this.maxOutputTokens = 1024,
    this.temperature = 0.3,
    this.preferredProviderId,
    this.preferredModelId,
    this.allowedProviderIds,
    this.allowPaidProviders = true,
    this.allowFallback = true,
    this.localOnlyPrivacy = false,
    this.bypassCache = false,
    this.maxRequestBudgetUsd,
  })  : requestId = requestId ??
            'req_${DateTime.now().microsecondsSinceEpoch}_${productId.hashCode.abs()}',
        estimatedInputTokens = estimatedInputTokens ??
            ((prompt.length + (systemPrompt?.length ?? 0)) ~/ 4).clamp(16, 200000);
}

class AiFallbackStep {
  final String providerId;
  final String modelId;
  final String credentialId;
  final AiFailureKind failureKind;
  final String reason;

  const AiFallbackStep({
    required this.providerId,
    required this.modelId,
    required this.credentialId,
    required this.failureKind,
    required this.reason,
  });
}

class AiResponse {
  final String requestId;
  final String productId;
  final String taskId;
  final String providerId;
  final String modelId;
  final String text;
  final Map<String, dynamic>? structuredData;
  final int inputTokens;
  final int outputTokens;
  final double estimatedCostUsd;
  final double? providerReportedCostUsd;
  final int latencyMs;
  final String routingReason;
  final List<AiFallbackStep> fallbackTrace;

  const AiResponse({
    required this.requestId,
    required this.productId,
    required this.taskId,
    required this.providerId,
    required this.modelId,
    required this.text,
    this.structuredData,
    required this.inputTokens,
    required this.outputTokens,
    required this.estimatedCostUsd,
    this.providerReportedCostUsd,
    required this.latencyMs,
    required this.routingReason,
    this.fallbackTrace = const [],
  });
}

class AiCoreException implements Exception {
  final AiFailureKind kind;
  final String message;
  final List<AiFallbackStep> fallbackTrace;

  const AiCoreException(
    this.kind,
    this.message, {
    this.fallbackTrace = const [],
  });

  @override
  String toString() => 'AiCoreException(${kind.name}): $message';
}

class AiBudgetConfig {
  final double monthlyBudgetLimitUsd;
  final double alertThresholdRatio;
  final bool allowPaidProviders;
  final bool localOnlyPrivacy;
  final bool autoRouteByTaskSpecialty;
  final bool enableSharedMemory;
  final bool enableSharedResponseCache;
  final AiConnectionMode connectionMode;
  final String? gatewayBaseUrl;
  final String? gatewayAuthToken;
  final String? defaultProviderId;

  const AiBudgetConfig({
    this.monthlyBudgetLimitUsd = 20.0,
    this.alertThresholdRatio = 0.80,
    this.allowPaidProviders = true,
    this.localOnlyPrivacy = false,
    this.autoRouteByTaskSpecialty = true,
    this.enableSharedMemory = true,
    this.enableSharedResponseCache = true,
    this.connectionMode = AiConnectionMode.clientSideByok,
    this.gatewayBaseUrl,
    this.gatewayAuthToken,
    this.defaultProviderId,
  });

  AiBudgetConfig copyWith({
    double? monthlyBudgetLimitUsd,
    double? alertThresholdRatio,
    bool? allowPaidProviders,
    bool? localOnlyPrivacy,
    bool? autoRouteByTaskSpecialty,
    bool? enableSharedMemory,
    bool? enableSharedResponseCache,
    AiConnectionMode? connectionMode,
    String? gatewayBaseUrl,
    String? gatewayAuthToken,
    String? defaultProviderId,
    bool clearDefaultProvider = false,
  }) {
    return AiBudgetConfig(
      monthlyBudgetLimitUsd:
          monthlyBudgetLimitUsd ?? this.monthlyBudgetLimitUsd,
      alertThresholdRatio: alertThresholdRatio ?? this.alertThresholdRatio,
      allowPaidProviders: allowPaidProviders ?? this.allowPaidProviders,
      localOnlyPrivacy: localOnlyPrivacy ?? this.localOnlyPrivacy,
      autoRouteByTaskSpecialty:
          autoRouteByTaskSpecialty ?? this.autoRouteByTaskSpecialty,
      enableSharedMemory: enableSharedMemory ?? this.enableSharedMemory,
      enableSharedResponseCache:
          enableSharedResponseCache ?? this.enableSharedResponseCache,
      connectionMode: connectionMode ?? this.connectionMode,
      gatewayBaseUrl: gatewayBaseUrl ?? this.gatewayBaseUrl,
      gatewayAuthToken: gatewayAuthToken ?? this.gatewayAuthToken,
      defaultProviderId: clearDefaultProvider
          ? null
          : (defaultProviderId ?? this.defaultProviderId),
    );
  }

  Map<String, dynamic> toJson() => {
        'monthlyBudgetLimitUsd': monthlyBudgetLimitUsd,
        'alertThresholdRatio': alertThresholdRatio,
        'allowPaidProviders': allowPaidProviders,
        'localOnlyPrivacy': localOnlyPrivacy,
        'autoRouteByTaskSpecialty': autoRouteByTaskSpecialty,
        'enableSharedMemory': enableSharedMemory,
        'enableSharedResponseCache': enableSharedResponseCache,
        'connectionMode': connectionMode.name,
        if (gatewayBaseUrl != null) 'gatewayBaseUrl': gatewayBaseUrl,
        if (gatewayAuthToken != null) 'gatewayAuthToken': gatewayAuthToken,
        if (defaultProviderId != null) 'defaultProviderId': defaultProviderId,
      };

  factory AiBudgetConfig.fromJson(Map<String, dynamic> j) => AiBudgetConfig(
        monthlyBudgetLimitUsd:
            (j['monthlyBudgetLimitUsd'] as num?)?.toDouble() ?? 20.0,
        alertThresholdRatio:
            (j['alertThresholdRatio'] as num?)?.toDouble() ?? 0.80,
        allowPaidProviders: j['allowPaidProviders'] != false,
        localOnlyPrivacy: j['localOnlyPrivacy'] == true,
        autoRouteByTaskSpecialty: j['autoRouteByTaskSpecialty'] != false,
        enableSharedMemory: j['enableSharedMemory'] != false,
        enableSharedResponseCache: j['enableSharedResponseCache'] != false,
        connectionMode: AiConnectionMode.values.firstWhere(
          (m) => m.name == j['connectionMode'],
          orElse: () => AiConnectionMode.clientSideByok,
        ),
        gatewayBaseUrl: j['gatewayBaseUrl']?.toString(),
        gatewayAuthToken: j['gatewayAuthToken']?.toString(),
        defaultProviderId: j['defaultProviderId']?.toString(),
      );
}

class AiUsageRecord {
  final String requestId;
  final DateTime timestamp;
  final String productId;
  final String providerId;
  final String modelId;
  final String taskType;
  final int inputTokens;
  final int outputTokens;
  final double estimatedCostUsd;
  final double? providerReportedCostUsd;
  final bool success;
  final bool rateLimited;
  final int latencyMs;

  const AiUsageRecord({
    required this.requestId,
    required this.timestamp,
    required this.productId,
    required this.providerId,
    required this.modelId,
    required this.taskType,
    required this.inputTokens,
    required this.outputTokens,
    required this.estimatedCostUsd,
    this.providerReportedCostUsd,
    required this.success,
    this.rateLimited = false,
    required this.latencyMs,
  });

  Map<String, dynamic> toJson() => {
        'requestId': requestId,
        'timestamp': timestamp.toIso8601String(),
        'productId': productId,
        'providerId': providerId,
        'modelId': modelId,
        'taskType': taskType,
        'inputTokens': inputTokens,
        'outputTokens': outputTokens,
        'estimatedCostUsd': estimatedCostUsd,
        if (providerReportedCostUsd != null)
          'providerReportedCostUsd': providerReportedCostUsd,
        'success': success,
        'rateLimited': rateLimited,
        'latencyMs': latencyMs,
      };

  factory AiUsageRecord.fromJson(Map<String, dynamic> j) => AiUsageRecord(
        requestId: (j['requestId'] ?? '').toString(),
        timestamp: DateTime.tryParse((j['timestamp'] ?? '').toString()) ??
            DateTime.now(),
        productId: (j['productId'] ?? 'unknown').toString(),
        providerId: (j['providerId'] ?? 'unknown').toString(),
        modelId: (j['modelId'] ?? 'unknown').toString(),
        taskType: (j['taskType'] ?? 'generateText').toString(),
        inputTokens: (j['inputTokens'] as num?)?.toInt() ?? 0,
        outputTokens: (j['outputTokens'] as num?)?.toInt() ?? 0,
        estimatedCostUsd: (j['estimatedCostUsd'] as num?)?.toDouble() ?? 0.0,
        providerReportedCostUsd:
            (j['providerReportedCostUsd'] as num?)?.toDouble(),
        success: j['success'] == true,
        rateLimited: j['rateLimited'] == true,
        latencyMs: (j['latencyMs'] as num?)?.toInt() ?? 0,
      );
}

class AiSecurityEvent {
  final DateTime timestamp;
  final String action;
  final String detail;
  final String? deviceId;

  const AiSecurityEvent({
    required this.timestamp,
    required this.action,
    required this.detail,
    this.deviceId,
  });

  Map<String, dynamic> toJson() => {
        'timestamp': timestamp.toIso8601String(),
        'action': action,
        'detail': detail,
        if (deviceId != null) 'deviceId': deviceId,
      };

  factory AiSecurityEvent.fromJson(Map<String, dynamic> j) => AiSecurityEvent(
        timestamp: DateTime.tryParse((j['timestamp'] ?? '').toString()) ??
            DateTime.now(),
        action: (j['action'] ?? '').toString(),
        detail: (j['detail'] ?? '').toString(),
        deviceId: j['deviceId']?.toString(),
      );
}

class AiAuthorizedDevice {
  final String deviceId;
  final String deviceName;
  final DateTime authorizedAt;
  final bool revoked;

  const AiAuthorizedDevice({
    required this.deviceId,
    required this.deviceName,
    required this.authorizedAt,
    this.revoked = false,
  });

  AiAuthorizedDevice copyWith({bool? revoked}) => AiAuthorizedDevice(
        deviceId: deviceId,
        deviceName: deviceName,
        authorizedAt: authorizedAt,
        revoked: revoked ?? this.revoked,
      );

  Map<String, dynamic> toJson() => {
        'deviceId': deviceId,
        'deviceName': deviceName,
        'authorizedAt': authorizedAt.toIso8601String(),
        'revoked': revoked,
      };

  factory AiAuthorizedDevice.fromJson(Map<String, dynamic> j) =>
      AiAuthorizedDevice(
        deviceId: (j['deviceId'] ?? '').toString(),
        deviceName: (j['deviceName'] ?? 'CloudeX Device').toString(),
        authorizedAt: DateTime.tryParse((j['authorizedAt'] ?? '').toString()) ??
            DateTime.now(),
        revoked: j['revoked'] == true,
      );
}

/// Real-time token limit, rate-limit, and credit quota snapshot fetched from
/// provider API headers or key-info endpoints (never fabricated).
class AiQuotaSnapshot {
  final String providerId;
  final String credentialId;
  final int? tokenLimitPerMin;
  final int? tokensRemainingPerMin;
  final int? requestLimitPerMin;
  final int? requestsRemainingPerMin;
  final String? resetHint;
  final int? modelInputTokenLimit;
  final int? modelOutputTokenLimit;
  final double? creditLimitUsd;
  final double? creditUsedUsd;
  final double? creditRemainingUsd;
  final String? tierLabel;
  final String sourceLabel;
  final DateTime fetchedAt;

  const AiQuotaSnapshot({
    required this.providerId,
    required this.credentialId,
    this.tokenLimitPerMin,
    this.tokensRemainingPerMin,
    this.requestLimitPerMin,
    this.requestsRemainingPerMin,
    this.resetHint,
    this.modelInputTokenLimit,
    this.modelOutputTokenLimit,
    this.creditLimitUsd,
    this.creditUsedUsd,
    this.creditRemainingUsd,
    this.tierLabel,
    required this.sourceLabel,
    required this.fetchedAt,
  });

  double? get tokenRemainingRatio {
    if (tokenLimitPerMin == null ||
        tokensRemainingPerMin == null ||
        tokenLimitPerMin! <= 0) {
      return null;
    }
    return (tokensRemainingPerMin! / tokenLimitPerMin!).clamp(0.0, 1.0);
  }

  double? get creditRemainingRatio {
    if (creditLimitUsd == null ||
        creditRemainingUsd == null ||
        creditLimitUsd! <= 0) {
      return null;
    }
    return (creditRemainingUsd! / creditLimitUsd!).clamp(0.0, 1.0);
  }

  Map<String, dynamic> toJson() => {
        'providerId': providerId,
        'credentialId': credentialId,
        if (tokenLimitPerMin != null) 'tokenLimitPerMin': tokenLimitPerMin,
        if (tokensRemainingPerMin != null)
          'tokensRemainingPerMin': tokensRemainingPerMin,
        if (requestLimitPerMin != null)
          'requestLimitPerMin': requestLimitPerMin,
        if (requestsRemainingPerMin != null)
          'requestsRemainingPerMin': requestsRemainingPerMin,
        if (resetHint != null) 'resetHint': resetHint,
        if (modelInputTokenLimit != null)
          'modelInputTokenLimit': modelInputTokenLimit,
        if (modelOutputTokenLimit != null)
          'modelOutputTokenLimit': modelOutputTokenLimit,
        if (creditLimitUsd != null) 'creditLimitUsd': creditLimitUsd,
        if (creditUsedUsd != null) 'creditUsedUsd': creditUsedUsd,
        if (creditRemainingUsd != null)
          'creditRemainingUsd': creditRemainingUsd,
        if (tierLabel != null) 'tierLabel': tierLabel,
        'sourceLabel': sourceLabel,
        'fetchedAt': fetchedAt.toIso8601String(),
      };

  factory AiQuotaSnapshot.fromJson(Map<String, dynamic> j) => AiQuotaSnapshot(
        providerId: (j['providerId'] ?? '').toString(),
        credentialId: (j['credentialId'] ?? '').toString(),
        tokenLimitPerMin: (j['tokenLimitPerMin'] as num?)?.toInt(),
        tokensRemainingPerMin: (j['tokensRemainingPerMin'] as num?)?.toInt(),
        requestLimitPerMin: (j['requestLimitPerMin'] as num?)?.toInt(),
        requestsRemainingPerMin:
            (j['requestsRemainingPerMin'] as num?)?.toInt(),
        resetHint: j['resetHint']?.toString(),
        modelInputTokenLimit: (j['modelInputTokenLimit'] as num?)?.toInt(),
        modelOutputTokenLimit: (j['modelOutputTokenLimit'] as num?)?.toInt(),
        creditLimitUsd: (j['creditLimitUsd'] as num?)?.toDouble(),
        creditUsedUsd: (j['creditUsedUsd'] as num?)?.toDouble(),
        creditRemainingUsd: (j['creditRemainingUsd'] as num?)?.toDouble(),
        tierLabel: j['tierLabel']?.toString(),
        sourceLabel: (j['sourceLabel'] ?? 'Provider API').toString(),
        fetchedAt: DateTime.tryParse((j['fetchedAt'] ?? '').toString()) ??
            DateTime.now(),
      );
}
