// Complete Data Models for CloudeX Learn & BTX (Bytex Teaching eXchange) packages.
// Supports Academic Year -> Semester -> Subject -> Chapter -> Learning Materials,
// 16 interactive question types, bilingual EN/MS localization, beginner-first
// structured study notes, validated media lessons, configurable gamification,
// user roles (Student, Instructor, Admin), and course lifecycle.

import 'btx_capability_registry.dart';
import 'flowchart_model.dart';

enum LearnLanguage { en, ms, bilingual }

enum LearnExplanationLevel { simple, standard, detailed }

enum LearnTextScalePreset { small, standard, large }

/// Bilingual EN/MS/Bilingual localization helper shared by BTX parser, validator, and Learn UI.
class BtxLocalization {
  static String? _tryStrictLangKey(String rawKey) {
    final low = rawKey.trim().toLowerCase();
    if (low == 'en' ||
        low == 'en-us' ||
        low == 'en-gb' ||
        low == 'en_us' ||
        low == 'en_gb' ||
        low == 'english') {
      return 'en';
    }
    if (low == 'ms' ||
        low == 'ms-my' ||
        low == 'ms_my' ||
        low == 'bm' ||
        low == 'malay' ||
        low == 'melayu' ||
        low == 'bahasa melayu') {
      return 'ms';
    }
    return null;
  }

  static String normalizeLang(String lang) {
    final low = lang.trim().toLowerCase();
    if (low == 'bilingual' || low == 'both' || low == 'en_ms') {
      return 'bilingual';
    }
    return low.startsWith('ms') || low == 'bm' ? 'ms' : 'en';
  }

  /// Parses a `{"en": ..., "ms": ...}` map (or structured block/list wrapper)
  /// into a clean localized map without mapping arbitrary object keys to `'en'`.
  static Map<String, String>? parseLocalizedMap(dynamic raw) {
    if (raw == null) return null;
    if (raw is List) {
      final enParts = <String>[];
      final msParts = <String>[];
      bool anyLoc = false;
      for (final item in raw) {
        final loc = parseLocalizedMap(item);
        if (loc != null && loc.isNotEmpty) {
          anyLoc = true;
          final en = (loc['en'] ?? loc['ms'] ?? '').trim();
          final ms = (loc['ms'] ?? loc['en'] ?? '').trim();
          if (en.isNotEmpty) enParts.add(en);
          if (ms.isNotEmpty) msParts.add(ms);
        } else {
          final plain = resolveDynamic(item).trim();
          if (plain.isNotEmpty) {
            enParts.add(plain);
            msParts.add(plain);
          }
        }
      }
      if (!anyLoc && enParts.isEmpty) return null;
      return {
        if (enParts.isNotEmpty) 'en': enParts.join('\n\n'),
        if (msParts.isNotEmpty) 'ms': msParts.join('\n\n'),
      };
    }
    if (raw is Map) {
      final out = <String, String>{};
      raw.forEach((k, v) {
        if (k != null && v != null) {
          final langKey = _tryStrictLangKey(k.toString());
          if (langKey != null) {
            final val = resolveDynamic(v, langKey).trim();
            if (val.isNotEmpty) out[langKey] = val;
          }
        }
      });
      if (out.isNotEmpty) return out;

      // Structured block/subtopic object fallback: unwrap nested text fields
      for (final nestedKey in const [
        'titleLocalized',
        'title',
        'name',
        'label',
        'heading',
        'text',
        'contentLocalized',
        'content',
        'body',
        'formula',
        'tip',
        'description',
      ]) {
        if (raw.containsKey(nestedKey) && raw[nestedKey] != null) {
          final nested = parseLocalizedMap(raw[nestedKey]);
          if (nested != null && nested.isNotEmpty) return nested;
        }
      }
    }
    return null;
  }

  /// Resolves a display string from a localized map or plain fallback.
  /// - `en`: English only
  /// - `ms`: Bahasa Melayu only
  /// - `bilingual`: Both English and Bahasa Melayu together
  static String resolve(
    Map<String, String>? localized,
    String fallback,
    String lang,
  ) {
    final code = normalizeLang(lang);
    if (localized != null && localized.isNotEmpty) {
      if (code == 'bilingual') {
        final en = localized['en']?.trim() ?? '';
        final ms = localized['ms']?.trim() ?? '';
        if (en.isNotEmpty && ms.isNotEmpty && en != ms) {
          return '$en\n$ms';
        }
        return en.isNotEmpty ? en : (ms.isNotEmpty ? ms : fallback);
      }
      final direct = localized[code];
      if (direct != null && direct.trim().isNotEmpty) return direct;
      final other = localized[code == 'ms' ? 'en' : 'ms'];
      if (other != null && other.trim().isNotEmpty) return other;
    }
    return fallback;
  }

  /// Resolves a string from dynamic JSON (String, `{en, ms}`, structured Map, or List of blocks).
  static String resolveDynamic(dynamic raw, [String lang = 'en']) {
    if (raw == null) return '';
    if (raw is String) return raw;
    if (raw is num || raw is bool) return raw.toString();
    if (raw is List) {
      final parts = raw
          .map((item) => resolveDynamic(item, lang).trim())
          .where((s) => s.isNotEmpty)
          .toList();
      return parts.join('\n\n');
    }
    if (raw is Map) {
      final map = parseLocalizedMap(raw);
      if (map != null && map.isNotEmpty) {
        return resolve(map, '', lang);
      }
      for (final key in const [
        'title',
        'name',
        'label',
        'heading',
        'text',
        'content',
        'body',
        'formula',
        'tip',
        'description',
        'value',
      ]) {
        if (raw[key] != null) {
          final resolved = resolveDynamic(raw[key], lang).trim();
          if (resolved.isNotEmpty) return resolved;
        }
      }
      return '';
    }
    return raw.toString();
  }

  /// Returns true if [localized] has an explicit non-empty entry for [lang].
  static bool hasLanguage(Map<String, String>? localized, String lang) {
    if (localized == null) return false;
    final val = localized[normalizeLang(lang)];
    return val != null && val.trim().isNotEmpty;
  }
}

enum QuizQuestionType {
  multipleChoice,
  multipleSelection,
  trueFalse,
  fillInBlank,
  typeAnswer,
  matching,
  ordering,
  dragAndDrop,
  imageQuestion,
  diagramQuestion,
  videoQuestion,
  audioQuestion,
  mathResponse,
  codeQuestion,
  shortAnswer,
  longAnswer,
  chooseBestSentence,
  imageSelection,
  sentenceOrdering,
  processOrdering,
  flowchartBuilder,
  pseudocodeBuilder,
}

enum QuizMediaBlockType {
  text,
  image,
  video,
  audio,
  diagram,
  equation,
  code,
}

class QuizMediaBlock {
  final QuizMediaBlockType type;
  final String value;
  final String? src;
  final String? alt;
  final String? caption;
  final bool autoplay;

  const QuizMediaBlock({
    required this.type,
    this.value = '',
    this.src,
    this.alt,
    this.caption,
    this.autoplay = false,
  });

  Map<String, dynamic> toJson() => {
        'type': type.name,
        'value': value,
        'src': src,
        'alt': alt,
        'caption': caption,
        'autoplay': autoplay,
      };

  factory QuizMediaBlock.fromJson(Map<String, dynamic> json) {
    final t = json['type']?.toString() ?? 'text';
    return QuizMediaBlock(
      type: QuizMediaBlockType.values.firstWhere(
        (e) => e.name == t,
        orElse: () => QuizMediaBlockType.text,
      ),
      value: json['value']?.toString() ?? '',
      src: json['src']?.toString(),
      alt: json['alt']?.toString(),
      caption: json['caption']?.toString(),
      autoplay: json['autoplay'] == true,
    );
  }
}

enum LearnCourseVisibility {
  active,
  hidden,
  archived,
  recentlyDeleted,
}

enum LearnUserRole {
  student,
  instructor,
  admin,
}

extension LearnUserRoleExtension on LearnUserRole {
  String get label {
    switch (this) {
      case LearnUserRole.student:
        return 'Student';
      case LearnUserRole.instructor:
        return 'Instructor';
      case LearnUserRole.admin:
        return 'Administrator';
    }
  }

  bool get canManageCourses =>
      this == LearnUserRole.instructor || this == LearnUserRole.admin;

  bool get canDeleteOrRestore => this == LearnUserRole.admin || this == LearnUserRole.instructor;

  bool get canManagePermissions => this == LearnUserRole.admin;
}

class DiagramHotspot {
  final String id;
  final String label;
  final double normalizedX; // 0.0 .. 1.0
  final double normalizedY; // 0.0 .. 1.0
  final String description;

  const DiagramHotspot({
    required this.id,
    required this.label,
    required this.normalizedX,
    required this.normalizedY,
    this.description = '',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'normalizedX': normalizedX,
        'normalizedY': normalizedY,
        'description': description,
      };

  factory DiagramHotspot.fromJson(Map<String, dynamic> json) {
    return DiagramHotspot(
      id: json['id']?.toString() ?? 'hs_1',
      label: json['label']?.toString() ?? '',
      normalizedX: (json['normalizedX'] as num?)?.toDouble() ?? 0.5,
      normalizedY: (json['normalizedY'] as num?)?.toDouble() ?? 0.5,
      description: json['description']?.toString() ?? '',
    );
  }
}

class QuizQuestion {
  final String id;
  final String question;
  final QuizQuestionType type;
  final List<String> options; // Used for multipleChoice, multipleSelection, trueFalse, ordering, word bank
  final int correctOptionIndex; // -1 if subjective
  final List<int> correctOptionIndices; // Used for multipleSelection or ordering sequence
  final Map<String, String> matchingPairs; // Used for matching questions
  final bool isSubjective;
  final String sampleAnswer;
  final List<String> acceptableAnswers; // Alternative accepted answers for fillInBlank / typeAnswer / mathResponse
  final String explanation;
  final String? imageUrl; // Used for imageQuestion / diagramQuestion
  final String? diagramType; // e.g. 'ohm_circuit', 'stress_strain', 'cloud_3repo', 'logic_gate'
  final List<DiagramHotspot> diagramHotspots;
  final String? targetHotspotId;
  final String? videoUrl;
  final String? audioUrl;
  final String? audioTranscript;
  final int? maxAudioReplays;
  final String? codeSnippet;
  final List<QuizMediaBlock> contentBlocks;
  final List<String> optionImages;
  final String difficulty;
  final String? hint;
  final int points;
  final Map<String, String>? questionLocalized;
  final List<Map<String, String>>? optionsLocalized;
  final Map<String, String>? explanationLocalized;
  final Map<String, String>? hintLocalized;
  final String? rubric;
  final Map<String, String>? rubricLocalized;
  final double? numericTolerance;
  final String? instructions;
  final Map<String, String>? instructionsLocalized;
  final String? sourceReference;
  final int? timeLimitSeconds;
  final String? unit;
  final FlowchartQuestionMode? flowchartMode;
  final FlowchartGraph? expectedFlowchart;
  final FlowchartGraph? starterFlowchart;
  final List<FlowchartGraph> flowchartOptions;
  final List<String> expectedPseudocode;
  final List<String> starterPseudocode;
  final String? canonicalTypeId;
  final Map<String, dynamic>? interactionData;
  final String? displayTitle;
  final Map<String, String>? displayTitleLocalized;
  final String? supportingContent;
  final Map<String, String>? supportingContentLocalized;
  final String? answerPrompt;
  final Map<String, String>? answerPromptLocalized;
  final Map<String, dynamic>? feedback;
  // BTX v1.0 Extended Pedagogical & Verification Metadata (backward-compatible)
  final String? learningObjective;
  final String? conceptTested;
  final String? skillTested;
  final String? questionPattern;
  final String? cognitiveLevel; // recall | understanding | application | analysis | evaluation | problem_solving
  final String? verificationStatus; // verified | needs_review | unverified
  final String? _explicitSubtopicTag;
  final bool isReview;
  final int? roundNumber; // 1..5 for Five-Round Progressive System
  final String? sourceQuestionId; // Original question ID for controlled spaced review
  final String? sourceSubtopicTag; // Original subtopic tag for controlled spaced review
  final int? estimatedTimeSeconds;
  final int? marks;

  const QuizQuestion({
    required this.id,
    required this.question,
    this.type = QuizQuestionType.multipleChoice,
    this.options = const [],
    this.correctOptionIndex = -1,
    this.correctOptionIndices = const [],
    this.matchingPairs = const {},
    this.isSubjective = false,
    this.sampleAnswer = '',
    this.acceptableAnswers = const [],
    required this.explanation,
    this.imageUrl,
    this.diagramType,
    this.diagramHotspots = const [],
    this.targetHotspotId,
    this.videoUrl,
    this.audioUrl,
    this.audioTranscript,
    this.maxAudioReplays,
    this.codeSnippet,
    this.contentBlocks = const [],
    this.optionImages = const [],
    this.difficulty = 'Medium',
    this.hint,
    this.points = 10,
    this.questionLocalized,
    this.optionsLocalized,
    this.explanationLocalized,
    this.hintLocalized,
    this.rubric,
    this.rubricLocalized,
    this.numericTolerance,
    this.instructions,
    this.instructionsLocalized,
    this.sourceReference,
    this.timeLimitSeconds,
    this.unit,
    this.flowchartMode,
    this.expectedFlowchart,
    this.starterFlowchart,
    this.flowchartOptions = const [],
    this.expectedPseudocode = const [],
    this.starterPseudocode = const [],
    this.canonicalTypeId,
    this.interactionData,
    this.displayTitle,
    this.displayTitleLocalized,
    this.supportingContent,
    this.supportingContentLocalized,
    this.answerPrompt,
    this.answerPromptLocalized,
    this.feedback,
    this.learningObjective,
    this.conceptTested,
    this.skillTested,
    this.questionPattern,
    this.cognitiveLevel,
    this.verificationStatus,
    String? subtopicTag,
    this.isReview = false,
    this.roundNumber,
    this.sourceQuestionId,
    this.sourceSubtopicTag,
    this.estimatedTimeSeconds,
    this.marks,
  }) : _explicitSubtopicTag = subtopicTag;

  String get effectiveCanonicalTypeId {
    final c = canonicalTypeId?.trim();
    if (c != null && c.isNotEmpty) return c;
    switch (type) {
      case QuizQuestionType.multipleChoice:
        return 'multiple_choice';
      case QuizQuestionType.multipleSelection:
        return 'multiple_select';
      case QuizQuestionType.trueFalse:
        return 'true_false';
      case QuizQuestionType.fillInBlank:
        return 'fill_in_blank';
      case QuizQuestionType.typeAnswer:
        return 'short_answer';
      case QuizQuestionType.matching:
        return 'matching';
      case QuizQuestionType.ordering:
        return 'ranking';
      case QuizQuestionType.dragAndDrop:
        return 'drag_to_match';
      case QuizQuestionType.imageQuestion:
        return 'image_identification';
      case QuizQuestionType.diagramQuestion:
        return 'diagram_completion';
      case QuizQuestionType.videoQuestion:
        return 'video_comprehension';
      case QuizQuestionType.audioQuestion:
        return 'audio_listening';
      case QuizQuestionType.mathResponse:
        return 'numerical';
      case QuizQuestionType.codeQuestion:
        return 'code_completion';
      case QuizQuestionType.shortAnswer:
        return 'short_answer';
      case QuizQuestionType.longAnswer:
        return 'long_answer';
      case QuizQuestionType.chooseBestSentence:
        return 'choose_best_sentence';
      case QuizQuestionType.imageSelection:
        return 'image_selection';
      case QuizQuestionType.sentenceOrdering:
        return 'sentence_ordering';
      case QuizQuestionType.processOrdering:
        return 'process_sequencing';
      case QuizQuestionType.flowchartBuilder:
        return 'flowchart_builder';
      case QuizQuestionType.pseudocodeBuilder:
        return 'pseudocode_completion';
    }
  }

  String localizedQuestion(String lang) =>
      BtxLocalization.resolve(questionLocalized, question, lang);

  List<String> localizedOptions(String lang) {
    if (optionsLocalized == null || optionsLocalized!.isEmpty) return options;
    return [
      for (int i = 0; i < options.length; i++)
        i < optionsLocalized!.length
            ? BtxLocalization.resolve(optionsLocalized![i], options[i], lang)
            : options[i],
    ];
  }

  String localizedExplanation(String lang) =>
      BtxLocalization.resolve(explanationLocalized, explanation, lang);

  String? localizedHint(String lang) {
    if (hint == null && hintLocalized == null) return null;
    final resolved = BtxLocalization.resolve(hintLocalized, hint ?? '', lang);
    return resolved.trim().isEmpty ? null : resolved;
  }

  String localizedRubric(String lang) => BtxLocalization.resolve(
        rubricLocalized,
        (rubric != null && rubric!.trim().isNotEmpty) ? rubric! : '',
        lang,
      );

  String localizedInstructions(String lang) =>
      BtxLocalization.resolve(instructionsLocalized, instructions ?? '', lang);

  String localizedTitle(String lang) =>
      BtxLocalization.resolve(displayTitleLocalized, displayTitle ?? '', lang);

  String localizedSupportingContent(String lang) => BtxLocalization.resolve(
        supportingContentLocalized,
        supportingContent ?? '',
        lang,
      );

  String localizedAnswerPrompt(String lang) =>
      BtxLocalization.resolve(answerPromptLocalized, answerPrompt ?? '', lang);

  String? get subtopicTag {
    final explicit = _explicitSubtopicTag?.trim() ?? '';
    if (explicit.isNotEmpty) return explicit;
    final raw = interactionData?['subtopicTag'] ?? interactionData?['stepTag'];
    final s = raw?.toString().trim() ?? '';
    return s.isEmpty ? null : s;
  }

  bool get isSpacedReviewQuestion =>
      isReview ||
      interactionData?['isReview'] == true ||
      RegExp(r'^\[(review|ulang\s*kaji)', caseSensitive: false)
          .hasMatch(question.trim());

  String get matchingInteractionMode =>
      (interactionData?['matchingInteractionMode']?.toString() ?? 'both')
          .toLowerCase();

  bool get allowTapToPair => interactionData?['allowTapToPair'] != false;
  bool get allowDragToPair => interactionData?['allowDragToPair'] != false;
  bool get allowPairReplacement =>
      interactionData?['allowPairReplacement'] != false;
  bool get allowResetPairs => interactionData?['allowResetPairs'] != false;
  bool get shuffleLeftItems => interactionData?['shuffleLeftItems'] == true;
  bool get shuffleRightItems => interactionData?['shuffleRightItems'] != false;

