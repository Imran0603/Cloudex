import 'package:flutter/material.dart';
import '../services/typography_service.dart';
import '../theme/learn_design_system.dart';
import 'math_expression_renderer.dart';

/// Renders study notes, cheatsheets, and explanations with clean support for:
/// - Markdown bold (**text**), italic (*text* / _text_), inline code (`code`)
/// - Inline LaTeX math ($1s^2 2s^2$, $Z=5$, $\alpha$, $\times$, etc.)
/// - Display LaTeX math blocks ($$...$$ or \[...\])
/// - Bullet lines (- item / • item)
class FormattedStudyText extends StatelessWidget {
  final String text;
  final TextStyle baseStyle;
  final LearnColors colors;
  final TextAlign textAlign;

  const FormattedStudyText({
    super.key,
    required this.text,
    required this.baseStyle,
    required this.colors,
    this.textAlign = TextAlign.start,
  });

  static final RegExp _displayMathRegex = RegExp(
    r'(\$\$[\s\S]+?\$\$|\\\[[\s\S]+?\\\])',
  );

  static final RegExp _inlineTokenRegex = RegExp(
    r'(\*\*[^*]+\*\*|``[\s\S]+?``|`[^`\n]+`|\$[^$\n]+\$|\*(?!\s)[^*\n]+(?<!\s)\*)',
  );

  static const Map<String, String> _superscriptMap = {
    '0': '⁰',
    '1': '¹',
    '2': '²',
    '3': '³',
    '4': '⁴',
    '5': '⁵',
    '6': '⁶',
    '7': '⁷',
    '8': '⁸',
    '9': '⁹',
    '+': '⁺',
    '-': '⁻',
    '=': '⁼',
    '(': '⁽',
    ')': '⁾',
    'n': 'ⁿ',
    'i': 'ⁱ',
  };

  static const Map<String, String> _subscriptMap = {
    '0': '₀',
    '1': '₁',
    '2': '₂',
    '3': '₃',
    '4': '₄',
    '5': '₅',
    '6': '₆',
    '7': '₇',
    '8': '₈',
    '9': '₉',
    '+': '₊',
    '-': '₋',
    '=': '₌',
    '(': '₍',
    ')': '₎',
  };

  static String _toSuperscript(String s) {
    final buf = StringBuffer();
    for (final ch in s.split('')) {
      buf.write(_superscriptMap[ch] ?? ch);
    }
    return buf.toString();
  }

  static String _toSubscript(String s) {
    final buf = StringBuffer();
    for (final ch in s.split('')) {
      buf.write(_subscriptMap[ch] ?? ch);
    }
    return buf.toString();
  }

  /// Formats inline LaTeX such as `$1s^2 2s^2 2p^1$` or `$Z=5$` into crisp Unicode.
  static String formatInlineMath(String raw) {
    var s = MathExpressionRenderer.normalizeMathSymbols(raw);
    s = s.replaceAll(r'\,', ' ').replaceAll(r'\;', ' ').replaceAll(r'\!', '');
    s = s.replaceAllMapped(
      RegExp(
        r'\\(ln|log|sin|cos|tan|sec|csc|cot|arcsin|arccos|arctan|sinh|cosh|tanh|exp|lim|max|min|det|gcd)\b',
      ),
      (m) => m.group(1) ?? '',
    );
    s = s.replaceAllMapped(
      RegExp(r'\\text\{([^}]*)\}'),
      (m) => m.group(1) ?? '',
    );
    s = s.replaceAllMapped(
      RegExp(r'\\mathrm\{([^}]*)\}'),
      (m) => m.group(1) ?? '',
    );
    s = s.replaceAllMapped(
      RegExp(r'\\frac\{([^}]+)\}\{([^}]+)\}'),
      (m) => '(${m.group(1)})/(${m.group(2)})',
    );
    s = s.replaceAllMapped(
      RegExp(r'\^\{([^}]+)\}'),
      (m) => _toSuperscript(m.group(1)!),
    );
    s = s.replaceAllMapped(
      RegExp(r'\^([0-9+\-=()ni])'),
      (m) => _toSuperscript(m.group(1)!),
    );
    s = s.replaceAllMapped(
      RegExp(r'_\{([^}]+)\}'),
      (m) => _toSubscript(m.group(1)!),
    );
    s = s.replaceAllMapped(
      RegExp(r'_([0-9+\-=()])'),
      (m) => _toSubscript(m.group(1)!),
    );
    return s.trim();
  }

