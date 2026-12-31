import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../models/crp_models.dart';
import 'account_service.dart';
import 'backend_gateway_service.dart';
import 'cloudex_ai_hub.dart';

class CrpService extends ChangeNotifier {
  CrpService({http.Client? client})
      : _client = client ?? http.Client(),
        _ownsClient = client == null;

  static final CrpService instance = CrpService();

  final http.Client _client;
  final bool _ownsClient;

  bool _loading = false;
  String? _error;
  bool _workerDeployed = true;
  int _maxCloudflareAccounts = 10;

  List<CrpProvider> _providers = const [];
  List<CrpContainerImage> _images = const [];
  List<CrpContainer> _containers = const [];
  List<CrpJob> _jobs = const [];
  List<CrpQuota> _quotas = const [];
  List<CrpAuditEntry> _auditLogs = const [];
  Map<String, dynamic> _containersPolicy = const {};
  Map<String, dynamic> _clusterSummary = const {};

  bool get isLoading => _loading;
  String? get errorMessage => _error;
  bool get isWorkerDeployed => _workerDeployed;
  int get maxCloudflareAccounts => _maxCloudflareAccounts;
  List<CrpProvider> get providers => _providers;
  List<CrpProvider> get cloudflareAccounts => _providers
      .where((p) => p.providerType == 'cloudflare_account')
      .toList();
  List<CrpProvider> get dockerHosts =>
      _providers.where((p) => p.providerType == 'docker_host').toList();
  List<CrpContainerImage> get trustedImages => _images;
  List<CrpContainer> get containers => _containers;
  List<CrpJob> get jobs => _jobs;
  List<CrpQuota> get quotas => _quotas;
  List<CrpAuditEntry> get auditLogs => _auditLogs;
  Map<String, dynamic> get containersPolicy => _containersPolicy;
  Map<String, dynamic> get clusterSummary => _clusterSummary;

  int get orchestratedDailyNeuronsLimit {
    final cfPool = _clusterSummary['cloudflarePool'];
    if (cfPool is Map && cfPool['totalDailyNeuronsLimit'] != null) {
      return (cfPool['totalDailyNeuronsLimit'] as num).toInt();
    }
    int sum = 0;
    for (final p in cloudflareAccounts.where((a) => a.enabled)) {
      final q = p.quotas.where((x) => x.resourceCategory == 'ai_inference');
      sum += q.isNotEmpty ? q.first.quotaLimit.round() : 10000;
    }
    return sum;
  }

  int get orchestratedDailyNeuronsRemaining {
    final cfPool = _clusterSummary['cloudflarePool'];
    if (cfPool is Map && cfPool['totalDailyNeuronsRemaining'] != null) {
      return (cfPool['totalDailyNeuronsRemaining'] as num).toInt();
    }
    int sum = 0;
    for (final p in cloudflareAccounts.where((a) => a.enabled)) {
      final q = p.quotas.where((x) => x.resourceCategory == 'ai_inference');
      if (q.isNotEmpty) {
        sum += (q.first.quotaLimit - q.first.usedAmount - q.first.reservedAmount)
            .clamp(0, q.first.quotaLimit)
            .round();
      } else {
        sum += 10000;
      }
    }
    return sum;
  }

  double get virtualCpuCores {
    final cc = _clusterSummary['computeCluster'];
    if (cc is Map && cc['virtualCores'] != null) {
      return (cc['virtualCores'] as num).toDouble();
    }
    double totalMillicores = 0;
    for (final h in dockerHosts.where((d) => d.enabled)) {
      final cpu = h.resources.where((r) => r.category == 'cpu');
      totalMillicores += cpu.isNotEmpty ? cpu.first.capacityTotal : 4000;
    }
    return totalMillicores / 1000.0;
  }

  int get virtualRamMb {
    final cc = _clusterSummary['computeCluster'];
    if (cc is Map && cc['totalRamMb'] != null) {
      return (cc['totalRamMb'] as num).toInt();
    }
    int sum = 0;
    for (final h in dockerHosts.where((d) => d.enabled)) {
      final ram = h.resources.where((r) => r.category == 'ram');
      sum += ram.isNotEmpty ? ram.first.capacityTotal.round() : 4096;
    }
    return sum;
  }

  String get _baseUrl =>
      '${BackendGatewayService.instance.cloudflareWorkerUrl.replaceAll(RegExp(r'/+$'), '')}/api/crp';

