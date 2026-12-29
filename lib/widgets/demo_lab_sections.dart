import 'package:flutter/material.dart';
import '../models/btx_capability_registry.dart';
import '../models/btx_demo_catalog.dart';
import '../models/codelab_engine.dart';
import '../models/math_expression_engine.dart';
import '../models/quiz_evaluation_engine.dart';
import '../models/quiz_learning_model.dart';
import '../theme/learn_design_system.dart';
import 'coding_block_puzzle_widget.dart';
import 'codelab_workspace_widget.dart';
import 'math_equation_editor.dart';
import 'quiz_renderers/quiz_renderer_base.dart';
import 'quiz_renderers/quiz_renderer_dispatcher.dart';
import 'scientific_calculator_sheet.dart';

/// 4-state visible status required by Quiz Demo Lab.
enum DemoLabSupportStatus {
  working('Working'),
  partiallyWorking('Partially Working'),
  notImplemented('Not Implemented'),
  requiresExternalService('Requires External Service');

  final String label;
  const DemoLabSupportStatus(this.label);
}

DemoLabSupportStatus resolveDemoLabStatus(BtxDemoItem item) {
  final typeId = item.capability.typeId;
  if (typeId == 'speech_pronunciation') {
    return DemoLabSupportStatus.requiresExternalService;
  }
  if (!item.isRunnable) {
    return DemoLabSupportStatus.notImplemented;
  }
  return switch (item.capability.supportState) {
    QuestionSupportState.fullySupported => DemoLabSupportStatus.working,
    QuestionSupportState.partiallySupported =>
      DemoLabSupportStatus.partiallyWorking,
    QuestionSupportState.planned => DemoLabSupportStatus.notImplemented,
    QuestionSupportState.unsupported => DemoLabSupportStatus.notImplemented,
  };
}

/// Inline interactive tester for any of the 61 question types inside Demo Lab.
class DemoLabInlineQuestionTester extends StatefulWidget {
  final BtxDemoItem item;
  final LearnColors colors;
  final String lang;
  final ValueChanged<bool> onEvaluated;

  const DemoLabInlineQuestionTester({
    super.key,
    required this.item,
    required this.colors,
    required this.lang,
    required this.onEvaluated,
  });

  @override
  State<DemoLabInlineQuestionTester> createState() =>
      _DemoLabInlineQuestionTesterState();
}

