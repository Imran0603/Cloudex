import 'dart:async';
import 'dart:io';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import '../models/cloud_file.dart';
import '../models/song_profile.dart';
import '../services/cloud_state.dart';
import '../services/music_catalog_sync_service.dart';
import '../services/social_media_download_service.dart';
import '../services/song_profile_service.dart';
import '../services/system_notice_service.dart';
import '../theme/app_theme.dart';

/// Clean modal sheet for importing songs directly from YouTube into
/// CloudeX Music Studio & Music Library with album cover art and
/// editable (or original) track title, artist, and album metadata.
class YoutubeMusicImportSheet extends StatefulWidget {
  final String? initialUrl;
  final VoidCallback? onImported;

  const YoutubeMusicImportSheet({
    super.key,
    this.initialUrl,
    this.onImported,
  });

  static Future<void> show(
    BuildContext context, {
    String? initialUrl,
    VoidCallback? onImported,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => YoutubeMusicImportSheet(
        initialUrl: initialUrl,
        onImported: onImported,
      ),
    );
  }

  @override
  State<YoutubeMusicImportSheet> createState() =>
      _YoutubeMusicImportSheetState();
}

class _YoutubeMusicImportSheetState extends State<YoutubeMusicImportSheet> {
  final TextEditingController _urlCtrl = TextEditingController();
  final TextEditingController _titleCtrl = TextEditingController();
  final TextEditingController _artistCtrl = TextEditingController();
  final TextEditingController _albumCtrl = TextEditingController();

  bool _isResolving = false;
  bool _isImporting = false;
  bool _alsoSaveToDevice = false;
  double _progress = 0.0;
  String _statusText = '';
  String? _errorText;

  SocialMediaResolvedPackage? _resolved;
  SocialMediaItem? _selectedAudio;
  File? _customCoverFile;

  @override
  void initState() {
    super.initState();
    if (widget.initialUrl != null && widget.initialUrl!.trim().isNotEmpty) {
      _urlCtrl.text = widget.initialUrl!.trim();
      WidgetsBinding.instance.addPostFrameCallback((_) => _resolveLink());
    } else {
      _checkClipboardForYoutube();
    }
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    _titleCtrl.dispose();
    _artistCtrl.dispose();
    _albumCtrl.dispose();
    super.dispose();
  }

  Future<void> _checkClipboardForYoutube() async {
    try {
      final clip = await Clipboard.getData(Clipboard.kTextPlain);
      final text = clip?.text?.trim() ?? '';
      if (text.isNotEmpty &&
          (text.contains('youtube.com/') ||
              text.contains('youtu.be/') ||
              text.contains('music.youtube.com/'))) {
        if (mounted && _urlCtrl.text.trim().isEmpty) {
          setState(() => _urlCtrl.text = text);
        }
      }
    } catch (_) {}
  }

  Future<void> _pasteFromClipboard() async {
    final clip = await Clipboard.getData(Clipboard.kTextPlain);
    final text = clip?.text?.trim() ?? '';
    if (text.isEmpty) return;
    setState(() {
      _urlCtrl.text = text;
      _errorText = null;
    });
    await _resolveLink();
  }

  Future<void> _resolveLink() async {
    final raw = _urlCtrl.text.trim();
    if (raw.isEmpty) {
      setState(() => _errorText = 'Paste a YouTube or YouTube Music link.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _isResolving = true;
      _errorText = null;
      _resolved = null;
      _selectedAudio = null;
      _customCoverFile = null;
    });

    try {
      final pkg = await SocialMediaDownloadService.resolve(raw);
      final audioItems = pkg.items
          .where((i) => i.kind == SocialMediaItemKind.audio)
          .toList();
      final chosen = audioItems.isNotEmpty
          ? audioItems.first
          : (pkg.items.isNotEmpty ? pkg.items.first : null);
      if (chosen == null) {
        throw Exception('No downloadable audio stream found for this link.');
      }

      if (!mounted) return;
      setState(() {
        _resolved = pkg;
        _selectedAudio = chosen;
        _titleCtrl.text = pkg.title;
        _artistCtrl.text =
            pkg.author.trim().isNotEmpty ? pkg.author.trim() : 'YouTube Music';
        _albumCtrl.text = 'YouTube Music';
        _isResolving = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isResolving = false;
        _errorText = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _pickCustomCover() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.image,
        allowMultiple: false,
      );
      final path = result?.files.single.path;
      if (path != null && path.isNotEmpty && mounted) {
        setState(() => _customCoverFile = File(path));
      }
    } catch (_) {}
  }

  String _sanitizeFilename(String input) {
    final cleaned = input
        .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleaned.isEmpty) return 'YouTube_Track_${DateTime.now().millisecondsSinceEpoch}';
    return cleaned.length > 96 ? cleaned.substring(0, 96).trim() : cleaned;
  }

