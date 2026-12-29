import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/quiz_learning_model.dart';
import '../services/learn_service.dart';
import '../theme/learn_design_system.dart';
import '../utils/srt_subtitle_parser.dart';

String _draftArtForCourse(LearningTopic course) {
  final hay = '${course.courseCode} ${course.title} ${course.category}'.toLowerCase();
  if (hay.contains('program') || hay.contains('c ') || hay.contains('(c)') || hay.contains('emk') || hay.contains('code')) {
    return 'assets/images/subjects/subj_programming.jpg';
  }
  if (hay.contains('math') || hay.contains('calc') || hay.contains('algebra')) {
    return 'assets/images/subjects/subj_math.jpg';
  }
  if (hay.contains('electr') || hay.contains('circuit') || hay.contains('eee')) {
    return 'assets/images/subjects/subj_electrical.jpg';
  }
  return 'assets/images/subjects/subj_science.jpg';
}

String _fmtSec(int sec) {
  final m = (sec ~/ 60).toString().padLeft(2, '0');
  final s = (sec % 60).toString().padLeft(2, '0');
  return '$m:$s';
}

/// Clean Cinema-style Video Study Screen (Draft Mode)
class DraftVideoStudyScreen extends StatefulWidget {
  final LearningTopic course;
  final LearnChapter chapter;
  final int initialVideoIndex;

  const DraftVideoStudyScreen({
    super.key,
    required this.course,
    required this.chapter,
    this.initialVideoIndex = 0,
  });

  @override
  State<DraftVideoStudyScreen> createState() => _DraftVideoStudyScreenState();
}

class _DraftVideoStudyScreenState extends State<DraftVideoStudyScreen> {
  bool _isPlaying = false;
  bool _controlsVisible = true;
  bool _captionsOn = true;
  double _speed = 1.0;
  double _currentSec = 14.0;
  int _tab = 0; // 0: Timestamps, 1: Transcript (.srt), 2: Playlist
  late int _videoIndex;
  final Set<String> _watchedIds = {};
  List<VideoSubtitleLine>? _importedSrtLines;
  Timer? _ticker;
  Timer? _hideControlsTimer;
  Timer? _seekFlashTimer;
  int _seekFlashDelta = 0; // <0 left, >0 right, 0 hidden
  Offset? _lastDoubleTapLocal;

  static const _speeds = [0.75, 1.0, 1.25, 1.5, 2.0];
  static const int _totalSec = 720;

  @override
  void dispose() {
    _ticker?.cancel();
    _hideControlsTimer?.cancel();
    _seekFlashTimer?.cancel();
    super.dispose();
  }

  void _scheduleHideControls() {
    _hideControlsTimer?.cancel();
    _hideControlsTimer = Timer(const Duration(milliseconds: 3500), () {
      if (mounted) {
        setState(() => _controlsVisible = false);
      }
    });
  }

  void _triggerDoubleTapSkip(double width) {
    final dx = _lastDoubleTapLocal?.dx ?? (width / 2);
    final isLeft = dx < width / 2;
    final step = isLeft ? -10 : 10;
    HapticFeedback.selectionClick();
    setState(() {
      _currentSec = (_currentSec + step).clamp(0.0, _totalSec.toDouble());
      if ((isLeft && _seekFlashDelta < 0) || (!isLeft && _seekFlashDelta > 0)) {
        _seekFlashDelta += step;
      } else {
        _seekFlashDelta = step;
      }
    });
    _seekFlashTimer?.cancel();
    _seekFlashTimer = Timer(const Duration(milliseconds: 700), () {
      if (mounted) setState(() => _seekFlashDelta = 0);
    });
    if (_controlsVisible) {
      _scheduleHideControls();
    }
  }

  void _onTapVideoCanvas() {
    setState(() => _controlsVisible = !_controlsVisible);
    if (_controlsVisible) {
      _scheduleHideControls();
    } else {
      _hideControlsTimer?.cancel();
    }
  }

  void _togglePlay() {
    HapticFeedback.selectionClick();
    setState(() {
      _isPlaying = !_isPlaying;
      _controlsVisible = true;
    });
    _ticker?.cancel();
    if (_isPlaying) {
      _scheduleHideControls();
      _ticker = Timer.periodic(const Duration(milliseconds: 500), (_) {
        if (!mounted || !_isPlaying) return;
        setState(() {
          _currentSec += 0.5 * _speed;
          if (_currentSec >= _totalSec) {
            _currentSec = 0;
            _isPlaying = false;
            _controlsVisible = true;
            _ticker?.cancel();
            _hideControlsTimer?.cancel();
          }
        });
      });
    } else {
      _hideControlsTimer?.cancel();
    }
  }

