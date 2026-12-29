import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import '../models/scientific_calculator_engine.dart';
import '../services/typography_service.dart';
import '../theme/learn_design_system.dart';
import 'math_expression_renderer.dart';

typedef CalculatorWorkspace = ScientificCalculatorSheet;

enum _CalcApp {
  menu,
  calculate,
  complex,
  baseN,
  matrix,
  vector,
  equation,
  inequality,
  calculus,
  statistics,
  distribution,
  table,
  units,
}

/// CloudeX Pro 12-App Scientific Calculator (Casio fx-991EX/CW inspired).
/// Covers SPM Math & Add Math -> STPM/Matriculation -> Diploma -> Degree -> Master's.
/// Keeps the main Calculate keypad 100% uncluttered behind one MENU button,
/// with dedicated sub-modes inside every advanced app and genuine KaTeX rendering.
class ScientificCalculatorSheet extends StatefulWidget {
  final ValueChanged<String>? onInsertResult;
  final LearnColors colors;
  final bool isModal;
  final String lang;

  const ScientificCalculatorSheet({
    super.key,
    this.onInsertResult,
    required this.colors,
    this.isModal = false,
    this.lang = 'en',
  });

  static Future<void> show(
    BuildContext context, {
    required LearnColors colors,
    ValueChanged<String>? onInsertResult,
    String lang = 'en',
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: colors.isDark ? const Color(0xFF12161F) : colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (_) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.88,
          ),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              14,
              10,
              14,
              14 + MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: ScientificCalculatorSheet(
              colors: colors,
              onInsertResult: onInsertResult,
              isModal: true,
              lang: lang,
            ),
          ),
        ),
      ),
    );
  }

  @override
  State<ScientificCalculatorSheet> createState() =>
      _ScientificCalculatorSheetState();
}

class _ScientificCalculatorSheetState extends State<ScientificCalculatorSheet> {
  _CalcApp _app = _CalcApp.calculate;
  int _sub = 0; // Per-app sub-mode index

  // 1. Calculate (Natural-V.P.A.M.)
  String _expr = '';
  int _cursor = 0;
  bool _showingAnswer = false;
  String _result = '0';
  double? _numericResult = 0.0;
  String _lastAns = '0';
  String? _error;
  bool _useDegrees = true;
  bool _shift = false;
  bool _showFraction = false;

  // 2. Complex (Polar / z1 op z2 / z^n)
  final _cxA1 = TextEditingController(text: '3');
  final _cxB1 = TextEditingController(text: '4');
  final _cxA2 = TextEditingController(text: '1');
  final _cxB2 = TextEditingController(text: '-2');
  final _cxPow = TextEditingController(text: '3');
  String _cxOp = '×';

  // 3. Base-N (DEC/HEX/BIN/OCT + Bitwise)
  final _bnA = TextEditingController(text: '42');
  final _bnB = TextEditingController(text: '15');
  String _bnRadix = 'DEC';
  String _bnBitOp = 'AND';

  // 4. Matrix (2x2 / 3x3 / A x B)
  final _mA = List.generate(
    9,
    (i) => TextEditingController(
      text: const ['2', '1', '0', '5', '3', '1', '1', '0', '2'][i],
    ),
  );
  final _mB = List.generate(
    4,
    (i) => TextEditingController(text: const ['1', '2', '3', '4'][i]),
  );

  // 5. Vector (2D / 3D)
  final _vA = [
    TextEditingController(text: '2'),
    TextEditingController(text: '3'),
    TextEditingController(text: '1'),
  ];
  final _vB = [
    TextEditingController(text: '4'),
    TextEditingController(text: '-1'),
    TextEditingController(text: '2'),
  ];

  // 6. Equation (Linear 2x2 / Quadratic / Cubic)
  final _lin = [
    TextEditingController(text: '2'),
    TextEditingController(text: '1'),
    TextEditingController(text: '5'),
    TextEditingController(text: '1'),
    TextEditingController(text: '-1'),
    TextEditingController(text: '1'),
  ];
  final _eqA = TextEditingController(text: '1');
  final _eqB = TextEditingController(text: '-5');
  final _eqC = TextEditingController(text: '6');
  final _eqD = TextEditingController(text: '-6');

  // 7. Inequality (ax^2 + bx + c op 0)
  String _ineqOp = '>';

  // 8. Calculus (Integral / f'(x) / f''(x) / Sum / Prod)
  final _calcFx = TextEditingController(text: 'x^2');
  final _calcLo = TextEditingController(text: '1');
  final _calcHi = TextEditingController(text: '4');
  final _calcX0 = TextEditingController(text: '2');

  // 9. Statistics & Linear Regression
  final _statX = TextEditingController(text: '10, 12, 15, 18, 20');
  final _statY = TextEditingController(text: '21, 25, 29, 36, 41');

  // 10. Distribution (Normal / Binomial / Poisson)
  final _distX = TextEditingController(text: '2');
  final _distP1 = TextEditingController(text: '0'); // mu or n or lambda
  final _distP2 = TextEditingController(text: '1'); // sigma or p

  // 11. Table f(x)
  final _tblFx = TextEditingController(text: 'x^2 - 2*x + 1');
  final _tblStart = TextEditingController(text: '-2');
  final _tblEnd = TextEditingController(text: '3');
  final _tblStep = TextEditingController(text: '1');

  // 12. Units
  final _unitVal = TextEditingController(text: '100');
  String _unitCat = 'Length';
  String _unitFrom = 'cm';
  String _unitTo = 'm';

  static const _unitLists = <String, List<String>>{
    'Length': ['mm', 'cm', 'm', 'km', 'in', 'ft'],
    'Mass': ['mg', 'g', 'kg', 'lb', 'oz'],
    'Temp': ['°C', '°F', 'K'],
    'Energy': ['J', 'kJ', 'cal', 'kWh'],
    'Pressure': ['Pa', 'kPa', 'bar', 'atm', 'psi'],
    'Data': ['B', 'KB', 'MB', 'GB'],
  };