  static final RegExp _mathGlyphRegex = RegExp(
    r'(\([^)\n]{1,40}[+\-−×÷=√°^²³∑∫][^)\n]{0,40}\)(?:\s*[/×÷+\-−=]\s*(?:√\d+|[A-Za-z0-9]+))?'
    r'|\b[A-Za-z][A-Za-z0-9]{0,3}\s*=\s*[-+]?(?:[A-Za-z0-9.²³⁰¹⁴⁵⁶⁷⁸⁹₀₁₂₃₄₅₆₇₈₉]+)(?:\s*[+\-−×÷*/]\s*[A-Za-z0-9.²³⁰¹⁴⁵⁶⁷⁸⁹₀₁₂₃₄₅₆₇₈₉]+)+'
    r'|[A-Za-z0-9]+(?:/[A-Za-z0-9]+)?[⁰¹²³⁴⁵⁶⁷⁸⁹⁺⁻ⁿ₀₁₂₃₄₅₆₇₈₉]+(?:[A-Za-z0-9⁰¹²³⁴⁵⁶⁷⁸⁹⁺⁻ⁿ₀₁₂₃₄₅₆₇₈₉]*)?'
    r'|√\(?[A-Za-z0-9.+\-−×÷\s]{1,20}\)?'
    r'|[∑∫∂√±∓×÷≤≥≠≈∝∞⇌∠αβγδεζηθλμπρστυφωΔΣΦΩµ]+)',
  );

  /// Public helper to render any quiz question, option, or explanation with
  /// automatic math serif font for equations, formulas, and science symbols.
  static TextSpan buildMathAwareSpan(
    String text, {
    required TextStyle baseStyle,
  }) {
    final safeBase = TypographyService.withMultilingualFallback(
      baseStyle,
      sampleText: text,
    );
    if (!_mathGlyphRegex.hasMatch(text)) {
      return TextSpan(text: text, style: safeBase);
    }
    final mathStyle = safeBase.copyWith(
      fontFamily: FontRegistry.mathematical.fontFamily,
      fontFamilyFallback: FontRegistry.mathematical.fallbackFamilies,
      fontWeight: (safeBase.fontWeight?.index ?? 4) >= 6
          ? FontWeight.w700
          : FontWeight.w600,
    );
    final out = <InlineSpan>[];
    int c = 0;
    for (final m in _mathGlyphRegex.allMatches(text)) {
      if (m.start > c) {
        out.add(TextSpan(text: text.substring(c, m.start), style: safeBase));
      }
      out.add(TextSpan(text: m.group(0), style: mathStyle));
      c = m.end;
    }
    if (c < text.length) {
      out.add(TextSpan(text: text.substring(c), style: safeBase));
    }
    return TextSpan(children: out);
  }

  static final RegExp _structuralLatexRegex = RegExp(
    r'(\\frac|\\dfrac|\\tfrac|\\sqrt|\\int|\\oint|\\sum|\\prod|\\begin\{|\\lim|\\ln\b|\\log\b|\\sin\b|\\cos\b|\\tan\b|\\sec\b|\\csc\b|\\cot\b|\\arcsin\b|\\arccos\b|\\arctan\b|\\sinh\b|\\cosh\b|\\tanh\b|\\exp\b|\\vec|\\over|\\matrix|\\binom|\\overline|\\underline|\\bar\b|\\hat\b|\\dot\b|\\ddot\b|\\tilde\b|\\partial|\\infty|\\left\b|\\right\b|\^\{(?![ni]\})[^}]*[A-Za-z][^}]*\}|_\{[^}]*[A-Za-z][^}]*\})',
  );

  static final RegExp _mathOrCodeSpanRegex = RegExp(
    r'(```[\s\S]*?```|\$\$[\s\S]+?\$\$|\\\[[\s\S]+?\\\]|\\\([^\n]+?\\\)|\$[^$\n]+\$)',
  );

  /// Prettifies ASCII arrow/operator shorthands in prose without corrupting
  /// LaTeX commands inside `$...$` / `$$...$$` / `\[...\]` or fenced code blocks.
  static String prettifyOutsideMath(String raw) {
    if (raw.isEmpty) return raw;
    final out = StringBuffer();
    int cursor = 0;
    for (final m in _mathOrCodeSpanRegex.allMatches(raw)) {
      if (m.start > cursor) {
        out.write(_prettifyPlainChunk(raw.substring(cursor, m.start)));
      }
      out.write(m.group(0));
      cursor = m.end;
    }
    if (cursor < raw.length) {
      out.write(_prettifyPlainChunk(raw.substring(cursor)));
    }
    return out.toString();
  }

  static String _prettifyPlainChunk(String s) {
    return s
        .replaceAll('<->', '↔')
        .replaceAll('->', '→')
        .replaceAll('<-', '←')
        .replaceAll('=>', '⇒')
        .replaceAll('<=', '≤')
        .replaceAll('>=', '≥')
        .replaceAll('!=', '≠')
        .replaceAll('+/-', '±')
        .replaceAll('~=', '≈')
        .replaceAll('sqrt(', '√(');
  }

  /// Renders a dedicated equation block (either `$$...$$` / `$...$` mixed
  /// formula + explanation, conceptual `→` flow steps, or plain formula lines)
  /// using genuine KaTeX mathematical typesetting instead of plain monospace.
  static Widget buildEquationBlockContent({
    required String rawContent,
    required LearnColors colors,
    required TextStyle readingStyle,
    double equationFontSize = 18,
  }) {
    final content = rawContent.trim();
    if (content.isEmpty) return const SizedBox.shrink();

    if (content.contains(r'$') ||
        content.contains(r'\[') ||
        content.contains(r'\(')) {
      return FormattedStudyText(
        text: content,
        baseStyle: readingStyle,
        colors: colors,
        textAlign: TextAlign.center,
      );
    }

    final pretty = prettifyOutsideMath(content);
    if (pretty.contains('→') && !pretty.contains('=')) {
      final flowParts = pretty
          .split('→')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      if (flowParts.length >= 2) {
        return Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            for (int i = 0; i < flowParts.length; i++) ...[
              Text(
                flowParts[i],
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: equationFontSize * 0.88,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (i + 1 < flowParts.length)
                Icon(
                  Icons.arrow_forward_rounded,
                  size: 14,
                  color: colors.primary,
                ),
            ],
          ],
        );
      }
    }

