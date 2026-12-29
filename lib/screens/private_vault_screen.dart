import 'dart:async';
import 'dart:io';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:provider/provider.dart';
import '../services/cloud_state.dart';
import '../services/appearance_service.dart';
import '../models/cloud_file.dart';
import '../theme/app_theme.dart';
import '../widgets/ios_media_viewer.dart';
import '../widgets/gallery_folder_studio_view.dart';
import '../widgets/ai_ask_dialog.dart';
import '../widgets/ai_smart_name_dialog.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/drag_select_grid.dart';
import '../widgets/video_thumbnail_widget.dart';

class PrivateVaultScreen extends StatefulWidget {
  const PrivateVaultScreen({super.key});

  @override
  State<PrivateVaultScreen> createState() => _PrivateVaultScreenState();
}

class _PrivateVaultScreenState extends State<PrivateVaultScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  String _pin = '';
  String? _pendingPin;
  String? _errorMessage;
  String _vaultFilter = 'all';
  String? _activeVaultFolder;
  String? _activeVaultAlbum;
  bool _selectionMode = false;
  final Set<String> _selectedIds = {};
  final DragSelectController _dragSelect = DragSelectController();
  CloudState? _vaultCloudState;

  List<CloudFile> _filteredVaultFiles(CloudState state) {
    var vaultFiles =
        state.allFiles.where((f) => f.isVault && !f.isDeleted).toList();
    if (_activeVaultAlbum != null) {
      final target = collectionNameKey(_activeVaultAlbum!);
      vaultFiles = vaultFiles
          .where((f) =>
              f.albumName != null && collectionNameKey(f.albumName!) == target)
          .toList();
    } else if (_activeVaultFolder != null) {
      final target = collectionNameKey(_activeVaultFolder!);
      vaultFiles = vaultFiles
          .where((f) =>
              f.folderName != null &&
              collectionNameKey(f.folderName!) == target)
          .toList();
    } else if (_vaultFilter != 'folders' && _vaultFilter != 'albums') {
      vaultFiles = vaultFiles
          .where((f) =>
              (f.folderName == null || f.folderName!.isEmpty) &&
              (f.albumName == null || f.albumName!.isEmpty))
          .toList();
    }
    if (_vaultFilter == 'media') {
      vaultFiles = vaultFiles.where((f) => f.isMedia).toList();
    } else if (_vaultFilter == 'docs') {
      vaultFiles = vaultFiles.where((f) => !f.isMedia).toList();
    }
    vaultFiles.sort((a, b) {
      final ta = a.modifiedAt.isAfter(a.createdAt) ? a.modifiedAt : a.createdAt;
      final tb = b.modifiedAt.isAfter(b.createdAt) ? b.modifiedAt : b.createdAt;
      return tb.compareTo(ta);
    });
    return vaultFiles;
  }

  void _toggleVaultSelection(String id) {
    setState(() {
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
        if (_selectedIds.isEmpty) _selectionMode = false;
      } else {
        _selectedIds.add(id);
      }
    });
  }

  void _exitVaultSelection() {
    setState(() {
      _selectedIds.clear();
      _selectionMode = false;
    });
  }

  Future<String?> _showCreateVaultAlbumDialog(
    BuildContext context,
    CloudState state,
  ) async {
    final ctrl = TextEditingController();
    final created = await showCupertinoDialog<String>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('New Private Album'),
        content: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: CupertinoTextField(
            controller: ctrl,
            autofocus: true,
            placeholder: 'Album name',
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () {
              final name = ctrl.text.trim();
              if (name.isNotEmpty) {
                state.createMediaAlbum(name, isVault: true);
                Navigator.pop(ctx, name);
              }
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    return created;
  }

  void _showMoveToVaultAlbumSheet(
    BuildContext context,
    CloudState state,
    List<CloudFile> selectedFiles,
    AppPalette palette,
    Color accent,
  ) {
    final mediaOnly = selectedFiles.where((f) => f.isMedia).toList();
    if (mediaOnly.isEmpty) return;
    final albums = state.mediaAlbums(isVault: true);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: palette.secondarySurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Add ${mediaOnly.length} item${mediaOnly.length == 1 ? '' : 's'} to Vault Album',
                    style: TextStyle(
                      color: palette.primaryText,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    onPressed: () async {
                      Navigator.pop(ctx);
                      final newName =
                          await _showCreateVaultAlbumDialog(context, state);
                      if (newName != null && mounted) {
                        await state.moveFilesToAlbum(mediaOnly, newName);
                        _exitVaultSelection();
                      }
                    },
                    child: Text(
                      '+ New',
                      style: TextStyle(
                        color: accent,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (_activeVaultAlbum != null ||
                  mediaOnly.any((f) => (f.albumName ?? '').isNotEmpty))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(CupertinoIcons.arrow_uturn_left,
                      color: palette.primaryText),
                  title: Text('Remove from Album (Vault Root)',
                      style: TextStyle(color: palette.primaryText)),
                  onTap: () async {
                    Navigator.pop(ctx);
                    await state.moveFilesToAlbum(mediaOnly, null);
                    _exitVaultSelection();
                  },
                ),
              for (final album in albums)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading:
                      Icon(CupertinoIcons.photo_on_rectangle, color: accent),
                  title: Text(album.name,
                      style: TextStyle(color: palette.primaryText)),
                  subtitle: Text('${album.itemCount} item(s)',
                      style: TextStyle(color: palette.mutedText, fontSize: 12)),
                  onTap: () async {
                    Navigator.pop(ctx);
                    final mode = await CompactActionSheet.askMoveOrCopy(
                      context,
                      destinationName: album.name,
                      count: mediaOnly.length,
                    );
                    if (mode == null || !mounted) return;
                    if (mode == 'copy') {
                      await state.copyFilesToAlbum(mediaOnly, album.name);
                    } else {
                      await state.moveFilesToAlbum(mediaOnly, album.name);
                    }
                    _exitVaultSelection();
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<String?> _showCreateVaultFolderDialog(
    BuildContext context,
    CloudState state,
  ) async {
    final ctrl = TextEditingController();
    final created = await showCupertinoDialog<String>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('New Private Folder'),
        content: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: CupertinoTextField(
            controller: ctrl,
            autofocus: true,
            placeholder: 'Folder name',
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () {
              final name = ctrl.text.trim();
              if (name.isNotEmpty) {
                state.createFolder(name, isVault: true);
                Navigator.pop(ctx, name);
              }
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    return created;
  }

  Future<void> _showRenameVaultFolderDialog(
    BuildContext context,
    CloudState state,
    String oldName,
  ) async {
    final ctrl = TextEditingController(text: oldName);
    await showCupertinoDialog<void>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Rename Private Folder'),
        content: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: CupertinoTextField(
            controller: ctrl,
            autofocus: true,
            placeholder: 'New folder name',
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () async {
              final next = ctrl.text.trim();
              Navigator.pop(ctx);
              if (next.isNotEmpty && next != oldName) {
                await state.renameFolder(oldName, next, isVault: true);
                if (mounted &&
                    _activeVaultFolder?.toLowerCase() ==
                        oldName.toLowerCase()) {
                  setState(() => _activeVaultFolder = next);
                }
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    ctrl.dispose();
  }

  void _showMoveToVaultFolderSheet(
    BuildContext context,
    CloudState state,
    List<CloudFile> selectedFiles,
    AppPalette palette,
    Color accent,
  ) {
    if (selectedFiles.isEmpty) return;
    final folders = state.galleryFolders(isVault: true);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: palette.secondarySurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Move ${selectedFiles.length} item${selectedFiles.length == 1 ? '' : 's'} to Folder',
                    style: TextStyle(
                      color: palette.primaryText,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    onPressed: () async {
                      Navigator.pop(ctx);
                      final newName =
                          await _showCreateVaultFolderDialog(context, state);
                      if (newName != null && newName.isNotEmpty) {
                        await state.moveFilesToFolder(selectedFiles, newName);
                        if (!mounted) return;
                        _exitVaultSelection();
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              backgroundColor: accent,
                              content: Text(
                                'Moved ${selectedFiles.length} item(s) to "$newName".',
                              ),
                            ),
                          );
                        }
                      }
                    },
                    child: Text(
                      '+ New Folder',
                      style: TextStyle(
                        color: accent,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (_activeVaultFolder != null ||
                  selectedFiles.any((f) => (f.folderName ?? '').isNotEmpty))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(CupertinoIcons.lock_shield,
                      color: palette.secondaryText),
                  title: Text(
                    'Private Vault (Root)',
                    style: TextStyle(
                        color: palette.primaryText,
                        fontWeight: FontWeight.w600),
                  ),
                  onTap: () async {
                    Navigator.pop(ctx);
                    await state.moveFilesToFolder(selectedFiles, null);
                    if (!mounted) return;
                    _exitVaultSelection();
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Moved to Private Vault Root.'),
                        ),
                      );
                    }
                  },
                ),
              if (folders.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Text(
                    'No private folders yet. Tap "+ New Folder" above to create one.',
                    style: TextStyle(color: palette.mutedText, fontSize: 13),
                  ),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 280),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: folders.length,
                    separatorBuilder: (_, __) =>
                        Divider(color: palette.border, height: 1),
                    itemBuilder: (_, idx) {
                      final folder = folders[idx];
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            CupertinoIcons.folder_fill,
                            color: accent,
                            size: 20,
                          ),
                        ),
                        title: Text(
                          folder.name,
                          style: TextStyle(
                            color: palette.primaryText,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          '${folder.itemCount} item(s)',
                          style: TextStyle(
                            color: palette.mutedText,
                            fontSize: 12,
                          ),
                        ),
                        trailing: Icon(CupertinoIcons.chevron_forward,
                            size: 16, color: palette.mutedText),
                        onTap: () async {
                          Navigator.pop(ctx);
                          final mode = await CompactActionSheet.askMoveOrCopy(
                            context,
                            destinationName: folder.name,
                            count: selectedFiles.length,
                          );
                          if (mode == null || !mounted) return;
                          if (mode == 'copy') {
                            await state.copyFilesToFolder(
                                selectedFiles, folder.name);
                          } else {
                            await state.moveFilesToFolder(
                                selectedFiles, folder.name);
                          }
                          if (!mounted) return;
                          _exitVaultSelection();
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                backgroundColor: accent,
                                content: Text(
                                  '${mode == 'copy' ? 'Copied' : 'Moved'} ${selectedFiles.length} item(s) to "${folder.name}".',
                                ),
                              ),
                            );
                          }
                        },
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;
  late AnimationController _shakeController;
  late Animation<double> _shakeAnimation;
  int _failedAttempts = 0;
  int _lockoutSeconds = 0;
  Timer? _lockoutTimer;
  bool _hasAutoPromptedBiometrics = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat(reverse: true);
    _pulseAnimation = Tween<double>(begin: 0.95, end: 1.05).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    _shakeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );
    _shakeAnimation = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 0.0, end: -12.0), weight: 1),
      TweenSequenceItem(tween: Tween(begin: -12.0, end: 12.0), weight: 2),
      TweenSequenceItem(tween: Tween(begin: 12.0, end: -10.0), weight: 2),
      TweenSequenceItem(tween: Tween(begin: -10.0, end: 10.0), weight: 2),
      TweenSequenceItem(tween: Tween(begin: 10.0, end: 0.0), weight: 1),
    ]).animate(
        CurvedAnimation(parent: _shakeController, curve: Curves.easeInOut));

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _autoPromptBiometrics();
    });
  }

  Future<void> _autoPromptBiometrics() async {
    if (!mounted || _hasAutoPromptedBiometrics) return;
    final state = Provider.of<CloudState>(context, listen: false);
    if (!state.isVaultUnlocked &&
        state.hasVaultPin &&
        state.vaultLockoutSeconds <= 0) {
      _hasAutoPromptedBiometrics = true;
      final canUse = await state.canUseBiometrics();
      if (canUse && mounted) {
        await state.unlockVaultWithBiometrics(biometricOnly: true);
      }
    }
  }

  @override
  void dispose() {
    // Always re-lock Private Vault when closing the screen so reopening requires verification
    _vaultCloudState?.lockVault();
    WidgetsBinding.instance.removeObserver(this);
    _lockoutTimer?.cancel();
    _pulseController.dispose();
    _shakeController.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _vaultCloudState = Provider.of<CloudState>(context, listen: false);
    final remaining = _vaultCloudState!.vaultLockoutSeconds;
    if (remaining > 0 && _lockoutTimer == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _lockoutTimer == null) _startLockoutTimer(remaining);
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState lifecycleState) {
    if (lifecycleState == AppLifecycleState.inactive ||
        lifecycleState == AppLifecycleState.paused ||
        lifecycleState == AppLifecycleState.detached) {
      Provider.of<CloudState>(context, listen: false).lockVault();
    }
  }

  void _startLockoutTimer(int remainingSeconds) {
    if (_lockoutTimer != null) return;
    setState(() {
      _lockoutSeconds = remainingSeconds;
      _errorMessage =
          'Too many failed attempts. Try again in $_lockoutSeconds seconds.';
    });
    _lockoutTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      final remaining =
          Provider.of<CloudState>(context, listen: false).vaultLockoutSeconds;
      if (remaining <= 0) {
        timer.cancel();
        _lockoutTimer = null;
        if (mounted) {
          setState(() {
            _lockoutSeconds = 0;
            _failedAttempts = Provider.of<CloudState>(context, listen: false)
                .vaultFailedAttempts;
            _errorMessage = null;
          });
        }
      } else {
        if (mounted) {
          setState(() {
            _lockoutSeconds = remaining;
            _errorMessage =
                'Too many failed attempts. Try again in $_lockoutSeconds seconds.';
          });
        }
      }
    });
  }

  void _onKeypadTap(String key, CloudState state) async {
    if (key == 'fingerprint') {
      HapticFeedback.selectionClick();
      await state.unlockVaultWithBiometrics(biometricOnly: true);
      return;
    }
    if (_lockoutSeconds > 0 || state.vaultLockoutSeconds > 0) {
      if (_lockoutTimer == null) {
        _startLockoutTimer(state.vaultLockoutSeconds);
      }
      return;
    }
    HapticFeedback.selectionClick();

    if (key == 'backspace') {
      if (_pin.isNotEmpty) {
        setState(() => _pin = _pin.substring(0, _pin.length - 1));
      }
      return;
    }
    if (_pin.length < 6) {
      final next = _pin + key;
      setState(() => _pin = next);
      if (next.length == 6) {
        if (!state.hasVaultPin) {
          if (_pendingPin == null) {
            setState(() {
              _pendingPin = next;
              _pin = '';
              _errorMessage = 'Enter the same PIN again to confirm.';
            });
            return;
          }
          if (_pendingPin != next) {
            setState(() {
              _pendingPin = null;
              _pin = '';
              _errorMessage = 'PINs did not match. Start again.';
            });
            return;
          }
          try {
            await state.setInitialVaultPin(next);
            setState(() {
              _pendingPin = null;
              _pin = '';
              _errorMessage = null;
            });
          } catch (_) {
            setState(() {
              _pendingPin = null;
              _pin = '';
              _errorMessage = 'Could not save the PIN securely. Try again.';
            });
          }
          return;
        }
        final success = await state.unlockVault(next);
        if (success) {
          HapticFeedback.mediumImpact();
          setState(() {
            _pin = '';
            _errorMessage = null;
            _failedAttempts = 0;
          });
        } else {
          HapticFeedback.heavyImpact();
          _shakeController.forward(from: 0.0);
          await state.recordVaultPinFailure();
          _failedAttempts = state.vaultFailedAttempts;
          if (state.vaultLockoutSeconds > 0) {
            _startLockoutTimer(state.vaultLockoutSeconds);
          } else {
            setState(() {
              _pin = '';
              _errorMessage =
                  'Incorrect PIN (${5 - _failedAttempts} attempts remaining).';
            });
          }
        }
      }
    }
  }

  Future<void> _pickAndUploadVaultFile(BuildContext context) async {
    final state = Provider.of<CloudState>(context, listen: false);
    try {
      final result = await FilePicker.platform.pickFiles(type: FileType.any);
      if (result != null && result.files.single.path != null) {
        final pickedFile = File(result.files.single.path!);
        if (!context.mounted) return;
        final names = await UploadRenameDialog.confirmFilenames(
            context, [result.files.single.name]);
        if (names == null || names.isEmpty) return;
        final filename = names.first;

        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: const Color(0xFF3B82F6),
              content: Row(
                children: [
                  const CupertinoActivityIndicator(color: Colors.white),
                  const SizedBox(width: 12),
                  Expanded(
                      child: Text(
                          'Uploading "$filename" to your Vault dataset...')),
                ],
              ),
            ),
          );
        }

        await state.uploadFile(
            file: pickedFile, filename: filename, isVault: true);

        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: const Color(0xFF10B981),
              content: Text('Uploaded to Vault dataset: $filename'),
            ),
          );
        }
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              backgroundColor: const Color(0xFFEF4444),
              content: Text('Error: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = Provider.of<CloudState>(context);
    final palette = AppPalette.of(context);
    final accent = context.watch<AppearanceService>().accentColor;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final bgColor = isDark ? Colors.black : palette.background;
    final visibleVaultFiles =
        state.isVaultUnlocked ? _filteredVaultFiles(state) : <CloudFile>[];
    final allVaultSelected = visibleVaultFiles.isNotEmpty &&
        _selectedIds.length == visibleVaultFiles.length;

    return PopScope(
      canPop: !_selectionMode,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _selectionMode) {
          _exitVaultSelection();
        }
      },
      child: Scaffold(
        backgroundColor: bgColor,
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Minimal Top Bar (or unified selection header when selecting vault items)
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 4, 10, 2),
                child: state.isVaultUnlocked && _selectionMode
                    ? Row(
                        children: [
                          CupertinoButton(
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(40, 40),
                            onPressed: _exitVaultSelection,
                            child: Icon(
                              CupertinoIcons.xmark,
                              color: palette.primaryText,
                              size: 22,
                            ),
                          ),
                          Expanded(
                            child: Text(
                              '${_selectedIds.length} ${_selectedIds.length == 1 ? 'item' : 'items'} selected',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: palette.primaryText,
                                fontSize: 16.5,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          CupertinoButton(
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(40, 40),
                            onPressed: () {
                              setState(() {
                                if (allVaultSelected) {
                                  _selectedIds.clear();
                                  _selectionMode = false;
                                } else {
                                  _selectedIds
                                    ..clear()
                                    ..addAll(
                                        visibleVaultFiles.map((e) => e.id));
                                }
                              });
                            },
                            child: Icon(
                              Icons.checklist_rounded,
                              color: allVaultSelected
                                  ? const Color(0xFF3B82F6)
                                  : palette.primaryText,
                              size: 24,
                            ),
                          ),
                        ],
                      )
                    : Row(
                        children: [
                          if (Navigator.of(context).canPop())
                            CupertinoButton(
                              padding: EdgeInsets.zero,
                              minimumSize: const Size(40, 40),
                              child: Icon(CupertinoIcons.chevron_back,
                                  color: palette.primaryText, size: 24),
                              onPressed: () => Navigator.of(context).pop(),
                            ),
                          const Spacer(),
                          if (state.isVaultUnlocked) ...[
                            LiquidGlassCircleButton(
                              icon: CupertinoIcons.add,
                              size: 38,
                              iconSize: 20,
                              onTap: () => _pickAndUploadVaultFile(context),
                            ),
                            const SizedBox(width: 8),
                            LiquidGlassPopupButton<String>(
                              useCircleGlass: true,
                              circleSize: 38,
                              icon: CupertinoIcons.ellipsis_vertical,
                              iconSize: 18,
                              maxWidth: 215,
                              onSelected: (val) {
                                if (val == 'toggle_mode' &&
                                    _activeVaultFolder != null) {
                                  final isStudio = state.folderViewMode(
                                          _activeVaultFolder!) ==
                                      'studio';
                                  state.setFolderViewMode(
                                    _activeVaultFolder!,
                                    isStudio ? 'standard' : 'studio',
                                  );
                                } else if (val == 'lock') {
                                  state.lockVault();
                                } else if (val == 'settings') {
                                  _showVaultSettingsDialog(context, state);
                                } else if (val == 'pin') {
                                  _showChangePinDialog(context, state);
                                } else if (val == 'sync') {
                                  state.refreshVaultFiles();
                                }
                              },
                              itemBuilder: (_) {
                                final isFolderStudio = _activeVaultFolder !=
                                        null &&
                                    state.folderViewMode(_activeVaultFolder!) ==
                                        'studio';
                                return [
                                  if (_activeVaultFolder != null)
                                    LiquidGlassPopupItem<String>(
                                      value: 'toggle_mode',
                                      icon: isFolderStudio
                                          ? CupertinoIcons.square_grid_2x2_fill
                                          : CupertinoIcons.film_fill,
                                      label: isFolderStudio
                                          ? 'Standard Mode'
                                          : 'Studio Mode',
                                    ),
                                  const LiquidGlassPopupItem<String>(
                                    value: 'lock',
                                    icon: CupertinoIcons.lock_fill,
                                    label: 'Lock Vault',
                                    isDestructive: true,
                                  ),
                                  const LiquidGlassPopupItem<String>(
                                    value: 'pin',
                                    icon: CupertinoIcons.lock_rotation,
                                    label: 'Change PIN',
                                  ),
                                  const LiquidGlassPopupItem<String>(
                                    value: 'settings',
                                    icon: CupertinoIcons.cloud_fill,
                                    label: 'Vault Dataset',
                                  ),
                                  const LiquidGlassPopupItem<String>(
                                    value: 'sync',
                                    icon: CupertinoIcons.arrow_clockwise,
                                    label: 'Sync Now',
                                  ),
                                ];
                              },
                            ),
                          ],
                        ],
                      ),
              ),
              Expanded(
                child: state.isVaultUnlocked
                    ? _buildUnlockedVault(
                        context, state, palette, accent, isDark)
                    : _buildLockedScreen(context, state, palette, accent),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLockedScreen(
    BuildContext context,
    CloudState state,
    AppPalette palette,
    Color accent,
  ) {
    final isDark = palette.isDark;
    final keyBg = isDark ? const Color(0xFF1C1C1E) : palette.secondarySurface;
    final title = state.hasVaultPin
        ? 'Enter Passcode'
        : (_pendingPin == null ? 'Create Passcode' : 'Confirm Passcode');

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 12),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              CupertinoIcons.lock_fill,
              color: palette.primaryText.withValues(alpha: 0.9),
              size: 28,
            ),
            const SizedBox(height: 16),
            Text(
              title,
              style: TextStyle(
                color: palette.primaryText,
                fontSize: 21,
                fontWeight: FontWeight.w500,
                letterSpacing: -0.3,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Private Vault',
              style: TextStyle(
                color: palette.mutedText,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 26),

            // 6 Passcode Dots with Shake Animation
            AnimatedBuilder(
              animation: _shakeAnimation,
              builder: (context, child) {
                return Transform.translate(
                  offset: Offset(_shakeAnimation.value, 0),
                  child: child,
                );
              },
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(
                  6,
                  (i) {
                    final filled = _pin.length > i;
                    return AnimatedContainer(
                      duration: const Duration(milliseconds: 120),
                      width: 12,
                      height: 12,
                      margin: const EdgeInsets.symmetric(horizontal: 8),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color:
                            filled ? palette.primaryText : Colors.transparent,
                        border: Border.all(
                          color: filled
                              ? palette.primaryText
                              : palette.primaryText.withValues(alpha: 0.35),
                          width: 1.5,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),

            SizedBox(
              height: 32,
              child: _errorMessage != null
                  ? Center(
                      child: Text(
                        _errorMessage!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: AppSemanticColors.error,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    )
                  : null,
            ),
            const SizedBox(height: 14),

            // Classic Clean Circular Keypad (Zero borders, zero AI-slop boxes)
            Opacity(
              opacity: _lockoutSeconds > 0 ? 0.35 : 1.0,
              child: IgnorePointer(
                ignoring: _lockoutSeconds > 0,
                child: SizedBox(
                  width: 264,
                  child: GridView.count(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    crossAxisCount: 3,
                    mainAxisSpacing: 16,
                    crossAxisSpacing: 22,
                    children: [
                      '1',
                      '2',
                      '3',
                      '4',
                      '5',
                      '6',
                      '7',
                      '8',
                      '9',
                      'fingerprint',
                      '0',
                      'backspace',
                    ].map((k) {
                      if (k == 'fingerprint') {
                        if (!state.hasVaultPin) {
                          return const SizedBox.shrink();
                        }
                        return LiquidGlass(
                          isCircular: true,
                          borderRadius: BorderRadius.circular(999),
                          blur: 18,
                          refractStrength: 10.0,
                          padding: EdgeInsets.zero,
                          onTap: () => _onKeypadTap('fingerprint', state),
                          child: Center(
                            child: Icon(
                              Icons.fingerprint_rounded,
                              color: palette.primaryText,
                              size: 30,
                            ),
                          ),
                        );
                      }
                      if (k == 'backspace') {
                        return LiquidGlass(
                          isCircular: true,
                          borderRadius: BorderRadius.circular(999),
                          blur: 18,
                          refractStrength: 10.0,
                          padding: EdgeInsets.zero,
                          onTap: () => _onKeypadTap('backspace', state),
                          child: Center(
                            child: Icon(
                              CupertinoIcons.delete_left,
                              color:
                                  palette.primaryText.withValues(alpha: 0.85),
                              size: 24,
                            ),
                          ),
                        );
                      }
                      return LiquidGlass(
                        isCircular: true,
                        borderRadius: BorderRadius.circular(999),
                        blur: 18,
                        refractStrength: 10.0,
                        tintColor:
                            keyBg.withValues(alpha: isDark ? 0.56 : 0.72),
                        padding: EdgeInsets.zero,
                        onTap: () => _onKeypadTap(k, state),
                        child: Center(
                          child: Text(
                            k,
                            style: TextStyle(
                              color: palette.primaryText,
                              fontSize: 28,
                              fontWeight: FontWeight.w400,
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showChangePinDialog(BuildContext context, CloudState state) {
    final oldPinCtrl = TextEditingController();
    final newPinCtrl = TextEditingController();
    showCupertinoDialog(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Change Vault PIN'),
        content: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Column(
            children: [
              const Text(
                'Enter your current 6-digit PIN and a new 6-digit PIN. Your AES-256 master key will be re-wrapped safely.',
                style: TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 10),
              CupertinoTextField(
                controller: oldPinCtrl,
                placeholder: 'Current 6-digit PIN',
                keyboardType: TextInputType.number,
                maxLength: 6,
                obscureText: true,
              ),
              const SizedBox(height: 8),
              CupertinoTextField(
                controller: newPinCtrl,
                placeholder: 'New 6-digit PIN',
                keyboardType: TextInputType.number,
                maxLength: 6,
                obscureText: true,
              ),
            ],
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () async {
              final ok = await state.updateVaultPin(
                oldPinCtrl.text.trim(),
                newPinCtrl.text.trim(),
              );
              if (ctx.mounted) {
                Navigator.pop(ctx);
              }
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    backgroundColor: ok
                        ? AppSemanticColors.success
                        : AppSemanticColors.error,
                    content: Text(
                      ok
                          ? 'Vault PIN updated and master key re-wrapped.'
                          : 'Could not update PIN. Verify your current 6-digit PIN.',
                    ),
                  ),
                );
              }
            },
            child: const Text('Update PIN'),
          ),
        ],
      ),
    );
  }

  void _showVaultSettingsDialog(BuildContext context, CloudState state) {
    final repoCtrl = TextEditingController(
        text: state.hasCustomVaultRepo ? state.vaultRepoId : '');
    final tokenCtrl = TextEditingController(text: state.hfToken);

    showCupertinoDialog(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Private Vault Dataset Settings'),
        content: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Store encrypted Vault files in a dedicated Hugging Face dataset (e.g. username/private-vault) or in your primary dataset. Ensure your token has "Write" permissions.',
                style: TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 12),
              CupertinoTextField(
                controller: repoCtrl,
                placeholder: 'username/private-vault-repo',
              ),
              const SizedBox(height: 8),
              CupertinoTextField(
                controller: tokenCtrl,
                placeholder: 'Hugging Face Token (hf_...)',
                obscureText: true,
              ),
              const SizedBox(height: 8),
              CupertinoButton(
                padding: EdgeInsets.zero,
                onPressed: () {
                  Navigator.pop(ctx);
                  _showChangePinDialog(context, state);
                },
                child: const Text(
                  'Change Vault PIN',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
        actions: [
          CupertinoDialogAction(
            child: const Text('Cancel'),
            onPressed: () => Navigator.pop(ctx),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            child: const Text('Save & Sync'),
            onPressed: () async {
              Navigator.pop(ctx);
              final newToken = tokenCtrl.text.trim();
              if (newToken.isNotEmpty && newToken != state.hfToken) {
                await state.setHfToken(newToken);
              }
              await state.setVaultRepoId(repoCtrl.text.trim());
              await state.refreshVaultFiles();
              if (context.mounted) {
                final err = state.vaultDatasetError;
                if (err != null) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      backgroundColor: AppSemanticColors.error,
                      content: Text('Dataset connection error: $err'),
                    ),
                  );
                } else {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      backgroundColor: AppSemanticColors.success,
                      content: Text(
                        'Vault dataset connected: ${state.vaultRepoId} (${state.vaultCount} files detected)',
                      ),
                    ),
                  );
                }
              }
            },
          ),
        ],
      ),
    );
  }

  Widget _buildUnlockedVault(
    BuildContext context,
    CloudState state,
    AppPalette palette,
    Color accent,
    bool isDark,
  ) {
    final vaultFiles = _filteredVaultFiles(state);
    final vaultFolders = state.galleryFolders(isVault: true);

    final surfaceColor =
        isDark ? const Color(0xFF141416) : palette.primarySurface;
    final allVaultCount =
        state.allFiles.where((f) => f.isVault && !f.isDeleted).length;
    final selectedFiles =
        vaultFiles.where((f) => _selectedIds.contains(f.id)).toList();

    return Stack(
      children: [
        RefreshIndicator(
          onRefresh: () => state.refreshVaultFiles(),
          color: accent,
          backgroundColor: surfaceColor,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(
                parent: BouncingScrollPhysics()),
            slivers: [
              if (!_selectionMode)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _activeVaultAlbum ??
                              _activeVaultFolder ??
                              'Private Vault',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.primaryText,
                            fontSize: 30,
                            fontWeight: FontWeight.w400,
                            letterSpacing: -0.5,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '$allVaultCount ${allVaultCount == 1 ? 'item' : 'items'} \u00B7 ${state.formattedVaultBytes}',
                          style: TextStyle(
                            color: palette.mutedText,
                            fontSize: 13,
                          ),
                        ),
                        if (state.vaultDatasetError != null) ...[
                          const SizedBox(height: 6),
                          Text(
                            'Sync error: ${state.vaultDatasetError}',
                            style: const TextStyle(
                              color: AppSemanticColors.error,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              if (_activeVaultFolder == null && _activeVaultAlbum == null)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      physics: const BouncingScrollPhysics(),
                      child: Row(
                        children: [
                          _buildVaultFilterPill('all', 'All', palette, accent),
                          const SizedBox(width: 8),
                          _buildVaultFilterPill(
                              'media', 'Media', palette, accent),
                          const SizedBox(width: 8),
                          _buildVaultFilterPill(
                              'docs', 'Docs', palette, accent),
                          const SizedBox(width: 8),
                          _buildVaultFilterPill(
                              'albums', 'Albums', palette, accent),
                          const SizedBox(width: 8),
                          _buildVaultFilterPill(
                              'folders', 'Folders', palette, accent),
                        ],
                      ),
                    ),
                  ),
                )
              else
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                    child: Row(
                      children: [
                        GestureDetector(
                          onTap: () => setState(() {
                            _activeVaultFolder = null;
                            _activeVaultAlbum = null;
                          }),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 7),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF1C1C1E)
                                  : palette.secondarySurface,
                              borderRadius: BorderRadius.circular(18),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(CupertinoIcons.chevron_back,
                                    size: 14, color: palette.primaryText),
                                const SizedBox(width: 4),
                                Text(
                                  'All Vault',
                                  style: TextStyle(
                                    color: palette.primaryText,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (_vaultFilter == 'albums' &&
                  _activeVaultAlbum == null &&
                  _activeVaultFolder == null)
                Builder(
                  builder: (_) {
                    final vaultAlbums = state.mediaAlbums(isVault: true);
                    return SliverPadding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 48),
                      sliver: SliverGrid(
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          crossAxisSpacing: 12,
                          mainAxisSpacing: 14,
                          childAspectRatio: 1.05,
                        ),
                        delegate: SliverChildBuilderDelegate(
                          (ctx, idx) {
                            if (idx == vaultAlbums.length) {
                              return GestureDetector(
                                onTap: () =>
                                    _showCreateVaultAlbumDialog(context, state),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      child: Container(
                                        width: double.infinity,
                                        decoration: BoxDecoration(
                                          color: isDark
                                              ? const Color(0xFF1C1C1E)
                                              : palette.secondarySurface,
                                          borderRadius:
                                              BorderRadius.circular(18),
                                          border: Border.all(
                                            color: palette.mutedText
                                                .withValues(alpha: 0.22),
                                          ),
                                        ),
                                        child: Center(
                                          child: Icon(
                                            CupertinoIcons.plus,
                                            color: accent,
                                            size: 30,
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      'New Album',
                                      style: TextStyle(
                                        color: palette.primaryText,
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    Text(
                                      'Private photos & videos',
                                      style: TextStyle(
                                        color: palette.mutedText,
                                        fontSize: 11.5,
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            }
                            final album = vaultAlbums[idx];
                            final albumMedia = state.allFiles
                                .where((f) =>
                                    f.isVault &&
                                    !f.isDeleted &&
                                    f.isMedia &&
                                    f.albumName != null &&
                                    collectionNameKey(f.albumName!) ==
                                        collectionNameKey(album.name))
                                .toList();
                            final coverFile =
                                albumMedia.isNotEmpty ? albumMedia.first : null;
                            return GestureDetector(
                              onTap: () => setState(() {
                                _activeVaultAlbum = album.name;
                                _vaultFilter = 'all';
                              }),
                              onLongPress: () {
                                CompactActionSheet.show(
                                  context,
                                  title: album.name,
                                  subtitle: '${album.itemCount} item(s)',
                                  actions: [
                                    CompactActionItem(
                                      icon: CupertinoIcons.trash_fill,
                                      label: album.itemCount > 0
                                          ? 'Delete Album & Move ${album.itemCount} Item(s) to Trash'
                                          : 'Delete Album',
                                      isDestructive: true,
                                      onTap: () async =>
                                          state.deleteAlbumAndTrashFiles(
                                        album.name,
                                        isVault: true,
                                      ),
                                    ),
                                    if (album.itemCount > 0)
                                      CompactActionItem(
                                        icon: CupertinoIcons.arrow_uturn_left,
                                        label: 'Remove Album Only (Keep Items)',
                                        onTap: () async =>
                                            state.deleteAlbumKeepFiles(
                                          album.name,
                                          isVault: true,
                                        ),
                                      ),
                                  ],
                                );
                              },
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: Container(
                                      width: double.infinity,
                                      decoration: BoxDecoration(
                                        color: isDark
                                            ? const Color(0xFF1C1C1E)
                                            : palette.secondarySurface,
                                        borderRadius: BorderRadius.circular(18),
                                      ),
                                      clipBehavior: Clip.antiAlias,
                                      child: coverFile != null
                                          ? (coverFile.isVideo
                                              ? VideoThumbnailWidget(
                                                  file: coverFile,
                                                  hfToken: state.hfToken,
                                                  fit: BoxFit.cover,
                                                  showDurationBadge: false,
                                                )
                                              : CachedNetworkImage(
                                                  imageUrl:
                                                      coverFile.downloadUrl,
                                                  httpHeaders:
                                                      state.hfToken.isNotEmpty
                                                          ? {
                                                              'Authorization':
                                                                  'Bearer ${state.hfToken.trim()}'
                                                            }
                                                          : null,
                                                  fit: BoxFit.cover,
                                                  memCacheWidth: 320,
                                                  errorWidget: (_, __, ___) =>
                                                      Center(
                                                    child: Icon(
                                                      CupertinoIcons
                                                          .photo_on_rectangle,
                                                      color: accent,
                                                      size: 32,
                                                    ),
                                                  ),
                                                ))
                                          : Center(
                                              child: Icon(
                                                CupertinoIcons
                                                    .photo_on_rectangle,
                                                color: accent,
                                                size: 32,
                                              ),
                                            ),
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    album.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: palette.primaryText,
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    '${album.itemCount} ${album.itemCount == 1 ? 'item' : 'items'}',
                                    style: TextStyle(
                                      color: palette.mutedText,
                                      fontSize: 11.5,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                          childCount: vaultAlbums.length + 1,
                        ),
                      ),
                    );
                  },
                )
              else if (_vaultFilter == 'folders' && _activeVaultFolder == null)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 48),
                  sliver: SliverGrid(
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 14,
                      childAspectRatio: 1.05,
                    ),
                    delegate: SliverChildBuilderDelegate(
                      (ctx, idx) {
                        if (idx == vaultFolders.length) {
                          return GestureDetector(
                            onTap: () =>
                                _showCreateVaultFolderDialog(context, state),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Container(
                                    width: double.infinity,
                                    decoration: BoxDecoration(
                                      color: surfaceColor,
                                      borderRadius: BorderRadius.circular(16),
                                      border: Border.all(
                                          color:
                                              accent.withValues(alpha: 0.35)),
                                    ),
                                    child: Center(
                                      child: Icon(
                                        CupertinoIcons.folder_badge_plus,
                                        color: accent,
                                        size: 36,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  'New Private Folder',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: accent,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  'Tap to create',
                                  style: TextStyle(
                                    color: palette.mutedText,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          );
                        }
                        final folder = vaultFolders[idx];
                        final isStudio =
                            state.folderViewMode(folder.name) == 'studio';
                        return GestureDetector(
                          onTap: () => setState(() {
                            _activeVaultFolder = folder.name;
                            _vaultFilter = 'all';
                          }),
                          onLongPress: () {
                            CompactActionSheet.show(
                              context,
                              title: folder.name,
                              actions: [
                                CompactActionItem(
                                  icon: CupertinoIcons.pencil,
                                  label: 'Rename Folder',
                                  onTap: () => _showRenameVaultFolderDialog(
                                      context, state, folder.name),
                                ),
                                CompactActionItem(
                                  icon: isStudio
                                      ? CupertinoIcons.square_grid_2x2_fill
                                      : CupertinoIcons.film_fill,
                                  label: isStudio
                                      ? 'Switch to Standard Mode'
                                      : 'Switch to Studio Mode',
                                  onTap: () => state.setFolderViewMode(
                                    folder.name,
                                    isStudio ? 'standard' : 'studio',
                                  ),
                                ),
                                CompactActionItem(
                                  icon: CupertinoIcons.lock_open_fill,
                                  label: 'Move Out to Gallery',
                                  onTap: () =>
                                      state.restoreFolderFromVault(folder.name),
                                ),
                                CompactActionItem(
                                  icon: CupertinoIcons.trash_fill,
                                  label: folder.itemCount > 0
                                      ? 'Delete Folder & Move ${folder.itemCount} Item(s) to Trash'
                                      : 'Delete Folder',
                                  isDestructive: true,
                                  onTap: () => state.deleteFolderAndTrashFiles(
                                    folder.name,
                                    isVault: true,
                                  ),
                                ),
                                if (folder.itemCount > 0)
                                  CompactActionItem(
                                    icon: CupertinoIcons.arrow_uturn_left,
                                    label: 'Remove Folder Only (Keep Files)',
                                    onTap: () => state.deleteFolderKeepFiles(
                                        folder.name,
                                        isVault: true),
                                  ),
                              ],
                            );
                          },
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Container(
                                  width: double.infinity,
                                  decoration: BoxDecoration(
                                    color: surfaceColor,
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  child: const Center(
                                    child: Icon(
                                      CupertinoIcons.folder_fill,
                                      color: Color(0xFF71717A),
                                      size: 40,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                folder.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: palette.primaryText,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                '${folder.itemCount} ${folder.itemCount == 1 ? 'item' : 'items'}${isStudio ? ' · Studio' : ''}',
                                style: TextStyle(
                                  color: palette.mutedText,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                      childCount: vaultFolders.length + 1,
                    ),
                  ),
                )
              else if (vaultFiles.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            CupertinoIcons.lock_fill,
                            color: palette.mutedText.withValues(alpha: 0.6),
                            size: 34,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'No private items',
                            style: TextStyle(
                              color: palette.primaryText,
                              fontSize: 16,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Tap + to hide photos, videos, or documents here.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: palette.mutedText,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else if (_activeVaultFolder != null &&
                  state.folderViewMode(_activeVaultFolder!) == 'studio')
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 48),
                    child: GalleryFolderStudioView(
                      folderName: _activeVaultFolder!,
                      files: vaultFiles,
                      state: state,
                      isSelectionMode: _selectionMode,
                      selectedIds: _selectedIds,
                      onToggleSelection: _toggleVaultSelection,
                      onLongPressSelect: (id) {
                        setState(() {
                          _selectionMode = true;
                          _selectedIds.add(id);
                        });
                      },
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(2, 0, 2, 110),
                  sliver: SliverGrid(
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 3,
                      crossAxisSpacing: 2,
                      mainAxisSpacing: 2,
                      childAspectRatio: 1.0,
                    ),
                    delegate: SliverChildBuilderDelegate(
                      (ctx, idx) {
                        final file = vaultFiles[idx];
                        final isSelected = _selectedIds.contains(file.id);
                        return GestureDetector(
                          key: _dragSelect.keyFor(file.id),
                          onTap: () {
                            if (_selectionMode) {
                              _toggleVaultSelection(file.id);
                            } else {
                              _openVaultFile(context, file, state, vaultFiles,
                                  palette, accent);
                            }
                          },
                          onLongPress: () {
                            HapticFeedback.mediumImpact();
                            setState(() {
                              _selectionMode = true;
                              _selectedIds.add(file.id);
                            });
                          },
                          child: Container(
                            color: surfaceColor,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                _buildVaultGridTileContent(
                                    file, state, palette),
                                if (!file.isMedia)
                                  Positioned(
                                    left: 8,
                                    right: 8,
                                    bottom: 8,
                                    child: Text(
                                      file.filename,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: palette.primaryText,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                if (_selectionMode)
                                  Positioned(
                                    top: 6,
                                    right: 6,
                                    child: CloudSelectionCircle(
                                      selected: isSelected,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                      childCount: vaultFiles.length,
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (_selectionMode && selectedFiles.isNotEmpty)
          Positioned(
            left: 16,
            right: 16,
            bottom: 14,
            child: CloudSelectionDock(
              actions: [
                CloudSelectionAction(
                  icon: CupertinoIcons.folder_badge_plus,
                  label: 'Folder',
                  onTap: () => _showMoveToVaultFolderSheet(
                    context,
                    state,
                    selectedFiles,
                    palette,
                    accent,
                  ),
                ),
                if (selectedFiles.any((f) => f.isMedia))
                  CloudSelectionAction(
                    icon: CupertinoIcons.rectangle_stack_badge_plus,
                    label: 'Album',
                    onTap: () => _showMoveToVaultAlbumSheet(
                      context,
                      state,
                      selectedFiles,
                      palette,
                      accent,
                    ),
                  ),
                CloudSelectionAction(
                  icon: CupertinoIcons.lock_open,
                  label: 'Move out',
                  onTap: () async {
                    for (final f in selectedFiles) {
                      await state.toggleVault(f);
                    }
                    if (!mounted) return;
                    _exitVaultSelection();
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            'Moved ${selectedFiles.length} item(s) out of Private Vault.',
                          ),
                        ),
                      );
                    }
                  },
                ),
                CloudSelectionAction(
                  icon: CupertinoIcons.cloud_download,
                  label: 'Download',
                  onTap: () async {
                    for (final f in selectedFiles) {
                      if (!context.mounted) break;
                      await state.downloadFileToDevice(f, context);
                    }
                    if (!mounted) return;
                    _exitVaultSelection();
                  },
                ),
                CloudSelectionAction(
                  icon: CupertinoIcons.trash,
                  label: 'Delete',
                  isDestructive: true,
                  onTap: () async {
                    final ok = await CloudFloatingDeleteDialog.confirm(
                      context,
                      count: selectedFiles.length,
                    );
                    if (!ok || !mounted) return;
                    await state.deleteFiles(selectedFiles, permanent: false);
                    if (!mounted) return;
                    _exitVaultSelection();
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            'Moved ${selectedFiles.length} item(s) to Recently deleted.',
                          ),
                        ),
                      );
                    }
                  },
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildVaultGridTileContent(
    CloudFile file,
    CloudState state,
    AppPalette palette,
  ) {
    if (file.isVideo) {
      return VideoThumbnailWidget(
        file: file,
        hfToken: state.hfToken,
        fit: BoxFit.cover,
      );
    }
    if (file.isImage) {
      final url = file.thumbnailUrl?.isNotEmpty == true
          ? file.thumbnailUrl!
          : file.downloadUrl;
      if (url.isNotEmpty) {
        return CachedNetworkImage(
          imageUrl: url,
          httpHeaders: state.hfToken.isNotEmpty
              ? {'Authorization': 'Bearer ${state.hfToken}'}
              : null,
          fit: BoxFit.cover,
          memCacheWidth: 360,
          memCacheHeight: 360,
          placeholder: (_, __) => Container(color: const Color(0xFF18181B)),
          errorWidget: (_, __, ___) => Center(
            child: Icon(
              CupertinoIcons.photo_fill,
              color: palette.mutedText,
              size: 28,
            ),
          ),
        );
      }
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 20),
        child: Icon(
          file.isAudio
              ? CupertinoIcons.music_note_2
              : CupertinoIcons.doc_text_fill,
          color:
              file.isAudio ? const Color(0xFFEC4899) : const Color(0xFF8B5CF6),
          size: 30,
        ),
      ),
    );
  }

  Widget _buildVaultFileCard(
    BuildContext context,
    CloudFile file,
    CloudState state,
    List<CloudFile> vaultFiles,
    AppPalette palette,
    Color accent,
  ) {
    return InkWell(
      onTap: () =>
          _openVaultFile(context, file, state, vaultFiles, palette, accent),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Container(
                width: 48,
                height: 48,
                color: const Color(0xFF1F1F23),
                child: _buildVaultThumbnail(file, state, accent),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    file.filename,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: palette.primaryText,
                      fontWeight: FontWeight.w500,
                      fontSize: 14.5,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${file.formattedSize} \u00B7 ${file.extension.toUpperCase()}',
                    style: TextStyle(
                      color: palette.mutedText,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              icon: const Icon(CupertinoIcons.ellipsis, size: 18),
              color: palette.mutedText,
              onPressed: () =>
                  _showFileOptionSheet(context, file, state, palette, accent),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVaultThumbnail(CloudFile file, CloudState state, Color accent) {
    final fallback = Center(
      child: Icon(
        file.isImage
            ? CupertinoIcons.photo
            : (file.isVideo
                ? CupertinoIcons.film
                : (file.isAudio
                    ? CupertinoIcons.music_note
                    : CupertinoIcons.doc_text)),
        color: accent,
        size: 22,
      ),
    );
    if (file.isImage) {
      final url = file.thumbnailUrl?.isNotEmpty == true
          ? file.thumbnailUrl!
          : file.downloadUrl;
      if (url.isNotEmpty) {
        return CachedNetworkImage(
          imageUrl: url,
          httpHeaders: state.hfToken.isNotEmpty
              ? {'Authorization': 'Bearer ${state.hfToken}'}
              : null,
          fit: BoxFit.cover,
          memCacheWidth: 240,
          memCacheHeight: 240,
          placeholder: (_, __) => fallback,
          errorWidget: (_, __, ___) => fallback,
        );
      }
    }
    if (file.isVideo) {
      return VideoThumbnailWidget(
        file: file,
        hfToken: state.hfToken,
        fit: BoxFit.cover,
      );
    }
    return fallback;
  }

  void _showFileOptionSheet(
    BuildContext context,
    CloudFile file,
    CloudState state,
    AppPalette palette,
    Color accent,
  ) {
    CompactActionSheet.show(
      context,
      title: file.filename,
      subtitle: 'Private Vault',
      actions: [
        CompactActionItem(
          icon: CupertinoIcons.eye_fill,
          label: 'Preview',
          onTap: () => _openVaultFile(
            context,
            file,
            state,
            state.allFiles.where((f) => f.isVault).toList(),
            palette,
            accent,
          ),
        ),
        CompactActionItem(
          icon: CupertinoIcons.cloud_download_fill,
          label: 'Download to device',
          onTap: () async => state.downloadFileToDevice(file, context),
        ),
        if (file.isMedia)
          CompactActionItem(
            icon: CupertinoIcons.photo_on_rectangle,
            label: 'Move / Copy to Album',
            onTap: () => _showMoveToVaultAlbumSheet(
              context,
              state,
              [file],
              palette,
              accent,
            ),
          ),
        CompactActionItem(
          icon: CupertinoIcons.folder_badge_plus,
          label: 'Move to Folder',
          onTap: () => _showMoveToVaultFolderSheet(
            context,
            state,
            [file],
            palette,
            accent,
          ),
        ),
        CompactActionItem(
          icon: CupertinoIcons.lock_open_fill,
          label: 'Move out of Vault',
          onTap: () async => state.toggleVault(file),
        ),
        CompactActionItem(
          icon: CupertinoIcons.trash_fill,
          label: 'Move to Recently Deleted',
          isDestructive: true,
          onTap: () async => state.deleteFile(file, permanent: false),
        ),
      ],
    );
  }

  void _openVaultFile(
    BuildContext context,
    CloudFile file,
    CloudState state,
    List<CloudFile> vaultFiles,
    AppPalette palette,
    Color accent,
  ) {
    if (file.isMedia) {
      final mediaPlaylist = vaultFiles.where((f) => f.isMedia).toList();
      final idx = mediaPlaylist.indexWhere(
        (f) => f.id == file.id || f.path == file.path,
      );
      Navigator.of(context).push(
        PageRouteBuilder(
          opaque: false,
          pageBuilder: (context, anim1, anim2) => FadeTransition(
            opacity: anim1,
            child: IOSMediaViewer(
              file: file,
              hfToken: state.hfToken,
              state: state,
              playlist: mediaPlaylist,
              initialIndex: idx >= 0 ? idx : 0,
            ),
          ),
        ),
      );
    } else {
      showModalBottomSheet(
        context: context,
        backgroundColor: Colors.transparent,
        isScrollControlled: true,
        builder: (ctx) => Container(
          decoration: BoxDecoration(
            color: palette.primarySurface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            border: Border.all(color: palette.border),
          ),
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: palette.border,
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
                      color: accent.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(CupertinoIcons.doc_text_fill,
                        color: accent, size: 24),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          file.filename,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.primaryText,
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                        Text(
                          'Private Vault \u00B7 ${file.formattedSize} \u00B7 AES-256-GCM',
                          style: TextStyle(
                            color: palette.secondaryText,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              ListTile(
                leading: Icon(CupertinoIcons.arrow_down_to_line, color: accent),
                title: Text(
                  'Download & Decrypt to Device',
                  style: TextStyle(
                    color: palette.primaryText,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  'Decrypts locally using your Vault key',
                  style: TextStyle(color: palette.secondaryText, fontSize: 11),
                ),
                onTap: () async {
                  Navigator.pop(ctx);
                  await state.downloadFileToDevice(file, context);
                },
              ),
              Divider(color: palette.border),
              ListTile(
                leading: Icon(CupertinoIcons.doc_text_search, color: accent),
                title: Text(
                  'Ask Bytex Intelligence',
                  style: TextStyle(
                    color: palette.primaryText,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  'Analyze this file with configured AI service',
                  style: TextStyle(color: palette.secondaryText, fontSize: 11),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  AiAskDialog.show(context, file);
                },
              ),
              Divider(color: palette.border),
              ListTile(
                leading: Icon(CupertinoIcons.folder_badge_plus, color: accent),
                title: Text(
                  'Move to Folder',
                  style: TextStyle(
                    color: palette.primaryText,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  'Organize inside Private Vault folders',
                  style: TextStyle(color: palette.secondaryText, fontSize: 11),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _showMoveToVaultFolderSheet(
                    context,
                    state,
                    [file],
                    palette,
                    accent,
                  );
                },
              ),
              Divider(color: palette.border),
              ListTile(
                leading: Icon(CupertinoIcons.arrow_up_right_square,
                    color: palette.secondaryText),
                title: Text(
                  'Move Out of Vault',
                  style: TextStyle(
                    color: palette.primaryText,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  'Move back to general cloud storage',
                  style: TextStyle(color: palette.secondaryText, fontSize: 11),
                ),
                onTap: () async {
                  Navigator.pop(ctx);
                  await state.toggleVault(file);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                          content: Text(
                              '"${file.filename}" moved to general storage.')),
                    );
                  }
                },
              ),
              Divider(color: palette.border),
              ListTile(
                leading: const Icon(CupertinoIcons.trash,
                    color: AppSemanticColors.error),
                title: const Text(
                  'Permanently Delete from Vault',
                  style: TextStyle(
                    color: AppSemanticColors.error,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                onTap: () async {
                  Navigator.pop(ctx);
                  await state.deleteFile(file, permanent: true);
                },
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      );
    }
  }

  Widget _buildVaultFilterPill(
      String id, String label, AppPalette palette, Color accent) {
    final isSelected = _vaultFilter == id;
    final isDark = palette.isDark;
    return GestureDetector(
      onTap: () => setState(() => _vaultFilter = id),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected
              ? (isDark ? Colors.white : palette.primaryText)
              : (isDark ? const Color(0xFF1C1C1E) : palette.secondarySurface),
          borderRadius: BorderRadius.circular(22),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: isSelected
                ? (isDark ? Colors.black : Colors.white)
                : palette.secondaryText,
            fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
            fontSize: 13,
          ),
        ),
      ),
    );
  }
}
