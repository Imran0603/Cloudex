import '../models/ai_models.dart';
import '../providers/ai_provider_adapter.dart';
import '../providers/builtin_adapters.dart';

/// Centralized Provider, Model, and Capability Registry.
/// Registering a new provider here makes it immediately available to every
/// CloudeX product (Cloud, Cloudearn, Cloudhat, Task) with zero duplicated code.
class AiProviderRegistry {
  final Map<String, AiProviderAdapter> _adapters = {};
  final Map<String, AiProviderHealth> _healthCache = {};

  AiProviderRegistry({bool registerBuiltins = true}) {
    if (registerBuiltins) {
      registerAdapter(GoogleGeminiAdapter());
      registerAdapter(CloudflareWorkersAiAdapter());
      registerAdapter(LocalOnDeviceAiAdapter());
      registerAdapter(OpenAiAdapter());
      registerAdapter(AnthropicAdapter());
      registerAdapter(GroqAdapter());
      registerAdapter(OpenRouterAdapter());
      registerAdapter(OllamaAdapter());
      registerAdapter(CustomOpenAiCompatibleAdapter());
    }
  }

  void registerAdapter(AiProviderAdapter adapter) {
    _adapters[adapter.providerId] = adapter;
  }

  void unregisterAdapter(String providerId) {
    _adapters.remove(providerId);
    _healthCache.remove(providerId);
  }

  AiProviderAdapter? getAdapter(String providerId) => _adapters[providerId];

  List<AiProviderAdapter> get allProviders =>
      List.unmodifiable(_adapters.values);

  List<AiModelSpec> get allModels => List.unmodifiable([
        for (final p in _adapters.values) ...p.models,
      ]);

  List<AiModelSpec> modelsForProvider(String providerId) =>
      List.unmodifiable(_adapters[providerId]?.models ?? const []);

  /// Capability Registry query: returns only models verified to satisfy
  /// every required modality, structured output, tool calling, and token limit.
  List<AiModelSpec> findCapableModels({
    required Set<AiModality> requiredModalities,
    required int minContextWindow,
    required int minOutputTokens,
    bool requireStructuredOutput = false,
    bool requireToolCalling = false,
  }) {
    return allModels.where((m) {
      if (m.contextWindow < minContextWindow) return false;
      if (m.maxOutputTokens < minOutputTokens) return false;
      if (requireStructuredOutput && !m.supportsStructuredOutput) return false;
      if (requireToolCalling && !m.supportsToolCalling) return false;
      for (final mod in requiredModalities) {
        if (!m.supportedModalities.contains(mod)) return false;
      }
      return true;
    }).toList(growable: false);
  }

  void recordHealth(AiProviderHealth health) {
    _healthCache[health.providerId] = health;
  }

  AiProviderHealth? getHealth(String providerId) => _healthCache[providerId];
}
