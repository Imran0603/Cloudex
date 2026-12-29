import 'dart:io';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:file_picker/file_picker.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import '../models/cloud_file.dart';
import '../services/bytex_audio_playback_service.dart';
import '../services/cloudex_office_engine.dart';
import '../services/external_file_opener.dart';
import '../services/local_storage_service.dart';
import 'cloudex_office_screen.dart';
import '../theme/app_theme.dart';
import '../services/cloud_state.dart';
import '../services/appearance_service.dart';
import '../widgets/ios_media_viewer.dart';
import '../widgets/video_thumbnail_widget.dart';
import 'gallery_screen.dart';
import 'cloud_folders_screen.dart';
import 'docs_space_screen.dart';
import 'music_studio_screen.dart';
import 'private_vault_screen.dart';
import 'storage_manager_screen.dart';
import 'trash_screen.dart';
import 'learning_hub_screen.dart';
import 'friends_sharing_screen.dart';
import '../widgets/ai_smart_name_dialog.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/profile_avatar_button.dart';
import '../widgets/ffmpeg_resolution_sheet.dart';

/// Redesigned CloudeX Library Screen matching Pages 5 & 6
/// Original iOS Files / Apple design faithfully restored with all live features connected.
class LibraryScreen extends StatelessWidget {
  const LibraryScreen({super.key});