  Future<File?> _prepareCoverImageFile(String thumbnailUrl) async {
    if (_customCoverFile != null && await _customCoverFile!.exists()) {
      return _customCoverFile;
    }
    if (thumbnailUrl.trim().isEmpty) return null;
    try {
      final res = await http
          .get(Uri.parse(thumbnailUrl))
          .timeout(const Duration(seconds: 12));
      if (res.statusCode == 200 && res.bodyBytes.isNotEmpty) {
        final tmpDir = await getTemporaryDirectory();
        final coverFile = File(
          '${tmpDir.path}/yt_cover_${DateTime.now().millisecondsSinceEpoch}.jpg',
        );
        await coverFile.writeAsBytes(res.bodyBytes, flush: true);
        return coverFile;
      }
    } catch (_) {}
    return null;
  }

  Future<void> _startImport() async {
    final pkg = _resolved;
    final audio = _selectedAudio;
    if (pkg == null || audio == null || _isImporting) return;

    final state = Provider.of<CloudState>(context, listen: false);
    final displayTitle = _titleCtrl.text.trim().isNotEmpty
        ? _titleCtrl.text.trim()
        : pkg.title;
    final safeTitle = _sanitizeFilename(displayTitle);
    final artist = _artistCtrl.text.trim().isNotEmpty
        ? _artistCtrl.text.trim()
        : (pkg.author.trim().isNotEmpty ? pkg.author.trim() : 'YouTube Music');
    final album = _albumCtrl.text.trim().isNotEmpty
        ? _albumCtrl.text.trim()
        : 'YouTube Music';

    setState(() {
      _isImporting = true;
      _errorText = null;
      _progress = 0.05;
      _statusText = 'Downloading audio…';
    });

    try {
      final customPkg = SocialMediaResolvedPackage(
        platform: pkg.platform,
        source: pkg.source,
        title: safeTitle,
        author: artist,
        thumbnailUrl: pkg.thumbnailUrl,
        pageUrl: pkg.pageUrl,
        durationSec: pkg.durationSec,
        items: [audio],
      );

      final uploadedCount =
          await SocialMediaDownloadService.downloadAndUploadToCloud(
        cloudState: state,
        package: customPkg,
        items: [audio],
        onProgress: (p, status) {
          if (!mounted) return;
          setState(() {
            _progress = (p * 0.85).clamp(0.05, 0.88);
            _statusText = status;
          });
        },
      );

      if (uploadedCount <= 0) {
        throw Exception('Audio upload did not complete.');
      }

      if (mounted) {
        setState(() {
          _progress = 0.90;
          _statusText = 'Saving album cover & track details…';
        });
      }

      final expectedFilename = '$safeTitle.${audio.ext}'.toLowerCase();
      CloudFile? uploadedFile;
      for (final f in state.allFiles) {
        if (f.filename.toLowerCase() == expectedFilename) {
          uploadedFile = f;
          break;
        }
      }

      if (uploadedFile != null) {
        final coverTemp = await _prepareCoverImageFile(pkg.thumbnailUrl);
        String? savedCoverPath;
        Color primaryColor = const Color(0xFFA855F7);
        Color secondaryColor = const Color(0xFF3B82F6);

        if (coverTemp != null) {
          savedCoverPath = await SongProfileService()
              .saveCoverImage(uploadedFile.id, coverTemp);
          final colors = await SongProfileService()
              .extractColorsFromImage(File(savedCoverPath));
          primaryColor = colors['primary'] ?? primaryColor;
          secondaryColor = colors['secondary'] ?? secondaryColor;
        }

        final profile = SongProfile(
          fileId: uploadedFile.id,
          title: displayTitle,
          artist: artist,
          album: album,
          coverPath: savedCoverPath,
          coverUrl: pkg.thumbnailUrl.isNotEmpty ? pkg.thumbnailUrl : null,
          primaryColor: primaryColor,
          secondaryColor: secondaryColor,
          updatedAt: DateTime.now(),
        );
        await SongProfileService().saveProfile(profile);

        if (state.isConnected &&
            state.hfToken.isNotEmpty &&
            state.repoId.isNotEmpty) {
          unawaited(MusicCatalogSyncService().syncUp(
            repoId: state.repoId,
            token: state.hfToken,
          ));
        }

        if (_alsoSaveToDevice && mounted) {
          setState(() {
            _progress = 0.96;
            _statusText = 'Saving copy to device…';
          });
          await state.downloadFileToDevice(uploadedFile, context);
        }
      }

      widget.onImported?.call();
      SystemNoticeService.instance.show(
        'Saved to Music',
        type: SystemNoticeType.success,
      );
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isImporting = false;
        _errorText = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final isDark = palette.isDark;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    final sheetBg = isDark ? const Color(0xFF11131A) : Colors.white;
    final fieldBg =
        isDark ? const Color(0xFF1A1D26) : const Color(0xFFF3F4F6);
    final borderCol =
        isDark ? Colors.white.withValues(alpha: 0.10) : Colors.black.withValues(alpha: 0.08);
    final hasOriginalDiff = _resolved != null &&
        _titleCtrl.text.trim() != _resolved!.title.trim();

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        decoration: BoxDecoration(
          color: sheetBg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          border: Border(top: BorderSide(color: borderCol)),
        ),
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(20, 12, 20, safeBottom + 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: palette.mutedText.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: const Color(0xFFFF0033).withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      CupertinoIcons.play_rectangle_fill,
                      color: Color(0xFFFF0033),
                      size: 19,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Import from YouTube',
                          style: TextStyle(
                            color: palette.primaryText,
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          'Audio + album cover saved to Cloud Music',
                          style: TextStyle(
                            color: palette.mutedText,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Link input + Paste + Fetch
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _urlCtrl,
                      enabled: !_isResolving && !_isImporting,
                      style: TextStyle(
                        color: palette.primaryText,
                        fontSize: 13.5,
                      ),
                      decoration: InputDecoration(
                        hintText: 'Paste YouTube or YouTube Music link…',
                        hintStyle: TextStyle(
                          color: palette.mutedText,
                          fontSize: 13,
                        ),
                        filled: true,
                        fillColor: fieldBg,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 13,
                          vertical: 11,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: borderCol),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: borderCol),
                        ),
                      ),
                      onSubmitted: (_) => _resolveLink(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: 'Paste',
                    onPressed: (_isResolving || _isImporting)
                        ? null
                        : _pasteFromClipboard,
                    style: IconButton.styleFrom(
                      backgroundColor: fieldBg,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(color: borderCol),
                      ),
                    ),
                    icon: Icon(
                      CupertinoIcons.doc_on_clipboard,
                      size: 18,
                      color: palette.primaryText,
                    ),
                  ),
                  const SizedBox(width: 6),
                  ElevatedButton(
                    onPressed:
                        (_isResolving || _isImporting) ? null : _resolveLink,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: _isResolving
                        ? const CupertinoActivityIndicator(radius: 8)
                        : const Text(
                            'Fetch',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                            ),
                          ),
                  ),
                ],
              ),

              if (_errorText != null) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEF4444).withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: const Color(0xFFEF4444).withValues(alpha: 0.35),
                    ),
                  ),
                  child: Text(
                    _errorText!,
                    style: const TextStyle(
                      color: Color(0xFFFCA5A5),
                      fontSize: 12.5,
                    ),
                  ),
                ),
              ],

              if (_resolved != null && _selectedAudio != null) ...[
                const SizedBox(height: 16),
                // Album Art + Audio Info Card
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: fieldBg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: borderCol),
                  ),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: SizedBox(
                          width: 72,
                          height: 72,
                          child: _customCoverFile != null
                              ? Image.file(
                                  _customCoverFile!,
                                  fit: BoxFit.cover,
                                )
                              : (_resolved!.thumbnailUrl.isNotEmpty
                                  ? CachedNetworkImage(
                                      imageUrl: _resolved!.thumbnailUrl,
                                      fit: BoxFit.cover,
                                      placeholder: (_, __) => Container(
                                        color: Colors.black26,
                                        child: const CupertinoActivityIndicator(),
                                      ),
                                      errorWidget: (_, __, ___) => Container(
                                        color: Colors.black26,
                                        child: const Icon(
                                          CupertinoIcons.music_note,
                                          color: Colors.white54,
                                        ),
                                      ),
                                    )
                                  : Container(
                                      color: Colors.black26,
                                      child: const Icon(
                                        CupertinoIcons.music_note,
                                        color: Colors.white54,
                                      ),
                                    )),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${_selectedAudio!.ext.toUpperCase()} Audio${_selectedAudio!.formattedSize.isNotEmpty ? ' · ${_selectedAudio!.formattedSize}' : ''}',
                              style: TextStyle(
                                color: palette.primaryText,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Album cover included automatically',
                              style: TextStyle(
                                color: palette.mutedText,
                                fontSize: 11.5,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                GestureDetector(
                                  onTap: _isImporting ? null : _pickCustomCover,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 9,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.white.withValues(alpha: 0.10),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      _customCoverFile != null
                                          ? 'Change Cover'
                                          : 'Custom Cover',
                                      style: TextStyle(
                                        color: palette.primaryText,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),
                                if (_customCoverFile != null) ...[
                                  const SizedBox(width: 8),
                                  GestureDetector(
                                    onTap: _isImporting
                                        ? null
                                        : () => setState(
                                            () => _customCoverFile = null),
                                    child: Text(
                                      'Use YouTube Cover',
                                      style: TextStyle(
                                        color: palette.mutedText,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 14),
                // Song Title (Rename or Use Original)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Song Title',
                      style: TextStyle(
                        color: palette.secondaryText,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (hasOriginalDiff)
                      GestureDetector(
                        onTap: _isImporting
                            ? null
                            : () => setState(
                                () => _titleCtrl.text = _resolved!.title),
                        child: const Text(
                          'Use Original',
                          style: TextStyle(
                            color: Color(0xFF38BDF8),
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: _titleCtrl,
                  enabled: !_isImporting,
                  onChanged: (_) => setState(() {}),
                  style: TextStyle(color: palette.primaryText, fontSize: 14),
                  decoration: InputDecoration(
                    hintText: 'Track name',
                    filled: true,
                    fillColor: fieldBg,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(11),
                      borderSide: BorderSide(color: borderCol),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(11),
                      borderSide: BorderSide(color: borderCol),
                    ),
                  ),
                ),

                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Artist',
                            style: TextStyle(
                              color: palette.secondaryText,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 5),
                          TextField(
                            controller: _artistCtrl,
                            enabled: !_isImporting,
                            style: TextStyle(
                                color: palette.primaryText, fontSize: 13.5),
                            decoration: InputDecoration(
                              filled: true,
                              fillColor: fieldBg,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 9,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(11),
                                borderSide: BorderSide(color: borderCol),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(11),
                                borderSide: BorderSide(color: borderCol),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Album',
                            style: TextStyle(
                              color: palette.secondaryText,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 5),
                          TextField(
                            controller: _albumCtrl,
                            enabled: !_isImporting,
                            style: TextStyle(
                                color: palette.primaryText, fontSize: 13.5),
                            decoration: InputDecoration(
                              filled: true,
                              fillColor: fieldBg,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 9,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(11),
                                borderSide: BorderSide(color: borderCol),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(11),
                                borderSide: BorderSide(color: borderCol),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Also download copy to device',
                        style: TextStyle(
                          color: palette.secondaryText,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    CupertinoSwitch(
                      value: _alsoSaveToDevice,
                      onChanged: _isImporting
                          ? null
                          : (v) => setState(() => _alsoSaveToDevice = v),
                    ),
                  ],
                ),

                if (_isImporting) ...[
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: _progress,
                      minHeight: 5,
                      backgroundColor: Colors.white12,
                      valueColor: const AlwaysStoppedAnimation<Color>(
                        Color(0xFF22C55E),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _statusText,
                    style: TextStyle(
                      color: palette.mutedText,
                      fontSize: 11.5,
                    ),
                  ),
                ],

                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: _isImporting ? null : _startImport,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    icon: _isImporting
                        ? const CupertinoActivityIndicator(radius: 9)
                        : const Icon(CupertinoIcons.cloud_upload_fill, size: 18),
                    label: Text(
                      _isImporting ? 'Importing…' : 'Save to Cloud Music',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14.5,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