    final lines = content
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    final isFormulaLine = RegExp(
      r'(=|\\frac|\\sqrt|\\int|\\sum|\\vec|\\begin\{|×|÷|∫|∑|√)',
    );
    if (lines.length <= 1) {
      return MathExpressionRenderer(
        expression: content,
        colors: colors,
        displayMode: true,
        fontSize: equationFontSize,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (int i = 0; i < lines.length; i++) ...[
          if (i > 0) const SizedBox(height: 8),
          if (isFormulaLine.hasMatch(lines[i]) && lines[i].length <= 90)
            MathExpressionRenderer(
              expression: lines[i],
              colors: colors,
              displayMode: true,
              fontSize: equationFontSize,
            )
          else
            FormattedStudyText(
              text: lines[i],
              baseStyle: readingStyle,
              colors: colors,
              textAlign: TextAlign.center,
            ),
        ],
      ],
    );
  }

  /// Cleans leaked HTML tags, `\( ... \)` delimiters, double-escaped LaTeX,
  /// and stray markdown heading hashes produced by third-party AI models.
  static String sanitizeStudyText(String raw) {
    if (raw.isEmpty) return raw;
    var s = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    // Convert HTML line breaks & simple tags into clean markdown/plain text
    s = s
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'</?(?:p|div|span|section|article|ul|ol)\b[^>]*>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<li\b[^>]*>', caseSensitive: false), '\n- ')
        .replaceAll(RegExp(r'</li>', caseSensitive: false), '')
        .replaceAllMapped(
          RegExp(r'<(?:b|strong)>(.*?)</(?:b|strong)>', caseSensitive: false, dotAll: true),
          (m) => '**${m.group(1) ?? ''}**',
        )
        .replaceAllMapped(
          RegExp(r'<(?:i|em)>(.*?)</(?:i|em)>', caseSensitive: false, dotAll: true),
          (m) => '*${m.group(1) ?? ''}*',
        )
        .replaceAllMapped(
          RegExp(r'<code>(.*?)</code>', caseSensitive: false, dotAll: true),
          (m) => '`${m.group(1) ?? ''}`',
        )
        .replaceAll(RegExp(r'</?(?:pre|sup|sub|small|mark|u|font)\b[^>]*>', caseSensitive: false), '')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>');
    // Convert \( ... \) inline LaTeX delimiters to $...$
    s = s.replaceAllMapped(
      RegExp(r'\\\(([^\n]+?)\\\)'),
      (m) => '\$${m.group(1) ?? ''}\$',
    );
    // Unescape double-escaped LaTeX commands (e.g. \\frac -> \frac, \\ln -> \ln)
    s = s.replaceAllMapped(
      RegExp(r'\\\\(frac|dfrac|tfrac|sqrt|int|oint|sum|prod|lim|theta|Theta|alpha|beta|gamma|delta|Delta|epsilon|pi|omega|Omega|mu|sigma|Sigma|lambda|phi|Phi|rho|eta|times|cdot|div|pm|mp|leq|le|geq|ge|neq|ne|approx|propto|infty|rightarrow|Rightarrow|leftrightarrow|to|text|mathrm|left|right|sin|cos|tan|sec|csc|cot|arcsin|arccos|arctan|sinh|cosh|tanh|ln|log|exp|deg|circ|partial)'),
      (m) => '\\${m.group(1)}',
    );
    s = autoWrapBareLatexExpressions(s);
    // Collapse excessive blank lines
    s = s.replaceAll(RegExp(r'\n{3,}'), '\n\n');
    return s;
  }

  static final RegExp _bareLatexExprRe = RegExp(
    r"(?:(?:[A-Za-z](?:'|\^\{\s*\d+\s*\})?\s*\([A-Za-z0-9,\s]+\)|[A-Za-z](?![A-Za-z]))\s*=\s*)?"
    r'(?:[-+]?\s*\d+(?:\.\d+)?\s*)?'
    r'\\(?:frac|dfrac|tfrac|sqrt|int|oint|sum|prod|lim|ln|log|sin|cos|tan|sec|csc|cot|arcsin|arccos|arctan|sinh|cosh|tanh|exp|partial|theta|Theta|alpha|beta|gamma|delta|Delta|pi|omega|Omega|mu|sigma|Sigma|lambda|infty)\b'
    r'(?:\{[^{}\n]*(?:\{[^{}\n]*\}[^{}\n]*)*\}|\([^()\n]*(?:\([^()\n]*\)[^()\n]*)*\)|\[[^\[\]\n]*\]|[\^_](?:\{[^{}\n]+\}|[A-Za-z0-9+-])|\s*[+\-*/=<>]\s*(?:\\[A-Za-z]+\b|\d+(?:\.\d+)?|[A-Za-z](?![A-Za-z]))|[0-9]+|[A-Za-z](?![A-Za-z]))*',
  );

  /// Wraps un-delimited LaTeX math expressions (such as `y=\ln(3x-1)` or
  /// `3\ln(3x-1)`) in `$...$` while leaving existing `$...$`, `$$...$$`, and
  /// fenced/inline code untouched.
  static String autoWrapBareLatexExpressions(String raw) {
    if (!raw.contains(r'\')) return raw;
    final protectedSpan = RegExp(
      r'(```[\s\S]*?```|`[^`\n]+`|\$\$[\s\S]+?\$\$|\\\[[\s\S]+?\\\]|\\\([^\n]+?\\\)|\$[^$\n]+\$)',
    );
    final out = StringBuffer();
    int cursor = 0;

    String wrapPlainSegment(String chunk) {
      if (!chunk.contains(r'\')) return chunk;
      return chunk.replaceAllMapped(_bareLatexExprRe, (m) {
        var expr = m.group(0) ?? '';
        String trailing = '';
        while (expr.isNotEmpty &&
            (expr.endsWith('.') || expr.endsWith(',') || expr.endsWith(';'))) {
          trailing = '${expr[expr.length - 1]}$trailing';
          expr = expr.substring(0, expr.length - 1);
        }
        if (expr.trim().isEmpty) return m.group(0) ?? '';
        return '\$${expr.trim()}\$$trailing';
      });
    }

    for (final m in protectedSpan.allMatches(raw)) {
      if (m.start > cursor) {
        out.write(wrapPlainSegment(raw.substring(cursor, m.start)));
      }
      out.write(m.group(0));
      cursor = m.end;
    }
    if (cursor < raw.length) {
      out.write(wrapPlainSegment(raw.substring(cursor)));
    }
    return out.toString();
  }

  List<InlineSpan> _styledProseSpans(String text, TextStyle style) {
    final normalized = text
        .replaceAll(' <-> ', ' ↔ ')
        .replaceAll(' -> ', ' → ')
        .replaceAll(' <- ', ' ← ')
        .replaceAll(' >= ', ' ≥ ')
        .replaceAll(' <= ', ' ≤ ')
        .replaceAll(' != ', ' ≠ ');
    if (!_mathGlyphRegex.hasMatch(normalized)) {
      return [TextSpan(text: normalized, style: style)];
    }
    final mathStyle = style.copyWith(
      fontFamily: FontRegistry.mathematical.fontFamily,
      fontFamilyFallback: FontRegistry.mathematical.fallbackFamilies,
      fontWeight: (style.fontWeight?.index ?? 4) >= 6
          ? FontWeight.w700
          : FontWeight.w600,
    );
    final out = <InlineSpan>[];
    int c = 0;
    for (final m in _mathGlyphRegex.allMatches(normalized)) {
      if (m.start > c) {
        out.add(TextSpan(text: normalized.substring(c, m.start), style: style));
      }
      final rawToken = m.group(0)!;
      // Render inline math glyphs with lightweight math-serif TextSpan instead of
      // spawning dozens of heavy KaTeX WidgetSpans per paragraph (eliminates lag).
      final looksLikeProseParen = rawToken.startsWith('(') &&
          rawToken.endsWith(')') &&
          (rawToken.contains(',') ||
              RegExp(r'[A-Za-z]{4,}\s+[A-Za-z]{3,}').hasMatch(rawToken));
      out.add(TextSpan(
        text: rawToken,
        style: looksLikeProseParen ? style : mathStyle,
      ));
      c = m.end;
    }
    if (c < normalized.length) {
      out.add(TextSpan(text: normalized.substring(c), style: style));
    }
    return out;
  }

  List<InlineSpan> _buildInlineSpans(String line, TextStyle effectiveBase) {
    final spans = <InlineSpan>[];
    int cursor = 0;

    for (final match in _inlineTokenRegex.allMatches(line)) {
      if (match.start > cursor) {
        spans.addAll(
          _styledProseSpans(
              line.substring(cursor, match.start), effectiveBase),
        );
      }
      final token = match.group(0)!;
      if (token.startsWith('**') && token.endsWith('**') && token.length >= 4) {
        spans.addAll(
          _styledProseSpans(
            token.substring(2, token.length - 2),
            effectiveBase.copyWith(fontWeight: FontWeight.w700),
          ),
        );
      } else if ((token.startsWith('``') && token.endsWith('``') && token.length >= 4) ||
          (token.startsWith('`') && token.endsWith('`') && token.length >= 2)) {
        final isDouble = token.startsWith('``') && token.endsWith('``') && token.length >= 4;
        final inner = isDouble
            ? token.substring(2, token.length - 2).trim()
            : token.substring(1, token.length - 1);
        spans.add(TextSpan(
          text: ' $inner ',
          style: effectiveBase.copyWith(
            fontFamily: 'monospace',
            fontFamilyFallback: const [
              'monospace',
              ...FontRegistry.globalMultilingualFallbacks,
            ],
            fontSize: (effectiveBase.fontSize ?? 15) * 0.92,
            backgroundColor: colors.surfaceSecondary,
            color: colors.accent,
          ),
        ));
      } else if (token.startsWith(r'$') && token.endsWith(r'$') && token.length >= 2) {
        final innerMath = token.substring(1, token.length - 1).trim();
        if (_structuralLatexRegex.hasMatch(innerMath)) {
          spans.add(WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 1.5),
              child: MathExpressionRenderer(
                expression: token,
                colors: colors,
                displayMode: false,
                fontSize: (effectiveBase.fontSize ?? 15) * 1.04,
                textColor: effectiveBase.color ?? colors.textPrimary,
              ),
            ),
          ));
        } else {
          final pretty = formatInlineMath(token);
          spans.add(TextSpan(
            text: pretty,
            style: effectiveBase.copyWith(
              fontFamily: FontRegistry.mathematical.fontFamily,
              fontFamilyFallback: FontRegistry.mathematical.fallbackFamilies,
              fontWeight: (effectiveBase.fontWeight?.index ?? 4) >= 6
                  ? FontWeight.w700
                  : FontWeight.w600,
            ),
          ));
        }
      } else if (token.startsWith('*') && token.endsWith('*') && token.length >= 2) {
        spans.addAll(
          _styledProseSpans(
            token.substring(1, token.length - 1),
            effectiveBase.copyWith(fontStyle: FontStyle.italic),
          ),
        );
      } else {
        spans.addAll(_styledProseSpans(token, effectiveBase));
      }
      cursor = match.end;
    }

    if (cursor < line.length) {
      spans.addAll(_styledProseSpans(line.substring(cursor), effectiveBase));
    }
    return spans;
  }

  @override
  Widget build(BuildContext context) {
    final normalized = sanitizeStudyText(text).trim();
    if (normalized.isEmpty) return const SizedBox.shrink();

    final effectiveBase = TypographyService.withMultilingualFallback(
      baseStyle,
      sampleText: normalized,
    );

    final segments = <Widget>[];
    int cursor = 0;

    void addProseSegment(String prose) {
      final lines = prose.split('\n');
      for (int i = 0; i < lines.length; i++) {
        final rawLine = lines[i];
        final trimmed = rawLine.trimRight().replaceFirst(RegExp(r'^\s*#{1,6}\s+'), '');
        if (trimmed.isEmpty) {
          if (i > 0 && i + 1 < lines.length) {
            segments.add(const SizedBox(height: 6));
          }
          continue;
        }
        final bulletMatch = RegExp(r'^\s*(?:•|-|\*)\s+(.+)$').firstMatch(trimmed);
        if (bulletMatch != null) {
          final body = bulletMatch.group(1)!;
          final lineDir = TypographyService.detectTextDirection(body);
          segments.add(
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                textDirection: lineDir,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 8, right: 10, left: 2),
                    child: Container(
                      width: 5.5,
                      height: 5.5,
                      decoration: BoxDecoration(
                        color: colors.accent,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text.rich(
                      TextSpan(children: _buildInlineSpans(body, effectiveBase)),
                      textAlign: textAlign,
                      textDirection: lineDir,
                    ),
                  ),
                ],
              ),
            ),
          );
        } else {
          final lineDir = TypographyService.detectTextDirection(trimmed);
          segments.add(
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text.rich(
                TextSpan(children: _buildInlineSpans(trimmed, effectiveBase)),
                textAlign: textAlign,
                textDirection: lineDir,
              ),
            ),
          );
        }
      }
    }

    final blockSource = normalized.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final fencedCodeRe = RegExp(
      r'```(?:([A-Za-z0-9_+#.-]+)[ \t]*(?:\n|[ \t]+)|[ \t]*\n?)([\s\S]*?)```',
    );
    void addSegmentWithMath(String chunk) {
      int mCur = 0;
      for (final match in _displayMathRegex.allMatches(chunk)) {
        if (match.start > mCur) {
          addProseSegment(chunk.substring(mCur, match.start));
        }
        final expr = match.group(0)!;
        segments.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: MathExpressionRenderer(
              expression: expr,
              colors: colors,
              displayMode: true,
              fontSize: (baseStyle.fontSize ?? 15) + 1,
            ),
          ),
        );
        mCur = match.end;
      }
      if (mCur < chunk.length) {
        addProseSegment(chunk.substring(mCur));
      }
    }

    for (final codeMatch in fencedCodeRe.allMatches(blockSource)) {
      if (codeMatch.start > cursor) {
        addSegmentWithMath(blockSource.substring(cursor, codeMatch.start));
      }
      final codeLang = (codeMatch.group(1) ?? '').trim();
      var codeBody = (codeMatch.group(2) ?? '').trimRight();
      if (!codeBody.contains('\n') && codeBody.contains(r'\n')) {
        codeBody = codeBody.replaceAll(r'\r\n', '\n').replaceAll(r'\n', '\n').replaceAll(r'\t', '  ');
      }
      segments.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: TerminalCodeBlock(
            code: codeBody,
            language: codeLang.isEmpty ? null : codeLang,
          ),
        ),
      );
      cursor = codeMatch.end;
    }

    if (cursor < blockSource.length) {
      final tail = blockSource.substring(cursor);
      // Recover gracefully if AI forgot closing ``` at the very end of a block
      final unclosedMatch = RegExp(
        r'```(?:([A-Za-z0-9_+#.-]+)[ \t]*(?:\n|[ \t]+)|[ \t]*\n?)([\s\S]+)$',
      ).firstMatch(tail);
      if (unclosedMatch != null) {
        if (unclosedMatch.start > 0) {
          addSegmentWithMath(tail.substring(0, unclosedMatch.start));
        }
        final codeLang = (unclosedMatch.group(1) ?? '').trim();
        var codeBody = (unclosedMatch.group(2) ?? '').trimRight();
        if (!codeBody.contains('\n') && codeBody.contains(r'\n')) {
          codeBody = codeBody.replaceAll(r'\r\n', '\n').replaceAll(r'\n', '\n').replaceAll(r'\t', '  ');
        }
        segments.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: TerminalCodeBlock(
              code: codeBody,
              language: codeLang.isEmpty ? null : codeLang,
            ),
          ),
        );
      } else {
        addSegmentWithMath(tail);
      }
    }

    if (segments.length == 1) return segments.first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: segments,
    );
  }
}

