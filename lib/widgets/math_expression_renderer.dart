import 'package:flutter/material.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import '../services/typography_service.dart';
import '../theme/learn_design_system.dart';

/// Dedicated Mathematical Typesetting Renderer (BTX v1.3.0).
/// Supports inline & display math, fractions (\frac{a}{b}), roots (\sqrt{x}),
/// integrals (\int_a^b), summations (\sum_{i=1}^n), 2D matrices, vectors,
/// Greek symbols, exponents, subscripts, scientific notation, and SI units.
/// Automatically wraps or scrolls horizontally so long equations never clip.
class MathExpressionRenderer extends StatelessWidget {
  final String expression;
  final LearnColors colors;
  final bool displayMode;
  final double? fontSize;
  final Color? textColor;

  const MathExpressionRenderer({
    super.key,
    required this.expression,
    required this.colors,
    this.displayMode = false,
    this.fontSize,
    this.textColor,
  });

  static final RegExp _mathTrigger = RegExp(
    r'(\\frac|\\dfrac|\\tfrac|\\sqrt|\\int|\\sum|\\lim|\\ln\b|\\log\b|\\sin\b|\\cos\b|\\tan\b|\\sec\b|\\csc\b|\\cot\b|\\exp\b|\\vec|\\begin\{[pb]?matrix\}|\$\$|\\\[|\^|\_\{|×\s*10\^|∫|∑|√)',
  );

  /// Returns true when [text] contains structured math syntax that benefits
  /// from dedicated mathematical typesetting.
  static bool containsMathSyntax(String text) => _mathTrigger.hasMatch(text);

  /// Replaces LaTeX symbol commands with crisp Unicode mathematical glyphs.
  static String normalizeMathSymbols(String input) {
    var s = input.trim();
    if (s.startsWith(r'$$') && s.endsWith(r'$$') && s.length >= 4) {
      s = s.substring(2, s.length - 2).trim();
    } else if (s.startsWith(r'\[') && s.endsWith(r'\]') && s.length >= 4) {
      s = s.substring(2, s.length - 2).trim();
    } else if (s.startsWith(r'$') && s.endsWith(r'$') && s.length >= 2) {
      s = s.substring(1, s.length - 1).trim();
    }

    const replacements = <String, String>{
      r'\alpha': 'α',
      r'\beta': 'β',
      r'\gamma': 'γ',
      r'\delta': 'δ',
      r'\Delta': 'Δ',
      r'\epsilon': 'ε',
      r'\eta': 'η',
      r'\theta': 'θ',
      r'\Theta': 'Θ',
      r'\lambda': 'λ',
      r'\mu': 'µ',
      r'\pi': 'π',
      r'\rho': 'ρ',
      r'\sigma': 'σ',
      r'\Sigma': 'Σ',
      r'\phi': 'φ',
      r'\Phi': 'Φ',
      r'\omega': 'ω',
      r'\Omega': 'Ω',
      r'\times': '×',
      r'\cdot': '·',
      r'\div': '÷',
      r'\pm': '±',
      r'\mp': '∓',
      r'\leq': '≤',
      r'\le': '≤',
      r'\geq': '≥',
      r'\ge': '≥',
      r'\neq': '≠',
      r'\ne': '≠',
      r'\approx': '≈',
      r'\propto': '∝',
      r'\infty': '∞',
      r'\partial': '∂',
      r'\angle': '∠',
      r'\rightleftharpoons': '⇌',
      r'\rightarrow': '→',
      r'\to': '→',
      r'\uparrow': '↑',
      r'\downarrow': '↓',
      r'\degree': '°',
      r'^\circ': '°',
      r'\left(': '(',
      r'\right)': ')',
      r'\left[': '[',
      r'\right]': ']',
    };
    replacements.forEach((k, v) {
      s = s.replaceAll(k, v);
    });
    s = s.replaceAllMapped(
      RegExp(
        r'\\(ln|log|sin|cos|tan|sec|csc|cot|arcsin|arccos|arctan|sinh|cosh|tanh|exp|lim|max|min|det|gcd)\b',
      ),
      (m) => m.group(1) ?? '',
    );
    return s;
  }

