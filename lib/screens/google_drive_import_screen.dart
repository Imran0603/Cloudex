import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:video_player/video_player.dart';
import '../services/cloud_state.dart';
import '../services/google_drive_service.dart';
import '../services/social_media_download_service.dart';
import '../theme/app_theme.dart';

/// Full-screen Google Drive folder and file browser for CloudeX Cloud imports.
/// Replaces the cramped bottom-sheet browser with spacious hierarchy navigation,
/// search filtering, per-type selection pills, and a clear sticky download dock.
class GoogleDriveImportScreen extends StatefulWidget {
  final GoogleDriveBrowseResult initialResult;
  final String? targetFolder;
  final bool isVault;

  const GoogleDriveImportScreen({
    super.key,
    required this.initialResult,
    this.targetFolder,
    this.isVault = false,
  });

  @override
  State<GoogleDriveImportScreen> createState() =>
      _GoogleDriveImportScreenState();
}

class _GoogleDriveImportScreenState extends State<GoogleDriveImportScreen> {
  late GoogleDriveBrowseResult _current;
  final List<GoogleDriveBrowseResult> _stack = [];
  final Set<String> _selectedFolderIds = {};
  final Set<String> _selectedFileIds = {};
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';
  bool _isLoadingFolder = false;
  bool _isQueueing = false;
  String? _errorText;
  late bool _isVault;

