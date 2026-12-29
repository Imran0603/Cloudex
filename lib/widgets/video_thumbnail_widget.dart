import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../models/cloud_file.dart';
import '../models/media_metadata.dart';
import '../services/cloud_op_queue.dart';
import '../services/video_metadata_service.dart';

/// Video Thumbnail Widget
/// Displays actual extracted frame thumbnails and precise video durations
class VideoThumbnailWidget extends StatefulWidget {
  final CloudFile file;
  final String hfToken;
  final BoxFit fit;
  final bool showDurationBadge;

  const VideoThumbnailWidget({
    super.key,
    required this.file,
    this.hfToken = '',
    this.fit = BoxFit.cover,
    this.showDurationBadge = true,
  });

  @override
  State<VideoThumbnailWidget> createState() => _VideoThumbnailWidgetState();
}

class _VideoThumbnailWidgetState extends State<VideoThumbnailWidget> {
  String? _localThumbPath;
  int? _actualDurationMs;
  bool _isLoadingThumb = false;

  @override
  void initState() {
    super.initState();
    _actualDurationMs = widget.file.durationMs ??
        (widget.file.duration != null ? widget.file.duration! * 1000 : null);
    if (!kIsWeb) {
      final readableUrl =
          CloudOpQueue.instance.resolveReadableUrl(widget.file.downloadUrl);
      _localThumbPath = VideoMetadataService().getCachedThumbnailSync(
        videoUrl: readableUrl,
        mediaId: widget.file.mediaId,
        revision: widget.file.mediaRevision,
      );
    }
    _loadThumbnailAndDuration();
  }

