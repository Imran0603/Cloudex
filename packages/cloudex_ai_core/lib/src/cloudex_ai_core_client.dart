import 'dart:async';
import 'package:http/http.dart' as http;
import 'memory/ai_shared_brain.dart';
import 'models/ai_models.dart';
import 'providers/ai_provider_adapter.dart';
import 'registry/ai_registry.dart';
import 'router/ai_model_router.dart';
import 'security/ai_vault_crypto.dart';
import 'usage/ai_usage_tracker.dart';
import 'vault/ai_credential_vault.dart';

/// Unified CloudeX AI Core SDK Client.
/// Every product in the ecosystem (CloudeX Cloud, Cloudearn, Cloudhat, CloudeX Task)
/// consumes this single interface and never integrates providers directly.
class CloudexAiCore {
  final AiProviderRegistry registry;
  final AiCredentialVault vault;
  final AiUsageTracker usageTracker;
  final AiSharedBrain sharedBrain;
  late final AiModelRouter router;
  final http.Client _httpClient;
  final int maxFallbackAttempts;
  void Function()? onSharedBrainChanged;

  CloudexAiCore({
    AiProviderRegistry? registry,
    AiCredentialVault? vault,
    AiUsageTracker? usageTracker,
    AiSharedBrain? sharedBrain,
    http.Client? httpClient,
    this.maxFallbackAttempts = 6,
  })  : registry = registry ?? AiProviderRegistry(),
        vault = vault ?? AiCredentialVault(),
        usageTracker = usageTracker ?? AiUsageTracker(),
        sharedBrain = sharedBrain ?? AiSharedBrain(),
        _httpClient = httpClient ?? http.Client() {
    router = AiModelRouter(
      registry: this.registry,
      vault: this.vault,
      usageTracker: this.usageTracker,
      sharedBrain: this.sharedBrain,
    );
  }

