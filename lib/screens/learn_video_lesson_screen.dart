import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:video_player/video_player.dart';
import '../models/quiz_learning_model.dart';
import '../services/btx_package_service.dart';
import '../services/cloud_state.dart';
import '../services/hf_service.dart';
import '../services/learn_service.dart';
import '../theme/learn_design_system.dart';

/// Video Lesson Experience (Task 7 / Section 8).
/// Supports streaming playback, play/pause, seek bar, playback speed,
/// full-screen mode, resume from last position, video progress tracking,
/// optional subtitles, chapter markers, and Next Lesson navigation.
class LearnVideoLessonScreen extends StatefulWidget {
  final LearningTopic course;
  final LearnChapter chapter;
  final int initialVideoIndex;
  final VoidCallback? onNextChapterActivity;

  const LearnVideoLessonScreen({
    super.key,
    required this.course,
    required this.chapter,
    this.initialVideoIndex = 0,
    this.onNextChapterActivity,
  });

  @override
  State<LearnVideoLessonScreen> createState() => _LearnVideoLessonScreenState();
}

class _LearnVideoLessonScreenState extends State<LearnVideoLessonScreen> {
  static const List<double> _speeds = [0.75, 1.0, 1.25, 1.5, 2.0];

  late int _videoIndex;
  int _segmentIndex = 0;
  bool _advancingSegment = false;
  VideoPlayerController? _controller;
  bool _isInitialized = false;
  bool _hasError = false;
  String? _errorMessage;
  double _playbackSpeed = 1.0;
  bool _subtitlesEnabled = true;
  bool _isFullScreen = false;
  int _lastSavedSecond = -1;

  List<LearnVideoLesson> get _videos {
    final validChapterVideos = widget.chapter.videoLessons
        .where((v) => v.videoUrl.trim().isNotEmpty)
        .toList();
    if (validChapterVideos.isNotEmpty) {
      return validChapterVideos;
    }
    if (widget.course.videoUrl.trim().isNotEmpty) {
      return [
        LearnVideoLesson(
          id: '${widget.chapter.id}_vid_default',
          title: '${widget.chapter.title} — Lecture',
          description: widget.chapter.description.isNotEmpty
              ? widget.chapter.description
              : widget.course.summary,
          videoUrl: widget.course.videoUrl,
          durationLabel: widget.course.videoDuration,
        ),
      ];
    }
    return const [];
  }

  LearnVideoLesson get _activeVideo {
    if (_videos.isEmpty) {
      return const LearnVideoLesson(
        id: '',
        title: 'Video Unavailable',
        description: '',
        videoUrl: '',
      );
    }
    return _videos[_videoIndex.clamp(0, _videos.length - 1)];
  }

  @override
  void initState() {
    super.initState();
    _videoIndex = _videos.isEmpty
        ? 0
        : widget.initialVideoIndex.clamp(0, _videos.length - 1);
    LearnService.instance.recordCourseAccess(
      widget.course.id,
      chapterId: widget.chapter.id,
      activityType: 'video',
    );
    _initializeVideoPlayer();
  }

  @override
  void dispose() {
    _saveCurrentPosition();
    _controller?.removeListener(_onVideoTick);
    _controller?.dispose();
    if (_isFullScreen) {
      SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    }
    super.dispose();
  }