/// Global Linux/Vim-inspired high-contrast terminal code renderer used across
/// ALL CloudeX eLearning screens (Study Notes, Cheatsheets, Quizzes, CodeLab).
///
/// Palette:
/// - Pitch-black background (`#000000`)
/// - Muted silver right-aligned line numbers (`#8A9199`)
/// - Green types & storage keywords (`#22C55E`)
/// - Amber/Gold control flow & statements (`#D97706`)
/// - Coral red constants, macros, numbers & strings (`#EF4444`)
/// - Crisp off-white identifiers & operators (`#E5E7EB`)
class TerminalCodeBlock extends StatelessWidget {
  final String code;
  final String? language; // 'c' | 'cpp' | 'arduino' | 'python' | 'js' | 'pseudocode' | 'sql'
  final int startLineNumber;
  final int? highlightLine;
  final int? selectedLine;
  final int? correctLine;
  final bool isLocked;
  final ValueChanged<int>? onTapLine;
  final Widget? header;
  final double fontSize;

  const TerminalCodeBlock({
    super.key,
    required this.code,
    this.language,
    this.startLineNumber = 1,
    this.highlightLine,
    this.selectedLine,
    this.correctLine,
    this.isLocked = false,
    this.onTapLine,
    this.header,
    this.fontSize = 13.5,
  });

