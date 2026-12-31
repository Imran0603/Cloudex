import 'package:flutter/cupertino.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import '../services/ai_document_export_service.dart';
import '../services/system_notice_service.dart';
import '../theme/app_tokens.dart';
import 'ai_visual_blocks.dart';

/// Full-featured ChatGPT + iOS rich text, Markdown, & KaTeX/LaTeX renderer.
///
/// Powered by `flutter_math_fork` (Flutter's native KaTeX rendering engine).
/// Supports:
/// - **All KaTeX / LaTeX math formats:** `$$...$$`, `\[...\]`, `$...$`, `\(...\)`,
///   `\begin{equation/align/cases/pmatrix/bmatrix}...`, ` ```math/latex/katex ` blocks,
///   plus chemistry `\ce{H2O}` normalization.
/// - **All Markdown text formats:** Headings (`#`–`####`), **bold**, *italic*,
///   ***bold italic***, ~~strikethrough~~, `inline code`, copyable/downloadable fenced code blocks,
///   exportable Markdown tables (`| a | b |`), blockquotes (`> ...`), bullet & numbered lists,
///   horizontal rules (`---`), and clickable `[label](url)` links.
/// - **Interactive & Visual AI blocks:** ` ```poll `, ` ```chart `/` ```graph `,
///   ` ```flowchart `/` ```mermaid `, ` ```template `, and ` ```file:nama.ext ` with
///   1-tap PNG / PDF / Word (.docx) / Excel (.xlsx) / CSV download.
/// - **Multilingual typography:** Automatic RTL (`TextDirection.rtl`) for Arabic
///   paragraphs, plus full Unicode support for BM, EN, ZH, KO, JA, TH, and AR.
class AiRichMessageRenderer extends StatelessWidget {
  final String text;
  final TextStyle baseStyle;
  final AppPalette palette;
  final void Function(String url)? onOpenUrl;
  final void Function(String voteText)? onSubmitPoll;

  const AiRichMessageRenderer({
    super.key,
    required this.text,
    required this.baseStyle,
    required this.palette,
    this.onOpenUrl,
    this.onSubmitPoll,
  });

  static const MethodChannel _urlChannel =
      MethodChannel('com.bytex.cloudex/audio_player');

  void _handleOpenUrl(String url) {
    if (onOpenUrl != null) {
      onOpenUrl!(url);
      return;
    }
    try {
      _urlChannel.invokeMethod('openExternalUrl', {'url': url});
    } catch (_) {}
  }