  Future<void> _initializeVideoPlayer() async {
    _controller?.removeListener(_onVideoTick);
    await _controller?.dispose();
    if (!mounted) return;
    setState(() {
      _isInitialized = false;
      _hasError = false;
      _errorMessage = null;
    });

    final segs = _activeVideo.effectiveSegments;
    final rawUrl = segs.isNotEmpty
        ? segs[_segmentIndex.clamp(0, segs.length - 1)].trim()
        : _activeVideo.videoUrl.trim();
    _advancingSegment = false;
    if (_videos.isEmpty || rawUrl.isEmpty) {
      setState(() {
        _hasError = true;
        _errorMessage =
            'Video unavailable — no video lesson is included in this chapter.';
      });
      return;
    }

    try {
      String streamUrl = rawUrl;
      final isRemote =
          streamUrl.startsWith('http://') || streamUrl.startsWith('https://');
      final lowerPath = streamUrl.split('?').first.toLowerCase();
      final isPlayableExt =
          lowerPath.endsWith('.mp4') || lowerPath.endsWith('.webm');

      late final VideoPlayerController ctrl;
      if (isRemote) {
        if (streamUrl.contains('huggingface.co')) {
          final cloud = Provider.of<CloudState>(context, listen: false);
          streamUrl = await HfService.getDirectMediaUrl(
            streamUrl,
            token: cloud.hfToken,
          );
        }
        ctrl = VideoPlayerController.networkUrl(Uri.parse(streamUrl));
      } else {
        if (!isPlayableExt) {
          setState(() {
            _hasError = true;
            _errorMessage =
                'Unsupported video format ($streamUrl). Only MP4 and WebM files are playable.';
          });
          return;
        }
        final localFile = await BtxPackageService.resolveLocalMediaFile(
          packageId: widget.course.packageId,
          relativePath: streamUrl,
        );
        if (localFile == null || !await localFile.exists() || await localFile.length() == 0) {
          if (!mounted) return;
          setState(() {
            _hasError = true;
            _errorMessage =
                'Video unavailable — the media file "$streamUrl" is missing or empty in this package.';
          });
          return;
        }
        ctrl = VideoPlayerController.file(localFile);
      }

      await ctrl.initialize();
      await ctrl.setPlaybackSpeed(_playbackSpeed);

      final resumeSec =
          LearnService.instance.videoResumePosition(_activeVideo.id);
      if (resumeSec > 2 &&
          resumeSec < ctrl.value.duration.inSeconds - 3) {
        await ctrl.seekTo(Duration(seconds: resumeSec));
      }

      ctrl.addListener(_onVideoTick);
      if (!mounted) {
        await ctrl.dispose();
        return;
      }
      setState(() {
        _controller = ctrl;
        _isInitialized = true;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _hasError = true;
        _errorMessage = 'Could not load video stream: $e';
      });
    }
  }

