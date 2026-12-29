import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';
import '../models/flowchart_model.dart';
import '../models/btx_capability_registry.dart';
import '../models/pseudocode_engine.dart';
import '../models/quiz_evaluation_engine.dart';
import '../models/quiz_learning_model.dart';
import '../services/btx_package_service.dart';
import '../services/hf_service.dart';
import '../services/learn_service.dart';
import '../theme/learn_design_system.dart';
import '../widgets/bilingual_text_renderer.dart';
import '../widgets/flowchart_builder_widget.dart';
import '../widgets/formatted_study_text.dart';
import '../widgets/learn_diagram_canvas.dart';
import '../widgets/pseudocode_editor_widget.dart';
import '../widgets/question_content_renderer.dart';
import '../widgets/quiz_renderers/quiz_renderer_base.dart';
import '../widgets/quiz_renderers/quiz_renderer_dispatcher.dart';
import '../widgets/safe_svg_renderer.dart';
import '../widgets/scientific_calculator_sheet.dart';
import '../widgets/tactile_quiz_kit.dart';

/// Reusable Interactive Quiz & Assessment Engine (Task 8 / Section 6).
/// Supports all 12 question types, single-question interactive progression,
/// immediate feedback, XP & hearts gamification, interrupted session restore,
/// answer review, and comprehensive completion summary.
class LearnQuizEngineScreen extends StatefulWidget {
  final LearningTopic course;
  final LearnChapter chapter;
  final LearnQuizAssessment assessment;
  final InterruptedQuizSession? resumeSession;
  final VoidCallback? onContinueNextLesson;
  final bool isDemoMode;
  final bool markChapterCompletedOnPass;
  final bool allowQuestionRecycle;
  final bool preserveQuestionOrder;
  final bool showPreQuizPrimer;
  final ValueChanged<QuizAttemptRecord>? onQuizCompleted;

  const LearnQuizEngineScreen({
    super.key,
    required this.course,
    required this.chapter,
    required this.assessment,
    this.resumeSession,
    this.onContinueNextLesson,
    this.isDemoMode = false,
    this.markChapterCompletedOnPass = true,
    this.allowQuestionRecycle = true,
    this.preserveQuestionOrder = false,
    this.showPreQuizPrimer = true,
    this.onQuizCompleted,
  });

  @override
  State<LearnQuizEngineScreen> createState() => _LearnQuizEngineScreenState();
}

class _LearnQuizEngineScreenState extends State<LearnQuizEngineScreen> {
  late List<QuizQuestion> _questions;
  int _currentIndex = 0;
  int _correctCount = 0;
  int _earnedXp = 0;
  late int _remainingHearts;
  int _elapsedSeconds = 0;
  late int _remainingTimerSeconds;
  Timer? _clockTimer;

  // Per-question interactive state
  bool _hasCheckedCurrent = false;
  bool _isCurrentCorrect = false;
  bool _isQuizCompleted = false;
  QuizAttemptRecord? _finalRecord;

  // Paginated Pre-Quiz Quick Primer state (swipeable short cards before quiz begins)
  late final List<PreQuizPrimerCard> _primerCards;
  bool _showingPrimer = false;
  int _primerPage = 0;
  final PageController _primerPageCtrl = PageController();

  int? _selectedOptionIndex;
  final Set<int> _selectedMultiIndices = {};
  final TextEditingController _textAnswerController = TextEditingController();
  String? _selectedDiagramHotspotId;

  // Matching state: leftKey -> rightVal
  final Map<String, String> _matchedPairs = {};
  String? _activeLeftMatchKey;
  List<String> _shuffledRightValues = [];

  // Ordering state: current list of option indices
  List<int> _currentOrderIndices = [];

  // Flowchart & Pseudocode Builder state
  FlowchartGraph _currentFlowchart = const FlowchartGraph();
  List<PseudocodeLine> _currentPseudocode = const [];
  String _pseudocodeSource = '';
  bool _useCodePseudocodeEditor = true;
  FlowchartGraph? _generatedPreviewFlowchart;
  FlowchartEvaluationResult? _flowchartResult;
  PseudocodeEvaluationResult? _pseudocodeEvalResult;
  bool _showExpectedFlowchart = false;

  // Unified 61-type renderer & evaluation state
  Map<String, dynamic> _rendererResponse = {};
  QuizEvaluationResult? _rendererEvaluation;
  QuizInteractionPhase _interactionPhase = QuizInteractionPhase.initial;

  // History for Review Answers screen
  final Map<String, String> _userAnswerSummaryByQuestion = {};
  final Map<String, bool> _correctnessByQuestion = {};
  final Set<String> _recycledQuestionIds = {};

  GamificationConfig get _config => widget.assessment.config;
  QuizQuestion get _question => _questions[_currentIndex];

  int _difficultyRank(String raw) {
    final d = raw.trim().toLowerCase();
    if (d.contains('easy') || d.contains('basic') || d.contains('senang')) return 0;
    if (d.contains('medium') || d.contains('inter') || d.contains('sederhana')) return 1;
    if (d.contains('hard') || d.contains('adv') || d.contains('susah')) return 2;
    if (d.contains('expert') || d.contains('pakar') || d.contains('boss')) return 3;
    return 1;
  }

  bool _isTypedSubjectiveQuestion(QuizQuestion q) {
    if (q.isSubjective) return true;
    final tid = q.effectiveCanonicalTypeId.toLowerCase();
    const typedIds = {
      'numerical',
      'math_response',
      'fill_in_blank',
      'fill_in_the_blank',
      'short_answer',
      'long_answer',
      'explain_why',
      'show_your_working',
      'structured_problem_solving',
      'unit_conversion',
      'problem_solving',
      'calculation_steps',
      'equation_completion',
      'cloze_type',
      'code_completion',
      'code_write_run',
      'flowchart_builder',
      'pseudocode_completion',
    };
    if (q.type == QuizQuestionType.mathResponse ||
        q.type == QuizQuestionType.typeAnswer ||
        q.type == QuizQuestionType.shortAnswer ||
        q.type == QuizQuestionType.longAnswer ||
        q.type == QuizQuestionType.flowchartBuilder ||
        q.type == QuizQuestionType.pseudocodeBuilder) {
      return true;
    }
    return typedIds.contains(tid) &&
        (q.options.isEmpty || q.correctOptionIndex < 0);
  }

  List<QuizQuestion> _shufflePreservingDifficultyRamp(
    List<QuizQuestion> list,
    Random rng,
  ) {
    final reviews = list.where((q) => q.isSpacedReviewQuestion).toList();
    final mainQs = list.where((q) => !q.isSpacedReviewQuestion).toList();

    List<QuizQuestion> rampGroup(List<QuizQuestion> src) {
      final buckets = <int, List<QuizQuestion>>{0: [], 1: [], 2: [], 3: []};
      for (final q in src) {
        buckets[_difficultyRank(q.difficulty)]!.add(q);
      }
      final out = <QuizQuestion>[];
      for (int rank = 0; rank <= 3; rank++) {
        final tier = buckets[rank]!;
        if (tier.length > 1) tier.shuffle(rng);
        out.addAll(tier);
      }
      return out;
    }

    final objMain =
        mainQs.where((q) => !_isTypedSubjectiveQuestion(q)).toList();
    final subjMain =
        mainQs.where(_isTypedSubjectiveQuestion).toList();
    return [
      ...rampGroup(reviews),
      ...rampGroup(objMain),
      ...rampGroup(subjMain),
    ];
  }

  @override
  void initState() {
    super.initState();
    _questions = List<QuizQuestion>.from(widget.assessment.questions);
    if (widget.resumeSession == null) {
      final rng = Random();
      if (!widget.isDemoMode &&
          !widget.preserveQuestionOrder &&
          _config.randomizeQuestions) {
        _questions = _shufflePreservingDifficultyRamp(_questions, rng);
      }
      _questions = _questions
          .map((q) => _shuffleChoiceOptionsIfApplicable(q, rng))
          .toList();
    }
    _remainingHearts = _config.maxHearts;
    _remainingTimerSeconds = _config.timeLimitSeconds;

    if (widget.resumeSession != null &&
        widget.resumeSession!.assessmentId == widget.assessment.id) {
      final s = widget.resumeSession!;
      _currentIndex = s.currentQuestionIndex.clamp(0, _questions.length - 1);
      _correctCount = s.correctSoFar;
      _earnedXp = s.xpSoFar;
      _remainingHearts = s.remainingHearts;
      _elapsedSeconds = s.elapsedSeconds;
    }

    if (!widget.isDemoMode) {
      LearnService.instance.recordCourseAccess(
        widget.course.id,
        chapterId: widget.chapter.id,
        activityType: 'quiz',
      );
    }

    _primerCards = _buildEffectivePrimerCards();
    _showingPrimer = widget.showPreQuizPrimer &&
        widget.resumeSession == null &&
        !widget.isDemoMode &&
        _primerCards.isNotEmpty;

    _prepareQuestionInteractiveState();
    if (!_showingPrimer) {
      _startClock();
    }
  }

  List<PreQuizPrimerCard> _buildEffectivePrimerCards() {
    if (widget.assessment.preQuizCards.isNotEmpty) {
      return widget.assessment.preQuizCards;
    }
    final lang = LearnService.instance.langCode;
    final cards = <PreQuizPrimerCard>[];

    // 1. Pull key equations & definitions from chapter notes / cheatsheet into bite-sized cards
    final sourceBlocks = <StudyNoteBlock>[
      ...widget.chapter.cheatsheet,
      ...widget.chapter.noteBlocks,
    ];

    final formulaLines = <String>[];
    final trapBullets = <String>[];
    final conceptBullets = <String>[];

    for (final b in sourceBlocks) {
      final title = b.localizedTitle(lang).trim();
      final body = b.localizedContent(lang).trim();
      final items = b.localizedItems(lang);

      if (b.type == StudyNoteBlockType.equation && body.isNotEmpty) {
        if (formulaLines.length < 3) {
          formulaLines.add(title.isNotEmpty ? '**$title**\n$body' : body);
        }
      } else if (b.type == StudyNoteBlockType.calloutHighlight &&
          body.isNotEmpty) {
        if (trapBullets.length < 3) {
          trapBullets.add(_compactLine(body, maxLen: 170));
        }
      } else if (b.type == StudyNoteBlockType.keyTakeaways &&
          items.isNotEmpty) {
        for (final it in items.take(3)) {
          if (trapBullets.length < 4) {
            trapBullets.add(_compactLine(it, maxLen: 160));
          }
        }
      } else if (b.type == StudyNoteBlockType.definition && body.isNotEmpty) {
        if (conceptBullets.length < 3) {
          final prefix = title.isNotEmpty ? '**$title:** ' : '';
          conceptBullets.add('$prefix${_compactLine(body, maxLen: 165)}');
        }
      }
    }

    // Card 1: Core Concepts (always fits 1 screen)
    if (conceptBullets.isNotEmpty) {
      cards.add(PreQuizPrimerCard(
        title: widget.chapter.localizedTitle(lang),
        badge: lang == 'ms' ? 'Konsep Asas' : 'Core Concept',
        bullets: conceptBullets.take(3).toList(),
        tip: lang == 'ms'
            ? 'Baca sepintas lalu sebelum mula kuiz — soalan awal bermula dari asas.'
            : 'Quick 30-second recap before you start — early questions warm you up first.',
      ));
    }

    // Card 2: Key Formulas (if present)
    if (formulaLines.isNotEmpty) {
      cards.add(PreQuizPrimerCard(
        title: lang == 'ms' ? 'Formula Penting' : 'Key Formulas',
        badge: 'Formula',
        formula: formulaLines.first,
        bullets: formulaLines.skip(1).take(2).toList(),
        tip: lang == 'ms'
            ? 'Pastikan unit dan tanda positif/negatif disemak sebelum mengganti nilai.'
            : 'Double-check units and +/- signs before substituting values.',
      ));
    }

    // Card 3: Exam Traps / Quick Checklist
    if (trapBullets.isNotEmpty) {
      cards.add(PreQuizPrimerCard(
        title: lang == 'ms' ? 'Perangkap Biasa & Tip' : 'Common Traps & Tips',
        badge: lang == 'ms' ? 'Tip Cikgu' : 'Exam Trap',
        bullets: trapBullets.take(3).toList(),
      ));
    }

    // Fallback if chapter had only subtopics / description
    if (cards.isEmpty && widget.chapter.subtopics.isNotEmpty) {
      cards.add(PreQuizPrimerCard(
        title: widget.chapter.localizedTitle(lang),
        badge: lang == 'ms' ? 'Ringkasan Topik' : 'Topic Briefing',
        bullets: widget.chapter.subtopics.take(4).toList(),
      ));
    }

    return cards;
  }

  String _compactLine(String raw, {int maxLen = 165}) {
    final cleaned = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (cleaned.length <= maxLen) return cleaned;
    return '${cleaned.substring(0, maxLen - 1).trimRight()}…';
  }

  void _dismissPrimerAndStartQuiz() {
    HapticFeedback.mediumImpact();
    setState(() => _showingPrimer = false);
    _startClock();
  }

