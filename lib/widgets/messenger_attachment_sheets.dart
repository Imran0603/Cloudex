import 'dart:io';
import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/cloud_file.dart';
import '../services/cloud_state.dart';
import '../services/live_photo_service.dart';
import '../theme/app_tokens.dart';
import 'chat_rich_embeds.dart';
import 'liquid_optical_field.dart';

const MethodChannel _deviceMediaChannel =
    MethodChannel('com.bytex.cloudex/audio_player');

class GalleryPickResult {
  final File? localFile;
  final CloudFile? cloudFile;
  final bool isVideo;
  final bool isLivePhoto;
  final String? pairedVideoPath;

  const GalleryPickResult({
    this.localFile,
    this.cloudFile,
    required this.isVideo,
    this.isLivePhoto = false,
    this.pairedVideoPath,
  });
}

class LocationShareResult {
  final String label;
  final double? lat;
  final double? lng;
  final bool isLive;
  final int durationMinutes;

  const LocationShareResult({
    required this.label,
    this.lat,
    this.lng,
    this.isLive = false,
    this.durationMinutes = 60,
  });
}

class _GalleryMediaEntry {
  final String id;
  final String title;
  final String uri;
  final String path;
  final bool isVideo;
  final bool isLivePhoto;
  final int durationMs;
  final String folderTag; // 'camera' | 'photos' | 'videos' | 'download' | 'screenshots'
  final DateTime modified;

  const _GalleryMediaEntry({
    required this.id,
    required this.title,
    required this.uri,
    required this.path,
    required this.isVideo,
    this.isLivePhoto = false,
    this.durationMs = 0,
    required this.folderTag,
    required this.modified,
  });
}

/// Immediate in-app Device Gallery picker reading directly from Android internal storage
/// (MediaStore Images & Videos — NOT Cloud Storage) with Recents / Camera / Photos /
/// Videos / Download / Screenshots / See More tabs.
class MessengerInAppGallerySheet extends StatefulWidget {
  final CloudState? cloudState;
  final bool imagesOnly;
  final bool videosOnly;
  final String? titleOverride;

  const MessengerInAppGallerySheet({
    super.key,
    this.cloudState,
    this.imagesOnly = false,
    this.videosOnly = false,
    this.titleOverride,
  });

  static Future<GalleryPickResult?> show(
    BuildContext context, {
    CloudState? cloudState,
    bool imagesOnly = false,
    bool videosOnly = false,
    String? titleOverride,
  }) {
    return showModalBottomSheet<GalleryPickResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => MessengerInAppGallerySheet(
        cloudState: cloudState,
        imagesOnly: imagesOnly,
        videosOnly: videosOnly,
        titleOverride: titleOverride,
      ),
    );
  }

  @override
  State<MessengerInAppGallerySheet> createState() =>
      _MessengerInAppGallerySheetState();
}