class _DemoLabInlineQuestionTesterState
    extends State<DemoLabInlineQuestionTester> {
  Map<String, dynamic> _response = {};
  QuizEvaluationResult? _result;
  int _resetSeed = 0;

  void _checkAnswer() {
    final q = widget.item.question;
    if (q == null) return;
    final res = QuizEvaluationEngine.evaluate(
      question: q,
      response: _response,
    );
    setState(() => _result = res);
    widget.onEvaluated(res.isCorrect);
  }

  void _retry() {
    setState(() {
      _result = null;
    });
  }

  void _reset() {
    setState(() {
      _response = {};
      _result = null;
      _resetSeed++;
    });
  }

  void _runPreset(bool wantCorrect) {
    final q = widget.item.question;
    if (q == null) return;
    final preset = _buildPresetResponse(q, wantCorrect: wantCorrect);
    final res = QuizEvaluationEngine.evaluate(question: q, response: preset);
    setState(() {
      _response = preset;
      _result = res;
      _resetSeed++;
    });
    widget.onEvaluated(res.isCorrect);
  }

  Map<String, dynamic> _buildPresetResponse(
    QuizQuestion q, {
    required bool wantCorrect,
  }) {
    final typeId = q.effectiveCanonicalTypeId;
    if (typeId == 'multiple_select' || typeId == 'find_difference') {
      final correct = q.correctOptionIndices.isNotEmpty
          ? q.correctOptionIndices
          : [q.correctOptionIndex];
      return {
        'selectedIndices': wantCorrect ? correct : [99],
      };
    }
    if (typeId == 'matching' ||
        typeId == 'drag_to_match' ||
        typeId == 'image_labelling' ||
        typeId == 'diagram_completion' ||
        typeId == 'categorization' ||
        typeId == 'diagram_comparison') {
      final pairs = <String, String>{};
      for (final entry in q.matchingPairs.entries) {
        pairs[entry.key] = wantCorrect ? entry.value : '__wrong__';
      }
      return {'pairs': pairs};
    }
    if (typeId == 'sentence_ordering' ||
        typeId == 'paragraph_ordering' ||
        typeId == 'process_sequencing' ||
        typeId == 'ranking' ||
        typeId == 'code_ordering' ||
        typeId == 'block_based_programming') {
      final seq = q.correctOptionIndices.isNotEmpty
          ? q.correctOptionIndices
              .where((i) => i >= 0 && i < q.options.length)
              .map((i) => q.options[i])
              .toList()
          : List<String>.from(q.options);
      return {
        'sequence': wantCorrect ? seq : seq.reversed.toList(),
      };
    }
    if (typeId == 'fill_in_blank' ||
        typeId == 'cloze_passage' ||
        typeId == 'sentence_completion' ||
        typeId == 'equation_completion' ||
        typeId == 'code_completion') {
      final blanks = q.acceptableAnswers.isNotEmpty
          ? q.acceptableAnswers
          : [q.sampleAnswer];
      return {
        'blanks': wantCorrect ? blanks : List.filled(blanks.length, 'wrong'),
        'text': wantCorrect ? q.sampleAnswer : 'wrong',
      };
    }
    if (typeId == 'numerical' ||
        typeId == 'numerical_calculation' ||
        typeId == 'unit_conversion' ||
        typeId == 'equation_balancing') {
      return {
        'text': wantCorrect ? q.sampleAnswer : '999999',
        'unit': q.unit ?? '',
      };
    }
    if (q.options.isNotEmpty) {
      final wrongIdx = q.correctOptionIndex == 0 && q.options.length > 1 ? 1 : 0;
      return {
        'selectedIndex': wantCorrect ? q.correctOptionIndex : wrongIdx,
      };
    }
    return {
      'text': wantCorrect
          ? (q.sampleAnswer.isNotEmpty ? q.sampleAnswer : 'correct')
          : 'unrelated incorrect text',
    };
  }

  @override
  Widget build(BuildContext context) {
    final q = widget.item.question;
    final c = widget.colors;
    final isMs = widget.lang == 'ms';
    if (q == null) return const SizedBox.shrink();

    final isLocked = _result != null;
    final phase = _result == null
        ? QuizInteractionPhase.initial
        : _result!.resultPhase;

    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.surfaceSecondary,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            q.localizedQuestion(widget.lang),
            style: LearnTypography.questionSummary(c),
          ),
          const SizedBox(height: 10),
          QuizRendererDispatcher(
            key: ValueKey('inline_${q.id}_$_resetSeed'),
            props: QuizRendererProps(
              question: q,
              lang: widget.lang,
              colors: c,
              phase: phase,
              response: _response,
              evaluation: _result,
              onResponseChanged: (next) => setState(() => _response = next),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: isLocked ? null : _checkAnswer,
                icon: const Icon(Icons.check_circle_outline, size: 17),
                label: Text(isMs ? 'Semak Jawapan' : 'Check Answer'),
              ),
              OutlinedButton.icon(
                onPressed: () => _runPreset(true),
                icon: Icon(Icons.bolt_rounded, size: 16, color: c.success),
                label: Text(isMs ? 'Uji Betul' : 'Test Correct'),
              ),
              OutlinedButton.icon(
                onPressed: () => _runPreset(false),
                icon: Icon(Icons.close_rounded, size: 16, color: c.danger),
                label: Text(isMs ? 'Uji Salah' : 'Test Incorrect'),
              ),
              if (isLocked)
                OutlinedButton.icon(
                  onPressed: _retry,
                  icon: const Icon(Icons.replay_rounded, size: 16),
                  label: Text(isMs ? 'Cuba Semula' : 'Retry'),
                ),
              TextButton.icon(
                onPressed: _reset,
                icon: const Icon(Icons.restart_alt_rounded, size: 16),
                label: Text(isMs ? 'Set Semula' : 'Reset'),
              ),
            ],
          ),
          if (_result != null) ...[
            const SizedBox(height: 10),
            _EvaluationBanner(
              result: _result!,
              maxPoints: q.points,
              explanation: q.localizedExplanation(widget.lang),
              colors: c,
              isMs: isMs,
            ),
          ],
        ],
      ),
    );
  }
}

