import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../services/system_notice_service.dart';
import '../theme/app_tokens.dart';
import 'ai_rich_message_renderer.dart';
import 'liquid_glass.dart';

/// Clean Adaptive Liquid Glass Canvas Editor & Live Preview for long AI drafts,
/// code, documents, and KaTeX notes with 1-tap Copy & File Export.
class AiCanvasSheet extends StatefulWidget {
  final String initialContent;
  final String title;

  const AiCanvasSheet({
    super.key,
    required this.initialContent,
    this.title = 'AI Canvas',
  });

  static Future<void> show(
    BuildContext context, {
    required String content,
    String title = 'AI Canvas',
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => AiCanvasSheet(initialContent: content, title: title),
    );
  }

  @override
  State<AiCanvasSheet> createState() => _AiCanvasSheetState();
}

class _AiCanvasSheetState extends State<AiCanvasSheet> {
  late final TextEditingController _ctrl;
  bool _previewMode = true;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialContent);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _exportFile() async {
    try {
      final dir = await getTemporaryDirectory();
      final ts = DateTime.now().millisecondsSinceEpoch;
      final content = _ctrl.text;
      final isHtml = content.toLowerCase().contains('<html') ||
          content.toLowerCase().contains('<!doctype html');
      final ext = isHtml ? 'html' : 'md';
      final file = File('${dir.path}/cloudex_canvas_$ts.$ext');
      await file.writeAsString(content, flush: true);
      await Share.shareXFiles([XFile(file.path)], text: widget.title);
    } catch (_) {
      SystemNoticeService.instance.show('Gagal eksport Canvas');
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final isDark = palette.isDark;
    final sheetBg = isDark
        ? const Color(0xFF12141A).withValues(alpha: 0.94)
        : const Color(0xFFF7F8FA).withValues(alpha: 0.95);
    final hairline = isDark
        ? Colors.white.withValues(alpha: 0.10)
        : Colors.black.withValues(alpha: 0.08);
    final surface = isDark
        ? Colors.white.withValues(alpha: 0.06)
        : Colors.black.withValues(alpha: 0.04);

    return FractionallySizedBox(
      heightFactor: 0.90,
      child: LiquidGlass(
        blur: 24,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        tintColor: sheetBg,
        padding: EdgeInsets.zero,
        enableJellyFeedback: false,
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: palette.secondaryText.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 14, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.title,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: palette.primaryText,
                        ),
                      ),
                    ),
                    LiquidGlassCircleButton(
                      icon: CupertinoIcons.doc_on_doc,
                      size: 36,
                      iconSize: 16,
                      onTap: () {
                        Clipboard.setData(ClipboardData(text: _ctrl.text));
                        SystemNoticeService.instance.show('Disalin');
                      },
                    ),
                    const SizedBox(width: 8),
                    LiquidGlassCircleButton(
                      icon: CupertinoIcons.share,
                      size: 36,
                      iconSize: 16,
                      onTap: _exportFile,
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: hairline),
                  ),
                  child: Row(
                    children: [
                      _seg('Pratonton', _previewMode, palette, () {
                        setState(() => _previewMode = true);
                      }),
                      _seg('Sunting', !_previewMode, palette, () {
                        setState(() => _previewMode = false);
                      }),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: _previewMode
                    ? SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(18, 4, 18, 28),
                        child: AiRichMessageRenderer(
                          text: _ctrl.text,
                          palette: palette,
                          baseStyle: TextStyle(
                            color: palette.primaryText,
                            fontSize: 15,
                            height: 1.55,
                          ),
                        ),
                      )
                    : Padding(
                        padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: surface,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: hairline),
                          ),
                          child: TextField(
                            controller: _ctrl,
                            maxLines: null,
                            expands: true,
                            textAlignVertical: TextAlignVertical.top,
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 13.5,
                              color: palette.primaryText,
                              height: 1.45,
                            ),
                            decoration: const InputDecoration(
                              border: InputBorder.none,
                            ),
                          ),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _seg(
    String label,
    bool selected,
    AppPalette palette,
    VoidCallback onTap,
  ) {
    final isDark = palette.isDark;
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: selected
                ? (isDark ? Colors.white : Colors.black)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: selected
                  ? (isDark ? Colors.black : Colors.white)
                  : palette.secondaryText,
            ),
          ),
        ),
      ),
    );
  }
}
