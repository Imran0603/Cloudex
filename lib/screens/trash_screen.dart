import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/cloud_file.dart';
import '../services/cloud_state.dart';
import '../services/ota_notification_service.dart';
import '../services/system_notice_service.dart';
import '../theme/app_tokens.dart';
import '../widgets/ai_smart_name_dialog.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/video_thumbnail_widget.dart';

class TrashScreen extends StatefulWidget {
  const TrashScreen({super.key});

  @override
  State<TrashScreen> createState() => _TrashScreenState();
}

class _TrashScreenState extends State<TrashScreen> {
  bool _selectionMode = false;
  final Set<String> _selectedIds = {};
  String _trashFilter = 'all'; // all | media | docs | audio | other

  Future<void> _extendSelectedRetention(
      List<CloudFile> files, CloudState state) async {
    await state.extendTrashRetention(files, extraDays: 30);
    if (!mounted) return;
    setState(() {
      _selectedIds.clear();
      _selectionMode = false;
    });
    SystemNoticeService.instance.show(
      files.length == 1
          ? 'Extended "${files.first.filename}" by +30 days.'
          : 'Extended ${files.length} items by +30 days.',
      type: SystemNoticeType.success,
    );
  }

  Future<void> _restoreFiles(List<CloudFile> files, CloudState state) async {
    for (final file in files) {
      await state.restoreTrash(file);
    }
    if (mounted) {
      setState(() {
        _selectedIds.clear();
        _selectionMode = false;
      });
    }
    SystemNoticeService.instance.show(
      files.length == 1
          ? 'Restored "${files.first.filename}".'
          : 'Restored ${files.length} items.',
      type: SystemNoticeType.success,
    );
  }

