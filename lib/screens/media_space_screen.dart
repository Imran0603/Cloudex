import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../services/account_service.dart';
import '../services/backend_gateway_service.dart';
import '../services/cloud_state.dart';
import '../services/hf_service.dart';
import '../theme/app_tokens.dart';
import '../widgets/ai_smart_name_dialog.dart';
import '../widgets/liquid_glass.dart';

/// Adaptive Light/Dark PC Cloud Drive Link & Remote Control Screen (mounted as X:\ below D:\ on Windows).
class PcCloudLinkScreen extends StatefulWidget {
  const PcCloudLinkScreen({super.key});

  @override
  State<PcCloudLinkScreen> createState() => _PcCloudLinkScreenState();
}

class _PcCloudLinkScreenState extends State<PcCloudLinkScreen> {
  static const String _basePcInstallCmd = 'npx cx-pc';

  final TextEditingController _pairCodeCtrl = TextEditingController();
  bool _isApprovingPair = false;
  bool _isLoadingPcs = false;
  final Set<String> _uninstallingIds = <String>{};
  List<Map<String, dynamic>> _devices = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _initAndLoadPcs());
  }

  @override
  void dispose() {
    _pairCodeCtrl.dispose();
    super.dispose();
  }

  Future<void> _initAndLoadPcs() async {
    if (!mounted) return;
    final state = Provider.of<CloudState>(context, listen: false);
    if (state.isConnected && state.hfToken.trim().isNotEmpty) {
      // Proactively index bound account + HF API key + 3 datasets in .pc_vault
      // so signing in on PC via Google, Email, Phone, or Pair Code detects them immediately.
      unawaited(
        BackendGatewayService.instance.syncPcVaultKey(
          hfToken: state.hfToken,
          phoneRepoId: state.repoId,
          pcRepoId: state.pcRepoId,
          vaultRepoId: state.vaultRepoId,
        ),
      );
    }
    await _loadPcs();
  }

  Future<void> _loadPcs() async {
    if (!mounted) return;
    final state = Provider.of<CloudState>(context, listen: false);
    if (!state.isConnected || state.hfToken.isEmpty) {
      setState(() => _devices = []);
      return;
    }
    setState(() => _isLoadingPcs = true);
    try {
      final list = await state.fetchConnectedPcs();
      if (mounted) {
        setState(() {
          _devices = list;
          _isLoadingPcs = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoadingPcs = false);
    }
  }

  Future<void> _approvePairCode(CloudState state) async {
    final code = _pairCodeCtrl.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (code.length != 6) {
      _showNotice('Enter the 6-digit pair code shown on your PC.');
      return;
    }
    if (!state.isConnected || state.hfToken.trim().isEmpty) {
      _showNotice('Connect your Hugging Face API key in Settings first.');
      return;
    }

    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _isApprovingPair = true);
    try {
      var phoneRepo = state.repoId;
      var pcRepo = state.pcRepoId;
      var vaultRepo = state.vaultRepoId;
      if (phoneRepo.isEmpty || pcRepo.isEmpty || vaultRepo.isEmpty) {
        final discovered = await HfService.ensureThreeRandomDatasets(
          token: state.hfToken.trim(),
          createMissing: true,
        );
        phoneRepo = discovered['phoneRepoId'] ?? phoneRepo;
        pcRepo = discovered['pcRepoId'] ?? pcRepo;
        vaultRepo = discovered['vaultRepoId'] ?? vaultRepo;
      }

      final res = await BackendGatewayService.instance.approvePcPairCode(
        code: code,
        hfToken: state.hfToken,
        phoneRepoId: phoneRepo,
        pcRepoId: pcRepo,
        vaultRepoId: vaultRepo,
      );
      if (!mounted) return;
      _showNotice(res.message);
      if (res.ok) {
        _pairCodeCtrl.clear();
        // Wait briefly for the PC CLI to finish mounting X:\ and writing .pc_devices.json
        await Future<void>.delayed(const Duration(milliseconds: 2800));
        if (mounted) await _loadPcs();
      }
    } catch (e) {
      if (mounted) _showNotice('Pairing failed: $e');
    } finally {
      if (mounted) setState(() => _isApprovingPair = false);
    }
  }

  Future<void> _uninstallPc(String deviceId, String pcName) async {
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text('Uninstall $pcName?'),
        content: const Padding(
          padding: EdgeInsets.only(top: 6),
          child: Text(
            'This will unmount the X:\\ cloud drive on that PC and remove all local CloudeX PC files and credentials.',
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Uninstall'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _uninstallingIds.add(deviceId));
    final state = Provider.of<CloudState>(context, listen: false);
    final ok = await state.revokePcDevice(deviceId);
    if (!ok) {
      if (mounted) {
        setState(() => _uninstallingIds.remove(deviceId));
        _showNotice('Could not send uninstall command. Check connection.');
      }
      return;
    }

    // Give an online PC daemon ~4.5s (heartbeat is 3.5s) to unmount X:\ and self-delete,
    // then purge the device row from .pc_devices.json so it never stays stuck on "Uninstalling..."
    // (an offline PC will still catch the durable edge revoke tombstone when it turns back on).
    for (int i = 0; i < 3; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 1600));
      if (!mounted) return;
      final latest = await state.fetchConnectedPcs();
      if (!latest.any((d) => d['deviceId']?.toString() == deviceId)) {
        if (!mounted) return;
        setState(() {
          _uninstallingIds.remove(deviceId);
          _devices = latest;
        });
        _showNotice('$pcName uninstalled cleanly.');
        return;
      }
    }

    await state.removePcDevice(deviceId);
    if (mounted) {
      setState(() {
        _uninstallingIds.remove(deviceId);
        _devices.removeWhere((d) => d['deviceId']?.toString() == deviceId);
      });
      _showNotice('Uninstalled $pcName (drive X:\\ will unmount automatically if offline).');
    }
  }

  void _copyCommand(String cmd) {
    Clipboard.setData(ClipboardData(text: cmd));
    HapticFeedback.lightImpact();
    _showNotice('Command copied to clipboard.');
  }

  void _showNotice(String msg) {
    final palette = AppPalette.of(context);
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        backgroundColor: palette.elevatedSurface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        duration: const Duration(seconds: 3),
        content: Text(
          msg,
          style: TextStyle(color: palette.primaryText, fontSize: 13),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = Provider.of<CloudState>(context);
    final palette = AppPalette.of(context);
    final uninstallBg = palette.isDark
        ? const Color(0xFF2B1618)
        : const Color(0xFFFEE2E2);

    return Scaffold(
      backgroundColor: palette.background,
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          CloudCollapsingAppBar(
            title: 'PC',
            backgroundColor: palette.background,
            titleColor: palette.primaryText,
            leading: CupertinoButton(
              padding: EdgeInsets.zero,
              minimumSize: const Size(44, 44),
              onPressed: () => Navigator.of(context).maybePop(),
              child: Icon(
                CupertinoIcons.chevron_back,
                color: palette.primaryText,
                size: 24,
              ),
            ),
            actions: [
              CupertinoButton(
                padding: EdgeInsets.zero,
                minimumSize: const Size(40, 40),
                onPressed: _isLoadingPcs ? null : _loadPcs,
                child: _isLoadingPcs
                    ? CupertinoActivityIndicator(
                        color: palette.primaryText, radius: 9)
                    : Icon(
                        CupertinoIcons.refresh,
                        color: palette.primaryText,
                        size: 20,
                      ),
              ),
            ],
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(18, 6, 18, 36),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                // 1. Connect Windows PC via 1 Command
                LiquidGlass(
                  blur: 24,
                  refractStrength: 13.5,
                  chromaticStrength: 1.7,
                  borderRadius: BorderRadius.circular(22),
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Connect Windows PC',
                        style: TextStyle(
                          color: palette.primaryText,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Run in PowerShell or Terminal on your PC to sign in with your bound CloudeX account and mount Cloud Disk X:\\ automatically.',
                        style: TextStyle(
                          color: palette.secondaryText,
                          fontSize: 12.5,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 12),
                        decoration: BoxDecoration(
                          color: palette.isDark
                              ? Colors.black.withValues(alpha: 0.34)
                              : const Color(0xFF0F172A).withValues(alpha: 0.06),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: palette.isDark
                                ? Colors.white.withValues(alpha: 0.08)
                                : Colors.black.withValues(alpha: 0.07),
                          ),
                        ),
                        child: Text(
                          _basePcInstallCmd,
                          style: TextStyle(
                            color: palette.primaryText,
                            fontFamily: 'monospace',
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: LiquidGlass(
                          onTap: () => _copyCommand(_basePcInstallCmd),
                          blur: 18,
                          refractStrength: 10.0,
                          borderRadius: BorderRadius.circular(14),
                          tintColor: palette.isDark
                              ? Colors.white.withValues(alpha: 0.12)
                              : Colors.white.withValues(alpha: 0.78),
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          child: Center(
                            child: Text(
                              'Copy Command',
                              style: TextStyle(
                                color: palette.primaryText,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        'PC Commands:  cloudex status  |  cloudex sync  |  cloudex uninstall',
                        style: TextStyle(
                          color: palette.mutedText,
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 14),

                // 2. Instant 1-Tap Phone Approval via 6-Digit Pair Code
                LiquidGlass(
                  blur: 22,
                  refractStrength: 12.0,
                  borderRadius: BorderRadius.circular(22),
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Pair with 6-Digit Code',
                        style: TextStyle(
                          color: palette.primaryText,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Enter the 6-digit code shown on your PC terminal to link your bound account and Hugging Face datasets in one tap.',
                        style: TextStyle(
                          color: palette.secondaryText,
                          fontSize: 12.5,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: CupertinoTextField(
                              controller: _pairCodeCtrl,
                              keyboardType: TextInputType.number,
                              maxLength: 7,
                              placeholder: 'e.g. 849271',
                              placeholderStyle: TextStyle(
                                color: palette.mutedText,
                                fontSize: 14,
                              ),
                              style: TextStyle(
                                color: palette.primaryText,
                                fontFamily: 'monospace',
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 1.8,
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 11,
                              ),
                              decoration: BoxDecoration(
                                color: palette.isDark
                                    ? Colors.black.withValues(alpha: 0.34)
                                    : const Color(0xFF0F172A)
                                        .withValues(alpha: 0.06),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: palette.border.withValues(alpha: 0.7),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          CupertinoButton(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 11,
                            ),
                            color: palette.primaryAccent,
                            borderRadius: BorderRadius.circular(12),
                            onPressed: _isApprovingPair
                                ? null
                                : () => _approvePairCode(state),
                            child: _isApprovingPair
                                ? const CupertinoActivityIndicator(
                                    color: Colors.white,
                                    radius: 9,
                                  )
                                : const Text(
                                    'Connect PC',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 22),

                // 3. Connected PCs (Live Browse & Remote Uninstall)
                Padding(
                  padding: const EdgeInsets.only(left: 2, bottom: 10),
                  child: Text(
                    'Connected PCs',
                    style: TextStyle(
                      color: palette.primaryText,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (_devices.isEmpty)
                  LiquidGlass(
                    blur: 22,
                    borderRadius: BorderRadius.circular(20),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 22),
                    child: Text(
                      !state.isConnected
                          ? 'Connect your CloudeX account and Hugging Face storage first to link a Windows PC.'
                          : 'No PCs connected yet. Run npx cx-pc on your Windows PC and approve with the 6-digit code above.',
                      style: TextStyle(
                        color: palette.secondaryText,
                        fontSize: 13,
                      ),
                    ),
                  )
                else
                  ..._devices.map((d) {
                    final deviceId = d['deviceId']?.toString() ?? '';
                    final pcName = d['name']?.toString() ?? 'Windows PC';
                    final drive = d['drive']?.toString() ?? 'X:\\';
                    final isUninstalling = _uninstallingIds.contains(deviceId) ||
                        d['status']?.toString() == 'uninstall';

                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: LiquidGlass(
                        blur: 22,
                        refractStrength: 12.0,
                        borderRadius: BorderRadius.circular(18),
                        padding: const EdgeInsets.all(14),
                        onTap: isUninstalling
                            ? null
                            : () {
                                HapticFeedback.lightImpact();
                                Navigator.of(context).push(
                                  CupertinoPageRoute(
                                    builder: (_) => _PcDriveBrowserScreen(
                                      pcName: pcName,
                                      drive: drive,
                                    ),
                                  ),
                                );
                              },
                        child: Row(
                          children: [
                            LiquidGlass(
                              blur: 14,
                              refractStrength: 8.0,
                              borderRadius: BorderRadius.circular(12),
                              padding: EdgeInsets.zero,
                              child: SizedBox(
                                width: 42,
                                height: 42,
                                child: Icon(
                                  CupertinoIcons.desktopcomputer,
                                  color: palette.primaryText,
                                  size: 20,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    pcName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: palette.primaryText,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    isUninstalling
                                        ? '$drive · Uninstalling on PC...'
                                        : '$drive · Connected · Tap to browse',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: isUninstalling
                                          ? AppSemanticColors.warning
                                          : palette.secondaryText,
                                      fontSize: 12.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            if (isUninstalling)
                              const Padding(
                                padding: EdgeInsets.symmetric(horizontal: 12),
                                child: CupertinoActivityIndicator(radius: 9),
                              )
                            else
                              LiquidGlass(
                                onTap: () => _uninstallPc(deviceId, pcName),
                                blur: 14,
                                refractStrength: 8.0,
                                borderRadius: BorderRadius.circular(12),
                                tintColor: uninstallBg,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 7),
                                child: const Text(
                                  'Uninstall',
                                  style: TextStyle(
                                    color: AppSemanticColors.error,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                  }),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}

class _PcDriveEntry {
  final String name;
  final String path;
  final bool isFolder;
  final String sizeLabel;
  final String modifiedLabel;
  final String ext;

  const _PcDriveEntry({
    required this.name,
    required this.path,
    required this.isFolder,
    required this.sizeLabel,
    required this.modifiedLabel,
    this.ext = '',
  });
}

class _PcDriveBrowserScreen extends StatefulWidget {
  final String pcName;
  final String drive;

  const _PcDriveBrowserScreen({
    required this.pcName,
    required this.drive,
  });

  @override
  State<_PcDriveBrowserScreen> createState() => _PcDriveBrowserScreenState();
}

class _PcDriveBrowserScreenState extends State<_PcDriveBrowserScreen> {
  String _currentFolder = '';
  bool _loading = false;
  List<_PcDriveEntry> _entries = [];

  @override
  void initState() {
    super.initState();
    _loadEntries();
  }

  Future<void> _loadEntries() async {
    final state = Provider.of<CloudState>(context, listen: false);
    if (!state.hasPcRepo || state.hfToken.isEmpty) {
      setState(() {
        _entries = const [];
        _loading = false;
      });
      return;
    }
    setState(() => _loading = true);
    try {
      final files = await HfService.fetchFiles(
        repoId: state.pcRepoId,
        token: state.hfToken,
      );
      if (!mounted) return;
      final prefix = _currentFolder.isEmpty ? '' : '$_currentFolder/';
      final folderNames = <String>{};
      final list = <_PcDriveEntry>[];
      for (final f in files) {
        if (!f.path.startsWith(prefix)) continue;
        final rel = f.path.substring(prefix.length);
        if (rel.contains('/')) {
          folderNames.add(rel.split('/').first);
        } else {
          list.add(_PcDriveEntry(
            name: f.filename,
            path: f.path,
            isFolder: false,
            sizeLabel: f.formattedSize,
            modifiedLabel: 'Synced',
            ext: f.extension,
          ));
        }
      }
      final folders = folderNames.toList()..sort();
      setState(() {
        _entries = [
          ...folders.map((fn) => _PcDriveEntry(
                name: fn,
                path: prefix.isEmpty ? fn : '$prefix$fn',
                isFolder: true,
                sizeLabel: 'Folder',
                modifiedLabel: 'Synced',
              )),
          ...list,
        ];
        _loading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _entries = const [];
          _loading = false;
        });
      }
    }
  }

  IconData _iconFor(_PcDriveEntry entry) {
    if (entry.isFolder) return CupertinoIcons.folder_fill;
    switch (entry.ext.toLowerCase()) {
      case 'pdf':
      case 'docx':
      case 'pptx':
      case 'xlsx':
      case 'md':
        return CupertinoIcons.doc_text_fill;
      case 'mp4':
      case 'mov':
        return CupertinoIcons.play_rectangle_fill;
      case 'png':
      case 'jpg':
      case 'jpeg':
        return CupertinoIcons.photo_fill;
      case 'zip':
      case 'apk':
        return CupertinoIcons.archivebox_fill;
      default:
        return CupertinoIcons.doc_fill;
    }
  }

  void _showFileSheet(_PcDriveEntry entry) {
    final palette = AppPalette.of(context);
    final winPath = '${widget.drive}${entry.path.replaceAll('/', r'\')}';
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: palette.primarySurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: palette.mutedText.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: palette.secondarySurface,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(_iconFor(entry),
                        color: palette.primaryText, size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          entry.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.primaryText,
                            fontSize: 15.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${entry.sizeLabel} · ${entry.modifiedLabel}',
                          style: TextStyle(
                            color: palette.mutedText,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: palette.secondarySurface,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  winPath,
                  style: TextStyle(
                    color: palette.secondaryText,
                    fontFamily: 'monospace',
                    fontSize: 12,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: CupertinoButton(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  color: palette.primaryText,
                  borderRadius: BorderRadius.circular(12),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: winPath));
                    Navigator.pop(ctx);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Copied $winPath')),
                    );
                  },
                  child: Text(
                    'Copy Windows Path',
                    style: TextStyle(
                      color: palette.background,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final displayPath = _currentFolder.isEmpty
        ? widget.drive
        : '${widget.drive}${_currentFolder.replaceAll('/', r'\')}';

    return Scaffold(
      backgroundColor: palette.background,
      appBar: CupertinoNavigationBar(
        backgroundColor: palette.background,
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
          onPressed: () {
            if (_currentFolder.isNotEmpty) {
              setState(() {
                final idx = _currentFolder.lastIndexOf('/');
                _currentFolder =
                    idx == -1 ? '' : _currentFolder.substring(0, idx);
              });
              _loadEntries();
            } else {
              Navigator.of(context).pop();
            }
          },
          child: Icon(CupertinoIcons.chevron_back,
              color: palette.primaryText, size: 21),
        ),
        middle: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              widget.pcName,
              style: TextStyle(
                color: palette.primaryText,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
            Text(
              displayPath,
              style: TextStyle(
                color: palette.mutedText,
                fontSize: 11,
                fontFamily: 'monospace',
              ),
            ),
          ],
        ),
        trailing: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: _loadEntries,
          child: Icon(CupertinoIcons.refresh,
              color: palette.secondaryText, size: 19),
        ),
      ),
      body: _loading
          ? const Center(child: CupertinoActivityIndicator())
          : _entries.isEmpty
              ? Center(
                  child: Text(
                    'No files in $displayPath yet',
                    style: TextStyle(color: palette.mutedText, fontSize: 14),
                  ),
                )
              : ListView.separated(
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 36),
                  itemCount: _entries.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final item = _entries[index];
                    return Material(
                      color: palette.primarySurface,
                      borderRadius: BorderRadius.circular(14),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () {
                          HapticFeedback.selectionClick();
                          if (item.isFolder) {
                            setState(() => _currentFolder = item.path);
                            _loadEntries();
                          } else {
                            _showFileSheet(item);
                          }
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 12),
                          child: Row(
                            children: [
                              Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  color: palette.secondarySurface,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Icon(
                                  _iconFor(item),
                                  color: palette.primaryText,
                                  size: 19,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      item.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: palette.primaryText,
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${item.sizeLabel} · ${item.modifiedLabel}',
                                      style: TextStyle(
                                        color: palette.mutedText,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Icon(
                                CupertinoIcons.chevron_forward,
                                color: palette.mutedText.withValues(alpha: 0.6),
                                size: 14,
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
    );
  }
}
