class CrpCloudflareAccount {
  final String id;
  final String cfAccountId;
  final String accountLabel;
  final String accountEmail;
  final String planName;
  final bool workersPaidEnabled;
  final bool containersEligible;
  final bool d1Eligible;
  final bool workersAiEligible;
  final String accountStatus;

  const CrpCloudflareAccount({
    required this.id,
    required this.cfAccountId,
    required this.accountLabel,
    this.accountEmail = '',
    this.planName = 'Workers Free',
    this.workersPaidEnabled = false,
    this.containersEligible = false,
    this.d1Eligible = true,
    this.workersAiEligible = true,
    this.accountStatus = 'pending',
  });

  factory CrpCloudflareAccount.fromJson(Map<String, dynamic> j) =>
      CrpCloudflareAccount(
        id: (j['id'] ?? '').toString(),
        cfAccountId: (j['cf_account_id'] ?? '').toString(),
        accountLabel: (j['account_label'] ?? '').toString(),
        accountEmail: (j['account_email'] ?? '').toString(),
        planName: (j['plan_name'] ?? 'Workers Free').toString(),
        workersPaidEnabled: j['workers_paid_enabled'] == true ||
            j['workers_paid_enabled'] == 1,
        containersEligible:
            j['containers_eligible'] == true || j['containers_eligible'] == 1,
        d1Eligible: j['d1_eligible'] != 0 && j['d1_eligible'] != false,
        workersAiEligible:
            j['workers_ai_eligible'] != 0 && j['workers_ai_eligible'] != false,
        accountStatus: (j['account_status'] ?? 'pending').toString(),
      );
}

class CrpResource {
  final String id;
  final String providerId;
  final String category;
  final String unit;
  final double capacityTotal;
  final double capacityAvailable;
  final bool supportsGeneralGpu;
  final String capabilityNotes;

  const CrpResource({
    required this.id,
    required this.providerId,
    required this.category,
    required this.unit,
    required this.capacityTotal,
    required this.capacityAvailable,
    this.supportsGeneralGpu = false,
    this.capabilityNotes = '',
  });

  factory CrpResource.fromJson(Map<String, dynamic> j) => CrpResource(
        id: (j['id'] ?? '').toString(),
        providerId: (j['provider_id'] ?? '').toString(),
        category: (j['category'] ?? '').toString(),
        unit: (j['unit'] ?? '').toString(),
        capacityTotal: (j['capacity_total'] as num?)?.toDouble() ?? 0,
        capacityAvailable: (j['capacity_available'] as num?)?.toDouble() ?? 0,
        supportsGeneralGpu:
            j['supports_general_gpu'] == true || j['supports_general_gpu'] == 1,
        capabilityNotes: (j['capability_notes'] ?? '').toString(),
      );
}

class CrpQuota {
  final String id;
  final String providerId;
  final String providerName;
  final String resourceCategory;
  final double quotaLimit;
  final double usedAmount;
  final double reservedAmount;
  final String unit;
  final String resetPeriod;
  final bool hardStop;

  const CrpQuota({
    required this.id,
    required this.providerId,
    this.providerName = '',
    required this.resourceCategory,
    required this.quotaLimit,
    required this.usedAmount,
    required this.reservedAmount,
    required this.unit,
    this.resetPeriod = 'daily',
    this.hardStop = true,
  });

  double get remaining =>
      (quotaLimit - usedAmount - reservedAmount).clamp(0.0, quotaLimit);

  double get utilizationRatio =>
      quotaLimit <= 0 ? 0.0 : ((usedAmount + reservedAmount) / quotaLimit).clamp(0.0, 1.0);

  factory CrpQuota.fromJson(Map<String, dynamic> j) => CrpQuota(
        id: (j['id'] ?? '').toString(),
        providerId: (j['provider_id'] ?? '').toString(),
        providerName: (j['provider_name'] ?? '').toString(),
        resourceCategory: (j['resource_category'] ?? '').toString(),
        quotaLimit: (j['quota_limit'] as num?)?.toDouble() ?? 0,
        usedAmount: (j['used_amount'] as num?)?.toDouble() ?? 0,
        reservedAmount: (j['reserved_amount'] as num?)?.toDouble() ?? 0,
        unit: (j['unit'] ?? '').toString(),
        resetPeriod: (j['reset_period'] ?? 'daily').toString(),
        hardStop: j['hard_stop'] != 0 && j['hard_stop'] != false,
      );
}

