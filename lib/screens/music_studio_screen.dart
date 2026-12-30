import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/cloud_file.dart';
import '../models/song_profile.dart';
import '../services/ai_enhanced_lrc_service.dart';
import '../services/bytex_audio_playback_service.dart';
import '../services/cloud_state.dart';
import '../services/device_performance_service.dart';
import '../services/music_catalog_sync_service.dart';
import '../services/worldwide_music_service.dart';
import '../services/social_media_download_service.dart';
import '../services/song_profile_service.dart';
import '../theme/app_tokens.dart';
import '../widgets/ai_smart_name_dialog.dart';
import '../widgets/edit_song_profile_dialog.dart';
import '../widgets/file_information_sheet.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/marquee_text.dart';
import '../widgets/lyrics_settings_dialog.dart';
import '../widgets/now_playing_sheet.dart';
import '../widgets/youtube_music_import_sheet.dart';
import 'friends_sharing_screen.dart';

/// Fresh CloudeX Music Studio:
/// - initialTab == 0 (from Home): Cinema Poster design
/// - initialTab == 2 (from Library): CloudeX Native OLED design
class MusicStudioScreen extends StatefulWidget {
  final int initialTab;

  const MusicStudioScreen({super.key, this.initialTab = 0});

  @override
  State<MusicStudioScreen> createState() => _MusicStudioScreenState();
}

