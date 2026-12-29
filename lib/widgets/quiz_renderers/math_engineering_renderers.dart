import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import '../formatted_study_text.dart';
import '../math_equation_editor.dart';
import '../math_expression_renderer.dart';
import '../scientific_calculator_sheet.dart';
import 'quiz_renderer_base.dart';

/// Category E (29-35): Math, Science & Engineering Renderers.
/// Types: numerical, show_your_working, formula_selection, unit_conversion,
/// equation_balancing, fault_diagnosis, simulation_based.
class MathEngineeringRenderer extends StatelessWidget {
  final QuizRendererProps props;
  const MathEngineeringRenderer({super.key, required this.props});

  @override
  Widget build(BuildContext context) {
    final typeId = props.question.effectiveCanonicalTypeId;
    switch (typeId) {
      case 'show_your_working':
        return _ShowYourWorkingRenderer(props: props);
      case 'structured_problem_solving':
        return _StructuredProblemSolvingRenderer(props: props);
      case 'formula_selection':
        return _FormulaSelectionRenderer(props: props);
      case 'unit_conversion':
        return _UnitConversionRenderer(props: props);
      case 'equation_balancing':
        return _EquationBalancingRenderer(props: props);
      case 'fault_diagnosis':
        return _FaultDiagnosisRenderer(props: props);
      case 'simulation_based':
        return _SimulationBasedRenderer(props: props);
      case 'numerical':
      default:
        return _NumericalRenderer(props: props);
    }
  }
}

class _NumericalRenderer extends StatefulWidget {
  final QuizRendererProps props;
  const _NumericalRenderer({required this.props});

  @override
  State<_NumericalRenderer> createState() => _NumericalRendererState();
}

class _NumericalRendererState extends State<_NumericalRenderer> {
  late final TextEditingController _ctrl;
  bool _showInlineCalculator = true;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(
        text: widget.props.response['text']?.toString() ?? '');
  }

  @override
  void didUpdateWidget(covariant _NumericalRenderer oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextText = widget.props.response['text']?.toString() ?? '';
    if (nextText != _ctrl.text) {
      _ctrl.text = nextText;
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _applyAnswer(String val) {
    if (_ctrl.text != val) _ctrl.text = val;
    widget.props.onResponseChanged({
      ...widget.props.response,
      'text': val,
    });
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.props.colors;
    final tol = widget.props.question.numericTolerance;
    final unit = widget.props.question.unit;
    final calcPerm =
        widget.props.question.interactionData?['calculatorPermission']
                ?.toString() ??
            'allowed';
    final calcAllowed =
        calcPerm != 'not_allowed' && widget.props.question.shouldShowCalculator;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: tol != null
                  ? RendererBadge(
                      label: 'Tolerance: ±$tol${unit != null ? ' $unit' : ''}',
                      color: c.textMuted,
                      icon: Icons.tune_rounded,
                    )
                  : RendererBadge(
                      label: calcAllowed
                          ? widget.props.tr(
                              'Calculator allowed',
                              'Kalkulator dibenarkan',
                            )
                          : widget.props.tr(
                              'No calculator',
                              'Tanpa kalkulator',
                            ),
                      color: calcAllowed ? c.textMuted : c.warning,
                      icon: calcAllowed
                          ? Icons.calculate_outlined
                          : Icons.block_rounded,
                    ),
            ),
            if (calcAllowed && !widget.props.isLocked)
              GestureDetector(
                onTap: () => ScientificCalculatorSheet.show(
                  context,
                  colors: c,
                  lang: widget.props.lang,
                  onInsertResult: _applyAnswer,
                ),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(
                    color: c.surface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: c.border, width: 1.1),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.calculate_rounded,
                          size: 16, color: c.secondaryBlue),
                      const SizedBox(width: 6),
                      Text(
                        widget.props.tr('Calculator', 'Kalkulator'),
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: c.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        MathEquationEditor(
          initialValue: _ctrl.text,
          readOnly: widget.props.isLocked,
          colors: c,
          lang: widget.props.lang,
          hintText: unit != null ? 'Enter value ($unit)...' : '0.00 or 1/2',
          onChanged: (v) {
            if (_ctrl.text != v) _ctrl.text = v;
            widget.props.onResponseChanged({
              ...widget.props.response,
              'text': v,
            });
          },
        ),
      ],
    );
  }
}

class _ShowYourWorkingRenderer extends StatefulWidget {
  final QuizRendererProps props;
  const _ShowYourWorkingRenderer({required this.props});

  @override
  State<_ShowYourWorkingRenderer> createState() =>
      _ShowYourWorkingRendererState();
}

class _ShowYourWorkingRendererState extends State<_ShowYourWorkingRenderer> {
  static const List<String> _keys = [
    'formula',
    'substitution',
    'calculation',
    'final',
  ];

  static const List<(String tex, String insert, int back)> _quickMathKeys = [
    (r'\frac{\square}{\square}', '/', 0),
    (r'\sqrt{\square}', 'sqrt()', 1),
    (r'x^2', '^2', 0),
    (r'x^{\square}', '^', 0),
    (r'\times', '×', 0),
    (r'\div', '÷', 0),
    (r'\pm', '±', 0),
    (r'\pi', 'π', 0),
    (r'\theta', 'θ', 0),
    (r'\Omega', 'Ω', 0),
    (r'\mu', 'µ', 0),
    (r'^\circ', '°', 0),
  ];

  int _activeIdx = 0;
  bool _showMathKeys = false;
  List<TextEditingController>? _ctrls;
  List<FocusNode>? _nodes;

  void _ensureFields(Map<String, String> steps) {
    final ctrls = _ctrls ??= [];
    final nodes = _nodes ??= [];
    while (ctrls.length < _keys.length) {
      final idx = ctrls.length;
      ctrls.add(TextEditingController(text: steps[_keys[idx]] ?? ''));
      final fn = FocusNode();
      fn.addListener(() {
        if (fn.hasFocus && mounted && _activeIdx != idx) {
          setState(() => _activeIdx = idx);
        }
      });
      nodes.add(fn);
    }
    for (int i = 0; i < _keys.length; i++) {
      final target = steps[_keys[i]] ?? '';
      if (!nodes[i].hasFocus && ctrls[i].text != target) {
        ctrls[i].text = target;
      }
    }
  }

  @override
  void dispose() {
    for (final c in _ctrls ?? const <TextEditingController>[]) {
      c.dispose();
    }
    for (final n in _nodes ?? const <FocusNode>[]) {
      n.dispose();
    }
    super.dispose();
  }

