import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';
import '../models/song_profile.dart';

/// Modal dialog to trim, cut, and concatenate multiple video segments for Music Studio Canvas.
/// Features:
/// - Full audio playback during trimming to easily pinpoint and eliminate silent video intros.
/// - Multi-clip concatenation: cut out middle parts, keep front & back, and merge multiple segments.
/// - Real-time seamless playback loop across all concatenated clips.
/// - Ultra-fine timestamp adjustments (100ms precision) and "Set Start at Playhead" for acoustic alignment.
class VideoTrimmerDialog extends StatefulWidget {
  final String? videoPath;
  final String? videoUrl;
  final int? initialStartMs;
  final int? initialEndMs;
  final List<VideoSegment>? initialSegments;

  const VideoTrimmerDialog({
    super.key,
    this.videoPath,
    this.videoUrl,
    this.initialStartMs,
    this.initialEndMs,
    this.initialSegments,
  });

  static Future<Map<String, dynamic>?> show(
    BuildContext context, {
    String? videoPath,
    String? videoUrl,
    int? initialStartMs,
    int? initialEndMs,
    List<VideoSegment>? initialSegments,
  }) async {
    return showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF111116),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => VideoTrimmerDialog(
        videoPath: videoPath,
        videoUrl: videoUrl,
        initialStartMs: initialStartMs,
        initialEndMs: initialEndMs,
        initialSegments: initialSegments,
      ),
    );
  }

  @override
  State<VideoTrimmerDialog> createState() => _VideoTrimmerDialogState();
}

class _VideoTrimmerDialogState extends State<VideoTrimmerDialog> {
  VideoPlayerController? _controller;
  bool _isInit = false;
  String? _error;

  double _totalDurationMs = 1000.0;
  bool _isPlaying = true;
  bool _isMuted = false;
  final double _volume = 1.0;

  // Multi-clip segment list
  final List<VideoSegment> _segments = [];
  int _selectedSegmentIndex = 0;
  bool _playAllConcatenated = true;

  @override
  void initState() {
    super.initState();
    _initVideo();
  }

