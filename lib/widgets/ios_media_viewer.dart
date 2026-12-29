import 'dart:async';
import 'dart:io';
import 'dart:ui';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:video_player/video_player.dart';
import 'package:share_plus/share_plus.dart';
import 'package:intl/intl.dart';
import '../models/cloud_file.dart';
import '../services/cloud_op_queue.dart';
import '../services/cloud_state.dart';
import '../services/hf_service.dart';
import '../services/local_video_cache_proxy.dart';
import '../services/media_cache_service.dart';
import '../theme/app_theme.dart';
import 'ai_ask_dialog.dart';
import 'ai_smart_name_dialog.dart';
import 'liquid_glass.dart';
import 'marquee_text.dart';
import 'video_thumbnail_widget.dart';

/// Full-screen iOS-style Media Viewer & Player
/// Features:
/// - Pinch-to-zoom & Double-tap zoom for Photos
/// - Double-tap screen sides for +/- 10s skip
/// - Slide/Drag across screen to scrub video time
/// - Frosted glass iOS controls with auto-hide
/// - Complete Info, Edit (Rename/Move/Vault), Delete, & Share capabilities
class IOSMediaViewer extends StatefulWidget {
  final CloudFile file;
  final String hfToken;
  final CloudState state;
  final List<CloudFile>? playlist;
  final int initialIndex;

  const IOSMediaViewer({
    super.key,
    required this.file,
    required this.hfToken,
    required this.state,
    this.playlist,
    this.initialIndex = 0,
  });

  @override
  State<IOSMediaViewer> createState() => _IOSMediaViewerState();
}

