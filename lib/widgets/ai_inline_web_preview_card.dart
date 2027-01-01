import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/ai_web_builder_service.dart';
import '../services/system_notice_service.dart';
import '../theme/app_tokens.dart';

/// Interactive inline preview card rendered directly inside CloudeX AI Chat
/// bubbles whenever the AI generates runnable HTML5, CSS3, Three.js 3D, 2D/3D
/// Canvas games, websites, SVG graphics, or web apps.
///
/// Uses the native Android `com.bytex.cloudex/inline_web_preview` PlatformView
/// so users can play/interact directly inside the chat bubble, toggle to source
/// code, reload, or expand to full screen with 1 tap.
class AiInlineWebPreviewCard extends StatefulWidget {
  final String rawCode;
  final String? lang;
  final AppPalette palette;

  const AiInlineWebPreviewCard({
    super.key,
    required this.rawCode,
    required this.palette,
    this.lang,
  });

  @override
  State<AiInlineWebPreviewCard> createState() => _AiInlineWebPreviewCardState();
}

class _AiInlineWebPreviewCardState extends State<AiInlineWebPreviewCard> {
  bool _showCode = false;
  int _reloadNonce = 0;

  late String _preparedHtml;
  late String _title;

  @override
  void initState() {
    super.initState();
    _rebuildPrepared();
  }

  @override
  void didUpdateWidget(covariant AiInlineWebPreviewCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.rawCode != widget.rawCode || oldWidget.lang != widget.lang) {
      _rebuildPrepared();
    }
  }

  void _rebuildPrepared() {
    _preparedHtml = AiWebBuilderService.prepareRunnableHtml(
      widget.rawCode,
      lang: widget.lang,
    );
    _title = AiWebBuilderService.extractTitleFromHtml(
      _preparedHtml,
      fallback: (widget.lang ?? '').toLowerCase() == 'svg'
          ? 'Visual SVG Langsung'
          : 'Pratonton Langsung',
    );
  }

  bool get _supportsInlineWebView => !kIsWeb && Platform.isAndroid;

  void _openFullscreen() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (ctx) => _FullscreenWebPreviewPage(
          title: _title,
          preparedHtml: _preparedHtml,
          palette: widget.palette,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceBg = isDark ? const Color(0xFF111318) : const Color(0xFFF8FAFC);
    final headerBg = isDark ? const Color(0xFF181B22) : const Color(0xFFEFF2F7);
    final hairline = isDark
        ? Colors.white.withValues(alpha: 0.12)
        : Colors.black.withValues(alpha: 0.08);
    final accent = widget.palette.primaryAccent;

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: surfaceBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
            decoration: BoxDecoration(
              color: headerBg,
              border: Border(bottom: BorderSide(color: hairline)),
            ),
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: const BoxDecoration(
                    color: Color(0xFF22C55E),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    _title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: widget.palette.primaryText,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                _modeChip(
                  label: 'Guna',
                  icon: CupertinoIcons.play_fill,
                  active: !_showCode,
                  accent: accent,
                  onTap: () => setState(() => _showCode = false),
                ),
                const SizedBox(width: 4),
                _modeChip(
                  label: 'Kod',
                  icon: CupertinoIcons.chevron_left_slash_chevron_right,
                  active: _showCode,
                  accent: accent,
                  onTap: () => setState(() => _showCode = true),
                ),
                if (!_showCode && _supportsInlineWebView) ...[
                  const SizedBox(width: 4),
                  _iconBtn(
                    icon: CupertinoIcons.refresh,
                    tooltip: 'Muat Semula',
                    onTap: () => setState(() => _reloadNonce++),
                  ),
                  _iconBtn(
                    icon: CupertinoIcons.fullscreen,
                    tooltip: 'Skrin Penuh',
                    onTap: _openFullscreen,
                  ),
                ],
                if (_showCode) ...[
                  const SizedBox(width: 4),
                  _iconBtn(
                    icon: CupertinoIcons.doc_on_doc,
                    tooltip: 'Salin Kod',
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: widget.rawCode));
                      SystemNoticeService.instance.show(
                        'Kod disalin',
                        type: SystemNoticeType.info,
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
          if (!_showCode && _supportsInlineWebView)
            SizedBox(
              height: 340,
              child: AndroidView(
                key: ValueKey('cx_web_preview_${_preparedHtml.hashCode}_$_reloadNonce'),
                viewType: 'com.bytex.cloudex/inline_web_preview',
                creationParams: <String, dynamic>{'html': _preparedHtml},
                creationParamsCodec: const StandardMessageCodec(),
                gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
                  Factory<OneSequenceGestureRecognizer>(
                    () => EagerGestureRecognizer(),
                  ),
                },
              ),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 320),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(12),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SelectableText(
                    widget.rawCode,
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12,
                      height: 1.45,
                      color: widget.palette.primaryText,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _modeChip({
    required String label,
    required IconData icon,
    required bool active,
    required Color accent,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: active ? accent.withValues(alpha: 0.18) : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: active
                ? accent.withValues(alpha: 0.55)
                : widget.palette.mutedText.withValues(alpha: 0.25),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 11,
              color: active ? accent : widget.palette.mutedText,
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: active ? accent : widget.palette.mutedText,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _iconBtn({
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(5),
          child: Icon(icon, size: 15, color: widget.palette.mutedText),
        ),
      ),
    );
  }
}

class _FullscreenWebPreviewPage extends StatefulWidget {
  final String title;
  final String preparedHtml;
  final AppPalette palette;

  const _FullscreenWebPreviewPage({
    required this.title,
    required this.preparedHtml,
    required this.palette,
  });

  @override
  State<_FullscreenWebPreviewPage> createState() =>
      _FullscreenWebPreviewPageState();
}

class _FullscreenWebPreviewPageState extends State<_FullscreenWebPreviewPage> {
  int _reloadNonce = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0B1020),
      appBar: AppBar(
        backgroundColor: const Color(0xFF111318),
        foregroundColor: Colors.white,
        elevation: 0,
        title: Text(
          widget.title,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            tooltip: 'Muat Semula',
            icon: const Icon(CupertinoIcons.refresh, size: 19),
            onPressed: () => setState(() => _reloadNonce++),
          ),
        ],
      ),
      body: AndroidView(
        key: ValueKey('cx_web_full_${widget.preparedHtml.hashCode}_$_reloadNonce'),
        viewType: 'com.bytex.cloudex/inline_web_preview',
        creationParams: <String, dynamic>{'html': widget.preparedHtml},
        creationParamsCodec: const StandardMessageCodec(),
      ),
    );
  }
}
