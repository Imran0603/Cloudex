import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/crp_models.dart';
import '../services/crp_service.dart';
import '../theme/app_theme.dart';
import '../widgets/liquid_glass.dart';

class CrpDashboardScreen extends StatefulWidget {
  final CrpService? service;

  const CrpDashboardScreen({super.key, this.service});

  @override
  State<CrpDashboardScreen> createState() => _CrpDashboardScreenState();
}

class _CrpDashboardScreenState extends State<CrpDashboardScreen> {
  late final CrpService _crp;
  int _tab = 0; // 0 Overview, 1 Cloudflare, 2 Docker, 3 Jobs, 4 Analytics

  static const Color _blueAccent = Color(0xFF0A84FF);

  @override
  void initState() {
    super.initState();
    _crp = widget.service ?? CrpService.instance;
    _crp.refreshDashboard();
  }

  Future<void> _showConnectCloudflareDialog() async {
    final nameCtrl = TextEditingController();
    final accIdCtrl = TextEditingController();
    final tokenCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    bool submitting = false;
    String? err;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          backgroundColor: Theme.of(ctx).brightness == Brightness.dark
              ? const Color(0xFF14151A)
              : Colors.white,
          title: const Text('Bind Cloudflare Account'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Token is encrypted via AES-256-GCM inside the CRP Vault and never exposed back to the frontend. Up to 10 independent accounts supported.',
                  style: TextStyle(fontSize: 12, color: Colors.grey),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Account Label (e.g. CF-Free-Primary)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: accIdCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Cloudflare Account ID',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: tokenCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Cloudflare API Token',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: emailCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Account Email (Optional)',
                    border: OutlineInputBorder(),
                  ),
                ),
                if (err != null) ...[
                  const SizedBox(height: 10),
                  Text(err!, style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: submitting ? null : () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: _blueAccent),
              onPressed: submitting
                  ? null
                  : () async {
                      setS(() {
                        submitting = true;
                        err = null;
                      });
                      try {
                        await _crp.connectCloudflareAccount(
                          name: nameCtrl.text.trim(),
                          cfAccountId: accIdCtrl.text.trim(),
                          apiToken: tokenCtrl.text.trim(),
                          accountEmail: emailCtrl.text.trim(),
                        );
                        if (ctx.mounted) Navigator.pop(ctx);
                      } catch (e) {
                        setS(() {
                          submitting = false;
                          err = e.toString().replaceFirst('Exception: ', '');
                        });
                      }
                    },
              child: Text(submitting ? 'Verifying...' : 'Verify & Bind'),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    accIdCtrl.dispose();
    tokenCtrl.dispose();
    emailCtrl.dispose();
  }

  Future<void> _showConnectDockerDialog() async {
    final nameCtrl = TextEditingController(text: 'Local Docker Host');
    final urlCtrl = TextEditingController(text: 'http://localhost:7890');
    final secCtrl = TextEditingController();
    bool submitting = false;
    String? err;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          backgroundColor: Theme.of(ctx).brightness == Brightness.dark
              ? const Color(0xFF14151A)
              : Colors.white,
          title: const Text('Connect Docker Host Agent'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Connect a local or tunnelled `crp-docker-agent` instance (`uvicorn app:app --port 7890`) for free-first non-root container execution.',
                  style: TextStyle(fontSize: 12, color: Colors.grey),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Host Name',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: urlCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Agent Endpoint URL',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: secCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Agent Secret (Optional)',
                    border: OutlineInputBorder(),
                  ),
                ),
                if (err != null) ...[
                  const SizedBox(height: 10),
                  Text(err!, style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: submitting ? null : () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: _blueAccent),
              onPressed: submitting
                  ? null
                  : () async {
                      setS(() {
                        submitting = true;
                        err = null;
                      });
                      try {
                        await _crp.connectDockerHost(
                          name: nameCtrl.text.trim(),
                          endpointUrl: urlCtrl.text.trim(),
                          agentSecret: secCtrl.text.trim(),
                        );
                        if (ctx.mounted) Navigator.pop(ctx);
                      } catch (e) {
                        setS(() {
                          submitting = false;
                          err = e.toString().replaceFirst('Exception: ', '');
                        });
                      }
                    },
              child: Text(submitting ? 'Connecting...' : 'Connect Host'),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    urlCtrl.dispose();
    secCtrl.dispose();
  }

