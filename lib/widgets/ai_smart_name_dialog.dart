import 'dart:ui';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/cloud_file.dart';
import '../services/cloud_state.dart';
import '../theme/app_theme.dart';
import 'liquid_glass.dart';

/// Smart File Naming Confirmation Dialog (Never renames automatically)
class AiSmartNameDialog extends StatefulWidget {
  final CloudFile file;

  const AiSmartNameDialog({super.key, required this.file});

  static void show(BuildContext context, CloudFile file) {
    showDialog(
      context: context,
      builder: (_) => AiSmartNameDialog(file: file),
    );
  }

  @override
  State<AiSmartNameDialog> createState() => _AiSmartNameDialogState();
}

class _AiSmartNameDialogState extends State<AiSmartNameDialog> {
  late TextEditingController _nameCtrl;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.file.filename);
    _generateSuggestion();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _generateSuggestion() async {
    final state = Provider.of<CloudState>(context, listen: false);
    try {
      final suggestion =
          await state.intelligenceService.suggestFileName(file: widget.file);
      if (mounted) {
        setState(() {
          _nameCtrl.text = suggestion;
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: const Color(0xFF141418),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF3B82F6).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(CupertinoIcons.pencil_ellipsis_rectangle,
                      color: Color(0xFF3B82F6), size: 20),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Smart name suggestions',
                          style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 15)),
                      Text('Bytex Intelligence',
                          style:
                              TextStyle(color: Colors.white54, fontSize: 11)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            const Text('Current name:',
                style: TextStyle(color: Colors.white38, fontSize: 11)),
            const SizedBox(height: 4),
            Text(
              widget.file.filename,
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
            const SizedBox(height: 14),
            const Text('Suggested name:',
                style: TextStyle(color: Colors.white38, fontSize: 11)),
            const SizedBox(height: 6),
            if (_isLoading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    CupertinoActivityIndicator(
                        radius: 8, color: Color(0xFF3B82F6)),
                    SizedBox(width: 8),
                    Text('Generating suggestions...',
                        style: TextStyle(color: Colors.white54, fontSize: 12)),
                  ],
                ),
              )
            else
              CupertinoTextField(
                controller: _nameCtrl,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.bold),
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                      color: const Color(0xFF3B82F6).withValues(alpha: 0.4)),
                ),
              ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: CupertinoButton(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    color: Colors.white.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(12),
                    child: const Text('Keep original',
                        style: TextStyle(color: Colors.white70, fontSize: 12)),
                    onPressed: () => Navigator.pop(context),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: CupertinoButton(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    color: const Color(0xFF3B82F6),
                    borderRadius: BorderRadius.circular(12),
                    child: const Text('Use name',
                        style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 12)),
                    onPressed: () {
                      final newName = _nameCtrl.text.trim();
                      if (newName.isNotEmpty &&
                          newName != widget.file.filename) {
                        final state =
                            Provider.of<CloudState>(context, listen: false);
                        // Save metadata
                        state.saveMediaMeta(widget.file.path,
                            aiDescription: 'Renamed: $newName');
                        Navigator.pop(context);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            backgroundColor: const Color(0xFF10B981),
                            content: Text('File renamed to "$newName"'),
                          ),
                        );
                      } else {
                        Navigator.pop(context);
                      }
                    },
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Clean Upload Rename Confirmation Dialog:
/// Lets the user either keep original filename(s) or rename before uploading
/// (preserving original file extensions automatically).
class UploadRenameDialog extends StatefulWidget {
  final List<String> originalNames;

  const UploadRenameDialog({super.key, required this.originalNames});

  static Future<List<String>?> confirmFilenames(
    BuildContext context,
    List<String> originalNames,
  ) {
    if (originalNames.isEmpty) return Future.value(null);
    return showDialog<List<String>>(
      context: context,
      barrierDismissible: true,
      builder: (_) => UploadRenameDialog(originalNames: originalNames),
    );
  }

  @override
  State<UploadRenameDialog> createState() => _UploadRenameDialogState();
}

class _UploadRenameDialogState extends State<UploadRenameDialog> {
  late final List<TextEditingController> _controllers;
  late final List<String> _extensions;

  @override
  void initState() {
    super.initState();
    _controllers = [];
    _extensions = [];
    for (final name in widget.originalNames) {
      final dot = name.lastIndexOf('.');
      if (dot > 0 && dot < name.length - 1) {
        _controllers.add(TextEditingController(text: name.substring(0, dot)));
        _extensions.add(name.substring(dot));
      } else {
        _controllers.add(TextEditingController(text: name));
        _extensions.add('');
      }
    }
  }

