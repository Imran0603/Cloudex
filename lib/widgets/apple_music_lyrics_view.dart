import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter, lerpDouble;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/scheduler.dart';
import '../models/cloud_file.dart';
import '../models/lyric_model.dart';
import '../services/bytex_audio_playback_service.dart';
import '../services/device_performance_service.dart';
import '../services/lyrics_service.dart';
import '../services/lyric_romanizer.dart';
import '../services/lyrics_style_service.dart';
import '../models/lyric_fx_model.dart';
import '../services/lyric_fx_service.dart';
import 'lyrics_settings_dialog.dart';

/// Apple Music-Inspired Synchronized Lyrics View
///
/// Features:
/// - Minimalist immersive dark design with subtle blurred backdrop
/// - Continuous horizontal inline text layout that preserves natural sentence wrapping
/// - Smooth progressive karaoke-style word highlighting with left-to-right ShaderMask
/// - Stable font geometry (uniform font size, weight, and line height) to prevent text shifts
/// - Smooth vertical auto-centering on active lyric line (0.5 alignment)
/// - Interactive line-tap seeking
/// - User-scroll awareness with a return-to-current lyric pill
class AppleMusicLyricsView extends StatefulWidget {
  final CloudFile file;
  final Duration currentPosition;
  final Duration totalDuration;
  final Function(Duration) onSeek;
  final VoidCallback? onOpenSettings;
  final ValueChanged<bool>? onUserScrollChange;

  const AppleMusicLyricsView({
    super.key,
    required this.file,
    required this.currentPosition,
    required this.totalDuration,
    required this.onSeek,
    this.onOpenSettings,
    this.onUserScrollChange,
  });

  @override
  State<AppleMusicLyricsView> createState() => _AppleMusicLyricsViewState();
}