  /// Core execution pipeline with Adaptive Learning observation, Shared AI Brain
  /// memory injection, cross-provider token-saving cache, intelligent routing,
  /// key rotation, transient retry with backoff, authorized provider/model fallback,
  /// failure classification, and usage tracking.
  Future<AiResponse> execute(AiRequest request) async {
    final config = vault.budgetConfig;

    // 0. Adaptive Learning Observation (zero extra tokens: learns language, style, topics & facts)
    if (sharedBrain.observeInteraction(
      prompt: request.prompt,
      productId: request.productId,
      taskType: request.taskType,
    )) {
      onSharedBrainChanged?.call();
    }

    // 0b. Direct match for explicitly taught corrections (0ms, 0 tokens, zero echo risk)
    final taughtHit = sharedBrain.lookupExactTaughtCorrection(request);
    if (taughtHit != null) {
      return taughtHit;
    }

    // 1. Shared AI Brain Memory & Adaptive Persona Injection (shared across ALL Cloud & Local AIs)
    final isLocalTarget = config.localOnlyPrivacy ||
        request.localOnlyPrivacy ||
        request.preferredProviderId == 'local_on_device';
    AiRequest effectiveRequest = request;
    if (config.enableSharedMemory) {
      final memoryBlock = sharedBrain.buildRelevantContext(
        request.prompt,
        isLocalCompact: isLocalTarget,
      );
      if (memoryBlock.isNotEmpty) {
        final mergedSystem = (request.systemPrompt ?? '').trim().isEmpty
            ? memoryBlock
            : '${request.systemPrompt!.trim()}\n\n$memoryBlock';
        effectiveRequest = AiRequest(
          requestId: request.requestId,
          productId: request.productId,
          taskId: request.taskId,
          taskType: request.taskType,
          prompt: request.prompt,
          systemPrompt: mergedSystem,
          conversationHistory: request.conversationHistory,
          attachments: request.attachments,
          localImagePath: request.localImagePath,
          requiredModalities: request.requiredModalities,
          requireStructuredOutput: request.requireStructuredOutput,
          requireToolCalling: request.requireToolCalling,
          preferredQuality: request.preferredQuality,
          maxOutputTokens: request.maxOutputTokens,
          temperature: request.temperature,
          preferredProviderId: request.preferredProviderId,
          preferredModelId: request.preferredModelId,
          allowedProviderIds: request.allowedProviderIds,
          allowPaidProviders: request.allowPaidProviders,
          allowFallback: request.allowFallback,
          localOnlyPrivacy: request.localOnlyPrivacy,
          bypassCache: request.bypassCache,
          maxRequestBudgetUsd: request.maxRequestBudgetUsd,
        );
      }
    }

    // 2. Cross-Provider Token-Saving Response Cache (0 tokens, 0ms instant reply)
    if (config.enableSharedResponseCache && !effectiveRequest.bypassCache) {
      final cached = sharedBrain.lookupCache(
        request,
        effectiveSystemPrompt: effectiveRequest.systemPrompt,
      );
      if (cached != null) {
        onSharedBrainChanged?.call();
        return cached;
      }
    }

    final localOnly = config.localOnlyPrivacy || effectiveRequest.localOnlyPrivacy;
    final gatewayCandidates = <AiRouteCandidate>[];

    if (!localOnly &&
        config.connectionMode == AiConnectionMode.hostedGateway) {
      final allowCf = effectiveRequest.allowedProviderIds == null ||
          effectiveRequest.allowedProviderIds!.isEmpty ||
          effectiveRequest.allowedProviderIds!.contains('cloudflare_ai');
      final cfAdapter = allowCf ? registry.getAdapter('cloudflare_ai') : null;
      if (cfAdapter != null && cfAdapter.models.isNotEmpty) {
        final neededMods = AiModelRouter.inferredModalities(effectiveRequest);
        final capable = cfAdapter.models
            .where((m) => neededMods.every(m.supportedModalities.contains))
            .toList();
        if (capable.isNotEmpty) {
          final selectedModel = capable.firstWhere(
            (m) => m.modelId == effectiveRequest.preferredModelId,
            orElse: () => capable.first,
          );
          gatewayCandidates.add(
            AiRouteCandidate(
              model: selectedModel,
              credential: AiProviderCredential(
                id: 'hosted_gateway_crp',
                providerId: 'cloudflare_ai',
                label: 'CloudeX Hosted AI Gateway',
                apiKey: 'crp_pool:hosted_gateway',
                isPrimary: true,
                isEnabled: true,
                status: AiCredentialStatus.valid,
                createdAt: DateTime.now(),
              ),
              score: 999.0,
              reason: 'Routed via CloudeX Hosted AI Gateway (CRP Workers AI Pool)',
            ),
          );
        }
      }
    } else if (!localOnly &&
        config.connectionMode == AiConnectionMode.selfHostedGateway) {
      final gwUrl = (config.gatewayBaseUrl ?? '').trim();
      if (gwUrl.isEmpty) {
        throw const AiCoreException(
          AiFailureKind.unauthorized,
          'Self-Hosted AI Gateway URL is not configured. Open AI Core Settings -> Connection Mode to enter your gateway URL.',
        );
      }
      final customAdapter = registry.getAdapter('custom');
      if (customAdapter != null && customAdapter.models.isNotEmpty) {
        final gwModel = AiModelSpec(
          modelId: effectiveRequest.preferredModelId?.trim().isNotEmpty == true
              ? effectiveRequest.preferredModelId!.trim()
              : 'gpt-4o-mini',
          providerId: 'custom',
          displayName: 'Self-Hosted Gateway',
          contextWindow: 128000,
          maxOutputTokens: 4096,
          supportedModalities: const {
            AiModality.text,
            AiModality.image,
            AiModality.structuredJson,
          },
          supportsStructuredOutput: true,
          qualityTier: AiQualityTier.balanced,
          isFreeTier: true,
        );
        gatewayCandidates.add(
          AiRouteCandidate(
            model: gwModel,
            credential: AiProviderCredential(
              id: 'self_hosted_gateway',
              providerId: 'custom',
              label: 'Self-Hosted AI Gateway',
              apiKey: (config.gatewayAuthToken ?? '').trim().isNotEmpty
                  ? config.gatewayAuthToken!.trim()
                  : 'self-hosted',
              customEndpoint: gwUrl,
              isPrimary: true,
              isEnabled: true,
              status: AiCredentialStatus.valid,
              createdAt: DateTime.now(),
            ),
            score: 999.0,
            reason: 'Routed via Self-Hosted AI Gateway ($gwUrl)',
          ),
        );
      }
    }

    final planned = router.planRoutes(effectiveRequest);
    final candidates = <AiRouteCandidate>[
      ...gatewayCandidates,
      if (config.connectionMode != AiConnectionMode.selfHostedGateway) ...planned,
    ];

    if (candidates.isEmpty) {
      final hasAnyCreds = vault.allCredentials.any((c) => c.isUsable);
      throw AiCoreException(
        hasAnyCreds
            ? AiFailureKind.capabilityMismatch
            : AiFailureKind.unauthorized,
        hasAnyCreds
            ? 'No authorized AI model satisfies the task requirements, budget, or privacy constraints.'
            : 'No active AI provider API keys configured in CloudeX AI Core.',
      );
    }

    final attempts = effectiveRequest.allowFallback
        ? candidates.take(maxFallbackAttempts).toList()
        : [candidates.first];
    final trace = <AiFallbackStep>[];
    final triedCredIds = <String>{};

    for (final candidate in attempts) {
      final attemptKey = '${candidate.model.providerId}:${candidate.model.modelId}:${candidate.credential.id}';
      if (!triedCredIds.add(attemptKey)) continue;

      final adapter = registry.getAdapter(candidate.model.providerId);
      if (adapter == null) continue;

      final sw = Stopwatch()..start();
      try {
        final result = await () async {
          try {
            return await adapter.execute(
              request: effectiveRequest,
              model: candidate.model,
              credential: candidate.credential,
              client: _httpClient,
            );
          } catch (firstErr) {
            final isTransient = firstErr is TimeoutException ||
                (firstErr is AiCoreException &&
                    (firstErr.kind == AiFailureKind.network ||
                        firstErr.kind == AiFailureKind.timeout));
            if (!isTransient) rethrow;
            await Future.delayed(const Duration(milliseconds: 700));
            return await adapter.execute(
              request: effectiveRequest,
              model: candidate.model,
              credential: candidate.credential,
              client: _httpClient,
            );
          }
        }();
        sw.stop();

        vault.markSuccess(candidate.credential.id);
        if (result.quotaSnapshot != null) {
          usageTracker.recordQuota(result.quotaSnapshot!);
        }
        registry.recordHealth(AiProviderHealth(
          providerId: candidate.model.providerId,
          healthy: true,
          latencyMs: sw.elapsedMilliseconds,
          statusMessage: 'Operational',
          checkedAt: DateTime.now(),
        ));

        final estCost = candidate.model
            .estimateCostUsd(result.inputTokens, result.outputTokens);

        usageTracker.record(AiUsageRecord(
          requestId: effectiveRequest.requestId,
          timestamp: DateTime.now(),
          productId: effectiveRequest.productId,
          providerId: candidate.model.providerId,
          modelId: candidate.model.modelId,
          taskType: effectiveRequest.taskType.name,
          inputTokens: result.inputTokens,
          outputTokens: result.outputTokens,
          estimatedCostUsd: estCost,
          providerReportedCostUsd: result.providerReportedCostUsd,
          success: true,
          latencyMs: sw.elapsedMilliseconds,
        ));

        final aiResponse = AiResponse(
          requestId: effectiveRequest.requestId,
          productId: effectiveRequest.productId,
          taskId: effectiveRequest.taskId,
          providerId: candidate.model.providerId,
          modelId: candidate.model.modelId,
          text: result.text,
          structuredData: result.structuredData,
          inputTokens: result.inputTokens,
          outputTokens: result.outputTokens,
          estimatedCostUsd: estCost,
          providerReportedCostUsd: result.providerReportedCostUsd,
          latencyMs: sw.elapsedMilliseconds,
          routingReason: candidate.reason,
          fallbackTrace: List.unmodifiable(trace),
        );

        if (config.enableSharedResponseCache) {
          sharedBrain.storeCache(
            request,
            aiResponse,
            effectiveSystemPrompt: effectiveRequest.systemPrompt,
          );
          onSharedBrainChanged?.call();
        }

        return aiResponse;
      } catch (e) {
        sw.stop();
        final kind = e is AiCoreException
            ? e.kind
            : (e is TimeoutException
                ? AiFailureKind.timeout
                : AiFailureKind.network);
        final safeMsg = AiEndpointSecurity.redactSecrets(e.toString());

        if (kind == AiFailureKind.rateLimited) {
          vault.markRateLimited(candidate.credential.id);
        } else if (kind == AiFailureKind.unauthorized) {
          vault.markFailure(candidate.credential.id, invalidAuth: true);
        } else {
          vault.markFailure(candidate.credential.id);
        }

        registry.recordHealth(AiProviderHealth(
          providerId: candidate.model.providerId,
          healthy: false,
          latencyMs: sw.elapsedMilliseconds,
          statusMessage: kind.name,
          checkedAt: DateTime.now(),
        ));

        usageTracker.record(AiUsageRecord(
          requestId: request.requestId,
          timestamp: DateTime.now(),
          productId: request.productId,
          providerId: candidate.model.providerId,
          modelId: candidate.model.modelId,
          taskType: request.taskType.name,
          inputTokens: 0,
          outputTokens: 0,
          estimatedCostUsd: 0.0,
          success: false,
          rateLimited: kind == AiFailureKind.rateLimited,
          latencyMs: sw.elapsedMilliseconds,
        ));

        trace.add(AiFallbackStep(
          providerId: candidate.model.providerId,
          modelId: candidate.model.modelId,
          credentialId: candidate.credential.id,
          failureKind: kind,
          reason: safeMsg,
        ));

        // Do not retry SSRF blocks
        if (kind == AiFailureKind.ssrfBlocked) {
          throw AiCoreException(kind, safeMsg, fallbackTrace: trace);
        }
      }
    }

    throw AiCoreException(
      trace.isNotEmpty ? trace.last.failureKind : AiFailureKind.providerError,
      'All authorized AI routes failed (${trace.length} attempt(s)).',
      fallbackTrace: trace,
    );
  }