  @override
  void initState() {
    super.initState();
    _current = widget.initialResult;
    _isVault = widget.isVault;
    if (!_current.isFolderLink && _current.files.length == 1) {
      _selectedFileIds.add(_current.files.first.id);
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _openSubfolder(GoogleDriveEntry folder) async {
    if (_isLoadingFolder || _isQueueing) return;
    HapticFeedback.selectionClick();
    setState(() {
      _isLoadingFolder = true;
      _errorText = null;
    });
    try {
      final sub = await GoogleDriveService.browseFolderById(
        folder.id,
        sourceUrl: folder.webUrl,
        fallbackTitle: folder.name,
      );
      if (!mounted) return;
      setState(() {
        _stack.add(_current);
        _current = sub;
        _selectedFolderIds.clear();
        _selectedFileIds.clear();
        _searchCtrl.clear();
        _searchQuery = '';
        _isLoadingFolder = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoadingFolder = false;
        _errorText = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  void _navigateToStackIndex(int targetIndex) {
    if (targetIndex < 0 || targetIndex >= _stack.length) return;
    HapticFeedback.selectionClick();
    final target = _stack[targetIndex];
    setState(() {
      _stack.removeRange(targetIndex, _stack.length);
      _current = target;
      _selectedFolderIds.clear();
      _selectedFileIds.clear();
      _searchCtrl.clear();
      _searchQuery = '';
      _errorText = null;
    });
  }

  Future<void> _startDownload(CloudState cloudState) async {
    if (_isQueueing) return;
    final chosenFolders = _current.folders
        .where((f) => _selectedFolderIds.contains(f.id))
        .toList();
    final chosenFiles = _current.files
        .where((f) => _selectedFileIds.contains(f.id))
        .toList();
    if (chosenFolders.isEmpty && chosenFiles.isEmpty) return;

    HapticFeedback.mediumImpact();
    setState(() {
      _isQueueing = true;
      _errorText = null;
    });

    try {
      final expandedFiles = await GoogleDriveService.expandSelectionToFiles(
        selectedFolders: chosenFolders,
        selectedFiles: chosenFiles,
      );
      if (!mounted) return;
      if (expandedFiles.isEmpty) {
        setState(() {
          _isQueueing = false;
          _errorText = 'Folder Google Drive yang dipilih tiada fail untuk dimuat turun.';
        });
        return;
      }

      final byFolder = <String?, List<GoogleDriveEntry>>{};
      for (final entry in expandedFiles) {
        final destFolder = widget.targetFolder ??
            (chosenFolders.isNotEmpty ? entry.parentFolderName : null);
        byFolder.putIfAbsent(destFolder, () => []).add(entry);
      }

      int totalQueued = 0;
      for (final group in byFolder.entries) {
        final destFolder = group.key;
        final items = group.value.map((e) => e.toSocialMediaItem()).toList();
        final pkg = SocialMediaResolvedPackage(
          platform: SocialMediaPlatform.googleDrive,
          source: 'google_drive',
          title: destFolder ?? _current.title,
          author: 'Google Drive',
          thumbnailUrl: '',
          pageUrl: _current.sourceUrl,
          durationSec: 0,
          items: items,
        );
        SocialBackgroundQueueService.instance.enqueueResolvedItems(
          url: _current.sourceUrl,
          package: pkg,
          items: items,
          cloudState: cloudState,
          targetFolder: destFolder,
          isVault: _isVault,
        );
        totalQueued += items.length;
      }

      if (!mounted) return;
      Navigator.of(context).pop(totalQueued);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isQueueing = false;
        _errorText = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  ({IconData icon, Color color, String label}) _fileVisual(
    GoogleDriveEntry entry,
  ) {
    final ext = entry.extension.toLowerCase();
    final mime = entry.mimeType.toLowerCase();
    if (mime.startsWith('video/') ||
        const {'mp4', 'mkv', 'mov', 'webm', 'avi', 'm4v'}.contains(ext)) {
      return (
        icon: CupertinoIcons.play_rectangle_fill,
        color: const Color(0xFF5856D6),
        label: ext.isNotEmpty ? ext.toUpperCase() : 'VIDEO',
      );
    }
    if (mime.startsWith('image/') ||
        const {'jpg', 'jpeg', 'png', 'webp', 'gif', 'heic'}.contains(ext)) {
      return (
        icon: CupertinoIcons.photo_fill,
        color: const Color(0xFF14B8A6),
        label: ext.isNotEmpty ? ext.toUpperCase() : 'PHOTO',
      );
    }
    if (mime.startsWith('audio/') ||
        const {'mp3', 'm4a', 'wav', 'flac', 'aac', 'ogg'}.contains(ext)) {
      return (
        icon: CupertinoIcons.music_note_2,
        color: const Color(0xFFF97316),
        label: ext.isNotEmpty ? ext.toUpperCase() : 'AUDIO',
      );
    }
    if (ext == 'pdf' || mime.contains('pdf')) {
      return (
        icon: CupertinoIcons.doc_richtext,
        color: const Color(0xFFEF4444),
        label: 'PDF',
      );
    }
    if (const {'zip', 'rar', '7z', 'btx'}.contains(ext)) {
      return (
        icon: CupertinoIcons.archivebox_fill,
        color: const Color(0xFF8B5CF6),
        label: ext.toUpperCase(),
      );
    }
    return (
      icon: CupertinoIcons.doc_fill,
      color: const Color(0xFF3B82F6),
      label: ext.isNotEmpty ? ext.toUpperCase() : 'FILE',
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final isDark = palette.isDark;
    final cloudState = Provider.of<CloudState>(context, listen: false);
    final bg = isDark ? const Color(0xFF0A0B0F) : const Color(0xFFF5F6FA);
    final surface = isDark ? const Color(0xFF14161D) : Colors.white;
    final surfaceElevated =
        isDark ? const Color(0xFF1C1F29) : const Color(0xFFEEF1F6);
    final borderCol = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.black.withValues(alpha: 0.08);

    final q = _searchQuery.trim().toLowerCase();
    final visibleFolders = q.isEmpty
        ? _current.folders
        : _current.folders
            .where((f) => f.name.toLowerCase().contains(q))
            .toList();
    final visibleFiles = q.isEmpty
        ? _current.files
        : _current.files
            .where((f) => f.name.toLowerCase().contains(q))
            .toList();

    final allFoldersSelected = _current.folders.isNotEmpty &&
        _selectedFolderIds.length == _current.folders.length;
    final allFilesSelected = _current.files.isNotEmpty &&
        _selectedFileIds.length == _current.files.length;
    final allSelected = _current.totalCount > 0 &&
        (_current.folders.isEmpty || allFoldersSelected) &&
        (_current.files.isEmpty || allFilesSelected);
    final selectedTotal = _selectedFolderIds.length + _selectedFileIds.length;

    return PopScope(
      canPop: _stack.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _stack.isNotEmpty) {
          _navigateToStackIndex(_stack.length - 1);
        }
      },
      child: Scaffold(
        backgroundColor: bg,
        appBar: AppBar(
          backgroundColor: surface,
          elevation: 0,
          scrolledUnderElevation: 0,
          leading: IconButton(
            icon: Icon(
              CupertinoIcons.chevron_back,
              color: palette.primaryText,
              size: 22,
            ),
            onPressed: () {
              if (_stack.isNotEmpty) {
                _navigateToStackIndex(_stack.length - 1);
              } else {
                Navigator.of(context).pop();
              }
            },
          ),
          titleSpacing: 0,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _current.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: palette.primaryText,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                '${_current.folders.length} folder · ${_current.files.length} fail',
                style: TextStyle(
                  color: palette.mutedText,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
          actions: [
            if (_current.totalCount > 0)
              TextButton(
                onPressed: () {
                  HapticFeedback.selectionClick();
                  setState(() {
                    if (allSelected) {
                      _selectedFolderIds.clear();
                      _selectedFileIds.clear();
                    } else {
                      _selectedFolderIds
                        ..clear()
                        ..addAll(_current.folders.map((f) => f.id));
                      _selectedFileIds
                        ..clear()
                        ..addAll(_current.files.map((f) => f.id));
                    }
                  });
                },
                child: Text(
                  allSelected ? 'Batal Semua' : 'Pilih Semua',
                  style: TextStyle(
                    color: palette.primaryAccent,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            const SizedBox(width: 4),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(1),
            child: Divider(height: 1, color: borderCol),
          ),
        ),
        body: Column(
          children: [
            // Breadcrumb Trail (shown when inside a subfolder)
            if (_stack.isNotEmpty)
              Container(
                width: double.infinity,
                color: surface,
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (int i = 0; i < _stack.length; i++) ...[
                        GestureDetector(
                          onTap: () => _navigateToStackIndex(i),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: surfaceElevated,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              _stack[i].title,
                              style: TextStyle(
                                color: palette.secondaryText,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: Icon(
                            CupertinoIcons.chevron_right,
                            size: 12,
                            color: palette.mutedText,
                          ),
                        ),
                      ],
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: palette.primaryAccent.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          _current.title,
                          style: TextStyle(
                            color: palette.primaryAccent,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

            // Search Bar & Quick Filter Pills
            Container(
              color: surface,
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              child: Column(
                children: [
                  if (_current.totalCount > 5) ...[
                    CupertinoSearchTextField(
                      controller: _searchCtrl,
                      placeholder: 'Cari nama folder atau fail...',
                      style: TextStyle(
                        color: palette.primaryText,
                        fontSize: 14,
                      ),
                      backgroundColor: surfaceElevated,
                      borderRadius: BorderRadius.circular(12),
                      onChanged: (v) => setState(() => _searchQuery = v),
                    ),
                    const SizedBox(height: 10),
                  ],
                  Row(
                    children: [
                      if (_current.folders.isNotEmpty)
                        _buildQuickChip(
                          label: allFoldersSelected
                              ? 'Folder (${_current.folders.length}) ✓'
                              : 'Pilih Semua Folder',
                          active: allFoldersSelected,
                          palette: palette,
                          surfaceElevated: surfaceElevated,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() {
                              if (allFoldersSelected) {
                                _selectedFolderIds.clear();
                              } else {
                                _selectedFolderIds
                                  ..clear()
                                  ..addAll(_current.folders.map((f) => f.id));
                              }
                            });
                          },
                        ),
                      if (_current.folders.isNotEmpty &&
                          _current.files.isNotEmpty)
                        const SizedBox(width: 8),
                      if (_current.files.isNotEmpty)
                        _buildQuickChip(
                          label: allFilesSelected
                              ? 'Fail (${_current.files.length}) ✓'
                              : 'Pilih Semua Fail',
                          active: allFilesSelected,
                          palette: palette,
                          surfaceElevated: surfaceElevated,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() {
                              if (allFilesSelected) {
                                _selectedFileIds.clear();
                              } else {
                                _selectedFileIds
                                  ..clear()
                                  ..addAll(_current.files.map((f) => f.id));
                              }
                            });
                          },
                        ),
                      const Spacer(),
                      GestureDetector(
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() => _isVault = !_isVault);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: _isVault
                                ? const Color(0xFFF59E0B).withValues(alpha: 0.16)
                                : surfaceElevated,
                            borderRadius: BorderRadius.circular(9),
                            border: Border.all(
                              color: _isVault
                                  ? const Color(0xFFF59E0B)
                                      .withValues(alpha: 0.5)
                                  : borderCol,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _isVault
                                    ? CupertinoIcons.lock_fill
                                    : CupertinoIcons.cloud_fill,
                                size: 13,
                                color: _isVault
                                    ? const Color(0xFFF59E0B)
                                    : palette.secondaryText,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                _isVault ? 'Vault' : 'Cloud',
                                style: TextStyle(
                                  color: _isVault
                                      ? const Color(0xFFF59E0B)
                                      : palette.secondaryText,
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
                ],
              ),
            ),
            Divider(height: 1, color: borderCol),

            if (_errorText != null)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF2C1417)
                      : const Color(0xFFFEE2E2),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isDark
                        ? const Color(0xFF7F1D1D)
                        : const Color(0xFFFCA5A5),
                  ),
                ),
                child: Text(
                  _errorText!,
                  style: TextStyle(
                    color: isDark
                        ? const Color(0xFFFCA5A5)
                        : const Color(0xFF991B1B),
                    fontSize: 12.5,
                  ),
                ),
              ),

            // Main Spacious Content List
            Expanded(
              child: _isLoadingFolder
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const CupertinoActivityIndicator(radius: 14),
                          const SizedBox(height: 12),
                          Text(
                            'Membuka folder Google Drive...',
                            style: TextStyle(
                              color: palette.secondaryText,
                              fontSize: 13.5,
                            ),
                          ),
                        ],
                      ),
                    )
                  : (visibleFolders.isEmpty && visibleFiles.isEmpty)
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(32),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  CupertinoIcons.folder_open,
                                  size: 44,
                                  color: palette.mutedText,
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  q.isNotEmpty
                                      ? 'Tiada padanan untuk "$q"'
                                      : 'Folder ini kosong',
                                  style: TextStyle(
                                    color: palette.primaryText,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      : ListView(
                          physics: const BouncingScrollPhysics(),
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                          children: [
                            if (visibleFolders.isNotEmpty) ...[
                              Padding(
                                padding: const EdgeInsets.only(
                                  left: 2,
                                  bottom: 8,
                                ),
                                child: Text(
                                  'FOLDER (${visibleFolders.length})',
                                  style: TextStyle(
                                    color: palette.mutedText,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.6,
                                  ),
                                ),
                              ),
                              Container(
                                decoration: BoxDecoration(
                                  color: surface,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(color: borderCol),
                                ),
                                child: Column(
                                  children: [
                                    for (int i = 0;
                                        i < visibleFolders.length;
                                        i++) ...[
                                      _buildFolderRow(
                                        visibleFolders[i],
                                        selected: _selectedFolderIds
                                            .contains(visibleFolders[i].id),
                                        palette: palette,
                                      ),
                                      if (i + 1 < visibleFolders.length)
                                        Divider(
                                          height: 1,
                                          indent: 62,
                                          color: borderCol,
                                        ),
                                    ],
                                  ],
                                ),
                              ),
                              const SizedBox(height: 18),
                            ],
                            if (visibleFiles.isNotEmpty) ...[
                              Padding(
                                padding: const EdgeInsets.only(
                                  left: 2,
                                  bottom: 8,
                                ),
                                child: Text(
                                  'FAIL (${visibleFiles.length})',
                                  style: TextStyle(
                                    color: palette.mutedText,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.6,
                                  ),
                                ),
                              ),
                              Container(
                                decoration: BoxDecoration(
                                  color: surface,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(color: borderCol),
                                ),
                                child: Column(
                                  children: [
                                    for (int i = 0;
                                        i < visibleFiles.length;
                                        i++) ...[
                                      _buildFileRow(
                                        visibleFiles[i],
                                        selected: _selectedFileIds
                                            .contains(visibleFiles[i].id),
                                        palette: palette,
                                      ),
                                      if (i + 1 < visibleFiles.length)
                                        Divider(
                                          height: 1,
                                          indent: 62,
                                          color: borderCol,
                                        ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
            ),

            // Sticky Bottom Download Action Dock
            Container(
              padding: EdgeInsets.fromLTRB(
                16,
                12,
                16,
                MediaQuery.paddingOf(context).bottom + 14,
              ),
              decoration: BoxDecoration(
                color: surface,
                border: Border(top: BorderSide(color: borderCol)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          selectedTotal == 0
                              ? 'Pilih folder atau fail'
                              : '$selectedTotal item dipilih',
                          style: TextStyle(
                            color: palette.primaryText,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          _isVault
                              ? 'Simpan ke Private Vault'
                              : (widget.targetFolder != null
                                  ? 'Simpan ke ${widget.targetFolder}'
                                  : 'Simpan ke CloudeX Cloud'),
                          style: TextStyle(
                            color: palette.mutedText,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: palette.primaryAccent,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(156, 48),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: (selectedTotal == 0 || _isQueueing)
                        ? null
                        : () => _startDownload(cloudState),
                    icon: _isQueueing
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(CupertinoIcons.cloud_download_fill, size: 18),
                    label: Text(
                      _isQueueing ? 'Menyediakan...' : 'Muat Turun',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickChip({
    required String label,
    required bool active,
    required AppPalette palette,
    required Color surfaceElevated,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: active
              ? palette.primaryAccent.withValues(alpha: 0.16)
              : surfaceElevated,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? palette.primaryAccent : palette.secondaryText,
            fontSize: 12.2,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  Widget _buildFolderRow(
    GoogleDriveEntry folder, {
    required bool selected,
    required AppPalette palette,
  }) {
    return InkWell(
      onTap: () => _openSubfolder(folder),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        child: Row(
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                HapticFeedback.selectionClick();
                setState(() {
                  if (selected) {
                    _selectedFolderIds.remove(folder.id);
                  } else {
                    _selectedFolderIds.add(folder.id);
                  }
                });
              },
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Icon(
                  selected
                      ? CupertinoIcons.checkmark_circle_fill
                      : CupertinoIcons.circle,
                  size: 22,
                  color: selected ? palette.primaryAccent : palette.mutedText,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: const Color(0xFFF5B82E).withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(
                CupertinoIcons.folder_fill,
                color: Color(0xFFF5B82E),
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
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
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Ketik untuk buka folder',
                    style: TextStyle(
                      color: palette.mutedText,
                      fontSize: 11.8,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              CupertinoIcons.chevron_forward,
              size: 16,
              color: palette.mutedText,
            ),
          ],
        ),
      ),
    );
  }

  void _toggleFileSelection(GoogleDriveEntry file) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_selectedFileIds.contains(file.id)) {
        _selectedFileIds.remove(file.id);
      } else {
        _selectedFileIds.add(file.id);
      }
    });
  }

  Future<void> _openFilePreview(GoogleDriveEntry file) async {
    HapticFeedback.selectionClick();
    final isCurrentlySelected = _selectedFileIds.contains(file.id);
    final updatedSelected = await Navigator.of(context).push<bool>(
      CupertinoPageRoute(
        builder: (_) => _GoogleDriveFilePreviewScreen(
          file: file,
          initialSelected: isCurrentlySelected,
        ),
      ),
    );
    if (!mounted || updatedSelected == null) return;
    setState(() {
      if (updatedSelected) {
        _selectedFileIds.add(file.id);
      } else {
        _selectedFileIds.remove(file.id);
      }
    });
  }

  Widget _buildFileRow(
    GoogleDriveEntry file, {
    required bool selected,
    required AppPalette palette,
  }) {
    final vis = _fileVisual(file);
    return InkWell(
      onTap: () => _openFilePreview(file),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        child: Row(
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _toggleFileSelection(file),
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Icon(
                  selected
                      ? CupertinoIcons.checkmark_circle_fill
                      : CupertinoIcons.circle,
                  size: 22,
                  color: selected ? palette.primaryAccent : palette.mutedText,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: vis.color.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(vis.icon, color: vis.color, size: 19),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    file.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: palette.primaryText,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      height: 1.25,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    file.extension.isNotEmpty
                        ? '${vis.label} · ${file.extension.toUpperCase()} · Ketik untuk pratonton'
                        : '${vis.label} · Ketik untuk pratonton',
                    style: TextStyle(
                      color: palette.mutedText,
                      fontSize: 11.8,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Icon(
              CupertinoIcons.eye,
              size: 17,
              color: palette.mutedText,
            ),
          ],
        ),
      ),
    );
  }
}

class _GoogleDriveFilePreviewScreen extends StatefulWidget {
  final GoogleDriveEntry file;
  final bool initialSelected;

  const _GoogleDriveFilePreviewScreen({
    required this.file,
    required this.initialSelected,
  });

  @override
  State<_GoogleDriveFilePreviewScreen> createState() =>
      _GoogleDriveFilePreviewScreenState();
}

class _GoogleDriveFilePreviewScreenState
    extends State<_GoogleDriveFilePreviewScreen> {
  late bool _selected;
  VideoPlayerController? _videoCtrl;
  bool _videoInitializing = false;
  bool _videoFailed = false;

  String get _thumbnailUrl =>
      'https://drive.google.com/thumbnail?id=${widget.file.id}&sz=w1600';

  String get _drivePreviewWebUrl =>
      'https://drive.google.com/file/d/${widget.file.id}/preview';

  @override
  void initState() {
    super.initState();
    _selected = widget.initialSelected;
    if (widget.file.itemKind == SocialMediaItemKind.video) {
      _initVideoPreview();
    }
  }

  Future<void> _initVideoPreview() async {
    setState(() {
      _videoInitializing = true;
      _videoFailed = false;
    });
    try {
      final directUrl = widget.file.downloadUrl.isNotEmpty
          ? widget.file.downloadUrl
          : GoogleDriveService.buildDirectDownloadUrl(widget.file.id);
      if (!mounted) return;
      final ctrl = VideoPlayerController.networkUrl(Uri.parse(directUrl));
      await ctrl.initialize();
      if (!mounted) {
        await ctrl.dispose();
        return;
      }
      ctrl.setLooping(true);
      await ctrl.play();
      setState(() {
        _videoCtrl = ctrl;
        _videoInitializing = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _videoInitializing = false;
        _videoFailed = true;
      });
    }
  }

  @override
  void dispose() {
    _videoCtrl?.dispose();
    super.dispose();
  }

  void _toggleSelected() {
    HapticFeedback.selectionClick();
    setState(() => _selected = !_selected);
  }

  static const MethodChannel _externalChannel =
      MethodChannel('com.bytex.cloudex/telegram_web');

  Future<void> _openExternalPreview() async {
    try {
      await _externalChannel.invokeMethod('openExternalUrl', {
        'url': _drivePreviewWebUrl,
      });
    } catch (_) {}
  }

  String _formatDuration(Duration d) {
    final mins = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final secs = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    if (d.inHours > 0) return '${d.inHours}:$mins:$secs';
    return '$mins:$secs';
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final isDark = palette.isDark;
    final kind = widget.file.itemKind;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          Navigator.of(context).pop(_selected);
        }
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: const Color(0xFF101114),
          foregroundColor: Colors.white,
          elevation: 0,
          leading: IconButton(
            icon: const Icon(CupertinoIcons.back),
            onPressed: () => Navigator.of(context).pop(_selected),
          ),
          title: Text(
            widget.file.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  backgroundColor: _selected
                      ? palette.primaryAccent
                      : const Color(0xFF23262F),
                  foregroundColor: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                ),
                onPressed: _toggleSelected,
                icon: Icon(
                  _selected
                      ? CupertinoIcons.checkmark_circle_fill
                      : CupertinoIcons.circle,
                  size: 16,
                ),
                label: Text(
                  _selected ? 'Dipilih' : 'Pilih',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
        body: Column(
          children: [
            Expanded(
              child: Center(
                child: _buildPreviewBody(kind, palette, isDark),
              ),
            ),
            SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                decoration: const BoxDecoration(
                  color: Color(0xFF101114),
                  border: Border(
                    top: BorderSide(color: Color(0xFF262A34)),
                  ),
                ),
                child: Row(
                  children: [
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Color(0xFF3A3E4A)),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: _openExternalPreview,
                      icon: const Icon(CupertinoIcons.arrow_up_right_square,
                          size: 16),
                      label: const Text(
                        'Drive',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: _selected
                              ? const Color(0xFF22C55E)
                              : palette.primaryAccent,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: _toggleSelected,
                        icon: Icon(
                          _selected
                              ? CupertinoIcons.checkmark_circle_fill
                              : CupertinoIcons.plus_circle_fill,
                          size: 18,
                        ),
                        label: Text(
                          _selected
                              ? 'Dipilih untuk Muat Turun'
                              : 'Pilih Fail Ini',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPreviewBody(
    SocialMediaItemKind kind,
    AppPalette palette,
    bool isDark,
  ) {
    if (kind == SocialMediaItemKind.image) {
      return InteractiveViewer(
        minScale: 0.8,
        maxScale: 4.5,
        child: Image.network(
          _thumbnailUrl,
          fit: BoxFit.contain,
          loadingBuilder: (context, child, progress) {
            if (progress == null) return child;
            return const CupertinoActivityIndicator(
              color: Colors.white,
              radius: 14,
            );
          },
          errorBuilder: (_, __, ___) => Image.network(
            widget.file.downloadUrl,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => _buildFallbackPreviewCard(),
          ),
        ),
      );
    }

    if (kind == SocialMediaItemKind.video) {
      if (_videoInitializing) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Image.network(
                _thumbnailUrl,
                height: 200,
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
              ),
            ),
            const SizedBox(height: 16),
            const CupertinoActivityIndicator(color: Colors.white, radius: 13),
            const SizedBox(height: 10),
            const Text(
              'Memuatkan pratonton video...',
              style: TextStyle(color: Color(0xFF9CA3AF), fontSize: 13),
            ),
          ],
        );
      }

      if (_videoCtrl != null && _videoCtrl!.value.isInitialized) {
        final ctrl = _videoCtrl!;
        return ValueListenableBuilder<VideoPlayerValue>(
          valueListenable: ctrl,
          builder: (context, val, _) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: GestureDetector(
                    onTap: () {
                      if (val.isPlaying) {
                        ctrl.pause();
                      } else {
                        ctrl.play();
                      }
                    },
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        AspectRatio(
                          aspectRatio: val.aspectRatio > 0
                              ? val.aspectRatio
                              : 16 / 9,
                          child: VideoPlayer(ctrl),
                        ),
                        if (!val.isPlaying)
                          Container(
                            width: 58,
                            height: 58,
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.6),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              CupertinoIcons.play_fill,
                              color: Colors.white,
                              size: 28,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Row(
                    children: [
                      Text(
                        _formatDuration(val.position),
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 11.5,
                        ),
                      ),
                      Expanded(
                        child: Slider(
                          value: val.duration.inMilliseconds > 0
                              ? (val.position.inMilliseconds /
                                      val.duration.inMilliseconds)
                                  .clamp(0.0, 1.0)
                              : 0.0,
                          onChanged: (v) {
                            final ms =
                                (v * val.duration.inMilliseconds).round();
                            ctrl.seekTo(Duration(milliseconds: ms));
                          },
                        ),
                      ),
                      Text(
                        _formatDuration(val.duration),
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        );
      }

      return _buildFallbackPreviewCard(
        subtitle: _videoFailed
            ? 'Fail video ini besar atau perlukan pratonton Drive. Tekan butang Drive di bawah untuk tonton penuh.'
            : null,
      );
    }

    // Documents / PDF / Audio / Other: render Drive high-res page preview if available
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Image.network(
              _thumbnailUrl,
              fit: BoxFit.contain,
              errorBuilder: (_, __, ___) => _buildFallbackPreviewCard(),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            widget.file.name,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (widget.file.extension.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Format: ${widget.file.extension.toUpperCase()}',
              style: const TextStyle(
                color: Color(0xFF9CA3AF),
                fontSize: 12.5,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFallbackPreviewCard({String? subtitle}) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              color: const Color(0xFF1F222A),
              borderRadius: BorderRadius.circular(18),
            ),
            child: const Icon(
              CupertinoIcons.doc_fill,
              color: Colors.white70,
              size: 34,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            widget.file.name,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            subtitle ??
                'Tekan butang Drive di bawah untuk buka pratonton penuh sebelum memilih fail ini.',
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Color(0xFF9CA3AF),
              fontSize: 12.5,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}
