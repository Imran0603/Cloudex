import '../memory/ai_shared_brain.dart';
import '../models/ai_models.dart';
import '../registry/ai_registry.dart';
import '../usage/ai_usage_tracker.dart';
import '../vault/ai_credential_vault.dart';

class AiRouteCandidate {
  final AiModelSpec model;
  final AiProviderCredential credential;
  final double score;
  final String reason;

  const AiRouteCandidate({
    required this.model,
    required this.credential,
    required this.score,
    required this.reason,
  });
}

/// Centralized Intelligent AI Model Router.
/// Selects and orders authorized (provider, model, credential) candidates based on:
/// task type, capabilities, modalities, context window, quality tier, health,
/// cooldown/rate limits, monthly budget, user preferences, adaptive feedback scores,
/// and privacy constraints.
class AiModelRouter {
  final AiProviderRegistry registry;
  final AiCredentialVault vault;
  final AiUsageTracker usageTracker;
  final AiSharedBrain? sharedBrain;

  const AiModelRouter({
    required this.registry,
    required this.vault,
    required this.usageTracker,
    this.sharedBrain,
  });

  static AiQualityTier desiredTierForTask(AiTaskType taskType) {
    switch (taskType) {
      case AiTaskType.summarize:
      case AiTaskType.classify:
        return AiQualityTier.efficient;
      case AiTaskType.reason:
      case AiTaskType.codeAnalysis:
      case AiTaskType.executeWorkflow:
        return AiQualityTier.reasoning;
      case AiTaskType.generateText:
      case AiTaskType.analyzeImage:
      case AiTaskType.analyzeDocument:
      case AiTaskType.generateStructuredData:
      case AiTaskType.generateQuiz:
        return AiQualityTier.balanced;
    }
  }

  static Set<AiModality> inferredModalities(AiRequest req) {
    final mods = <AiModality>{...req.requiredModalities};
    if (req.taskType == AiTaskType.analyzeImage ||
        req.attachments.any((a) => a.mimeType.startsWith('image/'))) {
      mods.add(AiModality.image);
    }
    if (req.taskType == AiTaskType.analyzeDocument ||
        req.attachments.any((a) => a.mimeType.contains('pdf'))) {
      mods.add(AiModality.document);
    }
    if (req.requireStructuredOutput ||
        req.taskType == AiTaskType.generateStructuredData ||
        req.taskType == AiTaskType.generateQuiz) {
      mods.add(AiModality.structuredJson);
    }
    return mods;
  }

  List<AiRouteCandidate> planRoutes(AiRequest req) {
    final config = vault.budgetConfig;
    final allowPaid = config.allowPaidProviders && req.allowPaidProviders;
    final localOnly = config.localOnlyPrivacy || req.localOnlyPrivacy;
    final desiredTier = req.preferredQuality ?? desiredTierForTask(req.taskType);
    final modalities = inferredModalities(req);
    final needStructured = req.requireStructuredOutput ||
        req.taskType == AiTaskType.generateStructuredData ||
        req.taskType == AiTaskType.generateQuiz;

    final capableModels = registry.findCapableModels(
      requiredModalities: modalities,
      minContextWindow: localOnly
          ? req.estimatedInputTokens.clamp(128, 3500)
          : req.estimatedInputTokens + req.maxOutputTokens,
      minOutputTokens: localOnly
          ? req.maxOutputTokens.clamp(64, 1024)
          : req.maxOutputTokens.clamp(64, 4096),
      requireStructuredOutput: needStructured,
      requireToolCalling: req.requireToolCalling,
    );

    final candidates = <AiRouteCandidate>[];
    final currentMonthlySpend = usageTracker.currentMonthEstimatedCostUsd;
    final remainingBudget =
        (config.monthlyBudgetLimitUsd - currentMonthlySpend).clamp(0.0, 1e9);

    for (final model in capableModels) {
      final adapter = registry.getAdapter(model.providerId);
      if (adapter == null) continue;
      if (localOnly && !adapter.isLocalProvider) continue;
      if (req.allowedProviderIds != null &&
          req.allowedProviderIds!.isNotEmpty &&
          !req.allowedProviderIds!.contains(model.providerId)) {
        continue;
      }
      if (!allowPaid && model.isPaid) continue;

      final estCost =
          model.estimateCostUsd(req.estimatedInputTokens, req.maxOutputTokens);
      if (model.isPaid && config.monthlyBudgetLimitUsd > 0 && estCost > remainingBudget) {
        continue;
      }
      if (req.maxRequestBudgetUsd != null && estCost > req.maxRequestBudgetUsd!) {
        continue;
      }

      final creds = vault.usableCredentialsForProvider(model.providerId);
      if (creds.isEmpty) continue;

      final health = registry.getHealth(model.providerId);
      if (health != null && !health.healthy) {
        // Demote unhealthy providers rather than dropping completely if fallback is needed
      }

      for (final cred in creds) {
        double score = 100.0;
        final reasons = <String>[];

        if (req.preferredModelId != null &&
            req.preferredModelId == model.modelId) {
          score += 120.0;
          reasons.add('explicit model preference');
        }
        if (cred.preferredModelId != null &&
            cred.preferredModelId == model.modelId) {
          score += 45.0;
          reasons.add('credential preferred model');
        }
        if (req.preferredProviderId != null &&
            req.preferredProviderId == model.providerId) {
          score += 80.0;
          reasons.add('request provider preference');
        } else if (config.defaultProviderId != null &&
            config.defaultProviderId == model.providerId) {
          score += 35.0;
          reasons.add('account default provider');
        }

        // Quality tier alignment
        if (model.qualityTier == desiredTier) {
          score += 40.0;
          reasons.add('${desiredTier.name} tier match for ${req.taskType.name}');
        } else if (desiredTier == AiQualityTier.efficient &&
            model.qualityTier == AiQualityTier.reasoning) {
          score -= 18.0;
        } else if (desiredTier == AiQualityTier.reasoning &&
            model.qualityTier == AiQualityTier.efficient) {
          score -= 22.0;
        }

        // Primary key & validation status
        if (cred.isPrimary) score += 20.0;
        if (cred.status == AiCredentialStatus.valid) score += 12.0;
        score -= cred.consecutiveFailures * 18.0;

        // Cost efficiency & free tier bonus
        if (model.isFreeTier) {
          score += 16.0;
          reasons.add('free/local tier');
        } else {
          score -= (estCost * 120.0).clamp(0.0, 25.0);
        }

        // Task-specialty matching (coding, reasoning, structured JSON, fast summary, vision)
        if (config.autoRouteByTaskSpecialty) {
          final specialty = _specialtyBonus(req, model);
          if (specialty.bonus != 0) {
            score += specialty.bonus;
            if (specialty.reason != null) reasons.add(specialty.reason!);
          }
        }

        // Adaptive learning feedback adjustment (👍 boosts, 👎 demotes per user)
        final adaptiveAdj = sharedBrain?.behaviorProfile
                .modelScoreAdjustment(model.providerId, model.modelId) ??
            0.0;
        if (adaptiveAdj != 0) {
          score += adaptiveAdj;
          reasons.add(
            adaptiveAdj > 0
                ? 'user-preferred model (+${adaptiveAdj.toStringAsFixed(0)})'
                : 'user-demoted model (${adaptiveAdj.toStringAsFixed(0)})',
          );
        }

        // Health penalty
        if (health != null && !health.healthy) {
          score -= 45.0;
        }

        candidates.add(AiRouteCandidate(
          model: model,
          credential: cred,
          score: score,
          reason: reasons.isEmpty
              ? 'Auto-selected ${model.displayName} for ${req.taskType.name}'
              : 'Auto-selected ${model.displayName} (${reasons.join(", ")})',
        ));
      }
    }

    candidates.sort((a, b) => b.score.compareTo(a.score));
    return candidates;
  }