  String get typeLabel {
    switch (type) {
      case QuizQuestionType.multipleChoice:
        return 'Multiple Choice';
      case QuizQuestionType.multipleSelection:
        return 'Multiple Select';
      case QuizQuestionType.trueFalse:
        return 'True or False';
      case QuizQuestionType.fillInBlank:
        return 'Fill in the Blank';
      case QuizQuestionType.typeAnswer:
        return 'Type the Correct Answer';
      case QuizQuestionType.matching:
        return 'Matching Pairs';
      case QuizQuestionType.ordering:
        return 'Arrange in Correct Order';
      case QuizQuestionType.dragAndDrop:
        return 'Drag & Drop';
      case QuizQuestionType.imageQuestion:
        return 'Image-Based Question';
      case QuizQuestionType.diagramQuestion:
        return 'Diagram-Based Question';
      case QuizQuestionType.videoQuestion:
        return 'Video-Based Question';
      case QuizQuestionType.audioQuestion:
        return 'Audio Listening Question';
      case QuizQuestionType.mathResponse:
        return 'Mathematical Question';
      case QuizQuestionType.codeQuestion:
        return 'Code-Based Question';
      case QuizQuestionType.shortAnswer:
        return 'Short Answer';
      case QuizQuestionType.longAnswer:
        return 'Long Answer';
      case QuizQuestionType.chooseBestSentence:
        return 'Choose the Best Sentence';
      case QuizQuestionType.imageSelection:
        return 'Image Selection';
      case QuizQuestionType.sentenceOrdering:
        return 'Sentence Ordering';
      case QuizQuestionType.processOrdering:
        return 'Process Ordering';
      case QuizQuestionType.flowchartBuilder:
        return 'Flowchart Builder';
      case QuizQuestionType.pseudocodeBuilder:
        return 'Pseudocode Builder';
    }
  }

  /// Smart APK + BTX tool resolver: determines whether the Scientific Calculator
  /// should be available for this question.
  /// Respects explicit BTX `interactionData['enableCalculator']` (`true`/`false`).
  /// Otherwise ONLY auto-enables for genuine scientific/non-trivial computation
  /// (trig, logs, roots, scientific notation, decimals, or explicit calculator cue),
  /// NOT for simple mental math like `12 / 4` or `v + I/r`.
  bool get shouldShowCalculator {
    final explicit = interactionData?['enableCalculator'];
    if (explicit is bool) return explicit;

    final combined =
        '$question $sampleAnswer ${supportingContent ?? ''} ${instructions ?? ''}';
    final lower = combined.toLowerCase();

    // Explicit calculator mention
    if (RegExp(r'\b(calculator|kalkulator)\b').hasMatch(lower)) {
      return true;
    }

    // Scientific / non-trivial math cues (trig, log, root, power, scientific notation, decimals)
    final hasScientificCalc = RegExp(
      r'\b(sin|cos|tan|asin|acos|atan|log|ln|sqrt|exp)\b|'
      r'\\(sin|cos|tan|log|ln|sqrt|pi)|'
      r'[√π°]|'
      r'10\s*[\^⁰¹²³⁴⁵⁶⁷⁸⁹⁻]|'
      r'\d+\.\d{2,}',
    ).hasMatch(combined);

    if (hasScientificCalc) return true;

    // Decimal tolerance requiring precision calculation (e.g. ±0.005)
    if (numericTolerance != null && numericTolerance! > 0 && numericTolerance! < 0.1) {
      return true;
    }

    return false;
  }

  /// Whether the question's dedicated renderer already displays its own inline
  /// `Calc` button (so the pinned header doesn't duplicate it).
  bool get hasInlineCalculatorButton {
    final tid = (canonicalTypeId ?? '').toLowerCase();
    return tid == 'numerical' ||
        tid == 'show_your_working' ||
        tid == 'structured_problem_solving';
  }

  /// Smart APK + BTX tool resolver: determines whether the In-App Scientific
  /// Math/Science/Physics Keyboard (`f(x)`) should be enabled for this question.
  /// Respects explicit BTX `interactionData['enableMathKeyboard']` (`true`/`false`).
  /// Otherwise ONLY auto-enables on input questions that actually require special
  /// symbols a standard phone keyboard cannot easily type (roots, fractions, trig,
  /// calculus, Greek/physics symbols, exponents/subscripts) — NOT plain `v + I/r`.
  bool get shouldShowMathKeyboard {
    final explicit = interactionData?['enableMathKeyboard'];
    if (explicit is bool) return explicit;

    final tid = (canonicalTypeId ?? '').toLowerCase();
    const inputTypes = {
      'numerical',
      'show_your_working',
      'structured_problem_solving',
      'unit_conversion',
      'problem_solving',
      'calculation_steps',
      'equation_completion',
      'fill_in_the_blank',
      'fill_in_blank',
      'short_answer',
      'type_answer',
      'cloze_type',
      'image_labelling_type',
    };
    final isInputType = inputTypes.contains(tid) ||
        type == QuizQuestionType.mathResponse ||
        type == QuizQuestionType.fillInBlank ||
        type == QuizQuestionType.typeAnswer ||
        type == QuizQuestionType.shortAnswer;
    if (!isInputType) return false;

    final combined =
        '$question $sampleAnswer ${acceptableAnswers.join(' ')} ${supportingContent ?? ''} ${unit ?? ''}';

    // Only trigger when special scientific/math/physics/chemistry symbols are needed
    return RegExp(
      r'\\(frac|sqrt|sin|cos|tan|log|ln|pi|theta|omega|alpha|beta|gamma|lambda|Delta|Phi|mu|sum|int|partial|pm|leq|geq|neq|approx|infty)|'
      r'\b(sqrt|sin|cos|tan|log|ln)\s*\(|'
      r'[\^√±≤≥≠≈∝∞°πθαβγλωΩΔΦρηµ∠∑∫∂→⇌↑↓⁰¹²³⁴⁵⁶⁷⁸⁹⁺⁻ⁿ₀₁₂₃₄₅₆₇₈₉]',
    ).hasMatch(combined);
  }