  Future<void> _initVideo() async {
    try {
      if (widget.videoPath != null && File(widget.videoPath!).existsSync()) {
        _controller = VideoPlayerController.file(File(widget.videoPath!));
      } else if (widget.videoUrl != null && widget.videoUrl!.isNotEmpty) {
        _controller =
            VideoPlayerController.networkUrl(Uri.parse(widget.videoUrl!));
      } else {
        setState(() => _error = 'No valid video source');
        return;
      }

      await _controller!.initialize();
      final totalMs = _controller!.value.duration.inMilliseconds.toDouble();
      if (totalMs <= 0) {
        setState(() => _error = 'Could not detect video duration');
        return;
      }

      _totalDurationMs = totalMs;

      // Populate initial segments
      if (widget.initialSegments != null &&
          widget.initialSegments!.isNotEmpty) {
        _segments.addAll(widget.initialSegments!);
      } else {
        final start = (widget.initialStartMs?.toDouble() ?? 0.0)
            .clamp(0.0, _totalDurationMs - 400.0);
        final end = (widget.initialEndMs?.toDouble() ?? _totalDurationMs)
            .clamp(start + 400.0, _totalDurationMs);
        _segments.add(VideoSegment(startMs: start.toInt(), endMs: end.toInt()));
      }

      // Audio enabled by default so user can hear start of music / silence!
      await _controller!.setVolume(_volume);
      await _controller!
          .seekTo(Duration(milliseconds: _segments.first.startMs));
      await _controller!.play();

      _controller!.addListener(_onControllerTick);

      if (mounted) {
        setState(() {
          _isInit = true;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'Could not load video: $e');
      }
    }
  }

  void _onControllerTick() {
    if (!mounted || _controller == null || !_isInit || _segments.isEmpty) {
      return;
    }
    final curMs = _controller!.value.position.inMilliseconds;

    if (_playAllConcatenated && _segments.length > 1) {
      // Concatenation playback: seamlessly transition through all clips
      final currentSeg = _segments[_selectedSegmentIndex];
      if (curMs >= currentSeg.endMs || curMs < currentSeg.startMs - 250) {
        _selectedSegmentIndex = (_selectedSegmentIndex + 1) % _segments.length;
        final nextSeg = _segments[_selectedSegmentIndex];
        _controller!.seekTo(Duration(milliseconds: nextSeg.startMs));
        if (mounted) setState(() {});
      }
    } else {
      // Loop within the currently selected segment
      final activeSeg =
          _segments[_selectedSegmentIndex.clamp(0, _segments.length - 1)];
      if (curMs >= activeSeg.endMs || curMs < activeSeg.startMs - 250) {
        _controller!.seekTo(Duration(milliseconds: activeSeg.startMs));
      }
    }
  }

  @override
  void dispose() {
    _controller?.removeListener(_onControllerTick);
    _controller?.dispose();
    super.dispose();
  }

  String _formatTime(int ms) {
    final d = Duration(milliseconds: ms);
    final minutes = d.inMinutes.toString().padLeft(2, '0');
    final seconds = (d.inSeconds % 60).toString().padLeft(2, '0');
    final millis = ((d.inMilliseconds % 1000) ~/ 100).toString();
    return '$minutes:$seconds.$millis';
  }

  void _togglePlayPause() {
    if (_controller == null || !_isInit) return;
    setState(() {
      if (_controller!.value.isPlaying) {
        _controller!.pause();
        _isPlaying = false;
      } else {
        _controller!.play();
        _isPlaying = true;
      }
    });
  }

  void _toggleMute() {
    if (_controller == null || !_isInit) return;
    setState(() {
      _isMuted = !_isMuted;
      _controller!.setVolume(_isMuted ? 0.0 : _volume);
    });
  }

  void _updateCurrentSegment(int newStartMs, int newEndMs) {
    if (_segments.isEmpty) return;
    final clampedStart = newStartMs.clamp(0, _totalDurationMs.toInt() - 300);
    final clampedEnd =
        newEndMs.clamp(clampedStart + 300, _totalDurationMs.toInt());

    setState(() {
      _segments[_selectedSegmentIndex] = VideoSegment(
        startMs: clampedStart,
        endMs: clampedEnd,
      );
    });
    _controller?.seekTo(Duration(milliseconds: clampedStart));
  }

  void _addSegment() {
    HapticFeedback.selectionClick();
    final lastEnd = _segments.isNotEmpty ? _segments.last.endMs : 0;
    int nextStart = lastEnd;
    if (nextStart >= _totalDurationMs.toInt() - 1000) {
      nextStart = 0;
    }
    final nextEnd =
        (nextStart + 10000).clamp(nextStart + 500, _totalDurationMs.toInt());

    setState(() {
      _segments.add(VideoSegment(startMs: nextStart, endMs: nextEnd));
      _selectedSegmentIndex = _segments.length - 1;
    });
    _controller?.seekTo(Duration(milliseconds: nextStart));
  }

  void _removeSegment(int index) {
    if (_segments.length <= 1) return;
    HapticFeedback.selectionClick();
    setState(() {
      _segments.removeAt(index);
      if (_selectedSegmentIndex >= _segments.length) {
        _selectedSegmentIndex = _segments.length - 1;
      }
    });
    _controller?.seekTo(
        Duration(milliseconds: _segments[_selectedSegmentIndex].startMs));
  }

  /// Helper to split middle part: keeps front & back, cutting out the middle!
  void _splitAndCutMiddle() {
    if (_segments.isEmpty) return;
    HapticFeedback.mediumImpact();
    final cur = _segments[_selectedSegmentIndex];
    final duration = cur.endMs - cur.startMs;
    if (duration < 2000) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This segment is too short to split.')),
      );
      return;
    }

    final oneThird = (duration / 3).round();
    final frontSeg =
        VideoSegment(startMs: cur.startMs, endMs: cur.startMs + oneThird);
    final backSeg =
        VideoSegment(startMs: cur.endMs - oneThird, endMs: cur.endMs);

