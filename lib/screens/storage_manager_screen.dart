import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/storage_overview.dart';
import '../services/cloud_state.dart';
import '../services/media_cache_service.dart';
import '../theme/app_tokens.dart';
import '../widgets/liquid_glass.dart';

class StorageManagerScreen extends StatefulWidget {
  const StorageManagerScreen({super.key});

  @override
  State<StorageManagerScreen> createState() => _StorageManagerScreenState();
}

class _StorageManagerScreenState extends State<StorageManagerScreen> {
  static const int _cloudQuotaBytes = 8 * 1024 * 1024 * 1024 * 1024; // 8 TB
  int _cacheBytes = 0;
  bool _isClearingCache = false;

  @override
  void initState() {
    super.initState();
    _refreshCacheSize();
  }

  Future<void> _refreshCacheSize() async {
    final size = await MediaCacheService().getTotalCacheSizeBytes();
    if (mounted) setState(() => _cacheBytes = size);
  }

  Future<void> _clearCacheType(String label) async {
    if (_isClearingCache) return;
    final shouldClear = await showCupertinoDialog<bool>(
      context: context,
      builder: (dialogContext) => CupertinoAlertDialog(
        title: Text('Clear $label?'),
        content: const Text(
          'This frees temporary data on this device. Your cloud files will remain safe.',
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (shouldClear != true || !mounted) return;

    setState(() => _isClearingCache = true);
    await MediaCacheService().clearCache();
    final remaining = await MediaCacheService().getTotalCacheSizeBytes();
    if (!mounted) return;
    setState(() {
      _cacheBytes = remaining;
      _isClearingCache = false;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$label cleared.')),
    );
  }

  String _formatFreeTb(int usedBytes) {
    final freeBytes = (_cloudQuotaBytes - usedBytes).clamp(0, _cloudQuotaBytes);
    final tb = freeBytes / (1024 * 1024 * 1024 * 1024);
    return '${tb >= 7.995 ? '7.99' : tb.toStringAsFixed(2)} TB free';
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<CloudState>();
    final palette = AppPalette.of(context);
    final usage = state.storageOverview;
    final isDark = palette.isDark;
    final bgColor = isDark ? Colors.black : palette.background;
    final surfaceColor =
        isDark ? const Color(0xFF141416) : palette.primarySurface;
    final dividerColor =
        isDark ? Colors.white.withValues(alpha: 0.07) : palette.border;

    final vaultFiles =
        state.allFiles.where((f) => f.isVault && !f.isDeleted).toList();
    final vaultBytes = vaultFiles.fold<int>(0, (sum, f) => sum + f.size);

    final categories =
        <({String name, IconData icon, int bytes, int count, Color color})>[
      (
        name: 'Videos',
        icon: CupertinoIcons.videocam_fill,
        bytes: usage.videoBytes,
        count: usage.videoCount,
        color: const Color(0xFF3B82F6),
      ),
      (
        name: 'Photos',
        icon: CupertinoIcons.photo_fill,
        bytes: usage.photoBytes,
        count: usage.photoCount,
        color: const Color(0xFF10B981),
      ),
      (
        name: 'APK Installers',
        icon: CupertinoIcons.cube_box_fill,
        bytes: usage.apkBytes,
        count: usage.apkCount,
        color: const Color(0xFFF59E0B),
      ),
      (
        name: 'Audio',
        icon: CupertinoIcons.music_note_2,
        bytes: usage.audioBytes,
        count: usage.audioCount,
        color: const Color(0xFFEC4899),
      ),
      (
        name: 'Documents',
        icon: CupertinoIcons.doc_text_fill,
        bytes: usage.documentBytes,
        count: usage.documentCount,
        color: const Color(0xFF8B5CF6),
      ),
      (
        name: 'Archives',
        icon: CupertinoIcons.archivebox_fill,
        bytes: usage.archiveBytes,
        count: usage.archiveCount,
        color: const Color(0xFF06B6D4),
      ),
      (
        name: 'Other',
        icon: CupertinoIcons.doc_fill,
        bytes: usage.otherBytes,
        count: usage.otherCount,
        color: const Color(0xFF64748B),
      ),
    ];

    final nonEmpty = categories.where((c) => c.bytes > 0).toList();
    final usedTotal = usage.totalBytes + vaultBytes;

    return Scaffold(
      backgroundColor: bgColor,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Minimal Top Bar
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 4, 8, 2),
              child: Row(
                children: [
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(40, 40),
                    onPressed: () => Navigator.of(context).maybePop(),
                    child: Icon(
                      CupertinoIcons.chevron_back,
                      color: palette.primaryText,
                      size: 24,
                    ),
                  ),
                  const Spacer(),
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(40, 40),
                    onPressed: state.isLoading ? null : state.refreshFiles,
                    child: state.isLoading
                        ? CupertinoActivityIndicator(
                            radius: 9, color: palette.secondaryText)
                        : Icon(
                            CupertinoIcons.arrow_clockwise,
                            color: palette.secondaryText,
                            size: 19,
                          ),
                  ),
                ],
              ),
            ),

            // Large Clean Title
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 2, 20, 14),
              child: Text(
                'Storage',
                style: TextStyle(
                  color: palette.primaryText,
                  fontSize: 30,
                  fontWeight: FontWeight.w400,
                  letterSpacing: -0.5,
                ),
              ),
            ),

