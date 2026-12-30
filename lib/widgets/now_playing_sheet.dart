import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show ImageFilter;
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../models/cloud_file.dart';
import '../models/lyric_model.dart';
import '../models/song_profile.dart';
import '../services/cloud_state.dart';
import '../services/device_performance_service.dart';
import '../services/lyrics_service.dart';
import '../services/song_profile_service.dart';
import '../services/music_catalog_sync_service.dart';
import '../services/bytex_audio_playback_service.dart';
import '../services/worldwide_music_service.dart';
import '../services/youtube_stream_service.dart';
import '../services/hf_service.dart';
import 'ai_smart_name_dialog.dart';
import 'ambient_apple_music_backdrop.dart';
import 'apple_music_lyrics_view.dart';
import 'audio_dsp_sheet.dart';
import 'audio_quality_badge.dart';
import 'edit_song_profile_dialog.dart';
import 'lyrics_settings_dialog.dart';
import 'marquee_text.dart';
import 'video_trimmer_dialog.dart';

/// Immersive Apple Music-Inspired Now Playing Modal Sheet
/// Features:
/// - Seamless toggle between Album Artwork view, Synchronized Lyrics view, and Music Video / Canvas view
/// - Persistent Android Media3 background playback & HyperOS Super Island synchronization
/// - Interactive line-tap seeking
/// - Quick Lyrics Settings & Alignment Editor access
/// - Lossless Hi-Fi & Spatial audio styling
class NowPlayingSheet extends StatefulWidget {
  static int _openInstanceCount = 0;
  static bool get isOpen => _openInstanceCount > 0;

  final CloudFile initialFile;
  final List<CloudFile> playlist;
  final Future<void> Function(CloudFile)? onPlayFile;
  final BytexAudioPlaybackService? playbackService;
  final VoidCallback? onClose;

  const NowPlayingSheet({
    super.key,
    required this.initialFile,
    required this.playlist,
    this.onPlayFile,
    this.playbackService,
    this.onClose,
  });

  @override
  State<NowPlayingSheet> createState() => _NowPlayingSheetState();
}

class _NowPlayingSheetState extends State<NowPlayingSheet> {
  late final BytexAudioPlaybackService _playback;
  late CloudFile _currentFile;
  final LyricsService _lyricsService = LyricsService();

  bool _isPlaying = true;
  final ValueNotifier<Duration> _positionNotifier =
      ValueNotifier<Duration>(Duration.zero);
  Duration _duration = Duration.zero;

  Duration get _position => _positionNotifier.value;
  set _position(Duration value) {
    if (_positionNotifier.value != value) {
      _positionNotifier.value = value;
    }
  }

  static const String _showLyricsPrefKey = 'music_player_show_lyrics_v1';
  static bool _lastShowLyricsPref = false;

  bool _showLyrics = _lastShowLyricsPref;
  bool _showVideo = false;
  bool _isLyricsScrolled = false;
  bool _hideLyricsControls = false;
  Timer? _lyricsControlsTimer;
  bool _showQueue = false;
  bool _isShuffle = false;
  bool _isRepeat = false;
  bool _isAutoplay = true;
  VideoPlayerController? _videoCtrl;
  int _activeSegmentIndex = 0;
  bool _hasLyrics = false;
  SongProfile? _currentProfile;
  Duration? _dragPosition;
  bool _isCurrentFavorited = false;

  StreamSubscription? _posSub;
  StreamSubscription? _durSub;
  StreamSubscription? _stateSub;
  StreamSubscription? _trackSub;
  StreamSubscription<SongLyrics?>? _lyricsSub;

  DateTime? _lastVideoSeek;

  @override
  void initState() {
    super.initState();
    NowPlayingSheet._openInstanceCount++;
    _playback = widget.playbackService ?? BytexAudioPlaybackService.instance;
    _currentFile = _playback.currentTrack ?? widget.initialFile;
    _isPlaying = _playback.isPlaying;
    _positionNotifier.value = _playback.position;
    _duration = _playback.duration;

    _initListeners();
    _loadLyricsViewPref();
    _loadLyricsInfo();
    _loadSongProfile();
  }

