import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../models/cloud_file.dart';
import '../services/appearance_service.dart';
import '../services/cloud_state.dart';
import '../theme/app_tokens.dart';
import '../widgets/ai_smart_name_dialog.dart';
import '../widgets/drag_select_grid.dart';
import '../widgets/gallery_folder_studio_view.dart';
import '../widgets/ios_media_viewer.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/video_thumbnail_widget.dart';

/// Dedicated Folders Manager Screen accessed from Library -> Folders:
/// - Lists all user folders (with cover preview, count, Standard/Studio badge)
/// - Create New Folder right from the header
/// - Move entire folder to Private Vault or delete folder (keep files)
/// - Tap any folder to open it in Standard or Studio (Cinema) mode!
class CloudFoldersScreen extends StatefulWidget {
  final bool albumMode;
  final String? initialFolder;
  const CloudFoldersScreen({
    super.key,
    this.albumMode = false,
    this.initialFolder,
  });

  @override
  State<CloudFoldersScreen> createState() => _CloudFoldersScreenState();
}

class _CloudFoldersScreenState extends State<CloudFoldersScreen> {
  String? _activeFolder;
  bool _isSelectionMode = false;
  bool _isSearching = false;
  String _searchQuery = '';
  String _folderTypeFilter = 'all'; // all | media | docs | audio | other
  bool _folderListLayout = true;
  final TextEditingController _searchController = TextEditingController();
  final Set<String> _selectedIds = {};
  final DragSelectController _dragSelect = DragSelectController();
  StudioPlayerRequest? _playerRequest;

