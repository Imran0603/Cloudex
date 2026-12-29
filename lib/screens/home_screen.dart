import 'dart:async';
import 'dart:io';
import 'dart:ui';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:file_picker/file_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/cloud_file.dart';
import '../models/ota_release_info.dart';
import '../services/cloud_state.dart';
import 'media_space_screen.dart';
import 'music_studio_screen.dart';
import '../task/screens/cloudex_task_screen.dart';
import 'storage_manager_screen.dart';
import 'profile_screen.dart';
import 'version_history_screen.dart';
import '../widgets/ios_media_viewer.dart';
import '../widgets/ai_ask_dialog.dart';
import '../widgets/ai_smart_name_dialog.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/cloudex_activity_capsule.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/social_import_sheet.dart';
import '../widgets/video_thumbnail_widget.dart';
import '../widgets/ffmpeg_resolution_sheet.dart';
import 'friends_sharing_screen.dart';
import 'linked_devices_screen.dart';
import '../services/social_media_download_service.dart';
import '../services/account_service.dart';
import '../services/external_file_opener.dart';
import '../services/ota_update_service.dart';
import '../services/ota_notification_service.dart';
import '../services/shorebird_patch_service.dart';
import '../services/remote_ui_config_service.dart';
import '../services/system_notice_service.dart';
import '../theme/app_theme.dart';
import 'global_search_screen.dart';
import 'learning_hub_screen.dart';