  Map<String, String> _headers() {
    final acc = AccountService.instance.account;
    final token = BackendGatewayService.instance.firebaseIdToken ?? '';
    return {
      'Content-Type': 'application/json',
      if (acc.cloudexId.isNotEmpty) 'X-CloudeX-Id': acc.cloudexId,
      if (token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Map<String, dynamic>? body,
  }) async {
    await BackendGatewayService.instance.ensureInitialized();
    final uri = Uri.parse('$_baseUrl$path');
    final h = _headers();
    late http.Response res;
    if (method == 'GET') {
      res = await _client.get(uri, headers: h).timeout(const Duration(seconds: 25));
    } else if (method == 'DELETE') {
      res = await _client.delete(uri, headers: h).timeout(const Duration(seconds: 25));
    } else {
      res = await _client
          .post(uri, headers: h, body: jsonEncode(body ?? const {}))
          .timeout(const Duration(seconds: 40));
    }

    final rawBody = utf8.decode(res.bodyBytes);
    if (res.statusCode == 404 && rawBody.contains('Route not found')) {
      _workerDeployed = false;
      throw Exception(
        'CRP backend endpoints not live on Worker yet. Run `npx wrangler deploy` inside cloudflare-worker/.',
      );
    }
    _workerDeployed = true;

    final decoded = jsonDecode(rawBody);
    if (decoded is! Map<String, dynamic>) {
      throw Exception('Unexpected CRP API response (${res.statusCode})');
    }
    if (res.statusCode < 200 || res.statusCode >= 300 || decoded['ok'] == false) {
      throw Exception(
          (decoded['error'] ?? decoded['detail'] ?? 'HTTP ${res.statusCode}')
              .toString());
    }
    return decoded;
  }

  Future<void> refreshDashboard() async {
    _loading = true;
    _error = null;
    notifyListeners();

    try {
      final results = await Future.wait([
        _request('GET', '/providers'),
        _request('GET', '/docker/images'),
        _request('GET', '/docker/containers'),
        _request('GET', '/jobs'),
        _request('GET', '/analytics'),
        _request('GET', '/audit-logs'),
      ]);

      final pData = results[0];
      _maxCloudflareAccounts =
          (pData['maxCloudflareAccounts'] as num?)?.toInt() ?? 10;
      _containersPolicy =
          (pData['containersPolicy'] as Map<String, dynamic>?) ?? const {};
      _clusterSummary =
          (pData['clusterSummary'] as Map<String, dynamic>?) ?? const {};
      _providers = (pData['providers'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(CrpProvider.fromJson)
          .toList();

      // Mirror all CRP-bound Cloudflare accounts directly into AI Core
      final cfMirrors = _providers
          .where((p) =>
              p.providerType == 'cloudflare_account' &&
              p.account != null &&
              p.account!.cfAccountId.trim().isNotEmpty)
          .map((p) => (
                label: p.name.trim().isNotEmpty
                    ? p.name.trim()
                    : p.account!.accountLabel,
                cfAccountId: p.account!.cfAccountId.trim(),
                enabled: p.enabled,
              ))
          .toList();
      if (cfMirrors.isNotEmpty) {
        unawaited(CloudexAiHub.instance.syncCrpBoundCloudflareAccounts(cfMirrors));
      }

      _images = (results[1]['images'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(CrpContainerImage.fromJson)
          .toList();

      _containers = (results[2]['containers'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(CrpContainer.fromJson)
          .toList();

      _jobs = (results[3]['jobs'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(CrpJob.fromJson)
          .toList();

      _quotas = (results[4]['quotas'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(CrpQuota.fromJson)
          .toList();

      _auditLogs = (results[5]['logs'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(CrpAuditEntry.fromJson)
          .toList();
    } catch (e) {
      _error = e.toString().replaceFirst('Exception: ', '');
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> connectCloudflareAccount({
    required String name,
    required String cfAccountId,
    required String apiToken,
    String accountEmail = '',
  }) async {
    await _request('POST', '/providers/connect', body: {
      'providerType': 'cloudflare_account',
      'name': name,
      'cfAccountId': cfAccountId,
      'apiToken': apiToken,
      'accountEmail': accountEmail,
    });
    // Immediately sync the newly bound Cloudflare account into AI Core as well
    await CloudexAiHub.instance.syncCloudflareFromCrp(
      label: name,
      cfAccountId: cfAccountId,
      apiToken: apiToken,
      enabled: true,
    );
    await refreshDashboard();
  }

  Future<void> connectDockerHost({
    required String name,
    required String endpointUrl,
    String agentSecret = '',
  }) async {
    await _request('POST', '/providers/connect', body: {
      'providerType': 'docker_host',
      'name': name,
      'endpointUrl': endpointUrl,
      'agentSecret': agentSecret,
    });
    await refreshDashboard();
  }

  Future<void> connectCloudflareContainersAdapter({
    required String name,
    required bool approvePaidDeployment,
  }) async {
    await _request('POST', '/providers/connect', body: {
      'providerType': 'cloudflare_containers',
      'name': name,
      'approvePaidDeployment': approvePaidDeployment,
    });
    await refreshDashboard();
  }

  Future<void> disconnectProvider(String providerId) async {
    await _request('DELETE', '/providers/$providerId');
    await refreshDashboard();
  }

  Future<void> toggleProvider(String providerId, {bool? enabled}) async {
    await _request('POST', '/providers/$providerId/toggle', body: {
      if (enabled != null) 'enabled': enabled,
    });
    await refreshDashboard();
  }

  Future<Map<String, dynamic>> verifyProvider(String providerId) async {
    final res = await _request('POST', '/providers/$providerId/verify');
    await refreshDashboard();
    return res;
  }

  Future<void> updateProviderQuota({
    required String providerId,
    required String resourceCategory,
    required double quotaLimit,
    bool hardStop = true,
  }) async {
    await _request('POST', '/providers/$providerId/quota', body: {
      'resourceCategory': resourceCategory,
      'quotaLimit': quotaLimit,
      'hardStop': hardStop,
    });
    await refreshDashboard();
  }

  Future<void> deployContainer({
    required String workloadKey,
    String? name,
    String? providerId,
    int cpuMillicores = 1000,
    int ramMb = 512,
    String networkMode = 'none',
    bool approvePaidDeployment = false,
  }) async {
    await _request('POST', '/docker/deploy', body: {
      'workloadKey': workloadKey,
      if (name != null && name.trim().isNotEmpty) 'name': name.trim(),
      if (providerId != null && providerId.isNotEmpty) 'providerId': providerId,
      'cpuMillicores': cpuMillicores,
      'ramMb': ramMb,
      'networkMode': networkMode,
      'approvePaidDeployment': approvePaidDeployment,
    });
    await refreshDashboard();
  }

  Future<void> controlContainer(
    String containerId,
    String action, {
    String? providerId,
  }) async {
    if (action == 'remove') {
      await _request('DELETE', '/docker/containers/$containerId');
    } else {
      await _request('POST', '/docker/containers/$containerId/$action', body: {
        if (providerId != null) 'providerId': providerId,
      });
    }
    await refreshDashboard();
  }

  Future<String> fetchContainerLogs(String containerId) async {
    final res = await _request('GET', '/docker/containers/$containerId/logs');
    return (res['logs'] ?? '').toString();
  }

  Future<CrpJob> submitJob({
    required String jobType,
    required String inputRef,
    String? providerId,
    String? idempotencyKey,
    bool distributed = false,
    List<String>? resolutions,
    List<String>? audioFormats,
    int? chunks,
  }) async {
    final res = await _request('POST', '/jobs', body: {
      'jobType': jobType,
      'inputRef': inputRef,
      if (providerId != null && providerId.isNotEmpty) 'providerId': providerId,
      if (idempotencyKey != null && idempotencyKey.isNotEmpty)
        'idempotencyKey': idempotencyKey,
      if (distributed) 'distributed': true,
      if (resolutions != null && resolutions.isNotEmpty)
        'resolutions': resolutions,
      if (audioFormats != null && audioFormats.isNotEmpty)
        'audioFormats': audioFormats,
      if (chunks != null) 'chunks': chunks,
    });
    await refreshDashboard();
    return CrpJob.fromJson(res['job'] as Map<String, dynamic>);
  }

  Future<void> cancelJob(String jobId) async {
    await _request('POST', '/jobs/$jobId/cancel');
    await refreshDashboard();
  }

  @override
  void dispose() {
    if (_ownsClient) _client.close();
    super.dispose();
  }
}
