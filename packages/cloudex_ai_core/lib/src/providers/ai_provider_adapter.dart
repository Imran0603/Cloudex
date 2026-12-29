import 'package:http/http.dart' as http;
import '../models/ai_models.dart';

class AiAdapterCallResult {
  final String text;
  final Map<String, dynamic>? structuredData;
  final int inputTokens;
  final int outputTokens;
  final double? providerReportedCostUsd;
  final AiQuotaSnapshot? quotaSnapshot;

  const AiAdapterCallResult({
    required this.text,
    this.structuredData,
    required this.inputTokens,
    required this.outputTokens,
    this.providerReportedCostUsd,
    this.quotaSnapshot,
  });
}

class AiProviderHealth {
  final String providerId;
  final bool healthy;
  final int? latencyMs;
  final String statusMessage;
  final DateTime checkedAt;

  const AiProviderHealth({
    required this.providerId,
    required this.healthy,
    this.latencyMs,
    required this.statusMessage,
    required this.checkedAt,
  });
}

/// Standardized adapter contract.
/// Adding a new AI provider to the entire CloudeX ecosystem requires ONLY
/// implementing this interface and registering it in [AiProviderRegistry].
abstract class AiProviderAdapter {
  String get providerId;
  String get providerName;
  String get authMethod; // api_key | bearer_token | local_none
  bool get isLocalProvider => false;
  bool get requiresCustomEndpoint => false;
  String get defaultEndpoint;

  List<AiModelSpec> get models;

  Future<bool> validateCredential(
    AiProviderCredential credential, {
    http.Client? client,
  });

  Future<AiAdapterCallResult> execute({
    required AiRequest request,
    required AiModelSpec model,
    required AiProviderCredential credential,
    required http.Client client,
  });

  /// Probes live token limits, rate limits, or credit balance from the provider.
  Future<AiQuotaSnapshot?> fetchQuota(
    AiProviderCredential credential, {
    http.Client? client,
  }) async =>
      null;

  Future<AiProviderHealth> checkHealth(
    AiProviderCredential? credential, {
    http.Client? client,
  }) async {
    final sw = Stopwatch()..start();
    if (credential == null) {
      return AiProviderHealth(
        providerId: providerId,
        healthy: false,
        statusMessage: 'No active credential configured',
        checkedAt: DateTime.now(),
      );
    }
    try {
      final ok = await validateCredential(credential, client: client);
      sw.stop();
      return AiProviderHealth(
        providerId: providerId,
        healthy: ok,
        latencyMs: sw.elapsedMilliseconds,
        statusMessage: ok ? 'Operational' : 'Authentication or reachability failed',
        checkedAt: DateTime.now(),
      );
    } catch (e) {
      sw.stop();
      return AiProviderHealth(
        providerId: providerId,
        healthy: false,
        latencyMs: sw.elapsedMilliseconds,
        statusMessage: 'Health check error',
        checkedAt: DateTime.now(),
      );
    }
  }
}