  static TextDirection _directionFor(String s) {
    final arMatches = RegExp(r'[\u0600-\u06FF]').allMatches(s).length;
    final latinMatches = RegExp(r'[A-Za-z]').allMatches(s).length;
    return arMatches > latinMatches ? TextDirection.rtl : TextDirection.ltr;
  }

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
                      onTap: () async {
                        final ext = (block.lang ?? 'txt').isEmpty
                            ? 'txt'
                            : block.lang!.replaceAll(RegExp(r'[^a-zA-Z0-9]+'), '');
                        final f = await AiDocumentExportService.instance
                            .exportTextFile(
                          fileName: 'cloudex_snippet.$ext',
                          content: block.content,
                        );
                        SystemNoticeService.instance
                            .show('Disimpan: ${f.fileName}');
                        await AiDocumentExportService.instance
                            .shareExportedFile(f);
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(CupertinoIcons.arrow_down_to_line,
                                size: 12, color: palette.mutedText),
                            const SizedBox(width: 4),
                            Text(
                              'Muat Turun',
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
                    const SizedBox(width: 6),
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

      case _BlockKind.poll:
        return AiInteractivePollCard(
          rawContent: block.content,
          palette: palette,
          onSubmitVote: onSubmitPoll,
        );

      case _BlockKind.chart:
        return AiChartVisualCard(
          rawContent: block.content,
          palette: palette,
        );

      case _BlockKind.flowchart:
        return AiFlowchartVisualCard(
          rawContent: block.content,
          palette: palette,
        );

      case _BlockKind.template:
        return AiTemplateVisualCard(
          rawContent: block.content,
          palette: palette,
        );

      case _BlockKind.downloadableFile:
        return AiDownloadableFileCard(
          fileName: (block.lang != null && block.lang!.isNotEmpty)
              ? block.lang!
              : 'cloudex_file.txt',
          content: block.content,
          palette: palette,
        );

      case _BlockKind.displayMath:
        final normalizedTex = _normalizeKatex(block.content);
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
              normalizedTex,
              mathStyle: MathStyle.display,
              textStyle: baseStyle.copyWith(fontSize: 16.5),
              onErrorFallback: (_) => SelectableText(
                _fallbackReadableMath(block.content),
                style: baseStyle.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
          ),
        );

      case _BlockKind.table:
        final rows = block.tableRows ?? const [];
        if (rows.isEmpty) return const SizedBox.shrink();
        final colCount = rows.fold<int>(
          0,
          (maxC, r) => r.length > maxC ? r.length : maxC,
        );
        String tableAsMd() {
          final buf = StringBuffer();
          for (int r = 0; r < rows.length; r++) {
            buf.writeln('| ${rows[r].join(' | ')} |');
            if (r == 0) {
              buf.writeln('| ${List.filled(colCount, '---').join(' | ')} |');
            }
          }
          return buf.toString();
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: hairline),
                ),
                clipBehavior: Clip.antiAlias,
                child: Table(
                  defaultColumnWidth: const IntrinsicColumnWidth(),
                  border: TableBorder.symmetric(
                    inside: BorderSide(color: hairline, width: 0.6),
                  ),
                  children: [
                    for (int rIdx = 0; rIdx < rows.length; rIdx++)
                      TableRow(
                        decoration:
                            rIdx == 0 ? BoxDecoration(color: codeBg) : null,
                        children: [
                          for (int cIdx = 0; cIdx < colCount; cIdx++)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 8),
                              child: Text.rich(
                                TextSpan(
                                  children: _parseInlineSpans(
                                    cIdx < rows[rIdx].length
                                        ? rows[rIdx][cIdx]
                                        : '',
                                    baseStyle.copyWith(
                                      fontSize: 13.5,
                                      fontWeight: rIdx == 0
                                          ? FontWeight.w700
                                          : FontWeight.normal,
                                    ),
                                    codeBg,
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
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                _tableExportChip('CSV', hairline, () async {
                  final csv = AiDocumentExportService.tableRowsToCsv(rows);
                  final f = await AiDocumentExportService.instance
                      .exportTextFile(fileName: 'jadual_cloudex.csv', content: csv);
                  SystemNoticeService.instance.show('Disimpan: ${f.fileName}');
                  await AiDocumentExportService.instance.shareExportedFile(f);
                }),
                _tableExportChip('Excel (.xlsx)', hairline, () async {
                  final f = await AiDocumentExportService.instance
                      .exportTableToXlsx(title: 'Jadual_CloudeX', rows: rows);
                  SystemNoticeService.instance.show('Disimpan: ${f.fileName}');
                  await AiDocumentExportService.instance.shareExportedFile(f);
                }),
                _tableExportChip('PDF', hairline, () async {
                  final f = await AiDocumentExportService.instance.exportToPdf(
                    title: 'Jadual CloudeX',
                    markdownContent: tableAsMd(),
                  );
                  SystemNoticeService.instance.show('Disimpan: ${f.fileName}');
                  await AiDocumentExportService.instance.shareExportedFile(f);
                }),
                _tableExportChip('Word', hairline, () async {
                  final f = await AiDocumentExportService.instance
                      .exportToWordDocx(
                    title: 'Jadual CloudeX',
                    markdownContent: tableAsMd(),
                  );
                  SystemNoticeService.instance.show('Disimpan: ${f.fileName}');
                  await AiDocumentExportService.instance.shareExportedFile(f);
                }),
              ],
            ),
          ],
        );

      case _BlockKind.blockquote:
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(12, 6, 10, 6),
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(
                color: palette.mutedText.withValues(alpha: 0.45),
                width: 3,
              ),
            ),
          ),
          child: Text.rich(
            TextSpan(
              children: _parseInlineSpans(
                block.content,
                baseStyle.copyWith(
                  color: palette.secondaryText,
                  fontStyle: FontStyle.italic,
                ),
                codeBg,
              ),
            ),
            textDirection: _directionFor(block.content),
          ),
        );

      case _BlockKind.divider:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Divider(height: 1, color: hairline),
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
          textDirection: _directionFor(block.content),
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
                textDirection: _directionFor(block.content),
              ),
            ),
          ],
        );

      case _BlockKind.paragraph:
        return Text.rich(
          TextSpan(
            children: _parseInlineSpans(block.content, baseStyle, codeBg),
          ),
          textDirection: _directionFor(block.content),
        );
    }
  }

  Widget _tableExportChip(String label, Color hairline, VoidCallback onTap) {
    return InkWell(
      borderRadius: BorderRadius.circular(7),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: hairline),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: palette.secondaryText,
          ),
        ),
      ),
    );
  }

  List<_MsgBlock> _parseBlocks(String raw) {
    final blocks = <_MsgBlock>[];
    final normalized = raw.replaceAll('\r\n', '\n').trim();
    if (normalized.isEmpty) return blocks;

    // 1. Split by fenced code blocks ```...``` (supports math/latex, poll, chart/graph, flowchart/mermaid, template, file:name.ext)
    final fenceRe = RegExp(r'```([a-zA-Z0-9_+:.\-/]*)\n?([\s\S]*?)```');
    int cursor = 0;
    for (final m in fenceRe.allMatches(normalized)) {
      if (m.start > cursor) {
        _parseNonCodeSegment(normalized.substring(cursor, m.start), blocks);
      }
      final rawLang = (m.group(1) ?? '').trim();
      final lang = rawLang.toLowerCase();
      final body = (m.group(2) ?? '').trim();
      if (lang == 'math' || lang == 'latex' || lang == 'katex' || lang == 'tex') {
        if (body.isNotEmpty) {
          blocks.add(_MsgBlock(kind: _BlockKind.displayMath, content: body));
        }
      } else if (lang == 'poll' || lang == 'quiz_poll') {
        if (body.isNotEmpty) {
          blocks.add(_MsgBlock(kind: _BlockKind.poll, content: body));
        }
      } else if (lang == 'chart' || lang == 'graph') {
        if (body.isNotEmpty) {
          blocks.add(_MsgBlock(kind: _BlockKind.chart, content: body));
        }
      } else if (lang == 'flowchart' || lang == 'mermaid' || lang == 'diagram') {
        if (body.isNotEmpty) {
          blocks.add(_MsgBlock(kind: _BlockKind.flowchart, content: body));
        }
      } else if (lang == 'template') {
        if (body.isNotEmpty) {
          blocks.add(_MsgBlock(kind: _BlockKind.template, content: body));
        }
      } else if (lang.startsWith('file:')) {
        final fname = rawLang.substring(5).trim();
        if (body.isNotEmpty) {
          blocks.add(_MsgBlock(
            kind: _BlockKind.downloadableFile,
            lang: fname.isEmpty ? 'cloudex_file.txt' : fname,
            content: (m.group(2) ?? '').trimRight(),
          ));
        }
      } else {
        blocks.add(_MsgBlock(
          kind: _BlockKind.code,
          lang: lang,
          content: (m.group(2) ?? '').trimRight(),
        ));
      }
      cursor = m.end;
    }
    if (cursor < normalized.length) {
      _parseNonCodeSegment(normalized.substring(cursor), blocks);
    }
    return blocks;
  }

  void _parseNonCodeSegment(String seg, List<_MsgBlock> out) {
    // Split out display math: $$...$$, \[...\], or standalone \begin{equation|align|gather|cases|pmatrix|bmatrix}...
    final mathRe = RegExp(
      r'\$\$([\s\S]+?)\$\$|\\\[([\s\S]+?)\\\]|(\\begin\{(equation\*?|align\*?|aligned|gather\*?|cases|pmatrix|bmatrix|vmatrix|matrix)\}[\s\S]+?\\end\{\4\})',
    );
    int cursor = 0;
    for (final m in mathRe.allMatches(seg)) {
      if (m.start > cursor) {
        _parseLines(seg.substring(cursor, m.start), out);
      }
      final tex = (m.group(1) ?? m.group(2) ?? m.group(3) ?? '').trim();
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
    final tableBuf = <List<String>>[];

    void flushPara() {
      final p = paraBuf.toString().trim();
      if (p.isNotEmpty) {
        out.add(_MsgBlock(kind: _BlockKind.paragraph, content: p));
      }
      paraBuf.clear();
    }

    void flushTable() {
      if (tableBuf.isNotEmpty) {
        out.add(_MsgBlock(
          kind: _BlockKind.table,
          content: '',
          tableRows: List<List<String>>.from(tableBuf),
        ));
        tableBuf.clear();
      }
    }

    for (final rawLine in lines) {
      final trimmed = rawLine.trim();
      if (trimmed.isEmpty) {
        flushPara();
        flushTable();
        continue;
      }

      // Markdown table row: | col1 | col2 |
      if (trimmed.startsWith('|') && trimmed.endsWith('|') && trimmed.length > 2) {
        flushPara();
        final isSep = RegExp(r'^\|[\s:|\-]+\|$').hasMatch(trimmed);
        if (!isSep) {
          final cells = trimmed
              .substring(1, trimmed.length - 1)
              .split('|')
              .map((c) => c.trim())
              .toList(growable: false);
          tableBuf.add(cells);
        }
        continue;
      } else {
        flushTable();
      }

      // Horizontal rule (--- or ***)
      if (RegExp(r'^([-*_])\1{2,}$').hasMatch(trimmed)) {
        flushPara();
        out.add(const _MsgBlock(kind: _BlockKind.divider, content: ''));
        continue;
      }

      // Blockquote (> ...)
      final quoteM = RegExp(r'^>\s*(.+)$').firstMatch(trimmed);
      if (quoteM != null) {
        flushPara();
        out.add(_MsgBlock(
          kind: _BlockKind.blockquote,
          content: quoteM.group(1)!.trim(),
        ));
        continue;
      }

      // Heading (#, ##, ###, ####)
      final headM = RegExp(r'^(#{1,4})\s+(.+)$').firstMatch(trimmed);
      if (headM != null) {
        flushPara();
        out.add(_MsgBlock(
          kind: _BlockKind.heading,
          level: headM.group(1)!.length.clamp(1, 3),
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
    flushTable();
  }

  List<InlineSpan> _parseInlineSpans(
    String input,
    TextStyle style,
    Color codeBg,
  ) {
    final spans = <InlineSpan>[];
    // Matches:
    // 2: \(...\) inline math
    // 3: $...$ inline math
    // 4: `inline code`
    // 5,6: [label](https://...) clickable markdown link
    // 7: ***bold italic***
    // 8: **bold**
    // 9: ~~strikethrough~~
    // 10: *italic*
    final tokenRe = RegExp(
      r'(\\\((.+?)\\\)|\$(?!\s)([^$\n]+?)(?<!\s)\$|`([^`\n]+)`|\[([^\]\n]+)\]\((https?:\/\/[^\s)]+)\)|\*\*\*([^*\n]+)\*\*\*|\*\*([^*\n]+)\*\*|~~([^~\n]+)~~|\*([^*\n]+)\*)',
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
      final linkLabel = m.group(5);
      final linkUrl = m.group(6);
      final boldItalic = m.group(7);
      final boldText = m.group(8);
      final strikeText = m.group(9);
      final italicText = m.group(10);

      if (texParen != null || texDollar != null) {
        final tex = (texParen ?? texDollar ?? '').trim();
        final looksLikeMath = texParen != null ||
            RegExp(r'[a-zA-Z\\^_+\-*/=<>()\[\]{}]').hasMatch(tex);
        if (looksLikeMath && tex.isNotEmpty) {
          spans.add(WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Math.tex(
                _normalizeKatex(tex),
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
      } else if (linkLabel != null && linkUrl != null) {
        spans.add(TextSpan(
          text: linkLabel,
          style: style.copyWith(
            color: const Color(0xFF0A84FF),
            decoration: TextDecoration.underline,
            decorationColor: const Color(0xFF0A84FF),
          ),
          recognizer: TapGestureRecognizer()
            ..onTap = () => _handleOpenUrl(linkUrl),
        ));
      } else if (boldItalic != null) {
        spans.add(TextSpan(
          text: boldItalic,
          style: style.copyWith(
            fontWeight: FontWeight.w700,
            fontStyle: FontStyle.italic,
          ),
        ));
      } else if (boldText != null) {
        spans.add(TextSpan(
          text: boldText,
          style: style.copyWith(fontWeight: FontWeight.w700),
        ));
      } else if (strikeText != null) {
        spans.add(TextSpan(
          text: strikeText,
          style: style.copyWith(decoration: TextDecoration.lineThrough),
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

  /// Normalizes common KaTeX extensions (`\ce{H2O}`, `\begin{align*}`, etc.)
  /// so `flutter_math_fork` (Flutter's KaTeX engine) renders them flawlessly.
  static String _normalizeKatex(String raw) {
    var tex = raw.trim();
    // Convert mhchem \ce{H2O} -> \mathrm{H_2O}
    tex = tex.replaceAllMapped(RegExp(r'\\ce\{([^}]+)\}'), (m) {
      var chem = m.group(1)!;
      chem = chem.replaceAll('->', r'\rightarrow ');
      chem = chem.replaceAll('<=>', r'\rightleftharpoons ');
      chem = chem.replaceAllMapped(
          RegExp(r'([A-Za-z\)])(\d+)'), (d) => '${d.group(1)}_{${d.group(2)}}');
      return '\\mathrm{$chem}';
    });
    // Map align/align*/equation/equation* -> aligned (fully supported by flutter_math_fork)
    tex = tex
        .replaceAll(r'\begin{align*}', r'\begin{aligned}')
        .replaceAll(r'\end{align*}', r'\end{aligned}')
        .replaceAll(r'\begin{align}', r'\begin{aligned}')
        .replaceAll(r'\end{align}', r'\end{aligned}')
        .replaceAll(r'\begin{equation*}', '')
        .replaceAll(r'\end{equation*}', '')
        .replaceAll(r'\begin{equation}', '')
        .replaceAll(r'\end{equation}', '')
        .replaceAll(r'\begin{gather*}', r'\begin{gathered}')
        .replaceAll(r'\end{gather*}', r'\end{gathered}')
        .replaceAll(r'\begin{gather}', r'\begin{gathered}')
        .replaceAll(r'\end{gather}', r'\end{gathered}');
    return tex.trim();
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
        .replaceAll(r'\infty', '∞')
        .replaceAll(r'\rightarrow', '→');
  }
}

enum _BlockKind {
  paragraph,
  heading,
  bullet,
  code,
  displayMath,
  table,
  blockquote,
  divider,
  poll,
  chart,
  flowchart,
  template,
  downloadableFile,
}

class _MsgBlock {
  final _BlockKind kind;
  final String content;
  final String? lang;
  final String? prefix;
  final int level;
  final List<List<String>>? tableRows;

  const _MsgBlock({
    required this.kind,
    required this.content,
    this.lang,
    this.prefix,
    this.level = 1,
    this.tableRows,
  });
}
