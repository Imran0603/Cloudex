import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:cloudex_ai_core/cloudex_ai_core.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/account_service.dart';
import '../services/cloud_state.dart';
import '../services/cloudex_ai_hub.dart';
import '../services/crp_service.dart';
import '../services/system_notice_service.dart';
import '../theme/app_tokens.dart';
import '../widgets/local_ai_model_store_sheet.dart';
import '../widgets/local_neural_voice_sheet.dart';
import 'ai_vision_admin_screen.dart';

/// Centralized CloudeX AI Core Command Center:
/// - Multi-provider API key management & live token/rate-limit quota inspection
/// - Integrated AI Vision & OCR Engine management
/// - On-Device Offline Local AI (.task / .bin MediaPipe LLM)
/// - Intelligent Model Router & privacy/budget controls
/// - Token usage analytics & zero-knowledge encrypted cross-device vault
class AiCoreSettingsScreen extends StatefulWidget {
  const AiCoreSettingsScreen({super.key});

  @override
  State<AiCoreSettingsScreen> createState() => _AiCoreSettingsScreenState();
}

class _AiCoreSettingsScreenState extends State<AiCoreSettingsScreen> {
  final CloudexAiHub _hub = CloudexAiHub.instance;
  int _tab = 0; // 0 Providers, 1 Routing, 2 Tokens & Quota, 3 Vault
  String? _validatingCredId;
  String? _refreshingQuotaId;
  bool _syncing = false;
  bool _importingLocalModel = false;
  bool _testingLocalModel = false;

  @override
  void initState() {
    super.initState();
    _hub.ensureInitialized().then((_) {
      // Automatically mirror any Cloudflare accounts bound in CRP into AI Core
      if (AccountService.instance.account.isSignedIn) {
        unawaited(CrpService.instance.refreshDashboard());
      }
    });
  }

  String _fmtTokens(int count) {
    if (count >= 1000000) {
      return '${(count / 1000000).toStringAsFixed(2)}M';
    }
    if (count >= 1000) {
      return '${(count / 1000).toStringAsFixed(1)}K';
    }
    return '$count';
  }

  IconData _providerIcon(String providerId) {
    switch (providerId) {
      case 'gemini':
        return CupertinoIcons.sparkles;
      case 'cloudflare_ai':
        return CupertinoIcons.cloud_bolt_fill;
      case 'local_on_device':
        return CupertinoIcons.device_phone_portrait;
      case 'openai':
        return CupertinoIcons.bolt_circle_fill;
      case 'anthropic':
        return CupertinoIcons.chat_bubble_2_fill;
      case 'groq':
        return CupertinoIcons.speedometer;
      case 'openrouter':
        return CupertinoIcons.arrow_branch;
      case 'ollama':
        return CupertinoIcons.desktopcomputer;
      default:
        return CupertinoIcons.globe;
    }
  }

  Color _providerTint(String providerId, Color fallback) {
    switch (providerId) {
      case 'gemini':
        return const Color(0xFF4285F4);
      case 'cloudflare_ai':
        return const Color(0xFFF38020);
      case 'local_on_device':
        return const Color(0xFF10B981);
      case 'openai':
        return const Color(0xFF10A37F);
      case 'anthropic':
        return const Color(0xFFD97757);
      case 'groq':
        return const Color(0xFFF55036);
      case 'openrouter':
        return const Color(0xFF7C3AED);
      case 'ollama':
        return const Color(0xFF0EA5E9);
      default:
        return fallback;
    }
  }

