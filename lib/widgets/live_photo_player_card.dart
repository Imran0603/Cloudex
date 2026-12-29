import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

/// Interactive Apple-style Live Photo / Android Motion Photo player.
/// Shows the crisp still image with a translucent `LIVE` pill; press & hold
/// (or tap the `LIVE` pill) to play the embedded motion video clip with sound.
class LivePhotoPlayerCard extends StatefulWidget {
  final String photoPath;
  final String videoPath;
  final double width;
  final double height;
  final double borderRadius;

  const LivePhotoPlayerCard({
    super.key,
    required this.photoPath,
    required this.videoPath,
    this.width = 220,
    this.height = 240,
    this.borderRadius = 14,
  });

  @override
  State<LivePhotoPlayerCard> createState() => _LivePhotoPlayerCardState();
}

class _LivePhotoPlayerCardState extends State<LivePhotoPlayerCard> {
  VideoPlayerController? _controller;
  bool _playing = false;
  bool _initializing = false;

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _togglePlayLive() async {
    if (kIsWeb || _initializing) return;
    if (_playing) {
      await _stopPlayback();
      return;
    }

    final videoFile = File(widget.videoPath);
    if (!await videoFile.exists()) return;

    HapticFeedback.lightImpact();
    setState(() => _initializing = true);
    try {
      _controller ??= VideoPlayerController.file(videoFile);
      if (!_controller!.value.isInitialized) {
        await _controller!.initialize();
        _controller!.addListener(_onVideoTick);
      }
      await _controller!.seekTo(Duration.zero);
      await _controller!.play();
      if (mounted) {
        setState(() {
          _playing = true;
          _initializing = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _playing = false;
          _initializing = false;
        });
      }
    }
  }

  void _onVideoTick() {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    if (_playing &&
        !c.value.isPlaying &&
        c.value.position >= c.value.duration &&
        c.value.duration > Duration.zero) {
      if (mounted) setState(() => _playing = false);
    }
  }

  Future<void> _stopPlayback() async {
    try {
      await _controller?.pause();
      await _controller?.seekTo(Duration.zero);
    } catch (_) {}
    if (mounted) setState(() => _playing = false);
  }

  @override
  Widget build(BuildContext context) {
    final hasPhoto = !kIsWeb &&
        widget.photoPath.isNotEmpty &&
        File(widget.photoPath).existsSync();

    return GestureDetector(
      onLongPressStart: (_) => _togglePlayLive(),
      onLongPressEnd: (_) => _stopPlayback(),
      onTap: _togglePlayLive,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(widget.borderRadius),
        child: SizedBox(
          width: widget.width,
          height: widget.height,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (hasPhoto)
                Image.file(File(widget.photoPath), fit: BoxFit.cover)
              else
                Container(
                  color: const Color(0xFF1C1C1E),
                  alignment: Alignment.center,
                  child: const Icon(
                    CupertinoIcons.photo,
                    color: Colors.white54,
                    size: 38,
                  ),
                ),
              if (_playing &&
                  _controller != null &&
                  _controller!.value.isInitialized)
                FittedBox(
                  fit: BoxFit.cover,
                  child: SizedBox(
                    width: _controller!.value.size.width,
                    height: _controller!.value.size.height,
                    child: VideoPlayer(_controller!),
                  ),
                ),
              Positioned(
                left: 8,
                top: 8,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: _playing
                        ? Colors.white.withValues(alpha: 0.90)
                        : Colors.black.withValues(alpha: 0.56),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        CupertinoIcons.circle_grid_hex,
                        size: 12,
                        color: _playing ? Colors.black : Colors.white,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        _playing ? 'LIVE' : 'LIVE',
                        style: TextStyle(
                          color: _playing ? Colors.black : Colors.white,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (!_playing)
                Positioned(
                  right: 8,
                  bottom: 8,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.52),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: const Text(
                      'Tap / Hold',
                      style: TextStyle(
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
    );
  }
}