  ({double bonus, String? reason}) _specialtyBonus(
    AiRequest req,
    AiModelSpec model,
  ) {
    final mid = model.modelId.toLowerCase();
    final promptLower = '${req.systemPrompt ?? ''} ${req.prompt}'.toLowerCase();

    final isCoding = req.taskType == AiTaskType.codeAnalysis ||
        RegExp(r'\b(code|coding|bug|debug|flutter|dart|python|javascript|kotlin|sql|html|css|refactor|compile|stacktrace|function)\b')
            .hasMatch(promptLower);

    final isReasoning = req.taskType == AiTaskType.reason ||
        req.taskType == AiTaskType.executeWorkflow ||
        RegExp(r'\b(math|matematik|logic|logik|prove|analyze|analisis|plan my day|risk|strategy|compare)\b')
            .hasMatch(promptLower);

    final isStructured = req.requireStructuredOutput ||
        req.taskType == AiTaskType.generateStructuredData ||
        req.taskType == AiTaskType.generateQuiz;

    final isFastLight = req.taskType == AiTaskType.summarize ||
        req.taskType == AiTaskType.classify;

    if (isCoding) {
      if (mid.contains('claude') ||
          mid.contains('coder') ||
          mid.contains('gpt-4o') ||
          mid.contains('gemini-2.5-pro') ||
          mid.contains('llama-3.3-70b')) {
        return (bonus: 34.0, reason: 'coding specialty match');
      }
    }

    if (isReasoning) {
      if (mid.contains('deepseek-r1') ||
          mid.contains('gemini-2.5-pro') ||
          mid.contains('claude') ||
          mid.contains('o3') ||
          mid.contains('llama-3.3-70b') ||
          model.qualityTier == AiQualityTier.reasoning) {
        return (bonus: 32.0, reason: 'reasoning specialty match');
      }
    }

    if (isStructured) {
      if (model.supportsStructuredOutput &&
          (mid.contains('gemini-2.5-flash') ||
              mid.contains('gpt-4o-mini') ||
              mid.contains('qwen') ||
              mid.contains('llama-3.3-70b'))) {
        return (bonus: 24.0, reason: 'structured JSON specialty');
      }
    }

    if (isFastLight) {
      if (model.providerId == 'groq' ||
          mid.contains('flash') ||
          mid.contains('8b') ||
          mid.contains('mini')) {
        return (bonus: 22.0, reason: 'fast summary specialty');
      }
    }

    return (bonus: 0.0, reason: null);
  }
}
