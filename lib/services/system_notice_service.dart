import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

enum SystemNoticeType { info, success, warning, error, progress }

class SystemNotice {
  final int id;
  final String message;
  final SystemNoticeType type;
  final IconData? icon;
  final double? progress;

  const SystemNotice({
    required this.id,
    required this.message,
    this.type = SystemNoticeType.info,
    this.icon,
    this.progress,
  });
}

/// Global single-slot floating system notification bar.
/// Always displays only the latest notice; any new notice immediately replaces
/// the previous one so system notifications never stack or clutter the screen.
class SystemNoticeService {
  SystemNoticeService._();
  static final SystemNoticeService instance = SystemNoticeService._();

  final ValueNotifier<SystemNotice?> current =
      ValueNotifier<SystemNotice?>(null);

  Timer? _dismissTimer;
  int _seq = 0;

  static String _compactCapsuleText(String raw) {
    var text = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    // Strip noisy Dart/SDK exception prefixes so capsule stays crisp
    text = text
        .replaceFirst(RegExp(r'^(Bad state|Exception|StateError):\s*'), '')
        .replaceFirst(RegExp(r'^AiCoreException\([^)]+\):\s*'), '');
    return text;
  }

  void show(
    String message, {
    SystemNoticeType type = SystemNoticeType.info,
    IconData? icon,
    double? progress,
    Duration duration = const Duration(milliseconds: 2800),
    bool persistent = false,
  }) {
    _dismissTimer?.cancel();
    _seq++;
    current.value = SystemNotice(
      id: _seq,
      message: _compactCapsuleText(message),
      type: type,
      icon: icon,
      progress: progress,
    );
    if (!persistent) {
      _dismissTimer = Timer(duration, () {
        if (current.value?.id == _seq) {
          current.value = null;
        }
      });
    }
  }

  void dismiss() {
    _dismissTimer?.cancel();
    current.value = null;
  }
}

/// Mounts once in MaterialApp.builder to render the single top floating notice pill.
class SystemNoticeOverlay extends StatelessWidget {
  final Widget child;

