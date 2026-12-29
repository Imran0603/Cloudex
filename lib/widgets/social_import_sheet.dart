import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:provider/provider.dart';
import '../screens/google_drive_import_screen.dart';
import '../services/cloud_state.dart';
import '../services/google_drive_service.dart';
import '../services/social_media_download_service.dart';
import '../services/telegram_session_service.dart';
import '../theme/app_theme.dart';

class SocialMediaImportSheet extends StatefulWidget {
  final String? initialUrl;

  const SocialMediaImportSheet({
    super.key,
    this.initialUrl,
  });

  static _SocialMediaImportSheetState? _activeState;

  static Future<void> show(
    BuildContext context, {
    String? initialUrl,
  }) async {
    final trimmed = initialUrl?.trim() ?? '';
    if (_activeState != null && _activeState!.mounted) {
      if (trimmed.isNotEmpty) {
        _activeState!.loadSharedUrl(trimmed);
      }
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => SocialMediaImportSheet(initialUrl: initialUrl),
    );
  }

  @override
  State<SocialMediaImportSheet> createState() => _SocialMediaImportSheetState();
}

class _SocialMediaImportSheetState extends State<SocialMediaImportSheet> {
  final TextEditingController _urlCtrl = TextEditingController();
  final TextEditingController _backendCtrl = TextEditingController();
  final TextEditingController _secretCtrl = TextEditingController();