  // ---------------------------------------------------------------------------
  // High-Level Shared Ecosystem SDK Methods
  // ---------------------------------------------------------------------------

  Future<AiResponse> generateText({
    required String productId,
    required String taskId,
    required String prompt,
    String? systemPrompt,
    String? preferredProviderId,
    String? preferredModelId,
    double temperature = 0.4,
    int maxOutputTokens = 1024,
  }) =>
      execute(AiRequest(
        productId: productId,
        taskId: taskId,
        taskType: AiTaskType.generateText,
        prompt: prompt,
        systemPrompt: systemPrompt,
        preferredProviderId: preferredProviderId,
        preferredModelId: preferredModelId,
        temperature: temperature,
        maxOutputTokens: maxOutputTokens,
      ));

  Future<AiResponse> summarize({
    required String productId,
    required String taskId,
    required String content,
    String? instruction,
  }) =>
      execute(AiRequest(
        productId: productId,
        taskId: taskId,
        taskType: AiTaskType.summarize,
        systemPrompt: instruction ??
            'Provide a concise, accurate summary preserving key facts.',
        prompt: content,
        preferredQuality: AiQualityTier.efficient,
        temperature: 0.2,
      ));

  Future<AiResponse> classify({
    required String productId,
    required String taskId,
    required String text,
    required List<String> labels,
  }) =>
      execute(AiRequest(
        productId: productId,
        taskId: taskId,
        taskType: AiTaskType.classify,
        systemPrompt:
            'Classify the input strictly into one of these labels: ${labels.join(", ")}. Return JSON {"label": "...", "confidence": 0.0, "reason": "..."}.',
        prompt: text,
        requireStructuredOutput: true,
        preferredQuality: AiQualityTier.efficient,
        temperature: 0.1,
      ));