  @override
  void dispose() {
    for (final c in [
      _cxA1, _cxB1, _cxA2, _cxB2, _cxPow,
      _bnA, _bnB,
      ..._mA, ..._mB,
      ..._vA, ..._vB,
      ..._lin, _eqA, _eqB, _eqC, _eqD,
      _calcFx, _calcLo, _calcHi, _calcX0,
      _statX, _statY,
      _distX, _distP1, _distP2,
      _tblFx, _tblStart, _tblEnd, _tblStep,
      _unitVal,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  // ==================== NATURAL-VPAM CALCULATE LOGIC ====================

  String _buildDisplayTex() {
    if (_expr.trim().isEmpty) return '0';
    String raw = _expr;
    if (!_showingAnswer) {
      final pos = _cursor.clamp(0, raw.length);
      raw = '${raw.substring(0, pos)}CURSORHERE${raw.substring(pos)}';
    }
    final openP = '('.allMatches(raw).length;
    final closeP = ')'.allMatches(raw).length;
    if (openP > closeP) {
      raw = raw + (')' * (openP - closeP));
    }
    var tex = MathExpressionRenderer.toTexSource(raw);
    tex = tex
        .replaceAll('*', r' \times ')
        .replaceAll('pi', r'\pi ')
        .replaceAll('asin(', r'\sin^{-1}(')
        .replaceAll('acos(', r'\cos^{-1}(')
        .replaceAll('atan(', r'\tan^{-1}(')
        .replaceAll('sinh(', r'\sinh(')
        .replaceAll('cosh(', r'\cosh(')
        .replaceAll('tanh(', r'\tanh(')
        .replaceAll('sin(', r'\sin(')
        .replaceAll('cos(', r'\cos(')
        .replaceAll('tan(', r'\tan(')
        .replaceAll('log(', r'\log(')
        .replaceAll('ln(', r'\ln(')
        .replaceAll('abs(', r'\left|')
        .replaceAll('CURSORHERE', r'{\color{#3898EC}\vert}');
    return tex;
  }

  void _liveEvaluate() {
    if (_expr.trim().isEmpty) {
      _result = '0';
      _numericResult = 0.0;
      _error = null;
      return;
    }
    final res = ScientificCalculatorEngine.evaluate(
      _expr,
      mode: CalculatorMode.scientific,
      useDegrees: _useDegrees,
      lastAns: double.tryParse(_lastAns) ?? 0.0,
    );
    if (res.isValid) {
      _result = res.displayResult;
      _numericResult = res.numericValue;
      _error = null;
    }
  }

  void _press(String token) {
    HapticFeedback.selectionClick();
    setState(() {
      _error = null;
      if (_showingAnswer) {
        _showingAnswer = false;
        _cursor = _expr.length;
      }
      final pos = _cursor.clamp(0, _expr.length);
      _expr = _expr.substring(0, pos) + token + _expr.substring(pos);
      _cursor = pos + token.length;
      if (_shift) _shift = false;
      _liveEvaluate();
    });
  }

  void _moveCursor(int delta) {
    if (_expr.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() {
      if (_showingAnswer) {
        _showingAnswer = false;
        _cursor = _expr.length;
      }
      _cursor = (_cursor + delta).clamp(0, _expr.length);
    });
  }

  void _backspace() {
    if (_expr.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() {
      _error = null;
      if (_showingAnswer) {
        _showingAnswer = false;
        _cursor = _expr.length;
      }
      final pos = _cursor.clamp(0, _expr.length);
      if (pos > 0) {
        _expr = _expr.substring(0, pos - 1) + _expr.substring(pos);
        _cursor = pos - 1;
      }
      _liveEvaluate();
    });
  }

  void _clear() {
    HapticFeedback.selectionClick();
    setState(() {
      _expr = '';
      _cursor = 0;
      _showingAnswer = false;
      _result = '0';
      _numericResult = 0.0;
      _error = null;
      _shift = false;
      _showFraction = false;
    });
  }

  void _evaluate() {
    if (_expr.trim().isEmpty) return;
    HapticFeedback.lightImpact();
    final res = ScientificCalculatorEngine.evaluate(
      _expr,
      mode: CalculatorMode.scientific,
      useDegrees: _useDegrees,
      lastAns: double.tryParse(_lastAns) ?? 0.0,
    );
    setState(() {
      if (res.isValid) {
        _result = res.displayResult;
        _numericResult = res.numericValue;
        _showingAnswer = true;
        if (res.numericValue != null) _lastAns = res.displayResult;
        _error = null;
      } else {
        _error = res.errorMessage ?? 'Syntax error';
      }
    });
  }

  double _d(TextEditingController c) => double.tryParse(c.text.trim()) ?? 0.0;

  double? _evalFxAt(String fx, double xVal) {
    final replaced = fx.replaceAllMapped(
      RegExp(r'(?<![A-Za-z])x(?![A-Za-z])'),
      (_) => '(${xVal.toStringAsFixed(10)})',
    );
    final res = ScientificCalculatorEngine.evaluate(
      replaced,
      mode: CalculatorMode.scientific,
      useDegrees: _useDegrees,
    );
    return res.isValid ? res.numericValue : null;
  }

  String _activeInsertValue() {
    switch (_app) {
      case _CalcApp.calculate:
      case _CalcApp.menu:
        if (_expr.trim().isNotEmpty) _evaluate();
        return _result;
      case _CalcApp.complex:
        return _computeComplex().insert;
      case _CalcApp.baseN:
        return _computeBaseN().insert;
      case _CalcApp.matrix:
        return _computeMatrix().insert;
      case _CalcApp.vector:
        return _computeVector().insert;
      case _CalcApp.equation:
        return _computeEquation().insert;
      case _CalcApp.inequality:
        return ProCalcSolvers.solveQuadraticInequality(
                _d(_eqA), _d(_eqB), _d(_eqC), _ineqOp)
            .insertText;
      case _CalcApp.calculus:
        return _computeCalculus().insert;
      case _CalcApp.statistics:
        return _computeStats().insert;
      case _CalcApp.distribution:
        return _computeDistribution().insert;
      case _CalcApp.table:
        final v = _evalFxAt(_tblFx.text.trim(), _d(_tblStart));
        return v != null ? ProCalcSolvers.fmt(v) : '0';
      case _CalcApp.units:
        return ProCalcSolvers.fmt(ProCalcSolvers.convertUnit(
            _d(_unitVal), _unitCat, _unitFrom, _unitTo));
    }
  }

  void _insertResult() {
    final val = _activeInsertValue();
    if (_app == _CalcApp.calculate && _error != null) return;
    widget.onInsertResult?.call(val);
    if (widget.isModal && mounted) Navigator.of(context).pop();
  }

  // ==================== SHARED UI HELPERS ====================

  Widget _lcdBox(LearnColors c, Widget child) {
    final isDark = c.isDark;
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0C1018) : const Color(0xFFEDF1F7),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: isDark ? const Color(0xFF222A3A) : c.border),
      ),
      child: child,
    );
  }

  Widget _subTabs(LearnColors c, List<String> labels, {VoidCallback? onChange}) {
    final isDark = c.isDark;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (int i = 0; i < labels.length; i++)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: GestureDetector(
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _sub = i);
                  onChange?.call();
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 120),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                  decoration: BoxDecoration(
                    color: _sub == i
                        ? c.secondaryBlue
                        : (isDark
                            ? const Color(0xFF181E2A)
                            : const Color(0xFFE7ECF4)),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: _sub == i ? c.secondaryBlue : c.border,
                    ),
                  ),
                  child: Text(
                    labels[i],
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: _sub == i ? Colors.white : c.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _field(
    LearnColors c,
    TextEditingController ctrl,
    String label, {
    bool isText = false,
  }) {
    final isDark = c.isDark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF181E2A) : Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: isDark ? const Color(0xFF283244) : c.border),
      ),
      child: Row(
        children: [
          Text(
            label,
            style: TextStyle(
              fontFamily: FontRegistry.mathematical.fontFamily,
              fontFamilyFallback: FontRegistry.mathematical.fallbackFamilies,
              fontStyle: FontStyle.italic,
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: c.textMuted,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: TextField(
              controller: ctrl,
              keyboardType: isText
                  ? TextInputType.text
                  : const TextInputType.numberWithOptions(
                      signed: true, decimal: true),
              onChanged: (_) => setState(() {}),
              style: TextStyle(
                fontFamily: FontRegistry.mathematical.fontFamily,
                fontFamilyFallback: FontRegistry.mathematical.fallbackFamilies,
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
                color: c.textPrimary,
              ),
              decoration: const InputDecoration(
                border: InputBorder.none,
                isDense: true,
                contentPadding: EdgeInsets.symmetric(vertical: 6),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _texKey({
    required LearnColors c,
    required String tex,
    required VoidCallback onTap,
    double fontSize = 13.0,
    bool highlightShift = true,
  }) {
    final isDark = c.isDark;
    final fg = (_shift && highlightShift)
        ? const Color(0xFFF0A52B)
        : c.textPrimary;
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          height: 38,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 2),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF181E2A) : const Color(0xFFE7ECF4),
            borderRadius: BorderRadius.circular(9),
            border: Border.all(
              color: isDark ? const Color(0xFF252E3F) : const Color(0xFFCFD8E6),
            ),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Math.tex(
              tex,
              mathStyle: MathStyle.text,
              textStyle: TextStyle(fontSize: fontSize, color: fg),
            ),
          ),
        ),
      ),
    );
  }

  Widget _numKey({
    required LearnColors c,
    required String label,
    required VoidCallback onTap,
    String? tex,
    Color? bg,
    Color? lip,
    Color? fg,
    bool isIconDel = false,
  }) {
    final isDark = c.isDark;
    final fill = bg ?? (isDark ? const Color(0xFF202837) : Colors.white);
    final shadow =
        lip ?? (isDark ? const Color(0xFF111620) : const Color(0xFFCBD5E1));
    final textCol = fg ?? c.textPrimary;
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: bg ??
                  (isDark ? const Color(0xFF2E384B) : const Color(0xFFD2DAE6)),
            ),
            boxShadow: [
              BoxShadow(
                  color: shadow, offset: const Offset(0, 2.2), blurRadius: 0),
            ],
          ),
          child: isIconDel
              ? Icon(Icons.backspace_outlined, size: 18, color: textCol)
              : (tex != null
                  ? Math.tex(
                      tex,
                      mathStyle: MathStyle.text,
                      textStyle: TextStyle(fontSize: 16, color: textCol),
                    )
                  : Text(
                      label,
                      style: TextStyle(
                        fontFamily: FontRegistry.mathematical.fontFamily,
                        fontFamilyFallback:
                            FontRegistry.mathematical.fallbackFamilies,
                        fontSize: label.length == 1 ? 18 : 13.5,
                        fontWeight: FontWeight.w700,
                        color: textCol,
                      ),
                    )),
        ),
      ),
    );
  }

  // ==================== 12-APP MENU ====================

  Widget _buildMenu(LearnColors c) {
    final isDark = c.isDark;
    final apps = [
      (app: _CalcApp.calculate, title: 'Calculate', sub: 'Scientific & Fractions', tex: r'\frac{\sin x}{\sqrt{2}}'),
      (app: _CalcApp.complex, title: 'Complex', sub: 'Polar, Ops & De Moivre', tex: r'a + bi'),
      (app: _CalcApp.baseN, title: 'Base-N', sub: 'DEC, HEX, BIN, OCT', tex: r'\mathrm{0xFF}'),
      (app: _CalcApp.matrix, title: 'Matrix', sub: '2×2, 3×3, Det & Inv', tex: r'\begin{bmatrix}a & b\\c & d\end{bmatrix}'),
      (app: _CalcApp.vector, title: 'Vector', sub: '2D/3D Dot & Cross', tex: r'\vec{a}\times\vec{b}'),
      (app: _CalcApp.equation, title: 'Equation', sub: 'Linear, Quad & Cubic', tex: r'ax^3+bx^2'),
      (app: _CalcApp.inequality, title: 'Inequality', sub: 'Quadratic Intervals', tex: r'ax^2+bx > 0'),
      (app: _CalcApp.calculus, title: 'Calculus', sub: 'Int, Deriv, Sum & Prod', tex: r'\int_a^b f(x)\,dx'),
      (app: _CalcApp.statistics, title: 'Statistics', sub: '1-Var & Regression', tex: r'\bar{x},\; s,\; r'),
      (app: _CalcApp.distribution, title: 'Distribution', sub: 'Normal, Binom, Pois', tex: r'N(\mu,\sigma^2)'),
      (app: _CalcApp.table, title: 'Table', sub: 'Generate f(x) Table', tex: r'x \to f(x)'),
      (app: _CalcApp.units, title: 'Units', sub: 'SI & Engineering', tex: r'\mathrm{m}\to\mathrm{ft}'),
    ];

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: apps.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 8,
        mainAxisSpacing: 8,
        childAspectRatio: 1.85,
      ),
      itemBuilder: (_, i) {
        final item = apps[i];
        return GestureDetector(
          onTap: () {
            HapticFeedback.selectionClick();
            setState(() {
              _app = item.app;
              _sub = 0;
            });
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1A2130) : Colors.white,
              borderRadius: BorderRadius.circular(13),
              border: Border.all(
                color: isDark ? const Color(0xFF2B3548) : c.border,
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Math.tex(
                    item.tex,
                    mathStyle: MathStyle.text,
                    textStyle: TextStyle(fontSize: 14, color: c.secondaryBlue),
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  item.title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: c.textPrimary,
                  ),
                ),
                Text(
                  item.sub,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10.5, color: c.textMuted),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // ==================== APP 1: CALCULATE ====================

  Widget _buildCalculate(LearnColors c) {
    final isDark = c.isDark;
    final opBg = isDark ? const Color(0xFF283347) : const Color(0xFFDCE3EF);
    final opLip = isDark ? const Color(0xFF171E2B) : const Color(0xFFBFC9DA);
    const dangerBg = Color(0xFFC5392F);
    const dangerLip = Color(0xFF8F221A);
    final exactFracTex = (_showFraction && _numericResult != null)
        ? ScientificCalculatorEngine.toExactFractionTex(_numericResult!)
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GestureDetector(
          onTap: () {
            if (_showingAnswer) {
              setState(() {
                _showingAnswer = false;
                _cursor = _expr.length;
              });
            }
          },
          child: Container(
            constraints: const BoxConstraints(minHeight: 92),
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF0C1018) : const Color(0xFFEDF1F7),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                  color: isDark ? const Color(0xFF222A3A) : c.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Text(
                      _useDegrees ? 'DEG' : 'RAD',
                      style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                          color: c.secondaryBlue),
                    ),
                    if (_shift) ...[
                      const SizedBox(width: 8),
                      const Text('SHIFT',
                          style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFFF0A52B))),
                    ],
                    if (_showFraction) ...[
                      const SizedBox(width: 8),
                      Text('FRAC',
                          style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              color: c.success)),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                Align(
                  alignment: Alignment.centerLeft,
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: _expr.trim().isEmpty
                        ? Math.tex('0',
                            textStyle:
                                TextStyle(fontSize: 24, color: c.textMuted))
                        : Math.tex(
                            _buildDisplayTex(),
                            mathStyle: MathStyle.display,
                            textStyle: TextStyle(
                              fontSize: _showingAnswer ? 14.5 : 23,
                              color: _showingAnswer
                                  ? c.textSecondary
                                  : c.textPrimary,
                            ),
                            onErrorFallback: (_) => Text(_expr,
                                style: TextStyle(
                                    fontSize: _showingAnswer ? 14.5 : 22,
                                    color: c.textPrimary)),
                          ),
                  ),
                ),
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerRight,
                  child: _error != null
                      ? Text(_error!,
                          style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: c.danger))
                      : (exactFracTex != null
                          ? Math.tex(
                              '= $exactFracTex',
                              mathStyle: _showingAnswer
                                  ? MathStyle.display
                                  : MathStyle.text,
                              textStyle: TextStyle(
                                fontSize: _showingAnswer ? 21 : 14,
                                color: _showingAnswer
                                    ? c.textPrimary
                                    : c.textMuted,
                              ),
                            )
                          : Math.tex(
                              '= $_result',
                              mathStyle: MathStyle.text,
                              textStyle: TextStyle(
                                fontSize: _showingAnswer ? 26 : 14.5,
                                color: _showingAnswer
                                    ? c.textPrimary
                                    : c.textMuted,
                              ),
                            )),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(children: [
          _texKey(c: c, tex: _shift ? r'x^{-1}' : r'\frac{\square}{\square}', fontSize: 13.5, onTap: () => _press(_shift ? '^(-1)' : '/')),
          const SizedBox(width: 5),
          _texKey(c: c, tex: _shift ? r'\sqrt[3]{\square}' : r'\sqrt{\square}', fontSize: 12.5, onTap: () => _press(_shift ? 'cbrt(' : 'sqrt(')),
          const SizedBox(width: 5),
          _texKey(c: c, tex: _shift ? r'x^3' : r'x^2', fontSize: 13.5, onTap: () => _press(_shift ? '^3' : '^2')),
          const SizedBox(width: 5),
          _texKey(c: c, tex: _shift ? r'\sqrt[\square]{\square}' : r'x^{\square}', fontSize: 12, onTap: () => _press(_shift ? '^(1/' : '^')),
          const SizedBox(width: 5),
          _texKey(c: c, tex: _shift ? r'10^x' : r'\log', fontSize: 13, onTap: () => _press(_shift ? '10^(' : 'log(')),
          const SizedBox(width: 5),
          _texKey(c: c, tex: _shift ? r'e^x' : r'\ln', fontSize: 13, onTap: () => _press(_shift ? 'e^(' : 'ln(')),
        ]),
        const SizedBox(height: 6),
        Row(children: [
          _texKey(c: c, tex: _shift ? r'\sin^{-1}' : r'\sin', fontSize: 12.5, onTap: () => _press(_shift ? 'asin(' : 'sin(')),
          const SizedBox(width: 5),
          _texKey(c: c, tex: _shift ? r'\cos^{-1}' : r'\cos', fontSize: 12.5, onTap: () => _press(_shift ? 'acos(' : 'cos(')),
          const SizedBox(width: 5),
          _texKey(c: c, tex: _shift ? r'\tan^{-1}' : r'\tan', fontSize: 12.5, onTap: () => _press(_shift ? 'atan(' : 'tan(')),
          const SizedBox(width: 5),
          _texKey(c: c, tex: r'\sinh', fontSize: 12, highlightShift: false, onTap: () => _press('sinh(')),
          const SizedBox(width: 5),
          _texKey(c: c, tex: r'\cosh', fontSize: 12, highlightShift: false, onTap: () => _press('cosh(')),
          const SizedBox(width: 5),
          _texKey(c: c, tex: r'\tanh', fontSize: 12, highlightShift: false, onTap: () => _press('tanh(')),
        ]),
        const SizedBox(height: 6),
        Row(children: [
          _texKey(c: c, tex: _shift ? r'\%' : '(', onTap: () => _press(_shift ? '%' : '(')),
          const SizedBox(width: 5),
          _texKey(c: c, tex: _shift ? ',' : ')', onTap: () => _press(_shift ? ',' : ')')),
          const SizedBox(width: 5),
          _texKey(c: c, tex: _shift ? r'n\mathrm{P}r' : r'n\mathrm{C}r', fontSize: 12, onTap: () => _press(_shift ? 'P' : 'C')),
          const SizedBox(width: 5),
          _texKey(c: c, tex: _shift ? r'|x|' : r'n!', fontSize: 13, onTap: () => _press(_shift ? 'abs(' : '!')),
          const SizedBox(width: 5),
          _texKey(c: c, tex: _shift ? 'e' : r'\pi', fontSize: 14, onTap: () => _press(_shift ? 'e' : 'pi')),
          const SizedBox(width: 5),
          _texKey(c: c, tex: r'\mathrm{S}{\Leftrightarrow}\mathrm{D}', fontSize: 11.5, highlightShift: false, onTap: () {
            HapticFeedback.selectionClick();
            setState(() => _showFraction = !_showFraction);
          }),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          _numKey(c: c, label: '7', onTap: () => _press('7')),
          const SizedBox(width: 6),
          _numKey(c: c, label: '8', onTap: () => _press('8')),
          const SizedBox(width: 6),
          _numKey(c: c, label: '9', onTap: () => _press('9')),
          const SizedBox(width: 6),
          _numKey(c: c, label: 'DEL', isIconDel: true, bg: opBg, lip: opLip, onTap: _backspace),
          const SizedBox(width: 6),
          _numKey(c: c, label: 'AC', bg: dangerBg, lip: dangerLip, fg: Colors.white, onTap: _clear),
        ]),
        const SizedBox(height: 6),
        Row(children: [
          _numKey(c: c, label: '4', onTap: () => _press('4')),
          const SizedBox(width: 6),
          _numKey(c: c, label: '5', onTap: () => _press('5')),
          const SizedBox(width: 6),
          _numKey(c: c, label: '6', onTap: () => _press('6')),
          const SizedBox(width: 6),
          _numKey(c: c, label: '×', tex: r'\times', bg: opBg, lip: opLip, onTap: () => _press('*')),
          const SizedBox(width: 6),
          _numKey(c: c, label: '÷', tex: r'\div', bg: opBg, lip: opLip, onTap: () => _press('/')),
        ]),
        const SizedBox(height: 6),
        Row(children: [
          _numKey(c: c, label: '1', onTap: () => _press('1')),
          const SizedBox(width: 6),
          _numKey(c: c, label: '2', onTap: () => _press('2')),
          const SizedBox(width: 6),
          _numKey(c: c, label: '3', onTap: () => _press('3')),
          const SizedBox(width: 6),
          _numKey(c: c, label: '+', tex: '+', bg: opBg, lip: opLip, onTap: () => _press('+')),
          const SizedBox(width: 6),
          _numKey(c: c, label: '−', tex: '-', bg: opBg, lip: opLip, onTap: () => _press('-')),
        ]),
        const SizedBox(height: 6),
        Row(children: [
          _numKey(c: c, label: '0', onTap: () => _press('0')),
          const SizedBox(width: 6),
          _numKey(c: c, label: '.', onTap: () => _press('.')),
          const SizedBox(width: 6),
          _numKey(c: c, label: '×10ˣ', tex: r'\times 10^x', bg: opBg, lip: opLip, onTap: () => _press('*10^')),
          const SizedBox(width: 6),
          _numKey(c: c, label: 'Ans', bg: opBg, lip: opLip, onTap: () => _press('Ans')),
          const SizedBox(width: 6),
          _numKey(c: c, label: '=', tex: '=', bg: c.secondaryBlue, lip: isDark ? const Color(0xFF2171BD) : const Color(0xFF154E85), fg: Colors.white, onTap: _evaluate),
        ]),
      ],
    );
  }

  // ==================== APP 2: COMPLEX (Polar / z1 op z2 / z^n) ====================

  ({String topTex, String mainTex, String subTex, String insert}) _computeComplex() {
    final a1 = _d(_cxA1), b1 = _d(_cxB1);
    final a2 = _d(_cxA2), b2 = _d(_cxB2);
    final unit = _useDegrees ? r'^\circ' : r'\text{ rad}';
    String fmtC(double r, double i) =>
        '${ProCalcSolvers.fmt(r)} ${i >= 0 ? '+' : '-'} ${ProCalcSolvers.fmt(i.abs())}i';

    if (_sub == 0) {
      final mag = math.sqrt(a1 * a1 + b1 * b1);
      final ang = math.atan2(b1, a1) * (_useDegrees ? 180 / math.pi : 1);
      return (
        topTex: 'z = ${fmtC(a1, b1)},\\quad \\bar{z} = ${fmtC(a1, -b1)}',
        mainTex: '|z| = ${ProCalcSolvers.fmt(mag)}\\angle ${ProCalcSolvers.fmt(ang)}$unit',
        subTex: 'r = ${ProCalcSolvers.fmt(mag)},\\; \\theta = ${ProCalcSolvers.fmt(ang)}$unit',
        insert: ProCalcSolvers.fmt(mag),
      );
    } else if (_sub == 1) {
      double r = 0, i = 0;
      if (_cxOp == '+') {
        r = a1 + a2; i = b1 + b2;
      } else if (_cxOp == '−') {
        r = a1 - a2; i = b1 - b2;
      } else if (_cxOp == '×') {
        r = a1 * a2 - b1 * b2; i = a1 * b2 + b1 * a2;
      } else {
        final d = a2 * a2 + b2 * b2;
        if (d > 1e-12) {
          r = (a1 * a2 + b1 * b2) / d;
          i = (b1 * a2 - a1 * b2) / d;
        }
      }
      final mag = math.sqrt(r * r + i * i);
      final ang = math.atan2(i, r) * (_useDegrees ? 180 / math.pi : 1);
      return (
        topTex: '(${fmtC(a1, b1)}) $_cxOp (${fmtC(a2, b2)})',
        mainTex: '= ${fmtC(r, i)}',
        subTex: '${ProCalcSolvers.fmt(mag)}\\angle ${ProCalcSolvers.fmt(ang)}$unit',
        insert: fmtC(r, i).replaceAll(' ', ''),
      );
    } else {
      final n = _d(_cxPow);
      final r = math.pow(math.sqrt(a1 * a1 + b1 * b1), n).toDouble();
      final th = math.atan2(b1, a1) * n;
      final re = r * math.cos(th), im = r * math.sin(th);
      final ang = th * (_useDegrees ? 180 / math.pi : 1);
      return (
        topTex: '(${fmtC(a1, b1)})^{${ProCalcSolvers.fmt(n)}}',
        mainTex: '= ${fmtC(re, im)}',
        subTex: '${ProCalcSolvers.fmt(r)}\\angle ${ProCalcSolvers.fmt(ang)}$unit',
        insert: fmtC(re, im).replaceAll(' ', ''),
      );
    }
  }

  Widget _buildComplex(LearnColors c) {
    final res = _computeComplex();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _subTabs(c, ['Polar & Conj', 'z₁ ∘ z₂', 'De Moivre zⁿ']),
        const SizedBox(height: 10),
        _lcdBox(
          c,
          Column(children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Math.tex(res.topTex,
                  textStyle: TextStyle(fontSize: 13.5, color: c.textSecondary)),
            ),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Math.tex(res.mainTex,
                  textStyle: TextStyle(fontSize: 19, color: c.textPrimary)),
            ),
            const SizedBox(height: 4),
            Math.tex(res.subTex,
                textStyle: TextStyle(fontSize: 13, color: c.secondaryBlue)),
          ]),
        ),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: _field(c, _cxA1, 'a₁ =')),
          const SizedBox(width: 8),
          Expanded(child: _field(c, _cxB1, 'b₁ =')),
        ]),
        if (_sub == 1) ...[
          const SizedBox(height: 8),
          Row(children: [
            for (final op in ['+', '−', '×', '÷'])
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: GestureDetector(
                    onTap: () => setState(() => _cxOp = op),
                    child: Container(
                      height: 32,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: _cxOp == op ? c.secondaryBlue : c.surface,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                            color: _cxOp == op ? c.secondaryBlue : c.border),
                      ),
                      child: Text(op,
                          style: TextStyle(
                              fontWeight: FontWeight.w800,
                              color: _cxOp == op
                                  ? Colors.white
                                  : c.textPrimary)),
                    ),
                  ),
                ),
              ),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: _field(c, _cxA2, 'a₂ =')),
            const SizedBox(width: 8),
            Expanded(child: _field(c, _cxB2, 'b₂ =')),
          ]),
        ] else if (_sub == 2) ...[
          const SizedBox(height: 8),
          _field(c, _cxPow, 'n ='),
        ],
      ],
    );
  }

  // ==================== APP 3: BASE-N (DEC/HEX/BIN/OCT + Bitwise) ====================

  int _parseBase(String raw, String radix) {
    final s = raw.trim().toUpperCase().replaceAll('0X', '').replaceAll('0B', '');
    final r = switch (radix) { 'HEX' => 16, 'BIN' => 2, 'OCT' => 8, _ => 10 };
    return int.tryParse(s, radix: r) ?? 0;
  }

  ({String dec, String hex, String bin, String oct, String insert}) _computeBaseN() {
    final a = _parseBase(_bnA.text, _bnRadix);
    final b = _parseBase(_bnB.text, _bnRadix);
    final val = _sub == 0
        ? a
        : switch (_bnBitOp) {
            'OR' => a | b,
            'XOR' => a ^ b,
            'NOT' => (~a) & 0xFFFF,
            _ => a & b,
          };
    return (
      dec: val.toString(),
      hex: '0x${val.toRadixString(16).toUpperCase()}',
      bin: val.toRadixString(2),
      oct: val.toRadixString(8),
      insert: val.toString(),
    );
  }

  Widget _buildBaseN(LearnColors c) {
    final r = _computeBaseN();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _subTabs(c, ['Convert Base', 'Bitwise Logic']),
        const SizedBox(height: 10),
        _lcdBox(
          c,
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('DEC   ${r.dec}',
                  style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: c.textPrimary)),
              const SizedBox(height: 4),
              Text('HEX   ${r.hex}',
                  style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: c.secondaryBlue)),
              const SizedBox(height: 4),
              Text('BIN   ${r.bin}',
                  style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 13.5,
                      color: c.textSecondary)),
              const SizedBox(height: 4),
              Text('OCT   ${r.oct}',
                  style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 13.5,
                      color: c.textMuted)),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Row(children: [
          for (final bx in ['DEC', 'HEX', 'BIN', 'OCT'])
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: GestureDetector(
                  onTap: () => setState(() => _bnRadix = bx),
                  child: Container(
                    height: 30,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: _bnRadix == bx ? c.secondaryBlue : c.surface,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                          color: _bnRadix == bx ? c.secondaryBlue : c.border),
                    ),
                    child: Text(bx,
                        style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: _bnRadix == bx
                                ? Colors.white
                                : c.textSecondary)),
                  ),
                ),
              ),
            ),
        ]),
        const SizedBox(height: 8),
        _field(c, _bnA, 'A ($_bnRadix) =', isText: true),
        if (_sub == 1) ...[
          const SizedBox(height: 8),
          Row(children: [
            for (final op in ['AND', 'OR', 'XOR', 'NOT'])
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: GestureDetector(
                    onTap: () => setState(() => _bnBitOp = op),
                    child: Container(
                      height: 30,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: _bnBitOp == op ? c.secondaryBlue : c.surface,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                            color: _bnBitOp == op ? c.secondaryBlue : c.border),
                      ),
                      child: Text(op,
                          style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: _bnBitOp == op
                                  ? Colors.white
                                  : c.textSecondary)),
                    ),
                  ),
                ),
              ),
          ]),
          if (_bnBitOp != 'NOT') ...[
            const SizedBox(height: 8),
            _field(c, _bnB, 'B ($_bnRadix) =', isText: true),
          ],
        ],
      ],
    );
  }

  // ==================== APP 4: MATRIX (2x2 / 3x3 / A x B) ====================

  ({String topTex, String subTex, String insert}) _computeMatrix() {
    if (_sub == 0) {
      final a = _d(_mA[0]), b = _d(_mA[1]), cc = _d(_mA[3]), d = _d(_mA[4]);
      final det = a * d - b * cc;
      final tr = a + d;
      String inv = r'A^{-1}\text{ undefined}';
      if (det.abs() > 1e-12) {
        inv =
            'A^{-1}=\\begin{bmatrix}${ProCalcSolvers.fmt(d / det)} & ${ProCalcSolvers.fmt(-b / det)}\\\\${ProCalcSolvers.fmt(-cc / det)} & ${ProCalcSolvers.fmt(a / det)}\\end{bmatrix}';
      }
      return (
        topTex: '\\det(A)=${ProCalcSolvers.fmt(det)},\\; \\mathrm{tr}(A)=${ProCalcSolvers.fmt(tr)}',
        subTex: inv,
        insert: ProCalcSolvers.fmt(det),
      );
    } else if (_sub == 1) {
      final m = _mA.map(_d).toList();
      final det = ProCalcSolvers.det3x3(m);
      final tr = m[0] + m[4] + m[8];
      final inv = ProCalcSolvers.inv3x3(m);
      final invTex = inv == null
          ? r'A^{-1}\text{ undefined } (\det=0)'
          : 'A^{-1}=\\begin{bmatrix}${ProCalcSolvers.fmt(inv[0])}&${ProCalcSolvers.fmt(inv[1])}&${ProCalcSolvers.fmt(inv[2])}\\\\${ProCalcSolvers.fmt(inv[3])}&${ProCalcSolvers.fmt(inv[4])}&${ProCalcSolvers.fmt(inv[5])}\\\\${ProCalcSolvers.fmt(inv[6])}&${ProCalcSolvers.fmt(inv[7])}&${ProCalcSolvers.fmt(inv[8])}\\end{bmatrix}';
      return (
        topTex: '\\det(A)=${ProCalcSolvers.fmt(det)},\\; \\mathrm{tr}(A)=${ProCalcSolvers.fmt(tr)}',
        subTex: invTex,
        insert: ProCalcSolvers.fmt(det),
      );
    } else {
      final a00 = _d(_mA[0]), a01 = _d(_mA[1]), a10 = _d(_mA[3]), a11 = _d(_mA[4]);
      final b00 = _d(_mB[0]), b01 = _d(_mB[1]), b10 = _d(_mB[2]), b11 = _d(_mB[3]);
      final p00 = a00 * b00 + a01 * b10;
      final p01 = a00 * b01 + a01 * b11;
      final p10 = a10 * b00 + a11 * b10;
      final p11 = a10 * b01 + a11 * b11;
      return (
        topTex: 'A\\times B = \\begin{bmatrix}${ProCalcSolvers.fmt(p00)} & ${ProCalcSolvers.fmt(p01)}\\\\${ProCalcSolvers.fmt(p10)} & ${ProCalcSolvers.fmt(p11)}\\end{bmatrix}',
        subTex: '\\det(AB) = ${ProCalcSolvers.fmt(p00 * p11 - p01 * p10)}',
        insert: '[[${ProCalcSolvers.fmt(p00)},${ProCalcSolvers.fmt(p01)}],[${ProCalcSolvers.fmt(p10)},${ProCalcSolvers.fmt(p11)}]]',
      );
    }
  }

  Widget _buildMatrix(LearnColors c) {
    final res = _computeMatrix();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _subTabs(c, ['2×2 Det/Inv', '3×3 Det/Inv', 'A × B (2×2)']),
        const SizedBox(height: 10),
        _lcdBox(
          c,
          Column(children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Math.tex(res.topTex,
                  textStyle: TextStyle(fontSize: 16, color: c.textPrimary)),
            ),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Math.tex(res.subTex,
                  textStyle: TextStyle(fontSize: 13.5, color: c.secondaryBlue)),
            ),
          ]),
        ),
        const SizedBox(height: 10),
        if (_sub == 1) ...[
          for (int r = 0; r < 3; r++) ...[
            if (r > 0) const SizedBox(height: 6),
            Row(children: [
              Expanded(child: _field(c, _mA[r * 3], '${r + 1},1')),
              const SizedBox(width: 6),
              Expanded(child: _field(c, _mA[r * 3 + 1], '${r + 1},2')),
              const SizedBox(width: 6),
              Expanded(child: _field(c, _mA[r * 3 + 2], '${r + 1},3')),
            ]),
          ],
        ] else ...[
          Row(children: [
            Expanded(child: _field(c, _mA[0], 'a₁₁')),
            const SizedBox(width: 6),
            Expanded(child: _field(c, _mA[1], 'a₁₂')),
          ]),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(child: _field(c, _mA[3], 'a₂₁')),
            const SizedBox(width: 6),
            Expanded(child: _field(c, _mA[4], 'a₂₂')),
          ]),
          if (_sub == 2) ...[
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: _field(c, _mB[0], 'b₁₁')),
              const SizedBox(width: 6),
              Expanded(child: _field(c, _mB[1], 'b₁₂')),
            ]),
            const SizedBox(height: 6),
            Row(children: [
              Expanded(child: _field(c, _mB[2], 'b₂₁')),
              const SizedBox(width: 6),
              Expanded(child: _field(c, _mB[3], 'b₂₂')),
            ]),
          ],
        ],
      ],
    );
  }

  // ==================== APP 5: VECTOR (2D / 3D) ====================

  ({String topTex, String subTex, String insert}) _computeVector() {
    final is3d = _sub == 1;
    final ax = _d(_vA[0]), ay = _d(_vA[1]), az = is3d ? _d(_vA[2]) : 0.0;
    final bx = _d(_vB[0]), by = _d(_vB[1]), bz = is3d ? _d(_vB[2]) : 0.0;
    final magA = math.sqrt(ax * ax + ay * ay + az * az);
    final magB = math.sqrt(bx * bx + by * by + bz * bz);
    final dot = ax * bx + ay * by + az * bz;
    final cosT = (magA * magB) > 1e-12 ? (dot / (magA * magB)).clamp(-1.0, 1.0) : 0.0;
    final ang = math.acos(cosT) * (_useDegrees ? 180 / math.pi : 1);
    final cx = ay * bz - az * by;
    final cy = az * bx - ax * bz;
    final cz = ax * by - ay * bx;
    final unit = _useDegrees ? r'^\circ' : r'\text{ rad}';
    return (
      topTex: '|\\vec{a}|=${ProCalcSolvers.fmt(magA)},\\; \\vec{a}\\cdot\\vec{b}=${ProCalcSolvers.fmt(dot)},\\; \\theta=${ProCalcSolvers.fmt(ang)}$unit',
      subTex: is3d
          ? '\\vec{a}\\times\\vec{b} = (${ProCalcSolvers.fmt(cx)},\\; ${ProCalcSolvers.fmt(cy)},\\; ${ProCalcSolvers.fmt(cz)})'
          : '\\vec{a}\\times\\vec{b} = ${ProCalcSolvers.fmt(cz)}\\hat{k}',
      insert: ProCalcSolvers.fmt(dot),
    );
  }

  Widget _buildVector(LearnColors c) {
    final res = _computeVector();
    final is3d = _sub == 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _subTabs(c, ['2D Vector', '3D Vector']),
        const SizedBox(height: 10),
        _lcdBox(
          c,
          Column(children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Math.tex(res.topTex,
                  textStyle: TextStyle(fontSize: 15.5, color: c.textPrimary)),
            ),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Math.tex(res.subTex,
                  textStyle: TextStyle(fontSize: 14.5, color: c.secondaryBlue)),
            ),
          ]),
        ),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: _field(c, _vA[0], 'aₓ')),
          const SizedBox(width: 6),
          Expanded(child: _field(c, _vA[1], 'aᵧ')),
          if (is3d) ...[
            const SizedBox(width: 6),
            Expanded(child: _field(c, _vA[2], 'a_z')),
          ],
        ]),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(child: _field(c, _vB[0], 'bₓ')),
          const SizedBox(width: 6),
          Expanded(child: _field(c, _vB[1], 'bᵧ')),
          if (is3d) ...[
            const SizedBox(width: 6),
            Expanded(child: _field(c, _vB[2], 'b_z')),
          ],
        ]),
      ],
    );
  }

  // ==================== APP 6: EQUATION (Linear 2x2 / Quadratic / Cubic) ====================

  ({String topTex, String mainTex, String insert}) _computeEquation() {
    if (_sub == 0) {
      final a1 = _d(_lin[0]), b1 = _d(_lin[1]), c1 = _d(_lin[2]);
      final a2 = _d(_lin[3]), b2 = _d(_lin[4]), c2 = _d(_lin[5]);
      final det = a1 * b2 - a2 * b1;
      if (det.abs() < 1e-12) {
        return (
          topTex: r'\text{Simultaneous } 2\times 2',
          mainTex: r'\text{No unique solution } (\det=0)',
          insert: '0',
        );
      }
      final x = (c1 * b2 - c2 * b1) / det;
      final y = (a1 * c2 - a2 * c1) / det;
      return (
        topTex: '${ProCalcSolvers.fmt(a1)}x+${ProCalcSolvers.fmt(b1)}y=${ProCalcSolvers.fmt(c1)},\\; ${ProCalcSolvers.fmt(a2)}x+${ProCalcSolvers.fmt(b2)}y=${ProCalcSolvers.fmt(c2)}',
        mainTex: 'x = ${ProCalcSolvers.fmt(x)},\\quad y = ${ProCalcSolvers.fmt(y)}',
        insert: '${ProCalcSolvers.fmt(x)}, ${ProCalcSolvers.fmt(y)}',
      );
    } else if (_sub == 1) {
      final a = _d(_eqA), b = _d(_eqB), cc = _d(_eqC);
      if (a.abs() < 1e-12) {
        return (topTex: r'ax^2+bx+c=0', mainTex: r'a \neq 0', insert: '0');
      }
      final d = b * b - 4 * a * cc;
      if (d >= 0) {
        final r1 = (-b + math.sqrt(d)) / (2 * a);
        final r2 = (-b - math.sqrt(d)) / (2 * a);
        return (
          topTex: '${ProCalcSolvers.fmt(a)}x^2+(${ProCalcSolvers.fmt(b)})x+(${ProCalcSolvers.fmt(cc)})=0',
          mainTex: 'x_1=${ProCalcSolvers.fmt(r1)},\\; x_2=${ProCalcSolvers.fmt(r2)}',
          insert: '${ProCalcSolvers.fmt(r1)}, ${ProCalcSolvers.fmt(r2)}',
        );
      } else {
        final re = ProCalcSolvers.fmt(-b / (2 * a));
        final im = ProCalcSolvers.fmt(math.sqrt(-d) / (2 * a).abs());
        return (
          topTex: '${ProCalcSolvers.fmt(a)}x^2+(${ProCalcSolvers.fmt(b)})x+(${ProCalcSolvers.fmt(cc)})=0',
          mainTex: 'x = $re \\pm ${im}i',
          insert: '$re+${im}i',
        );
      }
    } else {
      final cRes = ProCalcSolvers.solveCubic(_d(_eqA), _d(_eqB), _d(_eqC), _d(_eqD));
      return (
        topTex: r'ax^3 + bx^2 + cx + d = 0',
        mainTex: cRes.tex,
        insert: cRes.insertText,
      );
    }
  }

  Widget _buildEquation(LearnColors c) {
    final res = _computeEquation();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _subTabs(c, ['Linear 2×2', 'Quadratic', 'Cubic']),
        const SizedBox(height: 10),
        _lcdBox(
          c,
          Column(children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Math.tex(res.topTex,
                  textStyle: TextStyle(fontSize: 13.5, color: c.textSecondary)),
            ),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Math.tex(res.mainTex,
                  textStyle: TextStyle(fontSize: 18, color: c.textPrimary)),
            ),
          ]),
        ),
        const SizedBox(height: 10),
        if (_sub == 0) ...[
          Row(children: [
            Expanded(child: _field(c, _lin[0], 'a₁')),
            const SizedBox(width: 6),
            Expanded(child: _field(c, _lin[1], 'b₁')),
            const SizedBox(width: 6),
            Expanded(child: _field(c, _lin[2], 'c₁')),
          ]),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(child: _field(c, _lin[3], 'a₂')),
            const SizedBox(width: 6),
            Expanded(child: _field(c, _lin[4], 'b₂')),
            const SizedBox(width: 6),
            Expanded(child: _field(c, _lin[5], 'c₂')),
          ]),
        ] else ...[
          Row(children: [
            Expanded(child: _field(c, _eqA, 'a=')),
            const SizedBox(width: 6),
            Expanded(child: _field(c, _eqB, 'b=')),
            const SizedBox(width: 6),
            Expanded(child: _field(c, _eqC, 'c=')),
            if (_sub == 2) ...[
              const SizedBox(width: 6),
              Expanded(child: _field(c, _eqD, 'd=')),
            ],
          ]),
        ],
      ],
    );
  }

  // ==================== APP 7: INEQUALITY ====================

  Widget _buildInequality(LearnColors c) {
    final res = ProCalcSolvers.solveQuadraticInequality(
        _d(_eqA), _d(_eqB), _d(_eqC), _ineqOp);
    final opTex = switch (_ineqOp) { '>=' => r'\ge', '<=' => r'\le', _ => _ineqOp };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          for (final op in ['>', '>=', '<', '<='])
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: GestureDetector(
                  onTap: () => setState(() => _ineqOp = op),
                  child: Container(
                    height: 34,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: _ineqOp == op ? c.secondaryBlue : c.surface,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                          color: _ineqOp == op ? c.secondaryBlue : c.border),
                    ),
                    child: Math.tex(
                      op == '>=' ? r'\ge 0' : (op == '<=' ? r'\le 0' : '$op 0'),
                      textStyle: TextStyle(
                        fontSize: 13,
                        color: _ineqOp == op ? Colors.white : c.textPrimary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ]),
        const SizedBox(height: 10),
        _lcdBox(
          c,
          Column(children: [
            Math.tex(
              '${ProCalcSolvers.fmt(_d(_eqA))}x^2+(${ProCalcSolvers.fmt(_d(_eqB))})x+(${ProCalcSolvers.fmt(_d(_eqC))}) $opTex 0',
              textStyle: TextStyle(fontSize: 14, color: c.textSecondary),
            ),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Math.tex(res.tex,
                  textStyle: TextStyle(fontSize: 18, color: c.textPrimary)),
            ),
          ]),
        ),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: _field(c, _eqA, 'a=')),
          const SizedBox(width: 6),
          Expanded(child: _field(c, _eqB, 'b=')),
          const SizedBox(width: 6),
          Expanded(child: _field(c, _eqC, 'c=')),
        ]),
      ],
    );
  }

  // ==================== APP 8: CALCULUS (Int / f' / f'' / Sum / Prod) ====================

  ({String tex, String insert}) _computeCalculus() {
    final fx = _calcFx.text.trim();
    final fxTex = MathExpressionRenderer.toTexSource(fx);
    if (fx.isEmpty) return (tex: '0', insert: '0');
    if (_sub == 0) {
      final a = _d(_calcLo), b = _d(_calcHi);
      const n = 100;
      final h = (b - a) / n;
      double sum = 0;
      for (int i = 0; i <= n; i++) {
        final y = _evalFxAt(fx, a + i * h);
        if (y == null) return (tex: r'\text{Error}', insert: '0');
        sum += ((i == 0 || i == n) ? 1 : (i.isOdd ? 4 : 2)) * y;
      }
      final val = sum * h / 3;
      return (
        tex: '\\int_{${ProCalcSolvers.fmt(a)}}^{${ProCalcSolvers.fmt(b)}} ($fxTex)\\,dx = ${ProCalcSolvers.fmt(val)}',
        insert: ProCalcSolvers.fmt(val),
      );
    } else if (_sub == 1) {
      final x0 = _d(_calcX0);
      const h = 1e-5;
      final yp = _evalFxAt(fx, x0 + h), ym = _evalFxAt(fx, x0 - h);
      if (yp == null || ym == null) return (tex: r'\text{Error}', insert: '0');
      final d1 = (yp - ym) / (2 * h);
      return (
        tex: '\\left.\\frac{d}{dx}($fxTex)\\right|_{x=${ProCalcSolvers.fmt(x0)}} = ${ProCalcSolvers.fmt(d1)}',
        insert: ProCalcSolvers.fmt(d1),
      );
    } else if (_sub == 2) {
      final x0 = _d(_calcX0);
      const h = 1e-4;
      final yp = _evalFxAt(fx, x0 + h), y0 = _evalFxAt(fx, x0), ym = _evalFxAt(fx, x0 - h);
      if (yp == null || y0 == null || ym == null) return (tex: r'\text{Error}', insert: '0');
      final d2 = (yp - 2 * y0 + ym) / (h * h);
      return (
        tex: '\\left.\\frac{d^2}{dx^2}($fxTex)\\right|_{x=${ProCalcSolvers.fmt(x0)}} = ${ProCalcSolvers.fmt(d2)}',
        insert: ProCalcSolvers.fmt(d2),
      );
    } else {
      final a = _d(_calcLo).round(), b = _d(_calcHi).round();
      final isSum = _sub == 3;
      double acc = isSum ? 0 : 1;
      for (int k = a; k <= b && k <= a + 200; k++) {
        final y = _evalFxAt(fx, k.toDouble());
        if (y == null) return (tex: r'\text{Error}', insert: '0');
        acc = isSum ? acc + y : acc * y;
      }
      final sym = isSum ? r'\sum' : r'\prod';
      return (
        tex: '${sym}_{x=$a}^{$b} ($fxTex) = ${ProCalcSolvers.fmt(acc)}',
        insert: ProCalcSolvers.fmt(acc),
      );
    }
  }

  Widget _buildCalculus(LearnColors c) {
    final res = _computeCalculus();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _subTabs(c, ['Integral ∫', "f'(x)", "f''(x)", 'Sum ∑', 'Prod ∏']),
        const SizedBox(height: 10),
        _lcdBox(
          c,
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Math.tex(
              res.tex,
              mathStyle: MathStyle.display,
              textStyle: TextStyle(fontSize: 17, color: c.textPrimary),
              onErrorFallback: (_) => Text(res.insert,
                  style: TextStyle(fontSize: 18, color: c.textPrimary)),
            ),
          ),
        ),
        const SizedBox(height: 10),
        _field(c, _calcFx, 'f(x)=', isText: true),
        const SizedBox(height: 8),
        if (_sub == 1 || _sub == 2)
          _field(c, _calcX0, 'x =')
        else
          Row(children: [
            Expanded(child: _field(c, _calcLo, 'a =')),
            const SizedBox(width: 8),
            Expanded(child: _field(c, _calcHi, 'b =')),
          ]),
      ],
    );
  }

  // ==================== APP 9: STATISTICS & REGRESSION ====================

  ({String topTex, String subTex, String insert}) _computeStats() {
    List<double> parseList(String raw) => raw
        .split(RegExp(r'[\s,;]+'))
        .map((s) => double.tryParse(s.trim()))
        .whereType<double>()
        .toList();
    final xs = parseList(_statX.text);
    if (xs.isEmpty) return (topTex: 'n = 0', subTex: '', insert: '0');

    if (_sub == 0) {
      final n = xs.length;
      final sum = xs.reduce((a, b) => a + b);
      final mean = sum / n;
      final ss = xs.map((v) => (v - mean) * (v - mean)).reduce((a, b) => a + b);
      final popSd = math.sqrt(ss / n);
      final sampSd = n > 1 ? math.sqrt(ss / (n - 1)) : 0.0;
      final sorted = List<double>.from(xs)..sort();
      final med = n.isOdd
          ? sorted[n ~/ 2]
          : (sorted[n ~/ 2 - 1] + sorted[n ~/ 2]) / 2;
      return (
        topTex: 'n=$n,\\; \\bar{x}=${ProCalcSolvers.fmt(mean)},\\; \\mathrm{Med}=${ProCalcSolvers.fmt(med)}',
        subTex: '\\sigma=${ProCalcSolvers.fmt(popSd)},\\; s=${ProCalcSolvers.fmt(sampSd)}',
        insert: ProCalcSolvers.fmt(mean),
      );
    } else {
      final ys = parseList(_statY.text);
      final n = math.min(xs.length, ys.length);
      if (n < 2) return (topTex: r'\text{Need } \ge 2 \text{ pairs}', subTex: '', insert: '0');
      final mx = xs.take(n).reduce((a, b) => a + b) / n;
      final my = ys.take(n).reduce((a, b) => a + b) / n;
      double sxy = 0, sxx = 0, syy = 0;
      for (int i = 0; i < n; i++) {
        sxy += (xs[i] - mx) * (ys[i] - my);
        sxx += (xs[i] - mx) * (xs[i] - mx);
        syy += (ys[i] - my) * (ys[i] - my);
      }
      final b = sxx > 1e-12 ? sxy / sxx : 0.0;
      final a = my - b * mx;
      final r = (sxx * syy) > 1e-12 ? sxy / math.sqrt(sxx * syy) : 0.0;
      return (
        topTex: 'y = ${ProCalcSolvers.fmt(a)} + ${ProCalcSolvers.fmt(b)}x',
        subTex: 'r = ${ProCalcSolvers.fmt(r)},\\; r^2 = ${ProCalcSolvers.fmt(r * r)}',
        insert: ProCalcSolvers.fmt(r),
      );
    }
  }

  Widget _buildStatistics(LearnColors c) {
    final res = _computeStats();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _subTabs(c, ['1-Var Stats', 'Linear Regression']),
        const SizedBox(height: 10),
        _lcdBox(
          c,
          Column(children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Math.tex(res.topTex,
                  textStyle: TextStyle(fontSize: 16.5, color: c.textPrimary)),
            ),
            if (res.subTex.isNotEmpty) ...[
              const SizedBox(height: 6),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Math.tex(res.subTex,
                    textStyle: TextStyle(fontSize: 14, color: c.secondaryBlue)),
              ),
            ],
          ]),
        ),
        const SizedBox(height: 10),
        _field(c, _statX, 'x =', isText: true),
        if (_sub == 1) ...[
          const SizedBox(height: 8),
          _field(c, _statY, 'y =', isText: true),
        ],
      ],
    );
  }

  // ==================== APP 10: DISTRIBUTION (Normal / Binomial / Poisson) ====================

  ({String topTex, String subTex, String insert}) _computeDistribution() {
    final x = _d(_distX);
    final p1 = _d(_distP1);
    final p2 = _d(_distP2);
    if (_sub == 0) {
      final mu = p1, sig = p2 <= 0 ? 1.0 : p2;
      final cdf = ProCalcSolvers.normalCdf(x, mu, sig);
      final pdf = ProCalcSolvers.normalPdf(x, mu, sig);
      return (
        topTex: 'P(X\\le ${ProCalcSolvers.fmt(x)}) = ${ProCalcSolvers.fmt(cdf)}',
        subTex: 'f(x) = ${ProCalcSolvers.fmt(pdf)},\\; P(X>${ProCalcSolvers.fmt(x)}) = ${ProCalcSolvers.fmt(1 - cdf)}',
        insert: ProCalcSolvers.fmt(cdf),
      );
    } else if (_sub == 1) {
      final k = x.round(), n = p1.round().clamp(1, 100);
      final p = p2.clamp(0.0, 1.0);
      final pmf = ProCalcSolvers.binomialPmf(k, n, p);
      final cdf = ProCalcSolvers.binomialCdf(k, n, p);
      return (
        topTex: 'P(X=$k) = ${ProCalcSolvers.fmt(pmf)}',
        subTex: 'P(X\\le $k) = ${ProCalcSolvers.fmt(cdf)}',
        insert: ProCalcSolvers.fmt(pmf),
      );
    } else {
      final k = x.round(), lam = p1 <= 0 ? 1.0 : p1;
      final pmf = ProCalcSolvers.poissonPmf(k, lam);
      final cdf = ProCalcSolvers.poissonCdf(k, lam);
      return (
        topTex: 'P(X=$k) = ${ProCalcSolvers.fmt(pmf)}',
        subTex: 'P(X\\le $k) = ${ProCalcSolvers.fmt(cdf)}',
        insert: ProCalcSolvers.fmt(pmf),
      );
    }
  }

  Widget _buildDistribution(LearnColors c) {
    final res = _computeDistribution();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _subTabs(c, ['Normal', 'Binomial', 'Poisson'], onChange: () {
          if (_sub == 0) {
            _distX.text = '1.96'; _distP1.text = '0'; _distP2.text = '1';
          } else if (_sub == 1) {
            _distX.text = '3'; _distP1.text = '10'; _distP2.text = '0.5';
          } else {
            _distX.text = '2'; _distP1.text = '3';
          }
        }),
        const SizedBox(height: 10),
        _lcdBox(
          c,
          Column(children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Math.tex(res.topTex,
                  textStyle: TextStyle(fontSize: 17, color: c.textPrimary)),
            ),
            const SizedBox(height: 6),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Math.tex(res.subTex,
                  textStyle: TextStyle(fontSize: 13.5, color: c.secondaryBlue)),
            ),
          ]),
        ),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: _field(c, _distX, _sub == 0 ? 'x=' : 'k=')),
          const SizedBox(width: 6),
          Expanded(
              child: _field(
                  c, _distP1, _sub == 0 ? 'μ=' : (_sub == 1 ? 'n=' : 'λ='))),
          if (_sub != 2) ...[
            const SizedBox(width: 6),
            Expanded(child: _field(c, _distP2, _sub == 0 ? 'σ=' : 'p=')),
          ],
        ]),
      ],
    );
  }

  // ==================== APP 11: TABLE f(x) ====================

  Widget _buildTable(LearnColors c) {
    final start = _d(_tblStart);
    final end = _d(_tblEnd);
    final step = _d(_tblStep).abs() < 1e-6 ? 1.0 : _d(_tblStep).abs();
    final rows = <(double x, double? y)>[];
    for (double x = start; x <= end + 1e-9 && rows.length < 12; x += step) {
      rows.add((x, _evalFxAt(_tblFx.text.trim(), x)));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _field(c, _tblFx, 'f(x)=', isText: true),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(child: _field(c, _tblStart, 'Start')),
          const SizedBox(width: 6),
          Expanded(child: _field(c, _tblEnd, 'End')),
          const SizedBox(width: 6),
          Expanded(child: _field(c, _tblStep, 'Step')),
        ]),
        const SizedBox(height: 10),
        _lcdBox(
          c,
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 170),
            child: SingleChildScrollView(
              child: Column(
                children: [
                  Row(children: [
                    Expanded(
                        child: Text('x',
                            style: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: c.secondaryBlue))),
                    Expanded(
                        child: Text('f(x)',
                            textAlign: TextAlign.right,
                            style: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: c.secondaryBlue))),
                  ]),
                  Divider(color: c.border, height: 10),
                  for (final r in rows)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(children: [
                        Expanded(
                            child: Text(ProCalcSolvers.fmt(r.$1),
                                style: TextStyle(
                                    fontFamily: 'monospace',
                                    color: c.textSecondary))),
                        Expanded(
                            child: Text(
                                r.$2 != null ? ProCalcSolvers.fmt(r.$2!) : '—',
                                textAlign: TextAlign.right,
                                style: TextStyle(
                                    fontFamily: 'monospace',
                                    fontWeight: FontWeight.w700,
                                    color: c.textPrimary))),
                      ]),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  // ==================== APP 12: UNIT CONVERTER ====================

  Widget _buildUnits(LearnColors c) {
    final cats = _unitLists.keys.toList();
    final units = _unitLists[_unitCat]!;
    if (!units.contains(_unitFrom)) _unitFrom = units.first;
    if (!units.contains(_unitTo)) _unitTo = units.length > 1 ? units[1] : units.first;
    final out = ProCalcSolvers.convertUnit(_d(_unitVal), _unitCat, _unitFrom, _unitTo);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final cat in cats)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: GestureDetector(
                  onTap: () => setState(() {
                    _unitCat = cat;
                    _unitFrom = _unitLists[cat]!.first;
                    _unitTo = _unitLists[cat]![1];
                  }),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: _unitCat == cat ? c.secondaryBlue : c.surface,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                          color: _unitCat == cat ? c.secondaryBlue : c.border),
                    ),
                    child: Text(cat,
                        style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: _unitCat == cat
                                ? Colors.white
                                : c.textSecondary)),
                  ),
                ),
              ),
          ]),
        ),
        const SizedBox(height: 10),
        _lcdBox(
          c,
          Align(
            alignment: Alignment.centerRight,
            child: Text(
              '${ProCalcSolvers.fmt(out)} $_unitTo',
              style: TextStyle(
                fontFamily: FontRegistry.mathematical.fontFamily,
                fontSize: 22,
                fontWeight: FontWeight.w700,
                color: c.textPrimary,
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        _field(c, _unitVal, 'Value ='),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: DropdownButtonFormField<String>(
              value: _unitFrom,
              dropdownColor: c.surface,
              decoration: InputDecoration(
                labelText: 'From',
                isDense: true,
                filled: true,
                fillColor: c.surface,
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10)),
              ),
              items: [
                for (final u in units)
                  DropdownMenuItem(value: u, child: Text(u)),
              ],
              onChanged: (v) => setState(() => _unitFrom = v ?? _unitFrom),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: DropdownButtonFormField<String>(
              value: _unitTo,
              dropdownColor: c.surface,
              decoration: InputDecoration(
                labelText: 'To',
                isDense: true,
                filled: true,
                fillColor: c.surface,
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10)),
              ),
              items: [
                for (final u in units)
                  DropdownMenuItem(value: u, child: Text(u)),
              ],
              onChanged: (v) => setState(() => _unitTo = v ?? _unitTo),
            ),
          ),
        ]),
      ],
    );
  }

  // ==================== BUILD ====================

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    final isDark = c.isDark;
    final isMs = widget.lang == 'ms';

    final appTitle = switch (_app) {
      _CalcApp.menu || _CalcApp.calculate => 'MENU',
      _CalcApp.complex => 'Complex',
      _CalcApp.baseN => 'Base-N',
      _CalcApp.matrix => 'Matrix',
      _CalcApp.vector => 'Vector',
      _CalcApp.equation => 'Equation',
      _CalcApp.inequality => 'Inequality',
      _CalcApp.calculus => 'Calculus',
      _CalcApp.statistics => 'Statistics',
      _CalcApp.distribution => 'Dist',
      _CalcApp.table => 'Table',
      _CalcApp.units => 'Units',
    };

    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.isModal)
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(
                  color: c.border,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),

          // Single Uncluttered Top Bar
          Row(
            children: [
              GestureDetector(
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() {
                    _app = _app == _CalcApp.menu
                        ? _CalcApp.calculate
                        : _CalcApp.menu;
                  });
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 120),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: _app == _CalcApp.menu
                        ? c.secondaryBlue
                        : (isDark
                            ? const Color(0xFF1C2331)
                            : const Color(0xFFE5EAF2)),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color:
                          _app == _CalcApp.menu ? c.secondaryBlue : c.border,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _app == _CalcApp.menu
                            ? Icons.close_rounded
                            : Icons.grid_view_rounded,
                        size: 13,
                        color: _app == _CalcApp.menu
                            ? Colors.white
                            : c.textPrimary,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        appTitle,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: _app == _CalcApp.menu
                              ? Colors.white
                              : c.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (_app == _CalcApp.calculate) ...[
                const SizedBox(width: 6),
                GestureDetector(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _shift = !_shift);
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 120),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: _shift
                          ? const Color(0xFFF0A52B)
                          : (isDark
                              ? const Color(0xFF1C2331)
                              : const Color(0xFFE5EAF2)),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: _shift ? const Color(0xFFF0A52B) : c.border,
                      ),
                    ),
                    child: Text(
                      'SHIFT',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color:
                            _shift ? const Color(0xFF121008) : c.textSecondary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                GestureDetector(
                  onTap: () => _moveCursor(-1),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF1C2331)
                          : const Color(0xFFE5EAF2),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: c.border),
                    ),
                    child: Icon(Icons.chevron_left_rounded,
                        size: 15, color: c.textPrimary),
                  ),
                ),
                const SizedBox(width: 4),
                GestureDetector(
                  onTap: () => _moveCursor(1),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF1C2331)
                          : const Color(0xFFE5EAF2),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: c.border),
                    ),
                    child: Icon(Icons.chevron_right_rounded,
                        size: 15, color: c.textPrimary),
                  ),
                ),
              ],
              if (_app == _CalcApp.calculate ||
                  _app == _CalcApp.complex ||
                  _app == _CalcApp.vector ||
                  _app == _CalcApp.calculus) ...[
                const SizedBox(width: 6),
                GestureDetector(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() {
                      _useDegrees = !_useDegrees;
                      _liveEvaluate();
                    });
                  },
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF1C2331)
                          : const Color(0xFFE5EAF2),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: c.border),
                    ),
                    child: Text(
                      _useDegrees ? 'DEG' : 'RAD',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: c.secondaryBlue,
                      ),
                    ),
                  ),
                ),
              ],
              const Spacer(),
              if (widget.onInsertResult != null && _app != _CalcApp.menu)
                GestureDetector(
                  onTap: _insertResult,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    decoration: BoxDecoration(
                      color: const Color(0xFF123C8A),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.check_rounded,
                            size: 14, color: Colors.white),
                        const SizedBox(width: 4),
                        Text(
                          isMs ? 'Guna' : 'Insert',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),

          switch (_app) {
            _CalcApp.menu => _buildMenu(c),
            _CalcApp.calculate => _buildCalculate(c),
            _CalcApp.complex => _buildComplex(c),
            _CalcApp.baseN => _buildBaseN(c),
            _CalcApp.matrix => _buildMatrix(c),
            _CalcApp.vector => _buildVector(c),
            _CalcApp.equation => _buildEquation(c),
            _CalcApp.inequality => _buildInequality(c),
            _CalcApp.calculus => _buildCalculus(c),
            _CalcApp.statistics => _buildStatistics(c),
            _CalcApp.distribution => _buildDistribution(c),
            _CalcApp.table => _buildTable(c),
            _CalcApp.units => _buildUnits(c),
          },
        ],
      ),
    );
  }
}