  void _showImportSrtDialog(LearnColors c, bool isMs, List<VideoSubtitleLine> activeLines) {
    final ctrl = TextEditingController(text: SrtSubtitleParser.toSrt(activeLines));
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: c.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          14,
          16,
          MediaQuery.viewInsetsOf(ctx).bottom + 20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              isMs ? 'Import / Sunting Subtitle (.srt)' : 'Import / Edit Subtitles (.srt)',
              style: TextStyle(
                color: c.textPrimary,
                fontSize: 15.5,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: ctrl,
              maxLines: 7,
              style: LearnTypography.mono(c).copyWith(fontSize: 12),
              decoration: InputDecoration(
                hintText: '1\n00:00:00,000 --> 00:00:05,000\nSubtitle line...',
                filled: true,
                fillColor: c.surfaceSecondary,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: c.border),
                ),
              ),
            ),
            const SizedBox(height: 12),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: c.primary,
                foregroundColor: c.onPrimary,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(11),
                ),
              ),
              onPressed: () {
                final parsed = SrtSubtitleParser.parse(ctrl.text);
                if (parsed.isNotEmpty) {
                  setState(() {
                    _importedSrtLines = parsed;
                    _currentSec = parsed.first.startSeconds.toDouble();
                  });
                }
                Navigator.pop(ctx);
              },
              child: Text(isMs ? 'Gunakan .srt Ini' : 'Apply .srt Subtitles'),
            ),
          ],
        ),
      ),
    );
  }

  List<LearnVideoLesson> get _videos {
    if (widget.chapter.videoLessons.isNotEmpty) {
      return widget.chapter.videoLessons;
    }
    return [
      LearnVideoLesson(
        id: '${widget.chapter.id}_vid_default',
        title: widget.chapter.title.replaceFirst(
          RegExp(r'^(Ch|Chapter|Bab)\s*\d+\s*[:\-\.]?\s*', caseSensitive: false),
          '',
        ),
        description: widget.chapter.description,
        videoUrl: widget.course.videoUrl,
        durationLabel: '12:00',
      ),
    ];
  }

  @override
  void initState() {
    super.initState();
    _videoIndex = widget.initialVideoIndex.clamp(0, _videos.length - 1);
    _scheduleHideControls();
  }

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final learn = LearnService.instance;
    final isMs = learn.preferredLanguage == LearnLanguage.ms;
    final lang = learn.langCode;
    final current = _videos[_videoIndex];
    final currentSec = _currentSec.round().clamp(0, _totalSec);
    final progress = (_currentSec / _totalSec).clamp(0.0, 1.0);
    final isWatched =
        learn.isLessonCompleted(current.id) || _watchedIds.contains(current.id);
    final art = _draftArtForCourse(widget.course);

    final subtopics = widget.chapter.localizedSubtopics(lang);
    final markers = current.markers.isNotEmpty
        ? current.markers
        : [
            for (int i = 0; i < (subtopics.isNotEmpty ? subtopics.length : 3); i++)
              VideoChapterMarker(
                title: subtopics.isNotEmpty
                    ? subtopics[i]
                    : 'Section ${i + 1}',
                timestampSeconds: i * 180,
              ),
          ];

    final transcript = _importedSrtLines ??
        (current.subtitles.isNotEmpty
            ? current.subtitles
            : SrtSubtitleParser.parse(
                isMs
                    ? '''
1
00:00:00,000 --> 00:00:12,000
Selamat datang ke kuliah video ${widget.course.courseCode}. Kita mulakan dengan asas kitaran CPU.

2
00:00:12,000 --> 00:00:26,000
Setiap arahan diambil dari RAM (Fetch), dinyahkod oleh Unit Kawalan (Decode), dan dilaksanakan oleh ALU.

3
00:00:26,000 --> 00:00:42,000
Selepas pengiraan selesai, keputusan disimpan semula ke dalam register atau memori utama (Store).

4
00:00:42,000 --> 00:01:05,000
Perhatikan perbezaan jenis data int, float, double, dan char serta saiz memorinya dalam bahasa C.
'''
                    : '''
1
00:00:00,000 --> 00:00:12,000
Welcome to ${widget.course.courseCode} video lecture. We start with the CPU machine cycle.

2
00:00:12,000 --> 00:00:26,000
Each instruction is fetched from RAM, decoded by the Control Unit, and executed inside the ALU.

3
00:00:26,000 --> 00:00:42,000
Once computed, the result is written back to CPU registers or main memory (Store).

4
00:00:42,000 --> 00:01:05,000
Notice the difference between int, float, double, and char data types and their memory sizes in C.
''',
              ));
    final activeSubIdx = SrtSubtitleParser.activeIndexAt(transcript, currentSec);
    final activeCaption = activeSubIdx >= 0 ? transcript[activeSubIdx].text : '';

    return Scaffold(
      backgroundColor: c.background,
      appBar: CupertinoNavigationBar(
        backgroundColor: c.background.withValues(alpha: 0.94),
        border: null,
        leading: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => Navigator.of(context).maybePop(),
          child: Icon(CupertinoIcons.back, color: c.textPrimary),
        ),
        middle: Text(
          '${widget.course.courseCode} · Video',
          style: TextStyle(
            color: c.textPrimary,
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
        trailing: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () {
            HapticFeedback.selectionClick();
            final nextIdx = (_speeds.indexOf(_speed) + 1) % _speeds.length;
            setState(() => _speed = _speeds[nextIdx]);
          },
          child: Text(
            '${_speed}x',
            style: TextStyle(
              color: c.textSecondary,
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ),
      body: Column(
        children: [
          // 16:9 Matte Hardware Video Canvas (YouTube-style auto-hide + double-tap left/right ±10s + sliding CC)
          AspectRatio(
            aspectRatio: 16 / 9,
            child: LayoutBuilder(
              builder: (context, constraints) => GestureDetector(
                onTap: _onTapVideoCanvas,
                onDoubleTapDown: (d) => _lastDoubleTapLocal = d.localPosition,
                onDoubleTap: () => _triggerDoubleTapSkip(constraints.maxWidth),
                child: Container(
                  color: const Color(0xFF0A0C10),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Opacity(
                        opacity: 0.44,
                        child: Image.asset(art, fit: BoxFit.cover),
                      ),
                      // Double-tap Left (-10s) / Right (+10s) YouTube flash feedback
                      if (_seekFlashDelta != 0)
                        Align(
                          alignment: _seekFlashDelta < 0
                              ? Alignment.centerLeft
                              : Alignment.centerRight,
                          child: Container(
                            width: constraints.maxWidth * 0.42,
                            height: double.infinity,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.14),
                              borderRadius: _seekFlashDelta < 0
                                  ? const BorderRadius.horizontal(
                                      right: Radius.elliptical(90, 140),
                                    )
                                  : const BorderRadius.horizontal(
                                      left: Radius.elliptical(90, 140),
                                    ),
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  _seekFlashDelta < 0
                                      ? CupertinoIcons.backward_fill
                                      : CupertinoIcons.forward_fill,
                                  color: Colors.white,
                                  size: 24,
                                ),
                                const SizedBox(height: 5),
                                Text(
                                  _seekFlashDelta < 0
                                      ? '${_seekFlashDelta}s'
                                      : '+${_seekFlashDelta}s',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                    fontFeatures: [FontFeature.tabularFigures()],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    // Subtle controls dim scrim (fades out when controls hide)
                    AnimatedOpacity(
                      duration: const Duration(milliseconds: 280),
                      curve: Curves.easeOutCubic,
                      opacity: _controlsVisible ? 1.0 : 0.0,
                      child: Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.black.withValues(alpha: 0.25),
                              Colors.black.withValues(alpha: 0.72),
                            ],
                          ),
                        ),
                      ),
                    ),
                    // Center Play/Pause Hardware Button (auto-hides with controls)
                    IgnorePointer(
                      ignoring: !_controlsVisible,
                      child: AnimatedOpacity(
                        duration: const Duration(milliseconds: 280),
                        curve: Curves.easeOutCubic,
                        opacity: _controlsVisible ? 1.0 : 0.0,
                        child: Align(
                          alignment: const Alignment(0, -0.16),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _videoCircleBtn(
                                icon: CupertinoIcons.gobackward_10,
                                size: 40,
                                onTap: () {
                                  setState(() {
                                    _currentSec =
                                        (_currentSec - 10).clamp(0.0, _totalSec.toDouble());
                                  });
                                  _scheduleHideControls();
                                },
                              ),
                              const SizedBox(width: 24),
                              GestureDetector(
                                onTap: _togglePlay,
                                child: Container(
                                  width: 56,
                                  height: 56,
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    shape: BoxShape.circle,
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withValues(alpha: 0.45),
                                        blurRadius: 16,
                                        offset: const Offset(0, 6),
                                      ),
                                    ],
                                  ),
                                  child: Center(
                                    child: Padding(
                                      padding: EdgeInsets.only(left: _isPlaying ? 0 : 3),
                                      child: Icon(
                                        _isPlaying
                                            ? CupertinoIcons.pause_fill
                                            : CupertinoIcons.play_fill,
                                        color: const Color(0xFF101319),
                                        size: 25,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 24),
                              _videoCircleBtn(
                                icon: CupertinoIcons.goforward_10,
                                size: 40,
                                onTap: () {
                                  setState(() {
                                    _currentSec =
                                        (_currentSec + 10).clamp(0.0, _totalSec.toDouble());
                                  });
                                  _scheduleHideControls();
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    // Real-time synced .srt CC overlay (glides DOWN when bar hides, UP when bar shows!)
                    if (_captionsOn && activeCaption.isNotEmpty)
                      AnimatedPositioned(
                        duration: const Duration(milliseconds: 280),
                        curve: Curves.easeOutCubic,
                        left: 18,
                        right: 18,
                        bottom: _controlsVisible ? 44 : 12,
                        child: Center(
                          child: Stack(
                            children: [
                              Text(
                                activeCaption,
                                maxLines: 2,
                                textAlign: TextAlign.center,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  height: 1.32,
                                  foreground: Paint()
                                    ..style = PaintingStyle.stroke
                                    ..strokeWidth = 2.8
                                    ..strokeJoin = StrokeJoin.round
                                    ..color = Colors.black.withValues(alpha: 0.92),
                                ),
                              ),
                              Text(
                                activeCaption,
                                maxLines: 2,
                                textAlign: TextAlign.center,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  height: 1.32,
                                  shadows: [
                                    Shadow(
                                      color: Color(0xCC000000),
                                      blurRadius: 5,
                                      offset: Offset(0, 1.5),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    // Bottom Scrubber Bar (auto-hides smoothly with controls)
                    Positioned(
                      left: 12,
                      right: 12,
                      bottom: 8,
                      child: IgnorePointer(
                        ignoring: !_controlsVisible,
                        child: AnimatedOpacity(
                          duration: const Duration(milliseconds: 280),
                          curve: Curves.easeOutCubic,
                          opacity: _controlsVisible ? 1.0 : 0.0,
                          child: Row(
                            children: [
                              Text(
                                _fmtSec(currentSec),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                              Expanded(
                                child: SliderTheme(
                                  data: SliderThemeData(
                                    trackHeight: 3,
                                    thumbShape: const RoundSliderThumbShape(
                                        enabledThumbRadius: 5.5),
                                    overlayShape: const RoundSliderOverlayShape(
                                        overlayRadius: 12),
                                    activeTrackColor: c.primary,
                                    inactiveTrackColor: Colors.white24,
                                    thumbColor: Colors.white,
                                  ),
                                  child: Slider(
                                    value: progress,
                                    onChanged: (v) {
                                      setState(() => _currentSec = v * _totalSec);
                                      _scheduleHideControls();
                                    },
                                  ),
                                ),
                              ),
                              Text(
                                current.durationLabel,
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 11,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                              const SizedBox(width: 8),
                              GestureDetector(
                                onTap: () {
                                  setState(() => _captionsOn = !_captionsOn);
                                  _scheduleHideControls();
                                },
                                child: Text(
                                  'CC',
                                  style: TextStyle(
                                    color: _captionsOn ? c.primary : Colors.white54,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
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
          ),

          // Clean Full-Width Video Title
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  current.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 16.5,
                    fontWeight: FontWeight.w800,
                    height: 1.22,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '${isMs ? 'Bab' : 'Chapter'} ${widget.chapter.number} · ${current.durationLabel}',
                  style: TextStyle(color: c.textMuted, fontSize: 12),
                ),
              ],
            ),
          ),

          // Quiet 2-Tab Underline Strip (Chapters | Up Next) - Pure student player, zero upload/edit UI
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                _tabBtn(c, 0, isMs ? 'Penanda Masa' : 'Chapters'),
                const SizedBox(width: 20),
                _tabBtn(c, 1, isMs ? 'Seterusnya' : 'Up Next'),
              ],
            ),
          ),
          Divider(color: c.divider, height: 1),

          // Tab Content
          Expanded(
            child: ListView(
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
              children: [
                if (_tab == 0) ...[
                  for (int i = 0; i < markers.length; i++) ...[
                    () {
                      final start = markers[i].timestampSeconds;
                      final nextStart = i + 1 < markers.length
                          ? markers[i + 1].timestampSeconds
                          : _totalSec + 1;
                      final active = currentSec >= start && currentSec < nextStart;

                      return InkWell(
                        borderRadius: BorderRadius.circular(11),
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() {
                            _currentSec = start.toDouble();
                            if (!_isPlaying) _togglePlay();
                          });
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 11),
                          decoration: BoxDecoration(
                            color: active ? c.surface : Colors.transparent,
                            borderRadius: BorderRadius.circular(11),
                            border: active
                                ? Border.all(color: c.border.withValues(alpha: 0.8))
                                : null,
                          ),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 7, vertical: 3),
                                decoration: BoxDecoration(
                                  color: active ? c.primarySoft : c.surfaceSecondary,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  _fmtSec(start),
                                  style: TextStyle(
                                    color: active ? c.primary : c.textMuted,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures()
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  markers[i].title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: active ? c.textPrimary : c.textSecondary,
                                    fontSize: 13.8,
                                    fontWeight: active
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Icon(
                                active
                                    ? CupertinoIcons.waveform
                                    : CupertinoIcons.play_fill,
                                size: active ? 15 : 12.5,
                                color: active ? c.primary : c.textMuted,
                              ),
                            ],
                          ),
                        ),
                      );
                    }(),
                    if (i + 1 < markers.length) const SizedBox(height: 4),
                  ],
                ] else ...[
                  // YouTube-style Up Next Video Queue (all chapter videos in subject)
                  () {
                    final queue = <({int chNum, LearnVideoLesson vid})>[];
                    final allCh = widget.course.effectiveChapters;
                    for (int idx = 0; idx < allCh.length; idx++) {
                      final ch = allCh[idx];
                      final chNum = (idx > 0 && ch.number <= 1)
                          ? idx + 1
                          : (ch.number > 0 ? ch.number : idx + 1);
                      for (final v in ch.videoLessons) {
                        queue.add((chNum: chNum, vid: v));
                      }
                    }
                    if (queue.isEmpty) {
                      for (final v in _videos) {
                        queue.add((chNum: widget.chapter.number, vid: v));
                      }
                    }

                    return Column(
                      children: [
                        for (int i = 0; i < queue.length; i++) ...[
                          InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () {
                              HapticFeedback.selectionClick();
                              setState(() {
                                _videoIndex = i.clamp(0, _videos.length - 1);
                                _currentSec = 0;
                                if (!_isPlaying) _togglePlay();
                              });
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Row(
                                children: [
                                  // Crisp 16:9 mini thumbnail with duration pill
                                  Container(
                                    width: 92,
                                    height: 54,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(9),
                                      border: Border.all(
                                        color: queue[i].vid.id == current.id
                                            ? c.primary
                                            : c.border,
                                      ),
                                    ),
                                    clipBehavior: Clip.antiAlias,
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        Image.asset(art, fit: BoxFit.cover),
                                        Container(
                                          color: Colors.black.withValues(alpha: 0.28),
                                        ),
                                        Positioned(
                                          right: 4,
                                          bottom: 4,
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 5, vertical: 1.5),
                                            decoration: BoxDecoration(
                                              color: Colors.black.withValues(alpha: 0.78),
                                              borderRadius: BorderRadius.circular(4),
                                            ),
                                            child: Text(
                                              queue[i].vid.durationLabel,
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 9.5,
                                                fontWeight: FontWeight.w700,
                                                fontFeatures: [
                                                  FontFeature.tabularFigures()
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          queue[i].vid.title,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: queue[i].vid.id == current.id
                                                ? c.textPrimary
                                                : c.textSecondary,
                                            fontSize: 13.5,
                                            fontWeight: queue[i].vid.id == current.id
                                                ? FontWeight.w700
                                                : FontWeight.w600,
                                            height: 1.25,
                                          ),
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          queue[i].vid.id == current.id
                                              ? (isMs
                                                  ? 'Bab ${queue[i].chNum} · Sedang Dimainkan'
                                                  : 'Chapter ${queue[i].chNum} · Now Playing')
                                              : '${isMs ? 'Bab' : 'Chapter'} ${queue[i].chNum}',
                                          style: TextStyle(
                                            color: queue[i].vid.id == current.id
                                                ? c.primary
                                                : c.textMuted,
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (i + 1 < queue.length)
                            Divider(color: c.divider.withValues(alpha: 0.55), height: 1),
                        ],
                      ],
                    );
                  }(),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _videoCircleBtn({
    required IconData icon,
    required double size,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.48),
          shape: BoxShape.circle,
        ),
        child: Icon(icon, color: Colors.white, size: 19),
      ),
    );
  }

  Widget _tabBtn(LearnColors c, int idx, String label) {
    final active = _tab == idx;
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() => _tab = idx);
      },
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              label,
              style: TextStyle(
                color: active ? c.textPrimary : c.textMuted,
                fontSize: 13,
                fontWeight: active ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ),
          Container(
            height: 2,
            width: active ? 24 : 0,
            decoration: BoxDecoration(
              color: c.primary,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ],
      ),
    );
  }
}

/// Apple Music Lyrics-inspired Audio Study Screen (Draft Mode):
/// - Top: Compact cover art/logo + topic title + speed & episodes button
/// - Center: Optional timestamped visual example image + full-stanza live lyrics with word-by-word soft glow
/// - Bottom: Play/Pause, -10s/+10s, progress bar that smoothly auto-hides after 5s of inactivity
class DraftPodcastStudyScreen extends StatefulWidget {
  final LearningTopic course;
  final LearnChapter chapter;

  const DraftPodcastStudyScreen({
    super.key,
    required this.course,
    required this.chapter,
  });

  @override
  State<DraftPodcastStudyScreen> createState() => _DraftPodcastStudyScreenState();
}

class _PodcastStanza {
  final double startSec;
  final double endSec;
  final String text;
  final String? visualAsset;
  final String? visualCaption;

  const _PodcastStanza({
    required this.startSec,
    required this.endSec,
    required this.text,
    this.visualAsset,
    this.visualCaption,
  });
}

class _DraftPodcastStudyScreenState extends State<DraftPodcastStudyScreen> {
  bool _playing = false;
  bool _controlsVisible = true;
  double _currentSec = 10.5;
  double _speed = 1.0;
  int _selectedEp = 0;
  Timer? _playTicker;
  Timer? _hideTimer;

  static const _speeds = [0.8, 1.0, 1.25, 1.5, 2.0];
  static const double _totalSec = 48.0;

  @override
  void dispose() {
    _playTicker?.cancel();
    _hideTimer?.cancel();
    super.dispose();
  }

  void _bumpControlsVisibility() {
    if (!_controlsVisible) {
      setState(() => _controlsVisible = true);
    }
    _scheduleAutoHide();
  }

  void _scheduleAutoHide() {
    _hideTimer?.cancel();
    if (!_playing) return;
    _hideTimer = Timer(const Duration(seconds: 5), () {
      if (mounted && _playing) {
        setState(() => _controlsVisible = false);
      }
    });
  }

  void _togglePlay() {
    HapticFeedback.selectionClick();
    setState(() {
      _playing = !_playing;
      _controlsVisible = true;
    });
    _playTicker?.cancel();
    if (_playing) {
      _scheduleAutoHide();
      _playTicker = Timer.periodic(const Duration(milliseconds: 120), (_) {
        if (!mounted || !_playing) return;
        setState(() {
          _currentSec += 0.12 * _speed;
          if (_currentSec >= _totalSec) {
            _currentSec = 0.0;
            _playing = false;
            _controlsVisible = true;
            _playTicker?.cancel();
            _hideTimer?.cancel();
          }
        });
      });
    } else {
      _hideTimer?.cancel();
    }
  }

  void _seekBy(double delta) {
    HapticFeedback.selectionClick();
    setState(() {
      _currentSec = (_currentSec + delta).clamp(0.0, _totalSec);
      _controlsVisible = true;
    });
    _scheduleAutoHide();
  }

  List<({int chNum, LearnAudioLesson audio})> get _allEpisodes {
    final list = <({int chNum, LearnAudioLesson audio})>[];
    final chapters = widget.course.effectiveChapters;
    for (int i = 0; i < chapters.length; i++) {
      final ch = chapters[i];
      final num = (i > 0 && ch.number <= 1) ? i + 1 : (ch.number > 0 ? ch.number : i + 1);
      for (final a in ch.audioLessons) {
        list.add((chNum: num, audio: a));
      }
    }
    if (list.isEmpty) {
      list.add((
        chNum: widget.chapter.number,
        audio: LearnAudioLesson(
          id: '${widget.chapter.id}_ep_1',
          title: 'Audio Study · ${widget.chapter.title}',
          description: widget.chapter.description,
          audioUrl: '',
          durationLabel: '06:15',
        ),
      ));
    }
    return list;
  }

  List<_PodcastStanza> _buildStanzas(bool isMs, String art) {
    if (isMs) {
      return [
        const _PodcastStanza(
          startSec: 0,
          endSec: 9,
          text: 'Selamat datang ke sesi audio ulang kaji. Hari ini kita fahami bagaimana CPU menjalankan program C anda.',
        ),
        _PodcastStanza(
          startSec: 9,
          endSec: 23,
          text: 'Setiap arahan melalui empat langkah utama iaitu Fetch dari RAM, Decode oleh Unit Kawalan, Execute dalam ALU, dan Store semula.',
          visualAsset: art,
          visualCaption: 'Visual: Kitaran Mesin CPU (Fetch → Decode → Execute → Store)',
        ),
        const _PodcastStanza(
          startSec: 23,
          endSec: 36,
          text: 'Dalam bahasa C, pastikan setiap pemboleh ubah memilih jenis data yang tepat seperti int untuk nombor bulat dan double untuk perpuluhan.',
        ),
        const _PodcastStanza(
          startSec: 36,
          endSec: 48,
          text: 'Ingat peraturan penting untuk peperiksaan: bahasa C peka huruf besar kecil dan setiap penyataan wajib diakhiri tanda koma bertitik.',
        ),
      ];
    }
    return [
      const _PodcastStanza(
        startSec: 0,
        endSec: 9,
        text: 'Welcome to your audio study session. Today we break down how the CPU executes your C program step by step.',
      ),
      _PodcastStanza(
        startSec: 9,
        endSec: 23,
        text: 'Every instruction passes through four core stages: Fetch from RAM, Decode in the Control Unit, Execute in the ALU, and Store back.',
        visualAsset: art,
        visualCaption: 'Visual Example: CPU Machine Cycle (Fetch → Decode → Execute → Store)',
      ),
      const _PodcastStanza(
        startSec: 23,
        endSec: 36,
        text: 'In C programming, always match each variable with the right data type such as int for whole numbers and double for decimals.',
      ),
      const _PodcastStanza(
        startSec: 36,
        endSec: 48,
        text: 'Remember the key exam rule: C is case-sensitive and every executable statement must terminate with a semicolon.',
      ),
    ];
  }

  void _openOptionsSheet(LearnColors c, bool isMs, List<({int chNum, LearnAudioLesson audio})> eps) {
    _bumpControlsVisibility();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
              decoration: BoxDecoration(
                color: c.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: c.border),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 32,
                      height: 3.5,
                      decoration: BoxDecoration(
                        color: c.border,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  // Compact Speed Row
                  Row(
                    children: [
                      Text(
                        isMs ? 'Kelajuan' : 'Speed',
                        style: TextStyle(
                          color: c.textSecondary,
                          fontSize: 12.8,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.all(2),
                        decoration: BoxDecoration(
                          color: c.surfaceSecondary,
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(color: c.border.withValues(alpha: 0.75)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (final sp in _speeds)
                              GestureDetector(
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  setState(() => _speed = sp);
                                  setSheetState(() {});
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 5),
                                  decoration: BoxDecoration(
                                    color: _speed == sp
                                        ? c.surfaceElevated
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(7),
                                    border: _speed == sp
                                        ? Border.all(color: c.border)
                                        : null,
                                  ),
                                  child: Text(
                                    '${sp}x',
                                    style: TextStyle(
                                      color: _speed == sp
                                          ? c.textPrimary
                                          : c.textMuted,
                                      fontSize: 11.2,
                                      fontWeight: _speed == sp
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures()
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  Divider(color: c.divider, height: 18),
                  Text(
                    isMs ? 'Episod' : 'Episodes',
                    style: TextStyle(
                      color: c.textMuted,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.5,
                    ),
                  ),
                  const SizedBox(height: 4),
                  for (int i = 0; i < eps.length; i++)
                    InkWell(
                      onTap: () {
                        Navigator.pop(ctx);
                        setState(() {
                          _selectedEp = i;
                          _currentSec = 0.0;
                        });
                        if (!_playing) _togglePlay();
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Row(
                          children: [
                            Icon(
                              i == _selectedEp
                                  ? CupertinoIcons.waveform
                                  : CupertinoIcons.play_circle,
                              size: 17,
                              color: i == _selectedEp ? c.primary : c.textMuted,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                eps[i].audio.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: i == _selectedEp
                                      ? c.textPrimary
                                      : c.textSecondary,
                                  fontSize: 13.2,
                                  fontWeight: i == _selectedEp
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              eps[i].audio.durationLabel,
                              style: TextStyle(
                                color: c.textMuted,
                                fontSize: 11.5,
                                fontFeatures: const [
                                  FontFeature.tabularFigures()
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildGlowingStanza({
    required LearnColors c,
    required _PodcastStanza stanza,
    required bool hasVisualAbove,
  }) {
    final words = stanza.text.split(' ');
    final duration = (stanza.endSec - stanza.startSec).clamp(1.0, 999.0);
    final localProg = ((_currentSec - stanza.startSec) / duration).clamp(0.0, 1.0);
    final activeWordIdx = (localProg * words.length).floor().clamp(0, words.length - 1);

    final glowColor = c.isDark
        ? Colors.white.withValues(alpha: 0.48)
        : c.primary.withValues(alpha: 0.35);

    return RichText(
      textAlign: TextAlign.center,
      text: TextSpan(
        style: TextStyle(
          fontSize: hasVisualAbove ? 19.5 : 23,
          fontWeight: FontWeight.w800,
          height: 1.42,
          letterSpacing: -0.3,
        ),
        children: [
          for (int i = 0; i < words.length; i++) ...[
            TextSpan(
              text: words[i],
              style: i == activeWordIdx
                  ? TextStyle(
                      color: c.isDark ? Colors.white : c.primary,
                      shadows: [
                        Shadow(color: glowColor, blurRadius: 14),
                        Shadow(color: glowColor, blurRadius: 6),
                      ],
                    )
                  : (i < activeWordIdx
                      ? TextStyle(
                          color: c.textPrimary.withValues(alpha: 0.88),
                        )
                      : TextStyle(
                          color: c.textPrimary.withValues(alpha: 0.28),
                        )),
            ),
            if (i + 1 < words.length) const TextSpan(text: ' '),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final isMs = LearnService.instance.preferredLanguage == LearnLanguage.ms;
    final eps = _allEpisodes;
    final current = eps[_selectedEp.clamp(0, eps.length - 1)];
    final art = _draftArtForCourse(widget.course);
    final stanzas = _buildStanzas(isMs, art);

    int activeIdx = 0;
    for (int i = 0; i < stanzas.length; i++) {
      if (_currentSec >= stanzas[i].startSec && _currentSec < stanzas[i].endSec) {
        activeIdx = i;
        break;
      }
    }
    final activeStanza = stanzas[activeIdx];
    final prevStanza = activeIdx > 0 ? stanzas[activeIdx - 1] : null;
    final nextStanza = activeIdx + 1 < stanzas.length ? stanzas[activeIdx + 1] : null;
    final hasVisual = activeStanza.visualAsset != null;
    final progress = (_currentSec / _totalSec).clamp(0.0, 1.0);

    return Scaffold(
      backgroundColor: c.background,
      body: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: _bumpControlsVisibility,
        child: SafeArea(
          child: Stack(
            children: [
              // Subtle ambient background tint behind Apple Music lyrics stage
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: c.isDark
                          ? [
                              const Color(0xFF1A1E28),
                              c.background,
                              const Color(0xFF0A0C10),
                            ]
                          : [
                              const Color(0xFFE4E8F0),
                              c.background,
                              const Color(0xFFF4F6FA),
                            ],
                    ),
                  ),
                ),
              ),

              Column(
                children: [
                  // 1. Apple Music Minimal Top Bar (Back + Logo/Cover + Topic Title + Single ⋯)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(6, 10, 12, 6),
                    child: Row(
                      children: [
                        CupertinoButton(
                          padding: const EdgeInsets.all(6),
                          onPressed: () => Navigator.of(context).maybePop(),
                          child: Icon(CupertinoIcons.back,
                              color: c.textPrimary, size: 22),
                        ),
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: c.border.withValues(alpha: 0.7)),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Image.asset(art, fit: BoxFit.cover),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _SmoothMarqueeText(
                                text: current.audio.title,
                                style: TextStyle(
                                  color: c.textPrimary,
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${widget.course.courseCode} · ${isMs ? 'Bab' : 'Ch'} ${current.chNum}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: c.textMuted,
                                  fontSize: 11.8,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        GestureDetector(
                          onTap: () => _openOptionsSheet(c, isMs, eps),
                          child: Padding(
                            padding: const EdgeInsets.all(8),
                            child: Icon(
                              CupertinoIcons.ellipsis_circle,
                              color: c.textSecondary,
                              size: 21,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // 2. Center Apple Music Live Lyrics + Smooth Visual Aid
                  Expanded(
                    child: Center(
                      child: SingleChildScrollView(
                        physics: const BouncingScrollPhysics(),
                        child: AnimatedPadding(
                          duration: const Duration(milliseconds: 550),
                          curve: Curves.easeOutCubic,
                          padding: EdgeInsets.fromLTRB(
                            26,
                            12,
                            26,
                            _controlsVisible ? 150 : 38,
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              // Previous stanza (smoothly collapses when visual is active)
                              AnimatedSize(
                                duration: const Duration(milliseconds: 420),
                                curve: Curves.easeInOutCubic,
                                child: (prevStanza != null && !hasVisual)
                                    ? Padding(
                                        padding: const EdgeInsets.only(bottom: 22),
                                        child: GestureDetector(
                                          onTap: () {
                                            setState(() => _currentSec = prevStanza.startSec);
                                            _bumpControlsVisibility();
                                          },
                                          child: Text(
                                            prevStanza.text,
                                            textAlign: TextAlign.center,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: c.textPrimary.withValues(alpha: 0.2),
                                              fontSize: 15.5,
                                              fontWeight: FontWeight.w700,
                                              height: 1.4,
                                            ),
                                          ),
                                        ),
                                      )
                                    : const SizedBox(width: double.infinity, height: 0),
                              ),

                              // Optional Timestamped Visual Aid (glides smoothly ABOVE subtitle!)
                              AnimatedSize(
                                duration: const Duration(milliseconds: 480),
                                curve: Curves.easeInOutCubic,
                                child: AnimatedOpacity(
                                  duration: const Duration(milliseconds: 380),
                                  curve: Curves.easeOutCubic,
                                  opacity: hasVisual ? 1.0 : 0.0,
                                  child: hasVisual
                                      ? Padding(
                                          padding: const EdgeInsets.only(bottom: 20),
                                          child: Column(
                                            children: [
                                              Container(
                                                height: 165,
                                                width: double.infinity,
                                                decoration: BoxDecoration(
                                                  borderRadius: BorderRadius.circular(16),
                                                  border: Border.all(color: c.border),
                                                  boxShadow: [
                                                    BoxShadow(
                                                      color: Colors.black.withValues(
                                                          alpha: c.isDark ? 0.38 : 0.12),
                                                      blurRadius: 18,
                                                      offset: const Offset(0, 8),
                                                    ),
                                                  ],
                                                ),
                                                clipBehavior: Clip.antiAlias,
                                                child: Image.asset(
                                                  activeStanza.visualAsset!,
                                                  fit: BoxFit.cover,
                                                  gaplessPlayback: true,
                                                ),
                                              ),
                                              if (activeStanza.visualCaption != null) ...[
                                                const SizedBox(height: 8),
                                                Text(
                                                  activeStanza.visualCaption!,
                                                  textAlign: TextAlign.center,
                                                  style: TextStyle(
                                                    color: c.textMuted,
                                                    fontSize: 11.5,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                        )
                                      : const SizedBox(width: double.infinity, height: 0),
                                ),
                              ),

                              // Active Full-Stanza Subtitle (clean non-overlapping fade + glide!)
                              AnimatedSwitcher(
                                duration: const Duration(milliseconds: 380),
                                switchInCurve: const Interval(0.32, 1.0, curve: Curves.easeOutCubic),
                                switchOutCurve: const Interval(0.0, 0.32, curve: Curves.easeInCubic),
                                transitionBuilder: (child, anim) {
                                  return FadeTransition(
                                    opacity: anim,
                                    child: SlideTransition(
                                      position: Tween<Offset>(
                                        begin: const Offset(0, 0.06),
                                        end: Offset.zero,
                                      ).animate(anim),
                                      child: child,
                                    ),
                                  );
                                },
                                child: KeyedSubtree(
                                  key: ValueKey(activeIdx),
                                  child: _buildGlowingStanza(
                                    c: c,
                                    stanza: activeStanza,
                                    hasVisualAbove: hasVisual,
                                  ),
                                ),
                              ),

                              // Next stanza preview (softly dimmed below, tap to jump ahead)
                              AnimatedSize(
                                duration: const Duration(milliseconds: 420),
                                curve: Curves.easeInOutCubic,
                                child: nextStanza != null
                                    ? Padding(
                                        padding: const EdgeInsets.only(top: 22),
                                        child: GestureDetector(
                                          onTap: () {
                                            setState(() => _currentSec = nextStanza.startSec);
                                            _bumpControlsVisibility();
                                          },
                                          child: Text(
                                            nextStanza.text,
                                            textAlign: TextAlign.center,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: c.textPrimary.withValues(alpha: 0.2),
                                              fontSize: 15.5,
                                              fontWeight: FontWeight.w700,
                                              height: 1.4,
                                            ),
                                          ),
                                        ),
                                      )
                                    : const SizedBox(width: double.infinity, height: 0),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),

              // 3. Bottom Transport Bar (Smoothly fades & slides away after 5s of no action)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: IgnorePointer(
                  ignoring: !_controlsVisible,
                  child: AnimatedOpacity(
                    duration: const Duration(milliseconds: 600),
                    curve: Curves.easeOutCubic,
                    opacity: _controlsVisible ? 1.0 : 0.0,
                    child: AnimatedSlide(
                      duration: const Duration(milliseconds: 600),
                      curve: Curves.easeOutCubic,
                      offset: _controlsVisible ? Offset.zero : const Offset(0, 0.22),
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              c.background.withValues(alpha: 0.0),
                              c.background.withValues(alpha: 0.92),
                              c.background,
                            ],
                          ),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // Progress Bar
                            SliderTheme(
                              data: SliderThemeData(
                                trackHeight: 3.5,
                                thumbShape: const RoundSliderThumbShape(
                                    enabledThumbRadius: 5.5),
                                overlayShape: const RoundSliderOverlayShape(
                                    overlayRadius: 13),
                                activeTrackColor: c.textPrimary,
                                inactiveTrackColor: c.divider,
                                thumbColor: c.textPrimary,
                              ),
                              child: Slider(
                                value: progress,
                                onChanged: (v) {
                                  setState(() => _currentSec = v * _totalSec);
                                  _bumpControlsVisibility();
                                },
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 6),
                              child: Row(
                                children: [
                                  Text(
                                    _fmtSec(_currentSec.round()),
                                    style: TextStyle(
                                      color: c.textMuted,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures()
                                      ],
                                    ),
                                  ),
                                  const Spacer(),
                                  Text(
                                    _fmtSec(_totalSec.round()),
                                    style: TextStyle(
                                      color: c.textMuted,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures()
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 8),
                            // -10s | Play/Pause | +10s
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                IconButton(
                                  onPressed: () => _seekBy(-10),
                                  icon: Icon(
                                    CupertinoIcons.gobackward_10,
                                    color: c.textPrimary,
                                    size: 27,
                                  ),
                                ),
                                const SizedBox(width: 28),
                                GestureDetector(
                                  onTap: _togglePlay,
                                  child: Container(
                                    width: 58,
                                    height: 58,
                                    decoration: BoxDecoration(
                                      color: c.textPrimary,
                                      shape: BoxShape.circle,
                                    ),
                                    child: Icon(
                                      _playing
                                          ? CupertinoIcons.pause_fill
                                          : CupertinoIcons.play_fill,
                                      color: c.background,
                                      size: 26,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 28),
                                IconButton(
                                  onPressed: () => _seekBy(10),
                                  icon: Icon(
                                    CupertinoIcons.goforward_10,
                                    color: c.textPrimary,
                                    size: 27,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Smooth Apple Music-style marquee text: stays still when it fits,
/// glides gently horizontally with a soft right-edge fade when long.
class _SmoothMarqueeText extends StatefulWidget {
  final String text;
  final TextStyle style;

  const _SmoothMarqueeText({
    required this.text,
    required this.style,
  });

  @override
  State<_SmoothMarqueeText> createState() => _SmoothMarqueeTextState();
}

class _SmoothMarqueeTextState extends State<_SmoothMarqueeText> {
  final ScrollController _ctrl = ScrollController();
  bool _running = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _startLoop());
  }

  @override
  void didUpdateWidget(covariant _SmoothMarqueeText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) {
      if (_ctrl.hasClients) _ctrl.jumpTo(0);
    }
  }

  Future<void> _startLoop() async {
    if (_running) return;
    _running = true;
    while (mounted) {
      await Future<void>.delayed(const Duration(milliseconds: 1800));
      if (!mounted || !_ctrl.hasClients) break;
      final max = _ctrl.position.maxScrollExtent;
      if (max <= 4) {
        await Future<void>.delayed(const Duration(seconds: 2));
        continue;
      }
      final ms = (max * 28).round().clamp(1600, 9000);
      await _ctrl.animateTo(
        max,
        duration: Duration(milliseconds: ms),
        curve: Curves.linear,
      );
      if (!mounted) break;
      await Future<void>.delayed(const Duration(milliseconds: 1400));
      if (!mounted || !_ctrl.hasClients) break;
      await _ctrl.animateTo(
        0,
        duration: const Duration(milliseconds: 700),
        curve: Curves.easeOutCubic,
      );
    }
    _running = false;
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      shaderCallback: (rect) => const LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [Colors.white, Colors.white, Colors.transparent],
        stops: [0.0, 0.90, 1.0],
      ).createShader(rect),
      blendMode: BlendMode.dstIn,
      child: SingleChildScrollView(
        controller: _ctrl,
        scrollDirection: Axis.horizontal,
        physics: const NeverScrollableScrollPhysics(),
        child: Padding(
          padding: const EdgeInsets.only(right: 16),
          child: Text(
            widget.text,
            maxLines: 1,
            softWrap: false,
            style: widget.style,
          ),
        ),
      ),
    );
  }
}
