import 'dart:math' as math;
import 'codelab_engine.dart';
import 'flowchart_model.dart';
import 'math_expression_engine.dart';
import 'pseudocode_engine.dart';
import 'quiz_learning_model.dart';

/// Part 6D: Explicit assessment confidence state.
enum AssessmentStatus {
  automaticallyGraded,
  partiallyGraded,
  needsReview,
}

/// Phase 5: Explicit interaction lifecycle states for all 61 question renderers.
enum QuizInteractionPhase {
  initial,
  editing,
  submitted,
  correct,
  incorrect,
  partiallyCorrect,
  explanation,
  retry,
  completed,
}

/// Phase 6: Dedicated evaluation strategy per question type.
enum EvaluationStrategy {
  exactMatch,
  multipleSelection,
  matchingPairs,
  sequenceOrder,
  fillBlanks,
  numericTolerance,
  unitAwareNumeric,
  imageCoordinate,
  simulationResult,
  codeTracing,
  pseudocodeEval,
  flowchartEval,
  keywordRubric,
  semanticRubric,
  confidenceAssessment,
  peerRubric,
}

/// Structured evaluation outcome returned by [QuizEvaluationEngine].
class QuizEvaluationResult {
  final bool isCorrect;
  final bool isPartiallyCorrect;
  final bool countsTowardScore;
  final bool requiresReview;
  final AssessmentStatus assessmentStatus;
  final double scoreRatio;
  final int earnedPoints;
  final String feedbackEn;
  final String feedbackMs;
  final List<String> matchedDetails;
  final List<String> missingDetails;
  final EvaluationStrategy strategy;

  const QuizEvaluationResult({
    required this.isCorrect,
    this.isPartiallyCorrect = false,
    this.countsTowardScore = true,
    this.requiresReview = false,
    AssessmentStatus? assessmentStatus,
    required this.scoreRatio,
    required this.earnedPoints,
    required this.feedbackEn,
    required this.feedbackMs,
    this.matchedDetails = const [],
    this.missingDetails = const [],
    required this.strategy,
  }) : assessmentStatus = assessmentStatus ??
            (requiresReview
                ? AssessmentStatus.needsReview
                : (isPartiallyCorrect
                    ? AssessmentStatus.partiallyGraded
                    : AssessmentStatus.automaticallyGraded));

  QuizInteractionPhase get resultPhase {
    if (isCorrect) return QuizInteractionPhase.correct;
    if (isPartiallyCorrect || scoreRatio > 0.0) {
      return QuizInteractionPhase.partiallyCorrect;
    }
    return QuizInteractionPhase.incorrect;
  }

  String localizedFeedback(String lang) {
    if (lang == 'ms') return feedbackMs;
    if (lang == 'bilingual') return '$feedbackEn\n$feedbackMs';
    return feedbackEn;
  }
}

/// Unified, type-specific answer evaluation engine for all 61 CloudeX Learn
/// question types. Every type resolves to an explicit strategy without falling
/// back to generic text equality.
class QuizEvaluationEngine {
  QuizEvaluationEngine._();

  static EvaluationStrategy strategyFor(QuizQuestion q) {
    switch (q.effectiveCanonicalTypeId) {
      case 'multiple_choice':
      case 'true_false':
      case 'choose_best_sentence':
      case 'odd_one_out':
      case 'identify_incorrect_statement':
      case 'scenario_based':
      case 'assertion_reason':
      case 'image_identification':
      case 'image_selection':
      case 'formula_selection':
      case 'fault_diagnosis':
      case 'predict_output':
      case 'audio_listening':
      case 'video_comprehension':
      case 'find_bug':
        return EvaluationStrategy.exactMatch;
      case 'multiple_select':
      case 'find_difference':
        return EvaluationStrategy.multipleSelection;
      case 'matching':
      case 'drag_to_match':
      case 'image_labelling':
      case 'image_labelling_type':
      case 'diagram_completion':
      case 'categorization':
        return EvaluationStrategy.matchingPairs;
      case 'sentence_ordering':
      case 'paragraph_ordering':
      case 'process_sequencing':
      case 'ranking':
      case 'code_ordering':
      case 'block_based_programming':
        return EvaluationStrategy.sequenceOrder;
      case 'fill_in_blank':
      case 'cloze_passage':
      case 'cloze_type':
      case 'sentence_completion':
      case 'equation_completion':
      case 'code_completion':
        return EvaluationStrategy.fillBlanks;
      case 'numerical':
      case 'numerical_calculation':
      case 'equation_balancing':
        return EvaluationStrategy.numericTolerance;
      case 'unit_conversion':
      case 'structured_problem_solving':
        return EvaluationStrategy.unitAwareNumeric;
      case 'hotspot_identification':
        return EvaluationStrategy.imageCoordinate;
      case 'simulation_based':
      case 'graph_interpretation':
        return EvaluationStrategy.simulationResult;
      case 'code_tracing':
      case 'code_write_run':
        return EvaluationStrategy.codeTracing;
      case 'pseudocode_completion':
      case 'flowchart_to_pseudocode':
        return EvaluationStrategy.pseudocodeEval;
      case 'flowchart_builder':
      case 'code_to_flowchart':
      case 'pseudocode_to_flowchart':
      case 'flowchart_error_correction':
        return EvaluationStrategy.flowchartEval;
      case 'short_answer':
      case 'explain_why':
      case 'compare_contrast':
      case 'case_study':
      case 'problem_solving':
      case 'show_your_working':
      case 'transcription':
        return EvaluationStrategy.keywordRubric;
      case 'long_answer':
      case 'essay':
        return EvaluationStrategy.semanticRubric;
      case 'confidence_check':
      case 'reflection':
      case 'self_assessment':
      case 'weak_topic_check':
      case 'subtopic_confidence':
      case 'speech_pronunciation':
        return EvaluationStrategy.confidenceAssessment;
      case 'peer_assessment':
        return EvaluationStrategy.peerRubric;
      default:
        return EvaluationStrategy.exactMatch;
    }
  }