  static const _codeFontFamily = 'Roboto Mono';
  static const _codeFontFallbacks = [
    'Consolas',
    'DejaVu Sans Mono',
    'Courier New',
    'monospace',
  ];

  static String detectLanguage(String src) {
    if (RegExp(r'(#include|void\s+setup\s*\(|void\s+loop\s*\(|pinMode|digitalWrite|Serial\.)')
        .hasMatch(src)) {
      return 'c';
    }
    if (RegExp(r'(;\s*$|\b(?:int|void|float|double|char|struct|printf|scanf)\b)',
            multiLine: true)
        .hasMatch(src)) {
      return 'c';
    }
    if (RegExp(r'\b(def\s+\w+\s*\(|elif\b|range\s*\(|print\s*\()').hasMatch(src)) {
      return 'python';
    }
    if (RegExp(r'\b(function\s+\w+|console\.log|const\s+\w+\s*=|let\s+\w+\s*=)')
        .hasMatch(src)) {
      return 'js';
    }
    if (RegExp(r'^\s*(START|END|SET|INPUT|OUTPUT|ENDIF|ENDWHILE|ENDFOR)\b',
            multiLine: true)
        .hasMatch(src)) {
      return 'pseudocode';
    }
    return 'c';
  }

  static final RegExp _cTokenRe = RegExp(
    r'(//.*$|/\*[\s\S]*?\*/|"(?:[^"\\]|\\.)*"|'
    r"'(?:[^'\\]|\\.)*'"
    r'|#(?:include|define|ifdef|ifndef|endif|pragma)\b'
    r'|<[A-Za-z0-9_./]+\.h>'
    r'|\b(?:static|const|struct|union|enum|typedef|extern|volatile|register|inline|void|int|float|double|char|bool|boolean|byte|word|long|short|unsigned|signed|size_t|String)\b'
    r'|\b(?:if|else|for|while|do|switch|case|default|break|continue|return|goto|sizeof)\b'
    r'|\b(?:EINVAL|ENOMEM|EBUSY|EIO|ENODEV|NULL|nullptr|EOF|HIGH|LOW|INPUT|OUTPUT|INPUT_PULLUP|LED_BUILTIN|RISING|FALLING|CHANGE|TRUE|FALSE|true|false)\b'
    r'|\b(?:0x[0-9a-fA-F]+|\d+(?:\.\d+)?[fFlLuU]?)\b)',
  );