/// Redesigned CloudeX Home Screen matching the exact user design specification
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  final TextEditingController _searchCtrl = TextEditingController();
  List<CloudFile> _searchResults = [];
  bool _isSearching = false;
  bool _showSearchBar = false;
  String? _profileDisplayName;
  String? _profileAvatarPath;
  Timer? _otaPollTimer;
  OtaReleaseInfo? _availableOtaRelease;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadLocalProfile();
    OtaNotificationService.init();
    OtaNotificationService.onNotificationPayload
        .addListener(_handleNotificationPayload);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        final cloud = Provider.of<CloudState>(context, listen: false);
        unawaited(SocialBackgroundQueueService.instance.restoreQueue(cloud));
      }
      Future.delayed(const Duration(seconds: 4), () {
        if (mounted) _checkOtaAndNotify(showDialogIfNew: true);
      });
    });

    _otaPollTimer = Timer.periodic(const Duration(minutes: 15), (_) {
      if (mounted) _checkOtaAndNotify(showDialogIfNew: false);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      _checkOtaAndNotify(showDialogIfNew: true);
    }
  }

  Future<void> _checkOtaAndNotify({required bool showDialogIfNew}) async {
    // 1. Check instant small Shorebird Dart/UI patch first (Android + iOS).
    unawaited(ShorebirdPatchService.instance.checkAndDownloadPatch());

    // 2. Check full / Smart Delta APK release manifest.
    final release = await OtaUpdateService().checkUpdate();
    if (!mounted) return;
    if (release == null) {
      if (_availableOtaRelease != null) {
        setState(() => _availableOtaRelease = null);
      }
      return;
    }
    if (_availableOtaRelease?.versionCode != release.versionCode) {
      setState(() => _availableOtaRelease = release);
    }
    await OtaNotificationService.notifyUpdateAvailableOnce(
      versionCode: release.versionCode,
      versionName: release.version,
      notes: release.releaseNotes,
    );
  }

  Future<void> _loadLocalProfile() async {
    await AccountService.instance.ensureInitialized();
    final acc = AccountService.instance.account;
    if (!mounted) return;
    setState(() {
      _profileDisplayName = acc.isSignedIn ? acc.username.trim() : null;
      _profileAvatarPath =
          acc.isSignedIn && acc.avatarPath != null && acc.avatarPath!.isNotEmpty
              ? acc.avatarPath
              : null;
    });
  }

  String _profileInitials(String? value) {
    final parts = (value ?? 'I')
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'I';
    return parts
        .take(2)
        .map((part) => part.characters.first.toUpperCase())
        .join();
  }

  Future<void> _openProfile() async {
    await Navigator.of(context).push(
      CupertinoPageRoute(builder: (_) => const ProfileScreen()),
    );
    await _loadLocalProfile();
  }

  void _handleNotificationPayload() {
    final payload = OtaNotificationService.onNotificationPayload.value;
    if (payload == null || !mounted) return;
    OtaNotificationService.onNotificationPayload.value = null;

    if (payload.startsWith('ota_install_file:')) {
      final path = payload.substring('ota_install_file:'.length);
      if (path.isNotEmpty) {
        OtaUpdateService.installApkFile(path);
      } else {
        Navigator.of(context).push(
          CupertinoPageRoute(builder: (_) => const VersionHistoryScreen()),
        );
      }
    } else if (payload == 'ota_install' || payload == 'ota_open_screen') {
      Navigator.of(context).push(
        CupertinoPageRoute(builder: (_) => const VersionHistoryScreen()),
      );
    } else if (payload == 'open_elearning') {
      Navigator.of(context).push(
        CupertinoPageRoute(builder: (_) => const LearningHubScreen()),
      );
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _otaPollTimer?.cancel();
    OtaNotificationService.onNotificationPayload
        .removeListener(_handleNotificationPayload);
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onSearch(String query, CloudState state) async {
    if (query.trim().isEmpty) {
      setState(() {
        _isSearching = false;
        _searchResults = [];
      });
      return;
    }
    setState(() => _isSearching = true);
    final results = await state.searchFilesWithAi(query);
    if (mounted) {
      setState(() {
        _searchResults = results;
        _isSearching = false;
      });
    }
  }

  String _getGreeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning';
    if (hour < 18) return 'Good afternoon';
    return 'Good evening';
  }

  String _formatSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    const tb = 1024 * 1024 * 1024 * 1024;
    if (bytes < tb) {
      return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
    }
    return '${(bytes / tb).toStringAsFixed(2)} TB';
  }

  Future<void> _uploadPickedFiles(
    BuildContext context,
    CloudState state,
    FilePickerResult? res,
  ) async {
    if (res == null) return;
    final validFiles = res.files.where((f) => f.path != null).toList();
    if (validFiles.isEmpty || !context.mounted) return;
    final confirmedNames = await UploadRenameDialog.confirmFilenames(
      context,
      validFiles.map((f) => f.name).toList(),
    );
    if (confirmedNames == null) return;
    final uploadedNames = <String>[];
    final localPathsByFilename = <String, String>{};
    for (int i = 0; i < validFiles.length; i++) {
      final f = validFiles[i];
      final targetName =
          i < confirmedNames.length ? confirmedNames[i] : f.name;
      await state.uploadFile(file: File(f.path!), filename: targetName);
      uploadedNames.add(targetName);
      localPathsByFilename[targetName] = f.path!;
      SystemNoticeService.instance.show(
        'Uploaded "$targetName" to CloudeX.',
        type: SystemNoticeType.success,
      );
      OtaNotificationService.showCloudNotification(
        title: 'Upload Complete',
        body: '"$targetName" is saved in your CloudeX cloud.',
      );
    }
    if (context.mounted) {
      await FfmpegResolutionSheet.promptAfterVideoUpload(
        context,
        filenames: uploadedNames,
        localPathsByFilename: localPathsByFilename,
      );
    }
  }

  void _showQuickAddSheet(BuildContext context, CloudState state) {
    CompactActionSheet.show(
      context,
      title: 'Upload to CloudeX',
      actions: [
        CompactActionItem(
          icon: CupertinoIcons.photo_fill,
          label: 'Photos & Images',
          onTap: () async {
            final res = await FilePicker.platform
                .pickFiles(type: FileType.image, allowMultiple: true);
            if (context.mounted) await _uploadPickedFiles(context, state, res);
          },
        ),
        CompactActionItem(
          icon: CupertinoIcons.film_fill,
          label: 'Videos',
          onTap: () async {
            final res = await FilePicker.platform
                .pickFiles(type: FileType.video, allowMultiple: true);
            if (context.mounted) await _uploadPickedFiles(context, state, res);
          },
        ),
        CompactActionItem(
          icon: CupertinoIcons.music_note_2,
          label: 'Music & Audio',
          onTap: () async {
            final res = await FilePicker.platform
                .pickFiles(type: FileType.audio, allowMultiple: true);
            if (context.mounted) await _uploadPickedFiles(context, state, res);
          },
        ),
        CompactActionItem(
          icon: CupertinoIcons.doc_text_fill,
          label: 'Documents & Files',
          onTap: () async {
            final res = await FilePicker.platform
                .pickFiles(type: FileType.any, allowMultiple: true);
            if (context.mounted) await _uploadPickedFiles(context, state, res);
          },
        ),
        CompactActionItem(
          icon: CupertinoIcons.link,
          label: 'Import YouTube / TikTok / X',
          onTap: () => SocialMediaImportSheet.show(context),
        ),
        CompactActionItem(
          icon: CupertinoIcons.eye_fill,
          label: 'Ask AI Vision (Image / OCR)',
          onTap: () => AiAskDialog.showVisionChat(context),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = Provider.of<CloudState>(context);
    final storage = state.storageOverview;
    final uiConfig = context.watch<RemoteUiConfigService>().config;
    final palette = AppPalette.of(context);
    final accent = palette.primaryAccent;
    final transferActive = state.isUploading || state.isDownloading;
    final statusColor = transferActive
        ? accent
        : state.isConnected
            ? const Color(0xFF22C55E)
            : const Color(0xFF858A94);
    final mediaFiles = state.rootGalleryMediaFiles;

    return Scaffold(
      backgroundColor: palette.background,
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          // ── TOP APP BAR (Page 1) ──
          SliverAppBar(
            pinned: true,
            backgroundColor: Colors.transparent,
            surfaceTintColor: Colors.transparent,
            shadowColor: Colors.transparent,
            elevation: 0,
            scrolledUnderElevation: 0,
            flexibleSpace: kIsWeb
                ? DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: const [0.0, 0.78, 1.0],
                        colors: [
                          palette.background.withValues(alpha: 0.96),
                          palette.background.withValues(alpha: 0.84),
                          palette.background.withValues(alpha: 0.0),
                        ],
                      ),
                    ),
                  )
                : ClipRect(
                    child: BackdropFilter(
                      filter: ImageFilter.blur(
                        sigmaX: 18,
                        sigmaY: 18,
                        tileMode: TileMode.clamp,
                      ),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            stops: const [0.0, 0.78, 1.0],
                            colors: [
                              palette.background.withValues(alpha: 0.92),
                              palette.background.withValues(alpha: 0.78),
                              palette.background.withValues(alpha: 0.0),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
            leadingWidth: 56,
            leading: Padding(
              padding: const EdgeInsets.only(left: 16),
              child: Center(
                child: GestureDetector(
                  onTap: _openProfile,
                  child: Builder(
                    builder: (ctx) {
                      final acc = ctx.watch<AccountService>().account;
                      final hasPhoto = !kIsWeb &&
                          acc.isSignedIn &&
                          acc.avatarPath != null &&
                          acc.avatarPath!.isNotEmpty &&
                          File(acc.avatarPath!).existsSync();
                      return Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: acc.isSignedIn
                              ? accent.withValues(alpha: 0.2)
                              : palette.secondarySurface,
                          border: Border.all(
                            color: palette.border,
                            width: 1.0,
                          ),
                        ),
                        child: ClipOval(
                          child: hasPhoto
                              ? Image.file(File(acc.avatarPath!),
                                  width: 38, height: 38, fit: BoxFit.cover)
                              : Center(
                                  child: acc.isSignedIn
                                      ? Text(
                                          _profileInitials(acc.username),
                                          style: TextStyle(
                                            color: accent,
                                            fontWeight: FontWeight.w700,
                                            fontSize: 13.5,
                                          ),
                                        )
                                      : Icon(
                                          CupertinoIcons.person_fill,
                                          color: palette.mutedText,
                                          size: 18,
                                        ),
                                ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
            title: const SizedBox.shrink(),
            actions: [
              // Search Button (Fluid Liquid Glass)
              LiquidGlassCircleButton(
                icon: CupertinoIcons.search,
                size: 38,
                iconSize: 18,
                onTap: () => GlobalSearchScreen.show(context),
                onLongPress: () =>
                    setState(() => _showSearchBar = !_showSearchBar),
              ),
              const SizedBox(width: 8),
              // Plus Button (Fluid Liquid Glass)
              LiquidGlassCircleButton(
                icon: CupertinoIcons.add,
                size: 38,
                iconSize: 20,
                onTap: () => _showQuickAddSheet(context, state),
              ),
              const SizedBox(width: 16),
            ],
          ),

          // ── SEARCH BAR EXPANDED (IF ACTIVE) ──
          if (_showSearchBar)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: LiquidGlass(
                  blur: 22,
                  refractStrength: 10.5,
                  borderRadius: BorderRadius.circular(16),
                  padding: EdgeInsets.zero,
                  child: CupertinoSearchTextField(
                    controller: _searchCtrl,
                    placeholder: 'Search files, photos, videos, and music…',
                    placeholderStyle:
                        TextStyle(color: palette.mutedText, fontSize: 14),
                    style: TextStyle(color: palette.primaryText, fontSize: 14),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 11),
                    backgroundColor: Colors.transparent,
                    itemColor: palette.mutedText,
                    onChanged: (val) => _onSearch(val, state),
                    onSubmitted: (val) => _onSearch(val, state),
                  ),
                ),
              ),
            ),

          // ── SEARCH RESULTS ──
          if (_showSearchBar && _searchCtrl.text.trim().isNotEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Container(
                  decoration: BoxDecoration(
                    color: palette.primarySurface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: palette.border),
                  ),
                  child: _searchResults.isEmpty && !_isSearching
                      ? Padding(
                          padding: const EdgeInsets.all(24),
                          child: Center(
                            child: Text('No matching files found.',
                                style: TextStyle(
                                    color: palette.secondaryText,
                                    fontSize: 13)),
                          ),
                        )
                      : ListView.separated(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: _searchResults.length,
                          separatorBuilder: (_, __) => Divider(
                              color: palette.border,
                              height: 1,
                              indent: 56),
                          itemBuilder: (ctx, idx) {
                            final file = _searchResults[idx];
                            return ListTile(
                              leading: Container(
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  color: accent.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Icon(
                                  file.isMedia
                                      ? CupertinoIcons.photo
                                      : file.isAudio
                                          ? CupertinoIcons.music_note
                                          : CupertinoIcons.doc_fill,
                                  color: accent,
                                  size: 18,
                                ),
                              ),
                              title: Text(file.filename,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      color: palette.primaryText,
                                      fontWeight: FontWeight.w600,
                                      fontSize: 13)),
                              subtitle: Text(
                                  '${file.extension.toUpperCase()} • ${file.formattedSize}',
                                  style: TextStyle(
                                      color: palette.secondaryText,
                                      fontSize: 11)),
                              trailing: Icon(CupertinoIcons.chevron_forward,
                                  color: palette.mutedText, size: 14),
                              onTap: () {
                                if (file.isMedia) {
                                  final mediaList = _searchResults
                                      .where((f) => f.isMedia)
                                      .toList();
                                  final mediaIdx = mediaList.indexOf(file);
                                  Navigator.of(context).push(CupertinoPageRoute(
                                    builder: (_) => IOSMediaViewer(
                                      file: file,
                                      hfToken: state.hfToken,
                                      state: state,
                                      playlist: mediaList,
                                      initialIndex:
                                          mediaIdx >= 0 ? mediaIdx : 0,
                                    ),
                                  ));
                                } else {
                                  AiAskDialog.show(context, file);
                                }
                              },
                            );
                          },
                        ),
                ),
              ),
            ),

          // ── GREETING & BACKED UP STATUS (Page 1) ──
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
              child: _animateEntry(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _getGreeting(),
                      style: TextStyle(
                        color: palette.secondaryText,
                        fontSize: 14,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: ValueListenableBuilder<
                              ({Color color, double intensity})?>(
                            valueListenable: ActivityCapsuleLightEmitter.light,
                            builder: (ctx, capLight, _) {
                              final acc = ctx.watch<AccountService>().account;
                              final greetingName = acc.isSignedIn
                                  ? (acc.username.trim().isNotEmpty
                                      ? acc.username.trim()
                                      : 'User')
                                  : 'Guest';
                              // Inverse-square reflection from capsule below (distance ~18dp)
                              final nameBounce = capLight == null
                                  ? 0.0
                                  : capLight.intensity *
                                      ActivityCapsuleLightEmitter.falloff(18.0) *
                                      0.42;
                              return Text(
                                greetingName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: capLight != null && nameBounce > 0.01
                                      ? Color.lerp(
                                          palette.primaryText,
                                          capLight.color,
                                          nameBounce * 0.45,
                                        )
                                      : palette.primaryText,
                                  fontSize: 30,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: -0.5,
                                  shadows: capLight != null && nameBounce > 0.01
                                      ? [
                                          Shadow(
                                            color: capLight.color.withValues(
                                              alpha: nameBounce * 0.85,
                                            ),
                                            offset: const Offset(0, 3),
                                            blurRadius: 12,
                                          ),
                                        ]
                                      : null,
                                ),
                              );
                            },
                          ),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // Reflect the actual connection state + inverse-square ambient bounce from capsule below
                            ValueListenableBuilder<
                                ({Color color, double intensity})?>(
                              valueListenable:
                                  ActivityCapsuleLightEmitter.light,
                              builder: (_, capLight, __) {
                                final pillBounce = capLight == null
                                    ? 0.0
                                    : capLight.intensity *
                                        ActivityCapsuleLightEmitter.falloff(
                                            14.0) *
                                        0.48;
                                return Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: palette.secondarySurface,
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                      color: capLight != null &&
                                              pillBounce > 0.01
                                          ? Color.lerp(
                                              palette.border,
                                              capLight.color,
                                              pillBounce * 0.9,
                                            )!
                                          : palette.border,
                                    ),
                                    boxShadow: capLight != null &&
                                            pillBounce > 0.01
                                        ? [
                                            BoxShadow(
                                              color: capLight.color.withValues(
                                                alpha: pillBounce * 0.72,
                                              ),
                                              blurRadius: 14,
                                              spreadRadius: -3,
                                              offset: const Offset(0, 5),
                                            ),
                                          ]
                                        : null,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                        width: 8,
                                        height: 8,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: statusColor,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        state.isUploading
                                            ? 'Uploading'
                                            : state.isDownloading
                                                ? 'Downloading'
                                                : state.isConnected
                                                    ? 'Connected'
                                                    : 'Offline',
                                        style: TextStyle(
                                          color: palette.primaryText,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
                context,
                delayMs: 0,
              ),
            ),
          ),

          // FLOATING ACTIVITY CAPSULE ABOVE CLOUD STORAGE
          // (OTA Update/Downgrade progress, Upload/Download progress, Background Link Queue, or OTA Update Available)
          SliverToBoxAdapter(
            child: AnimatedBuilder(
              animation: Listenable.merge([
                SocialBackgroundQueueService.instance,
                OtaUpdateService.downloadState,
              ]),
              builder: (context, _) {
                final q = SocialBackgroundQueueService.instance;
                final otaDl = OtaUpdateService.downloadState.value;
                final isTablet = AdaptiveLayout.isTablet(context);

                Widget? capsule;
                if (otaDl.isActive && otaDl.release != null) {
                  final pct = (otaDl.progress * 100).round().clamp(0, 100);
                  final rel = otaDl.release!;
                  capsule = CloudexActivityCapsule(
                    mode: ActivityCapsuleMode.download,
                    title: otaDl.isDowngrade
                        ? 'Downgrading v${rel.version}'
                        : 'Updating v${rel.version}',
                    trailingLabel: otaDl.phase ==
                            OtaDownloadPhase.waitingForNetwork
                        ? 'Paused'
                        : '$pct%',
                    progress: otaDl.progress,
                    indeterminate: otaDl.progress <= 0.02,
                    onTap: () {
                      Navigator.of(context).push(
                        CupertinoPageRoute(
                          builder: (_) =>
                              VersionHistoryScreen(highlightedRelease: rel),
                        ),
                      );
                    },
                  );
                } else if (otaDl.phase == OtaDownloadPhase.readyToInstall &&
                    otaDl.release != null) {
                  final rel = otaDl.release!;
                  capsule = CloudexActivityCapsule(
                    mode: ActivityCapsuleMode.completed,
                    title: otaDl.isDowngrade
                        ? 'Downgrade v${rel.version} ready'
                        : 'Update v${rel.version} ready',
                    trailingLabel: 'Install',
                    progress: 1.0,
                    onTap: () {
                      Navigator.of(context).push(
                        CupertinoPageRoute(
                          builder: (_) =>
                              VersionHistoryScreen(highlightedRelease: rel),
                        ),
                      );
                    },
                  );
                } else if (q.hasAnyTasks && q.activeCount > 0) {
                  final pct =
                      (q.overallProgress * 100).round().clamp(0, 100);
                  capsule = CloudexActivityCapsule(
                    mode: ActivityCapsuleMode.download,
                    title: q.activeCount == 1
                        ? 'Downloading link'
                        : 'Downloading ${q.activeCount} links',
                    trailingLabel: '$pct%',
                    progress: q.overallProgress,
                    indeterminate: q.overallProgress <= 0.02,
                    onTap: () => SocialMediaImportSheet.show(context),
                  );
                } else if (state.isUploading) {
                  final pct = (state.uploadProgress * 100).round().clamp(0, 100);
                  capsule = CloudexActivityCapsule(
                    mode: ActivityCapsuleMode.upload,
                    title: 'Uploading',
                    trailingLabel: '$pct%',
                    progress: state.uploadProgress,
                    indeterminate: state.uploadProgress <= 0.02,
                  );
                } else if (state.isDownloading) {
                  final pct =
                      (state.downloadProgress * 100).round().clamp(0, 100);
                  capsule = CloudexActivityCapsule(
                    mode: ActivityCapsuleMode.download,
                    title: 'Downloading',
                    trailingLabel: '$pct%',
                    progress: state.downloadProgress,
                    indeterminate: state.downloadProgress <= 0.02,
                  );
                } else if (q.hasAnyTasks) {
                  if (q.failedCount > 0 && q.completedCount == 0) {
                    capsule = CloudexActivityCapsule(
                      mode: ActivityCapsuleMode.attention,
                      title: 'Download failed',
                      trailingLabel: 'Retry',
                      progress: 1.0,
                      onTap: () => SocialMediaImportSheet.show(context),
                      onDismiss: q.clearFinished,
                    );
                  } else {
                    capsule = CloudexActivityCapsule(
                      mode: ActivityCapsuleMode.completed,
                      title: 'Saved ${q.completedCount} file${q.completedCount == 1 ? '' : 's'}',
                      progress: 1.0,
                      onTap: () => SocialMediaImportSheet.show(context),
                      onDismiss: q.clearFinished,
                    );
                  }
                } else if (_availableOtaRelease != null) {
                  final rel = _availableOtaRelease!;
                  capsule = CloudexActivityCapsule(
                    mode: ActivityCapsuleMode.updateAvailable,
                    title: 'Update v${rel.version}',
                    trailingLabel: 'Install',
                    progress: 1.0,
                    onTap: () {
                      Navigator.of(context).push(
                        CupertinoPageRoute(
                          builder: (_) =>
                              VersionHistoryScreen(highlightedRelease: rel),
                        ),
                      );
                    },
                  );
                }

                if (capsule == null) return const SizedBox.shrink();
                return AdaptiveContentFrame(
                  maxWidth: 1120,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      isTablet ? 24 : 20,
                      12,
                      isTablet ? 24 : 20,
                      0,
                    ),
                    child: capsule,
                  ),
                );
              },
            ),
          ),

          // ── STORAGE / WORKSPACES / RECENT (Adaptive Tablet vs Phone) ──
          if (AdaptiveLayout.isTablet(context))
            SliverToBoxAdapter(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1120),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 18, 24, 28),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 6,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _animateEntry(
                                _buildStorageCard(
                                  context: context,
                                  state: state,
                                  storage: storage,
                                  palette: palette,
                                  accent: accent,
                                ),
                                context,
                                delayMs: 90,
                              ),
                              const SizedBox(height: 16),
                              _animateEntry(
                                Column(
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: _buildTabletWorkspaceTile(
                                            palette: palette,
                                            accent: const Color(0xFF0A6CFF),
                                            icon: CupertinoIcons.book_fill,
                                            title: 'eLearning',
                                            subtitle: 'Courses, Notes & BTX',
                                            onTap: () =>
                                                Navigator.of(context).push(
                                              CupertinoPageRoute(
                                                builder: (_) =>
                                                    const LearningHubScreen(),
                                              ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: _buildTabletWorkspaceTile(
                                            palette: palette,
                                            accent: const Color(0xFF6366F1),
                                            icon: CupertinoIcons
                                                .checkmark_square_fill,
                                            title: 'CloudeX Task',
                                            subtitle: 'Projects, Focus & AI',
                                            onTap: () =>
                                                Navigator.of(context).push(
                                              CupertinoPageRoute(
                                                builder: (_) =>
                                                    const CloudeXTaskScreen(),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 12),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: _buildTabletWorkspaceTile(
                                            palette: palette,
                                            accent: const Color(0xFF10B981),
                                            icon:
                                                CupertinoIcons.desktopcomputer,
                                            title: 'PC Cloud Link',
                                            subtitle: 'Live Desktop Sync',
                                            onTap: () =>
                                                Navigator.of(context).push(
                                              CupertinoPageRoute(
                                                builder: (_) =>
                                                    const PcCloudLinkScreen(),
                                              ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: _buildTabletWorkspaceTile(
                                            palette: palette,
                                            accent: const Color(0xFFEC4899),
                                            icon: CupertinoIcons.music_note_2,
                                            title: 'Music Studio',
                                            subtitle: 'Audio & Vocal EQ',
                                            onTap: () =>
                                                Navigator.of(context).push(
                                              CupertinoPageRoute(
                                                builder: (_) =>
                                                    const MusicStudioScreen(),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                                context,
                                delayMs: 150,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 18),
                        Expanded(
                          flex: 5,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (uiConfig.showAlbums)
                                _animateEntry(
                                  _buildTabletRecentPanel(
                                    context: context,
                                    state: state,
                                    mediaFiles: mediaFiles,
                                    palette: palette,
                                    accent: accent,
                                  ),
                                  context,
                                  delayMs: 120,
                                ),
                              const SizedBox(height: 16),
                              _animateEntry(
                                _buildTabletConnectPanel(
                                  context: context,
                                  palette: palette,
                                  accent: accent,
                                ),
                                context,
                                delayMs: 190,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            )
          else ...[
            // BIG STORAGE CARD (Fluid Liquid Glass)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: _animateEntry(
                  _buildStorageCard(
                    context: context,
                    state: state,
                    storage: storage,
                    palette: palette,
                    accent: accent,
                  ),
                  context,
                  delayMs: 90,
                ),
              ),
            ),

            // ── QUICK CATEGORIES (Row of 4 rounded squares: Page 1) ──
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
                child: _animateEntry(
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _buildQuickActionButton(
                        palette: palette,
                        accent: accent,
                        icon: CupertinoIcons.book_fill,
                        label: 'eLearning',
                        onTap: () => Navigator.of(context).push(
                          CupertinoPageRoute(
                              builder: (_) => const LearningHubScreen()),
                        ),
                      ),
                      _buildQuickActionButton(
                        palette: palette,
                        accent: accent,
                        icon: CupertinoIcons.checkmark_square_fill,
                        label: 'Tasks',
                        onTap: () => Navigator.of(context).push(
                          CupertinoPageRoute(
                              builder: (_) => const CloudeXTaskScreen()),
                        ),
                      ),
                      _buildQuickActionButton(
                        palette: palette,
                        accent: accent,
                        icon: CupertinoIcons.desktopcomputer,
                        label: 'PC',
                        onTap: () => Navigator.of(context).push(
                          CupertinoPageRoute(
                              builder: (_) => const PcCloudLinkScreen()),
                        ),
                      ),
                      _buildQuickActionButton(
                        palette: palette,
                        accent: accent,
                        icon: CupertinoIcons.music_note_2,
                        label: 'Music',
                        onTap: () => Navigator.of(context).push(
                          CupertinoPageRoute(
                              builder: (_) => const MusicStudioScreen()),
                        ),
                      ),
                    ],
                  ),
                  context,
                  delayMs: 170,
                ),
              ),
            ),

            // ── RECENT CLOUD FILES SECTION (Cloud only, not eLearning) ──
            if (uiConfig.showAlbums)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 28, 20, 12),
                  child: _animateEntry(
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Recent',
                          style: TextStyle(
                            color: palette.primaryText,
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                            letterSpacing: -0.3,
                          ),
                        ),
                      ],
                    ),
                    context,
                    delayMs: 240,
                  ),
                ),
              ),

            // Recent Opened Files Horizontal List (strictly non-folder, non-vault)
            if (uiConfig.showAlbums)
              SliverToBoxAdapter(
                child: Builder(
                  builder: (context) {
                    final displayRecent =
                        state.recentlyOpenedFiles.take(5).toList();
                    if (displayRecent.isEmpty) {
                      return Padding(
                        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                        child: Text(
                          'Files you open will appear here.',
                          style: TextStyle(
                            color: palette.mutedText,
                            fontSize: 13,
                          ),
                        ),
                      );
                    }
                    return SizedBox(
                      height: 178,
                      child: ListView.builder(
                        scrollDirection: Axis.horizontal,
                        physics: const BouncingScrollPhysics(),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        itemCount: displayRecent.length,
                        itemBuilder: (context, idx) {
                          final file = displayRecent[idx];
                          return _buildAlbumCard(
                            palette: palette,
                            title: file.filename,
                            count:
                                '${file.formattedSize} · ${file.extension.toUpperCase()}',
                            gradientColors: const [
                              Color(0xFF1C2330),
                              Color(0xFF141820),
                            ],
                            previewFile: file,
                            state: state,
                            onTap: () =>
                                _openCloudFileItem(context, state, file, mediaFiles),
                          );
                        },
                      ),
                    );
                  },
                ),
              ),
          ],

          // Space for floating bottom navbar (phones only)
          SliverToBoxAdapter(
            child: SizedBox(
              height: AdaptiveLayout.useSidebarRail(context) ? 28 : 110,
            ),
          ),
        ],
      ),
    );
  }

  void _openCloudFileItem(
    BuildContext context,
    CloudState state,
    CloudFile file,
    List<CloudFile> mediaFiles,
  ) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      state.recordFileOpened(file);
    });
    if (file.isImage || file.isVideo) {
      final mIdx = mediaFiles.indexWhere(
        (m) => m.id == file.id || (m.path == file.path && m.isVault == file.isVault),
      );
      Navigator.of(context).push(
        CupertinoPageRoute(
          builder: (_) => IOSMediaViewer(
            file: file,
            hfToken: state.hfToken,
            state: state,
            playlist: mediaFiles.isNotEmpty ? mediaFiles : [file],
            initialIndex: mIdx >= 0 ? mIdx : 0,
          ),
        ),
      );
    } else {
      ExternalFileOpener.openCloudFile(file, state, context: context);
    }
  }

  Widget _buildStorageCard({
    required BuildContext context,
    required CloudState state,
    required dynamic storage,
    required AppPalette palette,
    required Color accent,
  }) {
    const quota8Tb = 8 * 1024 * 1024 * 1024 * 1024;
    final totalBytesInt = (storage.totalBytes as num).toInt();
    final freeBytes = (quota8Tb - totalBytesInt).clamp(0, quota8Tb).toInt();
    final String freeLabel;
    if (totalBytesInt <= 0) {
      freeLabel = '8 TB';
    } else {
      final tb = freeBytes / (1024 * 1024 * 1024 * 1024);
      if (tb >= 1.0) {
        final floored = ((tb * 100).floor() / 100).clamp(0.0, 7.99);
        freeLabel = '${floored.toStringAsFixed(2)} TB';
      } else {
        freeLabel = _formatSize(freeBytes);
      }
    }
    final rawFrac = storage.totalBytes / quota8Tb;
    final usedFrac = storage.totalBytes > 0 ? rawFrac.clamp(0.03, 1.0) : 0.0;

    return ValueListenableBuilder<({Color color, double intensity})?>(
      valueListenable: ActivityCapsuleLightEmitter.light,
      builder: (_, capLight, cardChild) {
        // Inverse-square light falloff on Cloud Storage card (closest object, ~12dp below capsule):
        // brightest at top edge, attenuating smoothly downward to 0 before mid-card.
        final topBounce = capLight == null
            ? 0.0
            : capLight.intensity *
                ActivityCapsuleLightEmitter.falloff(12.0) *
                0.34;
        if (capLight == null || topBounce <= 0.005) return cardChild!;
        return Stack(
          children: [
            cardChild!,
            Positioned.fill(
              child: IgnorePointer(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(24),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(24),
                      border: Border(
                        top: BorderSide(
                          color: capLight.color.withValues(
                            alpha: (topBounce * 1.15).clamp(0.0, 0.45),
                          ),
                          width: 1.2,
                        ),
                      ),
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: const Alignment(0, -0.05),
                        stops: const [0.0, 0.32, 0.72, 1.0],
                        colors: [
                          capLight.color.withValues(alpha: topBounce * 0.65),
                          capLight.color.withValues(alpha: topBounce * 0.24),
                          capLight.color.withValues(alpha: topBounce * 0.06),
                          Colors.transparent,
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
      child: LiquidGlass(
      blur: 26,
      refractStrength: 14.0,
      chromaticStrength: 1.7,
      borderRadius: BorderRadius.circular(24),
      padding: const EdgeInsets.all(20),
      onTap: () => Navigator.of(context).push(
        CupertinoPageRoute(builder: (_) => const StorageManagerScreen()),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Cloud Storage',
                      style: TextStyle(
                        color: palette.mutedText,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          state.formattedTotalStorage,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.primaryText,
                            fontSize: 28,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.6,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'of 8 TB',
                          style: TextStyle(
                            color: palette.mutedText,
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '$freeLabel free · ${storage.fileCount} ${storage.fileCount == 1 ? 'file' : 'files'}',
                      style: TextStyle(
                        color: palette.secondaryText,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).push(
                  CupertinoPageRoute(
                      builder: (_) => const StorageManagerScreen()),
                ),
                child: Text(
                  'Manage',
                  style: TextStyle(color: accent, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LayoutBuilder(
              builder: (_, c) => Stack(
                children: [
                  Container(
                    height: 6,
                    width: c.maxWidth,
                    color: palette.isDark
                        ? Colors.white.withValues(alpha: 0.08)
                        : Colors.black.withValues(alpha: 0.08),
                  ),
                  if (usedFrac > 0)
                    Container(
                      height: 6,
                      width: c.maxWidth * usedFrac,
                      decoration: BoxDecoration(
                        color: accent,
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _buildLegendItem(
                  palette: palette,
                  color: accent,
                  title: 'Photos',
                  size: _formatSize(state.photosBytes),
                ),
              ),
              Expanded(
                child: _buildLegendItem(
                  palette: palette,
                  color: accent.withValues(alpha: 0.7),
                  title: 'Videos',
                  size: _formatSize(state.videosBytes),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _buildLegendItem(
                  palette: palette,
                  color: accent.withValues(alpha: 0.45),
                  title: 'Documents',
                  size: _formatSize(state.docsBytes),
                ),
              ),
              Expanded(
                child: _buildLegendItem(
                  palette: palette,
                  color: accent.withValues(alpha: 0.25),
                  title: 'Audio',
                  size: _formatSize(storage.audioBytes),
                ),
              ),
            ],
          ),
        ],
      ),
      ),
    );
  }

  Widget _buildTabletWorkspaceTile({
    required AppPalette palette,
    required Color accent,
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return LiquidGlass(
      onTap: onTap,
      blur: 20,
      borderRadius: BorderRadius.circular(18),
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: accent, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.primaryText,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.secondaryText,
                    fontSize: 11.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTabletRecentPanel({
    required BuildContext context,
    required CloudState state,
    required List<CloudFile> mediaFiles,
    required AppPalette palette,
    required Color accent,
  }) {
    final recent = state.recentlyOpenedFiles.take(5).toList();
    return LiquidGlass(
      blur: 22,
      borderRadius: BorderRadius.circular(22),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Recent Files',
            style: TextStyle(
              color: palette.primaryText,
              fontSize: 16,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.2,
            ),
          ),
          const SizedBox(height: 10),
          if (recent.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 14),
              decoration: BoxDecoration(
                color: palette.secondarySurface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: palette.border),
              ),
              child: Text(
                'Files you open across Photos, Docs, or Music will appear here.',
                style: TextStyle(color: palette.secondaryText, fontSize: 12.5),
              ),
            )
          else
            for (final file in recent) ...[
              InkWell(
                borderRadius: BorderRadius.circular(11),
                onTap: () =>
                    _openCloudFileItem(context, state, file, mediaFiles),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: Row(
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Icon(
                          file.isMedia
                              ? CupertinoIcons.photo
                              : file.isAudio
                                  ? CupertinoIcons.music_note
                                  : CupertinoIcons.doc_fill,
                          color: accent,
                          size: 16,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              file.filename,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: palette.primaryText,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              '${file.formattedSize} · ${file.extension.toUpperCase()}',
                              style: TextStyle(
                                color: palette.mutedText,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        CupertinoIcons.chevron_right,
                        color: palette.mutedText,
                        size: 14,
                      ),
                    ],
                  ),
                ),
              ),
            ],
        ],
      ),
    );
  }

  Widget _buildTabletConnectPanel({
    required BuildContext context,
    required AppPalette palette,
    required Color accent,
  }) {
    return LiquidGlass(
      blur: 20,
      borderRadius: BorderRadius.circular(20),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Cloudhat & Linked Devices',
            style: TextStyle(
              color: palette.primaryText,
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _buildTabletWorkspaceTile(
                  palette: palette,
                  accent: const Color(0xFF0A6CFF),
                  icon: CupertinoIcons.chat_bubble_2_fill,
                  title: 'Messages',
                  subtitle: 'Calls & Chats',
                  onTap: () => Navigator.of(context).push(
                    CupertinoPageRoute(
                        builder: (_) => const FriendsSharingScreen()),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildTabletWorkspaceTile(
                  palette: palette,
                  accent: const Color(0xFF22C55E),
                  icon: CupertinoIcons.qrcode,
                  title: 'Link Device',
                  subtitle: 'QR & Number',
                  onTap: () => Navigator.of(context).push(
                    CupertinoPageRoute(
                        builder: (_) => const LinkedDevicesScreen()),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _animateEntry(Widget child, BuildContext context,
      {required int delayMs}) {
    // Avoid wrapping LiquidGlass BackdropFilter cards in animating Opacity/Scale
    // layers on launch, which causes a white/grey backdrop flash on Impeller.
    return child;
  }

  Widget _buildLegendItem({
    required AppPalette palette,
    required Color color,
    required String title,
    required String size,
  }) {
    return Row(
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(shape: BoxShape.circle, color: color),
        ),
        const SizedBox(width: 8),
        Text(
          title,
          style: TextStyle(color: palette.secondaryText, fontSize: 13),
        ),
        const SizedBox(width: 6),
        Text(
          size,
          style: TextStyle(
              color: palette.primaryText,
              fontSize: 13,
              fontWeight: FontWeight.w600),
        ),
      ],
    );
  }

  Widget _buildQuickActionButton({
    required AppPalette palette,
    required Color accent,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return SizedBox(
      width: 78,
      height: 78,
      child: LiquidGlass(
        onTap: onTap,
        blur: 22,
        refractStrength: 11.5,
        chromaticStrength: 1.5,
        borderRadius: BorderRadius.circular(20),
        padding: EdgeInsets.zero,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              color: palette.isDark
                  ? const Color(0xFFE4E4E7)
                  : palette.primaryText.withValues(alpha: 0.85),
              size: 24,
            ),
            const SizedBox(height: 8),
            Text(
              label,
              style: TextStyle(
                color: palette.primaryText,
                fontSize: 11,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAlbumCard({
    required AppPalette palette,
    required String title,
    required String count,
    required List<Color> gradientColors,
    required CloudFile? previewFile,
    required CloudState state,
    required VoidCallback onTap,
  }) {
    final ext = previewFile?.extension.toLowerCase() ?? '';
    final isVideo = previewFile?.isVideo ?? false;
    final isImage = previewFile?.isImage ?? false;
    final isAudio = (previewFile?.isAudio ?? false) ||
        (previewFile?.mimeType.startsWith('audio/') ?? false);
    final isApk = ['apk', 'aab', 'xapk'].contains(ext);

    // Distinct shape & width per file category (all aligned to 124px height)
    final double cardWidth;
    if (isVideo) {
      cardWidth = 186; // 16:10 widescreen video frame
    } else if (isImage || isAudio) {
      cardWidth = 124; // 1:1 square photo or circular audio disc
    } else if (isApk) {
      cardWidth = 112; // App icon squircle
    } else {
      cardWidth = 98; // Portrait document paper sheet
    }

    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: cardWidth,
        margin: const EdgeInsets.only(right: 14),
        child: Column(
          crossAxisAlignment: (isAudio || isApk)
              ? CrossAxisAlignment.center
              : CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: cardWidth,
              height: 124,
              child: _buildShapedRecentPreview(
                previewFile,
                state,
                cardWidth: cardWidth,
                isVideo: isVideo,
                isImage: isImage,
                isAudio: isAudio,
                isApk: isApk,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign:
                  (isAudio || isApk) ? TextAlign.center : TextAlign.start,
              style: TextStyle(
                color: palette.primaryText,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              count,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign:
                  (isAudio || isApk) ? TextAlign.center : TextAlign.start,
              style: TextStyle(
                color: palette.secondaryText,
                fontSize: 11,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildShapedRecentPreview(
    CloudFile? file,
    CloudState state, {
    required double cardWidth,
    required bool isVideo,
    required bool isImage,
    required bool isAudio,
    required bool isApk,
  }) {
    if (file == null) {
      return Container(
        decoration: BoxDecoration(
          color: const Color(0xFF18181B),
          borderRadius: BorderRadius.circular(14),
        ),
        child: const Center(
          child: Icon(CupertinoIcons.doc, color: Colors.white30, size: 28),
        ),
      );
    }

    // 1. Video -> 16:10 Landscape Widescreen
    if (isVideo) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Container(
          width: cardWidth,
          height: 124,
          color: const Color(0xFF18181B),
          child: VideoThumbnailWidget(
            file: file,
            hfToken: state.hfToken,
            fit: BoxFit.cover,
          ),
        ),
      );
    }

    // 2. Photo -> 1:1 Rounded Square
    if (isImage) {
      final thumb = file.thumbnailUrl ?? '';
      final url = thumb.isNotEmpty ? thumb : file.downloadUrl;
      return ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Container(
          width: 124,
          height: 124,
          color: const Color(0xFF18181B),
          child: url.startsWith('assets/')
              ? Image.asset(url, fit: BoxFit.cover)
              : Image.network(
                  url,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const Center(
                    child: Icon(CupertinoIcons.photo_fill,
                        color: Color(0xFF10B981), size: 30),
                  ),
                ),
        ),
      );
    }

    // 3. Audio -> Circular Vinyl Disc
    if (isAudio) {
      return Center(
        child: Container(
          width: 116,
          height: 116,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const RadialGradient(
              colors: [
                Color(0xFF27272A),
                Color(0xFF141416),
                Color(0xFF1F1F23),
              ],
              stops: [0.22, 0.55, 1.0],
            ),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.12),
              width: 1.0,
            ),
          ),
          child: Center(
            child: Container(
              width: 44,
              height: 44,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Color(0xFFEC4899),
              ),
              child: const Icon(
                CupertinoIcons.music_note_2,
                color: Colors.white,
                size: 20,
              ),
            ),
          ),
        ),
      );
    }

    // 4. APK -> App Icon Squircle
    if (isApk) {
      final isCloudeXApk = file.filename.toLowerCase().contains('cloudex');
      final fallback = Container(
        decoration: BoxDecoration(
          color:
              isCloudeXApk ? const Color(0xFF1D4ED8) : const Color(0xFF22C55E),
          borderRadius: BorderRadius.circular(24),
        ),
        child: Center(
          child: Icon(
            isCloudeXApk ? CupertinoIcons.cloud_fill : Icons.android_rounded,
            color: Colors.white,
            size: 38,
          ),
        ),
      );
      return Center(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: SizedBox(
            width: 102,
            height: 102,
            child: isCloudeXApk
                ? Image.asset(
                    'assets/icon/app_icon.png',
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => fallback,
                  )
                : fallback,
          ),
        ),
      );
    }

    // 5. Documents -> Portrait Paper Sheet
    final ext = file.extension.toUpperCase();
    final Color barColor;
    switch (file.extension.toLowerCase()) {
      case 'pdf':
        barColor = const Color(0xFFDC2626);
        break;
      case 'doc':
      case 'docx':
        barColor = const Color(0xFF2563EB);
        break;
      case 'xls':
      case 'xlsx':
      case 'csv':
        barColor = const Color(0xFF16A34A);
        break;
      case 'ppt':
      case 'pptx':
        barColor = const Color(0xFFEA580C);
        break;
      default:
        barColor = const Color(0xFF475569);
    }
    return Container(
      width: 96,
      height: 124,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            height: 6,
            width: 42,
            decoration: BoxDecoration(
              color: barColor,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
          const SizedBox(height: 8),
          Container(height: 3.5, width: double.infinity, color: const Color(0xFFCBD5E1)),
          const SizedBox(height: 5),
          Container(height: 3.5, width: 64, color: const Color(0xFFE2E8F0)),
          const SizedBox(height: 5),
          Container(height: 3.5, width: 52, color: const Color(0xFFE2E8F0)),
          const Spacer(),
          Align(
            alignment: Alignment.bottomRight,
            child: Text(
              ext.isEmpty ? 'DOC' : (ext.length > 4 ? ext.substring(0, 4) : ext),
              style: TextStyle(
                color: barColor,
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