class _EvaluationBanner extends StatelessWidget {
  final QuizEvaluationResult result;
  final int maxPoints;
  final String explanation;
  final LearnColors colors;
  final bool isMs;

  const _EvaluationBanner({
    required this.result,
    required this.maxPoints,
    required this.explanation,
    required this.colors,
    required this.isMs,
  });

  @override
  Widget build(BuildContext context) {
    final c = colors;
    final statusLabel = switch (result.assessmentStatus) {
      AssessmentStatus.automaticallyGraded =>
        result.isCorrect ? 'Automatically Graded · Correct' : 'Automatically Graded · Incorrect',
      AssessmentStatus.partiallyGraded => 'Partially Graded',
      AssessmentStatus.needsReview => 'Needs Review',
    };
    final accent = result.isCorrect
        ? c.success
        : (result.assessmentStatus == AssessmentStatus.needsReview
            ? c.specialPurple
            : (result.assessmentStatus == AssessmentStatus.partiallyGraded
                ? c.warning
                : c.danger));

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: accent),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  statusLabel,
                  style: TextStyle(
                    color: accent,
                    fontWeight: FontWeight.w700,
                    fontSize: 12.5,
                  ),
                ),
              ),
              Text(
                '${result.earnedPoints}/$maxPoints pts',
                style: TextStyle(
                  color: c.textPrimary,
                  fontWeight: FontWeight.w700,
                  fontSize: 12.5,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            isMs ? result.feedbackMs : result.feedbackEn,
            style: TextStyle(color: c.textPrimary, fontSize: 13),
          ),
          if (result.matchedDetails.isNotEmpty ||
              result.missingDetails.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                ...result.matchedDetails.map((m) => Chip(
                      label: Text(m, style: const TextStyle(fontSize: 11)),
                      backgroundColor: c.successSoft,
                      visualDensity: VisualDensity.compact,
                    )),
                ...result.missingDetails.map((m) => Chip(
                      label: Text(m, style: const TextStyle(fontSize: 11)),
                      backgroundColor: c.warningSoft,
                      visualDensity: VisualDensity.compact,
                    )),
              ],
            ),
          ],
          if (explanation.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              explanation,
              style: TextStyle(color: c.textSecondary, fontSize: 12.5),
            ),
          ],
        ],
      ),
    );
  }
}

/// Section 3: Dedicated Functional Math Demo (Calculator + Equation Editor + Equivalence).
class DemoLabMathSection extends StatefulWidget {
  final LearnColors colors;
  final String lang;

  const DemoLabMathSection({
    super.key,
    required this.colors,
    required this.lang,
  });

  @override
  State<DemoLabMathSection> createState() => _DemoLabMathSectionState();
}

class _DemoLabMathSectionState extends State<DemoLabMathSection> {
  String _equation = r'\frac{2}{4} + \sqrt{9}';
  String _targetAnswer = '3.5';
  bool? _isEquivalent;

