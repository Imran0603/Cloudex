import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/cloud_file.dart';
import '../models/quiz_learning_model.dart';
import '../services/btx_package_service.dart';
import '../services/cloud_state.dart';
import '../services/friends_sharing_service.dart';
import '../services/learn_service.dart';
import '../theme/app_tokens.dart';
import '../widgets/file_information_sheet.dart';
import '../widgets/ios_media_viewer.dart';
import '../widgets/now_playing_sheet.dart';
import 'cloud_folders_screen.dart';
import 'docs_space_screen.dart';
import 'friends_sharing_screen.dart';
import 'learning_hub_screen.dart';

/// Unified Global Search Screen with strict CloudeX data classification:
/// - Strictly excludes Private Vault and Recently Deleted (Trash) files
/// - Separates Gallery/Root Cloud Files, Folders, Albums, Courses, and Friends
/// - Opens matched Folders/Albums directly and scopes media swipe playlists cleanly
class GlobalSearchScreen extends StatefulWidget {
  final String initialFilter;

  const GlobalSearchScreen({
    super.key,
    this.initialFilter = 'All',
  });

  static Future<void> show(BuildContext context,
      {String initialFilter = 'All'}) {
    return Navigator.of(context).push(
      CupertinoPageRoute(
        builder: (_) => GlobalSearchScreen(initialFilter: initialFilter),
      ),
    );
  }

  @override
  State<GlobalSearchScreen> createState() => _GlobalSearchScreenState();
}

class _CollectionSearchHit {
  final String name;
  final int itemCount;
  final bool isAlbum;

  const _CollectionSearchHit({
    required this.name,
    required this.itemCount,
    required this.isAlbum,
  });
}