class _IOSMediaViewerState extends State<IOSMediaViewer>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  late CloudFile _currentFile;
  late List<CloudFile> _playlist;
  late int _currentIndex;
  late PageController _pageController;
  bool _showControls = true;

  // Video Player state
  VideoPlayerController? _videoController;
  String? _activeProxyUrlToCleanup;
  bool _disposed = false;
  bool _isVideoInitialized = false;
  bool _isVideoLoading = false;
  double _downloadProgress = 0.0;
  String _loadingMessage = 'Loading media...';
  String? _videoError;
  double _playbackSpeed = 1.0;
  bool _userPaused = false;
  bool _wasBuffering = false;

  // Double tap skip animation & long-press 2x speed & video pinch zoom
  bool _showLeftSkipRipple = false;
  bool _showRightSkipRipple = false;
  bool _isHolding2x = false;
  final TransformationController _videoTransformCtrl =
      TransformationController();
  bool _isVideoZoomed = false;

  // Photo Zoom & Pan
  final TransformationController _photoTransformController =
      TransformationController();
  late AnimationController _zoomAnimController;
  Animation<Matrix4>? _zoomAnimation;
  int _activePointers = 0;
  double _currentScale = 1.0;
  bool _isZoomed = false;

  // Swipe-down to dismiss
  double _verticalDragOffset = 0.0;
  bool _resumeVideoOnAppReturn = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _playlist = (widget.playlist != null && widget.playlist!.isNotEmpty)
        ? List<CloudFile>.from(widget.playlist!)
        : [widget.file];
    var resolvedIndex = widget.initialIndex.clamp(0, _playlist.length - 1);
    if (resolvedIndex == 0 &&
        _playlist.length > 1 &&
        _playlist[0].id != widget.file.id &&
        _playlist[0].path != widget.file.path) {
      final matchIdx = _playlist.indexWhere(
        (f) => f.id == widget.file.id || f.path == widget.file.path,
      );
      if (matchIdx >= 0) resolvedIndex = matchIdx;
    }
    _currentIndex = resolvedIndex;
    _currentFile = _playlist[_currentIndex];
    _pageController = PageController(initialPage: _currentIndex);

    _zoomAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
    )..addListener(() {
        if (_zoomAnimation != null) {
          _photoTransformController.value = _zoomAnimation!.value;
        }
      });

    _photoTransformController.addListener(() {
      _currentScale = _photoTransformController.value.getMaxScaleOnAxis();
    });

    if (_currentFile.isVideo) {
      _initVideoPlayer(_currentFile);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_disposed) {
        widget.state.recordFileOpened(_currentFile);
      }
    });
  }

  Future<void> _safeDisposeVideoController({
    bool resetUiState = false,
    bool deleteAllTempCache = false,
  }) async {
    final oldController = _videoController;
    final urlToClean = _activeProxyUrlToCleanup;
    _videoController = null;
    _activeProxyUrlToCleanup = null;
    LocalVideoCacheProxy.instance.pausePrefetch();
    if (resetUiState && mounted && !_disposed) {
      setState(() {
        _isVideoInitialized = false;
        _isVideoLoading = false;
      });
    }
    if (oldController != null) {
      try {
        await oldController.pause();
      } catch (_) {}
      try {
        await oldController.dispose();
      } catch (_) {}
    }
    if (deleteAllTempCache) {
      await LocalVideoCacheProxy.instance.clearAllCache();
    } else if (urlToClean != null && urlToClean.isNotEmpty) {
      await LocalVideoCacheProxy.instance.clearCacheForUrl(urlToClean);
    }
  }

  Future<void> _initVideoPlayer(CloudFile file,
      {bool forceDownloadFirst = false}) async {
    await _safeDisposeVideoController();

    if (!mounted) return;
    setState(() {
      _isVideoLoading = true;
      _isVideoInitialized = false;
      _videoError = null;
      _downloadProgress = 0.0;
      _loadingMessage =
          forceDownloadFirst ? 'Downloading video...' : 'Loading media...';
    });

    final readableUrl =
        CloudOpQueue.instance.resolveReadableUrl(file.downloadUrl);

    try {
      // 0. Handle local file:// URLs (e.g. offline pending uploads) directly
      if (!kIsWeb && readableUrl.startsWith('file://')) {
        final localUriFile = File.fromUri(Uri.parse(readableUrl));
        if (await localUriFile.exists()) {
          final controller = VideoPlayerController.file(
            localUriFile,
            videoPlayerOptions: VideoPlayerOptions(mixWithOthers: false),
          );
          await controller.initialize();
          if (!mounted || _disposed || _currentFile.path != file.path) {
            await controller.dispose();
            return;
          }
          _videoController = controller;
          if (mounted) {
            setState(() {
              _isVideoInitialized = true;
              _isVideoLoading = false;
            });
            _userPaused = false;
            _wasBuffering = false;
            controller.play();
          }
          return;
        }
      }

      // 1. Check if already locally cached for instant offline playback
      final cachedFile = await MediaCacheService().getCachedFile(
        readableUrl,
        expectedSize: file.size,
      );

      VideoPlayerController? controller;

      if (!forceDownloadFirst &&
          cachedFile != null &&
          await cachedFile.exists()) {
        controller = VideoPlayerController.file(
          cachedFile,
          videoPlayerOptions: VideoPlayerOptions(mixWithOthers: false),
        );
        await controller.initialize();
      } else if (forceDownloadFirst) {
        final downloadedFile = await MediaCacheService().getOrDownloadMedia(
          downloadUrl: readableUrl,
          token: widget.hfToken,
          expectedSize: file.size,
          onProgress: (progress) {
            if (mounted) {
              setState(() {
                _downloadProgress = progress;
              });
            }
          },
        );
        if (downloadedFile != null && await downloadedFile.exists()) {
          controller = VideoPlayerController.file(
            downloadedFile,
            videoPlayerOptions: VideoPlayerOptions(mixWithOthers: false),
          );
          await controller.initialize();
        } else {
          throw Exception('Could not download the video file.');
        }
      } else {
        // Direct progressive CDN streaming via native ExoPlayer first:
        // uses a single persistent HTTP/2 connection + native Range requests +
        // ExoPlayer's adaptive buffer (eliminates 256 KB proxy round-trip stalls).
        setState(() {
          _loadingMessage = 'Connecting stream...';
        });

        Map<String, String> headersFor(String url) {
          final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
          if (host == '127.0.0.1' || host == 'localhost') {
            return const <String, String>{};
          }
          final isHfMainHost =
              host == 'huggingface.co' || host.endsWith('.huggingface.co');
          if (isHfMainHost &&
              !host.contains('cdn-lfs') &&
              widget.hfToken.isNotEmpty) {
            return {'Authorization': 'Bearer ${widget.hfToken.trim()}'};
          }
          return const <String, String>{};
        }

        Future<VideoPlayerController> openNetworkController(String url) async {
          final c = VideoPlayerController.networkUrl(
            Uri.parse(url),
            httpHeaders: headersFor(url),
            videoPlayerOptions: VideoPlayerOptions(mixWithOthers: false),
          );
          try {
            await c.initialize().timeout(const Duration(seconds: 18));
            return c;
          } catch (_) {
            try {
              await c.dispose();
            } catch (_) {}
            rethrow;
          }
        }

        final directCdnUrl = await HfService.getDirectMediaUrl(
          readableUrl,
          token: widget.hfToken,
        );
        try {
          controller = await openNetworkController(directCdnUrl);
        } catch (_) {
          // Fallback 1: refresh signed CDN URL
          HfService.invalidateDirectUrl(readableUrl, token: widget.hfToken);
          final freshUrl = await HfService.getDirectMediaUrl(
            readableUrl,
            token: widget.hfToken,
          );
          try {
            controller = await openNetworkController(freshUrl);
          } catch (_) {
            // Fallback 2: local block-cache proxy
            _activeProxyUrlToCleanup = readableUrl;
            final proxyUrl = await LocalVideoCacheProxy.instance.proxyUrlFor(
              originalUrl: readableUrl,
              hfToken: widget.hfToken,
              knownSize: file.size,
            );
            controller = await openNetworkController(proxyUrl);
          }
        }
      }

      if (!mounted || _disposed || _currentFile.path != file.path) {
        try {
          await controller.dispose();
        } catch (_) {}
        return;
      }

      final activeController = controller;
      _videoController = activeController;

      activeController.addListener(() {
        if (!mounted || _disposed || _videoController != activeController) return;
        final v = activeController.value;
        final dur = v.duration;
        final isEnded = v.isCompleted ||
            (dur > Duration.zero &&
                v.position >= dur - const Duration(milliseconds: 250));
        if (isEnded) {
          _userPaused = true;
          _wasBuffering = false;
          if (v.isPlaying) {
            activeController.pause();
          }
          if (!_showControls) {
            setState(() => _showControls = true);
          }
          return;
        }
        // Only auto-resume when recovering from mid-stream buffering and the user
        // did NOT explicitly pause playback (fixes video unable to pause!).
        if (v.isBuffering) {
          _wasBuffering = true;
        } else if (_wasBuffering) {
          _wasBuffering = false;
          if (!v.isPlaying && !_userPaused && _isVideoInitialized) {
            activeController.play();
          }
        }
        if (v.hasError) {
          HfService.invalidateDirectUrl(file.downloadUrl,
              token: widget.hfToken);
        }
      });

      if (mounted) {
        setState(() {
          _isVideoInitialized = true;
          _isVideoLoading = false;
        });
        _userPaused = false;
        _wasBuffering = false;
        activeController.play();
      }
    } catch (e) {
      HfService.invalidateDirectUrl(file.downloadUrl, token: widget.hfToken);
      debugPrint('Video init error: $e');
      if (mounted) {
        setState(() {
          _isVideoLoading = false;
          _isVideoInitialized = false;
          _videoError =
              'Could not play this media. Download it first or use a supported format.';
        });
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final vc = _videoController;
    if (vc == null || !vc.value.isInitialized) return;
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      if (vc.value.isPlaying) {
        _resumeVideoOnAppReturn = true;
        vc.pause();
        if (mounted) setState(() {});
      }
    } else if (state == AppLifecycleState.resumed) {
      if (_resumeVideoOnAppReturn && !_userPaused) {
        _resumeVideoOnAppReturn = false;
        vc.play();
        if (mounted) setState(() {});
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _disposed = true;
    LocalVideoCacheProxy.instance.pausePrefetch();
    _pageController.dispose();
    unawaited(_safeDisposeVideoController(deleteAllTempCache: true));
    _zoomAnimController.dispose();
    _photoTransformController.dispose();
    _videoTransformCtrl.dispose();
    super.dispose();
  }

  void _toggleControls() {
    setState(() {
      _showControls = !_showControls;
    });
  }

  void _handlePageChanged(int newIndex) {
    if (newIndex == _currentIndex) return;

    _safeDisposeVideoController();

    _photoTransformController.value = Matrix4.identity();
    _currentScale = 1.0;
    _isZoomed = false;

    setState(() {
      _currentIndex = newIndex;
      _currentFile = _playlist[newIndex];
      _showLeftSkipRipple = false;
      _showRightSkipRipple = false;
    });

    if (_currentFile.isVideo) {
      _initVideoPlayer(_currentFile);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_disposed) {
        widget.state.recordFileOpened(_currentFile);
      }
    });
  }

  // Smoothly reset zoom back to identity (1.0 scale, centered)
  void _resetZoomAnimation() {
    final currentMatrix = _photoTransformController.value;
    if (currentMatrix == Matrix4.identity()) {
      if (_isZoomed) {
        setState(() {
          _isZoomed = false;
          _currentScale = 1.0;
        });
      }
      return;
    }

    _zoomAnimation = Matrix4Tween(
      begin: currentMatrix,
      end: Matrix4.identity(),
    ).animate(CurvedAnimation(
      parent: _zoomAnimController,
      curve: Curves.easeOutCubic,
    ));

    _zoomAnimController.forward(from: 0).then((_) {
      if (mounted) {
        setState(() {
          _photoTransformController.value = Matrix4.identity();
          _currentScale = 1.0;
          _isZoomed = false;
        });
      }
    });
  }

  // Double tap to skip 10 seconds (video)
  void _skipSeconds(int seconds) {
    if (_videoController == null || !_isVideoInitialized) return;
    final current = _videoController!.value.position;
    final total = _videoController!.value.duration;
    final target = (current + Duration(seconds: seconds));
    final clamped = target < Duration.zero
        ? Duration.zero
        : target > total
            ? total
            : target;

    _videoController!.seekTo(clamped);

    if (seconds < 0) {
      setState(() => _showLeftSkipRipple = true);
      Future.delayed(const Duration(milliseconds: 650), () {
        if (mounted) setState(() => _showLeftSkipRipple = false);
      });
    } else {
      setState(() => _showRightSkipRipple = true);
      Future.delayed(const Duration(milliseconds: 650), () {
        if (mounted) setState(() => _showRightSkipRipple = false);
      });
    }
  }

  // Double tap zoom for photos: smoothly zoom into tapped focal point (clamped to full viewport), or reset to normal
  void _handlePhotoDoubleTap(TapDownDetails details) {
    if (_zoomAnimController.isAnimating) return;

    final currentScale = _photoTransformController.value.getMaxScaleOnAxis();
    if (currentScale > 1.05) {
      _resetZoomAnimation();
      return;
    }

    final viewport = MediaQuery.of(context).size;
    const double targetScale = 2.6;
    final tap = details.localPosition;

    // Keep the tapped point centered while clamping cleanly inside full-screen bounds
    final rawDx = (viewport.width / 2) - (tap.dx * targetScale);
    final rawDy = (viewport.height / 2) - (tap.dy * targetScale);
    final minDx = viewport.width * (1 - targetScale);
    final minDy = viewport.height * (1 - targetScale);
    final clampedDx = rawDx.clamp(minDx, 0.0);
    final clampedDy = rawDy.clamp(minDy, 0.0);

    final targetMatrix = Matrix4.identity()
      ..translateByDouble(clampedDx, clampedDy, 0.0, 1.0)
      ..scaleByDouble(targetScale, targetScale, 1.0, 1.0);

    if (_showControls) {
      setState(() => _showControls = false);
    }

    _zoomAnimation = Matrix4Tween(
      begin: _photoTransformController.value,
      end: targetMatrix,
    ).animate(CurvedAnimation(
      parent: _zoomAnimController,
      curve: Curves.easeOutCubic,
    ));

    _zoomAnimController.forward(from: 0).then((_) {
      if (mounted) {
        final s = _photoTransformController.value.getMaxScaleOnAxis();
        setState(() {
          _currentScale = s;
          _isZoomed = s > 1.05;
        });
      }
    });
  }

  // Format Duration string
  String _formatDuration(Duration duration) {
    final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    final hours = duration.inHours;
    if (hours > 0) {
      return '$hours:$minutes:$seconds';
    }
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final topPadding = MediaQuery.of(context).padding.top;
    final bottomPadding = MediaQuery.of(context).padding.bottom;

    return Scaffold(
      backgroundColor: Colors.black.withValues(
          alpha: (1.0 - (_verticalDragOffset.abs() / 300)).clamp(0.4, 1.0)),
      body: Stack(
        fit: StackFit.expand,
        children: [
          // MEDIA VIEW CONTENT (Swipeable PageView with instant 2-finger pinch priority)
          Listener(
            onPointerDown: (_) {
              final prevMulti = _activePointers >= 2;
              _activePointers++;
              if (!prevMulti && _activePointers >= 2) {
                setState(() {});
              }
            },
            onPointerUp: (_) {
              final prevMulti = _activePointers >= 2;
              _activePointers = (_activePointers - 1).clamp(0, 10);
              if (prevMulti && _activePointers < 2) {
                setState(() {});
              }
            },
            onPointerCancel: (_) {
              final prevMulti = _activePointers >= 2;
              _activePointers = (_activePointers - 1).clamp(0, 10);
              if (prevMulti && _activePointers < 2) {
                setState(() {});
              }
            },
            child: GestureDetector(
              onTap: _toggleControls,
              onVerticalDragUpdate: (_isZoomed || _activePointers >= 2)
                  ? null
                  : (details) {
                      // Swipe down to dismiss only when at 1.0x scale & single finger
                      if (_currentScale <= 1.02 && _activePointers < 2) {
                        setState(() {
                          _verticalDragOffset += details.delta.dy;
                        });
                      }
                    },
              onVerticalDragEnd: (_isZoomed || _activePointers >= 2)
                  ? null
                  : (details) {
                      if (_verticalDragOffset.abs() > 120 ||
                          (details.primaryVelocity ?? 0) > 600) {
                        Navigator.of(context).pop();
                      } else if (_verticalDragOffset != 0.0) {
                        setState(() {
                          _verticalDragOffset = 0.0;
                        });
                      }
                    },
              child: Transform.translate(
                offset: Offset(0, _verticalDragOffset),
                child: Transform.scale(
                  scale: (1.0 - (_verticalDragOffset.abs() / 1200))
                      .clamp(0.85, 1.0),
                  child: PageView.builder(
                    controller: _pageController,
                    physics: (_isZoomed || _activePointers >= 2)
                        ? const NeverScrollableScrollPhysics()
                        : const BouncingScrollPhysics(),
                    itemCount: _playlist.length,
                    onPageChanged: _handlePageChanged,
                    itemBuilder: (context, index) {
                      final item = _playlist[index];
                      if (index == _currentIndex) {
                        return item.isVideo
                            ? _buildVideoContent(size)
                            : _buildPhotoContent(item, size);
                      }
                      return _buildAdjacentMediaPreview(item);
                    },
                  ),
                ),
              ),
            ),
          ),

          // YOUTUBE-STYLE DOUBLE-TAP SKIP HALF-ROUNDED EDGE OVERLAYS (Left & Right)
          if (_currentFile.isVideo) ...[
            if (_showLeftSkipRipple)
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                width: size.width * 0.44,
                child: _buildSkipIndicator(isForward: false),
              ),
            if (_showRightSkipRipple)
              Positioned(
                right: 0,
                top: 0,
                bottom: 0,
                width: size.width * 0.44,
                child: _buildSkipIndicator(isForward: true),
              ),
            if (_isHolding2x)
              Positioned(
                top: topPadding + 56,
                left: 0,
                right: 0,
                child: Center(
                  child: IgnorePointer(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 5),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.62),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '2x',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          SizedBox(width: 4),
                          Icon(CupertinoIcons.forward_fill,
                              color: Colors.white, size: 13),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],

          // TOP APP BAR (iOS Frosted Glass)
          // TOP HEADER BAR (Clean dark bar with back chevron + file title + date/size)
          AnimatedPositioned(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            top: _showControls ? 0 : -110 - topPadding,
            left: 0,
            right: 0,
            child: Container(
              padding: EdgeInsets.fromLTRB(6, topPadding + 4, 10, 10),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.82),
                    Colors.black.withValues(alpha: 0.45),
                    Colors.transparent,
                  ],
                ),
              ),
              child: Row(
                children: [
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(40, 40),
                    onPressed: () => Navigator.of(context).pop(),
                    child: const LiquidGlassCircleButton(
                      icon: CupertinoIcons.chevron_back,
                      size: 38,
                      iconSize: 20,
                      highContrastOnMedia: true,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        MarqueeText(
                          _currentFile.filename,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.2,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _currentFile.hasVerifiedDate
                              ? DateFormat('MMMM d, yyyy \u00B7 HH:mm')
                                  .format(_currentFile.createdAt)
                              : '${_currentFile.extension.toUpperCase()} \u00B7 ${_currentFile.formattedSize}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                      ],
                    ),
                  ),
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(40, 40),
                    onPressed: () =>
                        widget.state.downloadFileToDevice(_currentFile, context),
                    child: const LiquidGlassCircleButton(
                      icon: CupertinoIcons.cloud_download,
                      size: 38,
                      iconSize: 19,
                      highContrastOnMedia: true,
                    ),
                  ),
                ],
              ),
            ),
          ),

          // BOTTOM FLOATING CAPSULE DOCK (+ Video Playback Pill when viewing video)
          AnimatedPositioned(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            bottom: _showControls ? bottomPadding + 12 : -200 - bottomPadding,
            left: 16,
            right: 16,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_currentFile.isVideo &&
                    _isVideoInitialized &&
                    _videoController != null) ...[
                  _buildVideoScrubberSection(),
                  const SizedBox(height: 12),
                ],
                LiquidGlass(
                  materialLevel: 3,
                  blur: 28,
                  refractStrength: 15.0,
                  chromaticStrength: 1.8,
                  borderRadius: BorderRadius.circular(34),
                  tintColor: const Color(0xFF141822).withValues(alpha: 0.56),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _buildActionButton(
                        icon: CupertinoIcons.share,
                        label: 'Share',
                        onTap: () => _handleShare(context),
                      ),
                      _buildActionButton(
                        icon: _currentFile.isFavorite
                            ? CupertinoIcons.heart_fill
                            : CupertinoIcons.heart,
                        label: 'Favorites',
                        iconColor: _currentFile.isFavorite
                            ? const Color(0xFFEF4444)
                            : Colors.white,
                        onTap: () {
                          widget.state.toggleFavorite(_currentFile);
                          setState(() {
                            _currentFile = _currentFile.copyWith(
                              isFavorite: !_currentFile.isFavorite,
                            );
                          });
                        },
                      ),
                      _buildActionButton(
                        icon: CupertinoIcons.trash,
                        label: 'Delete',
                        onTap: () => _showDeleteActionSheet(context),
                      ),
                      _buildActionButton(
                        icon: CupertinoIcons.ellipsis_circle,
                        label: 'More',
                        onTap: () => _showMoreSheet(context),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ================= Photo Content (Full-Screen Edge-to-Edge Zoom & Smooth Pan) =================
  Widget _buildPhotoContent(CloudFile file, Size viewportSize) {
    final imageUri = file.thumbnailUrl ?? file.downloadUrl;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onDoubleTapDown: _handlePhotoDoubleTap,
      onDoubleTap: () {},
      child: SizedBox(
        width: viewportSize.width,
        height: viewportSize.height,
        child: InteractiveViewer(
          transformationController: _photoTransformController,
          minScale: 1.0,
          maxScale: 6.0,
          clipBehavior: Clip.none,
          boundaryMargin: EdgeInsets.zero,
          panEnabled: _isZoomed || _activePointers >= 2,
          scaleEnabled: true,
          trackpadScrollCausesScale: true,
          scaleFactor: 200.0,
          onInteractionStart: (details) {
            if (details.pointerCount >= 2 && !_isZoomed) {
              setState(() => _isZoomed = true);
            }
          },
          onInteractionUpdate: (details) {
            final scale = _photoTransformController.value.getMaxScaleOnAxis();
            _currentScale = scale;
            final zoomed = scale > 1.02;
            if (zoomed != _isZoomed) {
              setState(() {
                _isZoomed = zoomed;
                if (zoomed && _showControls) {
                  _showControls = false;
                }
              });
            }
          },
          onInteractionEnd: (details) {
            final scale = _photoTransformController.value.getMaxScaleOnAxis();
            _currentScale = scale;
            if (scale <= 1.04) {
              _resetZoomAnimation();
            } else if (!_isZoomed) {
              setState(() => _isZoomed = true);
            }
          },
          child: SizedBox(
            width: viewportSize.width,
            height: viewportSize.height,
            child: imageUri.startsWith('assets/')
                ? Image.asset(
                    imageUri,
                    fit: BoxFit.contain,
                    width: viewportSize.width,
                    height: viewportSize.height,
                    errorBuilder: (c, e, s) => const Center(
                      child: Icon(CupertinoIcons.photo,
                          color: Colors.white24, size: 48),
                    ),
                  )
                : imageUri.startsWith('http')
                    ? CachedNetworkImage(
                        imageUrl: imageUri,
                        httpHeaders: widget.hfToken.isNotEmpty
                            ? {
                                'Authorization':
                                    'Bearer ${widget.hfToken.trim()}'
                              }
                            : null,
                        fit: BoxFit.contain,
                        width: viewportSize.width,
                        height: viewportSize.height,
                        placeholder: (c, u) => const Center(
                          child: CupertinoActivityIndicator(
                              color: Colors.white, radius: 16),
                        ),
                        errorWidget: (c, u, e) => const Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(CupertinoIcons.photo,
                                  color: Colors.white38, size: 44),
                              SizedBox(height: 8),
                              Text('Could not load image',
                                  style: TextStyle(
                                      color: Colors.white54, fontSize: 12)),
                            ],
                          ),
                        ),
                      )
                    : (!kIsWeb && imageUri.isNotEmpty)
                        ? Image.file(
                            File(imageUri),
                            fit: BoxFit.contain,
                            width: viewportSize.width,
                            height: viewportSize.height,
                            errorBuilder: (c, e, s) => const Center(
                              child: Icon(CupertinoIcons.photo,
                                  color: Colors.white24, size: 48),
                            ),
                          )
                        : const Center(
                            child: Icon(CupertinoIcons.photo,
                                color: Colors.white24, size: 48),
                          ),
          ),
        ),
      ),
    );
  }

  // ================= Adjacent Media Preview (Fast, Lightweight for Swiping) =================
  Widget _buildAdjacentMediaPreview(CloudFile file) {
    final imageUri = file.thumbnailUrl ?? file.downloadUrl;

    Widget buildThumb() {
      if (imageUri.isEmpty) return Container(color: Colors.black);
      if (imageUri.startsWith('assets/')) {
        return Image.asset(imageUri, fit: BoxFit.contain);
      }
      if (imageUri.startsWith('http')) {
        return CachedNetworkImage(
          imageUrl: imageUri,
          httpHeaders: widget.hfToken.isNotEmpty
              ? {'Authorization': 'Bearer ${widget.hfToken.trim()}'}
              : null,
          fit: BoxFit.contain,
          placeholder: (c, u) => const Center(
            child: CupertinoActivityIndicator(color: Colors.white, radius: 14),
          ),
          errorWidget: (c, u, e) => const Center(
            child: Icon(CupertinoIcons.photo, color: Colors.white24, size: 44),
          ),
        );
      }
      if (!kIsWeb) {
        return Image.file(
          File(imageUri),
          fit: BoxFit.contain,
          errorBuilder: (c, e, s) => const Center(
            child: Icon(CupertinoIcons.photo, color: Colors.white24, size: 44),
          ),
        );
      }
      return const Center(
        child: Icon(CupertinoIcons.photo, color: Colors.white24, size: 44),
      );
    }

    return Center(
      child: file.isVideo
          ? Stack(
              alignment: Alignment.center,
              children: [
                buildThumb(),
                Container(
                  width: 54,
                  height: 54,
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.6),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(CupertinoIcons.play_arrow_solid,
                      color: Colors.white, size: 26),
                ),
              ],
            )
          : buildThumb(),
    );
  }

  // ================= Video Content (Gesture Skip & Slide to Time) =================
  Widget _buildVideoContent(Size size) {
    if (_videoError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 36),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                CupertinoIcons.videocam_fill,
                color: Colors.white38,
                size: 32,
              ),
              const SizedBox(height: 12),
              const Text(
                'Unable to stream video',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                  fontSize: 15.5,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Download to play offline, or try again.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.52),
                  fontSize: 13,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CupertinoButton(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 20, vertical: 10),
                    minimumSize: const Size(0, 38),
                    color: Colors.white.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(20),
                    onPressed: () => _initVideoPlayer(_currentFile,
                        forceDownloadFirst: false),
                    child: const Text(
                      'Retry',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  CupertinoButton(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 20, vertical: 10),
                    minimumSize: const Size(0, 38),
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    onPressed: () => _initVideoPlayer(_currentFile,
                        forceDownloadFirst: true),
                    child: const Text(
                      'Download',
                      style: TextStyle(
                        color: Colors.black,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    if (_isVideoLoading || _videoController == null || !_isVideoInitialized) {
      return Stack(
        fit: StackFit.expand,
        alignment: Alignment.center,
        children: [
          // Keep the video preview frame visible while connecting/loading (never black screen)
          VideoThumbnailWidget(
            file: _currentFile,
            hfToken: widget.hfToken,
            fit: BoxFit.contain,
            showDurationBadge: false,
          ),
          Container(color: Colors.black.withValues(alpha: 0.25)),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: const BoxDecoration(
                    color: Colors.black54,
                    shape: BoxShape.circle,
                  ),
                  child: const CupertinoActivityIndicator(
                      color: Colors.white, radius: 16),
                ),
                if (_downloadProgress > 0.0 && _downloadProgress < 1.0) ...[
                  const SizedBox(height: 14),
                  SizedBox(
                    width: 140,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: _downloadProgress,
                        backgroundColor: Colors.white24,
                        valueColor: const AlwaysStoppedAnimation<Color>(
                            Color(0xFF3B82F6)),
                        minHeight: 3.5,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      );
    }

    final controller = _videoController!;

    return GestureDetector(
      // Double tap on left or right half to skip 10s
      onDoubleTapDown: (details) {
        final screenWidth = size.width;
        final tapX = details.globalPosition.dx;
        if (tapX < screenWidth * 0.4) {
          _skipSeconds(-10);
        } else if (tapX > screenWidth * 0.6) {
          _skipSeconds(10);
        }
      },
      onDoubleTap: () {},
      // Hold anywhere on video for 2x playback speed (release to restore)
      onLongPressStart: (_) {
        if (!controller.value.isInitialized) return;
        HapticFeedback.lightImpact();
        controller.setPlaybackSpeed(2.0);
        setState(() => _isHolding2x = true);
      },
      onLongPressEnd: (_) {
        if (_isHolding2x) {
          controller.setPlaybackSpeed(_playbackSpeed);
          setState(() => _isHolding2x = false);
        }
      },
      onLongPressCancel: () {
        if (_isHolding2x) {
          controller.setPlaybackSpeed(_playbackSpeed);
          setState(() => _isHolding2x = false);
        }
      },
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: InteractiveViewer(
              transformationController: _videoTransformCtrl,
              minScale: 1.0,
              maxScale: 4.0,
              panEnabled: _isVideoZoomed,
              scaleEnabled: true,
              onInteractionUpdate: (_) {
                final s = _videoTransformCtrl.value.getMaxScaleOnAxis();
                final zoomed = s > 1.03;
                if (zoomed != _isVideoZoomed) {
                  setState(() {
                    _isVideoZoomed = zoomed;
                    _isZoomed = zoomed;
                  });
                }
              },
              onInteractionEnd: (_) {
                final s = _videoTransformCtrl.value.getMaxScaleOnAxis();
                if (s <= 1.03) {
                  _videoTransformCtrl.value = Matrix4.identity();
                  if (_isVideoZoomed) {
                    setState(() {
                      _isVideoZoomed = false;
                      _isZoomed = false;
                    });
                  }
                }
              },
              child: Center(
                child: AspectRatio(
                  aspectRatio: controller.value.aspectRatio > 0
                      ? controller.value.aspectRatio
                      : 16 / 9,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      // Anchor thumbnail underneath VideoPlayer so first frame & mid-seek
                      // surface transitions never flash pure black.
                      VideoThumbnailWidget(
                        file: _currentFile,
                        hfToken: widget.hfToken,
                        fit: BoxFit.contain,
                        showDurationBadge: false,
                      ),
                      VideoPlayer(controller),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // Live Buffering Indicator (never shown once video has finished playing)
          ValueListenableBuilder<VideoPlayerValue>(
            valueListenable: controller,
            builder: (context, value, _) {
              final isEnded = value.isCompleted ||
                  (value.duration > Duration.zero &&
                      value.position >=
                          value.duration - const Duration(milliseconds: 300));
              if (!value.isBuffering || isEnded) return const SizedBox.shrink();
              return Container(
                padding: const EdgeInsets.all(16),
                decoration: const BoxDecoration(
                  color: Colors.black45,
                  shape: BoxShape.circle,
                ),
                child: const CupertinoActivityIndicator(
                    color: Colors.white, radius: 18),
              );
            },
          ),

          // Keep video canvas unobstructed (playback controlled via floating pill below)
        ],
      ),
    );
  }

  // ================= Video Scrubber Bar =================
  Widget _buildVideoScrubberSection() {
    return _VideoScrubber(
      controller: _videoController!,
      onSkipSeconds: _skipSeconds,
      playbackSpeed: _playbackSpeed,
      onCyclePlaybackSpeed: _cyclePlaybackSpeed,
      formatDuration: _formatDuration,
    );
  }

  void _cyclePlaybackSpeed() {
    if (_videoController == null) return;
    const speeds = [1.0, 1.25, 1.5, 2.0, 0.5];
    final nextIndex = (speeds.indexOf(_playbackSpeed) + 1) % speeds.length;
    final newSpeed = speeds[nextIndex];
    _videoController!.setPlaybackSpeed(newSpeed);
    setState(() {
      _playbackSpeed = newSpeed;
    });
  }

  // ================= YouTube-Style Full-Edge Half-Rounded Skip Overlay =================
  Widget _buildSkipIndicator({required bool isForward}) {
    return IgnorePointer(
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.16),
          borderRadius: isForward
              ? const BorderRadius.horizontal(left: Radius.circular(320))
              : const BorderRadius.horizontal(right: Radius.circular(320)),
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    isForward
                        ? CupertinoIcons.chevron_right
                        : CupertinoIcons.chevron_left,
                    color: Colors.white.withValues(alpha: 0.92),
                    size: 22,
                  ),
                  Icon(
                    isForward
                        ? CupertinoIcons.chevron_right
                        : CupertinoIcons.chevron_left,
                    color: Colors.white.withValues(alpha: 0.65),
                    size: 22,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                isForward ? '+10 seconds' : '-10 seconds',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.90),
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ================= Action Button Item =================
  Widget _buildActionButton({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    Color? iconColor,
  }) {
    final resolvedIconColor = iconColor ?? Colors.white;

    return Expanded(
      child: CupertinoButton(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        minimumSize: const Size(0, 44),
        onPressed: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: resolvedIconColor, size: 21),
            const SizedBox(height: 3),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.88),
                fontSize: 10.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ================= More Popover Menu (Optical Fluid Liquid Glass, Adaptive Dark/Light) =================
  void _showMoreSheet(BuildContext context) {
    final bottomPadding = MediaQuery.of(context).padding.bottom;

    Widget buildMenuItem({
      required BuildContext dialogCtx,
      required AppPalette palette,
      required IconData icon,
      required String label,
      String? trailingText,
      bool showChevron = false,
      bool isDestructive = false,
      required VoidCallback onTap,
    }) {
      final color =
          isDestructive ? AppSemanticColors.error : palette.primaryText;
      return InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () {
          Navigator.of(dialogCtx).pop();
          onTap();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
          child: Row(
            children: [
              Icon(icon, color: color.withValues(alpha: 0.92), size: 19),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: color,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              if (trailingText != null)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Text(
                    trailingText,
                    style: TextStyle(
                      color: palette.secondaryText,
                      fontSize: 12.5,
                    ),
                  ),
                ),
              if (showChevron)
                Icon(
                  CupertinoIcons.chevron_forward,
                  color: palette.mutedText,
                  size: 14,
                ),
            ],
          ),
        ),
      );
    }

    Widget groupDivider(AppPalette palette) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Divider(
            height: 1,
            thickness: 0.6,
            color: palette.isDark
                ? Colors.white.withValues(alpha: 0.12)
                : const Color(0xFF0F172A).withValues(alpha: 0.08),
          ),
        );

    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'More menu',
      barrierColor: Colors.black.withValues(alpha: 0.24),
      transitionDuration: const Duration(milliseconds: 190),
      pageBuilder: (ctx, anim1, anim2) {
        final palette = AppPalette.of(ctx);
        return SafeArea(
          child: Stack(
            children: [
              Positioned(
                right: 16,
                bottom: bottomPadding + 78,
                child: Material(
                  color: Colors.transparent,
                  child: SizedBox(
                    width: 236,
                    child: LiquidGlass(
                      materialLevel: 3,
                      blur: 30,
                      refractStrength: 15.0,
                      chromaticStrength: 1.8,
                      borderRadius: BorderRadius.circular(24),
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          buildMenuItem(
                            dialogCtx: ctx,
                            palette: palette,
                            icon: CupertinoIcons.folder_badge_plus,
                            label: 'Move / Copy to Folder',
                            onTap: () => _showMoveFolderDialog(context),
                          ),
                          if (_currentFile.isImage || _currentFile.isVideo)
                            buildMenuItem(
                              dialogCtx: ctx,
                              palette: palette,
                              icon: CupertinoIcons.rectangle_stack_badge_plus,
                              label: 'Move / Copy to Album',
                              onTap: () => _showMoveAlbumDialog(context),
                            ),
                          buildMenuItem(
                            dialogCtx: ctx,
                            palette: palette,
                            icon: _currentFile.isVault
                                ? CupertinoIcons.lock_open
                                : CupertinoIcons.lock_shield,
                            label: _currentFile.isVault
                                ? 'Remove from Private'
                                : 'Private Vault',
                            onTap: () async {
                              await widget.state.toggleVault(_currentFile);
                              setState(() {
                                _currentFile = _currentFile.copyWith(
                                    isVault: !_currentFile.isVault);
                              });
                            },
                          ),
                          buildMenuItem(
                            dialogCtx: ctx,
                            palette: palette,
                            icon: CupertinoIcons.info_circle,
                            label: 'Detail info',
                            onTap: () => _showFileInfoSheet(context),
                          ),
                          groupDivider(palette),
                          if (_currentFile.isVideo &&
                              _videoController != null)
                            buildMenuItem(
                              dialogCtx: ctx,
                              palette: palette,
                              icon: CupertinoIcons.forward_end,
                              label: 'Playback speed',
                              trailingText: '${_playbackSpeed}x',
                              showChevron: true,
                              onTap: _cyclePlaybackSpeed,
                            ),
                          buildMenuItem(
                            dialogCtx: ctx,
                            palette: palette,
                            icon: CupertinoIcons.cloud_download,
                            label: 'Download',
                            onTap: () async {
                              await widget.state.downloadFileToDevice(
                                  _currentFile, context);
                            },
                          ),
                          groupDivider(palette),
                          buildMenuItem(
                            dialogCtx: ctx,
                            palette: palette,
                            icon: CupertinoIcons.pencil_ellipsis_rectangle,
                            label: 'Rename',
                            onTap: () => _showRenameDialog(context),
                          ),
                          buildMenuItem(
                            dialogCtx: ctx,
                            palette: palette,
                            icon: CupertinoIcons.trash,
                            label: 'Delete permanently',
                            isDestructive: true,
                            onTap: () => _performDelete(
                              context,
                              permanent: true,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
      transitionBuilder: (ctx, anim, secondary, child) {
        final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.92, end: 1.0).animate(curved),
            alignment: Alignment.bottomRight,
            child: child,
          ),
        );
      },
    );
  }

  // ================= Direct Native System Share =================
  Future<void> _handleShare(BuildContext context) async {
    try {
      final directUrl = await HfService.getDirectMediaUrl(
        _currentFile.downloadUrl,
        token: widget.hfToken,
      );
      await SharePlus.instance.share(
        ShareParams(
          text: directUrl.isNotEmpty ? directUrl : _currentFile.downloadUrl,
          subject: _currentFile.filename,
        ),
      );
    } catch (_) {
      await SharePlus.instance.share(
        ShareParams(
          text: _currentFile.downloadUrl,
          subject: _currentFile.filename,
        ),
      );
    }
  }

  // ================= Edit Sheet (Rename / Move / Vault) =================
  void _showEditFileSheet(BuildContext context) {
    final aiConfigured = widget.state.intelligenceService.isAiEnabled &&
        widget.state.intelligenceService.settings.apiKey.trim().isNotEmpty;
    CompactActionSheet.show(
      context,
      title: _currentFile.filename,
      actions: [
        CompactActionItem(
          icon: CupertinoIcons.pencil,
          label: 'Rename file',
          onTap: () => _showRenameDialog(context),
        ),
        if (aiConfigured)
          CompactActionItem(
            icon: CupertinoIcons.wand_stars,
            label: 'Suggest name with AI',
            onTap: () => AiSmartNameDialog.show(context, _currentFile),
          ),
        CompactActionItem(
          icon: CupertinoIcons.folder_fill,
          label: 'Move / Copy to Folder',
          onTap: () => _showMoveFolderDialog(context),
        ),
        if (_currentFile.isImage || _currentFile.isVideo)
          CompactActionItem(
            icon: CupertinoIcons.rectangle_stack_fill,
            label: 'Move / Copy to Album',
            onTap: () => _showMoveAlbumDialog(context),
          ),
        CompactActionItem(
          icon: _currentFile.isVault
              ? CupertinoIcons.lock_open_fill
              : CupertinoIcons.lock_shield_fill,
          label: _currentFile.isVault
              ? 'Remove from Private'
              : 'Move to Private Vault',
          onTap: () async {
            await widget.state.toggleVault(_currentFile);
            setState(() {
              _currentFile =
                  _currentFile.copyWith(isVault: !_currentFile.isVault);
            });
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  backgroundColor: const Color(0xFF3B82F6),
                  content: Text(_currentFile.isVault
                      ? 'File moved to Private Vault.'
                      : 'File moved out of Private Vault.'),
                ),
              );
            }
          },
        ),
      ],
    );
  }

  // ================= Rename Dialog =================
  void _showRenameDialog(BuildContext context) {
    final textController = TextEditingController(text: _currentFile.filename);

    showCupertinoDialog(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Rename file'),
        content: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: CupertinoTextField(
            controller: textController,
            placeholder: 'New file name',
            style: const TextStyle(color: Colors.white, fontSize: 14),
            autofocus: true,
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () async {
              final newName = textController.text.trim();
              if (newName.isNotEmpty) {
                Navigator.pop(ctx);
                await widget.state.renameFile(_currentFile, newName);
                setState(() {
                  _currentFile = _currentFile.copyWith(filename: newName);
                });
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  // ================= Move / Copy Folder & Album Dialogs =================
  Future<void> _executeSingleFileCollectionTransfer(
    BuildContext context, {
    required String destinationName,
    required bool toAlbum,
  }) async {
    final mode = await CompactActionSheet.askMoveOrCopy(
      context,
      destinationName: destinationName,
      count: 1,
    );
    if (mode == null || !context.mounted) return;
    if (mode == 'copy') {
      if (toAlbum) {
        await widget.state.copyFilesToAlbum([_currentFile], destinationName);
      } else {
        await widget.state.copyFilesToFolder([_currentFile], destinationName);
      }
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Copied to "$destinationName".')),
      );
      return;
    }

    await _safeDisposeVideoController(resetUiState: true);
    if (toAlbum) {
      await widget.state.moveFilesToAlbum([_currentFile], destinationName);
    } else {
      await widget.state.moveFileToFolder(_currentFile, destinationName);
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Moved to "$destinationName".')),
    );
    Navigator.of(context).pop();
  }

  void _showMoveAlbumDialog(BuildContext context) {
    if (!_currentFile.isImage && !_currentFile.isVideo) return;
    final inVault = _currentFile.isVault;
    final currentAlbKey = _currentFile.albumName != null
        ? collectionNameKey(_currentFile.albumName!)
        : '';
    final albums = widget.state
        .mediaAlbums(isVault: inVault)
        .where((a) => collectionNameKey(a.name) != currentAlbKey)
        .toList();

    CompactActionSheet.show(
      context,
      title: inVault ? 'Move / Copy to Private Album' : 'Move / Copy to Album',
      actions: [
        CompactActionItem(
          icon: CupertinoIcons.rectangle_stack_badge_plus,
          label: '+ New Album',
          onTap: () async {
            final ctrl = TextEditingController();
            final newAlbum = await showCupertinoDialog<String>(
              context: context,
              builder: (ctx) => CupertinoAlertDialog(
                title: Text(inVault ? 'New Private Album' : 'New Album'),
                content: Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: CupertinoTextField(
                    controller: ctrl,
                    autofocus: true,
                    placeholder: 'Album name',
                  ),
                ),
                actions: [
                  CupertinoDialogAction(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Cancel'),
                  ),
                  CupertinoDialogAction(
                    isDefaultAction: true,
                    onPressed: () {
                      final n = ctrl.text.trim();
                      if (n.isNotEmpty) Navigator.pop(ctx, n);
                    },
                    child: const Text('Continue'),
                  ),
                ],
              ),
            );
            ctrl.dispose();
            if (newAlbum == null || newAlbum.isEmpty || !context.mounted) {
              return;
            }
            widget.state.createMediaAlbum(newAlbum, isVault: inVault);
            await _executeSingleFileCollectionTransfer(
              context,
              destinationName: newAlbum,
              toAlbum: true,
            );
          },
        ),
        if (_currentFile.albumName != null &&
            _currentFile.albumName!.isNotEmpty)
          CompactActionItem(
            icon: CupertinoIcons.arrow_uturn_left,
            label: inVault
                ? 'Remove from Album (Vault Root)'
                : 'Remove from Album (Gallery)',
            onTap: () async {
              await _safeDisposeVideoController(resetUiState: true);
              await widget.state.moveFilesToAlbum([_currentFile], null);
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    inVault
                        ? 'Moved back to Private Vault Root.'
                        : 'Moved back to Gallery.',
                  ),
                ),
              );
              Navigator.of(context).pop();
            },
          ),
        ...albums.map(
          (a) => CompactActionItem(
            icon: CupertinoIcons.rectangle_stack_fill,
            label: a.name,
            onTap: () => _executeSingleFileCollectionTransfer(
              context,
              destinationName: a.name,
              toAlbum: true,
            ),
          ),
        ),
      ],
    );
  }

  void _showMoveFolderDialog(BuildContext context) {
    final inVault = _currentFile.isVault;
    final currentFldKey = _currentFile.folderName != null
        ? collectionNameKey(_currentFile.folderName!)
        : '';
    final folders = widget.state
        .galleryFolders(isVault: inVault)
        .where((f) => collectionNameKey(f.name) != currentFldKey)
        .toList();
    CompactActionSheet.show(
      context,
      title:
          inVault ? 'Move / Copy to Private Folder' : 'Move / Copy to Folder',
      actions: [
        CompactActionItem(
          icon: CupertinoIcons.folder_badge_plus,
          label: '+ New Folder',
          onTap: () async {
            final ctrl = TextEditingController();
            final newFolder = await showCupertinoDialog<String>(
              context: context,
              builder: (ctx) => CupertinoAlertDialog(
                title: Text(inVault ? 'New Private Folder' : 'New Folder'),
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
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Cancel'),
                  ),
                  CupertinoDialogAction(
                    isDefaultAction: true,
                    onPressed: () {
                      final n = ctrl.text.trim();
                      if (n.isNotEmpty) Navigator.pop(ctx, n);
                    },
                    child: const Text('Continue'),
                  ),
                ],
              ),
            );
            ctrl.dispose();
            if (newFolder == null || newFolder.isEmpty || !context.mounted) {
              return;
            }
            widget.state.createFolder(newFolder, isVault: inVault);
            await _executeSingleFileCollectionTransfer(
              context,
              destinationName: newFolder,
              toAlbum: false,
            );
          },
        ),
        if ((_currentFile.folderName != null &&
                _currentFile.folderName!.isNotEmpty) ||
            (_currentFile.albumName != null &&
                _currentFile.albumName!.isNotEmpty))
          CompactActionItem(
            icon: inVault
                ? CupertinoIcons.lock_shield_fill
                : CupertinoIcons.photo_fill,
            label: inVault ? 'Private Vault (Root)' : 'Gallery (Root)',
            onTap: () async {
              await _safeDisposeVideoController(resetUiState: true);
              await widget.state.moveFileToFolder(_currentFile, null);
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    inVault
                        ? 'File moved to Private Vault Root.'
                        : 'File moved to Gallery.',
                  ),
                ),
              );
              Navigator.of(context).pop();
            },
          ),
        CompactActionItem(
          icon: inVault
              ? CupertinoIcons.lock_open_fill
              : CupertinoIcons.lock_shield_fill,
          label: inVault ? 'Move Out of Private Vault' : 'Private Vault',
          onTap: () async {
            final wasVault = inVault;
            await _safeDisposeVideoController(resetUiState: true);
            await widget.state.toggleVault(_currentFile);
            if (!context.mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(wasVault
                    ? 'File moved out of Private Vault.'
                    : 'File moved to Private Vault.'),
              ),
            );
            Navigator.of(context).pop();
          },
        ),
        ...folders.map(
          (f) => CompactActionItem(
            icon: CupertinoIcons.folder_fill,
            label: f.name,
            onTap: () => _executeSingleFileCollectionTransfer(
              context,
              destinationName: f.name,
              toAlbum: false,
            ),
          ),
        ),
      ],
    );
  }

  // ================= Info Sheet (iOS File Details) =================
  void _showFileInfoSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
          child: Container(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
            decoration: BoxDecoration(
              color: const Color(0xFF141416).withValues(alpha: 0.88),
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(24)),
              border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Handle bar
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.white30,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'File Information',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 16),

                _buildInfoRow('File Name', _currentFile.filename),
                _buildInfoRow(
                  'Format',
                  _currentFile.extension.isNotEmpty
                      ? '${_currentFile.extension.toUpperCase()} (${_currentFile.mimeType})'
                      : _currentFile.mimeType,
                ),
                _buildInfoRow(
                  'Size',
                  _currentFile.size > 0
                      ? '${_currentFile.formattedSize} (${_currentFile.size} bytes)'
                      : _currentFile.formattedSize,
                ),
                if (_currentFile.width != null && _currentFile.height != null)
                  _buildInfoRow('Resolution',
                      '${_currentFile.width} \u00D7 ${_currentFile.height}')
                else if (_currentFile.isVideo &&
                    _videoController != null &&
                    _videoController!.value.isInitialized &&
                    _videoController!.value.size.width > 0)
                  _buildInfoRow(
                    'Resolution',
                    '${_videoController!.value.size.width.round()} \u00D7 ${_videoController!.value.size.height.round()}',
                  ),
                if (_currentFile.isVideo &&
                    _videoController != null &&
                    _videoController!.value.isInitialized &&
                    _videoController!.value.duration.inSeconds > 0)
                  _buildInfoRow(
                    'Duration',
                    _formatDuration(_videoController!.value.duration),
                  )
                else if (_currentFile.duration != null &&
                    _currentFile.duration! > 0)
                  _buildInfoRow('Duration', _currentFile.formattedDuration),
                _buildInfoRow(
                  'Date Uploaded',
                  _currentFile.hasVerifiedDate
                      ? DateFormat('d MMMM yyyy, h:mm a')
                          .format(_currentFile.createdAt)
                      : 'Not available',
                ),
                _buildInfoRow('Cloud Path', _currentFile.path),
                if (_currentFile.folderName != null)
                  _buildInfoRow('Folder', _currentFile.folderName!),
                _buildInfoRow(
                  'Storage',
                  _currentFile.isVault
                      ? 'Private Vault (Encrypted)'
                      : 'Standard Cloud',
                ),
                if (_currentFile.sha256 != null &&
                    _currentFile.sha256!.isNotEmpty)
                  _buildInfoRow(
                    'SHA-256',
                    _currentFile.sha256!.length > 16
                        ? '${_currentFile.sha256!.substring(0, 16)}...'
                        : _currentFile.sha256!,
                  ),
                _buildInfoRow('Source', _currentFile.displaySourceLabel),

                if (_currentFile.aiSummary != null) ...[
                  const SizedBox(height: 8),
                  _buildInfoRow('AI Summary', _currentFile.aiSummary!),
                ],

                if (_currentFile.aiTags != null &&
                    _currentFile.aiTags!.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  const Text('AI Smart Tags:',
                      style: TextStyle(
                          color: Colors.white54,
                          fontSize: 12,
                          fontWeight: FontWeight.w500)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: _currentFile.aiTags!
                        .map((tag) => Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: const Color(0xFF3B82F6)
                                    .withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                    color: const Color(0xFF3B82F6)
                                        .withValues(alpha: 0.3)),
                              ),
                              child: Text('#$tag',
                                  style: const TextStyle(
                                      color: Color(0xFF60A5FA),
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600)),
                            ))
                        .toList(),
                  ),
                ],

                if (widget.state.intelligenceService.isAiEnabled &&
                    widget.state.intelligenceService.settings.apiKey
                        .trim()
                        .isNotEmpty) ...[
                  const SizedBox(height: 20),
                  const Divider(color: Colors.white12),
                  const SizedBox(height: 12),

                  // Bytex Intelligence Action Buttons (shown only when AI is configured)
                  Row(
                    children: [
                      Expanded(
                        child: CupertinoButton(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          color:
                              const Color(0xFF3B82F6).withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(14),
                          onPressed: () {
                            Navigator.pop(ctx);
                            AiAskDialog.show(context, _currentFile);
                          },
                          child: const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(CupertinoIcons.sparkles,
                                  color: Color(0xFF3B82F6), size: 16),
                              SizedBox(width: 6),
                              Text('Ask AI',
                                  style: TextStyle(
                                      color: Color(0xFF3B82F6),
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12)),
                            ],
                          ),
                        ),
                      ),
                      if (_currentFile.isImage) ...[
                        const SizedBox(width: 8),
                        Expanded(
                          child: CupertinoButton(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            color: Colors.white.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(14),
                            onPressed: () async {
                              Navigator.pop(ctx);
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                    content: Text(
                                        'Analyzing image with ILMU Vision AI...')),
                              );
                              final res = await widget.state.intelligenceService
                                  .analyzeImage(file: _currentFile);
                              final tags = (res['tags'] as List<dynamic>?)
                                  ?.map((e) => e.toString())
                                  .toList();
                              final desc = res['description'] as String?;
                              await widget.state.saveMediaMeta(_currentFile.path,
                                  aiTags: tags, aiDescription: desc);
                              setState(() {
                                _currentFile = _currentFile.copyWith(
                                    aiTags: tags, aiDescription: desc);
                              });
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    backgroundColor: const Color(0xFF10B981),
                                    content: Text(
                                        'Image analyzed: ${tags?.join(', ') ?? 'Complete'}'),
                                  ),
                                );
                              }
                            },
                            child: const Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(CupertinoIcons.eye,
                                    color: Colors.white70, size: 16),
                                SizedBox(width: 6),
                                Text('Understand Image',
                                    style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600)),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
                const SizedBox(height: 12),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildInfoRow(String title, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(
              title,
              style: const TextStyle(
                  color: Colors.white54,
                  fontSize: 12,
                  fontWeight: FontWeight.w500),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _performDelete(BuildContext context,
      {required bool permanent}) async {
    await _safeDisposeVideoController(resetUiState: true);
    await widget.state.deleteFile(_currentFile, permanent: permanent);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor:
            permanent ? const Color(0xFFEF4444) : const Color(0xFF3B82F6),
        content: Text(
          permanent
              ? 'File permanently deleted from the cloud.'
              : 'File moved to Trash (30-day retention).',
        ),
      ),
    );
    Navigator.of(context).pop();
  }

  // ================= Floating Bottom Delete Confirmation Card =================
  void _showDeleteActionSheet(BuildContext context) {
    final bottomPadding = MediaQuery.of(context).padding.bottom;

    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Delete confirmation',
      barrierColor: Colors.black.withValues(alpha: 0.35),
      transitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (ctx, anim1, anim2) {
        final palette = AppPalette.of(ctx);
        final isDark = palette.isDark;
        return Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, bottomPadding + 16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Material(
                color: Colors.transparent,
                child: LiquidGlass(
                  materialLevel: 3,
                  blur: 32,
                  refractStrength: 16.0,
                  chromaticStrength: 1.9,
                  borderRadius: BorderRadius.circular(28),
                  padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Delete',
                        style: TextStyle(
                          color: palette.primaryText,
                          fontSize: 17.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        'Delete 1 selected item? You can go to "Trash" to recover or permanently delete it.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: palette.secondaryText,
                          fontSize: 14,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 22),
                      Row(
                        children: [
                          Expanded(
                            child: LiquidGlass(
                              onTap: () => Navigator.of(ctx).pop(),
                              blur: 18,
                              refractStrength: 9.0,
                              borderRadius: BorderRadius.circular(16),
                              tintColor: isDark
                                  ? Colors.white.withValues(alpha: 0.10)
                                  : Colors.white.withValues(alpha: 0.72),
                              padding: const EdgeInsets.symmetric(vertical: 13),
                              child: Center(
                                child: Text(
                                  'Cancel',
                                  style: TextStyle(
                                    color: palette.primaryText,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: LiquidGlass(
                              onTap: () {
                                Navigator.of(ctx).pop();
                                _performDelete(context, permanent: false);
                              },
                              blur: 18,
                              refractStrength: 9.0,
                              borderRadius: BorderRadius.circular(16),
                              tintColor: AppSemanticColors.error
                                  .withValues(alpha: isDark ? 0.24 : 0.16),
                              padding: const EdgeInsets.symmetric(vertical: 13),
                              child: const Center(
                                child: Text(
                                  'Delete',
                                  style: TextStyle(
                                    color: AppSemanticColors.error,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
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
        );
      },
      transitionBuilder: (ctx, anim, secondary, child) {
        final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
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
    );
  }
}

/// Isolated video scrubber and controls widget that updates on playback ticks
/// without triggering costly rebuilds of the entire IosMediaViewer widget tree.
class _VideoScrubber extends StatefulWidget {
  final VideoPlayerController controller;
  final void Function(int seconds) onSkipSeconds;
  final double playbackSpeed;
  final VoidCallback onCyclePlaybackSpeed;
  final String Function(Duration) formatDuration;

  const _VideoScrubber({
    required this.controller,
    required this.onSkipSeconds,
    required this.playbackSpeed,
    required this.onCyclePlaybackSpeed,
    required this.formatDuration,
  });

  @override
  State<_VideoScrubber> createState() => _VideoScrubberState();
}

class _VideoScrubberState extends State<_VideoScrubber> {
  bool _isSeeking = false;
  double _seekValue = 0.0;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<VideoPlayerValue>(
      valueListenable: widget.controller,
      builder: (context, value, _) {
        final position = value.position;
        final duration = value.duration;
        final totalMs = duration.inMilliseconds.toDouble();
        final currentMs = position.inMilliseconds.toDouble();

        final sliderVal = _isSeeking
            ? _seekValue
            : (totalMs > 0 ? (currentMs / totalMs).clamp(0.0, 1.0) : 0.0);

        return SizedBox(
          height: 48,
          child: LiquidGlass(
            materialLevel: 2,
            blur: 24,
            refractStrength: 13.0,
            borderRadius: BorderRadius.circular(28),
            tintColor: const Color(0xFF141822).withValues(alpha: 0.50),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              children: [
                CupertinoButton(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(36, 36),
                  onPressed: () async {
                    if (value.isPlaying) {
                      await widget.controller.pause();
                    } else {
                      final ended = value.isCompleted ||
                          (value.duration > Duration.zero &&
                              value.position >=
                                  value.duration -
                                      const Duration(milliseconds: 250));
                      if (ended) {
                        await widget.controller.seekTo(Duration.zero);
                      }
                      await widget.controller.play();
                    }
                  },
                  child: Icon(
                    value.isPlaying
                        ? CupertinoIcons.pause_fill
                        : CupertinoIcons.play_fill,
                    color: Colors.white,
                    size: 19,
                  ),
                ),
                Expanded(
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 5,
                      thumbShape: const RoundSliderThumbShape(
                        enabledThumbRadius: 4,
                        elevation: 0,
                        pressedElevation: 0,
                      ),
                      overlayShape:
                          const RoundSliderOverlayShape(overlayRadius: 12),
                      activeTrackColor: Colors.white,
                      inactiveTrackColor:
                          Colors.white.withValues(alpha: 0.22),
                      thumbColor: Colors.white,
                    ),
                    child: Slider(
                      value: sliderVal,
                      onChanged: (val) {
                        setState(() {
                          _isSeeking = true;
                          _seekValue = val;
                        });
                      },
                      onChangeEnd: (val) {
                        final targetMs = (val * totalMs).round();
                        widget.controller
                            .seekTo(Duration(milliseconds: targetMs));
                        setState(() {
                          _isSeeking = false;
                        });
                      },
                    ),
                  ),
                ),
                CupertinoButton(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(36, 36),
                  onPressed: () {
                    widget.controller
                        .setVolume(value.volume == 0.0 ? 1.0 : 0.0);
                  },
                  child: Icon(
                    value.volume == 0.0
                        ? CupertinoIcons.volume_off
                        : CupertinoIcons.volume_up,
                    color: Colors.white,
                    size: 19,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
