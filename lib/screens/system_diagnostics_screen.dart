import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/account_service.dart';
import '../services/backend_gateway_service.dart';
import '../services/cloud_op_queue.dart';
import '../services/cloud_state.dart';
import '../services/hf_service.dart';
import '../services/learn_service.dart';
import '../services/messenger_service.dart';
import '../services/ota_update_service.dart';
import '../services/worldwide_music_service.dart';
import '../theme/app_theme.dart';
import '../widgets/adaptive_layout.dart';

/// System Health & Cloud Diagnostics Center.
/// Displays 100% live measured telemetry across Edge Gateway, Cryptographic Auth,
/// 3-Dataset Storage Engine, Durable Chat Outbox, Music Pre-Resolver, and eLearning Sync.
class SystemDiagnosticsScreen extends StatefulWidget {
  const SystemDiagnosticsScreen({super.key});

  @override
  State<SystemDiagnosticsScreen> createState() =>
      _SystemDiagnosticsScreenState();
}

class _SystemDiagnosticsScreenState extends State<SystemDiagnosticsScreen> {
  bool _loading = true;
  bool _refreshingToken = false;
  bool _flushingCloudQueue = false;
  bool _flushingChatOutbox = false;
  bool _syncingMastery = false;

  String? _gatewayError;
  Map<String, dynamic>? _edgeHealth;
  String? _phoneHeadSha;
  String? _pcHeadSha;
  String? _vaultHeadSha;
  DateTime? _lastProbedAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _runLiveProbe());
  }

  Future<void> _runLiveProbe() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _gatewayError = null;
    });

    final account = AccountService.instance.account;
    final cloud = Provider.of<CloudState>(context, listen: false);
    final token = cloud.hfToken.trim();

    try {
      await CloudOpQueue.instance.ensureLoaded();
      final futures = await Future.wait<dynamic>([
        BackendGatewayService.instance.checkSystemDiagnostics(
          cloudexId: account.cloudexId,
        ),
        if (token.isNotEmpty && cloud.repoId.trim().isNotEmpty)
          HfService.fetchRepoHeadSha(repoId: cloud.repoId, token: token)
        else
          Future<String?>.value(null),
        if (token.isNotEmpty && cloud.pcRepoId.trim().isNotEmpty)
          HfService.fetchRepoHeadSha(repoId: cloud.pcRepoId, token: token)
        else
          Future<String?>.value(null),
        if (token.isNotEmpty &&
            cloud.hasCustomVaultRepo &&
            cloud.vaultRepoId.trim().isNotEmpty)
          HfService.fetchRepoHeadSha(repoId: cloud.vaultRepoId, token: token)
        else
          Future<String?>.value(null),
      ]);

      if (!mounted) return;
      final health = futures[0] as Map<String, dynamic>?;
      setState(() {
        _edgeHealth = health;
        _gatewayError = health == null
            ? 'Gateway unreachable. Verify your internet connection and tap Probe Again.'
            : null;
        _phoneHeadSha = futures[1] as String?;
        _pcHeadSha = futures[2] as String?;
        _vaultHeadSha = futures[3] as String?;
        _lastProbedAt = DateTime.now();
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _gatewayError = 'Diagnostic probe failed: $e';
        _loading = false;
      });
    }
  }

  Future<void> _handleRefreshToken() async {
    if (_refreshingToken) return;
    setState(() => _refreshingToken = true);
    try {
      final token = await BackendGatewayService.instance.ensureFreshIdToken(
        forceRefresh: true,
      );
      await _runLiveProbe();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            token != null && token.isNotEmpty
                ? 'Authentication session verified and refreshed.'
                : 'No refreshable session found. Sign in to issue a cryptographic token.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _refreshingToken = false);
    }
  }

  Future<void> _handleFlushCloudQueue(CloudState cloud) async {
    if (_flushingCloudQueue) return;
    if (cloud.hfToken.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Configure your Hugging Face API key first.'),
        ),
      );
      return;
    }
    setState(() => _flushingCloudQueue = true);
    try {
      await CloudOpQueue.instance.forceDrainNow(token: cloud.hfToken);
      await cloud.refreshFiles();
      await _runLiveProbe();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            CloudOpQueue.instance.pendingCount == 0
                ? 'Cloud mutation queue synced cleanly.'
                : '${CloudOpQueue.instance.pendingCount} operation(s) remain queued for retry.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _flushingCloudQueue = false);
    }
  }

  Future<void> _handleFlushChatOutbox() async {
    if (_flushingChatOutbox) return;
    setState(() => _flushingChatOutbox = true);
    try {
      final delivered = await MessengerService.instance.flushPendingOutbox();
      if (!mounted) return;
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            delivered > 0
                ? 'Delivered $delivered queued message(s).'
                : 'Outbox checked. ${MessengerService.instance.pendingOutboxCount} message(s) waiting.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _flushingChatOutbox = false);
    }
  }

  Future<void> _handleSyncMastery() async {
    if (_syncingMastery) return;
    setState(() => _syncingMastery = true);
    try {
      final ok = await LearnService.instance.syncMasteryWithCloud();
      if (!mounted) return;
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? 'eLearning mastery synced with sharded cloud profile.'
                : 'Sign in with a CloudeX account to sync mastery across devices.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _syncingMastery = false);
    }
  }

  String _shortSha(String? sha) {
    if (sha == null || sha.trim().isEmpty) return 'Not available';
    final clean = sha.trim();
    return clean.length > 10 ? clean.substring(0, 10) : clean;
  }

  String _formatRemainingTtl(int? seconds) {
    if (seconds == null) return 'No active bearer token';
    if (seconds <= 0) return 'Expired (auto-refreshes on next call)';
    final mins = seconds ~/ 60;
    if (mins < 60) return '${mins}m ${seconds % 60}s remaining';
    final hours = mins ~/ 60;
    if (hours < 48) return '${hours}h ${mins % 60}m remaining';
    final days = hours ~/ 24;
    return '${days}d ${hours % 24}h remaining';
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final cloud = context.watch<CloudState>();
    final account = context.watch<AccountService>().account;
    final messenger = MessengerService.instance;
    final learn = LearnService.instance;
    final gateway = BackendGatewayService.instance;
    final music = WorldwideMusicService.instance;

    final latencyMs = (_edgeHealth?['measuredLatencyMs'] as num?)?.toInt();
    final edgeColo = _edgeHealth?['edgeColo']?.toString() ?? '';
    final workerVer = _edgeHealth?['version']?.toString() ?? '';
    final callerAuth =
        _edgeHealth?['callerAuth'] as Map<String, dynamic>? ?? const {};
    final edgeCache =
        _edgeHealth?['edgeCache'] as Map<String, dynamic>? ?? const {};
    final hubStats =
        _edgeHealth?['messengerHub'] as Map<String, dynamic>? ?? const {};

    final pendingCloudOps = CloudOpQueue.instance.pendingCount;
    final pendingChatOutbox = messenger.pendingOutboxCount;
    final tokenTtlSec = gateway.tokenRemainingSeconds;

    return Scaffold(
      backgroundColor:
          palette.isDark ? const Color(0xFF0A0A0C) : palette.background,
      appBar: CupertinoNavigationBar(
        backgroundColor: palette.isDark
            ? const Color(0xFF0A0A0C)
            : palette.background.withValues(alpha: 0.94),
        border: Border(
          bottom: BorderSide(
            color: palette.border,
            width: 0.5,
          ),
        ),
        leading: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => Navigator.of(context).pop(),
          child: Icon(
            CupertinoIcons.chevron_back,
            color: palette.primaryText,
            size: 21,
          ),
        ),
        middle: Text(
          'System Health & Diagnostics',
          style: TextStyle(
            color: palette.primaryText,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
        trailing: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: _loading ? null : _runLiveProbe,
          child: _loading
              ? const CupertinoActivityIndicator(radius: 8)
              : const Text(
                  'Probe',
                  style: TextStyle(
                    color: Color(0xFF0A84FF),
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
        ),
      ),
      body: AdaptiveContentFrame(
        maxWidth: 780,
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 44),
          children: [
            if (_gatewayError != null) ...[
              _buildErrorBanner(palette, _gatewayError!),
              const SizedBox(height: 16),
            ],

            // 1. Edge Gateway & SWR Cache Telemetry
            _buildSectionHeader('Edge Gateway & Cache', palette),
            _buildCard(
              palette: palette,
              children: [
                _metricRow(
                  palette: palette,
                  label: 'Gateway Status',
                  value: _loading
                      ? 'Measuring live RTT...'
                      : (_edgeHealth != null
                          ? 'Online ($edgeColo${workerVer.isNotEmpty ? " · v$workerVer" : ""})'
                          : 'Unreachable'),
                  statusColor: _loading
                      ? null
                      : (_edgeHealth != null
                          ? const Color(0xFF22C55E)
                          : const Color(0xFFEF4444)),
                ),
                _divider(palette),
                _metricRow(
                  palette: palette,
                  label: 'Measured Round-Trip Latency',
                  value: _loading
                      ? 'Measuring...'
                      : (latencyMs != null ? '$latencyMs ms' : 'Not measured'),
                  monospace: latencyMs != null,
                ),
                _divider(palette),
                _metricRow(
                  palette: palette,
                  label: 'Edge SWR Cache Hit Ratio',
                  value: _edgeHealth != null
                      ? '${edgeCache['hitRatioPercent'] ?? 0}% (${edgeCache['entries'] ?? 0} keys · ${edgeCache['coalescedReads'] ?? 0} coalesced)'
                      : 'Unavailable offline',
                ),
                _divider(palette),
                _metricRow(
                  palette: palette,
                  label: 'Installed Build',
                  value:
                      'v${OtaUpdateService.currentVersionName}+${OtaUpdateService.currentVersionCode}',
                  monospace: true,
                ),
              ],
            ),
            const SizedBox(height: 20),

            // 2. Cryptographic Identity & Token Lifecycle
            _buildSectionHeader('Identity & Token Verification', palette),
            _buildCard(
              palette: palette,
              children: [
                _metricRow(
                  palette: palette,
                  label: 'Signed-In Account',
                  value: account.isSignedIn
                      ? '${account.displayName} (${account.cloudexId})'
                      : 'Guest session (not signed in)',
                ),
                _divider(palette),
                _metricRow(
                  palette: palette,
                  label: 'Gateway Verification Scheme',
                  value: _edgeHealth != null
                      ? '${callerAuth['scheme'] ?? 'anonymous'}${callerAuth['cryptoVerified'] == true ? ' (crypto verified)' : ''}'
                      : 'Pending probe',
                  monospace: true,
                ),
                _divider(palette),
                _metricRow(
                  palette: palette,
                  label: 'Bearer Token TTL',
                  value: _formatRemainingTtl(tokenTtlSec),
                ),
                _divider(palette),
                _actionRow(
                  palette: palette,
                  title: 'Verify & Refresh Auth Session',
                  busy: _refreshingToken,
                  onTap: _handleRefreshToken,
                ),
              ],
            ),
            const SizedBox(height: 20),

            // 3. 3-Dataset Storage Engine & Self-Healing Queue
            _buildSectionHeader('Cloud Storage & Sync Queue', palette),
            _buildCard(
              palette: palette,
              children: [
                _metricRow(
                  palette: palette,
                  label: 'Phone Storage HEAD SHA',
                  value: cloud.repoId.trim().isEmpty
                      ? 'Dataset not configured'
                      : _shortSha(_phoneHeadSha),
                  monospace: _phoneHeadSha != null,
                ),
                _divider(palette),
                _metricRow(
                  palette: palette,
                  label: 'PC Cloud Disk HEAD SHA',
                  value: cloud.pcRepoId.trim().isEmpty
                      ? 'Dataset not configured'
                      : _shortSha(_pcHeadSha),
                  monospace: _pcHeadSha != null,
                ),
                _divider(palette),
                _metricRow(
                  palette: palette,
                  label: 'Private Vault HEAD SHA',
                  value: !cloud.hasCustomVaultRepo
                      ? 'Dataset not configured'
                      : _shortSha(_vaultHeadSha),
                  monospace: _vaultHeadSha != null,
                ),
                _divider(palette),
                _metricRow(
                  palette: palette,
                  label: 'Pending Cloud Mutations',
                  value: pendingCloudOps == 0
                      ? '0 pending (${CloudOpQueue.instance.recentCompletedCount} recent synced)'
                      : '$pendingCloudOps queued',
                  statusColor: pendingCloudOps == 0
                      ? const Color(0xFF22C55E)
                      : const Color(0xFFF59E0B),
                ),
                _divider(palette),
                _actionRow(
                  palette: palette,
                  title: 'Flush Cloud Sync Queue Now',
                  busy: _flushingCloudQueue,
                  onTap: () => _handleFlushCloudQueue(cloud),
                ),
              ],
            ),
            const SizedBox(height: 20),

            // 4. Real-Time Chat Hub & Durable Offline Outbox
            _buildSectionHeader('CloudeX Chat & Directory Index', palette),
            _buildCard(
              palette: palette,
              children: [
                _metricRow(
                  palette: palette,
                  label: 'Real-Time WebSocket',
                  value: messenger.isSocketConnected
                      ? 'Connected'
                      : (account.isSignedIn ? 'Reconnecting / Standby' : 'Idle (Guest)'),
                  statusColor: messenger.isSocketConnected
                      ? const Color(0xFF22C55E)
                      : null,
                ),
                _divider(palette),
                _metricRow(
                  palette: palette,
                  label: 'SQLite Indexed Directory',
                  value: hubStats.isNotEmpty
                      ? '${hubStats['indexedUsers'] ?? 0} users · ${hubStats['threads'] ?? 0} DM threads · ${hubStats['groups'] ?? 0} groups'
                      : 'Pending probe',
                ),
                _divider(palette),
                _metricRow(
                  palette: palette,
                  label: 'Durable Offline Outbox',
                  value: pendingChatOutbox == 0
                      ? '0 unsent messages'
                      : '$pendingChatOutbox message(s) queued for delivery',
                  statusColor: pendingChatOutbox == 0
                      ? const Color(0xFF22C55E)
                      : const Color(0xFFF59E0B),
                ),
                _divider(palette),
                _actionRow(
                  palette: palette,
                  title: 'Deliver Queued Outbox Messages',
                  busy: _flushingChatOutbox,
                  onTap: _handleFlushChatOutbox,
                ),
              ],
            ),
            const SizedBox(height: 20),

            // 5. Music Studio Pre-Resolver & Sharded eLearning Mastery
            _buildSectionHeader('Music Studio & eLearning Engines', palette),
            _buildCard(
              palette: palette,
              children: [
                _metricRow(
                  palette: palette,
                  label: 'Pre-Resolved Full Audio Streams',
                  value:
                      '${music.cachedStreamCount} warm stream(s) · ${music.cachedChartCount} cached chart(s)',
                ),
                _divider(palette),
                _metricRow(
                  palette: palette,
                  label: 'eLearning Progress',
                  value:
                      '${learn.activeCourses.length} courses · ${learn.totalXp} XP · ${learn.streakDays}d streak',
                ),
                _divider(palette),
                _actionRow(
                  palette: palette,
                  title: 'Sync Sharded eLearning Mastery',
                  busy: _syncingMastery,
                  onTap: _handleSyncMastery,
                ),
              ],
            ),

            if (_lastProbedAt != null) ...[
              const SizedBox(height: 14),
              Text(
                'Last live probe: ${_lastProbedAt!.hour.toString().padLeft(2, '0')}:${_lastProbedAt!.minute.toString().padLeft(2, '0')}:${_lastProbedAt!.second.toString().padLeft(2, '0')}',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: palette.mutedText,
                  fontSize: 12,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildErrorBanner(AppPalette palette, String message) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFEF4444).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: const Color(0xFFEF4444).withValues(alpha: 0.35),
        ),
      ),
      child: Row(
        children: [
          const Icon(
            CupertinoIcons.exclamationmark_triangle_fill,
            color: Color(0xFFEF4444),
            size: 18,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                color: palette.primaryText,
                fontSize: 13,
                height: 1.35,
              ),
            ),
          ),
          const SizedBox(width: 8),
          CupertinoButton(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            minimumSize: Size.zero,
            color: const Color(0xFFEF4444),
            borderRadius: BorderRadius.circular(8),
            onPressed: _loading ? null : _runLiveProbe,
            child: const Text(
              'Retry',
              style: TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(String title, AppPalette palette) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        title,
        style: TextStyle(
          color: palette.secondaryText,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _buildCard({
    required AppPalette palette,
    required List<Widget> children,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: palette.primarySurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: palette.border,
          width: 0.7,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }

  Widget _divider(AppPalette palette) {
    return Divider(
      height: 1,
      thickness: 0.6,
      indent: 14,
      endIndent: 14,
      color: palette.border,
    );
  }

  Widget _metricRow({
    required AppPalette palette,
    required String label,
    required String value,
    Color? statusColor,
    bool monospace = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            flex: 5,
            child: Text(
              label,
              style: TextStyle(
                color: palette.primaryText,
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 6,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (statusColor != null) ...[
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: statusColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
                Flexible(
                  child: Text(
                    value,
                    textAlign: TextAlign.right,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: palette.secondaryText,
                      fontSize: 13,
                      fontFamily: monospace ? 'monospace' : null,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _actionRow({
    required AppPalette palette,
    required String title,
    required bool busy,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: busy ? null : onTap,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        child: Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  color: Color(0xFF0A84FF),
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (busy)
              const CupertinoActivityIndicator(radius: 8)
            else
              const Icon(
                CupertinoIcons.chevron_forward,
                color: Color(0xFF0A84FF),
                size: 15,
              ),
          ],
        ),
      ),
    );
  }
}