  Future<void> _showDeployContainerDialog() async {
    final images = _crp.trustedImages;
    if (images.isEmpty && _crp.dockerHosts.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Connect a Local Docker Host first before deploying containers.')),
      );
      return;
    }

    String workloadKey =
        images.isNotEmpty ? images.first.workloadKey : 'python';
    final nameCtrl = TextEditingController();
    int cpuMillicores = 1000;
    int ramMb = 512;
    String networkMode = 'none';
    String? providerId =
        _crp.dockerHosts.isNotEmpty ? _crp.dockerHosts.first.id : null;
    bool approvePaidCf = false;
    bool deploying = false;
    String? err;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          backgroundColor: Theme.of(ctx).brightness == Brightness.dark
              ? const Color(0xFF14151A)
              : Colors.white,
          title: const Text('Deploy Isolated Container'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: workloadKey,
                  decoration: const InputDecoration(
                    labelText: 'Trusted Pinned Image',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final key in const [
                      'python',
                      'nodejs',
                      'ffmpeg',
                      'libreoffice',
                      'imagemagick',
                    ])
                      DropdownMenuItem(
                        value: key,
                        child: Text(key.toUpperCase()),
                      ),
                  ],
                  onChanged: (v) {
                    if (v != null) setS(() => workloadKey = v);
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Container Name (Optional)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: networkMode,
                  decoration: const InputDecoration(
                    labelText: 'Network Isolation',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'none', child: Text('none (Strict Offline Isolation)')),
                    DropdownMenuItem(value: 'bridge', child: Text('bridge (Restricted Outbound)')),
                  ],
                  onChanged: (v) {
                    if (v != null) setS(() => networkMode = v);
                  },
                ),
                const SizedBox(height: 10),
                Text('CPU Limit: ${(cpuMillicores / 1000).toStringAsFixed(2)} vCPU'),
                Slider(
                  value: cpuMillicores.toDouble(),
                  min: 500,
                  max: 4000,
                  divisions: 7,
                  activeColor: _blueAccent,
                  onChanged: (v) => setS(() => cpuMillicores = v.round()),
                ),
                Text('RAM Limit: $ramMb MB'),
                Slider(
                  value: ramMb.toDouble(),
                  min: 256,
                  max: 4096,
                  divisions: 15,
                  activeColor: _blueAccent,
                  onChanged: (v) => setS(() => ramMb = v.round()),
                ),
                if (providerId == null)
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.amber.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Cloudflare Containers require the Workers Paid plan (\$5/mo+; no free tier). Free-First mode blocks auto-deploy unless explicitly approved.',
                          style: TextStyle(fontSize: 11.5),
                        ),
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          value: approvePaidCf,
                          title: const Text('Explicitly approve Paid CF Containers',
                              style: TextStyle(fontSize: 12)),
                          onChanged: (v) =>
                              setS(() => approvePaidCf = v == true),
                        ),
                      ],
                    ),
                  ),
                if (err != null) ...[
                  const SizedBox(height: 8),
                  Text(err!, style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: deploying ? null : () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: _blueAccent),
              onPressed: deploying
                  ? null
                  : () async {
                      setS(() {
                        deploying = true;
                        err = null;
                      });
                      try {
                        await _crp.deployContainer(
                          workloadKey: workloadKey,
                          name: nameCtrl.text,
                          providerId: providerId,
                          cpuMillicores: cpuMillicores,
                          ramMb: ramMb,
                          networkMode: networkMode,
                          approvePaidDeployment: approvePaidCf,
                        );
                        if (ctx.mounted) Navigator.pop(ctx);
                      } catch (e) {
                        setS(() {
                          deploying = false;
                          err = e.toString().replaceFirst('Exception: ', '');
                        });
                      }
                    },
              child: Text(deploying ? 'Deploying...' : 'Deploy'),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
  }

  Future<void> _showSubmitJobDialog() async {
    String jobType = 'AI_INFERENCE';
    final inputCtrl = TextEditingController();
    final idemCtrl = TextEditingController();
    bool distributed = false;
    final selectedResolutions = <String>{'1080p', '720p', '480p', '360p'};
    final selectedAudioFormats = <String>{'flac', 'opus', 'aac', 'eac3'};
    int chunks = 4;
    bool submitting = false;
    String? err;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          backgroundColor: Theme.of(ctx).brightness == Brightness.dark
              ? const Color(0xFF14151A)
              : Colors.white,
          title: const Text('Dispatch CRP Job'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: jobType,
                  decoration: const InputDecoration(
                    labelText: 'Job Type',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final jt in CrpJob.allJobTypes)
                      DropdownMenuItem(value: jt, child: Text(jt)),
                  ],
                  onChanged: (v) {
                    if (v != null) setS(() => jobType = v);
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: inputCtrl,
                  maxLines: 3,
                  decoration: InputDecoration(
                    labelText: jobType == 'AI_INFERENCE'
                        ? 'AI Prompt (Routes across active CF Accounts)'
                        : 'Input File URL / Script / Reference',
                    border: const OutlineInputBorder(),
                  ),
                ),
                if (jobType != 'AI_INFERENCE') ...[
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: distributed,
                    activeThumbColor: _blueAccent,
                    title: const Text(
                      'Scatter-Gather across Virtual CPU Pool',
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      'Splits heavy workload in parallel across ${_crp.dockerHosts.length} Docker host(s)',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    onChanged: (v) => setS(() => distributed = v),
                  ),
                ],
                if (distributed && jobType == 'VIDEO_TRANSCODING') ...[
                  const Text('Target ABR Resolutions (FFmpeg Shards):',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final r in const ['1080p', '720p', '480p', '360p'])
                        FilterChip(
                          label: Text(r),
                          selected: selectedResolutions.contains(r),
                          onSelected: (on) => setS(() {
                            if (on) {
                              selectedResolutions.add(r);
                            } else if (selectedResolutions.length > 1) {
                              selectedResolutions.remove(r);
                            }
                          }),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                ] else if (distributed && jobType == 'AUDIO_PROCESSING') ...[
                  const Text('Cloud-Free Mastering Formats (-14 LUFS):',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final fmt in const ['flac', 'opus', 'aac', 'eac3'])
                        FilterChip(
                          label: Text(fmt.toUpperCase()),
                          selected: selectedAudioFormats.contains(fmt),
                          onSelected: (on) => setS(() {
                            if (on) {
                              selectedAudioFormats.add(fmt);
                            } else if (selectedAudioFormats.length > 1) {
                              selectedAudioFormats.remove(fmt);
                            }
                          }),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                ] else if (distributed && jobType != 'AI_INFERENCE') ...[
                  Text('Parallel Compute Chunks: $chunks',
                      style: const TextStyle(fontSize: 12)),
                  Slider(
                    value: chunks.toDouble(),
                    min: 2,
                    max: 8,
                    divisions: 6,
                    activeColor: _blueAccent,
                    onChanged: (v) => setS(() => chunks = v.round()),
                  ),
                ],
                const SizedBox(height: 10),
                TextField(
                  controller: idemCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Idempotency Key (Optional)',
                    border: OutlineInputBorder(),
                  ),
                ),
                if (err != null) ...[
                  const SizedBox(height: 8),
                  Text(err!, style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: submitting ? null : () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: _blueAccent),
              onPressed: submitting
                  ? null
                  : () async {
                      setS(() {
                        submitting = true;
                        err = null;
                      });
                      try {
                        await _crp.submitJob(
                          jobType: jobType,
                          inputRef: inputCtrl.text.trim(),
                          idempotencyKey: idemCtrl.text.trim(),
                          distributed: distributed && jobType != 'AI_INFERENCE',
                          resolutions: distributed && jobType == 'VIDEO_TRANSCODING'
                              ? selectedResolutions.toList()
                              : null,
                          audioFormats: distributed && jobType == 'AUDIO_PROCESSING'
                              ? selectedAudioFormats.toList()
                              : null,
                          chunks: distributed &&
                                  jobType != 'AI_INFERENCE' &&
                                  jobType != 'VIDEO_TRANSCODING' &&
                                  jobType != 'AUDIO_PROCESSING'
                              ? chunks
                              : null,
                        );
                        if (ctx.mounted) Navigator.pop(ctx);
                      } catch (e) {
                        setS(() {
                          submitting = false;
                          err = e.toString().replaceFirst('Exception: ', '');
                        });
                      }
                    },
              child: Text(submitting ? 'Executing...' : 'Submit Job'),
            ),
          ],
        ),
      ),
    );
    inputCtrl.dispose();
    idemCtrl.dispose();
  }

  Future<void> _showEditQuotaDialog(CrpQuota quota) async {
    final limitCtrl = TextEditingController(
      text: quota.quotaLimit.toStringAsFixed(0),
    );
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Fixed Quota · ${quota.resourceCategory}'),
        content: TextField(
          controller: limitCtrl,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: 'Manual Fixed Limit (${quota.unit})',
            border: const OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _blueAccent),
            onPressed: () async {
              final val = double.tryParse(limitCtrl.text.trim());
              if (val == null || val < 0) return;
              Navigator.pop(ctx);
              await _crp.updateProviderQuota(
                providerId: quota.providerId,
                resourceCategory: quota.resourceCategory,
                quotaLimit: val,
              );
            },
            child: const Text('Save Limit'),
          ),
        ],
      ),
    );
    limitCtrl.dispose();
  }

  Future<void> _showLogsModal(String containerId, String name) async {
    String logs = 'Fetching container logs...';
    try {
      logs = await _crp.fetchContainerLogs(containerId);
      if (logs.trim().isEmpty) logs = '(No log output yet)';
    } catch (e) {
      logs = e.toString();
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Logs · $name'),
        content: SizedBox(
          width: 480,
          height: 320,
          child: SingleChildScrollView(
            child: SelectableText(
              logs,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Color _healthColor(String status) {
    switch (status.toLowerCase()) {
      case 'healthy':
      case 'running':
      case 'completed':
      case 'active':
        return const Color(0xFF22C55E);
      case 'degraded':
      case 'queued':
      case 'pending':
        return const Color(0xFFF59E0B);
      case 'offline':
      case 'failed':
      case 'stopped':
      case 'error':
        return const Color(0xFFEF4444);
      default:
        return Colors.grey;
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final isDark = palette.isDark;
    final oledBg = isDark ? const Color(0xFF000000) : const Color(0xFFF2F3F7);
    final cardSurface = isDark ? const Color(0xFF111217) : Colors.white;
    final border = Border.all(
      color: isDark
          ? Colors.white.withValues(alpha: 0.11)
          : Colors.black.withValues(alpha: 0.08),
    );

    return Scaffold(
      backgroundColor: oledBg,
      body: SafeArea(
        child: AnimatedBuilder(
          animation: _crp,
          builder: (context, _) {
            return LayoutBuilder(
              builder: (context, constraints) {
                final isDesktop = constraints.maxWidth >= 820;
                return Column(
                  children: [
                    // Header
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
                      child: Row(
                        children: [
                          GestureDetector(
                            onTap: () => Navigator.of(context).pop(),
                            child: LiquidGlass(
                              materialLevel: 2,
                              blur: 18,
                              enableJellyFeedback: false,
                              borderRadius: BorderRadius.circular(999),
                              tintColor: cardSurface.withValues(alpha: 0.88),
                              border: border,
                              padding: const EdgeInsets.all(10),
                              child: Icon(
                                CupertinoIcons.chevron_back,
                                color: palette.primaryText,
                                size: 19,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'CloudeX Resource Pool (CRP)',
                                  style: TextStyle(
                                    color: palette.primaryText,
                                    fontSize: 18,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Row(
                                  children: [
                                    Container(
                                      width: 7,
                                      height: 7,
                                      decoration: BoxDecoration(
                                        color: _crp.isWorkerDeployed
                                            ? const Color(0xFF22C55E)
                                            : const Color(0xFFF59E0B),
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Flexible(
                                      child: Text(
                                        'Free-First Orchestrator · ${_crp.cloudflareAccounts.length}/${_crp.maxCloudflareAccounts} CF Accounts',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: palette.mutedText,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: 'Refresh CRP telemetry',
                            onPressed: _crp.isLoading ? null : _crp.refreshDashboard,
                            icon: _crp.isLoading
                                ? const CupertinoActivityIndicator()
                                : const Icon(CupertinoIcons.refresh,
                                    color: _blueAccent, size: 20),
                          ),
                        ],
                      ),
                    ),

                    // Navigation Tab Pills
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
                      child: Row(
                        children: [
                          for (final t in const [
                            (0, 'Overview'),
                            (1, 'Cloudflare'),
                            (2, 'Docker'),
                            (3, 'Jobs'),
                            (4, 'Analytics'),
                          ]) ...[
                            if (t.$1 > 0) const SizedBox(width: 8),
                            GestureDetector(
                              onTap: () {
                                HapticFeedback.selectionClick();
                                setState(() => _tab = t.$1);
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 8),
                                decoration: BoxDecoration(
                                  color: _tab == t.$1
                                      ? _blueAccent
                                      : cardSurface,
                                  borderRadius: BorderRadius.circular(999),
                                  border: border,
                                ),
                                child: Text(
                                  t.$2,
                                  style: TextStyle(
                                    color: _tab == t.$1
                                        ? Colors.white
                                        : palette.primaryText,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),

                    if (_crp.errorMessage != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF59E0B).withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: const Color(0xFFF59E0B).withValues(alpha: 0.35),
                            ),
                          ),
                          child: Text(
                            _crp.errorMessage!,
                            style: TextStyle(
                              color: palette.primaryText,
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                      ),

                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
                        children: [
                          if (_tab == 0)
                            _buildOverviewTab(
                                palette, cardSurface, border, isDesktop),
                          if (_tab == 1)
                            _buildCloudflareAccountsTab(
                                palette, cardSurface, border),
                          if (_tab == 2)
                            _buildDockerTab(palette, cardSurface, border),
                          if (_tab == 3)
                            _buildJobsTab(palette, cardSurface, border),
                          if (_tab == 4)
                            _buildAnalyticsTab(palette, cardSurface, border),
                        ],
                      ),
                    ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }

  Widget _kpiCard(
    String label,
    String value,
    IconData icon,
    Color tint,
    AppPalette palette,
    Color cardSurface,
    Border border,
  ) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cardSurface,
        borderRadius: BorderRadius.circular(16),
        border: border,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 17, color: tint),
              const Spacer(),
              Text(
                value,
                style: TextStyle(
                  color: palette.primaryText,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            label,
            style: TextStyle(
              color: palette.mutedText,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOverviewTab(
    AppPalette palette,
    Color cardSurface,
    Border border,
    bool isDesktop,
  ) {
    final totalProviders = _crp.providers.length;
    final activeProviders = _crp.providers.where((p) => p.enabled).length;
    final runningJobs =
        _crp.jobs.where((j) => j.executionStatus == 'running').length;
    final completedJobs =
        _crp.jobs.where((j) => j.executionStatus == 'completed').length;
    final failedJobs =
        _crp.jobs.where((j) => j.executionStatus == 'failed').length;
    final runningContainers =
        _crp.containers.where((c) => c.isRunning).length;

    final kpis = [
      ('Connected Providers', '$totalProviders', CupertinoIcons.layers_alt_fill, _blueAccent),
      ('Active Providers', '$activeProviders', CupertinoIcons.checkmark_shield_fill, const Color(0xFF22C55E)),
      ('Running Containers', '$runningContainers', CupertinoIcons.cube_box_fill, _blueAccent),
      ('Running Jobs', '$runningJobs', CupertinoIcons.bolt_fill, const Color(0xFFF59E0B)),
      ('Completed Jobs', '$completedJobs', CupertinoIcons.check_mark_circled_solid, const Color(0xFF22C55E)),
      ('Failed Jobs', '$failedJobs', CupertinoIcons.exclamationmark_triangle_fill, const Color(0xFFEF4444)),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GridView.count(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisCount: isDesktop ? 3 : 2,
          crossAxisSpacing: 10,
          mainAxisSpacing: 10,
          childAspectRatio: isDesktop ? 2.2 : 1.7,
          children: [
            for (final k in kpis)
              _kpiCard(k.$1, k.$2, k.$3, k.$4, palette, cardSurface, border),
          ],
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: _blueAccent),
              onPressed: _showConnectCloudflareDialog,
              icon: const Icon(CupertinoIcons.cloud_fill, size: 16),
              label: const Text('Bind Cloudflare Account'),
            ),
            OutlinedButton.icon(
              onPressed: _showConnectDockerDialog,
              icon: const Icon(CupertinoIcons.cube, size: 16),
              label: const Text('Connect Docker Host'),
            ),
            OutlinedButton.icon(
              onPressed: _showSubmitJobDialog,
              icon: const Icon(CupertinoIcons.play_fill, size: 16),
              label: const Text('Dispatch Job'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        LiquidGlass(
          materialLevel: 1,
          blur: 14,
          enableJellyFeedback: false,
          borderRadius: BorderRadius.circular(18),
          tintColor: cardSurface.withValues(alpha: 0.85),
          border: border,
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(CupertinoIcons.layers_alt_fill,
                      color: _blueAccent, size: 18),
                  const SizedBox(width: 8),
                  Text(
                    'Orchestrated Multi-Account & Virtual CPU Cluster',
                    style: TextStyle(
                      color: palette.primaryText,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                '• Cloudflare AI Pool: ${_crp.cloudflareAccounts.where((a) => a.enabled).length}/${_crp.maxCloudflareAccounts} active accounts · ${_crp.orchestratedDailyNeuronsRemaining} / ${_crp.orchestratedDailyNeuronsLimit} Neurons remaining today (quota-aware failover across independent accounts).\n'
                '• Virtual CPU Cluster: ${_crp.virtualCpuCores.toStringAsFixed(1)} vCPU & ${_crp.virtualRamMb} MB RAM across ${_crp.dockerHosts.where((d) => d.enabled).length} Docker host(s) for parallel Scatter-Gather execution.',
                style: TextStyle(
                  color: palette.mutedText,
                  fontSize: 12,
                  height: 1.45,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        LiquidGlass(
          materialLevel: 1,
          blur: 14,
          enableJellyFeedback: false,
          borderRadius: BorderRadius.circular(18),
          tintColor: cardSurface.withValues(alpha: 0.85),
          border: border,
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(CupertinoIcons.shield_lefthalf_fill,
                      color: Color(0xFF22C55E), size: 18),
                  const SizedBox(width: 8),
                  Text(
                    'Free-First & Fixed Quota Policy Active',
                    style: TextStyle(
                      color: palette.primaryText,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '• Independent fixed quotas per provider (each Cloudflare account enforces its own 10,000/day cap with quota-aware routing).\n'
                '• Workers Free, D1 SQLite & Workers AI free Neurons enabled by default.\n'
                '• Cloudflare Containers (\$5/mo Workers Paid min, no free tier) are blocked unless explicitly approved.',
                style: TextStyle(
                  color: palette.mutedText,
                  fontSize: 12,
                  height: 1.45,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCloudflareAccountsTab(
    AppPalette palette,
    Color cardSurface,
    Border border,
  ) {
    final accounts = _crp.cloudflareAccounts;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'BOUND CLOUDFLARE ACCOUNTS (${accounts.length}/${_crp.maxCloudflareAccounts})',
                style: TextStyle(
                  color: palette.mutedText,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                ),
              ),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: _blueAccent),
              onPressed: accounts.length >= _crp.maxCloudflareAccounts
                  ? null
                  : _showConnectCloudflareDialog,
              icon: const Icon(CupertinoIcons.add, size: 16),
              label: const Text('Bind Account'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (accounts.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: cardSurface,
              borderRadius: BorderRadius.circular(18),
              border: border,
            ),
            child: Column(
              children: [
                Icon(CupertinoIcons.cloud, color: palette.mutedText, size: 34),
                const SizedBox(height: 8),
                Text(
                  'No Cloudflare accounts bound yet.',
                  style: TextStyle(
                    color: palette.primaryText,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Bind up to 10 independent Cloudflare accounts with AES-256-GCM encrypted API tokens.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: palette.mutedText, fontSize: 12.5),
                ),
              ],
            ),
          )
        else
          for (final p in accounts)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: cardSurface,
                borderRadius: BorderRadius.circular(18),
                border: border,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: _healthColor(p.healthStatus),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          p.name,
                          style: TextStyle(
                            color: palette.primaryText,
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Switch(
                        value: p.enabled,
                        activeThumbColor: _blueAccent,
                        onChanged: (v) => _crp.toggleProvider(p.id, enabled: v),
                      ),
                    ],
                  ),
                  Text(
                    'Account ID: ${p.account?.cfAccountId ?? '-'} · Plan: ${p.account?.planName ?? p.planTier} · Token: ${p.credentialHint ?? 'encrypted'}',
                    style: TextStyle(color: palette.mutedText, fontSize: 12),
                  ),
                  const SizedBox(height: 10),
                  for (final q in p.quotas)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${q.resourceCategory} (${q.usedAmount.toStringAsFixed(0)} / ${q.quotaLimit.toStringAsFixed(0)} ${q.unit})',
                                  style: TextStyle(
                                    color: palette.primaryText,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              InkWell(
                                onTap: () => _showEditQuotaDialog(q),
                                child: const Text(
                                  'Edit Quota',
                                  style: TextStyle(
                                    color: _blueAccent,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          LinearProgressIndicator(
                            value: q.utilizationRatio,
                            minHeight: 5,
                            borderRadius: BorderRadius.circular(999),
                            color: _blueAccent,
                          ),
                        ],
                      ),
                    ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton.icon(
                        onPressed: () => _crp.verifyProvider(p.id),
                        icon: const Icon(CupertinoIcons.checkmark_seal, size: 15),
                        label: const Text('Verify'),
                      ),
                      TextButton.icon(
                        onPressed: () => _crp.disconnectProvider(p.id),
                        icon: const Icon(CupertinoIcons.trash,
                            size: 15, color: Colors.redAccent),
                        label: const Text('Disconnect',
                            style: TextStyle(color: Colors.redAccent)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
      ],
    );
  }

  Widget _buildDockerTab(
    AppPalette palette,
    Color cardSurface,
    Border border,
  ) {
    final hosts = _crp.dockerHosts;
    final containers = _crp.containers;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: _blueAccent),
              onPressed: _showConnectDockerDialog,
              icon: const Icon(CupertinoIcons.add, size: 16),
              label: const Text('Connect Docker Host'),
            ),
            OutlinedButton.icon(
              onPressed: _showDeployContainerDialog,
              icon: const Icon(CupertinoIcons.cube_box, size: 16),
              label: const Text('Deploy Container'),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Text(
          'DOCKER HOSTS (${hosts.length})',
          style: TextStyle(
            color: palette.mutedText,
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.6,
          ),
        ),
        const SizedBox(height: 8),
        for (final h in hosts)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: cardSurface,
              borderRadius: BorderRadius.circular(16),
              border: border,
            ),
            child: Row(
              children: [
                Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(
                    color: _healthColor(h.healthStatus),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        h.name,
                        style: TextStyle(
                          color: palette.primaryText,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '${h.endpointUrl} · ${h.healthStatus}',
                        style: TextStyle(
                          color: palette.mutedText,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Verify Host',
                  onPressed: () => _crp.verifyProvider(h.id),
                  icon: const Icon(CupertinoIcons.checkmark_seal,
                      color: _blueAccent, size: 18),
                ),
                IconButton(
                  tooltip: 'Remove Host',
                  onPressed: () => _crp.disconnectProvider(h.id),
                  icon: const Icon(CupertinoIcons.trash,
                      color: Colors.redAccent, size: 18),
                ),
              ],
            ),
          ),
        const SizedBox(height: 12),
        Text(
          'TRUSTED CONTAINER IMAGES (${_crp.trustedImages.length})',
          style: TextStyle(
            color: palette.mutedText,
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.6,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final img in _crp.trustedImages)
              Chip(
                label: Text('${img.workloadKey}: ${img.imageRef}',
                    style: const TextStyle(fontSize: 11.5)),
              ),
          ],
        ),
        const SizedBox(height: 14),
        Text(
          'CONTAINERS (${containers.length})',
          style: TextStyle(
            color: palette.mutedText,
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.6,
          ),
        ),
        const SizedBox(height: 8),
        if (containers.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: cardSurface,
              borderRadius: BorderRadius.circular(16),
              border: border,
            ),
            child: Text(
              'No containers deployed yet.',
              style: TextStyle(color: palette.mutedText),
            ),
          )
        else
          for (final c in containers)
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: cardSurface,
                borderRadius: BorderRadius.circular(16),
                border: border,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 9,
                        height: 9,
                        decoration: BoxDecoration(
                          color: _healthColor(c.state),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          c.name,
                          style: TextStyle(
                            color: palette.primaryText,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Text(
                        c.state.toUpperCase(),
                        style: TextStyle(
                          color: _healthColor(c.state),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${c.image} · CPU ${c.cpuUsagePct.toStringAsFixed(1)}% · RAM ${c.ramUsageMb.toStringAsFixed(0)} MB',
                    style: TextStyle(color: palette.mutedText, fontSize: 12),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    children: [
                      if (!c.isRunning)
                        TextButton(
                          onPressed: () => _crp.controlContainer(c.id, 'start',
                              providerId: c.providerId),
                          child: const Text('Start'),
                        ),
                      if (c.isRunning)
                        TextButton(
                          onPressed: () => _crp.controlContainer(c.id, 'stop',
                              providerId: c.providerId),
                          child: const Text('Stop'),
                        ),
                      TextButton(
                        onPressed: () => _crp.controlContainer(c.id, 'restart',
                            providerId: c.providerId),
                        child: const Text('Restart'),
                      ),
                      TextButton(
                        onPressed: () => _showLogsModal(c.id, c.name),
                        child: const Text('Logs'),
                      ),
                      TextButton(
                        onPressed: () => _crp.controlContainer(c.id, 'remove',
                            providerId: c.providerId),
                        child: const Text('Remove',
                            style: TextStyle(color: Colors.redAccent)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
      ],
    );
  }

  Widget _buildJobsTab(
    AppPalette palette,
    Color cardSurface,
    Border border,
  ) {
    final jobs = _crp.jobs;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'PROCESSING JOBS (${jobs.length})',
                style: TextStyle(
                  color: palette.mutedText,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                ),
              ),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: _blueAccent),
              onPressed: _showSubmitJobDialog,
              icon: const Icon(CupertinoIcons.play_fill, size: 15),
              label: const Text('New Job'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (jobs.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: cardSurface,
              borderRadius: BorderRadius.circular(18),
              border: border,
            ),
            child: Text(
              'No orchestration jobs dispatched yet.',
              style: TextStyle(color: palette.mutedText),
            ),
          )
        else
          for (final j in jobs)
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: cardSurface,
                borderRadius: BorderRadius.circular(16),
                border: border,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          j.jobType,
                          style: TextStyle(
                            color: palette.primaryText,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Text(
                        j.executionStatus.toUpperCase(),
                        style: TextStyle(
                          color: _healthColor(j.executionStatus),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Input: ${j.inputRef}\nProvider: ${j.providerName.isNotEmpty ? j.providerName : j.assignedProviderId}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: palette.mutedText, fontSize: 12),
                  ),
                  const SizedBox(height: 8),
                  LinearProgressIndicator(
                    value: j.progress.clamp(0.0, 1.0),
                    minHeight: 4,
                    borderRadius: BorderRadius.circular(999),
                    color: _healthColor(j.executionStatus),
                  ),
                  if (j.errorInfo.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      j.errorInfo,
                      style: const TextStyle(
                          color: Colors.redAccent, fontSize: 11.5),
                    ),
                  ],
                  if (j.isActive)
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: () => _crp.cancelJob(j.id),
                        child: const Text('Cancel Job',
                            style: TextStyle(color: Colors.redAccent)),
                      ),
                    ),
                ],
              ),
            ),
      ],
    );
  }

  Widget _buildAnalyticsTab(
    AppPalette palette,
    Color cardSurface,
    Border border,
  ) {
    final quotas = _crp.quotas;
    final logs = _crp.auditLogs;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'PROVIDER RESOURCE UTILIZATION (FIXED QUOTAS)',
          style: TextStyle(
            color: palette.mutedText,
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.6,
          ),
        ),
        const SizedBox(height: 10),
        if (quotas.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: cardSurface,
              borderRadius: BorderRadius.circular(16),
              border: border,
            ),
            child: Text('No quota metrics available yet.',
                style: TextStyle(color: palette.mutedText)),
          )
        else
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: cardSurface,
              borderRadius: BorderRadius.circular(18),
              border: border,
            ),
            child: Column(
              children: [
                for (final q in quotas)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${q.providerName.isNotEmpty ? q.providerName : q.providerId} · ${q.resourceCategory}',
                                style: TextStyle(
                                  color: palette.primaryText,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            Text(
                              '${q.usedAmount.toStringAsFixed(0)}/${q.quotaLimit.toStringAsFixed(0)} ${q.unit}',
                              style: TextStyle(
                                  color: palette.mutedText, fontSize: 12),
                            ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        LinearProgressIndicator(
                          value: q.utilizationRatio,
                          minHeight: 6,
                          borderRadius: BorderRadius.circular(999),
                          color: _blueAccent,
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 16),
        Text(
          'SECURITY AUDIT LOG (${logs.length})',
          style: TextStyle(
            color: palette.mutedText,
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.6,
          ),
        ),
        const SizedBox(height: 8),
        for (final a in logs.take(20))
          Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: cardSurface,
              borderRadius: BorderRadius.circular(12),
              border: border,
            ),
            child: Row(
              children: [
                Icon(
                  a.outcome == 'success'
                      ? CupertinoIcons.checkmark_circle_fill
                      : CupertinoIcons.exclamationmark_circle_fill,
                  size: 16,
                  color: a.outcome == 'success'
                      ? const Color(0xFF22C55E)
                      : Colors.redAccent,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '${a.action} · ${a.targetType} ${a.targetId}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: palette.primaryText,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Text(
                  a.actorId,
                  style: TextStyle(color: palette.mutedText, fontSize: 11),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