class _AppleMusicLyricsViewState extends State<AppleMusicLyricsView>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  final ScrollController _scrollController = ScrollController();
  final LyricsService _lyricsService = LyricsService();

  SongLyrics? _lyrics;
  bool _isLoading = true;
  int _lastActiveIndex = -1;
  bool _lastIntroDotsVisible = false;
  bool _lastInterludeDotsVisible = false;
  bool _lastLineFinishedWaiting = false;
  bool _isPlaying = false;
  StreamSubscription<SongLyrics?>? _externalLyricsSub;
  StreamSubscription<bool>? _playerStateSub;

  // Staggered Apple Music cascade wave controller (active line rises first,
  // followed sequentially by inactive lines below)
  late final AnimationController _cascadeCtrl;

  // Manual scroll detection & programmatic scroll guard
  bool _isUserScrolling = false;
  bool _isProgrammaticScroll = false;
  int _programmaticScrollToken = 0;
  double _dragAccumulatedDelta = 0.0;
  Timer? _resumeScrollLockTimer;

  // Smooth 60fps frame ticker & granular position notifier (rebuilds only active word/dots)
  late final Ticker _ticker;
  final ValueNotifier<Duration> _livePosNotifier =
      ValueNotifier<Duration>(Duration.zero);
  DateTime _lastPositionTickTime = DateTime.now();
  Duration _anchorPos = Duration.zero;
  bool _showRomanized = false;

  final Map<int, GlobalKey> _lineKeys = {};
  final GlobalKey _viewportKey = GlobalKey();
  final GlobalKey _contentKey = GlobalKey();

  /// Returns:
  /// - `0` if the active lyric line is currently visible on screen (hide pill)
  /// - `-1` if the active lyric line is scrolled ABOVE the visible viewport (Up arrow)
  /// - `1` if the active lyric line is scrolled BELOW the visible viewport (Down arrow)
  int _activeLineOffscreenDirection(int activeIndex) {
    if (activeIndex < 0 || !_scrollController.hasClients) return 0;
    final vpCtx = _viewportKey.currentContext;
    final vpBox = vpCtx?.findRenderObject() as RenderBox?;
    if (vpBox == null || !vpBox.hasSize) return 0;
    final vpTop = vpBox.localToGlobal(Offset.zero).dy;
    final vpHeight = vpBox.size.height;

    final lineCtx = _lineKeys[activeIndex]?.currentContext;
    final lineBox = lineCtx?.findRenderObject() as RenderBox?;
    if (lineBox != null && lineBox.hasSize) {
      final lineTop = lineBox.localToGlobal(Offset.zero).dy;
      final lineBottom = lineTop + lineBox.size.height;
      final visibleTop = vpTop + 14;
      final visibleBottom = vpTop + vpHeight - 52;
      if (lineBottom < visibleTop) return -1;
      if (lineTop > visibleBottom) return 1;
      return 0;
    }
    return 0;
  }

  GlobalKey _getKeyForIndex(int index) {
    return _lineKeys.putIfAbsent(index, () => GlobalKey());
  }

  Duration _computeEffectivePosition() {
    final pb = BytexAudioPlaybackService.instance;
    if (pb.currentTrack != null && pb.currentTrack!.id != widget.file.id) {
      return Duration.zero;
    }
    if (!pb.isPlaying) {
      return _anchorPos;
    }
    final elapsedMs = DateTime.now()
        .difference(_lastPositionTickTime)
        .inMilliseconds
        .clamp(0, 95);
    return _anchorPos + Duration(milliseconds: elapsedMs);
  }

  bool _isIntroDotsVisible(List<LyricLine> lines, Duration pos, bool showDots) {
    if (!_isPlaying || !showDots || lines.isEmpty) return false;
    if (lines.first.timestamp < const Duration(milliseconds: 11000)) {
      return false;
    }
    return (lines.first.timestamp - pos).inMilliseconds > 0;
  }

  Duration _estimateLineEnd(LyricLine line) {
    if (line.hasWordTimestamps && line.words.isNotEmpty) {
      return line.words.last.endTimestamp ??
          (line.words.last.timestamp + const Duration(milliseconds: 600));
    }
    final cleanLen =
        line.text.replaceAll(RegExp(r'[\s\u00A0]+'), ' ').trim().length;
    final estMs = (cleanLen * 95 + 1400).clamp(2200, 6200);
    return line.timestamp + Duration(milliseconds: estMs);
  }

  /// True when the active line has already finished being sung and there is a
  /// noticeable gap before the next line starts (or the song is in its outro),
  /// so the finished line smoothly un-bolds while waiting for the next lyric's turn.
  bool _isActiveLineFinishedWaiting(
    List<LyricLine> lines,
    int index,
    Duration pos,
  ) {
    if (index < 0 || index >= lines.length) return false;
    final lineEnd = _estimateLineEnd(lines[index]);
    if (index < lines.length - 1) {
      final nextStart = lines[index + 1].timestamp;
      final gap = nextStart - lineEnd;
      return gap >= const Duration(milliseconds: 2600) &&
          pos >= lineEnd + const Duration(milliseconds: 450) &&
          pos < nextStart;
    }
    // Last line of the song: un-bold cleanly once singing finishes into the outro
    return pos >= lineEnd + const Duration(milliseconds: 900);
  }

  ({bool visible, int remainingMs}) _computeInterludeDots(
    List<LyricLine> lines,
    int index,
    Duration pos,
    bool showDots,
  ) {
    if (!_isPlaying || !showDots || index < 0 || index >= lines.length - 1) {
      return (visible: false, remainingMs: 0);
    }
    final line = lines[index];
    final nextLine = lines[index + 1];
    final lineEnd = _estimateLineEnd(line);
    final gap = nextLine.timestamp - lineEnd;
    final remMs = (nextLine.timestamp - pos).inMilliseconds;
    final visible = gap >= const Duration(milliseconds: 11000) &&
        pos >= lineEnd + const Duration(milliseconds: 350) &&
        remMs > 0;
    return (visible: visible, remainingMs: remMs);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _cascadeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 620),
      value: 1.0,
    );
    final pb = BytexAudioPlaybackService.instance;
    _isPlaying = pb.isPlaying;
    _anchorPos = (pb.currentTrack?.id == widget.file.id)
        ? widget.currentPosition
        : Duration.zero;
    _livePosNotifier.value = _anchorPos;
    _lastPositionTickTime = DateTime.now();
    _lyricsService.addListener(_onLyricsServiceChanged);
    _playerStateSub = pb.onPlayerStateChanged.listen((playing) {
      if (!mounted || _isPlaying == playing) return;
      setState(() => _isPlaying = playing);
    });
    _externalLyricsSub =
        BytexAudioPlaybackService.instance.onLyricsChanged.listen((lyrics) {
      if (!mounted) return;
      if (BytexAudioPlaybackService.instance.currentTrack?.id ==
              widget.file.id &&
          lyrics != null &&
          lyrics.hasLyrics) {
        final livePos = BytexAudioPlaybackService.instance.position;
        setState(() {
          _lyrics = lyrics;
          _isLoading = false;
          _isUserScrolling = false;
          _lastActiveIndex = -1;
          _anchorPos = livePos;
          _livePosNotifier.value = livePos;
          _lastPositionTickTime = DateTime.now();
          _lineKeys.clear();
        });
        _scheduleInitialScrollSnap();
      }
    });
    _ticker = createTicker(_onTick);
    _ticker.start();
    _loadLyrics();
  }

  void _onTick(Duration _) {
    if (!mounted || _lyrics == null || !_lyrics!.isSynced) return;
    final pb = BytexAudioPlaybackService.instance;
    if (!pb.isPlaying || pb.currentTrack?.id != widget.file.id) return;

    final pos = _computeEffectivePosition();
    _livePosNotifier.value = pos;

    final lines = _lyrics!.lines;
    if (lines.isEmpty) return;

    final activeIdx = _lyrics!.getActiveLineIndex(pos);
    final showDots = LyricsStyleService().showInstrumentalDots;
    final introVis = _isIntroDotsVisible(lines, pos, showDots);
    final interludeVis =
        _computeInterludeDots(lines, activeIdx, pos, showDots).visible;
    final finishedWaiting = _isActiveLineFinishedWaiting(lines, activeIdx, pos);

    if (activeIdx != _lastActiveIndex ||
        introVis != _lastIntroDotsVisible ||
        interludeVis != _lastInterludeDotsVisible ||
        finishedWaiting != _lastLineFinishedWaiting) {
      final movedForward = _lastActiveIndex >= 0 && activeIdx > _lastActiveIndex;
      final indexChanged = activeIdx != _lastActiveIndex;
      _lastActiveIndex = activeIdx;
      _lastIntroDotsVisible = introVis;
      _lastInterludeDotsVisible = interludeVis;
      _lastLineFinishedWaiting = finishedWaiting;

      if (movedForward && !_isUserScrolling) {
        _cascadeCtrl.forward(from: 0.0);
      }
      setState(() {});
      if (indexChanged && !_isUserScrolling) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !_isUserScrolling) {
            _scrollToLine(activeIdx, instant: false);
          }
        });
      }
    }
  }

  void _scheduleInitialScrollSnap() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _lyrics == null || !_lyrics!.isSynced) return;
      final pos = _computeEffectivePosition();
      final idx = _lyrics!.getActiveLineIndex(pos);
      _lastActiveIndex = idx;
      _scrollToLine(idx, instant: true);
      // Settle pass after text layout / AnimatedSize finishes
      Future.delayed(const Duration(milliseconds: 90), () {
        if (!mounted || _isUserScrolling || _lyrics == null) return;
        final settledIdx =
            _lyrics!.getActiveLineIndex(_computeEffectivePosition());
        _scrollToLine(settledIdx, instant: true);
      });
    });
  }

  void _onLyricsServiceChanged() {
    if (!mounted) return;
    _lastActiveIndex = -1;
    _loadLyrics();
  }

  @override
  void didUpdateWidget(covariant AppleMusicLyricsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.file.id != widget.file.id) {
      _loadLyrics();
    } else if (oldWidget.currentPosition != widget.currentPosition) {
      // Guard: during end-of-song / DJ Auto-Mix transition, native ExoPlayer can emit
      // position ~= 0 for 1-2 frames BEFORE onTrackChanged mounts the next track.
      // Never jump the outgoing song's last lyric back to the top!
      final nearEndBeforeDrop = widget.totalDuration.inSeconds > 15 &&
          oldWidget.currentPosition >=
              widget.totalDuration - const Duration(seconds: 12);
      final droppedToZeroWhilePlaying = nearEndBeforeDrop &&
          widget.currentPosition.inMilliseconds <= 1500 &&
          _isPlaying;
      if (droppedToZeroWhilePlaying) {
        return;
      }

      final diffMs = (oldWidget.currentPosition - widget.currentPosition)
          .inMilliseconds
          .abs();
      _anchorPos = widget.currentPosition;
      _lastPositionTickTime = DateTime.now();
      _livePosNotifier.value = _anchorPos;

      // Explicit seek (> 1.5s) or restart: release scroll lock and snap immediately
      if (diffMs > 1500) {
        _isUserScrolling = false;
        _resumeScrollLockTimer?.cancel();
        _syncActiveStateAndScroll(force: true, instant: false);
      } else {
        _syncActiveStateAndScroll(force: false, instant: false);
      }
    }
  }

  void _syncActiveStateAndScroll({required bool force, required bool instant}) {
    if (_lyrics == null || _lyrics!.lines.isEmpty || !_lyrics!.isSynced) return;
    final pos = _computeEffectivePosition();
    final activeIdx = _lyrics!.getActiveLineIndex(pos);
    final showDots = LyricsStyleService().showInstrumentalDots;
    final introVis = _isIntroDotsVisible(_lyrics!.lines, pos, showDots);
    final interludeVis =
        _computeInterludeDots(_lyrics!.lines, activeIdx, pos, showDots).visible;

    final changed = activeIdx != _lastActiveIndex ||
        introVis != _lastIntroDotsVisible ||
        interludeVis != _lastInterludeDotsVisible;
    if (!changed && !force) return;

    final movedForward = _lastActiveIndex >= 0 && activeIdx > _lastActiveIndex;
    _lastActiveIndex = activeIdx;
    _lastIntroDotsVisible = introVis;
    _lastInterludeDotsVisible = interludeVis;

    if (movedForward && !_isUserScrolling) {
      _cascadeCtrl.forward(from: 0.0);
    }
    if (changed) {
      setState(() {});
    }
    if (!_isUserScrolling && _scrollController.hasClients) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_isUserScrolling) {
          _scrollToLine(activeIdx, instant: instant);
        }
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      final livePos = BytexAudioPlaybackService.instance.position;
      setState(() {
        _isUserScrolling = false;
        _resumeScrollLockTimer?.cancel();
        _anchorPos = livePos;
        _livePosNotifier.value = livePos;
        _lastPositionTickTime = DateTime.now();
      });
      _scheduleInitialScrollSnap();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _lyricsService.removeListener(_onLyricsServiceChanged);
    _externalLyricsSub?.cancel();
    _playerStateSub?.cancel();
    _cascadeCtrl.dispose();
    _ticker.dispose();
    _livePosNotifier.dispose();
    _resumeScrollLockTimer?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  LyricFxDocument? _fxDoc;

  Future<void> _loadLyrics() async {
    setState(() => _isLoading = true);
    SongLyrics? lyrics;
    final pb = BytexAudioPlaybackService.instance;
    if (pb.currentTrack?.id == widget.file.id &&
        pb.currentLyrics != null &&
        pb.currentLyrics!.hasLyrics) {
      lyrics = pb.currentLyrics;
    }
    lyrics ??= await _lyricsService.getLyrics(widget.file);
    final fx = await LyricFxService().getDocument(widget.file);
    if (mounted) {
      final livePos = (pb.currentTrack?.id == widget.file.id)
          ? pb.position
          : Duration.zero;
      setState(() {
        _lyrics = lyrics;
        _fxDoc = fx;
        _isLoading = false;
        _isUserScrolling = false;
        _lastActiveIndex = -1;
        _lastIntroDotsVisible = false;
        _lastInterludeDotsVisible = false;
        _anchorPos = livePos;
        _livePosNotifier.value = livePos;
        _lastPositionTickTime = DateTime.now();
        _lineKeys.clear();
      });
      _scheduleInitialScrollSnap();
    }
  }

  /// Deterministically anchors the active lyric at the top with exactly 1 inactive
  /// line visible above it. Uses exact RenderBox coordinates inside the mounted Column
  /// so it never misses offscreen lines or jumps to the bottom.
  void _scrollToLine(int activeIndex, {bool instant = false}) {
    if (!_scrollController.hasClients || _lyrics == null) return;
    final lines = _lyrics!.lines;
    if (lines.isEmpty) return;

    final maxExtent = _scrollController.position.maxScrollExtent;
    double targetOffset = 0.0;

    if (activeIndex <= 0) {
      targetOffset = 0.0;
    } else {
      final clampedIdx = activeIndex.clamp(0, lines.length - 1);
      final contentBox =
          _contentKey.currentContext?.findRenderObject() as RenderBox?;
      // Anchor relative to the ACTIVE line itself, leaving ~48px above it so
      // AT MOST 1 visual line of the previous stanza peeks out (never 2-3 lines),
      // with its upper half softly submerged into the top fade mask.
      final activeBox =
          _lineKeys[clampedIdx]?.currentContext?.findRenderObject() as RenderBox?;

      if (contentBox != null &&
          contentBox.hasSize &&
          activeBox != null &&
          activeBox.hasSize) {
        final activeLocalOffset =
            activeBox.localToGlobal(Offset.zero, ancestor: contentBox);
        targetOffset = (activeLocalOffset.dy - 48.0).clamp(0.0, maxExtent);
      } else {
        targetOffset = 0.0;
      }
    }

    if ((_scrollController.offset - targetOffset).abs() < 1.5) return;

    final token = ++_programmaticScrollToken;
    _isProgrammaticScroll = true;

    if (instant) {
      _scrollController.jumpTo(targetOffset);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _programmaticScrollToken == token) {
          _isProgrammaticScroll = false;
        }
      });
    } else {
      _scrollController
          .animateTo(
        targetOffset,
        duration: const Duration(milliseconds: 520),
        curve: const Cubic(0.22, 1.0, 0.36, 1.0),
      )
          .whenComplete(() {
        if (mounted && _programmaticScrollToken == token) {
          _isProgrammaticScroll = false;
        }
      });
    }
  }

  void _onUserScrolled({required bool hideControls}) {
    if (!_isUserScrolling) {
      setState(() => _isUserScrolling = true);
    }
    widget.onUserScrollChange?.call(hideControls);
    _resumeScrollLockTimer?.cancel();
    // After 4.5 seconds of no user interaction, gracefully resume lock and active line
    // without popping the bottom player controls back up.
    _resumeScrollLockTimer = Timer(const Duration(milliseconds: 4500), () {
      if (mounted && _isUserScrolling) {
        setState(() => _isUserScrolling = false);
        _scrollToLine(_lastActiveIndex, instant: false);
      }
    });
  }

  void _returnToActiveLyric() {
    setState(() => _isUserScrolling = false);
    _resumeScrollLockTimer?.cancel();
    widget.onUserScrollChange?.call(false);
    _scrollToLine(_lastActiveIndex, instant: false);
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Center(
        child: CupertinoActivityIndicator(color: Colors.white, radius: 16),
      );
    }

    if (_lyrics == null || _lyrics!.lines.isEmpty) {
      return _buildEmptyLyricsState();
    }

    final lines = _lyrics!.lines;
    final isSynced = _lyrics!.isSynced;
    final currentPos = _livePosNotifier.value;
    final activeIndex =
        isSynced ? _lyrics!.getActiveLineIndex(currentPos) : -1;

    final styleService = LyricsStyleService();

    return AnimatedBuilder(
      animation: styleService,
      builder: (context, _) {
        final baseFontSize = styleService.fontSize;
        const highlightColor = Colors.white;
        final showSmallerBacking = styleService.autoSmallerBackingVocals;
        final showDots = isSynced && styleService.showInstrumentalDots;

        final showIntroDots = _isIntroDotsVisible(lines, currentPos, showDots);
        final interludeInfo = isSynced
            ? _computeInterludeDots(lines, activeIndex, currentPos, showDots)
            : (visible: false, remainingMs: 0);

        return LayoutBuilder(
          builder: (context, constraints) {
            final viewportHeight = constraints.maxHeight;
            final bottomPad = (viewportHeight * 0.68).clamp(260.0, 580.0);

            return Stack(
              key: _viewportKey,
              children: [
                ShaderMask(
                  shaderCallback: (rect) {
                    final h = rect.height > 120 ? rect.height : 500.0;
                    // Pixel-exact top fade: top half of the 1 peek-through previous line
                    // softly sinks into transparent blur, bottom half stays readable,
                    // and the active lyric at y=48px is 100% crisp.
                    final t0 = (10.0 / h).clamp(0.01, 0.06);
                    final tMid = (28.0 / h).clamp(0.03, 0.12);
                    final tFull = (48.0 / h).clamp(0.06, 0.18);
                    final bStart = ((h - 82.0) / h).clamp(0.74, 0.88);
                    final bEnd = ((h - 22.0) / h).clamp(0.88, 0.955);
                    return LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: const [
                        Colors.transparent,
                        Colors.transparent,
                        Color(0x88FFFFFF),
                        Colors.white,
                        Colors.white,
                        Colors.transparent,
                        Colors.transparent,
                      ],
                      stops: [0.0, t0, tMid, tFull, bStart, bEnd, 1.0],
                    ).createShader(rect);
                  },
                  blendMode: BlendMode.dstIn,
                  child: Padding(
                    // Inset child by 3dp from ShaderMask edges so Impeller/Skia fractional-DPR
                    // dstIn raster boundaries can NEVER leak a 1px bottom lyric line artifact.
                    padding: const EdgeInsets.only(top: 2, bottom: 3),
                    child: ClipRect(
                      child: NotificationListener<ScrollNotification>(
                    onNotification: (notification) {
                      if (_isProgrammaticScroll) return false;
                      if (notification is ScrollStartNotification &&
                          notification.dragDetails != null) {
                        _dragAccumulatedDelta = 0.0;
                      } else if (notification is ScrollUpdateNotification &&
                          notification.dragDetails != null &&
                          notification.scrollDelta != null) {
                        _dragAccumulatedDelta += notification.scrollDelta!;
                        if (_dragAccumulatedDelta >= 14.0) {
                          _dragAccumulatedDelta = 0.0;
                          // User scrolled forward through lyrics -> hide bottom player
                          _onUserScrolled(hideControls: true);
                        } else if (_dragAccumulatedDelta <= -14.0) {
                          _dragAccumulatedDelta = 0.0;
                          // User scrolled back upward -> reveal bottom player smoothly
                          _onUserScrolled(hideControls: false);
                        }
                      } else if (notification is UserScrollNotification) {
                        if (notification.direction == ScrollDirection.idle) {
                          _dragAccumulatedDelta = 0.0;
                        }
                      }
                      return false;
                    },
                    child: SingleChildScrollView(
                      clipBehavior: Clip.hardEdge,
                    controller: _scrollController,
                    physics: const BouncingScrollPhysics(
                      parent: AlwaysScrollableScrollPhysics(),
                    ),
                    padding: EdgeInsets.fromLTRB(26, 18, 26, bottomPad),
                    child: Column(
                      key: _contentKey,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (!isSynced)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 14),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                'Unsynced lyrics',
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.72),
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        // Intro (...) instrumental break ONLY when >= 11s before line 0
                        ValueListenableBuilder<Duration>(
                          valueListenable: _livePosNotifier,
                          builder: (context, pos, _) {
                            final remMs = lines.isNotEmpty
                                ? (lines.first.timestamp - pos).inMilliseconds
                                : 0;
                            final vis =
                                _isIntroDotsVisible(lines, pos, showDots);
                            return _InstrumentalDotsWidget(
                              visible: vis,
                              dotColor: highlightColor,
                              remainingMs: remMs,
                              bottomPadding: 14,
                            );
                          },
                        ),
                        ...List.generate(lines.length, (index) {
                          final line = lines[index];
                          final rawCleanLineText = line.text
                              .replaceAll(RegExp(r'[\s\u00A0]+'), ' ')
                              .trim();
                          if (rawCleanLineText.isEmpty) {
                            return const SizedBox.shrink();
                          }

                          final cleanLineText = _showRomanized
                              ? LyricRomanizer.romanize(rawCleanLineText)
                              : rawCleanLineText;
                          final displayLine =
                              _showRomanized && line.hasWordTimestamps
                                  ? line.copyWith(
                                      text: cleanLineText,
                                      words: line.words
                                          .map((w) => w.copyWith(
                                              text: LyricRomanizer.romanize(
                                                  w.text)))
                                          .toList(),
                                    )
                                  : line;

                          final isCurrent = isSynced && index == activeIndex;
                          final isPast = isSynced && index < activeIndex;
                          final isBacking = showSmallerBacking &&
                              ((cleanLineText.startsWith('(') &&
                                      cleanLineText.endsWith(')')) ||
                                  (cleanLineText.startsWith('[') &&
                                      cleanLineText.endsWith(']')));
                          final effectiveFontSize =
                              isBacking ? baseFontSize * 0.72 : baseFontSize;

                          final showInterludeHere =
                              isCurrent && interludeInfo.visible;
                          final finishedWaitingHere = isCurrent &&
                              _isActiveLineFinishedWaiting(
                                  lines, index, currentPos);

                          // Never bold any line during (...) intro/interlude or after a finished line waits for a delayed next turn
                          final bool isHighlighted = isCurrent &&
                              !showIntroDots &&
                              !showInterludeHere &&
                              !finishedWaitingHere;

                          LyricFxKeyframe? lineKeyframe;
                          if (_fxDoc != null && _fxDoc!.keyframes.isNotEmpty) {
                            final matched = _fxDoc!.keyframes
                                .where((k) => k.lineIndex == index);
                            if (matched.isNotEmpty) {
                              lineKeyframe = matched.first;
                            }
                          }

                          Alignment lineAlign = Alignment.centerLeft;
                          if (lineKeyframe != null) {
                            if (lineKeyframe.position == 'center') {
                              lineAlign = Alignment.center;
                            } else if (lineKeyframe.position == 'right') {
                              lineAlign = Alignment.centerRight;
                            }
                          }

                          // Apply blur only on synced inactive lines near viewport to keep scrolling 60fps+
                          final applyBlur = isSynced &&
                              !isHighlighted &&
                              (activeIndex < 0 ||
                                  (index - activeIndex).abs() <= 14 ||
                                  _isUserScrolling);

                          Widget lineContent;
                          if (isHighlighted && displayLine.hasWordTimestamps) {
                            lineContent = ValueListenableBuilder<Duration>(
                              valueListenable: _livePosNotifier,
                              builder: (context, livePos, _) {
                                return _buildCharByCharLine(
                                  displayLine,
                                  livePos,
                                  fontSize: effectiveFontSize,
                                  highlightColor: highlightColor,
                                  isBacking: isBacking,
                                  keyframe: lineKeyframe,
                                );
                              },
                            );
                          } else {
                            lineContent = _buildStandardLine(
                              cleanLineText,
                              isCurrent: isHighlighted,
                              isPast: isPast,
                              isUnsynced: !isSynced,
                              applyBlur: applyBlur,
                              fontSize: effectiveFontSize,
                              highlightColor: highlightColor,
                              isBacking: isBacking,
                            );
                          }

                          final lineColumn = Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              GestureDetector(
                                key: _getKeyForIndex(index),
                                onTap: () {
                                  if (isSynced &&
                                      line.timestamp >= Duration.zero) {
                                    _isUserScrolling = false;
                                    _resumeScrollLockTimer?.cancel();
                                    widget.onSeek(line.timestamp);
                                    widget.onUserScrollChange?.call(false);
                                  }
                                },
                                child: Container(
                                  margin: EdgeInsets.symmetric(
                                      vertical: isBacking ? 8 : 13),
                                  alignment: lineAlign,
                                  child: lineContent,
                                ),
                              ),
                              if (isCurrent)
                                ValueListenableBuilder<Duration>(
                                  valueListenable: _livePosNotifier,
                                  builder: (context, pos, _) {
                                    final info = _computeInterludeDots(
                                        lines, index, pos, showDots);
                                    return _InstrumentalDotsWidget(
                                      visible: info.visible,
                                      dotColor: highlightColor,
                                      remainingMs: info.remainingMs,
                                    );
                                  },
                                ),
                            ],
                          );

                          // Staggered Apple Music cascade wave: active line rises first,
                          // followed sequentially by inactive lines below climbing up one-by-one.
                          final rel = activeIndex >= 0 ? index - activeIndex : 99;
                          if (isSynced && rel >= -1 && rel <= 8) {
                            return AnimatedBuilder(
                              animation: _cascadeCtrl,
                              child: lineColumn,
                              builder: (context, child) {
                                double cascadeDy = 0.0;
                                if (!_isUserScrolling &&
                                    _cascadeCtrl.value < 1.0) {
                                  final delay = rel <= 0
                                      ? 0.0
                                      : (rel * 0.068).clamp(0.0, 0.50);
                                  const span = 0.48;
                                  final localT =
                                      ((_cascadeCtrl.value - delay) / span)
                                          .clamp(0.0, 1.0);
                                  final eased =
                                      const Cubic(0.22, 1.0, 0.36, 1.0)
                                          .transform(localT);
                                  final amplitude = rel == 0
                                      ? 14.0
                                      : (rel < 0
                                          ? 8.0
                                          : (16.0 + rel * 4.2));
                                  cascadeDy = (1.0 - eased) * amplitude;
                                }
                                return Transform.translate(
                                  offset: Offset(0, cascadeDy),
                                  child: child,
                                );
                              },
                            );
                          }
                          return lineColumn;
                        }),
                      ],
                      ),
                    ),
                  ),
                  ),
                  ),
                ),

                // Frosted-glass pill: OUTSIDE ShaderMask so it always stays 100% crisp & visible
                AnimatedBuilder(
                  animation: _scrollController,
                  builder: (context, _) {
                    final offDir = (_isUserScrolling && activeIndex >= 0)
                        ? _activeLineOffscreenDirection(activeIndex)
                        : 0;
                    final showReturnPill = offDir != 0;
                    final isAbove = offDir < 0;
                    return Positioned(
                      bottom: 22,
                      left: 0,
                      right: 0,
                      child: IgnorePointer(
                        ignoring: !showReturnPill,
                        child: AnimatedOpacity(
                          duration: const Duration(milliseconds: 240),
                          curve: Curves.easeOutCubic,
                          opacity: showReturnPill ? 1.0 : 0.0,
                          child: AnimatedSlide(
                            duration: const Duration(milliseconds: 260),
                            curve: Curves.easeOutCubic,
                            offset: showReturnPill
                                ? Offset.zero
                                : const Offset(0, 0.35),
                            child: Center(
                              child: GestureDetector(
                                onTap: _returnToActiveLyric,
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(999),
                                  child: () {
                                    final tier = DevicePerformanceService
                                        .instance.renderTier;
                                    final pill = Container(
                                      padding: const EdgeInsets.fromLTRB(
                                          9, 7, 16, 7),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF141418)
                                            .withValues(
                                                alpha: tier ==
                                                        DeviceRenderTier.lite
                                                    ? 0.90
                                                    : 0.72),
                                        borderRadius:
                                            BorderRadius.circular(999),
                                        border: Border.all(
                                          color: Colors.white
                                              .withValues(alpha: 0.24),
                                          width: 0.9,
                                        ),
                                        boxShadow: [
                                          BoxShadow(
                                            color: Colors.black
                                                .withValues(alpha: 0.42),
                                            blurRadius: 20,
                                            offset: const Offset(0, 8),
                                          ),
                                        ],
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Container(
                                            width: 24,
                                            height: 24,
                                            decoration: BoxDecoration(
                                              color: Colors.white
                                                  .withValues(alpha: 0.18),
                                              shape: BoxShape.circle,
                                            ),
                                            child: Icon(
                                              isAbove
                                                  ? CupertinoIcons.arrow_up
                                                  : CupertinoIcons.arrow_down,
                                              color: Colors.white,
                                              size: 13.5,
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          const Text(
                                            'Back to current lyrics',
                                            style: TextStyle(
                                              color: Colors.white,
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w600,
                                              letterSpacing: -0.1,
                                            ),
                                          ),
                                        ],
                                      ),
                                    );
                                    if (tier == DeviceRenderTier.lite) {
                                      return pill;
                                    }
                                    final sigma =
                                        tier == DeviceRenderTier.balanced
                                            ? 10.0
                                            : 24.0;
                                    return BackdropFilter(
                                      filter: ImageFilter.blur(
                                          sigmaX: sigma, sigmaY: sigma),
                                      child: pill,
                                    );
                                  }(),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
                // ABC Pronunciation / Romanization Toggle Pill
                if (lines.any((l) => LyricRomanizer.needsRomanization(l.text)))
                  Positioned(
                    top: 10,
                    right: 14,
                    child: GestureDetector(
                      onTap: () =>
                          setState(() => _showRomanized = !_showRomanized),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 11, vertical: 6),
                        decoration: BoxDecoration(
                          color: _showRomanized
                              ? highlightColor
                              : Colors.black.withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: Colors.white.withValues(
                                alpha: _showRomanized ? 0.45 : 0.22),
                            width: 0.8,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              CupertinoIcons.textformat_abc,
                              size: 14,
                              color: _showRomanized
                                  ? Colors.black
                                  : Colors.white,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              _showRomanized ? 'ABC On' : 'ABC',
                              style: TextStyle(
                                color: _showRomanized
                                    ? Colors.black
                                    : Colors.white,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        );
      },
    );
  }

  /// Builds active or inactive lines for Standard LRC without word timestamps.
  /// Uniform font size & left alignment so active and inactive lines stay identically positioned;
  /// inactive lines have subtle Apple Music blur while remaining legible, and active line is crisp bold white.
  Widget _buildStandardLine(
    String text, {
    required bool isCurrent,
    bool isPast = false,
    bool isUnsynced = false,
    bool applyBlur = true,
    double fontSize = 28.0,
    Color highlightColor = Colors.white,
    bool isBacking = false,
  }) {
    final effectiveSize = isBacking ? fontSize * 0.76 : fontSize;
    final Color textColor = isCurrent
        ? Colors.white
        : isUnsynced
            ? Colors.white.withValues(alpha: isBacking ? 0.68 : 0.88)
            : Colors.white.withValues(
                alpha: isPast
                    ? (isBacking ? 0.40 : 0.48)
                    : (isBacking ? 0.42 : 0.56));
    final lineWidget = AnimatedDefaultTextStyle(
      duration: const Duration(milliseconds: 260),
      curve: const Cubic(0.22, 1.0, 0.36, 1.0),
      style: TextStyle(
        color: textColor,
        fontSize: effectiveSize,
        fontWeight: isCurrent
            ? FontWeight.w800
            : (isBacking ? FontWeight.w500 : FontWeight.w600),
        letterSpacing: -0.45,
        height: 1.26,
        shadows: isCurrent
            ? [
                Shadow(
                  color: Colors.white.withValues(alpha: 0.35),
                  blurRadius: 12,
                ),
              ]
            : null,
      ),
      child: _buildStyledRichLine(
        text,
        effectiveSize: effectiveSize,
        isCurrent: isCurrent,
        isBacking: isBacking,
        isPast: isPast,
        highlightColor: highlightColor,
      ),
    );
    if (isCurrent || !applyBlur) return lineWidget;
    return ImageFiltered(
      imageFilter: ImageFilter.blur(sigmaX: 1.25, sigmaY: 1.25),
      child: lineWidget,
    );
  }

  /// Renders inline parenthetical backing/support vocals `(ooh)`, `(outside)` smaller and
  /// softer inside a lead lyric line, matching Apple Music Sing vocal hierarchy.
  Widget _buildStyledRichLine(
    String text, {
    required double effectiveSize,
    required bool isCurrent,
    required bool isBacking,
    required bool isPast,
    required Color highlightColor,
  }) {
    if (isBacking || (!text.contains('(') && !text.contains('['))) {
      return Text(text, style: const TextStyle(inherit: true));
    }
    final pattern = RegExp(r'(\([^)]+\)|\[[^\]]+\])');
    final matches = pattern.allMatches(text).toList();
    if (matches.isEmpty) {
      return Text(text, style: const TextStyle(inherit: true));
    }

    final spans = <InlineSpan>[];
    int last = 0;
    for (final m in matches) {
      if (m.start > last) {
        spans.add(TextSpan(text: text.substring(last, m.start)));
      }
      spans.add(
        TextSpan(
          text: m.group(0),
          style: TextStyle(
            fontSize: effectiveSize * 0.72,
            fontWeight: FontWeight.w600,
            fontStyle: FontStyle.italic,
            color: Colors.white.withValues(
              alpha: isCurrent ? 0.78 : (isPast ? 0.32 : 0.24),
            ),
          ),
        ),
      );
      last = m.end;
    }
    if (last < text.length) {
      spans.add(TextSpan(text: text.substring(last)));
    }
    return Text.rich(TextSpan(children: spans));
  }

  /// Builds active line with character-by-character illumination for word-synced Enhanced LRC
  /// and automatic smaller styling for inline `(backing vocal)` spans.
  Widget _buildCharByCharLine(
    LyricLine line,
    Duration position, {
    double fontSize = 24.0,
    Color highlightColor = const Color(0xFFA855F7),
    bool isBacking = false,
    LyricFxKeyframe? keyframe,
  }) {
    // Precompute which words fall inside parenthetical backing/support vocal spans `(...)`
    final wordIsBacking = List<bool>.filled(line.words.length, isBacking);
    if (!isBacking) {
      int depth = 0;
      for (int i = 0; i < line.words.length; i++) {
        final t = line.words[i].text.trim();
        if (t.startsWith('(') || t.startsWith('[')) depth++;
        if (depth > 0) wordIsBacking[i] = true;
        if (t.endsWith(')') || t.endsWith(']')) {
          depth = (depth - 1).clamp(0, 10);
        }
      }
    }

    return Wrap(
      alignment: keyframe?.position == 'center'
          ? WrapAlignment.center
          : (keyframe?.position == 'right'
              ? WrapAlignment.end
              : WrapAlignment.start),
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 6.5,
      runSpacing: 5.0,
      children: List.generate(line.words.length, (i) {
        final w = line.words[i];
        final cleanText = w.text.trim();
        if (cleanText.isEmpty) return const SizedBox.shrink();
        final isInlineBacking = !isBacking && wordIsBacking[i];
        final wordFontSize = isInlineBacking ? fontSize * 0.72 : fontSize;

        // If this word segment was ambiguous and unrecorded, display cleanly without word highlight
        if (!w.isRecorded) {
          return Text(
            cleanText,
            style: TextStyle(
              fontSize: wordFontSize,
              fontWeight: isInlineBacking ? FontWeight.w600 : FontWeight.w700,
              fontStyle: isInlineBacking ? FontStyle.italic : FontStyle.normal,
              color: Colors.white.withValues(alpha: isInlineBacking ? 0.76 : 1.0),
              letterSpacing: -0.2,
              height: 1.38,
            ),
          );
        }

        final wordStart = w.timestamp;
        final Duration wordEnd;
        if (w.endTimestamp != null && w.endTimestamp! > w.timestamp) {
          wordEnd = w.endTimestamp!;
        } else if (i + 1 < line.words.length &&
            line.words[i + 1].isRecorded &&
            line.words[i + 1].timestamp > w.timestamp) {
          wordEnd = line.words[i + 1].timestamp;
        } else {
          wordEnd = w.timestamp +
              Duration(
                  milliseconds: (cleanText.length * 80 + 250).clamp(300, 1500));
        }

        final double progress;
        if (position < wordStart) {
          progress = 0.0;
        } else if (position >= wordEnd) {
          progress = 1.0;
        } else {
          final totalMs = wordEnd.inMilliseconds - wordStart.inMilliseconds;
          progress = totalMs > 0
              ? ((position.inMilliseconds - wordStart.inMilliseconds) / totalMs)
                  .clamp(0.0, 1.0)
              : 1.0;
        }

        final wordWidget = _buildCharByCharWord(
          cleanText,
          progress,
          fontSize: wordFontSize,
          highlightColor: highlightColor,
          customCharFxs: keyframe?.charEffects,
        );
        return isInlineBacking
            ? Opacity(opacity: 0.76, child: wordWidget)
            : wordWidget;
      }),
    );
  }

  /// Word containing individual character glyphs with precise progressive blur and scale
  Widget _buildCharByCharWord(
    String wordText,
    double wordProgress, {
    double fontSize = 24.0,
    Color highlightColor = const Color(0xFFA855F7),
    List<LyricCharFx>? customCharFxs,
  }) {
    final chars = wordText.split('');
    final n = chars.length;
    if (n == 0) return const SizedBox.shrink();

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(n, (i) {
        final charProgress = ((wordProgress * n) - i).clamp(0.0, 1.0);
        final ch = chars[i];
        final charFx = customCharFxs?.where((c) => c.char == ch).firstOrNull;

        return _CharGlyphWidget(
          char: ch,
          progress: charProgress,
          fontSize: fontSize,
          highlightColor: highlightColor,
          charFx: charFx,
        );
      }),
    );
  }

  Widget _buildEmptyLyricsState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              CupertinoIcons.quote_bubble,
              color: Colors.white.withValues(alpha: 0.3),
              size: 36,
            ),
            const SizedBox(height: 12),
            const Text(
              'No synced lyrics yet',
              style: TextStyle(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Add plain text or LRC lyrics to sync with playback.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Color(0xFF71717A), fontSize: 12.5),
            ),
            const SizedBox(height: 16),
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
              minimumSize: const Size(0, 38),
              color: const Color(0xFF1C1C20),
              borderRadius: BorderRadius.circular(20),
              onPressed: () {
                LyricsSettingsDialog.show(
                  context,
                  file: widget.file,
                  songDuration: widget.totalDuration,
                  onLyricsChanged: _loadLyrics,
                );
              },
              child: const Text(
                'Add Lyrics',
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
    );
  }
}

/// Renders an individual character with iOS-grade progressive blur-fade, glow, and custom keyframe FX
class _CharGlyphWidget extends StatelessWidget {
  final String char;
  final double progress; // 0.0 (muted/blurred) -> 1.0 (bright/clear)
  final double fontSize;
  final Color highlightColor;
  final LyricCharFx? charFx;

  const _CharGlyphWidget({
    required this.char,
    required this.progress,
    this.fontSize = 24.0,
    this.highlightColor = const Color(0xFFA855F7),
    this.charFx,
  });

  @override
  Widget build(BuildContext context) {
    if (char == ' ') {
      return const SizedBox(width: 5.5);
    }
    final sigma = lerpDouble(3.0, 0.0, progress)!;
    final curvedScale = Curves.easeOutBack.transform(progress.clamp(0.0, 1.0));
    var scale = lerpDouble(0.95, 1.0, curvedScale)!;
    var opacity = lerpDouble(0.35, 1.0, progress)!.clamp(0.0, 1.0);
    Color textColor = Colors.white;
    List<Shadow> textShadows = progress > 0.6
        ? [
            Shadow(
              color: highlightColor.withValues(alpha: 0.55),
              blurRadius: 14,
            ),
            Shadow(
              color: Colors.white.withValues(alpha: 0.70),
              blurRadius: 10,
            ),
          ]
        : [];

    if (charFx != null && progress > 0.3) {
      switch (charFx!.animation) {
        case LyricFxAnimationType.pulse:
          scale *= 1.25;
          break;
        case LyricFxAnimationType.colorShift:
          if (charFx!.targetColor != null) {
            textColor = charFx!.targetColor!;
            textShadows = [
              Shadow(
                color: charFx!.targetColor!.withValues(alpha: 0.7),
                blurRadius: 18,
              ),
            ];
          }
          break;
        case LyricFxAnimationType.disappear:
          opacity = 0.0;
          break;
        case LyricFxAnimationType.shrink:
          scale *= 0.65;
          break;
        case LyricFxAnimationType.glow:
          textShadows = [
            Shadow(
              color: (charFx!.targetColor ?? highlightColor)
                  .withValues(alpha: 0.95),
              blurRadius: 24,
            ),
          ];
          break;
        case LyricFxAnimationType.bounce:
          break;
      }
    }

    Widget content = Transform.scale(
      scale: scale,
      alignment: Alignment.bottomCenter,
      child: Opacity(
        opacity: opacity,
        child: ClipRect(
          child: ImageFiltered(
            imageFilter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
            child: Text(
              char,
              style: TextStyle(
                fontSize: fontSize,
                fontWeight: FontWeight.w800,
                color: textColor,
                letterSpacing: -0.2,
                height: 1.38,
                shadows: textShadows.isNotEmpty ? textShadows : null,
              ),
            ),
          ),
        ),
      ),
    );

    if (charFx?.animation == LyricFxAnimationType.bounce && progress > 0.3) {
      content = Transform.translate(
        offset: const Offset(0, -6),
        child: content,
      );
    }

    return content;
  }
}

/// Animated 3-Dots Widget for Instrumental Breaks (Apple Music style):
/// - Smoothly expands to push the upcoming lyric downward when appearing
/// - During the final 3 seconds before the next lyric starts, dots smoothly
///   vanish one by one: (...) -> (..) -> (.) -> gone
class _InstrumentalDotsWidget extends StatefulWidget {
  final bool visible;
  final Color dotColor;
  final int remainingMs;
  final double bottomPadding;

  const _InstrumentalDotsWidget({
    required this.visible,
    required this.dotColor,
    required this.remainingMs,
    this.bottomPadding = 6,
  });

  @override
  State<_InstrumentalDotsWidget> createState() =>
      _InstrumentalDotsWidgetState();
}

class _InstrumentalDotsWidgetState extends State<_InstrumentalDotsWidget>
    with TickerProviderStateMixin {
  late final AnimationController _waveCtrl;
  late final AnimationController _appearCtrl;

  @override
  void initState() {
    super.initState();
    _waveCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2800),
    )..repeat();
    _appearCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 720),
      value: 0.0,
    );
    if (widget.visible) {
      _appearCtrl.forward();
    }
  }

  @override
  void didUpdateWidget(covariant _InstrumentalDotsWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.visible != oldWidget.visible) {
      if (widget.visible) {
        _appearCtrl.forward(from: 0.0);
      } else {
        _appearCtrl.reverse();
      }
    }
  }

  @override
  void dispose() {
    _waveCtrl.dispose();
    _appearCtrl.dispose();
    super.dispose();
  }

  /// Smooth 3-2-1 per-dot countdown factor in the final 3000ms:
  /// - Dot 2 (3rd dot): fades out from 3000ms -> 2000ms
  /// - Dot 1 (2nd dot): fades out from 2000ms -> 1000ms
  /// - Dot 0 (1st dot): fades out from 1000ms -> 0ms
  double _countdownFactor(int dotIndex) {
    final rem = widget.remainingMs;
    if (rem <= 0) return 0.0;
    final startFadeMs = (dotIndex + 1) * 1000;
    final endFadeMs = dotIndex * 1000;
    if (rem >= startFadeMs) return 1.0;
    if (rem <= endFadeMs) return 0.0;
    final raw = (rem - endFadeMs) / 1000.0;
    return Curves.easeInOutCubic.transform(raw.clamp(0.0, 1.0));
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedSize(
      duration: const Duration(milliseconds: 580),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topLeft,
      child: widget.visible
          ? AnimatedBuilder(
              animation: Listenable.merge([_waveCtrl, _appearCtrl]),
              builder: (context, _) {
                final t = _waveCtrl.value;
                final appearT = _appearCtrl.value;
                return Padding(
                  padding: EdgeInsets.only(
                    top: 14,
                    bottom: 14 + widget.bottomPadding,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: List.generate(3, (i) {
                      // Staggered smooth entrance per dot so (...) never pops in abruptly
                      final enterStart = i * 0.14;
                      final enterT = ((appearT - enterStart) / 0.72)
                          .clamp(0.0, 1.0);
                      final enterEase = Curves.easeOutCubic.transform(enterT);

                      final cd = _countdownFactor(i);
                      // Slow, silky sinusoidal breathing pulse
                      final wave = 0.5 +
                          0.5 * math.sin((t - i * 0.22) * 2.0 * math.pi);
                      final scale = (0.88 + 0.20 * wave) * enterEase * cd;
                      final opacity =
                          ((0.46 + 0.54 * wave) * enterEase * cd).clamp(
                        0.0,
                        1.0,
                      );
                      final size = (16.0 * scale).clamp(0.0, 22.0);
                      return SizedBox(
                        width: 28,
                        height: 28,
                        child: Center(
                          child: Opacity(
                            opacity: opacity,
                            child: Container(
                              width: size,
                              height: size,
                              decoration: BoxDecoration(
                                color: widget.dotColor,
                                shape: BoxShape.circle,
                                boxShadow: opacity > 0.08
                                    ? [
                                        BoxShadow(
                                          color: widget.dotColor.withValues(
                                              alpha: opacity * 0.55),
                                          blurRadius: 12,
                                        ),
                                      ]
                                    : null,
                              ),
                            ),
                          ),
                        ),
                      );
                    }),
                  ),
                );
              },
            )
          : const SizedBox(width: double.infinity, height: 0),
    );
  }
}
