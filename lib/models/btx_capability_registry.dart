import 'quiz_learning_model.dart';

/// Explicit runtime support state for each of the 61 BTX question types.
enum QuestionSupportState {
  fullySupported,
  partiallySupported,
  planned,
  unsupported,
}

/// Eight canonical categories in the CloudeX BTX Question Type Catalogue.
enum BtxQuestionCategory {
  selection('Selection', 'Pilihan'),
  matchingAndOrdering('Matching & Ordering', 'Padanan & Susunan'),
  completion('Completion', 'Pelengkapan'),
  visual('Visual', 'Visual'),
  mathAndEngineering('Mathematics & Engineering', 'Matematik & Kejuruteraan'),
  programming('Programming & CS', 'Pengaturcaraan & Sains Komputer'),
  audioAndVideo('Audio & Video', 'Audio & Video'),
  openEnded('Open-Ended & Advanced', 'Terbuka & Lanjutan');

  final String labelEn;
  final String labelMs;
  const BtxQuestionCategory(this.labelEn, this.labelMs);

  String label(String lang) => lang == 'ms' ? labelMs : labelEn;
}

/// Metadata & capability entry for one question type in the 61-type registry.
class BtxQuestionCapability {
  final int number;
  final String typeId;
  final BtxQuestionCategory category;
  final String titleEn;
  final String titleMs;
  final QuestionSupportState supportState;
  final QuizQuestionType? quizQuestionType;
  final bool requiresFourOptions;
  final bool requiresMediaAsset;
  final String expectedAnswerFormat;
  final String interactionSummary;

  const BtxQuestionCapability({
    required this.number,
    required this.typeId,
    required this.category,
    required this.titleEn,
    required this.titleMs,
    required this.supportState,
    this.quizQuestionType,
    this.requiresFourOptions = false,
    this.requiresMediaAsset = false,
    required this.expectedAnswerFormat,
    required this.interactionSummary,
  });

  bool get isGeneratableByAi =>
      supportState == QuestionSupportState.fullySupported ||
      supportState == QuestionSupportState.partiallySupported;

  String title(String lang) => lang == 'ms' ? titleMs : titleEn;
}