  /// Evaluates a user response map/payload against [question].
  /// Supported keys inside [response]:
  /// - `selectedIndex` (int)
  /// - `selectedIndices` (List<int>)
  /// - `pairs` (Map<String, String>)
  /// - `sequence` (List<String> or List<int>)
  /// - `text` (String) / `blanks` (List<String>)
  /// - `unit` (String)
  /// - `x`, `y` (double, normalized 0..1) / `hotspotId` (String)
  /// - `simulationValues` (Map<String, double>)
  /// - `traceValues` (List<String>)
  /// - `pseudocode` (List<String>)
  /// - `flowchart` (FlowchartGraph)
  /// - `steps` (Map<String, String>) for multi-stage working
  /// - `confidenceLevel` (int) / `checklist` (List<bool>)
  /// - `peerScore` (int) / `peerComment` (String)
  static QuizEvaluationResult evaluate({
    required QuizQuestion question,
    required Map<String, dynamic> response,
    String lang = 'en',
  }) {
    if (question.effectiveCanonicalTypeId == 'structured_problem_solving') {
      return _evalStructuredProblemSolving(question, response, lang);
    }
    if (question.effectiveCanonicalTypeId == 'code_write_run') {
      return _evalCodeWriteRun(question, response);
    }
    final strategy = strategyFor(question);
    switch (strategy) {
      case EvaluationStrategy.exactMatch:
        return _evalExactMatch(question, response, strategy);
      case EvaluationStrategy.multipleSelection:
        return _evalMultipleSelection(question, response, strategy);
      case EvaluationStrategy.matchingPairs:
        return _evalMatchingPairs(question, response, strategy);
      case EvaluationStrategy.sequenceOrder:
        return _evalSequenceOrder(question, response, strategy);
      case EvaluationStrategy.fillBlanks:
        return _evalFillBlanks(question, response, strategy);
      case EvaluationStrategy.numericTolerance:
        return _evalNumeric(question, response, strategy);
      case EvaluationStrategy.unitAwareNumeric:
        return _evalUnitAwareNumeric(question, response, strategy);
      case EvaluationStrategy.imageCoordinate:
        return _evalImageCoordinate(question, response, strategy);
      case EvaluationStrategy.simulationResult:
        return _evalSimulation(question, response, strategy);
      case EvaluationStrategy.codeTracing:
        return _evalCodeTracing(question, response, strategy);
      case EvaluationStrategy.pseudocodeEval:
        return _evalPseudocode(question, response, strategy);
      case EvaluationStrategy.flowchartEval:
        return _evalFlowchart(question, response, strategy);
      case EvaluationStrategy.keywordRubric:
      case EvaluationStrategy.semanticRubric:
        return _evalRubric(question, response, strategy);
      case EvaluationStrategy.confidenceAssessment:
        return _evalConfidenceOrSelf(question, response, strategy);
      case EvaluationStrategy.peerRubric:
        return _evalPeerRubric(question, response, strategy);
    }
  }

  static String _normFormula(String raw) {
    return raw
        .toLowerCase()
        .replaceAll('×', '*')
        .replaceAll('·', '*')
        .replaceAll('÷', '/')
        .replaceAll(RegExp(r'\s+'), '');
  }

  static QuizEvaluationResult _evalCodeWriteRun(
    QuizQuestion q,
    Map<String, dynamic> r,
  ) {
    final code = (r['text'] ?? q.codeSnippet ?? '').toString();
    final langRaw =
        q.interactionData?['language']?.toString().toLowerCase() ?? 'c';
    final lang = switch (langRaw) {
      'python' || 'py' => CodeLabLanguage.python,
      'cpp' || 'c++' || 'arduino' => CodeLabLanguage.cpp,
      'js' || 'javascript' => CodeLabLanguage.javascript,
      _ => CodeLabLanguage.c,
    };
    final res = CodeLabSandboxEngine.execute(language: lang, source: code);
    if (!res.success) {
      return QuizEvaluationResult(
        isCorrect: false,
        scoreRatio: 0.0,
        earnedPoints: 0,
        feedbackEn: res.errorMessage ?? 'Code failed to compile/run.',
        feedbackMs: res.errorMessage ?? 'Kod gagal dikompil atau dijalankan.',
        strategy: EvaluationStrategy.codeTracing,
      );
    }
    final actualOut = res.stdout.trim();
    final expectedOut =
        (q.interactionData?['expectedOutput'] ?? q.sampleAnswer)
            .toString()
            .trim();
    final accepted = [
      if (expectedOut.isNotEmpty) expectedOut,
      ...q.acceptableAnswers,
    ].map((e) => e.trim().toLowerCase()).toSet();

    final ok = accepted.isEmpty
        ? actualOut.isNotEmpty
        : accepted.contains(actualOut.toLowerCase());
    return QuizEvaluationResult(
      isCorrect: ok,
      scoreRatio: ok ? 1.0 : 0.4,
      earnedPoints: ok ? q.points : (q.points * 0.4).round(),
      feedbackEn: ok
          ? 'Compiled & passed! Output: $actualOut'
          : 'Compiled, but output was "$actualOut" (expected "$expectedOut").',
      feedbackMs: ok
          ? 'Berjaya dikompil & tepat! Output: $actualOut'
          : 'Berjaya dijalankan, tetapi output ialah "$actualOut" (dijangka "$expectedOut").',
      strategy: EvaluationStrategy.codeTracing,
    );
  }