class _GlobalSearchScreenState extends State<GlobalSearchScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  late String _activeFilter;
  List<LearningTopic> _courses = List.from(LearnService.instance.activeCourses);
  List<FriendContact> _friends = const [];

  static const List<String> _filters = [
    'All',
    'Folders',
    'Albums',
    'Gallery',
    'Photos',
    'Videos',
    'Audio',
    'Documents',
    'Courses',
    'Friends',
  ];

  @override
  void initState() {
    super.initState();
    _activeFilter = _filters.contains(widget.initialFilter)
        ? widget.initialFilter
        : 'All';
    _loadExtraSources();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadExtraSources() async {
    await LearnService.instance.ensureInitialized();
    final installed = await BtxPackageService.getInstalledCourses();
    await FriendsSharingService.instance.ensureInitialized();
    if (!mounted) return;
    setState(() {
      final merged = <LearningTopic>[...LearnService.instance.activeCourses];
      for (final btx in installed) {
        if (!merged.any((c) => c.id == btx.id)) {
          merged.add(btx);
        }
      }
      _courses = merged;
      _friends = FriendsSharingService.instance.acceptedFriends;
    });
  }

  bool _matchesCategoryFilter(CloudFile f) {
    switch (_activeFilter) {
      case 'Folders':
        return f.folderName != null;
      case 'Albums':
        return f.albumName != null;
      case 'Gallery':
        return f.folderName == null && f.albumName == null && f.isMedia;
      case 'Photos':
        return f.isImage;
      case 'Videos':
        return f.isVideo;
      case 'Audio':
        return f.isAudio;
      case 'Documents':
        return f.isDocument || f.isCode;
      case 'All':
        return true;
      default:
        return false;
    }
  }

  bool _matchesQuery(CloudFile f, String query) {
    if (query.isEmpty) return true;
    final folder = (f.folderName ?? '').toLowerCase();
    final album = (f.albumName ?? '').toLowerCase();
    return f.filename.toLowerCase().contains(query) ||
        folder.contains(query) ||
        album.contains(query);
  }

  String _locationLabel(CloudFile f) {
    if (f.albumName != null) return 'Album: ${f.albumName}';
    if (f.folderName != null) return 'Folder: ${f.folderName}';
    if (f.isMedia) return 'Gallery';
    if (f.isAudio) return 'Music';
    if (f.isDocument || f.isCode) return 'Documents';
    return 'Cloud Files';
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final state = context.watch<CloudState>();
    final query = _searchCtrl.text.trim().toLowerCase();

    final safeFiles = state.publicActiveFiles;

    // Build accurate non-vault, non-deleted Folder & Album counts
    final folderCounts = <String, int>{};
    final albumCounts = <String, int>{};
    for (final folder in state.folders) {
      final name = folder.name.trim();
      if (name.isNotEmpty) folderCounts.putIfAbsent(name, () => 0);
    }
    for (final album in state.albums) {
      final name = album.name.trim();
      if (name.isNotEmpty) albumCounts.putIfAbsent(name, () => 0);
    }
    for (final f in safeFiles) {
      if (f.folderName != null) {
        folderCounts[f.folderName!] = (folderCounts[f.folderName!] ?? 0) + 1;
      } else if (f.albumName != null) {
        albumCounts[f.albumName!] = (albumCounts[f.albumName!] ?? 0) + 1;
      }
    }

    final matchedFolders = (_activeFilter == 'All' || _activeFilter == 'Folders')
        ? folderCounts.entries
            .where((e) => query.isEmpty || e.key.toLowerCase().contains(query))
            .map((e) => _CollectionSearchHit(
                  name: e.key,
                  itemCount: e.value,
                  isAlbum: false,
                ))
            .toList()
        : const <_CollectionSearchHit>[];

    final matchedAlbums = (_activeFilter == 'All' || _activeFilter == 'Albums')
        ? albumCounts.entries
            .where((e) => query.isEmpty || e.key.toLowerCase().contains(query))
            .map((e) => _CollectionSearchHit(
                  name: e.key,
                  itemCount: e.value,
                  isAlbum: true,
                ))
            .toList()
        : const <_CollectionSearchHit>[];

    final matchedFiles = safeFiles
        .where((f) => _matchesCategoryFilter(f) && _matchesQuery(f, query))
        .toList();

    final rootFiles = matchedFiles
        .where((f) => f.folderName == null && f.albumName == null)
        .toList();
    final folderFiles =
        matchedFiles.where((f) => f.folderName != null).toList();
    final albumFiles =
        matchedFiles.where((f) => f.albumName != null).toList();

    final matchedCourses = (_activeFilter == 'All' || _activeFilter == 'Courses')
        ? _courses.where((c) {
            if (query.isEmpty) return true;
            return c.title.toLowerCase().contains(query) ||
                c.category.toLowerCase().contains(query) ||
                c.summary.toLowerCase().contains(query) ||
                c.keyNotes.any((n) => n.toLowerCase().contains(query));
          }).toList()
        : const <LearningTopic>[];

    final matchedFriends = (_activeFilter == 'All' || _activeFilter == 'Friends')
        ? _friends.where((fr) {
            if (query.isEmpty) return true;
            return fr.displayName.toLowerCase().contains(query) ||
                fr.username.toLowerCase().contains(query) ||
                fr.cloudexId.toLowerCase().contains(query);
          }).toList()
        : const <FriendContact>[];

    final hasAnyResults = matchedFolders.isNotEmpty ||
        matchedAlbums.isNotEmpty ||
        rootFiles.isNotEmpty ||
        folderFiles.isNotEmpty ||
        albumFiles.isNotEmpty ||
        matchedCourses.isNotEmpty ||
        matchedFriends.isNotEmpty;

    return Scaffold(
      backgroundColor: palette.background,
      appBar: AppBar(
        backgroundColor: palette.background,
        elevation: 0,
        leading: IconButton(
          icon: Icon(CupertinoIcons.back, color: palette.primaryText),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: CupertinoSearchTextField(
          controller: _searchCtrl,
          autofocus: true,
          placeholder: 'Search folders, albums, gallery, music, courses...',
          style: TextStyle(color: palette.primaryText, fontSize: 14),
          placeholderStyle:
              TextStyle(color: palette.mutedText, fontSize: 13.5),
          onChanged: (_) => setState(() {}),
        ),
      ),
      body: Column(
        children: [
          // Filter Chips
          SizedBox(
            height: 44,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              scrollDirection: Axis.horizontal,
              itemCount: _filters.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (ctx, i) {
                final f = _filters[i];
                final isSelected = _activeFilter == f;
                return GestureDetector(
                  onTap: () => setState(() => _activeFilter = f),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? palette.primaryAccent
                          : palette.primarySurface,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: isSelected
                            ? palette.primaryAccent
                            : palette.border,
                      ),
                    ),
                    child: Text(
                      f,
                      style: TextStyle(
                        color:
                            isSelected ? Colors.white : palette.secondaryText,
                        fontSize: 12.5,
                        fontWeight:
                            isSelected ? FontWeight.w600 : FontWeight.w500,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),

          Expanded(
            child: !hasAnyResults
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(CupertinoIcons.search,
                            size: 42, color: palette.mutedText),
                        const SizedBox(height: 12),
                        Text(
                          'No matching results found',
                          style: TextStyle(
                            color: palette.primaryText,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Private Vault and Deleted files are hidden from Search.',
                          style: TextStyle(
                            color: palette.secondaryText,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                    children: [
                      if (matchedFolders.isNotEmpty) ...[
                        _buildSectionHeader(
                            'Folders (${matchedFolders.length})', palette),
                        const SizedBox(height: 8),
                        ...matchedFolders.map(
                            (hit) => _buildCollectionTile(hit, palette)),
                        const SizedBox(height: 18),
                      ],
                      if (matchedAlbums.isNotEmpty) ...[
                        _buildSectionHeader(
                            'Albums (${matchedAlbums.length})', palette),
                        const SizedBox(height: 8),
                        ...matchedAlbums.map(
                            (hit) => _buildCollectionTile(hit, palette)),
                        const SizedBox(height: 18),
                      ],
                      if (rootFiles.isNotEmpty) ...[
                        _buildSectionHeader(
                          'Gallery & Cloud Files (${rootFiles.length})',
                          palette,
                        ),
                        const SizedBox(height: 8),
                        ...rootFiles.take(30).map((file) =>
                            _buildFileTile(file, rootFiles, state, palette)),
                        const SizedBox(height: 18),
                      ],
                      if (albumFiles.isNotEmpty) ...[
                        _buildSectionHeader(
                          'Inside Albums (${albumFiles.length})',
                          palette,
                        ),
                        const SizedBox(height: 8),
                        ...albumFiles.take(30).map((file) {
                          final sameAlbum = albumFiles
                              .where((x) => x.albumName == file.albumName)
                              .toList();
                          return _buildFileTile(
                              file, sameAlbum, state, palette);
                        }),
                        const SizedBox(height: 18),
                      ],
                      if (folderFiles.isNotEmpty) ...[
                        _buildSectionHeader(
                          'Inside Folders (${folderFiles.length})',
                          palette,
                        ),
                        const SizedBox(height: 8),
                        ...folderFiles.take(30).map((file) {
                          final sameFolder = folderFiles
                              .where((x) => x.folderName == file.folderName)
                              .toList();
                          return _buildFileTile(
                              file, sameFolder, state, palette);
                        }),
                        const SizedBox(height: 18),
                      ],
                      if (matchedCourses.isNotEmpty) ...[
                        _buildSectionHeader(
                            'CloudeX Learn Courses (${matchedCourses.length})',
                            palette),
                        const SizedBox(height: 8),
                        ...matchedCourses.map(
                          (course) => Card(
                            color: palette.primarySurface,
                            margin: const EdgeInsets.only(bottom: 8),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                              side: BorderSide(color: palette.border),
                            ),
                            child: ListTile(
                              leading: Icon(CupertinoIcons.book_fill,
                                  color: palette.primaryAccent),
                              title: Text(
                                course.title,
                                style: TextStyle(
                                  color: palette.primaryText,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              subtitle: Text(
                                '${course.category} • ${course.questions.length} quiz questions',
                                style: TextStyle(
                                    color: palette.secondaryText, fontSize: 12),
                              ),
                              trailing: Icon(CupertinoIcons.chevron_right,
                                  size: 16, color: palette.mutedText),
                              onTap: () {
                                Navigator.of(context).push(
                                  CupertinoPageRoute(
                                      builder: (_) =>
                                          const LearningHubScreen()),
                                );
                              },
                            ),
                          ),
                        ),
                        const SizedBox(height: 18),
                      ],
                      if (matchedFriends.isNotEmpty) ...[
                        _buildSectionHeader(
                            'Friends (${matchedFriends.length})', palette),
                        const SizedBox(height: 8),
                        ...matchedFriends.map(
                          (friend) => Card(
                            color: palette.primarySurface,
                            margin: const EdgeInsets.only(bottom: 8),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                              side: BorderSide(color: palette.border),
                            ),
                            child: ListTile(
                              leading: CircleAvatar(
                                backgroundColor: palette.primaryAccent
                                    .withValues(alpha: 0.16),
                                child: Text(
                                  friend.displayName.isNotEmpty
                                      ? friend.displayName[0].toUpperCase()
                                      : 'C',
                                  style: TextStyle(
                                    color: palette.primaryAccent,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              title: Text(
                                friend.displayName,
                                style: TextStyle(
                                  color: palette.primaryText,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              subtitle: Text(
                                '@${friend.username} • ${friend.cloudexId}',
                                style: TextStyle(
                                    color: palette.secondaryText, fontSize: 12),
                              ),
                              trailing: Icon(CupertinoIcons.chevron_right,
                                  size: 16, color: palette.mutedText),
                              onTap: () {
                                Navigator.of(context).push(
                                  CupertinoPageRoute(
                                      builder: (_) =>
                                          const FriendsSharingScreen()),
                                );
                              },
                            ),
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

  Widget _buildSectionHeader(String title, AppPalette palette) {
    return Text(
      title,
      style: TextStyle(
        color: palette.secondaryText,
        fontSize: 12.5,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.3,
      ),
    );
  }

  Widget _buildCollectionTile(_CollectionSearchHit hit, AppPalette palette) {
    final isAlbum = hit.isAlbum;
    final tint = isAlbum ? const Color(0xFF0A84FF) : const Color(0xFFFFB800);
    return Card(
      color: palette.primarySurface,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: palette.border),
      ),
      child: ListTile(
        leading: Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: tint.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(
            isAlbum
                ? CupertinoIcons.photo_on_rectangle
                : CupertinoIcons.folder_fill,
            color: tint,
            size: 20,
          ),
        ),
        title: Text(
          hit.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: palette.primaryText,
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Text(
          '${isAlbum ? 'Album' : 'Folder'} · ${hit.itemCount} ${hit.itemCount == 1 ? 'item' : 'items'}',
          style: TextStyle(color: palette.secondaryText, fontSize: 11.8),
        ),
        trailing: Icon(
          CupertinoIcons.chevron_right,
          size: 16,
          color: palette.mutedText,
        ),
        onTap: () {
          Navigator.of(context).push(
            CupertinoPageRoute(
              builder: (_) => CloudFoldersScreen(
                albumMode: isAlbum,
                initialFolder: hit.name,
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildFileTile(
    CloudFile file,
    List<CloudFile> scopeFiles,
    CloudState state,
    AppPalette palette,
  ) {
    IconData icon = CupertinoIcons.doc_fill;
    if (file.isImage) icon = CupertinoIcons.photo_fill;
    if (file.isVideo) icon = CupertinoIcons.videocam_fill;
    if (file.isAudio) icon = CupertinoIcons.music_note_2;
    if (const {'zip', 'rar', '7z', 'tar', 'gz', 'btx'}
        .contains(file.extension.toLowerCase())) {
      icon = CupertinoIcons.archivebox_fill;
    }

    return Card(
      color: palette.primarySurface,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: palette.border),
      ),
      child: ListTile(
        leading: Icon(icon, color: palette.primaryAccent, size: 22),
        title: Text(
          file.filename,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: palette.primaryText,
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Text(
          '${file.formattedSize} · ${_locationLabel(file)}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: palette.secondaryText, fontSize: 11.5),
        ),
        trailing: IconButton(
          icon: Icon(CupertinoIcons.info_circle,
              size: 18, color: palette.mutedText),
          onPressed: () =>
              FileInformationSheet.show(context, file: file, state: state),
        ),
        onTap: () {
          if (file.isImage || file.isVideo) {
            final mediaList = scopeFiles
                .where((f) => f.isImage || f.isVideo)
                .toList();
            final idx = mediaList.indexWhere((f) => f.id == file.id);
            Navigator.of(context).push(
              CupertinoPageRoute(
                builder: (_) => IOSMediaViewer(
                  file: file,
                  hfToken: state.hfToken,
                  state: state,
                  playlist: mediaList.isNotEmpty ? mediaList : [file],
                  initialIndex: idx >= 0 ? idx : 0,
                ),
              ),
            );
          } else if (file.isAudio) {
            final audioList = scopeFiles.where((f) => f.isAudio).toList();
            showModalBottomSheet(
              context: context,
              isScrollControlled: true,
              backgroundColor: Colors.transparent,
              builder: (_) => NowPlayingSheet(
                initialFile: file,
                playlist: audioList.isNotEmpty ? audioList : [file],
              ),
            );
          } else {
            Navigator.of(context).push(
              CupertinoPageRoute(builder: (_) => const DocsSpaceScreen()),
            );
          }
        },
      ),
    );
  }
}
