import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:video_player/video_player.dart';
import '../models/cloud_file.dart';
import '../services/cloud_state.dart';
import '../theme/app_tokens.dart';
import 'ios_media_viewer.dart';
import 'video_thumbnail_widget.dart';

class _ParsedEpisode {
  final String seriesTitle;
  final String seriesKey;
  final int episodeNumber;
  final CloudFile file;

  const _ParsedEpisode({
    required this.seriesTitle,
    required this.seriesKey,
    required this.episodeNumber,
    required this.file,
  });
}

class _StudioEntry {
  final String title;
  final bool isSeries;
  final List<CloudFile> items;

  const _StudioEntry({
    required this.title,
    required this.isSeries,
    required this.items,
  });

  CloudFile get cover => items.first;
  bool get isVideo => cover.isVideo;
  bool get isImage => cover.isImage;
}

class StudioPlayerRequest {
  final String folderName;
  final String sourceFolderName;
  final List<CloudFile> playlist;
  final int initialIndex;
  final bool isSeries;
  final int sessionId;

  const StudioPlayerRequest({
    required this.folderName,
    required this.sourceFolderName,
    required this.playlist,
    required this.initialIndex,
    required this.isSeries,
    required this.sessionId,
  });
}

class GalleryFolderStudioView extends StatefulWidget {
  final String folderName;
  final List<CloudFile> files;
  final CloudState state;
  final bool isSelectionMode;
  final Set<String> selectedIds;
  final void Function(String id) onToggleSelection;
  final void Function(String id) onLongPressSelect;
  final void Function(StudioPlayerRequest request)? onOpenYoutubePlayer;
  final bool pinRecentPlay;

  const GalleryFolderStudioView({
    super.key,
    required this.folderName,
    required this.files,
    required this.state,
    required this.isSelectionMode,
    required this.selectedIds,
    required this.onToggleSelection,
    required this.onLongPressSelect,
    this.onOpenYoutubePlayer,
    this.pinRecentPlay = false,
  });

  @override
  State<GalleryFolderStudioView> createState() =>
      _GalleryFolderStudioViewState();
}

class _GalleryFolderStudioViewState extends State<GalleryFolderStudioView> {
  static const Color _darkSurface = Color(0xFF1A1A1E);
  static const Color _ytRed = Color(0xFFFF0033);

  String _subFilter = 'all'; // all | series | videos | photos | favorites
  bool _isFeedLayout = false;

  String _cleanTitle(String filename) {
    final dot = filename.lastIndexOf('.');
    final base = dot > 0 ? filename.substring(0, dot) : filename;
    return base.replaceAll('_', ' ').trim();
  }