  @override
  void didUpdateWidget(covariant VideoThumbnailWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.file.id != widget.file.id ||
        oldWidget.file.downloadUrl != widget.file.downloadUrl ||
        oldWidget.file.thumbnailUrl != widget.file.thumbnailUrl ||
        oldWidget.file.mediaRevision != widget.file.mediaRevision ||
        oldWidget.file.durationMs != widget.file.durationMs ||
        oldWidget.file.duration != widget.file.duration ||
        oldWidget.hfToken != widget.hfToken) {
      _actualDurationMs = widget.file.durationMs ??
          (widget.file.duration != null ? widget.file.duration! * 1000 : null);
      if (oldWidget.file.mediaRevision != widget.file.mediaRevision ||
          (oldWidget.file.id != widget.file.id &&
              (oldWidget.file.mediaId == null ||
                  oldWidget.file.mediaId != widget.file.mediaId))) {
        _localThumbPath = null;
      }
      _loadThumbnailAndDuration();
    }
  }

  Future<void> _loadThumbnailAndDuration() async {
    final thumbUrl = widget.file.thumbnailUrl;
    if (thumbUrl != null && thumbUrl.startsWith('assets/')) {
      if (mounted) setState(() => _isLoadingThumb = false);
      return;
    }
    if (kIsWeb) {
      if (mounted) setState(() => _isLoadingThumb = false);
      return;
    }
    bool hasValidLocalFile = false;
    if (thumbUrl != null &&
        thumbUrl.isNotEmpty &&
        !thumbUrl.startsWith('http')) {
      try {
        hasValidLocalFile = File(thumbUrl).existsSync();
      } catch (_) {}
    }

    // If thumbnail is already a valid remote URL or an existing local file
    if ((thumbUrl != null && thumbUrl.startsWith('http')) ||
        hasValidLocalFile) {
      if (mounted) setState(() => _isLoadingThumb = false);
    } else {
      if (mounted) setState(() => _isLoadingThumb = true);
      // Extract real non-black frame thumbnail in background from cloud URL
      final readableVideoUrl =
          CloudOpQueue.instance.resolveReadableUrl(widget.file.downloadUrl);
      final thumbPath = await VideoMetadataService().getThumbnailPath(
        videoUrl: readableVideoUrl,
        token: widget.hfToken,
        mediaId: widget.file.mediaId,
        revision: widget.file.mediaRevision,
        knownDurationMs: _actualDurationMs,
      );
      if (mounted) {
        setState(() {
          _isLoadingThumb = false;
          if (thumbPath != null) _localThumbPath = thumbPath;
        });
      }
    }

    // Extract real durationMs if not present
    if (_actualDurationMs == null || _actualDurationMs! <= 0) {
      final readableVideoUrl =
          CloudOpQueue.instance.resolveReadableUrl(widget.file.downloadUrl);
      final durMs = await VideoMetadataService().getRealDurationMs(
        videoUrl: readableVideoUrl,
        token: widget.hfToken,
        mediaId: widget.file.mediaId,
        revision: widget.file.mediaRevision,
      );
      if (mounted && durMs != null && durMs > 0) {
        setState(() {
          _actualDurationMs = durMs;
        });
      }
    }
  }

  String? _formatDuration() {
    final totalMs = _actualDurationMs ??
        widget.file.durationMs ??
        (widget.file.duration != null ? widget.file.duration! * 1000 : 0);
    if (totalMs <= 0) {
      return null;
    }
    return MediaMetadataRecord.formatDurationMs(totalMs);
  }

  @override
  Widget build(BuildContext context) {
    final durString = _formatDuration();
    final rawThumb = widget.file.thumbnailUrl;
    final bool hasAssetThumb =
        rawThumb != null && rawThumb.startsWith('assets/');
    final bool hasValidRemote = rawThumb != null && rawThumb.startsWith('http');
    final bool hasValidLocalCustom = !kIsWeb &&
        rawThumb != null &&
        !hasAssetThumb &&
        !rawThumb.startsWith('http') &&
        File(rawThumb).existsSync();
    final bool hasLocalExtracted = !kIsWeb &&
        _localThumbPath != null &&
        _localThumbPath!.isNotEmpty &&
        File(_localThumbPath!).existsSync();

    Widget imageContent;
    if (hasAssetThumb) {
      imageContent = Image.asset(
        rawThumb,
        fit: widget.fit,
        alignment: Alignment.center,
        errorBuilder: (c, e, s) => _buildPlaceholder(),
      );
    } else if (hasLocalExtracted) {
      imageContent = Image.file(
        File(_localThumbPath!),
        fit: widget.fit,
        alignment: Alignment.center,
        cacheWidth: 360,
        errorBuilder: (c, e, s) => _buildPlaceholder(),
      );
    } else if (hasValidLocalCustom) {
      imageContent = Image.file(
        File(rawThumb),
        fit: widget.fit,
        alignment: Alignment.center,
        cacheWidth: 360,
        errorBuilder: (c, e, s) => _buildPlaceholder(),
      );
    } else if (hasValidRemote) {
      imageContent = CachedNetworkImage(
        imageUrl: rawThumb,
        cacheKey: '${widget.file.mediaId ?? widget.file.id}_r${widget.file.mediaRevision}',
        httpHeaders: widget.hfToken.isNotEmpty
            ? {'Authorization': 'Bearer ${widget.hfToken.trim()}'}
            : null,
        fit: widget.fit,
        alignment: Alignment.center,
        memCacheWidth: 360,
        memCacheHeight: 360,
        placeholder: (c, u) => _buildPlaceholder(loading: true),
        errorWidget: (c, u, e) {
          // If remote image fails, trigger local frame generator
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (_localThumbPath == null) {
              VideoMetadataService()
                  .getThumbnailPath(
                videoUrl: CloudOpQueue.instance
                    .resolveReadableUrl(widget.file.downloadUrl),
                token: widget.hfToken,
                mediaId: widget.file.mediaId,
                revision: widget.file.mediaRevision,
                knownDurationMs: _actualDurationMs,
              )
                  .then((p) {
                if (mounted && p != null) setState(() => _localThumbPath = p);
              });
            }
          });
          return _buildPlaceholder();
        },
      );
    } else {
      imageContent = _buildPlaceholder(loading: _isLoadingThumb);
    }

    return AspectRatio(
      aspectRatio: 1.0,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // 1. Real Video Thumbnail Frame (Center Cropped 1:1 Square)
          imageContent,

          // 2. Subtle Dark Bottom Gradient for Readability
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 38,
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Colors.transparent,
                    Colors.black.withValues(alpha: 0.80),
                  ],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
              ),
            ),
          ),

          // 3. Compact Capsule Duration Timer (Bottom-Left — hidden at 8/16 dense zoom)
          if (widget.showDurationBadge && durString != null)
            Positioned(
              bottom: 4,
              left: 4,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 5.5, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.76),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.18),
                    width: 0.5,
                  ),
                ),
                child: Text(
                  durString,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 9.2,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.15,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildPlaceholder({bool loading = false}) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF1E2129), Color(0xFF0F1116)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Center(
        child: loading
            ? const CupertinoActivityIndicator(color: Colors.white54)
            : const Icon(
                CupertinoIcons.film_fill,
                color: Colors.white24,
                size: 28,
              ),
      ),
    );
  }
}
