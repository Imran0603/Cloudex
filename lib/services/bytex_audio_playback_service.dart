import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/cloud_file.dart';
import '../models/lyric_model.dart';
import '../models/song_profile.dart';
import 'song_profile_service.dart';
import 'lyrics_service.dart';
import 'hf_service.dart';
import 'media_cache_service.dart';
import 'music_catalog_sync_service.dart';
import 'worldwide_music_service.dart';

/// Unified Background Playback Service for Bytex Cloud Music Studio.
///
/// Features:
/// - Persistent Android Media3 ExoPlayer & MediaSessionService architecture
/// - Xiaomi HyperOS Super Island media player and lock screen integration
/// - Continuous background playback with screen turned off
/// - Bluetooth headset & wired headset media button handling
/// - Audio focus interruption handling (phone calls, ducking, pause on noisy disconnect)
/// - Background lyric tracking with live notification subtitle updates
/// - State restoration across app lifecycle transitions
class AudioDspSettings {
  static const int bandCount = 10;

  static const List<String> bandLabels = [
    '32',
    '64',
    '125',
    '250',
    '500',
    '1k',
    '2k',
    '4k',
    '8k',
    '16k',
  ];

  static const List<String> bandRoles = [
    'DeepSub',
    'Sub',
    'MidBass',
    'HiBass',
    'LowMid',
    'Mid',
    'UpMid',
    'MidHi',
    'Treble',
    'Air',
  ];

  final bool enabled;
  final String presetId;
  final List<double> bandsDb;
  final double bassPunch;
  final double vocalClarity;
  final double soundstage;
  final double preampDb;
  final bool subsonicFilter;