  String _fmtMs(int ms) {
    final totalSec = (ms ~/ 1000).clamp(0, 864000);
    final h = totalSec ~/ 3600;
    final m = (totalSec % 3600) ~/ 60;
    final s = totalSec % 60;
    if (h > 0) {
      return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  _ParsedEpisode? _parseEpisode(CloudFile file) {
    if (!file.isVideo) return null;
    final clean = _cleanTitle(file.filename);

    final prefixRx = RegExp(
      r'^(?:ep|episode|part|bab|ch|e|s\d+e)\s*0*(\d+)\s*(?:[-:|•]+|\s+)\s*(.+)$',
      caseSensitive: false,
    );
    final m1 = prefixRx.firstMatch(clean);
    if (m1 != null) {
      final epNum = int.tryParse(m1.group(1) ?? '');
      final rawTitle = (m1.group(2) ?? '').trim();
      if (epNum != null && rawTitle.length >= 2) {
        return _ParsedEpisode(
          seriesTitle: rawTitle,
          seriesKey: _normalizeSeriesKey(rawTitle),
          episodeNumber: epNum,
          file: file,
        );
      }
    }

    final suffixRx = RegExp(
      r'^(.+?)\s*(?:[-:|•]+|\s+)\s*(?:ep|episode|part|bab|ch|s\d+e)\s*0*(\d+)$',
      caseSensitive: false,
    );
    final m2 = suffixRx.firstMatch(clean);
    if (m2 != null) {
      final rawTitle = (m2.group(1) ?? '').trim();
      final epNum = int.tryParse(m2.group(2) ?? '');
      if (epNum != null && rawTitle.length >= 2) {
        return _ParsedEpisode(
          seriesTitle: rawTitle,
          seriesKey: _normalizeSeriesKey(rawTitle),
          episodeNumber: epNum,
          file: file,
        );
      }
    }

    return null;
  }

  String _normalizeSeriesKey(String raw) {
    return raw
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  List<_StudioEntry> _buildEntries(List<CloudFile> files) {
    final grouped = <String, List<_ParsedEpisode>>{};
    final parsedById = <String, _ParsedEpisode>{};

    for (final f in files) {
      final p = _parseEpisode(f);
      if (p != null && p.seriesKey.isNotEmpty) {
        grouped.putIfAbsent(p.seriesKey, () => []).add(p);
        parsedById[f.id] = p;
      }
    }

    final emittedSeries = <String>{};
    final entries = <_StudioEntry>[];

    for (final f in files) {
      final p = parsedById[f.id];
      if (p != null && (grouped[p.seriesKey]?.length ?? 0) >= 2) {
        if (emittedSeries.add(p.seriesKey)) {
          final eps = List<_ParsedEpisode>.from(grouped[p.seriesKey]!)
            ..sort((a, b) => a.episodeNumber.compareTo(b.episodeNumber));
          entries.add(
            _StudioEntry(
              title: eps.first.seriesTitle,
              isSeries: true,
              items: eps.map((e) => e.file).toList(),
            ),
          );
        }
      } else {
        entries.add(
          _StudioEntry(
            title: _cleanTitle(f.filename),
            isSeries: false,
            items: [f],
          ),
        );
      }
    }

    return entries;
  }

  void _launchYoutubePlayer(BuildContext context, StudioPlayerRequest req) {
    if (widget.onOpenYoutubePlayer != null) {
      widget.onOpenYoutubePlayer!(req);
      return;
    }
    Navigator.of(context).push(
      CupertinoPageRoute(
        builder: (_) => StudioYoutubePlayerScreen(
          folderName: req.folderName,
          sourceFolderName: req.sourceFolderName,
          playlist: req.playlist,
          initialIndex: req.initialIndex,
          state: widget.state,
          isSeries: req.isSeries,
        ),
      ),
    );
  }

  void _openEntry(
    BuildContext context,
    _StudioEntry entry,
    List<_StudioEntry> allEntries, {
    int? startEpisodeIndex,
  }) {
    if (entry.isSeries) {
      int idx = startEpisodeIndex ?? 0;
      if (startEpisodeIndex == null) {
        final lastId = widget.state.lastWatchedFileId(widget.folderName);
        if (lastId != null) {
          final match = entry.items.indexWhere((e) => e.id == lastId);
          if (match >= 0) idx = match;
        }
      }
      _launchYoutubePlayer(
        context,
        StudioPlayerRequest(
          folderName: entry.title,
          sourceFolderName: widget.folderName,
          playlist: entry.items,
          initialIndex: idx,
          isSeries: true,
          sessionId: DateTime.now().microsecondsSinceEpoch,
        ),
      );
      return;
    }

    final file = entry.cover;
    if (file.isVideo) {
      final standaloneVideos = allEntries
          .where((e) => !e.isSeries && e.isVideo)
          .map((e) => e.cover)
          .toList();
      final idx = standaloneVideos.indexWhere((v) => v.id == file.id);
      _launchYoutubePlayer(
        context,
        StudioPlayerRequest(
          folderName: widget.folderName,
          sourceFolderName: widget.folderName,
          playlist: standaloneVideos.isNotEmpty ? standaloneVideos : [file],
          initialIndex: idx >= 0 ? idx : 0,
          isSeries: false,
          sessionId: DateTime.now().microsecondsSinceEpoch,
        ),
      );
      return;
    }

    final photos = widget.files.where((f) => !f.isVideo).toList();
    final idx = photos.indexWhere((p) => p.id == file.id);
    Navigator.of(context).push(
      CupertinoPageRoute(
        builder: (_) => IOSMediaViewer(
          file: file,
          hfToken: widget.state.hfToken,
          state: widget.state,
          playlist: photos.isNotEmpty ? photos : [file],
          initialIndex: idx >= 0 ? idx : 0,
        ),
      ),
    );
  }

  void _openLastWatched(
    BuildContext context,
    CloudFile file,
    List<_StudioEntry> allEntries,
  ) {
    for (final entry in allEntries) {
      final epIdx = entry.items.indexWhere((f) => f.id == file.id);
      if (epIdx >= 0) {
        _openEntry(context, entry, allEntries, startEpisodeIndex: epIdx);
        return;
      }
    }
  }

  Widget _buildThumb(CloudFile file, AppPalette palette) {
    final thumb = file.thumbnailUrl ?? '';
    if (thumb.startsWith('assets/')) {
      return Image.asset(thumb, fit: BoxFit.cover);
    }
    if (file.mimeType.startsWith('video/')) {
      return VideoThumbnailWidget(
        file: file,
        hfToken: widget.state.hfToken,
      );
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
        child: Center(
          child: Icon(CupertinoIcons.photo, color: palette.mutedText, size: 24),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final tileBg = palette.isDark ? _darkSurface : palette.secondarySurface;

    if (widget.files.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 72, horizontal: 28),
        child: Center(
          child: Column(
            children: [
              Icon(CupertinoIcons.film, size: 38, color: palette.mutedText),
              const SizedBox(height: 12),
              Text(
                'No media in ${widget.folderName}',
                style: TextStyle(
                  color: palette.primaryText,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Select photos or videos in Gallery and tap Folder to add them here.',
                textAlign: TextAlign.center,
                style: TextStyle(color: palette.mutedText, fontSize: 12.5),
              ),
            ],
          ),
        ),
      );
    }

    final totalPhotos = widget.files.where((f) => f.isImage).length;
    final bool isPhotoAlbum =
        totalPhotos > 0 && (totalPhotos / widget.files.length) >= 0.70;

    final allEntries = _buildEntries(widget.files);

    // -------------------------------------------------------------------------
    // PHOTO ALBUM MAGAZINE (Auto when >= 70% photos)
    // -------------------------------------------------------------------------
    if (isPhotoAlbum) {
      final cover = allEntries.first;
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 100),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GestureDetector(
              onTap: () => _openEntry(context, cover, allEntries),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: AspectRatio(
                  aspectRatio: 16 / 10,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _buildThumb(cover.cover, palette),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.transparent,
                              Colors.black.withValues(alpha: 0.74),
                            ],
                            stops: const [0.5, 1.0],
                          ),
                        ),
                      ),
                      Positioned(
                        left: 14,
                        right: 14,
                        bottom: 12,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.folderName,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              '${widget.files.length} photos',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.78),
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 18),
            _buildEntryGrid(
              context,
              allEntries,
              allEntries,
              palette,
              isPhotoMode: true,
            ),
          ],
        ),
      );
    }

    final seriesCount = allEntries.where((e) => e.isSeries).length;
    final standaloneVideoCount =
        allEntries.where((e) => !e.isSeries && e.isVideo).length;
    final photoCount = allEntries.where((e) => e.isImage).length;

    var filtered = allEntries;
    if (_subFilter == 'series') {
      filtered = allEntries.where((e) => e.isSeries).toList();
    } else if (_subFilter == 'videos') {
      filtered = allEntries.where((e) => !e.isSeries && e.isVideo).toList();
    } else if (_subFilter == 'photos') {
      filtered = allEntries.where((e) => e.isImage).toList();
    } else if (_subFilter == 'favorites') {
      filtered = allEntries
          .where((e) => e.items.any((f) => widget.state.isStudioFavorite(f.id)))
          .toList();
    }
    if (filtered.isEmpty) filtered = allEntries;

    // Resolve Last Watched video in this folder
    final videos = widget.files.where((f) => f.isVideo).toList();
    CloudFile? lastWatched;
    if (videos.isNotEmpty) {
      final savedId = widget.state.lastWatchedFileId(widget.folderName);
      if (savedId != null) {
        final idx = videos.indexWhere((v) => v.id == savedId);
        if (idx >= 0) lastWatched = videos[idx];
      }
      lastWatched ??= videos.first;
    }

    final scrollableBody = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 2. Monochrome Filter Strip
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          child: Row(
            children: [
              _filterChip('All', 'all', tileBg, palette),
              const SizedBox(width: 8),
              if (seriesCount > 0) ...[
                _filterChip('Series', 'series', tileBg, palette),
                const SizedBox(width: 8),
              ],
              if (standaloneVideoCount > 0) ...[
                _filterChip('Videos', 'videos', tileBg, palette),
                const SizedBox(width: 8),
              ],
              if (photoCount > 0) ...[
                _filterChip('Photos', 'photos', tileBg, palette),
                const SizedBox(width: 8),
              ],
              _filterChip('Favorites', 'favorites', tileBg, palette),
            ],
          ),
        ),

        const SizedBox(height: 18),

        // 3. Concise Count Header + Grid/List Layout Toggle
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              '${filtered.length} ${filtered.length == 1 ? 'title' : 'titles'}',
              style: TextStyle(
                color: palette.secondaryText,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _layoutIconBtn(
                  CupertinoIcons.square_grid_2x2,
                  !_isFeedLayout,
                  palette,
                  () => setState(() => _isFeedLayout = false),
                ),
                const SizedBox(width: 6),
                _layoutIconBtn(
                  CupertinoIcons.list_bullet,
                  _isFeedLayout,
                  palette,
                  () => setState(() => _isFeedLayout = true),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 12),

        if (!_isFeedLayout)
          _buildEntryGrid(context, filtered, allEntries, palette)
        else
          _buildEntryFeed(context, filtered, allEntries, palette),
      ],
    );

    if (widget.pinRecentPlay) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (lastWatched != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
              child: _buildLastWatchedCard(
                  context, lastWatched, allEntries, palette),
            ),
          Expanded(
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
              child: scrollableBody,
            ),
          ),
        ],
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 100),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (lastWatched != null) ...[
            _buildLastWatchedCard(context, lastWatched, allEntries, palette),
            const SizedBox(height: 14),
          ],
          scrollableBody,
        ],
      ),
    );
  }

  /// Last Watched / Continue Watching 16:9 Resume Card
  Widget _buildLastWatchedCard(
    BuildContext context,
    CloudFile file,
    List<_StudioEntry> allEntries,
    AppPalette palette,
  ) {
    final savedMs = widget.state.watchProgressMs(file.id);
    final totalMs = file.durationMs ?? ((file.duration ?? 180) * 1000);
    final progress = totalMs > 0 ? (savedMs / totalMs).clamp(0.0, 1.0) : 0.0;
    final hasProgress = savedMs > 0;

    return GestureDetector(
      onTap: () => _openLastWatched(context, file, allEntries),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: Stack(
            fit: StackFit.expand,
            children: [
              _buildThumb(file, palette),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.25),
                      Colors.transparent,
                      Colors.black.withValues(alpha: 0.82),
                    ],
                    stops: const [0.0, 0.42, 1.0],
                  ),
                ),
              ),
              if (hasProgress)
                Positioned(
                  top: 10,
                  left: 12,
                  child: Text(
                    'Last watched',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.88),
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      shadows: const [
                        Shadow(color: Colors.black87, blurRadius: 6),
                      ],
                    ),
                  ),
                ),
              Center(
                child: Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.54),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    CupertinoIcons.play_fill,
                    color: Colors.white,
                    size: 20,
                  ),
                ),
              ),
              Positioned(
                left: 12,
                right: 12,
                bottom: 12,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _cleanTitle(file.filename),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      hasProgress
                          ? 'Resume · ${_fmtMs(savedMs)} / ${_fmtMs(totalMs)}'
                          : (file.formattedDuration != '0:00'
                              ? 'Watch now · ${file.formattedDuration}'
                              : 'Watch now'),
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.78),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              // Edge-to-edge bottom red progress indicator
              if (hasProgress)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: LayoutBuilder(
                    builder: (_, c) => Stack(
                      children: [
                        Container(
                          height: 3,
                          width: c.maxWidth,
                          color: Colors.white24,
                        ),
                        Container(
                          height: 3,
                          width: c.maxWidth * progress,
                          color: _ytRed,
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEntryGrid(
    BuildContext context,
    List<_StudioEntry> list,
    List<_StudioEntry> allEntries,
    AppPalette palette, {
    bool isPhotoMode = false,
  }) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: list.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 12,
        mainAxisSpacing: 16,
        childAspectRatio: 1.06,
      ),
      itemBuilder: (ctx, idx) {
        final entry = list[idx];
        final file = entry.cover;
        final isSelected = widget.selectedIds.contains(file.id);
        return GestureDetector(
          onTap: () {
            if (widget.isSelectionMode) {
              widget.onToggleSelection(file.id);
            } else {
              _openEntry(context, entry, allEntries);
            }
          },
          onLongPress: () => widget.onLongPressSelect(file.id),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _buildThumb(file, palette),
                      Positioned(
                        right: 6,
                        bottom: 6,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.72),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            entry.isSeries
                                ? '${entry.items.length} eps'
                                : (file.isVideo &&
                                        file.formattedDuration != '0:00'
                                    ? file.formattedDuration
                                    : file.formattedSize),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                      if (widget.isSelectionMode)
                        Positioned(
                          top: 7,
                          left: 7,
                          child: _selectionDot(isSelected, palette),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                entry.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: palette.primaryText,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                entry.isSeries
                    ? 'Series · ${entry.items.length} episodes'
                    : '${file.formattedSize} · ${DateFormat('d MMM').format(file.createdAt)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: palette.mutedText,
                  fontSize: 11.5,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildEntryFeed(
    BuildContext context,
    List<_StudioEntry> list,
    List<_StudioEntry> allEntries,
    AppPalette palette,
  ) {
    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: list.length,
      separatorBuilder: (_, __) => const SizedBox(height: 14),
      itemBuilder: (ctx, idx) {
        final entry = list[idx];
        final file = entry.cover;
        final isSelected = widget.selectedIds.contains(file.id);
        return GestureDetector(
          onTap: () {
            if (widget.isSelectionMode) {
              widget.onToggleSelection(file.id);
            } else {
              _openEntry(context, entry, allEntries);
            }
          },
          onLongPress: () => widget.onLongPressSelect(file.id),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: SizedBox(
                  width: 140,
                  height: 79,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _buildThumb(file, palette),
                      Positioned(
                        right: 6,
                        bottom: 5,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 5, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.78),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            entry.isSeries
                                ? '${entry.items.length} eps'
                                : (file.isVideo &&
                                        file.formattedDuration != '0:00'
                                    ? file.formattedDuration
                                    : file.formattedSize),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.primaryText,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        height: 1.28,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      entry.isSeries
                          ? 'Series · ${entry.items.length} episodes'
                          : '${file.formattedSize} · ${DateFormat('d MMM').format(file.createdAt)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.mutedText,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
              if (widget.isSelectionMode)
                Padding(
                  padding: const EdgeInsets.only(left: 8, top: 6),
                  child: _selectionDot(isSelected, palette),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _filterChip(
    String label,
    String key,
    Color bg,
    AppPalette palette,
  ) {
    final active = _subFilter == key;
    return GestureDetector(
      onTap: () => setState(() => _subFilter = key),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: active ? palette.primaryText : bg,
          borderRadius: BorderRadius.circular(22),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active
                ? (palette.isDark ? Colors.black : Colors.white)
                : palette.secondaryText,
            fontSize: 13,
            fontWeight: active ? FontWeight.w600 : FontWeight.w500,
          ),
        ),
      ),
    );
  }

  Widget _layoutIconBtn(
    IconData icon,
    bool active,
    AppPalette palette,
    VoidCallback onTap,
  ) {
    return GestureDetector(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Icon(
          icon,
          size: 17,
          color: active ? palette.primaryText : palette.mutedText,
        ),
      ),
    );
  }

  Widget _selectionDot(bool isSelected, AppPalette palette) {
    return Container(
      width: 22,
      height: 22,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: isSelected ? palette.primaryAccent : Colors.black45,
        border: Border.all(color: Colors.white, width: 1.5),
      ),
      child: isSelected
          ? const Icon(CupertinoIcons.check_mark, color: Colors.white, size: 13)
          : null,
    );
  }
}

/// Clean YouTube-Style Video Player for Studio Mode Folders:
/// - Resumes from saved Last Watched timestamp automatically
/// - Real in-place YouTube Fullscreen mode (stays inside YouTube player, never opens Gallery viewer)
/// - Favorite button (Heart) synced directly with CloudState Favorites
class StudioYoutubePlayerScreen extends StatefulWidget {
  final String folderName;
  final String sourceFolderName;
  final List<CloudFile> playlist;
  final int initialIndex;
  final CloudState state;
  final bool isSeries;
  final bool allowMiniPlayer;
  final int sessionId;
  final VoidCallback? onClose;

  const StudioYoutubePlayerScreen({
    super.key,
    required this.folderName,
    String? sourceFolderName,
    required this.playlist,
    required this.initialIndex,
    required this.state,
    this.isSeries = false,
    this.allowMiniPlayer = false,
    this.sessionId = 0,
    this.onClose,
  }) : sourceFolderName = sourceFolderName ?? folderName;

  @override
  State<StudioYoutubePlayerScreen> createState() =>
      _StudioYoutubePlayerScreenState();
}

class _StudioYoutubePlayerScreenState extends State<StudioYoutubePlayerScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const Color _ytRed = Color(0xFFFF0033);
  static const Color _cinemaAccent = Color(0xFFFF6A3D);
  static const Color _ytBg = Color(0xFF0F0F0F);
  static const Color _ytChipBg = Color(0xFF272727);
  static const List<double> _speeds = [0.75, 1.0, 1.25, 1.5, 2.0];

  late final AnimationController _expandCtrl;
  late int _currentIndex;
  VideoPlayerController? _controller;
  bool _isRealVideoReady = false;
  bool _isPlaying = true;
  bool _showControls = true;
  bool _autoplayNext = true;
  bool _isScrubbing = false;
  bool _isFullscreen = false;
  bool _fillFullscreen = false;
  String? _fitToast;
  Timer? _fitToastTimer;
  double _playbackSpeed = 1.0;
  double _miniSwipeDownDy = 0.0;
  Duration _demoPosition = Duration.zero;
  Timer? _demoTimer;
  Timer? _hideControlsTimer;
  int _lastSavedSec = -1;
  bool _resumeOnAppReturn = false;

  double get _videoAspectRatio {
    if (_isRealVideoReady && _controller != null) {
      final ar = _controller!.value.aspectRatio;
      if (ar.isFinite && ar > 0.25 && ar < 4.0) return ar;
    }
    return 16 / 9;
  }

  double get _portraitStageAspectRatio => _videoAspectRatio.clamp(0.82, 2.35);

  CloudFile get _currentFile =>
      widget.playlist[_currentIndex.clamp(0, widget.playlist.length - 1)];

  bool get _isDemoAsset => _currentFile.downloadUrl.startsWith('assets/');

  Duration get _totalDuration {
    if (_isRealVideoReady && _controller != null) {
      return _controller!.value.duration;
    }
    final ms =
        _currentFile.durationMs ?? ((_currentFile.duration ?? 180) * 1000);
    return Duration(milliseconds: ms > 0 ? ms : 180000);
  }

  Duration get _currentPosition {
    if (_isRealVideoReady && _controller != null) {
      return _controller!.value.position;
    }
    return _demoPosition;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _expandCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
      value: widget.allowMiniPlayer ? 0.0 : 1.0,
    );
    if (widget.allowMiniPlayer) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _expandCtrl.animateTo(1.0, curve: Curves.easeOutCubic);
        }
      });
    }
    _currentIndex = widget.initialIndex.clamp(0, widget.playlist.length - 1);
    _loadCurrentVideo();
  }

  @override
  void didUpdateWidget(covariant StudioYoutubePlayerScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.sessionId != oldWidget.sessionId) {
      _persistProgressNow();
      _isFullscreen = false;
      _miniSwipeDownDy = 0.0;
      _currentIndex = widget.initialIndex.clamp(0, widget.playlist.length - 1);
      _loadCurrentVideo();
      _expandCtrl.animateTo(1.0, curve: Curves.easeOutCubic);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final c = _controller;
    if (!_isRealVideoReady || c == null || !c.value.isInitialized) return;
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      if (c.value.isPlaying) {
        _resumeOnAppReturn = true;
        c.pause();
        if (mounted) setState(() => _isPlaying = false);
      }
    } else if (state == AppLifecycleState.resumed) {
      if (_resumeOnAppReturn) {
        _resumeOnAppReturn = false;
        c.play();
        if (mounted) setState(() => _isPlaying = true);
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _persistProgressNow();
    if (!kIsWeb && _isFullscreen) {
      SystemChrome.setPreferredOrientations(const []);
    }
    _expandCtrl.dispose();
    _demoTimer?.cancel();
    _hideControlsTimer?.cancel();
    _fitToastTimer?.cancel();
    _controller?.dispose();
    super.dispose();
  }

  void _minimizeOrClose() {
    if (_isFullscreen) {
      _toggleFullscreen();
      return;
    }
    if (widget.allowMiniPlayer) {
      _persistProgressNow();
      setState(() => _showControls = false);
      _expandCtrl.animateTo(0.0, curve: Curves.easeOutCubic);
    } else {
      _persistProgressNow();
      if (widget.onClose != null) {
        widget.onClose!();
      } else {
        Navigator.of(context).pop();
      }
    }
  }

  void _closePlayer() {
    _persistProgressNow();
    if (widget.onClose != null) {
      widget.onClose!();
    } else {
      Navigator.of(context).pop();
    }
  }

  void _persistProgressNow() {
    final posMs = _currentPosition.inMilliseconds;
    widget.state.saveWatchProgress(
      folderName: widget.sourceFolderName,
      fileId: _currentFile.id,
      positionMs: posMs,
    );
  }

  void _maybePersistProgress() {
    final sec = _currentPosition.inSeconds;
    if ((sec - _lastSavedSec).abs() >= 4) {
      _lastSavedSec = sec;
      _persistProgressNow();
    }
  }

  Future<void> _loadCurrentVideo() async {
    _demoTimer?.cancel();
    await _controller?.dispose();
    _controller = null;
    _isRealVideoReady = false;

    final file = _currentFile;
    final savedMs = widget.state.watchProgressMs(file.id);
    final estTotalMs = file.durationMs ?? ((file.duration ?? 180) * 1000);
    final startMs = (savedMs > 0 && savedMs < estTotalMs - 3000) ? savedMs : 0;

    _demoPosition = Duration(milliseconds: startMs);
    _lastSavedSec = startMs ~/ 1000;
    _isPlaying = true;
    _showControls = true;
    if (mounted) setState(() {});

    // Mark as last watched in this folder immediately
    widget.state.saveWatchProgress(
      folderName: widget.sourceFolderName,
      fileId: file.id,
      positionMs: startMs,
    );

    if (_isDemoAsset || !file.downloadUrl.startsWith('http')) {
      _startDemoTicker();
      _scheduleHideControls();
      return;
    }

    try {
      final headers = widget.state.hfToken.isNotEmpty
          ? {'Authorization': 'Bearer ${widget.state.hfToken.trim()}'}
          : <String, String>{};
      final ctrl = VideoPlayerController.networkUrl(
        Uri.parse(file.downloadUrl),
        httpHeaders: headers,
      );
      _controller = ctrl;
      await ctrl.initialize();
      if (startMs > 0 &&
          startMs < ctrl.value.duration.inMilliseconds - 3000) {
        await ctrl.seekTo(Duration(milliseconds: startMs));
      }
      await ctrl.setPlaybackSpeed(_playbackSpeed);
      await ctrl.play();
      ctrl.addListener(_onRealVideoTick);
      if (mounted) {
        setState(() {
          _isRealVideoReady = true;
          _isPlaying = true;
        });
      }
      _scheduleHideControls();
    } catch (_) {
      _startDemoTicker();
    }
  }

  void _onRealVideoTick() {
    if (!mounted || _controller == null) return;
    final v = _controller!.value;
    _maybePersistProgress();
    if (v.isInitialized &&
        v.duration > Duration.zero &&
        v.position >= v.duration - const Duration(milliseconds: 250)) {
      if (_autoplayNext && _currentIndex + 1 < widget.playlist.length) {
        _switchTo(_currentIndex + 1);
        return;
      }
    }
    setState(() => _isPlaying = v.isPlaying);
  }

  void _startDemoTicker() {
    _demoTimer?.cancel();
    _demoTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (!mounted || !_isPlaying || _isScrubbing) return;
      final stepMs = (500 * _playbackSpeed).round();
      final next = _demoPosition + Duration(milliseconds: stepMs);
      if (next >= _totalDuration) {
        if (_autoplayNext && _currentIndex + 1 < widget.playlist.length) {
          _switchTo(_currentIndex + 1);
        } else {
          setState(() {
            _demoPosition = _totalDuration;
            _isPlaying = false;
          });
          _persistProgressNow();
        }
      } else {
        setState(() => _demoPosition = next);
        _maybePersistProgress();
      }
    });
  }

  void _scheduleHideControls() {
    _hideControlsTimer?.cancel();
    _hideControlsTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && _isPlaying && !_isScrubbing) {
        setState(() => _showControls = false);
      }
    });
  }

  void _toggleControls() {
    setState(() => _showControls = !_showControls);
    if (_showControls) _scheduleHideControls();
  }

  void _togglePlayPause() {
    if (_isRealVideoReady && _controller != null) {
      if (_controller!.value.isPlaying) {
        _controller!.pause();
        setState(() => _isPlaying = false);
        _persistProgressNow();
      } else {
        _controller!.play();
        setState(() => _isPlaying = true);
        _scheduleHideControls();
      }
    } else {
      setState(() => _isPlaying = !_isPlaying);
      if (_isPlaying) {
        _scheduleHideControls();
      } else {
        _persistProgressNow();
      }
    }
  }

  void _seekTo(Duration target) {
    final clamped = Duration(
      milliseconds:
          target.inMilliseconds.clamp(0, _totalDuration.inMilliseconds),
    );
    if (_isRealVideoReady && _controller != null) {
      _controller!.seekTo(clamped);
    } else {
      setState(() => _demoPosition = clamped);
    }
    _persistProgressNow();
  }

  void _seekBy(int seconds) {
    _seekTo(_currentPosition + Duration(seconds: seconds));
    _scheduleHideControls();
  }

  void _cycleSpeed() {
    final idx = _speeds.indexOf(_playbackSpeed);
    final next = _speeds[(idx + 1) % _speeds.length];
    setState(() => _playbackSpeed = next);
    if (_isRealVideoReady && _controller != null) {
      _controller!.setPlaybackSpeed(next);
    }
  }

  void _switchTo(int index) {
    if (index < 0 || index >= widget.playlist.length) return;
    _persistProgressNow();
    setState(() => _currentIndex = index);
    _loadCurrentVideo();
  }

  void _toggleFullscreen() {
    final next = !_isFullscreen;
    setState(() {
      _isFullscreen = next;
      if (!next) _fillFullscreen = false;
      _showControls = true;
    });
    if (!kIsWeb) {
      if (next) {
        if (_videoAspectRatio < 1.0) {
          SystemChrome.setPreferredOrientations(const [
            DeviceOrientation.portraitUp,
            DeviceOrientation.portraitDown,
          ]);
        } else {
          SystemChrome.setPreferredOrientations(const [
            DeviceOrientation.landscapeLeft,
            DeviceOrientation.landscapeRight,
          ]);
        }
      } else {
        SystemChrome.setPreferredOrientations(const []);
      }
    }
    _scheduleHideControls();
  }

  void _setFillMode(bool fill) {
    if (_fillFullscreen == fill) return;
    HapticFeedback.selectionClick();
    _fitToastTimer?.cancel();
    setState(() {
      _fillFullscreen = fill;
      _fitToast = fill ? 'Zoomed to fill' : 'Original fit';
    });
    _fitToastTimer = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) setState(() => _fitToast = null);
    });
  }

  String _cleanTitle(String filename) {
    final dot = filename.lastIndexOf('.');
    final base = dot > 0 ? filename.substring(0, dot) : filename;
    return base.replaceAll('_', ' ').trim();
  }

  String _fmt(Duration d) {
    final totalSec = d.inSeconds.clamp(0, 864000);
    final h = totalSec ~/ 3600;
    final m = (totalSec % 3600) ~/ 60;
    final s = totalSec % 60;
    if (h > 0) {
      return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  Widget _thumbFor(CloudFile f, AppPalette palette) {
    final t = f.thumbnailUrl ?? '';
    if (t.startsWith('assets/')) {
      return Image.asset(t, fit: BoxFit.cover);
    }
    if (f.isVideo) {
      return VideoThumbnailWidget(file: f, hfToken: widget.state.hfToken);
    }
    final u = t.isNotEmpty ? t : f.downloadUrl;
    if (u.startsWith('assets/')) return Image.asset(u, fit: BoxFit.cover);
    return Image.network(
      u,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => Container(color: palette.secondarySurface),
    );
  }

  Widget _buildPlayerStage(
    BuildContext context,
    AppPalette palette,
    CloudFile file,
    int totalMs,
    double progress,
  ) {
    return GestureDetector(
      onTap: _toggleControls,
      onScaleUpdate: _isFullscreen
          ? (details) {
              if (details.pointerCount < 2) return;
              if (details.scale > 1.18) {
                _setFillMode(true);
              } else if (details.scale < 0.85) {
                _setFillMode(false);
              }
            }
          : null,
      onVerticalDragUpdate: widget.allowMiniPlayer && !_isFullscreen
          ? (details) {
              final h = MediaQuery.of(context).size.height;
              if (h <= 0) return;
              final next = (_expandCtrl.value - details.delta.dy / (h * 0.55))
                  .clamp(0.0, 1.0);
              _expandCtrl.value = next;
            }
          : null,
      onVerticalDragEnd: widget.allowMiniPlayer && !_isFullscreen
          ? (details) {
              final vy = details.primaryVelocity ?? 0;
              if (vy > 360 || _expandCtrl.value < 0.72) {
                _minimizeOrClose();
              } else {
                _expandCtrl.animateTo(1.0, curve: Curves.easeOutCubic);
              }
            }
          : null,
      child: Container(
        color: Colors.black,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (_isRealVideoReady && _controller != null)
              ClipRect(
                child: FittedBox(
                  fit: _isFullscreen && _fillFullscreen
                      ? BoxFit.cover
                      : BoxFit.contain,
                  child: SizedBox(
                    width: _controller!.value.size.width,
                    height: _controller!.value.size.height,
                    child: VideoPlayer(_controller!),
                  ),
                ),
              )
            else
              ClipRect(
                child: FittedBox(
                  fit: _isFullscreen && !_fillFullscreen
                      ? BoxFit.contain
                      : BoxFit.cover,
                  child: SizedBox(
                    width: 1600,
                    height: 900,
                    child: _thumbFor(file, palette),
                  ),
                ),
              ),

            if (_fitToast != null)
              Positioned(
                top: 48,
                left: 0,
                right: 0,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      _fitToast!,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),

            AnimatedOpacity(
              opacity: _showControls ? 1.0 : 0.0,
              duration: const Duration(milliseconds: 180),
              child: IgnorePointer(
                ignoring: !_showControls,
                child: Container(
                  color: Colors.black.withValues(alpha: 0.44),
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(4, 2, 12, 0),
                        child: Row(
                          children: [
                            IconButton(
                              icon: Icon(
                                _isFullscreen
                                    ? CupertinoIcons.chevron_back
                                    : CupertinoIcons.chevron_down,
                                color: Colors.white,
                                size: 21,
                              ),
                              onPressed: _minimizeOrClose,
                            ),
                            if (_isFullscreen)
                              Expanded(
                                child: Text(
                                  _cleanTitle(file.filename),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              )
                            else
                              const Spacer(),
                            if (_isFullscreen) ...[
                              GestureDetector(
                                onTap: () => _setFillMode(!_fillFullscreen),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 6),
                                  child: Text(
                                    _fillFullscreen ? 'Fill' : 'Fit',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                              GestureDetector(
                                onTap: _cycleSpeed,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 6),
                                  child: Text(
                                    '${_playbackSpeed}x',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                            GestureDetector(
                              onTap: () => setState(
                                  () => _autoplayNext = !_autoplayNext),
                              child: Container(
                                width: 30,
                                height: 16,
                                padding: const EdgeInsets.all(2),
                                decoration: BoxDecoration(
                                  color: _autoplayNext
                                      ? Colors.white
                                      : Colors.white30,
                                  borderRadius: BorderRadius.circular(99),
                                ),
                                child: Align(
                                  alignment: _autoplayNext
                                      ? Alignment.centerRight
                                      : Alignment.centerLeft,
                                  child: Container(
                                    width: 12,
                                    height: 12,
                                    decoration: BoxDecoration(
                                      color: _autoplayNext
                                          ? Colors.black
                                          : Colors.white70,
                                      shape: BoxShape.circle,
                                    ),
                                    child: Icon(
                                      CupertinoIcons.play_fill,
                                      size: 7,
                                      color: _autoplayNext
                                          ? Colors.white
                                          : Colors.black,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Spacer(),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          IconButton(
                            icon: Icon(
                              CupertinoIcons.backward_end_fill,
                              color: _currentIndex > 0
                                  ? Colors.white
                                  : Colors.white38,
                              size: 20,
                            ),
                            onPressed: _currentIndex > 0
                                ? () => _switchTo(_currentIndex - 1)
                                : null,
                          ),
                          const SizedBox(width: 4),
                          IconButton(
                            icon: const Icon(
                              CupertinoIcons.gobackward_10,
                              color: Colors.white,
                              size: 22,
                            ),
                            onPressed: () => _seekBy(-10),
                          ),
                          const SizedBox(width: 10),
                          GestureDetector(
                            onTap: _togglePlayPause,
                            child: Container(
                              width: 50,
                              height: 50,
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.56),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                _isPlaying
                                    ? CupertinoIcons.pause_fill
                                    : CupertinoIcons.play_fill,
                                color: Colors.white,
                                size: 24,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          IconButton(
                            icon: const Icon(
                              CupertinoIcons.goforward_10,
                              color: Colors.white,
                              size: 22,
                            ),
                            onPressed: () => _seekBy(10),
                          ),
                          const SizedBox(width: 4),
                          IconButton(
                            icon: Icon(
                              CupertinoIcons.forward_end_fill,
                              color:
                                  _currentIndex + 1 < widget.playlist.length
                                      ? Colors.white
                                      : Colors.white38,
                              size: 20,
                            ),
                            onPressed:
                                _currentIndex + 1 < widget.playlist.length
                                    ? () => _switchTo(_currentIndex + 1)
                                    : null,
                          ),
                        ],
                      ),
                      const Spacer(),
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                            12, 0, 10, _isFullscreen ? 18 : 8),
                        child: Row(
                          children: [
                            Text(
                              _fmt(_currentPosition),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              ' / ${_fmt(_totalDuration)}',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.65),
                                fontSize: 11.5,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const Spacer(),
                            GestureDetector(
                              onTap: _toggleFullscreen,
                              child: Padding(
                                padding: const EdgeInsets.all(4),
                                child: Icon(
                                  _isFullscreen
                                      ? CupertinoIcons.fullscreen_exit
                                      : CupertinoIcons.fullscreen,
                                  color: Colors.white,
                                  size: 18,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Edge-to-Edge Flush YouTube Red Progress Scrubber
            Positioned(
              left: 0,
              right: 0,
              bottom: _isFullscreen ? 6 : 0,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth;
                  void scrubAt(double dx) {
                    final frac = (dx / width).clamp(0.0, 1.0);
                    _seekTo(Duration(milliseconds: (frac * totalMs).round()));
                  }

                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (d) => scrubAt(d.localPosition.dx),
                    onHorizontalDragStart: (d) {
                      setState(() {
                        _isScrubbing = true;
                        _showControls = true;
                      });
                      scrubAt(d.localPosition.dx);
                    },
                    onHorizontalDragUpdate: (d) =>
                        scrubAt(d.localPosition.dx),
                    onHorizontalDragEnd: (_) {
                      setState(() => _isScrubbing = false);
                      _scheduleHideControls();
                    },
                    child: SizedBox(
                      height: 14,
                      child: Stack(
                        alignment: Alignment.bottomLeft,
                        children: [
                          Container(
                            height: _showControls || _isScrubbing ? 3 : 2,
                            width: width,
                            color: Colors.white24,
                          ),
                          Container(
                            height: _showControls || _isScrubbing ? 3 : 2,
                            width: width * progress,
                            color: _ytRed,
                          ),
                          if (_showControls || _isScrubbing)
                            Positioned(
                              left: (width * progress - 5)
                                  .clamp(0.0, width - 10),
                              bottom: -3.5,
                              child: Container(
                                width: 10,
                                height: 10,
                                decoration: const BoxDecoration(
                                  color: _ytRed,
                                  shape: BoxShape.circle,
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
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final isDark = palette.isDark;
    final file = _currentFile;
    final totalMs = _totalDuration.inMilliseconds.clamp(1, 1 << 30);
    final posMs = _currentPosition.inMilliseconds.clamp(0, totalMs);
    final progress = (posMs / totalMs).clamp(0.0, 1.0);
    final chipBg = isDark ? _ytChipBg : palette.secondarySurface;

    // REAL IN-PLACE YOUTUBE FULLSCREEN MODE (Edge-to-edge when Fill is active)
    if (_isFullscreen) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          top: !_fillFullscreen,
          bottom: !_fillFullscreen,
          left: !_fillFullscreen,
          right: !_fillFullscreen,
          child: _buildPlayerStage(context, palette, file, totalMs, progress),
        ),
      );
    }

    final fullView = Scaffold(
      backgroundColor: isDark ? _ytBg : palette.background,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            // 1. PINNED AUTO-ADAPTIVE YOUTUBE VIDEO PLAYER (9:16 -> 4:5, 16:9 / 19.5:9 / 21:9 natural)
            AspectRatio(
              aspectRatio: _portraitStageAspectRatio,
              child:
                  _buildPlayerStage(context, palette, file, totalMs, progress),
            ),

            // 2. SCROLLABLE DETAILS, EPISODES & UP NEXT QUEUE
            Expanded(
              child: ListView(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 36),
                children: [
                  Text(
                    _cleanTitle(file.filename),
                    style: TextStyle(
                      color: palette.primaryText,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      height: 1.24,
                      letterSpacing: -0.25,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    '${widget.folderName} · ${file.formattedSize} · ${DateFormat('d MMM yyyy').format(file.createdAt)}',
                    style: TextStyle(
                      color: palette.mutedText,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 14),

                  Row(
                    children: [
                      ClipOval(
                        child: SizedBox(
                          width: 34,
                          height: 34,
                          child: _thumbFor(widget.playlist.first, palette),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.folderName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: palette.primaryText,
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              widget.isSeries
                                  ? '${widget.playlist.length} episodes'
                                  : '${widget.playlist.length} videos',
                              style: TextStyle(
                                color: palette.mutedText,
                                fontSize: 11.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      _ytChip(
                        icon: widget.state.isStudioFavorite(file.id)
                            ? CupertinoIcons.heart_fill
                            : CupertinoIcons.heart,
                        iconColor: widget.state.isStudioFavorite(file.id)
                            ? const Color(0xFFFF453A)
                            : palette.primaryText,
                        label: widget.state.isStudioFavorite(file.id)
                            ? 'Favorited'
                            : 'Favorite',
                        bg: chipBg,
                        palette: palette,
                        onTap: () {
                          widget.state.toggleStudioFavorite(file.id);
                          setState(() {});
                        },
                      ),
                      const SizedBox(width: 8),
                      _ytChip(
                        icon: CupertinoIcons.speedometer,
                        label: '${_playbackSpeed}x',
                        bg: chipBg,
                        palette: palette,
                        onTap: _cycleSpeed,
                      ),
                    ],
                  ),

                  if (widget.isSeries) ...[
                    const SizedBox(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Select episode',
                          style: TextStyle(
                            color: palette.primaryText,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          '${_currentIndex + 1} / ${widget.playlist.length}',
                          style: TextStyle(
                            color: palette.mutedText,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 50,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: widget.playlist.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 8),
                        itemBuilder: (_, idx) {
                          final active = idx == _currentIndex;
                          return GestureDetector(
                            onTap: () => _switchTo(idx),
                            child: Container(
                              width: 50,
                              decoration: BoxDecoration(
                                color: isDark
                                    ? const Color(0xFF1A1A1E)
                                    : palette.secondarySurface,
                                borderRadius: BorderRadius.circular(8),
                                border: active
                                    ? Border.all(
                                        color: _cinemaAccent, width: 1.4)
                                    : null,
                              ),
                              child: Stack(
                                children: [
                                  Center(
                                    child: Text(
                                      '${idx + 1}',
                                      style: TextStyle(
                                        color: active
                                            ? _cinemaAccent
                                            : palette.primaryText,
                                        fontSize: 15,
                                        fontWeight: active
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                  if (active)
                                    const Positioned(
                                      bottom: 4,
                                      left: 6,
                                      child: Icon(
                                        CupertinoIcons.chart_bar_fill,
                                        size: 10,
                                        color: _cinemaAccent,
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

                  const SizedBox(height: 22),

                  Text(
                    'Up Next',
                    style: TextStyle(
                      color: palette.primaryText,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 12),
                  for (int i = 0; i < widget.playlist.length; i++) ...[
                    Builder(
                      builder: (ctx) {
                        final item = widget.playlist[i];
                        final isNow = i == _currentIndex;
                        return GestureDetector(
                          onTap: () => _switchTo(i),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: SizedBox(
                                  width: 144,
                                  height: 81,
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      _thumbFor(item, palette),
                                      if (isNow)
                                        Container(
                                          color: Colors.black
                                              .withValues(alpha: 0.48),
                                          child: const Center(
                                            child: Icon(
                                              CupertinoIcons.chart_bar_fill,
                                              color: Colors.white,
                                              size: 18,
                                            ),
                                          ),
                                        ),
                                      if (item.formattedDuration != '0:00')
                                        Positioned(
                                          right: 6,
                                          bottom: 5,
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 5, vertical: 1.5),
                                            decoration: BoxDecoration(
                                              color: Colors.black
                                                  .withValues(alpha: 0.8),
                                              borderRadius:
                                                  BorderRadius.circular(4),
                                            ),
                                            child: Text(
                                              item.formattedDuration,
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 10,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      _cleanTitle(item.filename),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: palette.primaryText,
                                        fontSize: 13.5,
                                        fontWeight: isNow
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                        height: 1.28,
                                      ),
                                    ),
                                    const SizedBox(height: 5),
                                    Text(
                                      '${widget.folderName} · ${item.formattedSize}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: palette.mutedText,
                                        fontSize: 11.5,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 14),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );

    if (!widget.allowMiniPlayer) return fullView;

    // SMOOTH YOUTUBE EXPAND / MINIMIZE OVERLAY + SWIPE-TO-DISMISS MINI PLAYER
    return AnimatedBuilder(
      animation: _expandCtrl,
      builder: (context, _) {
        final t = _expandCtrl.value;
        final isMinimized = t < 0.04;
        final screenH = MediaQuery.of(context).size.height;

        return Stack(
          children: [
            // Expanded YouTube Player (glides smoothly up/down)
            if (!isMinimized)
              Positioned.fill(
                child: Transform.translate(
                  offset: Offset(0, (1.0 - t) * (screenH - 64)),
                  child: Opacity(
                    opacity: t.clamp(0.0, 1.0),
                    child: fullView,
                  ),
                ),
              ),

            // Minimized YouTube Mini Player Bar (swipe left/right or down to dismiss!)
            if (t < 0.35)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Opacity(
                  opacity: ((0.35 - t) / 0.35).clamp(0.0, 1.0),
                  child: SafeArea(
                    top: false,
                    child: Transform.translate(
                      offset: Offset(0, _miniSwipeDownDy),
                      child: Dismissible(
                        key: ValueKey('mini_${widget.sessionId}_${file.id}'),
                        direction: DismissDirection.horizontal,
                        onDismissed: (_) => _closePlayer(),
                        child: GestureDetector(
                          onTap: () => _expandCtrl.animateTo(
                            1.0,
                            curve: Curves.easeOutCubic,
                          ),
                          onVerticalDragUpdate: (d) {
                            if (d.delta.dy < -4 && _miniSwipeDownDy == 0) {
                              _expandCtrl.animateTo(
                                1.0,
                                curve: Curves.easeOutCubic,
                              );
                            } else if (d.delta.dy > 0 || _miniSwipeDownDy > 0) {
                              setState(() {
                                _miniSwipeDownDy =
                                    (_miniSwipeDownDy + d.delta.dy)
                                        .clamp(0.0, 120.0);
                              });
                            }
                          },
                          onVerticalDragEnd: (d) {
                            if (_miniSwipeDownDy > 38 ||
                                (d.primaryVelocity ?? 0) > 320) {
                              _closePlayer();
                            } else {
                              setState(() => _miniSwipeDownDy = 0.0);
                            }
                          },
                          child: Material(
                            color: isDark
                                ? const Color(0xFF18181B)
                                : palette.background,
                            elevation: 14,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  height: 0.6,
                                  color: palette.border,
                                ),
                                SizedBox(
                                  height: 60,
                                  child: Row(
                                    children: [
                                      // Live 16:9 Mini Video Preview
                                      SizedBox(
                                        width: 106,
                                        height: 60,
                                        child: Container(
                                          color: Colors.black,
                                          child: _isRealVideoReady &&
                                                  _controller != null
                                              ? FittedBox(
                                                  fit: BoxFit.cover,
                                                  clipBehavior: Clip.hardEdge,
                                                  child: SizedBox(
                                                    width: _controller!
                                                        .value.size.width,
                                                    height: _controller!
                                                        .value.size.height,
                                                    child: VideoPlayer(
                                                        _controller!),
                                                  ),
                                                )
                                              : _thumbFor(file, palette),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              _cleanTitle(file.filename),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: palette.primaryText,
                                                fontSize: 13,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              widget.folderName,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: palette.mutedText,
                                                fontSize: 11.5,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      IconButton(
                                        icon: Icon(
                                          _isPlaying
                                              ? CupertinoIcons.pause_fill
                                              : CupertinoIcons.play_fill,
                                          color: palette.primaryText,
                                          size: 20,
                                        ),
                                        onPressed: _togglePlayPause,
                                      ),
                                      IconButton(
                                        icon: Icon(
                                          CupertinoIcons.xmark,
                                          color: palette.secondaryText,
                                          size: 18,
                                        ),
                                        onPressed: _closePlayer,
                                      ),
                                    ],
                                  ),
                                ),
                                // Flush 2px YouTube red progress bar
                                LayoutBuilder(
                                  builder: (_, c) => Stack(
                                    children: [
                                      Container(
                                        height: 2,
                                        width: c.maxWidth,
                                        color: palette.isDark
                                            ? Colors.white12
                                            : Colors.black12,
                                      ),
                                      Container(
                                        height: 2,
                                        width: c.maxWidth * progress,
                                        color: _ytRed,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _ytChip({
    required IconData icon,
    Color? iconColor,
    required String label,
    required Color bg,
    required AppPalette palette,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: iconColor ?? palette.primaryText),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: palette.primaryText,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