  Future<AiResponse> reason({
    required String productId,
    required String taskId,
    required String prompt,
    String? systemPrompt,
  }) =>
      execute(AiRequest(
        productId: productId,
        taskId: taskId,
        taskType: AiTaskType.reason,
        prompt: prompt,
        systemPrompt: systemPrompt,
        preferredQuality: AiQualityTier.reasoning,
        maxOutputTokens: 2048,
        temperature: 0.2,
      ));

  Future<AiResponse> analyzeImage({
    required String productId,
    required String taskId,
    required String prompt,
    required AiAttachment image,
  }) =>
      execute(AiRequest(
        productId: productId,
        taskId: taskId,
        taskType: AiTaskType.analyzeImage,
        prompt: prompt,
        attachments: [image],
        requiredModalities: const {AiModality.text, AiModality.image},
      ));

  Future<AiResponse> analyzeDocument({
    required String productId,
    required String taskId,
    required String prompt,
    required AiAttachment document,
  }) =>
      execute(AiRequest(
        productId: productId,
        taskId: taskId,
        taskType: AiTaskType.analyzeDocument,
        prompt: prompt,
        attachments: [document],
        requiredModalities: const {AiModality.text, AiModality.document},
      ));

  Future<AiResponse> generateStructuredData({
    required String productId,
    required String taskId,
    required String prompt,
    required String schemaHint,
    AiQualityTier? quality,
  }) =>
      execute(AiRequest(
        productId: productId,
        taskId: taskId,
        taskType: AiTaskType.generateStructuredData,
        systemPrompt:
            'Return ONLY valid JSON matching this schema: $schemaHint. Do not wrap in commentary.',
        prompt: prompt,
        requireStructuredOutput: true,
        preferredQuality: quality ?? AiQualityTier.balanced,
        maxOutputTokens: 2048,
        temperature: 0.2,
      ));