/// Shared Capability Registry used by:
/// 1. Official BTX Creator Prompt
/// 2. Canonical BTX Schema
/// 3. BTX Validator
/// 4. Quiz Renderer & Evaluation Engine
/// 5. BTX Interactive Quiz Demo Lab
class BtxCapabilityRegistry {
  static const List<BtxQuestionCapability> allCapabilities = [
    // ── CATEGORY A — SELECTION-BASED (1–8) ──────────────────────────────────
    BtxQuestionCapability(
      number: 1,
      typeId: 'multiple_choice',
      category: BtxQuestionCategory.selection,
      titleEn: 'Multiple Choice',
      titleMs: 'Aneka Pilihan',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.multipleChoice,
      requiresFourOptions: true,
      expectedAnswerFormat: 'Single option ID (e.g. "A") matching options[].id',
      interactionSummary: 'Tap one option from >=4 choices and submit.',
    ),
    BtxQuestionCapability(
      number: 2,
      typeId: 'multiple_select',
      category: BtxQuestionCategory.selection,
      titleEn: 'Multiple Select',
      titleMs: 'Pilihan Berganda',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.multipleSelection,
      requiresFourOptions: true,
      expectedAnswerFormat: 'Array of option IDs (e.g. ["A", "C"])',
      interactionSummary: 'Toggle >=2 correct options from >=4 choices.',
    ),
    BtxQuestionCapability(
      number: 3,
      typeId: 'true_false',
      category: BtxQuestionCategory.selection,
      titleEn: 'True / False',
      titleMs: 'Benar / Palsu',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.trueFalse,
      expectedAnswerFormat: '"true" or "false" (or option ID "A"/"B")',
      interactionSummary: 'Select True or False.',
    ),
    BtxQuestionCapability(
      number: 4,
      typeId: 'choose_best_sentence',
      category: BtxQuestionCategory.selection,
      titleEn: 'Choose Best Sentence',
      titleMs: 'Pilih Ayat Terbaik',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.chooseBestSentence,
      requiresFourOptions: true,
      expectedAnswerFormat: 'Single option ID (e.g. "B") from >=4 sentences',
      interactionSummary: 'Select the grammatically or technically best sentence.',
    ),
    BtxQuestionCapability(
      number: 5,
      typeId: 'odd_one_out',
      category: BtxQuestionCategory.selection,
      titleEn: 'Odd One Out',
      titleMs: 'Pilih Yang Berbeza',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.multipleChoice,
      requiresFourOptions: true,
      expectedAnswerFormat: 'Single option ID from >=4 items',
      interactionSummary: 'Identify the single item that does not belong.',
    ),
    BtxQuestionCapability(
      number: 6,
      typeId: 'identify_incorrect_statement',
      category: BtxQuestionCategory.selection,
      titleEn: 'Identify Incorrect Statement',
      titleMs: 'Kenal Pasti Pernyataan Salah',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.multipleChoice,
      requiresFourOptions: true,
      expectedAnswerFormat: 'Single option ID from >=4 statements',
      interactionSummary: 'Select the false or flawed statement among 4.',
    ),
    BtxQuestionCapability(
      number: 7,
      typeId: 'scenario_based',
      category: BtxQuestionCategory.selection,
      titleEn: 'Scenario Based',
      titleMs: 'Berasaskan Senario',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.multipleChoice,
      requiresFourOptions: true,
      expectedAnswerFormat: 'Single option ID from >=4 scenario actions',
      interactionSummary: 'Read real-world scenario and choose best action.',
    ),
    BtxQuestionCapability(
      number: 8,
      typeId: 'assertion_reason',
      category: BtxQuestionCategory.selection,
      titleEn: 'Assertion & Reason',
      titleMs: 'Pernyataan & Sebab',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.multipleChoice,
      requiresFourOptions: true,
      expectedAnswerFormat: 'Single option ID ("A"–"D") evaluating Assertion + Reason',
      interactionSummary: 'Judge Assertion and Reason with interactive True/False toggles.',
    ),
    BtxQuestionCapability(
      number: 63,
      typeId: 'assertion_reason_mcq',
      category: BtxQuestionCategory.selection,
      titleEn: 'Assertion & Reason (4 Choices)',
      titleMs: 'Pernyataan & Sebab (4 Pilihan)',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.multipleChoice,
      requiresFourOptions: true,
      expectedAnswerFormat: 'Single option ID ("A"–"D") evaluating Assertion + Reason cards',
      interactionSummary: 'Read Assertion & Reason cards and pick from 4 conclusion choices.',
    ),

    // ── CATEGORY B — MATCHING AND ORDERING (9–15) ───────────────────────────
    BtxQuestionCapability(
      number: 9,
      typeId: 'matching',
      category: BtxQuestionCategory.matchingAndOrdering,
      titleEn: 'Matching Pairs',
      titleMs: 'Padanan Pasangan',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.matching,
      expectedAnswerFormat: 'Map<String, String> of left item -> right item',
      interactionSummary: 'Pair each left item with its matching right item.',
    ),
    BtxQuestionCapability(
      number: 10,
      typeId: 'drag_to_match',
      category: BtxQuestionCategory.matchingAndOrdering,
      titleEn: 'Drag to Match',
      titleMs: 'Seret untuk Padan',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.dragAndDrop,
      expectedAnswerFormat: 'Map<String, String> or ordered slot mapping',
      interactionSummary: 'Drag/assign items into their matching target slots.',
    ),
    BtxQuestionCapability(
      number: 11,
      typeId: 'sentence_ordering',
      category: BtxQuestionCategory.matchingAndOrdering,
      titleEn: 'Sentence Ordering',
      titleMs: 'Susun Ayat',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.sentenceOrdering,
      expectedAnswerFormat: 'Ordered List<String> of sentence segments',
      interactionSummary: 'Reorder scrambled words/clauses into a valid sentence.',
    ),
    BtxQuestionCapability(
      number: 12,
      typeId: 'paragraph_ordering',
      category: BtxQuestionCategory.matchingAndOrdering,
      titleEn: 'Paragraph Ordering',
      titleMs: 'Susun Perenggan',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.ordering,
      expectedAnswerFormat: 'Ordered List<String> of paragraphs',
      interactionSummary: 'Arrange scrambled paragraphs in logical sequence.',
    ),
    BtxQuestionCapability(
      number: 13,
      typeId: 'process_sequencing',
      category: BtxQuestionCategory.matchingAndOrdering,
      titleEn: 'Process Sequencing',
      titleMs: 'Turutan Proses',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.processOrdering,
      expectedAnswerFormat: 'Ordered List<String> of process steps',
      interactionSummary: 'Order step-by-step workflow or engineering stages.',
    ),
    BtxQuestionCapability(
      number: 14,
      typeId: 'ranking',
      category: BtxQuestionCategory.matchingAndOrdering,
      titleEn: 'Ranking',
      titleMs: 'Penarafan / Susunan Keutamaan',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.ordering,
      expectedAnswerFormat: 'Ordered List<String> from highest to lowest',
      interactionSummary: 'Rank items by magnitude, priority, or chronology.',
    ),
    BtxQuestionCapability(
      number: 15,
      typeId: 'categorization',
      category: BtxQuestionCategory.matchingAndOrdering,
      titleEn: 'Categorization',
      titleMs: 'Pengkategorian',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.dragAndDrop,
      expectedAnswerFormat: 'Map<String, String> item -> category bucket',
      interactionSummary: 'Assign each item into the correct category bucket.',
    ),

    // ── CATEGORY C — COMPLETION-BASED (16–21) ───────────────────────────────
    BtxQuestionCapability(
      number: 16,
      typeId: 'fill_in_blank',
      category: BtxQuestionCategory.completion,
      titleEn: 'Fill in the Blank',
      titleMs: 'Isi Tempat Kosong',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.fillInBlank,
      expectedAnswerFormat: 'String or List<String> accepted text answers',
      interactionSummary: 'Type the missing term or value.',
    ),
    BtxQuestionCapability(
      number: 17,
      typeId: 'cloze_passage',
      category: BtxQuestionCategory.completion,
      titleEn: 'Cloze Passage',
      titleMs: 'Petikan Cloze',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.fillInBlank,
      expectedAnswerFormat: 'Comma-separated or ordered blank answer string',
      interactionSummary: 'Complete missing words inside a contextual passage using a word bank.',
    ),
    BtxQuestionCapability(
      number: 64,
      typeId: 'cloze_type',
      category: BtxQuestionCategory.completion,
      titleEn: 'Cloze Passage (Type-In)',
      titleMs: 'Petikan Cloze (Taip)',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.fillInBlank,
      expectedAnswerFormat: 'Ordered free-typed blank answer strings',
      interactionSummary: 'Type missing words directly into inline blanks inside a passage.',
    ),
    BtxQuestionCapability(
      number: 18,
      typeId: 'sentence_completion',
      category: BtxQuestionCategory.completion,
      titleEn: 'Sentence Completion',
      titleMs: 'Lengkapkan Ayat',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.fillInBlank,
      expectedAnswerFormat: 'Accepted phrase string(s)',
      interactionSummary: 'Type the missing phrase to complete the sentence.',
    ),
    BtxQuestionCapability(
      number: 19,
      typeId: 'equation_completion',
      category: BtxQuestionCategory.completion,
      titleEn: 'Equation Completion',
      titleMs: 'Lengkapkan Persamaan',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.mathResponse,
      expectedAnswerFormat: 'Missing formula/variable expression string',
      interactionSummary: 'Complete the missing part of a mathematical equation.',
    ),
    BtxQuestionCapability(
      number: 20,
      typeId: 'code_completion',
      category: BtxQuestionCategory.completion,
      titleEn: 'Code Completion',
      titleMs: 'Lengkapkan Kod',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.fillInBlank,
      expectedAnswerFormat: 'Missing code token/expression string',
      interactionSummary: 'Fill in the missing code statement.',
    ),
    BtxQuestionCapability(
      number: 21,
      typeId: 'diagram_completion',
      category: BtxQuestionCategory.completion,
      titleEn: 'Diagram Completion',
      titleMs: 'Lengkapkan Rajah',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.diagramQuestion,
      expectedAnswerFormat: 'Map<String, String> of diagram slot -> label',
      interactionSummary: 'Assign labels to missing diagram slots.',
    ),

    // ── CATEGORY D — VISUAL-BASED (22–28) ───────────────────────────────────
    BtxQuestionCapability(
      number: 22,
      typeId: 'image_identification',
      category: BtxQuestionCategory.visual,
      titleEn: 'Image Identification',
      titleMs: 'Kenal Pasti Gambar',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.imageQuestion,
      requiresFourOptions: true,
      requiresMediaAsset: true,
      expectedAnswerFormat: 'Option ID matching options[].id with valid mediaUrl',
      interactionSummary: 'Inspect image/diagram and pick matching answer.',
    ),
    BtxQuestionCapability(
      number: 23,
      typeId: 'image_selection',
      category: BtxQuestionCategory.visual,
      titleEn: 'Image Selection',
      titleMs: 'Pilihan Gambar',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.imageSelection,
      requiresFourOptions: true,
      requiresMediaAsset: true,
      expectedAnswerFormat: 'Option ID referencing >=4 image options',
      interactionSummary: 'Select the correct image card from visual grid.',
    ),
    BtxQuestionCapability(
      number: 24,
      typeId: 'image_labelling',
      category: BtxQuestionCategory.visual,
      titleEn: 'Image Labelling',
      titleMs: 'Melabel Gambar',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.diagramQuestion,
      expectedAnswerFormat: 'Map<String, String> of diagram part -> label',
      interactionSummary: 'Match labels to parts of a visual diagram.',
    ),
    BtxQuestionCapability(
      number: 65,
      typeId: 'image_labelling_type',
      category: BtxQuestionCategory.visual,
      titleEn: 'Image Labelling (Type-In)',
      titleMs: 'Melabel Gambar (Taip)',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.diagramQuestion,
      expectedAnswerFormat: 'Map<String, String> of diagram part -> typed label',
      interactionSummary: 'Type the correct label directly for each numbered pin on a diagram.',
    ),
    BtxQuestionCapability(
      number: 25,
      typeId: 'hotspot_identification',
      category: BtxQuestionCategory.visual,
      titleEn: 'Hotspot Identification',
      titleMs: 'Kenal Pasti Titik Panas',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.diagramQuestion,
      expectedAnswerFormat: 'Target label/region ID in diagram',
      interactionSummary: 'Identify the target region on a diagram.',
    ),
    BtxQuestionCapability(
      number: 26,
      typeId: 'find_difference',
      category: BtxQuestionCategory.visual,
      titleEn: 'Find the Difference',
      titleMs: 'Cari Perbezaan',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.multipleChoice,
      requiresFourOptions: true,
      expectedAnswerFormat: 'Option ID describing the difference',
      interactionSummary: 'Compare visuals and identify the key difference.',
    ),
    BtxQuestionCapability(
      number: 27,
      typeId: 'graph_interpretation',
      category: BtxQuestionCategory.visual,
      titleEn: 'Graph Interpretation',
      titleMs: 'Tafsiran Graf',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.imageQuestion,
      requiresFourOptions: true,
      expectedAnswerFormat: 'Option ID or numeric reading from graph',
      interactionSummary: 'Read values/trends from chart or waveform.',
    ),
    BtxQuestionCapability(
      number: 28,
      typeId: 'diagram_comparison',
      category: BtxQuestionCategory.visual,
      titleEn: 'Diagram Comparison',
      titleMs: 'Perbandingan Rajah',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.multipleChoice,
      requiresFourOptions: true,
      expectedAnswerFormat: 'Option ID comparing two diagrams',
      interactionSummary: 'Compare two engineering or CS diagrams.',
    ),

    // ── CATEGORY E — MATHEMATICS AND ENGINEERING (29–35) ────────────────────
    BtxQuestionCapability(
      number: 29,
      typeId: 'numerical',
      category: BtxQuestionCategory.mathAndEngineering,
      titleEn: 'Numerical Answer',
      titleMs: 'Jawapan Berangka',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.mathResponse,
      expectedAnswerFormat: 'Numeric value + optional numericTolerance & unit',
      interactionSummary: 'Enter calculated number graded within tolerance.',
    ),
    BtxQuestionCapability(
      number: 30,
      typeId: 'show_your_working',
      category: BtxQuestionCategory.mathAndEngineering,
      titleEn: 'Show Your Working',
      titleMs: 'Tunjukkan Jalan Kerja',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.shortAnswer,
      expectedAnswerFormat: 'Step-by-step calculation text + rubric keywords',
      interactionSummary: 'Enter steps; evaluated by key milestones & model steps.',
    ),
    BtxQuestionCapability(
      number: 62,
      typeId: 'structured_problem_solving',
      category: BtxQuestionCategory.mathAndEngineering,
      titleEn: 'Info, Formula & Calculate',
      titleMs: 'Maklumat, Formula & Kira',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.mathResponse,
      expectedAnswerFormat:
          'Extracted given variables + formula + calculated numeric answer & unit',
      interactionSummary:
          'Extract given info from the question, write the formula, and calculate the final answer.',
    ),
    BtxQuestionCapability(
      number: 31,
      typeId: 'formula_selection',
      category: BtxQuestionCategory.mathAndEngineering,
      titleEn: 'Formula Selection',
      titleMs: 'Pemilihan Formula',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.multipleChoice,
      requiresFourOptions: true,
      expectedAnswerFormat: 'Option ID from >=4 candidate formulas',
      interactionSummary: 'Choose the right formula for the physical scenario.',
    ),
    BtxQuestionCapability(
      number: 32,
      typeId: 'unit_conversion',
      category: BtxQuestionCategory.mathAndEngineering,
      titleEn: 'Unit Conversion',
      titleMs: 'Penukaran Unit',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.mathResponse,
      expectedAnswerFormat: 'Converted numeric value + unit + tolerance',
      interactionSummary: 'Convert measurement to target unit accurately.',
    ),
    BtxQuestionCapability(
      number: 33,
      typeId: 'equation_balancing',
      category: BtxQuestionCategory.mathAndEngineering,
      titleEn: 'Equation Balancing',
      titleMs: 'Pengimbangan Persamaan',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.mathResponse,
      expectedAnswerFormat: 'Balanced coefficient/expression string',
      interactionSummary: 'Complete coefficients to balance an equation.',
    ),
    BtxQuestionCapability(
      number: 34,
      typeId: 'fault_diagnosis',
      category: BtxQuestionCategory.mathAndEngineering,
      titleEn: 'Fault Diagnosis',
      titleMs: 'Diagnosis Kerosakan',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.multipleChoice,
      requiresFourOptions: true,
      expectedAnswerFormat: 'Option ID identifying the root fault',
      interactionSummary: 'Diagnose circuit/system fault from symptoms.',
    ),
    BtxQuestionCapability(
      number: 35,
      typeId: 'simulation_based',
      category: BtxQuestionCategory.mathAndEngineering,
      titleEn: 'Simulation Based',
      titleMs: 'Berasaskan Simulasi',
      supportState: QuestionSupportState.fullySupported,
      expectedAnswerFormat: 'Interactive parameter simulation state',
      interactionSummary:
          'Adjust circuit sliders to compute live I = V/R and P = V*I outputs.',
    ),

    // ── CATEGORY F — PROGRAMMING AND COMPUTER SCIENCE (36–46) ───────────────
    BtxQuestionCapability(
      number: 36,
      typeId: 'predict_output',
      category: BtxQuestionCategory.programming,
      titleEn: 'Predict Output',
      titleMs: 'Ramal Output',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.fillInBlank,
      expectedAnswerFormat: 'Exact or normalized expected output string',
      interactionSummary: 'Read code/pseudocode and type the exact output.',
    ),
    BtxQuestionCapability(
      number: 37,
      typeId: 'find_bug',
      category: BtxQuestionCategory.programming,
      titleEn: 'Find the Bug',
      titleMs: 'Cari Ralat (Bug)',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.multipleChoice,
      requiresFourOptions: true,
      expectedAnswerFormat: 'Option ID identifying the buggy line/cause',
      interactionSummary: 'Inspect snippet and pick the bug from >=4 options.',
    ),
    BtxQuestionCapability(
      number: 38,
      typeId: 'code_ordering',
      category: BtxQuestionCategory.programming,
      titleEn: 'Code Ordering',
      titleMs: 'Susun Kod',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.processOrdering,
      expectedAnswerFormat: 'Ordered List<String> of code lines',
      interactionSummary: 'Reorder scrambled code lines into working logic.',
    ),
    BtxQuestionCapability(
      number: 39,
      typeId: 'code_tracing',
      category: BtxQuestionCategory.programming,
      titleEn: 'Code Tracing',
      titleMs: 'Jejak Kod (Trace Table)',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.matching,
      expectedAnswerFormat: 'Trace variable values per step (Map<String, String>)',
      interactionSummary: 'Track variable values step-by-step.',
    ),
    BtxQuestionCapability(
      number: 40,
      typeId: 'pseudocode_completion',
      category: BtxQuestionCategory.programming,
      titleEn: 'Pseudocode Completion',
      titleMs: 'Pelengkapan Pseudokod',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.pseudocodeBuilder,
      expectedAnswerFormat: 'List<String> of expected pseudocode statements',
      interactionSummary: 'Complete missing pseudocode statements and validate.',
    ),
    BtxQuestionCapability(
      number: 41,
      typeId: 'flowchart_builder',
      category: BtxQuestionCategory.programming,
      titleEn: 'Flowchart Builder',
      titleMs: 'Pembina Carta Alir',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.flowchartBuilder,
      expectedAnswerFormat: 'FlowchartGraph JSON (nodes, edges, ports, labels)',
      interactionSummary: 'Build & connect symbols with 4-direction orthogonal arrows.',
    ),
    BtxQuestionCapability(
      number: 42,
      typeId: 'code_to_flowchart',
      category: BtxQuestionCategory.programming,
      titleEn: 'Code to Flowchart',
      titleMs: 'Kod ke Carta Alir',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.flowchartBuilder,
      expectedAnswerFormat: 'FlowchartGraph JSON matching source code logic',
      interactionSummary: 'Convert given code into a valid interactive flowchart.',
    ),
    BtxQuestionCapability(
      number: 43,
      typeId: 'flowchart_to_pseudocode',
      category: BtxQuestionCategory.programming,
      titleEn: 'Flowchart to Pseudocode',
      titleMs: 'Carta Alir ke Pseudokod',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.pseudocodeBuilder,
      expectedAnswerFormat: 'Structured pseudocode matching starterFlowchart',
      interactionSummary: 'Read flowchart graph and write structured pseudocode.',
    ),
    BtxQuestionCapability(
      number: 44,
      typeId: 'pseudocode_to_flowchart',
      category: BtxQuestionCategory.programming,
      titleEn: 'Pseudocode to Flowchart',
      titleMs: 'Pseudokod ke Carta Alir',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.flowchartBuilder,
      expectedAnswerFormat: 'FlowchartGraph JSON matching given pseudocode',
      interactionSummary: 'Convert pseudocode into a connected flowchart.',
    ),
    BtxQuestionCapability(
      number: 45,
      typeId: 'flowchart_error_correction',
      category: BtxQuestionCategory.programming,
      titleEn: 'Flowchart Error Correction',
      titleMs: 'Pembetulan Ralat Carta Alir',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.flowchartBuilder,
      expectedAnswerFormat: 'Corrected FlowchartGraph JSON',
      interactionSummary: 'Fix wrong arrows, labels, or symbol order on canvas.',
    ),
    BtxQuestionCapability(
      number: 46,
      typeId: 'block_based_programming',
      category: BtxQuestionCategory.programming,
      titleEn: 'Block-Based Programming',
      titleMs: 'Pengaturcaraan Berasaskan Blok',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.processOrdering,
      expectedAnswerFormat: 'Ordered List<String> of logic blocks',
      interactionSummary: 'Arrange logic blocks into an executable sequence.',
    ),
    BtxQuestionCapability(
      number: 66,
      typeId: 'code_write_run',
      category: BtxQuestionCategory.programming,
      titleEn: 'Write & Run Code',
      titleMs: 'Tulis & Jalankan Kod',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.codeQuestion,
      expectedAnswerFormat: 'Source code whose executed stdout matches expected output',
      interactionSummary: 'Write or fix C/Arduino/Python code, run it live, inspect red error lines, and verify console output.',
    ),

    // ── CATEGORY G — AUDIO AND VIDEO (47–51) ────────────────────────────────
    BtxQuestionCapability(
      number: 47,
      typeId: 'audio_listening',
      category: BtxQuestionCategory.audioAndVideo,
      titleEn: 'Audio Listening',
      titleMs: 'Pendengaran Audio',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.audioQuestion,
      requiresFourOptions: true,
      requiresMediaAsset: true,
      expectedAnswerFormat: 'Option ID with valid local/remote audioUrl',
      interactionSummary: 'Play audio clip and answer comprehension question.',
    ),
    BtxQuestionCapability(
      number: 48,
      typeId: 'video_comprehension',
      category: BtxQuestionCategory.audioAndVideo,
      titleEn: 'Video Comprehension',
      titleMs: 'Pemahaman Video',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.videoQuestion,
      requiresFourOptions: true,
      requiresMediaAsset: true,
      expectedAnswerFormat: 'Option ID with valid local/remote videoUrl',
      interactionSummary: 'Watch video clip and answer comprehension question.',
    ),
    BtxQuestionCapability(
      number: 49,
      typeId: 'speech_pronunciation',
      category: BtxQuestionCategory.audioAndVideo,
      titleEn: 'Speech Pronunciation',
      titleMs: 'Sebutan Pertuturan',
      supportState: QuestionSupportState.planned,
      expectedAnswerFormat: 'Deferred — self-practice only (no ASR scoring)',
      interactionSummary:
          'PLANNED / DEFERRED: Practice speaking aloud; automatic speech scoring is deferred.',
    ),
    BtxQuestionCapability(
      number: 50,
      typeId: 'transcription',
      category: BtxQuestionCategory.audioAndVideo,
      titleEn: 'Audio Transcription',
      titleMs: 'Transkripsi Audio',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.audioQuestion,
      requiresMediaAsset: true,
      expectedAnswerFormat: 'Expected transcript string with audioUrl',
      interactionSummary: 'Listen to audio and transcribe spoken text.',
    ),

    // ── CATEGORY H — OPEN-ENDED AND ADVANCED ASSESSMENT (52–61) ─────────────
    BtxQuestionCapability(
      number: 52,
      typeId: 'short_answer',
      category: BtxQuestionCategory.openEnded,
      titleEn: 'Short Answer',
      titleMs: 'Jawapan Pendek',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.shortAnswer,
      expectedAnswerFormat: 'Accepted keywords + model answer string',
      interactionSummary: 'Type concise answer checked against key concepts.',
    ),
    BtxQuestionCapability(
      number: 53,
      typeId: 'long_answer',
      category: BtxQuestionCategory.openEnded,
      titleEn: 'Long Answer / Essay',
      titleMs: 'Jawapan Panjang / Esei',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.longAnswer,
      expectedAnswerFormat: 'Rubric keywords + model answer (reviewable)',
      interactionSummary: 'Write structured paragraph graded by rubric + review.',
    ),
    BtxQuestionCapability(
      number: 54,
      typeId: 'explain_why',
      category: BtxQuestionCategory.openEnded,
      titleEn: 'Explain Why',
      titleMs: 'Terangkan Mengapa',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.shortAnswer,
      expectedAnswerFormat: 'Key causal keywords + explanation rubric',
      interactionSummary: 'Provide reasoning; checked against causal keywords.',
    ),
    BtxQuestionCapability(
      number: 55,
      typeId: 'compare_contrast',
      category: BtxQuestionCategory.openEnded,
      titleEn: 'Compare & Contrast',
      titleMs: 'Banding & Beza',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.longAnswer,
      expectedAnswerFormat: 'Comparison criteria keywords + model answer',
      interactionSummary: 'Compare similarities and differences between concepts.',
    ),
    BtxQuestionCapability(
      number: 56,
      typeId: 'case_study',
      category: BtxQuestionCategory.openEnded,
      titleEn: 'Case Study',
      titleMs: 'Kajian Kes',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.longAnswer,
      expectedAnswerFormat: 'Rubric criteria + model solution',
      interactionSummary: 'Analyze detailed case and submit written solution.',
    ),
    BtxQuestionCapability(
      number: 57,
      typeId: 'problem_solving',
      category: BtxQuestionCategory.openEnded,
      titleEn: 'Problem Solving',
      titleMs: 'Penyelesaian Masalah',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.longAnswer,
      expectedAnswerFormat: 'Working steps + key solution criteria',
      interactionSummary: 'Draft structured problem-solving response.',
    ),
    BtxQuestionCapability(
      number: 58,
      typeId: 'reflection',
      category: BtxQuestionCategory.openEnded,
      titleEn: 'Learning Reflection',
      titleMs: 'Refleksi Pembelajaran',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.longAnswer,
      expectedAnswerFormat: 'Self-reflection prompt (marked complete on submit)',
      interactionSummary: 'Reflect on understanding and key takeaways.',
    ),
    BtxQuestionCapability(
      number: 59,
      typeId: 'confidence_check',
      category: BtxQuestionCategory.openEnded,
      titleEn: 'Confidence Check',
      titleMs: 'Semakan Keyakinan',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.multipleChoice,
      requiresFourOptions: true,
      expectedAnswerFormat: 'Self-rated confidence option ID ("A"–"D")',
      interactionSummary: 'Rate confidence level across 4 clear tiers.',
    ),
    BtxQuestionCapability(
      number: 60,
      typeId: 'self_assessment',
      category: BtxQuestionCategory.openEnded,
      titleEn: 'Self Assessment',
      titleMs: 'Penilaian Kendiri',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.shortAnswer,
      expectedAnswerFormat: 'Self-check response + checklist reflection',
      interactionSummary: 'Evaluate own mastery against learning objectives.',
    ),
    BtxQuestionCapability(
      number: 61,
      typeId: 'peer_assessment',
      category: BtxQuestionCategory.openEnded,
      titleEn: 'Peer Assessment',
      titleMs: 'Penilaian Rakan Sebaya',
      supportState: QuestionSupportState.fullySupported,
      expectedAnswerFormat: 'Peer review rubric scores & comments',
      interactionSummary:
          'Review peer submission using rubric & sync feedback to lecturer.',
    ),
    BtxQuestionCapability(
      number: 67,
      typeId: 'weak_topic_check',
      category: BtxQuestionCategory.openEnded,
      titleEn: 'Weak Topic / Subtopic Check',
      titleMs: 'Semakan Topik Tidak Faham',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.shortAnswer,
      expectedAnswerFormat:
          'Selected weak subtopics list + optional confusion note',
      interactionSummary:
          'Student selects unclear chapters/subtopics to drive adaptive practice & alert lecturer.',
    ),
    BtxQuestionCapability(
      number: 68,
      typeId: 'subtopic_confidence',
      category: BtxQuestionCategory.openEnded,
      titleEn: 'Confidence per Subtopic',
      titleMs: 'Keyakinan Setiap Subtopik',
      supportState: QuestionSupportState.fullySupported,
      quizQuestionType: QuizQuestionType.shortAnswer,
      expectedAnswerFormat: 'Map of subtopic -> confidence rating (1..5)',
      interactionSummary:
          'Rate confidence (1-5) for each subtopic to personalize future quizzes and sync to lecturer.',
    ),
  ];

