import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import '../models/math_expression_engine.dart';
import '../services/typography_service.dart';
import '../theme/learn_design_system.dart';
import 'math_expression_renderer.dart';

/// Sleek In-App Scientific Math Keyboard (Photomath / Desmos style).
/// - Top row: Numbers 1-9, 0
/// - Front page: Most frequently used KaTeX symbols (fraction, sqrt, x², xⁿ, ops, x, y, π, θ, Ω, °)
/// - f(x) page: Trig, Log, Calculus, Relations, Greek, Chemistry & EE variables
/// - Bottom bar: ABC (system keyboard), f(x) toggle, ‹ › cursor, Backspace, Done.
class InAppMathKeyboard extends StatefulWidget {
  final LearnColors colors;
  final ValueChanged<String> onInsert;
  final VoidCallback onBackspace;
  final ValueChanged<int> onMoveCursor;
  final VoidCallback onSwitchToSystemKeyboard;
  final VoidCallback onDone;

  const InAppMathKeyboard({
    super.key,
    required this.colors,
    required this.onInsert,
    required this.onBackspace,
    required this.onMoveCursor,
    required this.onSwitchToSystemKeyboard,
    required this.onDone,
  });

  static Future<void> show(
    BuildContext context, {
    required LearnColors colors,
    required ValueChanged<String> onInsert,
    required VoidCallback onBackspace,
    required ValueChanged<int> onMoveCursor,
    required VoidCallback onSwitchToSystemKeyboard,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      barrierColor: Colors.transparent,
      backgroundColor: colors.isDark ? const Color(0xFF10141D) : const Color(0xFFE7ECF4),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => SafeArea(
        top: false,
        child: InAppMathKeyboard(
          colors: colors,
          onInsert: onInsert,
          onBackspace: onBackspace,
          onMoveCursor: onMoveCursor,
          onSwitchToSystemKeyboard: () {
            Navigator.of(ctx).pop();
            onSwitchToSystemKeyboard();
          },
          onDone: () => Navigator.of(ctx).pop(),
        ),
      ),
    );
  }

  @override
  State<InAppMathKeyboard> createState() => _InAppMathKeyboardState();
}

class _InAppMathKeyboardState extends State<InAppMathKeyboard> {
  // 0 = Main Math (front), 1 = f(x) Math/Calc, 2 = Science/Physics/Chem, 3 = ABC QWERTY
  int _page = 0;
  bool _caps = false;

  static const _page1Rows = <List<(String tex, String insert)>>[
    [
      (r'\frac{\square}{\square}', '/'),
      (r'\sqrt{\square}', 'sqrt('),
      (r'x^2', '^2'),
      (r'x^{\square}', '^'),
      ('(', '('),
      (')', ')'),
    ],
    [
      ('+', '+'),
      ('-', '−'),
      (r'\times', '×'),
      (r'\div', '÷'),
      ('=', '='),
      ('.', '.'),
    ],
    [
      ('x', 'x'),
      ('y', 'y'),
      (r'\pi', 'π'),
      (r'\theta', 'θ'),
      (r'\Omega', 'Ω'),
      (r'^\circ', '°'),
    ],
  ];

  static const _page2Rows = <List<(String tex, String insert)>>[
    [
      (r'\sin', 'sin('),
      (r'\cos', 'cos('),
      (r'\tan', 'tan('),
      (r'\log', 'log('),
      (r'\ln', 'ln('),
      (r'e^x', 'e^'),
    ],
    [
      (r'\sum', '∑'),
      (r'\int', '∫'),
      (r'\partial', '∂'),
      (r'\pm', '±'),
      (r'\le', '≤'),
      (r'\ge', '≥'),
    ],
    [
      (r'\neq', '≠'),
      (r'\approx', '≈'),
      (r'\propto', '∝'),
      (r'\infty', '∞'),
      (r'|x|', 'abs('),
      (r'n!', '!'),
    ],
  ];