  @override
  void didUpdateWidget(covariant LearnQuizEngineScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.assessment.questions.length == _questions.length &&
        widget.assessment.questions.isNotEmpty &&
        _currentIndex < widget.assessment.questions.length &&
        widget.assessment.questions[_currentIndex].question !=
            _questions[_currentIndex].question) {
      _questions = List<QuizQuestion>.from(widget.assessment.questions);
    }
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _textAnswerController.dispose();
    _primerPageCtrl.dispose();
    super.dispose();
  }

  static const Set<String> _shuffleableChoiceTypes = {
    'multiple_choice',
    'multiple_select',
    'choose_best_sentence',
    'odd_one_out',
    'identify_incorrect_statement',
    'scenario_based',
    'assertion_reason',
    'assertion_reason_mcq',
    'formula_selection',
    'fault_diagnosis',
    'predict_output',
    'image_identification',
    'image_selection',
    'graph_interpretation',
    'find_difference',
    'diagram_comparison',
    'audio_listening',
    'video_comprehension',
    'cloze_passage',
  };

  QuizQuestion _shuffleChoiceOptionsIfApplicable(QuizQuestion q, Random rng) {
    final typeId = q.effectiveCanonicalTypeId;

    // Shuffle per-slot dropdown choices (e.g. diagram_completion)
    Map<String, dynamic>? updatedInteraction = q.interactionData;
    if (q.interactionData?['slotOptions'] is Map) {
      final origMap = q.interactionData!['slotOptions'] as Map;
      final shuffledSlots = <String, List<String>>{};
      for (final e in origMap.entries) {
        if (e.value is List) {
          final list = (e.value as List).map((x) => x.toString()).toList()
            ..shuffle(rng);
          shuffledSlots[e.key.toString()] = list;
        }
      }
      updatedInteraction = {
        ...q.interactionData!,
        'slotOptions': shuffledSlots,
      };
    }

    if (!_shuffleableChoiceTypes.contains(typeId) || q.options.length < 2) {
      return updatedInteraction != q.interactionData
          ? q.copyWith(interactionData: updatedInteraction)
          : q;
    }

    final indices = List<int>.generate(q.options.length, (i) => i)..shuffle(rng);
    final newOptions = [for (final idx in indices) q.options[idx]];
    final newOptionsLoc = q.optionsLocalized != null &&
            q.optionsLocalized!.length == q.options.length
        ? [for (final idx in indices) q.optionsLocalized![idx]]
        : q.optionsLocalized;
    final newOptionImages = q.optionImages.length == q.options.length
        ? [for (final idx in indices) q.optionImages[idx]]
        : q.optionImages;
    final newCorrectIndex = q.correctOptionIndex >= 0
        ? indices.indexOf(q.correctOptionIndex)
        : q.correctOptionIndex;
    final newCorrectIndices = q.correctOptionIndices
        .map((oldIdx) => indices.indexOf(oldIdx))
        .where((i) => i >= 0)
        .toList();
    return q.copyWith(
      options: newOptions,
      optionsLocalized: newOptionsLoc,
      optionImages: newOptionImages,
      correctOptionIndex: newCorrectIndex,
      correctOptionIndices: newCorrectIndices,
      interactionData: updatedInteraction,
    );
  }

  void _startClock() {
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted || _isQuizCompleted) {
        timer.cancel();
        return;
      }
      setState(() {
        _elapsedSeconds++;
        if (_config.enableTimer) {
          if (_remainingTimerSeconds <= 1) {
            _remainingTimerSeconds = 0;
            _finishQuiz();
          } else {
            _remainingTimerSeconds--;
          }
        }
      });
    });
  }

  void _prepareQuestionInteractiveState() {
    _hasCheckedCurrent = false;
    _isCurrentCorrect = false;
    _selectedOptionIndex = null;
    _selectedMultiIndices.clear();
    _textAnswerController.clear();
    _selectedDiagramHotspotId = null;
    _matchedPairs.clear();
    _activeLeftMatchKey = null;
    _flowchartResult = null;
    _pseudocodeEvalResult = null;
    _generatedPreviewFlowchart = null;
    _showExpectedFlowchart = false;
    _rendererResponse = {};
    _rendererEvaluation = null;
    _interactionPhase = QuizInteractionPhase.initial;

    final q = _question;
    _currentFlowchart = q.starterFlowchart ?? const FlowchartGraph();
    _currentPseudocode = PseudocodeLine.parseLines(q.starterPseudocode);
    _pseudocodeSource = q.starterPseudocode.isNotEmpty
        ? q.starterPseudocode.join('\n')
        : 'START\n  \nEND';
    if (q.type == QuizQuestionType.matching ||
        q.type == QuizQuestionType.dragAndDrop) {
      _shuffledRightValues = q.matchingPairs.values.toList();
      if (_shuffledRightValues.length > 1) {
        // Deterministic rotation so pairs aren't already aligned
        final first = _shuffledRightValues.removeAt(0);
        _shuffledRightValues.add(first);
      }
    } else if (q.type == QuizQuestionType.ordering ||
        q.type == QuizQuestionType.sentenceOrdering ||
        q.type == QuizQuestionType.processOrdering) {
      _currentOrderIndices = List<int>.generate(q.options.length, (i) => i);
      if (_currentOrderIndices.length > 1) {
        // Rotate by 1 so the learner actively reorders
        final first = _currentOrderIndices.removeAt(0);
        _currentOrderIndices.add(first);
      }
    }
  }

  bool get _canCheckAnswer {
    if (_hasCheckedCurrent) return false;
    final q = _question;
    if (q.canonicalTypeId != null && q.canonicalTypeId!.isNotEmpty) {
      final t = q.effectiveCanonicalTypeId;
      if (_rendererResponse.isNotEmpty) return true;
      return t == 'sentence_ordering' ||
          t == 'paragraph_ordering' ||
          t == 'process_sequencing' ||
          t == 'ranking' ||
          t == 'code_ordering' ||
          t == 'equation_balancing' ||
          t == 'simulation_based' ||
          t == 'self_assessment';
    }
    switch (q.type) {
      case QuizQuestionType.multipleChoice:
      case QuizQuestionType.chooseBestSentence:
      case QuizQuestionType.imageSelection:
      case QuizQuestionType.trueFalse:
      case QuizQuestionType.imageQuestion:
      case QuizQuestionType.videoQuestion:
      case QuizQuestionType.audioQuestion:
      case QuizQuestionType.codeQuestion:
        return _selectedOptionIndex != null ||
            (q.type == QuizQuestionType.codeQuestion &&
                _textAnswerController.text.trim().isNotEmpty);
      case QuizQuestionType.diagramQuestion:
        return _selectedDiagramHotspotId != null || _selectedOptionIndex != null;
      case QuizQuestionType.multipleSelection:
        return _selectedMultiIndices.isNotEmpty;
      case QuizQuestionType.fillInBlank:
      case QuizQuestionType.typeAnswer:
      case QuizQuestionType.mathResponse:
      case QuizQuestionType.shortAnswer:
      case QuizQuestionType.longAnswer:
        return _textAnswerController.text.trim().isNotEmpty ||
            _selectedOptionIndex != null;
      case QuizQuestionType.matching:
      case QuizQuestionType.dragAndDrop:
        return q.matchingPairs.isEmpty
            ? _selectedOptionIndex != null
            : _matchedPairs.length == q.matchingPairs.length;
      case QuizQuestionType.ordering:
      case QuizQuestionType.sentenceOrdering:
      case QuizQuestionType.processOrdering:
        return _currentOrderIndices.isNotEmpty;
      case QuizQuestionType.flowchartBuilder:
        if (q.flowchartMode == FlowchartQuestionMode.selectCorrectFlowchart) {
          return _selectedOptionIndex != null;
        }
        if (q.flowchartMode == FlowchartQuestionMode.flowchartToPseudocode) {
          return _currentPseudocode.isNotEmpty;
        }
        return _currentFlowchart.nodes.isNotEmpty;
      case QuizQuestionType.pseudocodeBuilder:
        return _useCodePseudocodeEditor
            ? _pseudocodeSource.trim().isNotEmpty
            : _currentPseudocode.isNotEmpty;
    }
  }

  void _checkCurrentAnswer() {
    if (!_canCheckAnswer || _hasCheckedCurrent) return;
    HapticFeedback.mediumImpact();

    final q = _question;
    bool correct = false;
    String userSummary = '';

    if (q.canonicalTypeId != null && q.canonicalTypeId!.isNotEmpty) {
      final eval = QuizEvaluationEngine.evaluate(
        question: q,
        response: _rendererResponse,
        lang: LearnService.instance.langCode,
      );
      _rendererEvaluation = eval;
      _interactionPhase = eval.resultPhase;
      correct = eval.isCorrect;
      userSummary = eval.localizedFeedback(LearnService.instance.langCode);

      // Sync weak-topic / confidence / peer diagnostics to adaptive engine & lecturer cloud
      final cType = q.effectiveCanonicalTypeId;
      if (cType == 'weak_topic_check' ||
          cType == 'subtopic_confidence' ||
          cType == 'confidence_check' ||
          cType == 'peer_assessment') {
        final weakList = ((_rendererResponse['weakSubtopics'] as List?) ?? const [])
            .map((e) => e.toString())
            .toList();
        final confLevel = _rendererResponse['confidenceLevel'] as int?;
        if (cType == 'confidence_check' &&
            confLevel != null &&
            confLevel <= 2 &&
            weakList.isEmpty) {
          weakList.add(widget.chapter.title);
        }
        final ratings = (_rendererResponse['subtopicRatings'] as Map?)?.map(
          (k, v) => MapEntry(k.toString(), (v as num).toInt()),
        );
        LearnService.instance.recordStudentDiagnostics(
          courseId: widget.course.id,
          chapterId: widget.chapter.id,
          questionType: cType,
          weakSubtopics: weakList,
          confidenceRatings: ratings,
          confidenceLevel: confLevel,
          confusionNote: _rendererResponse['confusionNote']?.toString(),
          peerReview: cType == 'peer_assessment'
              ? {
                  'peerScore': _rendererResponse['peerScore'],
                  'criterionScores': _rendererResponse['criterionScores'],
                  'peerComment': _rendererResponse['peerComment'],
                  'reviewStatus': _rendererResponse['reviewStatus'],
                }
              : null,
        );
      }
    } else {
      switch (q.type) {
      case QuizQuestionType.multipleChoice:
      case QuizQuestionType.trueFalse:
      case QuizQuestionType.imageQuestion:
      case QuizQuestionType.videoQuestion:
      case QuizQuestionType.audioQuestion:
      case QuizQuestionType.codeQuestion:
        if (q.type == QuizQuestionType.codeQuestion &&
            q.options.isEmpty &&
            _textAnswerController.text.trim().isNotEmpty) {
          final typed = _textAnswerController.text.trim().toLowerCase();
          final accepted = <String>{
            if (q.sampleAnswer.trim().isNotEmpty)
              q.sampleAnswer.trim().toLowerCase(),
            ...q.acceptableAnswers.map((a) => a.trim().toLowerCase()),
          };
          correct = accepted.contains(typed);
          userSummary = _textAnswerController.text.trim();
        } else {
          correct = _selectedOptionIndex == q.correctOptionIndex;
          userSummary = (_selectedOptionIndex != null &&
                  _selectedOptionIndex! < q.options.length)
              ? q.options[_selectedOptionIndex!]
              : 'No selection';
        }
        break;

      case QuizQuestionType.diagramQuestion:
        if (q.targetHotspotId != null && _selectedDiagramHotspotId != null) {
          correct = _selectedDiagramHotspotId == q.targetHotspotId;
          final hs = q.diagramHotspots
              .where((h) => h.id == _selectedDiagramHotspotId);
          userSummary =
              hs.isNotEmpty ? hs.first.label : _selectedDiagramHotspotId!;
        } else {
          correct = _selectedOptionIndex == q.correctOptionIndex;
          userSummary = (_selectedOptionIndex != null &&
                  _selectedOptionIndex! < q.options.length)
              ? q.options[_selectedOptionIndex!]
              : 'Selected hotspot';
        }
        break;

      case QuizQuestionType.multipleSelection:
        final expected = q.correctOptionIndices.isNotEmpty
            ? q.correctOptionIndices.toSet()
            : {q.correctOptionIndex};
        correct = _selectedMultiIndices.length == expected.length &&
            _selectedMultiIndices.containsAll(expected);
        userSummary = _selectedMultiIndices
            .where((i) => i >= 0 && i < q.options.length)
            .map((i) => q.options[i])
            .join(', ');
        break;

      case QuizQuestionType.matching:
      case QuizQuestionType.dragAndDrop:
        if (q.matchingPairs.isNotEmpty) {
          correct = true;
          q.matchingPairs.forEach((k, v) {
            if (_matchedPairs[k] != v) correct = false;
          });
          userSummary = _matchedPairs.entries
              .map((e) => '${e.key} → ${e.value}')
              .join('; ');
        } else {
          correct = _selectedOptionIndex == q.correctOptionIndex;
          userSummary = 'Matched';
        }
        break;

      case QuizQuestionType.ordering:
      case QuizQuestionType.sentenceOrdering:
      case QuizQuestionType.processOrdering:
        final expectedOrder = q.correctOptionIndices.isNotEmpty
            ? q.correctOptionIndices
            : List<int>.generate(q.options.length, (i) => i);
        correct = _currentOrderIndices.length == expectedOrder.length;
        for (int i = 0; i < _currentOrderIndices.length && correct; i++) {
          if (_currentOrderIndices[i] != expectedOrder[i]) {
            correct = false;
          }
        }
        userSummary =
            _currentOrderIndices.map((i) => q.options[i]).join(' → ');
        break;

      case QuizQuestionType.chooseBestSentence:
        correct = _selectedOptionIndex == q.correctOptionIndex;
        userSummary = (_selectedOptionIndex != null &&
                _selectedOptionIndex! < q.options.length)
            ? q.options[_selectedOptionIndex!]
            : 'No selection';
        break;

      case QuizQuestionType.imageSelection:
        correct = _selectedOptionIndex == q.correctOptionIndex;
        userSummary = _selectedOptionIndex != null
            ? 'Image ${_selectedOptionIndex! + 1}'
            : 'No selection';
        break;

      case QuizQuestionType.flowchartBuilder:
        if (q.flowchartMode == FlowchartQuestionMode.selectCorrectFlowchart) {
          correct = _selectedOptionIndex == q.correctOptionIndex;
          userSummary = _selectedOptionIndex != null
              ? 'Flowchart ${_selectedOptionIndex! + 1}'
              : 'No selection';
        } else if (q.flowchartMode ==
            FlowchartQuestionMode.flowchartToPseudocode) {
          final eval = FlowchartSafeInterpreter.evaluatePseudocode(
            studentLines: _currentPseudocode,
            expectedLines: q.expectedPseudocode,
          );
          _flowchartResult = eval;
          correct = eval.isPassed;
          userSummary =
              _currentPseudocode.map((e) => e.toFormattedString()).join('\n');
        } else {
          final eval = FlowchartEvaluator.evaluate(
            student: _currentFlowchart,
            expected: q.expectedFlowchart ?? const FlowchartGraph(),
          );
          _flowchartResult = eval;
          correct = eval.isPassed;
          userSummary =
              '${_currentFlowchart.nodes.length} nodes, ${_currentFlowchart.edges.length} edges (${eval.scorePercent}%)';
        }
        break;

      case QuizQuestionType.pseudocodeBuilder:
        if (_useCodePseudocodeEditor) {
          final eval = PseudocodeEvaluator.evaluate(
            studentSource: _pseudocodeSource,
            expectedLines: q.expectedPseudocode,
          );
          _pseudocodeEvalResult = eval;
          correct = eval.isCorrect;
          userSummary = _pseudocodeSource.trim();
        } else {
          final eval = FlowchartSafeInterpreter.evaluatePseudocode(
            studentLines: _currentPseudocode,
            expectedLines: q.expectedPseudocode,
          );
          _flowchartResult = eval;
          correct = eval.isPassed;
          userSummary =
              _currentPseudocode.map((e) => e.toFormattedString()).join('\n');
        }
        break;

      case QuizQuestionType.fillInBlank:
      case QuizQuestionType.typeAnswer:
      case QuizQuestionType.mathResponse:
        final typed = _textAnswerController.text.trim();
        userSummary = typed;
        final normalized = typed.toLowerCase();
        final sampleNorm = q.sampleAnswer.trim().toLowerCase();
        final accepted = <String>{
          if (sampleNorm.isNotEmpty) sampleNorm,
          ...q.acceptableAnswers.map((a) => a.trim().toLowerCase()),
        };
        if (_selectedOptionIndex != null &&
            q.correctOptionIndex >= 0 &&
            _selectedOptionIndex == q.correctOptionIndex) {
          correct = true;
          userSummary = q.options[_selectedOptionIndex!];
        } else if (q.type == QuizQuestionType.mathResponse) {
          final numericTyped = double.tryParse(
              typed.replaceAll(RegExp(r'[^0-9.\-]'), ''));
          final tol = q.numericTolerance ?? 0.01;
          bool numMatch = false;
          if (numericTyped != null) {
            for (final candidate in accepted) {
              final numericCand = double.tryParse(
                  candidate.replaceAll(RegExp(r'[^0-9.\-]'), ''));
              if (numericCand != null &&
                  (numericTyped - numericCand).abs() <= tol) {
                numMatch = true;
                break;
              }
            }
          }
          correct = numMatch ||
              accepted.contains(normalized) ||
              (sampleNorm.isNotEmpty && normalized == sampleNorm);
        } else {
          correct = accepted.contains(normalized) ||
              (sampleNorm.isNotEmpty && normalized == sampleNorm);
        }
        break;

      case QuizQuestionType.shortAnswer:
      case QuizQuestionType.longAnswer:
        final typed = _textAnswerController.text.trim();
        userSummary = typed;
        final normalized = typed.toLowerCase();
        final sampleWords = q.sampleAnswer
            .toLowerCase()
            .split(RegExp(r'[^a-z0-9]+'))
            .where((w) => w.length >= 5)
            .toSet();
        int matchedKeywords = 0;
        for (final w in sampleWords) {
          if (normalized.contains(w)) matchedKeywords++;
        }
        correct = typed.length >= 12 &&
            (matchedKeywords >= 1 || sampleWords.isEmpty);
        // Queue subjective response for optional Instructor review as well
        if (!widget.isDemoMode) {
          LearnService.instance.submitSubjectiveForReview(
            courseId: widget.course.id,
            assessmentId: widget.assessment.id,
            question: q,
            learnerAnswer: typed,
          );
        }
        break;
      }
    }

    setState(() {
      _hasCheckedCurrent = true;
      _isCurrentCorrect = correct;
      _userAnswerSummaryByQuestion[q.id] = userSummary;
      _correctnessByQuestion[q.id] = correct;

      if (correct) {
        _correctCount++;
        if (_config.enableXp) {
          _earnedXp += _config.xpPerCorrectAnswer;
        }
        if (!widget.isDemoMode) {
          LearnService.instance.clearMistake(q.id);
        }
      } else {
        if (!widget.isDemoMode) {
          LearnService.instance.recordMistake(q.id);
        }
        // Recycle wrong question to the end of this session (once) instead of instant Retry button
        if (!widget.isDemoMode &&
            widget.allowQuestionRecycle &&
            _recycledQuestionIds.add(q.id)) {
          _questions.add(q);
        }
        if (_config.enableHearts &&
            LearnService.instance.heartsEnabled &&
            _remainingHearts > 0) {
          _remainingHearts--;
        }
      }
    });

    _saveInterruptedProgress();
  }

  void _retryCurrentQuestion() {
    HapticFeedback.selectionClick();
    setState(() {
      _prepareQuestionInteractiveState();
    });
  }

  void _nextQuestionOrFinish() {
    HapticFeedback.selectionClick();
    // Enforce Hearts (Nyawa): if hearts are enabled and reached 0, end the quiz cleanly
    if (_config.enableHearts &&
        LearnService.instance.heartsEnabled &&
        _remainingHearts <= 0) {
      _finishQuiz();
      return;
    }
    if (_currentIndex + 1 < _questions.length) {
      setState(() {
        _currentIndex++;
        _prepareQuestionInteractiveState();
      });
      _saveInterruptedProgress();
    } else {
      _finishQuiz();
    }
  }

  Future<void> _saveInterruptedProgress() async {
    if (_isQuizCompleted || widget.isDemoMode) return;
    await LearnService.instance.saveInterruptedQuizSession(
      InterruptedQuizSession(
        courseId: widget.course.id,
        chapterId: widget.chapter.id,
        assessmentId: widget.assessment.id,
        assessmentTitle: widget.assessment.title,
        currentQuestionIndex: _currentIndex,
        correctSoFar: _correctCount,
        xpSoFar: _earnedXp,
        remainingHearts: _remainingHearts,
        elapsedSeconds: _elapsedSeconds,
        savedAnswers: _userAnswerSummaryByQuestion,
        savedAt: DateTime.now(),
      ),
    );
  }

  Future<void> _finishQuiz() async {
    _clockTimer?.cancel();
    final QuizAttemptRecord record;
    if (widget.isDemoMode) {
      record = QuizAttemptRecord(
        attemptId: 'demo_${DateTime.now().millisecondsSinceEpoch}',
        courseId: widget.course.id,
        chapterId: widget.chapter.id,
        assessmentId: widget.assessment.id,
        assessmentTitle: widget.assessment.title,
        correctCount: _correctCount,
        totalQuestions: _questions.length,
        scorePercent: _questions.isEmpty
            ? 0
            : ((_correctCount / _questions.length) * 100).round(),
        xpEarned: 0,
        durationSeconds: _elapsedSeconds,
        completedAt: DateTime.now(),
      );
    } else {
      record = await LearnService.instance.recordQuizCompletion(
        courseId: widget.course.id,
        chapterId: widget.chapter.id,
        assessmentId: widget.assessment.id,
        assessmentTitle: widget.assessment.title,
        correctCount: _correctCount,
        totalQuestions: _questions.length,
        durationSeconds: _elapsedSeconds,
        config: _config,
        markChapterCompleted: widget.markChapterCompletedOnPass,
      );
    }
    widget.onQuizCompleted?.call(record);
    if (!mounted) return;
    setState(() {
      _isQuizCompleted = true;
      _finalRecord = record;
    });
  }

  void _restartFullQuiz() {
    HapticFeedback.mediumImpact();
    setState(() {
      _currentIndex = 0;
      _correctCount = 0;
      _earnedXp = 0;
      _remainingHearts = _config.maxHearts;
      _elapsedSeconds = 0;
      _remainingTimerSeconds = _config.timeLimitSeconds;
      _isQuizCompleted = false;
      _finalRecord = null;
      _userAnswerSummaryByQuestion.clear();
      _correctnessByQuestion.clear();
      if (_config.randomizeQuestions && !widget.preserveQuestionOrder) {
        _questions = _shufflePreservingDifficultyRamp(_questions, Random());
      }
      _prepareQuestionInteractiveState();
    });
    _startClock();
  }

  String _formatCorrectAnswerLabel(QuizQuestion q) {
    final lang = LearnService.instance.langCode;
    final opts = q.localizedOptions(lang);
    if (q.sampleAnswer.trim().isNotEmpty) {
      return q.sampleAnswer;
    }
    if (q.type == QuizQuestionType.multipleSelection &&
        q.correctOptionIndices.isNotEmpty) {
      return q.correctOptionIndices
          .where((i) => i >= 0 && i < opts.length)
          .map((i) => opts[i])
          .join(', ');
    }
    if (q.type == QuizQuestionType.matching && q.matchingPairs.isNotEmpty) {
      return q.matchingPairs.entries
          .map((e) => '${e.key} → ${e.value}')
          .join(' • ');
    }
    if (q.type == QuizQuestionType.ordering && opts.isNotEmpty) {
      final order = q.correctOptionIndices.isNotEmpty
          ? q.correctOptionIndices
          : List<int>.generate(opts.length, (i) => i);
      return order.map((i) => opts[i]).join(' → ');
    }
    if (q.correctOptionIndex >= 0 && q.correctOptionIndex < opts.length) {
      return opts[q.correctOptionIndex];
    }
    final rubric = q.localizedRubric(lang);
    if (rubric.isNotEmpty) {
      return rubric;
    }
    return LearnService.instance.preferredLanguage == LearnLanguage.ms
        ? 'Lihat penerangan di bawah'
        : 'See explanation below';
  }

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);

    if (_isQuizCompleted) {
      return _buildCompletionScreen(c);
    }

    if (_showingPrimer && _primerCards.isNotEmpty) {
      return _buildPreQuizPrimerScreen(c);
    }

    final progress = (_currentIndex + (_hasCheckedCurrent ? 1 : 0)) /
        (_questions.isEmpty ? 1 : _questions.length);

    final learn = LearnService.instance;
    final lang = learn.langCode;
    final scale = learn.textScaleMultiplier;

    final topPad = MediaQuery.paddingOf(context).top;
    final streakCount = learn.streakDays;

    return Scaffold(
      backgroundColor: c.glassSkeuoDraft
          ? c.background
          : (c.isDark ? c.background : const Color(0xFFFBF9F8)),
      body: Column(
        children: [
          // Tactile Sticky Header (Close + Progress + Streak + Hearts + Lang)
          Container(
            padding: EdgeInsets.fromLTRB(16, topPad + 10, 16, 12),
            decoration: BoxDecoration(
              color: c.glassSkeuoDraft
                  ? c.surface
                  : (c.isDark ? c.surface : Colors.white),
              border: Border(
                bottom: BorderSide(
                  color: c.glassSkeuoDraft
                      ? c.border
                      : TactilePalette.cardBorder(c.isDark),
                  width: 1,
                ),
              ),
            ),
            child: Row(
              children: [
                TactileIconButton3D(
                  icon: CupertinoIcons.xmark,
                  isDark: c.isDark,
                  size: 38,
                  onTap: () async {
                    await _saveInterruptedProgress();
                    if (context.mounted) Navigator.of(context).pop();
                  },
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TactileGlossyProgressBar(
                    value: progress,
                    isDark: c.isDark,
                    height: 9,
                    fillColor: c.glassSkeuoDraft ? c.primary : null,
                  ),
                ),
                const SizedBox(width: 10),
                // Streak Flame Pill
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      CupertinoIcons.flame_fill,
                      color: TactilePalette.duoOrange,
                      size: 18,
                    ),
                    const SizedBox(width: 3),
                    Text(
                      '$streakCount',
                      style: const TextStyle(
                        color: TactilePalette.duoOrange,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
                if (_config.enableHearts) ...[
                  const SizedBox(width: 10),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        CupertinoIcons.heart_fill,
                        color: TactilePalette.duoRed,
                        size: 18,
                      ),
                      const SizedBox(width: 3),
                      Text(
                        '$_remainingHearts',
                        style: const TextStyle(
                          color: TactilePalette.duoRed,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ],
                  ),
                ],
                if (!c.glassSkeuoDraft) ...[
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: () async {
                      HapticFeedback.selectionClick();
                      final next = learn.preferredLanguage == LearnLanguage.en
                          ? LearnLanguage.ms
                          : learn.preferredLanguage == LearnLanguage.ms
                              ? LearnLanguage.bilingual
                              : LearnLanguage.en;
                      await learn.setPreferredLanguage(next);
                      if (mounted) setState(() {});
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: TactilePalette.pillBg(c.isDark),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: TactilePalette.cardBorder(c.isDark),
                        ),
                      ),
                      child: Text(
                        learn.preferredLanguage == LearnLanguage.ms
                            ? 'MS'
                            : learn.preferredLanguage == LearnLanguage.bilingual
                                ? 'EN+MS'
                                : 'EN',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: TactilePalette.duoBlueDark,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),

          // Main Interactive Question Body with Smooth Question Transition (Section 7.5)
          Expanded(
            child: AnimatedSwitcher(
              duration: LearnMotion.reduceMotion(context)
                  ? Duration.zero
                  : LearnMotion.switchDuration,
              switchInCurve: LearnMotion.standardCurve,
              switchOutCurve: LearnMotion.standardCurve,
              transitionBuilder: (child, animation) {
                return FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0.03, 0),
                      end: Offset.zero,
                    ).animate(animation),
                    child: child,
                  ),
                );
              },
              child: Column(
                key: ValueKey<int>(_currentIndex),
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Pinned Question Header (never scrolls away while scrolling long answers)
                  Container(
                    padding: LearnResponsive.horizontalPadding(context)
                        .copyWith(top: 12, bottom: 12),
                    decoration: BoxDecoration(
                      color: c.glassSkeuoDraft
                          ? c.background
                          : (c.isDark ? c.background : const Color(0xFFFBF9F8)),
                      border: Border(
                        bottom: BorderSide(
                          color: c.border.withValues(alpha: 0.75),
                          width: 1,
                        ),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Top Status Strip (Draft: clean counter + XP + Timer, no redundant EMK11003 pill!)
                        if (c.glassSkeuoDraft)
                          Row(
                            children: [
                              Text(
                                '${_currentIndex + 1} / ${_questions.length}',
                                style: TextStyle(
                                  color: c.textMuted,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w800,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures()
                                  ],
                                ),
                              ),
                              const Spacer(),
                              if (_question.shouldShowCalculator &&
                                  !_question.hasInlineCalculatorButton &&
                                  !_hasCheckedCurrent) ...[
                                GestureDetector(
                                  onTap: () => ScientificCalculatorSheet.show(
                                    context,
                                    colors: c,
                                    lang: lang,
                                  ),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 9, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: c.surfaceElevated,
                                      borderRadius: BorderRadius.circular(9),
                                      border: Border.all(color: c.border),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.calculate_outlined,
                                            size: 13.5,
                                            color: c.secondaryBlue),
                                        const SizedBox(width: 4),
                                        Text(
                                          'Calc',
                                          style: TextStyle(
                                            color: c.textPrimary,
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                              ],
                              if (_config.enableXp)
                                LearnPillBadge(
                                  label: '+${_config.xpPerCorrectAnswer} XP',
                                  icon: CupertinoIcons.bolt_fill,
                                  color: c.xpGold,
                                  backgroundColor: c.warningSoft,
                                ),
                              if (_config.enableTimer) ...[
                                const SizedBox(width: 8),
                                LearnPillBadge(
                                  label:
                                      '${(_remainingTimerSeconds ~/ 60).toString().padLeft(2, '0')}:${(_remainingTimerSeconds % 60).toString().padLeft(2, '0')}',
                                  icon: CupertinoIcons.timer,
                                  color: _remainingTimerSeconds < 60
                                      ? c.danger
                                      : c.textSecondary,
                                  backgroundColor: _remainingTimerSeconds < 60
                                      ? c.dangerSoft
                                      : c.surface,
                                ),
                              ],
                            ],
                          )
                        else
                          Row(
                            children: [
                              Expanded(
                                child: TactileTopicXpBanner(
                                  topicLabel:
                                      '${widget.course.courseCode} • ${_question.typeLabel} (${_currentIndex + 1}/${_questions.length})',
                                  xpAmount: _config.xpPerCorrectAnswer,
                                  isDark: c.isDark,
                                  topicIcon: CupertinoIcons.sparkles,
                                ),
                              ),
                              if (_question.shouldShowCalculator &&
                                  !_question.hasInlineCalculatorButton &&
                                  !_hasCheckedCurrent) ...[
                                const SizedBox(width: 8),
                                GestureDetector(
                                  onTap: () => ScientificCalculatorSheet.show(
                                    context,
                                    colors: c,
                                    lang: lang,
                                  ),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 9, vertical: 6),
                                    decoration: BoxDecoration(
                                      color: c.surfaceElevated,
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(color: c.border),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.calculate_outlined,
                                            size: 14, color: c.secondaryBlue),
                                        const SizedBox(width: 4),
                                        Text(
                                          'Calc',
                                          style: TextStyle(
                                            color: c.textPrimary,
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                              if (_config.enableTimer) ...[
                                const SizedBox(width: 8),
                                LearnPillBadge(
                                  label:
                                      '${(_remainingTimerSeconds ~/ 60).toString().padLeft(2, '0')}:${(_remainingTimerSeconds % 60).toString().padLeft(2, '0')}',
                                  icon: CupertinoIcons.timer,
                                  color: _remainingTimerSeconds < 60
                                      ? TactilePalette.duoRed
                                      : c.textSecondary,
                                  backgroundColor: _remainingTimerSeconds < 60
                                      ? TactilePalette.wrongBg(c.isDark)
                                      : TactilePalette.pillBg(c.isDark),
                                ),
                              ],
                            ],
                          ),
                        const SizedBox(height: 10),
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxHeight: MediaQuery.sizeOf(context).height * 0.28,
                          ),
                          child: SingleChildScrollView(
                            physics: const BouncingScrollPhysics(),
                            child: QuestionContentRenderer
                                .buildPinnedQuestionHeader(
                              question: _question,
                              langMode: lang,
                              colors: c,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Scrollable Answer Workspace
                  Expanded(
                    child: ListView(
                      physics: const BouncingScrollPhysics(),
                      padding: LearnResponsive.horizontalPadding(context)
                          .copyWith(top: 14, bottom: 32),
                      children: [
                        QuestionContentRenderer(
                          question: _question,
                          langMode: lang,
                          colors: c,
                          hideHeader: true,
                          supportingMedia: _buildSupportingMediaForQuestion(
                            _question,
                            c,
                          ),
                          answerWorkspace:
                              _buildInteractiveAnswerArea(_question, c),
                          hintSection: (!_hasCheckedCurrent &&
                                  (_question.localizedHint(lang) ?? '')
                                      .isNotEmpty)
                              ? Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: c.warningSoft,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                        color:
                                            c.warning.withValues(alpha: 0.4)),
                                  ),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Icon(CupertinoIcons.lightbulb_fill,
                                          size: 15, color: c.warning),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: BilingualTextRenderer(
                                          enText:
                                              _question.hintLocalized?['en'] ??
                                                  _question.hint,
                                          msText:
                                              _question.hintLocalized?['ms'],
                                          fallbackText:
                                              _question.localizedHint(lang) ??
                                                  '',
                                          langMode: lang,
                                          colors: c,
                                          primaryStyleOverride: TextStyle(
                                            fontSize: 13 * scale,
                                            color: c.textPrimary,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              : null,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Bottom Action / Immediate Feedback Dock
          _buildBottomActionOrFeedbackBar(c),
        ],
      ),
    );
  }

  Widget? _buildSupportingMediaForQuestion(QuizQuestion q, LearnColors c) {
    final typeId = q.effectiveCanonicalTypeId;
    final cat = BtxCapabilityRegistry.lookup(typeId)?.category;
    if (cat == BtxQuestionCategory.visual) {
      // Visual renderers draw their own _ZoomableVisualFrame inside the workspace.
      return null;
    }
    final img = (q.imageUrl ?? '').trim();
    if (img.isEmpty) return null;
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: Container(
        constraints: const BoxConstraints(minHeight: 120, maxHeight: 230),
        decoration: BoxDecoration(
          color: c.surfaceSecondary,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: c.border),
        ),
        padding: const EdgeInsets.all(8),
        child: InteractiveViewer(
          minScale: 1.0,
          maxScale: 3.5,
          child: _PackagedQuizImage(
            imagePath: img,
            packageId: widget.course.packageId,
            c: c,
          ),
        ),
      ),
    );
  }

  Widget _buildInteractiveAnswerArea(QuizQuestion q, LearnColors c) {
    if (q.canonicalTypeId != null && q.canonicalTypeId!.isNotEmpty) {
      return QuizRendererDispatcher(
        props: QuizRendererProps(
          question: q,
          lang: LearnService.instance.langCode,
          colors: c,
          phase: _interactionPhase,
          response: _rendererResponse,
          packageId: widget.course.packageId,
          evaluation: _rendererEvaluation,
          onResponseChanged: (next) {
            setState(() {
              _rendererResponse = next;
              if (!_hasCheckedCurrent) {
                _interactionPhase = QuizInteractionPhase.editing;
              }
            });
          },
        ),
      );
    }
    switch (q.type) {
      case QuizQuestionType.multipleChoice:
      case QuizQuestionType.chooseBestSentence:
        return _buildMultipleChoiceOptions(q, c);
      case QuizQuestionType.imageSelection:
        return _buildImageSelectionGrid(q, c);
      case QuizQuestionType.multipleSelection:
        return _buildMultipleSelectOptions(q, c);
      case QuizQuestionType.trueFalse:
        return _buildTrueFalseCards(q, c);
      case QuizQuestionType.fillInBlank:
        return _buildFillInBlankArea(q, c);
      case QuizQuestionType.typeAnswer:
        return _buildTypeAnswerArea(
          q,
          c,
          placeholder: 'Type your exact answer here...',
          maxLines: 1,
        );
      case QuizQuestionType.matching:
      case QuizQuestionType.dragAndDrop:
        return _buildMatchingPairsArea(q, c);
      case QuizQuestionType.ordering:
      case QuizQuestionType.sentenceOrdering:
      case QuizQuestionType.processOrdering:
        return _buildOrderingArea(q, c);
      case QuizQuestionType.flowchartBuilder:
        return _buildFlowchartBuilderArea(q, c);
      case QuizQuestionType.pseudocodeBuilder:
        return _buildPseudocodeBuilderArea(q, c);
      case QuizQuestionType.imageQuestion:
      case QuizQuestionType.diagramQuestion:
        return _buildDiagramOrImageQuestionArea(q, c);
      case QuizQuestionType.videoQuestion:
        return _buildVideoQuestionArea(q, c);
      case QuizQuestionType.audioQuestion:
        return _buildAudioQuestionArea(q, c);
      case QuizQuestionType.codeQuestion:
        return _buildCodeQuestionArea(q, c);
      case QuizQuestionType.mathResponse:
        return _buildMathResponseArea(q, c);
      case QuizQuestionType.shortAnswer:
        return _buildTypeAnswerArea(
          q,
          c,
          placeholder: 'Write a concise 1–2 sentence explanation...',
          maxLines: 3,
        );
      case QuizQuestionType.longAnswer:
        return _buildTypeAnswerArea(
          q,
          c,
          placeholder:
              'Write your detailed engineering or analytical response...',
          maxLines: 5,
        );
    }
  }

  Widget _buildMultipleChoiceOptions(QuizQuestion q, LearnColors c) {
    final opts = q.localizedOptions(LearnService.instance.langCode);
    return Column(
      children: [
        for (int i = 0; i < opts.length; i++) ...[
          _buildChoiceTile(
            index: i,
            label: opts[i],
            isSelected: _selectedOptionIndex == i,
            isCorrectOption: q.correctOptionIndex == i,
            c: c,
            onTap: _hasCheckedCurrent
                ? null
                : () {
                    HapticFeedback.selectionClick();
                    setState(() => _selectedOptionIndex = i);
                  },
          ),
          const SizedBox(height: 11),
        ],
      ],
    );
  }

  Widget _buildMultipleSelectOptions(QuizQuestion q, LearnColors c) {
    final learn = LearnService.instance;
    final opts = q.localizedOptions(learn.langCode);
    final isMs = learn.preferredLanguage == LearnLanguage.ms;
    final expected = q.correctOptionIndices.toSet();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          isMs ? 'Pilih semua jawapan yang betul:' : 'Select all correct options:',
          style: LearnTypography.caption(c),
        ),
        const SizedBox(height: 10),
        for (int i = 0; i < opts.length; i++) ...[
          _buildChoiceTile(
            index: i,
            label: opts[i],
            isSelected: _selectedMultiIndices.contains(i),
            isCorrectOption: expected.contains(i),
            isMulti: true,
            c: c,
            onTap: _hasCheckedCurrent
                ? null
                : () {
                    HapticFeedback.selectionClick();
                    setState(() {
                      if (_selectedMultiIndices.contains(i)) {
                        _selectedMultiIndices.remove(i);
                      } else {
                        _selectedMultiIndices.add(i);
                      }
                    });
                  },
          ),
          const SizedBox(height: 11),
        ],
      ],
    );
  }

  Widget _buildTrueFalseCards(QuizQuestion q, LearnColors c) {
    final learn = LearnService.instance;
    final localized = q.localizedOptions(learn.langCode);
    final opts = localized.length >= 2
        ? localized
        : (learn.preferredLanguage == LearnLanguage.ms
            ? const ['Betul', 'Salah']
            : const ['True', 'False']);
    return Row(
      children: [
        for (int i = 0; i < 2; i++) ...[
          if (i > 0) const SizedBox(width: 12),
          Expanded(
            child: _buildChoiceTile(
              index: i,
              label: opts[i],
              isSelected: _selectedOptionIndex == i,
              isCorrectOption: q.correctOptionIndex == i,
              c: c,
              centered: true,
              onTap: _hasCheckedCurrent
                  ? null
                  : () {
                      HapticFeedback.selectionClick();
                      setState(() => _selectedOptionIndex = i);
                    },
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildFillInBlankArea(QuizQuestion q, LearnColors c) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (q.options.isNotEmpty) ...[
          Text(
            'Tap a word chip below or type your answer:',
            style: LearnTypography.caption(c),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (int i = 0; i < q.options.length; i++)
                GestureDetector(
                  onTap: _hasCheckedCurrent
                      ? null
                      : () {
                          HapticFeedback.selectionClick();
                          setState(() {
                            _selectedOptionIndex = i;
                            _textAnswerController.text = q.options[i];
                          });
                        },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 10),
                    decoration: BoxDecoration(
                      color: _selectedOptionIndex == i
                          ? c.primary
                          : c.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color:
                            _selectedOptionIndex == i ? c.primary : c.border,
                        width: _selectedOptionIndex == i ? 1.6 : 1.0,
                      ),
                    ),
                    child: Text(
                      q.options[i],
                      style: TextStyle(
                        color: _selectedOptionIndex == i
                            ? c.onPrimary
                            : c.textPrimary,
                        fontWeight: FontWeight.w600,
                        fontSize: 14.5,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 18),
        ],
        _buildTypeAnswerArea(
          q,
          c,
          placeholder: 'Fill in the missing term...',
          maxLines: 1,
        ),
      ],
    );
  }

  Widget _buildTypeAnswerArea(
    QuizQuestion q,
    LearnColors c, {
    required String placeholder,
    required int maxLines,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: c.border, width: 1.1),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: TextField(
        controller: _textAnswerController,
        enabled: !_hasCheckedCurrent,
        maxLines: maxLines,
        style: TextStyle(color: c.textPrimary, fontSize: 15.5),
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          hintText: placeholder,
          hintStyle: TextStyle(color: c.textMuted, fontSize: 14.5),
          border: InputBorder.none,
          isDense: true,
        ),
      ),
    );
  }

  Widget _buildMatchingPairsArea(QuizQuestion q, LearnColors c) {
    if (q.matchingPairs.isEmpty) {
      return _buildMultipleChoiceOptions(q, c);
    }
    final leftKeys = q.matchingPairs.keys.toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Tap an item on the left, then tap its matching definition on the right:',
                style: LearnTypography.caption(c),
              ),
            ),
            if (_matchedPairs.isNotEmpty && !_hasCheckedCurrent)
              CupertinoButton(
                padding: EdgeInsets.zero,
                minimumSize: const Size(40, 26),
                onPressed: () => setState(() {
                  _matchedPairs.clear();
                  _activeLeftMatchKey = null;
                }),
                child: Text(
                  'Reset Pairs',
                  style: TextStyle(color: c.accent, fontSize: 12.5),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        for (final left in leftKeys) ...[
          _buildMatchingRow(left, c),
          const SizedBox(height: 10),
        ],
        const SizedBox(height: 12),
        Text('Available Matches:', style: LearnTypography.overline(c)),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final rightVal in _shuffledRightValues)
              _buildRightMatchChip(rightVal, c),
          ],
        ),
      ],
    );
  }

  Widget _buildMatchingRow(String leftKey, LearnColors c) {
    final isSelectedLeft = _activeLeftMatchKey == leftKey;
    final assignedRight = _matchedPairs[leftKey];

    return GestureDetector(
      onTap: _hasCheckedCurrent
          ? null
          : () {
              HapticFeedback.selectionClick();
              setState(() => _activeLeftMatchKey = leftKey);
            },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: isSelectedLeft ? c.accentSoft : c.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isSelectedLeft ? c.accent : c.border,
            width: isSelectedLeft ? 1.5 : 1.0,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                leftKey,
                style: TextStyle(
                  color: c.textPrimary,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Icon(
              CupertinoIcons.arrow_right,
              size: 14,
              color: c.textMuted,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: assignedRight != null
                      ? c.accentSoft
                      : c.surfaceSecondary,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  assignedRight ?? 'Tap to pair...',
                  style: TextStyle(
                    color:
                        assignedRight != null ? c.accent : c.textMuted,
                    fontSize: 13,
                    fontWeight: assignedRight != null
                        ? FontWeight.w600
                        : FontWeight.w400,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRightMatchChip(String rightVal, LearnColors c) {
    final isUsed = _matchedPairs.containsValue(rightVal);
    return GestureDetector(
      onTap: _hasCheckedCurrent
          ? null
          : () {
              HapticFeedback.selectionClick();
              setState(() {
                final targetLeft = _activeLeftMatchKey ??
                    _question.matchingPairs.keys.firstWhere(
                      (k) => !_matchedPairs.containsKey(k),
                      orElse: () => _question.matchingPairs.keys.first,
                    );
                _matchedPairs[targetLeft] = rightVal;
                _activeLeftMatchKey = null;
              });
            },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
        decoration: BoxDecoration(
          color: isUsed ? c.surfaceSecondary : c.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isUsed ? c.divider : c.accent.withValues(alpha: 0.6),
          ),
        ),
        child: Text(
          rightVal,
          style: TextStyle(
            color: isUsed ? c.textMuted : c.textPrimary,
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }

  Widget _buildOrderingArea(QuizQuestion q, LearnColors c) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Use the Up / Down arrows to arrange the steps in the correct sequence:',
          style: LearnTypography.caption(c),
        ),
        const SizedBox(height: 12),
        for (int pos = 0; pos < _currentOrderIndices.length; pos++) ...[
          LearnSurface(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: c.accentSoft,
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: Text(
                      '${pos + 1}',
                      style: TextStyle(
                        color: c.accent,
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    q.options[_currentOrderIndices[pos]],
                    style: TextStyle(
                      color: c.textPrimary,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                if (!_hasCheckedCurrent) ...[
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: pos > 0
                        ? () {
                            HapticFeedback.selectionClick();
                            setState(() {
                              final tmp = _currentOrderIndices[pos - 1];
                              _currentOrderIndices[pos - 1] =
                                  _currentOrderIndices[pos];
                              _currentOrderIndices[pos] = tmp;
                            });
                          }
                        : null,
                    icon: Icon(
                      CupertinoIcons.chevron_up,
                      size: 18,
                      color: pos > 0 ? c.textPrimary : c.textMuted,
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: pos + 1 < _currentOrderIndices.length
                        ? () {
                            HapticFeedback.selectionClick();
                            setState(() {
                              final tmp = _currentOrderIndices[pos + 1];
                              _currentOrderIndices[pos + 1] =
                                  _currentOrderIndices[pos];
                              _currentOrderIndices[pos] = tmp;
                            });
                          }
                        : null,
                    icon: Icon(
                      CupertinoIcons.chevron_down,
                      size: 18,
                      color: pos + 1 < _currentOrderIndices.length
                          ? c.textPrimary
                          : c.textMuted,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }

  Widget _buildDiagramOrImageQuestionArea(QuizQuestion q, LearnColors c) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LearnDiagramCanvas(
          diagramType: q.diagramType ?? 'stress_strain',
          hotspots: q.diagramHotspots,
          selectedHotspotId: _selectedDiagramHotspotId,
          correctHotspotId: q.targetHotspotId,
          showValidation: _hasCheckedCurrent,
          onSelectHotspot: _hasCheckedCurrent
              ? null
              : (hs) {
                  HapticFeedback.selectionClick();
                  setState(() {
                    _selectedDiagramHotspotId = hs.id;
                    final idx = q.diagramHotspots
                        .indexWhere((element) => element.id == hs.id);
                    if (idx >= 0 && idx < q.options.length) {
                      _selectedOptionIndex = idx;
                    }
                  });
                },
          caption: q.diagramHotspots.isNotEmpty
              ? 'Tap directly on a labeled hotspot pin in the diagram or choose below.'
              : null,
        ),
        const SizedBox(height: 16),
        _buildMultipleChoiceOptions(q, c),
      ],
    );
  }

  Widget _buildMathResponseArea(QuizQuestion q, LearnColors c) {
    const keys = [
      '7',
      '8',
      '9',
      '/',
      '4',
      '5',
      '6',
      '×',
      '1',
      '2',
      '3',
      '-',
      '0',
      '.',
      '^',
      'π',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Live Formula Display Box
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: c.accent.withValues(alpha: 0.6), width: 1.3),
          ),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _textAnswerController,
                  enabled: !_hasCheckedCurrent,
                  style: LearnTypography.mono(c).copyWith(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: 'Enter numerical or mathematical value...',
                    hintStyle: TextStyle(color: c.textMuted, fontSize: 14),
                    border: InputBorder.none,
                    isDense: true,
                  ),
                ),
              ),
              if (_textAnswerController.text.isNotEmpty && !_hasCheckedCurrent)
                IconButton(
                  onPressed: () {
                    final t = _textAnswerController.text;
                    if (t.isNotEmpty) {
                      setState(() {
                        _textAnswerController.text =
                            t.substring(0, t.length - 1);
                      });
                    }
                  },
                  icon: Icon(CupertinoIcons.delete_left,
                      color: c.textSecondary, size: 20),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Interactive Math Keypad
        if (!_hasCheckedCurrent)
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: keys.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 4,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 2.1,
            ),
            itemBuilder: (context, i) {
              final k = keys[i];
              return GestureDetector(
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() {
                    _textAnswerController.text =
                        '${_textAnswerController.text}$k';
                  });
                },
                child: Container(
                  decoration: BoxDecoration(
                    color: c.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: c.border),
                  ),
                  child: Center(
                    child: Text(
                      k,
                      style: LearnTypography.mono(c).copyWith(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
      ],
    );
  }

  Widget _buildChoiceTile({
    required int index,
    required String label,
    required bool isSelected,
    required bool isCorrectOption,
    required LearnColors c,
    bool isMulti = false,
    bool centered = false,
    VoidCallback? onTap,
  }) {
    final letter = String.fromCharCode(65 + (index % 26));
    Color solidBg = c.surface;
    Color solidLip =
        c.isDark ? const Color(0xFF0E1117) : const Color(0xFFC5CCD8);
    Color solidText = c.textPrimary;
    Color badgeBg = c.surfaceElevated;
    Color badgeText = c.textSecondary;
    bool isFilled = false;

    if (_hasCheckedCurrent) {
      if (isCorrectOption) {
        solidBg = c.success;
        solidLip = const Color(0xFF147A43);
        solidText = Colors.white;
        badgeBg = Colors.white.withValues(alpha: 0.22);
        badgeText = Colors.white;
        isFilled = true;
      } else if (isSelected && !isCorrectOption) {
        solidBg = c.danger;
        solidLip = c.primaryPressed;
        solidText = Colors.white;
        badgeBg = Colors.white.withValues(alpha: 0.22);
        badgeText = Colors.white;
        isFilled = true;
      }
    } else if (isSelected) {
      solidBg = c.secondaryBlue;
      solidLip = const Color(0xFF1E65A8);
      solidText = Colors.white;
      badgeBg = Colors.white.withValues(alpha: 0.22);
      badgeText = Colors.white;
      isFilled = true;
    }

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.only(bottom: 3.5),
        decoration: BoxDecoration(
          color: solidLip,
          borderRadius: BorderRadius.circular(15),
        ),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 14),
          decoration: BoxDecoration(
            color: solidBg,
            borderRadius: BorderRadius.circular(15),
            border: isFilled ? null : Border.all(color: c.border, width: 1),
          ),
          child: Row(
            mainAxisAlignment:
                centered ? MainAxisAlignment.center : MainAxisAlignment.start,
            children: [
              if (!centered) ...[
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: badgeBg,
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: Text(
                      letter,
                      style: TextStyle(
                        color: badgeText,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
              ],
              Flexible(
                child: Text(
                  label,
                  textAlign: centered ? TextAlign.center : TextAlign.start,
                  style: TextStyle(
                    color: solidText,
                    fontSize: 14.8,
                    fontWeight: isFilled ? FontWeight.w800 : FontWeight.w600,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBottomActionOrFeedbackBar(LearnColors c) {
    final learn = LearnService.instance;
    final lang = learn.langCode;
    final isMs = learn.preferredLanguage == LearnLanguage.ms;
    final bottomPad = MediaQuery.paddingOf(context).bottom;
    if (!_hasCheckedCurrent) {
      return Container(
        decoration: BoxDecoration(
          color: c.glassSkeuoDraft
              ? c.surface
              : (c.isDark ? c.surface : Colors.white),
          border: Border(
            top: BorderSide(
              color: c.glassSkeuoDraft
                  ? c.border
                  : TactilePalette.cardBorder(c.isDark),
              width: 1,
            ),
          ),
        ),
        padding: EdgeInsets.fromLTRB(18, 12, 18, bottomPad + 16),
        child: Tactile3DButton(
          label: isMs ? 'Semak Jawapan' : 'Check Answer',
          backgroundColor: const Color(0xFF123C8A),
          borderColor: const Color(0xFF0A265C),
          textColor: Colors.white,
          onPressed: _canCheckAnswer ? _checkCurrentAnswer : null,
        ),
      );
    }

    // Immediate Feedback Sheet (Correct, Partially Graded, Needs Review, or Incorrect)
    final eval = _rendererEvaluation;
    final isCorrect = _isCurrentCorrect;
    final status = eval?.assessmentStatus ?? AssessmentStatus.automaticallyGraded;
    final isNeedsReview = status == AssessmentStatus.needsReview;
    final isPartial = !isCorrect && status == AssessmentStatus.partiallyGraded;

    final Color accentColor;
    final IconData statusIcon;
    final String statusHeadline;

    if (isCorrect) {
      accentColor = c.success;
      statusIcon = CupertinoIcons.checkmark_circle_fill;
      statusHeadline = isMs ? 'Betul!' : 'Correct!';
    } else if (isNeedsReview) {
      accentColor = c.specialPurple;
      statusIcon = CupertinoIcons.doc_text_search;
      statusHeadline =
          isMs ? 'Perlu Semakan / Penilaian Kendiri' : 'Needs Review';
    } else if (isPartial) {
      accentColor = c.warning;
      statusIcon = CupertinoIcons.checkmark_alt_circle_fill;
      statusHeadline = isMs ? 'Betul Sebahagian' : 'Partially Correct';
    } else {
      accentColor = c.danger;
      statusIcon = CupertinoIcons.xmark_circle_fill;
      statusHeadline = isMs ? 'Belum tepat' : 'Not quite right';
    }

    final explanationText = _question.localizedExplanation(lang);
    final outOfHearts = _config.enableHearts &&
        LearnService.instance.heartsEnabled &&
        _remainingHearts <= 0;
    final Color btnBg;
    final Color btnLip;
    if (isCorrect) {
      btnBg = c.success;
      btnLip = const Color(0xFF147A43);
    } else if (isNeedsReview) {
      btnBg = const Color(0xFF123C8A);
      btnLip = const Color(0xFF0A265C);
    } else if (isPartial) {
      btnBg = c.warning;
      btnLip = const Color(0xFFB46908);
    } else {
      btnBg = c.danger;
      btnLip = const Color(0xFFB3261E);
    }
    final btnLabel = outOfHearts
        ? (isMs
            ? 'Nyawa Habis · Lihat Keputusan'
            : 'Out of Hearts · View Results')
        : (_currentIndex + 1 < _questions.length
            ? (isMs ? 'Teruskan' : 'Continue')
            : (isMs ? 'Tamat Kuiz' : 'Finish Quiz'));

    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(
          top: BorderSide(color: accentColor.withValues(alpha: 0.7), width: 1.5),
        ),
      ),
      padding: EdgeInsets.fromLTRB(18, 14, 18, bottomPad + 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(statusIcon, color: accentColor, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  statusHeadline,
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (!isCorrect && !isNeedsReview)
                Text(
                  isMs ? 'Akan diulang di hujung' : 'Queued for review',
                  style: TextStyle(
                    color: c.textMuted,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
          if (!isCorrect && !isNeedsReview) ...[
            const SizedBox(height: 8),
            Text(
              '${isMs ? 'Jawapan' : 'Answer'}: ${_formatCorrectAnswerLabel(_question)}',
              style: TextStyle(
                color: c.textPrimary,
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
          if (explanationText.isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(
              explanationText,
              style: TextStyle(
                color: c.textSecondary,
                fontSize: 12.8,
                height: 1.45,
              ),
            ),
          ],
          const SizedBox(height: 14),
          GestureDetector(
            onTap: _nextQuestionOrFinish,
            child: Container(
              padding: const EdgeInsets.only(bottom: 4),
              decoration: BoxDecoration(
                color: btnLip,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Container(
                height: 46,
                decoration: BoxDecoration(
                  color: btnBg,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Center(
                  child: Text(
                    btnLabel,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14.8,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPreQuizPrimerScreen(LearnColors c) {
    final learn = LearnService.instance;
    final lang = learn.langCode;
    final isMs = lang == 'ms';
    final total = _primerCards.length;
    final isLast = _primerPage >= total - 1;
    final topPad = MediaQuery.paddingOf(context).top;
    final bottomPad = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      backgroundColor: c.background,
      body: Column(
        children: [
          // Top Header: Close | Quick Primer (1 / N) | Skip
          Container(
            padding: EdgeInsets.fromLTRB(16, topPad + 12, 16, 12),
            decoration: BoxDecoration(
              color: c.surface,
              border: Border(bottom: BorderSide(color: c.border, width: 1)),
            ),
            child: Row(
              children: [
                GestureDetector(
                  onTap: () => Navigator.of(context).pop(),
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: c.background,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: c.border),
                    ),
                    child: Icon(CupertinoIcons.xmark,
                        size: 16, color: c.textPrimary),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isMs ? 'Nota Ringkas Sebelum Kuiz' : 'Quick Quiz Primer',
                        style: TextStyle(
                          color: c.textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.2,
                        ),
                      ),
                      Text(
                        isMs
                            ? 'Halaman ${_primerPage + 1} daripada $total · Leret ke kiri/kanan'
                            : 'Page ${_primerPage + 1} of $total · Swipe to flip',
                        style: TextStyle(
                          color: c.textMuted,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: _dismissPrimerAndStartQuiz,
                  style: TextButton.styleFrom(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    foregroundColor: c.textMuted,
                  ),
                  child: Text(
                    isMs ? 'Langkau' : 'Skip',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Swipeable Paginated Primer Cards (never a long wall of text!)
          Expanded(
            child: PageView.builder(
              controller: _primerPageCtrl,
              itemCount: total,
              onPageChanged: (idx) {
                HapticFeedback.selectionClick();
                setState(() => _primerPage = idx);
              },
              itemBuilder: (ctx, idx) {
                final card = _primerCards[idx];
                final title = card.localizedTitle(lang);
                final bullets = card.localizedBullets(lang);
                final tip = card.localizedTip(lang);

                return Padding(
                  padding: const EdgeInsets.fromLTRB(18, 20, 18, 12),
                  child: Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: c.surface,
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(color: c.border, width: 1.2),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: c.accent.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: c.accent.withValues(alpha: 0.35),
                                ),
                              ),
                              child: Text(
                                card.badge.toUpperCase(),
                                style: TextStyle(
                                  color: c.accent,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.5,
                                ),
                              ),
                            ),
                            const Spacer(),
                            Text(
                              '${idx + 1} / $total',
                              style: TextStyle(
                                color: c.textMuted,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                fontFeatures: const [
                                  FontFeature.tabularFigures()
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Text(
                          title,
                          style: TextStyle(
                            color: c.textPrimary,
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            height: 1.25,
                            letterSpacing: -0.3,
                          ),
                        ),
                        const SizedBox(height: 14),

                        if (card.formula != null &&
                            card.formula!.trim().isNotEmpty) ...[
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: c.background,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: c.border),
                            ),
                            child: FormattedStudyText(
                              text: card.formula!,
                              colors: c,
                              baseStyle: TextStyle(
                                color: c.textPrimary,
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                                height: 1.45,
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                        ],

                        Expanded(
                          child: ListView.separated(
                            physics: const BouncingScrollPhysics(),
                            padding: EdgeInsets.zero,
                            itemCount: bullets.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 12),
                            itemBuilder: (_, bIdx) {
                              return Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Container(
                                    margin: const EdgeInsets.only(top: 6),
                                    width: 7,
                                    height: 7,
                                    decoration: BoxDecoration(
                                      color: c.accent,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 11),
                                  Expanded(
                                    child: FormattedStudyText(
                                      text: bullets[bIdx],
                                      colors: c,
                                      baseStyle: TextStyle(
                                        color: c.textPrimary,
                                        fontSize: 14.5,
                                        height: 1.48,
                                      ),
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                        ),

                        if (tip != null && tip.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 10),
                            decoration: BoxDecoration(
                              color: c.accent.withValues(alpha: 0.09),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: c.accent.withValues(alpha: 0.25),
                              ),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(CupertinoIcons.lightbulb_fill,
                                    size: 15, color: c.accent),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    tip,
                                    style: TextStyle(
                                      color: c.textSecondary,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      height: 1.35,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ),

          // Footer: Page Dots + Back / Next or Start Quiz CTA
          Container(
            padding: EdgeInsets.fromLTRB(18, 12, 18, bottomPad + 16),
            decoration: BoxDecoration(
              color: c.surface,
              border: Border(top: BorderSide(color: c.border, width: 1)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (total > 1) ...[
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (int i = 0; i < total; i++)
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 220),
                          margin: const EdgeInsets.symmetric(horizontal: 3.5),
                          width: i == _primerPage ? 22 : 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: i == _primerPage ? c.accent : c.border,
                            borderRadius: BorderRadius.circular(99),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                ],
                Row(
                  children: [
                    if (_primerPage > 0) ...[
                      Expanded(
                        flex: 2,
                        child: SizedBox(
                          height: 48,
                          child: OutlinedButton(
                            onPressed: () {
                              _primerPageCtrl.previousPage(
                                duration: const Duration(milliseconds: 240),
                                curve: Curves.easeOutCubic,
                              );
                            },
                            style: OutlinedButton.styleFrom(
                              side: BorderSide(color: c.border),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            child: Text(
                              isMs ? 'Sebelum' : 'Back',
                              style: TextStyle(
                                color: c.textPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      flex: 4,
                      child: SizedBox(
                        height: 48,
                        child: ElevatedButton(
                          onPressed: () {
                            if (isLast) {
                              _dismissPrimerAndStartQuiz();
                            } else {
                              _primerPageCtrl.nextPage(
                                duration: const Duration(milliseconds: 240),
                                curve: Curves.easeOutCubic,
                              );
                            }
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: c.accent,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: Text(
                            isLast
                                ? (isMs ? 'Mula Kuiz Sekarang' : 'Start Quiz Now')
                                : (isMs ? 'Seterusnya' : 'Next Page'),
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCompletionScreen(LearnColors c) {
    final isMs = LearnService.instance.preferredLanguage == LearnLanguage.ms;
    final total = _questions.length;
    final incorrectCount = (total - _correctCount).clamp(0, total);
    final accuracy = _finalRecord?.scorePercent ??
        ((total > 0 ? (_correctCount / total) * 100 : 0).round());
    final xp = _finalRecord?.xpEarned ?? _earnedXp;
    final passed = accuracy >= _config.passingPercentage;
    final mins = (_elapsedSeconds ~/ 60).toString().padLeft(2, '0');
    final secs = (_elapsedSeconds % 60).toString().padLeft(2, '0');

    if (c.glassSkeuoDraft) {
      final earnedStars = accuracy >= 80
          ? 3
          : (accuracy >= 50 ? 2 : (accuracy > 0 ? 1 : 0));
      final headline = accuracy >= 80
          ? (isMs ? 'Cemerlang!' : 'Lesson Complete!')
          : (passed
              ? (isMs ? 'Syabas!' : 'Great Job!')
              : (isMs ? 'Teruskan Usaha!' : 'Nice Try!'));
      final accColor = passed ? c.success : c.primary;

      Widget duoStatTile({
        required String header,
        required Color accent,
        required IconData icon,
        required String value,
      }) {
        return Expanded(
          child: Container(
            decoration: BoxDecoration(
              color: accent,
              borderRadius: BorderRadius.circular(16),
            ),
            padding: const EdgeInsets.fromLTRB(2.5, 6, 2.5, 2.5),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  header,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.6,
                  ),
                ),
                const SizedBox(height: 5),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  decoration: BoxDecoration(
                    color: c.surface,
                    borderRadius: BorderRadius.circular(13.5),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(icon, size: 16, color: accent),
                      const SizedBox(width: 5),
                      Text(
                        value,
                        style: TextStyle(
                          color: accent,
                          fontSize: 16.5,
                          fontWeight: FontWeight.w900,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      }

      return Scaffold(
        backgroundColor: c.background,
        appBar: CupertinoNavigationBar(
          backgroundColor: c.background.withValues(alpha: 0.94),
          border: null,
          leading: CupertinoButton(
            padding: EdgeInsets.zero,
            onPressed: () => Navigator.of(context).pop(),
            child: Icon(CupertinoIcons.xmark, color: c.textSecondary, size: 20),
          ),
          middle: Text(
            widget.course.courseCode,
            style: TextStyle(
              color: c.textPrimary,
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Spacer(flex: 1),
                // Duolingo-style 3-Star Tactile Rank Row
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0.78, end: 1.0),
                  duration: const Duration(milliseconds: 520),
                  curve: Curves.elasticOut,
                  builder: (_, val, child) => Transform.scale(scale: val, child: child),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (int s = 0; s < 3; s++) ...[
                        Padding(
                          padding: EdgeInsets.only(
                            bottom: s == 1 ? 14 : 0,
                            left: 6,
                            right: 6,
                          ),
                          child: Container(
                            width: s == 1 ? 66 : 52,
                            height: s == 1 ? 64 : 50,
                            padding: const EdgeInsets.only(bottom: 4),
                            decoration: BoxDecoration(
                              color: s < earnedStars
                                  ? const Color(0xFFB5810A)
                                  : (c.isDark
                                      ? const Color(0xFF12161E)
                                      : const Color(0xFFC5CCD8)),
                              shape: BoxShape.circle,
                            ),
                            child: Container(
                              decoration: BoxDecoration(
                                color: s < earnedStars
                                    ? c.xpGold
                                    : c.surfaceElevated,
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                CupertinoIcons.star_fill,
                                size: s == 1 ? 30 : 22,
                                color: s < earnedStars
                                    ? Colors.white
                                    : c.textMuted.withValues(alpha: 0.45),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  headline,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: c.xpGold,
                    fontSize: 28,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.4,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  '$_correctCount / $total ${isMs ? 'soalan betul' : 'correct'} · ${widget.course.courseCode}',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: c.textSecondary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),

                const SizedBox(height: 28),

                // Signature Duolingo 3 Framed Stat Tiles (TOTAL XP | ACCURACY | TIME)
                Row(
                  children: [
                    duoStatTile(
                      header: isMs ? 'JUMLAH XP' : 'TOTAL XP',
                      accent: c.xpGold,
                      icon: CupertinoIcons.bolt_fill,
                      value: '+$xp',
                    ),
                    const SizedBox(width: 10),
                    duoStatTile(
                      header: isMs ? 'KETEPATAN' : 'ACCURACY',
                      accent: accColor,
                      icon: CupertinoIcons.scope,
                      value: '$accuracy%',
                    ),
                    const SizedBox(width: 10),
                    duoStatTile(
                      header: isMs ? 'MASA' : 'TIME',
                      accent: c.secondaryBlue,
                      icon: CupertinoIcons.clock_fill,
                      value: '$mins:$secs',
                    ),
                  ],
                ),

                const SizedBox(height: 18),

                // Clean Review Answers Tactile Row
                LearnSurface(
                  onTap: () => _showReviewAnswersModal(c),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                  child: Row(
                    children: [
                      Icon(CupertinoIcons.doc_text_search,
                          size: 18, color: c.textSecondary),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Text(
                          isMs
                              ? 'Semak Jawapan & Penerangan'
                              : 'Review Answers & Explanations',
                          style: TextStyle(
                            color: c.textPrimary,
                            fontSize: 13.8,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Icon(CupertinoIcons.chevron_forward,
                          size: 15, color: c.textMuted),
                    ],
                  ),
                ),

                const Spacer(flex: 2),

                // Duolingo Chunky 3D Primary Button + Quiet Retry
                GestureDetector(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    Navigator.of(context).pop();
                    widget.onContinueNextLesson?.call();
                  },
                  child: Container(
                    padding: const EdgeInsets.only(bottom: 4),
                    decoration: BoxDecoration(
                      color: passed ? const Color(0xFF147A43) : c.primaryPressed,
                      borderRadius: BorderRadius.circular(15),
                    ),
                    child: Container(
                      height: 50,
                      decoration: BoxDecoration(
                        color: passed ? c.success : c.primary,
                        borderRadius: BorderRadius.circular(15),
                      ),
                      child: Center(
                        child: Text(
                          isMs ? 'TERUSKAN' : 'CONTINUE',
                          style: TextStyle(
                            color: passed ? Colors.white : c.onPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.7,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                CupertinoButton(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  onPressed: _restartFullQuiz,
                  child: Text(
                    isMs ? 'CUBA SEMULA' : 'TRY AGAIN',
                    style: TextStyle(
                      color: c.textSecondary,
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: c.background,
      appBar: CupertinoNavigationBar(
        backgroundColor: c.surface.withValues(alpha: 0.92),
        border: Border(bottom: BorderSide(color: c.border, width: 0.7)),
        leading: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => Navigator.of(context).pop(),
          child: Icon(CupertinoIcons.xmark, color: c.textPrimary),
        ),
        middle: Text(
          'Quiz Completed',
          style: TextStyle(color: c.textPrimary, fontWeight: FontWeight.w600),
        ),
      ),
      body: ListView(
        physics: const BouncingScrollPhysics(),
        padding: LearnResponsive.horizontalPadding(context)
            .copyWith(top: 28, bottom: 80),
        children: [
          Center(
            child: Container(
              width: 76,
              height: 76,
              decoration: BoxDecoration(
                color: passed ? c.successSoft : c.warningSoft,
                shape: BoxShape.circle,
              ),
              child: Icon(
                passed ? CupertinoIcons.rosette : CupertinoIcons.refresh_thick,
                size: 36,
                color: passed ? c.success : c.warning,
              ),
            ),
          ),
          const SizedBox(height: 16),
          Center(
            child: Text(
              passed ? 'Lesson Assessment Passed!' : 'Keep Practicing!',
              style: LearnTypography.largeTitle(c).copyWith(fontSize: 26),
            ),
          ),
          const SizedBox(height: 6),
          Center(
            child: Text(
              widget.assessment.title,
              textAlign: TextAlign.center,
              style: LearnTypography.subtitle(c),
            ),
          ),
          const SizedBox(height: 24),

          // Score Metrics Grid
          LearnSurface(
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _buildMetricCell(
                        c,
                        label: 'Final Score',
                        value: '$_correctCount / $total',
                        color: c.textPrimary,
                      ),
                    ),
                    Expanded(
                      child: _buildMetricCell(
                        c,
                        label: 'Accuracy',
                        value: '$accuracy%',
                        color: passed ? c.success : c.warning,
                      ),
                    ),
                    Expanded(
                      child: _buildMetricCell(
                        c,
                        label: 'XP Earned',
                        value: '+$xp XP',
                        color: c.xpGold,
                      ),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Divider(color: c.divider, height: 1),
                ),
                Row(
                  children: [
                    Expanded(
                      child: _buildMetricCell(
                        c,
                        label: 'Correct',
                        value: '$_correctCount',
                        color: c.success,
                      ),
                    ),
                    Expanded(
                      child: _buildMetricCell(
                        c,
                        label: 'Incorrect',
                        value: '$incorrectCount',
                        color: c.danger,
                      ),
                    ),
                    Expanded(
                      child: _buildMetricCell(
                        c,
                        label: 'Time Taken',
                        value: '$mins:$secs',
                        color: c.accent,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 22),

          // Review Answers Button
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: c.textPrimary,
              side: BorderSide(color: c.border),
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: () => _showReviewAnswersModal(c),
            icon: const Icon(CupertinoIcons.doc_text_search, size: 18),
            label: const Text('Review Answers & Explanations'),
          ),
          const SizedBox(height: 12),

          // Retry Quiz Button
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: c.accent,
              side: BorderSide(color: c.accent),
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: _restartFullQuiz,
            icon: const Icon(CupertinoIcons.refresh, size: 18),
            label: const Text('Retry Quiz'),
          ),
          const SizedBox(height: 12),

          // Continue to Next Lesson Button
          CupertinoButton(
            color: c.primary,
            borderRadius: BorderRadius.circular(14),
            padding: const EdgeInsets.symmetric(vertical: 15),
            onPressed: () {
              Navigator.of(context).pop();
              widget.onContinueNextLesson?.call();
            },
            child: Text(
              'Continue to Next Lesson',
              style: TextStyle(
                color: c.onPrimary,
                fontSize: 15.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMetricCell(
    LearnColors c, {
    required String label,
    required String value,
    required Color color,
  }) {
    return Column(
      children: [
        Text(
          value,
          style: TextStyle(
            color: color,
            fontSize: 20,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        Text(label, style: LearnTypography.caption(c)),
      ],
    );
  }

  void _showReviewAnswersModal(LearnColors c) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: c.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.82,
          maxChildSize: 0.94,
          builder: (_, scrollCtrl) {
            return ListView(
              controller: scrollCtrl,
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 40),
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Review Answers',
                        style: LearnTypography.sectionTitle(c),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(ctx),
                      icon: Icon(CupertinoIcons.xmark_circle_fill,
                          color: c.textMuted),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                for (int i = 0; i < _questions.length; i++) ...[
                  _buildReviewCard(i, _questions[i], c),
                  const SizedBox(height: 12),
                ],
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildReviewCard(int index, QuizQuestion q, LearnColors c) {
    final wasCorrect = _correctnessByQuestion[q.id] == true;
    final userAns = _userAnswerSummaryByQuestion[q.id] ?? 'Not answered';

    return LearnSurface(
      borderColor: wasCorrect ? c.success : c.danger,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                wasCorrect
                    ? CupertinoIcons.checkmark_circle_fill
                    : CupertinoIcons.xmark_circle_fill,
                color: wasCorrect ? c.success : c.danger,
                size: 18,
              ),
              const SizedBox(width: 8),
              Text(
                'Question ${index + 1} • ${q.typeLabel}',
                style: LearnTypography.caption(c).copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          FormattedStudyText(
            text: q.localizedQuestion(LearnService.instance.langCode),
            colors: c,
            baseStyle: LearnTypography.title(c).copyWith(fontSize: 15),
          ),
          const SizedBox(height: 8),
          FormattedStudyText(
            text: 'Your Answer: $userAns',
            colors: c,
            baseStyle: TextStyle(
              color: wasCorrect ? c.success : c.danger,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          FormattedStudyText(
            text: 'Correct Answer: ${_formatCorrectAnswerLabel(q)}',
            colors: c,
            baseStyle: TextStyle(
              color: c.textPrimary,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (q.localizedExplanation(LearnService.instance.langCode).isNotEmpty) ...[
            const SizedBox(height: 6),
            FormattedStudyText(
              text: q.localizedExplanation(LearnService.instance.langCode),
              colors: c,
              baseStyle: LearnTypography.caption(c),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildImageSelectionGrid(QuizQuestion q, LearnColors c) {
    final isMs = LearnService.instance.preferredLanguage == LearnLanguage.ms;
    final imgs = q.optionImages;
    if (imgs.isEmpty) {
      return Text(
        isMs
            ? 'Tiada imej pilihan disertakan dalam pakej ini.'
            : 'No option images are included in this package.',
        style: LearnTypography.caption(c),
      );
    }
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: imgs.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        childAspectRatio: 1.05,
      ),
      itemBuilder: (context, idx) {
        final selected = _selectedOptionIndex == idx;
        final isCorrect = q.correctOptionIndex == idx;
        final borderColor = _hasCheckedCurrent
            ? (isCorrect
                ? c.success
                : (selected ? c.danger : c.border))
            : (selected ? c.accent : c.border);
        return GestureDetector(
          onTap: _hasCheckedCurrent
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  setState(() => _selectedOptionIndex = idx);
                },
          child: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: selected ? c.accentSoft : c.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: borderColor,
                width: selected ? 2.0 : 1.0,
              ),
            ),
            child: Column(
              children: [
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: _PackagedQuizImage(
                      imagePath: imgs[idx],
                      packageId: widget.course.packageId,
                      c: c,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  idx < q.options.length && q.options[idx].isNotEmpty
                      ? q.options[idx]
                      : String.fromCharCode(65 + idx),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: c.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildFlowchartBuilderArea(QuizQuestion q, LearnColors c) {
    final lang = LearnService.instance.langCode;
    final isMs = lang == 'ms';
    final mode = q.flowchartMode ?? FlowchartQuestionMode.codeToFlowchart;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if ((q.codeSnippet ?? '').trim().isNotEmpty) ...[
          TerminalCodeBlock(code: q.codeSnippet!),
          const SizedBox(height: 14),
        ],
        if (mode == FlowchartQuestionMode.selectCorrectFlowchart) ...[
          for (int i = 0; i < q.flowchartOptions.length; i++) ...[
            GestureDetector(
              onTap: _hasCheckedCurrent
                  ? null
                  : () {
                      HapticFeedback.selectionClick();
                      setState(() => _selectedOptionIndex = i);
                    },
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: _selectedOptionIndex == i ? c.accentSoft : c.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: _selectedOptionIndex == i ? c.accent : c.border,
                    width: _selectedOptionIndex == i ? 2.0 : 1.0,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${isMs ? 'Pilihan' : 'Option'} ${String.fromCharCode(65 + i)}',
                      style: LearnTypography.title(c).copyWith(fontSize: 14),
                    ),
                    const SizedBox(height: 8),
                    FlowchartBuilderWidget(
                      initialGraph: q.flowchartOptions[i],
                      readOnly: true,
                      lang: lang,
                      height: 200,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
        ] else if (mode == FlowchartQuestionMode.flowchartToPseudocode) ...[
          if (q.starterFlowchart != null) ...[
            FlowchartBuilderWidget(
              initialGraph: q.starterFlowchart!,
              readOnly: true,
              lang: lang,
              height: 230,
            ),
            const SizedBox(height: 14),
          ],
          PseudocodeBuilderWidget(
            initialLines: _currentPseudocode,
            lang: lang,
            onChanged: (lines) => setState(() => _currentPseudocode = lines),
          ),
        ] else ...[
          FlowchartBuilderWidget(
            initialGraph: _currentFlowchart,
            readOnly: _hasCheckedCurrent,
            lang: lang,
            onChanged: (g) => setState(() => _currentFlowchart = g),
          ),
        ],
      ],
    );
  }

  Widget _buildPseudocodeBuilderArea(QuizQuestion q, LearnColors c) {
    final lang = LearnService.instance.langCode;
    final isMs = lang == 'ms';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if ((q.codeSnippet ?? '').trim().isNotEmpty) ...[
          TerminalCodeBlock(code: q.codeSnippet!),
          const SizedBox(height: 12),
        ],
        Row(
          children: [
            Expanded(
              child: CupertinoSlidingSegmentedControl<bool>(
                groupValue: _useCodePseudocodeEditor,
                children: {
                  true: Text(isMs ? 'Editor Kod' : 'Code Editor',
                      style: const TextStyle(fontSize: 12)),
                  false: Text(isMs ? 'Pembina Baris' : 'Line Builder',
                      style: const TextStyle(fontSize: 12)),
                },
                onValueChanged: (v) {
                  if (v == null) return;
                  setState(() => _useCodePseudocodeEditor = v);
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (_useCodePseudocodeEditor)
          PseudocodeEditorWidget(
            initialCode: _pseudocodeSource,
            expectedPseudocode: q.expectedPseudocode,
            lang: lang,
            readOnly: _hasCheckedCurrent,
            onChanged: (src) => setState(() => _pseudocodeSource = src),
            onGenerateFlowchart: (graph) =>
                setState(() => _generatedPreviewFlowchart = graph),
          )
        else
          PseudocodeBuilderWidget(
            initialLines: _currentPseudocode,
            lang: lang,
            onChanged: (lines) => setState(() => _currentPseudocode = lines),
          ),
        if (_generatedPreviewFlowchart != null) ...[
          const SizedBox(height: 14),
          Text(
            isMs
                ? 'Carta Alir Dijana daripada Pseudokod'
                : 'Generated Flowchart from Pseudocode',
            style: LearnTypography.sectionTitle(c),
          ),
          const SizedBox(height: 8),
          FlowchartBuilderWidget(
            initialGraph: _generatedPreviewFlowchart!,
            lang: lang,
            height: 280,
          ),
        ],
        if (_hasCheckedCurrent && _pseudocodeEvalResult != null) ...[
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: _pseudocodeEvalResult!.isCorrect
                  ? c.successSoft
                  : (_pseudocodeEvalResult!.requiresReview
                      ? c.warningSoft
                      : c.dangerSoft),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: c.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _pseudocodeEvalResult!.feedback(lang),
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: c.textPrimary,
                  ),
                ),
                if (q.expectedPseudocode.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    isMs ? 'Penyelesaian Rujukan:' : 'Reference Solution:',
                    style: LearnTypography.caption(c),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    q.expectedPseudocode.join('\n'),
                    style: LearnTypography.mono(c).copyWith(fontSize: 12),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildVideoQuestionArea(QuizQuestion q, LearnColors c) {
    final isMs = LearnService.instance.preferredLanguage == LearnLanguage.ms;
    final hasVideo = (q.videoUrl ?? '').trim().isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (hasVideo)
          _QuizVideoPlayerCard(
            videoUrl: q.videoUrl!,
            packageId: widget.course.packageId,
            colors: c,
          )
        else
          LearnSurface(
            child: Text(
              isMs
                  ? 'Video tidak tersedia dalam pakej ini.'
                  : 'Video unavailable — media asset is missing from this package.',
              style: LearnTypography.caption(c),
            ),
          ),
        const SizedBox(height: 16),
        if (q.options.isNotEmpty) _buildMultipleChoiceOptions(q, c),
      ],
    );
  }

  Widget _buildAudioQuestionArea(QuizQuestion q, LearnColors c) {
    final isMs = LearnService.instance.preferredLanguage == LearnLanguage.ms;
    final hasAudio = (q.audioUrl ?? '').trim().isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (hasAudio)
          _QuizAudioPlayerCard(
            audioUrl: q.audioUrl!,
            packageId: widget.course.packageId,
            transcript: q.audioTranscript,
            maxReplays: q.maxAudioReplays,
            colors: c,
          )
        else
          LearnSurface(
            child: Text(
              isMs
                  ? 'Audio tidak tersedia dalam pakej ini.'
                  : 'Audio unavailable — media asset is missing from this package.',
              style: LearnTypography.caption(c),
            ),
          ),
        const SizedBox(height: 16),
        if (q.options.isNotEmpty) _buildMultipleChoiceOptions(q, c),
      ],
    );
  }

  Widget _buildCodeQuestionArea(QuizQuestion q, LearnColors c) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if ((q.codeSnippet ?? '').trim().isNotEmpty) ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: c.isDark
                  ? const Color(0xFF0B0D12)
                  : const Color(0xFF161B22),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: c.border),
            ),
            child: SelectableText(
              q.codeSnippet!,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 13,
                height: 1.5,
                color: Color(0xFFE6EDF3),
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (q.options.isNotEmpty)
          _buildMultipleChoiceOptions(q, c)
        else
          _buildTypeAnswerArea(
            q,
            c,
            placeholder: 'Enter expected output or code fix...',
            maxLines: 2,
          ),
      ],
    );
  }
}

class _QuizVideoPlayerCard extends StatefulWidget {
  final String videoUrl;
  final String? packageId;
  final LearnColors colors;

  const _QuizVideoPlayerCard({
    required this.videoUrl,
    this.packageId,
    required this.colors,
  });

  @override
  State<_QuizVideoPlayerCard> createState() => _QuizVideoPlayerCardState();
}

class _QuizVideoPlayerCardState extends State<_QuizVideoPlayerCard> {
  VideoPlayerController? _controller;
  bool _initializing = false;
  bool _hasError = false;
  double _speed = 1.0;

  @override
  void initState() {
    super.initState();
    _initController();
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _initController() async {
    if (widget.videoUrl.trim().isEmpty) return;
    setState(() {
      _initializing = true;
      _hasError = false;
    });
    try {
      VideoPlayerController ctrl;
      final localFile = !widget.videoUrl.startsWith('http')
          ? await BtxPackageService.resolveLocalMediaFile(
              packageId: widget.packageId,
              relativePath: widget.videoUrl,
            )
          : null;
      if (localFile != null) {
        ctrl = VideoPlayerController.file(localFile);
      } else if (File(widget.videoUrl).existsSync()) {
        ctrl = VideoPlayerController.file(File(widget.videoUrl));
      } else {
        final resolved = await HfService.getDirectMediaUrl(widget.videoUrl);
        ctrl = VideoPlayerController.networkUrl(Uri.parse(resolved));
      }
      await ctrl.initialize();
      ctrl.addListener(() {
        if (mounted) setState(() {});
      });
      if (mounted) {
        setState(() {
          _controller = ctrl;
          _initializing = false;
        });
      } else {
        ctrl.dispose();
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _initializing = false;
          _hasError = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    final ctrl = _controller;

    return LearnSurface(
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Container(
              height: 185,
              width: double.infinity,
              color: Colors.black,
              child: ctrl != null && ctrl.value.isInitialized
                  ? Stack(
                      alignment: Alignment.center,
                      children: [
                        AspectRatio(
                          aspectRatio: ctrl.value.aspectRatio,
                          child: VideoPlayer(ctrl),
                        ),
                        GestureDetector(
                          onTap: () {
                            ctrl.value.isPlaying ? ctrl.pause() : ctrl.play();
                          },
                          child: Container(
                            width: 52,
                            height: 52,
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.55),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              ctrl.value.isPlaying
                                  ? CupertinoIcons.pause_fill
                                  : CupertinoIcons.play_fill,
                              color: Colors.white,
                              size: 24,
                            ),
                          ),
                        ),
                      ],
                    )
                  : Center(
                      child: _initializing
                          ? const CupertinoActivityIndicator(color: Colors.white)
                          : Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  CupertinoIcons.play_rectangle_fill,
                                  color: c.accent,
                                  size: 38,
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  _hasError
                                      ? 'Video clip unavailable offline'
                                      : 'Video Lesson Clip Ready',
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 12.5,
                                  ),
                                ),
                              ],
                            ),
                    ),
            ),
          ),
          if (ctrl != null && ctrl.value.isInitialized) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                CupertinoButton(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(30, 30),
                  onPressed: () {
                    ctrl.value.isPlaying ? ctrl.pause() : ctrl.play();
                  },
                  child: Icon(
                    ctrl.value.isPlaying
                        ? CupertinoIcons.pause_fill
                        : CupertinoIcons.play_fill,
                    color: c.accent,
                    size: 18,
                  ),
                ),
                Expanded(
                  child: VideoProgressIndicator(
                    ctrl,
                    allowScrubbing: true,
                    colors: VideoProgressColors(
                      playedColor: c.accent,
                      bufferedColor: c.border,
                      backgroundColor: c.surfaceSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                GestureDetector(
                  onTap: () {
                    final next = _speed == 1.0
                        ? 1.5
                        : (_speed == 1.5 ? 2.0 : 1.0);
                    setState(() => _speed = next);
                    ctrl.setPlaybackSpeed(next);
                  },
                  child: LearnPillBadge(
                    label: '${_speed}x',
                    color: c.accent,
                    backgroundColor: c.accentSoft,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _QuizAudioPlayerCard extends StatefulWidget {
  final String audioUrl;
  final String? packageId;
  final String? transcript;
  final int? maxReplays;
  final LearnColors colors;

  const _QuizAudioPlayerCard({
    required this.audioUrl,
    this.packageId,
    this.transcript,
    this.maxReplays,
    required this.colors,
  });

  @override
  State<_QuizAudioPlayerCard> createState() => _QuizAudioPlayerCardState();
}

class _QuizAudioPlayerCardState extends State<_QuizAudioPlayerCard> {
  final AudioPlayer _player = AudioPlayer();
  bool _isPlaying = false;
  bool _showTranscript = false;
  int _playsUsed = 0;
  Duration _position = Duration.zero;
  Duration _duration = const Duration(seconds: 8);

  @override
  void initState() {
    super.initState();
    _player.onPlayerStateChanged.listen((state) {
      if (mounted) {
        setState(() => _isPlaying = state == PlayerState.playing);
      }
    });
    _player.onPositionChanged.listen((pos) {
      if (mounted) setState(() => _position = pos);
    });
    _player.onDurationChanged.listen((dur) {
      if (mounted && dur > Duration.zero) setState(() => _duration = dur);
    });
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  Future<void> _togglePlay() async {
    if (_isPlaying) {
      await _player.pause();
      return;
    }
    if (widget.maxReplays != null && _playsUsed >= widget.maxReplays!) {
      return;
    }
    setState(() => _playsUsed++);
    if (widget.audioUrl.trim().isNotEmpty) {
      try {
        final localFile = !widget.audioUrl.startsWith('http')
            ? await BtxPackageService.resolveLocalMediaFile(
                packageId: widget.packageId,
                relativePath: widget.audioUrl,
              )
            : null;
        if (localFile != null) {
          await _player.play(DeviceFileSource(localFile.path));
        } else if (File(widget.audioUrl).existsSync()) {
          await _player.play(DeviceFileSource(widget.audioUrl));
        } else {
          final resolved = await HfService.getDirectMediaUrl(widget.audioUrl);
          await _player.play(UrlSource(resolved));
        }
      } catch (_) {}
    }
  }

  String _fmt(Duration d) {
    final m = d.inMinutes.toString();
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    const heights = [0.35, 0.7, 0.5, 0.95, 0.65, 0.85, 0.4, 0.75, 0.9, 0.5, 0.65, 0.45, 0.8, 0.55, 0.4];
    final progress = _duration.inMilliseconds > 0
        ? (_position.inMilliseconds / _duration.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;

    return LearnSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              GestureDetector(
                onTap: _togglePlay,
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: c.accent,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    _isPlaying
                        ? CupertinoIcons.pause_fill
                        : CupertinoIcons.play_fill,
                    color: Colors.white,
                    size: 20,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: SizedBox(
                  height: 36,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      for (int i = 0; i < heights.length; i++)
                        Expanded(
                          child: Container(
                            margin: const EdgeInsets.symmetric(horizontal: 1.5),
                            height: 32 * heights[i],
                            decoration: BoxDecoration(
                              color: (i / heights.length) <= progress || _isPlaying
                                  ? c.accent
                                  : c.border,
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '${_fmt(_position)} / ${_fmt(_duration)}',
                style: LearnTypography.caption(c),
              ),
            ],
          ),
          if (widget.maxReplays != null ||
              (widget.transcript ?? '').isNotEmpty) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                if (widget.maxReplays != null)
                  Text(
                    'Replays: $_playsUsed / ${widget.maxReplays}',
                    style: LearnTypography.caption(c),
                  ),
                const Spacer(),
                if ((widget.transcript ?? '').isNotEmpty)
                  GestureDetector(
                    onTap: () =>
                        setState(() => _showTranscript = !_showTranscript),
                    child: Text(
                      _showTranscript ? 'Hide Transcript' : 'Show Transcript',
                      style: TextStyle(
                        color: c.accent,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
          ],
          if (_showTranscript && (widget.transcript ?? '').isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              widget.transcript!,
              style: LearnTypography.subtitle(c).copyWith(fontSize: 13),
            ),
          ],
        ],
      ),
    );
  }
}

class _PackagedQuizImage extends StatelessWidget {
  final String imagePath;
  final String? packageId;
  final LearnColors c;

  const _PackagedQuizImage({
    required this.imagePath,
    required this.packageId,
    required this.c,
  });

  @override
  Widget build(BuildContext context) {
    final clean = imagePath.trim();
    if (clean.startsWith('http://') || clean.startsWith('https://')) {
      return Image.network(
        clean,
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => Center(
          child: Icon(CupertinoIcons.photo, color: c.textMuted, size: 28),
        ),
      );
    }
    if (clean.startsWith('assets/')) {
      return Image.asset(
        clean,
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => Center(
          child: Icon(CupertinoIcons.photo, color: c.textMuted, size: 28),
        ),
      );
    }
    return FutureBuilder<File?>(
      future: BtxPackageService.resolveLocalMediaFile(
        packageId: packageId,
        relativePath: clean,
      ),
      builder: (context, snap) {
        final file = snap.data;
        if (file != null && file.existsSync()) {
          if (file.path.toLowerCase().endsWith('.svg')) {
            return SafeSvgRenderer.file(
              file,
              fit: BoxFit.contain,
              fallbackColor: c.textMuted,
            );
          }
          return Image.file(file, fit: BoxFit.contain);
        }
        return Container(
          color: c.surfaceSecondary,
          child: Center(
            child: Icon(CupertinoIcons.photo, color: c.textMuted, size: 26),
          ),
        );
      },
    );
  }
}