  Future<void> _loadLyricsViewPref() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getBool(_showLyricsPrefKey) ?? _lastShowLyricsPref;
      _lastShowLyricsPref = saved;
      if (mounted && _showLyrics != saved) {
        setState(() => _showLyrics = saved);
      }
      if (mounted && _showLyrics) {
        _scheduleLyricsControlsAutoHide();
      }
    } catch (_) {}
  }

  void _scheduleLyricsControlsAutoHide() {
    _lyricsControlsTimer?.cancel();
    if (!_showLyrics || _showQueue) return;
    _lyricsControlsTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && _showLyrics && !_showQueue && !_hideLyricsControls) {
        setState(() => _hideLyricsControls = true);
      }
    });
  }

  void _revealLyricsControls() {
    if (!mounted) return;
    if (_hideLyricsControls) {
      setState(() => _hideLyricsControls = false);
    }
    _scheduleLyricsControlsAutoHide();
  }

  Future<void> _setShowLyrics(bool value) async {
    _lastShowLyricsPref = value;
    setState(() {
      _showQueue = false;
      _showLyrics = value;
      _hideLyricsControls = false;
      if (_showLyrics && _showVideo && !(_videoCtrl?.value.isInitialized ?? false)) {
        _showVideo = false;
      }
    });
    if (value) {
      _scheduleLyricsControlsAutoHide();
    } else {
      _lyricsControlsTimer?.cancel();
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_showLyricsPrefKey, value);
    } catch (_) {}
  }

  void _initListeners() {
    _posSub = _playback.onPositionChanged.listen((pos) {
      if (!mounted) return;
      _positionNotifier.value = pos;
      if (_videoCtrl != null && _videoCtrl!.value.isInitialized) {
        if (_isPlaying && !_videoCtrl!.value.isPlaying) {
          _videoCtrl!.play();
        }
        final now = DateTime.now();
        if (_lastVideoSeek == null ||
            now.difference(_lastVideoSeek!).inSeconds >= 3) {
          final diff = (_videoCtrl!.value.position - pos).inSeconds.abs();
          if (diff > 3) {
            _lastVideoSeek = now;
            _videoCtrl!.seekTo(pos);
          }
        }
      }
    });

    _durSub = _playback.onDurationChanged.listen((dur) {
      if (mounted && _duration.inSeconds != dur.inSeconds) {
        setState(() => _duration = dur);
      }
    });

    _stateSub = _playback.onPlayerStateChanged.listen((playing) {
      if (!mounted) return;
      if (_isPlaying != playing) {
        setState(() => _isPlaying = playing);
      }
      if (_videoCtrl != null && _videoCtrl!.value.isInitialized) {
        if (playing) {
          _videoCtrl!.play();
        } else {
          _videoCtrl!.pause();
        }
      }
    });

    _trackSub = _playback.onTrackChanged.listen((track) {
      if (mounted && track != null) {
        final isNewTrack = track.id != _currentFile.id;
        setState(() {
          _currentFile = track;
          if (isNewTrack) {
            final livePos = _playback.position;
            // Guard against outgoing track's end-of-song position leaking into the new track's lyrics
            _position = livePos.inSeconds > 5 ? Duration.zero : livePos;
          }
        });
        _disposeVideoPlayer();
        _loadLyricsInfo();
        _loadSongProfile();
      }
    });

    _lyricsSub = _playback.onLyricsChanged.listen((lyrics) {
      if (!mounted) return;
      final hasLive = lyrics != null && lyrics.hasLyrics;
      if (_hasLyrics != hasLive) {
        setState(() => _hasLyrics = hasLive);
      }
    });
  }

  Future<void> _syncFavoriteState() async {
    try {
      final wwTrack = _playback.currentWorldwideTrack;
      if (wwTrack != null || _currentFile.id.startsWith('ww_')) {
        final targetId =
            wwTrack?.id ?? _currentFile.id.replaceFirst('ww_', '');
        final prefs = await SharedPreferences.getInstance();
        final favIds =
            prefs.getStringList('discover_favorite_tracks_v1') ?? const [];
        final fav = favIds.contains(targetId);
        if (mounted && _isCurrentFavorited != fav) {
          setState(() => _isCurrentFavorited = fav);
        }
        return;
      }
      if (!mounted) return;
      final cloudState = Provider.of<CloudState>(context, listen: false);
      final match = cloudState.allFiles
          .where((f) => f.id == _currentFile.id)
          .firstOrNull;
      final fav = match?.isFavorite ?? _currentFile.isFavorite;
      if (mounted && _isCurrentFavorited != fav) {
        setState(() => _isCurrentFavorited = fav);
      }
    } catch (_) {}
  }

  Future<void> _toggleCurrentFavorite(CloudState state) async {
    HapticFeedback.lightImpact();
    final nextFav = !_isCurrentFavorited;
    setState(() {
      _isCurrentFavorited = nextFav;
      _currentFile = _currentFile.copyWith(isFavorite: nextFav);
    });

    final wwTrack = _playback.currentWorldwideTrack;
    if (wwTrack != null || _currentFile.id.startsWith('ww_')) {
      final targetId = wwTrack?.id ?? _currentFile.id.replaceFirst('ww_', '');
      try {
        final prefs = await SharedPreferences.getInstance();
        final ids = Set<String>.from(
          prefs.getStringList('discover_favorite_tracks_v1') ?? const [],
        );
        if (nextFav) {
          ids.add(targetId);
        } else {
          ids.remove(targetId);
        }
        await prefs.setStringList('discover_favorite_tracks_v1', ids.toList());

        final rawSaved =
            prefs.getStringList('discover_saved_tracks_v1') ?? const [];
        final savedMaps = <String, Map<String, dynamic>>{};
        for (final s in rawSaved) {
          try {
            final m = Map<String, dynamic>.from(jsonDecode(s) as Map);
            final id = (m['id'] ?? '').toString();
            if (id.isNotEmpty) savedMaps[id] = m;
          } catch (_) {}
        }
        if (nextFav && wwTrack != null) {
          savedMaps[wwTrack.id] = {
            'id': wwTrack.id,
            'title': wwTrack.title,
            'artist': wwTrack.artist,
            'album': wwTrack.album,
            'artworkUrl': wwTrack.artworkUrl,
            'previewUrl': wwTrack.previewUrl,
            'durationSec': wwTrack.durationSec,
            'source': wwTrack.source,
            'youtubeVideoId': wwTrack.youtubeVideoId,
            'catalogType': wwTrack.catalogType,
            'artistId': wwTrack.artistId,
            'collectionId': wwTrack.collectionId,
            'popularityScore': wwTrack.popularityScore,
          };
          unawaited(
            WorldwideMusicService.instance.recordTrackPlay(wwTrack, weight: 5),
          );
        } else if (!nextFav) {
          savedMaps.remove(targetId);
        }
        final orderedSaved = ids
            .where(savedMaps.containsKey)
            .map((id) => jsonEncode(savedMaps[id]))
            .toList();
        await prefs.setStringList('discover_saved_tracks_v1', orderedSaved);

        if (state.repoId.isNotEmpty && state.hfToken.isNotEmpty) {
          MusicCatalogSyncService().scheduleStudioStateSyncUp(
            repoId: state.repoId,
            token: state.hfToken,
          );
        }
      } catch (_) {}
    } else {
      state.toggleFavorite(_currentFile);
    }

    if (mounted) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          duration: const Duration(milliseconds: 1400),
          content: Text(
            nextFav ? 'Added to Favorites' : 'Removed from Favorites',
          ),
        ),
      );
    }
  }

  Future<void> _loadSongProfile() async {
    unawaited(_syncFavoriteState());
    final profile = await SongProfileService()
        .getProfile(_currentFile.id, fallbackFile: _currentFile);
    if (mounted) {
      setState(() => _currentProfile = profile);
      if (profile.hasVideo && _videoCtrl == null) {
        _initVideoPlayer();
      }
    }
  }

  Future<void> _initVideoPlayer() async {
    await _disposeVideoPlayer();
    final profile = _currentProfile;
    if (profile == null || !profile.hasVideo) return;

    try {
      if (profile.videoPath != null && File(profile.videoPath!).existsSync()) {
        _videoCtrl = VideoPlayerController.file(
          File(profile.videoPath!),
          videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
        );
      } else if (profile.videoUrl != null && profile.videoUrl!.isNotEmpty) {
        String streamUrl = profile.videoUrl!;
        if (YoutubeStreamService.isYoutubeUrl(streamUrl)) {
          streamUrl = await YoutubeStreamService.resolveStreamUrl(streamUrl);
        } else {
          streamUrl = await HfService.getDirectMediaUrl(streamUrl);
        }
        _videoCtrl = VideoPlayerController.networkUrl(
          Uri.parse(streamUrl),
          videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
        );
      }

      if (_videoCtrl != null) {
        await _videoCtrl!.initialize();
        await _videoCtrl!.setLooping(true);
        await _videoCtrl!.setVolume(0.0);
        _lastVideoSeek = DateTime.now();

        _activeSegmentIndex = 0;
        final segments = profile.effectiveVideoSegments;
        if (segments.isNotEmpty) {
          await _videoCtrl!
              .seekTo(Duration(milliseconds: segments.first.startMs));
        } else {
          await _videoCtrl!.seekTo(_position);
        }

        if (_isPlaying) {
          await _videoCtrl!.play();
        }
        await _videoCtrl!.setVolume(0.0);
        _videoCtrl!.addListener(_onVideoTick);
        if (mounted) setState(() {});
      }
    } catch (e) {
      debugPrint('Error init video player: $e');
    }
  }

  void _onVideoTick() {
    if (!mounted || _videoCtrl == null || !_videoCtrl!.value.isInitialized) {
      return;
    }
    final segments = _currentProfile?.effectiveVideoSegments ?? [];
    if (segments.isEmpty) return;

    final curMs = _videoCtrl!.value.position.inMilliseconds;

    if (segments.length > 1) {
      if (_activeSegmentIndex >= segments.length) {
        _activeSegmentIndex = 0;
      }
      final currentSeg = segments[_activeSegmentIndex];
      // When reaching end of current clip segment, jump to next clip segment
      if (curMs >= currentSeg.endMs || curMs < currentSeg.startMs - 250) {
        _activeSegmentIndex = (_activeSegmentIndex + 1) % segments.length;
        final nextSeg = segments[_activeSegmentIndex];
        _videoCtrl!.seekTo(Duration(milliseconds: nextSeg.startMs));
      }
    } else {
      final seg = segments.first;
      if (curMs >= seg.endMs || curMs < seg.startMs - 250) {
        _videoCtrl!.seekTo(Duration(milliseconds: seg.startMs));
      }
    }
  }

  Future<void> _disposeVideoPlayer() async {
    final ctrl = _videoCtrl;
    _videoCtrl = null;
    if (ctrl != null) {
      ctrl.removeListener(_onVideoTick);
      await ctrl.dispose();
    }
  }

  Future<void> _trimCurrentVideo() async {
    final profile = _currentProfile;
    if (profile == null || !profile.hasVideo) return;
    final res = await VideoTrimmerDialog.show(
      context,
      videoPath: profile.videoPath,
      videoUrl: profile.videoUrl,
      initialStartMs: profile.videoStartMs,
      initialEndMs: profile.videoEndMs,
      initialSegments: profile.videoSegments,
    );
    if (res != null && mounted) {
      final segments = res['segments'] as List<VideoSegment>?;
      final updated = profile.copyWith(
        videoStartMs: res['startMs'] as int?,
        videoEndMs: res['endMs'] as int?,
        videoSegments: segments,
      );
      await SongProfileService().saveProfile(updated);
      setState(() {
        _currentProfile = updated;
        _activeSegmentIndex = 0;
      });
      if (_videoCtrl != null && _videoCtrl!.value.isInitialized) {
        final start = segments?.isNotEmpty == true
            ? segments!.first.startMs
            : (res['startMs'] as int? ?? 0);
        await _videoCtrl!.seekTo(Duration(milliseconds: start));
        await _videoCtrl!.play();
      }

      if (!mounted) return;

      final state = Provider.of<CloudState>(context, listen: false);
      if (state.isConnected &&
          state.hfToken.isNotEmpty &&
          state.repoId.isNotEmpty) {
        MusicCatalogSyncService()
            .syncUp(repoId: state.repoId, token: state.hfToken);
      }

      final count = segments?.length ?? 1;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFF10B981),
          content: Text(count > 1
              ? '$count video clips joined and synced to cloud!'
              : 'Video segment trimmed and synced to cloud.'),
        ),
      );
    }
  }

  void _promptAddVideo() {
    showCupertinoModalPopup(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: const Text('Music video / canvas'),
        message: const Text(
            'This track has no video yet. Choose a video file or enter a video URL.'),
        actions: [
          CupertinoActionSheetAction(
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(CupertinoIcons.film, color: Color(0xFF3B82F6), size: 18),
                SizedBox(width: 8),
                Text('Choose a video from this device'),
              ],
            ),
            onPressed: () async {
              Navigator.pop(ctx);
              await _pickAndSetVideoFile();
            },
          ),
          CupertinoActionSheetAction(
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(CupertinoIcons.link, color: Color(0xFF3B82F6), size: 18),
                SizedBox(width: 8),
                Text('Enter a video URL'),
              ],
            ),
            onPressed: () {
              Navigator.pop(ctx);
              _showVideoUrlPrompt();
            },
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel'),
        ),
      ),
    );
  }

  Future<void> _pickAndSetVideoFile() async {
    try {
      final res = await FilePicker.platform.pickFiles(type: FileType.video);
      if (res != null && res.files.single.path != null) {
        final path = res.files.single.path!;
        final profile = _currentProfile ??
            await SongProfileService()
                .getProfile(_currentFile.id, fallbackFile: _currentFile);
        final updated = profile.copyWith(videoPath: path, videoUrl: null);
        await SongProfileService().saveProfile(updated);
        setState(() {
          _currentProfile = updated;
          _showLyrics = false;
        });
        await _initVideoPlayer();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Error: $e')));
      }
    }
  }

  void _showVideoUrlPrompt() {
    final urlCtrl = TextEditingController();
    showCupertinoDialog(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Video URL'),
        content: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: CupertinoTextField(
            controller: urlCtrl,
            placeholder: 'https://example.com/video.mp4',
            style: const TextStyle(color: Colors.white, fontSize: 13),
            clearButtonMode: OverlayVisibilityMode.editing,
          ),
        ),
        actions: [
          CupertinoDialogAction(
            child: const Text('Cancel'),
            onPressed: () => Navigator.pop(ctx),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            child: const Text('Use'),
            onPressed: () async {
              final url = urlCtrl.text.trim();
              Navigator.pop(ctx);
              if (url.isNotEmpty) {
                final profile = _currentProfile ??
                    await SongProfileService().getProfile(_currentFile.id,
                        fallbackFile: _currentFile);
                final updated =
                    profile.copyWith(videoUrl: url, videoPath: null);
                await SongProfileService().saveProfile(updated);
                setState(() {
                  _currentProfile = updated;
                  _showLyrics = false;
                });
                await _initVideoPlayer();
              }
            },
          ),
        ],
      ),
    );
  }

  void _openEditSongProfile() async {
    final profile = _currentProfile ??
        await SongProfileService()
            .getProfile(_currentFile.id, fallbackFile: _currentFile);
    if (!mounted) return;

    await EditSongProfileDialog.show(
      context,
      file: _currentFile,
      currentProfile: profile,
      onProfileUpdated: (updated) {
        setState(() => _currentProfile = updated);
        _playback.updateTrackMetadata(
          title: updated.title,
          artist: updated.artist,
          album: updated.album,
          artworkUrl: updated.coverPath ?? updated.coverUrl,
        );
        if (updated.hasVideo) {
          _initVideoPlayer();
        } else {
          _disposeVideoPlayer();
          if (mounted) setState(() => _showVideo = false);
        }
      },
    );
  }

  Future<void> _loadLyricsInfo() async {
    SongLyrics? lyrics;
    if (_playback.currentTrack?.id == _currentFile.id &&
        _playback.currentLyrics != null &&
        _playback.currentLyrics!.hasLyrics) {
      lyrics = _playback.currentLyrics;
    }
    lyrics ??= await _lyricsService.getLyrics(_currentFile);
    if (mounted) {
      setState(() {
        _hasLyrics = lyrics != null && lyrics.hasLyrics;
      });
    }
  }

  void _skipNext(String? token) {
    _playback.skipNext(token: token);
  }

  void _skipPrev(String? token) {
    _playback.skipPrevious(token: token);
  }

  @override
  void dispose() {
    if (NowPlayingSheet._openInstanceCount > 0) {
      NowPlayingSheet._openInstanceCount--;
    }
    _lyricsControlsTimer?.cancel();
    _posSub?.cancel();
    _durSub?.cancel();
    _stateSub?.cancel();
    _trackSub?.cancel();
    _lyricsSub?.cancel();
    _positionNotifier.dispose();
    _disposeVideoPlayer();
    super.dispose();
  }

  Future<void> _openArtistDiscographySheet(String artistName) async {
    final cleanArtist =
        WorldwideMusicService.extractPrimaryArtistDisplay(artistName).trim();
    if (cleanArtist.isEmpty ||
        cleanArtist.toLowerCase() == 'unknown artist' ||
        cleanArtist.toLowerCase() == 'cloudex audio') {
      return;
    }
    HapticFeedback.selectionClick();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => _ArtistDiscographySheet(
        artistName: cleanArtist,
        playback: _playback,
        onTrackStarted: () {
          if (Navigator.of(sheetCtx).canPop()) {
            Navigator.of(sheetCtx).pop();
          }
        },
      ),
    );
  }

  void _resetLyricsControlsTimer() {
    if (!_showLyrics) return;
    _lyricsControlsTimer?.cancel();
    if (_hideLyricsControls) {
      setState(() => _hideLyricsControls = false);
    }
    _lyricsControlsTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && _showLyrics && !_isLyricsScrolled) {
        setState(() => _hideLyricsControls = true);
      }
    });
  }

  void _toggleLyricsControls() {
    _lyricsControlsTimer?.cancel();
    setState(() => _hideLyricsControls = !_hideLyricsControls);
    if (!_hideLyricsControls) {
      _resetLyricsControlsTimer();
    }
  }

  String _formatDuration(Duration d) {
    final minutes = d.inMinutes;
    final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  void _openLyricsSettings() {
    LyricsSettingsDialog.show(
      context,
      file: _currentFile,
      songDuration: _duration,
      onLyricsChanged: () {
        _loadLyricsInfo();
        _playback.refreshLyrics();
      },
    );
  }

  void _showHyperOsIslandGuide(BuildContext context) async {
    final status = await _playback.getHyperOsStatus();
    final isXiaomi = status['isXiaomi'] == true;
    final hasFocus = status['hasFocusPermission'] == true;
    final notifsEnabled = status['notificationsEnabled'] == true;

    if (!context.mounted) return;

    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF14141E),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) {
        return Padding(
          padding: EdgeInsets.only(
            left: 24,
            right: 24,
            top: 20,
            bottom: MediaQuery.of(ctx).padding.bottom + 20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFA855F7).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Icon(CupertinoIcons.capsule,
                        color: Color(0xFFA855F7), size: 24),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Xiaomi HyperOS Super Island',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isXiaomi
                              ? 'Xiaomi / Redmi / POCO device detected'
                              : 'Android Dynamic Media Capsule',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.6),
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(16),
                  border:
                      Border.all(color: Colors.white.withValues(alpha: 0.08)),
                ),
                child: Column(
                  children: [
                    _buildStatusRow(
                      'Notification Permission',
                      notifsEnabled ? 'Allowed' : 'Needs attention',
                      notifsEnabled ? Colors.greenAccent : Colors.orangeAccent,
                    ),
                    const Divider(color: Colors.white12, height: 16),
                    _buildStatusRow(
                      'Super Island / Focus Notification',
                      hasFocus ? 'Active' : 'Needs to be enabled',
                      hasFocus ? Colors.greenAccent : Colors.orangeAccent,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Important Usage Notes:',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '1. Super Island (the black pill around the camera) appears while music is playing when you leave the app or lock the screen.\n\n'
                '2. On HyperOS / MIUI, allow floating notifications and lock-screen notifications for CloudeX.',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.7),
                  fontSize: 12.5,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white70,
                        side: BorderSide(
                            color: Colors.white.withValues(alpha: 0.2)),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        _playback.openChannelSettings();
                      },
                      child: const Text('Notification channel settings',
                          style: TextStyle(fontSize: 13)),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFA855F7),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        _playback.openNotificationSettings();
                      },
                      child: const Text('Open Xiaomi settings',
                          style: TextStyle(
                              fontSize: 13, fontWeight: FontWeight.bold)),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildStatusRow(String label, String value, Color color) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label,
            style: const TextStyle(color: Colors.white70, fontSize: 13)),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
            Text(value,
                style: TextStyle(
                    color: color, fontSize: 12.5, fontWeight: FontWeight.w600)),
          ],
        ),
      ],
    );
  }

  void _showCleanMoreMenu(BuildContext context, CloudState state) {
    CompactActionSheet.show(
      context,
      title: _currentProfile?.title ?? _currentFile.filename,
      subtitle: _currentProfile?.artist ?? 'CloudeX Audio',
      actions: [
        CompactActionItem(
          icon: CupertinoIcons.film_fill,
          label: 'Track Details & Link MP4',
          onTap: _openEditSongProfile,
        ),
        CompactActionItem(
          icon: CupertinoIcons.quote_bubble_fill,
          label: 'Lyrics & Sync (.lrc)',
          onTap: _openLyricsSettings,
        ),
      ],
    );
  }

  Widget _buildBottomModeIcon({
    required IconData icon,
    required bool active,
    required VoidCallback onTap,
  }) {
    return CupertinoButton(
      padding: EdgeInsets.zero,
      minimumSize: const Size(44, 44),
      onPressed: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Icon(
        icon,
        color: active ? Colors.white : Colors.white.withValues(alpha: 0.45),
        size: 20,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = Provider.of<CloudState>(context);
    final hasNext = _playback.hasNextTrack;
    final hasPrev = _playback.hasPreviousTrack;

    final hasVideoReady = _videoCtrl != null && _videoCtrl!.value.isInitialized;
    final showVideoBg = _showVideo && hasVideoReady && !_showQueue;
    final showLyricsOverlay = _showLyrics && !_showQueue;
    final title = _currentProfile?.title ?? _currentFile.filename;
    final artist = _currentProfile?.artist ?? 'Unknown Artist';
    final hasCover = _currentProfile?.hasCover ?? false;
    final isLiveRadio = _currentFile.id.startsWith('radio_') ||
        _playback.currentWorldwideTrack?.catalogType == 'radio';

    final screenSize = MediaQuery.of(context).size;
    final topPad = MediaQuery.of(context).padding.top;
    final showFullBleedArt =
        !showLyricsOverlay && !_showQueue && !showVideoBg && !_showVideo;

    return Container(
      height: screenSize.height,
      color: Colors.black,
      child: Stack(
        children: [
          // 1. Flowing Chemical Neon Aurora Backdrop (always alive behind art & lyrics)
          if (showVideoBg) ...[
            Positioned.fill(
              child: FittedBox(
                fit: BoxFit.cover,
                child: SizedBox(
                  width: _videoCtrl!.value.size.width,
                  height: _videoCtrl!.value.size.height,
                  child: VideoPlayer(_videoCtrl!),
                ),
              ),
            ),
            Positioned.fill(
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.45),
                      Colors.black
                          .withValues(alpha: showLyricsOverlay ? 0.58 : 0.18),
                      Colors.black.withValues(alpha: 0.92),
                    ],
                  ),
                ),
              ),
            ),
          ] else
            Positioned.fill(
              child: AmbientAppleMusicBackdrop(
                profile: _currentProfile,
                isPlaying: _isPlaying,
              ),
            ),

          // 2. Unified Single-Surface Cover Morph:
          // Smoothly flies & shrinks from full-bleed edge-to-edge cover into the exact 52x52 top-left slot!
          AnimatedPositioned(
            duration: const Duration(milliseconds: 480),
            curve: const Cubic(0.22, 1.0, 0.36, 1.0),
            top: showFullBleedArt ? 0.0 : (topPad + 12.0),
            left: showFullBleedArt ? 0.0 : 22.0,
            width: showFullBleedArt ? screenSize.width : 52.0,
            height: showFullBleedArt
                ? (screenSize.height * 0.58)
                    .clamp(screenSize.width * 1.18, screenSize.height * 0.66)
                : 52.0,
            child: GestureDetector(
              onTap: !showFullBleedArt ? () => _setShowLyrics(false) : null,
              child: TweenAnimationBuilder<double>(
                tween: Tween<double>(end: showFullBleedArt ? 1.0 : 0.0),
                duration: const Duration(milliseconds: 480),
                curve: const Cubic(0.22, 1.0, 0.36, 1.0),
                builder: (context, morphT, child) {
                  // Smoothly interpolate borderRadius & bottom melt in lockstep with scale,
                  // with ZERO solid dark background behind the cover when artwork exists.
                  final radius = (1.0 - morphT) * 10.0;
                  Widget artSurface = ClipRRect(
                    borderRadius: BorderRadius.circular(radius),
                    child: Container(
                      color: hasCover
                          ? Colors.transparent
                          : const Color(0xFF141418),
                      child: child,
                    ),
                  );
                  if (morphT > 0.01) {
                    artSurface = ShaderMask(
                      shaderCallback: (rect) => LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.white,
                          Colors.white,
                          Colors.white.withValues(alpha: 1.0 - 0.16 * morphT),
                          Colors.white.withValues(alpha: 1.0 - 0.60 * morphT),
                          Colors.white.withValues(alpha: 1.0 - 0.90 * morphT),
                          Colors.white.withValues(alpha: 1.0 - morphT),
                        ],
                        stops: const [0.0, 0.50, 0.66, 0.80, 0.92, 1.0],
                      ).createShader(rect),
                      blendMode: BlendMode.dstIn,
                      child: artSurface,
                    );
                  }
                  return artSurface;
                },
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (hasCover)
                      _buildArtworkImageOnly()
                    else
                      Center(
                        child: Icon(
                          CupertinoIcons.music_note_2,
                          color: showFullBleedArt
                              ? const Color(0xFF3F3F46)
                              : Colors.white54,
                          size: showFullBleedArt ? 84 : 24,
                        ),
                      ),
                    if (showFullBleedArt)
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        height: 110,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.black.withValues(alpha: 0.42),
                                Colors.transparent,
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),

          // 3. Foreground Content Column (no top grabber bar; swipe down on top area to dismiss)
          Column(
            children: [
              GestureDetector(
                behavior: HitTestBehavior.translucent,
                onVerticalDragEnd: (details) {
                  if ((details.primaryVelocity ?? 0) > 220) {
                    if (widget.onClose != null) {
                      widget.onClose!();
                    } else {
                      Navigator.of(context).pop();
                    }
                  }
                },
                child: SizedBox(height: topPad + 10, width: double.infinity),
              ),

              // Image 2 Mode: Smoothly revealed header beside the morphed 52x52 cover slot
              AnimatedCrossFade(
                duration: const Duration(milliseconds: 420),
                sizeCurve: const Cubic(0.22, 1.0, 0.36, 1.0),
                firstCurve: Curves.easeOutQuart,
                secondCurve: Curves.easeOutQuart,
                crossFadeState: (showLyricsOverlay || _showQueue)
                    ? CrossFadeState.showSecond
                    : CrossFadeState.showFirst,
                firstChild: const SizedBox(width: double.infinity, height: 0),
                secondChild: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onVerticalDragEnd: (details) {
                    if ((details.primaryVelocity ?? 0) > 220) {
                      if (widget.onClose != null) {
                        widget.onClose!();
                      } else {
                        Navigator.of(context).pop();
                      }
                    }
                  },
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(22, 2, 18, 12),
                    child: Row(
                      children: [
                        // Transparent 52x52 placeholder aligning with the morphed AnimatedPositioned cover
                        GestureDetector(
                          onTap: () => _setShowLyrics(false),
                          child: const SizedBox(width: 52, height: 52),
                        ),
                      const SizedBox(width: 13),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            MarqueeText(
                              title,
                              velocity: 26.0,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 16.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.25,
                              ),
                            ),
                            const SizedBox(height: 2),
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: artist.trim().isNotEmpty &&
                                      artist.toLowerCase() != 'unknown artist'
                                  ? () => _openArtistDiscographySheet(artist)
                                  : null,
                              child: Text(
                                artist,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.68),
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      CupertinoButton(
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(36, 36),
                        onPressed: () => _toggleCurrentFavorite(state),
                        child: Icon(
                          _isCurrentFavorited
                              ? CupertinoIcons.star_fill
                              : CupertinoIcons.star,
                          color: _isCurrentFavorited
                              ? Colors.white
                              : Colors.white.withValues(alpha: 0.88),
                          size: 21,
                        ),
                      ),
                      const SizedBox(width: 2),
                      CupertinoButton(
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(36, 36),
                        onPressed: () => _showCleanMoreMenu(context, state),
                        child: Icon(
                          CupertinoIcons.ellipsis,
                          color: Colors.white.withValues(alpha: 0.88),
                          size: 20,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              ),

              // Center Stage: Queue / Top-Anchored Lyrics / Video / Transparent spacer over Full-Bleed Art
              Expanded(
                child: _showQueue
                    ? ShaderMask(
                        shaderCallback: (rect) {
                          final h = rect.height > 120 ? rect.height : 480.0;
                          final tFade = (14.0 / h).clamp(0.01, 0.05);
                          final bStart = ((h - 68.0) / h).clamp(0.76, 0.88);
                          final bEnd = ((h - 14.0) / h).clamp(0.92, 0.975);
                          return LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: const [
                              Colors.transparent,
                              Colors.white,
                              Colors.white,
                              Colors.transparent,
                              Colors.transparent,
                            ],
                            stops: [0.0, tFade, bStart, bEnd, 1.0],
                          ).createShader(rect);
                        },
                        blendMode: BlendMode.dstIn,
                        child: Padding(
                          padding: const EdgeInsets.only(top: 2, bottom: 3),
                          child: ClipRect(
                            child: _buildQueueView(state),
                          ),
                        ),
                      )
                    : showLyricsOverlay
                        ? GestureDetector(
                            behavior: HitTestBehavior.translucent,
                            onTap: _revealLyricsControls,
                            child: ClipRect(
                              child: ValueListenableBuilder<Duration>(
                                valueListenable: _positionNotifier,
                                builder: (context, livePos, _) {
                                  return AppleMusicLyricsView(
                                    key: ValueKey('lyrics_${_currentFile.id}'),
                                    file: _currentFile,
                                    currentPosition: _dragPosition ?? livePos,
                                    totalDuration: _duration,
                                    onSeek: (pos) {
                                      _playback.seek(pos);
                                      _revealLyricsControls();
                                    },
                                    onOpenSettings: _openLyricsSettings,
                                    onUserScrollChange: (hideControls) {
                                      if (!mounted) return;
                                      if (hideControls) {
                                        _lyricsControlsTimer?.cancel();
                                        setState(() {
                                          _isLyricsScrolled = true;
                                          _hideLyricsControls = true;
                                        });
                                      } else {
                                        setState(() {
                                          _isLyricsScrolled = false;
                                          _hideLyricsControls = false;
                                        });
                                        _scheduleLyricsControlsAutoHide();
                                      }
                                    },
                                  );
                                },
                              ),
                            ),
                          )
                        : _showVideo
                            ? (hasVideoReady
                                ? const SizedBox.expand()
                                : Center(
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 32),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            CupertinoIcons.film,
                                            color: Colors.white
                                                .withValues(alpha: 0.3),
                                            size: 40,
                                          ),
                                          const SizedBox(height: 12),
                                          const Text(
                                            'No MP4 video linked yet',
                                            style: TextStyle(
                                              color: Colors.white,
                                              fontSize: 15,
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          const Text(
                                            'Attach an MP4 music video to sync with this track.',
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              color: Color(0xFF71717A),
                                              fontSize: 12.5,
                                            ),
                                          ),
                                          const SizedBox(height: 16),
                                          CupertinoButton(
                                            color: const Color(0xFF1C1C20),
                                            borderRadius:
                                                BorderRadius.circular(20),
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 18, vertical: 9),
                                            minimumSize: const Size(0, 38),
                                            onPressed: _openEditSongProfile,
                                            child: const Text(
                                              'Link MP4 Video',
                                              style: TextStyle(
                                                color: Colors.white,
                                                fontSize: 13,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ))
                            : const SizedBox.expand(),
              ),

              // Bottom Track Info (Image 1 mode only) + Scrubber + Play Controls + Mode Dock
              // Auto-hides smoothly in Lyrics mode when scrolling or after 4s of inactivity
              AnimatedCrossFade(
                duration: const Duration(milliseconds: 300),
                sizeCurve: Curves.easeOutCubic,
                firstCurve: Curves.easeOutCubic,
                secondCurve: Curves.easeOutCubic,
                crossFadeState: (showLyricsOverlay && _hideLyricsControls)
                    ? CrossFadeState.showSecond
                    : CrossFadeState.showFirst,
                secondChild: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _revealLyricsControls,
                  child: const SafeArea(
                    top: false,
                    child: SizedBox(width: double.infinity, height: 18),
                  ),
                ),
                firstChild: Listener(
                  behavior: HitTestBehavior.translucent,
                  onPointerDown: (_) {
                    if (showLyricsOverlay) _scheduleLyricsControlsAutoHide();
                  },
                  child: SafeArea(
                    top: false,
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        24,
                        showFullBleedArt ? 8 : 4,
                        24,
                        showFullBleedArt ? 28 : 10,
                      ),
                      child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AnimatedCrossFade(
                        duration: const Duration(milliseconds: 340),
                        sizeCurve: Curves.easeOutQuart,
                        crossFadeState: (showLyricsOverlay || _showQueue)
                            ? CrossFadeState.showSecond
                            : CrossFadeState.showFirst,
                        secondChild:
                            const SizedBox(width: double.infinity, height: 0),
                        firstChild: Padding(
                          padding: const EdgeInsets.only(bottom: 16),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    MarqueeText(
                                      title,
                                      velocity: 26.0,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 23.5,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: -0.4,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onTap: artist.trim().isNotEmpty &&
                                              artist.toLowerCase() !=
                                                  'unknown artist'
                                          ? () => _openArtistDiscographySheet(
                                              artist)
                                          : null,
                                      child: Text(
                                        artist,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: Colors.white
                                              .withValues(alpha: 0.74),
                                          fontSize: 16.5,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              GestureDetector(
                                onTap: () => _toggleCurrentFavorite(state),
                                child: Container(
                                  width: 38,
                                  height: 38,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: Colors.white.withValues(alpha: 0.16),
                                  ),
                                  child: Icon(
                                    _isCurrentFavorited
                                        ? CupertinoIcons.star_fill
                                        : CupertinoIcons.star,
                                    color: Colors.white,
                                    size: 19,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              GestureDetector(
                                onTap: () => _showCleanMoreMenu(context, state),
                                child: Container(
                                  width: 38,
                                  height: 38,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: Colors.white.withValues(alpha: 0.16),
                                  ),
                                  child: const Icon(
                                    CupertinoIcons.ellipsis,
                                    color: Colors.white,
                                    size: 19,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      SizedBox(height: showFullBleedArt ? 14 : 10),
                      if (isLiveRadio) ...[
                        // Live Radio has no duration limit (HLS sliding window != 30s song)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFF3B30)
                                      .withValues(alpha: 0.22),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: const Color(0xFFFF453A)
                                        .withValues(alpha: 0.65),
                                    width: 0.8,
                                  ),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      CupertinoIcons.circle_fill,
                                      color: Color(0xFFFF453A),
                                      size: 7.5,
                                    ),
                                    SizedBox(width: 5),
                                    Text(
                                      'LIVE',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 0.8,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Container(
                                  height: 4,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(999),
                                    color: Colors.white.withValues(alpha: 0.24),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Text(
                                'LIVE RADIO',
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.72),
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: 0.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ] else ...[
                        ValueListenableBuilder<Duration>(
                          valueListenable: _positionNotifier,
                          builder: (context, livePos, _) {
                            final pos = _dragPosition ?? livePos;
                            final liveProgress = _duration.inMilliseconds > 0
                                ? (pos.inMilliseconds /
                                        _duration.inMilliseconds)
                                    .clamp(0.0, 1.0)
                                : 0.0;
                            return Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _GlowingPillScrubber(
                                  progress: liveProgress,
                                  onChanged: (val) {
                                    if (_duration.inMilliseconds > 0) {
                                      setState(() {
                                        _dragPosition = Duration(
                                          milliseconds: (val *
                                                  _duration.inMilliseconds)
                                              .round(),
                                        );
                                      });
                                    }
                                  },
                                  onChangeEnd: (val) {
                                    if (_duration.inMilliseconds > 0) {
                                      final target = Duration(
                                        milliseconds:
                                            (val * _duration.inMilliseconds)
                                                .round(),
                                      );
                                      _playback.seek(target);
                                      _position = target;
                                      setState(() {
                                        _dragPosition = null;
                                      });
                                    }
                                  },
                                ),
                                const SizedBox(height: 8),
                                Padding(
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 4),
                                  child: Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        _formatDuration(pos),
                                        style: TextStyle(
                                          color: Colors.white
                                              .withValues(alpha: 0.72),
                                          fontFamily: 'monospace',
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                      Text(
                                        _duration.inMilliseconds > 0
                                            ? _formatDuration(_duration)
                                            : '--:--',
                                        style: TextStyle(
                                          color: Colors.white
                                              .withValues(alpha: 0.72),
                                          fontFamily: 'monospace',
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ],
                      SizedBox(height: showFullBleedArt ? 20 : 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          if (!isLiveRadio)
                            CupertinoButton(
                              padding: EdgeInsets.zero,
                              minimumSize: const Size(46, 48),
                              onPressed: () {
                                HapticFeedback.selectionClick();
                                final curPos =
                                    _dragPosition ?? _positionNotifier.value;
                                final targetMs =
                                    (curPos.inMilliseconds - 10000).clamp(
                                  0,
                                  _duration.inMilliseconds > 0
                                      ? _duration.inMilliseconds
                                      : curPos.inMilliseconds,
                                );
                                final target = Duration(milliseconds: targetMs);
                                _playback.seek(target);
                                _position = target;
                              },
                              child: Icon(
                                CupertinoIcons.gobackward_10,
                                color: Colors.white.withValues(alpha: 0.80),
                                size: showFullBleedArt ? 26 : 24,
                              ),
                            ),
                          CupertinoButton(
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(52, 54),
                            onPressed: hasPrev
                                ? () {
                                    HapticFeedback.lightImpact();
                                    _skipPrev(state.hfToken);
                                  }
                                : null,
                            child: Icon(
                              CupertinoIcons.backward_fill,
                              color: hasPrev ? Colors.white : Colors.white24,
                              size: showFullBleedArt ? 42 : 36,
                            ),
                          ),
                          CupertinoButton(
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(68, 68),
                            onPressed: () {
                              HapticFeedback.mediumImpact();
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
                              color: Colors.white,
                              size: showFullBleedArt ? 60 : 50,
                            ),
                          ),
                          CupertinoButton(
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(52, 54),
                            onPressed: hasNext
                                ? () {
                                    HapticFeedback.lightImpact();
                                    _skipNext(state.hfToken);
                                  }
                                : null,
                            child: Icon(
                              CupertinoIcons.forward_fill,
                              color: hasNext ? Colors.white : Colors.white24,
                              size: showFullBleedArt ? 42 : 36,
                            ),
                          ),
                          if (!isLiveRadio)
                            CupertinoButton(
                              padding: EdgeInsets.zero,
                              minimumSize: const Size(46, 48),
                              onPressed: () {
                                HapticFeedback.selectionClick();
                                final curPos =
                                    _dragPosition ?? _positionNotifier.value;
                                final maxMs = _duration.inMilliseconds > 0
                                    ? _duration.inMilliseconds
                                    : curPos.inMilliseconds + 10000;
                                final targetMs =
                                    (curPos.inMilliseconds + 10000)
                                        .clamp(0, maxMs);
                                final target = Duration(milliseconds: targetMs);
                                _playback.seek(target);
                                _position = target;
                              },
                              child: Icon(
                                CupertinoIcons.goforward_10,
                                color: Colors.white.withValues(alpha: 0.80),
                                size: showFullBleedArt ? 26 : 24,
                              ),
                            ),
                        ],
                      ),
                      SizedBox(height: showFullBleedArt ? 24 : 18),
                      // Clean Apple Music style bottom dock: Lyrics | Video (auto-appears when MP4 linked) | Queue
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          _buildBottomModeIcon(
                            icon: _showLyrics
                                ? CupertinoIcons.quote_bubble_fill
                                : CupertinoIcons.quote_bubble,
                            active: _showLyrics && !_showQueue,
                            onTap: () => _setShowLyrics(!_showLyrics),
                          ),
                          if (_currentProfile?.hasVideo == true)
                            _buildBottomModeIcon(
                              icon: Icons.airplay_rounded,
                              active: _showVideo && !_showQueue,
                              onTap: () => setState(() {
                                _showQueue = false;
                                _showVideo = !_showVideo;
                                if (_showVideo && !hasVideoReady) {
                                  _showLyrics = false;
                                }
                              }),
                            ),
                          StreamBuilder<AudioDspSettings>(
                            stream:
                                BytexAudioPlaybackService.instance.onDspChanged,
                            initialData:
                                BytexAudioPlaybackService.instance.dspSettings,
                            builder: (context, snapshot) {
                              final dspActive =
                                  snapshot.data?.isActive ?? false;
                              return Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  _buildBottomModeIcon(
                                    icon: CupertinoIcons.slider_horizontal_3,
                                    active: dspActive,
                                    onTap: () => AudioDspSheet.show(context),
                                  ),
                                  if (dspActive)
                                    Positioned(
                                      right: 6,
                                      top: 6,
                                      child: IgnorePointer(
                                        child: Container(
                                          width: 6,
                                          height: 6,
                                          decoration: const BoxDecoration(
                                            color: Color(0xFFF47840),
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              );
                            },
                          ),
                          StreamBuilder<BeatSyncSettings>(
                            stream: BytexAudioPlaybackService
                                .instance.onBeatSyncChanged,
                            initialData: BytexAudioPlaybackService
                                .instance.beatSyncSettings,
                            builder: (context, snapshot) {
                              final bs = snapshot.data ?? BeatSyncSettings.off;
                              final beatActive = bs.isActive;
                              final icon = bs.flashlightEnabled &&
                                      !bs.hapticEnabled
                                  ? Icons.flashlight_on_rounded
                                  : (!bs.flashlightEnabled && bs.hapticEnabled
                                      ? Icons.vibration_rounded
                                      : CupertinoIcons.waveform);
                              return Semantics(
                                button: true,
                                label: 'Beat Sync',
                                child: Stack(
                                  clipBehavior: Clip.none,
                                  children: [
                                    _buildBottomModeIcon(
                                      icon: icon,
                                      active: beatActive,
                                      onTap: () => AudioDspSheet.show(
                                        context,
                                        initialMode: 2,
                                      ),
                                    ),
                                    if (beatActive)
                                      Positioned(
                                        right: 6,
                                        top: 6,
                                        child: IgnorePointer(
                                          child: Container(
                                            width: 6,
                                            height: 6,
                                            decoration: const BoxDecoration(
                                              color: Color(0xFFF47840),
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              );
                            },
                          ),
                          _buildBottomModeIcon(
                            icon: CupertinoIcons.list_bullet,
                            active: _showQueue,
                            onTap: () =>
                                setState(() => _showQueue = !_showQueue),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _upgradeArtworkUrl(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.contains('mzstatic.com') || trimmed.contains('itunes.apple')) {
      return trimmed.replaceFirst(
        RegExp(r'/\d+x\d+(?:bb|cc)?\.(jpg|jpeg|png|webp)$',
            caseSensitive: false),
        '/1200x1200bb.jpg',
      );
    }
    return trimmed;
  }

  Widget _buildArtworkImageOnly() {
    final profile = _currentProfile;
    if (profile == null) return const SizedBox.shrink();
    if (!kIsWeb &&
        profile.coverPath != null &&
        profile.coverPath!.isNotEmpty &&
        File(profile.coverPath!).existsSync()) {
      return Image.file(
        File(profile.coverPath!),
        fit: BoxFit.cover,
        alignment: Alignment.topCenter,
      );
    }
    if (profile.coverUrl != null && profile.coverUrl!.isNotEmpty) {
      final hiResUrl = _upgradeArtworkUrl(profile.coverUrl!);
      return CachedNetworkImage(
        imageUrl: hiResUrl,
        fit: BoxFit.cover,
        alignment: Alignment.topCenter,
        errorWidget: (_, __, ___) => CachedNetworkImage(
          imageUrl: profile.coverUrl!,
          fit: BoxFit.cover,
          alignment: Alignment.topCenter,
          errorWidget: (_, __, ___) => const Center(
            child: Icon(CupertinoIcons.music_note_2,
                color: Color(0xFF3F3F46), size: 72),
          ),
        ),
      );
    }
    return const SizedBox.shrink();
  }

  Widget _buildPlayerFooter({
    required bool isLyricsMode,
    required Duration effectivePosition,
    required double progress,
    required CloudState state,
    required bool hasNext,
    required bool hasPrev,
  }) {
    final footerContent = Padding(
      padding: EdgeInsets.only(
        left: 24,
        right: 24,
        top: isLyricsMode ? 14 : 4,
        bottom: MediaQuery.of(context).padding.bottom + 8,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Progress Slider with Live Real-time Scrubbing
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3.5,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 4.5),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
              activeTrackColor: Colors.white.withValues(alpha: 0.90),
              inactiveTrackColor: Colors.white.withValues(alpha: 0.18),
              thumbColor: Colors.white,
            ),
            child: Slider(
              value: progress,
              onChanged: (val) {
                if (_duration.inMilliseconds > 0) {
                  final target = Duration(
                    milliseconds: (val * _duration.inMilliseconds).round(),
                  );
                  setState(() {
                    _dragPosition = target;
                  });
                }
              },
              onChangeEnd: (val) {
                if (_duration.inMilliseconds > 0) {
                  final target = Duration(
                    milliseconds: (val * _duration.inMilliseconds).round(),
                  );
                  _playback.seek(target);
                  setState(() {
                    _position = target;
                    _dragPosition = null;
                  });
                }
              },
            ),
          ),

          // Time Labels (Screens 1 & 2: Elapsed on left, remaining on right)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  _formatDuration(effectivePosition),
                  style: const TextStyle(
                      color: Colors.white54,
                      fontSize: 12,
                      fontWeight: FontWeight.w500),
                ),
                Text(
                  _duration.inMilliseconds > 0
                      ? '-${_formatDuration(_duration - effectivePosition)}'
                      : '--:--',
                  style: const TextStyle(
                      color: Colors.white54,
                      fontSize: 12,
                      fontWeight: FontWeight.w500),
                ),
              ],
            ),
          ),

          // Audio Quality Badge (Apple Music style: auto-detect directly below timer)
          const SizedBox(height: 6),
          Center(
            child: AudioQualityBadge(
              file: _currentFile,
              profile: _currentProfile,
              compact: true,
              onOverrideSelected: (quality) async {
                if (_currentProfile != null) {
                  final updated =
                      _currentProfile!.copyWith(audioQualityOverride: quality);
                  await SongProfileService().saveProfile(updated);
                  setState(() => _currentProfile = updated);
                }
              },
            ),
          ),

          const SizedBox(height: 10),

          // Core Apple Music Playback Controls (Previous, Play/Pause, Next) - NO BORDER
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              IconButton(
                icon: Icon(
                  CupertinoIcons.backward_fill,
                  color: hasPrev ? Colors.white : Colors.white24,
                  size: 34,
                ),
                onPressed: hasPrev
                    ? () {
                        HapticFeedback.lightImpact();
                        _skipPrev(state.hfToken);
                      }
                    : null,
              ),
              IconButton(
                icon: Icon(
                  _isPlaying
                      ? CupertinoIcons.pause_fill
                      : CupertinoIcons.play_fill,
                  color: Colors.white,
                  size: 46,
                ),
                onPressed: () {
                  HapticFeedback.mediumImpact();
                  if (_isPlaying) {
                    _playback.pause();
                  } else {
                    _playback.resume();
                  }
                },
              ),
              IconButton(
                icon: Icon(
                  CupertinoIcons.forward_fill,
                  color: hasNext ? Colors.white : Colors.white24,
                  size: 34,
                ),
                onPressed: hasNext
                    ? () {
                        HapticFeedback.lightImpact();
                        _skipNext(state.hfToken);
                      }
                    : null,
              ),
            ],
          ),

          const SizedBox(height: 14),

          // Authentic Apple Music 3-Icon Dock (Lyrics, AirPlay/HyperOS, Queue)
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              // 1. Lyrics Toggle (Left)
              IconButton(
                icon: Icon(
                  _showLyrics
                      ? CupertinoIcons.quote_bubble_fill
                      : CupertinoIcons.quote_bubble,
                  color: _showLyrics ? const Color(0xFFFA243C) : Colors.white60,
                  size: 24,
                ),
                tooltip: 'Show lyrics',
                onPressed: () {
                  HapticFeedback.selectionClick();
                  setState(() {
                    _showLyrics = !_showLyrics;
                    if (_showLyrics) {
                      _showQueue = false;
                      _hideLyricsControls = false;
                      _resetLyricsControlsTimer();
                    } else {
                      _lyricsControlsTimer?.cancel();
                      _hideLyricsControls = false;
                    }
                    _isLyricsScrolled = false;
                  });
                },
              ),

              // 2. AirPlay / Xiaomi HyperOS Audio Output (Center)
              IconButton(
                icon: const Icon(
                  Icons.airplay,
                  color: Colors.white60,
                  size: 24,
                ),
                tooltip: 'Output Audio & Xiaomi HyperOS',
                onPressed: () {
                  HapticFeedback.selectionClick();
                  _showHyperOsIslandGuide(context);
                },
              ),

              // 3. Queue / Up Next List Toggle (Right)
              IconButton(
                icon: Icon(
                  CupertinoIcons.list_bullet,
                  color: _showQueue ? const Color(0xFFFA243C) : Colors.white60,
                  size: 24,
                ),
                tooltip: 'Up next',
                onPressed: () {
                  HapticFeedback.selectionClick();
                  setState(() {
                    _showQueue = !_showQueue;
                    if (_showQueue) {
                      _showLyrics = false;
                    }
                  });
                },
              ),
            ],
          ),
        ],
      ),
    );

    if (isLyricsMode) {
      final tier = DevicePerformanceService.instance.renderTier;
      final gradientOverlay = Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.black.withValues(alpha: tier == DeviceRenderTier.lite ? 0.52 : 0.15),
              Colors.black.withValues(alpha: tier == DeviceRenderTier.lite ? 0.78 : 0.60),
              Colors.black.withValues(alpha: 0.90),
            ],
          ),
        ),
        child: footerContent,
      );
      if (tier == DeviceRenderTier.lite) {
        return ClipRect(child: gradientOverlay);
      }
      final sigma = tier == DeviceRenderTier.balanced ? 10.0 : 25.0;
      return ClipRect(
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
          child: gradientOverlay,
        ),
      );
    }

    return Container(
      decoration: const BoxDecoration(color: Colors.transparent),
      child: footerContent,
    );
  }

  void _showSongOptionsMenu() {
    final hasVideo = _currentProfile?.hasVideo == true;
    showCupertinoModalPopup(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: Text(_currentProfile?.title ?? _currentFile.filename),
        message: Text(_currentProfile?.artist ?? 'Unknown Artist'),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(ctx);
              _openLyricsSettings();
            },
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(CupertinoIcons.quote_bubble,
                    color: Color(0xFF3B82F6), size: 18),
                SizedBox(width: 8),
                Text('Lyrics & sync settings'),
              ],
            ),
          ),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(ctx);
              _openEditSongProfile();
            },
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(CupertinoIcons.pencil_ellipsis_rectangle,
                    color: Color(0xFF3B82F6), size: 18),
                SizedBox(width: 8),
                Text('Edit track details'),
              ],
            ),
          ),
          if (hasVideo) ...[
            CupertinoActionSheetAction(
              onPressed: () {
                Navigator.pop(ctx);
                _trimCurrentVideo();
              },
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(CupertinoIcons.scissors,
                      color: Color(0xFF3B82F6), size: 18),
                  SizedBox(width: 8),
                  Text('Trim video canvas'),
                ],
              ),
            ),
          ],
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(ctx);
              _promptAddVideo();
            },
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(CupertinoIcons.film,
                    color: Color(0xFF3B82F6), size: 18),
                const SizedBox(width: 8),
                Text(hasVideo ? 'Change music video' : 'Add music video'),
              ],
            ),
          ),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(ctx);
              _showHyperOsIslandGuide(context);
            },
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(CupertinoIcons.capsule,
                    color: Color(0xFFA855F7), size: 18),
                SizedBox(width: 8),
                Text('Xiaomi HyperOS Super Island'),
              ],
            ),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel'),
        ),
      ),
    );
  }

  Widget _buildTopMiniProfileBar(CloudState state) {
    final title = _currentProfile?.title ?? _currentFile.filename;
    final artist = _currentProfile?.artist ?? 'Unknown Artist';
    final pColor = _currentProfile?.primaryColor ?? const Color(0xFFA855F7);
    final sColor = _currentProfile?.secondaryColor ?? const Color(0xFF3B82F6);
    final isExplicit = title.toLowerCase().contains('explicit') ||
        title.toLowerCase().contains('rockstar');

    return AnimatedCrossFade(
      crossFadeState:
          _showLyrics ? CrossFadeState.showFirst : CrossFadeState.showSecond,
      duration: const Duration(milliseconds: 320),
      firstCurve: Curves.easeInOutCubic,
      secondCurve: Curves.easeInOutCubic,
      firstChild: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
        child: Row(
          children: [
            // Mini Album Artwork (tap to return to artwork mode)
            GestureDetector(
              onTap: () {
                setState(() => _showLyrics = false);
              },
              child: Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [pColor, sColor],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(10),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.35),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: _buildAlbumArtwork(_currentProfile,
                      size: 44, iconSize: 20),
                ),
              ),
            ),
            const SizedBox(width: 12),
            // Song Title & Artist next to thumbnail
            Expanded(
              child: GestureDetector(
                onTap: () {
                  setState(() => _showLyrics = false);
                },
                behavior: HitTestBehavior.opaque,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 15.5,
                              fontWeight: FontWeight.bold,
                              letterSpacing: -0.2,
                            ),
                          ),
                        ),
                        if (isExplicit ||
                            title.toLowerCase().contains('rockstar')) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 4, vertical: 1),
                            decoration: BoxDecoration(
                              color: Colors.white24,
                              borderRadius: BorderRadius.circular(3),
                            ),
                            child: const Text(
                              'E',
                              style: TextStyle(
                                  color: Colors.white70,
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.bold),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            // Star Favorite Button (Circular translucent Apple Music style)
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.14),
              ),
              child: IconButton(
                padding: EdgeInsets.zero,
                icon: Icon(
                  _currentFile.isFavorite
                      ? CupertinoIcons.star_fill
                      : CupertinoIcons.star,
                  color: _currentFile.isFavorite
                      ? const Color(0xFFFA243C)
                      : Colors.white,
                  size: 18,
                ),
                onPressed: () {
                  HapticFeedback.lightImpact();
                  state.toggleFavorite(_currentFile);
                  setState(() {
                    _currentFile = _currentFile.copyWith(
                      isFavorite: !_currentFile.isFavorite,
                    );
                  });
                },
              ),
            ),
            const SizedBox(width: 8),
            // 3-dots Menu Button (Circular translucent Apple Music style)
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.14),
              ),
              child: IconButton(
                padding: EdgeInsets.zero,
                icon: const Icon(CupertinoIcons.ellipsis,
                    color: Colors.white, size: 18),
                onPressed: _showSongOptionsMenu,
              ),
            ),
          ],
        ),
      ),
      secondChild: const SizedBox(width: double.infinity, height: 0),
    );
  }

  Widget _buildArtworkView() {
    final hasVideo = _currentProfile?.hasVideo == true &&
        _videoCtrl != null &&
        _videoCtrl!.value.isInitialized;
    final title = _currentProfile?.title ?? _currentFile.filename;
    final artist = _currentProfile?.artist ?? 'Unknown Artist';
    final isExplicit = title.toLowerCase().contains('explicit') ||
        title.toLowerCase().contains('rockstar');

    return LayoutBuilder(
      key: const ValueKey('artwork_view'),
      builder: (context, constraints) {
        final boxSize = (constraints.maxHeight * 0.70)
            .clamp(240.0, constraints.maxWidth - 48.0);
        final videoW = hasVideo && _videoCtrl!.value.size.width > 0
            ? _videoCtrl!.value.size.width
            : 720.0;
        final videoH = hasVideo && _videoCtrl!.value.size.height > 0
            ? _videoCtrl!.value.size.height
            : 720.0;

        return SingleChildScrollView(
          physics: const NeverScrollableScrollPhysics(),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              // Square Album Artwork Card with Integrated Video Canvas (Apple Music style)
              GestureDetector(
                onTap: _showSongOptionsMenu,
                child: Stack(
                  alignment: Alignment.center,
                  clipBehavior: Clip.none,
                  children: [
                    // Dynamic ambient video glow if video is playing (tier-adaptive)
                    if (hasVideo &&
                        DevicePerformanceService.instance.renderTier !=
                            DeviceRenderTier.lite)
                      Positioned(
                        child: SizedBox(
                          width: boxSize * 1.12,
                          height: boxSize * 1.12,
                          child: ImageFiltered(
                            imageFilter: ImageFilter.blur(
                              sigmaX: DevicePerformanceService
                                          .instance.renderTier ==
                                      DeviceRenderTier.balanced
                                  ? 12
                                  : 32,
                              sigmaY: DevicePerformanceService
                                          .instance.renderTier ==
                                      DeviceRenderTier.balanced
                                  ? 12
                                  : 32,
                            ),
                            child: Opacity(
                              opacity: 0.65,
                              child: FittedBox(
                                fit: BoxFit.cover,
                                child: SizedBox(
                                  width: videoW,
                                  height: videoH,
                                  child: VideoPlayer(_videoCtrl!),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),

                    Hero(
                      tag: 'cloudex_art_${_currentFile.id}',
                      child: Material(
                        color: Colors.transparent,
                        child: Container(
                          width: boxSize,
                          height: boxSize,
                          decoration: BoxDecoration(
                            color: const Color(0xFF1C1C1E),
                            borderRadius: BorderRadius.circular(20),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.6),
                                blurRadius: 36,
                                spreadRadius: 4,
                                offset: const Offset(0, 16),
                              ),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(20),
                            child: hasVideo
                                ? FittedBox(
                                    fit: BoxFit.cover,
                                    clipBehavior: Clip.hardEdge,
                                    child: SizedBox(
                                      width: videoW,
                                      height: videoH,
                                      child: VideoPlayer(_videoCtrl!),
                                    ),
                                  )
                                : AnimatedSwitcher(
                                    duration: const Duration(milliseconds: 520),
                                    reverseDuration:
                                        const Duration(milliseconds: 360),
                                    switchInCurve: Curves.easeOutCubic,
                                    switchOutCurve: Curves.easeInCubic,
                                    transitionBuilder: (child, animation) =>
                                        FadeTransition(
                                      opacity: animation,
                                      child: ScaleTransition(
                                        scale:
                                            Tween<double>(begin: 0.96, end: 1)
                                                .animate(animation),
                                        child: child,
                                      ),
                                    ),
                                    child: KeyedSubtree(
                                      key: ValueKey(
                                          '${_currentFile.id}:${_currentProfile?.coverPath ?? _currentProfile?.coverUrl ?? 'default'}'),
                                      child: _buildAlbumArtwork(_currentProfile,
                                          size: boxSize, iconSize: 80),
                                    ),
                                  ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 24),

              // Title, Artist, Star, and 3-dots row (Screens 10 & 12, Page 3 & 4)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 28),
                child: Row(
                  children: [
                    Expanded(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 300),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        transitionBuilder: (child, animation) => FadeTransition(
                          opacity: animation,
                          child: SlideTransition(
                            position: Tween<Offset>(
                                    begin: const Offset(0, 0.10),
                                    end: Offset.zero)
                                .animate(animation),
                            child: child,
                          ),
                        ),
                        child: Column(
                          key: ValueKey(_currentFile.id),
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 22,
                                      fontWeight: FontWeight.bold,
                                      letterSpacing: -0.3,
                                    ),
                                  ),
                                ),
                                if (_hasLyrics ||
                                    isExplicit ||
                                    title
                                        .toLowerCase()
                                        .contains('rockstar')) ...[
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 4, vertical: 1),
                                    decoration: BoxDecoration(
                                      color: Colors.white24,
                                      borderRadius: BorderRadius.circular(3),
                                    ),
                                    child: const Text(
                                      'E',
                                      style: TextStyle(
                                          color: Colors.white70,
                                          fontSize: 10,
                                          fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white60,
                                fontSize: 15,
                                fontWeight: FontWeight.w400,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    // Star Favorite Button (Circular translucent Apple Music style)
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white.withValues(alpha: 0.12),
                      ),
                      child: IconButton(
                        icon: Icon(
                          _currentFile.isFavorite
                              ? CupertinoIcons.star_fill
                              : CupertinoIcons.star,
                          color: _currentFile.isFavorite
                              ? const Color(0xFFFA243C)
                              : Colors.white,
                          size: 20,
                        ),
                        onPressed: () {
                          HapticFeedback.lightImpact();
                          final state =
                              Provider.of<CloudState>(context, listen: false);
                          state.toggleFavorite(_currentFile);
                          setState(() {
                            _currentFile = _currentFile.copyWith(
                              isFavorite: !_currentFile.isFavorite,
                            );
                          });
                        },
                      ),
                    ),
                    const SizedBox(width: 10),

                    // 3-dots Menu Button
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white.withValues(alpha: 0.12),
                      ),
                      child: IconButton(
                        icon: const Icon(CupertinoIcons.ellipsis,
                            color: Colors.white, size: 20),
                        onPressed: _showSongOptionsMenu,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // Clean CloudeX OLED Up Next / Queue View (supports both Worldwide Queue & Cloud Audio Playlist)
  Widget _buildQueueView(CloudState state) {
    final wwQueue = _playback.worldwideQueue;
    final isWorldwideMode = wwQueue.isNotEmpty &&
        wwQueue.any((t) => t.id == _currentFile.id || _currentFile.path.startsWith('worldwide/'));
    final upNextCount = isWorldwideMode ? wwQueue.length : widget.playlist.length;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                'Up Next',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '$upNextCount',
                style: const TextStyle(
                  color: Color(0xFF71717A),
                  fontSize: 14,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          Expanded(
            child: isWorldwideMode
                ? ListView.separated(
                    physics: const BouncingScrollPhysics(),
                    itemCount: wwQueue.length,
                    separatorBuilder: (_, __) => Divider(
                      color: Colors.white.withValues(alpha: 0.06),
                      height: 1,
                      indent: 58,
                    ),
                    itemBuilder: (context, index) {
                      final track = wwQueue[index];
                      final isThis = track.id == _currentFile.id;
                      return InkWell(
                        onTap: () => unawaited(
                          _playback.playWorldwideTrack(track, queue: wwQueue),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Row(
                            children: [
                              Container(
                                width: 44,
                                height: 44,
                                decoration: BoxDecoration(
                                  color: const Color(0xFF18181B),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: track.artworkUrl.isNotEmpty
                                    ? CachedNetworkImage(
                                        imageUrl: track.artworkUrl,
                                        fit: BoxFit.cover,
                                        width: 44,
                                        height: 44,
                                      )
                                    : const Icon(
                                        CupertinoIcons.music_note,
                                        color: Colors.white54,
                                        size: 18,
                                      ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      track.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: isThis
                                            ? const Color(0xFF3B82F6)
                                            : Colors.white,
                                        fontWeight: isThis
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                        fontSize: 14.5,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      track.artist,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Color(0xFF71717A),
                                        fontSize: 12.5,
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
                  )
                : ListView.separated(
                    physics: const BouncingScrollPhysics(),
                    itemCount: widget.playlist.length,
                    separatorBuilder: (_, __) => Divider(
                      color: Colors.white.withValues(alpha: 0.06),
                      height: 1,
                      indent: 58,
                    ),
                    itemBuilder: (context, index) {
                      final file = widget.playlist[index];
                      final isThis = file.id == _currentFile.id;
                      return FutureBuilder<SongProfile>(
                        future: SongProfileService()
                            .getProfile(file.id, fallbackFile: file),
                        builder: (context, snapshot) {
                          final profile = snapshot.data;
                          final title = profile?.title ?? file.filename;
                          final artist = profile?.artist ?? 'CloudeX Audio';

                          return InkWell(
                            onTap: () => widget.onPlayFile?.call(file),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              child: Row(
                                children: [
                                  Container(
                                    width: 44,
                                    height: 44,
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF18181B),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    clipBehavior: Clip.antiAlias,
                                    child: _buildAlbumArtwork(profile,
                                        size: 44, iconSize: 18),
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: isThis
                                                ? const Color(0xFF3B82F6)
                                                : Colors.white,
                                            fontWeight: FontWeight.w500,
                                            fontSize: 14.5,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          artist,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Color(0xFF71717A),
                                            fontSize: 12.5,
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
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildQueuePill({
    required IconData icon,
    required String label,
    required bool isActive,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7.5),
        decoration: BoxDecoration(
          color: isActive ? Colors.white : const Color(0xFF161618),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 14,
              color: isActive ? Colors.black : const Color(0xFFA1A1AA),
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: isActive ? Colors.black : const Color(0xFFA1A1AA),
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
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
    if (profile != null) {
      if (profile.coverPath != null &&
          profile.coverPath!.isNotEmpty &&
          File(profile.coverPath!).existsSync()) {
        return Image.file(File(profile.coverPath!),
            fit: BoxFit.cover, width: size, height: size);
      }
      if (profile.coverUrl != null && profile.coverUrl!.isNotEmpty) {
        final isHfUrl = profile.coverUrl!.contains('huggingface.co');
        return CachedNetworkImage(
          imageUrl: profile.coverUrl!,
          httpHeaders: (isHfUrl && state.hfToken.isNotEmpty)
              ? {'Authorization': 'Bearer ${state.hfToken.trim()}'}
              : null,
          fit: BoxFit.cover,
          width: size,
          height: size,
          placeholder: (_, __) => Container(
            color: const Color(0xFF2C2C2E),
            child: const Center(
                child: CupertinoActivityIndicator(
                    radius: 8, color: Colors.white54)),
          ),
          errorWidget: (_, __, ___) => Center(
            child: Icon(CupertinoIcons.music_note,
                color: Colors.white54, size: iconSize),
          ),
        );
      }
    }
    return Center(
      child: Icon(CupertinoIcons.music_note,
          color: Colors.white54, size: iconSize),
    );
  }
}

/// Interactive Artist Discography Modal Sheet opened when tapping the Artist Name
/// inside the Now Playing screen. Displays the artist's Albums (tappable to drill
/// into album tracks) and Top Songs, all playable directly with queue & lyrics sync.
class _ArtistDiscographySheet extends StatefulWidget {
  final String artistName;
  final BytexAudioPlaybackService playback;
  final VoidCallback onTrackStarted;

  const _ArtistDiscographySheet({
    required this.artistName,
    required this.playback,
    required this.onTrackStarted,
  });

  @override
  State<_ArtistDiscographySheet> createState() =>
      _ArtistDiscographySheetState();
}

class _ArtistDiscographySheetState extends State<_ArtistDiscographySheet> {
  bool _loading = true;
  List<WorldwideTrack> _albums = const [];
  List<WorldwideTrack> _songs = const [];
  WorldwideTrack? _selectedAlbum;
  List<WorldwideTrack> _albumTracks = const [];
  bool _loadingAlbumTracks = false;
  String? _playingId;

  @override
  void initState() {
    super.initState();
    _loadArtist();
  }

  Future<void> _loadArtist() async {
    final res = await WorldwideMusicService.instance
        .fetchArtistDiscography(widget.artistName);
    if (!mounted) return;
    setState(() {
      _albums = res.albums;
      _songs = res.songs;
      _loading = false;
    });
  }

  Future<void> _openAlbum(WorldwideTrack album) async {
    setState(() {
      _selectedAlbum = album;
      _albumTracks = const [];
      _loadingAlbumTracks = true;
    });
    final tracks =
        await WorldwideMusicService.instance.fetchCatalogTracks(album);
    if (!mounted) return;
    setState(() {
      _albumTracks = tracks;
      _loadingAlbumTracks = false;
    });
  }

  Future<void> _playSong(
      WorldwideTrack track, List<WorldwideTrack> queue) async {
    if (_playingId != null) return;
    setState(() => _playingId = track.id);
    try {
      final ok = await widget.playback.playWorldwideTrack(track, queue: queue);
      if (mounted && ok) {
        widget.onTrackStarted();
      }
    } finally {
      if (mounted) setState(() => _playingId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final screenH = MediaQuery.of(context).size.height;
    final tier = DevicePerformanceService.instance.renderTier;
    final sheetBody = Container(
      height: screenH * 0.82,
      decoration: BoxDecoration(
        color: const Color(0xFF121216)
            .withValues(alpha: tier == DeviceRenderTier.lite ? 0.97 : 0.94),
        border: Border(
          top: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Column(
              children: [
                const SizedBox(height: 10),
                Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
                  child: Row(
                    children: [
                      if (_selectedAlbum != null)
                        CupertinoButton(
                          padding: const EdgeInsets.only(right: 8),
                          minimumSize: const Size(34, 34),
                          onPressed: () => setState(() {
                            _selectedAlbum = null;
                            _albumTracks = const [];
                          }),
                          child: const Icon(
                            CupertinoIcons.chevron_back,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _selectedAlbum != null
                                  ? _selectedAlbum!.title
                                  : widget.artistName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 21,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.4,
                              ),
                            ),
                            Text(
                              _selectedAlbum != null
                                  ? 'Album · ${widget.artistName}'
                                  : 'Albums & Songs',
                              style: const TextStyle(
                                color: Color(0xFFA1A1AA),
                                fontSize: 12.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      CupertinoButton(
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(36, 36),
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Icon(
                          CupertinoIcons.xmark_circle_fill,
                          color: Colors.white38,
                          size: 24,
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1, color: Colors.white12),
                Expanded(
                  child: _loading
                      ? const Center(
                          child: CupertinoActivityIndicator(
                              color: Colors.white, radius: 14),
                        )
                      : _selectedAlbum != null
                          ? _buildAlbumTracksList()
                          : _buildArtistOverview(),
                ),
              ],
            ),
          ),
        );
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
      child: tier == DeviceRenderTier.lite
          ? sheetBody
          : BackdropFilter(
              filter: ImageFilter.blur(
                sigmaX: tier == DeviceRenderTier.balanced ? 10 : 28,
                sigmaY: tier == DeviceRenderTier.balanced ? 10 : 28,
              ),
              child: sheetBody,
            ),
    );
  }

  Widget _buildAlbumTracksList() {
    if (_loadingAlbumTracks) {
      return const Center(
        child: CupertinoActivityIndicator(color: Colors.white, radius: 14),
      );
    }
    if (_albumTracks.isEmpty) {
      return const Center(
        child: Text(
          'No tracks found in this album.',
          style: TextStyle(color: Colors.white54),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
      itemCount: _albumTracks.length,
      separatorBuilder: (_, __) =>
          const Divider(height: 1, color: Colors.white10),
      itemBuilder: (ctx, i) => _buildSongTile(_albumTracks[i], _albumTracks, i),
    );
  }

  Widget _buildArtistOverview() {
    if (_albums.isEmpty && _songs.isEmpty) {
      return Center(
        child: Text(
          'No albums or songs found for "${widget.artistName}".',
          style: const TextStyle(color: Colors.white54),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.only(bottom: 28),
      children: [
        if (_albums.isNotEmpty) ...[
          const Padding(
            padding: EdgeInsets.fromLTRB(18, 16, 18, 10),
            child: Text(
              'Albums',
              style: TextStyle(
                color: Colors.white,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          SizedBox(
            height: 186,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              itemCount: _albums.length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (ctx, idx) {
                final alb = _albums[idx];
                return GestureDetector(
                  onTap: () => _openAlbum(alb),
                  child: SizedBox(
                    width: 132,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: SizedBox(
                            width: 132,
                            height: 132,
                            child: alb.artworkUrl.isNotEmpty
                                ? CachedNetworkImage(
                                    imageUrl: alb.artworkUrl,
                                    fit: BoxFit.cover,
                                    memCacheWidth: 320,
                                    memCacheHeight: 320,
                                  )
                                : Container(
                                    color: const Color(0xFF232329),
                                    child: const Icon(
                                      CupertinoIcons.music_albums_fill,
                                      color: Colors.white38,
                                      size: 34,
                                    ),
                                  ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          alb.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            height: 1.2,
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
        if (_songs.isNotEmpty) ...[
          const Padding(
            padding: EdgeInsets.fromLTRB(18, 16, 18, 8),
            child: Text(
              'Top Songs',
              style: TextStyle(
                color: Colors.white,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Column(
              children: [
                for (int i = 0; i < _songs.length; i++) ...[
                  _buildSongTile(_songs[i], _songs, i),
                  if (i < _songs.length - 1)
                    const Divider(height: 1, color: Colors.white10),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildSongTile(
      WorldwideTrack track, List<WorldwideTrack> queue, int index) {
    final isBusy = _playingId == track.id;
    return InkWell(
      onTap: () => _playSong(track, queue),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: 46,
                height: 46,
                child: track.artworkUrl.isNotEmpty
                    ? CachedNetworkImage(
                        imageUrl: track.artworkUrl,
                        fit: BoxFit.cover,
                        memCacheWidth: 140,
                        memCacheHeight: 140,
                      )
                    : Container(
                        color: const Color(0xFF232329),
                        child: const Icon(
                          CupertinoIcons.music_note,
                          color: Colors.white38,
                          size: 20,
                        ),
                      ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    track.album.isNotEmpty
                        ? '${track.artist} · ${track.album}'
                        : track.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFFA1A1AA),
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ),
            ),
            if (isBusy)
              const SizedBox(
                width: 20,
                height: 20,
                child: CupertinoActivityIndicator(
                    color: Colors.white, radius: 9),
              )
            else if (track.formattedDuration.isNotEmpty)
              Text(
                track.formattedDuration,
                style: const TextStyle(
                  color: Colors.white54,
                  fontSize: 12,
                  fontFamily: 'monospace',
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Knobless glowing rounded pill scrubber bar matching Apple Music / iOS 26 style.
class _GlowingPillScrubber extends StatefulWidget {
  final double progress;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;

  const _GlowingPillScrubber({
    required this.progress,
    required this.onChanged,
    required this.onChangeEnd,
  });

  @override
  State<_GlowingPillScrubber> createState() => _GlowingPillScrubberState();
}

class _GlowingPillScrubberState extends State<_GlowingPillScrubber> {
  bool _isDragging = false;
  double? _localValue;

  double _fractionFor(double dx, double width) {
    if (width <= 0) return 0.0;
    return (dx / width).clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final value = (_localValue ?? widget.progress).clamp(0.0, 1.0);
    final barHeight = _isDragging ? 11.0 : 7.5;

    return LayoutBuilder(
      builder: (context, constraints) {
        final totalWidth = constraints.maxWidth;
        final activeWidth = (totalWidth * value).clamp(
          value > 0.0 ? barHeight : 0.0,
          totalWidth,
        );

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (details) {
            HapticFeedback.selectionClick();
            final frac = _fractionFor(details.localPosition.dx, totalWidth);
            setState(() {
              _isDragging = true;
              _localValue = frac;
            });
            widget.onChanged(frac);
          },
          onTapUp: (details) {
            final frac = _fractionFor(details.localPosition.dx, totalWidth);
            setState(() {
              _isDragging = false;
              _localValue = null;
            });
            widget.onChangeEnd(frac);
          },
          onHorizontalDragStart: (details) {
            HapticFeedback.selectionClick();
            final frac = _fractionFor(details.localPosition.dx, totalWidth);
            setState(() {
              _isDragging = true;
              _localValue = frac;
            });
            widget.onChanged(frac);
          },
          onHorizontalDragUpdate: (details) {
            final frac = _fractionFor(details.localPosition.dx, totalWidth);
            setState(() => _localValue = frac);
            widget.onChanged(frac);
          },
          onHorizontalDragEnd: (_) {
            final finalVal = _localValue ?? widget.progress;
            setState(() {
              _isDragging = false;
              _localValue = null;
            });
            widget.onChangeEnd(finalVal);
          },
          onHorizontalDragCancel: () {
            setState(() {
              _isDragging = false;
              _localValue = null;
            });
          },
          child: SizedBox(
            height: 28,
            width: double.infinity,
            child: Center(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                curve: Curves.easeOutCubic,
                height: barHeight,
                width: totalWidth,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.22),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    if (activeWidth > 0)
                      Positioned(
                        left: 0,
                        top: 0,
                        bottom: 0,
                        width: activeWidth,
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(999),
                            gradient: LinearGradient(
                              begin: Alignment.centerLeft,
                              end: Alignment.centerRight,
                              colors: [
                                Colors.white.withValues(alpha: 0.72),
                                Colors.white.withValues(alpha: 0.86),
                                Colors.white,
                              ],
                              stops: const [0.0, 0.78, 1.0],
                            ),
                          ),
                        ),
                      ),
                    if (activeWidth > barHeight * 0.5)
                      Positioned(
                        left: (activeWidth - barHeight * 2.1)
                            .clamp(0.0, totalWidth - barHeight),
                        top: 0,
                        bottom: 0,
                        width: (barHeight * 2.1).clamp(0.0, activeWidth),
                        child: IgnorePointer(
                          child: Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(999),
                              color: Colors.white,
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.white.withValues(alpha: 0.90),
                                  blurRadius: _isDragging ? 14 : 10,
                                  spreadRadius: _isDragging ? 1.8 : 1.0,
                                ),
                                BoxShadow(
                                  color: Colors.white.withValues(alpha: 0.45),
                                  blurRadius: 22,
                                  spreadRadius: 2.0,
                                ),
                              ],
                            ),
                          ),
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
}