  void _showFloatingConfirm({
    required String title,
    required String message,
    required String confirmLabel,
    required VoidCallback onConfirm,
  }) {
    final bottomPadding = MediaQuery.of(context).padding.bottom;
    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: title,
      barrierColor: Colors.black.withValues(alpha: 0.36),
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (ctx, _, __) {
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
                  chromaticStrength: 1.8,
                  borderRadius: BorderRadius.circular(28),
                  padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          color: palette.primaryText,
                          fontSize: 17.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        message,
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
                                onConfirm();
                              },
                              blur: 18,
                              refractStrength: 9.0,
                              borderRadius: BorderRadius.circular(16),
                              tintColor: AppSemanticColors.error
                                  .withValues(alpha: isDark ? 0.24 : 0.16),
                              padding: const EdgeInsets.symmetric(vertical: 13),
                              child: Center(
                                child: Text(
                                  confirmLabel,
                                  style: const TextStyle(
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
      transitionBuilder: (ctx, anim, _, child) {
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

  void _showSingleItemSheet(CloudFile file, CloudState state) {
    final bottomPadding = MediaQuery.of(context).padding.bottom;
    final days = file.daysRemainingInTrash;

    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: file.filename,
      barrierColor: Colors.black.withValues(alpha: 0.4),
      transitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (ctx, _, __) {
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
                  chromaticStrength: 1.8,
                  borderRadius: BorderRadius.circular(28),
                  padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        file.filename,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.primaryText,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '${file.formattedSize} · $days ${days == 1 ? 'day' : 'days'} remaining',
                        style: TextStyle(
                          color: palette.secondaryText,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 20),
                      Row(
                        children: [
                          Expanded(
                            child: LiquidGlass(
                              onTap: () {
                                Navigator.of(ctx).pop();
                                _deletePermanently([file], state);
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
                          const SizedBox(width: 12),
                          Expanded(
                            child: PrimaryButton(
                              label: 'Restore',
                              expand: true,
                              onPressed: () {
                                Navigator.of(ctx).pop();
                                _restoreFiles([file], state);
                              },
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
      transitionBuilder: (ctx, anim, _, child) {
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

  void _deletePermanently(List<CloudFile> files, CloudState state) {
    final count = files.length;
    _showFloatingConfirm(
      title: 'Delete Permanently',
      message: count == 1
          ? 'Permanently delete "${files.first.filename}"? This cannot be undone.'
          : 'Permanently delete $count selected items? This cannot be undone.',
      confirmLabel: 'Delete',
      onConfirm: () async {
        for (final file in files) {
          await state.deleteFile(file, permanent: true);
        }
        if (mounted) {
          setState(() {
            _selectedIds.clear();
            _selectionMode = false;
          });
        }
        SystemNoticeService.instance.show(
          count == 1
              ? 'Permanently deleted "${files.first.filename}".'
              : 'Permanently deleted $count items.',
          type: SystemNoticeType.error,
        );
        if (count == 1) {
          OtaNotificationService.showCloudNotification(
            title: 'File Deleted Permanently',
            body: '"${files.first.filename}" has been removed from CloudeX.',
          );
        }
      },
    );
  }

  void _emptyTrash(CloudState state) {
    _showFloatingConfirm(
      title: 'Empty Trash',
      message:
          'All items in Trash will be permanently deleted. This action cannot be undone.',
      confirmLabel: 'Empty',
      onConfirm: () async {
        await state.emptyTrash();
        if (mounted) {
          setState(() {
            _selectedIds.clear();
            _selectionMode = false;
          });
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Trash emptied.')),
          );
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<CloudState>();
    final palette = AppPalette.of(context);
    final isDark = palette.isDark;
    final bgColor = isDark ? Colors.black : palette.background;
    final surfaceColor =
        isDark ? const Color(0xFF141416) : palette.secondarySurface;
    final allTrash = state.trashFiles;
    final trashList = _trashFilter == 'all'
        ? allTrash
        : allTrash.where((f) {
            switch (_trashFilter) {
              case 'media':
                return f.isImage || f.isVideo;
              case 'docs':
                return f.isDocument || f.isCode;
              case 'audio':
                return f.isAudio;
              case 'other':
                return !f.isImage &&
                    !f.isVideo &&
                    !f.isDocument &&
                    !f.isCode &&
                    !f.isAudio;
              default:
                return true;
            }
          }).toList();
    final bottomPadding = MediaQuery.of(context).padding.bottom;

    final totalTrashBytes =
        trashList.fold<int>(0, (acc, item) => acc + item.size);
    final selectedFiles =
        trashList.where((f) => _selectedIds.contains(f.id)).toList();

    return PopScope(
      canPop: !_selectionMode,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _selectionMode) {
          setState(() {
            _selectedIds.clear();
            _selectionMode = false;
          });
        }
      },
      child: Scaffold(
      backgroundColor: bgColor,
      body: SafeArea(
        bottom: false,
        child: Stack(
          children: [
            CustomScrollView(
              physics: const BouncingScrollPhysics(),
              slivers: [
                // Centered Top Header Bar (matches HyperOS Recently deleted)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(6, 4, 6, 8),
                    child: SizedBox(
                      height: 46,
                      child: Row(
                        children: [
                          CupertinoButton(
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(42, 42),
                            onPressed: () {
                              if (_selectionMode) {
                                setState(() {
                                  _selectionMode = false;
                                  _selectedIds.clear();
                                });
                              } else {
                                Navigator.of(context).maybePop();
                              }
                            },
                            child: Icon(
                              _selectionMode
                                  ? CupertinoIcons.xmark
                                  : CupertinoIcons.chevron_back,
                              color: palette.primaryText,
                              size: _selectionMode ? 22 : 24,
                            ),
                          ),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  _selectionMode
                                      ? '${_selectedIds.length} ${_selectedIds.length == 1 ? 'item' : 'items'} selected'
                                      : 'Recently deleted',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: palette.primaryText,
                                    fontSize: 17.5,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                if (!_selectionMode && trashList.isNotEmpty)
                                  Text(
                                    _formatBytes(totalTrashBytes),
                                    style: TextStyle(
                                      color: palette.mutedText,
                                      fontSize: 12,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          if (trashList.isNotEmpty)
                            _selectionMode
                                ? CupertinoButton(
                                    padding: EdgeInsets.zero,
                                    minimumSize: const Size(42, 42),
                                    onPressed: () {
                                      setState(() {
                                        if (_selectedIds.length ==
                                            trashList.length) {
                                          _selectedIds.clear();
                                          _selectionMode = false;
                                        } else {
                                          _selectedIds
                                            ..clear()
                                            ..addAll(
                                                trashList.map((e) => e.id));
                                        }
                                      });
                                    },
                                    child: Icon(
                                      Icons.checklist_rounded,
                                      color: palette.primaryText,
                                      size: 24,
                                    ),
                                  )
                                : CupertinoButton(
                                    padding: EdgeInsets.zero,
                                    minimumSize: const Size(42, 42),
                                    onPressed: () => _emptyTrash(state),
                                    child: Icon(
                                      CupertinoIcons.trash,
                                      color: palette.primaryText,
                                      size: 21,
                                    ),
                                  )
                          else
                            const SizedBox(width: 42),
                        ],
                      ),
                    ),
                  ),
                ),

                // Subtle 30-Day Retention Info Banner + All-File-Types Filter Pills
                if (allTrash.isNotEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 2, 12, 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          LiquidGlass(
                            blur: 20,
                            refractStrength: 10.5,
                            borderRadius: BorderRadius.circular(18),
                            tintColor: (isDark
                                    ? const Color(0xFF0C1A2E)
                                    : const Color(0xFFE8F1FF))
                                .withValues(alpha: isDark ? 0.56 : 0.72),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 12),
                            child: Text(
                              'Items stay for 30 days before permanent deletion. Select any file to extend +30 days.',
                              style: TextStyle(
                                color: isDark
                                    ? const Color(0xFF60A5FA)
                                    : const Color(0xFF1D4ED8),
                                fontSize: 13,
                                height: 1.35,
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                for (final entry in const [
                                  ('all', 'All'),
                                  ('media', 'Media'),
                                  ('docs', 'Docs & Code'),
                                  ('audio', 'Audio'),
                                  ('other', 'Other'),
                                ])
                                  Padding(
                                    padding: const EdgeInsets.only(right: 6),
                                    child: GestureDetector(
                                      onTap: () => setState(
                                          () => _trashFilter = entry.$1),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 12, vertical: 6),
                                        decoration: BoxDecoration(
                                          color: _trashFilter == entry.$1
                                              ? const Color(0xFF0A84FF)
                                              : (isDark
                                                  ? const Color(0xFF1C1C1E)
                                                  : const Color(0xFFE5E7EB)),
                                          borderRadius:
                                              BorderRadius.circular(999),
                                        ),
                                        child: Text(
                                          entry.$2,
                                          style: TextStyle(
                                            color: _trashFilter == entry.$1
                                                ? Colors.white
                                                : palette.primaryText,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                if (trashList.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: _buildEmptyState(palette),
                  )
                else
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(
                        0, 0, 0, _selectionMode ? 120 : 48),
                    sliver: SliverGrid(
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 4,
                        crossAxisSpacing: 2,
                        mainAxisSpacing: 2,
                        childAspectRatio: 1.0,
                      ),
                      delegate: SliverChildBuilderDelegate(
                        (ctx, idx) {
                          final file = trashList[idx];
                          final isSelected = _selectedIds.contains(file.id);
                          final days = file.daysRemainingInTrash;

                          return GestureDetector(
                            onLongPress: () {
                              setState(() {
                                _selectionMode = true;
                                _selectedIds.add(file.id);
                              });
                            },
                            onTap: () {
                              if (_selectionMode) {
                                setState(() {
                                  if (isSelected) {
                                    _selectedIds.remove(file.id);
                                    if (_selectedIds.isEmpty) {
                                      _selectionMode = false;
                                    }
                                  } else {
                                    _selectedIds.add(file.id);
                                  }
                                });
                              } else {
                                _openTrashPreview(file, state);
                              }
                            },
                            child: Container(
                              color: surfaceColor,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  _buildTrashThumbnail(file, state, palette),
                                  // Top-left days remaining text with subtle shadow
                                  Positioned(
                                    top: 5,
                                    left: 6,
                                    child: Text(
                                      '$days days',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w500,
                                        shadows: [
                                          Shadow(
                                            color: Colors.black87,
                                            blurRadius: 6,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  // Bottom-right selection circle in selection mode
                                  if (_selectionMode)
                                    Positioned(
                                      bottom: 6,
                                      right: 6,
                                      child: Container(
                                        width: 22,
                                        height: 22,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: isSelected
                                              ? const Color(0xFF3B82F6)
                                              : Colors.black
                                                  .withValues(alpha: 0.35),
                                          border: Border.all(
                                              color: Colors.white, width: 1.5),
                                        ),
                                        child: isSelected
                                            ? const Icon(
                                                CupertinoIcons.checkmark,
                                                color: Colors.white,
                                                size: 12,
                                              )
                                            : null,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          );
                        },
                        childCount: trashList.length,
                      ),
                    ),
                  ),
              ],
            ),

            // Centered Compact Floating Frosted-Glass Selection Pill (Restore / +30d / Delete)
            if (_selectionMode && selectedFiles.isNotEmpty)
              Positioned(
                left: 16,
                right: 16,
                bottom: bottomPadding + 18,
                child: CloudSelectionDock(
                  actions: [
                    CloudSelectionAction(
                      icon: CupertinoIcons.arrow_turn_up_right,
                      label: 'Restore',
                      onTap: () => _restoreFiles(selectedFiles, state),
                    ),
                    CloudSelectionAction(
                      icon: CupertinoIcons.clock_fill,
                      label: '+30 Days',
                      onTap: () =>
                          _extendSelectedRetention(selectedFiles, state),
                    ),
                    CloudSelectionAction(
                      icon: CupertinoIcons.trash,
                      label: 'Delete',
                      isDestructive: true,
                      onTap: () => _deletePermanently(selectedFiles, state),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    ),
    );
  }

  void _openTrashPreview(CloudFile file, CloudState state) {
    Navigator.of(context).push(
      CupertinoPageRoute<void>(
        builder: (ctx) {
          final palette = AppPalette.of(ctx);
          final days = file.daysRemainingInTrash;
          final bottomPad = MediaQuery.of(ctx).padding.bottom;
          return Scaffold(
            backgroundColor: Colors.black,
            body: Stack(
              fit: StackFit.expand,
              children: [
                // Full-screen file display
                Center(
                  child: file.isImage
                      ? InteractiveViewer(
                          minScale: 1.0,
                          maxScale: 4.0,
                          child: CachedNetworkImage(
                            imageUrl: file.downloadUrl,
                            httpHeaders: state.hfToken.isNotEmpty
                                ? {'Authorization': 'Bearer ${state.hfToken}'}
                                : null,
                            fit: BoxFit.contain,
                            placeholder: (_, __) =>
                                const CupertinoActivityIndicator(
                                    color: Colors.white),
                            errorWidget: (_, __, ___) => const Icon(
                              CupertinoIcons.photo_fill,
                              color: Colors.white54,
                              size: 54,
                            ),
                          ),
                        )
                      : file.isVideo
                          ? AspectRatio(
                              aspectRatio: (file.aspectRatio != null &&
                                      file.aspectRatio! > 0.2)
                                  ? file.aspectRatio!
                                  : 16 / 9,
                              child: VideoThumbnailWidget(
                                file: file,
                                hfToken: state.hfToken,
                                fit: BoxFit.contain,
                              ),
                            )
                          : Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 28),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    file.isAudio
                                        ? CupertinoIcons.music_note_2
                                        : file.isArchive
                                            ? CupertinoIcons.archivebox_fill
                                            : file.isCode
                                                ? CupertinoIcons
                                                    .chevron_left_slash_chevron_right
                                                : CupertinoIcons.doc_text_fill,
                                    color: Colors.white70,
                                    size: 64,
                                  ),
                                  const SizedBox(height: 16),
                                  Text(
                                    file.filename,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    '${file.formattedSize} · ${file.extension.toUpperCase()}',
                                    style: const TextStyle(
                                      color: Colors.white60,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                ),

                // Top Header Bar (Back + Filename + Days Remaining)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: Container(
                    padding: EdgeInsets.fromLTRB(
                      8,
                      MediaQuery.of(ctx).padding.top + 8,
                      16,
                      14,
                    ),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.black.withValues(alpha: 0.78),
                          Colors.transparent,
                        ],
                      ),
                    ),
                    child: Row(
                      children: [
                        CupertinoButton(
                          padding: EdgeInsets.zero,
                          minimumSize: const Size(42, 42),
                          onPressed: () => Navigator.of(ctx).pop(),
                          child: const Icon(
                            CupertinoIcons.chevron_back,
                            color: Colors.white,
                            size: 24,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                file.filename,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                '${file.formattedSize} · $days ${days == 1 ? 'day' : 'days'} left',
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                // Bottom Floating Navbar (Restore / +30 Days / Delete)
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: bottomPad + 18,
                  child: CloudSelectionDock(
                    actions: [
                      CloudSelectionAction(
                        icon: CupertinoIcons.arrow_turn_up_right,
                        label: 'Restore',
                        onTap: () async {
                          Navigator.of(ctx).pop();
                          await _restoreFiles([file], state);
                        },
                      ),
                      CloudSelectionAction(
                        icon: CupertinoIcons.clock_fill,
                        label: '+30 Days',
                        onTap: () async {
                          Navigator.of(ctx).pop();
                          await _extendSelectedRetention([file], state);
                        },
                      ),
                      CloudSelectionAction(
                        icon: CupertinoIcons.trash,
                        label: 'Delete',
                        isDestructive: true,
                        onTap: () {
                          Navigator.of(ctx).pop();
                          _deletePermanently([file], state);
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildTrashThumbnail(
      CloudFile file, CloudState state, AppPalette palette) {
    if (file.isImage) {
      final url = file.thumbnailUrl?.isNotEmpty == true
          ? file.thumbnailUrl!
          : file.downloadUrl;
      if (url.isNotEmpty) {
        return CachedNetworkImage(
          imageUrl: url,
          httpHeaders: state.hfToken.isNotEmpty
              ? {'Authorization': 'Bearer ${state.hfToken}'}
              : null,
          fit: BoxFit.cover,
          memCacheWidth: 320,
          memCacheHeight: 320,
          placeholder: (_, __) => Container(color: const Color(0xFF18181B)),
          errorWidget: (_, __, ___) => Center(
            child: Icon(CupertinoIcons.photo_fill,
                color: palette.mutedText, size: 28),
          ),
        );
      }
    }
    if (file.isVideo) {
      return VideoThumbnailWidget(
        file: file,
        hfToken: state.hfToken,
        fit: BoxFit.cover,
      );
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              file.isAudio
                  ? CupertinoIcons.music_note_2
                  : file.isArchive
                      ? CupertinoIcons.archivebox_fill
                      : file.isCode
                          ? CupertinoIcons.chevron_left_slash_chevron_right
                          : CupertinoIcons.doc_text_fill,
              color: file.isAudio
                  ? const Color(0xFFEC4899)
                  : file.isArchive
                      ? const Color(0xFF06B6D4)
                      : file.isCode
                          ? const Color(0xFF10B981)
                          : const Color(0xFF8B5CF6),
              size: 28,
            ),
            const SizedBox(height: 6),
            Text(
              file.filename,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: palette.primaryText,
                fontSize: 10.5,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState(AppPalette palette) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 40),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              CupertinoIcons.trash,
              size: 42,
              color: palette.mutedText.withValues(alpha: 0.6),
            ),
            const SizedBox(height: 14),
            Text(
              'No recently deleted items',
              style: TextStyle(
                color: palette.secondaryText,
                fontSize: 15.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Deleted items stay here for 30 days before permanent removal.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: palette.mutedText,
                fontSize: 13,
                height: 1.4,
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }
}