  QuizQuestion copyWith({
    String? id,
    String? question,
    QuizQuestionType? type,
    List<String>? options,
    int? correctOptionIndex,
    List<int>? correctOptionIndices,
    Map<String, String>? matchingPairs,
    bool? isSubjective,
    String? sampleAnswer,
    List<String>? acceptableAnswers,
    String? explanation,
    String? imageUrl,
    String? diagramType,
    List<DiagramHotspot>? diagramHotspots,
    String? targetHotspotId,
    String? videoUrl,
    String? audioUrl,
    String? audioTranscript,
    int? maxAudioReplays,
    String? codeSnippet,
    List<QuizMediaBlock>? contentBlocks,
    List<String>? optionImages,
    String? difficulty,
    String? hint,
    int? points,
    Map<String, String>? questionLocalized,
    List<Map<String, String>>? optionsLocalized,
    Map<String, String>? explanationLocalized,
    Map<String, String>? hintLocalized,
    String? rubric,
    Map<String, String>? rubricLocalized,
    double? numericTolerance,
    String? instructions,
    Map<String, String>? instructionsLocalized,
    String? sourceReference,
    int? timeLimitSeconds,
    String? unit,
    FlowchartQuestionMode? flowchartMode,
    FlowchartGraph? expectedFlowchart,
    FlowchartGraph? starterFlowchart,
    List<FlowchartGraph>? flowchartOptions,
    List<String>? expectedPseudocode,
    List<String>? starterPseudocode,
    String? canonicalTypeId,
    Map<String, dynamic>? interactionData,
  }) {
    return QuizQuestion(
      id: id ?? this.id,
      question: question ?? this.question,
      type: type ?? this.type,
      options: options ?? this.options,
      correctOptionIndex: correctOptionIndex ?? this.correctOptionIndex,
      correctOptionIndices: correctOptionIndices ?? this.correctOptionIndices,
      matchingPairs: matchingPairs ?? this.matchingPairs,
      isSubjective: isSubjective ?? this.isSubjective,
      sampleAnswer: sampleAnswer ?? this.sampleAnswer,
      acceptableAnswers: acceptableAnswers ?? this.acceptableAnswers,
      explanation: explanation ?? this.explanation,
      imageUrl: imageUrl ?? this.imageUrl,
      diagramType: diagramType ?? this.diagramType,
      diagramHotspots: diagramHotspots ?? this.diagramHotspots,
      targetHotspotId: targetHotspotId ?? this.targetHotspotId,
      videoUrl: videoUrl ?? this.videoUrl,
      audioUrl: audioUrl ?? this.audioUrl,
      audioTranscript: audioTranscript ?? this.audioTranscript,
      maxAudioReplays: maxAudioReplays ?? this.maxAudioReplays,
      codeSnippet: codeSnippet ?? this.codeSnippet,
      contentBlocks: contentBlocks ?? this.contentBlocks,
      optionImages: optionImages ?? this.optionImages,
      difficulty: difficulty ?? this.difficulty,
      hint: hint ?? this.hint,
      points: points ?? this.points,
      questionLocalized: questionLocalized ?? this.questionLocalized,
      optionsLocalized: optionsLocalized ?? this.optionsLocalized,
      explanationLocalized: explanationLocalized ?? this.explanationLocalized,
      hintLocalized: hintLocalized ?? this.hintLocalized,
      rubric: rubric ?? this.rubric,
      rubricLocalized: rubricLocalized ?? this.rubricLocalized,
      numericTolerance: numericTolerance ?? this.numericTolerance,
      instructions: instructions ?? this.instructions,
      instructionsLocalized:
          instructionsLocalized ?? this.instructionsLocalized,
      sourceReference: sourceReference ?? this.sourceReference,
      timeLimitSeconds: timeLimitSeconds ?? this.timeLimitSeconds,
      unit: unit ?? this.unit,
      flowchartMode: flowchartMode ?? this.flowchartMode,
      expectedFlowchart: expectedFlowchart ?? this.expectedFlowchart,
      starterFlowchart: starterFlowchart ?? this.starterFlowchart,
      flowchartOptions: flowchartOptions ?? this.flowchartOptions,
      expectedPseudocode: expectedPseudocode ?? this.expectedPseudocode,
      starterPseudocode: starterPseudocode ?? this.starterPseudocode,
      canonicalTypeId: canonicalTypeId ?? this.canonicalTypeId,
      interactionData: interactionData ?? this.interactionData,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'question': question,
        'type': type.name,
        'options': options,
        'correctOptionIndex': correctOptionIndex,
        'correctOptionIndices': correctOptionIndices,
        'matchingPairs': matchingPairs,
        'isSubjective': isSubjective,
        'sampleAnswer': sampleAnswer,
        'acceptableAnswers': acceptableAnswers,
        'explanation': explanation,
        'imageUrl': imageUrl,
        'diagramType': diagramType,
        'diagramHotspots': diagramHotspots.map((h) => h.toJson()).toList(),
        'targetHotspotId': targetHotspotId,
        'videoUrl': videoUrl,
        'audioUrl': audioUrl,
        'audioTranscript': audioTranscript,
        'maxAudioReplays': maxAudioReplays,
        'codeSnippet': codeSnippet,
        'contentBlocks': contentBlocks.map((b) => b.toJson()).toList(),
        'optionImages': optionImages,
        'difficulty': difficulty,
        'hint': hint,
        'points': points,
        if (questionLocalized != null) 'questionLocalized': questionLocalized,
        if (optionsLocalized != null) 'optionsLocalized': optionsLocalized,
        if (explanationLocalized != null)
          'explanationLocalized': explanationLocalized,
        if (hintLocalized != null) 'hintLocalized': hintLocalized,
        if (rubric != null) 'rubric': rubric,
        if (rubricLocalized != null) 'rubricLocalized': rubricLocalized,
        if (numericTolerance != null) 'numericTolerance': numericTolerance,
        if (instructions != null) 'instructions': instructions,
        if (instructionsLocalized != null)
          'instructionsLocalized': instructionsLocalized,
        if (sourceReference != null) 'sourceReference': sourceReference,
        if (timeLimitSeconds != null) 'timeLimitSeconds': timeLimitSeconds,
        if (unit != null) 'unit': unit,
        if (flowchartMode != null) 'flowchartMode': flowchartMode!.name,
        if (expectedFlowchart != null)
          'expectedFlowchart': expectedFlowchart!.toJson(),
        if (starterFlowchart != null)
          'starterFlowchart': starterFlowchart!.toJson(),
        if (flowchartOptions.isNotEmpty)
          'flowchartOptions': flowchartOptions.map((g) => g.toJson()).toList(),
        if (expectedPseudocode.isNotEmpty)
          'expectedPseudocode': expectedPseudocode,
        if (starterPseudocode.isNotEmpty)
          'starterPseudocode': starterPseudocode,
        if (canonicalTypeId != null && canonicalTypeId!.isNotEmpty)
          'canonicalTypeId': canonicalTypeId,
        if (interactionData != null && interactionData!.isNotEmpty)
          'interactionData': interactionData,
        if (displayTitle != null && displayTitle!.isNotEmpty)
          'displayTitle': displayTitle,
        if (displayTitleLocalized != null)
          'displayTitleLocalized': displayTitleLocalized,
        if (supportingContent != null && supportingContent!.isNotEmpty)
          'supportingContent': supportingContent,
        if (supportingContentLocalized != null)
          'supportingContentLocalized': supportingContentLocalized,
        if (answerPrompt != null && answerPrompt!.isNotEmpty)
          'answerPrompt': answerPrompt,
        if (answerPromptLocalized != null)
          'answerPromptLocalized': answerPromptLocalized,
        if (feedback != null && feedback!.isNotEmpty) 'feedback': feedback,
        if (learningObjective != null && learningObjective!.isNotEmpty)
          'learningObjective': learningObjective,
        if (conceptTested != null && conceptTested!.isNotEmpty)
          'conceptTested': conceptTested,
        if (skillTested != null && skillTested!.isNotEmpty)
          'skillTested': skillTested,
        if (questionPattern != null && questionPattern!.isNotEmpty)
          'questionPattern': questionPattern,
        if (cognitiveLevel != null && cognitiveLevel!.isNotEmpty)
          'cognitiveLevel': cognitiveLevel,
        if (verificationStatus != null && verificationStatus!.isNotEmpty)
          'verificationStatus': verificationStatus,
        if (subtopicTag != null && subtopicTag!.isNotEmpty)
          'subtopicTag': subtopicTag,
        if (isReview) 'isReview': true,
        if (roundNumber != null) 'roundNumber': roundNumber,
        if (sourceQuestionId != null && sourceQuestionId!.isNotEmpty)
          'sourceQuestionId': sourceQuestionId,
        if (sourceSubtopicTag != null && sourceSubtopicTag!.isNotEmpty)
          'sourceSubtopicTag': sourceSubtopicTag,
        if (estimatedTimeSeconds != null)
          'estimatedTimeSeconds': estimatedTimeSeconds,
        if (marks != null) 'marks': marks,
      };

  factory QuizQuestion.fromJson(Map<String, dynamic> json) {
    final typeStr =
        (json['type'] ?? json['questionType'])?.toString() ?? 'multipleChoice';
    final normalizedType = typeStr.toLowerCase().replaceAll('-', '_');
    final exactEnumMatch = QuizQuestionType.values
        .where((t) => t.name == typeStr)
        .firstOrNull;
    final registryMatch = BtxCapabilityRegistry.lookup(typeStr)?.quizQuestionType;
    final parsedType = exactEnumMatch ??
        registryMatch ??
        switch (normalizedType) {
          'multiple_choice' || 'image_multiple_choice' || 'image_identification' ||
          'video_question' || 'audio_question' =>
            QuizQuestionType.multipleChoice,
          'choose_best_sentence' || 'best_sentence' =>
            QuizQuestionType.chooseBestSentence,
          'image_selection' => QuizQuestionType.imageSelection,
          'sentence_ordering' => QuizQuestionType.sentenceOrdering,
          'process_ordering' => QuizQuestionType.processOrdering,
          'flowchart_builder' || 'flowchart' => QuizQuestionType.flowchartBuilder,
          'pseudocode_builder' || 'pseudocode' =>
            QuizQuestionType.pseudocodeBuilder,
          'multiple_select' => QuizQuestionType.multipleSelection,
          'true_false' => QuizQuestionType.trueFalse,
          'fill_in_blank' => QuizQuestionType.fillInBlank,
          'short_answer' || 'long_answer' => QuizQuestionType.typeAnswer,
          'matching' => QuizQuestionType.matching,
          'drag_to_match' || 'categorization' => QuizQuestionType.dragAndDrop,
          'ordering' => QuizQuestionType.ordering,
          'numerical' || 'equation' => QuizQuestionType.mathResponse,
          _ => QuizQuestionType.values.firstWhere(
              (t) => t.name == typeStr,
              orElse: () => QuizQuestionType.multipleChoice,
            ),
        };
    final rawMatching = json['matchingPairs'] ?? json['pairs'];
    final rawPairs = <String, dynamic>{};
    if (rawMatching is Map) {
      rawMatching.forEach((k, v) {
        rawPairs[k.toString()] = v;
      });
    } else if (rawMatching is List) {
      for (final entry in rawMatching) {
        if (entry is Map) {
          final l = BtxLocalization.resolveDynamic(
            entry['left'] ??
                entry['prompt'] ??
                entry['term'] ??
                entry['source'] ??
                entry['a'] ??
                entry['key'],
          ).trim();
          final r = BtxLocalization.resolveDynamic(
            entry['right'] ??
                entry['match'] ??
                entry['definition'] ??
                entry['target'] ??
                entry['b'] ??
                entry['value'],
          ).trim();
          if (l.isNotEmpty) rawPairs[l] = r;
        } else if (entry is List && entry.length >= 2) {
          final l = BtxLocalization.resolveDynamic(entry[0]).trim();
          final r = BtxLocalization.resolveDynamic(entry[1]).trim();
          if (l.isNotEmpty) rawPairs[l] = r;
        }
      }
    }
    final rawOptionsField = json['options'];
    final rawOptionsList = rawOptionsField is List
        ? rawOptionsField
        : (rawOptionsField is Map
            ? rawOptionsField.entries
                .map((e) => {'id': e.key.toString(), 'text': e.value})
                .toList()
            : const <dynamic>[]);
    final optionIds = <String>[];
    final optionTexts = <String>[];
    final derivedOptsLoc = <Map<String, String>>[];
    bool hasAnyLocOpt = false;
    for (final rawOpt in rawOptionsList) {
      if (rawOpt is Map) {
        final optMap = Map<String, dynamic>.from(rawOpt);
        optionIds.add(optMap['id']?.toString() ?? '');
        final txtRaw = optMap['text'] ?? optMap['label'] ?? optMap['value'] ?? optMap;
        optionTexts.add(BtxLocalization.resolveDynamic(txtRaw));
        final loc = BtxLocalization.parseLocalizedMap(txtRaw);
        if (loc != null && loc.isNotEmpty) hasAnyLocOpt = true;
        derivedOptsLoc.add(loc ?? const {});
      } else {
        optionIds.add('');
        optionTexts.add(BtxLocalization.resolveDynamic(rawOpt));
        final loc = BtxLocalization.parseLocalizedMap(rawOpt);
        if (loc != null && loc.isNotEmpty) hasAnyLocOpt = true;
        derivedOptsLoc.add(loc ?? const {});
      }
    }
    final rawOptsLoc = json['optionsLocalized'] as List<dynamic>?;
    final parsedOptsLoc = rawOptsLoc != null
        ? rawOptsLoc
            .map((e) => BtxLocalization.parseLocalizedMap(e) ?? const <String, String>{})
            .toList()
        : (hasAnyLocOpt ? derivedOptsLoc : null);

    int resolvedIndex = (json['correctOptionIndex'] as num?)?.toInt() ?? -1;
    final resolvedIndices = (json['correctOptionIndices'] is List
            ? json['correctOptionIndices'] as List<dynamic>
            : const <dynamic>[])
        .map((e) => e is num ? e.toInt() : int.tryParse(e.toString()))
        .whereType<int>()
        .toList();
    final acceptable = ((json['acceptableAnswers'] ?? json['acceptedAnswers']) is List
            ? (json['acceptableAnswers'] ?? json['acceptedAnswers']) as List<dynamic>
            : const <dynamic>[])
        .map((e) => e.toString())
        .toList();
    final rawCorrect = json['correctAnswer'];
    if (resolvedIndex < 0 && rawCorrect != null) {
      final firstAns = rawCorrect is List && rawCorrect.isNotEmpty
          ? rawCorrect.first.toString().trim()
          : rawCorrect.toString().trim();
      if (firstAns.isNotEmpty) {
        final idMatch = optionIds.indexWhere(
            (id) => id.isNotEmpty && id.toLowerCase() == firstAns.toLowerCase());
        if (idMatch >= 0) {
          resolvedIndex = idMatch;
        } else {
          final txtMatch = optionTexts.indexWhere(
              (t) => t.toLowerCase() == firstAns.toLowerCase());
          if (txtMatch >= 0) {
            resolvedIndex = txtMatch;
          } else if (int.tryParse(firstAns) != null) {
            resolvedIndex = int.parse(firstAns);
          } else if (parsedType == QuizQuestionType.trueFalse) {
            if (firstAns.toLowerCase() == 'true' || firstAns.toLowerCase() == 'betul') {
              resolvedIndex = 0;
            } else if (firstAns.toLowerCase() == 'false' || firstAns.toLowerCase() == 'salah') {
              resolvedIndex = 1;
            }
          }
        }
        if (acceptable.isEmpty &&
            (parsedType == QuizQuestionType.fillInBlank ||
                parsedType == QuizQuestionType.typeAnswer ||
                parsedType == QuizQuestionType.mathResponse)) {
          if (rawCorrect is List) {
            acceptable.addAll(rawCorrect.map((e) => e.toString()));
          } else {
            acceptable.add(firstAns);
          }
        }
      }
    }

    return QuizQuestion(
      id: (json['id'] ?? json['questionId'])?.toString() ?? 'q_1',
      question: BtxLocalization.resolveDynamic(json['question']),
      type: parsedType,
      options: optionTexts,
      correctOptionIndex: resolvedIndex,
      correctOptionIndices: resolvedIndices,
      matchingPairs: rawPairs.map((k, v) => MapEntry(k, v.toString())),
      isSubjective: json['isSubjective'] == true ||
          normalizedType == 'short_answer' ||
          normalizedType == 'long_answer',
      sampleAnswer: BtxLocalization.resolveDynamic(json['sampleAnswer']),
      acceptableAnswers: acceptable,
      explanation: BtxLocalization.resolveDynamic(json['explanation']),
      imageUrl: json['imageUrl']?.toString(),
      diagramType: json['diagramType']?.toString(),
      diagramHotspots: (json['diagramHotspots'] as List<dynamic>? ?? const [])
          .map((e) => DiagramHotspot.fromJson(e as Map<String, dynamic>))
          .toList(),
      targetHotspotId: json['targetHotspotId']?.toString(),
      videoUrl: json['videoUrl']?.toString(),
      audioUrl: json['audioUrl']?.toString(),
      audioTranscript: json['audioTranscript']?.toString(),
      maxAudioReplays: (json['maxAudioReplays'] as num?)?.toInt(),
      codeSnippet: json['codeSnippet']?.toString(),
      contentBlocks: (json['contentBlocks'] as List<dynamic>? ?? const [])
          .map((e) => QuizMediaBlock.fromJson(e as Map<String, dynamic>))
          .toList(),
      optionImages: (json['optionImages'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      difficulty: json['difficulty']?.toString() ?? 'Medium',
      hint: json['hint'] == null
          ? null
          : BtxLocalization.resolveDynamic(json['hint']),
      points: (json['points'] as num?)?.toInt() ?? 10,
      questionLocalized: BtxLocalization.parseLocalizedMap(
          json['questionLocalized'] ?? json['question']),
      optionsLocalized: parsedOptsLoc,
      explanationLocalized: BtxLocalization.parseLocalizedMap(
          json['explanationLocalized'] ?? json['explanation']),
      hintLocalized:
          BtxLocalization.parseLocalizedMap(json['hintLocalized'] ?? json['hint']),
      rubric: json['rubric'] == null
          ? null
          : BtxLocalization.resolveDynamic(json['rubric']),
      rubricLocalized: BtxLocalization.parseLocalizedMap(
          json['rubricLocalized'] ?? json['rubric']),
      numericTolerance: (json['numericTolerance'] as num?)?.toDouble(),
      instructions: (json['instructions'] ?? json['instruction']) == null
          ? null
          : BtxLocalization.resolveDynamic(
              json['instructions'] ?? json['instruction']),
      instructionsLocalized: BtxLocalization.parseLocalizedMap(
          json['instructionsLocalized'] ??
              json['instructions'] ??
              json['instruction']),
      sourceReference: json['sourceReference']?.toString(),
      timeLimitSeconds: (json['timeLimitSeconds'] as num?)?.toInt(),
      unit: json['unit']?.toString(),
      flowchartMode: json['flowchartMode'] == null
          ? null
          : FlowchartQuestionMode.values.firstWhere(
              (m) =>
                  m.name.toLowerCase() ==
                  json['flowchartMode']
                      .toString()
                      .toLowerCase()
                      .replaceAll('_', ''),
              orElse: () => FlowchartQuestionMode.codeToFlowchart,
            ),
      expectedFlowchart: json['expectedFlowchart'] is Map
          ? FlowchartGraph.fromJson(
              Map<String, dynamic>.from(json['expectedFlowchart'] as Map))
          : null,
      starterFlowchart: json['starterFlowchart'] is Map
          ? FlowchartGraph.fromJson(
              Map<String, dynamic>.from(json['starterFlowchart'] as Map))
          : null,
      flowchartOptions: (json['flowchartOptions'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((e) => FlowchartGraph.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      expectedPseudocode:
          (json['expectedPseudocode'] as List<dynamic>? ?? const [])
              .map((e) => e.toString())
              .toList(),
      starterPseudocode:
          (json['starterPseudocode'] as List<dynamic>? ?? const [])
              .map((e) => e.toString())
              .toList(),
      canonicalTypeId: json['canonicalTypeId']?.toString() ??
          (registryMatch != null ? normalizedType : null),
      interactionData: json['interactionData'] is Map
          ? Map<String, dynamic>.from(json['interactionData'] as Map)
          : null,
      displayTitle: json['displayTitle'] == null
          ? null
          : BtxLocalization.resolveDynamic(json['displayTitle']),
      displayTitleLocalized: BtxLocalization.parseLocalizedMap(
          json['displayTitleLocalized'] ?? json['displayTitle']),
      supportingContent: json['supportingContent'] == null
          ? null
          : BtxLocalization.resolveDynamic(json['supportingContent']),
      supportingContentLocalized: BtxLocalization.parseLocalizedMap(
          json['supportingContentLocalized'] ?? json['supportingContent']),
      answerPrompt: json['answerPrompt'] == null
          ? null
          : BtxLocalization.resolveDynamic(json['answerPrompt']),
      answerPromptLocalized: BtxLocalization.parseLocalizedMap(
          json['answerPromptLocalized'] ?? json['answerPrompt']),
      feedback: json['feedback'] is Map
          ? Map<String, dynamic>.from(json['feedback'] as Map)
          : null,
      learningObjective: json['learningObjective']?.toString(),
      conceptTested: json['conceptTested']?.toString(),
      skillTested: json['skillTested']?.toString(),
      questionPattern: json['questionPattern']?.toString(),
      cognitiveLevel: json['cognitiveLevel']?.toString(),
      verificationStatus: json['verificationStatus']?.toString(),
      subtopicTag: json['subtopicTag']?.toString(),
      isReview: json['isReview'] == true ||
          (json['interactionData'] is Map &&
              (json['interactionData'] as Map)['isReview'] == true),
      roundNumber: (json['roundNumber'] as num?)?.toInt(),
      sourceQuestionId: json['sourceQuestionId']?.toString(),
      sourceSubtopicTag: json['sourceSubtopicTag']?.toString(),
      estimatedTimeSeconds:
          (json['estimatedTimeSeconds'] as num?)?.toInt() ??
              (json['timeLimitSeconds'] as num?)?.toInt(),
      marks: (json['marks'] as num?)?.toInt() ??
          (json['points'] as num?)?.toInt(),
    );
  }
}

/// Structured Study Note Block Types (Section 7).
enum StudyNoteBlockType {
  heading,
  subheading,
  paragraph,
  bulletList,
  numberedList,
  image,
  diagram,
  table,
  equation,
  codeSnippet,
  calloutHighlight,
  definition,
  keyTakeaways,
  summary,
}

class StudyNoteBlock {
  final String id;
  final StudyNoteBlockType type;
  final String title;
  final String content;
  final List<String> items;
  final List<List<String>> tableRows;
  final String? codeLanguage;
  final String? diagramType;
  final String? imageUrl;
  final String? caption;
  final Map<String, String>? titleLocalized;
  final Map<String, String>? contentLocalized;
  final List<Map<String, String>>? itemsLocalized;
  final String? extraDetail;
  final Map<String, String>? extraDetailLocalized;
  final String explanationLevel; // 'simple' | 'standard' | 'detailed'
  final String? stepTag;
  /// Source Fidelity origin: 'source_content' | 'teacher_explanation' | 'additional_method' | 'examination_insight'
  final String? contentOrigin;
  /// Optional textbook / slide / page / section citation (e.g. 'Slide 12, Section 4.2')
  final String? sourceReference;

  const StudyNoteBlock({
    required this.id,
    required this.type,
    this.title = '',
    this.content = '',
    this.items = const [],
    this.tableRows = const [],
    this.codeLanguage,
    this.diagramType,
    this.imageUrl,
    this.caption,
    this.titleLocalized,
    this.contentLocalized,
    this.itemsLocalized,
    this.extraDetail,
    this.extraDetailLocalized,
    this.explanationLevel = 'simple',
    this.stepTag,
    this.contentOrigin,
    this.sourceReference,
  });

  String localizedTitle(String lang) =>
      BtxLocalization.resolve(titleLocalized, title, lang);

  String localizedContent(String lang) =>
      BtxLocalization.resolve(contentLocalized, content, lang);

  List<String> localizedItems(String lang) {
    if (itemsLocalized == null || itemsLocalized!.isEmpty) return items;
    return [
      for (int i = 0; i < items.length; i++)
        i < itemsLocalized!.length
            ? BtxLocalization.resolve(itemsLocalized![i], items[i], lang)
            : items[i],
    ];
  }

  String? localizedExtraDetail(String lang) {
    if (extraDetail == null && extraDetailLocalized == null) return null;
    final resolved = BtxLocalization.resolve(
        extraDetailLocalized, extraDetail ?? '', lang);
    return resolved.trim().isEmpty ? null : resolved;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type.name,
        'title': title,
        'content': content,
        'items': items,
        'tableRows': tableRows,
        'codeLanguage': codeLanguage,
        'diagramType': diagramType,
        'imageUrl': imageUrl,
        'caption': caption,
        if (titleLocalized != null) 'titleLocalized': titleLocalized,
        if (contentLocalized != null) 'contentLocalized': contentLocalized,
        if (itemsLocalized != null) 'itemsLocalized': itemsLocalized,
        if (extraDetail != null) 'extraDetail': extraDetail,
        if (extraDetailLocalized != null)
          'extraDetailLocalized': extraDetailLocalized,
        'explanationLevel': explanationLevel,
        if (stepTag != null) 'stepTag': stepTag,
        if (contentOrigin != null && contentOrigin!.isNotEmpty)
          'contentOrigin': contentOrigin,
        if (sourceReference != null && sourceReference!.isNotEmpty)
          'sourceReference': sourceReference,
      };

  factory StudyNoteBlock.fromJson(Map<String, dynamic> json) {
    final tStr = json['type']?.toString() ?? 'paragraph';
    final parsedType = StudyNoteBlockType.values.firstWhere(
      (e) => e.name == tStr,
      orElse: () => StudyNoteBlockType.paragraph,
    );
    final rawRows = json['tableRows'] as List<dynamic>? ?? const [];
    final rawItemsLoc = json['itemsLocalized'] as List<dynamic>?;
    return StudyNoteBlock(
      id: json['id']?.toString() ?? 'b_1',
      type: parsedType,
      title: BtxLocalization.resolveDynamic(json['title']),
      content: BtxLocalization.resolveDynamic(json['content']),
      items: (json['items'] as List<dynamic>? ?? const [])
          .map((e) => BtxLocalization.resolveDynamic(e))
          .toList(),
      tableRows: rawRows
          .map((row) => (row as List<dynamic>).map((c) => c.toString()).toList())
          .toList(),
      codeLanguage: json['codeLanguage']?.toString(),
      diagramType: json['diagramType']?.toString(),
      imageUrl: json['imageUrl']?.toString(),
      caption: json['caption']?.toString(),
      titleLocalized: BtxLocalization.parseLocalizedMap(
          json['titleLocalized'] ?? json['title']),
      contentLocalized: BtxLocalization.parseLocalizedMap(
          json['contentLocalized'] ?? json['content']),
      itemsLocalized: rawItemsLoc
          ?.map((e) =>
              BtxLocalization.parseLocalizedMap(e) ?? const <String, String>{})
          .toList(),
      extraDetail: json['extraDetail'] == null
          ? null
          : BtxLocalization.resolveDynamic(json['extraDetail']),
      extraDetailLocalized: BtxLocalization.parseLocalizedMap(
          json['extraDetailLocalized'] ?? json['extraDetail']),
      explanationLevel: json['explanationLevel']?.toString() ?? 'simple',
      stepTag: json['stepTag']?.toString(),
      contentOrigin: json['contentOrigin']?.toString(),
      sourceReference: json['sourceReference']?.toString(),
    );
  }
}

class VideoChapterMarker {
  final String title;
  final int timestampSeconds;

  const VideoChapterMarker({
    required this.title,
    required this.timestampSeconds,
  });

  String get formattedTimestamp {
    final mins = (timestampSeconds ~/ 60).toString().padLeft(2, '0');
    final secs = (timestampSeconds % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  Map<String, dynamic> toJson() => {
        'title': title,
        'timestampSeconds': timestampSeconds,
      };

  factory VideoChapterMarker.fromJson(Map<String, dynamic> json) {
    return VideoChapterMarker(
      title: json['title']?.toString() ?? 'Section',
      timestampSeconds: (json['timestampSeconds'] as num?)?.toInt() ?? 0,
    );
  }
}

class VideoSubtitleLine {
  final int startSeconds;
  final int endSeconds;
  final String text;

  const VideoSubtitleLine({
    required this.startSeconds,
    required this.endSeconds,
    required this.text,
  });

  Map<String, dynamic> toJson() => {
        'startSeconds': startSeconds,
        'endSeconds': endSeconds,
        'text': text,
      };

  factory VideoSubtitleLine.fromJson(Map<String, dynamic> json) {
    return VideoSubtitleLine(
      startSeconds: (json['startSeconds'] as num?)?.toInt() ?? 0,
      endSeconds: (json['endSeconds'] as num?)?.toInt() ?? 5,
      text: json['text']?.toString() ?? '',
    );
  }
}

class LearnVideoLesson {
  final String id;
  final String title;
  final String description;
  final String videoUrl;
  final List<String> videoSegments;
  final String durationLabel;
  final List<VideoChapterMarker> markers;
  final List<VideoSubtitleLine> subtitles;

  const LearnVideoLesson({
    required this.id,
    required this.title,
    this.description = '',
    required this.videoUrl,
    this.videoSegments = const [],
    this.durationLabel = '05:00',
    this.markers = const [],
    this.subtitles = const [],
  });

  List<String> get effectiveSegments {
    if (videoSegments.isNotEmpty) return videoSegments;
    if (videoUrl.trim().isNotEmpty) return [videoUrl.trim()];
    return const [];
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'description': description,
        'videoUrl': videoUrl,
        if (videoSegments.isNotEmpty) 'videoSegments': videoSegments,
        'durationLabel': durationLabel,
        'markers': markers.map((m) => m.toJson()).toList(),
        'subtitles': subtitles.map((s) => s.toJson()).toList(),
      };

  factory LearnVideoLesson.fromJson(Map<String, dynamic> json) {
    final segs = (json['videoSegments'] as List<dynamic>? ?? const [])
        .map((e) => e.toString().trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final primaryUrl = json['videoUrl']?.toString() ??
        (segs.isNotEmpty
            ? segs.first
            : 'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/BigBuckBunny.mp4');
    return LearnVideoLesson(
      id: json['id']?.toString() ?? 'vid_1',
      title: BtxLocalization.resolveDynamic(json['title']).isNotEmpty
          ? BtxLocalization.resolveDynamic(json['title'])
          : 'Video Lesson',
      description: BtxLocalization.resolveDynamic(json['description']),
      videoUrl: primaryUrl,
      videoSegments: segs,
      durationLabel: json['durationLabel']?.toString() ?? '05:00',
      markers: (json['markers'] as List<dynamic>? ?? const [])
          .map((e) => VideoChapterMarker.fromJson(e as Map<String, dynamic>))
          .toList(),
      subtitles: (json['subtitles'] as List<dynamic>? ?? const [])
          .map((e) => VideoSubtitleLine.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

class LearnAudioLesson {
  final String id;
  final String title;
  final String description;
  final String audioUrl;
  final String durationLabel;

  const LearnAudioLesson({
    required this.id,
    required this.title,
    this.description = '',
    required this.audioUrl,
    this.durationLabel = '05:00',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'description': description,
        'audioUrl': audioUrl,
        'durationLabel': durationLabel,
      };

  factory LearnAudioLesson.fromJson(Map<String, dynamic> json) {
    return LearnAudioLesson(
      id: json['id']?.toString() ?? 'aud_1',
      title: BtxLocalization.resolveDynamic(json['title']).isNotEmpty
          ? BtxLocalization.resolveDynamic(json['title'])
          : 'Audio Overview',
      description: BtxLocalization.resolveDynamic(json['description']),
      audioUrl: (json['audioUrl'] ?? json['filePath'] ?? json['url'] ?? '')
          .toString()
          .trim(),
      durationLabel: json['durationLabel']?.toString() ?? '05:00',
    );
  }
}

class LearnResourceItem {
  final String id;
  final String title;
  final String type; // 'Slide', 'PDF', 'Gambar', 'Dokumen', 'Reference Sheet'
  final String description;
  final String urlOrContent;
  final String extension;
  final int sizeBytes;
  final String? chapterId;
  final String? addedBy;
  final DateTime? addedAt;

  const LearnResourceItem({
    required this.id,
    required this.title,
    this.type = 'Reference Sheet',
    required this.description,
    this.urlOrContent = '',
    this.extension = '',
    this.sizeBytes = 0,
    this.chapterId,
    this.addedBy,
    this.addedAt,
  });

  String get formattedSize {
    if (sizeBytes <= 0) return '';
    if (sizeBytes < 1024) return '$sizeBytes B';
    if (sizeBytes < 1024 * 1024) {
      return '${(sizeBytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'type': type,
        'description': description,
        'urlOrContent': urlOrContent,
        if (extension.isNotEmpty) 'extension': extension,
        if (sizeBytes > 0) 'sizeBytes': sizeBytes,
        if (chapterId != null) 'chapterId': chapterId,
        if (addedBy != null) 'addedBy': addedBy,
        if (addedAt != null) 'addedAt': addedAt!.toIso8601String(),
      };

  factory LearnResourceItem.fromJson(Map<String, dynamic> json) {
    return LearnResourceItem(
      id: json['id']?.toString() ?? 'res_1',
      title: json['title']?.toString() ?? 'Resource',
      type: json['type']?.toString() ?? 'Reference Sheet',
      description: json['description']?.toString() ?? '',
      urlOrContent: json['urlOrContent']?.toString() ?? '',
      extension: json['extension']?.toString() ?? '',
      sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
      chapterId: json['chapterId']?.toString(),
      addedBy: json['addedBy']?.toString(),
      addedAt: json['addedAt'] != null
          ? DateTime.tryParse(json['addedAt'].toString())
          : null,
    );
  }
}

class GamificationConfig {
  final bool enableXp;
  final int xpPerCorrectAnswer;
  final int completionBonusXp;
  final bool enableStreaks;
  final bool enableHearts;
  final int maxHearts;
  final bool enableTimer;
  final int timeLimitSeconds;
  final int passingPercentage;
  final bool randomizeQuestions;
  final bool allowRetryIncorrect;

  const GamificationConfig({
    this.enableXp = true,
    this.xpPerCorrectAnswer = 15,
    this.completionBonusXp = 40,
    this.enableStreaks = true,
    this.enableHearts = true,
    this.maxHearts = 5,
    this.enableTimer = false,
    this.timeLimitSeconds = 600,
    this.passingPercentage = 70,
    this.randomizeQuestions = false,
    this.allowRetryIncorrect = true,
  });

  GamificationConfig copyWith({
    bool? enableXp,
    int? xpPerCorrectAnswer,
    int? completionBonusXp,
    bool? enableStreaks,
    bool? enableHearts,
    int? maxHearts,
    bool? enableTimer,
    int? timeLimitSeconds,
    int? passingPercentage,
    bool? randomizeQuestions,
    bool? allowRetryIncorrect,
  }) {
    return GamificationConfig(
      enableXp: enableXp ?? this.enableXp,
      xpPerCorrectAnswer: xpPerCorrectAnswer ?? this.xpPerCorrectAnswer,
      completionBonusXp: completionBonusXp ?? this.completionBonusXp,
      enableStreaks: enableStreaks ?? this.enableStreaks,
      enableHearts: enableHearts ?? this.enableHearts,
      maxHearts: maxHearts ?? this.maxHearts,
      enableTimer: enableTimer ?? this.enableTimer,
      timeLimitSeconds: timeLimitSeconds ?? this.timeLimitSeconds,
      passingPercentage: passingPercentage ?? this.passingPercentage,
      randomizeQuestions: randomizeQuestions ?? this.randomizeQuestions,
      allowRetryIncorrect: allowRetryIncorrect ?? this.allowRetryIncorrect,
    );
  }

  Map<String, dynamic> toJson() => {
        'enableXp': enableXp,
        'xpPerCorrectAnswer': xpPerCorrectAnswer,
        'completionBonusXp': completionBonusXp,
        'enableStreaks': enableStreaks,
        'enableHearts': enableHearts,
        'maxHearts': maxHearts,
        'enableTimer': enableTimer,
        'timeLimitSeconds': timeLimitSeconds,
        'passingPercentage': passingPercentage,
        'randomizeQuestions': randomizeQuestions,
        'allowRetryIncorrect': allowRetryIncorrect,
      };

  factory GamificationConfig.fromJson(Map<String, dynamic> json) {
    return GamificationConfig(
      enableXp: json['enableXp'] != false,
      xpPerCorrectAnswer: (json['xpPerCorrectAnswer'] as num?)?.toInt() ?? 15,
      completionBonusXp: (json['completionBonusXp'] as num?)?.toInt() ?? 40,
      enableStreaks: json['enableStreaks'] != false,
      enableHearts: json['enableHearts'] != false,
      maxHearts: (json['maxHearts'] as num?)?.toInt() ?? 5,
      enableTimer: json['enableTimer'] == true,
      timeLimitSeconds: (json['timeLimitSeconds'] as num?)?.toInt() ?? 600,
      passingPercentage: (json['passingPercentage'] as num?)?.toInt() ?? 70,
      randomizeQuestions: json['randomizeQuestions'] == true,
      allowRetryIncorrect: json['allowRetryIncorrect'] != false,
    );
  }
}

enum LearnAssessmentKind {
  interactiveQuiz,
  practiceExercise,
  chapterTest,
  finalExamination,
}

extension LearnAssessmentKindExtension on LearnAssessmentKind {
  String get label {
    switch (this) {
      case LearnAssessmentKind.interactiveQuiz:
        return 'Interactive Quiz';
      case LearnAssessmentKind.practiceExercise:
        return 'Practice Exercise';
      case LearnAssessmentKind.chapterTest:
        return 'Chapter Test';
      case LearnAssessmentKind.finalExamination:
        return 'Final Assessment';
    }
  }
}

/// Compact swipeable flash-primer card shown right before a quiz begins
/// (distinct from full chapter study notes; fits cleanly on 1 phone screen).
class PreQuizPrimerCard {
  final String title;
  final Map<String, String>? titleLocalized;
  final String badge; // e.g. 'Concept', 'Formula', 'Example', 'Exam Trap'
  final String? formula;
  final List<String> bullets;
  final List<Map<String, String>>? bulletsLocalized;
  final String? tip;
  final Map<String, String>? tipLocalized;

  const PreQuizPrimerCard({
    required this.title,
    this.titleLocalized,
    this.badge = 'Quick Primer',
    this.formula,
    this.bullets = const [],
    this.bulletsLocalized,
    this.tip,
    this.tipLocalized,
  });

  String localizedTitle(String lang) =>
      BtxLocalization.resolve(titleLocalized, title, lang);

  List<String> localizedBullets(String lang) {
    if (bulletsLocalized != null && bulletsLocalized!.isNotEmpty) {
      return bulletsLocalized!
          .map((m) => BtxLocalization.resolve(m, m['en'] ?? '', lang))
          .where((s) => s.trim().isNotEmpty)
          .toList();
    }
    return bullets;
  }

  String? localizedTip(String lang) {
    if (tip == null && tipLocalized == null) return null;
    final resolved = BtxLocalization.resolve(tipLocalized, tip ?? '', lang);
    return resolved.trim().isEmpty ? null : resolved;
  }

  Map<String, dynamic> toJson() => {
        'title': title,
        if (titleLocalized != null) 'titleLocalized': titleLocalized,
        'badge': badge,
        if (formula != null && formula!.isNotEmpty) 'formula': formula,
        if (bullets.isNotEmpty) 'bullets': bullets,
        if (bulletsLocalized != null && bulletsLocalized!.isNotEmpty)
          'bulletsLocalized': bulletsLocalized,
        if (tip != null && tip!.isNotEmpty) 'tip': tip,
        if (tipLocalized != null) 'tipLocalized': tipLocalized,
      };

  factory PreQuizPrimerCard.fromJson(Map<String, dynamic> json) {
    final rawBullets = json['bullets'] as List<dynamic>? ??
        json['points'] as List<dynamic>? ??
        const [];
    final parsedBullets = <String>[];
    final parsedBulletsLoc = <Map<String, String>>[];
    void addBulletEntry(dynamic item) {
      if (item is List) {
        for (final sub in item) {
          addBulletEntry(sub);
        }
        return;
      }
      if (item is Map) {
        final loc = BtxLocalization.parseLocalizedMap(item);
        final resolved = BtxLocalization.resolveDynamic(item).trim();
        if (resolved.isNotEmpty) {
          parsedBullets.add(resolved);
          if (loc != null && loc.isNotEmpty) {
            parsedBulletsLoc.add(loc);
          } else {
            parsedBulletsLoc.add({'en': resolved});
          }
        }
      } else if (item != null) {
        final s = item.toString().trim();
        if (s.isNotEmpty) {
          parsedBullets.add(s);
          parsedBulletsLoc.add({'en': s});
        }
      }
    }
    for (final item in rawBullets) {
      addBulletEntry(item);
    }
    final explicitLoc = json['bulletsLocalized'] as List<dynamic>?;
    if (explicitLoc != null && parsedBulletsLoc.isEmpty) {
      for (final item in explicitLoc) {
        final loc = BtxLocalization.parseLocalizedMap(item);
        if (loc != null) parsedBulletsLoc.add(loc);
      }
    }
    final resolvedFormula = BtxLocalization.resolveDynamic(json['formula']).trim();
    return PreQuizPrimerCard(
      title: BtxLocalization.resolveDynamic(json['title']),
      titleLocalized:
          BtxLocalization.parseLocalizedMap(json['titleLocalized'] ?? json['title']),
      badge: BtxLocalization.resolveDynamic(json['badge']).trim().isNotEmpty
          ? BtxLocalization.resolveDynamic(json['badge']).trim()
          : 'Quick Primer',
      formula: resolvedFormula.isEmpty ? null : resolvedFormula,
      bullets: parsedBullets,
      bulletsLocalized: parsedBulletsLoc.isEmpty ? null : parsedBulletsLoc,
      tip: BtxLocalization.resolveDynamic(json['tip']).isNotEmpty
          ? BtxLocalization.resolveDynamic(json['tip'])
          : null,
      tipLocalized:
          BtxLocalization.parseLocalizedMap(json['tipLocalized'] ?? json['tip']),
    );
  }
}

class LearnQuizAssessment {
  final String id;
  final String title;
  final String description;
  final LearnAssessmentKind kind;
  final List<QuizQuestion> questions;
  final GamificationConfig config;
  final Map<String, String>? titleLocalized;
  final Map<String, String>? descriptionLocalized;
  /// Dedicated short paginated primer cards shown right before starting this quiz.
  final List<PreQuizPrimerCard> preQuizCards;
  /// Visibility set by lecturer: `'public'` (everyone) or `'targeted'` (specific students only).
  final String visibility;
  /// When `visibility == 'targeted'`, only students whose ID or email is in this list see it.
  final List<String> targetStudentIds;
  /// Optional subtopic tag when lecturer created this as targeted remedial practice.
  final String? targetSubtopic;
  /// Progressive Five-Round Quiz System metadata (1..5; null for legacy single-quiz packages).
  final int? roundNumber;
  final String? roundPurpose; // foundation | conceptual | application | analysis | mastery
  final int? passingThreshold;
  final List<String> learningObjectives;

  const LearnQuizAssessment({
    required this.id,
    required this.title,
    this.description = '',
    this.kind = LearnAssessmentKind.interactiveQuiz,
    required this.questions,
    this.config = const GamificationConfig(),
    this.titleLocalized,
    this.descriptionLocalized,
    this.preQuizCards = const [],
    this.visibility = 'public',
    this.targetStudentIds = const [],
    this.targetSubtopic,
    this.roundNumber,
    this.roundPurpose,
    this.passingThreshold,
    this.learningObjectives = const [],
  });

  /// Canonical passing percentage used uniformly by UI and Five-Round engine.
  /// Primary source is `config.passingPercentage` (default 70); legacy root
  /// `passingThreshold` is honored as a backward-compatible fallback.
  int get effectivePassingPercentage =>
      passingThreshold ?? config.passingPercentage;

  bool isVisibleToStudent(String? studentId, {String? email}) {
    if (visibility != 'targeted' || targetStudentIds.isEmpty) return true;
    final normId = studentId?.trim().toLowerCase() ?? '';
    final normEmail = email?.trim().toLowerCase() ?? '';
    return targetStudentIds.any((t) {
      final nt = t.trim().toLowerCase();
      return (normId.isNotEmpty && nt == normId) ||
          (normEmail.isNotEmpty && nt == normEmail);
    });
  }

  String localizedTitle(String lang) =>
      BtxLocalization.resolve(titleLocalized, title, lang);

  String localizedDescription(String lang) =>
      BtxLocalization.resolve(descriptionLocalized, description, lang);

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'description': description,
        'kind': kind.name,
        'questions': questions.map((q) => q.toJson()).toList(),
        'config': config.toJson(),
        if (titleLocalized != null) 'titleLocalized': titleLocalized,
        if (descriptionLocalized != null)
          'descriptionLocalized': descriptionLocalized,
        if (preQuizCards.isNotEmpty)
          'preQuizCards': preQuizCards.map((c) => c.toJson()).toList(),
        if (visibility != 'public') 'visibility': visibility,
        if (targetStudentIds.isNotEmpty) 'targetStudentIds': targetStudentIds,
        if (targetSubtopic != null && targetSubtopic!.isNotEmpty)
          'targetSubtopic': targetSubtopic,
        if (roundNumber != null) 'roundNumber': roundNumber,
        if (roundPurpose != null && roundPurpose!.isNotEmpty)
          'roundPurpose': roundPurpose,
        if (passingThreshold != null) 'passingThreshold': passingThreshold,
        if (learningObjectives.isNotEmpty)
          'learningObjectives': learningObjectives,
      };

  factory LearnQuizAssessment.fromJson(Map<String, dynamic> json) {
    final kStr = json['kind']?.toString() ?? 'interactiveQuiz';
    final kind = LearnAssessmentKind.values.firstWhere(
      (e) => e.name == kStr,
      orElse: () => LearnAssessmentKind.interactiveQuiz,
    );
    final rawConfig = json['config'] is Map<String, dynamic>
        ? json['config'] as Map<String, dynamic>
        : null;
    final legacyThreshold = (json['passingThreshold'] as num?)?.toInt();
    final hasExplicitConfigPass =
        rawConfig != null && rawConfig['passingPercentage'] is num;
    final baseCfg = rawConfig != null
        ? GamificationConfig.fromJson(rawConfig)
        : const GamificationConfig();
    final effectivePass = hasExplicitConfigPass
        ? baseCfg.passingPercentage
        : (legacyThreshold ?? baseCfg.passingPercentage);
    final syncedConfig = baseCfg.copyWith(passingPercentage: effectivePass);

    return LearnQuizAssessment(
      id: json['id']?.toString() ?? 'quiz_1',
      title: BtxLocalization.resolveDynamic(json['title']).isNotEmpty
          ? BtxLocalization.resolveDynamic(json['title'])
          : 'Interactive Quiz',
      description: BtxLocalization.resolveDynamic(json['description']),
      kind: kind,
      questions: (json['questions'] as List<dynamic>? ?? const [])
          .map((e) => QuizQuestion.fromJson(e as Map<String, dynamic>))
          .toList(),
      config: syncedConfig,
      titleLocalized: BtxLocalization.parseLocalizedMap(
          json['titleLocalized'] ?? json['title']),
      descriptionLocalized: BtxLocalization.parseLocalizedMap(
          json['descriptionLocalized'] ?? json['description']),
      preQuizCards: ((json['preQuizCards'] ?? json['quickPrimer']) as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(PreQuizPrimerCard.fromJson)
          .toList(),
      visibility: json['visibility']?.toString() ?? 'public',
      targetStudentIds: (json['targetStudentIds'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      targetSubtopic: json['targetSubtopic']?.toString(),
      roundNumber: (json['roundNumber'] as num?)?.toInt(),
      roundPurpose: json['roundPurpose']?.toString(),
      passingThreshold: effectivePass,
      learningObjectives: (json['learningObjectives'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
    );
  }
}

class LearnChapter {
  final String id;
  final int number;
  final String title;
  final String description;
  final String? academicYear; // e.g. 'Year 1'
  final String? semester; // e.g. 'Semester 1'
  final String estimatedDuration;
  final List<StudyNoteBlock> noteBlocks;
  final List<LearnVideoLesson> videoLessons;
  final List<LearnAudioLesson> audioLessons;
  final List<LearnQuizAssessment> assessments;
  final List<LearnResourceItem> additionalResources;
  final List<StudyNoteBlock> cheatsheet;
  final List<String> subtopics;
  final List<Map<String, String>>? subtopicsLocalized;
  final Map<String, String>? titleLocalized;
  final Map<String, String>? descriptionLocalized;

  const LearnChapter({
    required this.id,
    required this.number,
    required this.title,
    this.description = '',
    this.academicYear,
    this.semester,
    this.estimatedDuration = '45 min',
    this.noteBlocks = const [],
    this.videoLessons = const [],
    this.audioLessons = const [],
    this.assessments = const [],
    this.additionalResources = const [],
    this.cheatsheet = const [],
    this.subtopics = const [],
    this.subtopicsLocalized,
    this.titleLocalized,
    this.descriptionLocalized,
  });

  String localizedTitle(String lang) =>
      BtxLocalization.resolve(titleLocalized, title, lang);

  String localizedDescription(String lang) =>
      BtxLocalization.resolve(descriptionLocalized, description, lang);

  List<String> localizedSubtopics(String lang) {
    if (subtopics.isNotEmpty) {
      return [
        for (int i = 0; i < subtopics.length; i++)
          if (subtopicsLocalized != null && i < subtopicsLocalized!.length)
            BtxLocalization.resolve(subtopicsLocalized![i], subtopics[i], lang)
          else
            subtopics[i],
      ];
    }
    final extracted = <String>[];
    for (final b in noteBlocks) {
      if (b.type == StudyNoteBlockType.heading ||
          b.type == StudyNoteBlockType.subheading ||
          b.type == StudyNoteBlockType.definition ||
          b.type == StudyNoteBlockType.equation) {
        final t = b.localizedTitle(lang).trim();
        if (t.isNotEmpty && !extracted.contains(t)) {
          extracted.add(t);
        }
      }
    }
    return extracted;
  }

  /// Returns explicit cheatsheet blocks if authored, or auto-extracts key
  /// formulas, definitions, takeaways, and summary points from notes & quizzes.
  List<StudyNoteBlock> get effectiveCheatsheet {
    if (cheatsheet.isNotEmpty) return cheatsheet;
    final derived = <StudyNoteBlock>[];
    for (final b in noteBlocks) {
      if (b.type == StudyNoteBlockType.equation ||
          b.type == StudyNoteBlockType.definition ||
          b.type == StudyNoteBlockType.keyTakeaways ||
          b.type == StudyNoteBlockType.summary ||
          b.type == StudyNoteBlockType.calloutHighlight) {
        derived.add(b);
      }
    }
    if (derived.isEmpty) {
      for (final b in noteBlocks.take(4)) {
        derived.add(b);
      }
    }
    return derived;
  }

  List<LearnQuizAssessment> get interactiveQuizzes => assessments
      .where((a) => a.kind == LearnAssessmentKind.interactiveQuiz)
      .toList();

  List<LearnQuizAssessment> get practiceExercises => assessments
      .where((a) => a.kind == LearnAssessmentKind.practiceExercise)
      .toList();

  List<LearnQuizAssessment> get chapterTests => assessments
      .where((a) => a.kind == LearnAssessmentKind.chapterTest)
      .toList();

  LearnChapter copyWith({
    String? id,
    int? number,
    String? title,
    String? description,
    String? academicYear,
    String? semester,
    String? estimatedDuration,
    List<StudyNoteBlock>? noteBlocks,
    List<LearnVideoLesson>? videoLessons,
    List<LearnAudioLesson>? audioLessons,
    List<LearnQuizAssessment>? assessments,
    List<LearnResourceItem>? additionalResources,
    List<StudyNoteBlock>? cheatsheet,
    List<String>? subtopics,
    List<Map<String, String>>? subtopicsLocalized,
    Map<String, String>? titleLocalized,
    Map<String, String>? descriptionLocalized,
  }) {
    return LearnChapter(
      id: id ?? this.id,
      number: number ?? this.number,
      title: title ?? this.title,
      description: description ?? this.description,
      academicYear: academicYear ?? this.academicYear,
      semester: semester ?? this.semester,
      estimatedDuration: estimatedDuration ?? this.estimatedDuration,
      noteBlocks: noteBlocks ?? this.noteBlocks,
      videoLessons: videoLessons ?? this.videoLessons,
      audioLessons: audioLessons ?? this.audioLessons,
      assessments: assessments ?? this.assessments,
      additionalResources: additionalResources ?? this.additionalResources,
      cheatsheet: cheatsheet ?? this.cheatsheet,
      subtopics: subtopics ?? this.subtopics,
      subtopicsLocalized: subtopicsLocalized ?? this.subtopicsLocalized,
      titleLocalized: titleLocalized ?? this.titleLocalized,
      descriptionLocalized: descriptionLocalized ?? this.descriptionLocalized,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'number': number,
        'title': title,
        'description': description,
        'academicYear': academicYear,
        'semester': semester,
        'estimatedDuration': estimatedDuration,
        'noteBlocks': noteBlocks.map((b) => b.toJson()).toList(),
        'videoLessons': videoLessons.map((v) => v.toJson()).toList(),
        if (audioLessons.isNotEmpty)
          'audioLessons': audioLessons.map((a) => a.toJson()).toList(),
        'assessments': assessments.map((a) => a.toJson()).toList(),
        'additionalResources':
            additionalResources.map((r) => r.toJson()).toList(),
        if (cheatsheet.isNotEmpty)
          'cheatsheet': cheatsheet.map((b) => b.toJson()).toList(),
        if (subtopics.isNotEmpty) 'subtopics': subtopics,
        if (subtopicsLocalized != null)
          'subtopicsLocalized': subtopicsLocalized,
        if (titleLocalized != null) 'titleLocalized': titleLocalized,
        if (descriptionLocalized != null)
          'descriptionLocalized': descriptionLocalized,
      };

  static int inferChapterNumber(Map<String, dynamic> json, {int fallback = 1}) {
    int? parseNumField(dynamic v) {
      if (v == null) return null;
      if (v is num) {
        final n = v.toInt();
        return n > 0 ? n : null;
      }
      final s = v.toString().trim();
      final direct = int.tryParse(s);
      if (direct != null && direct > 0) return direct;
      final m = RegExp(
        r'(?:chapter|bab|ch|unit|topic|topik|module|modul)\s*0*(\d{1,2})\b',
        caseSensitive: false,
      ).firstMatch(s);
      if (m != null) return int.tryParse(m.group(1)!);
      return null;
    }

    final explicitNum = parseNumField(json['chapterNumber']) ??
        parseNumField(json['number']) ??
        parseNumField(json['chapter']) ??
        parseNumField(json['order']);

    // Check title, chapterId, subtopic numbering, and description clues
    int? clueNum;
    final titleText =
        '${BtxLocalization.resolveDynamic(json['title'], 'en')} ${BtxLocalization.resolveDynamic(json['title'], 'ms')}';
    final titleMatch = RegExp(
      r'\b(?:chapter|bab|ch|unit|topic|topik|module|modul)\s*0*(\d{1,2})\b',
      caseSensitive: false,
    ).firstMatch(titleText);
    if (titleMatch != null) {
      clueNum = int.tryParse(titleMatch.group(1)!);
    }
    if (clueNum == null) {
      final rawId = (json['chapterId'] ?? json['id'] ?? '').toString().trim();
      final idMatch = RegExp(
        r'(?:^|[_-])(?:ch|chapter|bab|unit|mod)_?0*(\d{1,2})(?:$|[_-])',
        caseSensitive: false,
      ).firstMatch(rawId);
      if (idMatch != null) {
        final parsed = int.tryParse(idMatch.group(1)!);
        if (parsed != null && parsed > 1) clueNum = parsed;
      }
    }
    if (clueNum == null && json['subtopics'] is List) {
      for (final st in (json['subtopics'] as List)) {
        final txt = BtxLocalization.resolveDynamic(st).trim();
        final subMatch = RegExp(r'^0*(\d{1,2})\.\d+\b').firstMatch(txt);
        if (subMatch != null) {
          final parsed = int.tryParse(subMatch.group(1)!);
          if (parsed != null && parsed > 0) {
            clueNum = parsed;
            break;
          }
        }
      }
    }
    if (clueNum == null) {
      final blocks = (json['noteBlocks'] ?? json['sections']) as List<dynamic>?;
      if (blocks != null) {
        for (final b in blocks.whereType<Map>()) {
          final tag = (b['stepTag'] ?? b['step'] ?? '').toString().trim();
          final tagMatch = RegExp(r'^0*(\d{1,2})\.\d+\b').firstMatch(tag);
          if (tagMatch != null) {
            final parsed = int.tryParse(tagMatch.group(1)!);
            if (parsed != null && parsed > 0) {
              clueNum = parsed;
              break;
            }
          }
        }
      }
    }
    if (clueNum == null) {
      final descText =
          '${BtxLocalization.resolveDynamic(json['description'], 'en')} ${BtxLocalization.resolveDynamic(json['description'], 'ms')}';
      final descMatch = RegExp(
        r'\b(?:chapter|bab)\s*0*(\d{1,2})\b',
        caseSensitive: false,
      ).firstMatch(descText);
      if (descMatch != null) {
        clueNum = int.tryParse(descMatch.group(1)!);
      }
    }

    if (explicitNum != null) {
      // Override accidental default 1 when strong chapter clues say Chapter N (N > 1)
      if (explicitNum == 1 && clueNum != null && clueNum > 1) {
        return clueNum;
      }
      return explicitNum;
    }
    return clueNum ?? fallback;
  }

  factory LearnChapter.fromJson(Map<String, dynamic> json) {
    final detectedNumber = inferChapterNumber(json, fallback: 1);
    final rawId =
        (json['id'] ?? json['chapterId'] ?? json['lessonId'])?.toString().trim() ??
            '';
    return LearnChapter(
      id: rawId.isNotEmpty ? rawId : 'ch_$detectedNumber',
      number: detectedNumber,
      title: BtxLocalization.resolveDynamic(json['title']).isNotEmpty
          ? BtxLocalization.resolveDynamic(json['title'])
          : 'Chapter $detectedNumber',
      description: BtxLocalization.resolveDynamic(json['description']),
      academicYear: json['academicYear']?.toString(),
      semester: json['semester']?.toString(),
      estimatedDuration: json['estimatedDuration']?.toString() ?? '45 min',
      noteBlocks:
          ((json['noteBlocks'] ?? json['sections']) as List<dynamic>? ?? const [])
              .whereType<Map>()
              .map((e) => StudyNoteBlock.fromJson(Map<String, dynamic>.from(e)))
              .toList(),
      videoLessons:
          ((json['videoLessons'] ?? json['videos']) as List<dynamic>? ?? const [])
              .whereType<Map>()
              .map((e) => LearnVideoLesson.fromJson(Map<String, dynamic>.from(e)))
              .toList(),
      audioLessons:
          ((json['audioLessons'] ?? json['audios']) as List<dynamic>? ?? const [])
              .whereType<Map>()
              .map((e) => LearnAudioLesson.fromJson(Map<String, dynamic>.from(e)))
              .toList(),
      assessments:
          ((json['assessments'] ?? json['quizzes']) as List<dynamic>? ?? const [])
              .whereType<Map>()
              .map((e) => LearnQuizAssessment.fromJson(Map<String, dynamic>.from(e)))
              .toList(),
      additionalResources:
          (json['additionalResources'] as List<dynamic>? ?? const [])
              .whereType<Map>()
              .map((e) => LearnResourceItem.fromJson(Map<String, dynamic>.from(e)))
              .toList(),
      cheatsheet:
          ((json['cheatsheet'] ?? json['cheatNotes']) as List<dynamic>? ??
                  const [])
              .whereType<Map>()
              .map((e) =>
                  StudyNoteBlock.fromJson(Map<String, dynamic>.from(e)))
              .toList(),
      subtopics: ((json['subtopics'] ?? json['topics']) as List<dynamic>? ??
              const [])
          .map((e) => BtxLocalization.resolveDynamic(e))
          .where((s) => s.isNotEmpty)
          .toList(),
      subtopicsLocalized: () {
        final raw = json['subtopicsLocalized'] ?? json['subtopics'] ?? json['topics'];
        if (raw is! List) return null;
        final locs = <Map<String, String>>[];
        bool any = false;
        for (final item in raw) {
          final m = BtxLocalization.parseLocalizedMap(item);
          if (m != null) any = true;
          locs.add(m ?? {'en': BtxLocalization.resolveDynamic(item)});
        }
        return any ? locs : null;
      }(),
      titleLocalized: BtxLocalization.parseLocalizedMap(
          json['titleLocalized'] ?? json['title']),
      descriptionLocalized: BtxLocalization.parseLocalizedMap(
          json['descriptionLocalized'] ?? json['description']),
    );
  }
}

/// Primary Subject / Course model (backward-compatible with `LearningTopic`).
class LearningTopic {
  final String id;
  final String title;
  final String category;
  final String summary;
  final String videoUrl;
  final String videoDuration;
  final List<String> keyNotes;
  final List<QuizQuestion> questions;
  final String? author;
  final String? packageId;

  // Extended Subject & Course fields (Sections 5, 9, 10)
  final String courseCode;
  final String? academicYear; // e.g., 'Year 1', 'Year 2', or null if optional
  final String? semester; // e.g., 'Semester 1', 'Semester 2', or null
  final String difficultyLevel; // 'Beginner', 'Intermediate', 'Advanced'
  final String estimatedDuration;
  final List<String> learningObjectives;
  final List<LearnChapter> chapters;
  final LearnQuizAssessment? finalAssessment;
  final GamificationConfig gamification;
  final LearnCourseVisibility visibility;
  final DateTime? deletedAt;
  final Map<String, String>? titleLocalized;
  final Map<String, String>? summaryLocalized;
  final List<LearnResourceItem> sourceMaterials;

  const LearningTopic({
    required this.id,
    required this.title,
    required this.category,
    required this.summary,
    required this.videoUrl,
    required this.videoDuration,
    required this.keyNotes,
    required this.questions,
    this.author,
    this.packageId,
    this.courseCode = 'BTX-101',
    this.academicYear,
    this.semester,
    this.difficultyLevel = 'Intermediate',
    this.estimatedDuration = '6 Hours',
    this.learningObjectives = const [],
    this.chapters = const [],
    this.finalAssessment,
    this.gamification = const GamificationConfig(),
    this.visibility = LearnCourseVisibility.active,
    this.deletedAt,
    this.titleLocalized,
    this.summaryLocalized,
    this.sourceMaterials = const [],
  });

  String localizedTitle(String lang) =>
      BtxLocalization.resolve(titleLocalized, title, lang);

  String localizedSummary(String lang) =>
      BtxLocalization.resolve(summaryLocalized, summary, lang);

  /// Returns structured chapters, or synthesizes a rich chapter structure
  /// from flat `keyNotes`, `videoUrl`, and `questions` if `chapters` is empty.
  List<LearnChapter> get effectiveChapters {
    if (chapters.isNotEmpty) return chapters;
    return [
      LearnChapter(
        id: '${id}_ch_1',
        number: 1,
        title: 'Chapter 1: Core Concepts of $title',
        description: summary,
        academicYear: academicYear,
        semester: semester,
        estimatedDuration: '45 min',
        noteBlocks: [
          StudyNoteBlock(
            id: '${id}_nb_h1',
            type: StudyNoteBlockType.heading,
            title: title,
            content: summary,
          ),
          StudyNoteBlock(
            id: '${id}_nb_bullets',
            type: StudyNoteBlockType.bulletList,
            title: 'Core Principles & Study Notes',
            items: keyNotes,
          ),
          StudyNoteBlock(
            id: '${id}_nb_summary',
            type: StudyNoteBlockType.summary,
            title: 'Chapter Summary',
            content:
                'Review the core concepts above before attempting the interactive quiz and video lecture.',
          ),
        ],
        videoLessons: [
          if (videoUrl.trim().isNotEmpty)
            LearnVideoLesson(
              id: '${id}_vid_1',
              title: '$title — Video Lecture',
              description: summary,
              videoUrl: videoUrl,
              durationLabel: videoDuration,
              markers: const [
                VideoChapterMarker(
                    title: 'Introduction & Overview', timestampSeconds: 0),
                VideoChapterMarker(
                    title: 'Core Architecture & Principles',
                    timestampSeconds: 30),
                VideoChapterMarker(
                    title: 'Worked Examples & Summary', timestampSeconds: 90),
              ],
              subtitles: [
                VideoSubtitleLine(
                  startSeconds: 0,
                  endSeconds: 15,
                  text: 'Welcome to $title in CloudeX Learn.',
                ),
                VideoSubtitleLine(
                  startSeconds: 15,
                  endSeconds: 45,
                  text: summary,
                ),
              ],
            ),
        ],
        assessments: [
          LearnQuizAssessment(
            id: '${id}_quiz_1',
            title: '$title — Interactive Quiz',
            description: 'Test your mastery of $title.',
            kind: LearnAssessmentKind.interactiveQuiz,
            questions: questions,
            config: gamification,
          ),
        ],
        additionalResources: [
          LearnResourceItem(
            id: '${id}_res_1',
            title: '$title — Quick Reference Guide',
            type: 'Reference Sheet',
            description: 'Key definitions, formulas, and architecture notes.',
            urlOrContent: keyNotes.join('\n\n'),
          ),
        ],
      ),
    ];
  }

  LearningTopic copyWithMeta({
    String? id,
    String? title,
    String? category,
    String? summary,
    String? videoUrl,
    String? videoDuration,
    List<String>? keyNotes,
    List<QuizQuestion>? questions,
    String? author,
    String? packageId,
    String? courseCode,
    String? academicYear,
    String? semester,
    String? difficultyLevel,
    String? estimatedDuration,
    List<String>? learningObjectives,
    List<LearnChapter>? chapters,
    LearnQuizAssessment? finalAssessment,
    GamificationConfig? gamification,
    LearnCourseVisibility? visibility,
    DateTime? deletedAt,
    bool clearDeletedAt = false,
    Map<String, String>? titleLocalized,
    Map<String, String>? summaryLocalized,
    List<LearnResourceItem>? sourceMaterials,
  }) {
    return LearningTopic(
      id: id ?? this.id,
      title: title ?? this.title,
      category: category ?? this.category,
      summary: summary ?? this.summary,
      videoUrl: videoUrl ?? this.videoUrl,
      videoDuration: videoDuration ?? this.videoDuration,
      keyNotes: keyNotes ?? this.keyNotes,
      questions: questions ?? this.questions,
      author: author ?? this.author,
      packageId: packageId ?? this.packageId,
      courseCode: courseCode ?? this.courseCode,
      academicYear: academicYear ?? this.academicYear,
      semester: semester ?? this.semester,
      difficultyLevel: difficultyLevel ?? this.difficultyLevel,
      estimatedDuration: estimatedDuration ?? this.estimatedDuration,
      learningObjectives: learningObjectives ?? this.learningObjectives,
      chapters: chapters ?? this.chapters,
      finalAssessment: finalAssessment ?? this.finalAssessment,
      gamification: gamification ?? this.gamification,
      visibility: visibility ?? this.visibility,
      deletedAt: clearDeletedAt ? null : (deletedAt ?? this.deletedAt),
      titleLocalized: titleLocalized ?? this.titleLocalized,
      summaryLocalized: summaryLocalized ?? this.summaryLocalized,
      sourceMaterials: sourceMaterials ?? this.sourceMaterials,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'category': category,
        'summary': summary,
        'videoUrl': videoUrl,
        'videoDuration': videoDuration,
        'keyNotes': keyNotes,
        'questions': questions.map((q) => q.toJson()).toList(),
        'author': author,
        'packageId': packageId,
        'courseCode': courseCode,
        'academicYear': academicYear,
        'semester': semester,
        'difficultyLevel': difficultyLevel,
        'estimatedDuration': estimatedDuration,
        'learningObjectives': learningObjectives,
        'chapters': chapters.map((c) => c.toJson()).toList(),
        'finalAssessment': finalAssessment?.toJson(),
        'gamification': gamification.toJson(),
        'visibility': visibility.name,
        'deletedAt': deletedAt?.toIso8601String(),
        if (titleLocalized != null) 'titleLocalized': titleLocalized,
        if (summaryLocalized != null) 'summaryLocalized': summaryLocalized,
        if (sourceMaterials.isNotEmpty)
          'sourceMaterials': sourceMaterials.map((m) => m.toJson()).toList(),
      };

  factory LearningTopic.fromJson(Map<String, dynamic> json) {
    final visStr = json['visibility']?.toString() ?? 'active';
    final vis = LearnCourseVisibility.values.firstWhere(
      (v) => v.name == visStr,
      orElse: () => LearnCourseVisibility.active,
    );
    return LearningTopic(
      id: json['id']?.toString() ?? 'topic_custom',
      title: BtxLocalization.resolveDynamic(json['title']).isNotEmpty
          ? BtxLocalization.resolveDynamic(json['title'])
          : 'Untitled Course',
      category: json['category']?.toString() ?? 'General Studies',
      summary: BtxLocalization.resolveDynamic(
          json['summary'] ?? json['description']),
      videoUrl: json['videoUrl']?.toString() ?? '',
      videoDuration: json['videoDuration']?.toString() ?? '',
      keyNotes: (json['keyNotes'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      questions: (json['questions'] is List
              ? json['questions'] as List<dynamic>
              : const <dynamic>[])
          .whereType<Map>()
          .map((e) => QuizQuestion.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      author: json['author']?.toString(),
      packageId: json['packageId']?.toString(),
      courseCode: json['courseCode']?.toString() ?? 'BTX-101',
      academicYear: json['academicYear']?.toString(),
      semester: json['semester']?.toString(),
      difficultyLevel: json['difficultyLevel']?.toString() ?? 'Intermediate',
      estimatedDuration: json['estimatedDuration']?.toString() ?? '6 Hours',
      learningObjectives:
          (json['learningObjectives'] is List
                  ? json['learningObjectives'] as List<dynamic>
                  : const <dynamic>[])
              .map((e) => e.toString())
              .toList(),
      chapters: (json['chapters'] is List
              ? json['chapters'] as List<dynamic>
              : const <dynamic>[])
          .whereType<Map>()
          .map((e) => LearnChapter.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      finalAssessment: json['finalAssessment'] is Map<String, dynamic>
          ? LearnQuizAssessment.fromJson(
              json['finalAssessment'] as Map<String, dynamic>)
          : null,
      gamification: json['gamification'] is Map<String, dynamic>
          ? GamificationConfig.fromJson(
              json['gamification'] as Map<String, dynamic>)
          : const GamificationConfig(),
      visibility: vis,
      deletedAt: json['deletedAt'] != null
          ? DateTime.tryParse(json['deletedAt'].toString())
          : null,
      titleLocalized: BtxLocalization.parseLocalizedMap(
          json['titleLocalized'] ?? json['title']),
      summaryLocalized: BtxLocalization.parseLocalizedMap(
          json['summaryLocalized'] ?? json['summary'] ?? json['description']),
      sourceMaterials: (json['sourceMaterials'] is List
              ? json['sourceMaterials'] as List<dynamic>
              : const <dynamic>[])
          .whereType<Map>()
          .map((e) => LearnResourceItem.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
    );
  }

  /// Complete built-in curriculum covering Engineering, Computer Science,
  /// Mathematics, Cybersecurity, and UI/UX with Academic Year -> Semester -> Chapter hierarchy.
  static List<LearningTopic> get defaultTopics => [
        // 1. ENGINEERING SCIENCE (Full Academic Hierarchy: Year 1 -> Semester 1 & Semester 2)
        LearningTopic(
          id: 'eng_science_101',
          courseCode: 'ENG-101',
          title: 'Engineering Science',
          category: 'Engineering',
          academicYear: 'Year 1',
          semester: 'Semester 1',
          difficultyLevel: 'Beginner',
          estimatedDuration: '14 Hours',
          author: 'Prof. Adrian Sterling, PhD',
          summary:
              'Foundational engineering principles covering SI units, dimensional analysis, material science stress-strain mechanics, statics, kinematics, and energy conservation.',
          videoUrl:
              'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/BigBuckBunny.mp4',
          videoDuration: '09:56',
          learningObjectives: const [
            'Apply SI base and derived units with dimensional homogeneity checks.',
            'Analyze engineering stress, strain, and Young\'s Modulus on structural materials.',
            'Solve static equilibrium and kinematics force problems systematically.',
            'Evaluate thermal energy transfer and first-law thermodynamics in closed systems.',
          ],
          keyNotes: const [
            'All physical engineering quantities derive from seven SI base units: meter (m), kilogram (kg), second (s), ampere (A), kelvin (K), mole (mol), and candela (cd).',
            'Hooke\'s Law states that within the elastic limit, engineering stress (σ = F/A) is directly proportional to strain (ε = ΔL/L₀) via Young\'s Modulus (E = σ/ε).',
            'Newton\'s Second Law (ΣF = m·a) governs translational dynamics, while static equilibrium requires both ΣF = 0 and ΣM = 0.',
            'Conservation of mechanical energy balances kinetic energy (½mv²) and potential energy (mgh) in frictionless systems.',
          ],
          questions: _engineeringScienceQuestions,
          chapters: [
            LearnChapter(
              id: 'eng_sci_y1s1_ch1',
              number: 1,
              title: 'Chapter 1: Introduction to Engineering Science',
              description:
                  'Scientific methodology, engineering design workflow, safety factors, and system modeling.',
              academicYear: 'Year 1',
              semester: 'Semester 1',
              estimatedDuration: '40 min',
              noteBlocks: const [
                StudyNoteBlock(
                  id: 'es_c1_b1',
                  type: StudyNoteBlockType.heading,
                  title: '1.1 The Engineering Method & Modeling',
                  content:
                      'Engineering science bridges pure physical theory and practical system design. Every engineering analysis begins by defining a clear system boundary, stating simplifying assumptions, and applying conservation laws.',
                ),
                StudyNoteBlock(
                  id: 'es_c1_b2',
                  type: StudyNoteBlockType.numberedList,
                  title: 'Six-Step Engineering Problem Solving Protocol',
                  items: [
                    'Define the problem statement and operational constraints.',
                    'Isolate the control volume or free-body diagram (FBD).',
                    'State governing physical laws and constitutive equations.',
                    'Verify dimensional homogeneity across all terms.',
                    'Compute numerical solutions with appropriate significant figures.',
                    'Validate results against safety factors and physical limits.',
                  ],
                ),
                StudyNoteBlock(
                  id: 'es_c1_b3',
                  type: StudyNoteBlockType.definition,
                  title: 'Factor of Safety (FoS)',
                  content:
                      'The ratio of a material\'s ultimate or yield strength to the maximum allowable working stress: FoS = σ_yield / σ_allowable. Structural designs require FoS > 1.5 to account for load uncertainty.',
                ),
                StudyNoteBlock(
                  id: 'es_c1_b4',
                  type: StudyNoteBlockType.equation,
                  title: 'Factor of Safety Formula',
                  content: 'FoS = σ_yield / σ_working   (Dimensionless, FoS ≥ 1.5)',
                ),
                StudyNoteBlock(
                  id: 'es_c1_b5',
                  type: StudyNoteBlockType.keyTakeaways,
                  title: 'Key Takeaways',
                  items: [
                    'Always draw a Free-Body Diagram before writing equilibrium equations.',
                    'Never mix unit systems (e.g., mm and m) inside a single calculation.',
                    'Apply a suitable Factor of Safety for human-critical structures.',
                  ],
                ),
              ],
              videoLessons: const [
                LearnVideoLesson(
                  id: 'es_c1_v1',
                  title: 'Engineering Systems & Free-Body Diagrams',
                  description:
                      'Walkthrough of isolating mechanical systems, identifying support reactions, and applying safety factors.',
                  videoUrl:
                      'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/BigBuckBunny.mp4',
                  durationLabel: '09:56',
                  markers: [
                    VideoChapterMarker(
                        title: 'System Boundaries & Assumptions',
                        timestampSeconds: 0),
                    VideoChapterMarker(
                        title: 'Constructing Free-Body Diagrams',
                        timestampSeconds: 45),
                    VideoChapterMarker(
                        title: 'Calculating Factor of Safety',
                        timestampSeconds: 120),
                  ],
                  subtitles: [
                    VideoSubtitleLine(
                      startSeconds: 0,
                      endSeconds: 20,
                      text:
                          'Welcome to Chapter 1: Introduction to Engineering Science.',
                    ),
                    VideoSubtitleLine(
                      startSeconds: 20,
                      endSeconds: 60,
                      text:
                          'Every analysis starts by isolating the body and identifying all external forces.',
                    ),
                  ],
                ),
              ],
              assessments: [
                LearnQuizAssessment(
                  id: 'es_c1_q1',
                  title: 'Chapter 1 Interactive Quiz: Engineering Foundations',
                  description:
                      'Interactive check on safety factors, methodology, and system analysis.',
                  kind: LearnAssessmentKind.interactiveQuiz,
                  questions: _engineeringScienceQuestions.sublist(0, 4),
                ),
              ],
              additionalResources: const [
                LearnResourceItem(
                  id: 'es_c1_r1',
                  title: 'Engineering Problem-Solving Checklist',
                  type: 'Reference Sheet',
                  description:
                      'Standardized template for Free-Body Diagrams and unit verification.',
                  urlOrContent:
                      '1. Given Data\n2. Required Unknowns\n3. Free-Body Diagram\n4. Governing Equations\n5. Verification & Units',
                ),
              ],
            ),
            LearnChapter(
              id: 'eng_sci_y1s1_ch2',
              number: 2,
              title: 'Chapter 2: Units and Measurements',
              description:
                  'SI base units, derived quantities, metric prefixes, dimensional analysis, and measurement uncertainty.',
              academicYear: 'Year 1',
              semester: 'Semester 1',
              estimatedDuration: '50 min',
              noteBlocks: const [
                StudyNoteBlock(
                  id: 'es_c2_b1',
                  type: StudyNoteBlockType.heading,
                  title: '2.1 International System of Units (SI)',
                  content:
                      'Precision engineering depends on universally standardized units. The SI system defines seven mutually independent base quantities from which all mechanical, electrical, and thermal units are derived.',
                ),
                StudyNoteBlock(
                  id: 'es_c2_b2',
                  type: StudyNoteBlockType.table,
                  title: 'SI Base & Derived Engineering Units',
                  tableRows: [
                    ['Quantity', 'Symbol', 'SI Unit', 'Base Equivalent'],
                    ['Force', 'F', 'Newton (N)', 'kg · m / s²'],
                    ['Pressure / Stress', 'P, σ', 'Pascal (Pa)', 'N / m² = kg / (m · s²)'],
                    ['Energy / Work', 'E, W', 'Joule (J)', 'N · m = kg · m² / s²'],
                    ['Power', 'P', 'Watt (W)', 'J / s = kg · m² / s³'],
                  ],
                ),
                StudyNoteBlock(
                  id: 'es_c2_b3',
                  type: StudyNoteBlockType.calloutHighlight,
                  title: 'Dimensional Homogeneity Rule',
                  content:
                      'Any physically valid equation must have identical dimensions on both sides of the equality sign. Adding force (N) to energy (J) is dimensionally invalid.',
                ),
              ],
              videoLessons: const [
                LearnVideoLesson(
                  id: 'es_c2_v1',
                  title: 'Dimensional Analysis & SI Prefixes',
                  description:
                      'Master GPa, MPa, kN, and dimensional consistency checks in engineering formulas.',
                  videoUrl:
                      'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ElephantsDream.mp4',
                  durationLabel: '10:53',
                  markers: [
                    VideoChapterMarker(
                        title: 'Seven SI Base Quantities', timestampSeconds: 0),
                    VideoChapterMarker(
                        title: 'Converting MPa and GPa', timestampSeconds: 60),
                  ],
                ),
              ],
              assessments: [
                LearnQuizAssessment(
                  id: 'es_c2_q1',
                  title: 'Chapter 2 Practice Exercise: Units & Dimensions',
                  description:
                      'Practice converting SI prefixes and matching derived physical quantities.',
                  kind: LearnAssessmentKind.practiceExercise,
                  questions: _engineeringScienceQuestions.sublist(4, 8),
                ),
              ],
            ),
            LearnChapter(
              id: 'eng_sci_y1s1_ch3',
              number: 3,
              title: 'Chapter 3: Material Science',
              description:
                  'Stress-strain curves, elastic vs plastic deformation, Young\'s modulus, yield strength, and ductile vs brittle fracture.',
              academicYear: 'Year 1',
              semester: 'Semester 1',
              estimatedDuration: '60 min',
              noteBlocks: const [
                StudyNoteBlock(
                  id: 'es_c3_b1',
                  type: StudyNoteBlockType.heading,
                  title: '3.1 Mechanical Behavior of Materials',
                  content:
                      'When an axial load F is applied to a specimen of original cross-sectional area A₀ and gauge length L₀, internal cohesive forces resist deformation. Engineers normalize force and elongation into stress and strain so material properties are independent of geometry.',
                ),
                StudyNoteBlock(
                  id: 'es_c3_b2',
                  type: StudyNoteBlockType.diagram,
                  title: 'Engineering Stress-Strain Curve Diagram',
                  diagramType: 'stress_strain',
                  caption:
                      'Figure 3.1: Typical tensile stress-strain curve showing the Linear Elastic Region, Yield Point, Strain Hardening, Ultimate Tensile Strength (UTS), and Necking region.',
                ),
                StudyNoteBlock(
                  id: 'es_c3_b3',
                  type: StudyNoteBlockType.equation,
                  title: 'Normal Stress, Normal Strain & Hooke\'s Law',
                  content: 'σ = F / A₀   |   ε = ΔL / L₀   |   E = σ / ε',
                ),
                StudyNoteBlock(
                  id: 'es_c3_b4',
                  type: StudyNoteBlockType.summary,
                  title: 'Summary of Material Regimes',
                  content:
                      'Below the proportional limit, deformation is reversible and governed by Young\'s Modulus E. Beyond the yield strength σ_y, permanent plastic dislocation slip occurs until ultimate tensile strength (UTS) and fracture.',
                ),
              ],
              videoLessons: const [
                LearnVideoLesson(
                  id: 'es_c3_v1',
                  title: 'Tensile Testing & Stress-Strain Curves',
                  description:
                      'Visualizing elastic deformation, yield point, ultimate strength, and necking.',
                  videoUrl:
                      'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerBlazes.mp4',
                  durationLabel: '00:15',
                ),
              ],
              assessments: [
                LearnQuizAssessment(
                  id: 'es_c3_q1',
                  title: 'Chapter 3 Test: Material Science & Stress-Strain',
                  description:
                      'Diagram-based and mathematical questions on Young\'s Modulus and tensile curves.',
                  kind: LearnAssessmentKind.chapterTest,
                  questions: _engineeringScienceQuestions.sublist(8, 12),
                ),
              ],
            ),
            LearnChapter(
              id: 'eng_sci_y1s1_ch4',
              number: 4,
              title: 'Chapter 4: Mechanics',
              description:
                  'Statics, vector force resolution, moments, Newton\'s laws of motion, work, power, and mechanical energy.',
              academicYear: 'Year 1',
              semester: 'Semester 1',
              estimatedDuration: '55 min',
              noteBlocks: const [
                StudyNoteBlock(
                  id: 'es_c4_b1',
                  type: StudyNoteBlockType.heading,
                  title: '4.1 Statics & Rigid Body Equilibrium',
                  content:
                      'A rigid body is in static equilibrium when the vector sum of all external forces and the sum of all moments about any reference point both equal zero.',
                ),
                StudyNoteBlock(
                  id: 'es_c4_b2',
                  type: StudyNoteBlockType.equation,
                  title: '2D Static Equilibrium Conditions',
                  content: 'ΣF_x = 0   ,   ΣF_y = 0   ,   ΣM_O = 0',
                ),
              ],
              assessments: [
                LearnQuizAssessment(
                  id: 'es_c4_q1',
                  title: 'Chapter 4 Interactive Quiz: Statics & Dynamics',
                  description: 'Force equilibrium and energy conservation problems.',
                  kind: LearnAssessmentKind.interactiveQuiz,
                  questions: _engineeringScienceQuestions.sublist(0, 6),
                ),
              ],
            ),
            LearnChapter(
              id: 'eng_sci_y1s2_ch1',
              number: 5,
              title: 'Chapter 1 (Sem 2): Applied Thermodynamics',
              description:
                  'Zeroth and First Laws of Thermodynamics, specific heat capacity, and closed-system energy balances.',
              academicYear: 'Year 1',
              semester: 'Semester 2',
              estimatedDuration: '50 min',
              noteBlocks: const [
                StudyNoteBlock(
                  id: 'es_s2c1_b1',
                  type: StudyNoteBlockType.heading,
                  title: 'First Law of Thermodynamics',
                  content:
                      'Energy cannot be created or destroyed; the change in internal energy ΔU of a closed system equals heat added Q minus work done by the system W.',
                ),
                StudyNoteBlock(
                  id: 'es_s2c1_b2',
                  type: StudyNoteBlockType.equation,
                  title: 'Closed System Energy Balance',
                  content: 'ΔU = Q - W   |   Q = m · c · ΔT',
                ),
              ],
              assessments: [
                LearnQuizAssessment(
                  id: 'es_s2c1_q1',
                  title: 'Thermodynamics Interactive Quiz',
                  kind: LearnAssessmentKind.interactiveQuiz,
                  questions: _engineeringScienceQuestions.sublist(4, 9),
                ),
              ],
            ),
            LearnChapter(
              id: 'eng_sci_y1s2_ch2',
              number: 6,
              title: 'Chapter 2 (Sem 2): Fluid Statics & Hydrostatics',
              description:
                  'Hydrostatic pressure distribution, Pascal\'s principle, buoyancy, and manometry.',
              academicYear: 'Year 1',
              semester: 'Semester 2',
              estimatedDuration: '45 min',
              noteBlocks: const [
                StudyNoteBlock(
                  id: 'es_s2c2_b1',
                  type: StudyNoteBlockType.heading,
                  title: 'Hydrostatic Pressure',
                  content:
                      'In a static incompressible fluid of density ρ, gauge pressure increases linearly with depth h according to P_gauge = ρ · g · h.',
                ),
              ],
              assessments: [
                LearnQuizAssessment(
                  id: 'es_s2c2_q1',
                  title: 'Fluid Statics Assessment',
                  kind: LearnAssessmentKind.chapterTest,
                  questions: _engineeringScienceQuestions.sublist(6, 12),
                ),
              ],
            ),
          ],
          finalAssessment: const LearnQuizAssessment(
            id: 'eng_sci_final_exam',
            title: 'Engineering Science — Comprehensive Final Examination',
            description:
                'Full 12-question examination covering all 12 interactive question types across Units, Material Science, Mechanics, and Thermodynamics.',
            kind: LearnAssessmentKind.finalExamination,
            questions: _engineeringScienceQuestions,
            config: GamificationConfig(
              enableXp: true,
              xpPerCorrectAnswer: 20,
              completionBonusXp: 100,
              enableHearts: false,
              enableTimer: true,
              timeLimitSeconds: 900,
              passingPercentage: 65,
            ),
          ),
        ),

        // 2. ELECTRICAL & CIRCUIT ANALYSIS (Engineering)
        const LearningTopic(
          id: 'eng_circuit_201',
          courseCode: 'EEE-201',
          title: 'Electrical Engineering & Circuit Analysis',
          category: 'Engineering',
          academicYear: 'Year 1',
          semester: 'Semester 1',
          difficultyLevel: 'Intermediate',
          estimatedDuration: '12 Hours',
          author: 'Dr. Elena Vance',
          summary:
              'Master Ohm\'s Law, Kirchhoff\'s Current and Voltage Laws (KCL/KVL), Thevenin & Norton equivalents, RC/RL transient response, and AC phasor analysis.',
          videoUrl:
              'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ElephantsDream.mp4',
          videoDuration: '10:53',
          learningObjectives: [
            'Apply Ohm\'s Law and Kirchhoff\'s Laws to multi-loop DC networks.',
            'Simplify complex linear circuits using Thevenin and Norton theorems.',
            'Analyze first-order RC and RL transient charging and discharging curves.',
          ],
          keyNotes: [
            'Ohm\'s Law relates voltage V, current I, and resistance R via V = I · R.',
            'Kirchhoff\'s Current Law (KCL) states that the algebraic sum of currents entering a node equals zero (ΣI_in = ΣI_out).',
            'Kirchhoff\'s Voltage Law (KVL) states that the directed sum of voltages around any closed loop equals zero (ΣV = 0).',
            'Electrical power dissipated in a resistor is P = V · I = I² · R = V² / R, measured in Watts (W).',
          ],
          questions: [
            QuizQuestion(
              id: 'ee_q1',
              type: QuizQuestionType.diagramQuestion,
              question:
                  'Inspect the DC Series-Parallel Circuit Diagram below. Select the component hotspot where the total source current splits into parallel branches:',
              diagramType: 'ohm_circuit',
              options: [
                'Voltage Source (Vs = 12V)',
                'Primary Node A (Branch Junction)',
                'Load Resistor R2',
                'Ground Reference (GND)',
              ],
              correctOptionIndex: 1,
              targetHotspotId: 'node_a',
              diagramHotspots: [
                DiagramHotspot(
                  id: 'source_v',
                  label: 'Vs (12V)',
                  normalizedX: 0.16,
                  normalizedY: 0.50,
                ),
                DiagramHotspot(
                  id: 'node_a',
                  label: 'Node A (Junction)',
                  normalizedX: 0.52,
                  normalizedY: 0.24,
                ),
                DiagramHotspot(
                  id: 'res_r2',
                  label: 'R2 (6 Ω)',
                  normalizedX: 0.78,
                  normalizedY: 0.50,
                ),
                DiagramHotspot(
                  id: 'gnd',
                  label: 'GND (0V)',
                  normalizedX: 0.52,
                  normalizedY: 0.82,
                ),
              ],
              explanation:
                  'By Kirchhoff\'s Current Law (KCL), total current from the source divides into parallel branch currents at primary junction Node A.',
            ),
            QuizQuestion(
              id: 'ee_q2',
              type: QuizQuestionType.mathResponse,
              question:
                  'A 24 V DC source is connected across an 8 Ω resistor. Calculate the current I in Amperes (A):',
              isSubjective: true,
              sampleAnswer: '3',
              acceptableAnswers: ['3', '3.0', '3a', '3 a'],
              explanation: 'Using Ohm\'s Law: I = V / R = 24 V / 8 Ω = 3 A.',
            ),
            QuizQuestion(
              id: 'ee_q3',
              type: QuizQuestionType.matching,
              question:
                  'Match each electrical quantity with its corresponding SI unit:',
              options: ['Volt (V)', 'Ampere (A)', 'Ohm (Ω)', 'Farad (F)'],
              correctOptionIndex: 0,
              matchingPairs: {
                'Potential Difference': 'Volt (V)',
                'Electric Current': 'Ampere (A)',
                'Electrical Resistance': 'Ohm (Ω)',
                'Capacitance': 'Farad (F)',
              },
              explanation:
                  'Voltage is measured in Volts, current in Amperes, resistance in Ohms, and capacitance in Farads.',
            ),
          ],
          chapters: [
            LearnChapter(
              id: 'ee_ch1',
              number: 1,
              title: 'Chapter 1: Ohm\'s Law & Kirchhoff\'s Laws',
              description:
                  'Node and mesh analysis, resistive networks, and DC power dissipation.',
              academicYear: 'Year 1',
              semester: 'Semester 1',
              estimatedDuration: '50 min',
              noteBlocks: [
                StudyNoteBlock(
                  id: 'ee_nb1',
                  type: StudyNoteBlockType.heading,
                  title: 'Ohm\'s Law & Circuit Topology',
                  content:
                      'Electric current flows driven by electric potential difference. In linear resistors, voltage drop is directly proportional to current.',
                ),
                StudyNoteBlock(
                  id: 'ee_nb2',
                  type: StudyNoteBlockType.diagram,
                  title: 'DC Series-Parallel Network Topology',
                  diagramType: 'ohm_circuit',
                  caption:
                      'Figure 1.1: Source Vs feeding series resistor R1 and parallel node A.',
                ),
                StudyNoteBlock(
                  id: 'ee_nb3',
                  type: StudyNoteBlockType.equation,
                  title: 'Ohm\'s Law & Power Equations',
                  content: 'V = I · R   |   P = V · I = I² · R = V² / R',
                ),
              ],
            ),
            LearnChapter(
              id: 'ee_ch2',
              number: 2,
              title: 'Chapter 2: Thevenin & Norton Equivalents',
              description:
                  'Linear network reduction and maximum power transfer theorem.',
              academicYear: 'Year 1',
              semester: 'Semester 2',
              estimatedDuration: '55 min',
              noteBlocks: [
                StudyNoteBlock(
                  id: 'ee_nb4',
                  type: StudyNoteBlockType.heading,
                  title: 'Thevenin\'s Theorem',
                  content:
                      'Any two-terminal linear bilateral DC network can be replaced by an independent voltage source V_th in series with a single resistor R_th.',
                ),
              ],
            ),
          ],
        ),

        // 3. ELECTRONIC ENGINEERING (Engineering)
        const LearningTopic(
          id: 'eng_electronics_202',
          courseCode: 'ECE-202',
          title: 'Electronic Engineering & Semiconductors',
          category: 'Engineering',
          academicYear: 'Year 2',
          semester: 'Semester 1',
          difficultyLevel: 'Intermediate',
          estimatedDuration: '10 Hours',
          author: 'Prof. Marcus Chen',
          summary:
              'PN junction diodes, Zener regulators, BJT & MOSFET transistor switching, operational amplifiers, and digital logic gates.',
          videoUrl:
              'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerBlazes.mp4',
          videoDuration: '00:15',
          keyNotes: [
            'A silicon PN junction diode has a forward threshold voltage of approximately 0.7 V at room temperature.',
            'MOSFETs are voltage-controlled field-effect devices with high input impedance, ideal for digital CMOS logic.',
            'An ideal Operational Amplifier (Op-Amp) has infinite open-loop gain, infinite input impedance, and zero output impedance.',
          ],
          questions: [
            QuizQuestion(
              id: 'ece_q1',
              type: QuizQuestionType.multipleChoice,
              question:
                  'What is the typical forward-bias barrier voltage of a silicon PN junction diode at 25°C?',
              options: ['0.1 V', '0.7 V', '5.0 V', '12.0 V'],
              correctOptionIndex: 1,
              explanation:
                  'Silicon PN junctions conduct strongly once the forward bias exceeds approximately 0.7 V (0.3 V for Germanium).',
            ),
            QuizQuestion(
              id: 'ece_q2',
              type: QuizQuestionType.diagramQuestion,
              question:
                  'Examine the Digital CMOS Logic Diagram. Which gate produces a HIGH (1) output only when ALL inputs are HIGH (1)?',
              diagramType: 'logic_gate',
              options: ['AND Gate', 'OR Gate', 'NOT Inverter', 'XOR Gate'],
              correctOptionIndex: 0,
              explanation:
                  'An AND gate outputs logic 1 if and only if both input A and input B are logic 1.',
            ),
          ],
        ),

        // 4. ENGINEERING MATHEMATICS (Engineering / Mathematics)
        const LearningTopic(
          id: 'eng_math_102',
          courseCode: 'MTH-102',
          title: 'Engineering Mathematics & Calculus',
          category: 'Mathematics',
          academicYear: 'Year 1',
          semester: 'Semester 1',
          difficultyLevel: 'Intermediate',
          estimatedDuration: '15 Hours',
          author: 'Dr. Sofia Al-Mansoor',
          summary:
              'Differential and integral calculus, linear algebra matrices, complex numbers, ordinary differential equations, and Laplace transforms for engineers.',
          videoUrl:
              'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/BigBuckBunny.mp4',
          videoDuration: '09:56',
          keyNotes: [
            'The derivative dy/dx represents the instantaneous rate of change or tangent slope of a function y = f(x).',
            'The Fundamental Theorem of Calculus links differentiation and definite integration: ∫_a^b f\'(x) dx = f(b) - f(a).',
            'A square matrix A is invertible (non-singular) if and only if its determinant det(A) ≠ 0.',
            'Laplace transforms convert linear differential equations in the time domain t into algebraic equations in the complex frequency domain s.',
          ],
          questions: [
            QuizQuestion(
              id: 'mth_q1',
              type: QuizQuestionType.mathResponse,
              question:
                  'Evaluate the derivative d/dx (3x²) at x = 4:',
              isSubjective: true,
              sampleAnswer: '24',
              acceptableAnswers: ['24', '24.0'],
              explanation:
                  'The derivative of 3x² is 6x. Substituting x = 4 gives 6 × 4 = 24.',
            ),
            QuizQuestion(
              id: 'mth_q2',
              type: QuizQuestionType.typeAnswer,
              question:
                  'Type the name of the integral transform that converts time-domain differential equations into s-domain algebraic equations:',
              isSubjective: true,
              sampleAnswer: 'Laplace',
              acceptableAnswers: ['laplace', 'laplace transform'],
              explanation:
                  'The Laplace Transform L{f(t)} = F(s) simplifies solving linear time-invariant differential equations.',
            ),
          ],
        ),

        // 5. COMPUTER PROGRAMMING (Engineering / Computer Science)
        const LearningTopic(
          id: 'cs_prog_105',
          courseCode: 'CSC-105',
          title: 'Computer Programming & Algorithms',
          category: 'Computer Science & Cloud',
          academicYear: 'Year 1',
          semester: 'Semester 2',
          difficultyLevel: 'Beginner',
          estimatedDuration: '12 Hours',
          author: 'BYTEX Engineering Faculty',
          summary:
              'Structured programming, data structures, algorithmic time complexity (Big-O), recursion, and object-oriented software engineering.',
          videoUrl:
              'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/BigBuckBunny.mp4',
          videoDuration: '09:56',
          keyNotes: [
            'Binary search locates a target in a sorted array of n elements in O(log n) time complexity.',
            'Hash tables provide O(1) average-case lookup, insertion, and deletion using a deterministic hash function.',
            'Encapsulation, inheritance, polymorphism, and abstraction form the four pillars of Object-Oriented Programming.',
          ],
          questions: [
            QuizQuestion(
              id: 'prog_q1',
              type: QuizQuestionType.multipleChoice,
              question:
                  'What is the worst-case time complexity of Binary Search on a sorted array of N elements?',
              options: ['O(1)', 'O(log N)', 'O(N)', 'O(N²)'],
              correctOptionIndex: 1,
              explanation:
                  'Binary search halves the search interval on every comparison, resulting in logarithmic O(log N) time complexity.',
            ),
            QuizQuestion(
              id: 'prog_q2',
              type: QuizQuestionType.ordering,
              question:
                  'Arrange these asymptotic time complexities from fastest (most efficient) to slowest:',
              options: ['O(1)', 'O(log N)', 'O(N)', 'O(N²)'],
              correctOptionIndex: 0,
              correctOptionIndices: [0, 1, 2, 3],
              explanation:
                  'Constant O(1) < Logarithmic O(log N) < Linear O(N) < Quadratic O(N²).',
            ),
          ],
        ),

        // 6. EXISTING TOPIC 1 (Preserved for full backward compatibility)
        const LearningTopic(
          id: 'topic_1',
          courseCode: 'CLD-101',
          title: 'Cloud Storage Architecture & Hugging Face Datasets',
          category: 'Computer Science & Cloud',
          academicYear: 'Year 2',
          semester: 'Semester 1',
          difficultyLevel: 'Intermediate',
          estimatedDuration: '6 Hours',
          summary:
              'Understand how modern mobile applications connect to Hugging Face dataset repositories via REST APIs, partitioned file trees, and Git LFS for high-throughput media streaming.',
          videoUrl:
              'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/BigBuckBunny.mp4',
          videoDuration: '09:56',
          author: 'BYTEX Academy',
          keyNotes: [
            'Hugging Face Datasets expose REST API v2 (`/api/datasets/{repo}/tree/main`) to enumerate recursive file hierarchies.',
            'Git LFS (Large File Storage) stores high-bitrate video and lossless audio blobs without bloating Git commit history.',
            'Structured metadata (`.cloudex/metadata.json`) tracks ID3 tags, time-synced lyrics, and user preferences across devices.',
            'Direct S3/CloudFront pre-signed URL resolution prevents HTTP 400/403 redirect errors in mobile media players.',
          ],
          questions: [
            QuizQuestion(
              id: 'q1_1',
              type: QuizQuestionType.multipleChoice,
              question:
                  'What is the primary role of Git LFS in a Hugging Face dataset repository for CloudeX?',
              options: [
                'Storing only plain-text source code scripts',
                'Managing large binary media files without bloating standard Git commit history',
                'Replacing the mobile operating system kernel',
                'Blocking files from being downloaded',
              ],
              correctOptionIndex: 1,
              explanation:
                  'Git LFS replaces large binary files in Git with compact pointer files while storing actual binary blobs on high-speed object storage.',
            ),
            QuizQuestion(
              id: 'q1_2',
              type: QuizQuestionType.trueFalse,
              question:
                  'True or False: SHA-256 content hashing allows CloudeX to verify file integrity and avoid redundant network downloads.',
              options: ['True', 'False'],
              correctOptionIndex: 0,
              explanation:
                  'SHA-256 checksums uniquely identify file contents so the local cache can verify integrity before requesting network transfers.',
            ),
            QuizQuestion(
              id: 'q1_3',
              type: QuizQuestionType.multipleSelection,
              question:
                  'Which of the following are part of the CloudeX 3-Repository Hugging Face architecture?',
              options: [
                'User General Storage Dataset',
                'User Private Vault Dataset',
                'BYTEX Central Sharing Repository',
                'Public Unencrypted FTP Server',
              ],
              correctOptionIndex: 0,
              correctOptionIndices: [0, 1, 2],
              explanation:
                  'CloudeX separates General Storage, Private Vault, and Central Encrypted Sharing into three logical repository roles.',
            ),
            QuizQuestion(
              id: 'q1_4',
              type: QuizQuestionType.longAnswer,
              question:
                  'Explain the security benefits of isolating Private Vault files in a dedicated repository with client-side encryption.',
              isSubjective: true,
              sampleAnswer:
                  'Isolating Private Vault files into a dedicated repository with client-side AES-256-GCM encryption enforces strict access boundaries, prevents accidental metadata exposure, and ensures files remain unreadable without the user key.',
              explanation:
                  'Repository isolation combined with client-side encryption provides defense-in-depth across both cloud storage and local device layers.',
            ),
          ],
        ),

        // 7. EXISTING TOPIC 2 (Preserved)
        const LearningTopic(
          id: 'topic_2',
          courseCode: 'SEC-204',
          title: 'Private Vault Cryptography & Zero-Trust Security',
          category: 'Cybersecurity',
          academicYear: 'Year 2',
          semester: 'Semester 2',
          difficultyLevel: 'Advanced',
          estimatedDuration: '8 Hours',
          summary:
              'Deep dive into digital vault engineering, AES-256-GCM authenticated encryption, PBKDF2 key derivation, hardware biometric authentication, and brute-force lockout protection.',
          videoUrl:
              'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ElephantsDream.mp4',
          videoDuration: '10:53',
          author: 'BYTEX Security Lab',
          keyNotes: [
            'AES-256-GCM provides both confidentiality (256-bit keystream encryption) and authenticity (tamper detection tag).',
            'PBKDF2-HMAC-SHA256 with a cryptographic salt derives strong keys from user PINs without ever storing the PIN in plaintext.',
            'Android hardware biometrics leverage the Trusted Execution Environment (TEE) so biometric templates never leave the device.',
            'Lockout timers after 5 failed attempts protect 6-digit PINs against automated brute-force guessing.',
          ],
          questions: [
            QuizQuestion(
              id: 'q2_1',
              type: QuizQuestionType.multipleChoice,
              question:
                  'What is the purpose of the authentication tag in authenticated encryption (AES-256-GCM)?',
              options: [
                'To compress video files automatically',
                'To detect any unauthorized modification or corruption of the ciphertext',
                'To change the app accent color',
                'To bypass PIN verification',
              ],
              correctOptionIndex: 1,
              explanation:
                  'Authenticated encryption computes an integrity tag over the header, nonce, and ciphertext so any tampering is immediately rejected.',
            ),
            QuizQuestion(
              id: 'q2_2',
              type: QuizQuestionType.fillInBlank,
              question:
                  'Fill in the blank: CloudeX derives a 256-bit encryption key from the user PIN using salted ______-HMAC-SHA256.',
              options: ['PBKDF2', 'MD5', 'ROT13', 'BASE64'],
              correctOptionIndex: -1,
              isSubjective: true,
              sampleAnswer: 'PBKDF2',
              acceptableAnswers: ['pbkdf2'],
              explanation:
                  'PBKDF2-HMAC-SHA256 applies thousands of iterations of HMAC-SHA256 with a random salt to resist dictionary and rainbow-table attacks.',
            ),
            QuizQuestion(
              id: 'q2_3',
              type: QuizQuestionType.mathResponse,
              question:
                  'Math Response: How many bytes are in a 256-bit AES encryption key?',
              isSubjective: true,
              sampleAnswer: '32',
              acceptableAnswers: ['32', '32 bytes'],
              explanation: '256 bits divided by 8 bits per byte equals 32 bytes.',
            ),
            QuizQuestion(
              id: 'q2_4',
              type: QuizQuestionType.shortAnswer,
              question:
                  'Why is biometric unlock safer than typing a PIN in a crowded public space?',
              isSubjective: true,
              sampleAnswer:
                  'Biometric authentication is verified inside the device secure enclave and prevents shoulder-surfing or camera observation of PIN digits.',
              explanation:
                  'Biometrics eliminate visual observation risks while unlocking hardware-protected key material.',
            ),
          ],
        ),

        // 8. EXISTING TOPIC 3 (Preserved)
        const LearningTopic(
          id: 'topic_3',
          courseCode: 'DES-301',
          title: 'Liquid Glass Design Systems & BTX Course Engineering',
          category: 'UI/UX & Education Tech',
          academicYear: null, // Self-paced course without academic year
          semester: null,
          difficultyLevel: 'Intermediate',
          estimatedDuration: '5 Hours',
          summary:
              'Principles of 6-layer Liquid Glass rendering in Flutter, GPU RepaintBoundary optimization, adaptive Dark/Light token palettes, and authoring BTX educational packages.',
          videoUrl:
              'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerBlazes.mp4',
          videoDuration: '00:15',
          author: 'BYTEX Design Team',
          keyNotes: [
            'True Liquid Glass combines backdrop blur, translucent surface tint, subtle gradient reflection, and a top specular highlight.',
            'Wrapping BackdropFilter in a RepaintBoundary isolates GPU layer compositing to maintain smooth 60/120fps scrolling.',
            'Adaptive color tokens ensure crisp contrast in both Dark Mode (#090A0E) and Light Mode (#F5F6F8).',
            'BTX (.btx) packages bundle manifest.json, course.json, notes, and media into a portable, verifiable ZIP archive.',
          ],
          questions: [
            QuizQuestion(
              id: 'q3_1',
              type: QuizQuestionType.multipleChoice,
              question:
                  'What is the primary benefit of wrapping a BackdropFilter widget inside a RepaintBoundary?',
              options: [
                'It turns the screen black',
                'It isolates GPU layer repainting so scrolling remains smooth at 60/120Hz',
                'It disables touch gestures',
                'It deletes cached images',
              ],
              correctOptionIndex: 1,
              explanation:
                  'RepaintBoundary prevents unnecessary full-screen GPU blur recomputation during animations and scrolling.',
            ),
            QuizQuestion(
              id: 'q3_2',
              type: QuizQuestionType.ordering,
              question:
                  'Arrange the steps performed when CloudeX imports a .btx learning package:',
              options: [
                'Validate ZIP structure and inspect manifest.json',
                'Verify course.json schema and asset references',
                'Extract assets into sandboxed package storage',
                'Register course in the learning library',
              ],
              correctOptionIndex: 0,
              correctOptionIndices: [0, 1, 2, 3],
              explanation:
                  'CloudeX validates the archive structure, manifest.json, and course.json schema before extracting assets and registering the course.',
            ),
            QuizQuestion(
              id: 'q3_3',
              type: QuizQuestionType.matching,
              question:
                  'Match each file inside a .btx archive with its primary responsibility:',
              options: [
                'manifest.json',
                'course.json',
                'notes/study_notes.md',
                'assets/',
              ],
              correctOptionIndex: 0,
              matchingPairs: {
                'manifest.json': 'Package metadata & asset manifest',
                'course.json': 'Modules, lessons, notes & quiz questions',
              },
              explanation:
                  'manifest.json declares the BTX format version, package metadata, entry course file, and required assets.',
            ),
          ],
        ),
      ];

  /// Comprehensive 12-question set exercising all 12 supported question types.
  static const List<QuizQuestion> _engineeringScienceQuestions = [
    // 1. Multiple Choice
    QuizQuestion(
      id: 'es_q1',
      type: QuizQuestionType.multipleChoice,
      question:
          'Which law states that engineering stress is directly proportional to strain within the elastic limit of a material?',
      options: [
        'Faraday\'s Law of Induction',
        'Hooke\'s Law of Elasticity',
        'Bernoulli\'s Fluid Principle',
        'Snell\'s Law of Refraction',
      ],
      correctOptionIndex: 1,
      explanation:
          'Hooke\'s Law (σ = E · ε) states that stress is proportional to strain up to the proportional limit.',
    ),
    // 2. Multiple Select
    QuizQuestion(
      id: 'es_q2',
      type: QuizQuestionType.multipleSelection,
      question:
          'Select ALL quantities that are fundamental SI Base Units:',
      options: [
        'Kilogram (kg)',
        'Second (s)',
        'Newton (N)',
        'Kelvin (K)',
      ],
      correctOptionIndex: 0,
      correctOptionIndices: [0, 1, 3],
      explanation:
          'Kilogram, Second, and Kelvin are SI base units, whereas Newton (kg·m/s²) is a derived unit of force.',
    ),
    // 3. True or False
    QuizQuestion(
      id: 'es_q3',
      type: QuizQuestionType.trueFalse,
      question:
          'True or False: For a rigid body in 2D static equilibrium, both the net force (ΣF) and net moment about any point (ΣM) must equal zero.',
      options: ['True', 'False'],
      correctOptionIndex: 0,
      explanation:
          'Static equilibrium requires zero translational acceleration (ΣF = 0) and zero angular acceleration (ΣM = 0).',
    ),
    // 4. Fill in the Blank
    QuizQuestion(
      id: 'es_q4',
      type: QuizQuestionType.fillInBlank,
      question:
          'Complete the statement: The ratio of yield stress to allowable working stress is called the Factor of ______.',
      options: ['Safety', 'Friction', 'Viscosity', 'Inertia'],
      correctOptionIndex: -1,
      isSubjective: true,
      sampleAnswer: 'Safety',
      acceptableAnswers: ['safety', 'factor of safety'],
      explanation:
          'Factor of Safety (FoS = σ_yield / σ_allowable) provides a design margin against unexpected overload.',
    ),
    // 5. Type the Correct Answer
    QuizQuestion(
      id: 'es_q5',
      type: QuizQuestionType.typeAnswer,
      question:
          'Type the name of the SI derived unit of pressure and stress (equivalent to 1 N/m²):',
      isSubjective: true,
      sampleAnswer: 'Pascal',
      acceptableAnswers: ['pascal', 'pa', 'pascals'],
      explanation: 'One Newton per square meter (1 N/m²) is defined as 1 Pascal (Pa).',
    ),
    // 6. Matching Pairs
    QuizQuestion(
      id: 'es_q6',
      type: QuizQuestionType.matching,
      question:
          'Match each engineering symbol with the physical property it represents:',
      options: [
        'Normal Stress (Pa)',
        'Dimensionless Normal Strain',
        'Young\'s Modulus of Elasticity',
        'Force Applied (N)',
      ],
      correctOptionIndex: 0,
      matchingPairs: {
        'σ (Sigma)': 'Normal Stress (Pa)',
        'ε (Epsilon)': 'Dimensionless Normal Strain',
        'E (Modulus)': 'Young\'s Modulus of Elasticity',
        'F (Load)': 'Force Applied (N)',
      },
      explanation:
          'σ denotes normal stress, ε denotes normal strain, E is Young\'s modulus, and F is axial force.',
    ),
    // 7. Arrange in Correct Order
    QuizQuestion(
      id: 'es_q7',
      type: QuizQuestionType.ordering,
      question:
          'Arrange the stages of a ductile metal tensile test in chronological order from start to fracture:',
      options: [
        'Linear Elastic Deformation',
        'Yielding & Dislocation Slip',
        'Strain Hardening to Ultimate Strength',
        'Localized Necking & Fracture',
      ],
      correctOptionIndex: 0,
      correctOptionIndices: [0, 1, 2, 3],
      explanation:
          'A ductile specimen first deforms elastically, yields, strain-hardens to its Ultimate Tensile Strength (UTS), and finally necks before fracture.',
    ),
    // 8. Image-Based Question
    QuizQuestion(
      id: 'es_q8',
      type: QuizQuestionType.imageQuestion,
      question:
          'Observe the Cantilever Beam Free-Body Figure below. When a downward point load P is applied at the free right tip, where does the maximum bending moment occur?',
      diagramType: 'cantilever_beam',
      options: [
        'At the fixed wall support on the left end',
        'At the free right tip where load P is applied',
        'Exactly at the midpoint of the beam',
        'Bending moment is zero everywhere',
      ],
      correctOptionIndex: 0,
      explanation:
          'For a cantilever beam of length L with tip load P, the bending moment M = P·L is maximum at the fixed support wall.',
    ),
    // 9. Diagram-Based Question
    QuizQuestion(
      id: 'es_q9',
      type: QuizQuestionType.diagramQuestion,
      question:
          'Tap the hotspot on the Stress-Strain Diagram that marks the Ultimate Tensile Strength (UTS) peak before necking begins:',
      diagramType: 'stress_strain',
      options: [
        'Elastic Region (Hooke\'s Slope E)',
        'Yield Point (σ_y)',
        'Ultimate Tensile Strength (UTS)',
        'Fracture Point',
      ],
      correctOptionIndex: 2,
      targetHotspotId: 'uts_peak',
      diagramHotspots: [
        DiagramHotspot(
          id: 'elastic_slope',
          label: 'Elastic Slope (E)',
          normalizedX: 0.20,
          normalizedY: 0.62,
        ),
        DiagramHotspot(
          id: 'yield_pt',
          label: 'Yield Point (σ_y)',
          normalizedX: 0.34,
          normalizedY: 0.36,
        ),
        DiagramHotspot(
          id: 'uts_peak',
          label: 'UTS Peak (σ_u)',
          normalizedX: 0.64,
          normalizedY: 0.18,
        ),
        DiagramHotspot(
          id: 'fracture_pt',
          label: 'Fracture',
          normalizedX: 0.86,
          normalizedY: 0.32,
        ),
      ],
      explanation:
          'The highest stress coordinate on the engineering stress-strain curve is the Ultimate Tensile Strength (UTS), after which localized necking begins.',
    ),
    // 10. Mathematical Question
    QuizQuestion(
      id: 'es_q10',
      type: QuizQuestionType.mathResponse,
      question:
          'A steel tie-rod with cross-sectional area A = 50 mm² carries an axial tensile load F = 10,000 N. Calculate the normal stress σ in MPa (N/mm²):',
      isSubjective: true,
      sampleAnswer: '200',
      acceptableAnswers: ['200', '200.0', '200 mpa'],
      explanation:
          'Normal stress σ = F / A = 10,000 N / 50 mm² = 200 N/mm² = 200 MPa.',
    ),
    // 11. Short Answer
    QuizQuestion(
      id: 'es_q11',
      type: QuizQuestionType.shortAnswer,
      question:
          'Briefly explain the difference between elastic deformation and plastic deformation in engineering materials.',
      isSubjective: true,
      sampleAnswer:
          'Elastic deformation is temporary and fully recovered when the load is removed, whereas plastic deformation causes permanent atomic slip and shape change.',
      explanation:
          'Elastic deformation stretches atomic bonds reversibly; plastic deformation involves irreversible dislocation movement.',
    ),
    // 12. Long Answer
    QuizQuestion(
      id: 'es_q12',
      type: QuizQuestionType.longAnswer,
      question:
          'Describe how an engineer selects an appropriate material and Factor of Safety when designing a load-bearing suspension cable.',
      isSubjective: true,
      sampleAnswer:
          'An engineer evaluates the maximum expected static and dynamic tensile loads, selects a high-yield ductile alloy with sufficient Young\'s modulus and fatigue resistance, and applies a Factor of Safety (e.g., FoS >= 2.0) so working stress remains well below the yield strength.',
      explanation:
          'Proper design combines accurate load estimation, material property selection (yield strength, ductility, corrosion resistance), and safety margins.',
    ),
  ];
}

// ── Progress, Gamification & Analytics Records (Sections 6, 11, 12) ──

class QuizAttemptRecord {
  final String attemptId;
  final String courseId;
  final String chapterId;
  final String assessmentId;
  final String assessmentTitle;
  final int correctCount;
  final int totalQuestions;
  final int scorePercent;
  final int xpEarned;
  final int durationSeconds;
  final DateTime completedAt;

  const QuizAttemptRecord({
    required this.attemptId,
    required this.courseId,
    required this.chapterId,
    required this.assessmentId,
    required this.assessmentTitle,
    required this.correctCount,
    required this.totalQuestions,
    required this.scorePercent,
    required this.xpEarned,
    required this.durationSeconds,
    required this.completedAt,
  });

  Map<String, dynamic> toJson() => {
        'attemptId': attemptId,
        'courseId': courseId,
        'chapterId': chapterId,
        'assessmentId': assessmentId,
        'assessmentTitle': assessmentTitle,
        'correctCount': correctCount,
        'totalQuestions': totalQuestions,
        'scorePercent': scorePercent,
        'xpEarned': xpEarned,
        'durationSeconds': durationSeconds,
        'completedAt': completedAt.toIso8601String(),
      };

  factory QuizAttemptRecord.fromJson(Map<String, dynamic> json) {
    return QuizAttemptRecord(
      attemptId: json['attemptId']?.toString() ?? 'att_1',
      courseId: json['courseId']?.toString() ?? '',
      chapterId: json['chapterId']?.toString() ?? '',
      assessmentId: json['assessmentId']?.toString() ?? '',
      assessmentTitle: json['assessmentTitle']?.toString() ?? 'Quiz',
      correctCount: (json['correctCount'] as num?)?.toInt() ?? 0,
      totalQuestions: (json['totalQuestions'] as num?)?.toInt() ?? 1,
      scorePercent: (json['scorePercent'] as num?)?.toInt() ?? 0,
      xpEarned: (json['xpEarned'] as num?)?.toInt() ?? 0,
      durationSeconds: (json['durationSeconds'] as num?)?.toInt() ?? 0,
      completedAt: DateTime.tryParse(json['completedAt']?.toString() ?? '') ??
          DateTime.now(),
    );
  }
}

class SubjectiveSubmission {
  final String id;
  final String courseId;
  final String assessmentId;
  final String questionId;
  final String questionText;
  final String learnerName;
  final String learnerAnswer;
  final String sampleAnswer;
  final String status; // 'pending', 'approved', 'needs_revision'
  final int? awardedPoints;
  final String? instructorFeedback;
  final DateTime submittedAt;

  const SubjectiveSubmission({
    required this.id,
    required this.courseId,
    required this.assessmentId,
    required this.questionId,
    required this.questionText,
    required this.learnerName,
    required this.learnerAnswer,
    required this.sampleAnswer,
    this.status = 'pending',
    this.awardedPoints,
    this.instructorFeedback,
    required this.submittedAt,
  });

  SubjectiveSubmission copyWith({
    String? status,
    int? awardedPoints,
    String? instructorFeedback,
  }) {
    return SubjectiveSubmission(
      id: id,
      courseId: courseId,
      assessmentId: assessmentId,
      questionId: questionId,
      questionText: questionText,
      learnerName: learnerName,
      learnerAnswer: learnerAnswer,
      sampleAnswer: sampleAnswer,
      status: status ?? this.status,
      awardedPoints: awardedPoints ?? this.awardedPoints,
      instructorFeedback: instructorFeedback ?? this.instructorFeedback,
      submittedAt: submittedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'courseId': courseId,
        'assessmentId': assessmentId,
        'questionId': questionId,
        'questionText': questionText,
        'learnerName': learnerName,
        'learnerAnswer': learnerAnswer,
        'sampleAnswer': sampleAnswer,
        'status': status,
        'awardedPoints': awardedPoints,
        'instructorFeedback': instructorFeedback,
        'submittedAt': submittedAt.toIso8601String(),
      };

  factory SubjectiveSubmission.fromJson(Map<String, dynamic> json) {
    return SubjectiveSubmission(
      id: json['id']?.toString() ?? 'sub_1',
      courseId: json['courseId']?.toString() ?? '',
      assessmentId: json['assessmentId']?.toString() ?? '',
      questionId: json['questionId']?.toString() ?? '',
      questionText: json['questionText']?.toString() ?? '',
      learnerName: json['learnerName']?.toString() ?? 'Learner',
      learnerAnswer: json['learnerAnswer']?.toString() ?? '',
      sampleAnswer: json['sampleAnswer']?.toString() ?? '',
      status: json['status']?.toString() ?? 'pending',
      awardedPoints: (json['awardedPoints'] as num?)?.toInt(),
      instructorFeedback: json['instructorFeedback']?.toString(),
      submittedAt: DateTime.tryParse(json['submittedAt']?.toString() ?? '') ??
          DateTime.now(),
    );
  }
}

class InterruptedQuizSession {
  final String courseId;
  final String chapterId;
  final String assessmentId;
  final String assessmentTitle;
  final int currentQuestionIndex;
  final int correctSoFar;
  final int xpSoFar;
  final int remainingHearts;
  final int elapsedSeconds;
  final Map<String, dynamic> savedAnswers;
  final DateTime savedAt;

  const InterruptedQuizSession({
    required this.courseId,
    required this.chapterId,
    required this.assessmentId,
    required this.assessmentTitle,
    required this.currentQuestionIndex,
    required this.correctSoFar,
    required this.xpSoFar,
    required this.remainingHearts,
    required this.elapsedSeconds,
    this.savedAnswers = const {},
    required this.savedAt,
  });

  Map<String, dynamic> toJson() => {
        'courseId': courseId,
        'chapterId': chapterId,
        'assessmentId': assessmentId,
        'assessmentTitle': assessmentTitle,
        'currentQuestionIndex': currentQuestionIndex,
        'correctSoFar': correctSoFar,
        'xpSoFar': xpSoFar,
        'remainingHearts': remainingHearts,
        'elapsedSeconds': elapsedSeconds,
        'savedAnswers': savedAnswers,
        'savedAt': savedAt.toIso8601String(),
      };

  factory InterruptedQuizSession.fromJson(Map<String, dynamic> json) {
    return InterruptedQuizSession(
      courseId: json['courseId']?.toString() ?? '',
      chapterId: json['chapterId']?.toString() ?? '',
      assessmentId: json['assessmentId']?.toString() ?? '',
      assessmentTitle: json['assessmentTitle']?.toString() ?? 'Quiz',
      currentQuestionIndex:
          (json['currentQuestionIndex'] as num?)?.toInt() ?? 0,
      correctSoFar: (json['correctSoFar'] as num?)?.toInt() ?? 0,
      xpSoFar: (json['xpSoFar'] as num?)?.toInt() ?? 0,
      remainingHearts: (json['remainingHearts'] as num?)?.toInt() ?? 5,
      elapsedSeconds: (json['elapsedSeconds'] as num?)?.toInt() ?? 0,
      savedAnswers:
          (json['savedAnswers'] as Map<String, dynamic>?) ?? const {},
      savedAt: DateTime.tryParse(json['savedAt']?.toString() ?? '') ??
          DateTime.now(),
    );
  }
}

class LearnAchievement {
  final String id;
  final String title;
  final String description;
  final String iconName;
  final bool unlocked;
  final DateTime? unlockedAt;

  const LearnAchievement({
    required this.id,
    required this.title,
    required this.description,
    required this.iconName,
    this.unlocked = false,
    this.unlockedAt,
  });
}

class LearnQuest {
  final String id;
  final String title;
  final String subtitle;
  final int current;
  final int target;
  final int rewardXp;
  final bool isWeekly;
  final bool claimed;

  const LearnQuest({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.current,
    required this.target,
    required this.rewardXp,
    this.isWeekly = false,
    this.claimed = false,
  });

  bool get isCompleted => current >= target;
  double get progress => target <= 0 ? 0.0 : (current / target).clamp(0.0, 1.0);
}

class LearnLevelInfo {
  final int level;
  final String title;
  final int currentLevelXp;
  final int nextLevelXp;
  final int totalXp;

  const LearnLevelInfo({
    required this.level,
    required this.title,
    required this.currentLevelXp,
    required this.nextLevelXp,
    required this.totalXp,
  });

  double get progress {
    final span = nextLevelXp - currentLevelXp;
    if (span <= 0) return 1.0;
    return ((totalXp - currentLevelXp) / span).clamp(0.0, 1.0);
  }

  static LearnLevelInfo fromTotalXp(int xp) {
    const tiers = [
      (1, 'Beginner', 0, 150),
      (2, 'Learner', 150, 400),
      (3, 'Explorer', 400, 800),
      (4, 'Skilled Learner', 800, 1400),
      (5, 'Expert', 1400, 2200),
      (6, 'Master', 2200, 3500),
    ];
    for (final t in tiers) {
      if (xp < t.$4) {
        return LearnLevelInfo(
          level: t.$1,
          title: t.$2,
          currentLevelXp: t.$3,
          nextLevelXp: t.$4,
          totalXp: xp,
        );
      }
    }
    return LearnLevelInfo(
      level: 6,
      title: 'Master',
      currentLevelXp: 2200,
      nextLevelXp: 3500,
      totalXp: xp,
    );
  }
}