  void _checkEquivalence() {
    setState(() {
      _isEquivalent = MathExpressionEngine.areEquivalent(
        _equation,
        _targetAnswer,
        tolerance: 0.01,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    final isMs = widget.lang == 'ms';

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      children: [
        LearnSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isMs ? 'Editor Persamaan Berstruktur' : 'Structured Equation Editor',
                style: LearnTypography.sectionTitle(c),
              ),
              const SizedBox(height: 4),
              Text(
                isMs
                    ? 'Sisip pecahan, kuasa, subskrip, kamiran, matriks, simbol Greek & unit SI pada kedudukan kursor.'
                    : 'Insert fractions, superscripts/subscripts, roots, integrals, matrices, Greek symbols & SI units at cursor.',
                style: LearnTypography.caption(c),
              ),
              const SizedBox(height: 10),
              MathEquationEditor(
                colors: c,
                lang: widget.lang,
                initialValue: _equation,
                onChanged: (v) => setState(() {
                  _equation = v;
                  _isEquivalent = null;
                }),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      initialValue: _targetAnswer,
                      onChanged: (v) => setState(() {
                        _targetAnswer = v;
                        _isEquivalent = null;
                      }),
                      decoration: InputDecoration(
                        labelText: isMs
                            ? 'Jawapan Sasaran (cth. 3.5 atau 2.5 V)'
                            : 'Target Answer (e.g. 3.5 or 2.5 V)',
                        isDense: true,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _checkEquivalence,
                    child: Text(isMs ? 'Uji Kesetaraan' : 'Check Equivalence'),
                  ),
                ],
              ),
              if (_isEquivalent != null) ...[
                const SizedBox(height: 8),
                Text(
                  _isEquivalent!
                      ? 'Equivalent! "$_equation" == "$_targetAnswer"'
                      : 'Not equivalent: "$_equation" != "$_targetAnswer"',
                  style: TextStyle(
                    color: _isEquivalent! ? c.success : c.danger,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        LearnSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isMs ? 'Kalkulator Saintifik' : 'Scientific Calculator',
                style: LearnTypography.sectionTitle(c),
              ),
              const SizedBox(height: 8),
              ScientificCalculatorSheet(
                colors: c,
                isModal: false,
                lang: widget.lang,
                onInsertResult: (val) {
                  setState(() {
                    _equation = val;
                    _isEquivalent = null;
                  });
                },
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Section 4: Written Answer Grading Demo (6 cases + custom grader).
class DemoLabWrittenGradingSection extends StatefulWidget {
  final LearnColors colors;
  final String lang;

  const DemoLabWrittenGradingSection({
    super.key,
    required this.colors,
    required this.lang,
  });

  @override
  State<DemoLabWrittenGradingSection> createState() =>
      _DemoLabWrittenGradingSectionState();
}

class _DemoLabWrittenGradingSectionState
    extends State<DemoLabWrittenGradingSection> {
  static final List<({String title, QuizQuestion question, String sampleInput})>
      _cases = [
    (
      title: '1. Different Wording (Correct)',
      question: const QuizQuestion(
        id: 'wg_1',
        type: QuizQuestionType.shortAnswer,
        canonicalTypeId: 'short_answer',
        question: 'Explain why RAM is volatile memory.',
        options: [],
        correctOptionIndex: 0,
        explanation: 'Volatile memory loses stored data when power turns off.',
        sampleAnswer: 'RAM loses its data when power is turned off.',
        interactionData: {
          'keywords': ['loses data', 'power'],
        },
        points: 10,
      ),
      sampleInput: 'When the electricity goes off, RAM loses data.',
    ),
    (
      title: '2. Accepted Synonyms (Correct)',
      question: const QuizQuestion(
        id: 'wg_2',
        type: QuizQuestionType.shortAnswer,
        canonicalTypeId: 'short_answer',
        question: 'What happens to voltage when current increases across a fixed resistor?',
        options: [],
        correctOptionIndex: 0,
        explanation: 'By Ohm\'s Law (V = IR), voltage rises proportionally.',
        sampleAnswer: 'Voltage increases proportionally.',
        acceptableAnswers: ['voltage increases'],
        points: 10,
      ),
      sampleInput: 'The potential difference rises.',
    ),
    (
      title: '3. Different Math Representation (2/4 == 0.5)',
      question: const QuizQuestion(
        id: 'wg_3',
        type: QuizQuestionType.typeAnswer,
        canonicalTypeId: 'numerical_calculation',
        question: 'Compute 1/4 + 1/4.',
        options: [],
        correctOptionIndex: 0,
        explanation: '1/4 + 1/4 = 2/4 = 0.5.',
        sampleAnswer: '0.5',
        numericTolerance: 0.01,
        points: 10,
      ),
      sampleInput: '2/4',
    ),
    (
      title: '4. Partially Correct Rubric',
      question: const QuizQuestion(
        id: 'wg_4',
        type: QuizQuestionType.longAnswer,
        canonicalTypeId: 'essay',
        question: 'Explain how database indexing speeds up queries.',
        options: [],
        correctOptionIndex: 0,
        explanation: 'Indexes use B-trees to avoid full table scans and reduce disk reads.',
        sampleAnswer: 'B-tree index avoids full table scan and reduces disk reads.',
        interactionData: {
          'rubricCriteria': [
            {'description': 'Mentions B-tree', 'marks': 4, 'keywords': ['b-tree', 'tree']},
            {'description': 'Avoids full table scan', 'marks': 3, 'keywords': ['table scan']},
            {'description': 'Reduces disk I/O', 'marks': 3, 'keywords': ['disk']},
          ],
        },
        points: 10,
      ),
      sampleInput: 'It creates a B-tree index structure for fast lookup.',
    ),
    (
      title: '5. Incorrect Answer',
      question: const QuizQuestion(
        id: 'wg_5',
        type: QuizQuestionType.shortAnswer,
        canonicalTypeId: 'short_answer',
        question: 'Define photosynthesis.',
        options: [],
        correctOptionIndex: 0,
        explanation: 'Plants convert sunlight, water, and CO2 into glucose.',
        sampleAnswer: 'Plants convert sunlight into chemical energy.',
        acceptableAnswers: ['photosynthesis', 'sunlight'],
        points: 10,
      ),
      sampleInput: 'Animals digest protein in the stomach.',
    ),
    (
      title: '6. Uncertain Answer (Needs Review)',
      question: const QuizQuestion(
        id: 'wg_6',
        type: QuizQuestionType.longAnswer,
        canonicalTypeId: 'essay',
        question: 'Discuss trade-offs of microservices architecture.',
        options: [],
        correctOptionIndex: 0,
        explanation: 'Balances independent scaling against network & ops complexity.',
        sampleAnswer: 'Independent deployment vs distributed latency.',
        interactionData: {
          'rubricCriteria': [
            {'description': 'Independent scaling', 'marks': 5, 'keywords': ['scaling']},
            {'description': 'Distributed complexity', 'marks': 5, 'keywords': ['latency']},
          ],
        },
        points: 10,
      ),
      sampleInput: 'Teams organize services around bounded domain capabilities for modular delivery.',
    ),
  ];

  int _selected = 0;
  late TextEditingController _inputCtrl;
  QuizEvaluationResult? _result;

  @override
  void initState() {
    super.initState();
    _inputCtrl = TextEditingController(text: _cases[0].sampleInput);
    _grade();
  }

  @override
  void dispose() {
    _inputCtrl.dispose();
    super.dispose();
  }

  void _selectCase(int idx) {
    setState(() {
      _selected = idx;
      _inputCtrl.text = _cases[idx].sampleInput;
    });
    _grade();
  }

  void _grade() {
    final c = _cases[_selected];
    final res = QuizEvaluationEngine.evaluate(
      question: c.question,
      response: {'text': _inputCtrl.text},
    );
    setState(() => _result = res);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    final current = _cases[_selected];

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      children: [
        SizedBox(
          height: 38,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: _cases.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, i) {
              final active = i == _selected;
              return ChoiceChip(
                label: Text(_cases[i].title),
                selected: active,
                onSelected: (_) => _selectCase(i),
              );
            },
          ),
        ),
        const SizedBox(height: 12),
        LearnSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(current.title, style: LearnTypography.overline(c)),
              const SizedBox(height: 4),
              Text(current.question.question, style: LearnTypography.title(c)),
              const SizedBox(height: 10),
              TextField(
                controller: _inputCtrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Learner Response (Editable)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  FilledButton.icon(
                    onPressed: _grade,
                    icon: const Icon(Icons.fact_check_outlined, size: 17),
                    label: const Text('Grade Response'),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: () {
                      _inputCtrl.text = current.sampleInput;
                      _grade();
                    },
                    child: const Text('Reset Sample'),
                  ),
                ],
              ),
              if (_result != null) ...[
                const SizedBox(height: 10),
                _EvaluationBanner(
                  result: _result!,
                  maxPoints: current.question.points,
                  explanation: current.question.explanation,
                  colors: c,
                  isMs: widget.lang == 'ms',
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Section 6: Dedicated CodeLab Demo Category (All 15 Interactive Challenges).
class DemoLabCodeLabSection extends StatefulWidget {
  final LearnColors colors;
  final String lang;

  const DemoLabCodeLabSection({
    super.key,
    required this.colors,
    required this.lang,
  });

  @override
  State<DemoLabCodeLabSection> createState() => _DemoLabCodeLabSectionState();
}

class _DemoLabCodeLabSectionState extends State<DemoLabCodeLabSection> {
  static const List<
      ({
        String title,
        CodeLabLanguage language,
        CodeLabActivityType activity,
        String starter,
        List<CodeLabTestCase> tests,
      })> _challenges = [
    (
      title: '1. Code Editor',
      language: CodeLabLanguage.python,
      activity: CodeLabActivityType.codeEditor,
      starter: 'name = "CloudeX"\nprint(name)',
      tests: [CodeLabTestCase(name: 'Prints CloudeX', stdin: '', expectedOutput: 'CloudeX')],
    ),
    (
      title: '2. Predict Output',
      language: CodeLabLanguage.python,
      activity: CodeLabActivityType.predictOutput,
      starter: 'x = 5\ny = x * 4\nprint(y)',
      tests: [CodeLabTestCase(name: 'Output is 20', stdin: '', expectedOutput: '20')],
    ),
    (
      title: '3. Debugging',
      language: CodeLabLanguage.python,
      activity: CodeLabActivityType.debugging,
      starter: 'a = 10\nb = 2\n# Fix operator to multiply\nprint(a + b)',
      tests: [CodeLabTestCase(name: 'Multiplies to 20', stdin: '', expectedOutput: '20')],
    ),
    (
      title: '4. Code Completion',
      language: CodeLabLanguage.python,
      activity: CodeLabActivityType.completeCode,
      starter: 'total = 3 + 4\nprint(total)',
      tests: [CodeLabTestCase(name: 'Sum is 7', stdin: '', expectedOutput: '7')],
    ),
    (
      title: '5. Code Ordering',
      language: CodeLabLanguage.pseudocode,
      activity: CodeLabActivityType.arrangeLines,
      starter: 'START\nSET x = 8\nOUTPUT x\nEND',
      tests: [CodeLabTestCase(name: 'Outputs 8', stdin: '', expectedOutput: '8')],
    ),
    (
      title: '6. Code Tracing',
      language: CodeLabLanguage.python,
      activity: CodeLabActivityType.codeTracing,
      starter: 'x = 2\nx = x + 3\nx = x * 2\nprint(x)',
      tests: [CodeLabTestCase(name: 'Final x is 10', stdin: '', expectedOutput: '10')],
    ),
    (
      title: '7. Variable Tracking',
      language: CodeLabLanguage.javascript,
      activity: CodeLabActivityType.variableTracking,
      starter: 'let a = 4;\nlet b = a + 6;\nconsole.log(b);',
      tests: [CodeLabTestCase(name: 'b is 10', stdin: '', expectedOutput: '10')],
    ),
    (
      title: '8. Loop Challenges',
      language: CodeLabLanguage.python,
      activity: CodeLabActivityType.loopChallenge,
      starter: 's = 0\nfor i in range(1, 5):\n  s = s + i\nprint(s)',
      tests: [CodeLabTestCase(name: 'Sum 1..4 = 10', stdin: '', expectedOutput: '10')],
    ),
    (
      title: '9. Conditional Challenges',
      language: CodeLabLanguage.python,
      activity: CodeLabActivityType.conditionalLogic,
      starter: 'score = 85\nif score >= 80:\n  print("PASS")\nelse:\n  print("FAIL")',
      tests: [CodeLabTestCase(name: 'Score 85 passes', stdin: '', expectedOutput: 'PASS')],
    ),
    (
      title: '10. Function Challenges',
      language: CodeLabLanguage.javascript,
      activity: CodeLabActivityType.functionChallenge,
      starter: 'let x = 9;\nconsole.log(x * x);',
      tests: [CodeLabTestCase(name: 'Square of 9 is 81', stdin: '', expectedOutput: '81')],
    ),
    (
      title: '11. Array Challenges',
      language: CodeLabLanguage.python,
      activity: CodeLabActivityType.arrayList,
      starter: 'nums = [2, 4, 6]\nprint(sum(nums))',
      tests: [CodeLabTestCase(name: 'Sum is 12', stdin: '', expectedOutput: '12')],
    ),
    (
      title: '12. SQL Challenges',
      language: CodeLabLanguage.sql,
      activity: CodeLabActivityType.sqlQuery,
      starter: 'SELECT name FROM students WHERE score >= 80;',
      tests: [CodeLabTestCase(name: 'Finds Amina & Chong', stdin: '', expectedOutput: 'Amina\nChong')],
    ),
    (
      title: '13. HTML/CSS Challenges',
      language: CodeLabLanguage.html,
      activity: CodeLabActivityType.htmlStructure,
      starter: '<div class="card"><h1>CloudeX</h1></div>',
      tests: [],
    ),
    (
      title: '14. Build a Program',
      language: CodeLabLanguage.pseudocode,
      activity: CodeLabActivityType.buildProgram,
      starter: 'START\nSET price = 15\nSET qty = 3\nOUTPUT price * qty\nEND',
      tests: [CodeLabTestCase(name: 'Total is 45', stdin: '', expectedOutput: '45')],
    ),
    (
      title: '15. Test Case Challenges',
      language: CodeLabLanguage.cpp,
      activity: CodeLabActivityType.testCase,
      starter: '#include <iostream>\nint main() { std::cout << 42; return 0; }',
      tests: [],
    ),
  ];

  int _selectedIndex = 0;
  List<String> _puzzleSeq = [];

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    final current = _challenges[_selectedIndex];
    final isMs = widget.lang == 'ms';

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      children: [
        SizedBox(
          height: 38,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: _challenges.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, i) {
              final active = i == _selectedIndex;
              return ChoiceChip(
                label: Text(_challenges[i].title),
                selected: active,
                onSelected: (_) => setState(() => _selectedIndex = i),
              );
            },
          ),
        ),
        const SizedBox(height: 12),
        LearnSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(current.title, style: LearnTypography.sectionTitle(c)),
              const SizedBox(height: 8),
              CodeLabWorkspaceWidget(
                key: ValueKey('codelab_$_selectedIndex'),
                initialLanguage: current.language,
                activityType: current.activity,
                starterCode: current.starter,
                testCases: current.tests,
                colors: c,
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        LearnSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isMs ? 'Teka-teki Blok Kod' : 'Coding Block Puzzle',
                style: LearnTypography.sectionTitle(c),
              ),
              const SizedBox(height: 4),
              Text(
                isMs
                    ? 'Susun blok untuk mencetak nombor 1 hingga 5, kemudian tekan "Uji".'
                    : 'Arrange the blocks to print numbers 1 to 5, then tap "Run".',
                style: LearnTypography.caption(c),
              ),
              const SizedBox(height: 10),
              CodingBlockPuzzleWidget(
                availableBlocks: const [
                  '    print(i)',
                  'for i in range(1, 6):',
                  '# print numbers 1 to 5',
                ],
                currentSequence: _puzzleSeq,
                colors: c,
                lang: widget.lang,
                onSequenceChanged: (seq) => setState(() => _puzzleSeq = seq),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
