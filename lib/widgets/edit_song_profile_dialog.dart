import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:provider/provider.dart';
import '../models/cloud_file.dart';
import '../models/song_profile.dart';
import '../services/cloud_state.dart';
import '../services/song_profile_service.dart';
import '../services/music_catalog_sync_service.dart';
import 'video_trimmer_dialog.dart';

/// Modal bottom sheet to Add or Edit Song Profile
class EditSongProfileDialog extends StatefulWidget {
  final CloudFile file;
  final SongProfile currentProfile;
  final ValueChanged<SongProfile> onProfileUpdated;

  const EditSongProfileDialog({
    super.key,
    required this.file,
    required this.currentProfile,
    required this.onProfileUpdated,
  });

  static Future<void> show(
    BuildContext context, {
    required CloudFile file,
    required SongProfile currentProfile,
    required ValueChanged<SongProfile> onProfileUpdated,
  }) async {
    await Navigator.of(context).push(
      CupertinoPageRoute(
        builder: (_) => Scaffold(
          backgroundColor: Colors.black,
          body: SafeArea(
            child: EditSongProfileDialog(
              file: file,
              currentProfile: currentProfile,
              onProfileUpdated: onProfileUpdated,
            ),
          ),
        ),
      ),
    );
  }

  @override
  State<EditSongProfileDialog> createState() => _EditSongProfileDialogState();
}

class _EditSongProfileDialogState extends State<EditSongProfileDialog> {
  final SongProfileService _profileService = SongProfileService();

  late final TextEditingController _titleCtrl;
  late final TextEditingController _artistCtrl;
  late final TextEditingController _albumCtrl;
  late final TextEditingController _genreCtrl;
  late final TextEditingController _yearCtrl;

  String? _coverPath;
  String? _coverUrl;
  String? _videoPath;
  String? _videoUrl;
  int? _videoStartMs;
  int? _videoEndMs;
  List<VideoSegment>? _videoSegments;
  String? _qualityOverride;
  Color _primaryColor = const Color(0xFFA855F7);
  Color _secondaryColor = const Color(0xFF3B82F6);
  bool _isExtractingColors = false;
  bool _isSaving = false;
  bool _saveAsSingleFile = true;
  String? _savingStatus;

  final List<Map<String, dynamic>> _presets = [
    {
      'name': 'Apple Violet',
      'primary': const Color(0xFFA855F7),
      'secondary': const Color(0xFF3B82F6),
    },
    {
      'name': 'Sunset Rose',
      'primary': const Color(0xFFF43F5E),
      'secondary': const Color(0xFFF97316),
    },
    {
      'name': 'Cyber Cyan',
      'primary': const Color(0xFF06B6D4),
      'secondary': const Color(0xFF3B82F6),
    },
    {
      'name': 'Emerald Glow',
      'primary': const Color(0xFF10B981),
      'secondary': const Color(0xFF059669),
    },
    {
      'name': 'Crimson Night',
      'primary': const Color(0xFFDC2626),
      'secondary': const Color(0xFF7C3AED),
    },
    {
      'name': 'Gold Horizon',
      'primary': const Color(0xFFEAB308),
      'secondary': const Color(0xFFEA580C),
    },
  ];

  @override
  void initState() {
    super.initState();
    _titleCtrl = TextEditingController(text: widget.currentProfile.title);
    _artistCtrl = TextEditingController(text: widget.currentProfile.artist);
    _albumCtrl = TextEditingController(text: widget.currentProfile.album);
    _genreCtrl = TextEditingController(text: widget.currentProfile.genre);
    _yearCtrl = TextEditingController(text: widget.currentProfile.year);
    _coverPath = widget.currentProfile.coverPath;
    _coverUrl = widget.currentProfile.coverUrl;
    _videoPath = widget.currentProfile.videoPath;
    _videoUrl = widget.currentProfile.videoUrl;
    _videoStartMs = widget.currentProfile.videoStartMs;
    _videoEndMs = widget.currentProfile.videoEndMs;
    _videoSegments = widget.currentProfile.videoSegments != null
        ? List.from(widget.currentProfile.videoSegments!)
        : null;
    _qualityOverride = widget.currentProfile.audioQualityOverride;
    _primaryColor = widget.currentProfile.primaryColor;
    _secondaryColor = widget.currentProfile.secondaryColor;
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _artistCtrl.dispose();
    _albumCtrl.dispose();
    _genreCtrl.dispose();
    _yearCtrl.dispose();
    super.dispose();
  }