  static final Map<String, BtxQuestionCapability> _byTypeId = {
    for (final cap in allCapabilities) cap.typeId: cap,
  };

  static String normalizeTypeId(String raw) {
    final norm = raw.trim().toLowerCase().replaceAll('-', '_').replaceAll(' ', '_');
    switch (norm) {
      case 'mcq':
      case 'multiplechoice':
      case 'single_choice':
      case 'singlechoice':
        return 'multiple_choice';
      case 'multipleselection':
      case 'multiple_selection':
      case 'multiple_response':
      case 'multipleresponse':
        return 'multiple_select';
      case 'truefalse':
      case 'yes_no':
      case 'yesno':
        return 'true_false';
      case 'choosebestsentence':
        return 'choose_best_sentence';
      case 'draganddrop':
      case 'drag_and_drop':
      case 'drag_drop':
        return 'drag_to_match';
      case 'matching_pairs':
      case 'definition_matching':
      case 'matrix_grid':
        return 'matching';
      case 'ordering':
      case 'timeline_ordering':
        return 'process_sequencing';
      case 'sentenceordering':
      case 'sentence_reordering':
        return 'sentence_ordering';
      case 'classification':
        return 'categorization';
      case 'processordering':
      case 'process_ordering':
        return 'process_sequencing';
      case 'fillinblank':
      case 'fillintheblank':
      case 'fill_in_the_blank':
      case 'fill_blank':
      case 'vocabulary_context':
        return 'fill_in_blank';
      case 'multi_blank':
        return 'cloze_passage';
      case 'typeanswer':
      case 'type_answer':
      case 'error_correction':
      case 'translation':
      case 'grammar_check':
        return 'short_answer';
      case 'diagramquestion':
      case 'diagram_question':
        return 'image_labelling';
      case 'map_pin_drop':
        return 'hotspot_identification';
      case 'drawing_sketch':
        return 'diagram_completion';
      case 'codequestion':
      case 'code_question':
      case 'code_output_prediction':
        return 'predict_output';
      case 'code_debugging':
        return 'find_bug';
      case 'code_block_puzzle':
        return 'block_based_programming';
      case 'trace_table':
      case 'logic_gate_truth_table':
        return 'code_tracing';
      case 'sql_query':
        return 'code_completion';
      case 'equationcompletion':
      case 'formula_input':
        return 'equation_completion';
      case 'imagequestion':
      case 'image_question':
        return 'image_identification';
      case 'imageselection':
        return 'image_selection';
      case 'diagramlabelling':
      case 'diagram_labelling':
      case 'diagram_labeling':
        return 'image_labelling';
      case 'graph_plotting':
        return 'graph_interpretation';
      case 'mathresponse':
      case 'math_response':
      case 'numeric':
      case 'numerical_answer':
      case 'numerical_input':
      case 'scientific_notation':
      case 'matrix_input':
      case 'vector_direction':
        return 'numerical';
      case 'step_by_step_math':
        return 'show_your_working';
      case 'shortanswer':
        return 'short_answer';
      case 'longanswer':
      case 'essay':
        return 'long_answer';
      case 'case_study_response':
        return 'case_study';
      case 'audioquestion':
      case 'audio_question':
        return 'audio_listening';
      case 'videoquestion':
      case 'video_question':
        return 'video_comprehension';
      case 'flowchartbuilder':
      case 'flowchart_completion':
        return 'flowchart_builder';
      case 'pseudocodebuilder':
      case 'pseudocode_builder':
      case 'pseudocode_writing':
        return 'pseudocode_completion';
      default:
        return norm;
    }
  }