  @override
  void dispose() {
    for (final c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }

  List<String> _buildRenamedList() {
    final out = <String>[];
    for (int i = 0; i < _controllers.length; i++) {
      final raw = _controllers[i].text.trim();
      if (raw.isEmpty) {
        out.add(widget.originalNames[i]);
      } else {
        final ext = _extensions[i];
        if (ext.isNotEmpty && !raw.toLowerCase().endsWith(ext.toLowerCase())) {
          out.add('$raw$ext');
        } else {
          out.add(raw);
        }
      }
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF16161A) : Colors.white;
    final fieldBg = isDark ? const Color(0xFF222228) : const Color(0xFFF3F4F6);
    final textPrimary = isDark ? Colors.white : const Color(0xFF111827);
    final textMuted = isDark ? Colors.white54 : const Color(0xFF6B7280);
    final border = isDark ? Colors.white12 : Colors.black12;
    final isMulti = widget.originalNames.length > 1;

    return Dialog(
      backgroundColor: bg,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: border, width: 0.7),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      isMulti
                          ? 'Upload ${widget.originalNames.length} files'
                          : 'Upload file',
                      style: TextStyle(
                        color: textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  GestureDetector(
                    onTap: () => Navigator.of(context).pop(null),
                    child: Icon(CupertinoIcons.xmark,
                        size: 17, color: textMuted),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Keep original name or rename before uploading.',
                style: TextStyle(color: textMuted, fontSize: 12.5),
              ),
              const SizedBox(height: 14),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 220),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _controllers.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (_, i) {
                    final ext = _extensions[i];
                    return Row(
                      children: [
                        Expanded(
                          child: CupertinoTextField(
                            controller: _controllers[i],
                            autofocus: i == 0 && !isMulti,
                            placeholder: 'File name',
                            style: TextStyle(
                              color: textPrimary,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w500,
                            ),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 11, vertical: 9),
                            decoration: BoxDecoration(
                              color: fieldBg,
                              borderRadius: BorderRadius.circular(9),
                            ),
                          ),
                        ),
                        if (ext.isNotEmpty) ...[
                          const SizedBox(width: 6),
                          Text(
                            ext,
                            style: TextStyle(
                              color: textMuted,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ],
                    );
                  },
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: CupertinoButton(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      color: fieldBg,
                      borderRadius: BorderRadius.circular(10),
                      onPressed: () =>
                          Navigator.of(context).pop(widget.originalNames),
                      child: Text(
                        'Original Name',
                        style: TextStyle(
                          color: textPrimary,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: CupertinoButton(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      color: isDark ? Colors.white : const Color(0xFF111827),
                      borderRadius: BorderRadius.circular(10),
                      onPressed: () =>
                          Navigator.of(context).pop(_buildRenamedList()),
                      child: Text(
                        'Rename & Upload',
                        style: TextStyle(
                          color: isDark ? Colors.black : Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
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
    );
  }
}

class CompactActionItem {
  final String label;
  final IconData? icon;
  final bool isDestructive;
  final VoidCallback onTap;

  const CompactActionItem({
    required this.label,
    this.icon,
    this.isDestructive = false,
    required this.onTap,
  });
}

/// Compact Native Action Menu with iOS-style Liquid Glass morph animation
/// blooming smoothly out of the active tapped button anchor point.
class CompactActionSheet {
  /// Automatically updated by root pointer listener so every popup menu
  /// morphs smoothly from the exact tapped button without per-call boilerplate.
  static Offset? lastTapGlobalPosition;

  static Future<void> show(
    BuildContext context, {
    String? title,
    String? subtitle,
    required List<CompactActionItem> actions,
    Offset? anchorPosition,
  }) {
    final screenSize = MediaQuery.sizeOf(context);
    final safePad = MediaQuery.paddingOf(context);
    final anchor = anchorPosition ?? lastTapGlobalPosition;

    const double menuMaxWidth = 276.0;
    final double estimatedHeight =
        ((title != null || subtitle != null) ? 62.0 : 12.0) +
            (actions.length * 47.0);

    double? left;
    double? top;
    Alignment morphAlignment = Alignment.center;

    if (anchor != null && screenSize.width > 0 && screenSize.height > 0) {
      const minLeft = 14.0;
      final maxLeft =
          (screenSize.width - menuMaxWidth - 14.0).clamp(minLeft, screenSize.width);
      final minTop = safePad.top + 12.0;
      final maxTop =
          (screenSize.height - safePad.bottom - estimatedHeight - 16.0)
              .clamp(minTop, screenSize.height);

      final preferLeft = anchor.dx - (menuMaxWidth * 0.72);
      left = preferLeft.clamp(minLeft, maxLeft);

      final bool openUpward =
          anchor.dy + estimatedHeight + 24.0 > screenSize.height - safePad.bottom &&
              anchor.dy - estimatedHeight - 16.0 >= minTop;
      final preferTop = openUpward
          ? (anchor.dy - estimatedHeight - 10.0)
          : (anchor.dy + 10.0);
      top = preferTop.clamp(minTop, maxTop);

      final relX = ((anchor.dx - left) / menuMaxWidth).clamp(0.0, 1.0);
      final relY = openUpward ? 1.0 : 0.0;
      morphAlignment = Alignment(relX * 2.0 - 1.0, relY * 2.0 - 1.0);
    }

    return showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: title ?? 'Actions',
      barrierColor: Colors.black.withValues(alpha: 0.24),
      transitionDuration: const Duration(milliseconds: 280),
      pageBuilder: (ctx, _, __) {
        final palette = AppPalette.of(ctx);
        final isDark = palette.isDark;
        final primaryText = palette.primaryText;
        final mutedText = palette.secondaryText;
        final divider = isDark
            ? Colors.white.withValues(alpha: 0.10)
            : const Color(0xFF0F172A).withValues(alpha: 0.08);

        final menuCard = ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: menuMaxWidth),
          child: Material(
            color: Colors.transparent,
            child: LiquidGlass(
              materialLevel: 3,
              blur: 30,
              refractStrength: 15.0,
              chromaticStrength: 1.8,
              borderRadius: BorderRadius.circular(24),
              padding: EdgeInsets.zero,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (title != null || subtitle != null) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 11),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (title != null)
                            Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: primaryText,
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          if (subtitle != null) ...[
                            const SizedBox(height: 3),
                            Text(
                              subtitle,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: mutedText,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    Divider(color: divider, height: 0.6, thickness: 0.6),
                  ],
                  for (int i = 0; i < actions.length; i++) ...[
                    InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () {
                        Navigator.of(ctx).pop();
                        actions[i].onTap();
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 12.5),
                        child: Row(
                          children: [
                            if (actions[i].icon != null) ...[
                              Icon(
                                actions[i].icon,
                                size: 17,
                                color: actions[i].isDestructive
                                    ? AppSemanticColors.error
                                    : primaryText.withValues(alpha: 0.90),
                              ),
                              const SizedBox(width: 12),
                            ],
                            Expanded(
                              child: Text(
                                actions[i].label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: actions[i].isDestructive
                                      ? AppSemanticColors.error
                                      : primaryText,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (i < actions.length - 1)
                      Divider(
                        color: divider.withValues(alpha: 0.7),
                        height: 0.5,
                        thickness: 0.5,
                        indent: 14,
                        endIndent: 14,
                      ),
                  ],
                ],
              ),
            ),
          ),
        );

        if (left != null && top != null) {
          return Stack(
            children: [
              Positioned(
                left: left,
                top: top,
                width: menuMaxWidth,
                child: menuCard,
              ),
            ],
          );
        }

        return Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
            child: menuCard,
          ),
        );
      },
      transitionBuilder: (_, anim, __, child) {
        final fadeCurved =
            CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
        final scaleCurved = CurvedAnimation(
          parent: anim,
          curve: Curves.easeOutBack,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: fadeCurved,
          child: ScaleTransition(
            alignment: morphAlignment,
            scale: Tween<double>(begin: 0.18, end: 1.0).animate(scaleCurved),
            child: child,
          ),
        );
      },
    );
  }
  /// Shows a Liquid Glass Move vs Copy chooser before placing files into a folder/album.
  /// Returns `'move'`, `'copy'`, or `null` if dismissed.
  static Future<String?> askMoveOrCopy(
    BuildContext context, {
    required String destinationName,
    required int count,
  }) async {
    String? choice;
    await CompactActionSheet.show(
      context,
      title: destinationName,
      subtitle: 'Choose how to place $count item(s)',
      actions: [
        CompactActionItem(
          icon: CupertinoIcons.arrow_right_circle_fill,
          label: 'Move here',
          onTap: () => choice = 'move',
        ),
        CompactActionItem(
          icon: CupertinoIcons.doc_on_doc_fill,
          label: 'Copy here',
          onTap: () => choice = 'copy',
        ),
      ],
    );
    return choice;
  }
}

class CloudSelectionAction {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool isDestructive;

  const CloudSelectionAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.isDestructive = false,
  });
}

/// Consistent floating Fluid Liquid Glass selection capsule dock across CloudeX file pages.
/// Automatically notifies [isActiveNotifier] while mounted so the bottom navbar
/// and floating music capsule hide cleanly without overlapping selection controls.
class CloudSelectionDock extends StatefulWidget {
  static final ValueNotifier<bool> isActiveNotifier = ValueNotifier<bool>(false);
  static int _activeMountCount = 0;

  final List<CloudSelectionAction> actions;

  const CloudSelectionDock({super.key, required this.actions});

  @override
  State<CloudSelectionDock> createState() => _CloudSelectionDockState();
}

class _CloudSelectionDockState extends State<CloudSelectionDock> {
  @override
  void initState() {
    super.initState();
    CloudSelectionDock._activeMountCount++;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (CloudSelectionDock._activeMountCount > 0 &&
          !CloudSelectionDock.isActiveNotifier.value) {
        CloudSelectionDock.isActiveNotifier.value = true;
      }
    });
  }

  @override
  void dispose() {
    CloudSelectionDock._activeMountCount =
        (CloudSelectionDock._activeMountCount - 1).clamp(0, 999);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (CloudSelectionDock._activeMountCount == 0 &&
          CloudSelectionDock.isActiveNotifier.value) {
        CloudSelectionDock.isActiveNotifier.value = false;
      }
    });
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final compact = widget.actions.length <= 2;
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: compact ? 228 : 420,
        ),
        child: LiquidGlass(
          materialLevel: 3,
          blur: 28,
          refractStrength: 15.0,
          chromaticStrength: 1.8,
          borderRadius: BorderRadius.circular(34),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: widget.actions
                .map(
                  (a) => Expanded(
                    child: CupertinoButton(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 4, vertical: 4),
                      minimumSize: const Size(0, 44),
                      onPressed: a.onTap,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            a.icon,
                            color: a.isDestructive
                                ? AppSemanticColors.error
                                : palette.primaryText,
                            size: 20,
                          ),
                          const SizedBox(height: 3),
                          Text(
                            a.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: a.isDestructive
                                  ? AppSemanticColors.error
                                  : palette.primaryText.withValues(alpha: 0.90),
                              fontSize: 10.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
                .toList(),
          ),
        ),
      ),
    );
  }
}