  /// Converts outer delimiters and common Unicode math glyphs into clean TeX
  /// for real KaTeX typesetting via [Math.tex].
  static String toTexSource(String input) {
    var s = input.trim();
    if (s.startsWith(r'$$') && s.endsWith(r'$$') && s.length >= 4) {
      s = s.substring(2, s.length - 2).trim();
    } else if (s.startsWith(r'\[') && s.endsWith(r'\]') && s.length >= 4) {
      s = s.substring(2, s.length - 2).trim();
    } else if (s.startsWith(r'$') && s.endsWith(r'$') && s.length >= 2) {
      s = s.substring(1, s.length - 1).trim();
    }
    // Auto-close any unclosed parentheses so mid-typing sqrt( or sin( renders cleanly
    final openP = '('.allMatches(s).length;
    final closeP = ')'.allMatches(s).length;
    if (openP > closeP) {
      s = s + (')' * (openP - closeP));
    }

    // Handle incomplete fractions while typing: "a/" -> \frac{a}{\square}, "/" -> \frac{\square}{\square}
    s = s
        .replaceAllMapped(
          RegExp(r'\(([^()]+)\)\s*/\s*(\\[a-zA-Z]+\{[^}]+\}|[0-9A-Za-z.]+)'),
          (m) => '\\frac{${m[1]}}{${m[2]}}',
        )
        .replaceAllMapped(
          RegExp(r'([0-9A-Za-z.]+)\s*/\s*([0-9A-Za-z.]+)'),
          (m) => '\\frac{${m[1]}}{${m[2]}}',
        )
        .replaceAllMapped(
          RegExp(r'([0-9A-Za-z.]+)\s*/(?=\s*[)\s]|$)'),
          (m) => '\\frac{${m[1]}}{\\square}',
        )
        .replaceAllMapped(
          RegExp(r'(^|[(+\-−×÷=\s])/\s*([0-9A-Za-z.]+)'),
          (m) => '${m[1]}\\frac{\\square}{${m[2]}}',
        )
        .replaceAllMapped(
          RegExp(r'(^|[(+\-−×÷=\s])/(?=[)\s]|$)'),
          (m) => '${m[1]}\\frac{\\square}{\\square}',
        )
        .replaceAllMapped(
          RegExp(r'\bsqrt\(\s*\)'),
          (_) => r'\sqrt{\square}',
        )
        .replaceAllMapped(
          RegExp(r'\bsqrt\(([^()]+)\)'),
          (m) => '\\sqrt{${m[1]}}',
        )
        .replaceAllMapped(RegExp(r'√\(([^)]+)\)'), (m) => '\\sqrt{${m[1]}}')
        .replaceAllMapped(RegExp(r'√([0-9A-Za-z]+)'), (m) => '\\sqrt{${m[1]}}')
        .replaceAllMapped(RegExp(r'\^(?=\s*[)\s]|$)'), (_) => r'^{\square}')
        .replaceAllMapped(RegExp(r'_(?=\s*[)\s]|$)'), (_) => r'_{\square}')
        .replaceAllMapped(RegExp(r'\babs\(\s*\)'), (_) => r'\left|\square\right|')
        .replaceAllMapped(
          RegExp(r'\babs\(([^()]+)\)'),
          (m) => '\\left|${m[1]}\\right|',
        )
        .replaceAllMapped(RegExp(r'(?<!\\)\bsin\('), (_) => r'\sin(')
        .replaceAllMapped(RegExp(r'(?<!\\)\bcos\('), (_) => r'\cos(')
        .replaceAllMapped(RegExp(r'(?<!\\)\btan\('), (_) => r'\tan(')
        .replaceAllMapped(RegExp(r'(?<!\\)\blog\('), (_) => r'\log(')
        .replaceAllMapped(RegExp(r'(?<!\\)\bln\('), (_) => r'\ln(')
        .replaceAll('<->', r'\leftrightarrow ')
        .replaceAll('->', r'\rightarrow ')
        .replaceAll('<-', r'\leftarrow ')
        .replaceAll('>=', r'\geq ')
        .replaceAll('<=', r'\leq ')
        .replaceAll('!=', r'\neq ')
        .replaceAll('−', '-')
        .replaceAll('×', r'\times ')
        .replaceAll('÷', r'\div ')
        .replaceAll('±', r'\pm ')
        .replaceAll('∓', r'\mp ')
        .replaceAll('≤', r'\leq ')
        .replaceAll('≥', r'\geq ')
        .replaceAll('≠', r'\neq ')
        .replaceAll('≈', r'\approx ')
        .replaceAll('∝', r'\propto ')
        .replaceAll('∞', r'\infty ')
        .replaceAll('°', r'^\circ ')
        .replaceAllMapped(
          RegExp(r'[⁰¹²³⁴⁵⁶⁷⁸⁹⁺⁻ⁿ]+'),
          (m) {
            const sup = {
              '⁰': '0', '¹': '1', '²': '2', '³': '3', '⁴': '4',
              '⁵': '5', '⁶': '6', '⁷': '7', '⁸': '8', '⁹': '9',
              '⁺': '+', '⁻': '-', 'ⁿ': 'n',
            };
            final mapped = m[0]!.split('').map((c) => sup[c] ?? c).join();
            return '^{$mapped}';
          },
        )
        .replaceAllMapped(
          RegExp(r'[₀₁₂₃₄₅₆₇₈₉]+'),
          (m) {
            const sub = {
              '₀': '0', '₁': '1', '₂': '2', '₃': '3', '₄': '4',
              '₅': '5', '₆': '6', '₇': '7', '₈': '8', '₉': '9',
            };
            final mapped = m[0]!.split('').map((c) => sub[c] ?? c).join();
            return '_{$mapped}';
          },
        )
        .replaceAll('→', r'\rightarrow ')
        .replaceAll('⇌', r'\rightleftharpoons ')
        .replaceAll('↑', r'\uparrow ')
        .replaceAll('↓', r'\downarrow ')
        .replaceAll('∠', r'\angle ')
        .replaceAll('π', r'\pi ')
        .replaceAll('α', r'\alpha ')
        .replaceAll('β', r'\beta ')
        .replaceAll('γ', r'\gamma ')
        .replaceAll('θ', r'\theta ')
        .replaceAll('λ', r'\lambda ')
        .replaceAll('ω', r'\omega ')
        .replaceAll('Ω', r'\Omega ')
        .replaceAll('Δ', r'\Delta ')
        .replaceAll('Φ', r'\Phi ')
        .replaceAll('ρ', r'\rho ')
        .replaceAll('η', r'\eta ')
        .replaceAll('µ', r'\mu ')
        .replaceAll('μ', r'\mu ')
        .replaceAll('∑', r'\sum ')
        .replaceAll('∫', r'\int ')
        .replaceAll('∂', r'\partial ');
    s = s.trim();
    if (s.startsWith('^{') || s.startsWith('_{')) {
      s = '{}$s';
    }
    return s;
  }

