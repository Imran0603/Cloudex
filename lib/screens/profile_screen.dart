import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/cloud_state.dart';
import '../services/ota_update_service.dart';
import '../services/appearance_service.dart';
import '../services/account_service.dart';
import '../services/backend_gateway_service.dart';
import '../services/messenger_service.dart';
import '../services/telegram_session_service.dart';
import 'ai_core_settings_screen.dart';
import 'cloudex_auth_screen.dart';
import 'crp_dashboard_screen.dart';
import 'hf_config_dialog.dart';
import 'storage_manager_screen.dart';
import 'system_diagnostics_screen.dart';
import 'version_history_screen.dart';
import 'private_vault_screen.dart';
import '../theme/app_theme.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/liquid_optical_field.dart';
import '../studio/studio_web_bridge_stub.dart'
    if (dart.library.js_interop) '../studio/studio_web_bridge_web.dart';

/// Refined CloudeX Profile & Settings Screen (Part 9 & Part 10).
/// Organized into 7 structured sections with 100% English UI and adaptive Light/Dark themes.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  bool _wifiOnlyUploads = false;
  bool _backgroundRetry = true;
  bool _autoThumbnails = true;
  bool _biometricVault = true;
  bool _notifyTransfers = true;
  bool _notifyFriends = true;
  bool _notifyOta = true;
  bool _batteryUnrestricted = false;
  bool _confirmDelete = true;
  bool _isProvisioningDatasets = false;
  bool _datasetsUnlocked = false;
  Offset _lensFraction = const Offset(0.54, 0.5);
  bool _isClearingCache = false;
  String _cacheSizeLabel = '0 KB';
  String _pcRepoId = '';

  Future<void> _unlockDatasetsSection(CloudState state) async {
    if (_datasetsUnlocked) return;
    if (!state.hasVaultPin) {
      setState(() => _datasetsUnlocked = true);
      return;
    }
    try {
      final canBio = await state.canUseBiometrics();
      if (canBio) {
        final ok = await state.unlockVaultWithBiometrics();
        if (ok && mounted) {
          setState(() => _datasetsUnlocked = true);
          return;
        }
      }
    } catch (_) {}

    if (!mounted) return;
    final pinCtrl = TextEditingController();
    String? err;
    final unlocked = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => CupertinoAlertDialog(
          title: const Text('Unlock Cloud Datasets'),
          content: Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                    'Enter your Private Vault 6-digit PIN to view dataset IDs.'),
                const SizedBox(height: 10),
                CupertinoTextField(
                  controller: pinCtrl,
                  autofocus: true,
                  obscureText: true,
                  maxLength: 6,
                  keyboardType: TextInputType.number,
                  placeholder: '6-digit PIN',
                ),
                if (err != null) ...[
                  const SizedBox(height: 6),
                  Text(err!,
                      style: const TextStyle(
                          color: Colors.redAccent, fontSize: 12)),
                ],
              ],
            ),
          ),
          actions: [
            CupertinoDialogAction(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            CupertinoDialogAction(
              isDefaultAction: true,
              onPressed: () async {
                final ok = await state.unlockVault(pinCtrl.text.trim());
                if (ok) {
                  if (ctx.mounted) Navigator.pop(ctx, true);
                } else {
                  setDlg(() => err = 'Incorrect PIN');
                }
              },
              child: const Text('Unlock'),
            ),
          ],
        ),
      ),
    );
    pinCtrl.dispose();
    if (unlocked == true && mounted) {
      setState(() => _datasetsUnlocked = true);
    }
  }

  @override
  void initState() {
    super.initState();
    _loadDevicePreferences();
  }

  Future<void> _loadDevicePreferences() async {
    await BackendGatewayService.instance.ensureInitialized();
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _wifiOnlyUploads = prefs.getBool('pref_wifi_only_uploads') ?? false;
      _backgroundRetry = prefs.getBool('pref_bg_upload_retry') ?? true;
      _autoThumbnails = prefs.getBool('pref_auto_thumbnails') ?? true;
      _biometricVault = prefs.getBool('pref_biometric_vault') ?? true;
      _notifyTransfers = prefs.getBool('pref_notify_transfers') ?? true;
      _notifyFriends = prefs.getBool('pref_notify_friends') ?? true;
      _notifyOta = prefs.getBool('pref_notify_ota') ?? true;
      _confirmDelete = prefs.getBool('pref_confirm_delete') ?? true;
      _pcRepoId = prefs.getString('pc_repo_id') ?? '';
    });
    _refreshLocalCacheSize();
    _refreshBatteryOptimizationState();
  }

  Future<void> _refreshBatteryOptimizationState() async {
    if (kIsWeb || !Platform.isAndroid) return;
    final ok = await MessengerService.instance.isIgnoringBatteryOptimizations();
    if (mounted) {
      setState(() => _batteryUnrestricted = ok);
    }
  }

  Future<void> _refreshLocalCacheSize() async {
    if (kIsWeb) {
      final bytes = PaintingBinding.instance.imageCache.currentSizeBytes;
      if (mounted) setState(() => _cacheSizeLabel = _formatCacheBytes(bytes));
      return;
    }
    try {
      int total = PaintingBinding.instance.imageCache.currentSizeBytes;
      final tempDir = await getTemporaryDirectory();
      if (await tempDir.exists()) {
        await for (final entity in tempDir.list(recursive: true, followLinks: false)) {
          if (entity is File) {
            try {
              total += await entity.length();
            } catch (_) {}
          }
        }
      }
      final appDir = await getApplicationDocumentsDirectory();
      final btxmDir = Directory('${appDir.path}/btxm_cache');
      if (await btxmDir.exists()) {
        await for (final entity in btxmDir.list(recursive: true, followLinks: false)) {
          if (entity is File) {
            try {
              total += await entity.length();
            } catch (_) {}
          }
        }
      }
      if (mounted) setState(() => _cacheSizeLabel = _formatCacheBytes(total));
    } catch (_) {}
  }

  String _formatCacheBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Future<void> _clearLocalCache() async {
    if (_isClearingCache) return;
    setState(() => _isClearingCache = true);
    try {
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();
      if (!kIsWeb) {
        final tempDir = await getTemporaryDirectory();
        if (await tempDir.exists()) {
          await for (final entity in tempDir.list(followLinks: false)) {
            try {
              await entity.delete(recursive: true);
            } catch (_) {}
          }
        }
        final appDir = await getApplicationDocumentsDirectory();
        final btxmDir = Directory('${appDir.path}/btxm_cache');
        if (await btxmDir.exists()) {
          try {
            await btxmDir.delete(recursive: true);
          } catch (_) {}
        }
      }
      await _refreshLocalCacheSize();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Local cache cleared.')),
        );
      }
    } finally {
      if (mounted) setState(() => _isClearingCache = false);
    }
  }

  Future<void> _provisionRandomDatasets(CloudState state) async {
    if (state.hfToken.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Set your HF API Key first to create datasets.')),
      );
      return;
    }
    setState(() => _isProvisioningDatasets = true);
    try {
      final res = await state.provisionThreeRandomDatasets();
      if (mounted) {
        setState(() => _pcRepoId = res['pcRepoId'] ?? _pcRepoId);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('3 random-named cloud datasets ready.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Setup failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isProvisioningDatasets = false);
    }
  }

  Widget _buildDatasetSummaryRow({
    required IconData icon,
    required String title,
    required String badge,
    required String repoId,
    required AppPalette palette,
  }) {
    return Row(
      children: [
        Icon(icon, color: palette.mutedText, size: 18),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: palette.primaryText,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    badge,
                    style: TextStyle(
                      color: palette.mutedText,
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                repoId,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: palette.mutedText,
                  fontFamily: 'monospace',
                  fontSize: 11.5,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _setPref(String key, bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(key, value);
  }

  String _initials(String value) {
    final parts = value
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'U';
    return parts
        .take(2)
        .map((part) => part.characters.first.toUpperCase())
        .join();
  }

  ImageProvider? _resolveAvatarImage(String? avatarPath) {
    if (avatarPath == null || avatarPath.trim().isEmpty) return null;
    if (avatarPath.startsWith('data:image/')) {
      final comma = avatarPath.indexOf(',');
      if (comma != -1) {
        try {
          return MemoryImage(base64Decode(avatarPath.substring(comma + 1)));
        } catch (_) {
          return null;
        }
      }
      return null;
    }
    if (!kIsWeb && File(avatarPath).existsSync()) {
      return FileImage(File(avatarPath));
    }
    return null;
  }

  Widget _profileAvatar(CloudeXAccount account, {double size = 52}) {
    final img = _resolveAvatarImage(account.avatarPath);
    return CircleAvatar(
      radius: size / 2,
      backgroundColor: const Color(0xFF253B65),
      backgroundImage: img,
      child: img != null
          ? null
          : Text(
              _initials(account.displayName),
              style: TextStyle(
                color: Colors.white,
                fontSize: size * 0.38,
                fontWeight: FontWeight.w700,
              ),
            ),
    );
  }

  Future<void> _editProfile(AccountService accountService) async {
    final account = accountService.account;
    final nameCtrl = TextEditingController(text: account.displayName);
    final userCtrl = TextEditingController(text: account.username);
    final emailCtrl = TextEditingController(text: account.email);
    var nextAvatar = account.avatarPath;

    final changed = await showCupertinoDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => CupertinoAlertDialog(
          title: const Text('Edit Profile'),
          content: Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Column(
              children: [
                GestureDetector(
                  onTap: () async {
                    final result = await FilePicker.platform.pickFiles(
                      type: FileType.image,
                      allowMultiple: false,
                    );
                    final path = result?.files.single.path;
                    if (path == null) return;
                    try {
                      final source = File(path);
                      final supportDir = await getApplicationSupportDirectory();
                      final avatarDir = Directory('${supportDir.path}/profile');
                      await avatarDir.create(recursive: true);
                      final extension = path.contains('.')
                          ? path.split('.').last.toLowerCase()
                          : 'jpg';
                      final safeExtension =
                          const {'jpg', 'jpeg', 'png', 'webp'}
                                  .contains(extension)
                              ? extension
                              : 'jpg';
                      final saved = await source
                          .copy('${avatarDir.path}/avatar.$safeExtension');
                      setDialogState(() => nextAvatar = saved.path);
                    } catch (_) {
                      if (dialogContext.mounted) {
                        ScaffoldMessenger.of(dialogContext).showSnackBar(
                          const SnackBar(
                            content: Text(
                                'Could not save this profile image. Try another one.'),
                          ),
                        );
                      }
                    }
                  },
                  child: CircleAvatar(
                    radius: 34,
                    backgroundColor: const Color(0xFF253B65),
                    backgroundImage:
                        nextAvatar != null && File(nextAvatar!).existsSync()
                            ? FileImage(File(nextAvatar!))
                            : null,
                    child: nextAvatar == null || !File(nextAvatar!).existsSync()
                        ? Text(
                            _initials(nameCtrl.text),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 22,
                              fontWeight: FontWeight.w700,
                            ),
                          )
                        : null,
                  ),
                ),
                const SizedBox(height: 6),
                const Text('Change photo', style: TextStyle(fontSize: 12)),
                const SizedBox(height: 12),
                CupertinoTextField(
                  controller: nameCtrl,
                  maxLength: 32,
                  placeholder: 'Display name',
                  textCapitalization: TextCapitalization.words,
                ),
                const SizedBox(height: 8),
                CupertinoTextField(
                  controller: userCtrl,
                  maxLength: 24,
                  placeholder: 'Username',
                ),
                const SizedBox(height: 8),
                CupertinoTextField(
                  controller: emailCtrl,
                  maxLength: 64,
                  placeholder: 'Email address',
                  keyboardType: TextInputType.emailAddress,
                ),
              ],
            ),
          ),
          actions: [
            CupertinoDialogAction(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            CupertinoDialogAction(
              isDefaultAction: true,
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );

    if (changed == true) {
      await accountService.updateProfile(
        displayName: nameCtrl.text,
        username: userCtrl.text,
        email: emailCtrl.text,
        avatarPath: nextAvatar,
      );
    }
    nameCtrl.dispose();
    userCtrl.dispose();
    emailCtrl.dispose();
  }

  Future<void> _showAuthDialog(
    AccountService accountService,
    CloudState cloudState, {
    bool initialSignUp = false,
    int? initialTabOverride,
  }) async {
    await CloudeXAuthScreen.show(
      context,
      initialTab: initialTabOverride ?? (initialSignUp ? 1 : 0),
    );
  }

  Future<void> _showRecoveryDialog(AccountService accountService) async {
    final inputCtrl =
        TextEditingController(text: accountService.account.cloudexId);
    String? feedback;

    await showCupertinoDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => CupertinoAlertDialog(
          title: const Text('Account Recovery'),
          content: Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Column(
              children: [
                const Text(
                  'Enter your CloudeX ID or registered email address to generate an account recovery verification code.',
                  style: TextStyle(fontSize: 12),
                ),
                const SizedBox(height: 10),
                CupertinoTextField(
                  controller: inputCtrl,
                  placeholder: 'BYTEX-XXXXX or email',
                ),
                if (feedback != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    feedback!,
                    style: const TextStyle(
                      color: AppSemanticColors.success,
                      fontSize: 12,
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            CupertinoDialogAction(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Close'),
            ),
            CupertinoDialogAction(
              isDefaultAction: true,
              onPressed: () async {
                final res = await accountService
                    .requestAccountRecovery(inputCtrl.text);
                setDialogState(() => feedback = res);
              },
              child: const Text('Generate Code'),
            ),
          ],
        ),
      ),
    );
    inputCtrl.dispose();
  }

  Future<void> _showBackendGatewayDialog(AccountService accountService) async {
    final gateway = BackendGatewayService.instance;
    await gateway.ensureInitialized();
    if (!mounted) return;

    final workerCtrl =
        TextEditingController(text: gateway.cloudflareWorkerUrl);
    final projectCtrl = TextEditingController(text: gateway.firebaseProjectId);
    final apiKeyCtrl = TextEditingController(text: gateway.firebaseApiKey);
    final appIdCtrl = TextEditingController(text: gateway.firebaseAppId);
    String? statusMessage;
    bool isTesting = false;

    await showCupertinoDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => CupertinoAlertDialog(
          title: const Text('Firebase & Cloudflare Gateway'),
          content: Padding(
            padding: const EdgeInsets.only(top: 12),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Connect Cloudflare Worker (Repository C Sharing Proxy) and Firebase (Auth & Cloud Firestore). You can also paste google-services.json from clipboard.',
                    style: TextStyle(fontSize: 11.5),
                  ),
                  const SizedBox(height: 10),
                  CupertinoButton(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    color: CupertinoColors.systemBlue.withValues(alpha: 0.14),
                    onPressed: () async {
                      final data = await Clipboard.getData('text/plain');
                      final text = data?.text ?? '';
                      final parsed =
                          BackendGatewayService.parseGoogleServicesJson(text);
                      if (parsed != null) {
                        projectCtrl.text = parsed['projectId'] ?? '';
                        apiKeyCtrl.text = parsed['apiKey'] ?? '';
                        appIdCtrl.text = parsed['appId'] ?? '';
                        setDialogState(() {
                          statusMessage =
                              'Imported google-services.json (${projectCtrl.text})';
                        });
                      } else {
                        setDialogState(() {
                          statusMessage =
                              'Clipboard does not contain a valid google-services.json file.';
                        });
                      }
                    },
                    child: const Text(
                      'Paste google-services.json from Clipboard',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  CupertinoTextField(
                    controller: workerCtrl,
                    placeholder:
                        'Cloudflare Worker URL (https://...workers.dev)',
                    style: const TextStyle(color: Colors.white, fontSize: 12.5),
                  ),
                  const SizedBox(height: 8),
                  CupertinoTextField(
                    controller: projectCtrl,
                    placeholder: 'Firebase Project ID (e.g. cloudex-bytex)',
                    style: const TextStyle(color: Colors.white, fontSize: 12.5),
                  ),
                  const SizedBox(height: 8),
                  CupertinoTextField(
                    controller: apiKeyCtrl,
                    placeholder: 'Firebase Web/Android API Key (AIzaSy...)',
                    style: const TextStyle(color: Colors.white, fontSize: 12.5),
                  ),
                  if (statusMessage != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      statusMessage!,
                      style: const TextStyle(
                        color: CupertinoColors.activeBlue,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            CupertinoDialogAction(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            CupertinoDialogAction(
              onPressed: isTesting
                  ? null
                  : () async {
                      setDialogState(() {
                        isTesting = true;
                        statusMessage = 'Testing live gateway connection...';
                      });
                      await gateway.saveConfiguration(
                        cloudflareWorkerUrl: workerCtrl.text,
                        firebaseProjectId: projectCtrl.text,
                        firebaseApiKey: apiKeyCtrl.text,
                        firebaseAppId: appIdCtrl.text,
                      );
                      final health = await gateway.checkWorkerHealth();
                      final fbOk = await gateway
                          .firestoreUpsertUserProfile(accountService.account);
                      if (health != null) {
                        await gateway
                            .registerUserViaWorker(accountService.account);
                      }
                      setDialogState(() {
                        isTesting = false;
                        statusMessage = [
                          if (gateway.isCloudflareConfigured)
                            health != null
                                ? 'Worker OK (${health['sharingRepo']})'
                                : 'Worker unreachable',
                          if (gateway.isFirebaseConfigured)
                            fbOk
                                ? 'Firestore synced'
                                : 'Firebase saved (enable Firestore rules)',
                        ].join(' • ');
                        if (statusMessage!.isEmpty) {
                          statusMessage = 'Enter a Worker URL or Firebase key.';
                        }
                      });
                      if (mounted) setState(() {});
                    },
              child: const Text('Test & Save'),
            ),
          ],
        ),
      ),
    );

    workerCtrl.dispose();
    projectCtrl.dispose();
    apiKeyCtrl.dispose();
    appIdCtrl.dispose();
  }

  Widget _buildSectionTitle(String title, AppPalette palette) {
    return Padding(
      padding: const EdgeInsets.only(left: 14, bottom: 8),
      child: Text(
        title,
        style: TextStyle(
          color: palette.mutedText,
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.1,
        ),
      ),
    );
  }

  Widget _buildCardGroup({
    required AppPalette palette,
    required List<Widget> children,
  }) {
    return Material(
      color: palette.isDark ? const Color(0xFF141418) : palette.primarySurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: palette.isDark
            ? BorderSide.none
            : BorderSide(color: palette.border, width: 0.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(children: children),
    );
  }

  Widget _rowDivider(AppPalette palette, {double indent = 48}) {
    return Divider(
      color: palette.isDark
          ? Colors.white.withValues(alpha: 0.06)
          : palette.border,
      height: 0.5,
      thickness: 0.5,
      indent: indent,
    );
  }

  String _maskSecret(String raw) {
    final t = raw.trim();
    if (t.isEmpty) return 'Not set';
    if (t.length <= 8) return '••••••••';
    return '${t.substring(0, 4)}••••${t.substring(t.length - 4)}';
  }

  Widget _kvRow({
    required AppPalette palette,
    required IconData icon,
    required String label,
    required String value,
    Color? valueColor,
    bool monospace = false,
    IconData? trailingIcon,
    VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Icon(icon, color: palette.secondaryText, size: 18),
            const SizedBox(width: 13),
            Text(
              label,
              style: TextStyle(
                color: palette.primaryText,
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                value,
                textAlign: TextAlign.right,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: valueColor ?? palette.mutedText,
                  fontSize: monospace ? 12.5 : 13,
                  fontWeight: FontWeight.w500,
                  fontFamily: monospace ? 'monospace' : null,
                ),
              ),
            ),
            if (trailingIcon != null) ...[
              const SizedBox(width: 6),
              Icon(
                trailingIcon,
                color: palette.mutedText.withValues(alpha: 0.7),
                size: 13,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _settingsRow({
    required AppPalette palette,
    required IconData icon,
    required String title,
    String? trailingText,
    Color? trailingColor,
    VoidCallback? onTap,
    bool showChevron = true,
  }) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Icon(icon, color: palette.secondaryText, size: 19),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: palette.primaryText,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            if (trailingText != null) ...[
              const SizedBox(width: 8),
              Text(
                trailingText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: trailingColor ?? palette.mutedText,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
            if (showChevron) ...[
              const SizedBox(width: 6),
              Icon(
                CupertinoIcons.chevron_forward,
                color: palette.mutedText.withValues(alpha: 0.7),
                size: 14,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _switchRow({
    required AppPalette palette,
    required IconData icon,
    required String title,
    required bool value,
    required Color accent,
    required ValueChanged<bool> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 6, 10, 6),
      child: Row(
        children: [
          Icon(icon, color: palette.secondaryText, size: 19),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: palette.primaryText,
                fontSize: 14.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Transform.scale(
            scale: 0.80,
            alignment: Alignment.centerRight,
            child: CupertinoSwitch(
              value: value,
              activeTrackColor: palette.isDark
                  ? const Color(0xFF30D158)
                  : const Color(0xFF34C759),
              inactiveTrackColor: palette.isDark
                  ? const Color(0xFF27272A)
                  : const Color(0xFFD4D4D8),
              thumbColor: Colors.white,
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAppearanceGroup(
      AppearanceService appearance, AppPalette palette) {
    return _buildCardGroup(
      palette: palette,
      children: [
        // 1. Theme
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          child: Row(
            children: [
              Icon(CupertinoIcons.circle_lefthalf_fill,
                  color: palette.secondaryText, size: 19),
              const SizedBox(width: 14),
              Text(
                'Theme',
                style: TextStyle(
                  color: palette.primaryText,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const Spacer(),
              CupertinoSlidingSegmentedControl<ThemeMode>(
                groupValue: appearance.themeMode,
                backgroundColor: palette.isDark
                    ? const Color(0xFF1F1F25)
                    : palette.secondarySurface,
                thumbColor: palette.isDark
                    ? const Color(0xFF32323B)
                    : palette.elevatedSurface,
                children: {
                  ThemeMode.system: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    child: Text(
                      'Auto',
                      style: TextStyle(
                        color: palette.primaryText,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  ThemeMode.light: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    child: Text(
                      'Light',
                      style: TextStyle(
                        color: palette.primaryText,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  ThemeMode.dark: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    child: Text(
                      'Dark',
                      style: TextStyle(
                        color: palette.primaryText,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                },
                onValueChanged: (mode) {
                  if (mode != null) {
                    HapticFeedback.selectionClick();
                    appearance.setThemeMode(mode);
                  }
                },
              ),
            ],
          ),
        ),
        _rowDivider(palette),

        // 2. Reduce Motion
        _switchRow(
          palette: palette,
          icon: CupertinoIcons.waveform_path,
          title: 'Reduce Motion',
          value: appearance.reduceMotion,
          accent: palette.secondaryText,
          onChanged: appearance.setReduceMotion,
        ),
        _rowDivider(palette),

        // 3. Fluid Slime Tip-Sink, Slow Wave & Glow Reflection
        _switchRow(
          palette: palette,
          icon: CupertinoIcons.hand_draw_fill,
          title: 'Fluid Slime & Touch Glow',
          value: appearance.fluidTouchEffects,
          accent: const Color(0xFF0A6CFF),
          onChanged: (val) {
            HapticFeedback.selectionClick();
            appearance.setFluidTouchEffects(val);
          },
        ),
        _rowDivider(palette),

        // 4. Real Liquid Glass (Optical Magnifying Lens + Water Ripple + Prism Rim)
        _switchRow(
          palette: palette,
          icon: CupertinoIcons.drop_fill,
          title: 'Real Liquid Glass (Optical)',
          value: appearance.realLiquidGlass,
          accent: const Color(0xFF0A84FF),
          onChanged: (val) {
            HapticFeedback.selectionClick();
            appearance.setRealLiquidGlass(val);
          },
        ),
        _rowDivider(palette),

        // 5. Liquid Glass Blur Intensity (0% Off / Clear -> 150% Frosted)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    CupertinoIcons.circle_lefthalf_fill,
                    size: 19,
                    color: Color(0xFF0A84FF),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Liquid Glass Blur',
                      style: TextStyle(
                        color: palette.primaryText,
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  GestureDetector(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      appearance.setLiquidGlassBlur(
                        appearance.liquidGlassBlur > 0.01 ? 0.0 : 1.0,
                      );
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: appearance.liquidGlassBlur <= 0.01
                            ? const Color(0xFF0A84FF).withValues(alpha: 0.16)
                            : palette.secondarySurface,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: appearance.liquidGlassBlur <= 0.01
                              ? const Color(0xFF0A84FF).withValues(alpha: 0.45)
                              : palette.border,
                        ),
                      ),
                      child: Text(
                        appearance.liquidGlassBlur <= 0.01
                            ? 'Off (Clear)'
                            : '${(appearance.liquidGlassBlur * 100).round()}%',
                        style: TextStyle(
                          color: appearance.liquidGlassBlur <= 0.01
                              ? const Color(0xFF0A84FF)
                              : palette.secondaryText,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Text(
                    'Clear',
                    style: TextStyle(
                      color: palette.secondaryText,
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  Expanded(
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 3.5,
                        thumbShape: const RoundSliderThumbShape(
                            enabledThumbRadius: 8),
                        overlayShape:
                            const RoundSliderOverlayShape(overlayRadius: 16),
                        activeTrackColor: const Color(0xFF0A84FF),
                        inactiveTrackColor: palette.border,
                        thumbColor: Colors.white,
                      ),
                      child: Slider(
                        value: appearance.liquidGlassBlur.clamp(0.0, 1.5),
                        min: 0.0,
                        max: 1.5,
                        divisions: 15,
                        onChanged: (v) {
                          appearance.setLiquidGlassBlur(v);
                        },
                      ),
                    ),
                  ),
                  Text(
                    'Frost',
                    style: TextStyle(
                      color: palette.secondaryText,
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        _buildOpticalGlassPreviewStrip(palette, appearance.realLiquidGlass),
      ],
    );
  }

  Widget _buildOpticalGlassPreviewStrip(AppPalette palette, bool realGlass) {
    final shaderActive = LiquidGlassShader.isShaderActive;
    final isDark = palette.isDark;
    final statusColor =
        shaderActive ? const Color(0xFF22C55E) : palette.secondaryText;

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 2, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: palette.secondarySurface,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: palette.border),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: statusColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      shaderActive
                          ? 'Impeller Shader Active'
                          : 'Skia Compatibility Mode',
                      style: TextStyle(
                        color: palette.primaryText,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  realGlass
                      ? 'Drag the glass below to preview crystal-clear optical glass'
                      : 'Enable the switch above for crystal-clear optical glass',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.mutedText,
                    fontSize: 11,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 98,
            child: LayoutBuilder(
              builder: (context, constraints) {
                const double lensW = 144;
                const double lensH = 62;
                final maxLeft =
                    (constraints.maxWidth - lensW - 12).clamp(1.0, 9999.0);
                final maxTop =
                    (constraints.maxHeight - lensH - 12).clamp(1.0, 9999.0);
                final left = 6.0 + (_lensFraction.dx.clamp(0.0, 1.0) * maxLeft);
                final top = 6.0 + (_lensFraction.dy.clamp(0.0, 1.0) * maxTop);

                return GestureDetector(
                  onPanUpdate: (details) {
                    setState(() {
                      _lensFraction = Offset(
                        (_lensFraction.dx + details.delta.dx / maxLeft)
                            .clamp(0.0, 1.0),
                        (_lensFraction.dy + details.delta.dy / maxTop)
                            .clamp(0.0, 1.0),
                      );
                    });
                  },
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Stack(
                      children: [
                        // Authentic photography backdrop without AI rainbow gradients or grid overlays
                        Positioned.fill(
                          child: Container(
                            color: isDark
                                ? const Color(0xFF141519)
                                : const Color(0xFFE7EAF0),
                            child: Image.asset(
                              'assets/images/subjects/subj_electrical.jpg',
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                            ),
                          ),
                        ),
                        Positioned.fill(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.42),
                              border: Border.all(
                                color: palette.border,
                                width: 1,
                              ),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 14),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'CloudeX Optical',
                                        style: TextStyle(
                                          color: Colors.white.withValues(alpha: 0.95),
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '1.25x · 44px Rim',
                                        style: TextStyle(
                                          color: Colors.white.withValues(alpha: 0.78),
                                          fontSize: 11,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const Icon(
                                    CupertinoIcons.circle_grid_3x3,
                                    color: Colors.white70,
                                    size: 20,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          left: left,
                          top: top,
                          width: lensW,
                          height: lensH,
                          child: LiquidGlass(
                            materialLevel: 1,
                            borderRadius: BorderRadius.circular(20),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 8),
                            child: Center(
                              child: Text(
                                realGlass ? 'Optical 1.25x' : 'Standard Glass',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 12),
          // Playable Tactile Jelly & Proximity Optical Bounce Lab
          Text(
            'Tactile Jelly & Light Bounce',
            style: TextStyle(
              color: palette.secondaryText,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          LiquidOpticalFieldScope(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    children: [
                      // Top pink emitter casts subtle pink bounce onto bottom button even untouched
                      LiquidOpticalSurface(
                        onTap: () {},
                        pressedScale: 0.92,
                        borderRadius: BorderRadius.circular(14),
                        glowColor: const Color(0xFFFF3B8D),
                        ambientEmission: 0.32,
                        child: Container(
                          height: 44,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: const Color(0xFFC2185B),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(CupertinoIcons.sparkles,
                                  color: Colors.white, size: 15),
                              SizedBox(width: 6),
                              Text(
                                'Pink Press',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      // Bottom neutral glass tile passively catches pink top-edge reflection
                      LiquidGlass(
                        onTap: () {},
                        blur: 18,
                        borderRadius: BorderRadius.circular(14),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 11),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(CupertinoIcons.drop_fill,
                                color: palette.primaryText, size: 14),
                            const SizedBox(width: 6),
                            Text(
                              'Catches Bounce',
                              style: TextStyle(
                                color: palette.primaryText,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                // Tile holding an interior pink object with subsurface perimeter glow
                Expanded(
                  child: LiquidGlass(
                    onTap: () {},
                    blur: 18,
                    borderRadius: BorderRadius.circular(16),
                    innerObjectColor: const Color(0xFFFF3B8D),
                    ambientEmission: 0.24,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: const BoxDecoration(
                            color: Color(0xFFC2185B),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            CupertinoIcons.heart_fill,
                            color: Colors.white,
                            size: 17,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Object Glow',
                          style: TextStyle(
                            color: isDark
                                ? const Color(0xFFFF8EC0)
                                : const Color(0xFF9D174D),
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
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

  @override
  Widget build(BuildContext context) {
    final state = Provider.of<CloudState>(context);
    final appearance = context.watch<AppearanceService>();
    final accountService = context.watch<AccountService>();
    final account = accountService.account;
    final palette = AppPalette.of(context);
    final accent = palette.mutedText;
    final hfTokenDisplay = _maskSecret(state.hfToken);

    return Scaffold(
      backgroundColor:
          palette.isDark ? const Color(0xFF0A0A0C) : palette.background,
      appBar: CupertinoNavigationBar(
        backgroundColor: palette.isDark
            ? const Color(0xFF0A0A0C)
            : palette.background.withValues(alpha: 0.92),
        border: Border(
          bottom: BorderSide(
            color: palette.isDark
                ? Colors.white.withValues(alpha: 0.06)
                : palette.border,
            width: 0.5,
          ),
        ),
        leading: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => Navigator.of(context).pop(),
          child: Icon(CupertinoIcons.chevron_back,
              color: palette.primaryText, size: 21),
        ),
        middle: Text(
          'Profile & Account',
          style: TextStyle(
            color: palette.primaryText,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      body: AdaptiveContentFrame(
        maxWidth: 780,
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 48),
          children: [
          // ── 1. PROFILE HEADER ROW (Tap opens Account Information screen) ──
          _buildCardGroup(
            palette: palette,
            children: [
              InkWell(
                onTap: () {
                  if (account.isSignedIn) {
                    Navigator.of(context).push(
                      CupertinoPageRoute(
                        builder: (_) => const AccountInformationScreen(),
                      ),
                    );
                  } else {
                    _showAuthDialog(
                      accountService,
                      state,
                      initialSignUp: false,
                    );
                  }
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 14, vertical: 14),
                  child: Row(
                    children: [
                      if (account.isSignedIn)
                        _profileAvatar(account, size: 52)
                      else
                        Container(
                          width: 52,
                          height: 52,
                          decoration: BoxDecoration(
                            color: palette.isDark
                                ? const Color(0xFF22222A)
                                : palette.secondarySurface,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            CupertinoIcons.person_fill,
                            color: palette.mutedText,
                            size: 24,
                          ),
                        ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              account.isSignedIn
                                  ? account.displayName
                                  : 'Guest',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: palette.primaryText,
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                letterSpacing: -0.2,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              account.isSignedIn
                                  ? '@${account.username}'
                                  : 'Sign in to sync your cloud',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: palette.mutedText,
                                fontSize: 12.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Icon(
                        CupertinoIcons.chevron_forward,
                        color: palette.mutedText.withValues(alpha: 0.75),
                        size: 15,
                      ),
                    ],
                  ),
                ),
              ),
              Divider(
                height: 1,
                indent: 14,
                endIndent: 14,
                color: palette.isDark
                    ? Colors.white.withValues(alpha: 0.06)
                    : palette.border,
              ),
              FutureBuilder<void>(
                future: TelegramSessionService.instance.ensureLoaded(),
                builder: (context, _) => ListenableBuilder(
                  listenable: TelegramSessionService.instance,
                  builder: (context, _) {
                    final tg = TelegramSessionService.instance;
                    final connected = tg.isConnected;
                    return Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: const Color(0xFF2AABEE)
                                  .withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(
                              CupertinoIcons.paperplane_fill,
                              color: Color(0xFF2AABEE),
                              size: 18,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Telegram Account',
                                  style: TextStyle(
                                    color: palette.primaryText,
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  connected
                                      ? 'Connected · Private link downloads active'
                                      : 'Sign in once to download private links',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: connected
                                        ? const Color(0xFF34C759)
                                        : palette.mutedText,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          if (connected)
                            TextButton(
                              style: TextButton.styleFrom(
                                foregroundColor: Colors.redAccent,
                                minimumSize: const Size(44, 36),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                              ),
                              onPressed: () async {
                                final ok = await showCupertinoDialog<bool>(
                                  context: context,
                                  builder: (ctx) => CupertinoAlertDialog(
                                    title: const Text('Log Out Telegram?'),
                                    content: const Text(
                                      'This clears your saved Telegram session on this device. You can sign in again anytime.',
                                    ),
                                    actions: [
                                      CupertinoDialogAction(
                                        onPressed: () =>
                                            Navigator.pop(ctx, false),
                                        child: const Text('Cancel'),
                                      ),
                                      CupertinoDialogAction(
                                        isDestructiveAction: true,
                                        onPressed: () =>
                                            Navigator.pop(ctx, true),
                                        child: const Text('Log Out'),
                                      ),
                                    ],
                                  ),
                                );
                                if (ok == true) {
                                  await tg.logout();
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text('Telegram logged out'),
                                        behavior: SnackBarBehavior.floating,
                                      ),
                                    );
                                  }
                                }
                              },
                              child: const Text(
                                'Log Out',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            )
                          else
                            FilledButton(
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF2AABEE),
                                foregroundColor: Colors.white,
                                minimumSize: const Size(44, 36),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 6,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              onPressed: () async {
                                final loggedIn = await tg.login();
                                if (context.mounted && loggedIn) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('Telegram connected'),
                                      behavior: SnackBarBehavior.floating,
                                    ),
                                  );
                                }
                              },
                              child: const Text(
                                'Sign In',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),

          // ── 3. CLOUD DATASETS (3 Random Datasets, HF API Key, Sync, Storage) ──
          _buildSectionTitle('Cloud Datasets', palette),
          _buildCardGroup(
            palette: palette,
            children: [
              _kvRow(
                palette: palette,
                icon: CupertinoIcons.lock_fill,
                label: 'HF API Key',
                value: hfTokenDisplay,
                monospace: state.hfToken.trim().isNotEmpty,
                valueColor:
                    state.hfToken.trim().isNotEmpty ? null : accent,
                trailingIcon: CupertinoIcons.chevron_forward,
                onTap: () => showDialog(
                  context: context,
                  builder: (_) =>
                      const HfConfigDialog(focusField: HfConfigField.token),
                ),
              ),
              _rowDivider(palette, indent: 45),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Random unsearchable IDs. Auto-restored on reinstall.',
                      style: TextStyle(
                        color: palette.mutedText,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Stack(
                      alignment: Alignment.center,
                      children: [
                        ImageFiltered(
                          imageFilter: ImageFilter.blur(
                            sigmaX: _datasetsUnlocked ? 0.0 : 7.5,
                            sigmaY: _datasetsUnlocked ? 0.0 : 7.5,
                          ),
                          child: AbsorbPointer(
                            absorbing: !_datasetsUnlocked,
                            child: Column(
                              children: [
                                _buildDatasetSummaryRow(
                                  icon: CupertinoIcons.device_phone_portrait,
                                  title: 'Phone Storage',
                                  badge: 'Public',
                                  repoId: (state.isConnected &&
                                          state.hfToken.trim().isNotEmpty &&
                                          state.repoId.trim().isNotEmpty &&
                                          !CloudState.isLegacyDummyRepo(
                                              state.repoId))
                                      ? state.repoId
                                      : 'Not connected',
                                  palette: palette,
                                ),
                                const SizedBox(height: 10),
                                _buildDatasetSummaryRow(
                                  icon: CupertinoIcons.desktopcomputer,
                                  title: 'PC Cloud Disk (X:\\)',
                                  badge: 'Public',
                                  repoId: (state.isConnected &&
                                          state.hfToken.trim().isNotEmpty &&
                                          (state.pcRepoId.isNotEmpty ||
                                              _pcRepoId.isNotEmpty))
                                      ? (state.pcRepoId.isNotEmpty
                                          ? state.pcRepoId
                                          : _pcRepoId)
                                      : 'Not connected',
                                  palette: palette,
                                ),
                                const SizedBox(height: 10),
                                _buildDatasetSummaryRow(
                                  icon: CupertinoIcons.lock_shield,
                                  title: 'Private Vault',
                                  badge: 'Private',
                                  repoId: (state.isConnected &&
                                          state.hfToken.trim().isNotEmpty &&
                                          state.hasCustomVaultRepo)
                                      ? state.vaultRepoId
                                      : 'Not connected',
                                  palette: palette,
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (!_datasetsUnlocked)
                          Positioned.fill(
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => _unlockDatasetsSection(state),
                              child: Center(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 16, vertical: 10),
                                  decoration: BoxDecoration(
                                    color: palette.isDark
                                        ? Colors.black.withValues(alpha: 0.72)
                                        : Colors.white.withValues(alpha: 0.88),
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: palette.border,
                                      width: 0.9,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        CupertinoIcons.lock_fill,
                                        size: 16,
                                        color: palette.primaryText,
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        'Tap to unlock',
                                        style: TextStyle(
                                          color: palette.primaryText,
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (!((state.pcRepoId.isNotEmpty || _pcRepoId.isNotEmpty) &&
                        state.hasCustomVaultRepo)) ...[
                      const SizedBox(height: 14),
                      SizedBox(
                        width: double.infinity,
                        child: CupertinoButton(
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          color: palette.primaryText,
                          borderRadius: BorderRadius.circular(12),
                          onPressed: _isProvisioningDatasets
                              ? null
                              : () => _provisionRandomDatasets(state),
                          child: _isProvisioningDatasets
                              ? CupertinoActivityIndicator(
                                  color: palette.background, radius: 9)
                              : Text(
                                  'Auto-Detect / Setup 3 Cloud Datasets',
                                  style: TextStyle(
                                    color: palette.background,
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              _rowDivider(palette, indent: 45),
              _settingsRow(
                palette: palette,
                icon: CupertinoIcons.arrow_2_circlepath,
                title: 'Sync Cloud',
                trailingText: 'Sync Now',
                trailingColor: accent,
                showChevron: false,
                onTap: () async {
                  await state.refreshFiles();
                  if (state.isConnected) {
                    await accountService.backupAccountMetadataToCloud(
                      repoId: state.repoId,
                      hfToken: state.hfToken,
                      vaultRepoId: state.vaultRepoId,
                      sharingRepoId: state.sharingRepoId,
                    );
                  }
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Cloud sync complete.')),
                    );
                  }
                },
              ),
              _rowDivider(palette, indent: 45),
              _settingsRow(
                palette: palette,
                icon: CupertinoIcons.square_stack_3d_up_fill,
                title: 'Storage Manager',
                onTap: () => Navigator.of(context).push(
                  CupertinoPageRoute(
                      builder: (_) => const StorageManagerScreen()),
                ),
              ),
              _rowDivider(palette, indent: 45),
              _settingsRow(
                palette: palette,
                icon: CupertinoIcons.cube_box_fill,
                title: 'CloudeX Resource Pool (CRP)',
                onTap: () => Navigator.of(context).push(
                  CupertinoPageRoute(
                      builder: (_) => const CrpDashboardScreen()),
                ),
              ),
              _rowDivider(palette, indent: 45),
              _settingsRow(
                palette: palette,
                icon: CupertinoIcons.sparkles,
                title: 'CloudeX AI Core',
                onTap: () => Navigator.of(context).push(
                  CupertinoPageRoute(
                      builder: (_) => const AiCoreSettingsScreen()),
                ),
              ),
              _rowDivider(palette, indent: 45),
              _settingsRow(
                palette: palette,
                icon: CupertinoIcons.waveform_path_ecg,
                title: 'System Health & Diagnostics',
                onTap: () => Navigator.of(context).push(
                  CupertinoPageRoute(
                      builder: (_) => const SystemDiagnosticsScreen()),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),

          // ── 4. APPEARANCE ──
          _buildSectionTitle('Appearance', palette),
          _buildAppearanceGroup(appearance, palette),
          const SizedBox(height: 20),

          // ── 5. TRANSFERS & SECURITY ──
          _buildSectionTitle('Transfers & Security', palette),
          _buildCardGroup(
            palette: palette,
            children: [
              _switchRow(
                palette: palette,
                icon: CupertinoIcons.wifi,
                title: 'Wi-Fi Only Uploads',
                value: _wifiOnlyUploads,
                accent: accent,
                onChanged: (v) {
                  setState(() => _wifiOnlyUploads = v);
                  _setPref('pref_wifi_only_uploads', v);
                },
              ),
              _rowDivider(palette, indent: 44),
              _switchRow(
                palette: palette,
                icon: CupertinoIcons.arrow_clockwise_circle,
                title: 'Auto-Retry Uploads',
                value: _backgroundRetry,
                accent: accent,
                onChanged: (v) {
                  setState(() => _backgroundRetry = v);
                  _setPref('pref_bg_upload_retry', v);
                },
              ),
              _rowDivider(palette, indent: 44),
              _switchRow(
                palette: palette,
                icon: CupertinoIcons.photo_fill_on_rectangle_fill,
                title: 'Auto Thumbnails',
                value: _autoThumbnails,
                accent: accent,
                onChanged: (v) {
                  setState(() => _autoThumbnails = v);
                  _setPref('pref_auto_thumbnails', v);
                },
              ),
              _rowDivider(palette, indent: 44),
              _switchRow(
                palette: palette,
                icon: CupertinoIcons.viewfinder,
                title: 'Biometric Vault Lock',
                value: _biometricVault,
                accent: accent,
                onChanged: (v) {
                  setState(() => _biometricVault = v);
                  _setPref('pref_biometric_vault', v);
                },
              ),
              _rowDivider(palette, indent: 44),
              _switchRow(
                palette: palette,
                icon: CupertinoIcons.trash,
                title: 'Confirm Before Delete',
                value: _confirmDelete,
                accent: accent,
                onChanged: (v) {
                  setState(() => _confirmDelete = v);
                  _setPref('pref_confirm_delete', v);
                },
              ),
              _rowDivider(palette, indent: 44),
              _settingsRow(
                palette: palette,
                icon: CupertinoIcons.trash,
                title: 'Clear Local Cache',
                trailingText: _isClearingCache ? 'Clearing...' : _cacheSizeLabel,
                trailingColor: palette.mutedText,
                showChevron: false,
                onTap: _clearLocalCache,
              ),
            ],
          ),
          const SizedBox(height: 20),

          // ── 6. NOTIFICATIONS & APP ──
          _buildSectionTitle('Notifications & App', palette),
          _buildCardGroup(
            palette: palette,
            children: [
              _switchRow(
                palette: palette,
                icon: CupertinoIcons.bell_fill,
                title: 'Transfer Alerts',
                value: _notifyTransfers,
                accent: accent,
                onChanged: (v) {
                  setState(() => _notifyTransfers = v);
                  _setPref('pref_notify_transfers', v);
                },
              ),
              _rowDivider(palette, indent: 44),
              _switchRow(
                palette: palette,
                icon: CupertinoIcons.person_2_fill,
                title: 'Shared Files Alerts',
                value: _notifyFriends,
                accent: accent,
                onChanged: (v) {
                  setState(() => _notifyFriends = v);
                  _setPref('pref_notify_friends', v);
                },
              ),
              _rowDivider(palette, indent: 44),
              _switchRow(
                palette: palette,
                icon: CupertinoIcons.arrow_down_circle_fill,
                title: 'Update Alerts',
                value: _notifyOta,
                accent: accent,
                onChanged: (v) {
                  setState(() => _notifyOta = v);
                  _setPref('pref_notify_ota', v);
                },
              ),
              _rowDivider(palette, indent: 44),
              if (!kIsWeb && Platform.isAndroid) ...[
                _settingsRow(
                  palette: palette,
                  icon: CupertinoIcons.bolt_fill,
                  title: 'Background Notifications & Calls',
                  trailingText:
                      _batteryUnrestricted ? 'Unrestricted' : 'Allow',
                  onTap: () async {
                    await MessengerService.instance
                        .requestBatteryOptimizationExemption();
                    await Future<void>.delayed(
                      const Duration(milliseconds: 500),
                    );
                    await _refreshBatteryOptimizationState();
                  },
                ),
                _rowDivider(palette, indent: 44),
              ],
              _settingsRow(
                palette: palette,
                icon: CupertinoIcons.info_circle_fill,
                title: 'App Version',
                trailingText: 'v${OtaUpdateService.currentVersionName}',
                onTap: () => Navigator.of(context).push(
                  CupertinoPageRoute(
                      builder: (_) => const VersionHistoryScreen()),
                ),
              ),
            ],
          ),
        ],
        ),
      ),
    );
  }
}

/// Dedicated Account Information screen opened by tapping the Profile header card.
/// Keeps the main Profile & Account screen uncluttered while grouping identity
/// details and all 3 linked sign-in methods (Email, Phone, Google Account).
class AccountInformationScreen extends StatefulWidget {
  const AccountInformationScreen({super.key});

  @override
  State<AccountInformationScreen> createState() =>
      _AccountInformationScreenState();
}

class _AccountInformationScreenState extends State<AccountInformationScreen> {
  String _initials(String value) {
    final parts = value
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'U';
    return parts
        .take(2)
        .map((part) => part.characters.first.toUpperCase())
        .join();
  }

  ImageProvider? _resolveAvatar(String? avatarPath) {
    if (avatarPath == null || avatarPath.trim().isEmpty) return null;
    if (avatarPath.startsWith('data:image/')) {
      final comma = avatarPath.indexOf(',');
      if (comma != -1) {
        try {
          return MemoryImage(base64Decode(avatarPath.substring(comma + 1)));
        } catch (_) {
          return null;
        }
      }
      return null;
    }
    if (!kIsWeb && File(avatarPath).existsSync()) {
      return FileImage(File(avatarPath));
    }
    return null;
  }

  Widget _avatar(CloudeXAccount account, {double size = 76}) {
    final img = _resolveAvatar(account.avatarPath);
    return CircleAvatar(
      radius: size / 2,
      backgroundColor: const Color(0xFF253B65),
      backgroundImage: img,
      child: img != null
          ? null
          : Text(
              _initials(account.displayName),
              style: TextStyle(
                color: Colors.white,
                fontSize: size * 0.36,
                fontWeight: FontWeight.w700,
              ),
            ),
    );
  }

  Future<void> _pickProfilePhoto(AccountService accountService) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.image,
      allowMultiple: false,
      withData: kIsWeb,
    );
    if (result == null || result.files.isEmpty) return;
    final picked = result.files.single;

    if (kIsWeb) {
      final bytes = picked.bytes;
      if (bytes == null || bytes.isEmpty) return;
      final ext = (picked.extension ?? 'png').toLowerCase();
      final mime = ext == 'jpg' || ext == 'jpeg'
          ? 'image/jpeg'
          : (ext == 'webp' ? 'image/webp' : 'image/png');
      final dataUri = 'data:$mime;base64,${base64Encode(bytes)}';
      await accountService.updateProfile(avatarPath: dataUri);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Profile photo updated.')),
        );
      }
      return;
    }

    final path = picked.path;
    if (path == null) return;
    try {
      final rawBytes = await File(path).readAsBytes();
      String portableAvatar;
      try {
        final codec = await instantiateImageCodec(
          rawBytes,
          targetWidth: 256,
        );
        final frame = await codec.getNextFrame();
        final byteData =
            await frame.image.toByteData(format: ImageByteFormat.png);
        frame.image.dispose();
        codec.dispose();
        if (byteData != null) {
          final pngBytes = byteData.buffer.asUint8List();
          portableAvatar = 'data:image/png;base64,${base64Encode(pngBytes)}';
        } else {
          portableAvatar = 'data:image/jpeg;base64,${base64Encode(rawBytes)}';
        }
      } catch (_) {
        portableAvatar = 'data:image/jpeg;base64,${base64Encode(rawBytes)}';
      }
      await accountService.updateProfile(avatarPath: portableAvatar);
      unawaited(BackendGatewayService.instance
          .syncPcVaultKey(avatarPath: portableAvatar));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('Profile photo saved & synced to your account.')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save profile photo.')),
        );
      }
    }
  }

  Future<void> _editSingleField({
    required AccountService accountService,
    required String title,
    required String initialValue,
    required String placeholder,
    required int maxLength,
    required bool isUsername,
  }) async {
    final ctrl = TextEditingController(text: initialValue);
    final saved = await showCupertinoDialog<bool>(
      context: context,
      builder: (dialogContext) => CupertinoAlertDialog(
        title: Text(title),
        content: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: CupertinoTextField(
            controller: ctrl,
            maxLength: maxLength,
            placeholder: placeholder,
            autofocus: true,
            textCapitalization: isUsername
                ? TextCapitalization.none
                : TextCapitalization.words,
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (saved == true && ctrl.text.trim().isNotEmpty) {
      if (isUsername) {
        await accountService.updateProfile(username: ctrl.text.trim());
      } else {
        await accountService.updateProfile(displayName: ctrl.text.trim());
      }
    }
    ctrl.dispose();
  }

  Future<void> _editAcademicInfo(AccountService accountService) async {
    final acc = accountService.account;
    final codeCtrl = TextEditingController(text: acc.courseCodeValue);
    int year = acc.studyYearValue > 0 ? acc.studyYearValue : 1;
    int sem = acc.studySemesterValue > 0 ? acc.studySemesterValue : 1;
    int startYear =
        acc.uniStartYearValue > 0 ? acc.uniStartYearValue : DateTime.now().year;
    int duration =
        acc.studyDurationYearsValue > 0 ? acc.studyDurationYearsValue : 4;
    int endYear =
        acc.uniEndYearValue > startYear ? acc.uniEndYearValue : startYear + duration;

    final saved = await showCupertinoDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDlgState) => CupertinoAlertDialog(
          title: const Text('Course & Timeline'),
          content: Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Column(
              children: [
                CupertinoTextField(
                  controller: codeCtrl,
                  maxLength: 20,
                  placeholder: 'Course code (e.g. UR6523006)',
                  textCapitalization: TextCapitalization.characters,
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: CupertinoSlidingSegmentedControl<int>(
                        groupValue: year,
                        children: const {
                          1: Text('Y1', style: TextStyle(fontSize: 12)),
                          2: Text('Y2', style: TextStyle(fontSize: 12)),
                          3: Text('Y3', style: TextStyle(fontSize: 12)),
                          4: Text('Y4', style: TextStyle(fontSize: 12)),
                          5: Text('Y5', style: TextStyle(fontSize: 12)),
                        },
                        onValueChanged: (v) {
                          if (v != null) setDlgState(() => year = v);
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: CupertinoSlidingSegmentedControl<int>(
                        groupValue: sem,
                        children: const {
                          1: Text('S1', style: TextStyle(fontSize: 12)),
                          2: Text('S2', style: TextStyle(fontSize: 12)),
                          3: Text('S3', style: TextStyle(fontSize: 12)),
                          4: Text('S4', style: TextStyle(fontSize: 12)),
                        },
                        onValueChanged: (v) {
                          if (v != null) setDlgState(() => sem = v);
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Start Uni', style: TextStyle(fontSize: 12.5)),
                    Row(
                      children: [
                        CupertinoButton(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          minimumSize: Size.zero,
                          onPressed: () => setDlgState(() {
                            startYear = (startYear - 1).clamp(2015, 2035);
                            endYear = startYear + duration;
                          }),
                          child: const Icon(CupertinoIcons.minus_circle, size: 18),
                        ),
                        Text('$startYear',
                            style: const TextStyle(
                                fontSize: 13, fontWeight: FontWeight.w600)),
                        CupertinoButton(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          minimumSize: Size.zero,
                          onPressed: () => setDlgState(() {
                            startYear = (startYear + 1).clamp(2015, 2035);
                            endYear = startYear + duration;
                          }),
                          child: const Icon(CupertinoIcons.plus_circle, size: 18),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('End Uni', style: TextStyle(fontSize: 12.5)),
                    Row(
                      children: [
                        CupertinoButton(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          minimumSize: Size.zero,
                          onPressed: () => setDlgState(() {
                            endYear = (endYear - 1).clamp(startYear + 1, 2042);
                            duration = (endYear - startYear).clamp(1, 8);
                          }),
                          child: const Icon(CupertinoIcons.minus_circle, size: 18),
                        ),
                        Text('$endYear',
                            style: const TextStyle(
                                fontSize: 13, fontWeight: FontWeight.w600)),
                        CupertinoButton(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          minimumSize: Size.zero,
                          onPressed: () => setDlgState(() {
                            endYear = (endYear + 1).clamp(startYear + 1, 2042);
                            duration = (endYear - startYear).clamp(1, 8);
                          }),
                          child: const Icon(CupertinoIcons.plus_circle, size: 18),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Duration', style: TextStyle(fontSize: 12.5)),
                    Row(
                      children: [
                        CupertinoButton(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          minimumSize: Size.zero,
                          onPressed: () => setDlgState(() {
                            duration = (duration - 1).clamp(1, 7);
                            endYear = startYear + duration;
                          }),
                          child: const Icon(CupertinoIcons.minus_circle, size: 18),
                        ),
                        Text('$duration yrs',
                            style: const TextStyle(
                                fontSize: 13, fontWeight: FontWeight.w600)),
                        CupertinoButton(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          minimumSize: Size.zero,
                          onPressed: () => setDlgState(() {
                            duration = (duration + 1).clamp(1, 7);
                            endYear = startYear + duration;
                          }),
                          child: const Icon(CupertinoIcons.plus_circle, size: 18),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            CupertinoDialogAction(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            CupertinoDialogAction(
              isDefaultAction: true,
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (saved == true) {
      await accountService.updateProfile(
        courseCode: codeCtrl.text.trim().toUpperCase(),
        studyYear: year,
        studySemester: sem,
        uniStartYear: startYear,
        uniEndYear: endYear,
        studyDurationYears: duration,
      );
    }
    codeCtrl.dispose();
  }

  Future<void> _showRecovery(AccountService accountService) async {
    final inputCtrl =
        TextEditingController(text: accountService.account.cloudexId);
    String? feedback;

    await showCupertinoDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => CupertinoAlertDialog(
          title: const Text('Account Recovery'),
          content: Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Column(
              children: [
                const Text(
                  'Enter your CloudeX ID or registered email address to generate an account recovery verification code.',
                  style: TextStyle(fontSize: 12),
                ),
                const SizedBox(height: 10),
                CupertinoTextField(
                  controller: inputCtrl,
                  placeholder: 'BYTEX-XXXXX or email',
                ),
                if (feedback != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    feedback!,
                    style: const TextStyle(
                      color: AppSemanticColors.success,
                      fontSize: 12,
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            CupertinoDialogAction(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Close'),
            ),
            CupertinoDialogAction(
              isDefaultAction: true,
              onPressed: () async {
                final res = await accountService
                    .requestAccountRecovery(inputCtrl.text);
                setDialogState(() => feedback = res);
              },
              child: const Text('Generate Code'),
            ),
          ],
        ),
      ),
    );
    inputCtrl.dispose();
  }

  Widget _sectionLabel(String text, AppPalette palette) {
    return Padding(
      padding: const EdgeInsets.only(left: 14, bottom: 8),
      child: Text(
        text,
        style: TextStyle(
          color: palette.mutedText,
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.1,
        ),
      ),
    );
  }

  Widget _cardGroup(AppPalette palette, List<Widget> children) {
    return Material(
      color: palette.isDark ? const Color(0xFF141418) : palette.primarySurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: palette.isDark
            ? BorderSide.none
            : BorderSide(color: palette.border, width: 0.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(children: children),
    );
  }

  Widget _divider(AppPalette palette) {
    return Divider(
      color: palette.isDark
          ? Colors.white.withValues(alpha: 0.06)
          : palette.border,
      height: 0.5,
      thickness: 0.5,
      indent: 44,
    );
  }

  Widget _kvRow({
    required AppPalette palette,
    required IconData icon,
    required String label,
    required String value,
    Color? valueColor,
    bool monospace = false,
    IconData? trailingIcon,
    VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12.5),
        child: Row(
          children: [
            Icon(icon, color: palette.secondaryText, size: 18),
            const SizedBox(width: 13),
            Text(
              label,
              style: TextStyle(
                color: palette.primaryText,
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                value,
                textAlign: TextAlign.right,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: valueColor ?? palette.mutedText,
                  fontSize: monospace ? 12.5 : 13,
                  fontWeight: FontWeight.w500,
                  fontFamily: monospace ? 'monospace' : null,
                ),
              ),
            ),
            if (trailingIcon != null) ...[
              const SizedBox(width: 6),
              Icon(
                trailingIcon,
                color: palette.mutedText.withValues(alpha: 0.7),
                size: 13,
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final accountService = context.watch<AccountService>();
    final account = accountService.account;

    final emailDisplay = account.hasEmail ? account.emailValue : 'Not linked';
    final phoneDisplay = account.hasPhone ? account.phoneValue : 'Not linked';
    final googleDisplay =
        account.hasGoogle ? account.googleEmailValue : 'Connect';

    return Scaffold(
      backgroundColor:
          palette.isDark ? const Color(0xFF0A0A0C) : palette.background,
      appBar: CupertinoNavigationBar(
        backgroundColor: palette.isDark
            ? const Color(0xFF0A0A0C)
            : palette.background.withValues(alpha: 0.92),
        border: Border(
          bottom: BorderSide(
            color: palette.isDark
                ? Colors.white.withValues(alpha: 0.06)
                : palette.border,
            width: 0.5,
          ),
        ),
        leading: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => Navigator.of(context).pop(),
          child: Icon(CupertinoIcons.chevron_back,
              color: palette.primaryText, size: 21),
        ),
        middle: Text(
          'Account Information',
          style: TextStyle(
            color: palette.primaryText,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      body: ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 40),
        children: [
          // Centered Profile Photo + Change Photo (1-tap photo edit)
          Column(
            children: [
              GestureDetector(
                onTap: () => _pickProfilePhoto(accountService),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    _avatar(account, size: 78),
                    Positioned(
                      right: -2,
                      bottom: -2,
                      child: Container(
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(
                          color: palette.isDark
                              ? const Color(0xFF27272E)
                              : Colors.white,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: palette.isDark
                                ? const Color(0xFF0A0A0C)
                                : palette.border,
                            width: 2,
                          ),
                        ),
                        child: Icon(
                          CupertinoIcons.camera_fill,
                          size: 13,
                          color: palette.primaryText,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              CupertinoButton(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                minimumSize: Size.zero,
                onPressed: () => _pickProfilePhoto(accountService),
                child: Text(
                  'Change Photo',
                  style: TextStyle(
                    color: palette.secondaryText,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),

          _sectionLabel('Identity', palette),
          _cardGroup(palette, [
            _kvRow(
              palette: palette,
              icon: CupertinoIcons.person_fill,
              label: 'Display Name',
              value: account.displayName,
              valueColor: palette.primaryText,
              trailingIcon: CupertinoIcons.chevron_forward,
              onTap: () => _editSingleField(
                accountService: accountService,
                title: 'Display Name',
                initialValue: account.displayName,
                placeholder: 'Enter display name',
                maxLength: 32,
                isUsername: false,
              ),
            ),
            _divider(palette),
            _kvRow(
              palette: palette,
              icon: CupertinoIcons.at,
              label: 'Username',
              value: '@${account.username}',
              trailingIcon: CupertinoIcons.chevron_forward,
              onTap: () => _editSingleField(
                accountService: accountService,
                title: 'Username',
                initialValue: account.username,
                placeholder: 'Enter username',
                maxLength: 24,
                isUsername: true,
              ),
            ),
            _divider(palette),
            _kvRow(
              palette: palette,
              icon: CupertinoIcons.book_fill,
              label: 'Course',
              value: account.academicSummary,
              valueColor: account.hasAcademicInfo
                  ? palette.primaryText
                  : palette.mutedText,
              trailingIcon: CupertinoIcons.chevron_forward,
              onTap: () => _editAcademicInfo(accountService),
            ),
            _divider(palette),
            _kvRow(
              palette: palette,
              icon: CupertinoIcons.number,
              label: 'CloudeX ID',
              value: account.cloudexId,
              monospace: true,
              trailingIcon: CupertinoIcons.doc_on_doc,
              onTap: () {
                Clipboard.setData(ClipboardData(text: account.cloudexId));
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Copied ${account.cloudexId}')),
                );
              },
            ),
            _divider(palette),
            _kvRow(
              palette: palette,
              icon: CupertinoIcons.lock_fill,
              label: 'Password',
              value: 'Change',
              trailingIcon: CupertinoIcons.chevron_forward,
              onTap: () => Navigator.of(context).push(
                CupertinoPageRoute(
                  builder: (_) => const _AccountPasswordScreen(),
                ),
              ),
            ),
            _divider(palette),
            _kvRow(
              palette: palette,
              icon: CupertinoIcons.shield_fill,
              label: 'Recovery',
              value: 'Manage',
              trailingIcon: CupertinoIcons.chevron_forward,
              onTap: () => _showRecovery(accountService),
            ),
          ]),
          const SizedBox(height: 20),

          _sectionLabel('Linked Accounts', palette),
          _cardGroup(palette, [
            _kvRow(
              palette: palette,
              icon: CupertinoIcons.mail_solid,
              label: 'Email',
              value: emailDisplay,
              valueColor: account.hasEmail ? palette.primaryText : palette.mutedText,
              trailingIcon: CupertinoIcons.chevron_forward,
              onTap: () => Navigator.of(context).push(
                CupertinoPageRoute(
                  builder: (_) => const _AccountEmailScreen(),
                ),
              ),
            ),
            _divider(palette),
            _kvRow(
              palette: palette,
              icon: CupertinoIcons.phone_fill,
              label: 'Phone',
              value: phoneDisplay,
              valueColor: account.hasPhone ? palette.primaryText : palette.mutedText,
              trailingIcon: CupertinoIcons.chevron_forward,
              onTap: () => Navigator.of(context).push(
                CupertinoPageRoute(
                  builder: (_) => const _AccountPhoneScreen(),
                ),
              ),
            ),
            _divider(palette),
            _kvRow(
              palette: palette,
              icon: CupertinoIcons.globe,
              label: 'Google Account',
              value: googleDisplay,
              valueColor: account.hasGoogle
                  ? AppSemanticColors.success
                  : palette.mutedText,
              trailingIcon: CupertinoIcons.chevron_forward,
              onTap: () => Navigator.of(context).push(
                CupertinoPageRoute(
                  builder: (_) => const _AccountGoogleScreen(),
                ),
              ),
            ),
          ]),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              'Link Email, Phone, and Google into one account. Unlinking Email or Phone requires a 6-digit verification code.',
              style: TextStyle(
                color: palette.mutedText,
                fontSize: 12,
                height: 1.4,
              ),
            ),
          ),
          const SizedBox(height: 24),
          _cardGroup(palette, [
            InkWell(
              onTap: () async {
                await accountService.signOut();
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Logged out of CloudeX.')),
                  );
                  Navigator.of(context).pop();
                }
              },
              child: const Padding(
                padding: EdgeInsets.symmetric(vertical: 13),
                child: Center(
                  child: Text(
                    'Log Out',
                    style: TextStyle(
                      color: AppSemanticColors.error,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ]),
        ],
      ),
    );
  }
}

/// Dedicated Email linking & verified unlink screen.
class _AccountEmailScreen extends StatefulWidget {
  const _AccountEmailScreen();

  @override
  State<_AccountEmailScreen> createState() => _AccountEmailScreenState();
}

class _AccountEmailScreenState extends State<_AccountEmailScreen> {
  late final TextEditingController _emailCtrl;
  final TextEditingController _unlinkCodeCtrl = TextEditingController();
  bool _saving = false;
  bool _unlinkStep = false;
  bool _unlinking = false;
  String? _unlinkInfo;
  String? _error;

  @override
  void initState() {
    super.initState();
    final acc = context.read<AccountService>().account;
    _emailCtrl = TextEditingController(text: acc.emailValue);
  }

  @override
  void dispose() {
    _emailCtrl.dispose();
    _unlinkCodeCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final email = _emailCtrl.text.trim().toLowerCase();
    if (!email.contains('@') || !email.contains('.')) {
      setState(() => _error = 'Enter a valid email address.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final accountService = context.read<AccountService>();
    final cloudState = context.read<CloudState>();
    final err = await accountService.linkEmail(email);
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _saving = false;
        _error = err;
      });
      return;
    }
    if (cloudState.isConnected) {
      await accountService.backupAccountMetadataToCloud(
        repoId: cloudState.repoId,
        hfToken: cloudState.hfToken,
        vaultRepoId: cloudState.vaultRepoId,
        sharingRepoId: cloudState.sharingRepoId,
      );
    }
    if (mounted) {
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Email linked to your account.')),
      );
      Navigator.pop(context);
    }
  }

  Future<void> _requestUnlinkCode() async {
    final accountService = context.read<AccountService>();
    final acc = accountService.account;
    if (acc.linkedMethodsCount <= 1) {
      setState(() =>
          _error = 'Link Phone or Google Account first before unlinking Email.');
      return;
    }
    setState(() {
      _unlinking = true;
      _error = null;
    });
    final code = await accountService.sendEmailVerificationCode(acc.emailValue);
    if (!mounted) return;
    setState(() {
      _unlinking = false;
      _unlinkStep = true;
      _unlinkInfo = 'Verification code sent to ${acc.emailValue}: $code';
    });
  }

  Future<void> _confirmUnlink() async {
    final code = _unlinkCodeCtrl.text.trim();
    if (code.length != 6) {
      setState(() => _error = 'Enter the 6-digit verification code.');
      return;
    }
    setState(() {
      _unlinking = true;
      _error = null;
    });
    final accountService = context.read<AccountService>();
    final err = await accountService.verifyEmailCodeAndUnlink(code: code);
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _unlinking = false;
        _error = err;
      });
      return;
    }
    setState(() => _unlinking = false);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Email unlinked from your account.')),
    );
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final acc = context.watch<AccountService>().account;
    final canUnlink = acc.hasEmail && acc.linkedMethodsCount > 1;

    return Scaffold(
      backgroundColor: palette.background,
      appBar: AppBar(
        backgroundColor: palette.background,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => Navigator.pop(context),
          child: Icon(CupertinoIcons.chevron_back,
              color: palette.primaryText, size: 22),
        ),
        title: Text(
          'Email',
          style: TextStyle(
            color: palette.primaryText,
            fontSize: 17,
            fontWeight: FontWeight.w600,
          ),
        ),
        centerTitle: true,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: palette.primarySurface,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Email Address',
                  style: TextStyle(
                    color: palette.secondaryText,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 8),
                CupertinoTextField(
                  controller: _emailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  placeholder: 'you@example.com',
                  placeholderStyle:
                      TextStyle(color: palette.mutedText, fontSize: 15),
                  style: TextStyle(color: palette.primaryText, fontSize: 15),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                  decoration: BoxDecoration(
                    color: palette.secondarySurface,
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _error!,
                    style: const TextStyle(
                      color: AppSemanticColors.error,
                      fontSize: 12.5,
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: CupertinoButton(
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    color: palette.primaryText,
                    borderRadius: BorderRadius.circular(12),
                    onPressed: _saving ? null : _save,
                    child: _saving
                        ? CupertinoActivityIndicator(
                            color: palette.background, radius: 9)
                        : Text(
                            acc.hasEmail ? 'Update Email' : 'Link Email',
                            style: TextStyle(
                              color: palette.background,
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                  ),
                ),
              ],
            ),
          ),
          if (acc.hasEmail) ...[
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: palette.primarySurface,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Unlink Email',
                    style: TextStyle(
                      color: palette.primaryText,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    canUnlink
                        ? 'Requires a 6-digit verification code before removing Email from this account.'
                        : 'Link Phone or Google Account first so you keep access to your account.',
                    style: TextStyle(
                      color: palette.mutedText,
                      fontSize: 12.5,
                      height: 1.35,
                    ),
                  ),
                  if (_unlinkStep) ...[
                    const SizedBox(height: 12),
                    if (_unlinkInfo != null) ...[
                      Text(
                        _unlinkInfo!,
                        style: TextStyle(
                          color: palette.secondaryText,
                          fontSize: 12.5,
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    CupertinoTextField(
                      controller: _unlinkCodeCtrl,
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      placeholder: 'Enter 6-digit code',
                      placeholderStyle:
                          TextStyle(color: palette.mutedText, fontSize: 15),
                      style: TextStyle(
                        color: palette.primaryText,
                        fontSize: 17,
                        letterSpacing: 4,
                        fontWeight: FontWeight.w600,
                      ),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(
                        color: palette.secondarySurface,
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: CupertinoButton(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      color: canUnlink
                          ? AppSemanticColors.error.withValues(alpha: 0.14)
                          : palette.secondarySurface,
                      borderRadius: BorderRadius.circular(12),
                      onPressed: (!canUnlink || _unlinking)
                          ? null
                          : (_unlinkStep
                              ? _confirmUnlink
                              : _requestUnlinkCode),
                      child: _unlinking
                          ? const CupertinoActivityIndicator(radius: 9)
                          : Text(
                              _unlinkStep
                                  ? 'Verify & Unlink Email'
                                  : 'Send Verification Code to Unlink',
                              style: TextStyle(
                                color: canUnlink
                                    ? AppSemanticColors.error
                                    : palette.mutedText,
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Dedicated Phone linking & verified SMS unlink screen.
class _AccountPhoneScreen extends StatefulWidget {
  const _AccountPhoneScreen();

  @override
  State<_AccountPhoneScreen> createState() => _AccountPhoneScreenState();
}

class _AccountPhoneScreenState extends State<_AccountPhoneScreen> {
  final TextEditingController _phoneCtrl = TextEditingController();
  final TextEditingController _codeCtrl = TextEditingController();
  final TextEditingController _unlinkCodeCtrl = TextEditingController();
  bool _codeSent = false;
  bool _busy = false;
  bool _unlinkStep = false;
  bool _unlinking = false;
  String? _error;
  String? _info;
  String? _unlinkInfo;

  @override
  void initState() {
    super.initState();
    final acc = context.read<AccountService>().account;
    if (acc.hasPhone) {
      _phoneCtrl.text = acc.phoneValue;
    }
  }

  @override
  void dispose() {
    _phoneCtrl.dispose();
    _codeCtrl.dispose();
    _unlinkCodeCtrl.dispose();
    super.dispose();
  }

  Future<void> _sendCode() async {
    final phone = _phoneCtrl.text.trim();
    if (phone.length < 8) {
      setState(
          () => _error = 'Enter a valid phone number (e.g. +60123456789).');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    final res = await context.read<AccountService>().sendPhoneOtp(phone);
    if (!mounted) return;
    if (res['ok'] == true) {
      final preview = res['otpCode']?.toString();
      setState(() {
        _busy = false;
        _codeSent = true;
        _info = preview != null
            ? 'Verification code: $preview'
            : 'A 6-digit SMS code has been sent to $phone.';
      });
    } else {
      setState(() {
        _busy = false;
        _error = res['error']?.toString() ?? 'Could not send SMS code.';
      });
    }
  }

  Future<void> _verifyCode() async {
    final code = _codeCtrl.text.trim();
    if (code.length != 6) {
      setState(() => _error = 'Enter the 6-digit verification code.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final accountService = context.read<AccountService>();
    final err = await accountService.verifyPhoneOtpAndLink(
      phoneNumber: _phoneCtrl.text.trim(),
      otpCode: code,
    );
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _busy = false;
        _error = err;
      });
      return;
    }
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Phone number linked to your account.')),
    );
    Navigator.pop(context);
  }

  Future<void> _requestUnlinkOtp() async {
    final accountService = context.read<AccountService>();
    final acc = accountService.account;
    if (acc.linkedMethodsCount <= 1) {
      setState(() =>
          _error = 'Link Email or Google Account first before unlinking Phone.');
      return;
    }
    setState(() {
      _unlinking = true;
      _error = null;
      _unlinkInfo = null;
    });
    final res = await accountService.sendPhoneOtp(acc.phoneValue);
    if (!mounted) return;
    if (res['ok'] == true) {
      final preview = res['otpCode']?.toString();
      setState(() {
        _unlinking = false;
        _unlinkStep = true;
        _unlinkInfo = preview != null
            ? 'Verification code: $preview'
            : 'A 6-digit SMS code has been sent to ${acc.phoneValue}.';
      });
    } else {
      setState(() {
        _unlinking = false;
        _error = res['error']?.toString() ?? 'Could not send SMS code.';
      });
    }
  }

  Future<void> _confirmUnlink() async {
    final code = _unlinkCodeCtrl.text.trim();
    if (code.length != 6) {
      setState(() => _error = 'Enter the 6-digit verification code.');
      return;
    }
    setState(() {
      _unlinking = true;
      _error = null;
    });
    final accountService = context.read<AccountService>();
    final err = await accountService.verifyPhoneOtpAndUnlink(otpCode: code);
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _unlinking = false;
        _error = err;
      });
      return;
    }
    setState(() => _unlinking = false);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Phone number unlinked from your account.')),
    );
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final acc = context.watch<AccountService>().account;
    final canUnlink = acc.hasPhone && acc.linkedMethodsCount > 1;

    return Scaffold(
      backgroundColor: palette.background,
      appBar: AppBar(
        backgroundColor: palette.background,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => Navigator.pop(context),
          child: Icon(CupertinoIcons.chevron_back,
              color: palette.primaryText, size: 22),
        ),
        title: Text(
          'Phone',
          style: TextStyle(
            color: palette.primaryText,
            fontSize: 17,
            fontWeight: FontWeight.w600,
          ),
        ),
        centerTitle: true,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: palette.primarySurface,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _codeSent ? '6-Digit Verification Code' : 'Phone Number',
                  style: TextStyle(
                    color: palette.secondaryText,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 8),
                if (!_codeSent)
                  CupertinoTextField(
                    controller: _phoneCtrl,
                    keyboardType: TextInputType.phone,
                    placeholder: '+60123456789',
                    placeholderStyle:
                        TextStyle(color: palette.mutedText, fontSize: 15),
                    style: TextStyle(color: palette.primaryText, fontSize: 15),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 13),
                    decoration: BoxDecoration(
                      color: palette.secondarySurface,
                      borderRadius: BorderRadius.circular(12),
                    ),
                  )
                else
                  CupertinoTextField(
                    controller: _codeCtrl,
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    placeholder: 'Enter 6-digit code',
                    placeholderStyle:
                        TextStyle(color: palette.mutedText, fontSize: 15),
                    style: TextStyle(
                      color: palette.primaryText,
                      fontSize: 18,
                      letterSpacing: 4,
                      fontWeight: FontWeight.w600,
                    ),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 13),
                    decoration: BoxDecoration(
                      color: palette.secondarySurface,
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                if (_info != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _info!,
                    style: TextStyle(
                      color: palette.secondaryText,
                      fontSize: 12.5,
                    ),
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _error!,
                    style: const TextStyle(
                      color: AppSemanticColors.error,
                      fontSize: 12.5,
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: CupertinoButton(
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    color: palette.primaryText,
                    borderRadius: BorderRadius.circular(12),
                    onPressed:
                        _busy ? null : (_codeSent ? _verifyCode : _sendCode),
                    child: _busy
                        ? CupertinoActivityIndicator(
                            color: palette.background, radius: 9)
                        : Text(
                            _codeSent ? 'Verify & Link Phone' : 'Send Code',
                            style: TextStyle(
                              color: palette.background,
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                  ),
                ),
              ],
            ),
          ),
          if (acc.hasPhone) ...[
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: palette.primarySurface,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Unlink Phone',
                    style: TextStyle(
                      color: palette.primaryText,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    canUnlink
                        ? 'Requires SMS verification before removing ${acc.phoneValue} from this account.'
                        : 'Link Email or Google Account first so you keep access to your account.',
                    style: TextStyle(
                      color: palette.mutedText,
                      fontSize: 12.5,
                      height: 1.35,
                    ),
                  ),
                  if (_unlinkStep) ...[
                    const SizedBox(height: 12),
                    if (_unlinkInfo != null) ...[
                      Text(
                        _unlinkInfo!,
                        style: TextStyle(
                          color: palette.secondaryText,
                          fontSize: 12.5,
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    CupertinoTextField(
                      controller: _unlinkCodeCtrl,
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      placeholder: 'Enter 6-digit SMS code',
                      placeholderStyle:
                          TextStyle(color: palette.mutedText, fontSize: 15),
                      style: TextStyle(
                        color: palette.primaryText,
                        fontSize: 17,
                        letterSpacing: 4,
                        fontWeight: FontWeight.w600,
                      ),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(
                        color: palette.secondarySurface,
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: CupertinoButton(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      color: canUnlink
                          ? AppSemanticColors.error.withValues(alpha: 0.14)
                          : palette.secondarySurface,
                      borderRadius: BorderRadius.circular(12),
                      onPressed: (!canUnlink || _unlinking)
                          ? null
                          : (_unlinkStep ? _confirmUnlink : _requestUnlinkOtp),
                      child: _unlinking
                          ? const CupertinoActivityIndicator(radius: 9)
                          : Text(
                              _unlinkStep
                                  ? 'Verify & Unlink Phone'
                                  : 'Send SMS Code to Unlink',
                              style: TextStyle(
                                color: canUnlink
                                    ? AppSemanticColors.error
                                    : palette.mutedText,
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Dedicated Google Account screen with one-account linking and
/// Permanent Delete Account (Pilihan A: keeps 3 HF datasets by default with opt-in delete).
class _AccountGoogleScreen extends StatefulWidget {
  const _AccountGoogleScreen();

  @override
  State<_AccountGoogleScreen> createState() => _AccountGoogleScreenState();
}

class _AccountGoogleScreenState extends State<_AccountGoogleScreen> {
  bool _busy = false;
  bool _deleting = false;
  String? _error;

  Future<void> _connectGoogle() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final accountService = context.read<AccountService>();
    final cloudState = context.read<CloudState>();

    if (kIsWeb) {
      final res = await triggerWebGoogleSignInPopup();
      if (!mounted) return;
      if (res['ok'] != true) {
        setState(() {
          _busy = false;
          if (res['cancelled'] != true) {
            _error = res['error']?.toString() ?? 'Google Sign-In failed.';
          }
        });
        return;
      }
      final email = res['email']?.toString() ?? '';
      final name = res['displayName']?.toString() ?? email.split('@').first;
      final err = await accountService.linkGoogleAccount(
        email: email,
        displayName: name,
      );
      if (err != null && mounted) {
        setState(() {
          _busy = false;
          _error = err;
        });
        return;
      }
    } else {
      final err = await accountService.linkNativeGooglePicker();
      if (!mounted) return;
      if (err != null) {
        setState(() {
          _busy = false;
          if (err != 'Google Sign-In was cancelled.') _error = err;
        });
        return;
      }
    }

    if (cloudState.isConnected) {
      await accountService.backupAccountMetadataToCloud(
        repoId: cloudState.repoId,
        hfToken: cloudState.hfToken,
        vaultRepoId: cloudState.vaultRepoId,
        sharingRepoId: cloudState.sharingRepoId,
      );
    }

    if (mounted) {
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Google Account linked.')),
      );
    }
  }

  Future<void> _confirmPermanentDelete() async {
    final palette = AppPalette.of(context);
    bool deleteCloudDatasets = false;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: palette.primarySurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          title: Text(
            'Delete Account Permanently?',
            style: TextStyle(
              color: palette.primaryText,
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'This permanently deletes your CloudeX account, revokes connected PCs (X:\\), and clears your API key, Vault PIN, and local cache.',
                style: TextStyle(
                  color: palette.secondaryText,
                  fontSize: 13.5,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 14),
              InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => setDialogState(
                    () => deleteCloudDatasets = !deleteCloudDatasets),
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: palette.secondarySurface,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 22,
                        height: 22,
                        child: Checkbox(
                          value: deleteCloudDatasets,
                          activeColor: AppSemanticColors.error,
                          onChanged: (v) => setDialogState(
                              () => deleteCloudDatasets = v ?? false),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Also delete all 3 Cloud datasets on Hugging Face',
                              style: TextStyle(
                                color: palette.primaryText,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              deleteCloudDatasets
                                  ? 'Phone Storage, PC Cloud Disk, and Private Vault datasets on Hugging Face will be permanently deleted.'
                                  : 'Unchecked (recommended): your 3 Hugging Face datasets remain safe on your Hugging Face account.',
                              style: TextStyle(
                                color: deleteCloudDatasets
                                    ? AppSemanticColors.error
                                    : palette.mutedText,
                                fontSize: 11.5,
                                height: 1.35,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(
                'Cancel',
                style: TextStyle(color: palette.secondaryText),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text(
                'Delete Permanently',
                style: TextStyle(
                  color: AppSemanticColors.error,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() {
      _deleting = true;
      _error = null;
    });

    final accountService = context.read<AccountService>();
    final cloudState = context.read<CloudState>();

    // Revoke any connected PCs first so X:\ unmounts automatically.
    try {
      final pcs = await cloudState.fetchConnectedPcs();
      for (final pc in pcs) {
        final id = pc['deviceId']?.toString() ?? '';
        if (id.isNotEmpty) {
          await cloudState.revokePcDevice(id);
        }
      }
    } catch (_) {}

    final prefs = await SharedPreferences.getInstance();
    final pcRepo =
        cloudState.pcRepoId.isNotEmpty ? cloudState.pcRepoId : (prefs.getString('pc_repo_id') ?? '');

    final result = await accountService.deleteAccountPermanently(
      hfToken: cloudState.hfToken,
      datasetRepoIds: [
        cloudState.repoId,
        pcRepo,
        cloudState.vaultRepoId,
      ],
      deleteCloudDatasets: deleteCloudDatasets,
    );
    await cloudState.disconnectHuggingFace();

    if (!mounted) return;
    setState(() => _deleting = false);

    final msg = deleteCloudDatasets
        ? 'Account and ${result['deletedDatasets']} cloud dataset(s) permanently deleted.'
        : 'Account permanently deleted. Your Hugging Face datasets were kept safe.';
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

    // Pop back to Profile & Account root.
    Navigator.of(context).popUntil((route) => route.isFirst || route.settings.name == '/profile');
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final acc = context.watch<AccountService>().account;
    final isLinked = acc.hasGoogle;

    return Scaffold(
      backgroundColor: palette.background,
      appBar: AppBar(
        backgroundColor: palette.background,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => Navigator.pop(context),
          child: Icon(CupertinoIcons.chevron_back,
              color: palette.primaryText, size: 22),
        ),
        title: Text(
          'Google Account',
          style: TextStyle(
            color: palette.primaryText,
            fontSize: 17,
            fontWeight: FontWeight.w600,
          ),
        ),
        centerTitle: true,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: palette.primarySurface,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      isLinked
                          ? CupertinoIcons.checkmark_seal_fill
                          : CupertinoIcons.globe,
                      color: isLinked
                          ? AppSemanticColors.success
                          : palette.secondaryText,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        isLinked ? 'Connected' : 'Not connected',
                        style: TextStyle(
                          color: palette.primaryText,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  isLinked
                      ? acc.googleEmailValue
                      : 'Link your Google account to sign in alongside your Email and Phone.',
                  style: TextStyle(
                    color: palette.mutedText,
                    fontSize: 13,
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _error!,
                    style: const TextStyle(
                      color: AppSemanticColors.error,
                      fontSize: 12.5,
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: CupertinoButton(
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    color: palette.primaryText,
                    borderRadius: BorderRadius.circular(12),
                    onPressed: (_busy || _deleting) ? null : _connectGoogle,
                    child: _busy
                        ? CupertinoActivityIndicator(
                            color: palette.background, radius: 9)
                        : Text(
                            isLinked
                                ? 'Switch Google Account'
                                : 'Connect Google Account',
                            style: TextStyle(
                              color: palette.background,
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: palette.primarySurface,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Permanent Account Deletion',
                  style: TextStyle(
                    color: AppSemanticColors.error,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Google Account cannot be unlinked separately. Deleting your account removes your CloudeX profile, revokes connected PCs, and lets you choose whether to keep or delete your 3 Hugging Face datasets.',
                  style: TextStyle(
                    color: palette.mutedText,
                    fontSize: 12.5,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: CupertinoButton(
                    padding: const EdgeInsets.symmetric(vertical: 12.5),
                    color: AppSemanticColors.error.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                    onPressed: (_busy || _deleting)
                        ? null
                        : _confirmPermanentDelete,
                    child: _deleting
                        ? const CupertinoActivityIndicator(radius: 9)
                        : const Text(
                            'Delete Account Permanently',
                            style: TextStyle(
                              color: AppSemanticColors.error,
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                            ),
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
}

/// Dedicated Change Password screen opened from Account Information.
class _AccountPasswordScreen extends StatefulWidget {
  const _AccountPasswordScreen();

  @override
  State<_AccountPasswordScreen> createState() => _AccountPasswordScreenState();
}

class _AccountPasswordScreenState extends State<_AccountPasswordScreen> {
  final TextEditingController _currentCtrl = TextEditingController();
  final TextEditingController _newCtrl = TextEditingController();
  final TextEditingController _confirmCtrl = TextEditingController();
  bool _obscureCurrent = true;
  bool _obscureNew = true;
  bool _obscureConfirm = true;
  bool _busy = false;
  bool _sendingReset = false;
  String? _error;
  String? _info;

  @override
  void dispose() {
    _currentCtrl.dispose();
    _newCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    final accountService = context.read<AccountService>();
    final err = await accountService.changePassword(
      currentPassword: _currentCtrl.text,
      newPassword: _newCtrl.text,
      confirmPassword: _confirmCtrl.text,
    );
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _busy = false;
        _error = err;
      });
      return;
    }
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Password updated.')),
    );
    Navigator.pop(context);
  }

  Future<void> _sendResetEmail() async {
    final accountService = context.read<AccountService>();
    final email = accountService.account.emailValue;
    if (email.isEmpty) {
      setState(() => _error = 'Link an Email address first to reset password.');
      return;
    }
    setState(() {
      _sendingReset = true;
      _error = null;
      _info = null;
    });
    final res = await accountService.requestAccountRecovery(email);
    if (!mounted) return;
    setState(() {
      _sendingReset = false;
      _info = res;
    });
  }

  Widget _passwordField({
    required AppPalette palette,
    required String label,
    required String placeholder,
    required TextEditingController controller,
    required bool obscure,
    required VoidCallback onToggle,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: palette.secondaryText,
            fontSize: 12.5,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 6),
        CupertinoTextField(
          controller: controller,
          obscureText: obscure,
          placeholder: placeholder,
          placeholderStyle: TextStyle(color: palette.mutedText, fontSize: 15),
          style: TextStyle(color: palette.primaryText, fontSize: 15),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          decoration: BoxDecoration(
            color: palette.secondarySurface,
            borderRadius: BorderRadius.circular(12),
          ),
          suffix: CupertinoButton(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            minimumSize: Size.zero,
            onPressed: onToggle,
            child: Icon(
              obscure ? CupertinoIcons.eye : CupertinoIcons.eye_slash,
              color: palette.mutedText,
              size: 18,
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final acc = context.watch<AccountService>().account;

    return Scaffold(
      backgroundColor: palette.background,
      appBar: AppBar(
        backgroundColor: palette.background,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => Navigator.pop(context),
          child: Icon(CupertinoIcons.chevron_back,
              color: palette.primaryText, size: 22),
        ),
        title: Text(
          'Change Password',
          style: TextStyle(
            color: palette.primaryText,
            fontSize: 17,
            fontWeight: FontWeight.w600,
          ),
        ),
        centerTitle: true,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: palette.primarySurface,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!acc.hasEmail) ...[
                  Text(
                    'Link an Email address in Account Information first before setting or changing your password.',
                    style: TextStyle(
                      color: palette.mutedText,
                      fontSize: 13,
                      height: 1.4,
                    ),
                  ),
                ] else ...[
                  _passwordField(
                    palette: palette,
                    label: 'Current Password',
                    placeholder: 'Enter current password',
                    controller: _currentCtrl,
                    obscure: _obscureCurrent,
                    onToggle: () =>
                        setState(() => _obscureCurrent = !_obscureCurrent),
                  ),
                  const SizedBox(height: 14),
                  _passwordField(
                    palette: palette,
                    label: 'New Password',
                    placeholder: 'At least 6 characters',
                    controller: _newCtrl,
                    obscure: _obscureNew,
                    onToggle: () => setState(() => _obscureNew = !_obscureNew),
                  ),
                  const SizedBox(height: 14),
                  _passwordField(
                    palette: palette,
                    label: 'Confirm New Password',
                    placeholder: 'Re-enter new password',
                    controller: _confirmCtrl,
                    obscure: _obscureConfirm,
                    onToggle: () =>
                        setState(() => _obscureConfirm = !_obscureConfirm),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _error!,
                      style: const TextStyle(
                        color: AppSemanticColors.error,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                  if (_info != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _info!,
                      style: const TextStyle(
                        color: AppSemanticColors.success,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    child: CupertinoButton(
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      color: palette.primaryText,
                      borderRadius: BorderRadius.circular(12),
                      onPressed: _busy ? null : _submit,
                      child: _busy
                          ? CupertinoActivityIndicator(
                              color: palette.background, radius: 9)
                          : Text(
                              'Update Password',
                              style: TextStyle(
                                color: palette.background,
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Center(
                    child: _sendingReset
                        ? const CupertinoActivityIndicator(radius: 8)
                        : Wrap(
                            alignment: WrapAlignment.center,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                'Forgot current password? ',
                                style: TextStyle(
                                  color: palette.mutedText,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w400,
                                ),
                              ),
                              MouseRegion(
                                cursor: SystemMouseCursors.click,
                                child: GestureDetector(
                                  onTap: _sendResetEmail,
                                  child: Text(
                                    'Send reset email',
                                    style: TextStyle(
                                      color: palette.isDark
                                          ? const Color(0xFF0A84FF)
                                          : const Color(0xFF007AFF),
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