  Future<AiResponse> generateQuiz({
    required String productId,
    required String taskId,
    required String topicOrMaterial,
    int questionCount = 5,
  }) =>
      generateStructuredData(
        productId: productId,
        taskId: taskId,
        prompt:
            'Generate $questionCount high-quality quiz questions from this material:\n$topicOrMaterial',
        schemaHint:
            '{"questions": [{"question": "string", "options": ["string"], "answerIndex": 0, "explanation": "string"}]}',
        quality: AiQualityTier.balanced,
      );

  Future<List<AiResponse>> executeWorkflow({
    required String productId,
    required String workflowId,
    required List<AiRequest> steps,
  }) async {
    final results = <AiResponse>[];
    for (final step in steps) {
      final res = await execute(step);
      results.add(res);
    }
    return results;
  }

  Future<bool> validateAndUpdateCredential(String credentialId) async {
    final cred = vault.allCredentials
        .where((c) => c.id == credentialId)
        .firstOrNull;
    if (cred == null) return false;
    final adapter = registry.getAdapter(cred.providerId);
    if (adapter == null) return false;
    final ok = await adapter.validateCredential(cred, client: _httpClient);
    vault.markValidationResult(credentialId, ok);
    if (ok) {
      await fetchQuotaForCredential(credentialId);
    }
    return ok;
  }

  Future<AiQuotaSnapshot?> fetchQuotaForCredential(String credentialId) async {
    final cred = vault.allCredentials
        .where((c) => c.id == credentialId)
        .firstOrNull;
    if (cred == null) return null;
    final adapter = registry.getAdapter(cred.providerId);
    if (adapter == null) return null;
    try {
      final snap = await adapter.fetchQuota(cred, client: _httpClient);
      if (snap != null) {
        usageTracker.recordQuota(snap);
      }
      return snap;
    } catch (_) {
      return null;
    }
  }
}