  Future<void> _showAddKeyDialog({String? preselectedProvider}) async {
    final providers = _hub.core.registry.allProviders;
    String selectedProvider = preselectedProvider ?? providers.first.providerId;
    final labelCtrl = TextEditingController(text: 'Primary Key');
    final keyCtrl = TextEditingController();
    final endpointCtrl = TextEditingController();
    bool makePrimary = true;
    String? errorText;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final adapter = _hub.core.registry.getAdapter(selectedProvider)!;
          final isCloudflare = selectedProvider == 'cloudflare_ai';
          final needsEndpoint =
              adapter.requiresCustomEndpoint || adapter.isLocalProvider;
          return AlertDialog(
            title: const Text('Connect AI Provider'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: selectedProvider,
                    decoration: const InputDecoration(labelText: 'Provider'),
                    items: [
                      for (final p in providers)
                        DropdownMenuItem(
                          value: p.providerId,
                          child: Text(p.providerName),
                        ),
                    ],
                    onChanged: (v) {
                      if (v == null) return;
                      setDlg(() {
                        selectedProvider = v;
                        final a = _hub.core.registry.getAdapter(v)!;
                        if (a.isLocalProvider && endpointCtrl.text.isEmpty) {
                          endpointCtrl.text = a.defaultEndpoint;
                        }
                      });
                    },
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: labelCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Key Label',
                      hintText: 'Personal, Work, Backup',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: keyCtrl,
                    obscureText: true,
                    decoration: InputDecoration(
                      labelText: adapter.isLocalProvider
                          ? 'API Key (Optional for local Ollama)'
                          : (isCloudflare ? 'Cloudflare API Token' : 'API Key'),
                      hintText: isCloudflare
                          ? 'Workers AI Read/Run token (same as CRP)'
                          : 'Stored encrypted on device',
                    ),
                  ),
                  if (needsEndpoint) ...[
                    const SizedBox(height: 12),
                    TextField(
                      controller: endpointCtrl,
                      decoration: InputDecoration(
                        labelText: isCloudflare
                            ? 'Cloudflare Account ID'
                            : 'Endpoint URL',
                        hintText: isCloudflare
                            ? '32-char Cloudflare Account ID'
                            : adapter.defaultEndpoint,
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Set as Primary Key'),
                    value: makePrimary,
                    onChanged: (v) => setDlg(() => makePrimary = v ?? true),
                  ),
                  if (errorText != null)
                    Text(
                      errorText!,
                      style: const TextStyle(
                        color: AppSemanticColors.error,
                        fontSize: 12.5,
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () async {
                  if (!adapter.isLocalProvider && keyCtrl.text.trim().isEmpty) {
                    setDlg(() => errorText = 'API key is required.');
                    return;
                  }
                  try {
                    final cred = await _hub.addProviderKey(
                      providerId: selectedProvider,
                      label: labelCtrl.text.trim().isEmpty
                          ? 'Primary Key'
                          : labelCtrl.text.trim(),
                      apiKey: keyCtrl.text.trim(),
                      customEndpoint: endpointCtrl.text.trim().isEmpty
                          ? null
                          : endpointCtrl.text.trim(),
                      makePrimary: makePrimary,
                    );
                    if (ctx.mounted) Navigator.pop(ctx);
                    SystemNoticeService.instance.show(
                      '${adapter.providerName} saved. Checking token quota...',
                      type: SystemNoticeType.success,
                    );
                    await _hub.refreshQuota(cred.id);
                  } catch (e) {
                    setDlg(() => errorText = e.toString());
                  }
                },
                child: const Text('Save Key'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _showRotateDialog(AiProviderCredential cred) async {
    final ctrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Rotate Key: ${cred.label}'),
        content: TextField(
          controller: ctrl,
          obscureText: true,
          decoration: const InputDecoration(
            labelText: 'New API Key',
            hintText: 'Replaces current key and resets status',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              if (ctrl.text.trim().isEmpty) return;
              await _hub.rotateKey(cred.id, ctrl.text.trim());
              if (ctx.mounted) Navigator.pop(ctx);
              SystemNoticeService.instance.show(
                'Key rotated.',
                type: SystemNoticeType.success,
              );
            },
            child: const Text('Rotate'),
          ),
        ],
      ),
    );
  }

  Future<void> _syncVaultPrompt({required bool isRestore}) async {
    final state = Provider.of<CloudState>(context, listen: false);
    if (state.repoId.isEmpty || state.hfToken.isEmpty) {
      SystemNoticeService.instance.show(
        'Connect CloudeX Cloud first to sync AI Vault.',
        type: SystemNoticeType.warning,
      );
      return;
    }
    final passCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isRestore
            ? 'Unlock Encrypted AI Vault'
            : 'Encrypt & Sync AI Vault'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              isRestore
                  ? 'Enter your Vault passphrase to decrypt synced provider keys onto this device.'
                  : 'Keys are encrypted locally (PBKDF2 + CLDXAIV1 MAC) before upload. Plaintext keys never leave your device.',
              style: const TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: passCtrl,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Vault Passphrase (min 4 chars)',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              final pass = passCtrl.text.trim();
              if (pass.length < 4) return;
              Navigator.pop(ctx);
              setState(() => _syncing = true);
              try {
                final ok = isRestore
                    ? await _hub.restoreEncryptedVaultFromCloud(
                        repoId: state.repoId,
                        hfToken: state.hfToken,
                        passphrase: pass,
                      )
                    : await _hub.syncEncryptedVaultToCloud(
                        repoId: state.repoId,
                        hfToken: state.hfToken,
                        passphrase: pass,
                      );
                SystemNoticeService.instance.show(
                  ok
                      ? (isRestore ? 'AI Vault restored.' : 'AI Vault synced.')
                      : (isRestore
                          ? 'No AI Vault found in cloud.'
                          : 'Cloud sync failed.'),
                  type: ok ? SystemNoticeType.success : SystemNoticeType.warning,
                );
              } catch (e) {
                SystemNoticeService.instance.show(
                  e.toString().replaceFirst('Bad state: ', ''),
                  type: SystemNoticeType.error,
                );
              } finally {
                if (mounted) setState(() => _syncing = false);
              }
            },
            child: Text(isRestore ? 'Restore' : 'Encrypt & Sync'),
          ),
        ],
      ),
    );
  }

  Future<void> _pickAndImportLocalModel() async {
    if (_importingLocalModel) return;
    setState(() => _importingLocalModel = true);
    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.any,
        allowMultiple: false,
      );
      final file = picked?.files.firstOrNull;
      final path = file?.path?.trim() ?? '';
      if (path.isEmpty) return;

      final lower = path.toLowerCase();
      if (!lower.endsWith('.litertlm') &&
          !lower.endsWith('.task') &&
          !lower.endsWith('.bin')) {
        SystemNoticeService.instance.show(
          'Pilih .litertlm / .task / .bin',
          type: SystemNoticeType.warning,
        );
        return;
      }

      await _hub.registerLocalLlmModel(
        modelPath: path,
        label: 'Local AI · ${file?.name ?? path.split('/').last}',
        makePrimary: false,
      );
      SystemNoticeService.instance.show(
        'Model Local AI diimport',
        type: SystemNoticeType.success,
      );
    } catch (e) {
      SystemNoticeService.instance.show(
        'Gagal import model local: $e',
        type: SystemNoticeType.error,
      );
    } finally {
      if (mounted) setState(() => _importingLocalModel = false);
    }
  }

  Future<void> _testLocalModel(AiProviderCredential cred) async {
    if (_testingLocalModel) return;
    setState(() => _testingLocalModel = true);
    try {
      final resp = await _hub.core.generateText(
        productId: 'settings',
        taskId: 'local_llm_test',
        prompt: 'Reply in one short friendly sentence confirming you are running offline on this phone.',
        preferredProviderId: 'local_on_device',
        maxOutputTokens: 96,
      );
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('On-Device Local AI Ready'),
          content: Text(
            '${resp.text}\n\nLatency: ${resp.latencyMs} ms · 100% Offline',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Nice'),
            ),
          ],
        ),
      );
    } catch (e) {
      SystemNoticeService.instance.show(
        'Local AI test failed: $e',
        type: SystemNoticeType.error,
      );
    } finally {
      if (mounted) setState(() => _testingLocalModel = false);
    }
  }

  Future<void> _showSelfHostedGatewayDialog(AiBudgetConfig cfg) async {
    final urlCtrl = TextEditingController(text: cfg.gatewayBaseUrl ?? '');
    final tokenCtrl = TextEditingController(text: cfg.gatewayAuthToken ?? '');
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Self-Hosted AI Gateway'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Enter your OpenAI-compatible gateway URL (LiteLLM, OneAPI, vLLM, Ollama proxy, or Cloudflare AI Gateway).',
                style: TextStyle(fontSize: 12.5),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: urlCtrl,
                decoration: const InputDecoration(
                  labelText: 'Gateway Base URL',
                  hintText: 'https://ai.yourdomain.com/v1',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: tokenCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Gateway Bearer Token (optional)',
                  hintText: 'Leave empty if no auth required',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              final url = urlCtrl.text.trim();
              if (url.isEmpty ||
                  (!url.startsWith('http://') && !url.startsWith('https://'))) {
                SystemNoticeService.instance.show(
                  'Enter a valid http:// or https:// gateway URL.',
                  type: SystemNoticeType.warning,
                );
                return;
              }
              await _hub.updateBudgetConfig(
                cfg.copyWith(
                  connectionMode: AiConnectionMode.selfHostedGateway,
                  gatewayBaseUrl: url,
                  gatewayAuthToken: tokenCtrl.text.trim(),
                ),
              );
              if (ctx.mounted) Navigator.pop(ctx);
              SystemNoticeService.instance.show(
                'Self-Hosted AI Gateway saved.',
                type: SystemNoticeType.success,
              );
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final accent = palette.primaryAccent;

    return AnimatedBuilder(
      animation: _hub,
      builder: (context, _) {
        final creds = _hub.core.vault.allCredentials;
        final activeKeys = creds.where((c) => c.isUsable).length;
        final cfg = _hub.core.vault.budgetConfig;
        final usage = _hub.core.usageTracker.summarize(cfg);
        final totalTokens = usage.totalInputTokens + usage.totalOutputTokens;

        return Scaffold(
          backgroundColor: palette.background,
          appBar: AppBar(
            backgroundColor: palette.background,
            elevation: 0,
            scrolledUnderElevation: 0,
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'CloudeX AI Core',
                  style: TextStyle(
                    color: palette.primaryText,
                    fontWeight: FontWeight.w800,
                    fontSize: 19,
                    letterSpacing: -0.3,
                  ),
                ),
                Text(
                  'Shared Engine · Cloud · eLearning · Chat · Tasks',
                  style: TextStyle(
                    color: palette.mutedText,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: _showAddKeyDialog,
                  icon: const Icon(CupertinoIcons.add, size: 16),
                  label: const Text(
                    'Add Key',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
          body: Column(
            children: [
              // Compact live telemetry strip
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: palette.primarySurface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: palette.border),
                  ),
                  child: Row(
                    children: [
                      _heroStat(
                        palette,
                        label: 'Active Keys',
                        value: '$activeKeys',
                        accent: activeKeys > 0
                            ? AppSemanticColors.success
                            : palette.mutedText,
                      ),
                      _verticalDivider(palette),
                      _heroStat(
                        palette,
                        label: 'Tokens Used',
                        value: _fmtTokens(totalTokens),
                        accent: accent,
                      ),
                      _verticalDivider(palette),
                      _heroStat(
                        palette,
                        label: 'Est. Month',
                        value:
                            '\$${usage.currentMonthEstimatedCostUsd.toStringAsFixed(3)}',
                        accent: usage.budgetAlertTriggered
                            ? AppSemanticColors.warning
                            : palette.primaryText,
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: SizedBox(
                  width: double.infinity,
                  child: CupertinoSlidingSegmentedControl<int>(
                    groupValue: _tab,
                    children: const {
                      0: Padding(
                        padding: EdgeInsets.symmetric(vertical: 6),
                        child: Text('Providers', style: TextStyle(fontSize: 12)),
                      ),
                      1: Padding(
                        padding: EdgeInsets.symmetric(vertical: 6),
                        child: Text('Routing', style: TextStyle(fontSize: 12)),
                      ),
                      2: Padding(
                        padding: EdgeInsets.symmetric(vertical: 6),
                        child: Text('Tokens', style: TextStyle(fontSize: 12)),
                      ),
                      3: Padding(
                        padding: EdgeInsets.symmetric(vertical: 6),
                        child: Text('Vault', style: TextStyle(fontSize: 12)),
                      ),
                    },
                    onValueChanged: (v) {
                      if (v != null) setState(() => _tab = v);
                    },
                  ),
                ),
              ),
              Expanded(
                child: IndexedStack(
                  index: _tab,
                  children: [
                    _buildProvidersTab(palette, accent, creds),
                    _buildRoutingTab(palette, accent, cfg),
                    _buildUsageTab(palette, accent, usage, cfg, creds),
                    _buildVaultTab(palette, accent),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _heroStat(
    AppPalette palette, {
    required String label,
    required String value,
    required Color accent,
  }) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: TextStyle(
              color: accent,
              fontSize: 18,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(
              color: palette.mutedText,
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _verticalDivider(AppPalette palette) {
    return Container(
      width: 1,
      height: 28,
      margin: const EdgeInsets.symmetric(horizontal: 12),
      color: palette.border,
    );
  }

  Widget _buildProvidersTab(
    AppPalette palette,
    Color accent,
    List<AiProviderCredential> creds,
  ) {
    final providers = _hub.core.registry.allProviders;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
      children: [
        // Integrated AI Vision & OCR Studio Card (moved here from Settings)
        InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => Navigator.push(
            context,
            CupertinoPageRoute(builder: (_) => const AiVisionAdminScreen()),
          ),
          child: Container(
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(
              color: palette.primarySurface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: accent.withValues(alpha: 0.35)),
            ),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Icon(
                    CupertinoIcons.eye_fill,
                    color: accent,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'AI Vision & Indexing Engine',
                        style: TextStyle(
                          color: palette.primaryText,
                          fontWeight: FontWeight.w700,
                          fontSize: 14.5,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Manage on-device OCR, semantic tagging, and cloud photo indexing inside AI Core.',
                        style: TextStyle(
                          color: palette.secondaryText,
                          fontSize: 12,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  CupertinoIcons.chevron_right,
                  color: palette.mutedText,
                  size: 16,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        _buildOnDeviceLocalAiCard(
          palette,
          creds.where((c) => c.providerId == 'local_on_device').firstOrNull,
        ),
        const SizedBox(height: 16),
        Text(
          'CONNECTED AI PROVIDERS',
          style: TextStyle(
            color: palette.mutedText,
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.8,
          ),
        ),
        const SizedBox(height: 10),
        for (final p in providers) ...[
          _buildProviderSection(
            palette,
            accent,
            p,
            creds.where((c) => c.providerId == p.providerId).toList(),
          ),
          const SizedBox(height: 12),
        ],
      ],
    );
  }

  Widget _buildProviderSection(
    AppPalette palette,
    Color accent,
    AiProviderAdapter adapter,
    List<AiProviderCredential> keys,
  ) {
    final tint = _providerTint(adapter.providerId, accent);
    final activeCount = keys.where((k) => k.isUsable).length;
    final usedByProvider =
        _hub.core.usageTracker.tokensUsedForProvider(adapter.providerId);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: palette.primarySurface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: activeCount > 0
              ? tint.withValues(alpha: 0.35)
              : palette.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: tint.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(_providerIcon(adapter.providerId),
                    color: tint, size: 19),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      adapter.providerName,
                      style: TextStyle(
                        color: palette.primaryText,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      '${adapter.models.length} models · $activeCount active · ${_fmtTokens(usedByProvider)} tok used',
                      style: TextStyle(
                        color: palette.mutedText,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
              TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: tint,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                ),
                onPressed: () =>
                    _showAddKeyDialog(preselectedProvider: adapter.providerId),
                icon: const Icon(CupertinoIcons.add, size: 15),
                label: const Text(
                  'Key',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
                ),
              ),
            ],
          ),
          if (keys.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final m in adapter.models)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(
                        color: palette.secondarySurface,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '${m.displayName} (${_fmtTokens(m.contextWindow)} ctx)',
                        style: TextStyle(
                          color: palette.secondaryText,
                          fontSize: 11,
                        ),
                      ),
                    ),
                ],
              ),
            )
          else
            for (final k in keys) _buildCredentialCard(palette, tint, k),
        ],
      ),
    );
  }

  Widget _buildCredentialCard(
    AppPalette palette,
    Color tint,
    AiProviderCredential k,
  ) {
    final quota = _hub.quotaFor(k.id);
    final statusColor = switch (k.status) {
      AiCredentialStatus.valid => AppSemanticColors.success,
      AiCredentialStatus.rateLimited => AppSemanticColors.warning,
      AiCredentialStatus.invalid || AiCredentialStatus.revoked =>
        AppSemanticColors.error,
      AiCredentialStatus.unverified => palette.mutedText,
    };

    return Container(
      margin: const EdgeInsets.only(top: 11),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: palette.secondarySurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palette.border.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: statusColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      k.label,
                      style: TextStyle(
                        color: palette.primaryText,
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                      ),
                    ),
                    Text(
                      '${k.maskedKey} · ${k.status.name.toUpperCase()}',
                      style: TextStyle(
                        color: palette.mutedText,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
              if (k.isPrimary)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: tint.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    'Primary',
                    style: TextStyle(
                      color: tint,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              const SizedBox(width: 6),
              Switch.adaptive(
                value: k.isEnabled,
                onChanged: (v) => _hub.setKeyEnabled(k.id, v),
              ),
            ],
          ),
          // Live Token Limit & Quota Meter
          const SizedBox(height: 10),
          _buildQuotaBox(palette, tint, k, quota),
          const SizedBox(height: 10),
          Wrap(
            spacing: 7,
            runSpacing: 6,
            children: [
              _miniActionBtn(
                palette,
                label: _validatingCredId == k.id ? 'Checking...' : 'Validate',
                icon: CupertinoIcons.checkmark_shield,
                onTap: _validatingCredId == k.id
                    ? null
                    : () async {
                        setState(() => _validatingCredId = k.id);
                        final ok = await _hub.validateKey(k.id);
                        if (mounted) setState(() => _validatingCredId = null);
                        SystemNoticeService.instance.show(
                          ok
                              ? '${k.label} valid & quota updated.'
                              : '${k.label} validation failed.',
                          type: ok
                              ? SystemNoticeType.success
                              : SystemNoticeType.error,
                        );
                      },
              ),
              _miniActionBtn(
                palette,
                label:
                    _refreshingQuotaId == k.id ? 'Fetching...' : 'Check Quota',
                icon: CupertinoIcons.gauge,
                onTap: _refreshingQuotaId == k.id
                    ? null
                    : () async {
                        setState(() => _refreshingQuotaId = k.id);
                        final snap = await _hub.refreshQuota(k.id);
                        if (mounted) setState(() => _refreshingQuotaId = null);
                        SystemNoticeService.instance.show(
                          snap != null
                              ? 'Live quota updated (${snap.sourceLabel}).'
                              : 'Provider did not return quota data. Check key.',
                          type: snap != null
                              ? SystemNoticeType.success
                              : SystemNoticeType.warning,
                        );
                      },
              ),
              if (!k.isPrimary)
                _miniActionBtn(
                  palette,
                  label: 'Primary',
                  icon: CupertinoIcons.star,
                  onTap: () => _hub.setPrimaryKey(k.id),
                ),
              _miniActionBtn(
                palette,
                label: 'Rotate',
                icon: CupertinoIcons.refresh,
                onTap: () => _showRotateDialog(k),
              ),
              _miniActionBtn(
                palette,
                label: 'Delete',
                icon: CupertinoIcons.trash,
                isDestructive: true,
                onTap: () => _hub.deleteKey(k.id),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildQuotaBox(
    AppPalette palette,
    Color tint,
    AiProviderCredential cred,
    AiQuotaSnapshot? quota,
  ) {
    if (quota == null) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: palette.primarySurface,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          'Tap "Check Quota" to read live token limits, rate limits, or credit balance from this provider.',
          style: TextStyle(color: palette.mutedText, fontSize: 11.5),
        ),
      );
    }

    final tpmRatio = quota.tokenRemainingRatio;
    final creditRatio = quota.creditRemainingRatio;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: palette.primarySurface,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: palette.border.withValues(alpha: 0.7)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(CupertinoIcons.chart_bar_alt_fill, size: 13, color: tint),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Live Quota · ${quota.sourceLabel}',
                  style: TextStyle(
                    color: palette.primaryText,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (quota.tierLabel != null)
                Text(
                  quota.tierLabel!,
                  style: TextStyle(
                    color: tint,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          if (quota.tokenLimitPerMin != null) ...[
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Tokens / min remaining',
                  style: TextStyle(color: palette.secondaryText, fontSize: 11.5),
                ),
                Text(
                  '${_fmtTokens(quota.tokensRemainingPerMin ?? 0)} / ${_fmtTokens(quota.tokenLimitPerMin!)}',
                  style: TextStyle(
                    color: palette.primaryText,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            if (tpmRatio != null) ...[
              const SizedBox(height: 4),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  value: tpmRatio,
                  minHeight: 5,
                  backgroundColor: palette.border,
                  color: tpmRatio < 0.2 ? AppSemanticColors.warning : tint,
                ),
              ),
            ],
            const SizedBox(height: 6),
          ],
          if (quota.creditLimitUsd != null || quota.creditUsedUsd != null) ...[
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Provider Credit Balance',
                  style: TextStyle(color: palette.secondaryText, fontSize: 11.5),
                ),
                Text(
                  quota.creditLimitUsd != null
                      ? '\$${(quota.creditRemainingUsd ?? 0).toStringAsFixed(3)} / \$${quota.creditLimitUsd!.toStringAsFixed(2)}'
                      : 'Used \$${(quota.creditUsedUsd ?? 0).toStringAsFixed(4)}',
                  style: TextStyle(
                    color: palette.primaryText,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            if (creditRatio != null) ...[
              const SizedBox(height: 4),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  value: creditRatio,
                  minHeight: 5,
                  backgroundColor: palette.border,
                  color: creditRatio < 0.2
                      ? AppSemanticColors.error
                      : AppSemanticColors.success,
                ),
              ),
            ],
            const SizedBox(height: 6),
          ],
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              if (quota.modelInputTokenLimit != null)
                Text(
                  'Context: ${_fmtTokens(quota.modelInputTokenLimit!)} in',
                  style: TextStyle(color: palette.secondaryText, fontSize: 11.5),
                ),
              if (quota.modelOutputTokenLimit != null)
                Text(
                  'Max Out: ${_fmtTokens(quota.modelOutputTokenLimit!)}',
                  style: TextStyle(color: palette.secondaryText, fontSize: 11.5),
                ),
              if (quota.requestLimitPerMin != null)
                Text(
                  quota.requestsRemainingPerMin != null
                      ? 'RPM: ${quota.requestsRemainingPerMin}/${quota.requestLimitPerMin}'
                      : 'RPM Limit: ${quota.requestLimitPerMin}/min',
                  style: TextStyle(color: palette.secondaryText, fontSize: 11.5),
                ),
              if (quota.resetHint != null && quota.resetHint!.isNotEmpty)
                Text(
                  'Reset: ${quota.resetHint}',
                  style: TextStyle(color: palette.mutedText, fontSize: 11),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _miniActionBtn(
    AppPalette palette, {
    required String label,
    required IconData icon,
    VoidCallback? onTap,
    bool isDestructive = false,
  }) {
    final fg = isDestructive ? AppSemanticColors.error : palette.primaryText;
    return InkWell(
      borderRadius: BorderRadius.circular(9),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: palette.primarySurface,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(
            color: isDestructive
                ? AppSemanticColors.error.withValues(alpha: 0.3)
                : palette.border,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13, color: fg),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                color: fg,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOnDeviceLocalAiCard(
    AppPalette palette,
    AiProviderCredential? localCred,
  ) {
    const localColor = Color(0xFF10B981);
    final modelPath = (localCred?.customEndpoint ?? '').trim();
    final modelName =
        modelPath.isNotEmpty ? modelPath.split('/').last : 'No model loaded';

    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: palette.primarySurface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: localCred != null
              ? localColor.withValues(alpha: 0.45)
              : palette.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: localColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: const Icon(
                  CupertinoIcons.device_phone_portrait,
                  color: localColor,
                  size: 22,
                ),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          'On-Device Local AI',
                          style: TextStyle(
                            color: palette.primaryText,
                            fontWeight: FontWeight.w800,
                            fontSize: 14.5,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: localColor.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: const Text(
                            '100% OFFLINE',
                            style: TextStyle(
                              color: localColor,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      localCred != null
                          ? 'Active file: $modelName'
                          : 'Universal offline engine: .litertlm, .task & .bin (Qwen 3, Gemma 3/4, Phi-4, SmolLM3, DeepSeek).',
                      style: TextStyle(
                        color: palette.secondaryText,
                        fontSize: 12,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: localColor,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(11),
                  ),
                ),
                onPressed: () => LocalAiModelStoreSheet.show(context),
                icon: const Icon(CupertinoIcons.cloud_download_fill, size: 16),
                label: const Text(
                  'Model Store (Download)',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: palette.primaryText,
                  side: BorderSide(color: palette.border),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(11),
                  ),
                ),
                onPressed: () => LocalNeuralVoiceSheet.show(context),
                icon: const Icon(CupertinoIcons.waveform, size: 16),
                label: const Text(
                  'Suara Neural (7 Bahasa)',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: palette.primaryText,
                  side: BorderSide(color: palette.border),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(11),
                  ),
                ),
                onPressed: _importingLocalModel ? null : _pickAndImportLocalModel,
                icon: _importingLocalModel
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(CupertinoIcons.folder_badge_plus, size: 16),
                label: Text(
                  localCred != null ? 'Tukar Fail' : 'Import Fail AI',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (localCred != null) ...[
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: palette.primaryText,
                    side: BorderSide(color: palette.border),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 9,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(11),
                    ),
                  ),
                  onPressed: _testingLocalModel
                      ? null
                      : () => _testLocalModel(localCred),
                  icon: _testingLocalModel
                      ? const SizedBox(
                          width: 13,
                          height: 13,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(CupertinoIcons.play_fill, size: 14),
                  label: const Text(
                    'Test Offline',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: palette.secondaryText,
                    side: BorderSide(color: palette.border),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 9,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(11),
                    ),
                  ),
                  onPressed: () async {
                    await _hub.unloadLocalLlm();
                    SystemNoticeService.instance.show(
                      'Local AI model unloaded from RAM.',
                      type: SystemNoticeType.info,
                    );
                  },
                  icon: const Icon(CupertinoIcons.eject_fill, size: 14),
                  label: const Text(
                    'Free RAM',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildRoutingTab(
    AppPalette palette,
    Color accent,
    AiBudgetConfig cfg,
  ) {
    final providers = _hub.core.registry.allProviders;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
      children: [
        _sectionCard(
          palette,
          title: 'Connection & Security Mode',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final mode in AiConnectionMode.values)
                RadioListTile<AiConnectionMode>(
                  contentPadding: EdgeInsets.zero,
                  value: mode,
                  groupValue: cfg.connectionMode,
                  title: Text(
                    switch (mode) {
                      AiConnectionMode.clientSideByok => 'Client-Side BYOK',
                      AiConnectionMode.hostedGateway => 'Hosted AI Gateway',
                      AiConnectionMode.selfHostedGateway =>
                        'Self-Hosted AI Gateway',
                    },
                    style: TextStyle(
                      color: palette.primaryText,
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                    ),
                  ),
                  subtitle: Text(
                    switch (mode) {
                      AiConnectionMode.clientSideByok =>
                        'Device calls your API keys directly (or local offline model). Server never sees plaintext keys.',
                      AiConnectionMode.hostedGateway =>
                        'Routes via CloudeX CRP Workers AI pool (cloudex.bytex.work) — works even without personal API keys.',
                      AiConnectionMode.selfHostedGateway =>
                        'Routes through your own OpenAI-compatible gateway (LiteLLM, OneAPI, vLLM, Ollama proxy).',
                    },
                    style: TextStyle(color: palette.secondaryText, fontSize: 12),
                  ),
                  onChanged: (v) {
                    if (v != null) {
                      _hub.updateBudgetConfig(cfg.copyWith(connectionMode: v));
                    }
                  },
                ),
              if (cfg.connectionMode == AiConnectionMode.hostedGateway) ...[
                const SizedBox(height: 6),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: const Color(0xFF10B981).withValues(alpha: 0.35),
                    ),
                  ),
                  child: const Row(
                    children: [
                      Icon(
                        CupertinoIcons.checkmark_shield_fill,
                        color: Color(0xFF10B981),
                        size: 16,
                      ),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Active · Routing via cloudex.bytex.work/api/crp/ai/v1',
                          style: TextStyle(
                            color: Color(0xFF10B981),
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (cfg.connectionMode == AiConnectionMode.selfHostedGateway) ...[
                const SizedBox(height: 6),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: palette.elevatedSurface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: palette.border),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              (cfg.gatewayBaseUrl ?? '').trim().isNotEmpty
                                  ? cfg.gatewayBaseUrl!.trim()
                                  : 'No gateway URL configured yet',
                              style: TextStyle(
                                color: (cfg.gatewayBaseUrl ?? '').trim().isNotEmpty
                                    ? palette.primaryText
                                    : palette.mutedText,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              (cfg.gatewayAuthToken ?? '').trim().isNotEmpty
                                  ? 'Bearer token configured'
                                  : 'No auth token (open gateway)',
                              style: TextStyle(
                                color: palette.secondaryText,
                                fontSize: 11.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: accent,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                        ),
                        onPressed: () => _showSelfHostedGatewayDialog(cfg),
                        child: const Text(
                          'Configure',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        _sectionCard(
          palette,
          title: 'Intelligent Model Router Policies',
          child: Column(
            children: [
              DropdownButtonFormField<String?>(
                initialValue: cfg.defaultProviderId,
                decoration: const InputDecoration(
                  labelText: 'Preferred Default Provider',
                ),
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('Automatic (Best Model per Task)'),
                  ),
                  for (final p in providers)
                    DropdownMenuItem<String?>(
                      value: p.providerId,
                      child: Text(p.providerName),
                    ),
                ],
                onChanged: (v) => _hub.updateBudgetConfig(
                  v == null
                      ? cfg.copyWith(clearDefaultProvider: true)
                      : cfg.copyWith(defaultProviderId: v),
                ),
              ),
              const SizedBox(height: 8),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('Auto-Pilih Model Ikut Kepandaian Task'),
                subtitle: const Text(
                  'Automatik pilih model terbaik untuk Coding, Reasoning, Bahasa, JSON Task & Ringkasan (Cloud API Key & Multi-Model Local AI).',
                ),
                value: cfg.autoRouteByTaskSpecialty,
                onChanged: (v) => _hub.updateBudgetConfig(
                  cfg.copyWith(autoRouteByTaskSpecialty: v),
                ),
              ),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('Allow Paid Providers'),
                subtitle: const Text(
                  'If off, router strictly uses free-tier or local models.',
                ),
                value: cfg.allowPaidProviders,
                onChanged: (v) => _hub
                    .updateBudgetConfig(cfg.copyWith(allowPaidProviders: v)),
              ),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('Local-Only Privacy Mode'),
                subtitle: const Text(
                  'Send requests only to On-Device Local AI & local Ollama models.',
                ),
                value: cfg.localOnlyPrivacy,
                onChanged: (v) =>
                    _hub.updateBudgetConfig(cfg.copyWith(localOnlyPrivacy: v)),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Monthly Budget Cap: \$${cfg.monthlyBudgetLimitUsd.toStringAsFixed(0)}',
                      style: TextStyle(
                        color: palette.primaryText,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              Slider(
                value: cfg.monthlyBudgetLimitUsd.clamp(0, 200),
                min: 0,
                max: 200,
                divisions: 40,
                label: '\$${cfg.monthlyBudgetLimitUsd.toStringAsFixed(0)}',
                onChanged: (v) => _hub.updateBudgetConfig(
                  cfg.copyWith(monthlyBudgetLimitUsd: v),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _buildSharedBrainCard(palette, accent, cfg),
      ],
    );
  }

  Future<void> _showAddTrainingExampleDialog() async {
    final promptCtrl = TextEditingController();
    final answerCtrl = TextEditingController();

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Ajar AI (Contoh Latihan)'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Masukkan pasangan Soalan → Jawapan Betul. AI akan terus guna contoh ini secara automatik & sedia dieksport ke .jsonl.',
                style: TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: promptCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Contoh Soalan',
                  hintText: 'cth: hi, cakap melayu tak?',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: answerCtrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Jawapan Betul (BM Malaysia)',
                  hintText: 'cth: Hai! Boleh je, nak sembang pasal apa?',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Simpan'),
          ),
        ],
      ),
    );

    final q = promptCtrl.text.trim();
    final a = answerCtrl.text.trim();
    promptCtrl.dispose();
    answerCtrl.dispose();

    if (saved == true && q.isNotEmpty && a.isNotEmpty) {
      await _hub.teachAiExample(
        prompt: q,
        idealResponse: a,
        source: 'manual',
      );
      SystemNoticeService.instance.show(
        'AI dilatih!',
        type: SystemNoticeType.success,
      );
    }
  }

  Future<void> _exportTrainingDatasetJsonl() async {
    try {
      final jsonl = _hub.exportTrainingDatasetJsonl();
      if (jsonl.trim().isEmpty) {
        SystemNoticeService.instance.show(
          'Tiada data latihan',
          type: SystemNoticeType.warning,
        );
        return;
      }
      final ts = DateTime.now().millisecondsSinceEpoch;
      final savedPath = await FilePicker.platform.saveFile(
        dialogTitle: 'Export Dataset Latihan AI (.jsonl)',
        fileName: 'cloudex_ai_training_$ts.jsonl',
        bytes: Uint8List.fromList(utf8.encode(jsonl)),
      );
      if (savedPath != null && savedPath.isNotEmpty) {
        SystemNoticeService.instance.show(
          'Dataset .jsonl disimpan',
          type: SystemNoticeType.success,
        );
      }
    } catch (e) {
      SystemNoticeService.instance.show(
        'Gagal export .jsonl',
        type: SystemNoticeType.error,
      );
    }
  }

  Future<void> _showAddSharedMemoryDialog() async {
    final topicCtrl = TextEditingController(text: 'Preferensi');
    final contentCtrl = TextEditingController();
    bool pinned = true;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Tambah Memori Otak AI'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Semua AI (Cloud API Key & Local AI) akan ingat fakta ini secara automatik tanpa perlu ulang semula.',
                  style: TextStyle(fontSize: 12.5),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: topicCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Topik',
                    hintText: 'Contoh: Bahasa, Projek, Jadual',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: contentCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Fakta / Konteks',
                    hintText:
                        'Contoh: Sentiasa jawab dalam Bahasa Melayu yang ringkas dan padat.',
                  ),
                ),
                const SizedBox(height: 6),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Pin Sentiasa Aktif'),
                  subtitle: const Text(
                    'Disertakan dalam setiap prompt penting.',
                    style: TextStyle(fontSize: 11.5),
                  ),
                  value: pinned,
                  onChanged: (v) => setDlg(() => pinned = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () async {
                final text = contentCtrl.text.trim();
                if (text.isEmpty) return;
                await _hub.addSharedMemory(
                  topic: topicCtrl.text.trim(),
                  content: text,
                  pinned: pinned,
                );
                if (ctx.mounted) Navigator.pop(ctx);
                SystemNoticeService.instance.show(
                  'Memori disimpan dalam Otak AI Kongsi.',
                  type: SystemNoticeType.success,
                );
              },
              child: const Text('Simpan'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSharedBrainCard(
    AppPalette palette,
    Color accent,
    AiBudgetConfig cfg,
  ) {
    final brain = _hub.core.sharedBrain;
    final profile = brain.behaviorProfile;
    final memories = brain.memories;

    return _sectionCard(
      palette,
      title: 'Shared AI Brain & Adaptive Learning',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Belajar Automatik dari User (Adaptive AI)'),
            subtitle: const Text(
              'AI belajar bahasa, gaya jawapan, topik & fakta penting dari perbualan serta 👍/👎 (0 token ekstra, auto-sync terenkripsi dalam akaun).',
            ),
            value: profile.enabled,
            onChanged: (v) => _hub.setAdaptiveLearningEnabled(v),
          ),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Kongsi Satu Otak Memori (Semua AI)'),
            subtitle: const Text(
              'Semua AI (API Key & Local AI) berkongsi memori fakta yang sama supaya tak perlu ulang konteks.',
            ),
            value: cfg.enableSharedMemory,
            onChanged: (v) =>
                _hub.updateBudgetConfig(cfg.copyWith(enableSharedMemory: v)),
          ),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Shared Response Cache (Jimat Token)'),
            subtitle: const Text(
              'Guna semula jawapan tersimpan (0 token, 0ms) jika soalan sama pernah dijawab oleh mana-mana AI.',
            ),
            value: cfg.enableSharedResponseCache,
            onChanged: (v) => _hub.updateBudgetConfig(
              cfg.copyWith(enableSharedResponseCache: v),
            ),
          ),
          if (profile.enabled) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: accent.withValues(alpha: 0.25)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(CupertinoIcons.sparkles, size: 14, color: accent),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Apa AI Dah Belajar Tentang Aku',
                          style: TextStyle(
                            color: palette.primaryText,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Text(
                        '${profile.totalInteractions} interaksi',
                        style: TextStyle(
                          color: accent,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '• Bahasa: ${profile.preferredLanguageLabel}\n'
                    '• Gaya: ${profile.preferredStyleLabel}\n'
                    '• Maklum balas: 👍 ${profile.positiveFeedbackCount} · 👎 ${profile.negativeFeedbackCount} · Latihan: ${brain.trainingExamples.length} contoh'
                    '${profile.topTopics.isNotEmpty ? '\n• Topik kerap: ${profile.topTopics.join(", ")}' : ''}',
                    style: TextStyle(
                      color: palette.secondaryText,
                      fontSize: 11.5,
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: palette.elevatedSurface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: palette.border),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _brainStat(palette, '${memories.length}', 'Memori'),
                _brainStat(
                  palette,
                  '${brain.trainingExamples.length}',
                  'Latihan',
                ),
                _brainStat(palette, '${brain.totalCacheHits}x', 'Cache Hit'),
                _brainStat(
                  palette,
                  _fmtTokens(brain.totalTokensSaved),
                  'Token Jimat',
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                ),
                onPressed: _showAddTrainingExampleDialog,
                icon: const Icon(CupertinoIcons.pencil_circle, size: 15),
                label: const Text(
                  'Ajar AI',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: accent,
                  side: BorderSide(color: accent.withValues(alpha: 0.45)),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                ),
                onPressed: brain.trainingExamples.isEmpty
                    ? null
                    : _exportTrainingDatasetJsonl,
                icon: const Icon(CupertinoIcons.arrow_down_doc, size: 14),
                label: const Text(
                  'Export .jsonl',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: palette.primaryText,
                  side: BorderSide(color: palette.border),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                ),
                onPressed: _showAddSharedMemoryDialog,
                icon: const Icon(CupertinoIcons.add, size: 14),
                label: const Text(
                  'Tambah Memori',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: palette.secondaryText,
                  side: BorderSide(color: palette.border),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                ),
                onPressed: profile.totalInteractions == 0 &&
                        profile.positiveFeedbackCount == 0 &&
                        profile.negativeFeedbackCount == 0
                    ? null
                    : () async {
                        await _hub.resetAdaptiveLearning();
                        SystemNoticeService.instance.show(
                          'Profil AI direset',
                          type: SystemNoticeType.info,
                        );
                      },
                icon: const Icon(CupertinoIcons.refresh, size: 14),
                label: const Text(
                  'Reset Profil AI',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: palette.secondaryText,
                  side: BorderSide(color: palette.border),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                ),
                onPressed: brain.cacheEntryCount == 0
                    ? null
                    : () async {
                        await _hub.clearSharedResponseCache();
                        SystemNoticeService.instance.show(
                          'Cache dikosongkan',
                          type: SystemNoticeType.info,
                        );
                      },
                icon: const Icon(CupertinoIcons.trash, size: 14),
                label: const Text(
                  'Kosongkan Cache',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          if (memories.isNotEmpty) ...[
            const SizedBox(height: 12),
            for (final m in memories.take(10))
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: palette.elevatedSurface,
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(
                    color: m.pinned
                        ? accent.withValues(alpha: 0.4)
                        : palette.border,
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${m.pinned ? '📌 ' : ''}${m.topic}',
                            style: TextStyle(
                              color: palette.primaryText,
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            m.content,
                            style: TextStyle(
                              color: palette.secondaryText,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: m.pinned ? 'Unpin' : 'Pin',
                      icon: Icon(
                        m.pinned
                            ? CupertinoIcons.pin_fill
                            : CupertinoIcons.pin,
                        size: 16,
                        color: m.pinned ? accent : palette.mutedText,
                      ),
                      onPressed: () => _hub.toggleSharedMemoryPin(m.id),
                    ),
                    IconButton(
                      tooltip: 'Padam memori',
                      icon: const Icon(
                        CupertinoIcons.trash,
                        size: 16,
                        color: AppSemanticColors.error,
                      ),
                      onPressed: () => _hub.deleteSharedMemory(m.id),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _brainStat(AppPalette palette, String value, String label) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: TextStyle(
            color: palette.primaryText,
            fontWeight: FontWeight.w800,
            fontSize: 14,
          ),
        ),
        Text(
          label,
          style: TextStyle(
            color: palette.mutedText,
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }

  Widget _buildUsageTab(
    AppPalette palette,
    Color accent,
    AiUsageSummary usage,
    AiBudgetConfig cfg,
    List<AiProviderCredential> creds,
  ) {
    final totalTok = usage.totalInputTokens + usage.totalOutputTokens;
    final inRatio = totalTok > 0 ? usage.totalInputTokens / totalTok : 0.5;
    final budgetRatio = cfg.monthlyBudgetLimitUsd > 0
        ? (usage.currentMonthEstimatedCostUsd / cfg.monthlyBudgetLimitUsd)
            .clamp(0.0, 1.0)
        : 0.0;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
      children: [
        _sectionCard(
          palette,
          title: 'Token Consumption Breakdown',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '${_fmtTokens(totalTok)} total tokens',
                    style: TextStyle(
                      color: palette.primaryText,
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    '${usage.totalRequests} requests',
                    style: TextStyle(color: palette.mutedText, fontSize: 12.5),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: SizedBox(
                  height: 8,
                  child: Row(
                    children: [
                      Expanded(
                        flex: (inRatio * 100).round().clamp(1, 99),
                        child: Container(color: accent),
                      ),
                      Expanded(
                        flex: ((1 - inRatio) * 100).round().clamp(1, 99),
                        child: Container(color: const Color(0xFF10A37F)),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  _legendDot(palette, accent,
                      'Input: ${_fmtTokens(usage.totalInputTokens)}'),
                  const SizedBox(width: 16),
                  _legendDot(palette, const Color(0xFF10A37F),
                      'Output: ${_fmtTokens(usage.totalOutputTokens)}'),
                ],
              ),
              const SizedBox(height: 12),
              _kvRow(palette, 'Successful / Failed',
                  '${usage.successfulRequests} / ${usage.failedRequests}'),
              _kvRow(palette, 'Rate-Limit Events (429)',
                  '${usage.rateLimitEvents}'),
              _kvRow(palette, 'Estimated Cost (Month)',
                  '\$${usage.currentMonthEstimatedCostUsd.toStringAsFixed(4)} / \$${cfg.monthlyBudgetLimitUsd.toStringAsFixed(0)}'),
              const SizedBox(height: 6),
              LinearProgressIndicator(
                value: budgetRatio,
                minHeight: 5,
                borderRadius: BorderRadius.circular(99),
                backgroundColor: palette.border,
                color: usage.budgetAlertTriggered
                    ? AppSemanticColors.warning
                    : accent,
              ),
              const SizedBox(height: 8),
              Text(
                'Note: Token counts come directly from provider API responses. Estimated USD cost is calculated from published model rates and is not an official invoice.',
                style: TextStyle(color: palette.mutedText, fontSize: 11.5),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _sectionCard(
          palette,
          title: 'Live Provider Token Limits',
          child: creds.isEmpty
              ? Text(
                  'Add an API key in Providers to inspect live token limits and rate-limit headers.',
                  style: TextStyle(color: palette.mutedText, fontSize: 12.5),
                )
              : Column(
                  children: [
                    for (final c in creds) ...[
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${c.providerId.toUpperCase()} · ${c.label}',
                                    style: TextStyle(
                                      color: palette.primaryText,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                                TextButton(
                                  onPressed: _refreshingQuotaId == c.id
                                      ? null
                                      : () async {
                                          setState(
                                              () => _refreshingQuotaId = c.id);
                                          await _hub.refreshQuota(c.id);
                                          if (mounted) {
                                            setState(() =>
                                                _refreshingQuotaId = null);
                                          }
                                        },
                                  child: Text(_refreshingQuotaId == c.id
                                      ? 'Checking...'
                                      : 'Refresh'),
                                ),
                              ],
                            ),
                            _buildQuotaBox(
                              palette,
                              _providerTint(c.providerId, accent),
                              c,
                              _hub.quotaFor(c.id),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
        ),
        const SizedBox(height: 12),
        _sectionCard(
          palette,
          title: 'Requests by Ecosystem Product',
          child: usage.requestsByProduct.isEmpty
              ? Text('No requests recorded yet.',
                  style: TextStyle(color: palette.mutedText, fontSize: 12.5))
              : Column(
                  children: [
                    for (final e in usage.requestsByProduct.entries)
                      _kvRow(palette, e.key, '${e.value} req'),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _legendDot(AppPalette palette, Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(
            color: palette.secondaryText,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }

  Widget _buildVaultTab(AppPalette palette, Color accent) {
    final devices = _hub.core.vault.authorizedDevices;
    final events = _hub.core.vault.securityEvents;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
      children: [
        _sectionCard(
          palette,
          title: 'Zero-Knowledge Cloud Sync (CLDXAIV1)',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Encrypt all configured provider keys with a passphrase and sync across your authorized CloudeX devices.',
                style: TextStyle(
                  color: palette.secondaryText,
                  fontSize: 12.5,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _syncing
                          ? null
                          : () => _syncVaultPrompt(isRestore: false),
                      icon: const Icon(CupertinoIcons.cloud_upload, size: 17),
                      label: Text(_syncing ? 'Syncing...' : 'Encrypt & Sync'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _syncing
                          ? null
                          : () => _syncVaultPrompt(isRestore: true),
                      icon: const Icon(CupertinoIcons.cloud_download, size: 17),
                      label: const Text('Unlock & Restore'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _sectionCard(
          palette,
          title: 'Authorized Devices (${devices.length})',
          child: Column(
            children: [
              for (final d in devices)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    CupertinoIcons.device_phone_portrait,
                    color: d.revoked ? palette.mutedText : accent,
                  ),
                  title: Text(
                    d.deviceName,
                    style: TextStyle(
                      color: palette.primaryText,
                      fontWeight: FontWeight.w600,
                      fontSize: 13.5,
                    ),
                  ),
                  subtitle: Text(
                    '${d.deviceId} · ${d.revoked ? 'Revoked' : 'Authorized'}',
                    style: TextStyle(color: palette.mutedText, fontSize: 11.5),
                  ),
                  trailing: d.revoked
                      ? null
                      : TextButton(
                          onPressed: () => _hub.revokeDevice(d.deviceId),
                          child: const Text(
                            'Revoke',
                            style: TextStyle(color: AppSemanticColors.error),
                          ),
                        ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _sectionCard(
          palette,
          title: 'Security Audit Log',
          child: events.isEmpty
              ? Text('No audit events yet.',
                  style: TextStyle(color: palette.mutedText, fontSize: 12.5))
              : Column(
                  children: [
                    for (final ev in events.take(15))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 7),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Text(
                                '${ev.action}: ${ev.detail}',
                                style: TextStyle(
                                  color: palette.secondaryText,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
        const SizedBox(height: 14),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: AppSemanticColors.error,
            side: const BorderSide(color: AppSemanticColors.error),
            padding: const EdgeInsets.symmetric(vertical: 12),
          ),
          onPressed: () async {
            await _hub.wipeAllCredentials();
            SystemNoticeService.instance.show(
              'All AI credentials wiped.',
              type: SystemNoticeType.warning,
            );
          },
          icon: const Icon(CupertinoIcons.trash, size: 17),
          label: const Text('Wipe All AI Credentials on Device'),
        ),
      ],
    );
  }

  Widget _sectionCard(
    AppPalette palette, {
    required String title,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: palette.primarySurface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              color: palette.primaryText,
              fontWeight: FontWeight.w700,
              fontSize: 15,
            ),
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }

  Widget _kvRow(AppPalette palette, String k, String v) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3.5),
      child: Row(
        children: [
          Expanded(
            child: Text(
              k,
              style: TextStyle(color: palette.secondaryText, fontSize: 13),
            ),
          ),
          Text(
            v,
            style: TextStyle(
              color: palette.primaryText,
              fontWeight: FontWeight.w700,
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }
}
