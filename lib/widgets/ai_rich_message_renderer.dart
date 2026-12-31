import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import '../services/system_notice_service.dart';
import '../theme/app_tokens.dart';

/// Clean ChatGPT + iOS rich text & real LaTeX mathematics renderer.
///
/// Renders:
/// - Display math (`$$...$$` and `\[...\]`) via `flutter_math_fork`
/// - Inline math (`$...$` and `\(...\)`) via `Math.tex` WidgetSpan
/// - Fenced code blocks (```` ```lang ... ``` ````) with 1-tap copy
/// - Headings (`#`, `##`, `###`), bullet & numbered lists
/// - Inline **bold**, *italic*, and `code` — stripping raw markdown symbols so
///   no stray `**`, `###`, or raw `$` syntax leaks into the chat UI.
class AiRichMessageRenderer extends StatelessWidget {
  final String text;
  final TextStyle baseStyle;
  final AppPalette palette;

  const AiRichMessageRenderer({
    super.key,
    required this.text,
    required this.baseStyle,
    required this.palette,
  });

  @override
  Widget build(BuildContext context) {
    final blocks = _parseBlocks(text);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final codeBg = isDark ? const Color(0xFF161618) : const Color(0xFFF3F4F6);
    final hairline = isDark
        ? Colors.white.withValues(alpha: 0.10)
        : Colors.black.withValues(alpha: 0.08);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (int i = 0; i < blocks.length; i++) ...[
          _buildBlock(blocks[i], codeBg, hairline),
          if (i < blocks.length - 1) const SizedBox(height: 8),
        ],
      ],
    );
  }

  Widget _buildBlock(_MsgBlock block, Color codeBg, Color hairline) {
    switch (block.kind) {
      case _BlockKind.code:
        return Container(
          width: double.infinity,
          decoration: BoxDecoration(
            color: codeBg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: hairline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 7, 8, 5),
                child: Row(
                  children: [
                    Text(
                      (block.lang ?? 'code').isEmpty ? 'code' : block.lang!,
                      style: TextStyle(
                        color: palette.mutedText,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Spacer(),
                    InkWell(
                      borderRadius: BorderRadius.circular(6),
                      onTap: () {
                        Clipboard.setData(ClipboardData(text: block.content));
                        SystemNoticeService.instance.show(
                          'Kod disalin',
                          type: SystemNoticeType.info,
                        );
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(CupertinoIcons.doc_on_doc,
                                size: 12, color: palette.mutedText),
                            const SizedBox(width: 4),
                            Text(
                              'Salin',
                              style: TextStyle(
                                color: palette.mutedText,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Divider(height: 0.5, color: hairline),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                child: SelectableText(
                  block.content,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 13,
                    height: 1.45,
                    color: palette.primaryText,
                  ),
                ),
              ),
            ],
          ),
        );

      case _BlockKind.displayMath:
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: codeBg.withValues(alpha: 0.65),
            borderRadius: BorderRadius.circular(10),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Math.tex(
              block.content,
              mathStyle: MathStyle.display,
              textStyle: baseStyle.copyWith(fontSize: 16.5),
              onErrorFallback: (_) => SelectableText(
                _fallbackReadableMath(block.content),
                style: baseStyle.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
          ),
        );

      case _BlockKind.heading:
        final size = block.level == 1
            ? 19.0
            : (block.level == 2 ? 17.0 : 15.8);
        return Text.rich(
          TextSpan(
            children: _parseInlineSpans(
              block.content,
              baseStyle.copyWith(
                fontSize: size,
                fontWeight: FontWeight.w700,
                height: 1.35,
              ),
              codeBg,
            ),
          ),
        );

      case _BlockKind.bullet:
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1, right: 8, left: 4),
              child: Text(
                block.prefix ?? '•',
                style: baseStyle.copyWith(
                  color: palette.mutedText,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: _parseInlineSpans(block.content, baseStyle, codeBg),
                ),
              ),
            ),
          ],
        );

      case _BlockKind.paragraph:
        return Text.rich(
          TextSpan(
            children: _parseInlineSpans(block.content, baseStyle, codeBg),
          ),
        );
    }
  }

  List<_MsgBlock> _parseBlocks(String raw) {
    final blocks = <_MsgBlock>[];
    final normalized = raw.replaceAll('\r\n', '\n').trim();
    if (normalized.isEmpty) return blocks;

    // 1. Split by fenced code blocks ```...```
    final fenceRe = RegExp(r'```([a-zA-Z0-9_+-]*)\n?([\s\S]*?)```');
    int cursor = 0;
    for (final m in fenceRe.allMatches(normalized)) {
      if (m.start > cursor) {
        _parseNonCodeSegment(normalized.substring(cursor, m.start), blocks);
      }
      blocks.add(_MsgBlock(
        kind: _BlockKind.code,
        lang: (m.group(1) ?? '').trim(),
        content: (m.group(2) ?? '').trimRight(),
      ));
      cursor = m.end;
    }
    if (cursor < normalized.length) {
      _parseNonCodeSegment(normalized.substring(cursor), blocks);
    }
    return blocks;
  }

  void _parseNonCodeSegment(String seg, List<_MsgBlock> out) {
    // Split out display math $$...$$ or \[...\]
    final mathRe = RegExp(r'\$\$([\s\S]+?)\$\$|\\\[([\s\S]+?)\\\]');
    int cursor = 0;
    for (final m in mathRe.allMatches(seg)) {
      if (m.start > cursor) {
        _parseLines(seg.substring(cursor, m.start), out);
      }
      final tex = (m.group(1) ?? m.group(2) ?? '').trim();
      if (tex.isNotEmpty) {
        out.add(_MsgBlock(kind: _BlockKind.displayMath, content: tex));
      }
      cursor = m.end;
    }
    if (cursor < seg.length) {
      _parseLines(seg.substring(cursor), out);
    }
  }

  void _parseLines(String text, List<_MsgBlock> out) {
    final lines = text.split('\n');
    final paraBuf = StringBuffer();

    void flushPara() {
      final p = paraBuf.toString().trim();
      if (p.isNotEmpty) {
        out.add(_MsgBlock(kind: _BlockKind.paragraph, content: p));
      }
      paraBuf.clear();
    }

    for (final rawLine in lines) {
      final line = rawLine.trimRight();
      final trimmed = line.trim();
      if (trimmed.isEmpty) {
        flushPara();
        continue;
      }
      // Skip horizontal rules (--- or ***)
      if (RegExp(r'^([-*_])\1{2,}$').hasMatch(trimmed)) {
        flushPara();
        continue;
      }
      // Heading (#, ##, ###)
      final headM = RegExp(r'^(#{1,3})\s+(.+)$').firstMatch(trimmed);
      if (headM != null) {
        flushPara();
        out.add(_MsgBlock(
          kind: _BlockKind.heading,
          level: headM.group(1)!.length,
          content: headM.group(2)!.trim(),
        ));
        continue;
      }
      // Bullet list (-, *, •)
      final bulletM = RegExp(r'^[-*•]\s+(.+)$').firstMatch(trimmed);
      if (bulletM != null) {
        flushPara();
        out.add(_MsgBlock(
          kind: _BlockKind.bullet,
          prefix: '•',
          content: bulletM.group(1)!.trim(),
        ));
        continue;
      }
      // Numbered list (1. , 2) )
      final numM = RegExp(r'^(\d+[.)])\s+(.+)$').firstMatch(trimmed);
      if (numM != null) {
        flushPara();
        out.add(_MsgBlock(
          kind: _BlockKind.bullet,
          prefix: numM.group(1)!,
          content: numM.group(2)!.trim(),
        ));
        continue;
      }

      if (paraBuf.isNotEmpty) paraBuf.write('\n');
      paraBuf.write(trimmed);
    }
    flushPara();
  }

  List<InlineSpan> _parseInlineSpans(
    String input,
    TextStyle style,
    Color codeBg,
  ) {
    final spans = <InlineSpan>[];
    // Matches: inline math $...$ or \(...\), `code`, **bold**, *italic*
    final tokenRe = RegExp(
      r'(\\\((.+?)\\\)|\$(?!\s)([^$\n]+?)(?<!\s)\$|`([^`\n]+)`|\*\*([^*\n]+)\*\*|\*([^*\n]+)\*)',
    );

    int cursor = 0;
    for (final m in tokenRe.allMatches(input)) {
      if (m.start > cursor) {
        spans.add(TextSpan(
          text: input.substring(cursor, m.start),
          style: style,
        ));
      }
      final texParen = m.group(2);
      final texDollar = m.group(3);
      final inlineCode = m.group(4);
      final boldText = m.group(5);
      final italicText = m.group(6);

      if (texParen != null || texDollar != null) {
        final tex = (texParen ?? texDollar ?? '').trim();
        // Avoid treating currency like "$50" alone as math unless it has math symbols/letters
        final looksLikeMath = texParen != null ||
            RegExp(r'[a-zA-Z\\^_+\-*/=<>()\[\]{}]').hasMatch(tex);
        if (looksLikeMath && tex.isNotEmpty) {
          spans.add(WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Math.tex(
                tex,
                mathStyle: MathStyle.text,
                textStyle: style,
                onErrorFallback: (_) => Text(
                  _fallbackReadableMath(tex),
                  style: style.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ));
        } else {
          spans.add(TextSpan(text: m.group(0), style: style));
        }
      } else if (inlineCode != null) {
        spans.add(WidgetSpan(
          alignment: PlaceholderAlignment.baseline,
          baseline: TextBaseline.alphabetic,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            decoration: BoxDecoration(
              color: codeBg,
              borderRadius: BorderRadius.circular(5),
            ),
            child: Text(
              inlineCode,
              style: style.copyWith(
                fontFamily: 'monospace',
                fontSize: (style.fontSize ?? 15) - 1.5,
              ),
            ),
          ),
        ));
      } else if (boldText != null) {
        spans.add(TextSpan(
          text: boldText,
          style: style.copyWith(fontWeight: FontWeight.w700),
        ));
      } else if (italicText != null) {
        spans.add(TextSpan(
          text: italicText,
          style: style.copyWith(fontStyle: FontStyle.italic),
        ));
      }
      cursor = m.end;
    }

    if (cursor < input.length) {
      spans.add(TextSpan(
        text: input.substring(cursor),
        style: style,
      ));
    }
    return spans;
  }

  static String _fallbackReadableMath(String tex) {
    return tex
        .replaceAll(r'\times', '×')
        .replaceAll(r'\cdot', '·')
        .replaceAll(r'\div', '÷')
        .replaceAll(r'\pm', '±')
        .replaceAll(r'\leq', '≤')
        .replaceAll(r'\geq', '≥')
        .replaceAll(r'\neq', '≠')
        .replaceAll(r'\approx', '≈')
        .replaceAll(r'\pi', 'π')
        .replaceAll(r'\sqrt', '√')
        .replaceAll(r'\infty', '∞');
  }
}

enum _BlockKind { paragraph, heading, bullet, code, displayMath }

class _MsgBlock {
  final _BlockKind kind;
  final String content;
  final String? lang;
  final String? prefix;
  final int level;

  const _MsgBlock({
    required this.kind,
    required this.content,
    this.lang,
    this.prefix,
    this.level = 1,
  });
}
