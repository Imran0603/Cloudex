import '../models/ai_models.dart';

class AiUsageSummary {
  final int totalRequests;
  final int successfulRequests;
  final int failedRequests;
  final int rateLimitEvents;
  final int totalInputTokens;
  final int totalOutputTokens;
  final double totalEstimatedCostUsd;
  final double totalProviderReportedCostUsd;
  final double currentMonthEstimatedCostUsd;
  final Map<String, int> requestsByProvider;
  final Map<String, int> requestsByModel;
  final Map<String, int> requestsByProduct;
  final bool budgetAlertTriggered;

  const AiUsageSummary({
    required this.totalRequests,
    required this.successfulRequests,
    required this.failedRequests,
    required this.rateLimitEvents,
    required this.totalInputTokens,
    required this.totalOutputTokens,
    required this.totalEstimatedCostUsd,
    required this.totalProviderReportedCostUsd,
    required this.currentMonthEstimatedCostUsd,
    required this.requestsByProvider,
    required this.requestsByModel,
    required this.requestsByProduct,
    required this.budgetAlertTriggered,
  });
}

/// Centralized Usage & Cost Tracker.
/// Clearly separates estimated costs from provider-reported billing figures.
class AiUsageTracker {
  final List<AiUsageRecord> _records = [];
  final Map<String, AiQuotaSnapshot> _quotasByCredential = {};

  List<AiUsageRecord> get records => List.unmodifiable(_records);
  Map<String, AiQuotaSnapshot> get allQuotas =>
      Map.unmodifiable(_quotasByCredential);

  void recordQuota(AiQuotaSnapshot snapshot) {
    _quotasByCredential[snapshot.credentialId] = snapshot;
  }

  AiQuotaSnapshot? quotaForCredential(String credentialId) =>
      _quotasByCredential[credentialId];

  int tokensUsedForProvider(String providerId) {
    int total = 0;
    for (final r in _records) {
      if (r.providerId == providerId) {
        total += r.inputTokens + r.outputTokens;
      }
    }
    return total;
  }

  Map<String, dynamic> quotasToJsonMap() => {
        for (final e in _quotasByCredential.entries) e.key: e.value.toJson(),
      };

  void loadQuotasFromJsonMap(Map<String, dynamic> map) {
    _quotasByCredential.clear();
    for (final entry in map.entries) {
      if (entry.value is Map<String, dynamic>) {
        _quotasByCredential[entry.key] =
            AiQuotaSnapshot.fromJson(entry.value as Map<String, dynamic>);
      }
    }
  }

  void record(AiUsageRecord rec) {
    _records.insert(0, rec);
    if (_records.length > 2000) {
      _records.removeRange(2000, _records.length);
    }
  }

  double get currentMonthEstimatedCostUsd {
    final now = DateTime.now();
    double sum = 0.0;
    for (final r in _records) {
      if (r.timestamp.year == now.year && r.timestamp.month == now.month) {
        sum += r.providerReportedCostUsd ?? r.estimatedCostUsd;
      }
    }
    return sum;
  }

  AiUsageSummary summarize(AiBudgetConfig budget) {
    int ok = 0;
    int fail = 0;
    int rl = 0;
    int inTok = 0;
    int outTok = 0;
    double estCost = 0.0;
    double repCost = 0.0;
    final byProv = <String, int>{};
    final byModel = <String, int>{};
    final byProd = <String, int>{};

    for (final r in _records) {
      if (r.success) {
        ok++;
      } else {
        fail++;
      }
      if (r.rateLimited) rl++;
      inTok += r.inputTokens;
      outTok += r.outputTokens;
      estCost += r.estimatedCostUsd;
      repCost += r.providerReportedCostUsd ?? 0.0;
      byProv[r.providerId] = (byProv[r.providerId] ?? 0) + 1;
      byModel[r.modelId] = (byModel[r.modelId] ?? 0) + 1;
      byProd[r.productId] = (byProd[r.productId] ?? 0) + 1;
    }

    final monthCost = currentMonthEstimatedCostUsd;
    final alert = budget.monthlyBudgetLimitUsd > 0 &&
        monthCost >= (budget.monthlyBudgetLimitUsd * budget.alertThresholdRatio);

    return AiUsageSummary(
      totalRequests: _records.length,
      successfulRequests: ok,
      failedRequests: fail,
      rateLimitEvents: rl,
      totalInputTokens: inTok,
      totalOutputTokens: outTok,
      totalEstimatedCostUsd: estCost,
      totalProviderReportedCostUsd: repCost,
      currentMonthEstimatedCostUsd: monthCost,
      requestsByProvider: byProv,
      requestsByModel: byModel,
      requestsByProduct: byProd,
      budgetAlertTriggered: alert,
    );
  }

  List<Map<String, dynamic>> toJsonList() =>
      _records.take(500).map((r) => r.toJson()).toList();

  void loadFromJsonList(List<dynamic> list) {
    _records
      ..clear()
      ..addAll(list
          .whereType<Map<String, dynamic>>()
          .map(AiUsageRecord.fromJson));
  }
}