  static BtxQuestionCapability? lookup(String rawTypeId) {
    return _byTypeId[normalizeTypeId(rawTypeId)];
  }

  static bool isSupportedForRuntime(String rawTypeId) {
    final cap = lookup(rawTypeId);
    return cap != null && cap.isGeneratableByAi;
  }

  static int get totalCount => allCapabilities.length;

  static int countByState(QuestionSupportState state) =>
      allCapabilities.where((c) => c.supportState == state).length;

  static List<BtxQuestionCapability> byCategory(BtxQuestionCategory category) =>
      allCapabilities.where((c) => c.category == category).toList();
}

/// Metadata for a BTX v1.2.0 Extended Learning Capability (Part E & Part X).
class BtxExtendedCapability {
  final String capabilityId;
  final String version;
  final String titleEn;
  final String titleMs;
  final String status;
  final bool offlineCompatible;
  final String runtimeRequirements;
  final String fallbackBehaviour;

  const BtxExtendedCapability({
    required this.capabilityId,
    this.version = '1.2.0',
    required this.titleEn,
    required this.titleMs,
    this.status = 'Supported extension',
    required this.offlineCompatible,
    required this.runtimeRequirements,
    required this.fallbackBehaviour,
  });
}

/// Official BTX v1.2.0 Extended Capabilities Registry (8 Extensions).
class BtxExtendedCapabilityRegistry {
  static const String specVersion = '1.2.0';