  const SystemNoticeOverlay({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        child,
        Positioned(
          bottom: 84,
          left: 16,
          right: 16,
          child: SafeArea(
            top: false,
            child: IgnorePointer(
              ignoring: false,
              child: ValueListenableBuilder<SystemNotice?>(
                valueListenable: SystemNoticeService.instance.current,
                builder: (context, notice, _) {
                  return AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder: (w, anim) {
                      return FadeTransition(
                        opacity: anim,
                        child: SlideTransition(
                          position: Tween<Offset>(
                            begin: const Offset(0, 0.35),
                            end: Offset.zero,
                          ).animate(anim),
                          child: w,
                        ),
                      );
                    },
                    child: notice == null
                        ? const SizedBox.shrink(key: ValueKey('empty_notice'))
                        : Center(
                            key: ValueKey<int>(notice.id),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 290),
                              child: GestureDetector(
                                onTap: SystemNoticeService.instance.dismiss,
                                child: _NoticePill(notice: notice),
                              ),
                            ),
                          ),
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _NoticePill extends StatelessWidget {
  final SystemNotice notice;

  const _NoticePill({required this.notice});

  @override
  Widget build(BuildContext context) {
    final Color accent;
    final IconData defaultIcon;
    switch (notice.type) {
      case SystemNoticeType.success:
        accent = const Color(0xFF22C55E);
        defaultIcon = CupertinoIcons.checkmark_circle_fill;
      case SystemNoticeType.warning:
        accent = const Color(0xFFF59E0B);
        defaultIcon = CupertinoIcons.exclamationmark_triangle_fill;
      case SystemNoticeType.error:
        accent = const Color(0xFFEF4444);
        defaultIcon = CupertinoIcons.xmark_circle_fill;
      case SystemNoticeType.progress:
        accent = const Color(0xFF38BDF8);
        defaultIcon = CupertinoIcons.arrow_down_circle_fill;
      case SystemNoticeType.info:
        accent = const Color(0xFF60A5FA);
        defaultIcon = CupertinoIcons.info_circle_fill;
    }

    final shortMsg = _CloudexToastStyle.compactMessage(notice.message);

    return Material(
      color: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7.5),
        decoration: BoxDecoration(
          color: const Color(0xFF0E1016),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: accent.withValues(alpha: 0.35),
            width: 0.9,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.38),
              blurRadius: 14,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(notice.icon ?? defaultIcon, color: accent, size: 14),
                const SizedBox(width: 7),
                Flexible(
                  child: Text(
                    shortMsg,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFFF3F4F6),
                      fontSize: 12.2,
                      fontWeight: FontWeight.w600,
                      height: 1.2,
                      letterSpacing: -0.1,
                    ),
                  ),
                ),
              ],
            ),
            if (notice.progress != null) ...[
              const SizedBox(height: 5),
              SizedBox(
                width: 120,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: notice.progress!.clamp(0.0, 1.0),
                    minHeight: 2.5,
                    backgroundColor: Colors.white.withValues(alpha: 0.14),
                    valueColor: AlwaysStoppedAnimation<Color>(accent),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Global ScaffoldMessenger override that automatically styles EVERY in-app
/// SnackBar across all screens as a compact, color-coded floating bubble pill
/// (Green = Success, Red = Deleted/Error, Blue = Shared/Info, Amber = Archived/Warning).
class CloudexFloatingMessenger extends ScaffoldMessenger {
  const CloudexFloatingMessenger({
    super.key,
    required super.child,
  });

  @override
  ScaffoldMessengerState createState() => _CloudexFloatingMessengerState();
}

class _CloudexFloatingMessengerState extends ScaffoldMessengerState {
  static String _extractText(Widget widget) {
    if (widget is Text) {
      return widget.data ?? widget.textSpan?.toPlainText() ?? '';
    }
    if (widget is Row) {
      return widget.children.map(_extractText).where((s) => s.isNotEmpty).join(' ');
    }
    if (widget is Expanded) return _extractText(widget.child);
    if (widget is Flexible) return _extractText(widget.child);
    return '';
  }

  static ({Color bg, IconData icon}) _classifyToast(String text, Color? explicitBg) {
    final lower = text.toLowerCase();

    // Red: Delete / Remove / Error / Failed / Revoke / Block
    if (RegExp(r'\b(delet|remov|trash|revok|block|error|fail|could not|unable|denied|invalid|wrong|missing)\w*')
        .hasMatch(lower)) {
      final isDelete = RegExp(r'\b(delet|remov|trash)\w*').hasMatch(lower);
      return (
        bg: const Color(0xFFDC2626),
        icon: isDelete
            ? CupertinoIcons.trash_fill
            : CupertinoIcons.xmark_circle_fill,
      );
    }

    // Blue: Shared / Share / Link / Download / Sync
    if (RegExp(r'\b(shar|link|download|sync|export|checking)\w*').hasMatch(lower)) {
      final isShare = lower.contains('shar');
      return (
        bg: const Color(0xFF2563EB),
        icon: isShare
            ? CupertinoIcons.paperplane_fill
            : CupertinoIcons.cloud_download_fill,
      );
    }

    // Amber: Archived / Locked / Muted / Offline / Paused / Warning
    if (RegExp(r'\b(archiv|lock|mut|paus|offline|warn|pending|unarchiv)\w*')
        .hasMatch(lower)) {
      final isArchive = lower.contains('archiv');
      final isLock = lower.contains('lock');
      return (
        bg: const Color(0xFFD97706),
        icon: isArchive
            ? CupertinoIcons.archivebox_fill
            : (isLock
                ? CupertinoIcons.lock_fill
                : CupertinoIcons.exclamationmark_triangle_fill),
      );
    }

    // Green: Success / Saved / Copied / Uploaded / Moved / Restored / Sent / Created
    if (RegExp(r'\b(sav|copi|upload|mov|restor|renam|creat|add|sent|success|connect|unlock|complet|ready|pin|redeem|install|done|updated)\w*')
        .hasMatch(lower)) {
      return (
        bg: const Color(0xFF16A34A),
        icon: CupertinoIcons.checkmark_circle_fill,
      );
    }

    // Respect explicit custom background if caller passed a vivid color, else sleek Indigo-Blue
    if (explicitBg != null && explicitBg.a > 0.5) {
      return (bg: explicitBg, icon: CupertinoIcons.bell_fill);
    }
    return (bg: const Color(0xFF2563EB), icon: CupertinoIcons.bell_fill);
  }

  @override
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason> showSnackBar(
    SnackBar snackBar, {
    AnimationStyle? snackBarAnimationStyle,
  }) {
    final msgText = _extractText(snackBar.content).trim();
    final style = _classifyToast(msgText, snackBar.backgroundColor);
    final shortText = _CloudexToastStyle.compactMessage(msgText);

    final action = snackBar.action;
    final Widget compactBubble = Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 280),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
          decoration: BoxDecoration(
            color: const Color(0xFF0E1016),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: style.bg.withValues(alpha: 0.42),
              width: 1.0,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.42),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(style.icon, color: style.bg, size: 17),
              const SizedBox(width: 9),
              Flexible(
                child: shortText.isNotEmpty
                    ? Text(
                        shortText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFFF3F4F6),
                          fontSize: 13.8,
                          fontWeight: FontWeight.w600,
                          height: 1.2,
                        ),
                      )
                    : DefaultTextStyle.merge(
                        style: const TextStyle(
                          color: Color(0xFFF3F4F6),
                          fontSize: 13.8,
                          fontWeight: FontWeight.w600,
                        ),
                        child: snackBar.content,
                      ),
              ),
              if (action != null) ...[
                const SizedBox(width: 10),
                GestureDetector(
                  onTap: () {
                    hideCurrentSnackBar();
                    action.onPressed();
                  },
                  child: Text(
                    action.label,
                    style: TextStyle(
                      color: style.bg,
                      fontSize: 13.2,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );

    final floatingBubble = SnackBar(
      key: snackBar.key,
      content: compactBubble,
      backgroundColor: Colors.transparent,
      elevation: 0,
      behavior: SnackBarBehavior.floating,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 18),
      padding: EdgeInsets.zero,
      duration: snackBar.duration,
      dismissDirection: DismissDirection.horizontal,
      onVisible: snackBar.onVisible,
    );

    hideCurrentSnackBar();
    return super.showSnackBar(
      floatingBubble,
      snackBarAnimationStyle: snackBarAnimationStyle,
    );
  }
}

class _CloudexToastStyle {
  /// Shortens verbose notification strings into crisp, scannable 2-3 word notices.
  static String compactMessage(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return '';
    final lower = s.toLowerCase();
    final countMatch = RegExp(r'\b(\d+)\b').firstMatch(s);
    final n = countMatch != null ? int.tryParse(countMatch.group(1)!) : null;
    final itemLabel = n == 1 ? '1 item' : (n != null ? '$n items' : '');

    if (lower.contains('recently deleted') ||
        lower.contains('moved to trash') ||
        lower.contains('moved to bin') ||
        lower.contains('to trash')) {
      return n != null ? '$itemLabel deleted' : 'Deleted';
    }
    if (lower.contains('permanently deleted') ||
        lower.contains('deleted permanently')) {
      return n != null ? '$itemLabel deleted' : 'Deleted';
    }
    if (lower.contains('private vault') || lower.contains('to private')) {
      return n != null ? '$itemLabel to Private' : 'Moved to Private';
    }
    if (lower.contains('restored')) {
      return n != null ? '$itemLabel restored' : 'Restored';
    }
    if (lower.contains('extended') && lower.contains('30')) {
      return 'Extended +30 days';
    }
    if (lower.contains('copied') && lower.contains('clipboard')) return 'Copied';
    if (lower.contains('copied')) {
      return n != null ? '$itemLabel copied' : 'Copied';
    }
    if (lower.startsWith('moved ') || lower.contains(' moved to ')) {
      return n != null ? '$itemLabel moved' : 'Moved';
    }
    if (lower.contains('downloading') && lower.contains('background')) {
      return 'Downloading...';
    }
    if (lower.contains('saved to device')) return 'Saved to device';
    if (lower.contains('saved successfully')) return 'Saved';
    if (lower.contains('queued') || lower.contains('background download queue')) {
      return n != null ? '$n queued' : 'Queued';
    }
    if (lower.contains('webhook url saved')) return 'Webhook saved';
    if (lower.contains('bot api token copied')) return 'Token copied';
    if (lower.contains('coordinates copied')) return 'Location copied';
    if (lower.contains('upload complete')) return 'Uploaded';
    if (lower.contains('uninstalled cleanly')) return 'PC uninstalled';
    if (lower.startsWith('connected to ')) return 'PC connected';
    if (s.length <= 28) return s;
    return '${s.substring(0, 27).trimRight()}…';
  }
}