  static const _page3Rows = <List<(String tex, String insert)>>[
    [
      (r'\alpha', 'α'),
      (r'\beta', 'β'),
      (r'\gamma', 'γ'),
      (r'\lambda', 'λ'),
      (r'\omega', 'ω'),
      (r'\Delta', 'Δ'),
    ],
    [
      (r'\Phi', 'Φ'),
      (r'\rho', 'ρ'),
      (r'\eta', 'η'),
      (r'\mu', 'µ'),
      (r'\angle', '∠'),
      (r'\times 10^x', '×10^'),
    ],
    [
      (r'\rightarrow', ' → '),
      (r'\rightleftharpoons', ' ⇌ '),
      (r'\uparrow', '↑'),
      (r'\downarrow', '↓'),
      (r'x_n', '_'),
      (r'^\circ\mathrm{C}', '°C'),
    ],
  ];

  static const _abcRows = <List<String>>[
    ['q', 'w', 'e', 'r', 't', 'y', 'u', 'i', 'o', 'p'],
    ['a', 's', 'd', 'f', 'g', 'h', 'j', 'k', 'l'],
    ['z', 'x', 'c', 'v', 'b', 'n', 'm'],
  ];

  Widget _numChip(LearnColors c, String digit) {
    final isDark = c.isDark;
    return Expanded(
      child: GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          widget.onInsert(digit);
        },
        child: Container(
          height: 38,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E2635) : Colors.white,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: isDark ? const Color(0xFF2E384B) : const Color(0xFFD0D8E5),
            ),
            boxShadow: [
              BoxShadow(
                color: isDark
                    ? const Color(0xFF0A0D14)
                    : const Color(0xFFCBD5E1),
                offset: const Offset(0, 1.8),
                blurRadius: 0,
              ),
            ],
          ),
          child: Text(
            digit,
            style: TextStyle(
              fontFamily: FontRegistry.mathematical.fontFamily,
              fontFamilyFallback: FontRegistry.mathematical.fallbackFamilies,
              fontSize: 16.5,
              fontWeight: FontWeight.w700,
              color: c.textPrimary,
            ),
          ),
        ),
      ),
    );
  }

  Widget _symKey(LearnColors c, String tex, String insert) {
    final isDark = c.isDark;
    return Expanded(
      child: GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          widget.onInsert(insert);
        },
        child: Container(
          height: 42,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 2),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF181F2D) : Colors.white,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isDark ? const Color(0xFF283245) : const Color(0xFFD0D8E5),
            ),
            boxShadow: [
              BoxShadow(
                color: isDark
                    ? const Color(0xFF0A0D14)
                    : const Color(0xFFCBD5E1),
                offset: const Offset(0, 2),
                blurRadius: 0,
              ),
            ],
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Math.tex(
              tex,
              mathStyle: MathStyle.text,
              textStyle: TextStyle(fontSize: 15, color: c.textPrimary),
            ),
          ),
        ),
      ),
    );
  }

  Widget _letterKey(LearnColors c, String ch) {
    final isDark = c.isDark;
    final shown = _caps ? ch.toUpperCase() : ch;
    return Expanded(
      child: GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          widget.onInsert(shown);
        },
        child: Container(
          height: 42,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF181F2D) : Colors.white,
            borderRadius: BorderRadius.circular(9),
            border: Border.all(
              color: isDark ? const Color(0xFF283245) : const Color(0xFFD0D8E5),
            ),
            boxShadow: [
              BoxShadow(
                color: isDark
                    ? const Color(0xFF0A0D14)
                    : const Color(0xFFCBD5E1),
                offset: const Offset(0, 2),
                blurRadius: 0,
              ),
            ],
          ),
          child: Text(
            shown,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: c.textPrimary,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    final isDark = c.isDark;
    final ctrlBg = isDark ? const Color(0xFF232C3D) : const Color(0xFFD6DEE9);
    final symRows = _page == 1
        ? _page2Rows
        : (_page == 2 ? _page3Rows : _page1Rows);

    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF10141D) : const Color(0xFFE7ECF4),
        border: Border(
          top: BorderSide(
            color: isDark ? const Color(0xFF222B3B) : const Color(0xFFCBD5E1),
          ),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Row 1 (TOP): Numbers 1 2 3 4 5 6 7 8 9 0
          Row(
            children: [
              for (int i = 0; i < 10; i++) ...[
                if (i > 0) const SizedBox(width: 4),
                _numChip(c, i == 9 ? '0' : '${i + 1}'),
              ],
            ],
          ),
          const SizedBox(height: 8),

          // Rows 2-4: Either ABC QWERTY or 6-column KaTeX symbol grid
          if (_page == 3) ...[
            for (int r = 0; r < _abcRows.length; r++) ...[
              if (r > 0) const SizedBox(height: 6),
              Row(
                children: [
                  if (r == 2) ...[
                    GestureDetector(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() => _caps = !_caps);
                      },
                      child: Container(
                        width: 42,
                        height: 42,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: _caps ? c.secondaryBlue : ctrlBg,
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Icon(
                          Icons.keyboard_capslock_rounded,
                          size: 19,
                          color: _caps ? Colors.white : c.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 5),
                  ],
                  for (int col = 0; col < _abcRows[r].length; col++) ...[
                    if (col > 0) const SizedBox(width: 4),
                    _letterKey(c, _abcRows[r][col]),
                  ],
                  if (r == 2) ...[
                    const SizedBox(width: 5),
                    GestureDetector(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        widget.onInsert(' ');
                      },
                      child: Container(
                        width: 48,
                        height: 42,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: ctrlBg,
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Icon(
                          Icons.space_bar_rounded,
                          size: 18,
                          color: c.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ] else ...[
            for (int r = 0; r < symRows.length; r++) ...[
              if (r > 0) const SizedBox(height: 6),
              Row(
                children: [
                  for (int col = 0; col < symRows[r].length; col++) ...[
                    if (col > 0) const SizedBox(width: 6),
                    _symKey(c, symRows[r][col].$1, symRows[r][col].$2),
                  ],
                ],
              ),
            ],
          ],
          const SizedBox(height: 8),

          // Row 5 (Bottom Mode & Action Bar): 123 | f(x) | α·Ω | ABC | ‹ | › | ⌫ | Done
          Row(
            children: [
              for (final tab in [
                (0, '123', false),
                (1, 'f(x)', true),
                (2, r'\alpha\Omega', true),
                (3, 'ABC', false),
              ]) ...[
                GestureDetector(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _page = tab.$1);
                  },
                  child: Container(
                    height: 38,
                    padding: const EdgeInsets.symmetric(horizontal: 9),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: _page == tab.$1 ? c.secondaryBlue : ctrlBg,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: tab.$3
                        ? Math.tex(
                            tab.$2,
                            textStyle: TextStyle(
                              fontSize: 12.5,
                              color: _page == tab.$1
                                  ? Colors.white
                                  : c.textPrimary,
                            ),
                          )
                        : Text(
                            tab.$2,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: _page == tab.$1
                                  ? Colors.white
                                  : c.textPrimary,
                            ),
                          ),
                  ),
                ),
                const SizedBox(width: 4),
              ],
              Expanded(
                child: GestureDetector(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    widget.onMoveCursor(-1);
                  },
                  child: Container(
                    height: 38,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: ctrlBg,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Icon(Icons.chevron_left_rounded,
                        size: 19, color: c.textPrimary),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: GestureDetector(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    widget.onMoveCursor(1);
                  },
                  child: Container(
                    height: 38,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: ctrlBg,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Icon(Icons.chevron_right_rounded,
                        size: 19, color: c.textPrimary),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: GestureDetector(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    widget.onBackspace();
                  },
                  child: Container(
                    height: 38,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: ctrlBg,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Icon(Icons.backspace_outlined,
                        size: 17, color: c.textPrimary),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              GestureDetector(
                onTap: widget.onDone,
                child: Container(
                  height: 38,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: c.secondaryBlue,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: const Text(
                    'Done',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Structured Mathematical Equation Editor backed by [InAppMathKeyboard]
/// and live real KaTeX preview via [MathExpressionRenderer].
class MathEquationEditor extends StatefulWidget {
  final String initialValue;
  final bool readOnly;
  final LearnColors colors;
  final String lang;
  final ValueChanged<String> onChanged;
  final String? hintText;
  final bool showNumericEvalPreview;

  const MathEquationEditor({
    super.key,
    this.initialValue = '',
    this.readOnly = false,
    required this.colors,
    this.lang = 'en',
    required this.onChanged,
    this.hintText,
    this.showNumericEvalPreview = true,
  });

  @override
  State<MathEquationEditor> createState() => _MathEquationEditorState();
}

class _MathEquationEditorState extends State<MathEquationEditor> {
  late final TextEditingController _ctrl;
  late final FocusNode _focusNode;
  bool _useSystemKeyboard = false;
  bool _isMathKeyboardOpen = false;
  int _cursorPos = 0;

  static const _fnTokens = [
    'sqrt(',
    'sin(',
    'cos(',
    'tan(',
    'log(',
    'ln(',
    'abs(',
  ];

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialValue);
    _cursorPos = widget.initialValue.length;
    _focusNode = FocusNode();
  }

  @override
  void didUpdateWidget(covariant MathEquationEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialValue != oldWidget.initialValue &&
        widget.initialValue != _ctrl.text) {
      _ctrl.text = widget.initialValue;
      _cursorPos = widget.initialValue.length;
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  int get _effectiveCursor {
    if (_useSystemKeyboard && _ctrl.selection.isValid) {
      return _ctrl.selection.baseOffset.clamp(0, _ctrl.text.length);
    }
    return _cursorPos.clamp(0, _ctrl.text.length);
  }

  void _commitText(String nextText, {int? cursorOffset}) {
    if (widget.readOnly) return;
    final pos = (cursorOffset ?? nextText.length).clamp(0, nextText.length);
    _cursorPos = pos;
    _ctrl.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: pos),
    );
    widget.onChanged(nextText);
    setState(() {});
  }

  void _insertToken(String token) {
    if (widget.readOnly) return;
    final text = _ctrl.text;
    final start = _useSystemKeyboard && _ctrl.selection.isValid
        ? _ctrl.selection.start.clamp(0, text.length)
        : _effectiveCursor;
    final end = _useSystemKeyboard && _ctrl.selection.isValid
        ? _ctrl.selection.end.clamp(0, text.length)
        : _effectiveCursor;

    // Auto-close function templates like sqrt( -> sqrt() with cursor inside ()
    if (_fnTokens.contains(token)) {
      final inserted = '$token)';
      final next = text.replaceRange(start, end, inserted);
      _commitText(next, cursorOffset: start + token.length);
      return;
    }

    final next = text.replaceRange(start, end, token);
    _commitText(next, cursorOffset: start + token.length);
  }

  void _backspace() {
    if (widget.readOnly || _ctrl.text.isEmpty) return;
    final text = _ctrl.text;
    if (_useSystemKeyboard && _ctrl.selection.isValid && !_ctrl.selection.isCollapsed) {
      final next = text.replaceRange(_ctrl.selection.start, _ctrl.selection.end, '');
      _commitText(next, cursorOffset: _ctrl.selection.start);
      return;
    }
    final pos = _effectiveCursor;
    if (pos <= 0) return;

    // Token-aware backspace: delete whole function template (e.g. sqrt(|) or sqrt(|)
    for (final fn in _fnTokens) {
      if (pos >= fn.length && text.substring(pos - fn.length, pos) == fn) {
        final hasClosing = pos < text.length && text[pos] == ')';
        final delEnd = hasClosing ? pos + 1 : pos;
        final next = text.replaceRange(pos - fn.length, delEnd, '');
        _commitText(next, cursorOffset: pos - fn.length);
        return;
      }
    }

    final next = text.replaceRange(pos - 1, pos, '');
    _commitText(next, cursorOffset: pos - 1);
  }

  void _moveCursor(int delta) {
    final nextPos = (_effectiveCursor + delta).clamp(0, _ctrl.text.length);
    _cursorPos = nextPos;
    _ctrl.selection = TextSelection.collapsed(offset: nextPos);
    setState(() {});
  }

  Future<void> _openMathKeyboard() async {
    if (widget.readOnly) return;
    setState(() {
      _useSystemKeyboard = false;
      _isMathKeyboardOpen = true;
      _cursorPos = _cursorPos.clamp(0, _ctrl.text.length);
    });
    await InAppMathKeyboard.show(
      context,
      colors: widget.colors,
      onInsert: _insertToken,
      onBackspace: _backspace,
      onMoveCursor: _moveCursor,
      onSwitchToSystemKeyboard: () {
        setState(() {
          _useSystemKeyboard = true;
          _isMathKeyboardOpen = false;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _focusNode.requestFocus();
        });
      },
    );
    if (mounted) {
      setState(() => _isMathKeyboardOpen = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    final isDark = c.isDark;
    final rawText = _ctrl.text.trim();
    final eval = widget.showNumericEvalPreview && rawText.isNotEmpty
        ? MathExpressionEngine.evaluate(rawText)
        : null;

    final displayBg = isDark ? const Color(0xFF141820) : Colors.white;
    final trayBorder =
        isDark ? const Color(0xFF242C3A) : const Color(0xFFD2DAE6);
    final isActive = _focusNode.hasFocus || _isMathKeyboardOpen;

    return Container(
      decoration: BoxDecoration(
        color: displayBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isActive ? c.secondaryBlue : trayBorder,
          width: isActive ? 1.6 : 1.2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: _useSystemKeyboard
                    ? TextField(
                        controller: _ctrl,
                        focusNode: _focusNode,
                        enabled: !widget.readOnly,
                        showCursor: true,
                        onChanged: (v) {
                          _cursorPos = _ctrl.selection.isValid
                              ? _ctrl.selection.baseOffset
                              : v.length;
                          widget.onChanged(v);
                          setState(() {});
                        },
                        style: TextStyle(
                          fontFamily: FontRegistry.mathematical.fontFamily,
                          fontFamilyFallback:
                              FontRegistry.mathematical.fallbackFamilies,
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                          color: c.textPrimary,
                        ),
                        decoration: InputDecoration(
                          hintText: widget.hintText ?? 'Type math expression...',
                          hintStyle: TextStyle(
                            fontFamily: 'sans-serif',
                            fontSize: 14.5,
                            fontWeight: FontWeight.w500,
                            color: c.textMuted,
                          ),
                          border: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 14,
                          ),
                        ),
                      )
                    : GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: widget.readOnly ? null : _openMathKeyboard,
                        child: Container(
                          constraints: const BoxConstraints(minHeight: 52),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          alignment: Alignment.centerLeft,
                          child: rawText.isEmpty
                              ? Text(
                                  widget.hintText ?? 'Tap to enter math...',
                                  style: TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w500,
                                    color: c.textMuted,
                                  ),
                                )
                              : SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      MathExpressionRenderer(
                                        expression: rawText,
                                        colors: c,
                                        displayMode: false,
                                        fontSize: 18,
                                        textColor: c.textPrimary,
                                      ),
                                      if (_isMathKeyboardOpen)
                                        Container(
                                          width: 2,
                                          height: 20,
                                          margin: const EdgeInsets.only(left: 2),
                                          color: c.secondaryBlue,
                                        ),
                                      if (eval != null &&
                                          eval.isValid &&
                                          eval.numericValue != null) ...[
                                        const SizedBox(width: 10),
                                        Text(
                                          '= ${eval.numericValue!.toStringAsPrecision(5).replaceAll(RegExp(r'\.?0+$'), '')}',
                                          style: TextStyle(
                                            fontFamily: FontRegistry
                                                .mathematical.fontFamily,
                                            fontFamilyFallback: FontRegistry
                                                .mathematical.fallbackFamilies,
                                            fontSize: 15,
                                            fontWeight: FontWeight.w700,
                                            color: c.secondaryBlue,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                        ),
                      ),
              ),
              if (!widget.readOnly && _ctrl.text.isNotEmpty)
                IconButton(
                  tooltip: 'Clear',
                  onPressed: () => _commitText(''),
                  icon: Icon(Icons.close_rounded, size: 18, color: c.textMuted),
                ),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: GestureDetector(
                  onTap: widget.readOnly ? null : _openMathKeyboard,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: c.secondaryBlue,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Math.tex(
                      'f(x)',
                      textStyle: const TextStyle(
                        fontSize: 14,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (_useSystemKeyboard && rawText.isNotEmpty)
            Container(
              padding: const EdgeInsets.fromLTRB(14, 9, 14, 10),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: trayBorder, width: 1)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: MathExpressionRenderer(
                        expression: rawText,
                        colors: c,
                        displayMode: false,
                        fontSize: 17,
                        textColor: c.textPrimary,
                      ),
                    ),
                  ),
                  if (eval != null &&
                      eval.isValid &&
                      eval.numericValue != null) ...[
                    const SizedBox(width: 10),
                    Text(
                      '= ${eval.numericValue!.toStringAsPrecision(5).replaceAll(RegExp(r'\.?0+$'), '')}',
                      style: TextStyle(
                        fontFamily: FontRegistry.mathematical.fontFamily,
                        fontFamilyFallback:
                            FontRegistry.mathematical.fallbackFamilies,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: c.secondaryBlue,
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}