  static const List<BtxExtendedCapability> allExtensions = [
    BtxExtendedCapability(
      capabilityId: 'scientific_calculator',
      titleEn: 'Scientific Calculator',
      titleMs: 'Kalkulator Saintifik',
      offlineCompatible: true,
      runtimeRequirements: 'MathExpressionEngine recursive-descent evaluator',
      fallbackBehaviour: 'Basic arithmetic keypad when restricted',
    ),
    BtxExtendedCapability(
      capabilityId: 'math_equation_editor',
      titleEn: 'Mathematical Equation Editor',
      titleMs: 'Editor Persamaan Matematik',
      offlineCompatible: true,
      runtimeRequirements: 'Structured expression palette + MathExpressionEngine',
      fallbackBehaviour: 'Plain structured expression text input',
    ),
    BtxExtendedCapability(
      capabilityId: 'code_block_puzzle',
      titleEn: 'Code Block Puzzle',
      titleMs: 'Teka-teki Blok Kod',
      offlineCompatible: true,
      runtimeRequirements: 'CodingBlockPuzzleWidget + CodeLabSandboxEngine',
      fallbackBehaviour: 'Reorderable code-block slot list',
    ),
    BtxExtendedCapability(
      capabilityId: 'codelab',
      titleEn: 'CodeLab',
      titleMs: 'Makmal Kod',
      offlineCompatible: true,
      runtimeRequirements:
          'CodeLabSandboxEngine (Python/JS/HTML/CSS/SQL/Pseudocode offline; C/C++ requires online runner)',
      fallbackBehaviour: 'Syntax structure validation when offline for compiled languages',
    ),
    BtxExtendedCapability(
      capabilityId: 'pseudocode_studio',
      titleEn: 'Pseudocode Studio',
      titleMs: 'Studio Pseudokod',
      offlineCompatible: true,
      runtimeRequirements: 'PseudocodeParser + PseudocodeEngine step interpreter',
      fallbackBehaviour: 'Monospaced pseudocode editor with syntax diagnostics',
    ),
    BtxExtendedCapability(
      capabilityId: 'flowchart_studio',
      titleEn: 'Flowchart Studio & Draw.io',
      titleMs: 'Studio Carta Alir & Draw.io',
      status: 'Supported extension, subject to compatibility',
      offlineCompatible: true,
      runtimeRequirements: 'FlowchartGraph + DrawioXmlConverter',
      fallbackBehaviour: 'Structured node/edge JSON representation',
    ),
    BtxExtendedCapability(
      capabilityId: 'simulation_tools',
      titleEn: 'Simulation Tools',
      titleMs: 'Alatan Simulasi',
      offlineCompatible: true,
      runtimeRequirements: 'Deterministic parameter-driven physics/circuit models',
      fallbackBehaviour: 'Formula-based numeric output readout',
    ),
    BtxExtendedCapability(
      capabilityId: 'advanced_assessment',
      titleEn: 'Advanced Assessment & Rubrics',
      titleMs: 'Penilaian Lanjutan & Rubrik',
      offlineCompatible: true,
      runtimeRequirements: 'QuizEvaluationEngine layered + rubric + peer review workflow',
      fallbackBehaviour: 'Local self-contained rubric & manual review queue',
    ),
    BtxExtendedCapability(
      capabilityId: 'cloudex_typography_system',
      titleEn: 'CloudeX Typography & Bilingual Hierarchy System',
      titleMs: 'Sistem Tipografi & Hierarki Dwibahasa CloudeX',
      offlineCompatible: true,
      runtimeRequirements:
          'TypographyService + FontRegistry + BilingualTextRenderer + MathExpressionRenderer',
      fallbackBehaviour:
          'System sans-serif / monospace fallback with preserved hierarchy',
    ),
  ];

  static BtxExtendedCapability? lookup(String capabilityId) {
    final norm = capabilityId.trim().toLowerCase();
    for (final ext in allExtensions) {
      if (ext.capabilityId == norm) return ext;
    }
    return null;
  }
}