            Expanded(
              child: RefreshIndicator(
                color: palette.primaryAccent,
                backgroundColor: surfaceColor,
                onRefresh: () async {
                  await state.refreshFiles();
                  await _refreshCacheSize();
                },
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(
                      parent: BouncingScrollPhysics()),
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 40),
                  children: [
                    // Clean Storage Overview Card (Fluid Liquid Glass)
                    LiquidGlass(
                      blur: 24,
                      refractStrength: 13.5,
                      borderRadius: BorderRadius.circular(22),
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              Text(
                                StorageOverview.formatBytes(usedTotal),
                                style: TextStyle(
                                  color: palette.primaryText,
                                  fontSize: 32,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.8,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'of 8 TB',
                                style: TextStyle(
                                  color: palette.secondaryText,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              const Spacer(),
                              Text(
                                _formatFreeTb(usedTotal),
                                style: TextStyle(
                                  color: palette.mutedText,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),

                          // Segmented Multi-Color Bar scaled against 8 TB Quota (with Free space track)
                          LayoutBuilder(
                            builder: (context, constraints) {
                              final realRatio =
                                  (usedTotal / _cloudQuotaBytes).clamp(0.0, 1.0);
                              final displayRatio = usedTotal > 0
                                  ? realRatio.clamp(0.06, 1.0)
                                  : 0.0;
                              final usedFlex =
                                  (displayRatio * 1000).round().clamp(0, 1000);
                              final freeFlex = (1000 - usedFlex).clamp(0, 1000);
                              final totalCatBytes = nonEmpty.fold<int>(
                                  0, (sum, c) => sum + c.bytes);

                              return ClipRRect(
                                borderRadius: BorderRadius.circular(6),
                                child: Container(
                                  height: 12,
                                  color: isDark
                                      ? const Color(0xFF26262B)
                                      : palette.border,
                                  child: Row(
                                    children: [
                                      if (usedFlex > 0 && totalCatBytes > 0)
                                        Expanded(
                                          flex: usedFlex,
                                          child: Row(
                                            children: [
                                              for (int i = 0;
                                                  i < nonEmpty.length;
                                                  i++) ...[
                                                if (i > 0)
                                                  Container(
                                                    width: 1.5,
                                                    color: surfaceColor,
                                                  ),
                                                Expanded(
                                                  flex: (nonEmpty[i].bytes *
                                                          100 ~/
                                                          totalCatBytes)
                                                      .clamp(4, 100),
                                                  child: Container(
                                                      color: nonEmpty[i].color),
                                                ),
                                              ],
                                            ],
                                          ),
                                        ),
                                      if (freeFlex > 0)
                                        Expanded(
                                          flex: freeFlex,
                                          child: const SizedBox.shrink(),
                                        ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),

                          if (nonEmpty.isNotEmpty) ...[
                            const SizedBox(height: 14),
                            Wrap(
                              spacing: 14,
                              runSpacing: 8,
                              children: [
                                ...nonEmpty.map(
                                  (c) => Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                        width: 8,
                                        height: 8,
                                        decoration: BoxDecoration(
                                          color: c.color,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        c.name,
                                        style: TextStyle(
                                          color: palette.secondaryText,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 8,
                                      height: 8,
                                      decoration: BoxDecoration(
                                        color: isDark
                                            ? const Color(0xFF3A3A40)
                                            : palette.border,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      'Free',
                                      style: TextStyle(
                                        color: palette.secondaryText,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ],

                          const SizedBox(height: 18),
                          Divider(height: 1, color: dividerColor),
                          const SizedBox(height: 14),

                          // Clean Typographic Summary Row (No 3-column boxed cards)
                          Row(
                            children: [
                              _MetricColumn(
                                label: 'Cloud',
                                value: '${usage.fileCount} files',
                                palette: palette,
                              ),
                              _MetricColumn(
                                label: 'Private Vault',
                                value: StorageOverview.formatBytes(vaultBytes),
                                palette: palette,
                              ),
                              _MetricColumn(
                                label: 'Device Cache',
                                value: StorageOverview.formatBytes(_cacheBytes),
                                palette: palette,
                                alignEnd: true,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),

                    if (state.errorMessage != null) ...[
                      const SizedBox(height: 12),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Text(
                          'Offline snapshot shown. Pull down to sync.',
                          style: TextStyle(
                            color: palette.mutedText,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],

                    const SizedBox(height: 24),
                    Padding(
                      padding: const EdgeInsets.only(left: 6, bottom: 10),
                      child: Text(
                        'Categories',
                        style: TextStyle(
                          color: palette.secondaryText,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),

                    // Clean Borderless Grouped Breakdown
                    Container(
                      decoration: BoxDecoration(
                        color: surfaceColor,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          for (int i = 0; i < categories.length; i++) ...[
                            if (i > 0)
                              Divider(
                                height: 1,
                                thickness: 0.6,
                                indent: 48,
                                endIndent: 16,
                                color: dividerColor,
                              ),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 16, vertical: 13),
                              child: Row(
                                children: [
                                  Icon(
                                    categories[i].icon,
                                    size: 19,
                                    color: categories[i].color,
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Text(
                                      categories[i].name,
                                      style: TextStyle(
                                        color: palette.primaryText,
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    '${categories[i].count} ${categories[i].count == 1 ? 'file' : 'files'}',
                                    style: TextStyle(
                                      color: palette.mutedText,
                                      fontSize: 12.5,
                                    ),
                                  ),
                                  const SizedBox(width: 14),
                                  SizedBox(
                                    width: 72,
                                    child: Text(
                                      StorageOverview.formatBytes(
                                          categories[i].bytes),
                                      textAlign: TextAlign.end,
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
                        ],
                      ),
                    ),

                    const SizedBox(height: 24),
                    Padding(
                      padding: const EdgeInsets.only(left: 6, bottom: 10),
                      child: Text(
                        'Device Cache',
                        style: TextStyle(
                          color: palette.secondaryText,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),

                    Container(
                      decoration: BoxDecoration(
                        color: surfaceColor,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          _CacheRow(
                            icon: CupertinoIcons.photo_fill,
                            title: 'Image Previews',
                            actionLabel: 'Clear',
                            palette: palette,
                            onTap: () => _clearCacheType('Image Previews'),
                          ),
                          Divider(
                            height: 1,
                            thickness: 0.6,
                            indent: 48,
                            endIndent: 16,
                            color: dividerColor,
                          ),
                          _CacheRow(
                            icon: CupertinoIcons.play_circle_fill,
                            title: 'Stream Buffers',
                            actionLabel: 'Clear',
                            palette: palette,
                            onTap: () => _clearCacheType('Stream Buffers'),
                          ),
                          Divider(
                            height: 1,
                            thickness: 0.6,
                            indent: 48,
                            endIndent: 16,
                            color: dividerColor,
                          ),
                          _CacheRow(
                            icon: CupertinoIcons.trash_fill,
                            title: 'Clear All Cache',
                            actionLabel:
                                StorageOverview.formatBytes(_cacheBytes),
                            palette: palette,
                            isDestructive: true,
                            onTap: () => _clearCacheType('All Device Cache'),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 10),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Text(
                        'Clearing device cache frees local storage without affecting your cloud files.',
                        style: TextStyle(
                          color: palette.mutedText,
                          fontSize: 12,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MetricColumn extends StatelessWidget {
  final String label;
  final String value;
  final AppPalette palette;
  final bool alignEnd;

  const _MetricColumn({
    required this.label,
    required this.value,
    required this.palette,
    this.alignEnd = false,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment:
            alignEnd ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              color: palette.mutedText,
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            style: TextStyle(
              color: palette.primaryText,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _CacheRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String actionLabel;
  final AppPalette palette;
  final VoidCallback onTap;
  final bool isDestructive;

  const _CacheRow({
    required this.icon,
    required this.title,
    required this.actionLabel,
    required this.palette,
    required this.onTap,
    this.isDestructive = false,
  });

  @override
  Widget build(BuildContext context) {
    final color =
        isDestructive ? AppSemanticColors.error : palette.primaryText;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Icon(
              icon,
              size: 19,
              color: isDestructive
                  ? AppSemanticColors.error
                  : palette.secondaryText,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  color: color,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            Text(
              actionLabel,
              style: TextStyle(
                color: isDestructive
                    ? AppSemanticColors.error
                    : palette.primaryAccent,
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