  void _onVideoTick() {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized || !mounted) return;
    final posSec = ctrl.value.position.inSeconds;
    final durSec = ctrl.value.duration.inSeconds;
    final segs = _activeVideo.effectiveSegments;
    if (!_advancingSegment &&
        segs.length > 1 &&
        _segmentIndex + 1 < segs.length &&
        ctrl.value.duration > Duration.zero &&
        ctrl.value.position >=
            ctrl.value.duration - const Duration(milliseconds: 250)) {
      _advancingSegment = true;
      _segmentIndex++;
      _initializeVideoPlayer().then((_) => _controller?.play());
      return;
    }
    if ((posSec - _lastSavedSecond).abs() >= 5) {
      _lastSavedSecond = posSec;
      LearnService.instance.updateVideoProgress(
        widget.course.id,
        widget.chapter.id,
        _activeVideo.id,
        positionSeconds: posSec,
        durationSeconds: durSec,
      );
    }
    setState(() {});
  }

  void _saveCurrentPosition() {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    LearnService.instance.updateVideoProgress(
      widget.course.id,
      widget.chapter.id,
      _activeVideo.id,
      positionSeconds: ctrl.value.position.inSeconds,
      durationSeconds: ctrl.value.duration.inSeconds,
    );
  }

  void _togglePlayPause() {
    final ctrl = _controller;
    if (ctrl == null || !_isInitialized) return;
    HapticFeedback.selectionClick();
    setState(() {
      if (ctrl.value.isPlaying) {
        ctrl.pause();
      } else {
        ctrl.play();
      }
    });
  }

  Future<void> _seekToSeconds(int seconds) async {
    final ctrl = _controller;
    if (ctrl == null || !_isInitialized) return;
    HapticFeedback.selectionClick();
    await ctrl.seekTo(Duration(seconds: seconds.clamp(0, ctrl.value.duration.inSeconds)));
    setState(() {});
  }

  Future<void> _cyclePlaybackSpeed() async {
    final idx = _speeds.indexOf(_playbackSpeed);
    final next = _speeds[(idx + 1) % _speeds.length];
    HapticFeedback.selectionClick();
    setState(() => _playbackSpeed = next);
    await _controller?.setPlaybackSpeed(next);
  }

  void _toggleFullScreen() {
    HapticFeedback.selectionClick();
    setState(() => _isFullScreen = !_isFullScreen);
    if (_isFullScreen) {
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    } else {
      SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    }
  }

  String _formatDuration(Duration d) {
    final mins = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final secs = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    if (d.inHours > 0) {
      return '${d.inHours}:$mins:$secs';
    }
    return '$mins:$secs';
  }

  String? _activeSubtitleText() {
    if (!_subtitlesEnabled || _controller == null || !_isInitialized) {
      return null;
    }
    final sec = _controller!.value.position.inSeconds;
    for (final line in _activeVideo.subtitles) {
      if (sec >= line.startSeconds && sec <= line.endSeconds) {
        return line.text;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final learn = LearnService.instance;
    final isCompleted = learn.isLessonCompleted(_activeVideo.id);
    final pos = _controller?.value.position ?? Duration.zero;
    final dur = _controller?.value.duration ?? const Duration(minutes: 5);
    final maxSeconds = dur.inSeconds > 0 ? dur.inSeconds.toDouble() : 1.0;
    final curSeconds = pos.inSeconds.toDouble().clamp(0.0, maxSeconds);
    final subtitle = _activeSubtitleText();

    if (_isFullScreen) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Stack(
            children: [
              Center(child: _buildVideoViewport(c, subtitle)),
              Positioned(
                top: 12,
                left: 16,
                child: CupertinoButton(
                  padding: const EdgeInsets.all(8),
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(99),
                  onPressed: _toggleFullScreen,
                  child: const Icon(
                    CupertinoIcons.fullscreen_exit,
                    color: Colors.white,
                    size: 20,
                  ),
                ),
              ),
              Positioned(
                left: 16,
                right: 16,
                bottom: 12,
                child: _buildPlayerControlsCard(c, pos, dur, curSeconds, maxSeconds),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: c.background,
      appBar: CupertinoNavigationBar(
        backgroundColor: c.surface.withValues(alpha: 0.92),
        border: Border(bottom: BorderSide(color: c.border, width: 0.7)),
        leading: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => Navigator.of(context).pop(),
          child: Icon(CupertinoIcons.back, color: c.textPrimary),
        ),
        middle: Text(
          'Video Lesson',
          style: TextStyle(color: c.textPrimary, fontWeight: FontWeight.w600),
        ),
        trailing: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => LearnThemeSelectorSheet.show(context),
          child: Icon(
            c.isDark ? CupertinoIcons.moon_stars : CupertinoIcons.sun_max,
            color: c.textSecondary,
            size: 19,
          ),
        ),
      ),
      body: ListView(
        physics: const BouncingScrollPhysics(),
        padding: LearnResponsive.horizontalPadding(context)
            .copyWith(top: 20, bottom: 90),
        children: [
          // Video Viewport
          ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: _buildVideoViewport(c, subtitle),
            ),
          ),
          const SizedBox(height: 12),

          // Player Controls Bar
          _buildPlayerControlsCard(c, pos, dur, curSeconds, maxSeconds),

          const SizedBox(height: 20),

          // Lesson Title & Metadata
          Row(
            children: [
              LearnPillBadge(
                label: 'Chapter ${widget.chapter.number}',
                icon: CupertinoIcons.film,
              ),
              const SizedBox(width: 8),
              LearnPillBadge(
                label: _activeVideo.durationLabel,
                icon: CupertinoIcons.clock,
                color: c.textSecondary,
                backgroundColor: c.surfaceSecondary,
              ),
              if (isCompleted) ...[
                const SizedBox(width: 8),
                LearnPillBadge(
                  label: 'Completed',
                  icon: CupertinoIcons.checkmark_circle_fill,
                  color: c.success,
                  backgroundColor: c.successSoft,
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          Text(_activeVideo.title, style: LearnTypography.sectionTitle(c)),
          if (_activeVideo.description.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(_activeVideo.description, style: LearnTypography.subtitle(c)),
          ],

          // Multiple Videos Selector (if chapter has >1 video)
          if (_videos.length > 1) ...[
            const LearnSectionHeader(title: 'Chapter Videos'),
            for (int i = 0; i < _videos.length; i++) ...[
              LearnSurface(
                onTap: () {
                  if (_videoIndex == i) return;
                  _saveCurrentPosition();
                  setState(() => _videoIndex = i);
                  _initializeVideoPlayer();
                },
                backgroundColor:
                    _videoIndex == i ? c.accentSoft : c.surface,
                borderColor: _videoIndex == i ? c.accent : c.border,
                child: Row(
                  children: [
                    Icon(
                      CupertinoIcons.play_circle_fill,
                      color: _videoIndex == i ? c.accent : c.textSecondary,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        _videos[i].title,
                        style: LearnTypography.title(c).copyWith(fontSize: 15),
                      ),
                    ),
                    Text(
                      _videos[i].durationLabel,
                      style: LearnTypography.caption(c),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],
          ],

          // Chapter Timestamp Markers
          if (_activeVideo.markers.isNotEmpty) ...[
            const LearnSectionHeader(
              title: 'Chapter Markers',
              subtitle: 'Tap any timestamp to jump directly to that topic',
            ),
            LearnSurface(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (int i = 0; i < _activeVideo.markers.length; i++) ...[
                    if (i > 0) Divider(color: c.divider, height: 1),
                    InkWell(
                      onTap: () => _seekToSeconds(
                          _activeVideo.markers[i].timestampSeconds),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 13),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 9, vertical: 4),
                              decoration: BoxDecoration(
                                color: c.accentSoft,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                _activeVideo.markers[i].formattedTimestamp,
                                style: LearnTypography.mono(c).copyWith(
                                  color: c.accent,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Text(
                                _activeVideo.markers[i].title,
                                style: TextStyle(
                                  color: c.textPrimary,
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                            Icon(
                              CupertinoIcons.play_fill,
                              size: 14,
                              color: c.textMuted,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],

          const SizedBox(height: 24),

          // Next Lesson / Complete Video Button
          SizedBox(
            width: double.infinity,
            child: CupertinoButton(
              color: c.accent,
              borderRadius: BorderRadius.circular(14),
              padding: const EdgeInsets.symmetric(vertical: 15),
              onPressed: () async {
                HapticFeedback.mediumImpact();
                final navigator = Navigator.of(context);
                final messenger = ScaffoldMessenger.of(context);
                await LearnService.instance.updateVideoProgress(
                  widget.course.id,
                  widget.chapter.id,
                  _activeVideo.id,
                  positionSeconds: dur.inSeconds > 0 ? dur.inSeconds : 300,
                  durationSeconds: dur.inSeconds > 0 ? dur.inSeconds : 300,
                );
                if (!mounted) return;
                if (widget.onNextChapterActivity != null) {
                  navigator.pop();
                  widget.onNextChapterActivity!();
                } else {
                  messenger.showSnackBar(
                    const SnackBar(
                      content: Text('Video lesson marked complete (+25 XP).'),
                    ),
                  );
                  setState(() {});
                }
              },
              child: const Text(
                'Complete Video & Continue to Next Lesson',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVideoViewport(LearnColors c, String? subtitle) {
    if (_hasError) {
      final isRemote = _activeVideo.videoUrl.trim().startsWith('http://') ||
          _activeVideo.videoUrl.trim().startsWith('https://');
      return Container(
        color: Colors.black87,
        padding: const EdgeInsets.all(20),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(CupertinoIcons.exclamationmark_triangle,
                  color: c.warning, size: 32),
              const SizedBox(height: 10),
              Text(
                _errorMessage ?? 'Video unavailable — media file is missing.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, fontSize: 13),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  if (isRemote)
                    CupertinoButton(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 8),
                      color: c.accent,
                      onPressed: _initializeVideoPlayer,
                      child: const Text(
                        'Retry Stream',
                        style: TextStyle(color: Colors.white, fontSize: 13),
                      ),
                    ),
                  CupertinoButton(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 8),
                    color: Colors.white24,
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text(
                      'Back to Chapter',
                      style: TextStyle(color: Colors.white, fontSize: 13),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    if (!_isInitialized || _controller == null) {
      return Container(
        color: Colors.black87,
        child: const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CupertinoActivityIndicator(color: Colors.white, radius: 14),
              SizedBox(height: 10),
              Text(
                'Connecting to stream...',
                style: TextStyle(color: Colors.white70, fontSize: 12.5),
              ),
            ],
          ),
        ),
      );
    }

    return Stack(
      alignment: Alignment.center,
      children: [
        VideoPlayer(_controller!),
        GestureDetector(
          onTap: _togglePlayPause,
          behavior: HitTestBehavior.opaque,
          child: AnimatedOpacity(
            opacity: _controller!.value.isPlaying ? 0.0 : 0.88,
            duration: const Duration(milliseconds: 220),
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.55),
                shape: BoxShape.circle,
              ),
              child: Icon(
                _controller!.value.isPlaying
                    ? CupertinoIcons.pause_fill
                    : CupertinoIcons.play_fill,
                color: Colors.white,
                size: 30,
              ),
            ),
          ),
        ),
        if (subtitle != null && subtitle.isNotEmpty)
          Positioned(
            left: 16,
            right: 16,
            bottom: 14,
            child: Center(
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  subtitle,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12.5,
                    height: 1.35,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildPlayerControlsCard(
    LearnColors c,
    Duration pos,
    Duration dur,
    double curSeconds,
    double maxSeconds,
  ) {
    return LearnSurface(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Text(_formatDuration(pos), style: LearnTypography.mono(c).copyWith(fontSize: 12)),
              Expanded(
                child: Slider(
                  value: curSeconds,
                  min: 0.0,
                  max: maxSeconds,
                  onChanged: (v) => _seekToSeconds(v.round()),
                ),
              ),
              Text(_formatDuration(dur), style: LearnTypography.mono(c).copyWith(fontSize: 12)),
            ],
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  IconButton(
                    tooltip: 'Rewind 10s',
                    onPressed: () =>
                        _seekToSeconds((curSeconds - 10).round()),
                    icon: Icon(CupertinoIcons.gobackward_10,
                        color: c.textPrimary, size: 20),
                  ),
                  IconButton(
                    tooltip: _controller?.value.isPlaying == true
                        ? 'Pause'
                        : 'Play',
                    onPressed: _togglePlayPause,
                    icon: Icon(
                      _controller?.value.isPlaying == true
                          ? CupertinoIcons.pause_solid
                          : CupertinoIcons.play_arrow_solid,
                      color: c.accent,
                      size: 24,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Forward 10s',
                    onPressed: () =>
                        _seekToSeconds((curSeconds + 10).round()),
                    icon: Icon(CupertinoIcons.goforward_10,
                        color: c.textPrimary, size: 20),
                  ),
                ],
              ),
              Row(
                children: [
                  // Playback Speed Pill
                  GestureDetector(
                    onTap: _cyclePlaybackSpeed,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: c.surfaceSecondary,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: c.border),
                      ),
                      child: Text(
                        '${_playbackSpeed}x',
                        style: TextStyle(
                          color: c.textPrimary,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Subtitles Toggle
                  IconButton(
                    tooltip: 'Toggle Subtitles',
                    onPressed: () =>
                        setState(() => _subtitlesEnabled = !_subtitlesEnabled),
                    icon: Icon(
                      CupertinoIcons.captions_bubble,
                      color: _subtitlesEnabled ? c.accent : c.textMuted,
                      size: 20,
                    ),
                  ),
                  // Fullscreen Toggle
                  IconButton(
                    tooltip: 'Full Screen',
                    onPressed: _toggleFullScreen,
                    icon: Icon(
                      _isFullScreen
                          ? CupertinoIcons.fullscreen_exit
                          : CupertinoIcons.fullscreen,
                      color: c.textPrimary,
                      size: 19,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