class _MusicStudioScreenState extends State<MusicStudioScreen>
    with SingleTickerProviderStateMixin {
  final BytexAudioPlaybackService _playback =
      BytexAudioPlaybackService.instance;
  final TextEditingController _searchCtrl = TextEditingController();
  final ScrollController _musicScrollCtrl = ScrollController();
  late final AnimationController _playerAnim;

  late bool _isOledLibraryMode;
  String _libraryFilter = 'all'; // all | mp3 | flac | wav | m4a | favorites
  bool _studioFavoritesOnly = false;
  String _studioSection = 'all'; // all | favorites | albums | discover
  String? _selectedAlbumFilter;
  bool _catalogSyncedOnce = false;
  String _discoverPreset = 'global';
  final TextEditingController _discoverSearchCtrl = TextEditingController();
  List<WorldwideTrack> _discoverTracks = const [];
  final Map<String, List<WorldwideTrack>> _discoverHomeCharts = {};
  List<WorldwideTrack> _discoverRadioStations = const [];
  List<WorldwideTrack> _discoverRecents = const [];
  List<WorldwideTrack> _discoverSavedTracks = const [];
  List<RecommendedMusicPlaylist> _recommendedPlaylists = const [];
  List<WorldwideTrack> _recommendedSongs = const [];
  Set<String> _discoverFavoriteIds = <String>{};
  bool _showDiscoverFavorites = false;
  bool _showDiscoverPlaylists = false;
  String _musicTab = 'home';
  Map<String, List<WorldwideTrack>> _discoverPlaylists = {};
  WorldwideTrack? _discoverCatalogDetail;
  ({
    String title,
    String subtitle,
    String artworkUrl,
    List<WorldwideTrack> tracks,
    String? playlistName,
  })? _activeCollectionDetail;
  bool _discoverLoading = false;
  int _discoverLoadSeq = 0;
  int _worldwidePlayRequestSeq = 0;
  String? _resolvingTrackId;
  WorldwideTrack? _activeWorldwideTrack;
  final Set<String> _worldwideRecoveryAttempts = <String>{};
  Timer? _discoverDebounce;
  bool _showSearch = false;
  bool _selectionMode = false;
  final Set<String> _selectedIds = {};
  final Set<String> _hydratingBtxmIds = {};

  void _hydrateBtxmTracks(CloudState state, List<CloudFile> audioFiles) {
    for (final f in audioFiles) {
      if (!f.isBtxmPackage) continue;
      if (_hydratingBtxmIds.contains(f.id)) continue;
      if (BtxmPackageService.instance.getCached(f.id) != null) continue;
      _hydratingBtxmIds.add(f.id);
      BtxmPackageService.instance
          .ensureUnpacked(f, token: state.hfToken)
          .then((unpacked) {
        if (mounted && unpacked != null) {
          setState(() {});
        }
      });
    }
  }

  void _toggleSelection(String id) {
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

  static const String _lastPlayedPrefKey = 'music_studio_last_played_id';

  CloudFile? _currentFile;
  String? _lastPlayedId;
  bool _isPlaying = false;
  Duration _duration = Duration.zero;
  bool _isLoadingAudio = false;

  StreamSubscription? _durSub;
  StreamSubscription? _stateSub;
  StreamSubscription? _trackSub;
  StreamSubscription? _errorSub;

  @override
  void initState() {
    super.initState();
    _playerAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 340),
    );
    _isOledLibraryMode = widget.initialTab == 2;
    _studioSection = _isOledLibraryMode ? 'all' : 'discover';
    _currentFile = _playback.currentTrack;
    _lastPlayedId = _playback.currentTrack?.id;
    _isPlaying = _playback.isPlaying;
    _duration = _playback.duration;
    if (!_isOledLibraryMode) {
      unawaited(WorldwideMusicService.instance.warmEngine());
      unawaited(_loadDiscoverHomeCharts());
      unawaited(_loadDiscoverTracks());
    }
    _loadLastPlayedId();
    _loadDiscoverPreferences();
    _initAudioListeners();
    WidgetsBinding.instance
        .addPostFrameCallback((_) => _syncMusicCatalogFromCloud());
  }

  Future<void> _loadDiscoverTracks({String? query}) async {
    if (!mounted) return;
    final seq = ++_discoverLoadSeq;
    setState(() {
      _discoverLoading = true;
      if ((query ?? _discoverSearchCtrl.text).trim().isNotEmpty) {
        _showDiscoverFavorites = false;
        _showDiscoverPlaylists = false;
        _discoverCatalogDetail = null;
      }
    });
    try {
      final q = (query ?? _discoverSearchCtrl.text).trim();
      if (q.length >= 2) {
        unawaited(WorldwideMusicService.instance.recordSearchQuery(q));
      }
      final results = q.isNotEmpty
          ? await WorldwideMusicService.instance.searchWorldwide(q)
          : await _fetchDiscoverChartCached(_discoverPreset);
      if (mounted && seq == _discoverLoadSeq) {
        setState(() {
          _discoverTracks = results;
          _discoverLoading = false;
        });
        if (q.isEmpty) {
          unawaited(_loadDiscoverHomeCharts());
        } else if (q.length >= 3) {
          unawaited(_refreshRecommendedPlaylists());
        }
      }
    } catch (_) {
      if (mounted && seq == _discoverLoadSeq) {
        setState(() => _discoverLoading = false);
      }
    }
  }

  void _selectMusicTab(String tab) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _musicTab = tab;
      _discoverCatalogDetail = null;
      _activeCollectionDetail = null;
      if (tab != 'search') _discoverSearchCtrl.clear();
      _showDiscoverFavorites = false;
      _showDiscoverPlaylists = false;
      if (tab == 'radio') _discoverPreset = 'radio';
      if (tab == 'home' || tab == 'new') _discoverPreset = 'global';
    });
    // Always start from the very top when switching tabs
    if (_musicScrollCtrl.hasClients) {
      _musicScrollCtrl.jumpTo(0.0);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _musicScrollCtrl.hasClients) {
        _musicScrollCtrl.jumpTo(0.0);
      }
    });
    if (tab == 'radio' && _discoverRadioStations.isEmpty) {
      unawaited(_loadDiscoverHomeCharts());
    } else if (tab == 'home' || tab == 'new') {
      if (_discoverHomeCharts.isEmpty) unawaited(_loadDiscoverHomeCharts());
    }
  }

  void _openCollectionDetail({
    required String title,
    required String subtitle,
    required List<WorldwideTrack> tracks,
    String? artworkUrl,
    String? playlistName,
  }) {
    if (tracks.isEmpty && playlistName == null) return;
    final art = (artworkUrl != null && artworkUrl.isNotEmpty)
        ? artworkUrl
        : (tracks.isNotEmpty
            ? tracks
                .firstWhere((t) => t.artworkUrl.isNotEmpty,
                    orElse: () => tracks.first)
                .artworkUrl
            : '');
    setState(() {
      _activeCollectionDetail = (
        title: title,
        subtitle: subtitle,
        artworkUrl: art,
        tracks: List<WorldwideTrack>.from(tracks),
        playlistName: playlistName,
      );
    });
  }

  Future<void> _loadDiscoverPreferences() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final recentRaw =
          prefs.getStringList('discover_recent_tracks_v1') ?? const [];
      final savedRaw =
          prefs.getStringList('discover_saved_tracks_v1') ?? const [];
      final favoritesRaw =
          prefs.getStringList('discover_favorite_tracks_v1') ?? const [];
      final rawPlaylists = prefs.getString('discover_playlists_v1');
      final parsedPlaylists = <String, List<WorldwideTrack>>{};
      if (rawPlaylists != null) {
        final json = jsonDecode(rawPlaylists);
        if (json is Map) {
          for (final entry in json.entries) {
            if (entry.value is List) {
              parsedPlaylists[entry.key.toString()] = (entry.value as List)
                  .map((track) => _trackFromJson(jsonEncode(track)))
                  .whereType<WorldwideTrack>()
                  .toList();
            }
          }
        }
      }
      final recent =
          recentRaw.map(_trackFromJson).whereType<WorldwideTrack>().toList();
      final saved =
          savedRaw.map(_trackFromJson).whereType<WorldwideTrack>().toList();
      if (mounted) {
        setState(() {
          _discoverRecents = recent;
          _discoverSavedTracks = saved;
          _discoverFavoriteIds = favoritesRaw.toSet();
          _discoverPlaylists = parsedPlaylists;
        });
        unawaited(_refreshRecommendedPlaylists());
      }
    } catch (_) {}
  }

  Future<void> _refreshRecommendedPlaylists() async {
    try {
      final results = await Future.wait<dynamic>([
        WorldwideMusicService.instance.buildRecommendedSongs(
          recentTracks: _discoverRecents,
          favoriteTracks: _discoverSavedTracks,
          homeCharts: _discoverHomeCharts,
        ),
        WorldwideMusicService.instance.buildRecommendedPlaylists(
          recentTracks: _discoverRecents,
          favoriteTracks: _discoverSavedTracks,
          homeCharts: _discoverHomeCharts,
        ),
      ]);
      if (!mounted) return;
      final songs = results[0] as List<WorldwideTrack>;
      final recs = results[1] as List<RecommendedMusicPlaylist>;
      setState(() {
        if (songs.isNotEmpty) _recommendedSongs = songs;
        if (recs.isNotEmpty) _recommendedPlaylists = recs;
      });
    } catch (_) {}
  }

  WorldwideTrack? _trackFromJson(String raw) {
    try {
      final j = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      return WorldwideTrack(
        id: j['id'].toString(),
        title: j['title'].toString(),
        artist: j['artist'].toString(),
        album: j['album'].toString(),
        artworkUrl: (j['artworkUrl'] ?? '').toString(),
        previewUrl: (j['previewUrl'] ?? '').toString(),
        durationSec: (j['durationSec'] as num?)?.toInt() ?? 0,
        source: (j['source'] ?? 'itunes').toString(),
        youtubeVideoId: j['youtubeVideoId']?.toString(),
        catalogType: (j['catalogType'] ?? 'song').toString(),
        artistId: (j['artistId'] as num?)?.toInt(),
        collectionId: (j['collectionId'] as num?)?.toInt(),
        popularityScore: (j['popularityScore'] as num?)?.toInt() ?? 0,
        directFullStreamUrl: j['directFullStreamUrl']?.toString(),
        releaseDate: j['releaseDate'] != null
            ? DateTime.tryParse(j['releaseDate'].toString())
            : null,
        genre: j['genre']?.toString(),
      );
    } catch (_) {
      return null;
    }
  }

  Map<String, dynamic> _trackToJson(WorldwideTrack track) => {
        'id': track.id,
        'title': track.title,
        'artist': track.artist,
        'album': track.album,
        'artworkUrl': track.artworkUrl,
        'previewUrl': track.previewUrl,
        'durationSec': track.durationSec,
        'source': track.source,
        'youtubeVideoId': track.youtubeVideoId,
        'catalogType': track.catalogType,
        'artistId': track.artistId,
        'collectionId': track.collectionId,
        'popularityScore': track.popularityScore,
        if (track.source == 'audius')
          'directFullStreamUrl': track.directFullStreamUrl,
        if (track.releaseDate != null)
          'releaseDate': track.releaseDate!.toIso8601String(),
        if (track.genre != null) 'genre': track.genre,
      };

  static const Set<String> _editorialShelfIds = {
    'viral_hits',
    'best_of_year',
    'trending_now',
    'new_this_week',
    'kpop_essentials',
    'cpop_albums',
    'festive_current',
    'festive_christmas',
    'festive_raya',
    'festive_cny',
    'festive_deepavali',
    'festive_merdeka',
    'festive_feelgood',
  };

  Future<void> _loadDiscoverHomeCharts() async {
    const ids = [
      'new_releases',
      'global',
      'my',
      'cp',
      'kr',
      'cpop_albums',
      'kpop_essentials',
      'viral_hits',
      'best_of_year',
      'trending_now',
      'new_this_week',
      'festive_current',
      'id',
      'sg',
      'jp',
      'us',
      'gb',
      'radio',
    ];
    // Load primary hero shelves in parallel so Music Studio paints fast
    const fastHeroIds = ['new_releases', 'global', 'my', 'kr', 'cp'];
    await Future.wait(
      fastHeroIds.map((id) async {
        if (_discoverHomeCharts.containsKey(id)) return;
        try {
          final tracks = await _fetchDiscoverChartCached(id);
          if (!mounted || tracks.isEmpty) return;
          setState(() {
            _discoverHomeCharts[id] = tracks;
          });
        } catch (_) {}
      }),
    );
    final warmSeed = <WorldwideTrack>[
      ...(_discoverHomeCharts['new_releases'] ?? const []).take(3),
      ...(_discoverHomeCharts['my'] ?? const []).take(3),
      ...(_discoverHomeCharts['global'] ?? const []).take(2),
    ];
    if (warmSeed.isNotEmpty) {
      unawaited(
        WorldwideMusicService.instance.prefetchUpcomingTracks(
          warmSeed,
          -1,
          lookahead: 6,
        ),
      );
    }

    // Load remaining distinct editorial & country charts in parallel batches of 4
    final remaining = ids.where((x) => !fastHeroIds.contains(x)).toList();
    for (int i = 0; i < remaining.length; i += 4) {
      final batch = remaining.skip(i).take(4);
      await Future.wait(batch.map((id) async {
        if (_discoverHomeCharts.containsKey(id)) return;
        try {
          final tracks = await _fetchDiscoverChartCached(id);
          if (!mounted || tracks.isEmpty) return;
          setState(() {
            if (id == 'radio') _discoverRadioStations = tracks;
            _discoverHomeCharts[id] = tracks;
          });
        } catch (_) {}
      }));
    }
    unawaited(_refreshRecommendedPlaylists());
  }

  Future<List<WorldwideTrack>> _fetchDiscoverChartCached(String id) async {
    final prefs = await SharedPreferences.getInstance();
    final dataKey = 'discover_chart_${id}_json_v5';
    final timeKey = 'discover_chart_${id}_at_v5';
    final saved = prefs.getStringList(dataKey) ?? const [];
    final cached =
        saved.map(_trackFromJson).whereType<WorldwideTrack>().toList();
    final fetchedAt = prefs.getInt(timeKey) ?? 0;
    final fresh = cached.isNotEmpty &&
        DateTime.now().millisecondsSinceEpoch - fetchedAt <
            const Duration(hours: 6).inMilliseconds;
    if (cached.isNotEmpty) {
      if (!fresh) unawaited(_refreshDiscoverChartCache(id, dataKey, timeKey));
      return cached;
    }
    return _refreshDiscoverChartCache(id, dataKey, timeKey);
  }

  Future<List<WorldwideTrack>> _refreshDiscoverChartCache(
      String id, String dataKey, String timeKey) async {
    final tracks = id == 'radio'
        ? await WorldwideMusicService.instance.fetchMalaysiaRadio()
        : (id == 'new_releases'
            ? await WorldwideMusicService.instance.fetchNewReleases()
            : (_editorialShelfIds.contains(id)
                ? await WorldwideMusicService.instance.fetchEditorialShelf(id)
                : await WorldwideMusicService.instance.fetchChart(id)));
    if (tracks.isNotEmpty) {
      try {
        final prefs = await SharedPreferences.getInstance();
        final cacheLimit = id == 'radio' ? 500 : 100;
        await prefs.setStringList(
            dataKey,
            tracks
                .take(cacheLimit)
                .map((t) => jsonEncode(_trackToJson(t)))
                .toList());
        await prefs.setInt(timeKey, DateTime.now().millisecondsSinceEpoch);
      } catch (_) {}
    }
    return tracks;
  }

  void _scheduleStudioCloudBackup() {
    if (!mounted) return;
    try {
      final state = Provider.of<CloudState>(context, listen: false);
      if (state.repoId.isNotEmpty && state.hfToken.isNotEmpty) {
        MusicCatalogSyncService().scheduleStudioStateSyncUp(
          repoId: state.repoId,
          token: state.hfToken,
        );
      }
    } catch (_) {}
  }

  Future<void> _recordDiscoverTrack(WorldwideTrack track) async {
    final recent = [track, ..._discoverRecents.where((t) => t.id != track.id)]
        .take(16)
        .toList();
    setState(() => _discoverRecents = recent);
    unawaited(WorldwideMusicService.instance.recordTrackPlay(track, weight: 3));
    unawaited(_refreshRecommendedPlaylists());
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList('discover_recent_tracks_v1',
          recent.map((t) => jsonEncode(_trackToJson(t))).toList());
      _scheduleStudioCloudBackup();
    } catch (_) {}
  }

  Future<void> _toggleDiscoverFavorite(WorldwideTrack track) async {
    final ids = Set<String>.from(_discoverFavoriteIds);
    final added = ids.add(track.id);
    if (!added) ids.remove(track.id);
    setState(() => _discoverFavoriteIds = ids);
    if (added) {
      unawaited(
          WorldwideMusicService.instance.recordTrackPlay(track, weight: 5));
    }
    final tracks = <String, WorldwideTrack>{
      for (final t in _discoverSavedTracks) t.id: t,
      for (final t in _discoverRecents) t.id: t,
      for (final t in _discoverTracks) t.id: t,
      for (final list in _discoverHomeCharts.values)
        for (final t in list) t.id: t,
      track.id: track,
    };
    final saved =
        ids.where(tracks.containsKey).map((id) => tracks[id]!).toList();
    setState(() => _discoverSavedTracks = saved);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList('discover_favorite_tracks_v1', ids.toList());
      await prefs.setStringList('discover_saved_tracks_v1',
          saved.map((t) => jsonEncode(_trackToJson(t))).toList());
      _scheduleStudioCloudBackup();
    } catch (_) {}
  }

  Future<void> _saveDiscoverPlaylists() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
          'discover_playlists_v1',
          jsonEncode(
            _discoverPlaylists.map((name, tracks) =>
                MapEntry(name, tracks.map(_trackToJson).toList())),
          ));
      _scheduleStudioCloudBackup();
    } catch (_) {}
  }

  Future<void> _createDiscoverPlaylist({
    WorldwideTrack? track,
    bool openAfterCreate = true,
  }) async {
    final palette = AppPalette.of(context);
    final controller = TextEditingController();
    final name = await showCupertinoDialog<String>(
      context: context,
      builder: (dialogContext) => CupertinoAlertDialog(
        title: const Text('New Playlist'),
        content: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: CupertinoTextField(
            controller: controller,
            autofocus: true,
            maxLength: 48,
            placeholder: 'Playlist name',
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () =>
                Navigator.pop(dialogContext, controller.text.trim()),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    controller.dispose();
    final clean = name?.trim();
    if (clean == null || clean.isEmpty || !mounted) return;
    final initialTracks =
        track == null ? <WorldwideTrack>[] : <WorldwideTrack>[track];
    setState(() {
      if (_discoverPlaylists.containsKey(clean) && track != null) {
        final list = _discoverPlaylists[clean]!;
        if (!list.any((t) => t.id == track.id)) {
          _discoverPlaylists[clean] = [...list, track];
        }
      } else {
        _discoverPlaylists.putIfAbsent(clean, () => initialTracks);
      }
    });
    await _saveDiscoverPlaylists();
    if (!mounted) return;
    final currentList = _discoverPlaylists[clean] ?? initialTracks;
    if (openAfterCreate && track == null) {
      _openCollectionDetail(
        title: clean,
        subtitle: 'Playlist · ${currentList.length} songs',
        tracks: currentList,
        playlistName: clean,
      );
    } else if (track != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: palette.primaryAccent,
          content: Text('Added "${track.title}" to "$clean".'),
        ),
      );
    }
  }

  Future<void> _addDiscoverTrackToPlaylist(WorldwideTrack track) async {
    if (_discoverPlaylists.isEmpty) {
      await _createDiscoverPlaylist(track: track, openAfterCreate: false);
      return;
    }
    final palette = AppPalette.of(context);
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: palette.secondarySurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 38,
                height: 4,
                margin: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(
                  color: palette.mutedText.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              ListTile(
                title: Text(
                  'Add "${track.title}" to Playlist',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.primaryText,
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                  ),
                ),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final entry in _discoverPlaylists.entries)
                      ListTile(
                        leading: Icon(
                          entry.value.any((item) => item.id == track.id)
                              ? CupertinoIcons.checkmark_circle_fill
                              : CupertinoIcons.music_note_list,
                          color: entry.value.any((item) => item.id == track.id)
                              ? const Color(0xFF0A84FF)
                              : palette.primaryText,
                        ),
                        title: Text(
                          entry.key,
                          style: TextStyle(
                            color: palette.primaryText,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          '${entry.value.length} songs',
                          style: TextStyle(color: palette.mutedText),
                        ),
                        onTap: () {
                          Navigator.pop(sheetContext);
                          if (entry.value.any((item) => item.id == track.id)) {
                            _showCleanAudioNotice(
                                '"${track.title}" is already in "${entry.key}".');
                            return;
                          }
                          final updated = [...entry.value, track];
                          setState(() {
                            _discoverPlaylists[entry.key] = updated;
                            if (_activeCollectionDetail?.playlistName ==
                                entry.key) {
                              _openCollectionDetail(
                                title: entry.key,
                                subtitle: 'Playlist · ${updated.length} songs',
                                tracks: updated,
                                playlistName: entry.key,
                              );
                            }
                          });
                          unawaited(_saveDiscoverPlaylists());
                          _showCleanAudioNotice(
                              'Added "${track.title}" to "${entry.key}".');
                        },
                      ),
                    ListTile(
                      leading: const Icon(
                        CupertinoIcons.add_circled_solid,
                        color: Color(0xFF0A84FF),
                      ),
                      title: const Text(
                        'New Playlist…',
                        style: TextStyle(
                          color: Color(0xFF0A84FF),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      onTap: () {
                        Navigator.pop(sheetContext);
                        unawaited(_createDiscoverPlaylist(
                          track: track,
                          openAfterCreate: false,
                        ));
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showAddSongsToPlaylistPicker(String playlistName) async {
    final palette = AppPalette.of(context);
    final searchCtrl = TextEditingController();
    List<WorldwideTrack> pool = [
      ..._discoverRecents,
      ..._discoverSavedTracks,
      ...(_discoverHomeCharts['my'] ?? const []),
      ...(_discoverHomeCharts['global'] ?? const []),
    ];
    final seenPool = <String>{};
    pool = pool.where((t) => seenPool.add(t.id)).toList();
    bool searching = false;
    Timer? debounce;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: palette.secondarySurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final currentTracks =
              _discoverPlaylists[playlistName] ?? const <WorldwideTrack>[];
          final existingIds = currentTracks.map((t) => t.id).toSet();
          return SafeArea(
            child: SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.78,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 14, 12, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Add Songs to "$playlistName"',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: palette.primaryText,
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        CupertinoButton(
                          padding: EdgeInsets.zero,
                          onPressed: () => Navigator.pop(sheetCtx),
                          child: const Text('Done'),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                    child: CupertinoSearchTextField(
                      controller: searchCtrl,
                      placeholder: 'Search any song or artist…',
                      style: TextStyle(color: palette.primaryText),
                      onChanged: (val) {
                        debounce?.cancel();
                        debounce =
                            Timer(const Duration(milliseconds: 350), () async {
                          final q = val.trim();
                          if (q.isEmpty) return;
                          setModalState(() => searching = true);
                          final hits = await WorldwideMusicService.instance
                              .searchWorldwide(q);
                          if (ctx.mounted) {
                            setModalState(() {
                              pool = hits
                                  .where((t) => t.catalogType == 'song')
                                  .toList();
                              searching = false;
                            });
                          }
                        });
                      },
                    ),
                  ),
                  if (searching)
                    const Expanded(
                      child: Center(child: CupertinoActivityIndicator()),
                    )
                  else
                    Expanded(
                      child: ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                        itemCount: pool.length,
                        separatorBuilder: (_, __) => Divider(
                          height: 1,
                          color: palette.border.withValues(alpha: 0.4),
                        ),
                        itemBuilder: (_, idx) {
                          final song = pool[idx];
                          final added = existingIds.contains(song.id);
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: SizedBox(
                                width: 44,
                                height: 44,
                                child: song.artworkUrl.isNotEmpty
                                    ? CachedNetworkImage(
                                        imageUrl: song.artworkUrl,
                                        fit: BoxFit.cover,
                                      )
                                    : Container(color: palette.primarySurface),
                              ),
                            ),
                            title: Text(
                              song.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: palette.primaryText,
                                fontWeight: FontWeight.w600,
                                fontSize: 14,
                              ),
                            ),
                            subtitle: Text(
                              song.artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: palette.mutedText,
                                fontSize: 12.5,
                              ),
                            ),
                            trailing: IconButton(
                              onPressed: () {
                                final cur = List<WorldwideTrack>.from(
                                    _discoverPlaylists[playlistName] ??
                                        const []);
                                if (added) {
                                  cur.removeWhere((t) => t.id == song.id);
                                } else {
                                  cur.add(song);
                                }
                                setState(() {
                                  _discoverPlaylists[playlistName] = cur;
                                  if (_activeCollectionDetail?.playlistName ==
                                      playlistName) {
                                    _openCollectionDetail(
                                      title: playlistName,
                                      subtitle:
                                          'Playlist · ${cur.length} songs',
                                      tracks: cur,
                                      playlistName: playlistName,
                                    );
                                  }
                                });
                                setModalState(() {});
                                unawaited(_saveDiscoverPlaylists());
                              },
                              icon: Icon(
                                added
                                    ? CupertinoIcons.checkmark_circle_fill
                                    : CupertinoIcons.plus_circle_fill,
                                color: added
                                    ? const Color(0xFF34C759)
                                    : const Color(0xFF0A84FF),
                                size: 24,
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
        },
      ),
    );
    debounce?.cancel();
    searchCtrl.dispose();
  }

  Future<void> _playWorldwideTrack(
    WorldwideTrack track, {
    List<WorldwideTrack>? queue,
  }) async {
    if (track.catalogType == 'artist' || track.catalogType == 'album') {
      await _openDiscoverCatalogEntry(track);
      return;
    }
    // Snapshot the exact queue BEFORE _recordDiscoverTrack mutates _discoverRecents!
    final queueSnapshot = (queue != null && queue.isNotEmpty)
        ? List<WorldwideTrack>.from(queue)
        : (_discoverTracks.isNotEmpty
            ? List<WorldwideTrack>.from(_discoverTracks)
            : List<WorldwideTrack>.from(
                _discoverHomeCharts['global'] ?? _discoverRecents));
    // NEVER drop a user tap on a NEW song while a previous track was still resolving!
    // Only ignore a duplicate rapid double-tap on the exact same resolving track.
    if (_resolvingTrackId == track.id) return;
    final playReqToken = ++_worldwidePlayRequestSeq;
    final prevFile = _currentFile;
    _activeWorldwideTrack = track;
    _worldwideRecoveryAttempts.remove(track.id);
    if (track.catalogType == 'song') unawaited(_recordDiscoverTrack(track));

    final optimisticFile = CloudFile(
      id: track.id,
      filename: '${track.title}.mp3',
      path: 'worldwide/${track.id}.mp3',
      size: 0,
      mimeType: 'audio/mpeg',
      extension: 'mp3',
      downloadUrl: '',
      thumbnailUrl: track.artworkUrl,
      createdAt: DateTime.now(),
      modifiedAt: DateTime.now(),
      duration: track.durationSec > 0 ? track.durationSec : null,
    );
    unawaited(
      SongProfileService().saveProfile(
        SongProfile(
          fileId: track.id,
          title: track.title,
          artist: track.artist.trim().isNotEmpty
              ? track.artist.trim()
              : 'Unknown Artist',
          album:
              track.album.trim().isNotEmpty ? track.album.trim() : 'Worldwide',
          coverUrl: track.artworkUrl.isNotEmpty ? track.artworkUrl : null,
          updatedAt: DateTime.now(),
        ),
      ),
    );
    setState(() {
      _resolvingTrackId = track.id;
      _isLoadingAudio = false;
      _currentFile = optimisticFile;
    });
    try {
      var resolved =
          await WorldwideMusicService.instance.resolveFullSongStream(track);
      if (!mounted || playReqToken != _worldwidePlayRequestSeq) return;
      // If first attempt fell back to 30s preview, immediately retry fresh once
      if (resolved != null &&
          !resolved.isFullTrack &&
          track.catalogType == 'song') {
        WorldwideMusicService.instance.invalidateStreamCache(track.id);
        final retryFull = await WorldwideMusicService.instance
            .resolveFullSongStream(track, skipCache: true);
        if (!mounted || playReqToken != _worldwidePlayRequestSeq) return;
        if (retryFull != null &&
            retryFull.streamUrl.isNotEmpty &&
            retryFull.isFullTrack) {
          resolved = retryFull;
        }
      }
      if (resolved == null || resolved.streamUrl.isEmpty) {
        setState(() {
          _isLoadingAudio = false;
          if (_currentFile?.id == track.id) _currentFile = prevFile;
        });
        _showCleanAudioNotice('Could not stream "${track.title}" right now.');
        return;
      }
      await _playback.playDirectStream(
        id: track.id,
        streamUrl: resolved.streamUrl,
        title: track.title,
        artist: track.artist,
        album: track.album,
        artworkUrl: track.artworkUrl,
        durationSec: track.durationSec,
        headers: resolved.headers,
        worldwideQueue: queueSnapshot,
        crossfadeDurationMs: (_playback.isPlaying &&
                DevicePerformanceService.instance.renderTier !=
                    DeviceRenderTier.lite)
            ? 2400
            : 0,
      );
      if (mounted && playReqToken == _worldwidePlayRequestSeq) {
        setState(() => _isLoadingAudio = false);
      }
      // If still temporarily on 30s preview, silently resolve full track in background
      // and hot-swap seamlessly at current position so user never needs to switch songs & return!
      if (!resolved.isFullTrack && track.catalogType == 'song') {
        unawaited(Future<void>(() async {
          await Future.delayed(const Duration(milliseconds: 1200));
          if (!mounted || _playback.currentTrack?.id != track.id) return;
          WorldwideMusicService.instance.invalidateStreamCache(track.id);
          final upgraded = await WorldwideMusicService.instance
              .resolveFullSongStream(track, skipCache: true);
          if (!mounted ||
              upgraded == null ||
              !upgraded.isFullTrack ||
              upgraded.streamUrl.isEmpty ||
              _playback.currentTrack?.id != track.id) {
            return;
          }
          final resumePosMs = _playback.position.inMilliseconds;
          await _playback.playDirectStream(
            id: track.id,
            streamUrl: upgraded.streamUrl,
            title: track.title,
            artist: track.artist,
            album: track.album,
            artworkUrl: track.artworkUrl,
            durationSec: track.durationSec,
            headers: upgraded.headers,
            worldwideQueue: queueSnapshot,
            crossfadeDurationMs: 0,
            startPositionMs: resumePosMs,
          );
        }));
      }
      // Gapless Next-Track Pre-Resolver: warm verified full-length audio URLs for the next 3 queued songs
      final curQueueIdx = queueSnapshot.indexWhere((t) => t.id == track.id);
      unawaited(
        WorldwideMusicService.instance.prefetchUpcomingTracks(
          queueSnapshot,
          curQueueIdx,
          lookahead: 3,
        ),
      );
      if (track.catalogType == 'song') {
        unawaited(
            WorldwideMusicService.instance.fetchLyrics(track).then((lyrics) {
          if (mounted && _playback.currentTrack?.id == track.id) {
            _playback.setExternalLyrics(lyrics, forTrackId: track.id);
            setState(() {});
          }
        }));
      }
      // Ensure notification & HyperIsland show Discover track metadata immediately
      unawaited(_playback.updateTrackMetadata(
        title: track.title,
        artist: track.artist,
        album: track.album,
        artworkUrl: track.artworkUrl,
      ));
      if (mounted && !resolved.isFullTrack) {
        _showCleanAudioNotice(
          'Playing 30s preview (full stream unavailable for this song).',
        );
      }
    } catch (_) {
      if (mounted && playReqToken == _worldwidePlayRequestSeq) {
        setState(() {
          _isLoadingAudio = false;
          if (_currentFile?.id == track.id) _currentFile = prevFile;
        });
        _showCleanAudioNotice('Playback failed for "${track.title}".');
      }
    } finally {
      if (mounted && playReqToken == _worldwidePlayRequestSeq) {
        setState(() {
          _isLoadingAudio = false;
          if (_resolvingTrackId == track.id) _resolvingTrackId = null;
        });
      }
    }
  }

  Future<void> _openDiscoverCatalogEntry(WorldwideTrack entry) async {
    setState(() => _resolvingTrackId = entry.id);
    try {
      final tracks =
          await WorldwideMusicService.instance.fetchCatalogTracks(entry);
      if (!mounted) return;
      if (tracks.isEmpty) {
        _showCleanAudioNotice('No songs were returned for "${entry.title}".');
        return;
      }
      _openCollectionDetail(
        title: entry.title,
        subtitle: entry.catalogType == 'artist'
            ? '${entry.album} · ${tracks.length} songs'
            : '${entry.artist} · ${tracks.length} songs',
        artworkUrl: entry.artworkUrl,
        tracks: tracks,
      );
    } finally {
      if (mounted && _resolvingTrackId == entry.id) {
        setState(() => _resolvingTrackId = null);
      }
    }
  }

  Future<void> _saveWorldwideTrackToCloud(WorldwideTrack track) async {
    final state = Provider.of<CloudState>(context, listen: false);
    _showCleanAudioNotice('Saving "${track.title}" to CloudeX Music...');
    final resolved =
        await WorldwideMusicService.instance.resolveFullSongStream(track);
    if (!mounted) return;
    final saveUrl = (resolved?.youtubeUrl?.isNotEmpty ?? false)
        ? resolved!.youtubeUrl!
        : (resolved != null && resolved.isFullTrack ? resolved.streamUrl : '');
    if (saveUrl.isNotEmpty) {
      SocialBackgroundQueueService.instance.enqueueUrls(
        [saveUrl],
        cloudState: state,
      );
      _showCleanAudioNotice('Queued "${track.title}" for cloud save.');
    } else {
      _showCleanAudioNotice(
          'Could not locate downloadable source for this song.');
    }
  }

  Future<void> _syncMusicCatalogFromCloud() async {
    if (_catalogSyncedOnce || !mounted) return;
    _catalogSyncedOnce = true;
    try {
      final state = Provider.of<CloudState>(context, listen: false);
      if (state.repoId.isNotEmpty && state.hfToken.isNotEmpty) {
        await Future.wait([
          MusicCatalogSyncService().syncDown(
            repoId: state.repoId,
            token: state.hfToken,
          ),
          MusicCatalogSyncService().syncStudioStateDown(
            repoId: state.repoId,
            token: state.hfToken,
          ),
        ]);
        if (mounted) {
          await _loadDiscoverPreferences();
          setState(() {});
        }
      }
    } catch (_) {}
  }

  Future<void> _loadLastPlayedId() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedId = prefs.getString(_lastPlayedPrefKey);
      if (mounted && savedId != null && savedId.isNotEmpty) {
        setState(() {
          _lastPlayedId ??= savedId;
        });
      }
    } catch (_) {}
  }

  Future<void> _saveLastPlayedId(String id) async {
    if (_lastPlayedId != id && mounted) {
      setState(() => _lastPlayedId = id);
    } else {
      _lastPlayedId = id;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_lastPlayedPrefKey, id);
    } catch (_) {}
  }

  void _initAudioListeners() {
    _stateSub = _playback.onPlayerStateChanged.listen((playing) {
      if (mounted && _isPlaying != playing) {
        setState(() => _isPlaying = playing);
      }
    });
    _durSub = _playback.onDurationChanged.listen((dur) {
      if (mounted && _duration.inSeconds != dur.inSeconds) {
        setState(() => _duration = dur);
      }
    });
    _trackSub = _playback.onTrackChanged.listen((track) {
      if (mounted && track != null) {
        setState(() => _currentFile = track);
        _saveLastPlayedId(track.id);
      }
    });
    _errorSub = _playback.onPlaybackError.listen((errMsg) {
      if (!mounted || errMsg == null || errMsg.isEmpty) return;
      final active = _activeWorldwideTrack;
      if (active != null && _currentFile?.id == active.id) {
        if (_worldwideRecoveryAttempts.add(active.id)) {
          final failedUrl = _currentFile?.downloadUrl ?? '';
          WorldwideMusicService.instance.invalidateStreamCache(active.id);
          unawaited(_recoverWorldwidePlayback(active, failedUrl));
          return;
        }
        _activeWorldwideTrack = null;
        _showCleanAudioNotice(
            'This source could not play. Try another song or retry when online.');
        return;
      }
      _showCleanAudioNotice(_friendlyAudioError(errMsg));
    });
    if (!kIsWeb) {
      _playback.requestNotificationPermission();
    }
  }

  Future<void> _recoverWorldwidePlayback(
      WorldwideTrack track, String failedUrl) async {
    if (track.catalogType == 'radio') {
      _activeWorldwideTrack = null;
      if (mounted) {
        _showCleanAudioNotice(
            'This radio stream is temporarily unavailable. Try another station.');
      }
      return;
    }
    try {
      // 1. Try fresh full-song stream resolution bypassing stale cache first
      final freshFull = await WorldwideMusicService.instance
          .resolveFullSongStream(track, skipCache: true);
      if (freshFull != null &&
          freshFull.streamUrl.isNotEmpty &&
          freshFull.streamUrl != failedUrl) {
        await _playback.playDirectStream(
          id: track.id,
          streamUrl: freshFull.streamUrl,
          title: track.title,
          artist: track.artist,
          album: track.album,
          artworkUrl: track.artworkUrl,
          durationSec: track.durationSec,
          headers: freshFull.headers,
        );
        return;
      }
      // 2. Fallback to alternate regional storefront stream
      final alternate = await WorldwideMusicService.instance
          .resolveAlternatePreview(track, excludeUrl: failedUrl);
      final fallbackUrl = alternate?.streamUrl ??
          (track.previewUrl != failedUrl ? track.previewUrl : '');
      if (fallbackUrl.isEmpty) {
        _activeWorldwideTrack = null;
        if (mounted) {
          _showCleanAudioNotice(
              'Could not find a playable stream for “${track.title}”.');
        }
        return;
      }
      await _playback.playDirectStream(
        id: track.id,
        streamUrl: fallbackUrl,
        title: track.title,
        artist: track.artist,
        album: track.album,
        artworkUrl: track.artworkUrl,
        durationSec: track.durationSec,
      );
    } catch (_) {
      _activeWorldwideTrack = null;
      if (mounted) {
        _showCleanAudioNotice(
            'Could not find a playable stream for “${track.title}”.');
      }
    }
  }

  @override
  void dispose() {
    _discoverDebounce?.cancel();
    _discoverSearchCtrl.dispose();
    _musicScrollCtrl.dispose();
    _playerAnim.dispose();
    _durSub?.cancel();
    _stateSub?.cancel();
    _trackSub?.cancel();
    _errorSub?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  static String _normTrackKey(String raw) {
    final dot = raw.lastIndexOf('.');
    final base = dot > 0 ? raw.substring(0, dot) : raw;
    return base.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  }

  List<CloudFile> _getAudioFiles(CloudState state) {
    BtxmPackageService.instance.ensureSupersededLoaded();
    final all = state.allFiles
        .where((f) =>
            !f.isVault &&
            !f.isDeleted &&
            (f.mimeType.startsWith('audio/') ||
                ['mp3', 'wav', 'flac', 'm4a', 'aac', 'ogg', 'wma', 'btxm']
                    .contains(f.extension.toLowerCase())))
        .toList();

    // If a track has been packed into a single .btxm file, hide the loose raw copy
    // matching by normalized filename, SongProfile title, or recorded superseded ID.
    final btxmKeys = <String>{};
    for (final f in all) {
      if (f.isBtxmPackage) {
        final k = _normTrackKey(f.filename);
        if (k.isNotEmpty) btxmKeys.add(k);
        final unpacked = BtxmPackageService.instance.getCached(f.id);
        if (unpacked != null && unpacked.profile.title.trim().isNotEmpty) {
          final tk = _normTrackKey(unpacked.profile.title);
          if (tk.isNotEmpty) btxmKeys.add(tk);
        }
      }
    }
    if (btxmKeys.isEmpty) return all;

    final profileSvc = SongProfileService();
    return all.where((f) {
      if (f.isBtxmPackage) return true;
      if (BtxmPackageService.instance.isSupersededRaw(f)) return false;
      final fk = _normTrackKey(f.filename);
      if (fk.isNotEmpty && btxmKeys.contains(fk)) return false;
      final cachedTitle = profileSvc.getCached(f.id)?.title;
      if (cachedTitle != null && cachedTitle.trim().isNotEmpty) {
        final tk = _normTrackKey(cachedTitle);
        if (tk.isNotEmpty && btxmKeys.contains(tk)) return false;
      }
      return true;
    }).toList();
  }

  String _friendlyAudioError(Object error, {String? filename}) {
    final raw = error.toString();
    final name = filename != null ? '"$filename"' : 'this audio file';
    if (raw.contains('DEMUXER_ERROR') ||
        raw.contains('WebAudioError') ||
        raw.contains('Code: 4') ||
        raw.contains('Failed to set source')) {
      return 'Unable to play $name. File may be empty or unsupported on this browser.';
    }
    if (raw.contains('401') || raw.contains('403')) {
      return 'Access denied while streaming $name. Check your HF token.';
    }
    return 'Playback unavailable for $name.';
  }

  void _showCleanAudioNotice(String message) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        backgroundColor: const Color(0xFF1C1C20),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: Colors.white.withValues(alpha: 0.1),
            width: 0.8,
          ),
        ),
        duration: const Duration(seconds: 3),
        content: Text(
          message,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Colors.white, fontSize: 13),
        ),
      ),
    );
  }

  Future<void> _playFile(CloudFile file,
      [List<CloudFile>? customPlaylist]) async {
    final state = Provider.of<CloudState>(context, listen: false);
    final playlist = customPlaylist ?? _getAudioFiles(state);

    _saveLastPlayedId(file.id);

    if (_currentFile?.id == file.id && _isPlaying) {
      await _playback.pause();
      return;
    }
    if (_currentFile?.id == file.id && !_isPlaying) {
      await _playback.resume();
      return;
    }

    setState(() {
      _currentFile = file;
      _isLoadingAudio = true;
      _duration = Duration.zero;
    });

    try {
      await _playback.playTrack(
        track: file,
        playlist: playlist,
        token: state.hfToken,
      );
    } catch (e) {
      _showCleanAudioNotice(_friendlyAudioError(e, filename: file.filename));
    } finally {
      if (mounted) setState(() => _isLoadingAudio = false);
    }
  }

  void _openNowPlaying(BuildContext context) {
    if (_currentFile == null) return;
    if (!_isOledLibraryMode) {
      _playerAnim.animateTo(
        1.0,
        duration: const Duration(milliseconds: 340),
        curve: Curves.easeOutCubic,
      );
      return;
    }
    final state = Provider.of<CloudState>(context, listen: false);
    final audioFiles = _getAudioFiles(state);

    Navigator.of(context).push(
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 320),
        reverseTransitionDuration: const Duration(milliseconds: 260),
        pageBuilder: (_, __, ___) => Scaffold(
          backgroundColor: Colors.black,
          body: NowPlayingSheet(
            playbackService: _playback,
            initialFile: _currentFile!,
            playlist: audioFiles,
            onPlayFile: _playFile,
          ),
        ),
        transitionsBuilder: (_, animation, __, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
          );
          return FadeTransition(
            opacity: curved,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.12),
                end: Offset.zero,
              ).animate(curved),
              child: child,
            ),
          );
        },
      ),
    );
  }

  void _closeInlinePlayer() {
    _playerAnim.animateTo(
      0.0,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
    );
  }

  void _openEditProfile(CloudFile file) async {
    final profile =
        await SongProfileService().getProfile(file.id, fallbackFile: file);
    if (!mounted) return;
    await EditSongProfileDialog.show(
      context,
      file: file,
      currentProfile: profile,
      onProfileUpdated: (updated) {
        if (mounted) setState(() {});
        if (_currentFile?.id == file.id) {
          final hasLocalCover = updated.coverPath != null &&
              updated.coverPath!.isNotEmpty &&
              File(updated.coverPath!).existsSync();
          _playback.updateTrackMetadata(
            title: updated.title,
            artist: updated.artist,
            album: updated.album,
            artworkUrl: hasLocalCover ? updated.coverPath : updated.coverUrl,
          );
        }
      },
    );
  }

  void _showAddMusicOptions(BuildContext context) {
    CompactActionSheet.show(
      context,
      title: 'Add Music',
      subtitle: 'Import directly from YouTube or upload audio files',
      actions: [
        CompactActionItem(
          icon: CupertinoIcons.play_rectangle_fill,
          label: 'Import from YouTube (Audio + Cover)',
          onTap: () => YoutubeMusicImportSheet.show(
            context,
            onImported: () {
              if (mounted) setState(() {});
            },
          ),
        ),
        CompactActionItem(
          icon: CupertinoIcons.folder_fill,
          label: 'Upload Audio File (MP3, FLAC, M4A)',
          onTap: () => _pickAndUploadAudio(context),
        ),
      ],
    );
  }

  Future<void> _pickAndUploadAudio(BuildContext context) async {
    final state = Provider.of<CloudState>(context, listen: false);
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.audio,
      );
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
              content: Row(
                children: [
                  const CupertinoActivityIndicator(color: Colors.white),
                  const SizedBox(width: 12),
                  Expanded(child: Text('Uploading "$filename"...')),
                ],
              ),
            ),
          );
        }

        await state.uploadFile(file: pickedFile, filename: filename);

        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content:
                  Text('Added track: $filename. Generating AI Enhanced LRC...'),
            ),
          );
        }

        // Automatically generate word-synced Enhanced LRC in the background
        final matched =
            state.allFiles.where((f) => f.filename == filename).toList();
        if (matched.isNotEmpty) {
          final uploadedTrack = matched.first;
          BtxmPackageService.instance.unmarkSupersededRaw(uploadedTrack);
          AiEnhancedLrcService.instance
              .generateAndSave(
            file: uploadedTrack,
            localAudioFile: pickedFile,
            hfToken: state.hfToken,
          )
              .then((res) {
            if (res.success &&
                state.isConnected &&
                state.repoId.isNotEmpty &&
                state.hfToken.isNotEmpty) {
              MusicCatalogSyncService().syncUp(
                repoId: state.repoId,
                token: state.hfToken,
              );
            }
            if (!context.mounted) return;
            if (res.success) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    'AI Enhanced LRC ready for "$filename" (${res.wordCount} words)',
                  ),
                ),
              );
            }
          });
        }
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFFEF4444),
            content: Text('Upload failed: $e'),
          ),
        );
      }
    }
  }

  void _showTrackActions(
    BuildContext context,
    CloudFile file,
    bool isCurrent,
    SongProfile? profile,
  ) {
    final state = Provider.of<CloudState>(context, listen: false);
    CompactActionSheet.show(
      context,
      title: profile?.title ?? file.filename,
      subtitle:
          '${profile?.artist ?? 'CloudeX Audio'} \u00B7 ${file.extension.toUpperCase()}',
      actions: [
        CompactActionItem(
          icon: CupertinoIcons.play_fill,
          label: isCurrent && _isPlaying ? 'Pause' : 'Play now',
          onTap: () => _playFile(file),
        ),
        CompactActionItem(
          icon: CupertinoIcons.film_fill,
          label: 'Track Details & MP4 Canvas',
          onTap: () => _openEditProfile(file),
        ),
        CompactActionItem(
          icon: CupertinoIcons.quote_bubble_fill,
          label: 'Synced Lyrics (.lrc)',
          onTap: () {
            LyricsSettingsDialog.show(
              context,
              file: file,
              songDuration: isCurrent ? _duration : Duration.zero,
              onLyricsChanged: () {
                if (mounted) setState(() {});
              },
            );
          },
        ),
        CompactActionItem(
          icon: file.isFavorite
              ? CupertinoIcons.heart_slash_fill
              : CupertinoIcons.heart_fill,
          label: file.isFavorite ? 'Remove Favorite' : 'Add to Favorites',
          onTap: () => state.toggleFavorite(file),
        ),
        CompactActionItem(
          icon: CupertinoIcons.cloud_download_fill,
          label: 'Download to device',
          onTap: () => state.downloadFileToDevice(file, context),
        ),
        CompactActionItem(
          icon: CupertinoIcons.trash_fill,
          label: 'Move to Recently deleted',
          isDestructive: true,
          onTap: () async {
            final ok = await CloudFloatingDeleteDialog.confirm(
              context,
              count: 1,
            );
            if (!ok) return;
            await state.deleteFile(file, permanent: false);
          },
        ),
      ],
    );
  }

  void _showLibraryFileActions(BuildContext context, CloudFile file) {
    final state = Provider.of<CloudState>(context, listen: false);
    CompactActionSheet.show(
      context,
      title: file.filename,
      subtitle: '${file.extension.toUpperCase()} \u00B7 ${file.formattedSize}',
      actions: [
        CompactActionItem(
          icon: CupertinoIcons.info_circle_fill,
          label: 'File Details',
          onTap: () =>
              FileInformationSheet.show(context, file: file, state: state),
        ),
        CompactActionItem(
          icon: CupertinoIcons.paperplane_fill,
          label: 'Share with Friend',
          onTap: () => Navigator.of(context).push(
            CupertinoPageRoute(
              builder: (_) => FriendsSharingScreen(initialFileToShare: file),
            ),
          ),
        ),
        CompactActionItem(
          icon: file.isFavorite
              ? CupertinoIcons.heart_slash_fill
              : CupertinoIcons.heart_fill,
          label: file.isFavorite ? 'Remove Favorite' : 'Add to Favorites',
          onTap: () => state.toggleFavorite(file),
        ),
        CompactActionItem(
          icon: CupertinoIcons.cloud_download_fill,
          label: 'Download to device',
          onTap: () => state.downloadFileToDevice(file, context),
        ),
        CompactActionItem(
          icon: CupertinoIcons.trash_fill,
          label: 'Move to Recently deleted',
          isDestructive: true,
          onTap: () async {
            final ok = await CloudFloatingDeleteDialog.confirm(
              context,
              count: 1,
            );
            if (!ok) return;
            await state.deleteFile(file, permanent: false);
          },
        ),
      ],
    );
  }

  List<CloudFile> _filteredLibraryFiles(List<CloudFile> audioFiles) {
    if (_libraryFilter == 'all') return audioFiles;
    if (_libraryFilter == 'favorites') {
      return audioFiles.where((f) => f.isFavorite).toList();
    }
    return audioFiles
        .where((f) => f.extension.toLowerCase() == _libraryFilter)
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final state = Provider.of<CloudState>(context);
    final allAudio = _getAudioFiles(state);
    _hydrateBtxmTracks(state, allAudio);
    final query = _searchCtrl.text.trim().toLowerCase();
    final audioFiles = query.isEmpty
        ? allAudio
        : allAudio
            .where((f) => f.filename.toLowerCase().contains(query))
            .toList();
    final bottomPadding = MediaQuery.of(context).padding.bottom;
    final libFiltered = _filteredLibraryFiles(audioFiles);
    final selectedFiles =
        libFiltered.where((f) => _selectedIds.contains(f.id)).toList();

    final screenSize = MediaQuery.of(context).size;
    final palette = AppPalette.of(context);

    return AnimatedBuilder(
      animation: _playerAnim,
      builder: (context, scaffoldChild) {
        final playerExpanded = !_isOledLibraryMode &&
            _currentFile != null &&
            _playerAnim.value >= 0.12;
        final hasSubDetail =
            !_isOledLibraryMode && _activeCollectionDetail != null;
        final hasActiveDiscoverSearch = !_isOledLibraryMode &&
            _musicTab == 'search' &&
            _discoverSearchCtrl.text.trim().isNotEmpty;
        final hasEmbeddedTabStepBack = !_isOledLibraryMode &&
            !Navigator.of(context).canPop() &&
            _musicTab != 'home';
        final interceptBack = _selectionMode ||
            playerExpanded ||
            hasSubDetail ||
            hasActiveDiscoverSearch ||
            hasEmbeddedTabStepBack;

        return PopScope(
          canPop: !interceptBack,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            if (playerExpanded) {
              _closeInlinePlayer();
            } else if (_selectionMode) {
              _exitSelection();
            } else if (hasSubDetail) {
              setState(() => _activeCollectionDetail = null);
            } else if (hasActiveDiscoverSearch) {
              _discoverSearchCtrl.clear();
              _loadDiscoverTracks(query: '');
              FocusManager.instance.primaryFocus?.unfocus();
              setState(() {});
            } else if (hasEmbeddedTabStepBack) {
              _selectMusicTab('home');
            }
          },
          child: scaffoldChild!,
        );
      },
      child: Scaffold(
        backgroundColor: palette.background,
        body: Stack(
          children: [
            // Underlying Studio or Library Audio screen (smoothly scales & dims as player expands)
            AnimatedBuilder(
              animation: _playerAnim,
              builder: (_, child) {
                final t = _isOledLibraryMode ? 0.0 : _playerAnim.value;
                return Transform.scale(
                  scale: lerpDouble(1.0, 0.95, t)!,
                  child: Opacity(
                    opacity: lerpDouble(1.0, 0.45, t)!,
                    child: IgnorePointer(
                      ignoring: t > 0.2,
                      child: child,
                    ),
                  ),
                );
              },
              child: _isOledLibraryMode
                  ? _buildCloudeXOledLibrary(state, libFiltered)
                  : _buildDiscoverOnlyHome(palette, state, allAudio),
            ),

            // Real Apple Music Continuous 0% -> 100% Draggable Capsule / Fullscreen Now Playing
            if (!_isOledLibraryMode && _currentFile != null)
              AnimatedBuilder(
                animation: _playerAnim,
                builder: (_, __) {
                  final t = _playerAnim.value;
                  final minHeight = 58.0;
                  final maxHeight = screenSize.height;
                  final curHeight = lerpDouble(minHeight, maxHeight, t)!;
                  final hMargin = lerpDouble(12.0, 0.0, t)!;
                  final bMargin = lerpDouble(bottomPadding + 78.0, 0.0, t)!;
                  final radius = lerpDouble(14.0, 0.0, t)!;
                  final miniOpacity = (1.0 - t * 4.5).clamp(0.0, 1.0);
                  final fullOpacity = ((t - 0.12) / 0.45).clamp(0.0, 1.0);

                  return Positioned(
                    left: hMargin,
                    right: hMargin,
                    bottom: bMargin,
                    height: curHeight,
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onVerticalDragUpdate: (details) {
                        final delta = -details.delta.dy /
                            (maxHeight - minHeight).clamp(1.0, 2000.0);
                        _playerAnim.value =
                            (_playerAnim.value + delta).clamp(0.0, 1.0);
                      },
                      onVerticalDragEnd: (details) {
                        final vy = details.primaryVelocity ?? 0.0;
                        if (vy < -320 ||
                            (vy <= 320 && _playerAnim.value > 0.32)) {
                          _playerAnim.animateTo(
                            1.0,
                            duration: const Duration(milliseconds: 280),
                            curve: Curves.easeOutCubic,
                          );
                        } else {
                          _playerAnim.animateTo(
                            0.0,
                            duration: const Duration(milliseconds: 280),
                            curve: Curves.easeOutCubic,
                          );
                        }
                      },
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(radius),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (t > 0.02)
                              Opacity(
                                opacity: fullOpacity,
                                child: OverflowBox(
                                  minHeight: maxHeight,
                                  maxHeight: maxHeight,
                                  alignment: Alignment.topCenter,
                                  child: NowPlayingSheet(
                                    playbackService: _playback,
                                    initialFile: _currentFile!,
                                    playlist: audioFiles,
                                    onPlayFile: _playFile,
                                    onClose: _closeInlinePlayer,
                                  ),
                                ),
                              ),
                            if (miniOpacity > 0.01)
                              IgnorePointer(
                                ignoring: t > 0.2,
                                child: Opacity(
                                  opacity: miniOpacity,
                                  child: _buildFloatingMiniPlayer(state),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            if (_isOledLibraryMode &&
                _selectionMode &&
                selectedFiles.isNotEmpty)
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
                      icon: CupertinoIcons.folder_badge_plus,
                      label: 'Folder',
                      onTap: () => _showAudioMoveToFolderSheet(
                        context,
                        state,
                        selectedFiles,
                        palette,
                      ),
                    ),
                    CloudSelectionAction(
                      icon: CupertinoIcons.lock_shield,
                      label: 'Private',
                      onTap: () async {
                        await state.moveFilesToVault(selectedFiles);
                        if (!mounted) return;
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

  // ---------------------------------------------------------------------------
  // AUDIO FOLDER PICKER (CREATE NEW + MOVE / COPY)
  // ---------------------------------------------------------------------------
  Future<void> _showAudioMoveToFolderSheet(
    BuildContext context,
    CloudState state,
    List<CloudFile> selectedFiles,
    AppPalette palette,
  ) async {
    if (selectedFiles.isEmpty) return;
    final folders = state.galleryFolders(isVault: false);

    Future<void> placeInFolder(String folderName) async {
      final mode = await CompactActionSheet.askMoveOrCopy(
        context,
        destinationName: folderName,
        count: selectedFiles.length,
      );
      if (mode == null || !mounted) return;
      if (mode == 'copy') {
        await state.copyFilesToFolder(selectedFiles, folderName);
      } else {
        await state.moveFilesToFolder(selectedFiles, folderName);
      }
      if (!mounted) return;
      _exitSelection();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: palette.primaryAccent,
            content: Text(
              '${mode == 'copy' ? 'Copied' : 'Moved'} ${selectedFiles.length} audio file(s) to "$folderName".',
            ),
          ),
        );
      }
    }

    await showModalBottomSheet<void>(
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
                    'Place ${selectedFiles.length} audio in Folder',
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
                      final ctrl = TextEditingController();
                      final newName = await showCupertinoDialog<String>(
                        context: context,
                        builder: (dCtx) => CupertinoAlertDialog(
                          title: const Text('New Folder'),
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
                              onPressed: () => Navigator.pop(dCtx),
                              child: const Text('Cancel'),
                            ),
                            CupertinoDialogAction(
                              isDefaultAction: true,
                              onPressed: () {
                                final n = ctrl.text.trim();
                                if (n.isNotEmpty) {
                                  state.createFolder(n, isVault: false);
                                  Navigator.pop(dCtx, n);
                                }
                              },
                              child: const Text('Create'),
                            ),
                          ],
                        ),
                      );
                      ctrl.dispose();
                      if (newName != null &&
                          newName.isNotEmpty &&
                          context.mounted) {
                        await placeInFolder(newName);
                      }
                    },
                    child: Text(
                      '+ New Folder',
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
              if (folders.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Text(
                    'No folders yet. Tap "+ New Folder" above to create one.',
                    style: TextStyle(color: palette.mutedText, fontSize: 13),
                  ),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 260),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: folders.length,
                    separatorBuilder: (_, __) =>
                        Divider(color: palette.border, height: 1),
                    itemBuilder: (_, idx) {
                      final folder = folders[idx];
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(CupertinoIcons.folder_fill,
                            color: palette.primaryAccent),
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
                          await placeInFolder(folder.name);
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

  // ---------------------------------------------------------------------------
  // DESIGN 1: CINEMA POSTER (Opened from Home -> Music)
  // ---------------------------------------------------------------------------
  Widget _buildDiscoverOnlyHome(
    AppPalette palette,
    CloudState state,
    List<CloudFile> cloudAudioFiles,
  ) {
    final isDark = palette.isDark;
    final bgColor = isDark ? Colors.black : palette.background;
    final accentBlue = const Color(0xFF0A84FF);

    // Page 9: Full-bleed blurred-header Collection / Playlist / Essentials Detail View
    if (_activeCollectionDetail != null) {
      return _buildCollectionDetailView(
        _activeCollectionDetail!,
        palette,
        bgColor,
        accentBlue,
      );
    }

    final query = _discoverSearchCtrl.text.trim();
    final tabTitle = switch (_musicTab) {
      'home' => 'Home',
      'new' => 'New',
      'radio' => 'Radio',
      'library' => 'Library',
      'search' => 'Search',
      _ => 'New',
    };

    return Container(
      color: bgColor,
      child: Stack(
        children: [
          CustomScrollView(
            controller: _musicScrollCtrl,
            physics: const BouncingScrollPhysics(),
            slivers: [
              // Apple Music top header: Large bold title on left, circular ⋮ on right
              SliverToBoxAdapter(
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 10, 16, 12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Text(
                            tabTitle,
                            style: TextStyle(
                              color: palette.primaryText,
                              fontSize: 34,
                              height: 1.06,
                              letterSpacing: -0.9,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        GestureDetector(
                          onTap: () => _showStudioMoreMenu(context),
                          child: Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: isDark
                                  ? const Color(0xFF1C1C1E)
                                  : palette.secondarySurface,
                              border: Border.all(
                                color: palette.border.withValues(alpha: 0.65),
                              ),
                            ),
                            child: Icon(
                              CupertinoIcons.ellipsis_vertical,
                              size: 18,
                              color: palette.primaryText,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              if (_musicTab == 'home')
                ..._buildAppleMusicHomeTab(
                  palette,
                  state,
                  cloudAudioFiles,
                  accentBlue,
                )
              else if (_musicTab == 'new')
                ..._buildAppleMusicNewTab(palette, accentBlue)
              else if (_musicTab == 'radio')
                ..._buildAppleMusicRadioTab(palette, accentBlue)
              else if (_musicTab == 'library')
                ..._buildAppleMusicLibraryTab(
                  palette,
                  state,
                  cloudAudioFiles,
                  accentBlue,
                )
              else
                ..._buildAppleMusicSearchTab(palette, query, accentBlue),

              SliverToBoxAdapter(
                child: SizedBox(height: _currentFile != null ? 164 : 112),
              ),
            ],
          ),

          // Floating bottom Apple Music liquid-glass capsule tab bar
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: _buildMusicTabBar(palette),
          ),
        ],
      ),
    );
  }

  void _showStudioMoreMenu(BuildContext context) {
    CompactActionSheet.show(
      context,
      title: 'Music Studio',
      actions: [
        CompactActionItem(
          icon: CupertinoIcons.play_rectangle_fill,
          label: 'Import from YouTube (Audio + Cover)',
          onTap: () => YoutubeMusicImportSheet.show(
            context,
            onImported: () {
              if (mounted) setState(() {});
            },
          ),
        ),
        CompactActionItem(
          icon: CupertinoIcons.cloud_upload_fill,
          label: 'Upload Audio File (MP3, FLAC, M4A)',
          onTap: () => _pickAndUploadAudio(context),
        ),
        CompactActionItem(
          icon: CupertinoIcons.music_note_list,
          label: 'Create Playlist',
          onTap: () => _createDiscoverPlaylist(),
        ),
        CompactActionItem(
          icon: CupertinoIcons.refresh,
          label: 'Refresh Worldwide Charts',
          onTap: () {
            setState(() => _discoverHomeCharts.clear());
            unawaited(_loadDiscoverHomeCharts());
          },
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // PAGE 9: Collection / Playlist / Essentials Detail View
  // ---------------------------------------------------------------------------
  Widget _buildCollectionDetailView(
    ({
      String title,
      String subtitle,
      String artworkUrl,
      List<WorldwideTrack> tracks,
      String? playlistName,
    }) detail,
    AppPalette palette,
    Color bgColor,
    Color accentBlue,
  ) {
    final isDark = palette.isDark;
    final isUserPlaylist = detail.playlistName != null;
    final hasTracks = detail.tracks.isNotEmpty;
    return Container(
      color: bgColor,
      child: Stack(
        children: [
          CustomScrollView(
            physics: const BouncingScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(
                child: Stack(
                  children: [
                    // Blurred atmospheric backdrop from real artwork (tier-adaptive)
                    if (detail.artworkUrl.isNotEmpty)
                      Positioned.fill(
                        child: ClipRect(
                          child: () {
                            final tier =
                                DevicePerformanceService.instance.renderTier;
                            final art = Opacity(
                              opacity: isDark
                                  ? (tier == DeviceRenderTier.lite ? 0.28 : 0.42)
                                  : (tier == DeviceRenderTier.lite ? 0.16 : 0.25),
                              child: CachedNetworkImage(
                                imageUrl: detail.artworkUrl,
                                fit: BoxFit.cover,
                                memCacheWidth: 256,
                                errorWidget: (_, __, ___) =>
                                    const SizedBox.shrink(),
                              ),
                            );
                            if (tier == DeviceRenderTier.lite) return art;
                            final sigma =
                                tier == DeviceRenderTier.balanced ? 12.0 : 32.0;
                            return ImageFiltered(
                              imageFilter:
                                  ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
                              child: art,
                            );
                          }(),
                        ),
                      ),
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              bgColor.withValues(alpha: 0.15),
                              bgColor.withValues(alpha: 0.65),
                              bgColor,
                            ],
                            stops: const [0.0, 0.72, 1.0],
                          ),
                        ),
                      ),
                    ),
                    SafeArea(
                      bottom: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 18),
                        child: Column(
                          children: [
                            // Top bar: Back (left) + Share & More (right)
                            Row(
                              children: [
                                GestureDetector(
                                  onTap: () => setState(
                                      () => _activeCollectionDetail = null),
                                  child: Container(
                                    width: 38,
                                    height: 38,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: Colors.black.withValues(alpha: 0.42),
                                    ),
                                    child: const Icon(
                                      CupertinoIcons.arrow_left,
                                      color: Colors.white,
                                      size: 19,
                                    ),
                                  ),
                                ),
                                const Spacer(),
                                if (isUserPlaylist) ...[
                                  GestureDetector(
                                    onTap: () async {
                                      final plName = detail.playlistName!;
                                      setState(() {
                                        _discoverPlaylists.remove(plName);
                                        _activeCollectionDetail = null;
                                      });
                                      await _saveDiscoverPlaylists();
                                    },
                                    child: Container(
                                      width: 38,
                                      height: 38,
                                      margin: const EdgeInsets.only(right: 8),
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color:
                                            Colors.black.withValues(alpha: 0.42),
                                      ),
                                      child: const Icon(
                                        CupertinoIcons.trash,
                                        color: Color(0xFFFF453A),
                                        size: 18,
                                      ),
                                    ),
                                  ),
                                ],
                                GestureDetector(
                                  onTap: () {
                                    if (isUserPlaylist) {
                                      unawaited(_showAddSongsToPlaylistPicker(
                                          detail.playlistName!));
                                    } else if (hasTracks) {
                                      unawaited(_addDiscoverTrackToPlaylist(
                                          detail.tracks.first));
                                    } else {
                                      unawaited(_createDiscoverPlaylist());
                                    }
                                  },
                                  child: Container(
                                    width: 38,
                                    height: 38,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: Colors.black.withValues(alpha: 0.42),
                                    ),
                                    child: const Icon(
                                      CupertinoIcons.plus,
                                      color: Colors.white,
                                      size: 19,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 18),
                            // Centered square cover art
                            ClipRRect(
                              borderRadius: BorderRadius.circular(14),
                              child: SizedBox(
                                width: 210,
                                height: 210,
                                child: detail.artworkUrl.isNotEmpty
                                    ? CachedNetworkImage(
                                        imageUrl: detail.artworkUrl,
                                        fit: BoxFit.cover,
                                        errorWidget: (_, __, ___) => Container(
                                          color: palette.primarySurface,
                                          child: Icon(
                                            CupertinoIcons.music_note_2,
                                            size: 48,
                                            color: palette.mutedText,
                                          ),
                                        ),
                                      )
                                    : Container(
                                        color: palette.primarySurface,
                                        child: Icon(
                                          CupertinoIcons.music_note_2,
                                          size: 48,
                                          color: palette.mutedText,
                                        ),
                                      ),
                              ),
                            ),
                            const SizedBox(height: 18),
                            Text(
                              detail.title,
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: palette.primaryText,
                                fontSize: 22,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.4,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              detail.subtitle,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: palette.secondaryText,
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(height: 18),
                            // Page 9 Action Row: Shuffle circle + White Play / Add Songs pill + Add circle
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                if (hasTracks) ...[
                                  GestureDetector(
                                    onTap: () {
                                      final shuffled = List<WorldwideTrack>.from(
                                          detail.tracks)
                                        ..shuffle();
                                      unawaited(_playWorldwideTrack(
                                        shuffled.first,
                                        queue: shuffled,
                                      ));
                                    },
                                    child: Container(
                                      width: 46,
                                      height: 46,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color:
                                            Colors.white.withValues(alpha: 0.14),
                                      ),
                                      child: Icon(
                                        CupertinoIcons.shuffle,
                                        color: palette.primaryText,
                                        size: 20,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 14),
                                ],
                                GestureDetector(
                                  onTap: () {
                                    if (hasTracks) {
                                      unawaited(_playWorldwideTrack(
                                        detail.tracks.first,
                                        queue: detail.tracks,
                                      ));
                                    } else if (isUserPlaylist) {
                                      unawaited(_showAddSongsToPlaylistPicker(
                                          detail.playlistName!));
                                    }
                                  },
                                  child: Container(
                                    width: 176,
                                    height: 48,
                                    decoration: BoxDecoration(
                                      color: isDark ? Colors.white : accentBlue,
                                      borderRadius: BorderRadius.circular(24),
                                    ),
                                    child: Row(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        Icon(
                                          hasTracks
                                              ? CupertinoIcons.play_fill
                                              : CupertinoIcons.plus,
                                          size: 18,
                                          color: isDark
                                              ? Colors.black
                                              : Colors.white,
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          hasTracks ? 'Play' : 'Add Songs',
                                          style: TextStyle(
                                            color: isDark
                                                ? Colors.black
                                                : Colors.white,
                                            fontSize: 16,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 14),
                                GestureDetector(
                                  onTap: () {
                                    if (isUserPlaylist) {
                                      unawaited(_showAddSongsToPlaylistPicker(
                                          detail.playlistName!));
                                    } else if (hasTracks) {
                                      unawaited(_addDiscoverTrackToPlaylist(
                                          detail.tracks.first));
                                    }
                                  },
                                  child: Container(
                                    width: 46,
                                    height: 46,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: Colors.white.withValues(alpha: 0.14),
                                    ),
                                    child: Icon(
                                      CupertinoIcons.plus,
                                      color: palette.primaryText,
                                      size: 21,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (!hasTracks)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(28, 28, 28, 40),
                    child: Column(
                      children: [
                        Icon(
                          CupertinoIcons.music_note_list,
                          size: 42,
                          color: palette.mutedText,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'This playlist has no songs yet.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: palette.primaryText,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Tap "Add Songs" above to search and add tracks into "${detail.title}".',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: palette.mutedText,
                            fontSize: 13.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                  sliver: SliverList.builder(
                    itemCount: detail.tracks.length,
                    itemBuilder: (context, index) => _buildDiscoverTrackRow(
                      detail.tracks[index],
                      palette,
                      queue: detail.tracks,
                    ),
                  ),
                ),
              SliverToBoxAdapter(
                child: SizedBox(height: _currentFile != null ? 164 : 112),
              ),
            ],
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: _buildMusicTabBar(palette),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // TAB 1: HOME (Real Personalized Home — Zero Fake Paywall)
  // ---------------------------------------------------------------------------
  List<Widget> _buildAppleMusicHomeTab(
    AppPalette palette,
    CloudState state,
    List<CloudFile> cloudAudioFiles,
    Color accentBlue,
  ) {
    final global = _discoverHomeCharts['global'] ?? const <WorldwideTrack>[];
    final my = _discoverHomeCharts['my'] ?? const <WorldwideTrack>[];
    final cpop = _discoverHomeCharts['cp'] ?? const <WorldwideTrack>[];
    final kpop = _discoverHomeCharts['kr'] ?? const <WorldwideTrack>[];
    final hasAny = _discoverRecents.isNotEmpty ||
        cloudAudioFiles.isNotEmpty ||
        global.isNotEmpty ||
        my.isNotEmpty;

    if (!hasAny) {
      return const [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: 64),
            child: Center(child: CupertinoActivityIndicator()),
          ),
        ),
      ];
    }

    return [
      if (_recommendedSongs.isNotEmpty)
        SliverToBoxAdapter(
          child: _buildViralHitsPagedRows(
            tracks: _recommendedSongs,
            palette: palette,
            headerTitle: 'Recommended For You',
            headerSubtitle:
                'Songs matched to your searches & plays · ${_recommendedSongs.length} songs',
            showPlusIcon: false,
          ),
        ),
      if (_recommendedPlaylists.isNotEmpty)
        SliverToBoxAdapter(
          child: _buildRecommendedPlaylistsCarousel(
            title: 'Your Personal Mixes',
            playlists: _recommendedPlaylists,
            palette: palette,
          ),
        ),
      if (_discoverRecents.isNotEmpty)
        SliverToBoxAdapter(
          child: _buildAppleSquareCarousel(
            title: 'Recently Played',
            tracks: _discoverRecents,
            palette: palette,
            onHeaderTap: () => _openCollectionDetail(
              title: 'Recently Played',
              subtitle: 'Your listening history · ${_discoverRecents.length} songs',
              tracks: _discoverRecents,
            ),
          ),
        ),
      if (cloudAudioFiles.isNotEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildAppleSectionHeader(
                  'From Your Cloud',
                  palette,
                  onTap: () => _selectMusicTab('library'),
                ),
                SizedBox(
                  height: 196,
                  child: ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    itemCount: cloudAudioFiles.take(12).length,
                    separatorBuilder: (_, __) => const SizedBox(width: 12),
                    itemBuilder: (context, index) {
                      final f = cloudAudioFiles[index];
                      final prof = SongProfileService().getCached(f.id);
                      final displayTitle = (prof?.title ?? '').trim().isNotEmpty
                          ? prof!.title
                          : f.filename.replaceAll(RegExp(r'\.[^.]+$'), '');
                      final displayArtist =
                          (prof?.artist ?? '').trim().isNotEmpty
                              ? prof!.artist
                              : 'CloudeX Cloud';
                      return GestureDetector(
                        onTap: () => _playFile(f, cloudAudioFiles),
                        child: SizedBox(
                          width: 146,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(12),
                                child: SizedBox(
                                  width: 146,
                                  height: 146,
                                  child: _buildAlbumArtwork(
                                    prof,
                                    size: 146,
                                    iconSize: 34,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 7),
                              Text(
                                displayTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: palette.primaryText,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                displayArtist,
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
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      if (_recommendedSongs.isNotEmpty || global.isNotEmpty)
        SliverToBoxAdapter(
          child: _buildAppleHeroCarousel(
            tracks: _recommendedSongs.isNotEmpty
                ? _recommendedSongs.take(6).toList()
                : <WorldwideTrack>[
                    ...(_discoverHomeCharts['new_releases'] ?? const []).take(3),
                    ...my.take(2),
                    ...global.take(2),
                  ].take(6).toList(),
            overline: 'TOP PICKS FOR YOU',
            palette: palette,
          ),
        ),
      if (my.isNotEmpty)
        SliverToBoxAdapter(
          child: _buildAppleSquareCarousel(
            title: "Malaysia's Favourite",
            tracks: my.take(20).toList(),
            palette: palette,
            onHeaderTap: () => _openCollectionDetail(
              title: "Malaysia's Favourite",
              subtitle: 'Apple Music Malaysia · ${my.length} songs',
              tracks: my,
            ),
          ),
        ),
      if ((_discoverHomeCharts['cpop_albums'] ?? const <WorldwideTrack>[])
              .isNotEmpty ||
          cpop.isNotEmpty)
        SliverToBoxAdapter(
          child: _buildAppleSquareCarousel(
            title: 'C-Pop & Mandopop',
            tracks: (_discoverHomeCharts['cpop_albums'] ?? const <WorldwideTrack>[])
                    .isNotEmpty
                ? [
                    ...(_discoverHomeCharts['cpop_albums'] ?? const [])
                        .take(8),
                    ...cpop.take(12),
                  ]
                : cpop.take(20).toList(),
            palette: palette,
            onHeaderTap: () => _openCollectionDetail(
              title: 'C-Pop & Mandopop',
              subtitle: 'Taiwan & Hong Kong Official Charts · ${cpop.length} songs',
              tracks: cpop.isNotEmpty
                  ? cpop
                  : (_discoverHomeCharts['cpop_albums'] ?? const []),
            ),
          ),
        ),
      if ((_discoverHomeCharts['kpop_essentials'] ?? const <WorldwideTrack>[])
              .isNotEmpty ||
          kpop.isNotEmpty)
        SliverToBoxAdapter(
          child: _buildAppleSquareCarousel(
            title: 'K-Pop Essentials',
            tracks:
                (_discoverHomeCharts['kpop_essentials'] ?? const <WorldwideTrack>[])
                        .isNotEmpty
                    ? _discoverHomeCharts['kpop_essentials']!.take(20).toList()
                    : kpop.take(20).toList(),
            palette: palette,
            onHeaderTap: () {
              final kEss = _discoverHomeCharts['kpop_essentials'] ?? const [];
              final list = kEss.isNotEmpty ? kEss : kpop;
              _openCollectionDetail(
                title: 'K-Pop Essentials',
                subtitle: 'Curated K-Pop Essentials · ${list.length} songs',
                tracks: list,
              );
            },
          ),
        ),
    ];
  }

  // ---------------------------------------------------------------------------
  // TAB 2: NEW (100% real, distinct Apple Music & Deezer editorial data)
  // ---------------------------------------------------------------------------
  List<Widget> _buildAppleMusicNewTab(AppPalette palette, Color accentBlue) {
    final newReleases =
        _discoverHomeCharts['new_releases'] ?? const <WorldwideTrack>[];
    final global = _discoverHomeCharts['global'] ?? const <WorldwideTrack>[];
    final my = _discoverHomeCharts['my'] ?? const <WorldwideTrack>[];
    final sg = _discoverHomeCharts['sg'] ?? const <WorldwideTrack>[];
    final jp = _discoverHomeCharts['jp'] ?? const <WorldwideTrack>[];
    final us = _discoverHomeCharts['us'] ?? const <WorldwideTrack>[];
    final gb = _discoverHomeCharts['gb'] ?? const <WorldwideTrack>[];
    final kr = _discoverHomeCharts['kr'] ?? const <WorldwideTrack>[];
    final id = _discoverHomeCharts['id'] ?? const <WorldwideTrack>[];
    final cp = _discoverHomeCharts['cp'] ?? const <WorldwideTrack>[];
    final cpopAlbums =
        _discoverHomeCharts['cpop_albums'] ?? const <WorldwideTrack>[];
    final kpopEssentials =
        _discoverHomeCharts['kpop_essentials'] ?? const <WorldwideTrack>[];
    final bestOfYear =
        _discoverHomeCharts['best_of_year'] ?? const <WorldwideTrack>[];
    final viralHits =
        _discoverHomeCharts['viral_hits'] ?? const <WorldwideTrack>[];
    final trendingNow =
        _discoverHomeCharts['trending_now'] ?? const <WorldwideTrack>[];
    final newThisWeek =
        _discoverHomeCharts['new_this_week'] ?? const <WorldwideTrack>[];
    final festiveTracks =
        _discoverHomeCharts['festive_current'] ?? const <WorldwideTrack>[];
    final festiveMeta = WorldwideMusicService.currentFestiveMeta();

    if (_discoverHomeCharts.isEmpty) {
      return const [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: 64),
            child: Center(child: CupertinoActivityIndicator()),
          ),
        ),
      ];
    }

    final heroPool = newReleases.isNotEmpty
        ? newReleases.take(8).toList()
        : (newThisWeek.isNotEmpty
            ? newThisWeek.take(8).toList()
            : global.take(6).toList());

    // Distinct discovery mixes for "Made For Your Taste" (avoid cloning Home's exact order)
    final tasteMixes = _recommendedPlaylists.length > 2
        ? _recommendedPlaylists.reversed.toList()
        : _recommendedPlaylists;

    final dailyTopCharts = <({
      String region,
      String badge,
      List<Color> colors,
      List<WorldwideTrack> tracks,
    })>[
      if (my.isNotEmpty)
        (
          region: 'Malaysia',
          badge: 'Top 100',
          colors: const [Color(0xFFFF3B30), Color(0xFFBF211E), Color(0xFF1D1D6B)],
          tracks: my,
        ),
      if (global.isNotEmpty)
        (
          region: 'Global',
          badge: 'Top 100',
          colors: const [Color(0xFFFF2D55), Color(0xFFE91E63), Color(0xFFB71C1C)],
          tracks: global,
        ),
      if (kr.isNotEmpty)
        (
          region: 'Korea',
          badge: 'Top 100',
          colors: const [Color(0xFF0A84FF), Color(0xFF5E5CE6), Color(0xFFFF375F)],
          tracks: kr,
        ),
      if (id.isNotEmpty)
        (
          region: 'Indonesia',
          badge: 'Top 100',
          colors: const [Color(0xFFFF9F0A), Color(0xFFFF3B30), Color(0xFF7B1FA2)],
          tracks: id,
        ),
      if (cp.isNotEmpty)
        (
          region: 'Taiwan & HK',
          badge: 'Top 100',
          colors: const [Color(0xFF30B0C7), Color(0xFF0A84FF), Color(0xFF1A237E)],
          tracks: cp,
        ),
    ];

    final cityCharts = <({
      String city,
      String subtitle,
      List<WorldwideTrack> tracks,
    })>[
      if (my.isNotEmpty)
        (
          city: 'Kuala Lumpur',
          subtitle: 'Malaysia Top 25',
          tracks: my.take(25).toList(),
        ),
      if (sg.isNotEmpty)
        (
          city: 'Singapore',
          subtitle: 'Singapore Top 25',
          tracks: sg.take(25).toList(),
        ),
      if (jp.isNotEmpty)
        (
          city: 'Tokyo',
          subtitle: 'Japan Top 25',
          tracks: jp.take(25).toList(),
        ),
      if (kr.isNotEmpty)
        (
          city: 'Seoul',
          subtitle: 'South Korea Top 25',
          tracks: kr.take(25).toList(),
        ),
      if (id.isNotEmpty)
        (
          city: 'Jakarta',
          subtitle: 'Indonesia Top 25',
          tracks: id.take(25).toList(),
        ),
      if (cp.isNotEmpty)
        (
          city: 'Taipei',
          subtitle: 'Taiwan & HK Top 25',
          tracks: cp.take(25).toList(),
        ),
      if (gb.isNotEmpty)
        (
          city: 'London',
          subtitle: 'United Kingdom Top 25',
          tracks: gb.take(25).toList(),
        ),
      if (us.isNotEmpty)
        (
          city: 'New York',
          subtitle: 'United States Top 25',
          tracks: us.take(25).toList(),
        ),
    ];

    return [
      // Featured New Releases Hero Carousel
      if (heroPool.isNotEmpty)
        SliverToBoxAdapter(
          child: _buildAppleHeroCarousel(
            tracks: heroPool,
            overline: 'NEW RELEASE',
            palette: palette,
          ),
        ),
      // Personalized Discovery Mixes
      if (tasteMixes.isNotEmpty)
        SliverToBoxAdapter(
          child: _buildRecommendedPlaylistsCarousel(
            title: 'Made For Your Taste',
            playlists: tasteMixes,
            palette: palette,
          ),
        ),
      // Dynamic Calendar-Aware Festive Chart (Christmas / CNY / Raya / Merdeka / Deepavali)
      if (festiveTracks.isNotEmpty)
        SliverToBoxAdapter(
          child: _buildAppleSquareCarousel(
            title: festiveMeta.title,
            tracks: festiveTracks.take(20).toList(),
            palette: palette,
            onHeaderTap: () => _openCollectionDetail(
              title: festiveMeta.title,
              subtitle: '${festiveMeta.subtitle} · ${festiveTracks.length} songs',
              tracks: festiveTracks,
            ),
          ),
        ),
      // Best of Current Year (Real Deezer Best of 2026 Editorial Playlist)
      if (bestOfYear.isNotEmpty)
        SliverToBoxAdapter(
          child: _buildAppleSquareCarousel(
            title: 'Best of ${DateTime.now().year}',
            tracks: bestOfYear.take(20).toList(),
            palette: palette,
            onHeaderTap: () => _openCollectionDetail(
              title: 'Best of ${DateTime.now().year}',
              subtitle: 'Official Year-End Editorial · ${bestOfYear.length} songs',
              tracks: bestOfYear,
            ),
          ),
        ),
      // + Add These Viral Hits (Real Deezer Viral Hits Editorial Playlist)
      if (viralHits.isNotEmpty)
        SliverToBoxAdapter(
          child: _buildViralHitsPagedRows(
            tracks: viralHits.take(16).toList(),
            palette: palette,
          ),
        ),
      // Trending Now (Real Deezer Official Global Chart - distinct from US City Chart)
      if (trendingNow.isNotEmpty)
        SliverToBoxAdapter(
          child: _buildAppleSquareCarousel(
            title: 'Trending Now',
            tracks: trendingNow.take(20).toList(),
            palette: palette,
            onHeaderTap: () => _openCollectionDetail(
              title: 'Trending Now',
              subtitle: 'Worldwide Live Trending · ${trendingNow.length} songs',
              tracks: trendingNow,
            ),
          ),
        ),
      // New This Week (Real Deezer New Music Friday - distinct from UK City Chart)
      if (newThisWeek.isNotEmpty)
        SliverToBoxAdapter(
          child: _buildAppleSquareCarousel(
            title: 'New This Week',
            tracks: newThisWeek.take(20).toList(),
            palette: palette,
            onHeaderTap: () => _openCollectionDetail(
              title: 'New This Week',
              subtitle: 'New Music Friday Releases · ${newThisWeek.length} songs',
              tracks: newThisWeek,
            ),
          ),
        ),
      // Malaysia's Favourite
      if (my.isNotEmpty)
        SliverToBoxAdapter(
          child: _buildAppleSquareCarousel(
            title: "Malaysia's Favourite",
            tracks: my.take(20).toList(),
            palette: palette,
            onHeaderTap: () => _openCollectionDetail(
              title: "Malaysia's Favourite",
              subtitle: 'Apple Music Malaysia · ${my.length} songs',
              tracks: my,
            ),
          ),
        ),
      // Page 7: The Top Songs of 2026 / Daily Top 100 >
      if (dailyTopCharts.isNotEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildAppleSectionHeader(
                  'Daily Top 100',
                  palette,
                  onTap: () => _openCollectionDetail(
                    title: 'Top 100: Global',
                    subtitle: 'Daily Top 100 · ${global.length} songs',
                    tracks: global.isNotEmpty ? global : my,
                  ),
                ),
                SizedBox(
                  height: 204,
                  child: ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    itemCount: dailyTopCharts.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 12),
                    itemBuilder: (context, index) {
                      final c = dailyTopCharts[index];
                      return GestureDetector(
                        onTap: () => _openCollectionDetail(
                          title: '${c.badge}: ${c.region}',
                          subtitle: 'CloudeX Music · ${c.tracks.length} songs',
                          tracks: c.tracks,
                        ),
                        child: SizedBox(
                          width: 158,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                width: 158,
                                height: 158,
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(14),
                                  gradient: LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: c.colors,
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text(
                                          c.badge,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        const Text(
                                          'music',
                                          style: TextStyle(
                                            color: Colors.white70,
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const Spacer(),
                                    Text(
                                      c.region,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 20,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      '${DateTime.now().year}',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 34,
                                        height: 1.0,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: -1.2,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 7),
                              Text(
                                'Top 100: ${c.region}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: palette.primaryText,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                'CloudeX Music',
                                maxLines: 1,
                                style: TextStyle(
                                  color: palette.mutedText,
                                  fontSize: 12.5,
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
        ),
      // Page 8: City Charts >
      if (cityCharts.isNotEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildAppleSectionHeader('City Charts', palette),
                SizedBox(
                  height: 204,
                  child: ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    itemCount: cityCharts.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 12),
                    itemBuilder: (context, index) {
                      final cc = cityCharts[index];
                      final leadArt = cc.tracks.first.artworkUrl;
                      return GestureDetector(
                        onTap: () => _openCollectionDetail(
                          title: 'Top 25: ${cc.city}',
                          subtitle: '${cc.subtitle} · ${cc.tracks.length} songs',
                          tracks: cc.tracks,
                        ),
                        child: SizedBox(
                          width: 158,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                width: 158,
                                height: 158,
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text(
                                          'Top 25',
                                          style: TextStyle(
                                            color: Colors.black,
                                            fontSize: 13,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                        Text(
                                          'music',
                                          style: TextStyle(
                                            color: Colors.black54,
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      cc.city,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.black,
                                        fontSize: 16,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Expanded(
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(8),
                                        child: SizedBox(
                                          width: double.infinity,
                                          child: leadArt.isNotEmpty
                                              ? CachedNetworkImage(
                                                  imageUrl: leadArt,
                                                  fit: BoxFit.cover,
                                                  errorWidget: (_, __, ___) =>
                                                      Container(
                                                    color: Colors.black12,
                                                  ),
                                                )
                                              : Container(
                                                  color: Colors.black12,
                                                ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 7),
                              Text(
                                'Top 25: ${cc.city}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: palette.primaryText,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                'CloudeX Music',
                                maxLines: 1,
                                style: TextStyle(
                                  color: palette.mutedText,
                                  fontSize: 12.5,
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
        ),
      // Page 8: More to Explore
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'More to Explore',
                style: TextStyle(
                  color: palette.primaryText,
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(height: 8),
              for (final item in <(String, VoidCallback)>[
                (
                  'Browse by Genre',
                  () => _selectMusicTab('search'),
                ),
                (
                  'Festival & Seasonal Charts',
                  () => _showFestiveChartsSheet(palette),
                ),
                (
                  'C-Pop & Mandopop Albums',
                  () {
                    final list = cpopAlbums.isNotEmpty ? cpopAlbums : cp;
                    if (list.isNotEmpty) {
                      _openCollectionDetail(
                        title: 'C-Pop & Mandopop',
                        subtitle: 'Apple Music Taiwan & HK · ${list.length} items',
                        tracks: list,
                      );
                    } else {
                      _selectMusicTab('search');
                    }
                  },
                ),
                (
                  'K-Pop Essentials',
                  () {
                    final list =
                        kpopEssentials.isNotEmpty ? kpopEssentials : kr;
                    if (list.isNotEmpty) {
                      _openCollectionDetail(
                        title: 'K-Pop Essentials',
                        subtitle: 'Official K-Pop Essentials · ${list.length} songs',
                        tracks: list,
                      );
                    }
                  },
                ),
                (
                  'Live Malaysia Radio',
                  () => _selectMusicTab('radio'),
                ),
              ]) ...[
                InkWell(
                  onTap: item.$2,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            item.$1,
                            style: TextStyle(
                              color: palette.primaryText,
                              fontSize: 17,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        Icon(
                          CupertinoIcons.chevron_right,
                          size: 16,
                          color: palette.mutedText,
                        ),
                      ],
                    ),
                  ),
                ),
                Divider(height: 1, color: palette.border.withValues(alpha: 0.45)),
              ],
            ],
          ),
        ),
      ),
    ];
  }

  void _showFestiveChartsSheet(AppPalette palette) {
    const festivals = <({
      String id,
      String title,
      String subtitle,
      IconData icon,
      Color color,
    })>[
      (
        id: 'festive_raya',
        title: 'Koleksi Lagu Raya Pilihan',
        subtitle: 'Aidilfitri & Ramadan Essentials',
        icon: CupertinoIcons.moon_stars_fill,
        color: Color(0xFF10B981),
      ),
      (
        id: 'festive_cny',
        title: 'Gong Xi Fa Cai · CNY Hits',
        subtitle: 'Chinese New Year Essentials',
        icon: CupertinoIcons.sparkles,
        color: Color(0xFFEF4444),
      ),
      (
        id: 'festive_deepavali',
        title: 'Deepavali Festival Hits',
        subtitle: 'Festival of Lights Playlist',
        icon: CupertinoIcons.sun_max_fill,
        color: Color(0xFFF59E0B),
      ),
      (
        id: 'festive_christmas',
        title: 'Christmas & Holiday Hits',
        subtitle: 'Global Holiday Chart',
        icon: CupertinoIcons.snow,
        color: Color(0xFF3B82F6),
      ),
      (
        id: 'festive_merdeka',
        title: 'Semangat Merdeka & Malaysia',
        subtitle: 'Lagu Patriotik & Ikonik Malaysia',
        icon: CupertinoIcons.flag_fill,
        color: Color(0xFF6366F1),
      ),
    ];

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: palette.isDark ? const Color(0xFF16161A) : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetCtx) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Festival & Seasonal Charts',
                style: TextStyle(
                  color: palette.primaryText,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 12),
              for (final f in festivals)
                ListTile(
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                  leading: Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: f.color.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Icon(f.icon, color: f.color, size: 20),
                  ),
                  title: Text(
                    f.title,
                    style: TextStyle(
                      color: palette.primaryText,
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                  subtitle: Text(
                    f.subtitle,
                    style: TextStyle(color: palette.mutedText, fontSize: 12.5),
                  ),
                  trailing: Icon(
                    CupertinoIcons.chevron_right,
                    size: 16,
                    color: palette.mutedText,
                  ),
                  onTap: () async {
                    Navigator.of(sheetCtx).pop();
                    final tracks = await _fetchDiscoverChartCached(f.id);
                    if (!mounted) return;
                    if (tracks.isNotEmpty) {
                      setState(() => _discoverHomeCharts[f.id] = tracks);
                      _openCollectionDetail(
                        title: f.title,
                        subtitle: '${f.subtitle} · ${tracks.length} songs',
                        tracks: tracks,
                      );
                    }
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // TAB 3: RADIO (Page 12 exact 3x2 Station Grid + Live Radio Cards)
  // ---------------------------------------------------------------------------
  List<Widget> _buildAppleMusicRadioTab(AppPalette palette, Color accentBlue) {
    final stations = _discoverRadioStations.isNotEmpty
        ? _discoverRadioStations
        : (_discoverHomeCharts['radio'] ?? const <WorldwideTrack>[]);

    if (stations.isEmpty) {
      return const [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: 64),
            child: Center(child: CupertinoActivityIndicator()),
          ),
        ),
      ];
    }

    final topSix = stations.take(6).toList();
    final featuredLive = stations.skip(6).isNotEmpty
        ? stations.skip(6).take(10).toList()
        : stations.take(10).toList();
    const tileAccents = <Color>[
      Color(0xFFFF2D55),
      Color(0xFF0A84FF),
      Color(0xFFFFB300),
      Color(0xFFE91E63),
      Color(0xFF1C1C1E),
      Color(0xFF32ADE6),
    ];

    return [
      // Page 12: 3x2 crisp white rounded station cards
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 22),
        sliver: SliverGrid(
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 0.94,
          ),
          delegate: SliverChildBuilderDelegate(
            (context, index) {
              final st = topSix[index];
              final c = tileAccents[index % tileAccents.length];
              return GestureDetector(
                onTap: () => unawaited(_playWorldwideTrack(st, queue: stations)),
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Center(
                          child: st.artworkUrl.isNotEmpty
                              ? ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: CachedNetworkImage(
                                    imageUrl: st.artworkUrl,
                                    width: 58,
                                    height: 58,
                                    fit: BoxFit.cover,
                                    errorWidget: (_, __, ___) => Text(
                                      st.title,
                                      textAlign: TextAlign.center,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: c,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w900,
                                        height: 1.05,
                                      ),
                                    ),
                                  ),
                                )
                              : Text(
                                  st.title,
                                  textAlign: TextAlign.center,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: c,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w900,
                                    height: 1.05,
                                  ),
                                ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Flexible(
                            child: Text(
                              st.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.black87,
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Text(
                            ' · radio',
                            style: TextStyle(
                              color: c,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
            childCount: topSix.length,
          ),
        ),
      ),
      // Page 12: Listen to Live Radio for Free
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildAppleSectionHeader(
                'Listen to Live Radio for Free',
                palette,
                onTap: _openMalaysiaRadioDirectory,
              ),
              SizedBox(
                height: 256,
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  itemCount: featuredLive.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 14),
                  itemBuilder: (context, index) {
                    final st = featuredLive[index];
                    final bgAccent = tileAccents[(index + 1) % tileAccents.length];
                    return GestureDetector(
                      onTap: () =>
                          unawaited(_playWorldwideTrack(st, queue: stations)),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(18),
                        child: Container(
                          width: 280,
                          color: bgAccent.withValues(alpha: 0.85),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              if (st.artworkUrl.isNotEmpty)
                                CachedNetworkImage(
                                  imageUrl: st.artworkUrl,
                                  fit: BoxFit.cover,
                                  errorWidget: (_, __, ___) =>
                                      const SizedBox.shrink(),
                                ),
                              DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      Colors.black.withValues(alpha: 0.15),
                                      Colors.black.withValues(alpha: 0.78),
                                    ],
                                  ),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      st.title,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 24,
                                        fontWeight: FontWeight.w800,
                                        height: 1.08,
                                      ),
                                    ),
                                    const Spacer(),
                                    Text(
                                      'LIVE RADIO · ${st.artist.isNotEmpty ? st.artist : 'Malaysia'}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white70,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Row(
                                      children: [
                                        const Icon(
                                          CupertinoIcons.play_circle_fill,
                                          color: Colors.white,
                                          size: 22,
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          'Listen Now',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 14,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    ];
  }

  // ---------------------------------------------------------------------------
  // TAB 4: LIBRARY (Real User Uploaded Cloud Music + Favorites + Playlists)
  // ---------------------------------------------------------------------------
  List<Widget> _buildAppleMusicLibraryTab(
    AppPalette palette,
    CloudState state,
    List<CloudFile> cloudAudioFiles,
    Color accentBlue,
  ) {
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 2, 18, 16),
          child: Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () => _showAddMusicOptions(context),
                  icon: const Icon(CupertinoIcons.cloud_upload_fill, size: 17),
                  label: const Text('Add Music'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: accentBlue,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _createDiscoverPlaylist(),
                  icon: const Icon(CupertinoIcons.music_note_list, size: 17),
                  label: const Text('New Playlist'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: palette.primaryText,
                    side: BorderSide(color: palette.border),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      if (_discoverPlaylists.isNotEmpty) ...[
        SliverToBoxAdapter(
          child: _buildAppleSectionHeader('Your Playlists', palette),
        ),
        SliverToBoxAdapter(
          child: SizedBox(
            height: 184,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              itemCount: _discoverPlaylists.length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (context, index) {
                final entry = _discoverPlaylists.entries.elementAt(index);
                final art = entry.value.isNotEmpty
                    ? entry.value.first.artworkUrl
                    : '';
                return GestureDetector(
                  onTap: () => _openCollectionDetail(
                    title: entry.key,
                    subtitle: 'Playlist · ${entry.value.length} songs',
                    tracks: entry.value,
                    playlistName: entry.key,
                  ),
                  child: SizedBox(
                    width: 136,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: SizedBox(
                            width: 136,
                            height: 136,
                            child: art.isNotEmpty
                                ? CachedNetworkImage(
                                    imageUrl: art,
                                    fit: BoxFit.cover,
                                  )
                                : Container(
                                    color: palette.primarySurface,
                                    child: Icon(
                                      CupertinoIcons.music_note_list,
                                      size: 36,
                                      color: accentBlue,
                                    ),
                                  ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          entry.key,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.primaryText,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          '${entry.value.length} songs',
                          style: TextStyle(
                            color: palette.mutedText,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
      if (_discoverSavedTracks.isNotEmpty) ...[
        SliverToBoxAdapter(
          child: _buildAppleSectionHeader(
            'Favorite Songs',
            palette,
            onTap: () => _openCollectionDetail(
              title: 'Favorite Songs',
              subtitle: '${_discoverSavedTracks.length} saved tracks',
              tracks: _discoverSavedTracks,
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
          sliver: SliverList.builder(
            itemCount: _discoverSavedTracks.take(6).length,
            itemBuilder: (context, index) => _buildDiscoverTrackRow(
              _discoverSavedTracks[index],
              palette,
              queue: _discoverSavedTracks,
            ),
          ),
        ),
      ],
      SliverToBoxAdapter(
        child: _buildAppleSectionHeader(
          'Uploaded Music (${cloudAudioFiles.length})',
          palette,
        ),
      ),
      if (cloudAudioFiles.isEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
            child: Center(
              child: Text(
                'Upload audio files or import from YouTube to build your cloud library.',
                textAlign: TextAlign.center,
                style: TextStyle(color: palette.mutedText, fontSize: 14),
              ),
            ),
          ),
        )
      else
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          sliver: SliverList.builder(
            itemCount: cloudAudioFiles.length,
            itemBuilder: (context, index) =>
                _buildOledTrackRow(cloudAudioFiles[index]),
          ),
        ),
    ];
  }

  // ---------------------------------------------------------------------------
  // TAB 5: SEARCH (Page 10 exact pill Search Bar + 2-Column Vibrant Genre Grid)
  // ---------------------------------------------------------------------------
  List<Widget> _buildAppleMusicSearchTab(
    AppPalette palette,
    String query,
    Color accentBlue,
  ) {
    const categories = <({
      String title,
      String query,
      List<Color> colors,
      IconData icon,
    })>[
      (
        title: 'Live Radio',
        query: '__radio__',
        colors: [Color(0xFFFF2D55), Color(0xFFD70015)],
        icon: CupertinoIcons.dot_radiowaves_left_right,
      ),
      (
        title: 'Pop',
        query: 'top pop hits 2026',
        colors: [Color(0xFFFF375F), Color(0xFFBF5AF2)],
        icon: CupertinoIcons.music_note_2,
      ),
      (
        title: 'Malaysia Hits',
        query: 'lagu melayu popular malaysia',
        colors: [Color(0xFF0A84FF), Color(0xFF5E5CE6)],
        icon: CupertinoIcons.flame_fill,
      ),
      (
        title: 'C-Pop',
        query: 'mandopop cantopop hits',
        colors: [Color(0xFF30B0C7), Color(0xFF0A84FF)],
        icon: CupertinoIcons.sparkles,
      ),
      (
        title: 'K-Pop',
        query: 'kpop hits 2026',
        colors: [Color(0xFFFF6482), Color(0xFFFF9F0A)],
        icon: CupertinoIcons.star_fill,
      ),
      (
        title: 'Hip-Hop',
        query: 'hip hop rap hits',
        colors: [Color(0xFFFF9F0A), Color(0xFFFF453A)],
        icon: CupertinoIcons.headphones,
      ),
      (
        title: 'Indonesia',
        query: 'lagu indonesia terbaru hits',
        colors: [Color(0xFF34C759), Color(0xFF00A896)],
        icon: CupertinoIcons.guitars,
      ),
      (
        title: 'Chill & Indie',
        query: 'chill lofi acoustic indie',
        colors: [Color(0xFF5E5CE6), Color(0xFF2C2C54)],
        icon: CupertinoIcons.moon_stars_fill,
      ),
    ];

    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
          child: CupertinoSearchTextField(
            controller: _discoverSearchCtrl,
            placeholder: 'Artists, Songs, Lyrics and more',
            placeholderStyle:
                TextStyle(color: palette.mutedText, fontSize: 15),
            style: TextStyle(color: palette.primaryText, fontSize: 15),
            backgroundColor: palette.isDark
                ? const Color(0xFF1C1C1E)
                : palette.secondarySurface,
            borderRadius: BorderRadius.circular(14),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            onChanged: (v) {
              _discoverDebounce?.cancel();
              _discoverDebounce = Timer(const Duration(milliseconds: 380), () {
                _loadDiscoverTracks(query: v);
              });
            },
            onSubmitted: (v) => _loadDiscoverTracks(query: v),
          ),
        ),
      ),
      if (query.isEmpty) ...[
        SliverToBoxAdapter(
          child: _buildAppleSectionHeader('Browse Categories', palette),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(18, 2, 18, 20),
          sliver: SliverGrid(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 1.58,
            ),
            delegate: SliverChildBuilderDelegate(
              (context, index) {
                final cat = categories[index];
                return GestureDetector(
                  onTap: () {
                    if (cat.query == '__radio__') {
                      _selectMusicTab('radio');
                    } else {
                      _discoverSearchCtrl.text = cat.query;
                      _loadDiscoverTracks(query: cat.query);
                    }
                  },
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: cat.colors,
                      ),
                    ),
                    child: Stack(
                      children: [
                        Positioned(
                          right: -4,
                          top: -4,
                          child: Icon(
                            cat.icon,
                            size: 56,
                            color: Colors.white.withValues(alpha: 0.22),
                          ),
                        ),
                        Align(
                          alignment: Alignment.bottomLeft,
                          child: Text(
                            cat.title,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.2,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
              childCount: categories.length,
            ),
          ),
        ),
      ] else if (_discoverLoading) ...[
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: 48),
            child: Center(child: CupertinoActivityIndicator()),
          ),
        ),
      ] else if (_discoverTracks.isEmpty) ...[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 42),
            child: Center(
              child: Text(
                'No matches for "$query".',
                style: TextStyle(color: palette.mutedText),
              ),
            ),
          ),
        ),
      ] else ...[
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
          sliver: SliverList.builder(
            itemCount: _discoverTracks.length,
            itemBuilder: (context, index) {
              final track = _discoverTracks[index];
              final previous =
                  index == 0 ? null : _discoverTracks[index - 1].catalogType;
              final heading = track.catalogType != previous
                  ? switch (track.catalogType) {
                      'artist' => 'Artists',
                      'album' => 'Albums',
                      _ => 'Songs',
                    }
                  : null;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (heading != null)
                    Padding(
                      padding: EdgeInsets.only(
                          top: index == 0 ? 2 : 18, bottom: 6),
                      child: Text(
                        heading,
                        style: TextStyle(
                          color: palette.secondaryText,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  _buildDiscoverTrackRow(
                    track,
                    palette,
                    queue: _discoverTracks,
                  ),
                ],
              );
            },
          ),
        ),
      ],
    ];
  }

  // ---------------------------------------------------------------------------
  // Shared Apple Music Section Builders (Hero, Square Carousel, 4-Row Viral)
  // ---------------------------------------------------------------------------
  Widget _buildAppleSectionHeader(
    String title,
    AppPalette palette, {
    VoidCallback? onTap,
    Widget? leading,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Row(
          children: [
            if (leading != null) ...[leading, const SizedBox(width: 6)],
            Flexible(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: palette.primaryText,
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.45,
                ),
              ),
            ),
            if (onTap != null) ...[
              const SizedBox(width: 4),
              Icon(
                CupertinoIcons.chevron_right,
                size: 17,
                color: palette.mutedText,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildAppleHeroCarousel({
    required List<WorldwideTrack> tracks,
    required String overline,
    required AppPalette palette,
  }) {
    final cardWidth = (MediaQuery.of(context).size.width * 0.85).clamp(280.0, 420.0);
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: SizedBox(
        height: 286,
        child: ListView.separated(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          itemCount: tracks.length,
          separatorBuilder: (_, __) => const SizedBox(width: 12),
          itemBuilder: (context, index) {
            final t = tracks[index];
            return GestureDetector(
              onTap: () => unawaited(_playWorldwideTrack(t, queue: tracks)),
              child: SizedBox(
                width: cardWidth,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      overline,
                      style: TextStyle(
                        color: palette.mutedText,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      t.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.primaryText,
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.35,
                      ),
                    ),
                    Text(
                      t.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.mutedText,
                        fontSize: 16,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            t.artworkUrl.isNotEmpty
                                ? CachedNetworkImage(
                                    imageUrl: t.artworkUrl,
                                    fit: BoxFit.cover,
                                    errorWidget: (_, __, ___) => Container(
                                      color: palette.primarySurface,
                                    ),
                                  )
                                : Container(color: palette.primarySurface),
                            DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Colors.transparent,
                                    Colors.black.withValues(alpha: 0.72),
                                  ],
                                  stops: const [0.45, 1.0],
                                ),
                              ),
                            ),
                            Positioned(
                              left: 14,
                              right: 72,
                              bottom: 12,
                              child: Text(
                                t.album.isNotEmpty
                                    ? '${t.album} · ${t.artist}'
                                    : 'Featured track by ${t.artist}',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                  height: 1.25,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                            if (t.artworkUrl.isNotEmpty)
                              Positioned(
                                right: 12,
                                bottom: 12,
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: CachedNetworkImage(
                                    imageUrl: t.artworkUrl,
                                    width: 48,
                                    height: 48,
                                    fit: BoxFit.cover,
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
          },
        ),
      ),
    );
  }

  Widget _buildRecommendedPlaylistsCarousel({
    required String title,
    required List<RecommendedMusicPlaylist> playlists,
    required AppPalette palette,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildAppleSectionHeader(title, palette),
          SizedBox(
            height: 214,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              itemCount: playlists.length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (context, index) {
                final pl = playlists[index];
                final mosaicArts = pl.tracks
                    .map((t) => t.artworkUrl)
                    .where((u) => u.isNotEmpty)
                    .toSet()
                    .take(4)
                    .toList();
                return GestureDetector(
                  onTap: () => _openCollectionDetail(
                    title: pl.title,
                    subtitle: pl.subtitle,
                    artworkUrl: pl.artworkUrl,
                    tracks: pl.tracks,
                  ),
                  child: SizedBox(
                    width: 162,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: SizedBox(
                            width: 162,
                            height: 162,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                if (mosaicArts.length >= 4)
                                  Column(
                                    children: [
                                      Expanded(
                                        child: Row(
                                          children: [
                                            Expanded(
                                              child: CachedNetworkImage(
                                                imageUrl: mosaicArts[0],
                                                fit: BoxFit.cover,
                                                memCacheWidth: 200,
                                                memCacheHeight: 200,
                                              ),
                                            ),
                                            Expanded(
                                              child: CachedNetworkImage(
                                                imageUrl: mosaicArts[1],
                                                fit: BoxFit.cover,
                                                memCacheWidth: 200,
                                                memCacheHeight: 200,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Expanded(
                                        child: Row(
                                          children: [
                                            Expanded(
                                              child: CachedNetworkImage(
                                                imageUrl: mosaicArts[2],
                                                fit: BoxFit.cover,
                                                memCacheWidth: 200,
                                                memCacheHeight: 200,
                                              ),
                                            ),
                                            Expanded(
                                              child: CachedNetworkImage(
                                                imageUrl: mosaicArts[3],
                                                fit: BoxFit.cover,
                                                memCacheWidth: 200,
                                                memCacheHeight: 200,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  )
                                else if (pl.artworkUrl.isNotEmpty)
                                  CachedNetworkImage(
                                    imageUrl: pl.artworkUrl,
                                    fit: BoxFit.cover,
                                    memCacheWidth: 360,
                                    memCacheHeight: 360,
                                  )
                                else
                                  Container(color: palette.primarySurface),
                                Positioned(
                                  left: 0,
                                  right: 0,
                                  bottom: 0,
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.topCenter,
                                        end: Alignment.bottomCenter,
                                        colors: [
                                          Colors.transparent,
                                          Colors.black.withValues(alpha: 0.72),
                                        ],
                                      ),
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.fromLTRB(
                                          10, 18, 10, 8),
                                      child: Text(
                                        pl.badge,
                                        style: const TextStyle(
                                          color: Colors.white70,
                                          fontSize: 9.5,
                                          letterSpacing: 0.7,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 7),
                        Text(
                          pl.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.primaryText,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          pl.subtitle,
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
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAppleSquareCarousel({
    required String title,
    required List<WorldwideTrack> tracks,
    required AppPalette palette,
    VoidCallback? onHeaderTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildAppleSectionHeader(title, palette, onTap: onHeaderTap),
          SizedBox(
            height: 204,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              itemCount: tracks.take(12).length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (context, index) {
                final track = tracks[index];
                return GestureDetector(
                  onTap: () => _playWorldwideTrack(track, queue: tracks),
                  child: SizedBox(
                    width: 154,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: SizedBox(
                            width: 154,
                            height: 154,
                            child: track.catalogType == 'radio'
                                ? _radioArtwork(track, palette, size: 154)
                                : track.artworkUrl.isEmpty
                                    ? Container(
                                        color: palette.primarySurface,
                                        child: Icon(
                                          CupertinoIcons.music_note_2,
                                          color: palette.mutedText,
                                          size: 32,
                                        ),
                                      )
                                    : CachedNetworkImage(
                                        imageUrl: track.artworkUrl,
                                        fit: BoxFit.cover,
                                        memCacheWidth: 360,
                                        memCacheHeight: 360,
                                        errorWidget: (_, __, ___) => Container(
                                          color: palette.primarySurface,
                                          child: Icon(
                                            CupertinoIcons.music_note_2,
                                            color: palette.mutedText,
                                          ),
                                        ),
                                      ),
                          ),
                        ),
                        const SizedBox(height: 7),
                        Text(
                          track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.primaryText,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          track.artist,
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
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildViralHitsPagedRows({
    required List<WorldwideTrack> tracks,
    required AppPalette palette,
    String headerTitle = 'Add These Viral Hits',
    String? headerSubtitle,
    bool showPlusIcon = true,
  }) {
    final pageCount = (tracks.length / 4).ceil().clamp(1, 5);
    final pageWidth =
        (MediaQuery.of(context).size.width * 0.86).clamp(290.0, 420.0);
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildAppleSectionHeader(
            headerTitle,
            palette,
            leading: showPlusIcon
                ? Icon(
                    CupertinoIcons.plus,
                    color: palette.mutedText,
                    size: 20,
                  )
                : null,
            onTap: () => _openCollectionDetail(
              title: headerTitle,
              subtitle:
                  headerSubtitle ?? 'Trending Worldwide · ${tracks.length} songs',
              tracks: tracks,
            ),
          ),
          SizedBox(
            height: 256,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              itemCount: pageCount,
              separatorBuilder: (_, __) => const SizedBox(width: 14),
              itemBuilder: (context, pageIdx) {
                final slice = tracks.skip(pageIdx * 4).take(4).toList();
                return SizedBox(
                  width: pageWidth,
                  child: Column(
                    children: [
                      for (int i = 0; i < slice.length; i++) ...[
                        _buildCompactViralTrackRow(slice[i], tracks, palette),
                        if (i < slice.length - 1)
                          Divider(
                            height: 1,
                            indent: 60,
                            color: palette.border.withValues(alpha: 0.4),
                          ),
                      ],
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCompactViralTrackRow(
    WorldwideTrack track,
    List<WorldwideTrack> queue,
    AppPalette palette,
  ) {
    return InkWell(
      onTap: () => unawaited(_playWorldwideTrack(track, queue: queue)),
      child: SizedBox(
        height: 62,
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: 48,
                height: 48,
                child: track.artworkUrl.isNotEmpty
                    ? CachedNetworkImage(
                        imageUrl: track.artworkUrl,
                        fit: BoxFit.cover,
                        memCacheWidth: 140,
                        memCacheHeight: 140,
                        errorWidget: (_, __, ___) => Container(
                          color: palette.primarySurface,
                        ),
                      )
                    : Container(color: palette.primarySurface),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    track.title,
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
                    track.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: palette.mutedText,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              onPressed: () => _addDiscoverTrackToPlaylist(track),
              icon: Icon(
                CupertinoIcons.plus_circle,
                size: 19,
                color: palette.mutedText,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMusicTabBar(AppPalette palette) {
    const items = <(String, String, IconData)>[
      ('home', 'Home', CupertinoIcons.house_fill),
      ('new', 'New', CupertinoIcons.square_grid_2x2_fill),
      ('radio', 'Radio', CupertinoIcons.dot_radiowaves_left_right),
      ('library', 'Library', CupertinoIcons.music_note_list),
      ('search', 'Search', CupertinoIcons.search),
    ];
    const activeBlue = Color(0xFF0A84FF);
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: LiquidGlass(
        blur: 22,
        opacity: palette.isDark ? 0.16 : 0.22,
        materialLevel: 2,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
        borderRadius: BorderRadius.circular(30),
        child: Row(
          children: [
            for (final item in items)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: _musicTab == item.$1,
                  label: item.$2,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _selectMusicTab(item.$1),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Icon(item.$3,
                            size: 20,
                            color: _musicTab == item.$1
                                ? activeBlue
                                : palette.primaryText.withValues(alpha: 0.78)),
                        const SizedBox(height: 3),
                        Text(item.$2,
                            style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: _musicTab == item.$1
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: _musicTab == item.$1
                                    ? activeBlue
                                    : palette.primaryText
                                        .withValues(alpha: 0.78))),
                      ]),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildCinemaPosterHome(CloudState state, List<CloudFile> audioFiles) {
    final canPop = Navigator.of(context).canPop();
    CloudFile? lastPlayedTrack;
    if (_currentFile != null &&
        audioFiles.any((f) => f.id == _currentFile!.id)) {
      lastPlayedTrack = _currentFile;
    } else if (_lastPlayedId != null) {
      for (final f in audioFiles) {
        if (f.id == _lastPlayedId) {
          lastPlayedTrack = f;
          break;
        }
      }
    }
    lastPlayedTrack ??= audioFiles.isNotEmpty ? audioFiles.first : null;
    final visibleList = (_studioSection == 'favorites' || _studioFavoritesOnly)
        ? audioFiles.where((f) => f.isFavorite).toList()
        : audioFiles;
    final palette = AppPalette.of(context);

    return Column(
      children: [
        SafeArea(
          bottom: false,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
                _showSearch ? 16 : (canPop ? 6 : 20), 6, 10, 8),
            child: Row(
              children: [
                if (!_showSearch && canPop)
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(40, 40),
                    onPressed: () => Navigator.of(context).maybePop(),
                    child: Icon(
                      CupertinoIcons.chevron_back,
                      color: palette.primaryText,
                      size: 24,
                    ),
                  ),
                if (_showSearch)
                  Expanded(
                    child: CupertinoSearchTextField(
                      controller: _searchCtrl,
                      autofocus: true,
                      placeholder: 'Search tracks...',
                      placeholderStyle:
                          TextStyle(color: palette.mutedText, fontSize: 14),
                      style:
                          TextStyle(color: palette.primaryText, fontSize: 14),
                      backgroundColor: palette.secondarySurface,
                      borderRadius: BorderRadius.circular(14),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 9),
                      onChanged: (_) => setState(() {}),
                    ),
                  )
                else ...[
                  Text(
                    'Studio',
                    style: TextStyle(
                      color: palette.primaryText,
                      fontSize: 28,
                      fontWeight: FontWeight.w500,
                      letterSpacing: -0.5,
                    ),
                  ),
                  const Spacer(),
                ],
                if (_showSearch)
                  CupertinoButton(
                    padding: const EdgeInsets.only(left: 10),
                    minimumSize: const Size(0, 38),
                    onPressed: () => setState(() {
                      _showSearch = false;
                      _searchCtrl.clear();
                    }),
                    child: Text(
                      'Cancel',
                      style: TextStyle(
                        color: palette.primaryText,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  )
                else ...[
                  LiquidGlassCircleButton(
                    icon: CupertinoIcons.search,
                    size: 38,
                    iconSize: 18,
                    onTap: () => setState(() => _showSearch = true),
                  ),
                  const SizedBox(width: 8),
                  LiquidGlassCircleButton(
                    icon: CupertinoIcons.add,
                    size: 38,
                    iconSize: 20,
                    onTap: () => _showAddMusicOptions(context),
                  ),
                ],
              ],
            ),
          ),
        ),

        // Pinned (Non-Scrolling) Last Played Poster Card
        if (lastPlayedTrack != null && !_showSearch)
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 2, 18, 12),
            child: FutureBuilder<SongProfile>(
              future: SongProfileService().getProfile(
                lastPlayedTrack.id,
                fallbackFile: lastPlayedTrack,
              ),
              builder: (context, snap) {
                final track = lastPlayedTrack!;
                final profile = snap.data;
                final title = profile?.title ?? track.filename;
                final artist = profile?.artist ?? '';
                final hasCover = profile?.hasCover ?? false;
                final isCurrent = _currentFile?.id == track.id;

                return GestureDetector(
                  onTap: () async {
                    if (!isCurrent) {
                      await _playFile(track, audioFiles);
                    }
                    if (context.mounted) _openNowPlaying(context);
                  },
                  child: Container(
                    height: 164,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(20),
                      color: palette.primarySurface,
                      border: palette.isDark
                          ? null
                          : Border.all(color: palette.border, width: 0.8),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (hasCover)
                          _buildAlbumArtwork(profile,
                              size: double.infinity, iconSize: 54)
                        else
                          Center(
                            child: Padding(
                              padding: const EdgeInsets.only(bottom: 24),
                              child: Icon(
                                CupertinoIcons.music_note_2,
                                color: palette.isDark
                                    ? const Color(0xFF27272A)
                                    : const Color(0xFFD4D4D8),
                                size: 64,
                              ),
                            ),
                          ),
                        if (hasCover)
                          Container(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                stops: const [0.0, 0.35, 1.0],
                                colors: [
                                  Colors.black.withValues(alpha: 0.42),
                                  Colors.transparent,
                                  Colors.black.withValues(alpha: 0.8),
                                ],
                              ),
                            ),
                          ),
                        Positioned(
                          top: 16,
                          left: 18,
                          child: Text(
                            'Last played',
                            style: TextStyle(
                              color: hasCover
                                  ? Colors.white.withValues(alpha: 0.85)
                                  : palette.mutedText,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                              letterSpacing: 0.1,
                            ),
                          ),
                        ),
                        Positioned(
                          left: 18,
                          right: 16,
                          bottom: 16,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    MarqueeText(
                                      title,
                                      style: TextStyle(
                                        color: hasCover
                                            ? Colors.white
                                            : palette.primaryText,
                                        fontSize: 21,
                                        fontWeight: FontWeight.w600,
                                        letterSpacing: -0.3,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      artist.isNotEmpty
                                          ? artist
                                          : 'CloudeX Audio',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: hasCover
                                            ? const Color(0xFFD4D4D8)
                                            : palette.secondaryText,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              GestureDetector(
                                onTap: () => _playFile(track, audioFiles),
                                child: Container(
                                  width: 42,
                                  height: 42,
                                  decoration: BoxDecoration(
                                    color: hasCover
                                        ? Colors.white
                                        : palette.primaryText,
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    isCurrent && _isPlaying
                                        ? CupertinoIcons.pause_fill
                                        : CupertinoIcons.play_fill,
                                    color: hasCover
                                        ? Colors.black
                                        : palette.background,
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
                );
              },
            ),
          ),
        Expanded(
          child: CustomScrollView(
            physics: const BouncingScrollPhysics(),
            slivers: [
              // Section Switcher (Tracks · Favorites · Albums · Discover) + Shuffle
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 0, 14, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          physics: const BouncingScrollPhysics(),
                          child: Row(
                            children: [
                              for (final seg in const [
                                ('all', 'Tracks'),
                                ('favorites', 'Favorites'),
                                ('albums', 'Albums'),
                                ('discover', 'Discover'),
                              ])
                                Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: GestureDetector(
                                    onTap: () {
                                      setState(() {
                                        _studioSection = seg.$1;
                                        _studioFavoritesOnly =
                                            seg.$1 == 'favorites';
                                        _selectedAlbumFilter = null;
                                      });
                                      if (seg.$1 == 'discover' &&
                                          _discoverTracks.isEmpty &&
                                          !_discoverLoading) {
                                        _loadDiscoverTracks();
                                      }
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 12, vertical: 6),
                                      decoration: BoxDecoration(
                                        color: _studioSection == seg.$1
                                            ? palette.primaryText
                                            : palette.secondarySurface,
                                        borderRadius:
                                            BorderRadius.circular(999),
                                      ),
                                      child: Text(
                                        seg.$2,
                                        style: TextStyle(
                                          color: _studioSection == seg.$1
                                              ? palette.background
                                              : palette.secondaryText,
                                          fontSize: 12.5,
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
                      if (audioFiles.isNotEmpty && _studioSection != 'discover')
                        CupertinoButton(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          minimumSize: const Size(34, 34),
                          onPressed: () {
                            final shuffled = List<CloudFile>.from(visibleList)
                              ..shuffle();
                            if (shuffled.isNotEmpty) {
                              _playFile(shuffled.first, shuffled);
                            }
                          },
                          child: Icon(
                            CupertinoIcons.shuffle,
                            color: palette.secondaryText,
                            size: 18,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (_studioSection == 'discover') ...[
                SliverToBoxAdapter(
                  child: _buildDiscoverHeader(palette),
                ),
                if (_showDiscoverPlaylists)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(18, 8, 18, 24),
                      child: _discoverPlaylists.isEmpty
                          ? Center(
                              child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                  Text(
                                      'Build a playlist from songs you discover.',
                                      style:
                                          TextStyle(color: palette.mutedText)),
                                  const SizedBox(height: 10),
                                  CupertinoButton.filled(
                                      onPressed: () =>
                                          _createDiscoverPlaylist(),
                                      child: const Text('Create playlist')),
                                ]))
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                  for (final entry
                                      in _discoverPlaylists.entries) ...[
                                    Padding(
                                        padding: const EdgeInsets.only(
                                            top: 8, bottom: 6),
                                        child: Row(children: [
                                          Expanded(
                                              child: Text(entry.key,
                                                  style: TextStyle(
                                                      color:
                                                          palette.primaryText,
                                                      fontSize: 17,
                                                      fontWeight:
                                                          FontWeight.w700))),
                                          Text('${entry.value.length} songs',
                                              style: TextStyle(
                                                  color: palette.mutedText,
                                                  fontSize: 12)),
                                        ])),
                                    for (final track in entry.value)
                                      _buildDiscoverTrackRow(track, palette,
                                          queue: entry.value),
                                  ],
                                ]),
                    ),
                  )
                else if (_showDiscoverFavorites)
                  if (_discoverSavedTracks.isEmpty)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 36),
                        child: Center(
                          child: Text(
                              'Your Discover favorites will appear here.',
                              style: TextStyle(
                                  color: palette.mutedText, fontSize: 13)),
                        ),
                      ),
                    )
                  else
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
                      sliver: SliverList(
                        delegate: SliverChildBuilderDelegate(
                          (ctx, idx) => _buildDiscoverTrackRow(
                              _discoverSavedTracks[idx], palette,
                              queue: _discoverSavedTracks),
                          childCount: _discoverSavedTracks.length,
                        ),
                      ),
                    )
                else if (_discoverSearchCtrl.text.trim().isEmpty)
                  SliverToBoxAdapter(child: _buildDiscoverHome(palette))
                else if (_discoverLoading)
                  const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: 42),
                      child: Center(child: CupertinoActivityIndicator()),
                    ),
                  )
                else if (_discoverTracks.isEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 36),
                      child: Center(
                        child: Text(
                          'No songs found. Try another title or artist.',
                          style:
                              TextStyle(color: palette.mutedText, fontSize: 13),
                        ),
                      ),
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
                    sliver: SliverList(
                      delegate: SliverChildBuilderDelegate(
                        (ctx, idx) {
                          final track = _discoverTracks[idx];
                          final previousType = idx == 0
                              ? null
                              : _discoverTracks[idx - 1].catalogType;
                          final heading = track.catalogType != previousType
                              ? switch (track.catalogType) {
                                  'artist' => 'Artists',
                                  'album' => 'Albums',
                                  _ => 'Songs',
                                }
                              : null;
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (heading != null)
                                Padding(
                                  padding: EdgeInsets.only(
                                      top: idx == 0 ? 2 : 18, bottom: 5),
                                  child: Text(heading,
                                      style: TextStyle(
                                          color: palette.secondaryText,
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700)),
                                ),
                              _buildDiscoverTrackRow(
                    track,
                    palette,
                    queue: _discoverTracks,
                  ),
                            ],
                          );
                        },
                        childCount: _discoverTracks.length,
                      ),
                    ),
                  ),
              ] else if (audioFiles.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: _buildFreshEmptyState(context),
                )
              else ...[
                if (_studioSection == 'albums')
                  SliverToBoxAdapter(
                    child: _buildMusicAlbumsSection(audioFiles, palette),
                  )
                else if (visibleList.isEmpty)
                  const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: 36),
                      child: Center(
                        child: Text(
                          'No favorite tracks yet',
                          style: TextStyle(
                              color: Color(0xFF71717A), fontSize: 13.5),
                        ),
                      ),
                    ),
                  )
                else
                  SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, index) =>
                          _buildOledTrackRow(visibleList[index]),
                      childCount: visibleList.length,
                    ),
                  ),
              ],

              const SliverToBoxAdapter(child: SizedBox(height: 110)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDiscoverHeader(AppPalette palette) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 2, 18, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_discoverCatalogDetail != null)
            Row(children: [
              CupertinoButton(
                padding: const EdgeInsets.only(right: 8),
                minimumSize: const Size(30, 30),
                onPressed: () {
                  setState(() => _discoverCatalogDetail = null);
                  _loadDiscoverTracks(query: _discoverSearchCtrl.text);
                },
                child: Icon(CupertinoIcons.chevron_back,
                    color: palette.primaryText, size: 17),
              ),
              Expanded(
                child: Text(
                  '${_discoverCatalogDetail!.catalogType == 'artist' ? 'Artist' : 'Album'} · ${_discoverCatalogDetail!.title}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      color: palette.primaryText,
                      fontSize: 16,
                      fontWeight: FontWeight.w700),
                ),
              ),
            ]),
          CupertinoSearchTextField(
            controller: _discoverSearchCtrl,
            placeholder: 'Search any song, artist, or classic worldwide...',
            placeholderStyle:
                TextStyle(color: palette.mutedText, fontSize: 13.5),
            style: TextStyle(color: palette.primaryText, fontSize: 14),
            backgroundColor: palette.secondarySurface,
            borderRadius: BorderRadius.circular(12),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            onChanged: (v) {
              _discoverDebounce?.cancel();
              _discoverDebounce = Timer(const Duration(milliseconds: 420), () {
                _loadDiscoverTracks(query: v);
              });
            },
            onSubmitted: (v) => _loadDiscoverTracks(query: v),
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            child: Row(
              children: [
                GestureDetector(
                  onTap: () => setState(() {
                    _showDiscoverPlaylists = !_showDiscoverPlaylists;
                    _showDiscoverFavorites = false;
                  }),
                  child: Container(
                    margin: const EdgeInsets.only(right: 6),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                    decoration: BoxDecoration(
                      color: _showDiscoverPlaylists
                          ? const Color(0xFF0A84FF)
                          : palette.secondarySurface,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text('Playlists',
                        style: TextStyle(
                          color: _showDiscoverPlaylists
                              ? Colors.white
                              : palette.secondaryText,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        )),
                  ),
                ),
                GestureDetector(
                  onTap: () => setState(() {
                    _showDiscoverFavorites = !_showDiscoverFavorites;
                    _showDiscoverPlaylists = false;
                  }),
                  child: Container(
                    margin: const EdgeInsets.only(right: 6),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                    decoration: BoxDecoration(
                      color: _showDiscoverFavorites
                          ? const Color(0xFF0A84FF)
                          : palette.secondarySurface,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text('Favorites',
                        style: TextStyle(
                          color: _showDiscoverFavorites
                              ? Colors.white
                              : palette.secondaryText,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        )),
                  ),
                ),
                for (final p in WorldwideMusicService.presets)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: GestureDetector(
                      onTap: () {
                        _discoverSearchCtrl.clear();
                        setState(() {
                          _discoverPreset = p.id;
                          _showDiscoverFavorites = false;
                          _showDiscoverPlaylists = false;
                        });
                        _loadDiscoverTracks(query: '');
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 11, vertical: 6),
                        decoration: BoxDecoration(
                          color: _discoverSearchCtrl.text.trim().isEmpty &&
                                  _discoverPreset == p.id
                              ? const Color(0xFF0A84FF)
                              : palette.secondarySurface,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          p.label,
                          style: TextStyle(
                            color: _discoverSearchCtrl.text.trim().isEmpty &&
                                    _discoverPreset == p.id
                                ? Colors.white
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
        ],
      ),
    );
  }

  Widget _buildDiscoverHome(AppPalette palette) {
    final sections = <({String title, String id})>[
      if (DateTime.now().month == 11 || DateTime.now().month == 12)
        (title: 'Christmas Is Coming to Town', id: 'seasonal'),
      (title: 'Top 10 Global', id: 'global'),
      (title: 'Top songs in Malaysia', id: 'my'),
      (title: 'Malaysia Radio', id: 'radio'),
      (title: 'Top 10 K-Pop', id: 'kr'),
      (title: 'Indonesia hits', id: 'id'),
      (title: 'United States chart', id: 'us'),
      (title: 'United Kingdom chart', id: 'gb'),
    ];
    if (_discoverRecents.isEmpty && _discoverHomeCharts.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 38),
        child: Center(child: CupertinoActivityIndicator()),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_discoverRecents.isNotEmpty) ...[
          _discoverHomeSection('Recently Played', _discoverRecents, palette),
          const SizedBox(height: 14),
        ],
        for (final section in sections)
          if ((_discoverHomeCharts[section.id] ?? const <WorldwideTrack>[])
              .isNotEmpty)
            _discoverHomeSection(
              section.title,
              _discoverHomeCharts[section.id]!,
              palette,
              onSeeAll:
                  section.id == 'radio' ? _openMalaysiaRadioDirectory : null,
            ),
        if (_discoverHomeCharts.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 22),
            child: Center(
                child: Text(
                    'Charts are unavailable right now. Try again when you are back online.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: palette.mutedText, fontSize: 13))),
          ),
      ],
    );
  }

  Widget _radioArtwork(WorldwideTrack station, AppPalette palette,
      {double size = 44}) {
    final initials = station.title
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .take(2)
        .map((part) => part.characters.first.toUpperCase())
        .join();
    final colors = <Color>[
      palette.primaryAccent,
      const Color(0xFF5E5CE6),
      const Color(0xFF30B0C7),
      const Color(0xFFFF9F0A),
    ];
    final color = colors[station.title.hashCode.abs() % colors.length];
    return SizedBox.square(
      dimension: size,
      child: station.artworkUrl.isNotEmpty
          ? CachedNetworkImage(
              imageUrl: station.artworkUrl,
              fit: BoxFit.cover,
              errorWidget: (_, __, ___) => _radioArtworkFallback(
                  initials.isEmpty ? 'FM' : initials, color, size),
            )
          : _radioArtworkFallback(
              initials.isEmpty ? 'FM' : initials, color, size),
    );
  }

  Widget _radioArtworkFallback(String initials, Color color, double size) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [color.withValues(alpha: .95), const Color(0xFF17171B)],
        ),
      ),
      child: Stack(alignment: Alignment.center, children: [
        Icon(CupertinoIcons.dot_radiowaves_left_right,
            color: Colors.white.withValues(alpha: .18), size: size * .78),
        Text(initials,
            maxLines: 1,
            style: TextStyle(
                color: Colors.white,
                fontSize: size * .28,
                fontWeight: FontWeight.w800,
                letterSpacing: -.4)),
      ]),
    );
  }

  Future<void> _openMalaysiaRadioDirectory() async {
    final stations = _discoverRadioStations.isNotEmpty
        ? _discoverRadioStations
        : await _fetchDiscoverChartCached('radio');
    if (!mounted) return;
    if (stations.isEmpty) {
      _showCleanAudioNotice(
          'Malaysia radio directory is unavailable. Try again when you are online.');
      return;
    }
    final palette = AppPalette.of(context);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: palette.primarySurface,
      builder: (sheetContext) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.88,
        minChildSize: 0.55,
        builder: (context, scrollController) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 12, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Malaysia Radio',
                            style: TextStyle(
                                color: palette.primaryText,
                                fontSize: 20,
                                fontWeight: FontWeight.w700)),
                        const SizedBox(height: 3),
                        Text('Live stations from the radio directory',
                            style: TextStyle(
                                color: palette.mutedText, fontSize: 12)),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close radio directory',
                    onPressed: () => Navigator.pop(sheetContext),
                    icon: Icon(CupertinoIcons.xmark,
                        color: palette.secondaryText),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: palette.border),
            Expanded(
              child: ListView.separated(
                controller: scrollController,
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 20),
                itemCount: stations.length,
                separatorBuilder: (_, __) =>
                    Divider(height: 1, color: palette.border),
                itemBuilder: (context, index) {
                  final station = stations[index];
                  final details = [station.artist, station.album]
                      .where((part) => part.trim().isNotEmpty)
                      .join(' · ');
                  return ListTile(
                    minVerticalPadding: 8,
                    leading: ClipRRect(
                      borderRadius: BorderRadius.circular(9),
                      child: _radioArtwork(station, palette),
                    ),
                    title: Text(station.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: palette.primaryText,
                            fontWeight: FontWeight.w600)),
                    subtitle: details.isEmpty
                        ? null
                        : Text(details,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: palette.mutedText)),
                    trailing: Icon(CupertinoIcons.play_fill,
                        color: palette.primaryAccent),
                    onTap: () {
                      Navigator.pop(sheetContext);
                      unawaited(_playWorldwideTrack(station, queue: stations));
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _discoverHomeSection(
    String title,
    List<WorldwideTrack> tracks,
    AppPalette palette, {
    VoidCallback? onSeeAll,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 8, 5),
          child: Row(
            children: [
              Expanded(
                child: Text(title,
                    style: TextStyle(
                        color: palette.primaryText,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.35)),
              ),
              if (onSeeAll != null)
                CupertinoButton(
                  minimumSize: const Size(0, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  onPressed: onSeeAll,
                  child: Text('All stations',
                      style: TextStyle(
                          color: palette.primaryAccent,
                          fontSize: 12,
                          fontWeight: FontWeight.w600)),
                ),
            ],
          ),
        ),
        SizedBox(
          height: 174,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            itemCount: tracks.take(10).length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final track = tracks[index];
              return GestureDetector(
                onTap: () => _playWorldwideTrack(track, queue: tracks),
                child: SizedBox(
                  width: 118,
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: SizedBox(
                            width: 118,
                            height: 118,
                            child: track.catalogType == 'radio'
                                ? _radioArtwork(track, palette, size: 118)
                                : track.artworkUrl.isEmpty
                                    ? Container(
                                        color: palette.primarySurface,
                                        child: Icon(CupertinoIcons.music_note_2,
                                            color: palette.mutedText))
                                    : CachedNetworkImage(
                                        imageUrl: track.artworkUrl,
                                        fit: BoxFit.cover,
                                        memCacheWidth: 300,
                                        memCacheHeight: 300,
                                        errorWidget: (_, __, ___) => Container(
                                            color: palette.primarySurface,
                                            child: Icon(
                                                CupertinoIcons.music_note_2,
                                                color: palette.mutedText))),
                          ),
                        ),
                        const SizedBox(height: 7),
                        Text(track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                color: palette.primaryText,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600)),
                        Text(track.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                color: palette.mutedText, fontSize: 11.5)),
                      ]),
                ),
              );
            },
          ),
        ),
      ]),
    );
  }

  Widget _buildDiscoverTrackRow(WorldwideTrack t, AppPalette palette,
      {List<WorldwideTrack>? queue}) {
    final isSong = t.catalogType == 'song';
    final isRadio = t.catalogType == 'radio';
    final isResolving = _resolvingTrackId == t.id;
    final isPlayingThis = _currentFile?.id == t.id && _isPlaying;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _playWorldwideTrack(t, queue: queue),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 9),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    width: 48,
                    height: 48,
                    color: palette.primarySurface,
                    child: t.artworkUrl.isNotEmpty
                        ? CachedNetworkImage(
                            imageUrl: t.artworkUrl,
                            width: 48,
                            height: 48,
                            memCacheWidth: 144,
                            memCacheHeight: 144,
                            fit: BoxFit.cover,
                            placeholder: (_, __) => Icon(
                              CupertinoIcons.music_note_2,
                              color: palette.mutedText,
                              size: 20,
                            ),
                            errorWidget: (_, __, ___) => Icon(
                              CupertinoIcons.music_note_2,
                              color: palette.mutedText,
                              size: 20,
                            ),
                          )
                        : Icon(
                            CupertinoIcons.music_note_2,
                            color: palette.mutedText,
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
                        t.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: isPlayingThis
                              ? const Color(0xFF0A84FF)
                              : palette.primaryText,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        isRadio
                            ? 'Malaysia radio · ${t.source}'
                            : '${t.artist}${t.album.isNotEmpty ? ' · ${t.album}' : ''}${t.formattedDuration.isNotEmpty ? ' · ${t.formattedDuration}' : ''}',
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
                if (isResolving)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 10),
                    child: CupertinoActivityIndicator(radius: 9),
                  )
                else ...[
                  if (isSong)
                    CupertinoButton(
                      padding: const EdgeInsets.symmetric(horizontal: 5),
                      minimumSize: const Size(30, 32),
                      onPressed: () => _toggleDiscoverFavorite(t),
                      child: Icon(
                        _discoverFavoriteIds.contains(t.id)
                            ? CupertinoIcons.heart_fill
                            : CupertinoIcons.heart,
                        size: 18,
                        color: _discoverFavoriteIds.contains(t.id)
                            ? const Color(0xFFFF375F)
                            : palette.secondaryText,
                      ),
                    ),
                  if (isSong)
                    CupertinoButton(
                      padding: const EdgeInsets.symmetric(horizontal: 5),
                      minimumSize: const Size(30, 32),
                      onPressed: () => _addDiscoverTrackToPlaylist(t),
                      child: Icon(CupertinoIcons.music_note_list,
                          size: 18, color: palette.secondaryText),
                    ),
                  if (isSong)
                    CupertinoButton(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      minimumSize: const Size(32, 32),
                      onPressed: () => _saveWorldwideTrackToCloud(t),
                      child: Icon(
                        CupertinoIcons.cloud_download,
                        size: 18,
                        color: palette.secondaryText,
                      ),
                    ),
                  CupertinoButton(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    minimumSize: const Size(32, 32),
                    onPressed: () => _playWorldwideTrack(t, queue: queue),
                    child: Icon(
                      isPlayingThis
                          ? CupertinoIcons.pause_fill
                          : isSong || isRadio
                              ? CupertinoIcons.play_fill
                              : CupertinoIcons.chevron_right,
                      size: 18,
                      color: palette.primaryText,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        Divider(height: 1, thickness: 0.4, color: palette.border),
      ],
    );
  }

  Widget _buildMusicAlbumsSection(
      List<CloudFile> audioFiles, AppPalette palette) {
    return FutureBuilder<List<({CloudFile file, SongProfile profile})>>(
      future: Future.wait(
        audioFiles.map((f) async {
          final p =
              await SongProfileService().getProfile(f.id, fallbackFile: f);
          return (file: f, profile: p);
        }),
      ),
      builder: (context, snap) {
        if (!snap.hasData) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 40),
            child: Center(child: CupertinoActivityIndicator()),
          );
        }
        final grouped =
            <String, List<({CloudFile file, SongProfile profile})>>{};
        for (final item in snap.data!) {
          final rawAlbum = item.profile.album.trim();
          final albumName =
              rawAlbum.isEmpty ? 'Singles & Uncategorized' : rawAlbum;
          grouped.putIfAbsent(albumName, () => []).add(item);
        }
        if (_selectedAlbumFilter != null &&
            grouped.containsKey(_selectedAlbumFilter)) {
          final albumTracks = grouped[_selectedAlbumFilter]!;
          return Padding(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CupertinoButton(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(30, 30),
                      onPressed: () =>
                          setState(() => _selectedAlbumFilter = null),
                      child: Icon(CupertinoIcons.chevron_back,
                          size: 18, color: palette.primaryText),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _selectedAlbumFilter!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.primaryText,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Text(
                      '${albumTracks.length} track(s)',
                      style:
                          TextStyle(color: palette.mutedText, fontSize: 12.5),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                for (final t in albumTracks) _buildOledTrackRow(t.file),
              ],
            ),
          );
        }

        final albumNames = grouped.keys.toList()..sort();
        return Padding(
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
          child: GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: albumNames.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 12,
              mainAxisSpacing: 14,
              childAspectRatio: 0.84,
            ),
            itemBuilder: (ctx, idx) {
              final name = albumNames[idx];
              final tracks = grouped[name]!;
              final coverProfile = tracks.map((e) => e.profile).firstWhere(
                  (p) => p.hasCover,
                  orElse: () => tracks.first.profile);
              return GestureDetector(
                onTap: () => setState(() => _selectedAlbumFilter = name),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: Container(
                          width: double.infinity,
                          color: palette.primarySurface,
                          child: _buildAlbumArtwork(coverProfile,
                              size: double.infinity, iconSize: 38),
                        ),
                      ),
                    ),
                    const SizedBox(height: 7),
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.primaryText,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      '${tracks.length} ${tracks.length == 1 ? 'track' : 'tracks'}',
                      style: TextStyle(color: palette.mutedText, fontSize: 12),
                    ),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // DESIGN 2: CLOUDEX NATIVE OLED AUDIO FILES (Opened from Library -> Audio)
  // Pure file manager (no audio player / no mini player)
  // ---------------------------------------------------------------------------
  Widget _buildCloudeXOledLibrary(CloudState state, List<CloudFile> filtered) {
    final canPop = Navigator.of(context).canPop();
    final allSelected =
        filtered.isNotEmpty && _selectedIds.length == filtered.length;

    return CustomScrollView(
      physics: const BouncingScrollPhysics(),
      slivers: [
        if (!_selectionMode && !_showSearch)
          CloudCollapsingAppBar(
            title: 'Audio',
            subtitle:
                '${filtered.length} ${filtered.length == 1 ? 'file' : 'files'} \u00B7 Cloud Storage',
            backgroundColor: AppPalette.of(context).background,
            titleColor: AppPalette.of(context).primaryText,
            subtitleColor: AppPalette.of(context).mutedText,
            leadingWidth: canPop ? 48 : 0,
            collapsedRightPadding: 92,
            leading: canPop
                ? CupertinoButton(
                    padding: EdgeInsets.zero,
                    onPressed: () => Navigator.of(context).maybePop(),
                    child: Icon(
                      CupertinoIcons.chevron_back,
                      color: AppPalette.of(context).primaryText,
                      size: 24,
                    ),
                  )
                : null,
            actions: [
              LiquidGlassCircleButton(
                icon: CupertinoIcons.search,
                size: 38,
                iconSize: 18,
                onTap: () => setState(() => _showSearch = true),
              ),
              const SizedBox(width: 8),
              LiquidGlassCircleButton(
                icon: CupertinoIcons.add,
                size: 38,
                iconSize: 20,
                onTap: () => _showAddMusicOptions(context),
              ),
              const SizedBox(width: 12),
            ],
          )
        else
          SliverToBoxAdapter(
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                    _showSearch ? 16 : (canPop ? 6 : 16), 4, 10, 8),
                child: _selectionMode
                    ? Row(
                        children: [
                          CupertinoButton(
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(40, 40),
                            onPressed: _exitSelection,
                            child: Icon(
                              CupertinoIcons.xmark,
                              color: AppPalette.of(context).primaryText,
                              size: 22,
                            ),
                          ),
                          Expanded(
                            child: Text(
                              '${_selectedIds.length} ${_selectedIds.length == 1 ? 'item' : 'items'} selected',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: AppPalette.of(context).primaryText,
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
                                if (allSelected) {
                                  _selectedIds.clear();
                                  _selectionMode = false;
                                } else {
                                  _selectedIds
                                    ..clear()
                                    ..addAll(filtered.map((e) => e.id));
                                }
                              });
                            },
                            child: Icon(
                              Icons.checklist_rounded,
                              color: allSelected
                                  ? AppPalette.of(context).primaryAccent
                                  : AppPalette.of(context).primaryText,
                              size: 24,
                            ),
                          ),
                        ],
                      )
                    : Row(
                        children: [
                          Expanded(
                            child: CupertinoSearchTextField(
                              controller: _searchCtrl,
                              autofocus: true,
                              placeholder: 'Search audio files...',
                              placeholderStyle: TextStyle(
                                  color: AppPalette.of(context).mutedText,
                                  fontSize: 14),
                              style: TextStyle(
                                  color: AppPalette.of(context).primaryText,
                                  fontSize: 14),
                              backgroundColor:
                                  AppPalette.of(context).secondarySurface,
                              borderRadius: BorderRadius.circular(14),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 9),
                              onChanged: (_) => setState(() {}),
                            ),
                          ),
                          CupertinoButton(
                            padding: const EdgeInsets.only(left: 10),
                            minimumSize: const Size(0, 38),
                            onPressed: () => setState(() {
                              _showSearch = false;
                              _searchCtrl.clear();
                            }),
                            child: Text(
                              'Cancel',
                              style: TextStyle(
                                color: AppPalette.of(context).primaryText,
                                fontSize: 14.5,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ),

        // White Active Filter Pills
        if (!_selectionMode)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                child: Row(
                  children: [
                    _buildFilterPill('all', 'All'),
                    const SizedBox(width: 8),
                    _buildFilterPill('mp3', 'MP3'),
                    const SizedBox(width: 8),
                    _buildFilterPill('flac', 'FLAC'),
                    const SizedBox(width: 8),
                    _buildFilterPill('wav', 'WAV'),
                    const SizedBox(width: 8),
                    _buildFilterPill('m4a', 'M4A'),
                    const SizedBox(width: 8),
                    _buildFilterPill('favorites', 'Favorites'),
                  ],
                ),
              ),
            ),
          ),

        if (filtered.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: _buildFreshEmptyState(context),
          )
        else
          SliverList(
            delegate: SliverChildBuilderDelegate(
              (context, index) => _buildLibraryAudioFileRow(filtered[index]),
              childCount: filtered.length,
            ),
          ),

        const SliverToBoxAdapter(child: SizedBox(height: 110)),
      ],
    );
  }

  String _formatTrackDuration(CloudFile file, bool isCurrent) {
    if (isCurrent && _duration.inMilliseconds > 0) {
      final totalSec = _duration.inSeconds;
      final h = totalSec ~/ 3600;
      final m = (totalSec % 3600) ~/ 60;
      final s = totalSec % 60;
      if (h > 0) {
        return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
      }
      return '$m:${s.toString().padLeft(2, '0')}';
    }
    return file.formattedDuration;
  }

  Widget _buildLibraryAudioFileRow(CloudFile file) {
    final isSelected = _selectedIds.contains(file.id);
    final isCurrent = _currentFile?.id == file.id;
    final cachedProfile = SongProfileService().getCached(file.id);
    final durationText = _formatTrackDuration(file, isCurrent);

    return FutureBuilder<SongProfile>(
      initialData: cachedProfile,
      future: SongProfileService().getProfile(file.id, fallbackFile: file),
      builder: (context, snap) {
        final profile = snap.data;
        final hasCover = profile?.hasCover ?? false;

        return Column(
          children: [
            InkWell(
              onLongPress: () {
                HapticFeedback.mediumImpact();
                setState(() {
                  _selectionMode = true;
                  _selectedIds.add(file.id);
                });
              },
              onTap: () async {
                if (_selectionMode) {
                  _toggleSelection(file.id);
                } else {
                  await _playFile(file);
                  if (mounted) _openNowPlaying(context);
                }
              },
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
                child: Row(
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        color: AppPalette.of(context).secondarySurface,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: hasCover
                          ? _buildAlbumArtwork(profile, size: 46, iconSize: 20)
                          : const Icon(
                              CupertinoIcons.music_note_2,
                              color: Color(0xFFEC4899),
                              size: 20,
                            ),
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
                              color: AppPalette.of(context).primaryText,
                              fontWeight: FontWeight.w500,
                              fontSize: 15,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${file.extension.toUpperCase()} \u00B7 $durationText',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: AppPalette.of(context).mutedText,
                              fontSize: 12.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (_selectionMode)
                      CloudSelectionCircle(selected: isSelected),
                  ],
                ),
              ),
            ),
            Divider(
              color: AppPalette.of(context).border.withValues(alpha: 0.6),
              height: 1,
              thickness: 0.5,
              indent: 78,
              endIndent: 18,
            ),
          ],
        );
      },
    );
  }

  Widget _buildFilterPill(String key, String label) {
    return LiquidGlassPill(
      label: label,
      selected: _libraryFilter == key,
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() => _libraryFilter = key);
      },
    );
  }

  Widget _buildOledTrackRow(CloudFile file, {bool onlyWithVideo = false}) {
    final isCurrent = _currentFile?.id == file.id;
    final palette = AppPalette.of(context);
    return FutureBuilder<SongProfile>(
      future: SongProfileService().getProfile(file.id, fallbackFile: file),
      builder: (context, snapshot) {
        final profile = snapshot.data;
        if (onlyWithVideo && !(profile?.hasVideo ?? false)) {
          return const SizedBox.shrink();
        }
        final title = profile?.title ?? file.filename;
        final artist = profile?.artist ?? 'CloudeX Audio';
        final hasVideo = profile?.hasVideo ?? false;

        return Column(
          children: [
            InkWell(
              onTap: () async {
                await _playFile(file);
                if (mounted) _openNowPlaying(context);
              },
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                child: Row(
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        color: palette.secondarySurface,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child:
                          _buildAlbumArtwork(profile, size: 46, iconSize: 20),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: isCurrent
                                  ? palette.primaryText
                                  : palette.primaryText,
                              fontWeight:
                                  isCurrent ? FontWeight.w700 : FontWeight.w500,
                              fontSize: 15,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            artist,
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
                    if (hasVideo)
                      Container(
                        margin: const EdgeInsets.only(right: 4),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: palette.secondarySurface,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          'MP4',
                          style: TextStyle(
                            color: palette.secondaryText,
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    CupertinoButton(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(34, 34),
                      onPressed: () =>
                          _showTrackActions(context, file, isCurrent, profile),
                      child: Icon(
                        CupertinoIcons.ellipsis,
                        color: palette.mutedText,
                        size: 18,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Divider(
              color: palette.border.withValues(alpha: 0.6),
              height: 1,
              thickness: 0.5,
              indent: 78,
              endIndent: 18,
            ),
          ],
        );
      },
    );
  }

  Widget _buildFloatingMiniPlayer(CloudState state) {
    return FutureBuilder<SongProfile>(
      future: SongProfileService()
          .getProfile(_currentFile!.id, fallbackFile: _currentFile!),
      builder: (context, snapshot) {
        final profile = snapshot.data;
        final title = profile?.title ?? _currentFile!.filename;
        final artist = profile?.artist ?? 'CloudeX Audio';
        final palette = AppPalette.of(context);

        return Dismissible(
          key: ValueKey('mini_player_${_currentFile!.id}'),
          direction: DismissDirection.horizontal,
          onDismissed: (_) async {
            HapticFeedback.lightImpact();
            await _playback.dismissMiniPlayer();
            if (mounted) {
              setState(() => _currentFile = null);
            }
          },
          child: GestureDetector(
            onTap: () => _openNowPlaying(context),
            child: SizedBox(
              height: 58,
              child: LiquidGlass(
                materialLevel: 2,
                blur: 28,
                refractStrength: 13.0,
                borderRadius: BorderRadius.circular(18),
                padding: const EdgeInsets.fromLTRB(8, 8, 6, 8),
                child: Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: palette.secondarySurface,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: _isLoadingAudio
                          ? CupertinoActivityIndicator(
                              color: palette.primaryText, radius: 9)
                          : _buildAlbumArtwork(profile, size: 42, iconSize: 18),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: palette.primaryText,
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                              letterSpacing: -0.2,
                            ),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            artist,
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
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(32, 38),
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        _playback.skipPrevious(token: state.hfToken);
                      },
                      child: Icon(
                        CupertinoIcons.backward_fill,
                        color: palette.primaryText,
                        size: 17,
                      ),
                    ),
                    CupertinoButton(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(34, 38),
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        if (_isPlaying) {
                          _playback.pause();
                        } else {
                          _playback.resume();
                        }
                      },
                      child: Icon(
                        _isPlaying
                            ? CupertinoIcons.pause_fill
                            : CupertinoIcons.play_fill,
                        color: palette.primaryText,
                        size: 20,
                      ),
                    ),
                    CupertinoButton(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(32, 38),
                      onPressed: _playback.hasNextTrack
                          ? () {
                              HapticFeedback.selectionClick();
                              _playback.skipNext(token: state.hfToken);
                            }
                          : null,
                      child: Icon(
                        CupertinoIcons.forward_fill,
                        color: _playback.hasNextTrack
                            ? palette.primaryText
                            : palette.secondaryText,
                        size: 17,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildFreshEmptyState(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              CupertinoIcons.music_note_2,
              color: Colors.white.withValues(alpha: 0.35),
              size: 36,
            ),
            const SizedBox(height: 12),
            const Text(
              'No audio tracks yet',
              style: TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Upload MP3, FLAC, WAV, or M4A tracks and attach MP4 Canvas or Synced Lyrics.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Color(0xFF71717A), fontSize: 13),
            ),
            const SizedBox(height: 18),
            CupertinoButton(
              color: const Color(0xFF1C1C20),
              borderRadius: BorderRadius.circular(20),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              minimumSize: const Size(0, 40),
              onPressed: () => _showAddMusicOptions(context),
              child: const Text(
                'Add track',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAlbumArtwork(SongProfile? profile,
      {required double size, double iconSize = 20}) {
    final state = Provider.of<CloudState>(context, listen: false);
    final palette = AppPalette.of(context);
    if (profile != null) {
      if (!kIsWeb &&
          profile.coverPath != null &&
          profile.coverPath!.isNotEmpty &&
          File(profile.coverPath!).existsSync()) {
        return Image.file(
          File(profile.coverPath!),
          fit: BoxFit.cover,
          width: size,
          height: size,
        );
      }
      if (profile.coverUrl != null && profile.coverUrl!.isNotEmpty) {
        final isHfCover = profile.coverUrl!.contains('huggingface.co');
        return CachedNetworkImage(
          imageUrl: profile.coverUrl!,
          httpHeaders: (isHfCover && state.hfToken.isNotEmpty)
              ? {'Authorization': 'Bearer ${state.hfToken.trim()}'}
              : null,
          fit: BoxFit.cover,
          width: size,
          height: size,
          placeholder: (_, __) => Container(color: palette.secondarySurface),
          errorWidget: (_, __, ___) => Center(
            child: Icon(CupertinoIcons.music_note,
                color: palette.mutedText, size: iconSize),
          ),
        );
      }
    }
    return Center(
      child: Icon(CupertinoIcons.music_note,
          color: palette.mutedText, size: iconSize),
    );
  }
}