  Future<void> _pickAndUpload(BuildContext context) async {
    final state = Provider.of<CloudState>(context, listen: false);
    try {
      final res = await FilePicker.platform
          .pickFiles(type: FileType.any, allowMultiple: true);
      if (res != null) {
        final valid = res.files.where((f) => f.path != null).toList();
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

  @override
  Widget build(BuildContext context) {
    final state = Provider.of<CloudState>(context);
    final audioFiles = state.rootAudioFiles;
    final visibleVideoCount = state.rootVideoFiles.length;
    final archives = state.rootArchiveFiles;
    final apks = state.rootApkFiles;
    final favorites = state.publicFavoriteFiles;
    final allFolders = state.galleryFolders(isVault: false);
    final palette = AppPalette.of(context);
    final accent = context.watch<AppearanceService>().accentColor;

    return Scaffold(
      backgroundColor: palette.background,
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          CloudCollapsingAppBar(
            title: 'Library',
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
                child: ProfileAvatarButton(padding: EdgeInsets.zero),
              ),
            ),
            actions: [
              // Search (Fluid Liquid Glass)
              LiquidGlassCircleButton(
                icon: CupertinoIcons.search,
                size: 38,
                iconSize: 18,
                onTap: () => Navigator.of(context).push(
                  CupertinoPageRoute(
                    builder: (_) =>
                        const DocsSpaceScreen(initialCategory: 'all'),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              // Plus (Fluid Liquid Glass)
              LiquidGlassCircleButton(
                icon: CupertinoIcons.add,
                size: 38,
                iconSize: 20,
                onTap: () => _pickAndUpload(context),
              ),
              const SizedBox(width: 16),
            ],
          ),

          // ── SECTION HEADER: LOCATIONS & COLLECTIONS ──
          SliverToBoxAdapter(
            child: AdaptiveContentFrame(
              maxWidth: 1080,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  AdaptiveLayout.isTablet(context) ? 24 : 20,
                  16,
                  AdaptiveLayout.isTablet(context) ? 24 : 20,
                  8,
                ),
                child: Text(
                  'LOCATIONS & COLLECTIONS',
                  style: TextStyle(
                    color: palette.secondaryText,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.6,
                  ),
                ),
              ),
            ),
          ),

          // ── LIST ITEMS (2-column grid on tablets, single vertical list on phones) ──
          SliverToBoxAdapter(
            child: AdaptiveContentFrame(
              maxWidth: 1080,
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: AdaptiveLayout.isTablet(context) ? 24 : 16,
                ),
                child: Builder(
                  builder: (context) {
                    final rows = [
                      _buildLibraryRow(
                        palette: palette,
                        icon: CupertinoIcons.folder_fill,
                        iconColor: const Color(0xFF38BDF8),
                        title: 'Folders',
                        countText:
                            '${allFolders.length} ${allFolders.length == 1 ? 'folder' : 'folders'}',
                        onTap: () => Navigator.of(context).push(
                          CupertinoPageRoute(
                            builder: (_) =>
                                const CloudFoldersScreen(albumMode: false),
                          ),
                        ),
                      ),
                      _buildLibraryRow(
                        palette: palette,
                        icon: CupertinoIcons.rectangle_stack_fill,
                        iconColor: const Color(0xFFEC4899),
                        title: 'Albums',
                        countText: () {
                          final c = state.mediaAlbums(isVault: false).length;
                          return '$c ${c == 1 ? 'album' : 'albums'}';
                        }(),
                        onTap: () => Navigator.of(context).push(
                          CupertinoPageRoute(
                            builder: (_) =>
                                const CloudFoldersScreen(albumMode: true),
                          ),
                        ),
                      ),
                      _buildLibraryRow(
                        palette: palette,
                        icon: CupertinoIcons.photo_fill,
                        iconColor: const Color(0xFF10B981),
                        title: 'Photos',
                        countText:
                            '${state.photosCount} ${state.photosCount == 1 ? 'item' : 'items'}',
                        onTap: () => Navigator.of(context).push(
                          CupertinoPageRoute(
                            builder: (_) =>
                                const LibraryCollectionScreen(mode: 'photos'),
                          ),
                        ),
                      ),
                      _buildLibraryRow(
                        palette: palette,
                        icon: CupertinoIcons.videocam_fill,
                        iconColor: const Color(0xFF3B82F6),
                        title: 'Videos',
                        countText:
                            '$visibleVideoCount ${visibleVideoCount == 1 ? 'item' : 'items'}',
                        onTap: () => Navigator.of(context).push(
                          CupertinoPageRoute(
                            builder: (_) =>
                                const LibraryCollectionScreen(mode: 'videos'),
                          ),
                        ),
                      ),
                      _buildLibraryRow(
                        palette: palette,
                        icon: CupertinoIcons.music_note_2,
                        iconColor: const Color(0xFFEC4899),
                        title: 'Audio',
                        countText:
                            '${audioFiles.length} ${audioFiles.length == 1 ? 'item' : 'items'}',
                        onTap: () => Navigator.of(context).push(
                          CupertinoPageRoute(
                            builder: (_) =>
                                const MusicStudioScreen(initialTab: 2),
                          ),
                        ),
                      ),
                      _buildLibraryRow(
                        palette: palette,
                        icon: CupertinoIcons.doc_text_fill,
                        iconColor: const Color(0xFF8B5CF6),
                        title: 'Documents',
                        countText:
                            '${state.docsCount} ${state.docsCount == 1 ? 'item' : 'items'}',
                        onTap: () => Navigator.of(context).push(
                          CupertinoPageRoute(
                            builder: (_) =>
                                const DocsSpaceScreen(initialCategory: 'all'),
                          ),
                        ),
                      ),
                      _buildLibraryRow(
                        palette: palette,
                        icon: CupertinoIcons.archivebox_fill,
                        iconColor: const Color(0xFF06B6D4),
                        title: 'Archives',
                        countText:
                            '${archives.length} ${archives.length == 1 ? 'item' : 'items'}',
                        onTap: () => Navigator.of(context).push(
                          CupertinoPageRoute(
                            builder: (_) => const DocsSpaceScreen(
                                initialCategory: 'archives'),
                          ),
                        ),
                      ),
                      _buildLibraryRow(
                        palette: palette,
                        icon: CupertinoIcons.cube_box_fill,
                        iconColor: const Color(0xFFF59E0B),
                        title: 'APK Packages',
                        countText:
                            '${apks.length} ${apks.length == 1 ? 'item' : 'items'}',
                        onTap: () => Navigator.of(context).push(
                          CupertinoPageRoute(
                            builder: (_) =>
                                const DocsSpaceScreen(initialCategory: 'apk'),
                          ),
                        ),
                      ),
                      _buildLibraryRow(
                        palette: palette,
                        icon: CupertinoIcons.heart_fill,
                        iconColor: const Color(0xFFF43F5E),
                        title: 'Favorites',
                        countText:
                            '${favorites.length} ${favorites.length == 1 ? 'item' : 'items'}',
                        onTap: () => Navigator.of(context).push(
                          CupertinoPageRoute(
                            builder: (_) => const LibraryCollectionScreen(
                                mode: 'favorites'),
                          ),
                        ),
                      ),
                      _buildLibraryRow(
                        palette: palette,
                        icon: CupertinoIcons.trash_fill,
                        iconColor: const Color(0xFFEF4444),
                        title: 'Recently Deleted',
                        countText:
                            '${state.trashFiles.length} ${state.trashFiles.length == 1 ? 'item' : 'items'}',
                        onTap: () => Navigator.of(context).push(
                          CupertinoPageRoute(
                            builder: (_) => const TrashScreen(),
                          ),
                        ),
                      ),
                      _buildLibraryRow(
                        palette: palette,
                        icon: CupertinoIcons.lock_shield_fill,
                        iconColor: const Color(0xFF64748B),
                        title: 'Private Vault',
                        countText: state.isVaultUnlocked
                            ? '${state.vaultCount} items'
                            : '',
                        onTap: () => Navigator.of(context).push(
                          CupertinoPageRoute(
                            builder: (_) => const PrivateVaultScreen(),
                          ),
                        ),
                      ),
                      ListenableBuilder(
                        listenable: LocalStorageService.instance,
                        builder: (context, _) {
                          final knownNames = state.allFiles
                              .map((f) => f.filename.toLowerCase())
                              .toSet();
                          return FutureBuilder<List<LocalDownloadItem>>(
                            future: LocalStorageService.instance.getDownloads(
                              knownCloudFileNames: knownNames,
                            ),
                            builder: (context, snap) {
                              final items = snap.data;
                              final label = items == null
                                  ? 'On this device'
                                  : (items.isEmpty
                                      ? '0 items'
                                      : '${items.length} ${items.length == 1 ? 'file' : 'files'}');
                              return _buildLibraryRow(
                                palette: palette,
                                icon: CupertinoIcons.arrow_down_circle_fill,
                                iconColor: const Color(0xFF14B8A6),
                                title: 'Downloads',
                                countText: label,
                                onTap: () => Navigator.of(context).push(
                                  CupertinoPageRoute(
                                    builder: (_) =>
                                        const CloudDownloadsScreen(),
                                  ),
                                ),
                              );
                            },
                          );
                        },
                      ),
                      _buildLibraryRow(
                        palette: palette,
                        icon: CupertinoIcons.book_fill,
                        iconColor: const Color(0xFFEAB308),
                        title: 'CloudeX Learn',
                        countText: 'Courses & Quizzes',
                        onTap: () => Navigator.of(context).push(
                          CupertinoPageRoute(
                            builder: (_) => const LearningHubScreen(),
                          ),
                        ),
                      ),
                      _buildLibraryRow(
                        palette: palette,
                        icon: CupertinoIcons.chat_bubble_2_fill,
                        iconColor: const Color(0xFF6366F1),
                        title: 'CloudeX Chat',
                        countText: 'Encrypted Chat',
                        onTap: () => Navigator.of(context).push(
                          CupertinoPageRoute(
                            builder: (_) => const FriendsSharingScreen(),
                          ),
                        ),
                      ),
                    ];

                    if (!AdaptiveLayout.isTablet(context)) {
                      return Column(children: rows);
                    }

                    final List<Widget> paired = [];
                    for (int i = 0; i < rows.length; i += 2) {
                      paired.add(
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Row(
                            children: [
                              Expanded(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 14, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: palette.primarySurface,
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(color: palette.border),
                                  ),
                                  child: rows[i],
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: i + 1 < rows.length
                                    ? Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 14, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: palette.primarySurface,
                                          borderRadius:
                                              BorderRadius.circular(14),
                                          border:
                                              Border.all(color: palette.border),
                                        ),
                                        child: rows[i + 1],
                                      )
                                    : const SizedBox.shrink(),
                              ),
                            ],
                          ),
                        ),
                      );
                    }
                    return Column(children: paired);
                  },
                ),
              ),
            ),
          ),

          // Bottom padding for floating navigation bar (phones only)
          SliverToBoxAdapter(
            child: SizedBox(
              height: AdaptiveLayout.useSidebarRail(context) ? 28 : 110,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLibraryRow({
    required AppPalette palette,
    required IconData icon,
    required Color iconColor,
    required String title,
    required String countText,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      splashColor: Colors.transparent,
      highlightColor: palette.primaryText.withValues(alpha: 0.05),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
        child: Row(
          children: [
            Icon(icon, color: iconColor, size: 24),
            const SizedBox(width: 18),
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  color: palette.primaryText,
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            if (countText.isNotEmpty)
              Text(
                countText,
                style: TextStyle(
                  color: palette.secondaryText,
                  fontSize: 14,
                ),
              ),
            const SizedBox(width: 8),
            Icon(
              CupertinoIcons.chevron_forward,
              color: palette.mutedText,
              size: 16,
            ),
          ],
        ),
      ),
    );
  }
}