class CrpProvider {
  final String id;
  final String name;
  final String providerType;
  final String endpointUrl;
  final String region;
  final String planTier;
  final bool enabled;
  final bool freeTierOnly;
  final String healthStatus;
  final CrpCloudflareAccount? account;
  final String? credentialHint;
  final List<CrpResource> resources;
  final List<CrpQuota> quotas;

  const CrpProvider({
    required this.id,
    required this.name,
    required this.providerType,
    this.endpointUrl = '',
    this.region = 'auto',
    this.planTier = 'free',
    this.enabled = true,
    this.freeTierOnly = true,
    this.healthStatus = 'unknown',
    this.account,
    this.credentialHint,
    this.resources = const [],
    this.quotas = const [],
  });

  factory CrpProvider.fromJson(Map<String, dynamic> j) => CrpProvider(
        id: (j['id'] ?? '').toString(),
        name: (j['name'] ?? '').toString(),
        providerType: (j['provider_type'] ?? '').toString(),
        endpointUrl: (j['endpoint_url'] ?? '').toString(),
        region: (j['region'] ?? 'auto').toString(),
        planTier: (j['plan_tier'] ?? 'free').toString(),
        enabled: j['enabled'] == true || j['enabled'] == 1,
        freeTierOnly: j['free_tier_only'] != 0 && j['free_tier_only'] != false,
        healthStatus: (j['health_status'] ?? 'unknown').toString(),
        account: j['account'] is Map<String, dynamic>
            ? CrpCloudflareAccount.fromJson(
                j['account'] as Map<String, dynamic>)
            : null,
        credentialHint: j['credentialHint']?.toString(),
        resources: (j['resources'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(CrpResource.fromJson)
            .toList(),
        quotas: (j['quotas'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(CrpQuota.fromJson)
            .toList(),
      );
}

class CrpContainerImage {
  final String id;
  final String workloadKey;
  final String displayName;
  final String imageRef;
  final int defaultCpuMillicores;
  final int defaultRamMb;
  final String nonRootUid;

  const CrpContainerImage({
    required this.id,
    required this.workloadKey,
    required this.displayName,
    required this.imageRef,
    this.defaultCpuMillicores = 1000,
    this.defaultRamMb = 512,
    this.nonRootUid = '65534:65534',
  });

  factory CrpContainerImage.fromJson(Map<String, dynamic> j) =>
      CrpContainerImage(
        id: (j['id'] ?? '').toString(),
        workloadKey: (j['workload_key'] ?? j['workloadKey'] ?? '').toString(),
        displayName: (j['display_name'] ?? j['displayName'] ?? '').toString(),
        imageRef: (j['image_ref'] ?? j['imageRef'] ?? '').toString(),
        defaultCpuMillicores: (j['default_cpu_millicores'] ??
                j['defaultCpuMillicores'] ??
                1000) as int,
        defaultRamMb:
            (j['default_ram_mb'] ?? j['defaultRamMb'] ?? 512) as int,
        nonRootUid:
            (j['non_root_uid'] ?? j['nonRootUid'] ?? '65534:65534').toString(),
      );
}

class CrpContainer {
  final String id;
  final String providerId;
  final String providerName;
  final String name;
  final String image;
  final String runtimeKind;
  final String state;
  final String statusText;
  final double cpuUsagePct;
  final double ramUsageMb;

  const CrpContainer({
    required this.id,
    required this.providerId,
    this.providerName = '',
    required this.name,
    required this.image,
    this.runtimeKind = 'docker_local',
    required this.state,
    this.statusText = '',
    this.cpuUsagePct = 0.0,
    this.ramUsageMb = 0.0,
  });

  bool get isRunning => state.toLowerCase() == 'running';

  factory CrpContainer.fromJson(Map<String, dynamic> j) => CrpContainer(
        id: (j['id'] ?? '').toString(),
        providerId: (j['providerId'] ?? j['provider_id'] ?? '').toString(),
        providerName:
            (j['providerName'] ?? j['provider_name'] ?? '').toString(),
        name: (j['name'] ?? j['container_name'] ?? '').toString(),
        image: (j['image'] ?? j['image_id'] ?? '').toString(),
        runtimeKind:
            (j['runtimeKind'] ?? j['runtime_kind'] ?? 'docker_local').toString(),
        state: (j['state'] ?? j['status'] ?? 'unknown').toString(),
        statusText: (j['statusText'] ?? j['status'] ?? '').toString(),
        cpuUsagePct:
            ((j['cpuUsagePct'] ?? j['cpu_usage_pct']) as num?)?.toDouble() ??
                0.0,
        ramUsageMb:
            ((j['ramUsageMb'] ?? j['ram_usage_mb']) as num?)?.toDouble() ?? 0.0,
      );
}

class CrpJob {
  final String id;
  final String jobType;
  final String inputRef;
  final String outputRef;
  final String assignedProviderId;
  final String providerName;
  final String executionStatus;
  final double progress;
  final String errorInfo;
  final String usageJson;
  final String resultJson;
  final int createdAtMs;
  final int? startedAtMs;
  final int? completedAtMs;

  const CrpJob({
    required this.id,
    required this.jobType,
    required this.inputRef,
    this.outputRef = '',
    this.assignedProviderId = '',
    this.providerName = '',
    required this.executionStatus,
    this.progress = 0.0,
    this.errorInfo = '',
    this.usageJson = '{}',
    this.resultJson = '{}',
    required this.createdAtMs,
    this.startedAtMs,
    this.completedAtMs,
  });

  static const List<String> allJobTypes = [
    'DOCUMENT_CONVERSION',
    'PDF_PROCESSING',
    'IMAGE_PROCESSING',
    'VIDEO_TRANSCODING',
    'AUDIO_PROCESSING',
    'DATA_PROCESSING',
    'AI_INFERENCE',
    'BATCH_PROCESSING',
  ];

  bool get isActive =>
      executionStatus == 'pending' ||
      executionStatus == 'queued' ||
      executionStatus == 'running';

  factory CrpJob.fromJson(Map<String, dynamic> j) => CrpJob(
        id: (j['id'] ?? '').toString(),
        jobType: (j['job_type'] ?? '').toString(),
        inputRef: (j['input_ref'] ?? '').toString(),
        outputRef: (j['output_ref'] ?? '').toString(),
        assignedProviderId: (j['assigned_provider_id'] ?? '').toString(),
        providerName: (j['provider_name'] ?? '').toString(),
        executionStatus: (j['execution_status'] ?? 'pending').toString(),
        progress: (j['progress'] as num?)?.toDouble() ?? 0.0,
        errorInfo: (j['error_info'] ?? '').toString(),
        usageJson: (j['usage_json'] ?? '{}').toString(),
        resultJson: (j['result_json'] ?? '{}').toString(),
        createdAtMs: (j['created_at'] as num?)?.toInt() ?? 0,
        startedAtMs: (j['started_at'] as num?)?.toInt(),
        completedAtMs: (j['completed_at'] as num?)?.toInt(),
      );
}

class CrpAuditEntry {
  final String id;
  final String actorId;
  final String action;
  final String targetType;
  final String targetId;
  final String outcome;
  final String detailsJson;
  final int createdAtMs;

  const CrpAuditEntry({
    required this.id,
    required this.actorId,
    required this.action,
    required this.targetType,
    required this.targetId,
    required this.outcome,
    required this.detailsJson,
    required this.createdAtMs,
  });

  factory CrpAuditEntry.fromJson(Map<String, dynamic> j) => CrpAuditEntry(
        id: (j['id'] ?? '').toString(),
        actorId: (j['actor_id'] ?? '').toString(),
        action: (j['action'] ?? '').toString(),
        targetType: (j['target_type'] ?? '').toString(),
        targetId: (j['target_id'] ?? '').toString(),
        outcome: (j['outcome'] ?? 'success').toString(),
        detailsJson: (j['details_json'] ?? '{}').toString(),
        createdAtMs: (j['created_at'] as num?)?.toInt() ?? 0,
      );
}