  void _showCoverActionSheet() {
    showCupertinoModalPopup(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: const Text('Change artwork'),
        message:
            const Text('Choose artwork for this track and its lyrics backdrop'),
        actions: [
          CupertinoActionSheetAction(
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(CupertinoIcons.photo, color: Color(0xFF3B82F6), size: 18),
                SizedBox(width: 8),
                Text('Choose from photos'),
              ],
            ),
            onPressed: () {
              Navigator.pop(ctx);
              _pickCoverImage();
            },
          ),
          CupertinoActionSheetAction(
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(CupertinoIcons.link, color: Color(0xFF3B82F6), size: 18),
                SizedBox(width: 8),
                Text('Enter an image URL'),
              ],
            ),
            onPressed: () {
              Navigator.pop(ctx);
              _showImageUrlDialog();
            },
          ),
          if (_coverPath != null || _coverUrl != null)
            CupertinoActionSheetAction(
              isDestructiveAction: true,
              onPressed: () {
                Navigator.pop(ctx);
                _removeCover();
              },
              child: const Text('Remove artwork'),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel'),
        ),
      ),
    );
  }

  void _showImageUrlDialog() {
    final urlCtrl = TextEditingController(text: _coverUrl ?? '');
    showCupertinoDialog(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Artwork URL'),
        content: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: CupertinoTextField(
            controller: urlCtrl,
            placeholder: 'https://example.com/cover.jpg',
            style: const TextStyle(color: Colors.white, fontSize: 13),
            clearButtonMode: OverlayVisibilityMode.editing,
          ),
        ),
        actions: [
          CupertinoDialogAction(
            child: const Text('Cancel'),
            onPressed: () => Navigator.pop(ctx),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            child: const Text('Use'),
            onPressed: () {
              final url = urlCtrl.text.trim();
              if (url.isNotEmpty) {
                setState(() {
                  _coverUrl = url;
                  _coverPath = null;
                });
              }
              Navigator.pop(ctx);
            },
          ),
        ],
      ),
    );
  }

  Future<void> _pickCoverImage() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.image,
      );

      if (result != null && result.files.single.path != null) {
        final originalFile = File(result.files.single.path!);
        setState(() => _isExtractingColors = true);

        // Save persistent copy
        final savedPath = await _profileService.saveCoverImage(
          widget.file.id,
          originalFile,
        );

        // Auto-extract dynamic color palette
        final palette =
            await _profileService.extractColorsFromImage(File(savedPath));

        if (mounted) {
          setState(() {
            _coverPath = savedPath;
            _coverUrl = null;
            _primaryColor = palette['primary'] ?? _primaryColor;
            _secondaryColor = palette['secondary'] ?? _secondaryColor;
            _isExtractingColors = false;
          });
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isExtractingColors = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              backgroundColor: Colors.redAccent,
              content: Text('Could not select image: $e')),
        );
      }
    }
  }

  void _removeCover() {
    setState(() {
      _coverPath = null;
      _coverUrl = null;
    });
  }

  Future<void> _pickVideoFile() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.video,
      );
      if (result != null && result.files.single.path != null) {
        setState(() {
          _videoPath = result.files.single.path;
          _videoUrl = null;
          _videoStartMs = null;
          _videoEndMs = null;
        });
        // Prompt user if they want to trim the video right away
        _promptTrimVideo();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              backgroundColor: Colors.redAccent,
              content: Text('Could not select video: $e')),
        );
      }
    }
  }

  void _showVideoUrlDialog() {
    final urlCtrl = TextEditingController(text: _videoUrl ?? '');
    showCupertinoDialog(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Video or track canvas URL'),
        content: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: CupertinoTextField(
            controller: urlCtrl,
            placeholder: 'https://example.com/video.mp4',
            style: const TextStyle(color: Colors.white, fontSize: 13),
            clearButtonMode: OverlayVisibilityMode.editing,
          ),
        ),
        actions: [
          CupertinoDialogAction(
            child: const Text('Cancel'),
            onPressed: () => Navigator.pop(ctx),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            child: const Text('Use'),
            onPressed: () {
              final url = urlCtrl.text.trim();
              if (url.isNotEmpty) {
                setState(() {
                  _videoUrl = url;
                  _videoPath = null;
                });
              }
              Navigator.pop(ctx);
            },
          ),
        ],
      ),
    );
  }

  void _removeVideo() {
    setState(() {
      _videoPath = null;
      _videoUrl = null;
      _videoStartMs = null;
      _videoEndMs = null;
      _videoSegments = null;
    });
  }

  Future<void> _promptTrimVideo() async {
    if (_videoPath == null && _videoUrl == null) return;
    final res = await VideoTrimmerDialog.show(
      context,
      videoPath: _videoPath,
      videoUrl: _videoUrl,
      initialStartMs: _videoStartMs,
      initialEndMs: _videoEndMs,
      initialSegments: _videoSegments,
    );
    if (res != null && mounted) {
      final segments = res['segments'] as List<VideoSegment>?;
      setState(() {
        _videoStartMs = res['startMs'] as int?;
        _videoEndMs = res['endMs'] as int?;
        _videoSegments = segments;
      });
      final count = segments?.length ?? 1;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFF10B981),
          content: Text(count > 1
              ? 'Joined $count video clips.'
              : 'Video segment trimmed.'),
        ),
      );
    }
  }

  Future<void> _save() async {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a track title.')),
      );
      return;
    }

    setState(() => _isSaving = true);

    CloudState? cloudState;
    try {
      cloudState = Provider.of<CloudState>(context, listen: false);
    } catch (_) {}

    String? finalCoverUrl = _coverUrl;
    if (_coverPath != null &&
        (finalCoverUrl == null || finalCoverUrl.isEmpty)) {
      if (cloudState != null &&
          cloudState.isConnected &&
          cloudState.hfToken.isNotEmpty &&
          cloudState.repoId.isNotEmpty) {
        final cFile = File(_coverPath!);
        if (await cFile.exists()) {
          final uploaded = await MusicCatalogSyncService().uploadCoverArt(
            repoId: cloudState.repoId,
            token: cloudState.hfToken,
            fileId: widget.file.id,
            coverFile: cFile,
          );
          if (uploaded != null) {
            finalCoverUrl = uploaded;
          }
        }
      }
    }

    String? finalVideoUrl = _videoUrl;
    if (_videoPath != null &&
        (finalVideoUrl == null || finalVideoUrl.isEmpty)) {
      if (cloudState != null &&
          cloudState.isConnected &&
          cloudState.hfToken.isNotEmpty &&
          cloudState.repoId.isNotEmpty) {
        final vFile = File(_videoPath!);
        if (await vFile.exists()) {
          final uploaded = await MusicCatalogSyncService().uploadCanvasVideo(
            repoId: cloudState.repoId,
            token: cloudState.hfToken,
            fileId: widget.file.id,
            videoFile: vFile,
          );
          if (uploaded != null) {
            finalVideoUrl = uploaded;
          }
        }
      }
    }

    final updated = widget.currentProfile.copyWith(
      title: title,
      artist: _artistCtrl.text.trim().isEmpty
          ? 'Bytex Music Studio'
          : _artistCtrl.text.trim(),
      album: _albumCtrl.text.trim().isEmpty
          ? 'Bytex Cloud Lossless'
          : _albumCtrl.text.trim(),
      genre: _genreCtrl.text.trim(),
      year: _yearCtrl.text.trim(),
      coverPath: _coverPath,
      coverUrl: finalCoverUrl,
      videoPath: _videoPath,
      videoUrl: finalVideoUrl,
      videoStartMs: _videoStartMs,
      videoEndMs: _videoEndMs,
      videoSegments: _videoSegments,
      audioQualityOverride: _qualityOverride,
      primaryColor: _primaryColor,
      secondaryColor: _secondaryColor,
      updatedAt: DateTime.now(),
    );

    await _profileService.saveProfile(updated);
    widget.onProfileUpdated(updated);

    String? savedBtxmPath;
    String? packError;

    if (cloudState != null &&
        cloudState.isConnected &&
        cloudState.hfToken.isNotEmpty &&
        cloudState.repoId.isNotEmpty) {
      if (_saveAsSingleFile || widget.file.isBtxmPackage) {
        try {
          savedBtxmPath = await BtxmPackageService.instance.packAndUploadTrack(
            sourceFile: widget.file,
            profile: updated,
            cloudState: cloudState,
            onStatus: (s) {
              if (mounted) setState(() => _savingStatus = s);
            },
          );
        } catch (e) {
          packError = e.toString();
        }
      }
      MusicCatalogSyncService().syncUp(
        repoId: cloudState.repoId,
        token: cloudState.hfToken,
      );
    }

    if (mounted) {
      setState(() {
        _isSaving = false;
        _savingStatus = null;
      });
      Navigator.of(context).pop();
      final msg = savedBtxmPath != null
          ? 'Saved all-in-one package (${savedBtxmPath.split('/').last}).'
          : (packError != null
              ? 'Profile saved. Package sync failed: $packError'
              : 'Track profile saved and synced to cloud.');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: const Color(0xFF1C1C20),
          content: Text(msg, style: const TextStyle(color: Colors.white)),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final hasLocalCover =
        !kIsWeb && _coverPath != null && File(_coverPath!).existsSync();
    final hasRemoteCover = _coverUrl != null && _coverUrl!.isNotEmpty;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Standard kToolbarHeight (56px) Header aligned with CloudeX AppBars
            SizedBox(
              height: kToolbarHeight,
              child: Row(
                children: [
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(44, 44),
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Icon(CupertinoIcons.chevron_back,
                        color: Colors.white, size: 24),
                  ),
                  const SizedBox(width: 4),
                  const Expanded(
                    child: Text(
                      'Track Details & MP4',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.3,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),

            // Clean Matte Artwork Preview (zero purple gradient glow)
            Center(
              child: GestureDetector(
                onTap: _showCoverActionSheet,
                child: Stack(
                  alignment: Alignment.bottomRight,
                  children: [
                    Container(
                      width: 120,
                      height: 120,
                      decoration: BoxDecoration(
                        color: const Color(0xFF141416),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: hasLocalCover
                          ? Image.file(File(_coverPath!), fit: BoxFit.cover)
                          : hasRemoteCover
                              ? Image.network(
                                  _coverUrl!,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => const Center(
                                    child: Icon(CupertinoIcons.music_note_2,
                                        color: Color(0xFF52525B), size: 42),
                                  ),
                                )
                              : const Center(
                                  child: Icon(
                                    CupertinoIcons.music_note_2,
                                    color: Color(0xFF52525B),
                                    size: 42,
                                  ),
                                ),
                    ),
                    Container(
                      padding: const EdgeInsets.all(7),
                      decoration: BoxDecoration(
                        color: const Color(0xFF27272A),
                        shape: BoxShape.circle,
                        border: Border.all(
                            color: const Color(0xFF0A0A0C), width: 2),
                      ),
                      child: const Icon(CupertinoIcons.camera_fill,
                          color: Colors.white, size: 15),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                CupertinoButton(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  minimumSize: const Size(0, 32),
                  onPressed: _showCoverActionSheet,
                  child: Text(
                    (hasLocalCover || hasRemoteCover)
                        ? 'Change artwork'
                        : 'Choose artwork',
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                if (hasLocalCover || hasRemoteCover)
                  CupertinoButton(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    minimumSize: const Size(0, 32),
                    onPressed: _removeCover,
                    child: const Text(
                      'Remove',
                      style: TextStyle(
                        color: Color(0xFFEF4444),
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
              ],
            ),
            if (_isExtractingColors)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 4),
                child: Center(
                  child: CupertinoActivityIndicator(
                      color: Colors.white54, radius: 9),
                ),
              ),

            const SizedBox(height: 14),

            // Form Fields
            _buildInputField(
              label: 'Track title',
              controller: _titleCtrl,
              icon: CupertinoIcons.music_note,
              hint: 'Track name',
            ),
            const SizedBox(height: 12),
            _buildInputField(
              label: 'Artist',
              controller: _artistCtrl,
              icon: CupertinoIcons.person,
              hint: 'Artist name',
            ),
            const SizedBox(height: 12),
            _buildInputField(
              label: 'Album',
              controller: _albumCtrl,
              icon: CupertinoIcons.square_stack_3d_up,
              hint: 'Album name',
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _buildInputField(
                    label: 'Genre',
                    controller: _genreCtrl,
                    icon: CupertinoIcons.tag,
                    hint: 'e.g. Pop',
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _buildInputField(
                    label: 'Year',
                    controller: _yearCtrl,
                    icon: CupertinoIcons.calendar,
                    hint: 'e.g. 2026',
                  ),
                ),
              ],
            ),

            const SizedBox(height: 22),

            // MP4 Music Video / Canvas Section
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'MP4 Music Video',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (_videoPath != null || _videoUrl != null)
                  const Text(
                    'Linked',
                    style: TextStyle(
                      color: Color(0xFF10B981),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFF141416),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(CupertinoIcons.film,
                          color: Colors.white70, size: 19),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _videoPath != null
                              ? _videoPath!
                                  .split(Platform.isWindows ? '\\' : '/')
                                  .last
                              : _videoUrl != null
                                  ? _videoUrl!
                                  : 'No MP4 linked yet',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: (_videoPath != null || _videoUrl != null)
                                ? Colors.white
                                : const Color(0xFF71717A),
                            fontSize: 13,
                          ),
                        ),
                      ),
                      if (_videoPath != null || _videoUrl != null)
                        CupertinoButton(
                          padding: EdgeInsets.zero,
                          minimumSize: const Size(30, 30),
                          onPressed: _removeVideo,
                          child: const Icon(CupertinoIcons.trash,
                              color: Color(0xFFEF4444), size: 17),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: CupertinoButton(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          minimumSize: const Size(0, 38),
                          color: const Color(0xFF1E1E22),
                          borderRadius: BorderRadius.circular(12),
                          onPressed: _pickVideoFile,
                          child: const Text(
                            'Choose MP4',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: CupertinoButton(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          minimumSize: const Size(0, 38),
                          color: const Color(0xFF1E1E22),
                          borderRadius: BorderRadius.circular(12),
                          onPressed: _showVideoUrlDialog,
                          child: const Text(
                            'Paste URL',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (_videoPath != null || _videoUrl != null) ...[
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: CupertinoButton(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        minimumSize: const Size(0, 38),
                        color: const Color(0xFF1E1E22),
                        borderRadius: BorderRadius.circular(12),
                        onPressed: _promptTrimVideo,
                        child: Text(
                          (_videoStartMs != null || _videoEndMs != null)
                              ? 'Edit Video Trim'
                              : 'Trim Video Segment',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),

            const SizedBox(height: 24),

            // Clean White Save Button
            SizedBox(
              width: double.infinity,
              child: CupertinoButton(
                padding: const EdgeInsets.symmetric(vertical: 14),
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                onPressed: _isSaving ? null : _save,
                child: _isSaving
                    ? Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const CupertinoActivityIndicator(
                              color: Colors.black, radius: 9),
                          if (_savingStatus != null) ...[
                            const SizedBox(width: 10),
                            Text(
                              _savingStatus!,
                              style: const TextStyle(
                                color: Colors.black,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ],
                      )
                    : const Text(
                        'Save',
                        style: TextStyle(
                          color: Colors.black,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInputField({
    required String label,
    required TextEditingController controller,
    required IconData icon,
    required String hint,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            color: Color(0xFFA1A1AA),
            fontSize: 12,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 6),
        Container(
          decoration: BoxDecoration(
            color: const Color(0xFF141416),
            borderRadius: BorderRadius.circular(14),
          ),
          child: TextField(
            controller: controller,
            style: const TextStyle(color: Colors.white, fontSize: 14),
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: const TextStyle(
                  color: Color(0xFF52525B), fontSize: 13),
              prefixIcon: Icon(icon, color: const Color(0xFF71717A), size: 17),
              border: InputBorder.none,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            ),
          ),
        ),
      ],
    );
  }
}