/// Dedicated Downloads Manager Screen:
/// - Shows real files downloaded from CloudeX Cloud to this phone (LocalStorageService)
/// - Displays local download storage overview & breakdown bar
/// - Allows filtering by type and removing local copies without deleting from Cloud
class CloudDownloadsScreen extends StatefulWidget {
  const CloudDownloadsScreen({super.key});

  @override
  State<CloudDownloadsScreen> createState() => _CloudDownloadsScreenState();
}

class _CloudDownloadsScreenState extends State<CloudDownloadsScreen> {
  List<LocalDownloadItem> _items = [];
  bool _isLoading = true;
  String _filter = 'all'; // all | video | image | audio | doc

  @override
  void initState() {
    super.initState();
    LocalStorageService.instance.addListener(_loadDownloads);
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadDownloads());
  }

  @override
  void dispose() {
    LocalStorageService.instance.removeListener(_loadDownloads);
    super.dispose();
  }

  Future<void> _loadDownloads() async {
    if (!mounted) return;
    setState(() => _isLoading = true);
    Set<String>? knownNames;
    try {
      final state = Provider.of<CloudState>(context, listen: false);
      knownNames =
          state.allFiles.map((f) => f.filename.toLowerCase()).toSet();
    } catch (_) {}
    final list = await LocalStorageService.instance.getDownloads(
      knownCloudFileNames: knownNames,
    );
    if (!mounted) return;
    setState(() {
      _items = list;
      _isLoading = false;
    });
  }

  Future<void> _openLocalDownload(LocalDownloadItem item) async {
    final file = File(item.filePath);
    if (!kIsWeb && !file.existsSync()) {
      await _loadDownloads();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('"${item.fileName}" is no longer on device.')),
      );
      return;
    }

    final kind = _kindOf(item);
    final ext = item.extension;
    final state = Provider.of<CloudState>(context, listen: false);

    if (kind == 'video' || kind == 'image') {
      final fileUri = Uri.file(item.filePath).toString();
      final localCloudFile = CloudFile(
        id: item.id,
        filename: item.fileName,
        path: item.filePath,
        size: item.fileSize,
        mimeType: item.mimeType.isNotEmpty
            ? item.mimeType
            : LocalStorageService.inferMimeType(item.fileName),
        extension: ext,
        downloadUrl: fileUri,
        thumbnailUrl: kind == 'image' ? fileUri : null,
        createdAt: item.downloadedAt,
        modifiedAt: item.downloadedAt,
      );
      await Navigator.of(context).push(
        CupertinoPageRoute(
          builder: (_) => IOSMediaViewer(
            file: localCloudFile,
            hfToken: state.hfToken,
            state: state,
            playlist: [localCloudFile],
            initialIndex: 0,
          ),
        ),
      );
      return;
    }

    if (kind == 'audio') {
      await BytexAudioPlaybackService.instance.playDirectStream(
        id: item.id,
        streamUrl: item.filePath,
        title: item.fileName,
        artist: 'Downloaded on Device',
        album: 'Downloads',
        artworkUrl: '',
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Playing "${item.fileName}" from device.')),
      );
      return;
    }

    if (CloudeXOfficeEngine.isSupportedExtension(ext)) {
      await Navigator.of(context).push(
        CupertinoPageRoute(
          builder: (_) => CloudeXOfficeScreen(
            localFile: file,
            displayName: item.fileName,
            extension: ext,
            cloudState: state,
            onOpenExternal: () => ExternalFileOpener.openLocalFileExternal(
              file,
              item.fileName,
              ext,
            ),
          ),
        ),
      );
      return;
    }

    await ExternalFileOpener.openLocalFileExternal(file, item.fileName, ext);
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  String _kindOf(LocalDownloadItem item) {
    final m = item.mimeType.toLowerCase();
    final ext = item.fileName.contains('.')
        ? item.fileName.split('.').last.toLowerCase()
        : '';
    if (m.startsWith('video/') || ['mp4', 'mov', 'mkv', 'webm'].contains(ext)) {
      return 'video';
    }
    if (m.startsWith('image/') ||
        ['jpg', 'jpeg', 'png', 'webp', 'heic', 'gif'].contains(ext)) {
      return 'image';
    }
    if (m.startsWith('audio/') ||
        ['mp3', 'wav', 'flac', 'm4a', 'aac', 'ogg'].contains(ext)) {
      return 'audio';
    }
    return 'doc';
  }

  Widget _solidTypeIcon(LocalDownloadItem item) {
    final kind = _kindOf(item);
    Color bg;
    IconData icon;
    switch (kind) {
      case 'video':
        bg = const Color(0xFF2563EB);
        icon = CupertinoIcons.play_fill;
        break;
      case 'image':
        bg = const Color(0xFF16A34A);
        icon = CupertinoIcons.photo_fill;
        break;
      case 'audio':
        bg = const Color(0xFFE11D48);
        icon = CupertinoIcons.music_note_2;
        break;
      default:
        bg = const Color(0xFF3F3F46);
        icon = CupertinoIcons.doc_text_fill;
    }
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(9),
      ),
      child: Icon(icon, color: Colors.white, size: 17),
    );
  }

  Future<void> _removeLocalCopy(LocalDownloadItem item) async {
    await LocalStorageService.instance.deleteFromDevice(item.filePath);
    await _loadDownloads();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Removed "${item.fileName}" from phone storage.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final isDark = palette.isDark;
    final bg = isDark ? const Color(0xFF0A0A0C) : palette.background;
    final chipBg = isDark ? const Color(0xFF1A1A1E) : palette.secondarySurface;
    final dividerColor =
        isDark ? Colors.white.withValues(alpha: 0.06) : palette.border;

    int totalBytes = 0;
    int videoBytes = 0;
    int imageBytes = 0;
    int audioBytes = 0;
    int docBytes = 0;

    for (final it in _items) {
      totalBytes += it.fileSize;
      switch (_kindOf(it)) {
        case 'video':
          videoBytes += it.fileSize;
          break;
        case 'image':
          imageBytes += it.fileSize;
          break;
        case 'audio':
          audioBytes += it.fileSize;
          break;
        default:
          docBytes += it.fileSize;
      }
    }

    final filtered = _filter == 'all'
        ? _items
        : _items.where((it) => _kindOf(it) == _filter).toList();

    return Scaffold(
      backgroundColor: bg,
      appBar: CupertinoNavigationBar(
        backgroundColor: isDark
            ? const Color(0xFF0A0A0C)
            : palette.background.withValues(alpha: 0.92),
        border: Border(bottom: BorderSide(color: dividerColor, width: 0.5)),
        leading: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => Navigator.of(context).pop(),
          child: Icon(CupertinoIcons.chevron_back,
              color: palette.primaryText, size: 21),
        ),
        middle: Text(
          'Downloads',
          style: TextStyle(
            color: palette.primaryText,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
        trailing: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: _loadDownloads,
          child: Icon(CupertinoIcons.refresh,
              color: palette.primaryText, size: 19),
        ),
      ),
      body: _isLoading
          ? const Center(child: CupertinoActivityIndicator())
          : ListView(
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 48),
              children: [
                // 1. Local Download Storage Overview Card (Fluid Liquid Glass)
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
                        'Phone Storage Used',
                        style: TextStyle(
                          color: palette.mutedText,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(
                            _formatBytes(totalBytes),
                            style: TextStyle(
                              color: palette.primaryText,
                              fontSize: 28,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.5,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            '${_items.length} file${_items.length == 1 ? '' : 's'} on device',
                            style: TextStyle(
                              color: palette.mutedText,
                              fontSize: 12.5,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: SizedBox(
                          height: 6,
                          child: totalBytes <= 0
                              ? Container(
                                  color:
                                      isDark ? Colors.white10 : Colors.black12,
                                )
                              : Row(
                                  children: [
                                    if (videoBytes > 0)
                                      Expanded(
                                        flex: videoBytes,
                                        child: Container(
                                            color: const Color(0xFF2563EB)),
                                      ),
                                    if (imageBytes > 0)
                                      Expanded(
                                        flex: imageBytes,
                                        child: Container(
                                            color: const Color(0xFF16A34A)),
                                      ),
                                    if (audioBytes > 0)
                                      Expanded(
                                        flex: audioBytes,
                                        child: Container(
                                            color: const Color(0xFFE11D48)),
                                      ),
                                    if (docBytes > 0)
                                      Expanded(
                                        flex: docBytes,
                                        child: Container(
                                            color: const Color(0xFF71717A)),
                                      ),
                                  ],
                                ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 14,
                        runSpacing: 6,
                        children: [
                          _legendDot('Videos', _formatBytes(videoBytes),
                              const Color(0xFF2563EB), palette),
                          _legendDot('Photos', _formatBytes(imageBytes),
                              const Color(0xFF16A34A), palette),
                          _legendDot('Audio', _formatBytes(audioBytes),
                              const Color(0xFFE11D48), palette),
                          _legendDot('Docs', _formatBytes(docBytes),
                              const Color(0xFF71717A), palette),
                        ],
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 16),

                // 2. Monochrome Filter Strip
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  child: Row(
                    children: [
                      _dlFilterChip('All', 'all', chipBg, palette),
                      const SizedBox(width: 8),
                      _dlFilterChip('Videos', 'video', chipBg, palette),
                      const SizedBox(width: 8),
                      _dlFilterChip('Photos', 'image', chipBg, palette),
                      const SizedBox(width: 8),
                      _dlFilterChip('Audio', 'audio', chipBg, palette),
                      const SizedBox(width: 8),
                      _dlFilterChip('Docs', 'doc', chipBg, palette),
                    ],
                  ),
                ),

                const SizedBox(height: 16),

                // 3. Downloaded Files List
                if (filtered.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                        vertical: 56, horizontal: 20),
                    child: Column(
                      children: [
                        Icon(
                          CupertinoIcons.arrow_down_circle_fill,
                          size: 38,
                          color: palette.mutedText,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          _items.isEmpty
                              ? 'No downloads yet'
                              : 'No matching files',
                          style: TextStyle(
                            color: palette.primaryText,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _items.isEmpty
                              ? 'Files you download from CloudeX Cloud to your phone will appear here.'
                              : 'Try another filter above.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: palette.mutedText,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => Divider(
                      color: dividerColor,
                      height: 0.5,
                      indent: 49,
                    ),
                    itemBuilder: (ctx, idx) {
                      final item = filtered[idx];
                      return InkWell(
                        onTap: () => _openLocalDownload(item),
                        borderRadius: BorderRadius.circular(10),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Row(
                            children: [
                              _solidTypeIcon(item),
                              const SizedBox(width: 13),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      item.fileName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: palette.primaryText,
                                        fontSize: 14,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${item.formattedSize} · ${DateFormat('d MMM yyyy').format(item.downloadedAt)}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: palette.mutedText,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              CupertinoButton(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 6),
                                minimumSize: Size.zero,
                                onPressed: () => SharePlus.instance.share(
                                  ShareParams(
                                    files: [XFile(item.filePath)],
                                    subject: item.fileName,
                                  ),
                                ),
                                child: Icon(
                                  CupertinoIcons.share,
                                  color: palette.secondaryText,
                                  size: 17,
                                ),
                              ),
                              CupertinoButton(
                                padding: const EdgeInsets.only(left: 6),
                                minimumSize: Size.zero,
                                onPressed: () => _removeLocalCopy(item),
                                child: const Icon(
                                  CupertinoIcons.trash_fill,
                                  color: Color(0xFFFF453A),
                                  size: 17,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
              ],
            ),
    );
  }

  Widget _legendDot(
    String label,
    String size,
    Color color,
    AppPalette palette,
  ) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(
          '$label $size',
          style: TextStyle(color: palette.mutedText, fontSize: 11.5),
        ),
      ],
    );
  }

  Widget _dlFilterChip(
    String label,
    String key,
    Color bg,
    AppPalette palette,
  ) {
    return LiquidGlassPill(
      label: label,
      selected: _filter == key,
      onTap: () => setState(() => _filter = key),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
    );
  }
}

/// Standalone Photos, Videos, or Favorites collection screen opened from Library.
class LibraryCollectionScreen extends StatefulWidget {
  final String mode; // 'photos', 'videos', 'favorites'

  const LibraryCollectionScreen({super.key, required this.mode});

  @override
  State<LibraryCollectionScreen> createState() =>
      _LibraryCollectionScreenState();
}

class _LibraryCollectionScreenState extends State<LibraryCollectionScreen> {
  int _gridColumns = 3;
  int _pinchStartColumns = 3;
  double _pinchPreviewScale = 1.0;
  bool _isPinching = false;
  bool _selectionMode = false;
  final Set<String> _selectedIds = {};

  void _toggleSelect(String id) {
    setState(() {
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
        if (_selectedIds.isEmpty) _selectionMode = false;
      } else {
        _selectedIds.add(id);
      }
    });
  }

  void _exitSelection() {
    setState(() {
      _selectedIds.clear();
      _selectionMode = false;
    });
  }

  void _onScaleStart(ScaleStartDetails details) {
    if (details.pointerCount < 2) return;
    _isPinching = true;
    _pinchStartColumns = _gridColumns;
    _pinchPreviewScale = 1.0;
  }

  void _onScaleUpdate(ScaleUpdateDetails details) {
    if (!_isPinching || details.pointerCount < 2) return;
    final s = details.scale;
    int target = _pinchStartColumns;
    if (s >= 1.28) {
      target = (_pinchStartColumns - 1).clamp(2, 5);
    } else if (s <= 0.78) {
      target = (_pinchStartColumns + 1).clamp(2, 5);
    }
    if (target != _gridColumns) {
      HapticFeedback.selectionClick();
      setState(() {
        _gridColumns = target;
        _pinchStartColumns = target;
        _pinchPreviewScale = 1.0;
      });
    } else {
      final preview = s.clamp(0.94, 1.06);
      if ((preview - _pinchPreviewScale).abs() > 0.008) {
        setState(() => _pinchPreviewScale = preview);
      }
    }
  }

  void _onScaleEnd(ScaleEndDetails details) {
    if (!_isPinching) return;
    _isPinching = false;
    if (_pinchPreviewScale != 1.0) {
      setState(() => _pinchPreviewScale = 1.0);
    }
  }

  Future<void> _uploadForMode(BuildContext context) async {
    final state = Provider.of<CloudState>(context, listen: false);
    final fileType = widget.mode == 'photos' ? FileType.image : FileType.video;
    try {
      final res = await FilePicker.platform
          .pickFiles(type: fileType, allowMultiple: true);
      if (res == null) return;
      final valid = res.files.where((f) => f.path != null).toList();
      if (valid.isEmpty || !context.mounted) return;
      final names = await UploadRenameDialog.confirmFilenames(
        context,
        valid.map((f) => f.name).toList(),
      );
      if (names == null) return;
      final uploadedNames = <String>[];
      final localPathsByFilename = <String, String>{};
      for (int i = 0; i < valid.length; i++) {
        final f = valid[i];
        final target = i < names.length ? names[i] : f.name;
        await state.uploadFile(file: File(f.path!), filename: target);
        uploadedNames.add(target);
        localPathsByFilename[target] = f.path!;
      }
      if (context.mounted && widget.mode == 'videos') {
        await FfmpegResolutionSheet.promptAfterVideoUpload(
          context,
          filenames: uploadedNames,
          localPathsByFilename: localPathsByFilename,
        );
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<CloudState>();
    final palette = AppPalette.of(context);
    final isDark = palette.isDark;
    final bgColor = isDark ? Colors.black : palette.background;
    final surfaceColor =
        isDark ? const Color(0xFF141416) : palette.secondarySurface;

    final List<CloudFile> items;
    final String title;
    final IconData emptyIcon;
    final String emptyMessage;

    if (widget.mode == 'photos') {
      title = 'Photos';
      emptyIcon = CupertinoIcons.photo_fill;
      emptyMessage = 'No photos in your cloud yet.';
      items = List<CloudFile>.from(state.rootPhotoFiles);
    } else if (widget.mode == 'videos') {
      title = 'Videos';
      emptyIcon = CupertinoIcons.videocam_fill;
      emptyMessage = 'No videos in your cloud yet.';
      items = List<CloudFile>.from(state.rootVideoFiles);
    } else {
      title = 'Favorites';
      emptyIcon = CupertinoIcons.heart_fill;
      emptyMessage = 'No favorite items yet.';
      items = List<CloudFile>.from(state.publicFavoriteFiles);
    }

    final mediaItems = items.where((f) => f.isMedia).toList();

    // Sort newest first & group by Date (Today, Yesterday, 15 DEC 2026)
    items.sort((a, b) {
      final ta = a.modifiedAt.isAfter(a.createdAt) ? a.modifiedAt : a.createdAt;
      final tb = b.modifiedAt.isAfter(b.createdAt) ? b.modifiedAt : b.createdAt;
      return tb.compareTo(ta);
    });
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));
    final Map<String, List<CloudFile>> grouped = {};
    for (final item in items) {
      final ts = item.modifiedAt.isAfter(item.createdAt)
          ? item.modifiedAt
          : item.createdAt;
      final local = ts.toLocal();
      final day = DateTime(local.year, local.month, local.day);
      final String key;
      if (day == today) {
        key = 'Today';
      } else if (day == yesterday) {
        key = 'Yesterday';
      } else {
        key = DateFormat('d MMM yyyy').format(local);
      }
      grouped.putIfAbsent(key, () => []).add(item);
    }

    final bottomPadding = MediaQuery.of(context).padding.bottom;
    final allSelected = items.isNotEmpty && _selectedIds.length == items.length;
    final selectedFiles =
        items.where((f) => _selectedIds.contains(f.id)).toList();

    return PopScope(
      canPop: !_selectionMode,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _selectionMode) {
          _exitSelection();
        }
      },
      child: Scaffold(
        backgroundColor: bgColor,
        body: Stack(
          children: [
            GestureDetector(
              behavior: HitTestBehavior.translucent,
              onScaleStart: _onScaleStart,
              onScaleUpdate: _onScaleUpdate,
              onScaleEnd: _onScaleEnd,
              child: AnimatedScale(
                scale: _pinchPreviewScale,
                duration: const Duration(milliseconds: 140),
                curve: Curves.easeOutCubic,
                child: CustomScrollView(
                  physics: const BouncingScrollPhysics(),
                  slivers: [
                    if (_selectionMode)
                      SliverAppBar(
                        pinned: true,
                        automaticallyImplyLeading: false,
                        centerTitle: true,
                        backgroundColor: bgColor,
                        surfaceTintColor: Colors.transparent,
                        elevation: 0,
                        leadingWidth: 52,
                        leading: CupertinoButton(
                          padding: EdgeInsets.zero,
                          onPressed: _exitSelection,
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
                            padding: const EdgeInsets.only(right: 10),
                            onPressed: () {
                              setState(() {
                                if (allSelected) {
                                  _selectedIds.clear();
                                  _selectionMode = false;
                                } else {
                                  _selectedIds
                                    ..clear()
                                    ..addAll(items.map((e) => e.id));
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
                        title: title,
                        subtitle:
                            '${items.length} ${items.length == 1 ? 'item' : 'items'}',
                        backgroundColor: bgColor,
                        titleColor: palette.primaryText,
                        subtitleColor: palette.mutedText,
                        leadingWidth: 48,
                        collapsedRightPadding: 56,
                        leading: CupertinoButton(
                          padding: EdgeInsets.zero,
                          onPressed: () => Navigator.of(context).maybePop(),
                          child: Icon(
                            CupertinoIcons.chevron_back,
                            color: palette.primaryText,
                            size: 24,
                          ),
                        ),
                        actions: [
                          if (widget.mode != 'favorites')
                            CupertinoButton(
                              padding: const EdgeInsets.only(right: 8),
                              onPressed: () => _uploadForMode(context),
                              child: Icon(
                                CupertinoIcons.add,
                                color: palette.primaryText,
                                size: 23,
                              ),
                            ),
                        ],
                      ),
                    if (items.isEmpty)
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                emptyIcon,
                                color: palette.mutedText.withValues(alpha: 0.6),
                                size: 34,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                emptyMessage,
                                style: TextStyle(
                                  color: palette.mutedText,
                                  fontSize: 14,
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    else ...[
                      for (final entry in grouped.entries) ...[
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                            child: Text(
                              entry.key,
                              style: TextStyle(
                                color: palette.primaryText,
                                fontSize: 19,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.3,
                              ),
                            ),
                          ),
                        ),
                        SliverPadding(
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          sliver: SliverGrid(
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: _gridColumns,
                              crossAxisSpacing: 2,
                              mainAxisSpacing: 2,
                              childAspectRatio: 1.0,
                            ),
                            delegate: SliverChildBuilderDelegate(
                              (ctx, index) {
                                final file = entry.value[index];
                                final imageUri =
                                    file.thumbnailUrl ?? file.downloadUrl;
                                final isSelected =
                                    _selectedIds.contains(file.id);
                                return GestureDetector(
                                  onLongPress: () {
                                    HapticFeedback.mediumImpact();
                                    setState(() {
                                      _selectionMode = true;
                                      _selectedIds.add(file.id);
                                    });
                                  },
                                  onTap: () {
                                    if (_selectionMode) {
                                      _toggleSelect(file.id);
                                      return;
                                    }
                                    state.recordFileOpened(file);
                                    if (file.isMedia) {
                                      final mIdx = mediaItems
                                          .indexWhere((m) => m.id == file.id);
                                      Navigator.of(context).push(
                                        CupertinoPageRoute(
                                          builder: (_) => IOSMediaViewer(
                                            file: file,
                                            hfToken: state.hfToken,
                                            state: state,
                                            playlist: mediaItems.isNotEmpty
                                                ? mediaItems
                                                : [file],
                                            initialIndex: mIdx >= 0 ? mIdx : 0,
                                          ),
                                        ),
                                      );
                                    } else {
                                      Navigator.of(context).push(
                                        CupertinoPageRoute(
                                          builder: (_) =>
                                              const DocsSpaceScreen(),
                                        ),
                                      );
                                    }
                                  },
                                  child: Container(
                                    color: surfaceColor,
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        file.isVideo
                                            ? VideoThumbnailWidget(
                                                file: file,
                                                hfToken: state.hfToken,
                                                fit: BoxFit.cover,
                                              )
                                            : file.isImage &&
                                                    imageUri.isNotEmpty
                                                ? CachedNetworkImage(
                                                    imageUrl: imageUri,
                                                    httpHeaders:
                                                        state.hfToken.isNotEmpty
                                                            ? {
                                                                'Authorization':
                                                                    'Bearer ${state.hfToken.trim()}'
                                                              }
                                                            : null,
                                                    fit: BoxFit.cover,
                                                    memCacheWidth: 400,
                                                    memCacheHeight: 400,
                                                    placeholder: (_, __) =>
                                                        Container(
                                                            color:
                                                                surfaceColor),
                                                    errorWidget: (_, __, ___) =>
                                                        Center(
                                                      child: Icon(
                                                        CupertinoIcons
                                                            .photo_fill,
                                                        color:
                                                            palette.mutedText,
                                                        size: 26,
                                                      ),
                                                    ),
                                                  )
                                                : Center(
                                                    child: Padding(
                                                      padding:
                                                          const EdgeInsets.all(
                                                              8),
                                                      child: Column(
                                                        mainAxisSize:
                                                            MainAxisSize.min,
                                                        children: [
                                                          const Icon(
                                                            CupertinoIcons
                                                                .doc_text_fill,
                                                            color: Color(
                                                                0xFF8B5CF6),
                                                            size: 28,
                                                          ),
                                                          const SizedBox(
                                                              height: 6),
                                                          Text(
                                                            file.filename,
                                                            maxLines: 2,
                                                            overflow:
                                                                TextOverflow
                                                                    .ellipsis,
                                                            textAlign: TextAlign
                                                                .center,
                                                            style: TextStyle(
                                                              color: palette
                                                                  .primaryText,
                                                              fontSize: 10.5,
                                                            ),
                                                          ),
                                                        ],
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
                              childCount: entry.value.length,
                            ),
                          ),
                        ),
                      ],
                      const SliverToBoxAdapter(child: SizedBox(height: 110)),
                    ],
                  ],
                ),
              ),
            ),
            if (_selectionMode && selectedFiles.isNotEmpty)
              Positioned(
                left: 16,
                right: 16,
                bottom: bottomPadding + 14,
                child: CloudSelectionDock(
                  actions: [
                    CloudSelectionAction(
                      icon: CupertinoIcons.paperplane,
                      label: 'Share',
                      onTap: () {
                        Navigator.of(context).push(
                          CupertinoPageRoute(
                            builder: (_) => FriendsSharingScreen(
                              initialFileToShare: selectedFiles.first,
                            ),
                          ),
                        );
                      },
                    ),
                    CloudSelectionAction(
                      icon: CupertinoIcons.lock_shield,
                      label: 'Private',
                      onTap: () async {
                        await state.moveFilesToVault(selectedFiles);
                        if (!mounted) return;
                        _exitSelection();
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                'Moved ${selectedFiles.length} item(s) to Private Vault.',
                              ),
                            ),
                          );
                        }
                      },
                    ),
                    CloudSelectionAction(
                      icon: CupertinoIcons.heart,
                      label: widget.mode == 'favorites'
                          ? 'Unfavorite'
                          : 'Favorite',
                      onTap: () {
                        for (final f in selectedFiles) {
                          state.toggleFavorite(f);
                        }
                        _exitSelection();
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
                        for (final f in selectedFiles) {
                          await state.deleteFile(f, permanent: false);
                        }
                        if (!mounted) return;
                        _exitSelection();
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
        ),
      ),
    );
  }
}