  static final RegExp _cTypeKw = RegExp(
    r'^(?:static|const|struct|union|enum|typedef|extern|volatile|register|inline|void|int|float|double|char|bool|boolean|byte|word|long|short|unsigned|signed|size_t|String)$',
  );

  static final RegExp _cCtrlKw = RegExp(
    r'^(?:#(?:include|define|ifdef|ifndef|endif|pragma)|if|else|for|while|do|switch|case|default|break|continue|return|goto|sizeof)$',
  );

  static final RegExp _pyTokenRe = RegExp(
    r'(#.*$|"(?:[^"\\]|\\.)*"|'
    r"'(?:[^'\\]|\\.)*'"
    r'|\b(?:def|class|lambda|async)\b'
    r'|\b(?:if|elif|else|for|in|while|return|import|from|as|try|except|finally|with|pass|break|continue|and|or|not|is|yield|await|raise|del|global)\b'
    r'|\b(?:True|False|None)\b'
    r'|\b(?:0x[0-9a-fA-F]+|\d+(?:\.\d+)?)\b)',
  );

  static final RegExp _pyTypeKw = RegExp(r'^(?:def|class|lambda|async)$');
  static final RegExp _pyCtrlKw = RegExp(
    r'^(?:if|elif|else|for|in|while|return|import|from|as|try|except|finally|with|pass|break|continue|and|or|not|is|yield|await|raise|del|global)$',
  );

