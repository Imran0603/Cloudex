import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/ota_release_info.dart';
import '../services/ota_update_service.dart';
import '../theme/app_tokens.dart';

/// CloudeX Software Update & App Version Screen inspired by HyperOS clean cards:
/// - Hero "CloudeX" brand ("eX" in cobalt blue) + build identifier
/// - Centered rounded "Notes" card with changelog & system update notes
/// - Top-right 3-dot menu for "Semak Kemas Kini" and "Downgrade Version"
/// - Bottom full-width pill showing "Anda sudah menggunakan versi terbaru" or
///   OTA download / install action when a newer release exists.
class VersionHistoryScreen extends StatefulWidget {
  final OtaReleaseInfo? highlightedRelease;
  final List<OtaReleaseInfo>? previewVersionsOverride;
  final String? previewCurrentName;
  final int? previewCurrentCode;
  final bool autoLoadOnInit;

  const VersionHistoryScreen({
    super.key,
    this.highlightedRelease,
    this.previewVersionsOverride,
    this.previewCurrentName,
    this.previewCurrentCode,
    this.autoLoadOnInit = true,
  });

  @override
  State<VersionHistoryScreen> createState() => _VersionHistoryScreenState();
}

class _VersionHistoryScreenState extends State<VersionHistoryScreen> {
  final OtaUpdateService _otaService = OtaUpdateService();
  final GlobalKey _menuBtnKey = GlobalKey();

  List<OtaReleaseInfo> _versions = [];
  OtaReleaseInfo? _liveUpdate;
  OtaReleaseInfo? _selectedDowngrade;
  bool _isLoading = false;
  late String _currentName;
  late int _currentCode;

  static const Color _hyperBlueDark = Color(0xFF0D66FF);
  static const Color _hyperBlueLight = Color(0xFF0A58E6);

  @override
  void initState() {
    super.initState();
    _currentName =
        widget.previewCurrentName ?? OtaUpdateService.currentVersionName;
    _currentCode =
        widget.previewCurrentCode ?? OtaUpdateService.currentVersionCode;
    _liveUpdate = widget.highlightedRelease;

    final activeDl = OtaUpdateService.downloadState.value;
    if (activeDl.isDowngrade && activeDl.release != null) {
      _selectedDowngrade = activeDl.release;
    }

    if (widget.previewVersionsOverride != null) {
      _versions = List<OtaReleaseInfo>.from(widget.previewVersionsOverride!);
    } else if (widget.autoLoadOnInit) {
      _loadVersions();
    }
  }

  @override
  void dispose() {
    if (OtaUpdateService.downloadState.value.isActive) {
      OtaUpdateService.moveDownloadToBackground();
    }
    super.dispose();
  }

  Future<void> _loadVersions() async {
    if (!mounted) return;
    setState(() => _isLoading = true);

    final ver = await OtaUpdateService.getInstalledVersion();
    final installedName =
        widget.previewCurrentName ??
        (ver['versionName'] as String? ?? OtaUpdateService.currentVersionName);
    final installedCode =
        widget.previewCurrentCode ??
        (ver['versionCode'] as int? ?? OtaUpdateService.currentVersionCode);

    final results = await Future.wait([
      _otaService.fetchVersionHistory(),
      _otaService.checkUpdate(),
    ]);
    final history = results[0] as List<OtaReleaseInfo>;
    final checkedUpdate = results[1] as OtaReleaseInfo?;

    if (!mounted) return;
    setState(() {
      _currentName = installedName;
      _currentCode = installedCode;
      _versions = history;
      _liveUpdate = checkedUpdate ??
          (widget.highlightedRelease != null &&
                  widget.highlightedRelease!.versionCode > installedCode
              ? widget.highlightedRelease
              : null);
      _isLoading = false;
    });
  }

  OtaReleaseInfo? get _latestUpgrade {
    if (_liveUpdate != null && _liveUpdate!.versionCode > _currentCode) {
      return _liveUpdate;
    }
    for (final v in _versions) {
      if (v.versionCode > _currentCode) return v;
    }
    return null;
  }

  OtaReleaseInfo? get _currentInstalledRelease {
    for (final v in _versions) {
      if (v.versionCode == _currentCode) return v;
    }
    return null;
  }

  List<OtaReleaseInfo> get _downgradeCandidates {
    final list = _versions
        .where((v) => v.versionCode < _currentCode)
        .toList()
      ..sort((a, b) => b.versionCode.compareTo(a.versionCode));
    return list;
  }