  static QuizEvaluationResult _evalStructuredProblemSolving(
    QuizQuestion q,
    Map<String, dynamic> response,
    String lang,
  ) {
    final data = q.interactionData ?? const <String, dynamic>{};
    final expectedGivens = (data['givens'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final expectedFormulas =
        (data['acceptedFormulas'] as List<dynamic>? ?? const [])
            .map((e) => _normFormula(e.toString()))
            .where((e) => e.isNotEmpty)
            .toList();
    final expectedAns = double.tryParse(q.sampleAnswer.trim()) ??
        (data['expectedAnswer'] as num?)?.toDouble();
    final tol = q.numericTolerance ?? 0.05;

    final userGivens = Map<String, dynamic>.from(
        response['givens'] as Map? ?? const <String, dynamic>{});
    final userFormula = _normFormula(response['formula']?.toString() ?? '');
    final userAnsRaw = response['finalAnswer']?.toString().trim() ?? '';
    final userAns = double.tryParse(userAnsRaw);

    int passedSteps = 0;
    const int totalSteps = 3;
    final notes = <String>[];

    // Step 1: Givens
    bool givensOk = expectedGivens.isNotEmpty;
    for (final g in expectedGivens) {
      final sym = g['symbol']?.toString() ?? '';
      final expVal = double.tryParse(g['value']?.toString() ?? '');
      final gotVal = double.tryParse(userGivens[sym]?.toString().trim() ?? '');
      if (expVal == null || gotVal == null || (gotVal - expVal).abs() > tol) {
        givensOk = false;
      }
    }
    if (givensOk) {
      passedSteps++;
    } else {
      notes.add(lang == 'ms'
          ? 'Semak semula nilai maklumat diberi.'
          : 'Double-check extracted given values.');
    }

    // Step 2: Formula
    final formulaOk = userFormula.isNotEmpty &&
        (expectedFormulas.isEmpty ||
            expectedFormulas.any((f) =>
                userFormula == f ||
                userFormula.replaceAll('*', '') == f.replaceAll('*', '')));
    if (formulaOk) {
      passedSteps++;
    } else {
      notes.add(lang == 'ms'
          ? 'Formula tidak sepadan.'
          : 'Formula does not match expected form.');
    }

    // Step 3: Final Answer
    final ansOk = expectedAns != null &&
        userAns != null &&
        (userAns - expectedAns).abs() <= tol;
    if (ansOk) {
      passedSteps++;
    } else {
      notes.add(lang == 'ms'
          ? 'Jawapan akhir belum tepat.'
          : 'Final calculated answer is incorrect.');
    }

    final ratio = passedSteps / totalSteps;
    final isFull = passedSteps == totalSteps;
    final isPartial = !isFull && passedSteps > 0;
    final earned = (ratio * 15).round();

    return QuizEvaluationResult(
      isCorrect: isFull,
      isPartiallyCorrect: isPartial,
      scoreRatio: ratio,
      earnedPoints: earned,
      assessmentStatus: isFull
          ? AssessmentStatus.automaticallyGraded
          : (isPartial
              ? AssessmentStatus.partiallyGraded
              : AssessmentStatus.automaticallyGraded),
      strategy: EvaluationStrategy.unitAwareNumeric,
      feedbackEn: isFull
          ? 'Excellent! Given info, formula, and final answer are all correct.'
          : notes.join(' '),
      feedbackMs: isFull
          ? 'Cemerlang! Maklumat, formula dan pengiraan semua tepat.'
          : notes.join(' '),
      missingDetails: isFull ? const [] : notes,
    );
  }

  static QuizEvaluationResult _evalExactMatch(
    QuizQuestion q,
    Map<String, dynamic> r,
    EvaluationStrategy strategy,
  ) {
    final selected = r['selectedIndex'] as int?;
    final text = r['text']?.toString().trim() ?? '';
    if (selected != null && q.correctOptionIndex >= 0) {
      final ok = selected == q.correctOptionIndex;
      return QuizEvaluationResult(
        isCorrect: ok,
        scoreRatio: ok ? 1.0 : 0.0,
        earnedPoints: ok ? q.points : 0,
        feedbackEn: ok
            ? 'Correct! Well done.'
            : 'Not quite. Review the explanation to see why.',
        feedbackMs: ok
            ? 'Betul! Syabas.'
            : 'Kurang tepat. Semak penjelasan untuk memahami sebabnya.',
        strategy: strategy,
      );
    }
    if (text.isNotEmpty && q.acceptableAnswers.isNotEmpty) {
      final ok = q.acceptableAnswers
          .any((a) => a.trim().toLowerCase() == text.toLowerCase());
      return QuizEvaluationResult(
        isCorrect: ok,
        scoreRatio: ok ? 1.0 : 0.0,
        earnedPoints: ok ? q.points : 0,
        feedbackEn: ok
            ? 'Exact match!'
            : 'Answer did not match expected value.',
        feedbackMs: ok
            ? 'Jawapan tepat!'
            : 'Jawapan tidak sepadan dengan nilai yang dijangka.',
        strategy: strategy,
      );
    }
    return QuizEvaluationResult(
      isCorrect: false,
      scoreRatio: 0.0,
      earnedPoints: 0,
      feedbackEn: 'Please select an answer before submitting.',
      feedbackMs: 'Sila pilih jawapan sebelum menghantar.',
      strategy: strategy,
    );
  }

  static QuizEvaluationResult _evalMultipleSelection(
    QuizQuestion q,
    Map<String, dynamic> r,
    EvaluationStrategy strategy,
  ) {
    final chosen = ((r['selectedIndices'] as List?) ?? const [])
        .whereType<num>()
        .map((e) => e.toInt())
        .toSet();
    final expected = q.correctOptionIndices.toSet();
    if (expected.isEmpty && q.correctOptionIndex >= 0) {
      expected.add(q.correctOptionIndex);
    }
    if (expected.isEmpty || chosen.isEmpty) {
      return QuizEvaluationResult(
        isCorrect: false,
        scoreRatio: 0.0,
        earnedPoints: 0,
        feedbackEn: 'Select at least one option.',
        feedbackMs: 'Pilih sekurang-kurangnya satu pilihan.',
        strategy: strategy,
      );
    }
    final truePos = chosen.intersection(expected).length;
    final falsePos = chosen.difference(expected).length;
    final rawRatio =
        ((truePos - falsePos) / expected.length).clamp(0.0, 1.0);
    final exact = truePos == expected.length && falsePos == 0;
    return QuizEvaluationResult(
      isCorrect: exact,
      isPartiallyCorrect: !exact && rawRatio > 0,
      scoreRatio: exact ? 1.0 : rawRatio,
      earnedPoints: (q.points * (exact ? 1.0 : rawRatio)).round(),
      feedbackEn: exact
          ? 'All correct choices selected!'
          : 'You got $truePos/${expected.length} correct${falsePos > 0 ? " ($falsePos extra)" : ""}.',
      feedbackMs: exact
          ? 'Semua pilihan betul telah dipilih!'
          : 'Anda mendapat $truePos/${expected.length} betul${falsePos > 0 ? " ($falsePos terlebih)" : ""}.',
      strategy: strategy,
    );
  }

  static QuizEvaluationResult _evalMatchingPairs(
    QuizQuestion q,
    Map<String, dynamic> r,
    EvaluationStrategy strategy,
  ) {
    final submitted = (r['pairs'] as Map?)?.map(
          (k, v) => MapEntry(k.toString().trim(), v.toString().trim()),
        ) ??
        const <String, String>{};
    final expected = q.matchingPairs;
    if (expected.isEmpty) {
      return QuizEvaluationResult(
        isCorrect: false,
        scoreRatio: 0.0,
        earnedPoints: 0,
        feedbackEn: 'No reference pairs configured.',
        feedbackMs: 'Tiada pasangan rujukan ditetapkan.',
        strategy: strategy,
      );
    }
    int matched = 0;
    final matchedList = <String>[];
    final missingList = <String>[];
    for (final entry in expected.entries) {
      final actual = submitted[entry.key.trim()] ?? '';
      if (actual.toLowerCase() == entry.value.trim().toLowerCase()) {
        matched++;
        matchedList.add('${entry.key} → ${entry.value}');
      } else {
        missingList.add('${entry.key} → ${entry.value}');
      }
    }
    final ratio = matched / expected.length;
    final ok = matched == expected.length;
    return QuizEvaluationResult(
      isCorrect: ok,
      isPartiallyCorrect: !ok && matched > 0,
      scoreRatio: ratio,
      earnedPoints: (q.points * ratio).round(),
      feedbackEn: ok
          ? 'All $matched/${expected.length} pairs matched!'
          : '$matched/${expected.length} pairs matched correctly.',
      feedbackMs: ok
          ? 'Semua $matched/${expected.length} pasangan dipadankan dengan betul!'
          : '$matched/${expected.length} pasangan dipadankan dengan betul.',
      matchedDetails: matchedList,
      missingDetails: missingList,
      strategy: strategy,
    );
  }

  static QuizEvaluationResult _evalSequenceOrder(
    QuizQuestion q,
    Map<String, dynamic> r,
    EvaluationStrategy strategy,
  ) {
    final seq = ((r['sequence'] as List?) ?? const [])
        .map((e) => e.toString().trim())
        .toList();
    final expectedOrder = q.correctOptionIndices.isNotEmpty
        ? q.correctOptionIndices
            .where((i) => i >= 0 && i < q.options.length)
            .map((i) => q.options[i].trim())
            .toList()
        : q.options.map((e) => e.trim()).toList();
    if (expectedOrder.isEmpty || seq.isEmpty) {
      return QuizEvaluationResult(
        isCorrect: false,
        scoreRatio: 0.0,
        earnedPoints: 0,
        feedbackEn: 'Arrange the items in order before checking.',
        feedbackMs: 'Susun item mengikut urutan sebelum menyemak.',
        strategy: strategy,
      );
    }
    int exactPos = 0;
    final len = math.min(seq.length, expectedOrder.length);
    for (int i = 0; i < len; i++) {
      if (seq[i].toLowerCase() == expectedOrder[i].toLowerCase()) {
        exactPos++;
      }
    }
    final ok = exactPos == expectedOrder.length && seq.length == expectedOrder.length;
    final ratio = exactPos / expectedOrder.length;
    return QuizEvaluationResult(
      isCorrect: ok,
      isPartiallyCorrect: !ok && exactPos > 0,
      scoreRatio: ratio,
      earnedPoints: (q.points * ratio).round(),
      feedbackEn: ok
          ? 'Perfect sequence!'
          : '$exactPos/${expectedOrder.length} items are in the right position.',
      feedbackMs: ok
          ? 'Susunan sempurna!'
          : '$exactPos/${expectedOrder.length} item berada di kedudukan yang betul.',
      strategy: strategy,
    );
  }

  static QuizEvaluationResult _evalFillBlanks(
    QuizQuestion q,
    Map<String, dynamic> r,
    EvaluationStrategy strategy,
  ) {
    final blanks = ((r['blanks'] as List?) ?? const [])
        .map((e) => e.toString().trim())
        .toList();
    final single = r['text']?.toString().trim() ?? '';
    final expectedBlanks =
        (q.interactionData?['blanks'] as List?)?.map((e) => e.toString().trim()).toList() ??
            const <String>[];

    if (expectedBlanks.isNotEmpty && blanks.isNotEmpty) {
      int hit = 0;
      for (int i = 0; i < expectedBlanks.length && i < blanks.length; i++) {
        final accepted = expectedBlanks[i].split('|').map((s) => s.trim().toLowerCase());
        if (accepted.contains(blanks[i].toLowerCase())) hit++;
      }
      final ratio = hit / expectedBlanks.length;
      final ok = hit == expectedBlanks.length;
      return QuizEvaluationResult(
        isCorrect: ok,
        isPartiallyCorrect: !ok && hit > 0,
        scoreRatio: ratio,
        earnedPoints: (q.points * ratio).round(),
        feedbackEn: ok
            ? 'All blanks completed accurately!'
            : '$hit/${expectedBlanks.length} blanks correct.',
        feedbackMs: ok
            ? 'Semua tempat kosong diisi dengan tepat!'
            : '$hit/${expectedBlanks.length} tempat kosong betul.',
        strategy: strategy,
      );
    }

    final candidate = blanks.isNotEmpty ? blanks.join(' ') : single;
    final normCandidate = candidate.replaceAll(RegExp(r'\s+'), ' ').trim().toLowerCase();
    final targets = <String>[
      ...q.acceptableAnswers,
      if (q.sampleAnswer.trim().isNotEmpty) q.sampleAnswer,
    ];
    final ok = normCandidate.isNotEmpty &&
        targets.any((t) =>
            t.replaceAll(RegExp(r'\s+'), ' ').trim().toLowerCase() ==
            normCandidate);
    return QuizEvaluationResult(
      isCorrect: ok,
      scoreRatio: ok ? 1.0 : 0.0,
      earnedPoints: ok ? q.points : 0,
      feedbackEn: ok ? 'Correct!' : 'Check spelling, symbols, or missing parts.',
      feedbackMs: ok ? 'Betul!' : 'Semak ejaan, simbol, atau bahagian yang tertinggal.',
      strategy: strategy,
    );
  }

  static QuizEvaluationResult _evalNumeric(
    QuizQuestion q,
    Map<String, dynamic> r,
    EvaluationStrategy strategy,
  ) {
    // Handle equation_balancing coefficient arrays cleanly
    final expectedCoeffs = q.interactionData?['expectedCoefficients'] as List?;
    if (expectedCoeffs != null && expectedCoeffs.isNotEmpty) {
      final coeffs = (r['coefficients'] as List?) ??
          List<int>.filled(expectedCoeffs.length, 1);
      int matched = 0;
      for (int i = 0; i < expectedCoeffs.length && i < coeffs.length; i++) {
        if (coeffs[i].toString() == expectedCoeffs[i].toString()) matched++;
      }
      final ok = matched == expectedCoeffs.length;
      final ratio = matched / expectedCoeffs.length;
      return QuizEvaluationResult(
        isCorrect: ok,
        isPartiallyCorrect: !ok && matched > 0,
        scoreRatio: ratio,
        earnedPoints: (q.points * ratio).round(),
        feedbackEn: ok
            ? 'Equation balanced!'
            : '$matched/${expectedCoeffs.length} coefficients match.',
        feedbackMs: ok
            ? 'Persamaan seimbang!'
            : '$matched/${expectedCoeffs.length} pekali sepadan.',
        strategy: strategy,
      );
    }

    final raw = (r['text'] ?? '').toString().trim();
    final tol = q.numericTolerance ?? 0.01;
    final sigFigs = (q.interactionData?['significantFigures'] as num?)?.toInt();
    final targets = <String>[
      ...q.acceptableAnswers,
      if (q.sampleAnswer.trim().isNotEmpty) q.sampleAnswer,
    ];
    bool ok = false;
    for (final t in targets) {
      if (MathExpressionEngine.areEquivalent(
        raw,
        t,
        tolerance: tol,
        significantFigures: sigFigs,
      )) {
        ok = true;
        break;
      }
    }
    return QuizEvaluationResult(
      isCorrect: ok,
      assessmentStatus: AssessmentStatus.automaticallyGraded,
      scoreRatio: ok ? 1.0 : 0.0,
      earnedPoints: ok ? q.points : 0,
      feedbackEn: ok
          ? 'Accurate mathematical/numerical answer!'
          : 'Not equivalent within tolerance (±$tol). Check expression, fractions, or rounding.',
      feedbackMs: ok
          ? 'Jawapan matematik/berangka tepat!'
          : 'Tidak setara dalam julat toleransi (±$tol). Semak ungkapan atau pembundaran.',
      strategy: strategy,
    );
  }

  static QuizEvaluationResult _evalUnitAwareNumeric(
    QuizQuestion q,
    Map<String, dynamic> r,
    EvaluationStrategy strategy,
  ) {
    final raw = (r['text'] ?? '').toString().trim();
    final expectedUnit =
        (q.unit ?? q.interactionData?['targetUnit']?.toString() ?? '').trim();
    final userUnit = (r['unit'] ?? '').toString().trim();
    final tol = q.numericTolerance ?? 0.01;
    final sigFigs = (q.interactionData?['significantFigures'] as num?)?.toInt();
    final targets = <String>[
      ...q.acceptableAnswers,
      if (q.sampleAnswer.trim().isNotEmpty) q.sampleAnswer,
    ];

    if (expectedUnit.isEmpty) {
      return _evalNumeric(q, r, strategy);
    }

    // 1. Check full unit-converted equivalence (e.g. 2500 mV == 2.5 V)
    for (final t in targets) {
      if (MathExpressionEngine.areEquivalent(
        raw,
        t,
        tolerance: tol,
        expectedUnit: expectedUnit,
        studentUnit: userUnit.isNotEmpty ? userUnit : expectedUnit,
        significantFigures: sigFigs,
      )) {
        final exactUnitMatch =
            userUnit.isEmpty || userUnit.toLowerCase() == expectedUnit.toLowerCase();
        if (exactUnitMatch) {
          return QuizEvaluationResult(
            isCorrect: true,
            assessmentStatus: AssessmentStatus.automaticallyGraded,
            scoreRatio: 1.0,
            earnedPoints: q.points,
            feedbackEn: 'Both value and unit ($expectedUnit) are correct!',
            feedbackMs: 'Nilai dan unit ($expectedUnit) kedua-duanya betul!',
            strategy: strategy,
          );
        }
      }
    }

    // 2. Check if numeric value alone matches target value while unit differs
    final numResult = _evalNumeric(q, r, strategy);
    if (numResult.isCorrect &&
        userUnit.isNotEmpty &&
        userUnit.toLowerCase() != expectedUnit.toLowerCase()) {
      return QuizEvaluationResult(
        isCorrect: false,
        isPartiallyCorrect: true,
        assessmentStatus: AssessmentStatus.partiallyGraded,
        scoreRatio: 0.5,
        earnedPoints: (q.points * 0.5).round(),
        feedbackEn: 'Value is right, but expected unit is "$expectedUnit".',
        feedbackMs:
            'Nilai betul, tetapi unit yang dijangka ialah "$expectedUnit".',
        strategy: strategy,
      );
    }
    return numResult;
  }

  static QuizEvaluationResult _evalImageCoordinate(
    QuizQuestion q,
    Map<String, dynamic> r,
    EvaluationStrategy strategy,
  ) {
    final effectiveTargetId = (q.targetHotspotId != null &&
            q.targetHotspotId!.trim().isNotEmpty)
        ? q.targetHotspotId!.trim()
        : q.sampleAnswer.trim();
    final hotspotId = r['hotspotId']?.toString();
    if (hotspotId != null && effectiveTargetId.isNotEmpty) {
      final ok = hotspotId == effectiveTargetId;
      return QuizEvaluationResult(
        isCorrect: ok,
        scoreRatio: ok ? 1.0 : 0.0,
        earnedPoints: ok ? q.points : 0,
        feedbackEn: ok
            ? 'Target hotspot identified!'
            : 'That is not the target region. Try again.',
        feedbackMs: ok
            ? 'Titik sasaran dikenal pasti!'
            : 'Itu bukan kawasan sasaran. Cuba lagi.',
        strategy: strategy,
      );
    }
    final x = (r['x'] as num?)?.toDouble();
    final y = (r['y'] as num?)?.toDouble();
    final target = q.diagramHotspots.cast<DiagramHotspot?>().firstWhere(
          (h) => h?.id == effectiveTargetId,
          orElse: () => q.diagramHotspots.isNotEmpty ? q.diagramHotspots.first : null,
        );
    if (x == null || y == null || target == null) {
      return QuizEvaluationResult(
        isCorrect: false,
        scoreRatio: 0.0,
        earnedPoints: 0,
        feedbackEn: 'Tap a point on the image to submit.',
        feedbackMs: 'Ketik satu titik pada gambar untuk menghantar.',
        strategy: strategy,
      );
    }
    final dist = math.sqrt(
      math.pow(x - target.normalizedX, 2) + math.pow(y - target.normalizedY, 2),
    );
    final radius =
        (q.interactionData?['hitRadius'] as num?)?.toDouble() ?? 0.12;
    final ok = dist <= radius;
    return QuizEvaluationResult(
      isCorrect: ok,
      scoreRatio: ok ? 1.0 : 0.0,
      earnedPoints: ok ? q.points : 0,
      feedbackEn: ok
          ? 'Spot on! You tapped ${target.label}.'
          : 'Tap closer to ${target.label}.',
      feedbackMs: ok
          ? 'Tepat! Anda mengetik ${target.label}.'
          : 'Ketik lebih dekat ke ${target.label}.',
      strategy: strategy,
    );
  }

  static QuizEvaluationResult _evalSimulation(
    QuizQuestion q,
    Map<String, dynamic> r,
    EvaluationStrategy strategy,
  ) {
    if (r.containsKey('selectedIndex') && q.correctOptionIndex >= 0) {
      return _evalExactMatch(q, r, strategy);
    }
    final actual = (r['simulationOutputs'] as Map?)?.map(
          (k, v) => MapEntry(k.toString(), (v as num).toDouble()),
        ) ??
        const <String, double>{};
    final expected = (q.interactionData?['targetOutputs'] as Map?)?.map(
          (k, v) => MapEntry(k.toString(), (v as num).toDouble()),
        ) ??
        const <String, double>{};
    if (expected.isEmpty || actual.isEmpty) {
      return QuizEvaluationResult(
        isCorrect: false,
        scoreRatio: 0.0,
        earnedPoints: 0,
        feedbackEn: 'Adjust the simulation controls to reach the target state.',
        feedbackMs: 'Laraskan kawalan simulasi untuk mencapai keadaan sasaran.',
        strategy: strategy,
      );
    }
    final tol = q.numericTolerance ?? 0.2;
    int matched = 0;
    for (final e in expected.entries) {
      final a = actual[e.key];
      if (a != null && (a - e.value).abs() <= tol) matched++;
    }
    final ok = matched == expected.length;
    final ratio = matched / expected.length;
    return QuizEvaluationResult(
      isCorrect: ok,
      isPartiallyCorrect: !ok && matched > 0,
      scoreRatio: ratio,
      earnedPoints: (q.points * ratio).round(),
      feedbackEn: ok
          ? 'Target simulation state achieved!'
          : '$matched/${expected.length} simulation outputs within target range.',
      feedbackMs: ok
          ? 'Keadaan simulasi sasaran dicapai!'
          : '$matched/${expected.length} output simulasi dalam julat sasaran.',
      strategy: strategy,
    );
  }

  static QuizEvaluationResult _evalCodeTracing(
    QuizQuestion q,
    Map<String, dynamic> r,
    EvaluationStrategy strategy,
  ) {
    final userTrace = ((r['traceValues'] as List?) ?? const [])
        .map((e) => e.toString().trim())
        .toList();
    final expectedTrace =
        ((q.interactionData?['expectedTrace'] as List?) ?? const [])
            .map((e) => e.toString().trim())
            .toList();
    if (expectedTrace.isEmpty) {
      return _evalFillBlanks(q, r, strategy);
    }
    int matched = 0;
    for (int i = 0; i < expectedTrace.length && i < userTrace.length; i++) {
      if (userTrace[i].toLowerCase() == expectedTrace[i].toLowerCase()) {
        matched++;
      }
    }
    final ok = matched == expectedTrace.length;
    final ratio = expectedTrace.isEmpty ? 0.0 : matched / expectedTrace.length;
    return QuizEvaluationResult(
      isCorrect: ok,
      isPartiallyCorrect: !ok && matched > 0,
      scoreRatio: ratio,
      earnedPoints: (q.points * ratio).round(),
      feedbackEn: ok
          ? 'All trace steps verified!'
          : '$matched/${expectedTrace.length} trace cells correct.',
      feedbackMs: ok
          ? 'Semua langkah jejak disahkan!'
          : '$matched/${expectedTrace.length} sel jejak betul.',
      strategy: strategy,
    );
  }

  static QuizEvaluationResult _evalPseudocode(
    QuizQuestion q,
    Map<String, dynamic> r,
    EvaluationStrategy strategy,
  ) {
    final lines = ((r['pseudocode'] as List?) ?? const [])
        .map((e) => e.toString())
        .toList();
    final eval = PseudocodeEvaluator.evaluate(
      studentSource: lines.join('\n'),
      expectedLines: q.expectedPseudocode,
    );
    final ok = eval.isCorrect;
    final ratio = eval.scoreRatio;
    return QuizEvaluationResult(
      isCorrect: ok,
      isPartiallyCorrect: !ok && ratio >= 0.4,
      requiresReview: eval.requiresReview,
      scoreRatio: ratio,
      earnedPoints: (q.points * ratio).round(),
      feedbackEn: eval.feedbackEn,
      feedbackMs: eval.feedbackMs,
      strategy: strategy,
    );
  }

  static QuizEvaluationResult _evalFlowchart(
    QuizQuestion q,
    Map<String, dynamic> r,
    EvaluationStrategy strategy,
  ) {
    if (r.containsKey('selectedIndex') && q.correctOptionIndex >= 0) {
      return _evalExactMatch(q, r, strategy);
    }
    final graph = r['flowchart'] as FlowchartGraph?;
    final expected = q.expectedFlowchart;
    if (graph == null || expected == null) {
      return QuizEvaluationResult(
        isCorrect: false,
        scoreRatio: 0.0,
        earnedPoints: 0,
        feedbackEn: 'Build the flowchart before checking.',
        feedbackMs: 'Bina carta alir sebelum menyemak.',
        strategy: strategy,
      );
    }
    final res = FlowchartEvaluator.evaluate(student: graph, expected: expected);
    final ratio = (res.scorePercent / 100.0).clamp(0.0, 1.0);
    final ok = res.isPassed;
    return QuizEvaluationResult(
      isCorrect: ok,
      isPartiallyCorrect: !ok && ratio >= 0.4,
      scoreRatio: ratio,
      earnedPoints: (q.points * ratio).round(),
      feedbackEn: res.feedbackEn,
      feedbackMs: res.feedbackMs,
      strategy: strategy,
    );
  }

  static QuizEvaluationResult _evalRubric(
    QuizQuestion q,
    Map<String, dynamic> r,
    EvaluationStrategy strategy,
  ) {
    final text = (r['text'] ?? '').toString().trim();
    final steps = (r['steps'] as Map?)?.values
            .map((e) => e.toString().trim())
            .where((s) => s.isNotEmpty)
            .join(' ') ??
        '';
    final combined = '$text $steps'.trim();
    if (combined.isEmpty) {
      return QuizEvaluationResult(
        isCorrect: false,
        requiresReview: true,
        scoreRatio: 0.0,
        earnedPoints: 0,
        feedbackEn: 'Write your response before submitting.',
        feedbackMs: 'Tulis jawapan anda sebelum menghantar.',
        strategy: strategy,
      );
    }
    final normalized = _normalizeText(combined);
    final acceptedExact = <String>[
      ...q.acceptableAnswers,
      if (q.sampleAnswer.trim().isNotEmpty) q.sampleAnswer,
    ].map(_normalizeText).where((s) => s.isNotEmpty).toList();
    if (acceptedExact.contains(normalized)) {
      return QuizEvaluationResult(
        isCorrect: true,
        assessmentStatus: AssessmentStatus.automaticallyGraded,
        scoreRatio: 1.0,
        earnedPoints: q.points,
        feedbackEn: 'Exact / accepted answer matched!',
        feedbackMs: 'Jawapan tepat / diterima sepadan!',
        matchedDetails: [combined],
        strategy: strategy,
      );
    }

    // Structured Rubric Criteria if provided
    final rawCriteria = q.interactionData?['rubricCriteria'] as List?;
    if (rawCriteria != null && rawCriteria.isNotEmpty) {
      int totalMarks = 0;
      int earnedMarks = 0;
      final matched = <String>[];
      final missing = <String>[];
      final tokens = normalized.split(' ').where((w) => w.isNotEmpty).toList();
      final spellTol =
          (q.interactionData?['spellingTolerance'] as num?)?.toInt() ?? 1;

      for (final item in rawCriteria) {
        if (item is Map) {
          final desc = item['description']?.toString() ?? 'Criterion';
          final marks = (item['marks'] as num?)?.toInt() ?? 1;
          final kws = (item['keywords'] as List? ?? const [])
              .map((e) => e.toString().trim().toLowerCase())
              .where((k) => k.isNotEmpty)
              .toList();
          totalMarks += marks;
          final hit = kws.isEmpty ||
              kws.any((k) => _matchesConcept(normalized, tokens, k, spellTol));
          if (hit) {
            earnedMarks += marks;
            matched.add('$desc (+$marks)');
          } else {
            missing.add('$desc (-$marks)');
          }
        } else {
          final kw = item.toString().trim();
          if (kw.isEmpty) continue;
          totalMarks += 1;
          final hit = _matchesConcept(
              normalized, tokens, kw.toLowerCase(), spellTol);
          if (hit) {
            earnedMarks += 1;
            matched.add(kw);
          } else {
            missing.add(kw);
          }
        }
      }
      final ratio = totalMarks > 0 ? earnedMarks / totalMarks : 0.0;
      final ok = ratio >= 0.75;
      return QuizEvaluationResult(
        isCorrect: ok,
        isPartiallyCorrect: !ok && ratio > 0,
        requiresReview: !ok && (ratio == 0 || ratio >= 0.35),
        assessmentStatus: ok
            ? AssessmentStatus.automaticallyGraded
            : (ratio > 0
                ? AssessmentStatus.partiallyGraded
                : AssessmentStatus.needsReview),
        scoreRatio: ratio,
        earnedPoints: (q.points * ratio).round(),
        feedbackEn: ok
            ? 'Rubric criteria satisfied ($earnedMarks/$totalMarks marks).'
            : 'Earned $earnedMarks/$totalMarks marks. Review missing criteria.',
        feedbackMs: ok
            ? 'Kriteria rubrik dipenuhi ($earnedMarks/$totalMarks markah).'
            : 'Memperoleh $earnedMarks/$totalMarks markah. Semak kriteria yang tertinggal.',
        matchedDetails: matched,
        missingDetails: missing,
        strategy: strategy,
      );
    }

    final keywords = <String>[
      ...((q.interactionData?['keywords'] as List?) ?? const [])
          .map((e) => e.toString().trim().toLowerCase()),
      ...q.acceptableAnswers.map((e) => e.trim().toLowerCase()),
    ].where((k) => k.isNotEmpty).toList();

    final tokens = normalized.split(' ').where((w) => w.isNotEmpty).toList();
    final spellTol =
        (q.interactionData?['spellingTolerance'] as num?)?.toInt() ?? 1;

    if (keywords.isNotEmpty) {
      final matched = keywords
          .where((k) => _matchesConcept(normalized, tokens, k, spellTol))
          .toList();
      final missing = keywords
          .where((k) => !_matchesConcept(normalized, tokens, k, spellTol))
          .toList();
      final ratio = matched.length / keywords.length;
      // Never accept solely because 1 keyword matched when multiple concepts exist
      final ok = keywords.length == 1
          ? matched.length == 1
          : ratio >= 0.70;
      final isSubstantiveUncertain = !ok && tokens.length >= 6;
      return QuizEvaluationResult(
        isCorrect: ok,
        isPartiallyCorrect: !ok && matched.isNotEmpty,
        requiresReview: isSubstantiveUncertain,
        assessmentStatus: ok
            ? AssessmentStatus.automaticallyGraded
            : (isSubstantiveUncertain
                ? AssessmentStatus.needsReview
                : AssessmentStatus.partiallyGraded),
        scoreRatio: ratio,
        earnedPoints: (q.points * ratio).round(),
        feedbackEn: ok
            ? 'Concepts verified (${matched.length}/${keywords.length}).'
            : (isSubstantiveUncertain
                ? 'Needs Review: matched ${matched.length}/${keywords.length} expected terms; your phrasing may still be valid.'
                : 'Partial match (${matched.length}/${keywords.length} concepts).'),
        feedbackMs: ok
            ? 'Konsep disahkan (${matched.length}/${keywords.length}).'
            : (isSubstantiveUncertain
                ? 'Perlu Semakan: ${matched.length}/${keywords.length} istilah sepadan; ayat anda mungkin masih sah.'
                : 'Padanan separa (${matched.length}/${keywords.length} konsep).'),
        matchedDetails: matched,
        missingDetails: missing,
        strategy: strategy,
      );
    }

    // Without explicit keywords, never falsely mark a substantive written answer wrong
    final wordCount = tokens.length;
    final ratio = wordCount >= 12 ? 0.85 : (wordCount / 12).clamp(0.3, 0.8);
    return QuizEvaluationResult(
      isCorrect: false,
      isPartiallyCorrect: true,
      requiresReview: true,
      assessmentStatus: AssessmentStatus.needsReview,
      scoreRatio: ratio,
      earnedPoints: (q.points * ratio).round(),
      feedbackEn:
          'Needs Review ($wordCount words recorded). Compare your reasoning with the rubric & sample answer.',
      feedbackMs:
          'Perlu Semakan ($wordCount patah perkataan direkodkan). Bandingkan dengan rubrik & contoh jawapan.',
      strategy: strategy,
    );
  }

  static String _normalizeText(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'[^\w\s]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  static const Map<String, List<String>> _synonymGroups = {
    'amperes': ['ampere', 'amps', 'amp', 'a'],
    'ampere': ['amperes', 'amps', 'amp', 'a'],
    'current': ['arus', 'i'],
    'voltage': ['voltan', 'potential difference', 'emf', 'v'],
    'resistance': ['rintangan', 'ohm', 'ohms'],
    'loop': ['gelung', 'iteration', 'repetition'],
    'variable': ['pemboleh ubah', 'identifier'],
  };

  static bool _matchesConcept(
    String normalizedText,
    List<String> tokens,
    String concept,
    int spellingTolerance,
  ) {
    final c = _normalizeText(concept);
    if (c.isEmpty) return false;
    final variants = <String>{c, ...?_synonymGroups[c]};
    for (final v in variants) {
      if (v.length <= 2) {
        if (tokens.contains(v)) return true;
      } else {
        if (normalizedText.contains(v)) return true;
        if (spellingTolerance > 0 && v.length >= 5) {
          for (final tok in tokens) {
            if (_levenshtein(tok, v) <= spellingTolerance) return true;
          }
        }
      }
    }
    return false;
  }

  static int _levenshtein(String a, String b) {
    if (a == b) return 0;
    if (a.isEmpty) return b.length;
    if (b.isEmpty) return a.length;
    var prev = List<int>.generate(b.length + 1, (j) => j);
    for (int i = 1; i <= a.length; i++) {
      final curr = List<int>.filled(b.length + 1, 0);
      curr[0] = i;
      for (int j = 1; j <= b.length; j++) {
        final cost = a[i - 1] == b[j - 1] ? 0 : 1;
        curr[j] = [
          curr[j - 1] + 1,
          prev[j] + 1,
          prev[j - 1] + cost,
        ].reduce(math.min);
      }
      prev = curr;
    }
    return prev[b.length];
  }

  static QuizEvaluationResult _evalConfidenceOrSelf(
    QuizQuestion q,
    Map<String, dynamic> r,
    EvaluationStrategy strategy,
  ) {
    if (q.effectiveCanonicalTypeId == 'speech_pronunciation') {
      final spoken = (r['spokenText'] ?? '').toString().trim();
      final target =
          (q.interactionData?['targetPhrase'] ?? q.sampleAnswer).toString().trim();
      if (spoken.isEmpty) {
        return QuizEvaluationResult(
          isCorrect: false,
          countsTowardScore: true,
          scoreRatio: 0.0,
          earnedPoints: 0,
          feedbackEn: 'Tap the microphone and pronounce "$target" aloud first.',
          feedbackMs: 'Ketik mikrofon dan sebut "$target" dahulu.',
          strategy: strategy,
        );
      }
      final sim = (r['similarity'] is num)
          ? (r['similarity'] as num).toDouble().clamp(0.0, 1.0)
          : (() {
              final a = _normalizeText(spoken);
              final b = _normalizeText(target);
              if (a.isEmpty || b.isEmpty) return 0.0;
              if (a == b || a.contains(b)) return 1.0;
              final d = _levenshtein(a, b);
              return (1.0 - (d / math.max(a.length, b.length))).clamp(0.0, 1.0);
            })();
      final pct = (sim * 100).round();
      final passed = sim >= 0.72;
      return QuizEvaluationResult(
        isCorrect: passed,
        isPartiallyCorrect: !passed && sim >= 0.45,
        countsTowardScore: true,
        scoreRatio: sim,
        earnedPoints: passed ? q.points : (q.points * sim).round(),
        feedbackEn: passed
            ? 'Clear pronunciation! Heard "$spoken" ($pct% match).'
            : 'Heard "$spoken" ($pct% match). Target: "$target".',
        feedbackMs: passed
            ? 'Sebutan jelas! Didengar "$spoken" ($pct% padanan).'
            : 'Didengar "$spoken" ($pct% padanan). Sasaran: "$target".',
        strategy: strategy,
      );
    }

    return QuizEvaluationResult(
      isCorrect: true,
      countsTowardScore: false,
      requiresReview: false,
      scoreRatio: 1.0,
      earnedPoints: 0,
      feedbackEn:
          'Recorded! Self-reflection and confidence checks help guide your study without affecting your score.',
      feedbackMs:
          'Direkodkan! Refleksi kendiri dan semakan keyakinan membantu pembelajaran tanpa menjejaskan markah.',
      strategy: strategy,
    );
  }

  static QuizEvaluationResult _evalPeerRubric(
    QuizQuestion q,
    Map<String, dynamic> r,
    EvaluationStrategy strategy,
  ) {
    final comment = (r['peerComment'] ?? r['text'] ?? '').toString().trim();
    final hasScore = r['peerScore'] != null;
    final ready = comment.length >= 8 && hasScore;
    return QuizEvaluationResult(
      isCorrect: ready,
      isPartiallyCorrect: !ready && (comment.isNotEmpty || hasScore),
      requiresReview: true,
      scoreRatio: ready ? 1.0 : 0.5,
      earnedPoints: ready ? q.points : (q.points * 0.5).round(),
      feedbackEn: ready
          ? 'Peer review saved locally (syncs when connected to a class workspace).'
          : 'Select rubric scores and write constructive feedback.',
      feedbackMs: ready
          ? 'Semakan rakan sebaya disimpan secara tempatan.'
          : 'Pilih skor rubrik dan tulis maklum balas yang membina.',
      strategy: strategy,
    );
  }
}
