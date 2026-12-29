import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import '../models/cloud_file.dart';
import '../theme/app_tokens.dart';
import '../services/cloud_state.dart';
import '../widgets/video_thumbnail_widget.dart';
import '../widgets/ios_media_viewer.dart';
import '../widgets/gallery_folder_studio_view.dart';
import '../widgets/ai_smart_name_dialog.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/drag_select_grid.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/profile_avatar_button.dart';
import '../widgets/social_import_sheet.dart';
import 'friends_sharing_screen.dart';

/// CloudeX Gallery Screen (Part 16)
class GalleryScreen extends StatefulWidget {
  final String initialFilter;
  const GalleryScreen({super.key, this.initialFilter = 'all'});

  @override
  State<GalleryScreen> createState() => _GalleryScreenState();
}

class _GalleryScreenState extends State<GalleryScreen>
    with SingleTickerProviderStateMixin {
  late String _activeFilter;
  String? _activeFolder;
  static const List<int> _zoomLevels = [4, 5, 8, 16];
  int _zoomIndex = 0;
  int get _gridColumns => _zoomLevels[_zoomIndex];
  final ScrollController _scrollController = ScrollController();
  final Map<int, Offset> _activePointers = {};
  double? _pinchBaseDist;
  double _pinchStartZoom = 0.0;
  double _continuousZoom = 0.0;
  double _pinchFocalAlignmentY = -0.35;
  final ValueNotifier<double> _liveGridScale = ValueNotifier<double>(1.0);
  bool _isPinching = false;
  late final AnimationController _zoomSettleCtrl;
  double _settleStartZoom = 0.0;
  double _settleEndZoom = 0.0;
  bool _isSelectionMode = false;
  final Set<String> _selectedIds = {};
  final DragSelectController _dragSelect = DragSelectController();

  @override
  void initState() {
    super.initState();
    _activeFilter = widget.initialFilter;
    _zoomSettleCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    )..addListener(() {
        final t = Curves.easeOutQuart.transform(_zoomSettleCtrl.value);
        final nextZoom =
            _settleStartZoom + (_settleEndZoom - _settleStartZoom) * t;
        final nextIdx = nextZoom.round().clamp(0, _zoomLevels.length - 1);
        final nextScale = _scaleForContinuousZoom(nextZoom, nextIdx);
        _continuousZoom = nextZoom;
        _liveGridScale.value = nextScale;
        if (nextIdx != _zoomIndex && mounted) {
          setState(() => _zoomIndex = nextIdx);
        }
      });
  }

  @override
  void dispose() {
    CloudState.shellSwipeLocked.value = false;
    _scrollController.dispose();
    _zoomSettleCtrl.dispose();
    _liveGridScale.dispose();
    super.dispose();
  }

  /// Exact visual-ratio continuity across 4 <-> 5 <-> 8 <-> 16 column swaps
  /// so thumbnails shrink/grow seamlessly under your fingers and strictly clamp
  /// at 4 columns (index 0, scale locked <= 1.0 so you can never zoom past 4).
  static double _scaleForContinuousZoom(double continuousZoom, int idx) {
    final frac = (continuousZoom - idx).clamp(-0.5, 0.5);
    if (idx == 0 && frac <= 0.0) return 1.0;
    if (idx == _zoomLevels.length - 1 && frac >= 0.0) return 1.0;
    final cCurr = _zoomLevels[idx].toDouble();
    final cNeighbor = frac > 0
        ? _zoomLevels[(idx + 1).clamp(0, _zoomLevels.length - 1)].toDouble()
        : _zoomLevels[(idx - 1).clamp(0, _zoomLevels.length - 1)].toDouble();
    final ratio = frac > 0 ? (cNeighbor / cCurr) : (cCurr / cNeighbor);
    final rawScale = math.pow(1.0 / ratio, frac).toDouble();
    return rawScale.clamp(0.74, 1.18);
  }

  void _toggleSelection(String id) {
    setState(() {
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
        if (_selectedIds.isEmpty) _isSelectionMode = false;
      } else {
        _selectedIds.add(id);
      }
    });
  }

  Future<void> _pickAndUpload(BuildContext context) async {
    final state = Provider.of<CloudState>(context, listen: false);
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.media,
        allowMultiple: true,
      );

      if (result != null) {
        final valid = result.files.where((f) => f.path != null).toList();
        if (valid.isEmpty || !context.mounted) return;
        final names = await UploadRenameDialog.confirmFilenames(
          context,
          valid.map((f) => f.name).toList(),
        );
        if (names == null) return;
        for (int i = 0; i < valid.length; i++) {
          final f = valid[i];
          final targetName = i < names.length ? names[i] : f.name;
          await state.uploadFile(file: File(f.path!), filename: targetName);
        }
      }
    } catch (_) {}
  }

  Map<String, List<CloudFile>> _groupByDate(List<CloudFile> files, {int? columnsOverride}) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));
    final cols = columnsOverride ?? _gridColumns;
    final Map<String, List<CloudFile>> grouped = {};
    for (final file in files) {
      final ts = file.modifiedAt.isAfter(file.createdAt)
          ? file.modifiedAt
          : file.createdAt;
      final local = ts.toLocal();
      final String key;
      if (cols >= 16) {
        key = DateFormat('yyyy').format(local);
      } else if (cols >= 8) {
        key = DateFormat('MMM yyyy').format(local);
      } else {
        final day = DateTime(local.year, local.month, local.day);
        if (day == today) {
          key = 'Today';
        } else if (day == yesterday) {
          key = 'Yesterday';
        } else {
          key = DateFormat('d MMM yyyy').format(local);
        }
      }
      grouped.putIfAbsent(key, () => []).add(file);
    }
    return grouped;
  }

  /// Smoothly steps down from 16 -> 8 or 8 -> 5 columns when tapping a thumbnail,
  /// keeping the tapped photo/video right in view at the same screen area.
  void _zoomToColumnForFile(
    CloudFile tappedFile,
    List<CloudFile> mediaList,
    int targetZoomIndex,
    BuildContext context,
  ) {
    final targetCols = _zoomLevels[targetZoomIndex];
    final mq = MediaQuery.of(context);
    final isTablet = AdaptiveLayout.isTablet(context);
    final effectiveCols = isTablet
        ? AdaptiveLayout.gridColumns(
            context,
            compactCols: targetCols,
            targetTileWidth: 165,
            maxCols: 16,
          )
        : targetCols;
    final horizPad = isTablet ? 24.0 : (targetCols >= 8 ? 6.0 : 16.0);
    final spacing = targetCols >= 16
        ? 1.5
        : (targetCols >= 8 ? 2.0 : (isTablet ? 6.0 : 3.0));
    final gridWidth =
        (mq.size.width - horizPad * 2).clamp(100.0, double.infinity);
    final tileSize =
        (gridWidth - spacing * (effectiveCols - 1)) / effectiveCols;
    final rowPitch = tileSize + spacing;

    final targetGroups =
        _groupByDate(mediaList, columnsOverride: targetCols);
    // Approximate top offset of filter pills + first date header inside CustomScrollView
    double targetY = 52.0;
    const double sectionHeaderHeight = 42.0;
    bool found = false;
    for (final entry in targetGroups.entries) {
      targetY += sectionHeaderHeight;
      final idxInGroup =
          entry.value.indexWhere((f) => f.id == tappedFile.id);
      if (idxInGroup >= 0) {
        final row = idxInGroup ~/ effectiveCols;
        targetY += row * rowPitch;
        found = true;
        break;
      }
      final rows = (entry.value.length + effectiveCols - 1) ~/ effectiveCols;
      targetY += rows * rowPitch;
    }

    HapticFeedback.selectionClick();
    _zoomSettleCtrl.stop();
    _settleStartZoom = targetZoomIndex + 0.35;
    _settleEndZoom = targetZoomIndex.toDouble();
    setState(() {
      _zoomIndex = targetZoomIndex;
      _continuousZoom = targetZoomIndex.toDouble();
    });
    _zoomSettleCtrl.forward(from: 0.0);

    if (found) {
      final desiredOffset = (targetY - mq.size.height * 0.34).clamp(0.0, double.infinity);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scrollController.hasClients) return;
        final maxScroll = _scrollController.position.maxScrollExtent;
        _scrollController.jumpTo(desiredOffset.clamp(0.0, maxScroll));
      });
    }
  }

  void _onPointerDown(PointerDownEvent e) {
    // Pinch touch area starts strictly below the "Gallery" title bar down to the bottom of the screen.
    final topHeaderCutoff = MediaQuery.of(context).padding.top + 64.0;
    if (e.position.dy < topHeaderCutoff) return;

    _activePointers[e.pointer] = e.position;
    if (_activePointers.length >= 2) {
      _zoomSettleCtrl.stop();
      final pts = _activePointers.values.toList();
      _pinchBaseDist = (pts[0] - pts[1]).distance;
      _pinchStartZoom = _continuousZoom;
      final midY = (pts[0].dy + pts[1].dy) * 0.5;
      final screenH = MediaQuery.of(context).size.height;
      _pinchFocalAlignmentY =
          (((midY / screenH) * 2.0) - 1.0).clamp(-0.75, 0.75);
      // Lock BOTH horizontal PageView slide AND vertical CustomScrollView scroll immediately!
      CloudState.shellSwipeLocked.value = true;
      if (!_isPinching) {
        setState(() {
          _isPinching = true;
        });
      }
    }
  }

  void _onPointerMove(PointerMoveEvent e) {
    if (!_activePointers.containsKey(e.pointer)) return;
    _activePointers[e.pointer] = e.position;
    if (_activePointers.length >= 2 &&
        _pinchBaseDist != null &&
        _pinchBaseDist! > 12) {
      final pts = _activePointers.values.toList();
      final dist = (pts[0] - pts[1]).distance;
      if (dist <= 4) return;
      final ratio = dist / _pinchBaseDist!;

      // Continuous logarithmic pinch mapping strictly clamped to [0.0, 3.0]
      // (0.0 = 4 columns max zoom-in; cannot zoom in past 4 columns at all).
      final maxIdx = (_zoomLevels.length - 1).toDouble();
      final nextZoom = (_pinchStartZoom - math.log(ratio) / math.log(1.42))
          .clamp(0.0, maxIdx);
      final nextIdx = nextZoom.round().clamp(0, _zoomLevels.length - 1);
      final nextScale = _scaleForContinuousZoom(nextZoom, nextIdx);

      // Update scale at 120fps via ValueNotifier WITHOUT triggering full list rebuild!
      _continuousZoom = nextZoom;
      if ((_liveGridScale.value - nextScale).abs() > 0.0015) {
        _liveGridScale.value = nextScale;
      }
      if (nextIdx != _zoomIndex) {
        HapticFeedback.selectionClick();
        setState(() {
          _zoomIndex = nextIdx;
        });
      }
    }
  }

  void _onPointerUpOrCancel(PointerEvent e) {
    _activePointers.remove(e.pointer);
    if (_activePointers.length < 2) {
      _pinchBaseDist = null;
      CloudState.shellSwipeLocked.value = false;
      if (_isPinching || (_continuousZoom - _zoomIndex).abs() > 0.001) {
        _settleStartZoom = _continuousZoom;
        _settleEndZoom = _zoomIndex.toDouble();
        setState(() => _isPinching = false);
        _zoomSettleCtrl.forward(from: 0.0);
      }
    }
  }

  void _showMediaRepairSheet(BuildContext context, CloudState state) {
    final palette = AppPalette.of(context);
    var scan = state.scanLegacyVideos();
    LegacyBackfillProgress? progress;
    bool running = false;

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: palette.secondarySurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Video Thumbnail & Duration Repair',
                    style: TextStyle(
                      color: palette.primaryText,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Scans existing Hugging Face videos and backfills missing thumbnails and real durations without reuploading original videos.',
                    style: TextStyle(color: palette.mutedText, fontSize: 13),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Total videos: ${scan.totalVideos}  ·  Missing thumbnails: ${scan.missingThumbnails}  ·  Missing durations: ${scan.missingDurations}',
                    style: TextStyle(
                      color: palette.primaryText,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (progress != null) ...[
                    const SizedBox(height: 12),
                    LinearProgressIndicator(
                      value: progress!.total > 0
                          ? progress!.processed / progress!.total
                          : 1.0,
                      color: palette.primaryAccent,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      running
                          ? 'Processing ${progress!.processed}/${progress!.total}: ${progress!.currentFileName}'
                          : 'Completed: ${progress!.succeeded} repaired, ${progress!.failed} failed',
                      style: TextStyle(color: palette.mutedText, fontSize: 12),
                    ),
                  ],
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    child: CupertinoButton.filled(
                      onPressed: running || scan.eligibleVideos.isEmpty
                          ? null
                          : () async {
                              setModalState(() => running = true);
                              final res = await state.backfillLegacyVideos(
                                onProgress: (p) {
                                  if (ctx.mounted) {
                                    setModalState(() => progress = p);
                                  }
                                },
                              );
                              if (ctx.mounted) {
                                setModalState(() {
                                  running = false;
                                  progress = res;
                                  scan = state.scanLegacyVideos();
                                });
                              }
                            },
                      child: Text(
                        running
                            ? 'Repairing...'
                            : (scan.eligibleVideos.isEmpty
                                ? 'All Videos Have Thumbnails & Durations'
                                : 'Repair ${scan.eligibleVideos.length} Video(s)'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<String?> _showCreateFolderDialog(
    BuildContext context,
    CloudState state,
  ) async {
    final ctrl = TextEditingController();
    final created = await showCupertinoDialog<String>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('New Gallery Folder'),
        content: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: CupertinoTextField(
            controller: ctrl,
            autofocus: true,
            placeholder: 'Folder name (e.g. UniMAP Trip)',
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
                state.createFolder(name);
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

  Future<void> _confirmMoveFolderToPrivate(
    BuildContext context,
    CloudState state,
    String folderName,
    AppPalette palette,
  ) async {
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text('Move "$folderName" to Private?'),
        content: const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text(
            'This folder and all photos/videos inside it will be hidden from Gallery and moved into Private Vault.',
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Move to Private'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final movedCount = await state.moveFolderToVault(folderName);
    if (!mounted) return;
    if (_activeFolder?.toLowerCase() == folderName.toLowerCase()) {
      setState(() => _activeFolder = null);
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: palette.primaryAccent,
          content: Text(
            'Moved folder "$folderName" ($movedCount item${movedCount == 1 ? '' : 's'}) to Private Vault.',
          ),
        ),
      );
    }
  }

  void _showFolderOptionsSheet(
    BuildContext context,
    CloudState state,
    FolderItem folder,
    AppPalette palette,
  ) {
    CompactActionSheet.show(
      context,
      title: folder.name,
      subtitle:
          '${folder.itemCount} ${folder.itemCount == 1 ? 'item' : 'items'}',
      actions: [
        CompactActionItem(
          icon: CupertinoIcons.folder_open,
          label: 'Open Folder',
          onTap: () => setState(() => _activeFolder = folder.name),
        ),
        CompactActionItem(
          icon: CupertinoIcons.lock_shield_fill,
          label: 'Move to Private Vault',
          onTap: () =>
              _confirmMoveFolderToPrivate(context, state, folder.name, palette),
        ),
        CompactActionItem(
          icon: CupertinoIcons.trash_fill,
          label: 'Delete Folder',
          isDestructive: true,
          onTap: () async {
            await state.deleteFolderKeepFiles(folder.name);
            if (mounted &&
                _activeFolder?.toLowerCase() == folder.name.toLowerCase()) {
              setState(() => _activeFolder = null);
            }
          },
        ),
      ],
    );
  }

  Future<String?> _showCreateDestinationDialog(
    BuildContext context,
    CloudState state, {
    required bool isAlbum,
  }) async {
    final ctrl = TextEditingController();
    final created = await showCupertinoDialog<String>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text(isAlbum ? 'New Album' : 'New Folder'),
        content: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: CupertinoTextField(
            controller: ctrl,
            autofocus: true,
            placeholder: isAlbum ? 'Album name (e.g. Vacation)' : 'Folder name',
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
                if (isAlbum) {
                  state.createMediaAlbum(name, isVault: false);
                } else {
                  state.createFolder(name, isVault: false);
                }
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

  Future<void> _placeSelectedItems(
    BuildContext context,
    CloudState state,
    List<CloudFile> selectedFiles,
    AppPalette palette, {
    required String destinationName,
    required bool isAlbum,
  }) async {
    final mode = await CompactActionSheet.askMoveOrCopy(
      context,
      destinationName: destinationName,
      count: selectedFiles.length,
    );
    if (mode == null || !mounted) return;
    if (isAlbum) {
      if (mode == 'copy') {
        await state.copyFilesToAlbum(selectedFiles, destinationName);
      } else {
        await state.moveFilesToAlbum(selectedFiles, destinationName);
      }
    } else {
      if (mode == 'copy') {
        await state.copyFilesToFolder(selectedFiles, destinationName);
      } else {
        await state.moveFilesToFolder(selectedFiles, destinationName);
      }
    }
    if (!mounted) return;
    setState(() {
      _selectedIds.clear();
      _isSelectionMode = false;
    });
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: palette.primaryAccent,
          content: Text(
            '${mode == 'copy' ? 'Copied' : 'Moved'} ${selectedFiles.length} item(s) to "$destinationName".',
          ),
        ),
      );
    }
  }

  void _showMoveToFolderSheet(
    BuildContext context,
    CloudState state,
    List<CloudFile> selectedFiles,
    AppPalette palette, {
    bool isAlbum = false,
  }) {
    final destinations = isAlbum
        ? state.mediaAlbums(isVault: false)
        : state.galleryFolders(isVault: false);
    final label = isAlbum ? 'Album' : 'Folder';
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
                    'Place ${selectedFiles.length} item${selectedFiles.length == 1 ? '' : 's'} in $label',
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
                      final newName = await _showCreateDestinationDialog(
                        context,
                        state,
                        isAlbum: isAlbum,
                      );
                      if (newName != null &&
                          newName.isNotEmpty &&
                          context.mounted) {
                        await _placeSelectedItems(
                          context,
                          state,
                          selectedFiles,
                          palette,
                          destinationName: newName,
                          isAlbum: isAlbum,
                        );
                      }
                    },
                    child: Text(
                      '+ New $label',
                      style: TextStyle(
                        color: palette.primaryAccent,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (!isAlbum && _activeFolder != null)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(CupertinoIcons.photo_on_rectangle,
                      color: palette.secondaryText),
                  title: Text(
                    'Remove from Folder (Main Gallery)',
                    style: TextStyle(
                        color: palette.primaryText,
                        fontWeight: FontWeight.w600),
                  ),
                  onTap: () async {
                    Navigator.pop(ctx);
                    await state.moveFilesToFolder(selectedFiles, null);
                    if (!mounted) return;
                    setState(() {
                      _selectedIds.clear();
                      _isSelectionMode = false;
                    });
                  },
                ),
              if (destinations.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Text(
                    'No ${label.toLowerCase()}s yet. Tap "+ New $label" above to create one.',
                    style: TextStyle(color: palette.mutedText, fontSize: 13),
                  ),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 280),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: destinations.length,
                    separatorBuilder: (_, __) =>
                        Divider(color: palette.border, height: 1),
                    itemBuilder: (_, idx) {
                      final dest = destinations[idx];
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: (isAlbum
                                    ? const Color(0xFFEC4899)
                                    : palette.primaryAccent)
                                .withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            isAlbum
                                ? CupertinoIcons.rectangle_stack_fill
                                : CupertinoIcons.folder_fill,
                            color: isAlbum
                                ? const Color(0xFFEC4899)
                                : palette.primaryAccent,
                            size: 19,
                          ),
                        ),
                        title: Text(
                          dest.name,
                          style: TextStyle(
                            color: palette.primaryText,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          '$label · ${dest.itemCount} item(s)',
                          style: TextStyle(
                            color: palette.mutedText,
                            fontSize: 12,
                          ),
                        ),
                        trailing: Icon(CupertinoIcons.chevron_forward,
                            size: 16, color: palette.mutedText),
                        onTap: () async {
                          Navigator.pop(ctx);
                          await _placeSelectedItems(
                            context,
                            state,
                            selectedFiles,
                            palette,
                            destinationName: dest.name,
                            isAlbum: isAlbum,
                          );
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

  void _showOptionsSheet(BuildContext context) {
    final size = MediaQuery.of(context).size;
    showLiquidGlassPopupMenu<String>(
      context,
      globalPosition: Offset(size.width - 28, 86),
      maxWidth: 210,
      items: [
        LiquidGlassPopupItem<String>(
          value: 'select',
          icon: CupertinoIcons.checkmark_circle,
          label: _isSelectionMode ? 'Done Selecting' : 'Select Items',
        ),
        const LiquidGlassPopupItem<String>(
          value: 'upload',
          icon: CupertinoIcons.cloud_upload,
          label: 'Upload Media',
        ),
        const LiquidGlassPopupItem<String>(
          value: 'import_link',
          icon: CupertinoIcons.link,
          label: 'Import Link (YT / TikTok / X)',
        ),
      ],
    ).then((val) {
      if (!context.mounted || val == null) return;
      if (val == 'select') {
        setState(() {
          _isSelectionMode = !_isSelectionMode;
          if (!_isSelectionMode) _selectedIds.clear();
        });
      } else if (val == 'upload') {
        _pickAndUpload(context);
      } else if (val == 'import_link') {
        SocialMediaImportSheet.show(context);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = Provider.of<CloudState>(context);
    final palette = AppPalette.of(context);

    var mediaList = state.publicActiveFiles
        .where((f) =>
            f.mimeType.startsWith('image/') ||
            f.mimeType.startsWith('video/'))
        .toList();

    final galleryFolders = state.galleryFolders(isVault: false);

    // Apply Active Folder Filter (only show unfoldered items in root Gallery)
    if (_activeFolder != null) {
      final target = collectionNameKey(_activeFolder!);
      mediaList = mediaList
          .where((f) =>
              f.folderName != null &&
              collectionNameKey(f.folderName!) == target)
          .toList();
    } else {
      mediaList = mediaList
          .where((f) =>
              (f.folderName == null || f.folderName!.isEmpty) &&
              (f.albumName == null || f.albumName!.isEmpty))
          .toList();
    }

    // Apply Filter
    if (_activeFilter == 'photos') {
      mediaList = mediaList
          .where((f) => f.mimeType.startsWith('image/') && !f.isMusicArtwork)
          .toList();
    } else if (_activeFilter == 'videos') {
      mediaList =
          mediaList.where((f) => f.mimeType.startsWith('video/')).toList();
    } else if (_activeFilter == 'favorites') {
      mediaList = mediaList.where((f) => f.isFavorite).toList();
    }

    // Always sort newest uploads/videos at the very top (never random/alphabetical)
    mediaList.sort((a, b) {
      final ta = a.modifiedAt.isAfter(a.createdAt) ? a.modifiedAt : a.createdAt;
      final tb = b.modifiedAt.isAfter(b.createdAt) ? b.modifiedAt : b.createdAt;
      return tb.compareTo(ta);
    });

    final groupedMap = _groupByDate(mediaList);
    final bottomPadding = MediaQuery.of(context).padding.bottom;
    final allSelected =
        mediaList.isNotEmpty && _selectedIds.length == mediaList.length;

    return PopScope(
      canPop: !_isSelectionMode,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _isSelectionMode) {
          setState(() {
            _selectedIds.clear();
            _isSelectionMode = false;
          });
        }
      },
      child: Scaffold(
        backgroundColor: palette.background,
        body: Stack(
          children: [
            DragSelectArea(
              enabled: _isSelectionMode,
              controller: _dragSelect,
              isSelected: (id) => _selectedIds.contains(id),
              onSetSelected: (id, select) {
                setState(() {
                  if (select) {
                    _selectedIds.add(id);
                  } else {
                    _selectedIds.remove(id);
                  }
                });
              },
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: _onPointerDown,
                onPointerMove: _onPointerMove,
                onPointerUp: _onPointerUpOrCancel,
                onPointerCancel: _onPointerUpOrCancel,
                child: GestureDetector(
                  // HitTestBehavior.opaque ensures 2-finger pinch works EVERYWHERE
                  // on screen, including the empty space below sparse/16-row grids!
                  behavior: HitTestBehavior.opaque,
                  onScaleStart: _isPinching ? (_) {} : null,
                  onScaleUpdate: _isPinching ? (_) {} : null,
                  onScaleEnd: _isPinching ? (_) {} : null,
                  child: SizedBox.expand(
                    child: CustomScrollView(
                      controller: _scrollController,
                      physics: _isPinching
                          ? const NeverScrollableScrollPhysics()
                          : const AlwaysScrollableScrollPhysics(
                              parent: BouncingScrollPhysics(),
                            ),
                      slivers: [
                        // Top App Bar: Selection Mode OR smooth collapsing Gallery large title
                        if (_isSelectionMode)
                          SliverAppBar(
                            pinned: true,
                            centerTitle: true,
                            backgroundColor: Colors.transparent,
                            surfaceTintColor: Colors.transparent,
                            elevation: 0,
                            flexibleSpace: ClipRect(
                              child: BackdropFilter(
                                filter: ImageFilter.blur(
                                  sigmaX: 20,
                                  sigmaY: 20,
                                  tileMode: TileMode.clamp,
                                ),
                                child: Container(
                                  color: palette.background
                                      .withValues(alpha: 0.78),
                                ),
                              ),
                            ),
                            leadingWidth: 56,
                            leading: CupertinoButton(
                              padding: EdgeInsets.zero,
                              onPressed: () {
                                setState(() {
                                  _selectedIds.clear();
                                  _isSelectionMode = false;
                                });
                              },
                              child: Icon(
                                CupertinoIcons.xmark,
                                color: palette.primaryText,
                                size: 22,
                              ),
                            ),
                            title: Text(
                              '${_selectedIds.length} ${_selectedIds.length == 1 ? 'item' : 'items'} selected',
                              style: TextStyle(
                                color: palette.primaryText,
                                fontSize: 16.5,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            actions: [
                              CupertinoButton(
                                padding: const EdgeInsets.only(right: 12),
                                onPressed: () {
                                  setState(() {
                                    if (allSelected) {
                                      _selectedIds.clear();
                                      _isSelectionMode = false;
                                    } else {
                                      _selectedIds
                                        ..clear()
                                        ..addAll(mediaList.map((e) => e.id));
                                    }
                                  });
                                },
                                child: Icon(
                                  Icons.checklist_rounded,
                                  color: allSelected
                                      ? const Color(0xFF3B82F6)
                                      : palette.primaryText,
                                  size: 24,
                                ),
                              ),
                            ],
                          )
                        else
                          CloudCollapsingAppBar(
                            title: 'Gallery',
                            backgroundColor: palette.background,
                            titleColor: palette.primaryText,
                            expandedTitleSize: 32,
                            collapsedTitleSize: 18,
                            expandedWeight: FontWeight.bold,
                            collapsedWeight: FontWeight.w600,
                            leadingWidth: 56,
                            collapsedRightPadding: 108,
                            leading: const Padding(
                              padding: EdgeInsets.only(left: 16),
                              child: Center(
                                child: ProfileAvatarButton(
                                    padding: EdgeInsets.zero),
                              ),
                            ),
                            actions: [
                              LiquidGlassCircleButton(
                                icon: CupertinoIcons.wrench,
                                size: 38,
                                iconSize: 16,
                                onTap: () =>
                                    _showMediaRepairSheet(context, state),
                              ),
                              const SizedBox(width: 8),
                              LiquidGlassCircleButton(
                                icon: CupertinoIcons.add,
                                size: 38,
                                iconSize: 20,
                                onTap: () => _pickAndUpload(context),
                              ),
                              const SizedBox(width: 16),
                            ],
                          ),

                        // ── FILTER PILLS ROW ──
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: [
                                  _buildFilterPill('All', 'all', palette),
                                  const SizedBox(width: 8),
                                  _buildFilterPill('Photos', 'photos', palette),
                                  const SizedBox(width: 8),
                                  _buildFilterPill('Videos', 'videos', palette),
                                  const SizedBox(width: 8),
                                  _buildFilterPill(
                                      'Favorites', 'favorites', palette),
                                ],
                              ),
                            ),
                          ),
                        ),

                        // ── TIMELINE GROUPED GRID ──
                        if (groupedMap.isEmpty)
                          SliverToBoxAdapter(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 80),
                              child: Center(
                                child: Column(
                                  children: [
                                    Icon(CupertinoIcons.photo_on_rectangle,
                                        size: 48, color: palette.mutedText),
                                    const SizedBox(height: 12),
                                    Text('No media found',
                                        style: TextStyle(
                                            color: palette.secondaryText,
                                            fontSize: 15,
                                            fontWeight: FontWeight.w600)),
                                    const SizedBox(height: 4),
                                    Text(
                                      'Tap + to upload photos and videos to your cloud gallery.',
                                      style: TextStyle(
                                          color: palette.mutedText,
                                          fontSize: 12),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          )
                        else
                          ...groupedMap.entries.map((entry) {
                            final monthTitle = entry.key;
                            final files = entry.value;

                            return SliverMainAxisGroup(
                              slivers: [
                                // Date Header (clean non-bold title case: Today, Yesterday, 15 Dec 2026, Dec 2026, 2026)
                                SliverToBoxAdapter(
                                  child: Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                        20, 14, 20, 7),
                                    child: Text(
                                      monthTitle,
                                      style: TextStyle(
                                        color: palette.primaryText,
                                        fontSize: 15.5,
                                        fontWeight: FontWeight.w400,
                                        letterSpacing: -0.1,
                                      ),
                                    ),
                                  ),
                                ),
                                // Grid Items (120fps continuous thumbnail-only morph; headers stay 100% still)
                                SliverPadding(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: AdaptiveLayout.isTablet(context)
                                        ? 24
                                        : (_gridColumns >= 8 ? 6 : 16),
                                  ),
                                  sliver: SliverToBoxAdapter(
                                    child: ClipRect(
                                      child: ValueListenableBuilder<double>(
                                        valueListenable: _liveGridScale,
                                        builder: (_, liveScale, child) =>
                                            Transform.scale(
                                          scale: liveScale,
                                          alignment: Alignment(
                                              0.0, _pinchFocalAlignmentY),
                                          child: child,
                                        ),
                                        child: AnimatedSwitcher(
                                          duration:
                                              const Duration(milliseconds: 300),
                                          switchInCurve: Curves.easeOutQuart,
                                          switchOutCurve: Curves.easeOutQuart,
                                          layoutBuilder: (currentChild,
                                                  previousChildren) =>
                                              Stack(
                                            alignment: Alignment.topCenter,
                                            children: [
                                              ...previousChildren,
                                              if (currentChild != null)
                                                currentChild,
                                            ],
                                          ),
                                          transitionBuilder: (child, anim) =>
                                              FadeTransition(
                                            opacity: anim,
                                            child: ScaleTransition(
                                              scale: Tween<double>(
                                                      begin: 0.96, end: 1.0)
                                                  .animate(anim),
                                              alignment: Alignment.topCenter,
                                              child: child,
                                            ),
                                          ),
                                          child: GridView.builder(
                                            key: ValueKey(
                                                'grid_${monthTitle}_$_gridColumns'),
                                            shrinkWrap: true,
                                            physics:
                                                const NeverScrollableScrollPhysics(),
                                            padding: EdgeInsets.zero,
                                            gridDelegate:
                                                SliverGridDelegateWithFixedCrossAxisCount(
                                              crossAxisCount: AdaptiveLayout
                                                      .isTablet(context)
                                                  ? AdaptiveLayout.gridColumns(
                                                      context,
                                                      compactCols: _gridColumns,
                                                      targetTileWidth: 165,
                                                      maxCols: 16,
                                                    )
                                                  : _gridColumns,
                                              crossAxisSpacing: _gridColumns >=
                                                      16
                                                  ? 1.5
                                                  : (_gridColumns >= 8
                                                      ? 2
                                                      : (AdaptiveLayout
                                                              .isTablet(context)
                                                          ? 6
                                                          : 3)),
                                              mainAxisSpacing: _gridColumns >=
                                                      16
                                                  ? 1.5
                                                  : (_gridColumns >= 8
                                                      ? 2
                                                      : (AdaptiveLayout
                                                              .isTablet(context)
                                                          ? 6
                                                          : 3)),
                                              childAspectRatio: 1.0,
                                            ),
                                            itemCount: files.length,
                                            itemBuilder: (context, index) {
                                              final file = files[index];
                                              final isSelected = _selectedIds
                                                  .contains(file.id);

                                              return GestureDetector(
                                                key:
                                                    _dragSelect.keyFor(file.id),
                                                onTap: () {
                                                  if (_isSelectionMode) {
                                                    _toggleSelection(file.id);
                                                  } else if (_zoomIndex == 3) {
                                                    // 16 columns -> tap zooms into 8 columns anchored on tapped media
                                                    _zoomToColumnForFile(
                                                        file, mediaList, 2, context);
                                                  } else if (_zoomIndex == 2) {
                                                    // 8 columns -> tap zooms into 5 columns anchored on tapped media
                                                    _zoomToColumnForFile(
                                                        file, mediaList, 1, context);
                                                  } else {
                                                    final allIdx =
                                                        mediaList.indexOf(file);
                                                    Navigator.of(context).push(
                                                      CupertinoPageRoute(
                                                        builder: (_) =>
                                                            IOSMediaViewer(
                                                          file: file,
                                                          hfToken:
                                                              state.hfToken,
                                                          state: state,
                                                          playlist: mediaList,
                                                          initialIndex:
                                                              allIdx >= 0
                                                                  ? allIdx
                                                                  : 0,
                                                        ),
                                                      ),
                                                    );
                                                  }
                                                },
                                                onLongPress: () {
                                                  if (!_isSelectionMode) {
                                                    setState(() =>
                                                        _isSelectionMode =
                                                            true);
                                                  }
                                                  _toggleSelection(file.id);
                                                },
                                                child: Stack(
                                                  fit: StackFit.expand,
                                                  children: [
                                                    // Thumbnail
                                                    ClipRRect(
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              4),
                                                      child: (file.thumbnailUrl ??
                                                                  '')
                                                              .startsWith(
                                                                  'assets/')
                                                          ? Stack(
                                                              fit: StackFit
                                                                  .expand,
                                                              children: [
                                                                Image.asset(
                                                                  file.thumbnailUrl!,
                                                                  fit: BoxFit
                                                                      .cover,
                                                                ),
                                                                if (file
                                                                    .isVideo)
                                                                  Positioned(
                                                                    bottom: 4,
                                                                    right: 4,
                                                                    child:
                                                                        Container(
                                                                      padding: const EdgeInsets
                                                                          .symmetric(
                                                                          horizontal:
                                                                              5,
                                                                          vertical:
                                                                              2),
                                                                      decoration:
                                                                          BoxDecoration(
                                                                        color: Colors
                                                                            .black
                                                                            .withValues(alpha: 0.72),
                                                                        borderRadius:
                                                                            BorderRadius.circular(5),
                                                                      ),
                                                                      child:
                                                                          Text(
                                                                        file.formattedDuration,
                                                                        style:
                                                                            const TextStyle(
                                                                          color:
                                                                              Colors.white,
                                                                          fontSize:
                                                                              9.5,
                                                                          fontWeight:
                                                                              FontWeight.w700,
                                                                        ),
                                                                      ),
                                                                    ),
                                                                  ),
                                                              ],
                                                            )
                                                          : (file.mimeType
                                                                  .startsWith(
                                                                      'video/')
                                                              ? VideoThumbnailWidget(
                                                                  file: file,
                                                                  hfToken: state
                                                                      .hfToken,
                                                                  showDurationBadge:
                                                                      _gridColumns <
                                                                          8,
                                                                )
                                                              : CachedNetworkImage(
                                                                  imageUrl: (file.thumbnailUrl !=
                                                                              null &&
                                                                          file.thumbnailUrl!
                                                                              .isNotEmpty)
                                                                      ? file
                                                                          .thumbnailUrl!
                                                                      : file
                                                                          .downloadUrl,
                                                                  httpHeaders: state
                                                                          .hfToken
                                                                          .isNotEmpty
                                                                      ? {
                                                                          'Authorization':
                                                                              'Bearer ${state.hfToken.trim()}'
                                                                        }
                                                                      : null,
                                                                  fit: BoxFit
                                                                      .cover,
                                                                  memCacheWidth:
                                                                      _gridColumns >=
                                                                              8
                                                                          ? 140
                                                                          : 320,
                                                                  placeholder: (_,
                                                                          __) =>
                                                                      Container(
                                                                    color: palette
                                                                        .secondarySurface,
                                                                  ),
                                                                  errorWidget: (_,
                                                                          __,
                                                                          ___) =>
                                                                      Container(
                                                                    color: palette
                                                                        .secondarySurface,
                                                                    child: Icon(
                                                                        CupertinoIcons
                                                                            .photo,
                                                                        color: palette
                                                                            .mutedText),
                                                                  ),
                                                                )),
                                                    ),

                                                    // Favorite Heart indicator (hidden at dense 8/16 zoom levels)
                                                    if (file.isFavorite &&
                                                        !_isSelectionMode &&
                                                        _gridColumns < 8)
                                                      const Positioned(
                                                        bottom: 6,
                                                        left: 6,
                                                        child: Icon(
                                                          CupertinoIcons
                                                              .heart_fill,
                                                          color:
                                                              Color(0xFFEF4444),
                                                          size: 14,
                                                        ),
                                                      ),

                                                    // Selection Checkmark Overlay (Top-Right)
                                                    if (_isSelectionMode)
                                                      Positioned(
                                                        top: 6,
                                                        right: 6,
                                                        child:
                                                            CloudSelectionCircle(
                                                          selected: isSelected,
                                                        ),
                                                      ),
                                                  ],
                                                ),
                                              );
                                            },
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            );
                          }),

                        // Bottom padding for floating navigation bar
                        SliverToBoxAdapter(
                          child: SizedBox(
                            height: AdaptiveLayout.useSidebarRail(context)
                                ? 28
                                : 150,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (_isSelectionMode && _selectedIds.isNotEmpty)
              Positioned(
                left: 16,
                right: 16,
                bottom: bottomPadding + 18,
                child: AdaptiveContentFrame(
                  maxWidth: 640,
                  child: _buildSelectionActionBar(
                      context, state, mediaList, palette),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildSelectionActionBar(
    BuildContext context,
    CloudState state,
    List<CloudFile> mediaList,
    AppPalette palette,
  ) {
    final selectedFiles =
        mediaList.where((f) => _selectedIds.contains(f.id)).toList();

    return CloudSelectionDock(
      actions: [
        CloudSelectionAction(
          icon: CupertinoIcons.folder_badge_plus,
          label: 'Folder',
          onTap: () => _showMoveToFolderSheet(
            context,
            state,
            selectedFiles,
            palette,
            isAlbum: false,
          ),
        ),
        CloudSelectionAction(
          icon: CupertinoIcons.rectangle_stack_badge_plus,
          label: 'Album',
          onTap: () => _showMoveToFolderSheet(
            context,
            state,
            selectedFiles,
            palette,
            isAlbum: true,
          ),
        ),
        CloudSelectionAction(
          icon: CupertinoIcons.lock_shield,
          label: 'Private',
          onTap: () async {
            await state.moveFilesToVault(selectedFiles);
            if (!mounted) return;
            setState(() {
              _selectedIds.clear();
              _isSelectionMode = false;
            });
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  backgroundColor: palette.primaryAccent,
                  content: Text(
                    'Moved ${selectedFiles.length} item(s) to Private Vault.',
                  ),
                ),
              );
            }
          },
        ),
        CloudSelectionAction(
          icon: CupertinoIcons.paperplane,
          label: 'Share',
          onTap: () {
            if (selectedFiles.isNotEmpty) {
              Navigator.of(context).push(
                CupertinoPageRoute(
                  builder: (_) => FriendsSharingScreen(
                      initialFileToShare: selectedFiles.first),
                ),
              );
            }
          },
        ),
        CloudSelectionAction(
          icon: CupertinoIcons.trash,
          label: 'Delete',
          isDestructive: true,
          onTap: () async {
            final confirmed = await CloudFloatingDeleteDialog.confirm(
              context,
              count: selectedFiles.length,
            );
            if (!confirmed || !mounted) return;
            await state.deleteFiles(selectedFiles, permanent: false);
            if (!mounted) return;
            setState(() {
              _selectedIds.clear();
              _isSelectionMode = false;
            });
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  backgroundColor: palette.primaryAccent,
                  content: Text(
                      'Moved ${selectedFiles.length} item(s) to Recently deleted.'),
                ),
              );
            }
          },
        ),
      ],
    );
  }

  Widget _buildFilterPill(String title, String filterKey, AppPalette palette) {
    return LiquidGlassPill(
      label: title,
      selected: _activeFilter == filterKey,
      onTap: () => setState(() => _activeFilter = filterKey),
    );
  }
}