  List<String> _parseBullets(String raw) {
    return raw
        .replaceAll('\r\n', '\n')
        .split('\n')
        .map((line) => line.trim().replaceFirst(RegExp(r'^[-*•]\s*'), ''))
        .where((line) => line.isNotEmpty)
        .toList();
  }

  Future<void> _startOrInstallRelease(
    OtaReleaseInfo release, {
    bool isDowngrade = false,
  }) async {
    final current = OtaUpdateService.downloadState.value;
    if (current.matchesRelease(release) &&
        current.phase == OtaDownloadPhase.readyToInstall &&
        current.apkFilePath != null &&
        await File(current.apkFilePath!).exists()) {
      if (isDowngrade) {
        await OtaUpdateService.prepareDowngradeInstall(
          current.apkFilePath!,
          release.version,
        );
      } else {
        await OtaUpdateService.installApkFile(current.apkFilePath!);
      }
      return;
    }
    try {
      await OtaUpdateService().downloadResumableApk(
        release: release,
        isDowngrade: isDowngrade,
        background: false,
      );
    } catch (_) {
      // Status & error surfaced inline via OtaUpdateService.downloadState
    }
  }

  void _openTopMenu(AppPalette palette) {
    final box = _menuBtnKey.currentContext?.findRenderObject() as RenderBox?;
    final overlay =
        Navigator.of(context).overlay?.context.findRenderObject() as RenderBox?;
    final RelativeRect position;
    if (box != null && overlay != null) {
      final topLeft = box.localToGlobal(Offset.zero, ancestor: overlay);
      final bottomRight = box.localToGlobal(
        box.size.bottomRight(Offset.zero),
        ancestor: overlay,
      );
      position = RelativeRect.fromRect(
        Rect.fromLTRB(topLeft.dx, bottomRight.dy + 4, bottomRight.dx, bottomRight.dy + 4),
        Offset.zero & overlay.size,
      );
    } else {
      position = const RelativeRect.fromLTRB(100, 72, 16, 0);
    }

    showMenu<String>(
      context: context,
      position: position,
      color: palette.isDark ? const Color(0xFF1E1E22) : Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 10,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: palette.isDark
              ? Colors.white.withValues(alpha: 0.12)
              : Colors.black.withValues(alpha: 0.08),
        ),
      ),
      items: [
        PopupMenuItem<String>(
          value: 'check',
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                CupertinoIcons.arrow_clockwise,
                size: 17,
                color: palette.primaryText,
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  'Check for Updates',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.primaryText,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
        PopupMenuItem<String>(
          value: 'downgrade',
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                CupertinoIcons.arrow_counterclockwise,
                size: 17,
                color: palette.primaryText,
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  'Downgrade Version',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.primaryText,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    ).then((choice) {
      if (!mounted) return;
      if (choice == 'check') {
        _loadVersions();
      } else if (choice == 'downgrade') {
        _openDowngradeSheet();
      }
    });
  }

  Future<void> _openDowngradeSheet() async {
    final palette = AppPalette.of(context);
    final isDark = palette.isDark;
    final candidates = _downgradeCandidates;
    final blueAccent = isDark ? _hyperBlueDark : _hyperBlueLight;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return SafeArea(
          top: false,
          child: Container(
            margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF18181B) : Colors.white,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.12)
                    : Colors.black.withValues(alpha: 0.08),
              ),
            ),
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
                          ? Colors.white.withValues(alpha: 0.20)
                          : Colors.black.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Icon(
                      CupertinoIcons.arrow_counterclockwise_circle_fill,
                      color: blueAccent,
                      size: 20,
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        'Downgrade Version',
                        style: TextStyle(
                          color: palette.primaryText,
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Text(
                      'Current: Build #$_currentCode',
                      style: TextStyle(
                        color: palette.secondaryText,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Select an earlier build to reinstall using a Reverse Smart Delta patch or full APK.',
                  style: TextStyle(
                    color: palette.secondaryText,
                    fontSize: 12.5,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 14),
                if (candidates.isEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF222226)
                          : const Color(0xFFF3F4F6),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      _isLoading
                          ? 'Loading previous versions...'
                          : 'No previous versions available right now.',
                      style: TextStyle(
                        color: palette.secondaryText,
                        fontSize: 13,
                      ),
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 300),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: candidates.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (_, idx) {
                        final ver = candidates[idx];
                        final delta = ver.findMatchingDelta(
                          installedVersionCode: _currentCode,
                        );
                        final sizeTxt = delta != null && delta.patchSize.isNotEmpty
                            ? 'Delta ${delta.patchSize}'
                            : ver.fileSize;
                        final dateStr = ver.releaseDate.split('T').first;
                        return Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF222226)
                                : const Color(0xFFF4F5F7),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'v${ver.version} · Build #${ver.versionCode}',
                                      style: TextStyle(
                                        color: palette.primaryText,
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      '$dateStr · $sizeTxt',
                                      style: TextStyle(
                                        color: palette.secondaryText,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              FilledButton(
                                style: FilledButton.styleFrom(
                                  backgroundColor: isDark
                                      ? const Color(0xFFF4F4F6)
                                      : const Color(0xFF141417),
                                  foregroundColor: isDark
                                      ? const Color(0xFF141417)
                                      : Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 14, vertical: 8),
                                  minimumSize: const Size(0, 36),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                                onPressed: () {
                                  Navigator.pop(ctx);
                                  if (mounted) {
                                    setState(() => _selectedDowngrade = ver);
                                  }
                                },
                                child: const Text(
                                  'Downgrade',
                                  style: TextStyle(
                                    fontSize: 12.5,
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
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final isDark = palette.isDark;
    final bgColor = isDark ? const Color(0xFF000000) : const Color(0xFFF4F5F7);
    final cardColor = isDark ? const Color(0xFF1C1C1E) : Colors.white;
    final blueAccent = isDark ? _hyperBlueDark : _hyperBlueLight;
    final latestUpgrade = _latestUpgrade;
    final activeTarget = _selectedDowngrade ?? latestUpgrade;
    final isDowngradeMode = _selectedDowngrade != null;
    final installedRelease = _currentInstalledRelease;

    final noteBodyColor =
        isDark ? const Color(0xFFDCDCE0) : const Color(0xFF27272A);
    final noteLabelColor =
        isDark ? const Color(0xFFE5E5EA) : const Color(0xFF18181B);

    final systemNotes = <String>[
      'If any CloudeX Cloud or eLearning modules were synced through another channel, installing this update will not affect your data.',
      'None of your cloud files, Private Vault items, messages, or learning progress will be deleted during the OTA update.',
      'Smart Delta update packages are automatically removed after installation so they do not consume device storage.',
      'After updating, Liquid Glass graphics and local cache indexes are automatically optimized in the background.',
      'To view previous builds or downgrade versions, tap the three-dot menu at the top right.',
    ];

    return Scaffold(
      backgroundColor: bgColor,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 540),
            child: Column(
              children: [
                // Top Bar: Back button & 3-dot Menu (matching HyperOS layout)
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 6, 8, 2),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      IconButton(
                        tooltip: 'Kembali',
                        icon: Icon(
                          CupertinoIcons.back,
                          color: palette.primaryText,
                          size: 24,
                        ),
                        onPressed: () => Navigator.of(context).maybePop(),
                      ),
                      IconButton(
                        key: _menuBtnKey,
                        tooltip: 'Options & Downgrade Version',
                        icon: Icon(
                          CupertinoIcons.ellipsis_vertical,
                          color: palette.primaryText,
                          size: 20,
                        ),
                        onPressed: () => _openTopMenu(palette),
                      ),
                    ],
                  ),
                ),

                // Centered Hero Title: "CloudeX" with "eX" in Cobalt Blue
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
                  child: Column(
                    children: [
                      RichText(
                        textAlign: TextAlign.center,
                        text: TextSpan(
                          style: TextStyle(
                            fontSize: 36,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.9,
                            color: palette.primaryText,
                          ),
                          children: [
                            const TextSpan(text: 'Cloud'),
                            TextSpan(
                              text: 'eX',
                              style: TextStyle(color: blueAccent),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '$_currentName.B$_currentCode.CDX.STABLE',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: palette.secondaryText,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                          letterSpacing: 0.35,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),

                // Middle Rounded "Notes" Card (fills clean viewport height)
                Expanded(
                  child: Container(
                    width: double.infinity,
                    margin: const EdgeInsets.symmetric(horizontal: 14),
                    padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
                    decoration: BoxDecoration(
                      color: cardColor,
                      borderRadius: BorderRadius.circular(22),
                      border: isDark
                          ? null
                          : Border.all(
                              color: Colors.black.withValues(alpha: 0.06),
                            ),
                    ),
                    child: ValueListenableBuilder<OtaDownloadState>(
                      valueListenable: OtaUpdateService.downloadState,
                      builder: (context, dlState, _) {
                        final targetRelease = activeTarget;
                        final forUpgrade = targetRelease != null &&
                            dlState.matchesRelease(targetRelease);
                        final dlErr = forUpgrade &&
                                dlState.phase == OtaDownloadPhase.failed
                            ? dlState.errorMessage
                            : null;

                        final upgradeBullets = targetRelease != null
                            ? _parseBullets(targetRelease.releaseNotes)
                            : const <String>[];
                        final currentBullets = installedRelease != null
                            ? _parseBullets(installedRelease.releaseNotes)
                            : const <String>[];

                        return Scrollbar(
                          child: ListView(
                            physics: const BouncingScrollPhysics(),
                            padding: const EdgeInsets.only(right: 4),
                            children: [
                              Row(
                                children: [
                                  Text(
                                    isDowngradeMode ? 'Downgrade Notes' : 'Notes',
                                    style: TextStyle(
                                      color: noteLabelColor,
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const Spacer(),
                                  if (_isLoading)
                                    CupertinoActivityIndicator(
                                      radius: 8,
                                      color: palette.secondaryText,
                                    )
                                  else if (targetRelease != null) ...[
                                    if (isDowngradeMode) ...[
                                      GestureDetector(
                                        onTap: () => setState(
                                            () => _selectedDowngrade = null),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 8, vertical: 3),
                                          child: Text(
                                            'Cancel',
                                            style: TextStyle(
                                              color: palette.secondaryText,
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 9, vertical: 3.5),
                                      decoration: BoxDecoration(
                                        color: (isDowngradeMode
                                                ? const Color(0xFFF59E0B)
                                                : blueAccent)
                                            .withValues(
                                                alpha: isDark ? 0.22 : 0.12),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        'v${targetRelease.version} · Build #${targetRelease.versionCode}',
                                        style: TextStyle(
                                          color: isDowngradeMode
                                              ? const Color(0xFFF59E0B)
                                              : blueAccent,
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 16),

                              if (targetRelease != null &&
                                  upgradeBullets.isNotEmpty) ...[
                                Text(
                                  isDowngradeMode
                                      ? 'Downgrade to v${targetRelease.version} (${targetRelease.fileSize})'
                                      : 'New Update Available (${targetRelease.fileSize})',
                                  style: TextStyle(
                                    color: isDowngradeMode
                                        ? const Color(0xFFF59E0B)
                                        : blueAccent,
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                if (isDowngradeMode) ...[
                                  const SizedBox(height: 8),
                                  Text(
                                    'The full verified APK (CloudeX-v${targetRelease.version}.apk) will be saved to your Downloads folder before uninstalling the newer build.',
                                    style: TextStyle(
                                      color: palette.secondaryText,
                                      fontSize: 12,
                                      height: 1.4,
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 10),
                                for (final b in upgradeBullets) ...[
                                  _NoteBulletLine(
                                    text: b,
                                    textColor: noteBodyColor,
                                  ),
                                  const SizedBox(height: 12),
                                ],
                                Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 4),
                                  child: Divider(
                                    height: 1,
                                    color: isDark
                                        ? Colors.white.withValues(alpha: 0.08)
                                        : Colors.black.withValues(alpha: 0.08),
                                  ),
                                ),
                                const SizedBox(height: 10),
                              ],

                              for (final line in systemNotes) ...[
                                _NoteBulletLine(
                                  text: line,
                                  textColor: noteBodyColor,
                                ),
                                const SizedBox(height: 14),
                              ],

                              if (targetRelease == null &&
                                  currentBullets.isNotEmpty) ...[
                                Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 4),
                                  child: Divider(
                                    height: 1,
                                    color: isDark
                                        ? Colors.white.withValues(alpha: 0.08)
                                        : Colors.black.withValues(alpha: 0.08),
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  'Ringkasan Build #$_currentCode',
                                  style: TextStyle(
                                    color: palette.secondaryText,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                for (final b in currentBullets) ...[
                                  _NoteBulletLine(
                                    text: b,
                                    textColor: palette.secondaryText,
                                  ),
                                  const SizedBox(height: 10),
                                ],
                              ],

                              if (dlErr != null) ...[
                                const SizedBox(height: 8),
                                Text(
                                  dlErr,
                                  style: const TextStyle(
                                    color: Color(0xFFEF4444),
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ),

                // Bottom Full-Width Rounded Pill Button
                ValueListenableBuilder<OtaDownloadState>(
                  valueListenable: OtaUpdateService.downloadState,
                  builder: (context, dlState, _) {
                    final targetRelease = activeTarget;
                    final forUpgrade = targetRelease != null &&
                        dlState.matchesRelease(targetRelease);
                    final isDownloading = forUpgrade &&
                        dlState.phase == OtaDownloadPhase.downloading;
                    final isWaiting = forUpgrade &&
                        dlState.phase == OtaDownloadPhase.waitingForNetwork;
                    final isActive = isDownloading || isWaiting;
                    final isReady = forUpgrade &&
                        dlState.phase == OtaDownloadPhase.readyToInstall;

                    String bottomLabel;
                    if (targetRelease == null) {
                      bottomLabel = _isLoading
                          ? 'Checking for CloudeX updates...'
                          : 'You are up to date';
                    } else if (isActive) {
                      bottomLabel = isWaiting
                          ? 'Waiting for network...'
                          : 'Downloading ${(dlState.progress * 100).round()}%';
                    } else if (isReady) {
                      bottomLabel = isDowngradeMode
                          ? 'Install Downgrade · v${targetRelease.version}'
                          : 'Install Update · v${targetRelease.version}';
                    } else {
                      final matchedDelta = targetRelease.findMatchingDelta(
                        installedVersionCode: _currentCode,
                      );
                      final sizeTxt = matchedDelta != null &&
                              matchedDelta.patchSize.isNotEmpty
                          ? 'Delta ${matchedDelta.patchSize}'
                          : targetRelease.fileSize;
                      bottomLabel = isDowngradeMode
                          ? 'Downgrade v${targetRelease.version} ($sizeTxt)'
                          : 'Download v${targetRelease.version} ($sizeTxt)';
                    }

                    final Color capsuleGrey = isDark
                        ? const Color(0xFF272932)
                        : const Color(0xFFE5E7EB);
                    final double fillFactor;
                    if (targetRelease == null) {
                      fillFactor = 0.0;
                    } else if (isActive) {
                      fillFactor = dlState.progress.clamp(0.0, 1.0);
                    } else {
                      fillFactor = 1.0;
                    }
                    final Color fillColor = isWaiting
                        ? const Color(0xFFF59E0B)
                        : blueAccent;
                    final Color labelColor = targetRelease == null
                        ? (isDark
                            ? const Color(0xFFD1D5DB)
                            : const Color(0xFF374151))
                        : Colors.white;

                    return Padding(
                      padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
                      child: SizedBox(
                        width: double.infinity,
                        height: 52,
                        child: GestureDetector(
                          onTap: _isLoading
                              ? null
                              : () {
                                  HapticFeedback.selectionClick();
                                  if (targetRelease == null) {
                                    _loadVersions();
                                  } else if (isActive) {
                                    OtaUpdateService.moveDownloadToBackground();
                                    Navigator.of(context).maybePop();
                                  } else {
                                    _startOrInstallRelease(
                                      targetRelease,
                                      isDowngrade: isDowngradeMode,
                                    );
                                  }
                                },
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(26),
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                // Neutral grey base capsule (also shown when up-to-date)
                                ColoredBox(color: capsuleGrey),
                                // Progressive blue fill from left -> right during download, full blue at 100%
                                if (fillFactor > 0.0)
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: AnimatedFractionallySizedBox(
                                      duration:
                                          const Duration(milliseconds: 220),
                                      curve: Curves.easeOutCubic,
                                      widthFactor: fillFactor,
                                      heightFactor: 1.0,
                                      child: ColoredBox(color: fillColor),
                                    ),
                                  ),
                                // Centered capsule label
                                Center(
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 18,
                                    ),
                                    child: Text(
                                      bottomLabel,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: labelColor,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                        letterSpacing: -0.1,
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
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NoteBulletLine extends StatelessWidget {
  final String text;
  final Color textColor;

  const _NoteBulletLine({
    required this.text,
    required this.textColor,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1, right: 6),
          child: Text(
            '•',
            style: TextStyle(
              color: textColor,
              fontSize: 15,
              height: 1.45,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              color: textColor,
              fontSize: 14.2,
              height: 1.48,
              fontWeight: FontWeight.w400,
            ),
          ),
        ),
      ],
    );
  }
}