  @override
  void initState() {
    super.initState();
    final init = widget.initialFolder?.trim();
    if (init != null && init.isNotEmpty) {
      _activeFolder = init;
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _clearSearch() {
    setState(() {
      _isSearching = false;
      _searchQuery = '';
      _searchController.clear();
    });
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

  Future<void> _showRenameFolderDialog(
    BuildContext context,
    CloudState state,
    String oldName,
  ) async {
    final ctrl = TextEditingController(text: oldName);
    await showCupertinoDialog<void>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Rename Folder'),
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
              if (next.isNotEmpty &&
                  next.toLowerCase() != oldName.toLowerCase()) {
                if (widget.albumMode) {
                  await state.renameMediaAlbum(oldName, next);
                } else {
                  await state.renameFolder(oldName, next);
                }
                if (mounted &&
                    _activeFolder?.toLowerCase() == oldName.toLowerCase()) {
                  setState(() => _activeFolder = next);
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

  Future<void> _confirmAndDeleteCollection(
    BuildContext context,
    CloudState state,
    FolderItem collection,
  ) async {
    final isAlb = widget.albumMode;
    final kindLabel = isAlb ? 'Album' : 'Folder';
    if (collection.itemCount <= 0) {
      if (isAlb) {
        await state.deleteAlbumKeepFiles(collection.name);
      } else {
        await state.deleteFolderKeepFiles(collection.name);
      }
      if (mounted &&
          _activeFolder?.toLowerCase() == collection.name.toLowerCase()) {
        setState(() => _activeFolder = null);
      }
      return;
    }

    final choice = await showCupertinoModalPopup<String>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: Text('Delete $kindLabel "${collection.name}"?'),
        message: Text(
          'Contains ${collection.itemCount} ${collection.itemCount == 1 ? 'item' : 'items'}. Choose how to delete:',
        ),
        actions: [
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(ctx, 'trash_all'),
            child: Text(
              'Delete $kindLabel & Move ${collection.itemCount} ${collection.itemCount == 1 ? 'Item' : 'Items'} to Trash',
            ),
          ),
          CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(ctx, 'keep_files'),
            child: Text('Delete $kindLabel Only (Keep Files in Cloud)'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel'),
        ),
      ),
    );
    if (choice == null || !mounted) return;
    if (choice == 'trash_all') {
      if (isAlb) {
        await state.deleteAlbumAndTrashFiles(collection.name);
      } else {
        await state.deleteFolderAndTrashFiles(collection.name);
      }
    } else if (choice == 'keep_files') {
      if (isAlb) {
        await state.deleteAlbumKeepFiles(collection.name);
      } else {
        await state.deleteFolderKeepFiles(collection.name);
      }
    }
    if (mounted &&
        _activeFolder?.toLowerCase() == collection.name.toLowerCase()) {
      setState(() {
        _activeFolder = null;
        _isSelectionMode = false;
        _selectedIds.clear();
      });
    }
  }

  Future<String?> _showCreateTargetDialog(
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
            placeholder: isAlbum ? 'Album name' : 'Folder name',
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

  Future<void> _placeFilesInCollection(
    BuildContext context,
    CloudState state,
    List<CloudFile> targetFiles,
    Color accent, {
    required String destinationName,
    required bool toAlbum,
  }) async {
    final mode = await CompactActionSheet.askMoveOrCopy(
      context,
      destinationName: destinationName,
      count: targetFiles.length,
    );
    if (mode == null || !mounted) return;
    if (toAlbum) {
      final mediaOnly =
          targetFiles.where((f) => f.isImage || f.isVideo).toList();
      if (mediaOnly.isEmpty) return;
      if (mode == 'copy') {
        await state.copyFilesToAlbum(mediaOnly, destinationName);
      } else {
        await state.moveFilesToAlbum(mediaOnly, destinationName);
      }
    } else {
      if (mode == 'copy') {
        await state.copyFilesToFolder(targetFiles, destinationName);
      } else {
        await state.moveFilesToFolder(targetFiles, destinationName);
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
          backgroundColor: accent,
          content: Text(
            '${mode == 'copy' ? 'Copied' : 'Moved'} ${targetFiles.length} item(s) to "$destinationName".',
          ),
        ),
      );
    }
  }

  void _showTransferCollectionSheet(
    BuildContext context,
    CloudState state,
    List<CloudFile> selectedFiles,
    AppPalette palette,
    Color accent, {
    required bool toAlbum,
  }) {
    final eligible = toAlbum
        ? selectedFiles.where((f) => f.isImage || f.isVideo).toList()
        : selectedFiles;
    if (eligible.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Albums only hold photos and videos. Use Folder for other files.'),
        ),
      );
      return;
    }
    final currentKey =
        _activeFolder != null ? collectionNameKey(_activeFolder!) : '';
    final destinations = (toAlbum
            ? state.mediaAlbums(isVault: false)
            : state.galleryFolders(isVault: false))
        .where((d) =>
            !(toAlbum == widget.albumMode &&
                collectionNameKey(d.name) == currentKey))
        .toList();
    final label = toAlbum ? 'Album' : 'Folder';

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
                    'Move / Copy ${eligible.length} item${eligible.length == 1 ? '' : 's'} to $label',
                    style: TextStyle(
                      color: palette.primaryText,
                      fontSize: 16.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    onPressed: () async {
                      Navigator.pop(ctx);
                      final newName = await _showCreateTargetDialog(
                        context,
                        state,
                        isAlbum: toAlbum,
                      );
                      if (newName != null &&
                          newName.isNotEmpty &&
                          context.mounted) {
                        await _placeFilesInCollection(
                          context,
                          state,
                          eligible,
                          accent,
                          destinationName: newName,
                          toAlbum: toAlbum,
                        );
                      }
                    },
                    child: Text(
                      '+ New $label',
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
              if (_activeFolder != null && toAlbum == widget.albumMode)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(CupertinoIcons.arrow_uturn_left,
                      color: palette.secondaryText),
                  title: Text(
                    widget.albumMode
                        ? 'Remove from Album (Back to Gallery)'
                        : 'Remove from Folder (Back to Cloud Root)',
                    style: TextStyle(
                      color: palette.primaryText,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onTap: () async {
                    Navigator.pop(ctx);
                    if (widget.albumMode) {
                      await state.moveFilesToAlbum(eligible, null);
                    } else {
                      await state.moveFilesToFolder(eligible, null);
                    }
                    if (!mounted) return;
                    setState(() {
                      _selectedIds.clear();
                      _isSelectionMode = false;
                    });
                  },
                ),
              if (destinations.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Text(
                    'No other ${label.toLowerCase()}s yet. Tap "+ New $label" above to create one.',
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
                        leading: Icon(
                          toAlbum
                              ? CupertinoIcons.rectangle_stack_fill
                              : CupertinoIcons.folder_fill,
                          color: toAlbum ? const Color(0xFFEC4899) : accent,
                        ),
                        title: Text(
                          dest.name,
                          style: TextStyle(
                            color: palette.primaryText,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          '${dest.itemCount} item(s)',
                          style: TextStyle(
                            color: palette.mutedText,
                            fontSize: 12,
                          ),
                        ),
                        trailing: Icon(CupertinoIcons.chevron_forward,
                            size: 16, color: palette.mutedText),
                        onTap: () async {
                          Navigator.pop(ctx);
                          await _placeFilesInCollection(
                            context,
                            state,
                            eligible,
                            accent,
                            destinationName: dest.name,
                            toAlbum: toAlbum,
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

  Future<void> _showFolderLongPressMenu(
    BuildContext context,
    Offset globalPos,
    CloudState state,
    FolderItem folder,
    bool isStudio,
    AppPalette palette,
    Color accent,
  ) async {
    HapticFeedback.mediumImpact();
    final isAlb = widget.albumMode;
    final val = await showLiquidGlassPopupMenu<String>(
      context,
      globalPosition: globalPos,
      maxWidth: 232,
      items: [
        LiquidGlassPopupItem<String>(
          value: 'rename',
          icon: CupertinoIcons.pencil,
          label: isAlb ? 'Rename Album' : 'Rename Folder',
        ),
        if (isAlb)
          LiquidGlassPopupItem<String>(
            value: 'toggle_mode',
            icon: isStudio ? CupertinoIcons.square_grid_2x2 : CupertinoIcons.film,
            label: isStudio ? 'Standard Mode' : 'Studio Mode',
          ),
        if (!isAlb)
          const LiquidGlassPopupItem<String>(
            value: 'private',
            icon: CupertinoIcons.lock_fill,
            label: 'Move to Private',
          ),
        LiquidGlassPopupItem<String>(
          value: 'delete',
          icon: CupertinoIcons.trash_fill,
          label: isAlb ? 'Delete Album' : 'Delete Folder',
          isDestructive: true,
          dividerBefore: true,
        ),
      ],
    );
    if (!context.mounted || val == null) return;
    if (val == 'rename') {
      _showRenameFolderDialog(context, state, folder.name);
    } else if (val == 'toggle_mode') {
      state.setFolderViewMode(folder.name, isStudio ? 'standard' : 'studio');
    } else if (val == 'private') {
      _confirmMoveFolderToPrivate(context, state, folder.name, accent);
    } else if (val == 'delete') {
      await _confirmAndDeleteCollection(context, state, folder);
    }
  }

  Future<void> _showCreateFolderDialog(
    BuildContext context,
    CloudState state,
  ) async {
    final ctrl = TextEditingController();
    await showCupertinoDialog<void>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title:
            Text(widget.albumMode ? 'Create New Album' : 'Create New Folder'),
        content: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: CupertinoTextField(
            controller: ctrl,
            autofocus: true,
            placeholder: widget.albumMode
                ? 'Album name (e.g. Trips & Movies)'
                : 'Folder name (e.g. Work Docs)',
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
                if (widget.albumMode) {
                  state.createMediaAlbum(name);
                } else {
                  state.createFolder(name);
                }
                Navigator.pop(ctx);
              }
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );
    ctrl.dispose();
  }

  Future<void> _confirmMoveFolderToPrivate(
    BuildContext context,
    CloudState state,
    String folderName,
    Color accent,
  ) async {
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text('Move "$folderName" to Private?'),
        content: const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text(
            'This folder and all files inside it will move into your Private Vault.',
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
    final moved = await state.moveFolderToVault(folderName);
    if (!mounted) return;
    if (_activeFolder?.toLowerCase() == folderName.toLowerCase()) {
      setState(() => _activeFolder = null);
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: accent,
          content: Text(
            'Moved folder "$folderName" ($moved item${moved == 1 ? '' : 's'}) to Private Vault.',
          ),
        ),
      );
    }
  }

  Widget _buildThumb(CloudFile file, CloudState state, AppPalette palette) {
    final thumb = file.thumbnailUrl ?? '';
    if (thumb.startsWith('assets/')) {
      return Image.asset(thumb, fit: BoxFit.cover);
    }
    if (file.isVideo) {
      return VideoThumbnailWidget(file: file, hfToken: state.hfToken);
    }
    final url = thumb.isNotEmpty ? thumb : file.downloadUrl;
    if (url.startsWith('assets/')) {
      return Image.asset(url, fit: BoxFit.cover);
    }
    return Image.network(
      url,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => Container(
        color: palette.secondarySurface,
        child: Icon(CupertinoIcons.doc, color: palette.mutedText),
      ),
    );
  }

  Widget _withMiniPlayer(Widget child, CloudState state) {
    final req = _playerRequest;
    if (req == null) return child;
    return Stack(
      children: [
        child,
        Positioned.fill(
          child: StudioYoutubePlayerScreen(
            folderName: req.folderName,
            sourceFolderName: req.sourceFolderName,
            playlist: req.playlist,
            initialIndex: req.initialIndex,
            state: state,
            isSeries: req.isSeries,
            allowMiniPlayer: true,
            sessionId: req.sessionId,
            onClose: () => setState(() => _playerRequest = null),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = Provider.of<CloudState>(context);
    final palette = AppPalette.of(context);
    final accent = context.watch<AppearanceService>().accentColor;
    final folders = widget.albumMode
        ? state.mediaAlbums(isVault: false)
        : state.galleryFolders(isVault: false);

    if (_activeFolder != null) {
      final target = collectionNameKey(_activeFolder!);
      final allFolderFiles = state.allFiles.where((f) {
        if (f.isVault || f.isDeleted) return false;
        if (widget.albumMode) {
          return (f.isImage || f.isVideo) &&
              f.albumName != null &&
              collectionNameKey(f.albumName!) == target;
        }
        return f.folderName != null &&
            collectionNameKey(f.folderName!) == target;
      }).toList();
      final q = _searchQuery.trim().toLowerCase();
      var files = q.isEmpty
          ? allFolderFiles
          : allFolderFiles
              .where((f) => f.filename.toLowerCase().contains(q))
              .toList();
      if (!widget.albumMode && _folderTypeFilter != 'all') {
        files = files.where((f) {
          switch (_folderTypeFilter) {
            case 'media':
              return f.isImage || f.isVideo;
            case 'docs':
              return f.isDocument || f.isCode;
            case 'audio':
              return f.isAudio;
            case 'other':
              return !f.isImage &&
                  !f.isVideo &&
                  !f.isDocument &&
                  !f.isCode &&
                  !f.isAudio;
            default:
              return true;
          }
        }).toList();
      }
      final isStudio =
          widget.albumMode && state.folderViewMode(_activeFolder!) == 'studio';
      final selectedFiles =
          files.where((f) => _selectedIds.contains(f.id)).toList();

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
        child: _withMiniPlayer(
          Scaffold(
            backgroundColor: palette.background,
            appBar: CupertinoNavigationBar(
              backgroundColor: palette.background,
              border: isStudio
                  ? null
                  : Border(
                      bottom: BorderSide(color: palette.border, width: 0.5)),
              leading: CupertinoButton(
                padding: EdgeInsets.zero,
                onPressed: () {
                  if (_isSearching) {
                    _clearSearch();
                    return;
                  }
                  setState(() {
                    _activeFolder = null;
                    _isSelectionMode = false;
                    _selectedIds.clear();
                  });
                },
                child: Icon(
                  CupertinoIcons.chevron_back,
                  color: palette.primaryText,
                  size: 21,
                ),
              ),
              middle: _isSearching
                  ? CupertinoSearchTextField(
                      controller: _searchController,
                      autofocus: true,
                      placeholder: 'Search in ${_activeFolder!}',
                      style:
                          TextStyle(color: palette.primaryText, fontSize: 14),
                      backgroundColor: palette.isDark
                          ? const Color(0xFF1A1A1E)
                          : palette.secondarySurface,
                      onChanged: (v) => setState(() => _searchQuery = v),
                    )
                  : Text(
                      _activeFolder!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.primaryText,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
              trailing: _isSearching
                  ? CupertinoButton(
                      padding: EdgeInsets.zero,
                      onPressed: _clearSearch,
                      child: Text(
                        'Cancel',
                        style: TextStyle(
                          color: palette.secondaryText,
                          fontSize: 14,
                        ),
                      ),
                    )
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CupertinoButton(
                          padding: const EdgeInsets.only(right: 10),
                          minimumSize: Size.zero,
                          onPressed: () => setState(() => _isSearching = true),
                          child: Icon(
                            CupertinoIcons.search,
                            color: palette.primaryText,
                            size: 20,
                          ),
                        ),
                        LiquidGlassPopupButton<String>(
                          icon: CupertinoIcons.ellipsis,
                          iconSize: 20,
                          maxWidth: 224,
                          onSelected: (val) async {
                            final name = _activeFolder!;
                            if (val == 'rename') {
                              _showRenameFolderDialog(context, state, name);
                            } else if (val == 'toggle_mode') {
                              state.setFolderViewMode(
                                name,
                                isStudio ? 'standard' : 'studio',
                              );
                            } else if (val == 'private') {
                              _confirmMoveFolderToPrivate(
                                  context, state, name, accent);
                            } else if (val == 'delete') {
                              final currentItem = folders.firstWhere(
                                (f) =>
                                    collectionNameKey(f.name) ==
                                    collectionNameKey(name),
                                orElse: () => FolderItem(
                                  id: name,
                                  name: name,
                                  createdAt: DateTime.now(),
                                  itemCount: allFolderFiles.length,
                                ),
                              );
                              await _confirmAndDeleteCollection(
                                context,
                                state,
                                currentItem,
                              );
                            }
                          },
                          itemBuilder: (_) => [
                            LiquidGlassPopupItem<String>(
                              value: 'rename',
                              icon: CupertinoIcons.pencil,
                              label: widget.albumMode
                                  ? 'Rename Album'
                                  : 'Rename Folder',
                            ),
                            if (widget.albumMode)
                              LiquidGlassPopupItem<String>(
                                value: 'toggle_mode',
                                icon: isStudio
                                    ? CupertinoIcons.square_grid_2x2
                                    : CupertinoIcons.film,
                                label:
                                    isStudio ? 'Standard Mode' : 'Studio Mode',
                              ),
                            const LiquidGlassPopupItem<String>(
                              value: 'private',
                              icon: CupertinoIcons.lock_fill,
                              label: 'Move to Private',
                            ),
                            LiquidGlassPopupItem<String>(
                              value: 'delete',
                              icon: CupertinoIcons.trash_fill,
                              label: widget.albumMode
                                  ? 'Delete Album'
                                  : 'Delete Folder',
                              isDestructive: true,
                              dividerBefore: true,
                            ),
                          ],
                        ),
                      ],
                    ),
            ),
            body: Stack(
              children: [
                if (isStudio && q.isEmpty)
                  GalleryFolderStudioView(
                    folderName: _activeFolder!,
                    files: files,
                    state: state,
                    isSelectionMode: _isSelectionMode,
                    selectedIds: _selectedIds,
                    onToggleSelection: _toggleSelection,
                    onLongPressSelect: (id) {
                      if (!_isSelectionMode) {
                        setState(() => _isSelectionMode = true);
                      }
                      _toggleSelection(id);
                    },
                    onOpenYoutubePlayer: (req) =>
                        setState(() => _playerRequest = req),
                    pinRecentPlay: true,
                  )
                else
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
                          if (_selectedIds.isEmpty) _isSelectionMode = false;
                        }
                      });
                    },
                    child: ListView(
                      physics: const BouncingScrollPhysics(),
                      padding: EdgeInsets.zero,
                      children: [
                        // Clean Folder File-Manager Bar (Folders mode only)
                        if (!widget.albumMode)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
                            child: Row(
                              children: [
                                Expanded(
                                  child: SingleChildScrollView(
                                    scrollDirection: Axis.horizontal,
                                    physics: const BouncingScrollPhysics(),
                                    child: Row(
                                      children: [
                                        for (final chip in const [
                                          ('all', 'All'),
                                          ('media', 'Media'),
                                          ('docs', 'Docs'),
                                          ('audio', 'Audio'),
                                          ('other', 'Other'),
                                        ])
                                          Padding(
                                            padding:
                                                const EdgeInsets.only(right: 6),
                                            child: GestureDetector(
                                              onTap: () => setState(() =>
                                                  _folderTypeFilter = chip.$1),
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 12,
                                                        vertical: 6),
                                                decoration: BoxDecoration(
                                                  color: _folderTypeFilter ==
                                                          chip.$1
                                                      ? palette.primaryText
                                                      : palette
                                                          .secondarySurface,
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                          999),
                                                ),
                                                child: Text(
                                                  chip.$2,
                                                  style: TextStyle(
                                                    color: _folderTypeFilter ==
                                                            chip.$1
                                                        ? palette.background
                                                        : palette.secondaryText,
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                GestureDetector(
                                  onTap: () => setState(() =>
                                      _folderListLayout = !_folderListLayout),
                                  child: Container(
                                    width: 32,
                                    height: 32,
                                    decoration: BoxDecoration(
                                      color: palette.secondarySurface,
                                      borderRadius: BorderRadius.circular(9),
                                    ),
                                    child: Icon(
                                      _folderListLayout
                                          ? CupertinoIcons.square_grid_2x2
                                          : CupertinoIcons.list_bullet,
                                      size: 16,
                                      color: palette.primaryText,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (q.isNotEmpty && files.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(
                                vertical: 84, horizontal: 28),
                            child: Column(
                              children: [
                                Icon(CupertinoIcons.search,
                                    size: 36, color: palette.mutedText),
                                const SizedBox(height: 10),
                                Text(
                                  'No results for "$_searchQuery"',
                                  style: TextStyle(
                                    color: palette.primaryText,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          )
                        else if (isStudio)
                          GalleryFolderStudioView(
                            folderName: _activeFolder!,
                            files: files,
                            state: state,
                            isSelectionMode: _isSelectionMode,
                            selectedIds: _selectedIds,
                            onToggleSelection: _toggleSelection,
                            onLongPressSelect: (id) {
                              if (!_isSelectionMode) {
                                setState(() => _isSelectionMode = true);
                              }
                              _toggleSelection(id);
                            },
                            onOpenYoutubePlayer: (req) =>
                                setState(() => _playerRequest = req),
                          )
                        else if (files.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(
                                vertical: 84, horizontal: 28),
                            child: Column(
                              children: [
                                Icon(
                                  widget.albumMode
                                      ? CupertinoIcons.photo_on_rectangle
                                      : CupertinoIcons.folder,
                                  size: 40,
                                  color: palette.mutedText,
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  'No items in ${_activeFolder!}',
                                  style: TextStyle(
                                    color: palette.primaryText,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  widget.albumMode
                                      ? 'Move or copy photos and videos here to organize this album.'
                                      : 'Move or copy any files here to organize this folder.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                      color: palette.mutedText, fontSize: 12.5),
                                ),
                              ],
                            ),
                          )
                        else if (!widget.albumMode && _folderListLayout)
                          ListView.separated(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            padding: const EdgeInsets.fromLTRB(14, 8, 14, 96),
                            itemCount: files.length,
                            separatorBuilder: (_, __) => Divider(
                              height: 1,
                              thickness: 0.5,
                              color: palette.border,
                            ),
                            itemBuilder: (ctx, idx) {
                              final file = files[idx];
                              final isSelected = _selectedIds.contains(file.id);
                              return GestureDetector(
                                key: _dragSelect.keyFor(file.id),
                                behavior: HitTestBehavior.opaque,
                                onTap: () {
                                  if (_isSelectionMode) {
                                    _toggleSelection(file.id);
                                  } else {
                                    Navigator.of(context).push(
                                      CupertinoPageRoute(
                                        builder: (_) => IOSMediaViewer(
                                          file: file,
                                          hfToken: state.hfToken,
                                          state: state,
                                          playlist: files,
                                          initialIndex: idx,
                                        ),
                                      ),
                                    );
                                  }
                                },
                                onLongPress: () {
                                  HapticFeedback.mediumImpact();
                                  setState(() {
                                    _isSelectionMode = true;
                                    _selectedIds.add(file.id);
                                  });
                                },
                                child: Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 9),
                                  child: Row(
                                    children: [
                                      SizedBox(
                                        width: 46,
                                        height: 46,
                                        child: ClipRRect(
                                          borderRadius:
                                              BorderRadius.circular(10),
                                          child:
                                              _buildThumb(file, state, palette),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              file.filename,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: palette.primaryText,
                                                fontSize: 14,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                            const SizedBox(height: 3),
                                            Text(
                                              '${file.extension.toUpperCase()} · ${file.formattedSize}',
                                              style: TextStyle(
                                                color: palette.mutedText,
                                                fontSize: 12,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      if (_isSelectionMode)
                                        CloudSelectionCircle(
                                            selected: isSelected)
                                      else
                                        Icon(CupertinoIcons.chevron_right,
                                            size: 14, color: palette.mutedText),
                                    ],
                                  ),
                                ),
                              );
                            },
                          )
                        else
                          Padding(
                            padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
                            child: GridView.builder(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              itemCount: files.length,
                              gridDelegate:
                                  const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 3,
                                crossAxisSpacing: 3,
                                mainAxisSpacing: 3,
                              ),
                              itemBuilder: (ctx, idx) {
                                final file = files[idx];
                                final isSelected =
                                    _selectedIds.contains(file.id);
                                return GestureDetector(
                                  key: _dragSelect.keyFor(file.id),
                                  onTap: () {
                                    if (_isSelectionMode) {
                                      _toggleSelection(file.id);
                                    } else {
                                      Navigator.of(context).push(
                                        CupertinoPageRoute(
                                          builder: (_) => IOSMediaViewer(
                                            file: file,
                                            hfToken: state.hfToken,
                                            state: state,
                                            playlist: files,
                                            initialIndex: idx,
                                          ),
                                        ),
                                      );
                                    }
                                  },
                                  onLongPress: () {
                                    HapticFeedback.mediumImpact();
                                    setState(() {
                                      _isSelectionMode = true;
                                      _selectedIds.add(file.id);
                                    });
                                  },
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(4),
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        _buildThumb(file, state, palette),
                                        if (_isSelectionMode)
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
                            ),
                          ),
                      ],
                    ),
                  ),
                if (_isSelectionMode && selectedFiles.isNotEmpty)
                  Positioned(
                    left: 16,
                    right: 16,
                    bottom: MediaQuery.of(context).padding.bottom + 18,
                    child: CloudSelectionDock(
                      actions: [
                        CloudSelectionAction(
                          icon: CupertinoIcons.folder_badge_plus,
                          label: 'Folder',
                          onTap: () => _showTransferCollectionSheet(
                            context,
                            state,
                            selectedFiles,
                            palette,
                            accent,
                            toAlbum: false,
                          ),
                        ),
                        if (selectedFiles.any((f) => f.isImage || f.isVideo))
                          CloudSelectionAction(
                            icon: CupertinoIcons.rectangle_stack_badge_plus,
                            label: 'Album',
                            onTap: () => _showTransferCollectionSheet(
                              context,
                              state,
                              selectedFiles,
                              palette,
                              accent,
                              toAlbum: true,
                            ),
                          ),
                        CloudSelectionAction(
                          icon: CupertinoIcons.cloud_download,
                          label: 'Download',
                          onTap: () async {
                            await state.downloadFilesToDevice(
                                selectedFiles, context);
                            if (!mounted) return;
                            setState(() {
                              _selectedIds.clear();
                              _isSelectionMode = false;
                            });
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
                            await state.deleteFiles(selectedFiles,
                                permanent: false);
                            if (!mounted) return;
                            setState(() {
                              _selectedIds.clear();
                              _isSelectionMode = false;
                            });
                          },
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          state,
        ),
      );
    }

    // ── ALL FOLDERS DIRECTORY VIEW ──
    final surfaceColor =
        palette.isDark ? const Color(0xFF141416) : palette.secondarySurface;

    return _withMiniPlayer(
      Scaffold(
        backgroundColor: palette.background,
        body: CustomScrollView(
          physics: const BouncingScrollPhysics(),
          slivers: [
            CloudCollapsingAppBar(
              title: widget.albumMode ? 'Albums' : 'Folders',
              subtitle: widget.albumMode
                  ? '${folders.length} ${folders.length == 1 ? 'album' : 'albums'} \u00B7 Photos & Videos'
                  : '${folders.length} ${folders.length == 1 ? 'folder' : 'folders'} \u00B7 All file types',
              backgroundColor: palette.background,
              titleColor: palette.primaryText,
              subtitleColor: palette.mutedText,
              leadingWidth: 48,
              collapsedRightPadding: 56,
              leading: CupertinoButton(
                padding: EdgeInsets.zero,
                onPressed: () => Navigator.of(context).pop(),
                child: Icon(
                  CupertinoIcons.chevron_back,
                  color: palette.primaryText,
                  size: 24,
                ),
              ),
              actions: [
                CupertinoButton(
                  padding: const EdgeInsets.only(right: 8),
                  onPressed: () => _showCreateFolderDialog(context, state),
                  child: Icon(
                    CupertinoIcons.add,
                    color: palette.primaryText,
                    size: 23,
                  ),
                ),
              ],
            ),
            if (folders.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          widget.albumMode
                              ? CupertinoIcons.rectangle_stack_fill
                              : CupertinoIcons.folder_fill,
                          size: 42,
                          color: palette.mutedText.withValues(alpha: 0.6),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          widget.albumMode ? 'No albums yet' : 'No folders yet',
                          style: TextStyle(
                            color: palette.secondaryText,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          widget.albumMode
                              ? 'Tap + above to create an album for your photos, videos, or series.'
                              : 'Tap + above to create a folder for documents, media, or archives.',
                          textAlign: TextAlign.center,
                          style:
                              TextStyle(color: palette.mutedText, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            else if (!widget.albumMode)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 6, 18, 110),
                sliver: SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (ctx, idx) {
                      final folder = folders[idx];
                      final dt = folder.createdAt.toLocal();
                      final dateStr =
                          '${dt.month.toString().padLeft(2, '0')}/${dt.day.toString().padLeft(2, '0')}/${dt.year}';
                      final countStr =
                          '${folder.itemCount} ${folder.itemCount == 1 ? 'item' : 'items'}';
                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () =>
                            setState(() => _activeFolder = folder.name),
                        onLongPressStart: (details) => _showFolderLongPressMenu(
                          context,
                          details.globalPosition,
                          state,
                          folder,
                          false,
                          palette,
                          accent,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          child: Row(
                            children: [
                              const _GoldenFolderGlyph(width: 44, height: 35),
                              const SizedBox(width: 20),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      folder.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: palette.primaryText,
                                        fontSize: 18,
                                        fontWeight: FontWeight.w400,
                                        letterSpacing: -0.2,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      '$dateStr  |  $countStr',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: palette.mutedText,
                                        fontSize: 13.2,
                                        fontWeight: FontWeight.w400,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Icon(
                                CupertinoIcons.chevron_right,
                                size: 18,
                                color: palette.mutedText.withValues(alpha: 0.72),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                    childCount: folders.length,
                  ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 110),
                sliver: SliverGrid(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    crossAxisSpacing: 14,
                    mainAxisSpacing: 20,
                    childAspectRatio: 0.92,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (ctx, idx) {
                      final folder = folders[idx];
                      final isStudio = widget.albumMode &&
                          state.folderViewMode(folder.name) == 'studio';
                      final coverFile =
                          state.allFiles.cast<CloudFile?>().firstWhere(
                                (f) =>
                                    f != null &&
                                    !f.isVault &&
                                    !f.isDeleted &&
                                    (f.isImage || f.isVideo) &&
                                    (widget.albumMode
                                        ? (f.albumName != null &&
                                            collectionNameKey(f.albumName!) ==
                                                collectionNameKey(folder.name))
                                        : (f.folderName != null &&
                                            collectionNameKey(f.folderName!) ==
                                                collectionNameKey(folder.name))),
                                orElse: () => null,
                              );
                      return GestureDetector(
                        onTap: () =>
                            setState(() => _activeFolder = folder.name),
                        onLongPressStart: (details) => _showFolderLongPressMenu(
                          context,
                          details.globalPosition,
                          state,
                          folder,
                          isStudio,
                          palette,
                          accent,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(16),
                                child: Container(
                                  width: double.infinity,
                                  color: surfaceColor,
                                  child: coverFile != null
                                      ? _buildThumb(coverFile, state, palette)
                                      : const Center(
                                          child: Icon(
                                            CupertinoIcons.folder_fill,
                                            color: Color(0xFF71717A),
                                            size: 38,
                                          ),
                                        ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 9),
                            Text(
                              folder.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: palette.primaryText,
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${folder.itemCount} ${folder.itemCount == 1 ? 'item' : 'items'}${isStudio ? ' · Studio' : ''}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: palette.mutedText,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                    childCount: folders.length,
                  ),
                ),
              ),
          ],
        ),
      ),
      state,
    );
  }
}

/// Clean golden-yellow 2-tone folder icon matching HyperOS / MIUI File Manager.
class _GoldenFolderGlyph extends StatelessWidget {
  final double width;
  final double height;

  const _GoldenFolderGlyph({
    this.width = 44,
    this.height = 35,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: height,
      child: CustomPaint(painter: _GoldenFolderPainter()),
    );
  }
}

class _GoldenFolderPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Back tab (warm amber-gold)
    final backPath = Path()
      ..moveTo(w * 0.08, 0)
      ..lineTo(w * 0.34, 0)
      ..quadraticBezierTo(w * 0.40, 0, w * 0.44, h * 0.10)
      ..lineTo(w * 0.47, h * 0.14)
      ..lineTo(w * 0.92, h * 0.14)
      ..quadraticBezierTo(w, h * 0.14, w, h * 0.24)
      ..lineTo(w, h * 0.88)
      ..quadraticBezierTo(w, h, w * 0.90, h)
      ..lineTo(w * 0.10, h)
      ..quadraticBezierTo(0, h, 0, h * 0.88)
      ..lineTo(0, h * 0.10)
      ..quadraticBezierTo(0, 0, w * 0.08, 0)
      ..close();

    final backPaint = Paint()..color = const Color(0xFFF5AD1B);
    canvas.drawPath(backPath, backPaint);

    // Front flap (bright golden-yellow with subtle top highlight)
    final frontRect = RRect.fromLTRBR(
      0,
      h * 0.20,
      w,
      h,
      Radius.circular(h * 0.14),
    );
    final frontPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color(0xFFFFD84D),
          Color(0xFFFFBE2E),
        ],
      ).createShader(Rect.fromLTWH(0, h * 0.20, w, h * 0.80));
    canvas.drawRRect(frontRect, frontPaint);

    // Subtle crisp top highlight line on front flap
    final linePaint = Paint()
      ..color = const Color(0xFFFFEA8A)
      ..strokeWidth = 1.0;
    canvas.drawLine(
      Offset(w * 0.08, h * 0.22),
      Offset(w * 0.92, h * 0.22),
      linePaint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