  static final RegExp _jsTokenRe = RegExp(
    r'(//.*$|/\*[\s\S]*?\*/|"(?:[^"\\]|\\.)*"|'
    r"'(?:[^'\\]|\\.)*'"
    r'|`(?:[^`\\]|\\.)*`'
    r'|\b(?:const|let|var|function|class|async|new|typeof)\b'
    r'|\b(?:if|else|for|while|do|switch|case|default|break|continue|return|import|export|from|try|catch|finally|throw|await|of|in)\b'
    r'|\b(?:true|false|null|undefined|NaN)\b'
    r'|\b(?:0x[0-9a-fA-F]+|\d+(?:\.\d+)?)\b)',
  );

  static final RegExp _jsTypeKw =
      RegExp(r'^(?:const|let|var|function|class|async|new|typeof)$');
  static final RegExp _jsCtrlKw = RegExp(
    r'^(?:if|else|for|while|do|switch|case|default|break|continue|return|import|export|from|try|catch|finally|throw|await|of|in)$',
  );

  static final RegExp _pseudoTokenRe = RegExp(
    r'(//.*$|"(?:[^"\\]|\\.)*"|'
    r"'(?:[^'\\]|\\.)*'"
    r'|\b(?:START|END|BEGIN|STOP|SET|INPUT|OUTPUT|IF|THEN|ELSE|ENDIF|WHILE|DO|ENDWHILE|FOR|TO|STEP|ENDFOR|REPEAT|UNTIL|CALL|RETURN|AND|OR|NOT)\b'
    r'|\b(?:TRUE|FALSE)\b'
    r'|\b\d+(?:\.\d+)?\b)',
  );

  static final RegExp _pseudoCtrlKw = RegExp(
    r'^(?:START|END|BEGIN|STOP|SET|INPUT|OUTPUT|IF|THEN|ELSE|ENDIF|WHILE|DO|ENDWHILE|FOR|TO|STEP|ENDFOR|REPEAT|UNTIL|CALL|RETURN|AND|OR|NOT)$',
  );

  static List<TextSpan> highlightLineSpans(String line, {String? language}) {
    final lang = (language ?? '').trim().toLowerCase();
    final RegExp tokenRe;
    final RegExp? typeKw;
    final RegExp ctrlKw;
    final bool hashIsComment;

    if (lang == 'python' || lang == 'py') {
      tokenRe = _pyTokenRe;
      typeKw = _pyTypeKw;
      ctrlKw = _pyCtrlKw;
      hashIsComment = true;
    } else if (lang == 'js' || lang == 'javascript') {
      tokenRe = _jsTokenRe;
      typeKw = _jsTypeKw;
      ctrlKw = _jsCtrlKw;
      hashIsComment = false;
    } else if (lang == 'pseudocode' || lang == 'pseudo') {
      tokenRe = _pseudoTokenRe;
      typeKw = null;
      ctrlKw = _pseudoCtrlKw;
      hashIsComment = false;
    } else {
      tokenRe = _cTokenRe;
      typeKw = _cTypeKw;
      ctrlKw = _cCtrlKw;
      hashIsComment = false;
    }

    final spans = <TextSpan>[];
    int cur = 0;
    for (final m in tokenRe.allMatches(line)) {
      if (m.start > cur) {
        spans.add(TextSpan(
          text: line.substring(cur, m.start),
          style: const TextStyle(
            color: Color(0xFFCCCCCC),
            fontWeight: FontWeight.w400,
          ),
        ));
      }
      final tok = m.group(0)!;
      Color col = const Color(0xFFCCCCCC);
      FontStyle? fs;
      if (typeKw != null && typeKw.hasMatch(tok)) {
        col = const Color(0xFF00B800); // Exact Linux/Vim ANSI green
      } else if (ctrlKw.hasMatch(tok)) {
        col = const Color(0xFFC27D00); // Exact Linux/Vim ochre-amber
      } else if (tok.startsWith('//') ||
          tok.startsWith('/*') ||
          (hashIsComment && tok.startsWith('#'))) {
        col = const Color(0xFF6A737D);
        fs = FontStyle.italic;
      } else {
        col = const Color(0xFFD84A4A); // Exact Linux/Vim crimson-red
      }
      spans.add(TextSpan(
        text: tok,
        style: TextStyle(
          color: col,
          fontStyle: fs,
          fontWeight: FontWeight.w400,
        ),
      ));
      cur = m.end;
    }
    if (cur < line.length) {
      spans.add(TextSpan(
        text: line.substring(cur),
        style: const TextStyle(
          color: Color(0xFFCCCCCC),
          fontWeight: FontWeight.w400,
        ),
      ));
    }
    return spans;
  }