  SocialMediaResolvedPackage? _package;
  GoogleDriveBrowseResult? _driveResult;
  final List<GoogleDriveBrowseResult> _driveStack = [];
  final Set<String> _selectedDriveFolderIds = {};
  final Set<String> _selectedDriveFileIds = {};
  final Set<String> _selectedIds = {};
  String? _selectedFolder;
  bool _isVault = false;
  bool _showBackendConfig = false;
  bool _isResolving = false;
  bool _isImporting = false;
  bool _isTelegramCapturing = false;
  String? _pendingPrivateTelegramUrl;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    SocialMediaImportSheet._activeState = this;
    TelegramSessionService.instance.ensureLoaded();
    _loadBackendPrefs();
    final init = widget.initialUrl?.trim() ?? '';
    if (init.isNotEmpty) {
      loadSharedUrl(init);
    }
  }

  void loadSharedUrl(String rawUrl) {
    final extracted =
        SocialMediaDownloadService.extractUrl(rawUrl) ?? rawUrl.trim();
    if (extracted.isEmpty) return;
    _urlCtrl.text = extracted;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _resolveLink();
    });
  }

  Future<void> _loadBackendPrefs() async {
    final url = await SocialMediaDownloadService.getCustomBackendUrl();
    final secret = await SocialMediaDownloadService.getCustomBackendSecret();
    if (!mounted) return;
    setState(() {
      _backendCtrl.text = url;
      _secretCtrl.text = secret;
    });
  }

  @override
  void dispose() {
    if (identical(SocialMediaImportSheet._activeState, this)) {
      SocialMediaImportSheet._activeState = null;
    }
    _urlCtrl.dispose();
    _backendCtrl.dispose();
    _secretCtrl.dispose();
    super.dispose();
  }

  Future<void> _pasteClipboard() async {
    final clip = await Clipboard.getData(Clipboard.kTextPlain);
    final raw = clip?.text?.trim() ?? '';
    if (raw.isEmpty) return;
    final urls = SocialMediaDownloadService.extractUrls(raw);
    setState(() {
      _urlCtrl.text = urls.isNotEmpty ? urls.join('\n') : raw;
      _errorText = null;
    });
    if (urls.length == 1 &&
        SocialMediaDownloadService.isSupportedSocialUrl(urls.first)) {
      await _resolveLink();
    }
  }

  void _queueAllInBackground(CloudState cloudState) {
    final urls = SocialMediaDownloadService.extractUrls(_urlCtrl.text);
    if (urls.isEmpty) {
      setState(
          () => _errorText = 'Please paste at least 1 valid HTTP/HTTPS link.');
      return;
    }
    final added = SocialBackgroundQueueService.instance.enqueueUrls(
      urls,
      cloudState: cloudState,
      targetFolder: _selectedFolder,
      isVault: _isVault,
    );
    if (added == 0) {
      setState(() => _errorText = 'No supported links detected.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _urlCtrl.clear();
      _package = null;
      _selectedIds.clear();
      _errorText = null;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Added $added link${added == 1 ? '' : 's'} to Background Download Queue. Paste more anytime!',
        ),
      ),
    );
  }

  Future<void> _resolveLink() async {
    final urls = SocialMediaDownloadService.extractUrls(_urlCtrl.text);
    if (urls.isEmpty) {
      setState(() => _errorText =
          'Please paste a YouTube, FB, IG, X, TikTok, or web link.');
      return;
    }
    if (urls.length > 1) {
      _queueAllInBackground(Provider.of<CloudState>(context, listen: false));
      return;
    }
    final raw = urls.first;

    FocusScope.of(context).unfocus();
    setState(() {
      _isResolving = true;
      _errorText = null;
      _pendingPrivateTelegramUrl = null;
      _package = null;
      _driveResult = null;
      _driveStack.clear();
      _selectedDriveFolderIds.clear();
      _selectedDriveFileIds.clear();
      _selectedIds.clear();
    });

    try {
      if (TelegramSessionService.isPrivateTelegramUrl(raw)) {
        await TelegramSessionService.instance.ensureLoaded();
        if (!mounted) return;
        if (TelegramSessionService.instance.isConnected) {
          final cloudState = Provider.of<CloudState>(context, listen: false);
          SocialBackgroundQueueService.instance.enqueueUrls(
            [raw],
            cloudState: cloudState,
            targetFolder: _selectedFolder,
            isVault: _isVault,
          );
          setState(() {
            _isResolving = false;
            _pendingPrivateTelegramUrl = null;
            _urlCtrl.clear();
            _errorText = null;
          });
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Downloading from Telegram Private...'),
            ),
          );
          return;
        }
        setState(() {
          _isResolving = false;
          _pendingPrivateTelegramUrl = raw;
        });
        return;
      }

      if (GoogleDriveService.isGoogleDriveUrl(raw)) {
        final driveRes = await GoogleDriveService.browseLink(raw);
        if (!mounted) return;
        if (driveRes.isEmpty) {
          throw Exception(
            'No folders or files found in this Google Drive link. Make sure sharing is set to "Anyone with the link".',
          );
        }
        setState(() {
          _isResolving = false;
        });
        final queuedCount = await Navigator.of(context).push<int>(
          CupertinoPageRoute(
            builder: (_) => GoogleDriveImportScreen(
              initialResult: driveRes,
              targetFolder: _selectedFolder,
              isVault: _isVault,
            ),
          ),
        );
        if (!mounted) return;
        if (queuedCount != null && queuedCount > 0) {
          setState(() {
            _urlCtrl.clear();
            _errorText = null;
          });
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Queued $queuedCount ${queuedCount == 1 ? 'file' : 'files'} from Google Drive.',
              ),
            ),
          );
        }
        return;
      }

      if (SocialMediaDownloadService.extractYouTubePlaylistId(raw) != null) {
        final playlistUrls =
            await SocialMediaDownloadService.resolveYouTubePlaylistVideoUrls(
                raw);
        if (!mounted) return;
        final cloudState = Provider.of<CloudState>(context, listen: false);
        final added = SocialBackgroundQueueService.instance.enqueueUrls(
          playlistUrls,
          cloudState: cloudState,
          targetFolder: _selectedFolder,
          isVault: _isVault,
        );
        if (added == 0) {
          throw Exception(
              'No downloadable videos were found in this playlist.');
        }
        setState(() {
          _urlCtrl.clear();
          _isResolving = false;
          _errorText = null;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Added $added playlist videos to the background download queue.',
            ),
          ),
        );
        return;
      }

      final pkg = await SocialMediaDownloadService.resolve(raw);
      if (!mounted) return;
      setState(() {
        _package = pkg;
        _isResolving = false;
        // Pre-select best video, or all photos for multi-image posts
        final images = pkg.items
            .where((i) => i.kind == SocialMediaItemKind.image)
            .toList();
        final videos = pkg.items
            .where((i) => i.kind == SocialMediaItemKind.video)
            .toList();
        if (videos.isNotEmpty) {
          _selectedIds.add(videos.first.id);
        } else if (images.isNotEmpty) {
          for (final img in images) {
            _selectedIds.add(img.id);
          }
        } else if (pkg.items.isNotEmpty) {
          _selectedIds.add(pkg.items.first.id);
        }
      });
    } catch (e) {
      if (!mounted) return;
      final cleanErr = e.toString().replaceFirst('Exception: ', '');
      setState(() {
        _isResolving = false;
        if (TelegramSessionService.isTelegramUrl(raw)) {
          _pendingPrivateTelegramUrl = raw;
        }
        _errorText = cleanErr;
      });
    }
  }

  Future<void> _handlePrivateTelegramCapture(CloudState cloudState) async {
    final targetUrl = _pendingPrivateTelegramUrl?.trim() ?? '';
    if (targetUrl.isEmpty || _isTelegramCapturing) return;

    final tg = TelegramSessionService.instance;
    await tg.ensureLoaded();
    if (!mounted) return;

    setState(() {
      _isTelegramCapturing = true;
      _errorText = null;
    });

    try {
      if (!tg.isConnected) {
        final ok = await tg.login();
        if (!mounted) return;
        if (!ok) {
          setState(() {
            _isTelegramCapturing = false;
            _errorText =
                'Log masuk Telegram dibatalkan. Cuba lagi apabila bersedia.';
          });
          return;
        }
        // Once logged in, queue directly for silent background download without opening Telegram again!
        SocialBackgroundQueueService.instance.enqueueUrls(
          [targetUrl],
          cloudState: cloudState,
          targetFolder: _selectedFolder,
          isVault: _isVault,
        );
        setState(() {
          _isTelegramCapturing = false;
          _pendingPrivateTelegramUrl = null;
          _urlCtrl.clear();
          _errorText = null;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Telegram connected · Downloading in background...'),
          ),
        );
        return;
      }

      final captured = await tg.downloadPrivateLink(targetUrl);
      if (!mounted) return;
      if (captured == null) {
        setState(() {
          _isTelegramCapturing = false;
        });
        return;
      }

      final messenger = ScaffoldMessenger.of(context);
      await cloudState.uploadFile(
        file: captured.file,
        filename: captured.filename,
        isVault: _isVault,
        folder: _selectedFolder,
        sourceOrigin: 'Telegram Private',
      );
      try {
        if (await captured.file.exists()) {
          await captured.file.delete();
        }
      } catch (_) {}

      if (!mounted) return;
      setState(() {
        _isTelegramCapturing = false;
        _pendingPrivateTelegramUrl = null;
        _urlCtrl.clear();
        _errorText = null;
      });
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Saved ${captured.filename} to ${_isVault ? 'Private Vault' : 'Cloud'}.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isTelegramCapturing = false;
        _errorText = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Widget _buildPrivateTelegramCard({
    required CloudState state,
    required AppPalette palette,
    required bool isDark,
    required Color cardTint,
    required Border solidBorder,
  }) {
    final tg = TelegramSessionService.instance;
    final connected = tg.isConnected;
    const tgBlue = Color(0xFF2AABEE);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cardTint,
        borderRadius: BorderRadius.circular(16),
        border: solidBorder,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: tgBlue.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: const Icon(
                  CupertinoIcons.paperplane_fill,
                  color: tgBlue,
                  size: 20,
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      connected
                          ? 'Telegram Private Channel Ready'
                          : 'Log Masuk Telegram (Sekali Sahaja)',
                      style: TextStyle(
                        color: palette.primaryText,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      connected
                          ? 'Buka pautan dalam sesi Telegram anda dan tekan "Simpan Media" untuk muat naik terus ke CloudeX.'
                          : 'Log masuk sekali ke Telegram Web dalam CloudeX untuk muat turun media private. Boleh log keluar bila-bila di Settings > Account.',
                      style: TextStyle(
                        color: palette.mutedText,
                        fontSize: 12,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: tgBlue,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: _isTelegramCapturing
                  ? null
                  : () => _handlePrivateTelegramCapture(state),
              icon: _isTelegramCapturing
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CupertinoActivityIndicator(color: Colors.white),
                    )
                  : Icon(
                      connected
                          ? CupertinoIcons.cloud_download_fill
                          : CupertinoIcons.person_crop_circle_badge_checkmark,
                      size: 18,
                    ),
              label: Text(
                _isTelegramCapturing
                    ? 'Memproses media Telegram...'
                    : (connected
                        ? 'Buka & Simpan dari Telegram Private'
                        : 'Log Masuk Telegram & Muat Turun'),
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _startImport(CloudState cloudState) async {
    final pkg = _package;
    if (pkg == null || _selectedIds.isEmpty || _isImporting) return;

    final chosen = pkg.items.where((i) => _selectedIds.contains(i.id)).toList();
    if (chosen.isEmpty) return;

    final url = SocialMediaDownloadService.extractUrl(_urlCtrl.text) ??
        _urlCtrl.text.trim();
    SocialBackgroundQueueService.instance.enqueueResolvedItems(
      url: url,
      package: pkg,
      items: chosen,
      cloudState: cloudState,
      targetFolder: _selectedFolder,
      isVault: _isVault,
    );

    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _urlCtrl.clear();
      _package = null;
      _selectedIds.clear();
      _errorText = null;
      _isImporting = false;
    });
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          'Queued ${chosen.length} ${chosen.length == 1 ? 'item' : 'items'} from '
          '${SocialMediaDownloadService.platformDisplayName(pkg.platform)} in Background. You can keep adding links!',
        ),
      ),
    );
  }

  String _sourceBadgeText(String source) {
    if (source.contains('ytdlp')) return 'yt-dlp HD Server';
    if (source.contains('edge')) return 'Cloud Worker Edge';
    return 'Direct On-Device';
  }

  Future<void> _openDriveSubfolder(GoogleDriveEntry folder) async {
    final current = _driveResult;
    if (current == null || _isResolving) return;
    setState(() {
      _isResolving = true;
      _errorText = null;
    });
    try {
      final sub = await GoogleDriveService.browseFolderById(
        folder.id,
        sourceUrl: folder.webUrl,
        fallbackTitle: folder.name,
      );
      if (!mounted) return;
      setState(() {
        _driveStack.add(current);
        _driveResult = sub;
        _selectedDriveFolderIds.clear();
        _selectedDriveFileIds.clear();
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

  void _navigateDriveBack() {
    if (_driveStack.isEmpty) return;
    setState(() {
      _driveResult = _driveStack.removeLast();
      _selectedDriveFolderIds.clear();
      _selectedDriveFileIds.clear();
      _errorText = null;
    });
  }

  Future<void> _startDriveImport(CloudState cloudState) async {
    final drive = _driveResult;
    if (drive == null || _isImporting) return;
    final chosenFolders = drive.folders
        .where((f) => _selectedDriveFolderIds.contains(f.id))
        .toList();
    final chosenFiles = drive.files
        .where((f) => _selectedDriveFileIds.contains(f.id))
        .toList();
    if (chosenFolders.isEmpty && chosenFiles.isEmpty) return;

    setState(() {
      _isImporting = true;
      _errorText = null;
    });
    try {
      final expandedFiles = await GoogleDriveService.expandSelectionToFiles(
        selectedFolders: chosenFolders,
        selectedFiles: chosenFiles,
      );
      if (!mounted) return;
      if (expandedFiles.isEmpty) {
        setState(() {
          _isImporting = false;
          _errorText = 'Selected Google Drive folder(s) contain no downloadable files.';
        });
        return;
      }

      // Group by folder so each subfolder's files can land in its matching CloudeX folder
      final byFolder = <String?, List<GoogleDriveEntry>>{};
      for (final entry in expandedFiles) {
        final destFolder = _selectedFolder ??
            (chosenFolders.isNotEmpty ? entry.parentFolderName : null);
        byFolder.putIfAbsent(destFolder, () => []).add(entry);
      }

      int totalQueued = 0;
      for (final group in byFolder.entries) {
        final destFolder = group.key;
        final items = group.value.map((e) => e.toSocialMediaItem()).toList();
        final pkg = SocialMediaResolvedPackage(
          platform: SocialMediaPlatform.googleDrive,
          source: 'google_drive',
          title: destFolder ?? drive.title,
          author: 'Google Drive',
          thumbnailUrl: '',
          pageUrl: drive.sourceUrl,
          durationSec: 0,
          items: items,
        );
        SocialBackgroundQueueService.instance.enqueueResolvedItems(
          url: drive.sourceUrl,
          package: pkg,
          items: items,
          cloudState: cloudState,
          targetFolder: destFolder,
          isVault: _isVault,
        );
        totalQueued += items.length;
      }

      final messenger = ScaffoldMessenger.of(context);
      setState(() {
        _urlCtrl.clear();
        _driveResult = null;
        _driveStack.clear();
        _selectedDriveFolderIds.clear();
        _selectedDriveFileIds.clear();
        _isImporting = false;
        _errorText = null;
      });
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Queued $totalQueued ${totalQueued == 1 ? 'file' : 'files'} from Google Drive in Background.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isImporting = false;
        _errorText = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  IconData _kindIcon(SocialMediaItemKind kind) {
    switch (kind) {
      case SocialMediaItemKind.video:
        return CupertinoIcons.film_fill;
      case SocialMediaItemKind.audio:
        return CupertinoIcons.music_note_2;
      case SocialMediaItemKind.image:
        return CupertinoIcons.photo_fill;
      case SocialMediaItemKind.file:
        return CupertinoIcons.doc_fill;
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = Provider.of<CloudState>(context);
    final palette = AppPalette.of(context);
    final isDark = palette.isDark;
    final sheetBg = isDark ? const Color(0xFF101114) : const Color(0xFFFFFFFF);
    final cardTint = isDark ? const Color(0xFF1A1C22) : const Color(0xFFF3F4F6);
    final elevatedSolid =
        isDark ? const Color(0xFF23262F) : const Color(0xFFE5E7EB);
    final solidBorder = Border.all(
      color: isDark ? const Color(0xFF2B2E38) : const Color(0xFFD1D5DB),
    );

    final detectedUrl = SocialMediaDownloadService.extractUrl(_urlCtrl.text) ??
        _urlCtrl.text.trim();
    final platform = SocialMediaDownloadService.detectPlatform(detectedUrl);
    final brandMeta = _resolveOfficialBrandMeta(detectedUrl, platform);

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: Container(
          decoration: BoxDecoration(
            color: sheetBg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
            border: Border(
              top: BorderSide(
                color:
                    isDark ? const Color(0xFF2B2E38) : const Color(0xFFD1D5DB),
              ),
            ),
          ),
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF3A3E4A)
                          : const Color(0xFFD1D5DB),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      transitionBuilder: (child, anim) => ScaleTransition(
                        scale: CurvedAnimation(
                          parent: anim,
                          curve: Curves.easeOutBack,
                        ),
                        child: FadeTransition(opacity: anim, child: child),
                      ),
                      child: _buildOfficialSourceBadge(
                        brandMeta,
                        palette,
                        isDark,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            brandMeta.detected
                                ? 'Import from ${brandMeta.name}'
                                : 'Import to CloudeX Cloud',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: palette.primaryText,
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            brandMeta.detected
                                ? '${brandMeta.subtitle} · Background Download'
                                : 'YouTube, FB, IG, X, TikTok & Web Links (Background)',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: brandMeta.detected
                                  ? brandMeta.accentColor
                                  : palette.mutedText,
                              fontSize: 12,
                              fontWeight: brandMeta.detected
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'yt-dlp Server Settings',
                      onPressed: () => setState(
                          () => _showBackendConfig = !_showBackendConfig),
                      icon: Icon(
                        CupertinoIcons.slider_horizontal_3,
                        color: _backendCtrl.text.trim().isNotEmpty
                            ? const Color(0xFF22C55E)
                            : palette.mutedText,
                        size: 20,
                      ),
                    ),
                  ],
                ),
                if (_showBackendConfig) ...[
                  const SizedBox(height: 10),
                  Container(
                    decoration: BoxDecoration(
                      color: cardTint,
                      borderRadius: BorderRadius.circular(14),
                      border: solidBorder,
                    ),
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'OPTION 2 SERVER (yt-dlp + FFmpeg Space URL)',
                          style: TextStyle(
                            color: palette.mutedText,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.5,
                          ),
                        ),
                        const SizedBox(height: 8),
                        CupertinoTextField(
                          controller: _backendCtrl,
                          placeholder:
                              'https://your-name-cloudex-social.hf.space',
                          placeholderStyle: TextStyle(
                              color: palette.mutedText, fontSize: 12.5),
                          style: TextStyle(
                              color: palette.primaryText, fontSize: 13),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 9),
                          decoration: BoxDecoration(
                            color: elevatedSolid,
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        const SizedBox(height: 6),
                        CupertinoTextField(
                          controller: _secretCtrl,
                          placeholder:
                              'Optional Secret (CLOUDEX_SOCIAL_SECRET)',
                          obscureText: true,
                          placeholderStyle: TextStyle(
                              color: palette.mutedText, fontSize: 12.5),
                          style: TextStyle(
                              color: palette.primaryText, fontSize: 13),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 9),
                          decoration: BoxDecoration(
                            color: elevatedSolid,
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerRight,
                          child: CupertinoButton(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 6),
                            minimumSize: const Size(64, 34),
                            color: isDark
                                ? const Color(0xFFF4F4F6)
                                : const Color(0xFF18181B),
                            borderRadius: BorderRadius.circular(10),
                            onPressed: () async {
                              final messenger = ScaffoldMessenger.of(context);
                              await SocialMediaDownloadService
                                  .setCustomBackendConfig(
                                url: _backendCtrl.text,
                                secret: _secretCtrl.text,
                              );
                              if (mounted) {
                                setState(() => _showBackendConfig = false);
                                messenger.showSnackBar(
                                  const SnackBar(
                                    content:
                                        Text('yt-dlp backend config saved.'),
                                  ),
                                );
                              }
                            },
                            child: Text(
                              'Save Server',
                              style: TextStyle(
                                color: isDark
                                    ? const Color(0xFF111318)
                                    : Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 4),
                        decoration: BoxDecoration(
                          color: cardTint,
                          borderRadius: BorderRadius.circular(14),
                          border: solidBorder,
                        ),
                        child: CupertinoTextField(
                          controller: _urlCtrl,
                          enabled: !_isResolving && !_isImporting,
                          minLines: 1,
                          maxLines: 3,
                          placeholder:
                              'Paste link (YouTube, Drive, Telegram, FB, IG, X, TikTok)...',
                          placeholderStyle:
                              TextStyle(color: palette.mutedText, fontSize: 13),
                          style: TextStyle(
                              color: palette.primaryText, fontSize: 13.5),
                          decoration: null,
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          onChanged: (_) => setState(() {}),
                          onSubmitted: (_) => _resolveLink(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    GestureDetector(
                      onTap: (_isResolving || _isImporting)
                          ? null
                          : _pasteClipboard,
                      child: Container(
                        decoration: BoxDecoration(
                          color: elevatedSolid,
                          borderRadius: BorderRadius.circular(12),
                          border: solidBorder,
                        ),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 11, vertical: 11),
                        child: Icon(
                          CupertinoIcons.doc_on_clipboard,
                          color: palette.primaryText,
                          size: 18,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    GestureDetector(
                      onTap:
                          (_isResolving || _isImporting) ? null : _resolveLink,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 15, vertical: 11),
                        decoration: BoxDecoration(
                          color: palette.primaryAccent,
                          borderRadius: BorderRadius.circular(13),
                        ),
                        child: _isResolving
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CupertinoActivityIndicator(
                                  color: Colors.white,
                                ),
                              )
                            : const Text(
                                'Fetch',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                      ),
                    ),
                  ],
                ),
                if (SocialMediaDownloadService.extractUrls(_urlCtrl.text)
                        .isNotEmpty &&
                    !_isResolving) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          () {
                            final urls = SocialMediaDownloadService.extractUrls(
                                _urlCtrl.text);
                            if (urls.length > 1) {
                              return '${urls.length} links ready for Background Queue';
                            }
                            return 'Detected: ${SocialMediaDownloadService.platformDisplayName(platform)}';
                          }(),
                          style: const TextStyle(
                            color: Color(0xFF22C55E),
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: isDark
                              ? const Color(0xFFF4F4F6)
                              : const Color(0xFF18181B),
                          foregroundColor:
                              isDark ? const Color(0xFF111318) : Colors.white,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 7),
                          minimumSize: const Size(0, 32),
                        ),
                        onPressed: () => _queueAllInBackground(state),
                        icon: const Icon(CupertinoIcons.tray_arrow_down_fill,
                            size: 14),
                        label: const Text(
                          'Queue Background',
                          style: TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                ],
                if (_errorText != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(11),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF2C1417)
                          : const Color(0xFFFEE2E2),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isDark
                            ? const Color(0xFF7F1D1D)
                            : const Color(0xFFFCA5A5),
                      ),
                    ),
                    child: Text(
                      _errorText!,
                      style: TextStyle(
                        color: isDark
                            ? const Color(0xFFFCA5A5)
                            : const Color(0xFF991B1B),
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                ],
                if (_pendingPrivateTelegramUrl != null) ...[
                  const SizedBox(height: 12),
                  _buildPrivateTelegramCard(
                    state: state,
                    palette: palette,
                    isDark: isDark,
                    cardTint: cardTint,
                    solidBorder: solidBorder,
                  ),
                ],
                if (_driveResult != null) ...[
                  const SizedBox(height: 14),
                  _buildGoogleDriveBrowserCard(
                    state: state,
                    palette: palette,
                    isDark: isDark,
                    cardTint: cardTint,
                    solidBorder: solidBorder,
                  ),
                ],
                if (_package != null) ...[
                  const SizedBox(height: 14),
                  Container(
                    decoration: BoxDecoration(
                      color: cardTint,
                      borderRadius: BorderRadius.circular(16),
                      border: solidBorder,
                    ),
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: _package!.thumbnailUrl.isNotEmpty
                              ? Image.network(
                                  _package!.thumbnailUrl,
                                  width: 56,
                                  height: 56,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => Container(
                                    width: 56,
                                    height: 56,
                                    color: isDark
                                        ? Colors.white10
                                        : Colors.black12,
                                    child: Icon(
                                      CupertinoIcons.play_rectangle_fill,
                                      color: palette.primaryText,
                                    ),
                                  ),
                                )
                              : Container(
                                  width: 56,
                                  height: 56,
                                  color:
                                      isDark ? Colors.white10 : Colors.black12,
                                  child: Icon(
                                    CupertinoIcons.play_rectangle_fill,
                                    color: palette.primaryText,
                                  ),
                                ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _package!.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: palette.primaryText,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                [
                                  SocialMediaDownloadService
                                      .platformDisplayName(_package!.platform),
                                  if (_package!.author.isNotEmpty)
                                    _package!.author,
                                  _sourceBadgeText(_package!.source),
                                ].join(' · '),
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
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Text(
                        'SELECT MEDIA (${_selectedIds.length})',
                        style: TextStyle(
                          color: palette.mutedText,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                        ),
                      ),
                      const Spacer(),
                      if (_package!.items.length > 1)
                        GestureDetector(
                          onTap: () {
                            setState(() {
                              if (_selectedIds.length ==
                                  _package!.items.length) {
                                _selectedIds.clear();
                              } else {
                                _selectedIds
                                    .addAll(_package!.items.map((e) => e.id));
                              }
                            });
                          },
                          child: Text(
                            _selectedIds.length == _package!.items.length
                                ? 'Clear All'
                                : 'Select All',
                            style: TextStyle(
                              color: palette.primaryText,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 200),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: _package!.items.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 6),
                      itemBuilder: (_, idx) {
                        final item = _package!.items[idx];
                        final checked = _selectedIds.contains(item.id);
                        return GestureDetector(
                          onTap: _isImporting
                              ? null
                              : () {
                                  HapticFeedback.selectionClick();
                                  setState(() {
                                    if (checked) {
                                      _selectedIds.remove(item.id);
                                    } else {
                                      _selectedIds.add(item.id);
                                    }
                                  });
                                },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 10),
                            decoration: BoxDecoration(
                              color: checked
                                  ? (isDark
                                      ? const Color(0xFF1D2736)
                                      : const Color(0xFFDBEAFE))
                                  : cardTint,
                              borderRadius: BorderRadius.circular(12),
                              border: checked
                                  ? Border.all(
                                      color: const Color(0xFF0A84FF),
                                    )
                                  : solidBorder,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  _kindIcon(item.kind),
                                  size: 18,
                                  color: palette.primaryText,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    item.label,
                                    style: TextStyle(
                                      color: palette.primaryText,
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                if (item.formattedSize.isNotEmpty) ...[
                                  Text(
                                    item.formattedSize,
                                    style: TextStyle(
                                      color: palette.mutedText,
                                      fontSize: 12,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                ],
                                Icon(
                                  checked
                                      ? CupertinoIcons.checkmark_circle_fill
                                      : CupertinoIcons.circle,
                                  size: 20,
                                  color: checked
                                      ? palette.primaryText
                                      : palette.mutedText,
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          decoration: BoxDecoration(
                            color: cardTint,
                            borderRadius: BorderRadius.circular(12),
                            border: solidBorder,
                          ),
                          child: DropdownButtonHideUnderline(
                            child: DropdownButton<String?>(
                              value: _selectedFolder,
                              isExpanded: true,
                              dropdownColor: cardTint,
                              style: TextStyle(
                                color: palette.primaryText,
                                fontSize: 13,
                              ),
                              items: [
                                const DropdownMenuItem<String?>(
                                  value: null,
                                  child: Text(
                                      'Auto Folder (Photos / Music / Files)'),
                                ),
                                for (final folder in state.folders)
                                  DropdownMenuItem<String?>(
                                    value: folder.name,
                                    child: Text('Folder: ${folder.name}'),
                                  ),
                              ],
                              onChanged: _isImporting
                                  ? null
                                  : (v) => setState(() => _selectedFolder = v),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      GestureDetector(
                        onTap: _isImporting
                            ? null
                            : () => setState(() => _isVault = !_isVault),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 11, vertical: 12),
                          decoration: BoxDecoration(
                            color: _isVault
                                ? (isDark
                                    ? const Color(0xFF132A1B)
                                    : const Color(0xFFDCFCE7))
                                : cardTint,
                            borderRadius: BorderRadius.circular(12),
                            border: _isVault
                                ? Border.all(
                                    color: const Color(0xFF22C55E),
                                  )
                                : solidBorder,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _isVault
                                    ? CupertinoIcons.lock_shield_fill
                                    : CupertinoIcons.lock_open,
                                size: 16,
                                color: _isVault
                                    ? const Color(0xFF22C55E)
                                    : palette.mutedText,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                'Vault',
                                style: TextStyle(
                                  color: _isVault
                                      ? const Color(0xFF22C55E)
                                      : palette.primaryText,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: CupertinoButton(
                      color: isDark
                          ? const Color(0xFFF4F4F6)
                          : const Color(0xFF18181B),
                      borderRadius: BorderRadius.circular(16),
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      onPressed: (_selectedIds.isEmpty || _isImporting)
                          ? null
                          : () => _startImport(state),
                      child: Text(
                        _isImporting
                            ? 'Queuing...'
                            : 'Queue ${_selectedIds.length} Item${_selectedIds.length == 1 ? '' : 's'} in Background',
                        style: TextStyle(
                          color:
                              isDark ? const Color(0xFF111318) : Colors.white,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
                AnimatedBuilder(
                  animation: SocialBackgroundQueueService.instance,
                  builder: (context, _) {
                    final q = SocialBackgroundQueueService.instance;
                    if (!q.hasAnyTasks) return const SizedBox.shrink();
                    final items = q.tasks;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Downloads · ${q.activeCount} active · ${q.tasks.length} total',
                                style: TextStyle(
                                  color: palette.secondaryText,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            if (q.completedCount > 0 || q.failedCount > 0)
                              GestureDetector(
                                onTap: q.clearFinished,
                                child: Text(
                                  'Clear done',
                                  style: TextStyle(
                                    color: palette.mutedText,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        for (final t in items)
                          Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 10),
                            decoration: BoxDecoration(
                              color: cardTint,
                              borderRadius: BorderRadius.circular(12),
                              border: solidBorder,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        t.title.isNotEmpty ? t.title : t.url,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: palette.primaryText,
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    if (t.isActive &&
                                        t.status !=
                                            SocialQueueStatus.paused) ...[
                                      const SizedBox(width: 8),
                                      Text(
                                        '${(t.progress * 100).round().clamp(0, 100)}%',
                                        style: TextStyle(
                                          color: palette.secondaryText,
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures()
                                          ],
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  t.statusText,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: t.status == SocialQueueStatus.failed
                                        ? Colors.redAccent
                                        : palette.mutedText,
                                    fontSize: 11.5,
                                  ),
                                ),
                                if (t.isActive &&
                                    t.status != SocialQueueStatus.paused) ...[
                                  const SizedBox(height: 7),
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(99),
                                    child: LinearProgressIndicator(
                                      value: t.progress > 0 ? t.progress : null,
                                      minHeight: 3,
                                      backgroundColor: isDark
                                          ? Colors.white12
                                          : Colors.black12,
                                      color: const Color(0xFF0A84FF),
                                    ),
                                  ),
                                ],
                                if (t.isActive ||
                                    t.status == SocialQueueStatus.failed) ...[
                                  const SizedBox(height: 8),
                                  Row(
                                    children: [
                                      if (t.status == SocialQueueStatus.paused)
                                        _queueControlChip(
                                          label: 'Continue',
                                          icon: CupertinoIcons.play_fill,
                                          palette: palette,
                                          onTap: () => q.resumeTask(t.id),
                                        )
                                      else if (t.isActive)
                                        _queueControlChip(
                                          label: 'Pause',
                                          icon: CupertinoIcons.pause_fill,
                                          palette: palette,
                                          onTap: () => q.pauseTask(t.id),
                                        )
                                      else if (t.status ==
                                          SocialQueueStatus.failed)
                                        _queueControlChip(
                                          label: 'Retry',
                                          icon: CupertinoIcons.refresh,
                                          palette: palette,
                                          onTap: () => q.retryTask(t.id),
                                        ),
                                      if (t.status ==
                                              SocialQueueStatus.queued ||
                                          t.status ==
                                              SocialQueueStatus.paused) ...[
                                        const SizedBox(width: 6),
                                        _queueControlChip(
                                          label: t.isPriority
                                              ? 'Priority'
                                              : 'First',
                                          icon: CupertinoIcons.arrow_up_to_line,
                                          palette: palette,
                                          highlighted: t.isPriority,
                                          onTap: () => q.prioritizeTask(t.id),
                                        ),
                                      ],
                                      const Spacer(),
                                      if (t.isActive)
                                        _queueControlChip(
                                          label: 'Cancel',
                                          icon: CupertinoIcons.xmark,
                                          palette: palette,
                                          destructive: true,
                                          onTap: () => q.cancelTask(t.id),
                                        ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildGoogleDriveBrowserCard({
    required CloudState state,
    required AppPalette palette,
    required bool isDark,
    required Color cardTint,
    required BoxBorder solidBorder,
  }) {
    final drive = _driveResult!;
    final allFoldersSelected = drive.folders.isNotEmpty &&
        _selectedDriveFolderIds.length == drive.folders.length;
    final allFilesSelected = drive.files.isNotEmpty &&
        _selectedDriveFileIds.length == drive.files.length;
    final everythingSelected =
        drive.totalCount > 0 &&
        (drive.folders.isEmpty || allFoldersSelected) &&
        (drive.files.isEmpty || allFilesSelected);
    final selectedTotal =
        _selectedDriveFolderIds.length + _selectedDriveFileIds.length;

    return Container(
      decoration: BoxDecoration(
        color: cardTint,
        borderRadius: BorderRadius.circular(16),
        border: solidBorder,
      ),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header with optional subfolder Back button + Title + Master Select All
          Row(
            children: [
              if (_driveStack.isNotEmpty)
                GestureDetector(
                  onTap: _navigateDriveBack,
                  child: Container(
                    width: 30,
                    height: 30,
                    margin: const EdgeInsets.only(right: 8),
                    decoration: BoxDecoration(
                      color: isDark ? Colors.white10 : Colors.black12,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      CupertinoIcons.chevron_back,
                      size: 16,
                      color: palette.primaryText,
                    ),
                  ),
                ),
              Icon(
                drive.isFolderLink
                    ? CupertinoIcons.folder_fill
                    : CupertinoIcons.doc_fill,
                color: const Color(0xFF34A853),
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      drive.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.primaryText,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      () {
                        final parts = <String>[];
                        if (drive.folders.isNotEmpty) {
                          parts.add(
                              '${drive.folders.length} ${drive.folders.length == 1 ? 'folder' : 'folders'}');
                        }
                        if (drive.files.isNotEmpty) {
                          parts.add(
                              '${drive.files.length} ${drive.files.length == 1 ? 'file' : 'files'}');
                        }
                        return parts.join(' · ');
                      }(),
                      style: TextStyle(
                        color: palette.mutedText,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
              if (drive.totalCount > 1)
                TextButton(
                  style: TextButton.styleFrom(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    minimumSize: const Size(0, 30),
                  ),
                  onPressed: () {
                    setState(() {
                      if (everythingSelected) {
                        _selectedDriveFolderIds.clear();
                        _selectedDriveFileIds.clear();
                      } else {
                        _selectedDriveFolderIds
                          ..clear()
                          ..addAll(drive.folders.map((f) => f.id));
                        _selectedDriveFileIds
                          ..clear()
                          ..addAll(drive.files.map((f) => f.id));
                      }
                    });
                  },
                  child: Text(
                    everythingSelected ? 'Deselect All' : 'Select All',
                    style: TextStyle(
                      color: palette.primaryAccent,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),

          // Folders Section (shown only when folders exist)
          if (drive.folders.isNotEmpty) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Text(
                  'Folders (${drive.folders.length})',
                  style: TextStyle(
                    color: palette.secondaryText,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                GestureDetector(
                  onTap: () {
                    setState(() {
                      if (allFoldersSelected) {
                        _selectedDriveFolderIds.clear();
                      } else {
                        _selectedDriveFolderIds
                          ..clear()
                          ..addAll(drive.folders.map((f) => f.id));
                      }
                    });
                  },
                  child: Text(
                    allFoldersSelected ? 'Clear Folders' : 'Select All Folders',
                    style: TextStyle(
                      color: palette.primaryAccent,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 165),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: drive.folders.length,
                separatorBuilder: (_, __) => const SizedBox(height: 6),
                itemBuilder: (_, idx) {
                  final folder = drive.folders[idx];
                  final checked = _selectedDriveFolderIds.contains(folder.id);
                  return Container(
                    decoration: BoxDecoration(
                      color: checked
                          ? palette.primaryAccent.withValues(alpha: 0.14)
                          : (isDark
                              ? const Color(0xFF14161B)
                              : const Color(0xFFFFFFFF)),
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(
                        color: checked
                            ? palette.primaryAccent
                            : (isDark
                                ? const Color(0xFF2B2E38)
                                : const Color(0xFFE5E7EB)),
                      ),
                    ),
                    child: Row(
                      children: [
                        Checkbox(
                          value: checked,
                          activeColor: palette.primaryAccent,
                          onChanged: (v) {
                            setState(() {
                              if (v == true) {
                                _selectedDriveFolderIds.add(folder.id);
                              } else {
                                _selectedDriveFolderIds.remove(folder.id);
                              }
                            });
                          },
                        ),
                        const Icon(
                          CupertinoIcons.folder_fill,
                          color: Color(0xFFF59E0B),
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _openDriveSubfolder(folder),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              child: Text(
                                folder.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: palette.primaryText,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ),
                        IconButton(
                          icon: Icon(
                            CupertinoIcons.chevron_right,
                            size: 16,
                            color: palette.mutedText,
                          ),
                          onPressed: () => _openDriveSubfolder(folder),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],

          // Files Section (shown only when files exist)
          if (drive.files.isNotEmpty) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Text(
                  'Files (${drive.files.length})',
                  style: TextStyle(
                    color: palette.secondaryText,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                if (drive.files.length > 1)
                  GestureDetector(
                    onTap: () {
                      setState(() {
                        if (allFilesSelected) {
                          _selectedDriveFileIds.clear();
                        } else {
                          _selectedDriveFileIds
                            ..clear()
                            ..addAll(drive.files.map((f) => f.id));
                        }
                      });
                    },
                    child: Text(
                      allFilesSelected ? 'Clear Files' : 'Select All Files',
                      style: TextStyle(
                        color: palette.primaryAccent,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 200),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: drive.files.length,
                separatorBuilder: (_, __) => const SizedBox(height: 6),
                itemBuilder: (_, idx) {
                  final file = drive.files[idx];
                  final checked = _selectedDriveFileIds.contains(file.id);
                  return GestureDetector(
                    onTap: () {
                      setState(() {
                        if (checked) {
                          _selectedDriveFileIds.remove(file.id);
                        } else {
                          _selectedDriveFileIds.add(file.id);
                        }
                      });
                    },
                    child: Container(
                      padding: const EdgeInsets.only(right: 10),
                      decoration: BoxDecoration(
                        color: checked
                            ? palette.primaryAccent.withValues(alpha: 0.14)
                            : (isDark
                                ? const Color(0xFF14161B)
                                : const Color(0xFFFFFFFF)),
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(
                          color: checked
                              ? palette.primaryAccent
                              : (isDark
                                  ? const Color(0xFF2B2E38)
                                  : const Color(0xFFE5E7EB)),
                        ),
                      ),
                      child: Row(
                        children: [
                          Checkbox(
                            value: checked,
                            activeColor: palette.primaryAccent,
                            onChanged: (v) {
                              setState(() {
                                if (v == true) {
                                  _selectedDriveFileIds.add(file.id);
                                } else {
                                  _selectedDriveFileIds.remove(file.id);
                                }
                              });
                            },
                          ),
                          Icon(
                            _kindIcon(file.itemKind),
                            color: palette.primaryAccent,
                            size: 17,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              file.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: palette.primaryText,
                                fontSize: 12.8,
                                fontWeight: FontWeight.w500,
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

          // Import CTA button
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: palette.primaryAccent,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(13),
                ),
              ),
              onPressed: (selectedTotal == 0 || _isImporting)
                  ? null
                  : () => _startDriveImport(state),
              icon: _isImporting
                  ? const SizedBox(
                      width: 15,
                      height: 15,
                      child: CupertinoActivityIndicator(color: Colors.white),
                    )
                  : const Icon(CupertinoIcons.cloud_download_fill, size: 17),
              label: Text(
                _isImporting
                    ? 'Preparing Google Drive files...'
                    : (selectedTotal == 0
                        ? 'Select folders or files to import'
                        : 'Import $selectedTotal Selected to Cloud'),
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  _OfficialBrandMeta _resolveOfficialBrandMeta(
    String rawUrl,
    SocialMediaPlatform platform,
  ) {
    final trimmed = rawUrl.trim();
    final uri = Uri.tryParse(trimmed);
    final host = (uri?.host ?? '').toLowerCase().replaceFirst('www.', '');
    final lower = trimmed.toLowerCase();

    if (platform == SocialMediaPlatform.telegram ||
        host == 't.me' ||
        host.contains('telegram.me') ||
        host.contains('telegram.dog')) {
      final isPriv = TelegramSessionService.isPrivateTelegramUrl(trimmed);
      return _OfficialBrandMeta(
        keyId: 'telegram',
        name: 'Telegram',
        subtitle: isPriv
            ? 'Private Telegram Media'
            : 'Public Telegram Channel Media',
        accentColor: const Color(0xFF229ED9),
        bgColor: const Color(0xFF229ED9),
        svgData:
            '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg"><path fill="#FFFFFF" d="M20.7 4.4 3.5 11.1c-1.2.5-1.2 1.2-.2 1.5l4.4 1.4 10.2-6.4c.5-.3.9-.1.6.2l-8.3 7.5-.3 4.5c.4 0 .6-.2.9-.4l2.2-2.1 4.5 3.3c.8.5 1.4.2 1.6-.8l2.9-13.7c.3-1.2-.5-1.7-1.3-1.3Z"/></svg>',
        detected: true,
      );
    }
    if (platform == SocialMediaPlatform.googleDrive ||
        host.contains('drive.google.com') ||
        host.contains('docs.google.com')) {
      return const _OfficialBrandMeta(
        keyId: 'google_drive',
        name: 'Google Drive',
        subtitle: 'Google Drive Folder & File Import',
        accentColor: Color(0xFF0F9D58),
        bgColor: Color(0xFF1A73E8),
        svgData:
            '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg"><path fill="#0066DA" d="M7.7 3.5h8.6l6.7 11.5-4.3 7.5H5.3L1 15 7.7 3.5Z" opacity="0"/><path fill="#4285F4" d="M8.5 3.5h7l6.5 11.2h-7L8.5 3.5Z"/><path fill="#0F9D58" d="M8.5 3.5 2 14.7l3.5 6L12 9.5 8.5 3.5Z"/><path fill="#F4B400" d="M5.5 20.7h13l3.5-6h-13l-3.5 6Z"/></svg>',
        detected: true,
      );
    }
    if (platform == SocialMediaPlatform.youtube ||
        host.contains('youtube.com') ||
        host.contains('youtu.be')) {
      return const _OfficialBrandMeta(
        keyId: 'youtube',
        name: 'YouTube',
        subtitle: 'Official YouTube Video / Audio',
        accentColor: Color(0xFFFF0033),
        bgColor: Color(0xFFFF0033),
        svgData:
            '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg"><path fill="#FFFFFF" d="M23.5 6.2a3 3 0 0 0-2.1-2.1C19.5 3.5 12 3.5 12 3.5s-7.5 0-9.4.6A3 3 0 0 0 .5 6.2 31.4 31.4 0 0 0 0 12a31.4 31.4 0 0 0 .5 5.8 3 3 0 0 0 2.1 2.1c1.9.6 9.4.6 9.4.6s7.5 0 9.4-.6a3 3 0 0 0 2.1-2.1A31.4 31.4 0 0 0 24 12a31.4 31.4 0 0 0-.5-5.8ZM9.6 15.6V8.4l6.3 3.6-6.3 3.6Z"/></svg>',
        detected: true,
      );
    }
    if (platform == SocialMediaPlatform.tiktok || host.contains('tiktok.com')) {
      return const _OfficialBrandMeta(
        keyId: 'tiktok',
        name: 'TikTok',
        subtitle: 'Official TikTok Video',
        accentColor: Color(0xFFFE2C55),
        bgColor: Color(0xFF010101),
        svgData:
            '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg"><path fill="#25F4EE" d="M16.6 5.8A4.8 4.8 0 0 1 15.2 2h-3v13.2a2.6 2.6 0 1 1-1.8-2.5V9.6a5.6 5.6 0 1 0 4.8 5.6V8.5a7.8 7.8 0 0 0 4.5 1.4V6.9a4.8 4.8 0 0 1-3.1-1.1Z" transform="translate(-0.7,-0.6)"/><path fill="#FE2C55" d="M16.6 5.8A4.8 4.8 0 0 1 15.2 2h-3v13.2a2.6 2.6 0 1 1-1.8-2.5V9.6a5.6 5.6 0 1 0 4.8 5.6V8.5a7.8 7.8 0 0 0 4.5 1.4V6.9a4.8 4.8 0 0 1-3.1-1.1Z" transform="translate(0.7,0.6)"/><path fill="#FFFFFF" d="M16.6 5.8A4.8 4.8 0 0 1 15.2 2h-3v13.2a2.6 2.6 0 1 1-1.8-2.5V9.6a5.6 5.6 0 1 0 4.8 5.6V8.5a7.8 7.8 0 0 0 4.5 1.4V6.9a4.8 4.8 0 0 1-3.1-1.1Z"/></svg>',
        detected: true,
      );
    }
    if (platform == SocialMediaPlatform.instagram ||
        host.contains('instagram.com')) {
      return const _OfficialBrandMeta(
        keyId: 'instagram',
        name: 'Instagram',
        subtitle: 'Official Instagram Reel / Post',
        accentColor: Color(0xFFE1306C),
        bgColor: Color(0xFFE1306C),
        gradientColors: [
          Color(0xFFF58529),
          Color(0xFFDD2A7B),
          Color(0xFF8134AF),
        ],
        svgData:
            '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg"><rect x="3" y="3" width="18" height="18" rx="5" fill="none" stroke="#FFFFFF" stroke-width="2"/><circle cx="12" cy="12" r="4" fill="none" stroke="#FFFFFF" stroke-width="2"/><circle cx="17.5" cy="6.5" r="1.2" fill="#FFFFFF"/></svg>',
        detected: true,
      );
    }
    if (platform == SocialMediaPlatform.x ||
        host == 'x.com' ||
        host.contains('twitter.com')) {
      return const _OfficialBrandMeta(
        keyId: 'x',
        name: 'X (Twitter)',
        subtitle: 'Official X Media Post',
        accentColor: Color(0xFF1D9BF0),
        bgColor: Color(0xFF000000),
        svgData:
            '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg"><path fill="#FFFFFF" d="M18.2 2.2h3.3l-7.2 8.2 8.5 11.4h-6.7l-5.2-6.8-6 6.8H1.6l7.7-8.8L1.2 2.2H8l4.7 6.2 5.5-6.2Zm-1.2 17.6h1.8L7.1 4.1H5.2l11.8 15.7Z"/></svg>',
        detected: true,
      );
    }
    if (platform == SocialMediaPlatform.facebook ||
        host.contains('facebook.com') ||
        host.contains('fb.watch')) {
      return const _OfficialBrandMeta(
        keyId: 'facebook',
        name: 'Facebook',
        subtitle: 'Official Facebook Video / Reel',
        accentColor: Color(0xFF1877F2),
        bgColor: Color(0xFF1877F2),
        svgData:
            '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg"><path fill="#FFFFFF" d="M14.5 21v-8h2.7l.4-3h-3.1V8.1c0-.9.3-1.6 1.6-1.6h1.7V3.8c-.3 0-1.3-.1-2.5-.1-2.5 0-4.2 1.5-4.2 4.3V10H8.5v3h2.6v8h3.4Z"/></svg>',
        detected: true,
      );
    }
    if (host.contains('reddit.com') || host.contains('redd.it')) {
      return const _OfficialBrandMeta(
        keyId: 'reddit',
        name: 'Reddit',
        subtitle: 'Official Reddit Media',
        accentColor: Color(0xFFFF4500),
        bgColor: Color(0xFFFF4500),
        svgData:
            '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg"><circle cx="12" cy="13" r="6.5" fill="#FFFFFF"/><circle cx="9.6" cy="12.5" r="1.1" fill="#FF4500"/><circle cx="14.4" cy="12.5" r="1.1" fill="#FF4500"/><path d="M9.4 15.5c1 .9 4.2.9 5.2 0" fill="none" stroke="#FF4500" stroke-width="1.2" stroke-linecap="round"/><path d="M12 6.5 13.5 3l3.3.8" fill="none" stroke="#FFFFFF" stroke-width="1.5" stroke-linecap="round"/><circle cx="17.8" cy="4.1" r="1.3" fill="#FFFFFF"/></svg>',
        detected: true,
      );
    }
    if (host.contains('spotify.com')) {
      return const _OfficialBrandMeta(
        keyId: 'spotify',
        name: 'Spotify',
        subtitle: 'Official Spotify Link',
        accentColor: Color(0xFF1DB954),
        bgColor: Color(0xFF1DB954),
        svgData:
            '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg"><path d="M5.5 9.2c4.2-1.2 9.4-.9 13.2 1.2" fill="none" stroke="#FFFFFF" stroke-width="2" stroke-linecap="round"/><path d="M6.8 13.1c3.4-.9 7.6-.6 10.6 1" fill="none" stroke="#FFFFFF" stroke-width="1.8" stroke-linecap="round"/><path d="M8.1 16.8c2.6-.7 5.8-.5 8.1.8" fill="none" stroke="#FFFFFF" stroke-width="1.6" stroke-linecap="round"/></svg>',
        detected: true,
      );
    }
    if (host.contains('pinterest.') || host.contains('pin.it')) {
      return const _OfficialBrandMeta(
        keyId: 'pinterest',
        name: 'Pinterest',
        subtitle: 'Official Pinterest Pin',
        accentColor: Color(0xFFE60023),
        bgColor: Color(0xFFE60023),
        svgData:
            '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg"><path fill="#FFFFFF" d="M12.2 3C7.2 3 4.5 6.3 4.5 9.9c0 1.7.9 3.8 2.4 4.5.2.1.4 0 .4-.2l.3-1.4c.1-.2 0-.3-.1-.5-.5-.6-.9-1.6-.9-2.6 0-2.5 1.9-4.9 5.2-4.9 2.8 0 4.7 1.9 4.7 4.5 0 3-1.5 5.1-3.5 5.1-1.1 0-1.9-.9-1.6-2 .3-1.3.9-2.7.9-3.6 0-.8-.5-1.5-1.4-1.5-1.1 0-2 1.1-2 2.6 0 1 .3 1.6.3 1.6l-1.3 5.4c-.3 1.4 0 3.2 0 3.4 0 .1.2.2.3.1.1-.2 1.6-2 2.1-3.8l.8-3c.4.7 1.5 1.4 2.7 1.4 3.5 0 6.1-3.2 6.1-7.2C19.8 6.1 16.7 3 12.2 3Z"/></svg>',
        detected: true,
      );
    }
    if (host.contains('t.me') || host.contains('telegram.')) {
      return const _OfficialBrandMeta(
        keyId: 'telegram',
        name: 'Telegram',
        subtitle: 'Official Telegram Link',
        accentColor: Color(0xFF26A5E4),
        bgColor: Color(0xFF26A5E4),
        svgData:
            '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg"><path fill="#FFFFFF" d="M20.6 4.4 3.4 11c-1.1.4-1.1 1.1-.2 1.4l4.4 1.4 10.2-6.4c.5-.3.9-.1.6.2l-8.3 7.5-.3 4.6c.4 0 .6-.2.9-.5l2.2-2.1 4.5 3.3c.8.5 1.4.2 1.6-.8l3-14.1c.3-1.2-.5-1.7-1.4-1.1Z"/></svg>',
        detected: true,
      );
    }
    if (host.contains('twitch.tv')) {
      return const _OfficialBrandMeta(
        keyId: 'twitch',
        name: 'Twitch',
        subtitle: 'Official Twitch Clip / VOD',
        accentColor: Color(0xFF9146FF),
        bgColor: Color(0xFF9146FF),
        svgData:
            '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg"><path fill="#FFFFFF" d="M4.5 3 3 6.8V19h4.5v2.5L10.3 19h3.2L19.5 13V3h-15Zm13.2 9.2-2.7 2.8h-4l-2.3 2.3V15H5.2V4.8h12.5v7.4ZM14 7.5h1.8v4.2H14V7.5Zm-4.2 0h1.8v4.2H9.8V7.5Z"/></svg>',
        detected: true,
      );
    }
    if (host.isNotEmpty &&
        (lower.startsWith('http://') || lower.startsWith('https://'))) {
      final cleanTitle = host.split('.').first;
      final prettyName = cleanTitle.isNotEmpty
          ? '${cleanTitle[0].toUpperCase()}${cleanTitle.substring(1)}'
          : host;
      return _OfficialBrandMeta(
        keyId: 'web_$host',
        name: prettyName,
        subtitle: host,
        accentColor: const Color(0xFF0A84FF),
        bgColor: const Color(0xFF1F2937),
        faviconUrl:
            'https://www.google.com/s2/favicons?domain=${Uri.encodeComponent(host)}&sz=128',
        detected: true,
      );
    }
    return const _OfficialBrandMeta(
      keyId: 'default',
      name: 'CloudeX Cloud',
      subtitle: 'Paste any link',
      accentColor: Color(0xFF0A84FF),
      bgColor: Color(0xFF0A84FF),
      detected: false,
    );
  }

  Widget _buildOfficialSourceBadge(
    _OfficialBrandMeta meta,
    AppPalette palette,
    bool isDark,
  ) {
    if (!meta.detected) {
      return Container(
        key: const ValueKey('brand_default'),
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: palette.primaryAccent.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(
          CupertinoIcons.cloud_download_fill,
          color: palette.primaryText,
          size: 20,
        ),
      );
    }

    if (meta.svgData != null) {
      return Container(
        key: ValueKey('brand_${meta.keyId}'),
        width: 42,
        height: 42,
        padding: const EdgeInsets.all(9),
        decoration: BoxDecoration(
          color: meta.gradientColors == null ? meta.bgColor : null,
          gradient: meta.gradientColors != null
              ? LinearGradient(
                  begin: Alignment.bottomLeft,
                  end: Alignment.topRight,
                  colors: meta.gradientColors!,
                )
              : null,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: Colors.white.withValues(alpha: isDark ? 0.16 : 0.12),
          ),
          boxShadow: [
            BoxShadow(
              color: meta.accentColor.withValues(alpha: 0.28),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: SvgPicture.string(meta.svgData!, fit: BoxFit.contain),
      );
    }

    return Container(
      key: ValueKey('brand_${meta.keyId}'),
      width: 42,
      height: 42,
      padding: const EdgeInsets.all(7),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1C1C1E) : const Color(0xFFF2F2F7),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.14)
              : Colors.black.withValues(alpha: 0.08),
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: Image.network(
          meta.faviconUrl!,
          fit: BoxFit.contain,
          errorBuilder: (_, __, ___) => Icon(
            CupertinoIcons.globe,
            color: palette.primaryAccent,
            size: 20,
          ),
        ),
      ),
    );
  }

  Widget _queueControlChip({
    required String label,
    required IconData icon,
    required AppPalette palette,
    required VoidCallback onTap,
    bool highlighted = false,
    bool destructive = false,
  }) {
    final isDark = palette.isDark;
    final fg = destructive
        ? (isDark ? const Color(0xFFFCA5A5) : const Color(0xFFB91C1C))
        : (highlighted ? Colors.white : palette.primaryText);
    final bg = destructive
        ? (isDark ? const Color(0xFF2E1417) : const Color(0xFFFEE2E2))
        : (highlighted
            ? const Color(0xFF0A84FF)
            : (isDark ? const Color(0xFF242731) : const Color(0xFFE5E7EB)));
    final borderColor = destructive
        ? (isDark ? const Color(0xFF7F1D1D) : const Color(0xFFFCA5A5))
        : (highlighted
            ? const Color(0xFF0A84FF)
            : (isDark ? const Color(0xFF343846) : const Color(0xFFD1D5DB)));
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: borderColor,
            width: 0.8,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 12, color: fg),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                color: fg,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OfficialBrandMeta {
  final String keyId;
  final String name;
  final String subtitle;
  final Color accentColor;
  final Color bgColor;
  final List<Color>? gradientColors;
  final String? svgData;
  final String? faviconUrl;
  final bool detected;

  const _OfficialBrandMeta({
    required this.keyId,
    required this.name,
    required this.subtitle,
    required this.accentColor,
    required this.bgColor,
    this.gradientColors,
    this.svgData,
    this.faviconUrl,
    required this.detected,
  });
}