  const AudioDspSettings({
    this.enabled = false,
    this.presetId = 'flat',
    this.bandsDb = const [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
    this.bassPunch = 0.0,
    this.vocalClarity = 0.0,
    this.soundstage = 0.0,
    this.preampDb = 0.0,
    this.subsonicFilter = true,
  });

  double get subHarmonics => bassPunch;

  bool get isActive =>
      enabled &&
      (bandsDb.any((b) => b.abs() >= 0.05) ||
          bassPunch >= 0.01 ||
          vocalClarity >= 0.01 ||
          soundstage >= 0.01 ||
          preampDb.abs() >= 0.05);

  AudioDspSettings copyWith({
    bool? enabled,
    String? presetId,
    List<double>? bandsDb,
    double? bassPunch,
    double? vocalClarity,
    double? soundstage,
    double? preampDb,
    bool? subsonicFilter,
  }) {
    final sourceBands = bandsDb ?? this.bandsDb;
    final cleanBands = List<double>.generate(bandCount, (i) {
      final raw = i < sourceBands.length ? sourceBands[i] : 0.0;
      return raw.clamp(-12.0, 12.0).toDouble();
    });
    return AudioDspSettings(
      enabled: enabled ?? this.enabled,
      presetId: presetId ?? this.presetId,
      bandsDb: List<double>.unmodifiable(cleanBands),
      bassPunch: (bassPunch ?? this.bassPunch).clamp(0.0, 1.0),
      vocalClarity: (vocalClarity ?? this.vocalClarity).clamp(0.0, 1.0),
      soundstage: (soundstage ?? this.soundstage).clamp(0.0, 1.0),
      preampDb: (preampDb ?? this.preampDb).clamp(-6.0, 6.0),
      subsonicFilter: subsonicFilter ?? this.subsonicFilter,
    );
  }

  AudioDspSettings copyWithBand(int index, double value) {
    final nextBands = List<double>.generate(
      bandCount,
      (i) => i < bandsDb.length ? bandsDb[i] : 0.0,
    );
    if (index >= 0 && index < bandCount) {
      nextBands[index] = value.clamp(-12.0, 12.0);
    }
    return copyWith(
      enabled: true,
      presetId: 'custom',
      bandsDb: nextBands,
    );
  }

  static const AudioDspSettings flat = AudioDspSettings(
    enabled: false,
    presetId: 'flat',
    bandsDb: [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
    bassPunch: 0.0,
    vocalClarity: 0.0,
    soundstage: 0.0,
    preampDb: 0.0,
    subsonicFilter: true,
  );

  static const AudioDspSettings studioPunch = AudioDspSettings(
    enabled: true,
    presetId: 'signature',
    bandsDb: [1.8, 3.2, 1.8, -1.0, 1.0, 1.2, 1.8, 1.6, 1.8, 1.4],
    bassPunch: 0.48,
    vocalClarity: 0.58,
    soundstage: 0.42,
    preampDb: 0.4,
    subsonicFilter: true,
  );

  static const AudioDspSettings clearBass = AudioDspSettings(
    enabled: true,
    presetId: 'deep_sub',
    bandsDb: [3.8, 4.8, 1.5, -1.2, 1.0, 1.2, 2.0, 1.4, 1.6, 1.2],
    bassPunch: 0.68,
    vocalClarity: 0.65,
    soundstage: 0.38,
    preampDb: 0.4,
    subsonicFilter: true,
  );

  static const AudioDspSettings phoneSpeaker = AudioDspSettings(
    enabled: true,
    presetId: 'speaker',
    bandsDb: [0.0, 2.8, 3.2, -1.0, 1.2, 1.8, 2.4, 2.2, 2.0, 1.4],
    bassPunch: 0.72,
    vocalClarity: 0.70,
    soundstage: 0.48,
    preampDb: 0.8,
    subsonicFilter: true,
  );

  static const AudioDspSettings dolbyStage = AudioDspSettings(
    enabled: true,
    presetId: 'spatial',
    bandsDb: [1.5, 3.0, 1.8, -1.0, 0.9, 1.3, 2.1, 2.0, 2.4, 2.0],
    bassPunch: 0.44,
    vocalClarity: 0.72,
    soundstage: 0.82,
    preampDb: 0.4,
    subsonicFilter: true,
  );

  static const AudioDspSettings vocalStudio = AudioDspSettings(
    enabled: true,
    presetId: 'vocal',
    bandsDb: [0.6, 1.8, 1.4, -1.0, 1.4, 2.0, 2.8, 2.4, 1.6, 1.0],
    bassPunch: 0.25,
    vocalClarity: 0.85,
    soundstage: 0.32,
    preampDb: 0.4,
    subsonicFilter: true,
  );

  static const List<AudioDspPreset> presets = [
    AudioDspPreset(
      id: 'flat',
      label: 'Off',
      subtitle: 'Unprocessed original audio',
      settings: flat,
    ),
    AudioDspPreset(
      id: 'signature',
      label: 'Signature',
      subtitle: 'Tight sub-bass, clear center vocals',
      settings: studioPunch,
    ),
    AudioDspPreset(
      id: 'deep_sub',
      label: 'Deep Sub',
      subtitle: 'Focused sub-64 Hz weight, clean mids',
      settings: clearBass,
    ),
    AudioDspPreset(
      id: 'speaker',
      label: 'Speaker',
      subtitle: 'Harmonic bass and clarity for phone speakers',
      settings: phoneSpeaker,
    ),
    AudioDspPreset(
      id: 'spatial',
      label: 'Spatial',
      subtitle: 'Wide stereo field with anchored vocals',
      settings: dolbyStage,
    ),
    AudioDspPreset(
      id: 'vocal',
      label: 'Vocal',
      subtitle: 'Forward voice presence, gentle low warmth',
      settings: vocalStudio,
    ),
  ];
}

class AudioDspPreset {
  final String id;
  final String label;
  final String subtitle;
  final AudioDspSettings settings;

  const AudioDspPreset({
    required this.id,
    required this.label,
    required this.subtitle,
    required this.settings,
  });
}

class BeatSyncSettings {
  static const String modeVocal = 'vocal';
  static const String modeMelody = 'melody';
  static const String modeBeat = 'beat';

  static String normalizeSyncMode(String? raw) {
    if (raw == modeVocal) return modeVocal;
    if (raw == modeMelody) return modeMelody;
    return modeBeat;
  }

  final bool hapticEnabled;
  final bool flashlightEnabled;
  final double hapticIntensity;
  final double flashlightIntensity;
  final int syncDelayMs;
  final String syncMode;

  const BeatSyncSettings({
    this.hapticEnabled = false,
    this.flashlightEnabled = false,
    this.hapticIntensity = 0.75,
    this.flashlightIntensity = 0.80,
    this.syncDelayMs = 0,
    this.syncMode = modeMelody,
  });

  bool get isActive => hapticEnabled || flashlightEnabled;
  bool get isVocalMode => syncMode == modeVocal;
  bool get isMelodyMode => syncMode != modeBeat;

  static const BeatSyncSettings off = BeatSyncSettings();

  BeatSyncSettings copyWith({
    bool? hapticEnabled,
    bool? flashlightEnabled,
    double? hapticIntensity,
    double? flashlightIntensity,
    int? syncDelayMs,
    String? syncMode,
  }) {
    final normalizedMode = normalizeSyncMode(syncMode ?? this.syncMode);
    return BeatSyncSettings(
      hapticEnabled: hapticEnabled ?? this.hapticEnabled,
      flashlightEnabled: flashlightEnabled ?? this.flashlightEnabled,
      hapticIntensity:
          (hapticIntensity ?? this.hapticIntensity).clamp(0.15, 1.0).toDouble(),
      flashlightIntensity: (flashlightIntensity ?? this.flashlightIntensity)
          .clamp(0.15, 1.0)
          .toDouble(),
      syncDelayMs: (syncDelayMs ?? this.syncDelayMs).clamp(-200, 200),
      syncMode: normalizedMode,
    );
  }
}

class BeatSyncCapabilities {
  final bool hasVibrator;
  final bool hasAmplitudeControl;
  final bool hasFlashlight;
  final bool hasVariableTorch;

  const BeatSyncCapabilities({
    this.hasVibrator = true,
    this.hasAmplitudeControl = true,
    this.hasFlashlight = true,
    this.hasVariableTorch = false,
  });

  factory BeatSyncCapabilities.fromMap(Map<dynamic, dynamic>? raw) {
    if (raw == null) return const BeatSyncCapabilities();
    return BeatSyncCapabilities(
      hasVibrator: raw['hasVibrator'] == true,
      hasAmplitudeControl: raw['hasAmplitudeControl'] == true,
      hasFlashlight: raw['hasFlashlight'] == true,
      hasVariableTorch: raw['hasVariableTorch'] == true,
    );
  }
}

class BytexAudioPlaybackService {
  static final BytexAudioPlaybackService instance =
      BytexAudioPlaybackService._internal();

  BytexAudioPlaybackService._internal() {
    _initChannels();
  }

  static const MethodChannel _methodChannel =
      MethodChannel('com.bytex.cloudex/audio_player');
  static const EventChannel _eventChannel =
      EventChannel('com.bytex.cloudex/audio_events');

  // Fallback player for non-Android platforms
  final AudioPlayer _fallbackPlayer = AudioPlayer();
  final LyricsService _lyricsService = LyricsService();

  CloudFile? _currentTrack;
  List<CloudFile> _playlist = [];
  int _currentIndex = -1;
  String? _lastToken;
  String? _lastCompletedTrackId;
  DateTime? _lastCompletionAt;
  DateTime? _trackSwitchGraceUntil;
  Timer? _deferredUiSwitchTimer;
  String? _autoMixTriggeredForTrackId;
  String? _prewarmedNextForTrackId;
  bool _isAdvancing = false;

  bool _isPlaying = false;
  bool _isBuffering = false;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;

  SongLyrics? _currentLyrics;
  List<WorldwideTrack> _worldwideQueue = const [];
  int _worldwideIndex = -1;
  final Set<String> _backgroundRecoveredIds = <String>{};
  int _activeLyricIndex = -1;
  String _lastPublishedLyric = '';

  static const String _dspPrefsPrefix = 'bytex_dsp_v3_';
  AudioDspSettings _dspSettings = AudioDspSettings.flat;
  Timer? _dspSaveTimer;

  static const String _beatSyncPrefsPrefix = 'bytex_beat_sync_v1_';
  BeatSyncSettings _beatSyncSettings = BeatSyncSettings.off;
  BeatSyncCapabilities _beatSyncCapabilities = const BeatSyncCapabilities();
  Timer? _beatSyncSaveTimer;

  // Stream Controllers
  final StreamController<Duration> _positionController =
      StreamController<Duration>.broadcast();
  final StreamController<Duration> _durationController =
      StreamController<Duration>.broadcast();
  final StreamController<bool> _stateController =
      StreamController<bool>.broadcast();
  final StreamController<CloudFile?> _trackController =
      StreamController<CloudFile?>.broadcast();
  final StreamController<int> _lyricIndexController =
      StreamController<int>.broadcast();
  final StreamController<SongLyrics?> _lyricsController =
      StreamController<SongLyrics?>.broadcast();
  final StreamController<String?> _errorController =
      StreamController<String?>.broadcast();
  final StreamController<AudioDspSettings> _dspController =
      StreamController<AudioDspSettings>.broadcast();
  final StreamController<BeatSyncSettings> _beatSyncController =
      StreamController<BeatSyncSettings>.broadcast();

  // Public Getters
  CloudFile? get currentTrack => _currentTrack;
  List<CloudFile> get playlist => List.unmodifiable(_playlist);
  WorldwideTrack? get currentWorldwideTrack =>
      (_worldwideIndex >= 0 && _worldwideIndex < _worldwideQueue.length)
          ? _worldwideQueue[_worldwideIndex]
          : null;
  int get currentIndex => _currentIndex;
  bool get isPlaying => _isPlaying;
  bool get isBuffering => _isBuffering;
  Duration get position => _position;
  Duration get duration => _duration;
  bool get hasNextTrack =>
      (_worldwideQueue.length > 1 && _worldwideIndex >= 0) ||
      _playlist.length > 1;
  bool get hasPreviousTrack => hasNextTrack || _position.inSeconds > 3;
  SongLyrics? get currentLyrics => _currentLyrics;
  int get activeLyricIndex => _activeLyricIndex;
  List<WorldwideTrack> get worldwideQueue => _worldwideQueue;
  AudioDspSettings get dspSettings => _dspSettings;
  BeatSyncSettings get beatSyncSettings => _beatSyncSettings;
  BeatSyncCapabilities get beatSyncCapabilities => _beatSyncCapabilities;
  bool get isDspSupported => _isNativeSupported;

  Stream<Duration> get onPositionChanged => _positionController.stream;
  Stream<Duration> get onDurationChanged => _durationController.stream;
  Stream<bool> get onPlayerStateChanged => _stateController.stream;
  Stream<CloudFile?> get onTrackChanged => _trackController.stream;
  Stream<int> get onActiveLyricChanged => _lyricIndexController.stream;
  Stream<SongLyrics?> get onLyricsChanged => _lyricsController.stream;
  Stream<String?> get onPlaybackError => _errorController.stream;
  Stream<AudioDspSettings> get onDspChanged => _dspController.stream;
  Stream<BeatSyncSettings> get onBeatSyncChanged => _beatSyncController.stream;

  final bool _isNativeSupported =
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);
  StreamSubscription? _eventSubscription;

  void _initChannels() {
    _loadAndSyncDsp();
    _loadAndSyncBeatSync();
    if (_isNativeSupported) {
      _loadBeatSyncCapabilities();
      _eventSubscription = _eventChannel.receiveBroadcastStream().listen(
        _handleNativeEvent,
        onError: (err) {
          // Native channel error, continue
        },
      );
      // Query current state on startup
      _restoreNativePlaybackState();
    } else {
      _initFallbackPlayer();
    }
  }

  void _initFallbackPlayer() {
    _fallbackPlayer.onPositionChanged.listen((pos) {
      _position = pos;
      _positionController.add(pos);
      _updateLyricPosition(pos);
    });
    _fallbackPlayer.onDurationChanged.listen((dur) {
      _duration = dur;
      _durationController.add(dur);
    });
    _fallbackPlayer.onPlayerStateChanged.listen((state) {
      _isPlaying = state == PlayerState.playing;
      _stateController.add(_isPlaying);
    });
    _fallbackPlayer.onPlayerComplete.listen((_) {
      skipNext();
    });
  }

  Future<void> _restoreNativePlaybackState() async {
    try {
      final state = await _methodChannel
          .invokeMapMethod<String, dynamic>('getPlaybackState');
      if (state != null) {
        _isPlaying = state['isPlaying'] as bool? ?? false;
        final posMs = (state['positionMs'] as num?)?.toInt() ?? 0;
        final durMs = (state['durationMs'] as num?)?.toInt() ?? 0;
        _position = Duration(milliseconds: posMs);
        _duration = Duration(milliseconds: durMs);

        _stateController.add(_isPlaying);
        _positionController.add(_position);
        _durationController.add(_duration);
      }
    } catch (_) {}
  }

  void _handleNativeEvent(dynamic raw) {
    if (raw is! Map) return;
    final event = raw['event'] as String?;

    switch (event) {
      case 'stateChange':
        _isPlaying = raw['isPlaying'] as bool? ?? false;
        _isBuffering = raw['isBuffering'] as bool? ?? false;
        _stateController.add(_isPlaying);
        if (raw['isCompleted'] == true) {
          final currentId = _currentTrack?.id;
          final now = DateTime.now();
          final inSwitchGrace = _trackSwitchGraceUntil != null &&
              now.isBefore(_trackSwitchGraceUntil!);
          final isDuplicate = _isAdvancing ||
              inSwitchGrace ||
              (currentId != null &&
                  currentId == _lastCompletedTrackId &&
                  _lastCompletionAt != null &&
                  now.difference(_lastCompletionAt!).inMilliseconds < 3500);
          if (!isDuplicate) {
            _lastCompletedTrackId = currentId;
            _lastCompletionAt = now;
            unawaited(skipNext(token: _lastToken));
          }
        }
        break;

      case 'position':
        final posMs = (raw['positionMs'] as num?)?.toInt() ?? 0;
        final durMs = (raw['durationMs'] as num?)?.toInt() ?? 0;
        final nowPos = DateTime.now();
        final inSwitchGrace = _trackSwitchGraceUntil != null &&
            nowPos.isBefore(_trackSwitchGraceUntil!);
        // Ignore stale end-of-song positions emitted by the outgoing crossfade deck
        // while the incoming deck is still preparing.
        if (inSwitchGrace && durMs > 0 && (durMs - posMs) <= 10000) {
          break;
        }
        _position = Duration(milliseconds: posMs);
        _duration = Duration(milliseconds: durMs);

        _positionController.add(_position);
        _durationController.add(_duration);
        _updateLyricPosition(_position);

        // Seamless Gapless Auto-Mix:
        // 1) At 15s remaining, warm the next track's URL in cache so it's 0ms ready
        // 2) At 6.0s remaining, start overlapping 5.5s equal-power DJ crossfade!
        if (_isPlaying &&
            !_isAdvancing &&
            !inSwitchGrace &&
            hasNextTrack &&
            durMs > 16000 &&
            posMs >= 8000) {
          final remainingMs = durMs - posMs;
          final curId = _currentTrack?.id;
          if (curId != null &&
              remainingMs <= 20000 &&
              remainingMs > 10800 &&
              _prewarmedNextForTrackId != curId &&
              _worldwideQueue.length > 1 &&
              _worldwideIndex >= 0) {
            _prewarmedNextForTrackId = curId;
            unawaited(
              WorldwideMusicService.instance.prefetchUpcomingTracks(
                _worldwideQueue,
                _worldwideIndex,
                lookahead: 2,
              ),
            );
          }
          if (curId != null &&
              remainingMs <= 10500 &&
              remainingMs > 800 &&
              _autoMixTriggeredForTrackId != curId) {
            _autoMixTriggeredForTrackId = curId;
            unawaited(
              skipNext(
                token: _lastToken,
                crossfadeDurationMs: 8500,
                deferUiSwitch: true,
              ),
            );
          }
        }
        break;

      case 'action':
        final action = raw['action'] as String?;
        if (action == 'next') {
          unawaited(skipNext(token: _lastToken));
        } else if (action == 'previous') {
          unawaited(skipPrevious(token: _lastToken));
        } else if (action == 'play') {
          resume();
        } else if (action == 'pause') {
          pause();
        }
        break;

      case 'trackChanged':
        final mediaId = raw['id'] as String?;
        if (mediaId != null && _playlist.isNotEmpty) {
          final idx = _playlist.indexWhere((f) => f.id == mediaId);
          if (idx >= 0 && idx != _currentIndex) {
            _currentIndex = idx;
            _currentTrack = _playlist[idx];
            _trackController.add(_currentTrack);
            _loadLyricsForTrack(_currentTrack!);
          }
        }
        break;

      case 'error':
        final msg = raw['message'] as String? ?? 'Audio playback error';
        _isPlaying = false;
        _isBuffering = false;
        _stateController.add(false);
        if (_worldwideQueue.isNotEmpty &&
            _worldwideIndex >= 0 &&
            _worldwideIndex < _worldwideQueue.length) {
          final active = _worldwideQueue[_worldwideIndex];
          if (_currentTrack?.id == active.id &&
              active.catalogType == 'song' &&
              _backgroundRecoveredIds.add(active.id)) {
            unawaited(_recoverBackgroundWorldwideTrack(active, msg));
            break;
          }
        }
        _errorController.add(msg);
        break;
    }
  }

  void _updateLyricPosition(Duration pos) {
    if (_currentLyrics == null || !_currentLyrics!.isSynchronized) return;

    final newIndex = _currentLyrics!.getActiveLineIndex(pos);
    if (newIndex != _activeLyricIndex) {
      _activeLyricIndex = newIndex;
      _lyricIndexController.add(newIndex);

      // Publish live lyric to Media notification & Xiaomi HyperOS lockscreen
      if (newIndex >= 0 && newIndex < _currentLyrics!.lines.length) {
        final lineText = _currentLyrics!.lines[newIndex].text.trim();
        if (lineText.isNotEmpty && lineText != _lastPublishedLyric) {
          _lastPublishedLyric = lineText;
          _publishNotificationLyric(lineText);
        }
      }
    }
  }

  Future<void> _publishNotificationLyric(String lyricText) async {
    if (!_isNativeSupported) return;
    try {
      await _methodChannel.invokeMethod('setLyricsSnippet', {
        'lyricText': lyricText,
      });
    } catch (_) {}
  }

  /// Opens the system notification settings page for HyperOS Super Island and floating alerts
  Future<void> openNotificationSettings() async {
    if (!_isNativeSupported) return;
    try {
      await _methodChannel.invokeMethod('openNotificationSettings');
    } catch (_) {}
  }

  /// Opens the specific notification channel settings where Floating and Lock Screen switches live
  Future<void> openChannelSettings() async {
    if (!_isNativeSupported) return;
    try {
      await _methodChannel.invokeMethod('openChannelSettings');
    } catch (_) {}
  }

  /// Checks if device is Xiaomi and whether HyperOS Focus Notification is granted
  Future<Map<String, dynamic>> getHyperOsStatus() async {
    if (!_isNativeSupported) return {};
    try {
      final res = await _methodChannel
          .invokeMapMethod<String, dynamic>('getHyperOsStatus');
      return res ?? {};
    } catch (_) {
      return {};
    }
  }

  /// Explicitly prompts for POST_NOTIFICATIONS runtime permission
  Future<void> requestNotificationPermission() async {
    if (!_isNativeSupported) return;
    try {
      await _methodChannel.invokeMethod('requestNotificationPermission');
    } catch (_) {}
  }

  /// Play track with full playlist context and custom song profile
  Future<void> playTrack({
    required CloudFile track,
    required List<CloudFile> playlist,
    String? token,
    int crossfadeDurationMs = 0,
    bool deferUiSwitch = false,
  }) async {
    _deferredUiSwitchTimer?.cancel();
    _deferredUiSwitchTimer = null;
    _autoMixTriggeredForTrackId = null;
    _prewarmedNextForTrackId = null;
    _trackSwitchGraceUntil = DateTime.now().add(
      Duration(
        milliseconds:
            crossfadeDurationMs > 0 ? crossfadeDurationMs + 3000 : 4000,
      ),
    );
    final shouldDeferUi = deferUiSwitch && crossfadeDurationMs >= 4000;
    if (!shouldDeferUi) {
      _position = Duration.zero;
      _duration = Duration.zero;
      _positionController.add(Duration.zero);
      _durationController.add(Duration.zero);
    }
    if (token != null && token.isNotEmpty) {
      _lastToken = token;
    }
    // A local library track must not inherit a stale Discover queue. Otherwise
    // the controls can point at a different source than the visible song.
    _worldwideQueue = const [];
    _worldwideIndex = -1;
    _playlist = List.from(playlist);
    _currentIndex = _playlist.indexWhere((f) => f.id == track.id);
    if (_currentIndex < 0) {
      _playlist.insert(0, track);
      _currentIndex = 0;
    }
    _lastCompletedTrackId = null;
    if (!shouldDeferUi) {
      _currentTrack = track;
      _trackController.add(_currentTrack);
    } else {
      _deferredUiSwitchTimer = Timer(
        Duration(milliseconds: (crossfadeDurationMs * 0.52).round()),
        () {
          _currentTrack = track;
          _position = Duration.zero;
          _duration = Duration.zero;
          _positionController.add(Duration.zero);
          _durationController.add(Duration.zero);
          _trackController.add(_currentTrack);
          unawaited(_loadLyricsForTrack(track));
        },
      );
    }

    // If this track is a single-file .btxm package, unpack it first so audio,
    // cover art, video canvas, lyrics, and metadata are restored automatically.
    BtxmUnpacked? btxmUnpacked;
    if (track.isBtxmPackage) {
      btxmUnpacked = await BtxmPackageService.instance.ensureUnpacked(
        track,
        token: token,
      );
      if (btxmUnpacked == null) {
        const errText = 'Failed to open .btxm audio package.';
        _errorController.add(errText);
        throw Exception(errText);
      }
    }

    // Load lyrics immediately when switching now (deferred mix loads at midpoint)
    if (!shouldDeferUi) {
      await _loadLyricsForTrack(track);
    }

    // Resolve song profile (custom title, artist, album, cover art)
    final profile =
        await SongProfileService().getProfile(track.id, fallbackFile: track);

    // Web playback for .btxm package directly from unpacked audio bytes
    if (btxmUnpacked != null && kIsWeb) {
      final bytes = btxmUnpacked.audioBytes;
      if (bytes == null || bytes.isEmpty) {
        const errText = 'No audio data found in .btxm file.';
        _errorController.add(errText);
        throw Exception(errText);
      }
      await _fallbackPlayer.play(BytesSource(bytes));
      return;
    }

    // Resolve direct streaming URL or cached local file
    String directUrl = '';
    if (btxmUnpacked?.audioPath != null &&
        btxmUnpacked!.audioPath!.isNotEmpty) {
      directUrl = btxmUnpacked.audioPath!;
    } else {
      final cached = await MediaCacheService()
          .getCachedFile(track.downloadUrl, expectedSize: track.size);
      if (cached != null && await cached.exists()) {
        directUrl = cached.path;
      } else {
        try {
          directUrl = await HfService.getDirectMediaUrl(
            track.downloadUrl,
            token: token ?? '',
          );
        } catch (e) {
          const errText =
              'Unable to connect to audio server. Please check your internet connection.';
          _errorController.add(errText);
          throw Exception(errText);
        }
      }
    }

    if (directUrl.isEmpty) {
      const errText = 'Failed to resolve audio streaming URL.';
      _errorController.add(errText);
      throw Exception(errText);
    }

    if (_isNativeSupported) {
      String? resolvedArtwork = profile.coverUrl;
      if (!kIsWeb &&
          profile.coverPath != null &&
          profile.coverPath!.isNotEmpty) {
        try {
          if (File(profile.coverPath!).existsSync()) {
            resolvedArtwork = profile.coverPath;
          }
        } catch (_) {}
      }
      try {
        await _methodChannel.invokeMethod('play', {
          'url': directUrl,
          'id': track.id,
          'title': profile.title,
          'artist': profile.artist,
          'album': profile.album,
          'artworkUrl': resolvedArtwork,
          'positionMs': 0,
          'crossfade': crossfadeDurationMs > 0,
          if (crossfadeDurationMs > 0)
            'crossfadeDurationMs': crossfadeDurationMs,
          if (token != null && token.isNotEmpty)
            'artworkHeaders': {'Authorization': 'Bearer ${token.trim()}'},
          if (token != null &&
              token.isNotEmpty &&
              !directUrl.contains('amazonaws.com') &&
              !directUrl.contains('cloudfront.net'))
            'headers': {'Authorization': 'Bearer ${token.trim()}'},
        });
      } catch (e) {
        // Fallback if native service invocation errors
        await _fallbackPlayer.play(UrlSource(directUrl));
      }
    } else {
      await _fallbackPlayer.play(UrlSource(directUrl));
    }
  }

  /// Plays any direct remote audio stream (e.g. Worldwide Music Studio tracks)
  /// through the full native ExoPlayer + DSP + HyperIsland pipeline.
  Future<void> playDirectStream({
    required String id,
    required String streamUrl,
    required String title,
    required String artist,
    String album = 'Worldwide',
    String? artworkUrl,
    int durationSec = 0,
    Map<String, String> headers = const {},
    List<WorldwideTrack>? worldwideQueue,
    int crossfadeDurationMs = 0,
    bool deferUiSwitch = false,
    int startPositionMs = 0,
  }) async {
    if (streamUrl.isEmpty) return;
    _deferredUiSwitchTimer?.cancel();
    _deferredUiSwitchTimer = null;
    _autoMixTriggeredForTrackId = null;
    _prewarmedNextForTrackId = null;
    _trackSwitchGraceUntil = DateTime.now().add(
      Duration(
        milliseconds:
            crossfadeDurationMs > 0 ? crossfadeDurationMs + 3000 : 4000,
      ),
    );
    final shouldDeferUi = deferUiSwitch && crossfadeDurationMs >= 4000;
    if (!shouldDeferUi) {
      _position = Duration.zero;
      _duration = Duration.zero;
      _positionController.add(Duration.zero);
      _durationController.add(Duration.zero);
    }
    final virtualFile = CloudFile(
      id: id,
      filename: '$title.mp3',
      path: 'worldwide/$id.mp3',
      size: 0,
      mimeType: 'audio/mpeg',
      extension: 'mp3',
      downloadUrl: streamUrl,
      thumbnailUrl: artworkUrl,
      createdAt: DateTime.now(),
      modifiedAt: DateTime.now(),
      duration: durationSec > 0 ? durationSec : null,
    );
    if (!shouldDeferUi) {
      _currentTrack = virtualFile;
    }
    _playlist = [virtualFile];
    _currentIndex = 0;

    // Immediately cache & persist SongProfile so NowPlayingSheet, Artist Name,
    // and the Aurora backdrop ALWAYS have the exact title, artist, album & cover.
    final directProfile = SongProfile(
      fileId: id,
      title: title,
      artist: artist.trim().isNotEmpty ? artist.trim() : 'Unknown Artist',
      album: album.trim().isNotEmpty ? album.trim() : 'Single',
      coverUrl: (artworkUrl != null && artworkUrl.isNotEmpty)
          ? artworkUrl
          : null,
      updatedAt: DateTime.now(),
    );
    await SongProfileService().saveProfile(directProfile);

    if (worldwideQueue != null && worldwideQueue.isNotEmpty) {
      final playable = worldwideQueue
          .where((t) => t.catalogType == 'song' || t.catalogType == 'radio')
          .toList();
      if (playable.isNotEmpty) {
        _worldwideQueue = List.unmodifiable(playable);
        _worldwideIndex = _worldwideQueue.indexWhere((track) => track.id == id);
        if (_worldwideIndex < 0) _worldwideIndex = 0;
      } else {
        _worldwideQueue = const [];
        _worldwideIndex = -1;
      }
    } else if (_worldwideQueue.isNotEmpty) {
      final existingIdx = _worldwideQueue.indexWhere((t) => t.id == id);
      if (existingIdx >= 0) {
        _worldwideIndex = existingIdx;
      } else {
        _worldwideQueue = const [];
        _worldwideIndex = -1;
      }
    } else {
      _worldwideQueue = const [];
      _worldwideIndex = -1;
    }
    if (!shouldDeferUi) {
      _trackController.add(_currentTrack);
      unawaited(_loadLyricsForTrack(virtualFile));
    } else {
      _deferredUiSwitchTimer = Timer(
        Duration(milliseconds: (crossfadeDurationMs * 0.52).round()),
        () {
          _currentTrack = virtualFile;
          _position = Duration.zero;
          _duration = Duration.zero;
          _positionController.add(Duration.zero);
          _durationController.add(Duration.zero);
          _trackController.add(_currentTrack);
          unawaited(_loadLyricsForTrack(virtualFile));
        },
      );
    }

    if (_isNativeSupported) {
      try {
        await _methodChannel.invokeMethod('play', {
          'url': streamUrl,
          'id': id,
          'title': title,
          'artist': artist,
          'album': album,
          'artworkUrl': artworkUrl,
          'positionMs': startPositionMs,
          'crossfade': crossfadeDurationMs > 0,
          if (crossfadeDurationMs > 0)
            'crossfadeDurationMs': crossfadeDurationMs,
          if (headers.isNotEmpty) 'headers': headers,
        });
      } catch (_) {
        await _fallbackPlayer.play(UrlSource(streamUrl));
      }
    } else {
      await _fallbackPlayer.play(UrlSource(streamUrl));
    }
  }

  /// Update live metadata for current active track (e.g. after editing profile)
  Future<void> updateTrackMetadata({
    required String title,
    required String artist,
    String? album,
    String? artworkUrl,
  }) async {
    if (!_isNativeSupported) return;
    try {
      await _methodChannel.invokeMethod('updateMetadata', {
        'title': title,
        'artist': artist,
        'album': album ?? 'Unknown Album',
        'artworkUrl': artworkUrl,
      });
    } catch (_) {}
  }

  /// Opens Xiaomi HyperOS Focus Notification permissions specifically
  Future<void> openHyperOsPermissionSettings() async {
    if (!_isNativeSupported) return;
    try {
      await _methodChannel.invokeMethod('openHyperOsPermissionSettings');
    } catch (_) {}
  }

  Future<void> _loadLyricsForTrack(CloudFile track) async {
    _currentLyrics = await _lyricsService.getLyrics(track);
    _activeLyricIndex = -1;
    _lastPublishedLyric = '';
    _lyricIndexController.add(-1);
    _lyricsController.add(_currentLyrics);
    if (_currentLyrics == null || !_currentLyrics!.hasLyrics) {
      unawaited(_publishNotificationLyric(''));
    } else {
      _updateLyricPosition(_position);
    }
  }

  /// Refresh lyrics after editing or synchronizing
  Future<void> refreshLyrics() async {
    if (_currentTrack != null) {
      await _loadLyricsForTrack(_currentTrack!);
    }
  }

  void setExternalLyrics(SongLyrics? lyrics, {String? forTrackId}) {
    final targetId = forTrackId ?? lyrics?.fileId;
    if (targetId != null && _currentTrack?.id == targetId) {
      _currentLyrics = lyrics;
      _activeLyricIndex = -1;
      _lastPublishedLyric = '';
      _lyricIndexController.add(-1);
      _lyricsController.add(_currentLyrics);
      if (_currentLyrics != null) {
        _updateLyricPosition(_position);
      }
    }
  }

  /// Resolves and plays any WorldwideTrack directly (e.g. from Artist discography
  /// opened inside NowPlayingSheet) while keeping queue, lyrics & artwork in sync.
  Future<bool> playWorldwideTrack(
    WorldwideTrack track, {
    List<WorldwideTrack>? queue,
  }) async {
    _backgroundRecoveredIds.remove(track.id);
    final resolved =
        await WorldwideMusicService.instance.resolveFullSongStream(track);
    if (resolved == null || resolved.streamUrl.isEmpty) return false;
    await playDirectStream(
      id: track.id,
      streamUrl: resolved.streamUrl,
      title: track.title,
      artist: track.artist,
      album: track.album,
      artworkUrl: track.artworkUrl,
      durationSec: track.durationSec,
      headers: resolved.headers,
      worldwideQueue: queue ?? _worldwideQueue,
      crossfadeDurationMs: _isPlaying ? 2400 : 0,
    );
    if (track.catalogType == 'song') {
      unawaited(WorldwideMusicService.instance.fetchLyrics(track).then((lyrics) {
        setExternalLyrics(lyrics, forTrackId: track.id);
      }));
    }
    return true;
  }

  Future<void> _recoverBackgroundWorldwideTrack(
    WorldwideTrack track,
    String originalError,
  ) async {
    final failedUrl = _currentTrack?.downloadUrl ?? '';
    try {
      WorldwideMusicService.instance.invalidateStreamCache(track.id);
      final fresh = await WorldwideMusicService.instance
          .resolveFullSongStream(track, skipCache: true);
      if (fresh != null &&
          fresh.streamUrl.isNotEmpty &&
          fresh.streamUrl != failedUrl &&
          _currentTrack?.id == track.id) {
        await playDirectStream(
          id: track.id,
          streamUrl: fresh.streamUrl,
          title: track.title,
          artist: track.artist,
          album: track.album,
          artworkUrl: track.artworkUrl,
          durationSec: track.durationSec,
          headers: fresh.headers,
        );
        return;
      }
    } catch (_) {}
    _errorController.add(originalError);
  }

  Future<void> pause() async {
    if (_isNativeSupported) {
      try {
        await _methodChannel.invokeMethod('pause');
      } catch (_) {
        await _fallbackPlayer.pause();
      }
    } else {
      await _fallbackPlayer.pause();
    }
    _isPlaying = false;
    _stateController.add(false);
  }

  Future<void> resume() async {
    if (_isNativeSupported) {
      try {
        await _methodChannel.invokeMethod('resume');
      } catch (_) {
        await _fallbackPlayer.resume();
      }
    } else {
      await _fallbackPlayer.resume();
    }
    _isPlaying = true;
    _stateController.add(true);
  }

  Future<void> seek(Duration target) async {
    if (_isNativeSupported) {
      try {
        await _methodChannel.invokeMethod('seek', {
          'positionMs': target.inMilliseconds,
        });
      } catch (_) {
        await _fallbackPlayer.seek(target);
      }
    } else {
      await _fallbackPlayer.seek(target);
    }
    _position = target;
    _positionController.add(target);
    _updateLyricPosition(target);
  }

  Future<void> stop() async {
    _deferredUiSwitchTimer?.cancel();
    _deferredUiSwitchTimer = null;
    if (_isNativeSupported) {
      try {
        await _methodChannel.invokeMethod('stop');
      } catch (_) {
        await _fallbackPlayer.stop();
      }
    } else {
      await _fallbackPlayer.stop();
    }
    _isPlaying = false;
    _stateController.add(false);
  }

  /// Stops playback and clears the active track so the floating mini music
  /// capsule on the Home screen closes cleanly when swiped away.
  Future<void> dismissMiniPlayer() async {
    await stop();
    _currentTrack = null;
    _trackController.add(null);
    _stateController.add(false);
  }

  Future<void> skipNext({
    String? token,
    int crossfadeDurationMs = 2400,
    bool deferUiSwitch = false,
  }) async {
    if (_worldwideQueue.length > 1 && _worldwideIndex >= 0 && !_isAdvancing) {
      await _skipWorldwide(
        1,
        crossfadeDurationMs: crossfadeDurationMs,
        deferUiSwitch: deferUiSwitch,
      );
      return;
    }
    if (_playlist.isEmpty || _isAdvancing) return;
    _isAdvancing = true;
    try {
      final effectiveToken =
          (token != null && token.isNotEmpty) ? token : _lastToken;
      final currentIdx = _currentTrack != null
          ? _playlist.indexWhere((f) => f.id == _currentTrack!.id)
          : _currentIndex;
      final baseIdx = currentIdx >= 0 ? currentIdx : _currentIndex;
      final nextIdx = (baseIdx + 1) % _playlist.length;
      await playTrack(
        track: _playlist[nextIdx],
        playlist: _playlist,
        token: effectiveToken,
        crossfadeDurationMs: _isPlaying ? crossfadeDurationMs : 0,
        deferUiSwitch: deferUiSwitch,
      );
    } finally {
      _isAdvancing = false;
    }
  }

  Future<void> skipPrevious({String? token}) async {
    if (_worldwideQueue.length > 1 && _worldwideIndex >= 0 && !_isAdvancing) {
      if (_position.inSeconds > 3) {
        await seek(Duration.zero);
        return;
      }
      await _skipWorldwide(-1);
      return;
    }
    if (_playlist.isEmpty || _isAdvancing) return;
    if (_position.inSeconds > 3) {
      await seek(Duration.zero);
      return;
    }
    _isAdvancing = true;
    try {
      final effectiveToken =
          (token != null && token.isNotEmpty) ? token : _lastToken;
      final currentIdx = _currentTrack != null
          ? _playlist.indexWhere((f) => f.id == _currentTrack!.id)
          : _currentIndex;
      final baseIdx = currentIdx >= 0 ? currentIdx : _currentIndex;
      final prevIdx = baseIdx > 0 ? baseIdx - 1 : _playlist.length - 1;
      await playTrack(
        track: _playlist[prevIdx],
        playlist: _playlist,
        token: effectiveToken,
      );
    } finally {
      _isAdvancing = false;
    }
  }

  Future<void> _skipWorldwide(
    int direction, {
    int crossfadeDurationMs = 2400,
    bool deferUiSwitch = false,
  }) async {
    if (_worldwideQueue.isEmpty || _worldwideIndex < 0 || _isAdvancing) return;
    _isAdvancing = true;
    try {
      final queueSnapshot = List<WorldwideTrack>.from(_worldwideQueue);
      final total = queueSnapshot.length;
      for (int step = 1; step <= total; step++) {
        final nextIndex =
            (_worldwideIndex + (direction * step) + total * step) % total;
        final track = queueSnapshot[nextIndex];
        if (track.catalogType != 'song' && track.catalogType != 'radio') {
          continue;
        }
        var resolved =
            await WorldwideMusicService.instance.resolveFullSongStream(track);
        if (resolved == null || resolved.streamUrl.isEmpty) {
          // Retry the exact next track once bypassing cache before skipping it,
          // so sequential playlist order is strictly preserved.
          WorldwideMusicService.instance.invalidateStreamCache(track.id);
          resolved = await WorldwideMusicService.instance
              .resolveFullSongStream(track, skipCache: true);
        }
        if (resolved == null || resolved.streamUrl.isEmpty) continue;
        _worldwideIndex = nextIndex;
        await playDirectStream(
          id: track.id,
          streamUrl: resolved.streamUrl,
          title: track.title,
          artist: track.artist,
          album: track.album,
          artworkUrl: track.artworkUrl,
          durationSec: track.durationSec,
          headers: resolved.headers,
          worldwideQueue: queueSnapshot,
          crossfadeDurationMs: _isPlaying ? crossfadeDurationMs : 0,
          deferUiSwitch: deferUiSwitch,
        );
        _backgroundRecoveredIds.remove(track.id);
        unawaited(
          WorldwideMusicService.instance.prefetchUpcomingTracks(
            queueSnapshot,
            nextIndex,
            lookahead: 2,
          ),
        );
        if (track.catalogType == 'song') {
          unawaited(
              WorldwideMusicService.instance.fetchLyrics(track).then((lyrics) {
            setExternalLyrics(lyrics, forTrackId: track.id);
          }));
        }
        return;
      }
    } finally {
      _isAdvancing = false;
    }
  }

  Future<void> _loadAndSyncDsp() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final AudioDspSettings loaded;
      if (prefs.containsKey('${_dspPrefsPrefix}enabled')) {
        final rawBands = prefs.getString('${_dspPrefsPrefix}bands') ?? '';
        final parsedBands =
            List<double>.filled(AudioDspSettings.bandCount, 0.0);
        if (rawBands.isNotEmpty) {
          final parts = rawBands.split(',');
          for (int i = 0; i < parts.length && i < parsedBands.length; i++) {
            parsedBands[i] =
                (double.tryParse(parts[i].trim()) ?? 0.0).clamp(-12.0, 12.0);
          }
        }
        loaded = AudioDspSettings(
          enabled: prefs.getBool('${_dspPrefsPrefix}enabled') ?? false,
          presetId: prefs.getString('${_dspPrefsPrefix}preset') ?? 'flat',
          bandsDb: List<double>.unmodifiable(parsedBands),
          bassPunch: (prefs.getDouble('${_dspPrefsPrefix}bassPunch') ?? 0.0)
              .clamp(0.0, 1.0),
          vocalClarity:
              (prefs.getDouble('${_dspPrefsPrefix}vocalClarity') ?? 0.0)
                  .clamp(0.0, 1.0),
          soundstage: (prefs.getDouble('${_dspPrefsPrefix}soundstage') ?? 0.0)
              .clamp(0.0, 1.0),
          preampDb: (prefs.getDouble('${_dspPrefsPrefix}preampDb') ?? 0.0)
              .clamp(-6.0, 6.0),
          subsonicFilter:
              prefs.getBool('${_dspPrefsPrefix}subsonicFilter') ?? true,
        );
      } else if (prefs.getBool('bytex_dsp_v2_enabled') == true) {
        loaded = AudioDspSettings.studioPunch;
        unawaited(_persistDsp(loaded));
      } else {
        loaded = AudioDspSettings.flat;
      }
      _dspSettings = loaded;
      if (!_dspController.isClosed) {
        _dspController.add(loaded);
      }
      await _pushDspToNative(loaded);
    } catch (_) {}
  }

  Future<void> setDspSettings(
    AudioDspSettings next, {
    bool persistNow = false,
  }) async {
    final normalized = next.copyWith();
    _dspSettings = normalized;
    if (!_dspController.isClosed) {
      _dspController.add(normalized);
    }
    await _pushDspToNative(normalized);

    _dspSaveTimer?.cancel();
    if (persistNow) {
      await _persistDsp(normalized);
    } else {
      _dspSaveTimer = Timer(const Duration(milliseconds: 160), () {
        _persistDsp(normalized);
      });
    }
  }

  Future<void> _pushDspToNative(AudioDspSettings s) async {
    if (!_isNativeSupported) return;
    try {
      await _methodChannel.invokeMethod('setAudioDsp', {
        'enabled': s.enabled,
        'bandsDb': s.bandsDb,
        'bassPunch': s.bassPunch,
        'subHarmonics': s.bassPunch,
        'vocalClarity': s.vocalClarity,
        'soundstage': s.soundstage,
        'preampDb': s.preampDb,
        'subsonicFilter': s.subsonicFilter,
      });
    } catch (_) {}
  }

  Future<void> _persistDsp(AudioDspSettings s) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('${_dspPrefsPrefix}enabled', s.enabled);
      await prefs.setString('${_dspPrefsPrefix}preset', s.presetId);
      await prefs.setString(
        '${_dspPrefsPrefix}bands',
        s.bandsDb.map((e) => e.toStringAsFixed(2)).join(','),
      );
      await prefs.setDouble('${_dspPrefsPrefix}bassPunch', s.bassPunch);
      await prefs.setDouble('${_dspPrefsPrefix}vocalClarity', s.vocalClarity);
      await prefs.setDouble('${_dspPrefsPrefix}soundstage', s.soundstage);
      await prefs.setDouble('${_dspPrefsPrefix}preampDb', s.preampDb);
      await prefs.setBool(
        '${_dspPrefsPrefix}subsonicFilter',
        s.subsonicFilter,
      );
    } catch (_) {}
  }

  Future<void> _loadAndSyncBeatSync() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final loaded = BeatSyncSettings(
        hapticEnabled: prefs.getBool('${_beatSyncPrefsPrefix}haptic') ?? false,
        flashlightEnabled:
            prefs.getBool('${_beatSyncPrefsPrefix}flashlight') ?? false,
        hapticIntensity:
            (prefs.getDouble('${_beatSyncPrefsPrefix}hapticIntensity') ?? 0.75)
                .clamp(0.15, 1.0),
        flashlightIntensity:
            (prefs.getDouble('${_beatSyncPrefsPrefix}flashlightIntensity') ??
                    0.80)
                .clamp(0.15, 1.0),
        syncDelayMs:
            (prefs.getInt('${_beatSyncPrefsPrefix}v2_syncOffsetMs') ?? 0)
                .clamp(-200, 200),
        syncMode: BeatSyncSettings.normalizeSyncMode(
          prefs.getString('${_beatSyncPrefsPrefix}syncMode'),
        ),
      );
      _beatSyncSettings = loaded;
      if (!_beatSyncController.isClosed) {
        _beatSyncController.add(loaded);
      }
      await _pushBeatSyncToNative(loaded);
    } catch (_) {}
  }

  Future<void> _loadBeatSyncCapabilities() async {
    if (!_isNativeSupported) return;
    try {
      final res = await _methodChannel
          .invokeMapMethod<String, dynamic>('getBeatSyncCapabilities');
      _beatSyncCapabilities = BeatSyncCapabilities.fromMap(res);
    } catch (_) {}
  }

  Future<void> setBeatSyncSettings(
    BeatSyncSettings next, {
    bool persistNow = false,
  }) async {
    final normalized = next.copyWith();
    _beatSyncSettings = normalized;
    if (!_beatSyncController.isClosed) {
      _beatSyncController.add(normalized);
    }
    await _pushBeatSyncToNative(normalized);

    _beatSyncSaveTimer?.cancel();
    if (persistNow) {
      await _persistBeatSync(normalized);
    } else {
      _beatSyncSaveTimer = Timer(const Duration(milliseconds: 160), () {
        _persistBeatSync(normalized);
      });
    }
  }

  Future<void> _pushBeatSyncToNative(BeatSyncSettings s) async {
    if (!_isNativeSupported) return;
    try {
      await _methodChannel.invokeMethod('setBeatSync', {
        'hapticEnabled': s.hapticEnabled,
        'flashlightEnabled': s.flashlightEnabled,
        'hapticIntensity': s.hapticIntensity,
        'flashlightIntensity': s.flashlightIntensity,
        'syncDelayMs': s.syncDelayMs,
        'syncMode': s.syncMode,
      });
    } catch (_) {}
  }

  Future<void> _persistBeatSync(BeatSyncSettings s) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('${_beatSyncPrefsPrefix}haptic', s.hapticEnabled);
      await prefs.setBool(
        '${_beatSyncPrefsPrefix}flashlight',
        s.flashlightEnabled,
      );
      await prefs.setDouble(
        '${_beatSyncPrefsPrefix}hapticIntensity',
        s.hapticIntensity,
      );
      await prefs.setDouble(
        '${_beatSyncPrefsPrefix}flashlightIntensity',
        s.flashlightIntensity,
      );
      await prefs.setInt(
          '${_beatSyncPrefsPrefix}v2_syncOffsetMs', s.syncDelayMs);
      await prefs.setString('${_beatSyncPrefsPrefix}syncMode', s.syncMode);
    } catch (_) {}
  }

  void dispose() {
    _dspSaveTimer?.cancel();
    _beatSyncSaveTimer?.cancel();
    _eventSubscription?.cancel();
    _fallbackPlayer.dispose();
    _positionController.close();
    _durationController.close();
    _stateController.close();
    _trackController.close();
    _lyricIndexController.close();
    _errorController.close();
    _dspController.close();
    _beatSyncController.close();
  }
}