  @override
  Widget build(BuildContext context) {
    final effectiveSize = fontSize ?? (displayMode ? 21 : 16);
    final effectiveColor = textColor ?? colors.textPrimary;
    final baseStyle = TypographyService.styleFor(
      TypographyRole.mathExpression,
      colors,
    ).copyWith(
      fontSize: effectiveSize,
      color: effectiveColor,
    );

    final tex = toTexSource(expression);
    final Widget widgetTree = Math.tex(
      tex,
      mathStyle: displayMode ? MathStyle.display : MathStyle.text,
      textStyle: TextStyle(
        fontSize: effectiveSize,
        color: effectiveColor,
      ),
      onErrorFallback: (_) =>
          _buildExpressionNode(normalizeMathSymbols(expression), baseStyle),
    );

    if (displayMode) {
      final isDark = colors.isDark;
      final bg = isDark ? const Color(0xFF10141B) : const Color(0xFFE6ECF4);
      final bd = isDark ? const Color(0xFF1E2532) : const Color(0xFFCFD8E6);
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: bd, width: 1),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: ConstrainedBox(
                constraints: BoxConstraints(minWidth: constraints.maxWidth),
                child: Center(child: widgetTree),
              ),
            );
          },
        ),
      );
    }

    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: widgetTree,
    );
  }

  Widget _buildExpressionNode(String expr, TextStyle style) {
    // Handle matrix blocks: \begin{bmatrix} a & b \\ c & d \end{bmatrix}
    final matrixMatch = RegExp(
      r'\\begin\{([pb]?matrix)\}([\s\S]*?)\\end\{\1\}',
    ).firstMatch(expr);
    if (matrixMatch != null) {
      final before = expr.substring(0, matrixMatch.start).trim();
      final body = matrixMatch.group(2) ?? '';
      final after = expr.substring(matrixMatch.end).trim();
      final rows = body
          .split(r'\\')
          .map((r) => r
              .split('&')
              .map((c) => c.trim())
              .where((c) => c.isNotEmpty)
              .toList())
          .where((r) => r.isNotEmpty)
          .toList();

      return Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (before.isNotEmpty) ...[
            _buildExpressionNode(before, style),
            const SizedBox(width: 6),
          ],
          _MatrixBracketBox(
            rows: rows,
            style: style,
            borderColor: style.color ?? colors.textPrimary,
            cellBuilder: (cell) => _buildExpressionNode(cell, style),
          ),
          if (after.isNotEmpty) ...[
            const SizedBox(width: 6),
            _buildExpressionNode(after, style),
          ],
        ],
      );
    }

    final tokens = _tokenize(expr);
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      alignment: WrapAlignment.start,
      spacing: 2,
      runSpacing: 6,
      children: [
        for (final tok in tokens) _renderToken(tok, style),
      ],
    );
  }

  Widget _renderToken(_MathToken tok, TextStyle style) {
    switch (tok.kind) {
      case _MathTokenKind.fraction:
        final subStyle = style.copyWith(fontSize: (style.fontSize ?? 16) * 0.84);
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: IntrinsicWidth(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildExpressionNode(tok.primary, subStyle),
                Container(
                  margin: const EdgeInsets.symmetric(vertical: 2),
                  height: 1.4,
                  color: style.color ?? colors.textPrimary,
                ),
                _buildExpressionNode(tok.secondary ?? '', subStyle),
              ],
            ),
          ),
        );

      case _MathTokenKind.sqrt:
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (tok.secondary != null && tok.secondary!.isNotEmpty)
                Transform.translate(
                  offset: const Offset(2, -7),
                  child: Text(
                    tok.secondary!,
                    style: style.copyWith(fontSize: (style.fontSize ?? 16) * 0.62),
                  ),
                ),
              Text('√', style: style.copyWith(fontSize: (style.fontSize ?? 16) * 1.15)),
              Container(
                padding: const EdgeInsets.only(top: 1, left: 2, right: 3),
                decoration: BoxDecoration(
                  border: Border(
                    top: BorderSide(
                      color: style.color ?? colors.textPrimary,
                      width: 1.2,
                    ),
                  ),
                ),
                child: _buildExpressionNode(tok.primary, style),
              ),
            ],
          ),
        );

      case _MathTokenKind.bigOp:
        final limStyle = style.copyWith(fontSize: (style.fontSize ?? 16) * 0.65);
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text(
                tok.primary,
                style: style.copyWith(fontSize: (style.fontSize ?? 16) * 1.35),
              ),
              if ((tok.upper != null && tok.upper!.isNotEmpty) ||
                  (tok.lower != null && tok.lower!.isNotEmpty))
                Padding(
                  padding: const EdgeInsets.only(left: 1, right: 3),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (tok.upper != null && tok.upper!.isNotEmpty)
                        Text(tok.upper!, style: limStyle),
                      if (tok.lower != null && tok.lower!.isNotEmpty)
                        Text(tok.lower!, style: limStyle),
                    ],
                  ),
                ),
            ],
          ),
        );

      case _MathTokenKind.vector:
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '→',
              style: style.copyWith(
                fontSize: (style.fontSize ?? 16) * 0.65,
                height: 0.6,
              ),
            ),
            Text(tok.primary, style: style),
          ],
        );

      case _MathTokenKind.superscript:
        return Transform.translate(
          offset: const Offset(0, -6),
          child: Text(
            tok.primary,
            style: style.copyWith(fontSize: (style.fontSize ?? 16) * 0.72),
          ),
        );

      case _MathTokenKind.subscript:
        return Transform.translate(
          offset: const Offset(0, 4),
          child: Text(
            tok.primary,
            style: style.copyWith(fontSize: (style.fontSize ?? 16) * 0.72),
          ),
        );

      case _MathTokenKind.text:
        return Text(tok.primary, style: style);
    }
  }

  List<_MathToken> _tokenize(String s) {
    final tokens = <_MathToken>[];
    int i = 0;
    final buf = StringBuffer();

    void flushBuf() {
      if (buf.isNotEmpty) {
        tokens.add(_MathToken.text(buf.toString()));
        buf.clear();
      }
    }

    ({String group, int nextIndex}) readBraced(int start) {
      if (start >= s.length) return (group: '', nextIndex: start);
      if (s[start] == '{') {
        int depth = 0;
        for (int j = start; j < s.length; j++) {
          if (s[j] == '{') depth++;
          if (s[j] == '}') depth--;
          if (depth == 0) {
            return (group: s.substring(start + 1, j), nextIndex: j + 1);
          }
        }
        return (group: s.substring(start + 1), nextIndex: s.length);
      }
      // Single token / alphanumeric run
      int end = start + 1;
      while (end < s.length && RegExp(r'[A-Za-z0-9.+-]').hasMatch(s[end])) {
        end++;
      }
      return (group: s.substring(start, end), nextIndex: end);
    }

    while (i < s.length) {
      if (s.startsWith(r'\frac', i)) {
        flushBuf();
        final numRes = readBraced(i + 5);
        final denRes = readBraced(numRes.nextIndex);
        tokens.add(_MathToken.fraction(numRes.group, denRes.group));
        i = denRes.nextIndex;
        continue;
      }
      if (s.startsWith(r'\sqrt', i)) {
        flushBuf();
        int idx = i + 5;
        String? rootN;
        if (idx < s.length && s[idx] == '[') {
          final close = s.indexOf(']', idx);
          if (close > idx) {
            rootN = s.substring(idx + 1, close);
            idx = close + 1;
          }
        }
        final body = readBraced(idx);
        tokens.add(_MathToken.sqrt(body.group, rootN));
        i = body.nextIndex;
        continue;
      }
      if (s.startsWith(r'\vec', i)) {
        flushBuf();
        final body = readBraced(i + 4);
        tokens.add(_MathToken.vector(body.group));
        i = body.nextIndex;
        continue;
      }
      if (s.startsWith(r'\int', i) || s.startsWith(r'\sum', i) || s[i] == '∫' || s[i] == '∑') {
        flushBuf();
        final sym = (s.startsWith(r'\int', i) || s[i] == '∫') ? '∫' : '∑';
        int idx = s.startsWith(r'\') ? i + 4 : i + 1;
        String? lower;
        String? upper;
        for (int pass = 0; pass < 2; pass++) {
          while (idx < s.length && s[idx] == ' ') {
            idx++;
          }
          if (idx < s.length && s[idx] == '_') {
            final res = readBraced(idx + 1);
            lower = res.group;
            idx = res.nextIndex;
          } else if (idx < s.length && s[idx] == '^') {
            final res = readBraced(idx + 1);
            upper = res.group;
            idx = res.nextIndex;
          }
        }
        tokens.add(_MathToken.bigOp(sym, lower: lower, upper: upper));
        i = idx;
        continue;
      }
      if (s[i] == '^' && i + 1 < s.length) {
        flushBuf();
        final res = readBraced(i + 1);
        tokens.add(_MathToken.superscript(res.group));
        i = res.nextIndex;
        continue;
      }
      if (s[i] == '_' && i + 1 < s.length) {
        flushBuf();
        final res = readBraced(i + 1);
        tokens.add(_MathToken.subscript(res.group));
        i = res.nextIndex;
        continue;
      }
      buf.write(s[i]);
      i++;
    }
    flushBuf();
    return tokens;
  }
}