/// Consistent selection circle badge placed on bottom-right of grid thumbnails.
class CloudSelectionCircle extends StatelessWidget {
  final bool selected;

  const CloudSelectionCircle({super.key, required this.selected});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 22,
      height: 22,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected
            ? const Color(0xFF3B82F6)
            : Colors.black.withValues(alpha: 0.35),
        border: Border.all(color: Colors.white, width: 1.5),
      ),
      child: selected
          ? const Icon(CupertinoIcons.checkmark, color: Colors.white, size: 12)
          : null,
    );
  }
}

/// Consistent floating bottom frosted-glass delete confirmation card.
class CloudFloatingDeleteDialog {
  static Future<bool> confirm(
    BuildContext context, {
    required int count,
    String title = 'Delete',
    String? message,
    String confirmLabel = 'Delete',
  }) async {
    bool instantPurge = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      instantPurge = prefs.getBool('pref_instant_hf_purge') ?? false;
      if (!(prefs.getBool('pref_confirm_delete') ?? true)) {
        return true;
      }
    } catch (_) {}
    if (!context.mounted) return false;
    final bottomPadding = MediaQuery.of(context).padding.bottom;
    final res = await showGeneralDialog<bool>(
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
                  chromaticStrength: 1.9,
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
                        message ??
                            (instantPurge
                                ? 'Delete $count selected ${count == 1 ? 'item' : 'items'}? This removes the file from CloudeX and Hugging Face immediately and clears Git history.'
                                : 'Delete $count selected ${count == 1 ? 'item' : 'items'}? You can go to "Recently deleted" to recover or permanently delete them.'),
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
                              onTap: () => Navigator.of(ctx).pop(false),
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
                              onTap: () => Navigator.of(ctx).pop(true),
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
    return res == true;
  }
}