class _MessengerInAppGallerySheetState
    extends State<MessengerInAppGallerySheet> {
  String _selectedTab = 'Recents';
  bool _loading = true;
  bool _permissionDenied = false;
  List<_GalleryMediaEntry> _entries = const [];
  final Map<String, Future<Uint8List?>> _thumbFutures = {};

  List<String> get _tabs {
    if (widget.imagesOnly) {
      return const ['Recents', 'Camera', 'Photos', 'Download', 'Screenshots', 'See More'];
    }
    if (widget.videosOnly) {
      return const ['Recents', 'Camera', 'Videos', 'Download', 'See More'];
    }
    return const [
      'Recents',
      'Camera',
      'Photos',
      'Videos',
      'Download',
      'Screenshots',
      'See More',
    ];
  }

  static const _videoExts = {'mp4', 'mov', 'mkv', 'webm', 'm4v'};

  @override
  void initState() {
    super.initState();
    _scanGallery();
  }

  Future<void> _scanGallery() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _permissionDenied = false;
      });
    }
    final collected = <_GalleryMediaEntry>[];

    if (!kIsWeb && Platform.isAndroid) {
      try {
        final raw = await _deviceMediaChannel.invokeMapMethod<String, dynamic>(
          'listDeviceGalleryMedia',
          {'limit': 260, 'requestPermission': true},
        );
        if (raw != null) {
          if (raw['permissionDenied'] == true) {
            if (mounted) {
              setState(() {
                _permissionDenied = true;
                _loading = false;
                _entries = const [];
              });
            }
            return;
          }
          final rawItems = raw['items'] as List<dynamic>? ?? const [];
          for (final item in rawItems) {
            if (item is! Map) continue;
            final isVid = item['isVideo'] == true;
            if (widget.imagesOnly && isVid) continue;
            if (widget.videosOnly && !isVid) continue;
            final modMs = (item['dateModifiedMs'] as num?)?.toInt() ?? 0;
            collected.add(_GalleryMediaEntry(
              id: item['id']?.toString() ?? '',
              title: item['name']?.toString() ?? 'media',
              uri: item['uri']?.toString() ?? '',
              path: item['path']?.toString() ?? '',
              isVideo: isVid,
              isLivePhoto: item['isLivePhoto'] == true,
              durationMs: (item['durationMs'] as num?)?.toInt() ?? 0,
              folderTag: item['folderTag']?.toString() ?? (isVid ? 'videos' : 'photos'),
              modified: DateTime.fromMillisecondsSinceEpoch(modMs),
            ));
          }
        }
      } catch (_) {}
    }

    collected.sort((a, b) => b.modified.compareTo(a.modified));
    if (mounted) {
      setState(() {
        _entries = collected;
        _loading = false;
      });
    }
  }

  Future<Uint8List?> _loadThumb(_GalleryMediaEntry entry) {
    return _thumbFutures.putIfAbsent(entry.id, () async {
      if (kIsWeb || !Platform.isAndroid) return null;
      try {
        final bytes = await _deviceMediaChannel.invokeMethod<Uint8List>(
          'getMediaThumbnail',
          {
            'uri': entry.uri,
            'path': entry.path,
            'isVideo': entry.isVideo,
            'size': 256,
          },
        );
        return bytes;
      } catch (_) {
        return null;
      }
    });
  }

  Future<File?> _resolveLocalFile(_GalleryMediaEntry entry) async {
    if (entry.path.isNotEmpty) {
      final f = File(entry.path);
      try {
        if (await f.exists() && await f.length() > 0) {
          return f;
        }
      } catch (_) {}
    }
    if (entry.uri.isNotEmpty && !kIsWeb && Platform.isAndroid) {
      try {
        final copied = await _deviceMediaChannel.invokeMethod<String>(
          'copyContentUriToCache',
          {'uri': entry.uri, 'name': entry.title},
        );
        if (copied != null && copied.isNotEmpty) {
          final f = File(copied);
          if (await f.exists()) return f;
        }
      } catch (_) {}
    }
    return null;
  }

  String _formatDuration(int ms) {
    final totalSec = (ms / 1000).round();
    final mins = totalSec ~/ 60;
    final secs = totalSec % 60;
    return '$mins:${secs.toString().padLeft(2, '0')}';
  }

  Future<void> _openSystemMediaOnlyPicker() async {
    final exts = widget.imagesOnly
        ? const ['jpg', 'jpeg', 'png', 'webp', 'gif', 'heic']
        : (widget.videosOnly
            ? const ['mp4', 'mov', 'mkv', 'webm', 'm4v']
            : const [
                'jpg', 'jpeg', 'png', 'webp', 'gif', 'heic',
                'mp4', 'mov', 'mkv', 'webm', 'm4v',
              ]);
    final res = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: exts,
    );
    final path = res?.files.single.path;
    if (path == null || !mounted) return;
    final lower = path.toLowerCase();
    final ext = lower.contains('.') ? lower.split('.').last : '';
    final isVid = _videoExts.contains(ext);
    final file = File(path);
    File? motionClip;
    if (!isVid && !kIsWeb) {
      motionClip = await LivePhotoService.extractMotionVideo(file);
    }
    if (!mounted) return;
    Navigator.pop(
      context,
      GalleryPickResult(
        localFile: file,
        isVideo: isVid,
        isLivePhoto: motionClip != null,
        pairedVideoPath: motionClip?.path,
      ),
    );
  }

  List<_GalleryMediaEntry> _filteredEntries() {
    switch (_selectedTab) {
      case 'Camera':
        return _entries.where((e) => e.folderTag == 'camera').toList();
      case 'Photos':
        return _entries.where((e) => !e.isVideo).toList();
      case 'Videos':
        return _entries.where((e) => e.isVideo).toList();
      case 'Download':
        return _entries.where((e) => e.folderTag == 'download').toList();
      case 'Screenshots':
        return _entries.where((e) => e.folderTag == 'screenshots').toList();
      default:
        return _entries;
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final items = _filteredEntries();

    return Material(
      color: palette.primarySurface,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.74,
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: palette.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Row(
                  children: [
                    Text(
                      widget.titleOverride ?? 'Gallery',
                      style: TextStyle(
                        color: palette.primaryText,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      widget.imagesOnly
                          ? 'Device Photos'
                          : (widget.videosOnly ? 'Device Videos' : 'Device Storage'),
                      style: TextStyle(
                        color: palette.mutedText,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(
                height: 36,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: _tabs.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (_, idx) {
                    final label = _tabs[idx];
                    final isMore = label == 'See More';
                    final selected = _selectedTab == label;
                    return LiquidOpticalSurface(
                      pressedScale: 0.94,
                      borderRadius: BorderRadius.circular(99),
                      glowColor: palette.primaryAccent,
                      ambientEmission: selected ? 0.16 : 0.0,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        if (isMore) {
                          _openSystemMediaOnlyPicker();
                        } else {
                          setState(() => _selectedTab = label);
                        }
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 13, vertical: 7),
                        decoration: BoxDecoration(
                          color: isMore
                              ? palette.primaryAccent.withValues(alpha: 0.16)
                              : (selected
                                  ? palette.primaryAccent
                                  : palette.secondarySurface),
                          borderRadius: BorderRadius.circular(99),
                          border: Border.all(
                            color: selected || isMore
                                ? palette.primaryAccent.withValues(alpha: 0.65)
                                : palette.border,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (isMore) ...[
                              Icon(CupertinoIcons.folder_open,
                                  size: 13, color: palette.primaryAccent),
                              const SizedBox(width: 5),
                            ],
                            Text(
                              label,
                              style: TextStyle(
                                color: selected
                                    ? Colors.white
                                    : (isMore
                                        ? palette.primaryAccent
                                        : palette.primaryText),
                                fontSize: 12.5,
                                fontWeight: selected || isMore
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: _loading
                    ? const Center(child: CupertinoActivityIndicator())
                    : _permissionDenied
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(CupertinoIcons.photo_on_rectangle,
                                      color: palette.mutedText, size: 36),
                                  const SizedBox(height: 10),
                                  Text(
                                    'Gallery permission is required to view photos & videos from your phone.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: palette.secondaryText,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                  const SizedBox(height: 14),
                                  CupertinoButton(
                                    color: palette.primaryAccent,
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 18, vertical: 10),
                                    borderRadius: BorderRadius.circular(12),
                                    onPressed: _scanGallery,
                                    child: const Text(
                                      'Allow Gallery Access',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : items.isEmpty
                            ? Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(CupertinoIcons.photo_on_rectangle,
                                        color: palette.mutedText, size: 34),
                                    const SizedBox(height: 8),
                                    Text(
                                      'No device media in $_selectedTab',
                                      style: TextStyle(
                                        color: palette.secondaryText,
                                        fontSize: 13.5,
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    CupertinoButton(
                                      color: palette.primaryAccent,
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 18, vertical: 9),
                                      borderRadius: BorderRadius.circular(12),
                                      onPressed: _openSystemMediaOnlyPicker,
                                      child: const Text(
                                        'Browse More Media',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              )
                            : GridView.builder(
                                padding:
                                    const EdgeInsets.fromLTRB(14, 0, 14, 16),
                                gridDelegate:
                                    const SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 3,
                                  crossAxisSpacing: 4,
                                  mainAxisSpacing: 4,
                                ),
                                itemCount: items.length,
                                itemBuilder: (_, idx) {
                                  final entry = items[idx];
                                  return LiquidOpticalSurface(
                                    pressedScale: 0.94,
                                    borderRadius: BorderRadius.circular(8),
                                    onTap: () async {
                                      final nav = Navigator.of(context);
                                      final file = await _resolveLocalFile(entry);
                                      if (file == null || !mounted) return;
                                      File? clip;
                                      if (!entry.isVideo && !kIsWeb) {
                                        clip = await LivePhotoService
                                            .extractMotionVideo(file);
                                      }
                                      if (!mounted) return;
                                      nav.pop(
                                        GalleryPickResult(
                                          localFile: file,
                                          isVideo: entry.isVideo,
                                          isLivePhoto:
                                              clip != null || entry.isLivePhoto,
                                          pairedVideoPath: clip?.path,
                                        ),
                                      );
                                    },
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(8),
                                      child: Stack(
                                        fit: StackFit.expand,
                                        children: [
                                          FutureBuilder<Uint8List?>(
                                            future: _loadThumb(entry),
                                            builder: (_, snap) {
                                              final bytes = snap.data;
                                              if (bytes != null &&
                                                  bytes.isNotEmpty) {
                                                return Image.memory(
                                                  bytes,
                                                  fit: BoxFit.cover,
                                                  gaplessPlayback: true,
                                                );
                                              }
                                              if (!entry.isVideo &&
                                                  entry.path.isNotEmpty) {
                                                return Image.file(
                                                  File(entry.path),
                                                  fit: BoxFit.cover,
                                                  cacheWidth: 280,
                                                  errorBuilder: (_, __, ___) =>
                                                      _placeholderTile(
                                                          palette, entry.isVideo),
                                                );
                                              }
                                              return _placeholderTile(
                                                  palette, entry.isVideo);
                                            },
                                          ),
                                          if (entry.isLivePhoto)
                                            Positioned(
                                              top: 5,
                                              left: 5,
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 5,
                                                        vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: Colors.black
                                                      .withValues(alpha: 0.72),
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                ),
                                                child: const Row(
                                                  mainAxisSize: MainAxisSize.min,
                                                  children: [
                                                    Icon(Icons.motion_photos_on,
                                                        color: Colors.white,
                                                        size: 11),
                                                    SizedBox(width: 3),
                                                    Text(
                                                      'LIVE',
                                                      style: TextStyle(
                                                        color: Colors.white,
                                                        fontSize: 9,
                                                        fontWeight:
                                                            FontWeight.w800,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          if (entry.isVideo)
                                            Positioned(
                                              bottom: 5,
                                              right: 5,
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 5,
                                                        vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: Colors.black
                                                      .withValues(alpha: 0.72),
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                ),
                                                child: Row(
                                                  mainAxisSize: MainAxisSize.min,
                                                  children: [
                                                    const Icon(
                                                      CupertinoIcons.play_fill,
                                                      color: Colors.white,
                                                      size: 10,
                                                    ),
                                                    if (entry.durationMs > 0) ...[
                                                      const SizedBox(width: 3),
                                                      Text(
                                                        _formatDuration(
                                                            entry.durationMs),
                                                        style: const TextStyle(
                                                          color: Colors.white,
                                                          fontSize: 9.5,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                        ),
                                                      ),
                                                    ],
                                                  ],
                                                ),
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
          ),
        ),
      ),
    );
  }

  Widget _placeholderTile(AppPalette palette, bool isVideo) {
    return Container(
      color: palette.secondarySurface,
      child: Center(
        child: Icon(
          isVideo ? CupertinoIcons.video_camera_solid : CupertinoIcons.photo,
          color: palette.mutedText,
          size: 24,
        ),
      ),
    );
  }
}

/// Categorized Cloud picker filtering strictly into All / Photo / Video / Music / Document.
class MessengerInAppCloudPickerSheet extends StatefulWidget {
  final CloudState cloudState;

  const MessengerInAppCloudPickerSheet({
    super.key,
    required this.cloudState,
  });

  static Future<CloudFile?> show(
    BuildContext context, {
    required CloudState cloudState,
  }) {
    return showModalBottomSheet<CloudFile>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => MessengerInAppCloudPickerSheet(cloudState: cloudState),
    );
  }

  @override
  State<MessengerInAppCloudPickerSheet> createState() =>
      _MessengerInAppCloudPickerSheetState();
}

class _MessengerInAppCloudPickerSheetState
    extends State<MessengerInAppCloudPickerSheet> {
  String _category = 'All';
  String _query = '';

  static const _cats = ['All', 'Photo', 'Video', 'Music', 'Document'];

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final all = widget.cloudState.allFiles.where((f) => !f.isDeleted).toList();
    final filtered = all.where((f) {
      if (_query.isNotEmpty &&
          !f.filename.toLowerCase().contains(_query.toLowerCase())) {
        return false;
      }
      switch (_category) {
        case 'Photo':
          return f.isImage;
        case 'Video':
          return f.isVideo;
        case 'Music':
          return f.isAudio;
        case 'Document':
          return !f.isImage && !f.isVideo && !f.isAudio;
        default:
          return true;
      }
    }).take(60).toList();

    return Material(
      color: palette.primarySurface,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      clipBehavior: Clip.antiAlias,
      child: Container(
        height: MediaQuery.of(context).size.height * 0.70,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: SafeArea(
          top: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: palette.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Send from CloudeX Cloud',
                style: TextStyle(
                  color: palette.primaryText,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              CupertinoSearchTextField(
                placeholder: 'Search your cloud files',
                style: TextStyle(color: palette.primaryText, fontSize: 14),
                backgroundColor: palette.secondarySurface,
                onChanged: (v) => setState(() => _query = v.trim()),
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 34,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _cats.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (_, i) {
                    final cat = _cats[i];
                    final active = _category == cat;
                    return LiquidOpticalSurface(
                      pressedScale: 0.94,
                      borderRadius: BorderRadius.circular(99),
                      glowColor: palette.primaryAccent,
                      ambientEmission: active ? 0.16 : 0.0,
                      onTap: () => setState(() => _category = cat),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 6),
                        decoration: BoxDecoration(
                          color: active
                              ? palette.primaryAccent
                              : palette.secondarySurface,
                          borderRadius: BorderRadius.circular(99),
                          border: Border.all(
                            color: active
                                ? palette.primaryAccent
                                : palette.border,
                          ),
                        ),
                        child: Text(
                          cat,
                          style: TextStyle(
                            color: active ? Colors.white : palette.primaryText,
                            fontSize: 12.5,
                            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: filtered.isEmpty
                    ? Center(
                        child: Text(
                          'No $_category files in Cloud.',
                          style: TextStyle(color: palette.secondaryText),
                        ),
                      )
                    : ListView.separated(
                        itemCount: filtered.length,
                        separatorBuilder: (_, __) => Divider(
                            color: palette.border, height: 1, indent: 44),
                        itemBuilder: (_, idx) {
                          final cf = filtered[idx];
                          return ListTile(
                            contentPadding:
                                const EdgeInsets.symmetric(horizontal: 4),
                            leading: Icon(
                              cf.isAudio
                                  ? CupertinoIcons.music_note
                                  : (cf.isVideo
                                      ? CupertinoIcons.play_rectangle_fill
                                      : (cf.isImage
                                          ? CupertinoIcons.photo_fill
                                          : CupertinoIcons.doc_fill)),
                              color: palette.primaryAccent,
                            ),
                            title: Text(
                              cf.filename,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: palette.primaryText,
                                fontSize: 14.5,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            subtitle: Text(
                              cf.formattedSize,
                              style: TextStyle(
                                color: palette.secondaryText,
                                fontSize: 12.5,
                              ),
                            ),
                            trailing: Icon(
                              CupertinoIcons.arrow_up_circle_fill,
                              color: palette.primaryAccent,
                            ),
                            onTap: () => Navigator.pop(context, cf),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Interactive Location picker supporting real GPS coords, Static Location,
/// and Live Location duration selection (15 min / 1 hour / 8 hours).
class MessengerLocationShareSheet extends StatefulWidget {
  final double? initialLat;
  final double? initialLng;

  const MessengerLocationShareSheet({
    super.key,
    this.initialLat,
    this.initialLng,
  });

  static Future<LocationShareResult?> show(
    BuildContext context, {
    double? initialLat,
    double? initialLng,
  }) {
    return showModalBottomSheet<LocationShareResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => MessengerLocationShareSheet(
        initialLat: initialLat,
        initialLng: initialLng,
      ),
    );
  }

  @override
  State<MessengerLocationShareSheet> createState() =>
      _MessengerLocationShareSheetState();
}

class _MessengerLocationShareSheetState
    extends State<MessengerLocationShareSheet> {
  bool _shareLive = false;
  int _durationMinutes = 60;
  final TextEditingController _labelCtrl = TextEditingController();
  late double _selectedLat;
  late double _selectedLng;

  @override
  void initState() {
    super.initState();
    _selectedLat = widget.initialLat ?? 3.139003;
    _selectedLng = widget.initialLng ?? 101.686855;
  }

  @override
  void dispose() {
    _labelCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final coordLabel =
        '${_selectedLat.toStringAsFixed(6)}, ${_selectedLng.toStringAsFixed(6)}';

    return Material(
      color: palette.primarySurface,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          18 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: palette.border,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Text(
                      'CloudeX Map · Share Location',
                      style: TextStyle(
                        color: palette.primaryText,
                        fontSize: 17.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      'Drag to pin',
                      style: TextStyle(
                        color: palette.mutedText,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: SizedBox(
                    height: 215,
                    child: CloudexInteractiveMap(
                      initialLat: _selectedLat,
                      initialLng: _selectedLng,
                      initialZoom: 15,
                      interactive: true,
                      isLive: _shareLive,
                      showControls: true,
                      onCenterChanged: (lat, lng) {
                        setState(() {
                          _selectedLat = lat;
                          _selectedLng = lng;
                        });
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: palette.secondarySurface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: palette.border),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _shareLive
                            ? CupertinoIcons.location_fill
                            : CupertinoIcons.placemark_fill,
                        color: _shareLive
                            ? const Color(0xFF16A34A)
                            : const Color(0xFFE11D48),
                        size: 16,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          coordLabel,
                          style: TextStyle(
                            color: palette.primaryText,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      GestureDetector(
                        onTap: () {
                          Clipboard.setData(ClipboardData(text: coordLabel));
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Coordinates copied.')),
                          );
                        },
                        child: Icon(CupertinoIcons.doc_on_doc,
                            size: 15, color: palette.mutedText),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 10),
              CupertinoTextField(
                controller: _labelCtrl,
                placeholder: 'Optional place label (e.g. Library Block B)',
                placeholderStyle: TextStyle(color: palette.mutedText, fontSize: 13.5),
                style: TextStyle(color: palette.primaryText, fontSize: 14),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                decoration: BoxDecoration(
                  color: palette.secondarySurface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: palette.border),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _modeChip('Static Pin', !_shareLive, palette,
                        () => setState(() => _shareLive = false)),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _modeChip('Live Location', _shareLive, palette,
                        () => setState(() => _shareLive = true)),
                  ),
                ],
              ),
              if (_shareLive) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    for (final mins in const [15, 60, 480]) ...[
                      Expanded(
                        child: _modeChip(
                          mins < 60 ? '$mins min' : '${mins ~/ 60}h',
                          _durationMinutes == mins,
                          palette,
                          () => setState(() => _durationMinutes = mins),
                        ),
                      ),
                      if (mins != 480) const SizedBox(width: 8),
                    ],
                  ],
                ),
              ],
              const SizedBox(height: 14),
              LiquidOpticalSurface(
                pressedScale: 0.945,
                borderRadius: BorderRadius.circular(14),
                glowColor: palette.primaryAccent,
                ambientEmission: 0.20,
                onTap: () {
                  final customLabel = _labelCtrl.text.trim();
                  Navigator.pop(
                    context,
                    LocationShareResult(
                      label: customLabel.isNotEmpty
                          ? customLabel
                          : (_shareLive ? 'Live Location' : 'Pinned Location'),
                      lat: _selectedLat,
                      lng: _selectedLng,
                      isLive: _shareLive,
                      durationMinutes: _durationMinutes,
                    ),
                  );
                },
                child: Container(
                  height: 46,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: palette.primaryAccent,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    _shareLive
                        ? 'Share Live Location (${_durationMinutes < 60 ? '$_durationMinutes min' : '${_durationMinutes ~/ 60}h'})'
                        : 'Send Pinned Location',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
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
  }

  Widget _modeChip(
    String label,
    bool active,
    AppPalette palette,
    VoidCallback onTap,
  ) {
    return LiquidOpticalSurface(
      pressedScale: 0.94,
      borderRadius: BorderRadius.circular(12),
      glowColor: palette.primaryAccent,
      ambientEmission: active ? 0.14 : 0.0,
      onTap: onTap,
      child: Container(
        height: 38,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active
              ? palette.primaryAccent.withValues(alpha: 0.18)
              : palette.secondarySurface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: active ? palette.primaryAccent : palette.border,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? palette.primaryAccent : palette.primaryText,
            fontSize: 12.5,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

class _DeviceAudioEntry {
  final String id;
  final String uri;
  final String path;
  final String name;
  final String title;
  final String artist;
  final int durationMs;
  final int sizeBytes;
  final String folderTag; // 'music' | 'recordings' | 'download' | 'voice_notes'

  const _DeviceAudioEntry({
    required this.id,
    required this.uri,
    required this.path,
    required this.name,
    required this.title,
    required this.artist,
    required this.durationMs,
    required this.sizeBytes,
    required this.folderTag,
  });
}

/// Immediate in-app Device Audio picker reading directly from Android internal storage
/// (MediaStore.Audio — no forced system file browser popup), with inline preview & search.
class MessengerInAppAudioSheet extends StatefulWidget {
  final String? titleOverride;
  final String? actionLabel;

  const MessengerInAppAudioSheet({
    super.key,
    this.titleOverride,
    this.actionLabel,
  });

  static Future<File?> show(
    BuildContext context, {
    String? titleOverride,
    String? actionLabel,
  }) {
    return showModalBottomSheet<File>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => MessengerInAppAudioSheet(
        titleOverride: titleOverride,
        actionLabel: actionLabel,
      ),
    );
  }

  @override
  State<MessengerInAppAudioSheet> createState() =>
      _MessengerInAppAudioSheetState();
}

class _MessengerInAppAudioSheetState extends State<MessengerInAppAudioSheet> {
  final AudioPlayer _previewPlayer = AudioPlayer();
  final TextEditingController _searchCtrl = TextEditingController();
  String _selectedTab = 'All';
  String _query = '';
  bool _loading = true;
  bool _permissionDenied = false;
  String? _playingId;
  List<_DeviceAudioEntry> _entries = const [];

  static const _tabs = [
    'All',
    'Music',
    'Recordings',
    'Download',
    'Voice Notes',
    'See More',
  ];

  @override
  void initState() {
    super.initState();
    _previewPlayer.onPlayerComplete.listen((_) {
      if (mounted) setState(() => _playingId = null);
    });
    _scanAudio();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _previewPlayer.dispose();
    super.dispose();
  }

  Future<void> _scanAudio() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _permissionDenied = false;
      });
    }
    final collected = <_DeviceAudioEntry>[];
    if (!kIsWeb && Platform.isAndroid) {
      try {
        final raw = await _deviceMediaChannel.invokeMapMethod<String, dynamic>(
          'listDeviceAudioFiles',
          {'limit': 260, 'requestPermission': true},
        );
        if (raw != null) {
          if (raw['permissionDenied'] == true) {
            if (mounted) {
              setState(() {
                _permissionDenied = true;
                _loading = false;
                _entries = const [];
              });
            }
            return;
          }
          final rawItems = raw['items'] as List<dynamic>? ?? const [];
          for (final item in rawItems) {
            if (item is! Map) continue;
            collected.add(_DeviceAudioEntry(
              id: item['id']?.toString() ?? '',
              uri: item['uri']?.toString() ?? '',
              path: item['path']?.toString() ?? '',
              name: item['name']?.toString() ?? 'audio.mp3',
              title: item['title']?.toString() ?? 'Audio',
              artist: item['artist']?.toString() ?? 'Unknown Artist',
              durationMs: (item['durationMs'] as num?)?.toInt() ?? 0,
              sizeBytes: (item['size'] as num?)?.toInt() ?? 0,
              folderTag: item['folderTag']?.toString() ?? 'music',
            ));
          }
        }
      } catch (_) {}
    }

    if (mounted) {
      setState(() {
        _entries = collected;
        _loading = false;
      });
    }
  }

  Future<File?> _resolveAudioFile(_DeviceAudioEntry entry) async {
    if (entry.path.isNotEmpty) {
      final f = File(entry.path);
      try {
        if (await f.exists() && await f.length() > 0) return f;
      } catch (_) {}
    }
    if (entry.uri.isNotEmpty && !kIsWeb && Platform.isAndroid) {
      try {
        final copied = await _deviceMediaChannel.invokeMethod<String>(
          'copyContentUriToCache',
          {'uri': entry.uri, 'name': entry.name},
        );
        if (copied != null && copied.isNotEmpty) {
          final f = File(copied);
          if (await f.exists()) return f;
        }
      } catch (_) {}
    }
    return null;
  }

  Future<void> _togglePreview(_DeviceAudioEntry entry) async {
    if (kIsWeb) return;
    if (_playingId == entry.id) {
      await _previewPlayer.stop();
      if (mounted) setState(() => _playingId = null);
      return;
    }
    final file = await _resolveAudioFile(entry);
    if (file == null || !mounted) return;
    try {
      await _previewPlayer.stop();
      setState(() => _playingId = entry.id);
      await _previewPlayer.play(DeviceFileSource(file.path));
    } catch (_) {
      if (mounted) setState(() => _playingId = null);
    }
  }

  Future<void> _openSystemAudioPicker() async {
    final res = await FilePicker.platform.pickFiles(type: FileType.audio);
    final path = res?.files.single.path;
    if (path != null && mounted) {
      await _previewPlayer.stop();
      if (!mounted) return;
      Navigator.pop(context, File(path));
    }
  }

  List<_DeviceAudioEntry> _filtered() {
    Iterable<_DeviceAudioEntry> list = _entries;
    switch (_selectedTab) {
      case 'Music':
        list = list.where((e) => e.folderTag == 'music');
        break;
      case 'Recordings':
        list = list.where((e) => e.folderTag == 'recordings');
        break;
      case 'Download':
        list = list.where((e) => e.folderTag == 'download');
        break;
      case 'Voice Notes':
        list = list.where((e) => e.folderTag == 'voice_notes');
        break;
      default:
        break;
    }
    if (_query.isNotEmpty) {
      list = list.where((e) =>
          e.title.toLowerCase().contains(_query) ||
          e.artist.toLowerCase().contains(_query) ||
          e.name.toLowerCase().contains(_query));
    }
    return list.toList();
  }

  String _formatDuration(int ms) {
    final total = (ms / 1000).round();
    final m = total ~/ 60;
    final s = total % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final items = _filtered();

    return Material(
      color: palette.primarySurface,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.74,
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: palette.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Row(
                  children: [
                    Text(
                      widget.titleOverride ?? 'Audio',
                      style: TextStyle(
                        color: palette.primaryText,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      'Device Storage',
                      style: TextStyle(
                        color: palette.mutedText,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: SizedBox(
                  height: 36,
                  child: CupertinoSearchTextField(
                    controller: _searchCtrl,
                    placeholder: 'Search songs, recordings, voice notes...',
                    style: TextStyle(color: palette.primaryText, fontSize: 13.5),
                    placeholderStyle:
                        TextStyle(color: palette.mutedText, fontSize: 13.5),
                    onChanged: (v) =>
                        setState(() => _query = v.trim().toLowerCase()),
                  ),
                ),
              ),
              SizedBox(
                height: 36,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: _tabs.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (_, idx) {
                    final label = _tabs[idx];
                    final isMore = label == 'See More';
                    final selected = _selectedTab == label;
                    return LiquidOpticalSurface(
                      pressedScale: 0.94,
                      borderRadius: BorderRadius.circular(99),
                      glowColor: palette.primaryAccent,
                      ambientEmission: selected ? 0.16 : 0.0,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        if (isMore) {
                          _openSystemAudioPicker();
                        } else {
                          setState(() => _selectedTab = label);
                        }
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 13, vertical: 7),
                        decoration: BoxDecoration(
                          color: isMore
                              ? palette.primaryAccent.withValues(alpha: 0.16)
                              : (selected
                                  ? palette.primaryAccent
                                  : palette.secondarySurface),
                          borderRadius: BorderRadius.circular(99),
                          border: Border.all(
                            color: selected || isMore
                                ? palette.primaryAccent.withValues(alpha: 0.65)
                                : palette.border,
                          ),
                        ),
                        child: Text(
                          label,
                          style: TextStyle(
                            color: selected
                                ? Colors.white
                                : (isMore
                                    ? palette.primaryAccent
                                    : palette.primaryText),
                            fontSize: 12.5,
                            fontWeight: selected || isMore
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: _loading
                    ? const Center(child: CupertinoActivityIndicator())
                    : _permissionDenied
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(CupertinoIcons.music_note_2,
                                      color: palette.mutedText, size: 36),
                                  const SizedBox(height: 10),
                                  Text(
                                    'Audio permission is required to list music and recordings from your device.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: palette.secondaryText,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                  const SizedBox(height: 14),
                                  CupertinoButton(
                                    color: palette.primaryAccent,
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 18, vertical: 10),
                                    borderRadius: BorderRadius.circular(12),
                                    onPressed: _scanAudio,
                                    child: const Text(
                                      'Allow Audio Access',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : items.isEmpty
                            ? Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(CupertinoIcons.music_note,
                                        color: palette.mutedText, size: 34),
                                    const SizedBox(height: 8),
                                    Text(
                                      'No audio files found in $_selectedTab',
                                      style: TextStyle(
                                        color: palette.secondaryText,
                                        fontSize: 13.5,
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    CupertinoButton(
                                      color: palette.primaryAccent,
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 18, vertical: 9),
                                      borderRadius: BorderRadius.circular(12),
                                      onPressed: _openSystemAudioPicker,
                                      child: const Text(
                                        'Browse Device Folders',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              )
                            : ListView.separated(
                                padding:
                                    const EdgeInsets.fromLTRB(16, 2, 16, 18),
                                itemCount: items.length,
                                separatorBuilder: (_, __) =>
                                    const SizedBox(height: 8),
                                itemBuilder: (_, idx) {
                                  final entry = items[idx];
                                  final playing = _playingId == entry.id;
                                  final meta = [
                                    entry.artist,
                                    if (entry.durationMs > 0)
                                      _formatDuration(entry.durationMs),
                                    if (entry.sizeBytes > 0)
                                      _formatBytes(entry.sizeBytes),
                                  ].join(' · ');

                                  return Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 12, vertical: 10),
                                    decoration: BoxDecoration(
                                      color: palette.secondarySurface,
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                        color: playing
                                            ? palette.primaryAccent
                                            : palette.border,
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        GestureDetector(
                                          onTap: () => _togglePreview(entry),
                                          child: Container(
                                            width: 40,
                                            height: 40,
                                            decoration: BoxDecoration(
                                              color: playing
                                                  ? palette.primaryAccent
                                                  : palette.primaryAccent
                                                      .withValues(alpha: 0.14),
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                            ),
                                            child: Icon(
                                              playing
                                                  ? CupertinoIcons.stop_fill
                                                  : CupertinoIcons.play_fill,
                                              size: 18,
                                              color: playing
                                                  ? Colors.white
                                                  : palette.primaryAccent,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                entry.title,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: palette.primaryText,
                                                  fontSize: 13.5,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                meta,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: palette.mutedText,
                                                  fontSize: 11.5,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        CupertinoButton(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 12, vertical: 6),
                                          minimumSize: Size.zero,
                                          color: palette.primaryAccent,
                                          borderRadius:
                                              BorderRadius.circular(99),
                                          onPressed: () async {
                                            final nav = Navigator.of(context);
                                            await _previewPlayer.stop();
                                            final f =
                                                await _resolveAudioFile(entry);
                                            if (f != null && mounted) {
                                              nav.pop(f);
                                            }
                                          },
                                          child: Text(
                                            widget.actionLabel ?? 'Send',
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