    setState(() {
      _segments[_selectedSegmentIndex] = frontSeg;
      _segments.insert(_selectedSegmentIndex + 1, backSeg);
      _selectedSegmentIndex = _selectedSegmentIndex + 1;
    });
    _controller?.seekTo(Duration(milliseconds: backSeg.startMs));

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        backgroundColor: Color(0xFF10B981),
        content: Text(
            'Middle section removed. Front and back segments joined.'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  void _setStartAtPlayhead() {
    if (_controller == null || !_isInit || _segments.isEmpty) return;
    final curPos = _controller!.value.position.inMilliseconds;
    final active = _segments[_selectedSegmentIndex];
    if (curPos < active.endMs - 300) {
      _updateCurrentSegment(curPos, active.endMs);
      HapticFeedback.selectionClick();
    }
  }

  void _setEndAtPlayhead() {
    if (_controller == null || !_isInit || _segments.isEmpty) return;
    final curPos = _controller!.value.position.inMilliseconds;
    final active = _segments[_selectedSegmentIndex];
    if (curPos > active.startMs + 300) {
      _updateCurrentSegment(active.startMs, curPos);
      HapticFeedback.selectionClick();
    }
  }

  int get _totalCombinedDurationMs {
    return _segments.fold(0, (acc, s) => acc + s.durationMs);
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final activeSeg = _segments.isNotEmpty
        ? _segments[_selectedSegmentIndex.clamp(0, _segments.length - 1)]
        : null;
    final curPlayheadMs = _controller?.value.position.inMilliseconds ?? 0;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.90,
      ),
      padding: EdgeInsets.only(
          bottom: bottomInset + 16, top: 12, left: 16, right: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Drag handle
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
          const SizedBox(height: 12),

          // Header
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Row(
                children: [
                  Icon(CupertinoIcons.scissors_alt,
                      color: Color(0xFFA855F7), size: 22),
                  SizedBox(width: 8),
                  Text(
                    'Trim and join video clips',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              IconButton(
                icon: const Icon(CupertinoIcons.xmark_circle_fill,
                    color: Colors.white38),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),

          if (_error != null)
            Container(
              padding: const EdgeInsets.all(16),
              margin: const EdgeInsets.symmetric(vertical: 20),
              decoration: BoxDecoration(
                color: Colors.red.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(_error!,
                  style: const TextStyle(color: Colors.redAccent)),
            )
          else if (!_isInit)
            const Padding(
              padding: EdgeInsets.all(40),
              child:
                  CupertinoActivityIndicator(color: Colors.white, radius: 14),
            )
          else ...[
            // Video Preview Frame with Live Sound Indicator
            Expanded(
              child: ListView(
                shrinkWrap: true,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: Container(
                      constraints: const BoxConstraints(maxHeight: 210),
                      color: Colors.black,
                      child: AspectRatio(
                        aspectRatio: _controller!.value.aspectRatio > 0
                            ? _controller!.value.aspectRatio
                            : 16 / 9,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            VideoPlayer(_controller!),
                            // Tap to play/pause
                            GestureDetector(
                              onTap: _togglePlayPause,
                              behavior: HitTestBehavior.translucent,
                              child: AnimatedOpacity(
                                opacity: _isPlaying ? 0.0 : 1.0,
                                duration: const Duration(milliseconds: 200),
                                child: Container(
                                  width: 50,
                                  height: 50,
                                  decoration: BoxDecoration(
                                    color: Colors.black54,
                                    shape: BoxShape.circle,
                                    border: Border.all(color: Colors.white24),
                                  ),
                                  child: const Icon(CupertinoIcons.play_fill,
                                      color: Colors.white, size: 24),
                                ),
                              ),
                            ),

                            // Top Left: Audio Sound Toggle (Crucial for hearing silent intro)
                            Positioned(
                              top: 8,
                              left: 8,
                              child: GestureDetector(
                                onTap: _toggleMute,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 5),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.75),
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: _isMuted
                                          ? Colors.redAccent
                                              .withValues(alpha: 0.5)
                                          : const Color(0xFF10B981)
                                              .withValues(alpha: 0.6),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        _isMuted
                                            ? CupertinoIcons.speaker_slash_fill
                                            : CupertinoIcons.speaker_2_fill,
                                        color: _isMuted
                                            ? Colors.redAccent
                                            : const Color(0xFF10B981),
                                        size: 13,
                                      ),
                                      const SizedBox(width: 5),
                                      Text(
                                        _isMuted
                                            ? 'Muted'
                                            : 'Audio On',
                                        style: TextStyle(
                                          color: _isMuted
                                              ? Colors.redAccent
                                              : const Color(0xFF10B981),
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),

                            // Top Right: Live Playhead time
                            Positioned(
                              top: 8,
                              right: 8,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(
                                  color: Colors.black87,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  'Time: ${_formatTime(curPlayheadMs)}',
                                  style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.bold),
                                ),
                              ),
                            ),

                            // Bottom Right: Combined duration
                            Positioned(
                              bottom: 8,
                              right: 8,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFA855F7)
                                      .withValues(alpha: 0.85),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  'Total Duration: ${_formatTime(_totalCombinedDurationMs)}',
                                  style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.bold),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                  const SizedBox(height: 12),

                  // Segment List & Concatenation Chips ("Cantum Banyak-banyak")
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Text(
                            'Joined clips (${_segments.length})',
                            style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
                                fontWeight: FontWeight.bold),
                          ),
                          if (_segments.length > 1) ...[
                            const SizedBox(width: 8),
                            GestureDetector(
                              onTap: () {
                                setState(() => _playAllConcatenated =
                                    !_playAllConcatenated);
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 7, vertical: 3),
                                decoration: BoxDecoration(
                                  color: _playAllConcatenated
                                      ? const Color(0xFF10B981)
                                          .withValues(alpha: 0.15)
                                      : Colors.white10,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: _playAllConcatenated
                                        ? const Color(0xFF10B981)
                                            .withValues(alpha: 0.3)
                                        : Colors.white24,
                                  ),
                                ),
                                child: Text(
                                  _playAllConcatenated
                                      ? 'Loop all clips'
                                      : 'Loop this clip',
                                  style: TextStyle(
                                    color: _playAllConcatenated
                                        ? const Color(0xFF10B981)
                                        : Colors.white60,
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      Row(
                        children: [
                          GestureDetector(
                            onTap: _splitAndCutMiddle,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 9, vertical: 4),
                              decoration: BoxDecoration(
                                color:
                                    Colors.blueAccent.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                    color: Colors.blueAccent
                                        .withValues(alpha: 0.3)),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(CupertinoIcons.arrow_right_arrow_left,
                                      size: 11, color: Colors.blueAccent),
                                  SizedBox(width: 4),
                                  Text('Cut Middle',
                                      style: TextStyle(
                                          color: Colors.blueAccent,
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold)),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          GestureDetector(
                            onTap: _addSegment,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 9, vertical: 4),
                              decoration: BoxDecoration(
                                color: const Color(0xFFA855F7)
                                    .withValues(alpha: 0.20),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                    color: const Color(0xFFA855F7)
                                        .withValues(alpha: 0.4)),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(CupertinoIcons.plus_circle_fill,
                                      size: 12, color: Color(0xFFA855F7)),
                                  SizedBox(width: 4),
                                  Text('+ Add clip',
                                      style: TextStyle(
                                          color: Color(0xFFA855F7),
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold)),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),

                  // Horizontal list of clip badges
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: List.generate(_segments.length, (i) {
                        final seg = _segments[i];
                        final isSelected = i == _selectedSegmentIndex;
                        return Container(
                          margin: const EdgeInsets.only(right: 8),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () {
                              setState(() => _selectedSegmentIndex = i);
                              _controller
                                  ?.seekTo(Duration(milliseconds: seg.startMs));
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? const Color(0xFFA855F7)
                                        .withValues(alpha: 0.25)
                                    : Colors.white.withValues(alpha: 0.05),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: isSelected
                                      ? const Color(0xFFA855F7)
                                      : Colors.white.withValues(alpha: 0.10),
                                  width: isSelected ? 1.5 : 1.0,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'Clip ${i + 1}: ${_formatTime(seg.startMs)} → ${_formatTime(seg.endMs)}',
                                    style: TextStyle(
                                      color: isSelected
                                          ? Colors.white
                                          : Colors.white60,
                                      fontSize: 11,
                                      fontWeight: isSelected
                                          ? FontWeight.bold
                                          : FontWeight.normal,
                                    ),
                                  ),
                                  if (_segments.length > 1) ...[
                                    const SizedBox(width: 6),
                                    GestureDetector(
                                      onTap: () => _removeSegment(i),
                                      child: const Icon(CupertinoIcons.xmark,
                                          size: 12, color: Colors.white38),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        );
                      }),
                    ),
                  ),

                  const SizedBox(height: 14),

                  if (activeSeg != null) ...[
                    // Range Slider for Active Clip
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Start (Trim Front)',
                                style: TextStyle(
                                    color: Colors.white54, fontSize: 11)),
                            Text(
                              _formatTime(activeSeg.startMs),
                              style: const TextStyle(
                                  color: Color(0xFFA855F7),
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                        // Nudge Buttons for pinpointing silent intro
                        Row(
                          children: [
                            _buildNudgeBtn('-1s', () {
                              _updateCurrentSegment(
                                  activeSeg.startMs - 1000, activeSeg.endMs);
                            }),
                            const SizedBox(width: 4),
                            _buildNudgeBtn('-100ms', () {
                              _updateCurrentSegment(
                                  activeSeg.startMs - 100, activeSeg.endMs);
                            }),
                            const SizedBox(width: 4),
                            _buildNudgeBtn('+100ms', () {
                              _updateCurrentSegment(
                                  activeSeg.startMs + 100, activeSeg.endMs);
                            }),
                            const SizedBox(width: 4),
                            _buildNudgeBtn('+1s', () {
                              _updateCurrentSegment(
                                  activeSeg.startMs + 1000, activeSeg.endMs);
                            }),
                          ],
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            const Text('End (Trim Back)',
                                style: TextStyle(
                                    color: Colors.white54, fontSize: 11)),
                            Text(
                              _formatTime(activeSeg.endMs),
                              style: const TextStyle(
                                  color: Color(0xFF3B82F6),
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                      ],
                    ),

                    RangeSlider(
                      values: RangeValues(activeSeg.startMs.toDouble(),
                          activeSeg.endMs.toDouble()),
                      min: 0.0,
                      max: _totalDurationMs,
                      activeColor: const Color(0xFFA855F7),
                      inactiveColor: Colors.white12,
                      onChanged: (RangeValues values) {
                        if (values.end - values.start >= 300) {
                          _updateCurrentSegment(
                              values.start.toInt(), values.end.toInt());
                        }
                      },
                    ),

                    // Quick helpers based on audio playhead
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        TextButton.icon(
                          icon: const Icon(CupertinoIcons.arrow_down_to_line,
                              size: 12, color: Color(0xFFA855F7)),
                          label: const Text('Set Start at Playhead',
                              style: TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFFA855F7),
                                  fontWeight: FontWeight.bold)),
                          onPressed: _setStartAtPlayhead,
                        ),
                        TextButton.icon(
                          icon: const Icon(CupertinoIcons.arrow_down_to_line,
                              size: 12, color: Color(0xFF3B82F6)),
                          label: const Text('Set End at Playhead',
                              style: TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFF3B82F6),
                                  fontWeight: FontWeight.bold)),
                          onPressed: _setEndAtPlayhead,
                        ),
                        TextButton(
                          child: const Text('Reset clips',
                              style: TextStyle(
                                  fontSize: 11, color: Colors.white54)),
                          onPressed: () {
                            _updateCurrentSegment(0, _totalDurationMs.toInt());
                          },
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),

            const SizedBox(height: 12),

            // Confirm Button
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFA855F7),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16)),
                  elevation: 0,
                ),
                icon: const Icon(CupertinoIcons.checkmark_alt, size: 18),
                label: Text(
                  _segments.length > 1
                      ? 'Use ${_segments.length} joined clips (${_formatTime(_totalCombinedDurationMs)})'
                      : 'Use this segment (${_formatTime(_totalCombinedDurationMs)})',
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.bold),
                ),
                onPressed: () {
                  Navigator.of(context).pop({
                    'startMs': _segments.first.startMs,
                    'endMs': _segments.last.endMs,
                    'segments': _segments,
                  });
                },
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildNudgeBtn(String label, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
        ),
        child: Text(
          label,
          style: const TextStyle(
              color: Colors.white70, fontSize: 10, fontWeight: FontWeight.bold),
        ),
      ),
    );
  }
}
