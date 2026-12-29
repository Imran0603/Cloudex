import 'package:flutter/material.dart';
import '../models/cloud_file.dart';
import '../services/cloud_state.dart';
import 'ios_media_viewer.dart';

export 'ios_media_viewer.dart';

/// Backward-compatible wrapper delegating to IOSMediaViewer
class VideoPlayerDialog extends StatelessWidget {
  final CloudFile file;
  final String hfToken;
  final CloudState state;
  final List<CloudFile>? playlist;
  final int initialIndex;

  const VideoPlayerDialog({
    super.key,
    required this.file,
    required this.hfToken,
    required this.state,
    this.playlist,
    this.initialIndex = 0,
  });

  @override
  Widget build(BuildContext context) {
    return IOSMediaViewer(
      file: file,
      hfToken: hfToken,
      state: state,
      playlist: playlist,
      initialIndex: initialIndex,
    );
  }
}