  void _insertSymbol(
      Map<String, String> steps, String token, int cursorBack) {
    if (widget.props.isLocked || _ctrls == null) return;
    final idx = _activeIdx.clamp(0, _keys.length - 1);
    final ctrl = _ctrls![idx];
    final sel = ctrl.selection;
    final start = sel.isValid ? sel.start : ctrl.text.length;
    final end = sel.isValid ? sel.end : ctrl.text.length;
    final nextText = ctrl.text.replaceRange(start, end, token);
    final pos = (start + token.length - cursorBack).clamp(0, nextText.length);
    ctrl.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: pos),
    );
    final next = Map<String, String>.from(steps);
    next[_keys[idx]] = nextText;
    widget.props.onResponseChanged({
      ...widget.props.response,
      'steps': next,
      'text': next.values.where((s) => s.trim().isNotEmpty).join(' '),
    });
    _nodes?[idx].requestFocus();
  }

  void _openStepMathKeyboard(Map<String, String> steps) {
    if (widget.props.isLocked || _ctrls == null) return;
    InAppMathKeyboard.show(
      context,
      colors: widget.props.colors,
      onInsert: (token) => _insertSymbol(steps, token, 0),
      onBackspace: () {
        final idx = _activeIdx.clamp(0, _keys.length - 1);
        final ctrl = _ctrls![idx];
        if (ctrl.text.isEmpty) return;
        final sel = ctrl.selection;
        final pos = sel.isValid ? sel.start : ctrl.text.length;
        if (pos <= 0) return;
        final nextText = ctrl.text.replaceRange(pos - 1, pos, '');
        ctrl.value = TextEditingValue(
          text: nextText,
          selection: TextSelection.collapsed(offset: pos - 1),
        );
        final next = Map<String, String>.from(steps);
        next[_keys[idx]] = nextText;
        widget.props.onResponseChanged({
          ...widget.props.response,
          'steps': next,
          'text': next.values.where((s) => s.trim().isNotEmpty).join(' '),
        });
      },
      onMoveCursor: (delta) {
        final idx = _activeIdx.clamp(0, _keys.length - 1);
        final ctrl = _ctrls![idx];
        final pos =
            ctrl.selection.isValid ? ctrl.selection.start : ctrl.text.length;
        ctrl.selection = TextSelection.collapsed(
          offset: (pos + delta).clamp(0, ctrl.text.length),
        );
      },
      onSwitchToSystemKeyboard: () {
        final idx = _activeIdx.clamp(0, _keys.length - 1);
        _nodes?[idx].requestFocus();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final props = widget.props;
    final c = props.colors;
    final isDark = c.isDark;
    final steps = Map<String, String>.from(
      (props.response['steps'] as Map?)?.map(
            (k, v) => MapEntry(k.toString(), v.toString()),
          ) ??
          {},
    );
    _ensureFields(steps);

    final stages = [
      (
        key: 'formula',
        title: props.tr('FORMULA', 'FORMULA'),
        hint: props.tr('e.g. I = V / R', 'cth. I = V / R'),
      ),
      (
        key: 'substitution',
        title: props.tr('SUBSTITUTION', 'PENGGANTIAN'),
        hint: props.tr('e.g. I = 12 / 4', 'cth. I = 12 / 4'),
      ),
      (
        key: 'calculation',
        title: props.tr('WORKING', 'JALAN KERJA'),
        hint: props.tr(
            'Show intermediate steps...', 'Tunjukkan langkah pengiraan...'),
      ),
      (
        key: 'final',
        title: props.tr('FINAL ANSWER & UNIT', 'JAWAPAN AKHIR & UNIT'),
        hint: props.tr('e.g. 3 A', 'cth. 3 A'),
      ),
    ];

    final cardBg = isDark ? const Color(0xFF1D2432) : Colors.white;
    final cardBorder =
        isDark ? const Color(0xFF2E384A) : const Color(0xFFCBD5E1);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: RendererBadge(
                label: props.tr('Show all 4 working steps',
                    'Tunjukkan 4 langkah kerja'),
                color: c.textMuted,
                icon: Icons.format_list_numbered_rounded,
              ),
            ),
            if (!props.isLocked) ...[
              if (props.question.shouldShowMathKeyboard)
                GestureDetector(
                  onTap: () => _openStepMathKeyboard(steps),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: c.secondaryBlue,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Math.tex(
                      'f(x)',
                      textStyle: const TextStyle(
                        fontSize: 13,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              if (props.question.shouldShowMathKeyboard &&
                  props.question.shouldShowCalculator)
                const SizedBox(width: 6),
              if (props.question.shouldShowCalculator)
                GestureDetector(
                  onTap: () => ScientificCalculatorSheet.show(
                    context,
                    colors: c,
                    lang: props.lang,
                    onInsertResult: (val) {
                      final next = Map<String, String>.from(steps);
                      next['final'] = val;
                      _ctrls?[3].text = val;
                      props.onResponseChanged({
                        ...props.response,
                        'steps': next,
                        'text': next.values
                            .where((s) => s.trim().isNotEmpty)
                            .join(' '),
                      });
                    },
                  ),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: c.surface,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: c.border, width: 1.1),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.calculate_rounded,
                            size: 15, color: c.secondaryBlue),
                        const SizedBox(width: 5),
                        Text(
                          props.tr('Calc', 'Kalk'),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: c.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ],
        ),
        if (_showMathKeys && !props.isLocked) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF141820) : const Color(0xFFE6ECF4),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                  color: isDark ? const Color(0xFF232B3A) : c.border),
            ),
            child: Column(
              children: [
                for (int r = 0; r < 2; r++) ...[
                  if (r > 0) const SizedBox(height: 6),
                  Row(
                    children: [
                      for (int col = 0; col < 6; col++) ...[
                        if (col > 0) const SizedBox(width: 5),
                        Expanded(
                          child: GestureDetector(
                            onTap: () {
                              final k = _quickMathKeys[r * 6 + col];
                              _insertSymbol(steps, k.$2, k.$3);
                            },
                            child: Container(
                              height: 36,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: isDark
                                    ? const Color(0xFF1E2532)
                                    : Colors.white,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: isDark
                                      ? const Color(0xFF2C3445)
                                      : const Color(0xFFD5DCE6),
                                ),
                              ),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Math.tex(
                                  _quickMathKeys[r * 6 + col].$1,
                                  textStyle: TextStyle(
                                    fontSize: 13,
                                    color: c.textPrimary,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        for (int i = 0; i < stages.length; i++)
          Builder(builder: (context) {
            final stage = stages[i];
            final val = steps[stage.key] ?? '';
            final filled = val.trim().isNotEmpty;
            final isFocused = !props.isLocked && _activeIdx == i;
            final isFinal = stage.key == 'final';
            final hasMath = filled &&
                RegExp(r'[/^_=×÷−±≤≥≠≈∝∞°πθαβγλωΩΔΦρηµ∠∑∫∂→⇌↑↓]|\b(sqrt|sin|cos|tan|log|ln|abs)\(')
                    .hasMatch(val);

            Color borderCol = isFocused ? c.secondaryBlue : cardBorder;
            Color badgeBg =
                (filled || isFocused) ? c.secondaryBlue : c.surfaceElevated;
            Color badgeFg =
                (filled || isFocused) ? Colors.white : c.textSecondary;
            if (props.isLocked && isFinal && props.evaluation != null) {
              final ok = props.evaluation!.isCorrect;
              borderCol = ok ? c.success : c.danger;
              badgeBg = ok ? c.success : c.danger;
              badgeFg = Colors.white;
            }

            return Padding(
              padding: EdgeInsets.only(bottom: i < stages.length - 1 ? 10 : 0),
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: borderCol,
                    width: (isFocused || (props.isLocked && isFinal))
                        ? 1.8
                        : 1.1,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 22,
                          height: 22,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: badgeBg,
                            shape: BoxShape.circle,
                          ),
                          child: Text(
                            '${i + 1}',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: badgeFg,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          stage.title,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.6,
                            color: c.textMuted,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: _ctrls![i],
                      focusNode: _nodes![i],
                      enabled: !props.isLocked,
                      maxLines: stage.key == 'calculation' ? 2 : 1,
                      onChanged: (v) {
                        final next = Map<String, String>.from(steps);
                        next[stage.key] = v;
                        props.onResponseChanged({
                          ...props.response,
                          'steps': next,
                          'text': next.values
                              .where((s) => s.trim().isNotEmpty)
                              .join(' '),
                        });
                      },
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: c.textPrimary,
                      ),
                      decoration: InputDecoration(
                        hintText: stage.hint,
                        hintStyle: TextStyle(
                          fontSize: 13.5,
                          color: c.textMuted.withValues(alpha: 0.65),
                        ),
                        border: InputBorder.none,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(vertical: 4),
                      ),
                    ),
                    if (hasMath) ...[
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF10141B)
                              : const Color(0xFFE6ECF4),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: MathExpressionRenderer(
                            expression: val.trim(),
                            colors: c,
                            displayMode: false,
                            fontSize: 16,
                            textColor: c.secondaryBlue,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }
}

class _FormulaSelectionRenderer extends StatelessWidget {
  final QuizRendererProps props;
  const _FormulaSelectionRenderer({required this.props});

  @override
  Widget build(BuildContext context) {
    final c = props.colors;
    final opts = props.question.localizedOptions(props.lang);
    final selected = props.response['selectedIndex'] as int?;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RendererBadge(
          label: props.tr('Select the correct governing formula',
              'Pilih formula yang tepat'),
          color: c.accent,
          icon: Icons.science_outlined,
        ),
        const SizedBox(height: 10),
        for (int i = 0; i < opts.length; i++)
          SelectableOptionTile(
            colors: c,
            badgeText: 'ƒ${i + 1}',
            text: opts[i],
            selected: selected == i,
            isLocked: props.isLocked,
            isCorrectHighlight: props.isLocked
                ? (i == props.question.correctOptionIndex)
                : null,
            onTap: () => props.onResponseChanged({
              ...props.response,
              'selectedIndex': i,
            }),
          ),
      ],
    );
  }
}

class _UnitConversionRenderer extends StatelessWidget {
  final QuizRendererProps props;
  const _UnitConversionRenderer({required this.props});

  @override
  Widget build(BuildContext context) {
    final c = props.colors;
    final targetUnit = props.question.unit ??
        props.question.interactionData?['targetUnit']?.toString() ??
        'm';
    final unitOptions =
        (props.question.interactionData?['unitChoices'] as List?)
                ?.map((e) => e.toString())
                .toList() ??
            [targetUnit, 'mm', 'cm', 'km', 'V', 'mV', 'kV', 'A', 'mA'];
    final uniqueUnits = unitOptions.toSet().toList();
    final currentUnit = props.response['unit']?.toString() ?? targetUnit;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RendererCard(
          colors: c,
          child: Text(
            'SI Reference: kilo (10³) • milli (10⁻³) • micro (10⁻⁶)',
            style: TextStyle(fontSize: 12.5, color: c.textSecondary),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              flex: 2,
              child: TextFormField(
                key: ValueKey('uc_val_${props.question.id}'),
                initialValue: props.response['text']?.toString() ?? '',
                enabled: !props.isLocked,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                onChanged: (v) => props.onResponseChanged({
                  ...props.response,
                  'text': v,
                  'unit': currentUnit,
                }),
                decoration: InputDecoration(
                  labelText: props.tr('Converted value', 'Nilai ditukar'),
                  filled: true,
                  fillColor: c.surface,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: DropdownButtonFormField<String>(
                value: uniqueUnits.contains(currentUnit)
                    ? currentUnit
                    : uniqueUnits.first,
                decoration: InputDecoration(
                  labelText: 'Unit',
                  filled: true,
                  fillColor: c.surface,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                items: [
                  for (final u in uniqueUnits)
                    DropdownMenuItem(value: u, child: Text(u)),
                ],
                onChanged: props.isLocked
                    ? null
                    : (u) {
                        if (u == null) return;
                        props.onResponseChanged({
                          ...props.response,
                          'unit': u,
                        });
                      },
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _EquationBalancingRenderer extends StatelessWidget {
  final QuizRendererProps props;
  const _EquationBalancingRenderer({required this.props});

  /// Formats a chemical/math term (e.g. "H₂O", "Fe2O3", "O₂") as crisp upright
  /// KaTeX (`\mathrm{H}_{2}\mathrm{O}`).
  static String _termToChemTex(String raw) {
    final cleaned = raw
        .replaceAll(RegExp(r'^[→⇌=]\s*|^->\s*'), '')
        .trim();
    if (cleaned.isEmpty) return r'\square';
    if (cleaned.contains(r'\')) return cleaned;
    final withSub = MathExpressionRenderer.toTexSource(cleaned)
        .replaceAllMapped(RegExp(r'([A-Za-z])(\d+)'), (m) => '${m[1]}_{${m[2]}}');
    return '\\mathrm{$withSub}';
  }

  @override
  Widget build(BuildContext context) {
    final c = props.colors;
    final isDark = c.isDark;
    final rawTerms = (props.question.interactionData?['terms'] as List?)
            ?.map((e) => e.toString())
            .toList() ??
        const ['H₂', 'O₂', '→ H₂O'];

    final arrowIdxRaw = rawTerms.indexWhere(
      (t) =>
          t.trim().startsWith('→') ||
          t.trim().startsWith('->') ||
          t.trim().startsWith('⇌'),
    );
    final reactantCount =
        (props.question.interactionData?['reactantCount'] as num?)?.toInt() ??
            (arrowIdxRaw > 0 ? arrowIdxRaw : (rawTerms.length > 1 ? rawTerms.length - 1 : 1));
    final cleanTerms = rawTerms
        .map((t) => t.replaceAll(RegExp(r'^[→⇌=]\s*|^->\s*'), '').trim())
        .toList();

    final coeffs = List<int>.generate(
      cleanTerms.length,
      (i) {
        final list = props.response['coefficients'] as List?;
        return (list != null && i < list.length)
            ? (list[i] as num).toInt()
            : 1;
      },
    );

    final expectedList =
        (props.question.interactionData?['expectedCoefficients'] as List?)
            ?.map((e) => (e as num).toInt())
            .toList();
    final sepRaw =
        props.question.interactionData?['separator']?.toString().trim() ?? '→';
    final sepTex = sepRaw == '='
        ? '='
        : (sepRaw == '⇌' ? r'\rightleftharpoons' : r'\rightarrow');
    final leftLabel =
        props.question.interactionData?['leftLabel']?.toString().trim() ??
            props.tr('LEFT SIDE', 'SEBELAH KIRI');
    final rightLabel =
        props.question.interactionData?['rightLabel']?.toString().trim() ??
            props.tr('RIGHT SIDE', 'SEBELAH KANAN');

    // Build live KaTeX equation string with color-coded coefficients
    final eqParts = <String>[];
    for (int i = 0; i < cleanTerms.length; i++) {
      if (i > 0) {
        eqParts.add(i == reactantCount ? sepTex : '+');
      }
      String colHex = '#3898EC';
      if (props.isLocked && expectedList != null && i < expectedList.length) {
        colHex = coeffs[i] == expectedList[i] ? '#27B86A' : '#E24B3C';
      }
      eqParts.add('{\\color{$colHex}${coeffs[i]}}\\,${_termToChemTex(cleanTerms[i])}');
    }
    final liveTex = eqParts.join(' ');

    void updateCoeff(int idx, int nextVal) {
      final next = List<int>.from(coeffs);
      next[idx] = nextVal.clamp(1, 12);
      props.onResponseChanged({
        ...props.response,
        'coefficients': next,
      });
    }

    Widget buildTermCard(int i) {
      final isCorrect = props.isLocked &&
          expectedList != null &&
          i < expectedList.length &&
          coeffs[i] == expectedList[i];
      final isWrong = props.isLocked &&
          expectedList != null &&
          i < expectedList.length &&
          coeffs[i] != expectedList[i];

      final cardBg = isDark ? const Color(0xFF1D2432) : Colors.white;
      final lipCol = isDark ? const Color(0xFF121722) : const Color(0xFFD5DCE6);
      final borderCol = isCorrect
          ? const Color(0xFF27B86A)
          : isWrong
              ? const Color(0xFFE24B3C)
              : (isDark ? const Color(0xFF2D3748) : const Color(0xFFD5DCE6));
      final badgeBg = isCorrect
          ? const Color(0xFF27B86A)
          : isWrong
              ? const Color(0xFFE24B3C)
              : const Color(0xFF3898EC);

      return Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: borderCol,
            width: (isCorrect || isWrong) ? 2.0 : 1.1,
          ),
          boxShadow: [
            BoxShadow(
              color: lipCol,
              offset: const Offset(0, 2.5),
              blurRadius: 0,
            ),
          ],
        ),
        child: Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  Math.tex(
                    _termToChemTex(cleanTerms[i]),
                    textStyle: TextStyle(
                      fontSize: 18,
                      color: c.textPrimary,
                    ),
                  ),
                  if (isWrong && expectedList != null && i < expectedList.length) ...[
                    const SizedBox(width: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 2.5),
                      decoration: BoxDecoration(
                        color: const Color(0xFF27B86A).withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: const Color(0xFF27B86A).withValues(alpha: 0.5),
                        ),
                      ),
                      child: Text(
                        '${props.tr("Ans", "Jwp")}: ${expectedList[i]}',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF27B86A),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            // Tactile − [ n ] + stepper
            _StepperBtn(
              icon: Icons.remove_rounded,
              enabled: !props.isLocked && coeffs[i] > 1,
              isDark: isDark,
              onTap: () => updateCoeff(i, coeffs[i] - 1),
            ),
            Container(
              width: 38,
              height: 34,
              margin: const EdgeInsets.symmetric(horizontal: 8),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: badgeBg,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '${coeffs[i]}',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
            _StepperBtn(
              icon: Icons.add_rounded,
              enabled: !props.isLocked && coeffs[i] < 12,
              isDark: isDark,
              onTap: () => updateCoeff(i, coeffs[i] + 1),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Live Recessed KaTeX Equation Display
        RendererCard(
          colors: c,
          child: Column(
            children: [
              Text(
                props.tr('LIVE EQUATION', 'PERSAMAAN SEMASA'),
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.8,
                  color: c.textMuted,
                ),
              ),
              const SizedBox(height: 10),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Math.tex(
                  liveTex,
                  mathStyle: MathStyle.display,
                  textStyle: TextStyle(
                    fontSize: 21,
                    color: c.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        // Left side section
        Text(
          leftLabel.toUpperCase(),
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.7,
            color: c.textMuted,
          ),
        ),
        const SizedBox(height: 8),
        for (int i = 0; i < reactantCount && i < cleanTerms.length; i++)
          buildTermCard(i),
        if (reactantCount < cleanTerms.length) ...[
          const SizedBox(height: 6),
          Row(
            children: [
              Text(
                rightLabel.toUpperCase(),
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.7,
                  color: c.textMuted,
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                sepRaw == '=' ? Icons.drag_handle_rounded : Icons.arrow_forward_rounded,
                size: 14,
                color: c.textMuted,
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (int i = reactantCount; i < cleanTerms.length; i++)
            buildTermCard(i),
        ],
      ],
    );
  }
}

class _StepperBtn extends StatelessWidget {
  final IconData icon;
  final bool enabled;
  final bool isDark;
  final VoidCallback onTap;

  const _StepperBtn({
    required this.icon,
    required this.enabled,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final bg = isDark ? const Color(0xFF141A24) : const Color(0xFFEDF2F7);
    final bd = isDark ? const Color(0xFF2B3548) : const Color(0xFFCBD5E1);
    return GestureDetector(
      onTap: enabled ? onTap : null,
      child: Opacity(
        opacity: enabled ? 1.0 : 0.35,
        child: Container(
          width: 34,
          height: 34,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: bd),
          ),
          child: Icon(
            icon,
            size: 18,
            color: isDark ? Colors.white : const Color(0xFF1E293B),
          ),
        ),
      ),
    );
  }
}

class _FaultDiagnosisRenderer extends StatelessWidget {
  final QuizRendererProps props;
  const _FaultDiagnosisRenderer({required this.props});

  @override
  Widget build(BuildContext context) {
    final c = props.colors;
    final symptom =
        props.question.interactionData?['symptom']?.toString() ??
            props.tr('Observed Fault: Meter reads 0 A when switch is closed.',
                'Simptom Kerosakan: Meter menunjukkan 0 A apabila suis ditutup.');
    final opts = props.question.localizedOptions(props.lang);
    final selected = props.response['selectedIndex'] as int?;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RendererCard(
          colors: c,
          backgroundColor: c.warningSoft,
          borderColor: c.warning,
          child: Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: c.warning),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  symptom,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: c.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        for (int i = 0; i < opts.length; i++)
          SelectableOptionTile(
            colors: c,
            badgeText: String.fromCharCode(65 + i),
            text: opts[i],
            selected: selected == i,
            isLocked: props.isLocked,
            isCorrectHighlight: props.isLocked
                ? (i == props.question.correctOptionIndex)
                : null,
            onTap: () => props.onResponseChanged({
              ...props.response,
              'selectedIndex': i,
            }),
          ),
      ],
    );
  }
}

/// Multi-Subject Interactive Simulation Sandbox (`simulation_based`).
/// Supports 6 rich visual simulation modes for ANY subject:
/// - `circuit`: DC LED & Ohm's Law Circuit (glowing LED + live current flow)
/// - `projectile`: Physics Kinematics parabolic launch + target flag
/// - `wave`: Oscilloscope frequency & amplitude wave lab
/// - `chemistry`: Acid/Base pH beaker with Universal Indicator color spectrum
/// - `finance`: Economics Break-Even & Profit/Loss live graph
/// - `generic`: Universal custom-parameter formula gauge for any subject
class _SimulationBasedRenderer extends StatefulWidget {
  final QuizRendererProps props;
  const _SimulationBasedRenderer({required this.props});

  @override
  State<_SimulationBasedRenderer> createState() =>
      _SimulationBasedRendererState();
}

class _SimulationBasedRendererState extends State<_SimulationBasedRenderer> {
  String? _previewModeOverride;

  String get _mode {
    if (_previewModeOverride != null) return _previewModeOverride!;
    final raw =
        widget.props.question.interactionData?['simMode']?.toString().trim() ??
            'circuit';
    return raw.isEmpty ? 'circuit' : raw.toLowerCase();
  }

  Map<String, double> _defaultInputsForMode(String mode) {
    final initRaw =
        widget.props.question.interactionData?['initialValues'] as Map?;
    if (_previewModeOverride == null && initRaw != null && initRaw.isNotEmpty) {
      return initRaw.map((k, v) => MapEntry(k.toString(), (v as num).toDouble()));
    }
    switch (mode) {
      case 'projectile':
        return {'velocity': 20.0, 'angle': 45.0};
      case 'wave':
        return {'frequency': 3.0, 'amplitude': 2.5};
      case 'chemistry':
        return {'basePh': 2.0, 'dilution': 20.0};
      case 'finance':
        return {'price': 18.0, 'units': 40.0};
      case 'generic':
        return {'a': 10.0, 'b': 5.0};
      case 'circuit':
      default:
        return {'voltage': 12.0, 'resistance': 10.0};
    }
  }

  Map<String, double> _computeOutputs(String mode, Map<String, double> v) {
    switch (mode) {
      case 'projectile':
        final v0 = (v['velocity'] ?? 20.0).clamp(5.0, 35.0);
        final deg = (v['angle'] ?? 45.0).clamp(15.0, 75.0);
        final rad = deg * math.pi / 180.0;
        const g = 9.81;
        final range = (v0 * v0 * math.sin(2 * rad)) / g;
        final height = (v0 * v0 * math.sin(rad) * math.sin(rad)) / (2 * g);
        final time = (2 * v0 * math.sin(rad)) / g;
        return {'range': range, 'height': height, 'time': time};
      case 'wave':
        final f = (v['frequency'] ?? 3.0).clamp(1.0, 10.0);
        final amp = (v['amplitude'] ?? 2.5).clamp(0.5, 5.0);
        final period = 1.0 / f;
        return {'frequency': f, 'amplitude': amp, 'period': period};
      case 'chemistry':
        final basePh = (v['basePh'] ?? 2.0).clamp(1.0, 14.0);
        final dil = (v['dilution'] ?? 20.0).clamp(0.0, 100.0);
        // Dilution smoothly shifts pH toward neutral 7.0
        final factor = (dil / 120.0).clamp(0.0, 0.85);
        final effectivePh = basePh + (7.0 - basePh) * factor;
        return {'ph': effectivePh, 'volume': 50.0 + dil};
      case 'finance':
        final price = (v['price'] ?? 18.0).clamp(5.0, 50.0);
        final units = (v['units'] ?? 40.0).clamp(10.0, 200.0);
        final fixedCost = (widget.props.question.interactionData?['fixedCost']
                    as num?)
                ?.toDouble() ??
            600.0;
        final unitCost = (widget.props.question.interactionData?['unitCost']
                    as num?)
                ?.toDouble() ??
            8.0;
        final revenue = price * units;
        final totalCost = fixedCost + unitCost * units;
        final profit = revenue - totalCost;
        return {'profit': profit, 'revenue': revenue, 'cost': totalCost};
      case 'generic':
        final a = v['a'] ?? 10.0;
        final b = v['b'] ?? 5.0;
        final op = widget.props.question.interactionData?['formula']
                ?.toString()
                .toLowerCase() ??
            'mul';
        final out = switch (op) {
          'div' => b == 0 ? 0.0 : a / b,
          'add' => a + b,
          'sub' => a - b,
          _ => a * b,
        };
        return {'result': out};
      case 'circuit':
      default:
        final volt = (v['voltage'] ?? 12.0).clamp(1.0, 24.0);
        final res = (v['resistance'] ?? 10.0).clamp(1.0, 20.0);
        final current = volt / res;
        final power = volt * current;
        return {'current': current, 'power': power};
    }
  }

  void _emit(String mode, Map<String, double> nextValues) {
    final outputs = _computeOutputs(mode, nextValues);
    widget.props.onResponseChanged({
      ...widget.props.response,
      'simMode': mode,
      'simulationValues': nextValues,
      'simulationOutputs': outputs,
    });
  }

  @override
  Widget build(BuildContext context) {
    final props = widget.props;
    final c = props.colors;
    final isDark = c.isDark;
    final mode = _mode;
    final allowPreview =
        props.question.interactionData?['allowModePreview'] == true;

    final defaults = _defaultInputsForMode(mode);
    final savedMode = props.response['simMode']?.toString();
    final rawSimVals = (savedMode == null || savedMode == mode)
        ? (props.response['simulationValues'] as Map?)
        : null;
    final simValues = <String, double>{
      ...defaults,
      if (rawSimVals != null)
        ...rawSimVals.map((k, v) => MapEntry(k.toString(), (v as num).toDouble())),
    };
    final outputs = _computeOutputs(mode, simValues);

    // Resolve target goal for visual feedback
    final targetOutputs =
        (props.question.interactionData?['targetOutputs'] as Map?)?.map(
              (k, v) => MapEntry(k.toString(), (v as num).toDouble()),
            ) ??
            const <String, double>{};
    final tol = props.question.numericTolerance ?? 0.2;
    bool targetReached = false;
    String? targetSummary;
    if (_previewModeOverride == null && targetOutputs.isNotEmpty) {
      int hit = 0;
      for (final e in targetOutputs.entries) {
        final actual = outputs[e.key];
        if (actual != null && (actual - e.value).abs() <= tol) hit++;
      }
      targetReached = hit == targetOutputs.length;
      final first = targetOutputs.entries.first;
      final unitStr = switch (first.key) {
        'current' => 'A',
        'power' => 'W',
        'range' || 'height' => 'm',
        'ph' => 'pH',
        'profit' || 'revenue' => '\$',
        _ => '',
      };
      targetSummary =
          '${props.tr("Goal", "Sasaran")}: ${first.key} = ${first.value.toStringAsFixed(2)}${unitStr.isNotEmpty ? ' $unitStr' : ''}';
    }

    final formulaTex = switch (mode) {
      'projectile' => r'R = \frac{v_0^2 \sin(2\theta)}{g}',
      'wave' => r'T = \frac{1}{f}',
      'chemistry' => r'\mathrm{pH} = -\log[\mathrm{H}^+]',
      'finance' => r'\mathrm{Profit} = (P \times Q) - (FC + VC \cdot Q)',
      'generic' => r'y = f(a, b)',
      _ => r'I = \frac{V}{R},\quad P = V \cdot I',
    };

    // Build telemetry boxes + slider specs per mode
    final List<({String label, String value, Color color})> meters;
    final List<
        ({
          String key,
          String label,
          String unit,
          double min,
          double max,
          double step,
        })> sliders;

    switch (mode) {
      case 'projectile':
        meters = [
          (
            label: props.tr('Range (R)', 'Julat (R)'),
            value: '${outputs['range']!.toStringAsFixed(1)} m',
            color: c.secondaryBlue,
          ),
          (
            label: props.tr('Max Height', 'Tinggi Maks'),
            value: '${outputs['height']!.toStringAsFixed(1)} m',
            color: c.success,
          ),
          (
            label: props.tr('Flight Time', 'Masa'),
            value: '${outputs['time']!.toStringAsFixed(2)} s',
            color: c.warning,
          ),
        ];
        sliders = [
          (
            key: 'velocity',
            label: props.tr('Launch Speed v₀', 'Halaju v₀'),
            unit: 'm/s',
            min: 5,
            max: 35,
            step: 1,
          ),
          (
            key: 'angle',
            label: props.tr('Angle θ', 'Sudut θ'),
            unit: '°',
            min: 15,
            max: 75,
            step: 1,
          ),
        ];
        break;
      case 'wave':
        meters = [
          (
            label: props.tr('Frequency', 'Frekuensi'),
            value: '${outputs['frequency']!.toStringAsFixed(1)} Hz',
            color: c.secondaryBlue,
          ),
          (
            label: props.tr('Amplitude', 'Amplitud'),
            value: '${outputs['amplitude']!.toStringAsFixed(1)} V',
            color: c.success,
          ),
          (
            label: props.tr('Period (T)', 'Tempoh (T)'),
            value: '${outputs['period']!.toStringAsFixed(2)} s',
            color: c.specialPurple,
          ),
        ];
        sliders = [
          (
            key: 'frequency',
            label: props.tr('Frequency f', 'Frekuensi f'),
            unit: 'Hz',
            min: 1,
            max: 10,
            step: 0.5,
          ),
          (
            key: 'amplitude',
            label: props.tr('Amplitude A', 'Amplitud A'),
            unit: 'V',
            min: 0.5,
            max: 5.0,
            step: 0.5,
          ),
        ];
        break;
      case 'chemistry':
        final ph = outputs['ph']!;
        final stateLabel = ph < 6.5
            ? props.tr('Acidic', 'Berasid')
            : (ph > 7.5
                ? props.tr('Alkaline', 'Beralkali')
                : props.tr('Neutral', 'Neutral'));
        final phCol = _phColor(ph);
        meters = [
          (
            label: 'pH Level',
            value: ph.toStringAsFixed(1),
            color: phCol,
          ),
          (
            label: props.tr('Nature', 'Sifat'),
            value: stateLabel,
            color: phCol,
          ),
          (
            label: props.tr('Volume', 'Isipadu'),
            value: '${outputs['volume']!.toStringAsFixed(0)} mL',
            color: c.secondaryBlue,
          ),
        ];
        sliders = [
          (
            key: 'basePh',
            label: props.tr('Solute pH', 'pH Bahan'),
            unit: 'pH',
            min: 1,
            max: 14,
            step: 0.5,
          ),
          (
            key: 'dilution',
            label: props.tr('Add Water', 'Tambah Air'),
            unit: 'mL',
            min: 0,
            max: 100,
            step: 5,
          ),
        ];
        break;
      case 'finance':
        final profit = outputs['profit']!;
        meters = [
          (
            label: props.tr('Revenue', 'Hasil'),
            value: '\$${outputs['revenue']!.toStringAsFixed(0)}',
            color: c.secondaryBlue,
          ),
          (
            label: props.tr('Total Cost', 'Jumlah Kos'),
            value: '\$${outputs['cost']!.toStringAsFixed(0)}',
            color: c.warning,
          ),
          (
            label: profit >= 0
                ? props.tr('Net Profit', 'Untung')
                : props.tr('Net Loss', 'Rugi'),
            value: '${profit >= 0 ? '+' : ''}\$${profit.toStringAsFixed(0)}',
            color: profit >= 0 ? c.success : c.danger,
          ),
        ];
        sliders = [
          (
            key: 'price',
            label: props.tr('Unit Price', 'Harga Seunit'),
            unit: '\$',
            min: 5,
            max: 50,
            step: 1,
          ),
          (
            key: 'units',
            label: props.tr('Units Sold', 'Unit Dijual'),
            unit: 'qty',
            min: 10,
            max: 200,
            step: 5,
          ),
        ];
        break;
      case 'generic':
        meters = [
          (
            label: 'Input A',
            value: (simValues['a'] ?? 10).toStringAsFixed(1),
            color: c.secondaryBlue,
          ),
          (
            label: 'Input B',
            value: (simValues['b'] ?? 5).toStringAsFixed(1),
            color: c.warning,
          ),
          (
            label: props.question.interactionData?['outputLabel']?.toString() ??
                'Output',
            value: outputs['result']!.toStringAsFixed(2),
            color: c.success,
          ),
        ];
        sliders = [
          (key: 'a', label: 'Parameter A', unit: '', min: 1, max: 50, step: 1),
          (key: 'b', label: 'Parameter B', unit: '', min: 1, max: 50, step: 1),
        ];
        break;
      case 'circuit':
      default:
        final volt = (simValues['voltage'] ?? 12.0).clamp(1.0, 24.0);
        final curr = outputs['current']!;
        final pwr = outputs['power']!;
        final overload = curr > 4.0;
        meters = [
          (
            label: 'Voltage (V)',
            value: '${volt.toStringAsFixed(1)} V',
            color: c.secondaryBlue,
          ),
          (
            label: 'Current (I)',
            value: '${curr.toStringAsFixed(2)} A',
            color: overload ? c.danger : c.success,
          ),
          (
            label: 'Power (P)',
            value: '${pwr.toStringAsFixed(1)} W',
            color: c.specialPurple,
          ),
        ];
        sliders = [
          (
            key: 'voltage',
            label: 'Voltage V',
            unit: 'V',
            min: 1,
            max: 24,
            step: 1,
          ),
          (
            key: 'resistance',
            label: 'Resistance R',
            unit: 'Ω',
            min: 1,
            max: 20,
            step: 1,
          ),
        ];
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Optional Subject Preview Switcher (only shown in Quiz Studio demo)
        if (allowPreview) ...[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final item in const [
                  ('circuit', 'Circuit', Icons.bolt_rounded),
                  ('projectile', 'Physics', Icons.rocket_launch_rounded),
                  ('chemistry', 'Chemistry', Icons.science_rounded),
                  ('wave', 'Wave', Icons.graphic_eq_rounded),
                  ('finance', 'Finance', Icons.show_chart_rounded),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: GestureDetector(
                      onTap: () {
                        setState(() => _previewModeOverride = item.$1);
                        _emit(item.$1, _defaultInputsForMode(item.$1));
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: mode == item.$1
                              ? c.secondaryBlue
                              : (isDark
                                  ? const Color(0xFF1D2432)
                                  : Colors.white),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: mode == item.$1 ? c.secondaryBlue : c.border,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              item.$3,
                              size: 13.5,
                              color: mode == item.$1
                                  ? Colors.white
                                  : c.textSecondary,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              item.$2,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: mode == item.$1
                                    ? Colors.white
                                    : c.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],

        // Top Goal & Formula Strip
        Row(
          children: [
            if (targetSummary != null)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: targetReached
                      ? const Color(0xFF27B86A).withValues(alpha: 0.16)
                      : c.surfaceElevated,
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(
                    color: targetReached ? const Color(0xFF27B86A) : c.border,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      targetReached
                          ? Icons.check_circle_rounded
                          : Icons.flag_outlined,
                      size: 14,
                      color: targetReached
                          ? const Color(0xFF27B86A)
                          : c.secondaryBlue,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      targetReached
                          ? props.tr('Target Reached!', 'Sasaran Dicapai!')
                          : targetSummary,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: targetReached
                            ? const Color(0xFF27B86A)
                            : c.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            const Spacer(),
            if (!props.isLocked)
              GestureDetector(
                onTap: () => _emit(mode, _defaultInputsForMode(mode)),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.refresh_rounded,
                        size: 14, color: c.textSecondary),
                    const SizedBox(width: 4),
                    Text(
                      props.tr('Reset', 'Semula'),
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: c.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),

        // Recessed Live Interactive Lab Viewport
        RendererCard(
          colors: c,
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
          child: Column(
            children: [
              // 3 Telemetry Readouts
              Row(
                children: [
                  for (int i = 0; i < meters.length; i++) ...[
                    if (i > 0) const SizedBox(width: 6),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 7),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF181F2C)
                              : Colors.white,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: c.border),
                        ),
                        child: Column(
                          children: [
                            Text(
                              meters[i].label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: c.textMuted,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              meters[i].value,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w800,
                                color: meters[i].color,
                                fontFeatures: const [
                                  FontFeature.tabularFigures()
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              // Live Interactive Visual Canvas
              Container(
                height: 155,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF0C1017)
                      : const Color(0xFFF3F6FB),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isDark
                        ? const Color(0xFF1F2736)
                        : const Color(0xFFD5DCE6),
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: CustomPaint(
                  painter: _MultiSubjectSimPainter(
                    mode: mode,
                    inputs: simValues,
                    outputs: outputs,
                    targetOutputs:
                        _previewModeOverride == null ? targetOutputs : const {},
                    isDark: isDark,
                    accent: c.secondaryBlue,
                    textColor: c.textPrimary,
                    mutedColor: c.textMuted,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              // Live KaTeX governing equation chip
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Math.tex(
                  formulaTex,
                  textStyle: TextStyle(
                    fontSize: 13.5,
                    color: c.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // Tactile Slider Controls with fine-tune − / + buttons
        for (final s in sliders)
          Builder(builder: (_) {
            final cur = (simValues[s.key] ?? s.min).clamp(s.min, s.max);
            final divs = ((s.max - s.min) / s.step).round().clamp(1, 200);
            void setVal(double nextV) {
              final next = Map<String, double>.from(simValues);
              next[s.key] = nextV.clamp(s.min, s.max);
              _emit(mode, next);
            }

            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1D2432) : Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: c.border),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          s.label,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: c.textSecondary,
                          ),
                        ),
                      ),
                      Text(
                        '${cur.toStringAsFixed(s.step < 1 ? 1 : 0)}${s.unit.isNotEmpty ? ' ${s.unit}' : ''}',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: c.secondaryBlue,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      _StepperBtn(
                        icon: Icons.remove_rounded,
                        enabled: !props.isLocked && cur > s.min,
                        isDark: isDark,
                        onTap: () => setVal(cur - s.step),
                      ),
                      Expanded(
                        child: SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            activeTrackColor: c.secondaryBlue,
                            inactiveTrackColor: c.border,
                            thumbColor: c.secondaryBlue,
                            overlayColor:
                                c.secondaryBlue.withValues(alpha: 0.18),
                            trackHeight: 4,
                          ),
                          child: Slider(
                            value: cur,
                            min: s.min,
                            max: s.max,
                            divisions: divs,
                            onChanged: props.isLocked ? null : setVal,
                          ),
                        ),
                      ),
                      _StepperBtn(
                        icon: Icons.add_rounded,
                        enabled: !props.isLocked && cur < s.max,
                        isDark: isDark,
                        onTap: () => setVal(cur + s.step),
                      ),
                    ],
                  ),
                ],
              ),
            );
          }),
      ],
    );
  }

  static Color _phColor(double ph) {
    if (ph < 3.5) return const Color(0xFFE24B3C);
    if (ph < 5.5) return const Color(0xFFF59E0B);
    if (ph < 6.5) return const Color(0xFFEAB308);
    if (ph <= 7.5) return const Color(0xFF27B86A);
    if (ph < 10.0) return const Color(0xFF0EA5E9);
    return const Color(0xFF8B5CF6);
  }
}

class _MultiSubjectSimPainter extends CustomPainter {
  final String mode;
  final Map<String, double> inputs;
  final Map<String, double> outputs;
  final Map<String, double> targetOutputs;
  final bool isDark;
  final Color accent;
  final Color textColor;
  final Color mutedColor;

  _MultiSubjectSimPainter({
    required this.mode,
    required this.inputs,
    required this.outputs,
    required this.targetOutputs,
    required this.isDark,
    required this.accent,
    required this.textColor,
    required this.mutedColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // Subtle blueprint grid
    final grid = Paint()
      ..color = mutedColor.withValues(alpha: isDark ? 0.12 : 0.18)
      ..strokeWidth = 0.7;
    for (double x = 20; x < size.width; x += 24) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }
    for (double y = 20; y < size.height; y += 24) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }

    switch (mode) {
      case 'projectile':
        _paintProjectile(canvas, size);
        break;
      case 'wave':
        _paintWave(canvas, size);
        break;
      case 'chemistry':
        _paintChemistry(canvas, size);
        break;
      case 'finance':
        _paintFinance(canvas, size);
        break;
      case 'generic':
        _paintGenericGauge(canvas, size);
        break;
      case 'circuit':
      default:
        _paintCircuit(canvas, size);
    }
  }

  void _paintCircuit(Canvas canvas, Size size) {
    final v = inputs['voltage'] ?? 12.0;
    final r = inputs['resistance'] ?? 10.0;
    final curr = outputs['current'] ?? (v / r);
    final overload = curr > 4.0;
    final wire = Paint()
      ..color = textColor.withValues(alpha: 0.75)
      ..strokeWidth = 2.2
      ..style = PaintingStyle.stroke;

    final l = size.width * 0.18;
    final rt = size.width * 0.82;
    final t = size.height * 0.24;
    final b = size.height * 0.78;

    // Loop wires
    canvas.drawRect(Rect.fromLTRB(l, t, rt, b), wire);

    // Battery on left
    final bgPaint = Paint()
      ..color = isDark ? const Color(0xFF0C1017) : const Color(0xFFF3F6FB);
    final midY = (t + b) / 2;
    canvas.drawRect(
        Rect.fromCenter(center: Offset(l, midY), width: 24, height: 22),
        bgPaint);
    canvas.drawLine(Offset(l - 12, midY - 5), Offset(l + 12, midY - 5), wire);
    canvas.drawLine(
      Offset(l - 7, midY + 5),
      Offset(l + 7, midY + 5),
      wire..strokeWidth = 3.8,
    );
    wire.strokeWidth = 2.2;
    _label(canvas, '${v.toStringAsFixed(0)}V', Offset(l - 34, midY - 7), accent);

    // Resistor on top
    final midX = (l + rt) / 2;
    canvas.drawRect(
        Rect.fromCenter(center: Offset(midX, t), width: 48, height: 18),
        bgPaint);
    final zig = Path()..moveTo(midX - 24, t);
    for (int i = 0; i < 6; i++) {
      zig.lineTo(midX - 20 + i * 8, t + (i.isEven ? -7 : 7));
    }
    zig.lineTo(midX + 24, t);
    canvas.drawPath(zig, wire);
    _label(canvas, '${r.toStringAsFixed(0)} Ω', Offset(midX - 14, t - 22),
        textColor);

    // Glowing LED on right
    final glowRatio = (curr / 3.0).clamp(0.12, 1.0);
    final ledColor = overload
        ? const Color(0xFFE24B3C)
        : const Color(0xFF27B86A);
    canvas.drawCircle(
      Offset(rt, midY),
      14 + glowRatio * 18,
      Paint()
        ..color = ledColor.withValues(alpha: 0.14 + glowRatio * 0.34)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
    );
    canvas.drawCircle(
      Offset(rt, midY),
      12,
      Paint()..color = ledColor.withValues(alpha: 0.25 + glowRatio * 0.75),
    );
    canvas.drawCircle(Offset(rt, midY), 12, wire);
    _label(
      canvas,
      overload ? 'OVERLOAD!' : 'LED',
      Offset(rt - (overload ? 28 : 11), midY + 16),
      overload ? const Color(0xFFE24B3C) : ledColor,
    );

    // Ammeter at bottom
    canvas.drawCircle(Offset(midX, b), 13, bgPaint);
    canvas.drawCircle(Offset(midX, b), 13, wire);
    _label(canvas, '${curr.toStringAsFixed(1)}A', Offset(midX - 14, b - 6),
        accent);
  }

  void _paintProjectile(Canvas canvas, Size size) {
    final v0 = inputs['velocity'] ?? 20.0;
    final deg = inputs['angle'] ?? 45.0;
    final rad = deg * math.pi / 180.0;
    const g = 9.81;
    final range = outputs['range'] ?? 40.0;

    final groundY = size.height - 24;
    final startX = 28.0;
    final maxRangeM = 125.0;
    final usableW = size.width - 52;
    final usableH = size.height - 46;

    // Ground line
    canvas.drawLine(
      Offset(12, groundY),
      Offset(size.width - 12, groundY),
      Paint()
        ..color = mutedColor
        ..strokeWidth = 1.6,
    );

    // Parabolic path
    final path = Path()..moveTo(startX, groundY);
    final totalT = (2 * v0 * math.sin(rad)) / g;
    for (int i = 1; i <= 40; i++) {
      final t = totalT * (i / 40.0);
      final xm = v0 * math.cos(rad) * t;
      final ym = v0 * math.sin(rad) * t - 0.5 * g * t * t;
      final px = startX + (xm / maxRangeM).clamp(0.0, 1.0) * usableW;
      final py = groundY - (ym / 62.0).clamp(0.0, 1.0) * usableH;
      path.lineTo(px, py);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = accent
        ..strokeWidth = 2.6
        ..style = PaintingStyle.stroke,
    );

    // Landing marker
    final landX = startX + (range / maxRangeM).clamp(0.0, 1.0) * usableW;
    canvas.drawCircle(Offset(landX, groundY), 5, Paint()..color = accent);
    _label(canvas, '${range.toStringAsFixed(1)}m',
        Offset((landX - 16).clamp(16, size.width - 50), groundY + 4), accent);

    // Target flag if present
    final targetR = targetOutputs['range'];
    if (targetR != null) {
      final tx = startX + (targetR / maxRangeM).clamp(0.0, 1.0) * usableW;
      final flagP = Paint()
        ..color = const Color(0xFF27B86A)
        ..strokeWidth = 2;
      canvas.drawLine(Offset(tx, groundY), Offset(tx, groundY - 22), flagP);
      final tri = Path()
        ..moveTo(tx, groundY - 22)
        ..lineTo(tx + 12, groundY - 17)
        ..lineTo(tx, groundY - 12)
        ..close();
      canvas.drawPath(tri, Paint()..color = const Color(0xFF27B86A));
    }
  }

  void _paintWave(Canvas canvas, Size size) {
    final freq = inputs['frequency'] ?? 3.0;
    final amp = inputs['amplitude'] ?? 2.5;
    final midY = size.height / 2;

    // Center axis
    canvas.drawLine(
      Offset(12, midY),
      Offset(size.width - 12, midY),
      Paint()
        ..color = mutedColor.withValues(alpha: 0.45)
        ..strokeWidth = 1.0,
    );

    final path = Path();
    for (double x = 14; x <= size.width - 14; x += 2) {
      final norm = (x - 14) / (size.width - 28);
      final y = midY -
          math.sin(norm * math.pi * 2 * freq) *
              ((amp / 5.0) * (size.height * 0.40));
      if (x == 14) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0xFF27B86A)
        ..strokeWidth = 2.6
        ..style = PaintingStyle.stroke,
    );
  }

  void _paintChemistry(Canvas canvas, Size size) {
    final ph = outputs['ph'] ?? 7.0;
    final vol = outputs['volume'] ?? 70.0;
    final col = _SimulationBasedRendererState._phColor(ph);

    final bw = 96.0;
    final bh = 104.0;
    final left = (size.width - bw) / 2;
    final top = (size.height - bh) / 2 + 4;
    final fillRatio = ((vol - 40) / 120.0).clamp(0.25, 0.90);
    final liqTop = top + bh * (1 - fillRatio);

    // Liquid body
    canvas.drawRRect(
      RRect.fromRectAndCorners(
        Rect.fromLTRB(left + 3, liqTop, left + bw - 3, top + bh - 3),
        bottomLeft: const Radius.circular(10),
        bottomRight: const Radius.circular(10),
      ),
      Paint()..color = col.withValues(alpha: 0.72),
    );

    // Beaker outline
    final beaker = Path()
      ..moveTo(left - 6, top)
      ..lineTo(left, top + 8)
      ..lineTo(left, top + bh - 10)
      ..quadraticBezierTo(left, top + bh, left + 10, top + bh)
      ..lineTo(left + bw - 10, top + bh)
      ..quadraticBezierTo(left + bw, top + bh, left + bw, top + bh - 10)
      ..lineTo(left + bw, top);
    canvas.drawPath(
      beaker,
      Paint()
        ..color = textColor.withValues(alpha: 0.8)
        ..strokeWidth = 2.2
        ..style = PaintingStyle.stroke,
    );

    _label(canvas, 'pH ${ph.toStringAsFixed(1)}',
        Offset(left + 26, liqTop + 10), Colors.white);
  }

  void _paintFinance(Canvas canvas, Size size) {
    final price = inputs['price'] ?? 18.0;
    final units = inputs['units'] ?? 40.0;
    final rev = outputs['revenue'] ?? (price * units);
    final cost = outputs['cost'] ?? 920.0;

    final left = 26.0;
    final right = size.width - 18;
    final bottom = size.height - 22;
    final top = 16.0;

    // Axes
    final axis = Paint()
      ..color = mutedColor
      ..strokeWidth = 1.4;
    canvas.drawLine(Offset(left, top), Offset(left, bottom), axis);
    canvas.drawLine(Offset(left, bottom), Offset(right, bottom), axis);

    final maxQ = 200.0;
    final maxY = 5000.0;
    Offset pt(double q, double val) => Offset(
          left + (q / maxQ).clamp(0.0, 1.0) * (right - left),
          bottom - (val / maxY).clamp(0.0, 1.0) * (bottom - top),
        );

    // Cost line (amber)
    canvas.drawLine(
      pt(0, 600),
      pt(200, 600 + 8 * 200),
      Paint()
        ..color = const Color(0xFFF59E0B)
        ..strokeWidth = 2.2,
    );
    // Revenue line (sky blue)
    canvas.drawLine(
      pt(0, 0),
      pt(200, price * 200),
      Paint()
        ..color = accent
        ..strokeWidth = 2.4,
    );

    // Current Q vertical guide & dot
    final revPt = pt(units, rev);
    final costPt = pt(units, cost);
    final profit = rev >= cost;
    canvas.drawLine(
      revPt,
      costPt,
      Paint()
        ..color = (profit ? const Color(0xFF27B86A) : const Color(0xFFE24B3C))
        ..strokeWidth = 3.0,
    );
    canvas.drawCircle(revPt, 4.5, Paint()..color = accent);
    canvas.drawCircle(costPt, 4.5, Paint()..color = const Color(0xFFF59E0B));
  }

  void _paintGenericGauge(Canvas canvas, Size size) {
    final val = outputs.values.isNotEmpty ? outputs.values.first : 0.0;
    final target =
        targetOutputs.values.isNotEmpty ? targetOutputs.values.first : 50.0;
    final maxV = math.max(100.0, math.max(val, target) * 1.4);
    final barL = 24.0;
    final barR = size.width - 24;
    final barY = size.height / 2;

    canvas.drawLine(
      Offset(barL, barY),
      Offset(barR, barY),
      Paint()
        ..color = mutedColor.withValues(alpha: 0.3)
        ..strokeWidth = 10
        ..strokeCap = StrokeCap.round,
    );
    final curX = barL + (val / maxV).clamp(0.0, 1.0) * (barR - barL);
    canvas.drawLine(
      Offset(barL, barY),
      Offset(curX, barY),
      Paint()
        ..color = accent
        ..strokeWidth = 10
        ..strokeCap = StrokeCap.round,
    );
    final tX = barL + (target / maxV).clamp(0.0, 1.0) * (barR - barL);
    canvas.drawCircle(
        Offset(tX, barY), 7, Paint()..color = const Color(0xFF27B86A));
  }

  void _label(Canvas canvas, String text, Offset pos, Color color) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, pos);
  }

  @override
  bool shouldRepaint(covariant _MultiSubjectSimPainter old) =>
      old.mode != mode ||
      old.inputs != inputs ||
      old.outputs != outputs ||
      old.isDark != isDark;
}

/// Quiz Type #62: Structured Science & Math Problem Solving.
/// Step 1: Extract Given Info from question
/// Step 2: Write Formula (with quick math symbol chips)
/// Step 3: Calculate Final Answer (with unit + scientific calculator)
class _StructuredProblemSolvingRenderer extends StatefulWidget {
  final QuizRendererProps props;
  const _StructuredProblemSolvingRenderer({required this.props});

  @override
  State<_StructuredProblemSolvingRenderer> createState() =>
      _StructuredProblemSolvingRendererState();
}

class _StructuredProblemSolvingRendererState
    extends State<_StructuredProblemSolvingRenderer> {
  final Map<String, TextEditingController> _givenCtrls = {};
  late final TextEditingController _formulaCtrl;
  late final TextEditingController _workingCtrl;
  late final TextEditingController _answerCtrl;
  late final FocusNode _formulaFocus;
  late final FocusNode _workingFocus;
  late final FocusNode _answerFocus;
  TextEditingController? _activeCalcCtrl;

  List<Map<String, dynamic>> get _expectedGivens {
    final raw =
        widget.props.question.interactionData?['givens'] as List<dynamic>? ??
            const [];
    if (raw.isEmpty) {
      return const [
        {'symbol': 'x', 'label': 'Value 1', 'unit': ''},
        {'symbol': 'y', 'label': 'Value 2', 'unit': ''},
      ];
    }
    return raw
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  @override
  void initState() {
    super.initState();
    final savedGivens = Map<String, dynamic>.from(
        widget.props.response['givens'] as Map? ?? const {});
    for (final g in _expectedGivens) {
      final sym = g['symbol']?.toString() ?? '';
      _givenCtrls[sym] =
          TextEditingController(text: savedGivens[sym]?.toString() ?? '');
    }
    _formulaCtrl = TextEditingController(
      text: widget.props.response['formula']?.toString() ?? '',
    );
    _workingCtrl = TextEditingController(
      text: widget.props.response['working']?.toString() ?? '',
    );
    _answerCtrl = TextEditingController(
      text: widget.props.response['finalAnswer']?.toString() ?? '',
    );
    _formulaFocus = FocusNode();
    _workingFocus = FocusNode()
      ..addListener(() {
        if (_workingFocus.hasFocus) _activeCalcCtrl = _workingCtrl;
      });
    _answerFocus = FocusNode()
      ..addListener(() {
        if (_answerFocus.hasFocus) _activeCalcCtrl = _answerCtrl;
      });
    _activeCalcCtrl = _workingCtrl;
  }

  @override
  void dispose() {
    for (final c in _givenCtrls.values) {
      c.dispose();
    }
    _formulaCtrl.dispose();
    _workingCtrl.dispose();
    _answerCtrl.dispose();
    _formulaFocus.dispose();
    _workingFocus.dispose();
    _answerFocus.dispose();
    super.dispose();
  }

  void _emit() {
    final givensMap = <String, String>{};
    _givenCtrls.forEach((k, ctrl) {
      givensMap[k] = ctrl.text.trim();
    });
    widget.props.onResponseChanged({
      ...widget.props.response,
      'givens': givensMap,
      'formula': _formulaCtrl.text.trim(),
      'working': _workingCtrl.text.trim(),
      'finalAnswer': _answerCtrl.text.trim(),
    });
  }

  void _openMathKeyboard(TextEditingController ctrl, FocusNode focus) {
    if (widget.props.isLocked) return;
    focus.requestFocus();
    InAppMathKeyboard.show(
      context,
      colors: widget.props.colors,
      onInsert: (token) {
        final sel = ctrl.selection;
        final text = ctrl.text;
        final start = sel.isValid ? sel.start : text.length;
        final end = sel.isValid ? sel.end : text.length;
        final next = text.replaceRange(start, end, token);
        ctrl.value = TextEditingValue(
          text: next,
          selection: TextSelection.collapsed(offset: start + token.length),
        );
        _emit();
        if (mounted) setState(() {});
      },
      onBackspace: () {
        if (ctrl.text.isEmpty) return;
        final sel = ctrl.selection;
        final pos = sel.isValid ? sel.start : ctrl.text.length;
        if (pos <= 0) return;
        final next = ctrl.text.replaceRange(pos - 1, pos, '');
        ctrl.value = TextEditingValue(
          text: next,
          selection: TextSelection.collapsed(offset: pos - 1),
        );
        _emit();
        if (mounted) setState(() {});
      },
      onMoveCursor: (delta) {
        final pos =
            ctrl.selection.isValid ? ctrl.selection.start : ctrl.text.length;
        ctrl.selection = TextSelection.collapsed(
          offset: (pos + delta).clamp(0, ctrl.text.length),
        );
      },
      onSwitchToSystemKeyboard: () => focus.requestFocus(),
    );
  }

  Widget _fxPillButton({required VoidCallback onTap}) {
    final c = widget.props.colors;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: c.secondaryBlue,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Math.tex(
          'f(x)',
          textStyle: const TextStyle(
            fontSize: 12.5,
            color: Colors.white,
          ),
        ),
      ),
    );
  }

  Widget _mathPreviewStrip(String rawText) {
    final trimmed = rawText.trim();
    if (trimmed.isEmpty) return const SizedBox.shrink();
    final c = widget.props.colors;
    final isDark = c.isDark;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF10141B) : const Color(0xFFE6ECF4),
          borderRadius: BorderRadius.circular(8),
        ),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: MathExpressionRenderer(
            expression: trimmed,
            colors: c,
            displayMode: false,
            fontSize: 15.5,
            textColor: c.secondaryBlue,
          ),
        ),
      ),
    );
  }

  Widget _stepHeader(int number, String title) {
    final c = widget.props.colors;
    return Row(
      children: [
        Container(
          width: 24,
          height: 24,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: c.secondaryBlue,
            shape: BoxShape.circle,
          ),
          child: Text(
            '$number',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              color: c.textPrimary,
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.props.colors;
    final locked = widget.props.isLocked;
    final unit = widget.props.question.unit ?? '';
    final formulaHint =
        widget.props.question.interactionData?['formulaHint']?.toString() ??
            'e.g. F = m × a';
    final givens = _expectedGivens;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // STEP 1: EXTRACT GIVEN INFORMATION
        RendererCard(
          colors: c,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _stepHeader(
                1,
                widget.props.tr(
                  'Extract Given Information',
                  'Keluarkan Maklumat Diberi',
                ),
              ),
              const SizedBox(height: 12),
              for (int i = 0; i < givens.length; i++) ...[
                if (i > 0) const SizedBox(height: 10),
                Builder(builder: (_) {
                  final g = givens[i];
                  final sym = g['symbol']?.toString() ?? '';
                  final label = g['label']?.toString() ?? sym;
                  final gUnit = g['unit']?.toString() ?? '';
                  final ctrl = _givenCtrls.putIfAbsent(
                      sym, () => TextEditingController());
                  return Row(
                    children: [
                      Container(
                        width: 34,
                        height: 38,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: c.surfaceElevated,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: c.border),
                        ),
                        child: Text(
                          sym,
                          style: TextStyle(
                            color: c.textPrimary,
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            fontFamily: 'Roboto Mono',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '=',
                        style: TextStyle(
                          color: c.textSecondary,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: ctrl,
                          enabled: !locked,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true, signed: true),
                          onChanged: (_) => _emit(),
                          style: TextStyle(
                            color: c.textPrimary,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            fontFamily: 'Roboto Mono',
                          ),
                          decoration: InputDecoration(
                            hintText: label,
                            hintStyle: TextStyle(
                              color: c.textMuted,
                              fontSize: 13,
                              fontFamily: null,
                            ),
                            isDense: true,
                            filled: true,
                            fillColor: c.inputBackground,
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 10),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(color: c.border),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(color: c.border),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(
                                  color: c.secondaryBlue, width: 1.5),
                            ),
                          ),
                        ),
                      ),
                      if (gUnit.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 9),
                          decoration: BoxDecoration(
                            color: c.surfaceElevated,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: FormattedStudyText(
                            text: gUnit,
                            colors: c,
                            baseStyle: TextStyle(
                              color: c.textSecondary,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ],
                  );
                }),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),

        // STEP 2: WRITE FORMULA
        RendererCard(
          colors: c,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: _stepHeader(
                      2,
                      widget.props.tr('Write Formula', 'Tulis Formula'),
                    ),
                  ),
                  if (!locked && widget.props.question.shouldShowMathKeyboard)
                    _fxPillButton(
                      onTap: () =>
                          _openMathKeyboard(_formulaCtrl, _formulaFocus),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _formulaCtrl,
                focusNode: _formulaFocus,
                enabled: !locked,
                onChanged: (_) {
                  _emit();
                  setState(() {});
                },
                style: TextStyle(
                  color: c.textPrimary,
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                  fontFamily: 'Roboto Mono',
                ),
                decoration: InputDecoration(
                  hintText: formulaHint,
                  hintStyle: TextStyle(color: c.textMuted, fontSize: 13.5),
                  isDense: true,
                  filled: true,
                  fillColor: c.inputBackground,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: c.border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: c.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: c.secondaryBlue, width: 1.5),
                  ),
                ),
              ),
              _mathPreviewStrip(_formulaCtrl.text),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // STEP 3: CALCULATE FINAL ANSWER
        RendererCard(
          colors: c,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: _stepHeader(
                      3,
                      widget.props.tr(
                        'Calculate Answer',
                        'Kira Jawapan Akhir',
                      ),
                    ),
                  ),
                  if (!locked) ...[
                    if (widget.props.question.shouldShowMathKeyboard)
                      _fxPillButton(
                        onTap: () {
                          final target = _activeCalcCtrl ?? _workingCtrl;
                          final focus = target == _answerCtrl
                              ? _answerFocus
                              : _workingFocus;
                          _openMathKeyboard(target, focus);
                        },
                      ),
                    if (widget.props.question.shouldShowMathKeyboard &&
                        widget.props.question.shouldShowCalculator)
                      const SizedBox(width: 6),
                    if (widget.props.question.shouldShowCalculator)
                      GestureDetector(
                      onTap: () {
                        ScientificCalculatorSheet.show(
                          context,
                          colors: c,
                          lang: widget.props.lang,
                          onInsertResult: (res) {
                            if (res.isNotEmpty) {
                              _answerCtrl.text = res;
                              _emit();
                              setState(() {});
                            }
                          },
                        );
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 9, vertical: 5),
                        decoration: BoxDecoration(
                          color: c.surfaceElevated,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: c.border),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.calculate_outlined,
                                size: 14, color: c.textSecondary),
                            const SizedBox(width: 4),
                            Text(
                              'Calc',
                              style: TextStyle(
                                color: c.textSecondary,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _workingCtrl,
                focusNode: _workingFocus,
                enabled: !locked,
                onTap: () => _activeCalcCtrl = _workingCtrl,
                onChanged: (_) {
                  _emit();
                  setState(() {});
                },
                style: TextStyle(
                  color: c.textSecondary,
                  fontSize: 13.5,
                  fontFamily: 'Roboto Mono',
                ),
                decoration: InputDecoration(
                  hintText: widget.props.tr(
                    'Substitution / working (optional, e.g. 4 × 3)',
                    'Gantian / jalan kerja (pilihan, cth. 4 × 3)',
                  ),
                  hintStyle: TextStyle(color: c.textMuted, fontSize: 12.5),
                  isDense: true,
                  filled: true,
                  fillColor: c.inputBackground,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: c.border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: c.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: c.secondaryBlue, width: 1.5),
                  ),
                ),
              ),
              _mathPreviewStrip(_workingCtrl.text),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _answerCtrl,
                      focusNode: _answerFocus,
                      enabled: !locked,
                      onTap: () => _activeCalcCtrl = _answerCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                          decimal: true, signed: true),
                      onChanged: (_) {
                        _emit();
                        setState(() {});
                      },
                      style: TextStyle(
                        color: c.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        fontFamily: 'Roboto Mono',
                      ),
                      decoration: InputDecoration(
                        hintText: widget.props.tr(
                          'Final answer',
                          'Jawapan akhir',
                        ),
                        hintStyle: TextStyle(color: c.textMuted, fontSize: 14),
                        isDense: true,
                        filled: true,
                        fillColor: c.inputBackground,
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 12),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(color: c.border),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(color: c.border),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide:
                              BorderSide(color: c.secondaryBlue, width: 1.5),
                        ),
                      ),
                    ),
                  ),
                  if (unit.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(
                        color: c.surfaceElevated,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: c.border),
                      ),
                      child: FormattedStudyText(
                        text: unit,
                        colors: c,
                        baseStyle: TextStyle(
                          color: c.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              _mathPreviewStrip(_answerCtrl.text),
            ],
          ),
        ),
      ],
    );
  }
}