  static String normalizeCode(String raw) {
    var out = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n').trimRight();
    if (!out.contains('\n') && out.contains(r'\n')) {
      out = out
          .replaceAll(r'\r\n', '\n')
          .replaceAll(r'\n', '\n')
          .replaceAll(r'\t', '  ');
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final normalizedCode = normalizeCode(code);
    final effectiveLang = language ?? detectLanguage(normalizedCode);
    final lines = normalizedCode.split('\n');
    final maxLineNo = startLineNumber + lines.length - 1;
    final gutterWidth =
        maxLineNo >= 100 ? 28.0 : (maxLineNo >= 10 ? 20.0 : 14.0);

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: const Color(0xFF000000),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFF181B20), width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (header != null) header!,
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (int i = 0; i < lines.length; i++)
                  Builder(builder: (_) {
                    final isSel = selectedLine == i;
                    final isHighlight = highlightLine == i;
                    final isCorrectTarget =
                        isLocked && correctLine != null && i == correctLine;
                    final isWrongPick = isLocked &&
                        isSel &&
                        correctLine != null &&
                        i != correctLine;
                    final isRightPick = isLocked &&
                        isSel &&
                        correctLine != null &&
                        i == correctLine;

                    Color rowBg = Colors.transparent;
                    Color barColor = Colors.transparent;
                    String? pillText;
                    Color? pillBg;

                    if (isRightPick) {
                      rowBg = const Color(0xFF27B86A).withValues(alpha: 0.22);
                      barColor = const Color(0xFF27B86A);
                      pillText = '✓';
                      pillBg = const Color(0xFF27B86A);
                    } else if (isWrongPick) {
                      rowBg = const Color(0xFFE24B3C).withValues(alpha: 0.22);
                      barColor = const Color(0xFFE24B3C);
                      pillText = '✕';
                      pillBg = const Color(0xFFE24B3C);
                    } else if (isCorrectTarget) {
                      rowBg = const Color(0xFF27B86A).withValues(alpha: 0.14);
                      barColor = const Color(0xFF27B86A);
                      pillText = 'BUG';
                      pillBg = const Color(0xFF27B86A);
                    } else if (isSel) {
                      rowBg = const Color(0xFF3898EC).withValues(alpha: 0.20);
                      barColor = const Color(0xFF3898EC);
                    } else if (isHighlight) {
                      rowBg = const Color(0xFF3898EC).withValues(alpha: 0.16);
                      barColor = const Color(0xFF3898EC);
                    }

                    final rowWidget = Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: onTapLine != null ? 4.5 : 1.0,
                      ),
                      decoration: BoxDecoration(
                        color: rowBg,
                        border: Border(
                          left: BorderSide(color: barColor, width: 3),
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (highlightLine != null)
                            SizedBox(
                              width: 13,
                              child: isHighlight
                                  ? const Padding(
                                      padding: EdgeInsets.only(top: 1.5),
                                      child: Icon(
                                        Icons.play_arrow_rounded,
                                        size: 13,
                                        color: Color(0xFF3898EC),
                                      ),
                                    )
                                  : const SizedBox.shrink(),
                            ),
                          SizedBox(
                            width: gutterWidth,
                            child: Text(
                              '${startLineNumber + i}',
                              textAlign: TextAlign.right,
                              style: TextStyle(
                                fontFamily: _codeFontFamily,
                                fontFamilyFallback: _codeFontFallbacks,
                                fontSize: fontSize,
                                fontWeight: FontWeight.w400,
                                height: 1.28,
                                color: (isSel || isHighlight || isCorrectTarget)
                                    ? const Color(0xFFFFFFFF)
                                    : const Color(0xFFB3B3B3),
                                fontFeatures: const [
                                  FontFeature.tabularFigures()
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: RichText(
                                text: TextSpan(
                                  style: TextStyle(
                                    fontFamily: _codeFontFamily,
                                    fontFamilyFallback: _codeFontFallbacks,
                                    fontSize: fontSize,
                                    fontWeight: FontWeight.w400,
                                    height: 1.28,
                                    letterSpacing: 0.0,
                                  ),
                                  children: highlightLineSpans(
                                    lines[i],
                                    language: effectiveLang,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          if (pillText != null && pillBg != null) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: pillBg,
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: Text(
                                pillText,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    );

                    if (onTapLine != null && !isLocked) {
                      return InkWell(
                        onTap: () => onTapLine!(i),
                        child: rowWidget,
                      );
                    }
                    return rowWidget;
                  }),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