/// Butter-smooth HyperOS/iOS collapsing large-title SliverAppBar.
/// Continuously interpolates title position and scale right beside the
/// leading Profile/Back button on every scroll pixel with zero snap.
class CloudCollapsingAppBar extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? leading;
  final double leadingWidth;
  final List<Widget>? actions;
  final double collapsedRightPadding;
  final Color backgroundColor;
  final Color titleColor;
  final Color? subtitleColor;
  final double expandedTitleSize;
  final double collapsedTitleSize;
  final FontWeight expandedWeight;
  final FontWeight collapsedWeight;

  const CloudCollapsingAppBar({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.leadingWidth = 52,
    this.actions,
    this.collapsedRightPadding = 84,
    this.backgroundColor = Colors.black,
    this.titleColor = Colors.white,
    this.subtitleColor,
    this.expandedTitleSize = 30,
    this.collapsedTitleSize = 18,
    this.expandedWeight = FontWeight.w500,
    this.collapsedWeight = FontWeight.w600,
  });

  @override
  Widget build(BuildContext context) {
    final hasSubtitle = subtitle != null && subtitle!.isNotEmpty;
    final expandedHeight = kToolbarHeight + (hasSubtitle ? 74.0 : 56.0);

    return SliverAppBar(
      pinned: true,
      automaticallyImplyLeading: false,
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      expandedHeight: expandedHeight,
      toolbarHeight: kToolbarHeight,
      leadingWidth: leading != null ? leadingWidth : 0,
      leading: leading,
      actions: actions,
      flexibleSpace: LayoutBuilder(
        builder: (ctx, constraints) {
          final topPad = MediaQuery.of(ctx).padding.top;
          final minH = kToolbarHeight + topPad;
          final maxH = expandedHeight + topPad;
          final span = (maxH - minH).clamp(1.0, 1000.0);
          final t =
              (1.0 - ((constraints.maxHeight - minH) / span)).clamp(0.0, 1.0);
          final smoothT = Curves.easeOut.transform(t);

          final targetLeft = leading != null ? leadingWidth + 14.0 : 20.0;
          final left = lerpDouble(20.0, targetLeft, smoothT)!;
          final right = lerpDouble(20.0, collapsedRightPadding, smoothT)!;
          final expandedBottom = hasSubtitle ? 30.0 : 12.0;
          final collapsedBottom = (kToolbarHeight - 23.0) / 2.0;
          final bottom = lerpDouble(expandedBottom, collapsedBottom, smoothT)!;
          final fontSize =
              lerpDouble(expandedTitleSize, collapsedTitleSize, smoothT)!;
          final subtitleOpacity = (1.0 - t * 2.4).clamp(0.0, 1.0);

          final titleLayer = Stack(
            fit: StackFit.expand,
            children: [
              if (hasSubtitle && subtitleOpacity > 0.01)
                Positioned(
                  left: 20,
                  right: 20,
                  bottom: 10 - (8 * t),
                  child: Opacity(
                    opacity: subtitleOpacity,
                    child: Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: subtitleColor ?? const Color(0xFF71717A),
                        fontSize: 13,
                      ),
                    ),
                  ),
                ),
              Positioned(
                left: left,
                right: right,
                bottom: bottom,
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: titleColor,
                    fontSize: fontSize,
                    fontWeight: t > 0.5 ? collapsedWeight : expandedWeight,
                    letterSpacing: lerpDouble(-0.5, -0.2, smoothT),
                    height: 1.15,
                  ),
                ),
              ),
            ],
          );

          // Only activate soft fade/blur once the title finishes collapsing and content scrolls underneath
          final underT = ((t - 0.82) / 0.18).clamp(0.0, 1.0);
          if (underT <= 0.01) {
            return titleLayer;
          }

          final softGradient = DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const [0.0, 0.78, 1.0],
                colors: [
                  backgroundColor.withValues(alpha: 0.96 * underT),
                  backgroundColor.withValues(alpha: 0.84 * underT),
                  backgroundColor.withValues(alpha: 0.0),
                ],
              ),
            ),
          );

          if (kIsWeb) {
            // Avoids Flutter Web CanvasKit BackdropFilter dark edge vignette bug in Light Mode
            return Stack(
              fit: StackFit.expand,
              children: [
                softGradient,
                titleLayer,
              ],
            );
          }

          return ClipRect(
            child: Stack(
              fit: StackFit.expand,
              children: [
                BackdropFilter(
                  filter: ImageFilter.blur(
                    sigmaX: 16 * underT,
                    sigmaY: 16 * underT,
                    tileMode: TileMode.clamp,
                  ),
                  child: softGradient,
                ),
                titleLayer,
              ],
            ),
          );
        },
      ),
    );
  }
}