enum _MathTokenKind {
  text,
  fraction,
  sqrt,
  bigOp,
  vector,
  superscript,
  subscript,
}

class _MathToken {
  final _MathTokenKind kind;
  final String primary;
  final String? secondary;
  final String? lower;
  final String? upper;

  const _MathToken.text(this.primary)
      : kind = _MathTokenKind.text,
        secondary = null,
        lower = null,
        upper = null;

  const _MathToken.fraction(this.primary, this.secondary)
      : kind = _MathTokenKind.fraction,
        lower = null,
        upper = null;

  const _MathToken.sqrt(this.primary, this.secondary)
      : kind = _MathTokenKind.sqrt,
        lower = null,
        upper = null;

  const _MathToken.bigOp(this.primary, {this.lower, this.upper})
      : kind = _MathTokenKind.bigOp,
        secondary = null;

  const _MathToken.vector(this.primary)
      : kind = _MathTokenKind.vector,
        secondary = null,
        lower = null,
        upper = null;

  const _MathToken.superscript(this.primary)
      : kind = _MathTokenKind.superscript,
        secondary = null,
        lower = null,
        upper = null;

  const _MathToken.subscript(this.primary)
      : kind = _MathTokenKind.subscript,
        secondary = null,
        lower = null,
        upper = null;
}

class _MatrixBracketBox extends StatelessWidget {
  final List<List<String>> rows;
  final TextStyle style;
  final Color borderColor;
  final Widget Function(String cell) cellBuilder;

  const _MatrixBracketBox({
    required this.rows,
    required this.style,
    required this.borderColor,
    required this.cellBuilder,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        border: Border(
          left: BorderSide(color: borderColor, width: 1.8),
          right: BorderSide(color: borderColor, width: 1.8),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (int r = 0; r < rows.length; r++) ...[
            if (r > 0) const SizedBox(height: 6),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (int c = 0; c < rows[r].length; c++) ...[
                  if (c > 0) const SizedBox(width: 14),
                  cellBuilder(rows[r][c]),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}

