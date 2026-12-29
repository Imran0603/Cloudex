/**
 * CloudeX Web — Official 61-Type BTX Engine, Validator, Normalizer & Merge Planner
 * Mirrors `lib/models/btx_capability_registry.dart` and `lib/services/btx_package_service.dart`.
 */

export const BTX_61_TYPES = [
  // Selection (9)
  { id: 'multiple_choice', name: 'Multiple Choice', cat: 'selection', status: 'supported', family: 'selection' },
  { id: 'multiple_select', name: 'Multiple Select', cat: 'selection', status: 'supported', family: 'selection_multi' },
  { id: 'true_false', name: 'True / False', cat: 'selection', status: 'supported', family: 'selection' },
  { id: 'choose_best_sentence', name: 'Choose Best Sentence', cat: 'selection', status: 'supported', family: 'selection' },
  { id: 'odd_one_out', name: 'Odd One Out', cat: 'selection', status: 'supported', family: 'selection' },
  { id: 'identify_incorrect_statement', name: 'Identify Incorrect Statement', cat: 'selection', status: 'supported', family: 'selection' },
  { id: 'scenario_based', name: 'Scenario Based', cat: 'selection', status: 'supported', family: 'selection' },
  { id: 'assertion_reason', name: 'Assertion & Reason', cat: 'selection', status: 'supported', family: 'selection' },
  { id: 'assertion_reason_mcq', name: 'Assertion-Reason MCQ', cat: 'selection', status: 'supported', family: 'selection' },

  // Matching & Ordering (7)
  { id: 'matching', name: 'Matching Pairs', cat: 'matchingAndOrdering', status: 'supported', family: 'matching' },
  { id: 'drag_to_match', name: 'Drag to Match', cat: 'matchingAndOrdering', status: 'supported', family: 'matching' },
  { id: 'sentence_ordering', name: 'Sentence Ordering', cat: 'matchingAndOrdering', status: 'supported', family: 'ordering' },
  { id: 'paragraph_ordering', name: 'Paragraph Ordering', cat: 'matchingAndOrdering', status: 'supported', family: 'ordering' },
  { id: 'process_sequencing', name: 'Process Sequencing', cat: 'matchingAndOrdering', status: 'supported', family: 'ordering' },
  { id: 'ranking', name: 'Ranking', cat: 'matchingAndOrdering', status: 'supported', family: 'ordering' },
  { id: 'categorization', name: 'Categorization', cat: 'matchingAndOrdering', status: 'supported', family: 'categorization' },

  // Completion (7)
  { id: 'fill_in_blank', name: 'Fill in the Blank', cat: 'completion', status: 'supported', family: 'text_input' },
  { id: 'cloze_passage', name: 'Cloze Passage', cat: 'completion', status: 'supported', family: 'multi_blank' },
  { id: 'cloze_type', name: 'Cloze Passage (Type)', cat: 'completion', status: 'supported', family: 'text_input' },
  { id: 'sentence_completion', name: 'Sentence Completion', cat: 'completion', status: 'supported', family: 'text_input' },
  { id: 'equation_completion', name: 'Equation Completion', cat: 'completion', status: 'supported', family: 'math_input' },
  { id: 'code_completion', name: 'Code Completion', cat: 'completion', status: 'supported', family: 'code_input' },
  { id: 'diagram_completion', name: 'Diagram Completion', cat: 'completion', status: 'supported', family: 'visual_input' },

  // Visual (8)
  { id: 'image_identification', name: 'Image Identification', cat: 'visual', status: 'supported', family: 'visual_selection' },
  { id: 'image_selection', name: 'Image Selection', cat: 'visual', status: 'supported', family: 'visual_selection' },
  { id: 'image_labelling', name: 'Image Labelling', cat: 'visual', status: 'supported', family: 'matching' },
  { id: 'image_labelling_type', name: 'Image Labelling (Type)', cat: 'visual', status: 'supported', family: 'text_input' },
  { id: 'hotspot_identification', name: 'Hotspot Identification', cat: 'visual', status: 'supported', family: 'hotspot' },
  { id: 'find_difference', name: 'Find the Difference', cat: 'visual', status: 'supported', family: 'hotspot' },
  { id: 'graph_interpretation', name: 'Graph Interpretation', cat: 'visual', status: 'supported', family: 'selection' },
  { id: 'diagram_comparison', name: 'Diagram Comparison', cat: 'visual', status: 'supported', family: 'selection' },

  // Math & Engineering (8)
  { id: 'numerical', name: 'Numerical Answer', cat: 'mathAndEngineering', status: 'supported', family: 'numerical' },
  { id: 'show_your_working', name: 'Show Your Working', cat: 'mathAndEngineering', status: 'supported', family: 'subjective' },
  { id: 'structured_problem_solving', name: 'Structured Problem Solving', cat: 'mathAndEngineering', status: 'supported', family: 'subjective' },
  { id: 'formula_selection', name: 'Formula Selection', cat: 'mathAndEngineering', status: 'supported', family: 'selection' },
  { id: 'unit_conversion', name: 'Unit Conversion', cat: 'mathAndEngineering', status: 'supported', family: 'numerical' },
  { id: 'equation_balancing', name: 'Equation Balancing', cat: 'mathAndEngineering', status: 'supported', family: 'math_input' },
  { id: 'fault_diagnosis', name: 'Fault Diagnosis', cat: 'mathAndEngineering', status: 'supported', family: 'selection' },
  { id: 'simulation_based', name: 'Simulation Based', cat: 'mathAndEngineering', status: 'supported', family: 'interactive_sim' },

  // Programming (12)
  { id: 'predict_output', name: 'Predict Code Output', cat: 'programming', status: 'supported', family: 'code_input' },
  { id: 'find_bug', name: 'Find the Bug', cat: 'programming', status: 'supported', family: 'code_input' },
  { id: 'code_ordering', name: 'Code Ordering', cat: 'programming', status: 'supported', family: 'ordering' },
  { id: 'code_tracing', name: 'Code Tracing', cat: 'programming', status: 'supported', family: 'code_input' },
  { id: 'pseudocode_completion', name: 'Pseudocode Completion', cat: 'programming', status: 'supported', family: 'code_input' },
  { id: 'flowchart_builder', name: 'Flowchart Builder', cat: 'programming', status: 'supported', family: 'ordering' },
  { id: 'code_to_flowchart', name: 'Code to Flowchart', cat: 'programming', status: 'supported', family: 'selection' },
  { id: 'flowchart_to_pseudocode', name: 'Flowchart to Pseudocode', cat: 'programming', status: 'supported', family: 'code_input' },
  { id: 'pseudocode_to_flowchart', name: 'Pseudocode to Flowchart', cat: 'programming', status: 'supported', family: 'ordering' },
  { id: 'flowchart_error_correction', name: 'Flowchart Error Correction', cat: 'programming', status: 'supported', family: 'code_input' },
  { id: 'block_based_programming', name: 'Block-Based Programming', cat: 'programming', status: 'supported', family: 'ordering' },
  { id: 'code_write_run', name: 'Code Write & Test', cat: 'programming', status: 'supported', family: 'code_input' },

  // Audio & Video (5)
  { id: 'audio_listening', name: 'Audio Listening', cat: 'audioAndVideo', status: 'supported', family: 'media_selection' },
  { id: 'video_comprehension', name: 'Video Comprehension', cat: 'audioAndVideo', status: 'supported', family: 'media_selection' },
  { id: 'speech_pronunciation', name: 'Speech Pronunciation', cat: 'audioAndVideo', status: 'deferred', family: 'deferred_asr' },
  { id: 'transcription', name: 'Audio Transcription', cat: 'audioAndVideo', status: 'supported', family: 'text_input' },
  { id: 'video_timestamp_identification', name: 'Video Timestamp ID', cat: 'audioAndVideo', status: 'supported', family: 'text_input' },

  // Open-Ended & Assessment (12)
  { id: 'short_answer', name: 'Short Answer', cat: 'openEnded', status: 'supported', family: 'subjective' },
  { id: 'long_answer', name: 'Long Answer / Essay', cat: 'openEnded', status: 'supported', family: 'subjective' },
  { id: 'explain_why', name: 'Explain Why', cat: 'openEnded', status: 'supported', family: 'subjective' },
  { id: 'compare_contrast', name: 'Compare & Contrast', cat: 'openEnded', status: 'supported', family: 'subjective' },
  { id: 'case_study', name: 'Case Study Response', cat: 'openEnded', status: 'supported', family: 'subjective' },
  { id: 'problem_solving', name: 'Problem Solving', cat: 'openEnded', status: 'supported', family: 'subjective' },
  { id: 'reflection', name: 'Reflection', cat: 'openEnded', status: 'supported', family: 'subjective' },
  { id: 'confidence_check', name: 'Confidence Check', cat: 'openEnded', status: 'supported', family: 'rating' },
  { id: 'self_assessment', name: 'Self Assessment', cat: 'openEnded', status: 'supported', family: 'rating' },
  { id: 'peer_assessment', name: 'Peer Assessment', cat: 'openEnded', status: 'supported', family: 'subjective' },
  { id: 'weak_topic_check', name: 'Weak Topic / Subtopic Check', cat: 'openEnded', status: 'supported', family: 'rating' },
  { id: 'subtopic_confidence', name: 'Confidence per Subtopic', cat: 'openEnded', status: 'supported', family: 'rating' },
];

export const BTX_TYPE_MAP = Object.fromEntries(BTX_61_TYPES.map((t) => [t.id, t]));

export const BTX_TYPE_ALIASES = {
  mcq: 'multiple_choice',
  multiplechoice: 'multiple_choice',
  single_choice: 'multiple_choice',
  singlechoice: 'multiple_choice',
  multipleselection: 'multiple_select',
  multiple_selection: 'multiple_select',
  multiple_response: 'multiple_select',
  multipleresponse: 'multiple_select',
  truefalse: 'true_false',
  yes_no: 'true_false',
  yesno: 'true_false',
  choosebestsentence: 'choose_best_sentence',
  draganddrop: 'drag_to_match',
  drag_and_drop: 'drag_to_match',
  drag_drop: 'drag_to_match',
  matching_pairs: 'matching',
  definition_matching: 'matching',
  matrix_grid: 'matching',
  ordering: 'process_sequencing',
  timeline_ordering: 'process_sequencing',
  processordering: 'process_sequencing',
  process_ordering: 'process_sequencing',
  sentenceordering: 'sentence_ordering',
  sentence_reordering: 'sentence_ordering',
  classification: 'categorization',
  fillinblank: 'fill_in_blank',
  fillintheblank: 'fill_in_blank',
  fill_in_the_blank: 'fill_in_blank',
  fill_blank: 'fill_in_blank',
  multi_blank: 'cloze_passage',
  typeanswer: 'short_answer',
  type_answer: 'short_answer',
  translation: 'short_answer',
  error_correction: 'find_bug',
  grammar_check: 'identify_incorrect_statement',
  vocabulary_context: 'choose_best_sentence',
  diagramquestion: 'image_labelling',
  diagram_question: 'image_labelling',
  diagramlabelling: 'image_labelling',
  diagram_labelling: 'image_labelling',
  diagram_labeling: 'image_labelling',
  map_pin_drop: 'hotspot_identification',
  drawing_sketch: 'diagram_completion',
  codequestion: 'predict_output',
  code_question: 'predict_output',
  code_output_prediction: 'predict_output',
  code_debugging: 'find_bug',
  code_block_puzzle: 'block_based_programming',
  code_trace: 'code_tracing',
  trace_table: 'code_tracing',
  logic_gate_truth_table: 'code_tracing',
  sql_query: 'code_completion',
  equationcompletion: 'equation_completion',
  formula_input: 'equation_completion',
  imagequestion: 'image_identification',
  image_question: 'image_identification',
  imageselection: 'image_selection',
  graph_plotting: 'graph_interpretation',
  mathresponse: 'numerical',
  math_response: 'numerical',
  numeric: 'numerical',
  numerical_answer: 'numerical',
  numerical_input: 'numerical',
  scientific_notation: 'numerical',
  matrix_input: 'numerical',
  vector_direction: 'numerical',
  step_by_step_math: 'show_your_working',
  shortanswer: 'short_answer',
  longanswer: 'long_answer',
  essay: 'long_answer',
  case_study_response: 'case_study',
  audioquestion: 'audio_listening',
  audio_question: 'audio_listening',
  videoquestion: 'video_comprehension',
  video_question: 'video_comprehension',
  flowchartbuilder: 'flowchart_builder',
  flowchart_completion: 'flowchart_builder',
  pseudocodebuilder: 'pseudocode_completion',
  pseudocode_builder: 'pseudocode_completion',
  pseudocode_writing: 'pseudocode_completion',
};

export function normalizeBtxType(rawType) {
  const norm = String(rawType || 'multiple_choice')
    .trim()
    .toLowerCase()
    .replace(/[-\s]+/g, '_');
  if (BTX_TYPE_MAP[norm]) return norm;
  if (BTX_TYPE_ALIASES[norm]) return BTX_TYPE_ALIASES[norm];
  const compact = norm.replace(/_/g, '');
  if (BTX_TYPE_ALIASES[compact]) return BTX_TYPE_ALIASES[compact];
  return null;
}

export function getSampleQuestionForType(typeId) {
  const REAL_DEMO_BANK = {
  multiple_choice: {
    qEn: 'Which data structure operates strictly on the LIFO (Last-In, First-Out) principle?',
    qMs: 'Struktur data manakah yang beroperasi mengikut prinsip LIFO (Last-In, First-Out)?',
    options: [
      { en: 'Stack (Push & Pop from the top)', ms: 'Stack / Tindanan (Push & Pop dari atas)' },
      { en: 'Queue (FIFO from front to rear)', ms: 'Queue / Barisan (FIFO dari hadapan ke belakang)' },
      { en: 'Singly Linked List (Node pointers)', ms: 'Senarai Berpaut Tunggal (Penunjuk nod)' },
      { en: 'Binary Search Tree (Hierarchical nodes)', ms: 'Pokok Carian Perduaan (Nod hierarki)' },
    ],
    correctIndex: 0,
    expEn: 'A Stack always removes the most recently inserted element first (LIFO).',
    expMs: 'Stack sentiasa mengeluarkan elemen yang paling akhir dimasukkan terlebih dahulu (LIFO).',
  },
  multiple_select: {
    qEn: 'Select ALL protocols that operate at the Application Layer (Layer 7) of the OSI model.',
    qMs: 'Pilih SEMUA protokol yang beroperasi pada Lapisan Aplikasi (Layer 7) model OSI.',
    options: [
      { en: 'HTTPS (Hypertext Transfer Protocol Secure)', ms: 'HTTPS (Protokol Pemindahan Hiperteks Selamat)' },
      { en: 'DNS (Domain Name System)', ms: 'DNS (Sistem Nama Domain)' },
      { en: 'IPv4 (Internet Protocol Version 4)', ms: 'IPv4 (Protokol Internet Versi 4)' },
      { en: 'Ethernet (IEEE 802.3 Data Link)', ms: 'Ethernet (Pautan Data IEEE 802.3)' },
    ],
    correctIndices: [0, 1],
    expEn: 'HTTPS and DNS are Layer 7 Application protocols; IPv4 is Layer 3 and Ethernet is Layer 2.',
    expMs: 'HTTPS dan DNS ialah protokol Lapisan 7; IPv4 berada di Lapisan 3 dan Ethernet di Lapisan 2.',
  },
  true_false: {
    qEn: 'In Ohm\'s Law ($V = I \\times R$), doubling the resistance while keeping voltage constant will cut the electric current in half.',
    qMs: 'Dalam Hukum Ohm ($V = I \\times R$), menggandakan rintangan sambil mengekalkan voltan malar akan mengurangkan arus elektrik kepada separuh.',
    options: [
      { en: 'True', ms: 'Benar' },
      { en: 'False', ms: 'Palsu' },
    ],
    correctIndex: 0,
    expEn: 'Since $I = V / R$, current is inversely proportional to resistance when voltage is constant.',
    expMs: 'Kerana $I = V / R$, arus berkadar songsang dengan rintangan apabila voltan malar.',
  },
  choose_best_sentence: {
    qEn: 'Choose the most accurate technical statement describing Cloud Auto-Scaling.',
    qMs: 'Pilih ayat teknikal paling tepat yang menerangkan Auto-Scaling Awan.',
    options: [
      { en: 'Auto-scaling dynamically adjusts compute instances based on real-time traffic demand.', ms: 'Auto-scaling melaras sumber pengkomputeran secara dinamik mengikut permintaan trafik masa nyata.' },
      { en: 'Auto-scaling permanently doubles server storage every midnight regardless of usage.', ms: 'Auto-scaling menggandakan storan pelayan setiap tengah malam tanpa mengira penggunaan.' },
      { en: 'Auto-scaling replaces the need for authentication and firewall rules.', ms: 'Auto-scaling menggantikan keperluan pengesahan dan tembok api.' },
      { en: 'Auto-scaling only works when servers are powered off manually.', ms: 'Auto-scaling hanya berfungsi apabila pelayan dimatikan secara manual.' },
    ],
    correctIndex: 0,
    expEn: 'Auto-scaling automatically scales compute capacity up during spikes and down during idle periods.',
    expMs: 'Auto-scaling menaikkan kapasiti secara automatik semasa beban tinggi dan menurunkannya semasa trafik rendah.',
  },
  odd_one_out: {
    qEn: 'Which of the following is the ODD ONE OUT among relational database management systems (RDBMS)?',
    qMs: 'Antara berikut, yang manakah TERKECUALI (bukan sistem pangkalan data hubungan / RDBMS)?',
    options: [
      { en: 'PostgreSQL', ms: 'PostgreSQL' },
      { en: 'MySQL', ms: 'MySQL' },
      { en: 'MongoDB (Document NoSQL)', ms: 'MongoDB (NoSQL Dokumen)' },
      { en: 'SQLite', ms: 'SQLite' },
    ],
    correctIndex: 2,
    expEn: 'MongoDB is a document-oriented NoSQL database, whereas PostgreSQL, MySQL, and SQLite are relational (SQL) databases.',
    expMs: 'MongoDB ialah pangkalan data NoSQL berorientasikan dokumen, manakala yang lain ialah RDBMS berasaskan SQL.',
  },
  identify_incorrect_statement: {
    qEn: 'Identify the INCORRECT statement about Binary Search.',
    qMs: 'Kenal pasti kenyataan yang TIDAK BETUL mengenai Carian Perduaan (Binary Search).',
    options: [
      { en: 'Binary Search requires the input array to be sorted first.', ms: 'Carian Perduaan memerlukan tatasusunan diisih terlebih dahulu.' },
      { en: 'Its worst-case time complexity is $O(\\log n)$.', ms: 'Kompleksiti masa kes terburuknya ialah $O(\\log n)$.' },
      { en: 'Binary Search works accurately on completely unsorted arrays without sorting.', ms: 'Carian Perduaan berfungsi tepat pada tatasusunan tidak tersusun tanpa pengisihan.' },
      { en: 'Each comparison eliminates half of the remaining search interval.', ms: 'Setiap perbandingan menyingkirkan separuh daripada julat carian.' },
    ],
    correctIndex: 2,
    expEn: 'Binary Search relies on sorted order to discard half the list at each step; it fails on unsorted data.',
    expMs: 'Carian Perduaan bergantung pada data tersusun; ia gagal memberi keputusan tepat pada data tidak tersusun.',
  },
  scenario_based: {
    qEn: 'A web API suddenly receives 10x normal traffic and database CPU hits 98% from repeated identical GET requests. What is the best immediate engineering fix?',
    qMs: 'Sebuah API web tiba-tiba menerima trafik 10x ganda dan CPU pangkalan data mencecah 98% akibat permintaan GET yang berulang. Apakah penyelesaian kejuruteraan segera terbaik?',
    options: [
      { en: 'Introduce an in-memory cache (e.g. Redis / Edge Cache) with a short TTL for read queries.', ms: 'Perkenalkan cache memori (cth. Redis / Edge Cache) dengan TTL ringkas bagi bacaan berulang.' },
      { en: 'Delete all database indexes to reduce disk space.', ms: 'Padam semua indeks pangkalan data untuk jimat ruang cakera.' },
      { en: 'Disable HTTPS encryption on all API endpoints.', ms: 'Matikan penyulitan HTTPS pada semua titik akhir API.' },
      { en: 'Convert all GET requests into synchronous file downloads.', ms: 'Tukar semua permintaan GET kepada muat turun fail segerak.' },
    ],
    correctIndex: 0,
    expEn: 'Caching repeated read queries absorbs the traffic spike and drops database CPU immediately.',
    expMs: 'Caching bacaan berulang menyerap lonjakan trafik dan menurunkan beban CPU pangkalan data serta-merta.',
  },
  assertion_reason: {
    qEn: 'Assertion (A): Copper is widely used in electrical wiring. Reason (R): Copper has very low electrical resistivity and high ductility.',
    qMs: 'Pernyataan (A): Kuprum digunakan secara meluas dalam pendawaian elektrik. Sebab (R): Kuprum mempunyai kerintangan elektrik sangat rendah dan kemuluran tinggi.',
    options: [
      { en: 'Both A and R are true, and R correctly explains A.', ms: 'Kedua-dua A dan R benar, dan R menerangkan A dengan tepat.' },
      { en: 'Both A and R are true, but R does not explain A.', ms: 'Kedua-dua A dan R benar, tetapi R tidak menerangkan A.' },
      { en: 'A is true, but R is false.', ms: 'A benar, tetapi R palsu.' },
      { en: 'A is false, but R is true.', ms: 'A palsu, tetapi R benar.' },
    ],
    correctIndex: 0,
    expEn: 'Low resistivity minimizes energy loss as heat, and high ductility allows copper to be drawn into thin wires.',
    expMs: 'Kerintangan rendah mengurangkan kehilangan haba dan kemuluran tinggi membolehkan kuprum ditarik menjadi wayar halus.',
  },
  predict_output: {
    qEn: 'What is the output of this code snippet?  `x = 4; y = 3; print(x * y + 2)`',
    qMs: 'Apakah output bagi potongan kod ini?  `x = 4; y = 3; print(x * y + 2)`',
    options: [
      { en: '14', ms: '14' },
      { en: '20', ms: '20' },
      { en: '12', ms: '12' },
      { en: '9', ms: '9' },
    ],
    correctIndex: 0,
    expEn: 'Multiplication happens before addition: (4 * 3) + 2 = 12 + 2 = 14.',
    expMs: 'Pendaraban dilakukan sebelum penambahan: (4 * 3) + 2 = 12 + 2 = 14.',
  },
  find_bug: {
    qEn: 'Spot the bug in this loop intended to print 1 to 5:  `for (let i = 1; i < 5; i++) { print(i); }`',
    qMs: 'Kesan ralat dalam gelung yang sepatutnya mencetak 1 hingga 5:  `for (let i = 1; i < 5; i++) { print(i); }`',
    options: [
      { en: 'Off-by-one condition: `i < 5` stops at 4 instead of `i <= 5`.', ms: 'Ralat off-by-one: `i < 5` berhenti pada 4, sepatutnya `i <= 5`.' },
      { en: '`let i = 1` should start at `-5`.', ms: '`let i = 1` sepatutnya bermula pada `-5`.' },
      { en: '`i++` causes an infinite loop immediately.', ms: '`i++` menyebabkan gelung tak terhingga serta-merta.' },
      { en: 'There is no bug; it prints 1, 2, 3, 4, 5.', ms: 'Tiada ralat; ia mencetak 1, 2, 3, 4, 5.' },
    ],
    correctIndex: 0,
    expEn: 'Using `< 5` terminates when i reaches 5, so 5 is never printed. Changing it to `i <= 5` fixes the off-by-one error.',
    expMs: 'Syarat `< 5` berhenti apabila i mencapai 5, jadi nombor 5 tidak dicetak. Tukar kepada `i <= 5`.',
  },
  formula_selection: {
    qEn: 'Which formula correctly computes the kinetic energy of a moving object of mass $m$ and velocity $v$?',
    qMs: 'Formula manakah yang tepat untuk mengira tenaga kinetik objek berjisim $m$ dan berhalaju $v$?',
    options: [
      { en: '$E_k = \\frac{1}{2} m v^2$', ms: '$E_k = \\frac{1}{2} m v^2$' },
      { en: '$E_k = m g h$', ms: '$E_k = m g h$' },
      { en: '$E_k = m a$', ms: '$E_k = m a$' },
      { en: '$E_k = V I t$', ms: '$E_k = V I t$' },
    ],
    correctIndex: 0,
    expEn: 'Kinetic energy is half the mass multiplied by velocity squared ($\\frac{1}{2}mv^2$).',
    expMs: 'Tenaga kinetik ialah separuh jisim didarab dengan kuasa dua halaju ($\\frac{1}{2}mv^2$).',
  },
  unit_conversion: {
    qEn: 'Convert a capacitance of `4700 uF` (microfarads) into millifarads (`mF`).',
    qMs: 'Tukarkan kapasitans `4700 uF` (mikrofarad) kepada milifarad (`mF`).',
    options: [
      { en: '4.7 mF', ms: '4.7 mF' },
      { en: '47 mF', ms: '47 mF' },
      { en: '0.47 mF', ms: '0.47 mF' },
      { en: '470 mF', ms: '470 mF' },
    ],
    correctIndex: 0,
    expEn: '1 mF = 1000 uF, so 4700 / 1000 = 4.7 mF.',
    expMs: '1 mF = 1000 uF, maka 4700 / 1000 = 4.7 mF.',
  },
};

  const t = BTX_TYPE_MAP[typeId] || BTX_61_TYPES[0];
  const base = {
    id: 'demo_' + t.id,
    type: t.id,
    displayTitle: t.name,
    marks: 2,
    points: 15,
    difficulty: 'medium',
  };

  if (REAL_DEMO_BANK[t.id]) {
    const d = REAL_DEMO_BANK[t.id];
    return {
      ...base,
      questionText: { en: d.qEn, ms: d.qMs },
      options: d.options,
      correctIndex: d.correctIndex,
      correctIndices: d.correctIndices,
      explanation: { en: d.expEn, ms: d.expMs },
    };
  }

  if (t.family === 'matching') {
    return {
      ...base,
      questionText: {
        en: 'Match each computer science concept with its matching time complexity or property.',
        ms: 'Padankan setiap konsep sains komputer dengan kompleksiti masa atau ciri yang tepat.',
      },
      pairs: [
        { left: { en: 'Array Index Access', ms: 'Akses Indeks Array' }, right: { en: 'O(1) Constant Time', ms: 'O(1) Masa Malar' } },
        { left: { en: 'Binary Search', ms: 'Carian Perduaan' }, right: { en: 'O(log n) Logarithmic', ms: 'O(log n) Logaritma' } },
        { left: { en: 'Linear Scan', ms: 'Imbasan Linear' }, right: { en: 'O(n) Linear Time', ms: 'O(n) Masa Linear' } },
        { left: { en: 'Nested Bubble Sort', ms: 'Isihan Buih Bersarang' }, right: { en: 'O(n^2) Quadratic', ms: 'O(n^2) Kuadratik' } },
      ],
      explanation: {
        en: 'Direct array access is O(1), halving search space is O(log n), scanning once is O(n), and nested loops are O(n^2).',
        ms: 'Akses terus ialah O(1), pembahagian dua ialah O(log n), imbasan tunggal ialah O(n), dan gelung bersarang ialah O(n^2).',
      },
    };
  }

  if (t.family === 'ordering') {
    return {
      ...base,
      questionText: {
        en: 'Arrange the software engineering lifecycle stages in the correct chronological sequence.',
        ms: 'Susun fasa kitaran hayat kejuruteraan perisian mengikut urutan kronologi yang betul.',
      },
      items: [
        '1. Gather Requirements & Specification',
        '2. System Architecture & UI Design',
        '3. Implementation & Unit Testing',
        '4. Production Deployment & Monitoring',
      ],
      correctOrder: [0, 1, 2, 3],
      explanation: {
        en: 'A reliable software release flows from Requirements -> Design -> Implementation & Testing -> Deployment.',
        ms: 'Pembangunan perisian teratur bermula daripada Keperluan -> Reka Bentuk -> Pembangunan & Pengujian -> Pelancaran.',
      },
    };
  }

  if (t.family === 'numerical') {
    return {
      ...base,
      questionText: {
        en: 'A 12V DC battery is connected across a 4 Ohm resistor. Calculate the resulting electric current $I$ in Amperes ($I = V / R$).',
        ms: 'Bateri 12V DC disambung merentasi perintang 4 Ohm. Kira arus elektrik $I$ dalam Ampere ($I = V / R$).',
      },
      options: [
        { en: '3 A', ms: '3 A' },
        { en: '48 A', ms: '48 A' },
        { en: '0.33 A', ms: '0.33 A' },
        { en: '8 A', ms: '8 A' },
      ],
      correctIndex: 0,
      correctAnswer: '3',
      unit: 'A',
      explanation: {
        en: 'Using Ohm\'s Law: $I = 12V / 4\\Omega = 3A$.',
        ms: 'Menggunakan Hukum Ohm: $I = 12V / 4\\Omega = 3A$.',
      },
    };
  }

  if (t.family === 'text_input' || t.family === 'multi_blank' || t.family === 'math_input' || t.family === 'code_input') {
    return {
      ...base,
      questionText: {
        en: t.cat === 'programming'
          ? 'Complete the missing keyword in Python to define a function:  `____ calculate_total(a, b): return a + b`'
          : 'Complete the fundamental equation for Electrical Power:  $P = V \\times \\text{____}$ (type the symbol for Current).',
        ms: t.cat === 'programming'
          ? 'Lengkapkan kata kunci Python untuk mentakrifkan fungsi:  `____ calculate_total(a, b): return a + b`'
          : 'Lengkapkan persamaan asas Kuasa Elektrik:  $P = V \\times \\text{____}$ (taip simbol Arus).',
      },
      correctAnswer: t.cat === 'programming' ? 'def' : 'I',
      acceptedAnswers: t.cat === 'programming' ? ['def'] : ['I', 'i'],
      explanation: {
        en: t.cat === 'programming' ? 'Python uses the `def` keyword to declare functions.' : 'Electrical Power equals Voltage multiplied by Current ($P = V \\times I$).',
        ms: t.cat === 'programming' ? 'Python menggunakan kata kunci `def` untuk mentakrifkan fungsi.' : 'Kuasa elektrik ialah Voltan didarab dengan Arus ($P = V \\times I$).',
      },
    };
  }

  // All remaining visual / engineering / flowchart / audio / open-ended types get rich 4-option interactive tests
  return {
    ...base,
    questionText: {
      en: `(${t.name}) In a cloud-native learning architecture, which component is responsible for routing HTTPS requests securely to backend APIs with minimal latency?`,
      ms: `(${t.name}) Dalam seni bina pembelajaran awan, komponen manakah yang bertanggungjawab menghalakan permintaan HTTPS dengan selamat dan kependaman rendah?`,
    },
    options: [
      { en: 'Edge API Gateway / Worker Proxy', ms: 'Edge API Gateway / Proksi Worker' },
      { en: 'Local Printer Spooler Service', ms: 'Perkhidmatan Spooler Pencetak Tempatan' },
      { en: 'Offline Static Text Editor', ms: 'Editor Teks Statik Luar Talian' },
      { en: 'BIOS Hardware Clock Battery', ms: 'Bateri Jam Perkakasan BIOS' },
    ],
    correctIndex: 0,
    explanation: {
      en: 'An Edge API Gateway terminates TLS/HTTPS close to the user and routes validated requests to backend services.',
      ms: 'Edge API Gateway mengendalikan HTTPS berhampiran pengguna dan menghalakan permintaan sah ke perkhidmatan backend.',
    },
  };
}


export function validateBtxCoursePackage({
  fileName = 'package.btx',
  fileSizeBytes = 0,
  filesList = [],
  manifestJson = null,
  courseJson = null,
  sidecarQuizzes = {},
  sidecarLessons = {},
}) {
  const report = {
    fileName,
    fileSizeBytes,
    zipIntegrity: { ok: filesList.length > 0, fileCount: filesList.length },
    manifestStatus: { ok: false, errors: [] },
    courseStatus: { ok: false, errors: [] },
    chapterErrors: [],
    lessonErrors: [],
    questionErrors: [],
    unsupportedTypes: [],
    missingMedia: [],
    forbiddenFiles: [],
    autoFixHints: [],
    validQuestions: [],
    rejectedQuestions: [],
    stats: {
      chapters: 0,
      lessons: 0,
      quizzes: 0,
      declaredQuestions: 0,
      validQuestions: 0,
      rejectedQuestions: 0,
    },
    status: 'invalid',
  };

  const blockedExts = new Set(['py', 'pyc', 'sh', 'bat', 'ps1', 'exe', 'dll', 'so', 'apk', 'jar', 'wasm', 'vbs', 'msi']);
  const cleanedFilesList = [];
  for (const rawFile of filesList) {
    const clean = String(rawFile).replace(/\\/g, '/').replace(/^\.\//, '');
    const lower = clean.toLowerCase();
    if (!clean || lower.startsWith('__macosx/') || lower.split('/').pop().startsWith('._') || lower.endsWith('/.ds_store') || lower === '.ds_store') {
      continue;
    }
    if (clean.startsWith('/') || clean.includes('../') || /^[a-z]:\//i.test(clean)) {
      report.courseStatus.errors.push(`Unsafe archive path "${rawFile}"`);
      continue;
    }
    const ext = clean.includes('.') ? clean.split('.').pop().toLowerCase() : '';
    if (blockedExts.has(ext)) {
      report.forbiddenFiles.push(clean);
      report.autoFixHints.push(`Remove executable file "${clean}" and recompute manifest.json checksums.`);
      continue;
    }
    cleanedFilesList.push(clean);
  }

  if (!manifestJson || typeof manifestJson !== 'object') {
    if (courseJson && typeof courseJson === 'object') {
      report.manifestStatus.ok = true;
      report.autoFixHints.push('Archive omitted manifest.json; CloudeX auto-synthesizes it from course.json.');
    } else {
      report.manifestStatus.errors.push('Missing or invalid manifest.json');
    }
  } else {
    if (!manifestJson.format && !manifestJson.packageId && !manifestJson.title) {
      report.manifestStatus.errors.push('manifest.json missing format/packageId/title');
    } else {
      report.manifestStatus.ok = true;
    }
  }

  let rootCourse = courseJson;
  if (rootCourse && typeof rootCourse === 'object' && rootCourse.course && typeof rootCourse.course === 'object' && !rootCourse.chapters && !rootCourse.questions) {
    rootCourse = rootCourse.course;
  }
  if (!rootCourse || typeof rootCourse !== 'object') {
    report.courseStatus.errors.push('Missing or invalid course.json object');
    return report;
  }

  let chapters = Array.isArray(rootCourse.chapters) ? rootCourse.chapters : [];
  if (chapters.length === 0 && Array.isArray(rootCourse.lessons) && rootCourse.lessons.length > 0) {
    chapters = rootCourse.lessons;
  }
  if (chapters.length === 0 && Object.keys(sidecarLessons || {}).length > 0) {
    chapters = Object.values(sidecarLessons);
  }
  if (chapters.length === 0 && ((Array.isArray(rootCourse.questions) && rootCourse.questions.length > 0) || (Array.isArray(rootCourse.quizzes) && rootCourse.quizzes.length > 0))) {
    chapters = [{
      chapterId: 'ch_1',
      title: rootCourse.title || 'Module 1',
      quizzes: Array.isArray(rootCourse.quizzes) ? rootCourse.quizzes : [{ quizId: 'ch_1_quiz_1', questions: rootCourse.questions }],
    }];
  }

  if (chapters.length === 0) {
    report.courseStatus.errors.push('course.json declares 0 chapters');
  } else {
    report.courseStatus.ok = true;
  }

  const filesSet = new Set(cleanedFilesList);
  const checkMediaRef = (ref, loc) => {
    if (!ref || typeof ref !== 'string') return;
    if (/^https?:\/\//i.test(ref) || ref.startsWith('data:') || ref.startsWith('btx_media_slot://')) return;
    const clean = ref.replace(/\\/g, '/').replace(/^\.\//, '');
    if (filesSet.size > 0 && !filesSet.has(clean) && !filesSet.has('assets/' + clean)) {
      report.missingMedia.push({ ref, location: loc });
    }
  };

  report.stats.chapters = chapters.length;
  const seenChapterIds = new Set();
  const seenQIds = new Set();

  chapters.forEach((ch, ci) => {
    if (!ch || typeof ch !== 'object') {
      report.chapterErrors.push({ path: `chapters[${ci}]`, reason: 'Chapter must be an object' });
      return;
    }
    const chId = String(ch.chapterId || ch.id || ch.lessonId || `ch_${ci + 1}`);
    if (seenChapterIds.has(chId)) {
      report.chapterErrors.push({ path: `chapters[${ci}].id`, reason: `Duplicate chapter ID "${chId}"` });
    }
    seenChapterIds.add(chId);

    const lessons = Array.isArray(ch.lessons) ? ch.lessons : [];
    const noteBlocks = Array.isArray(ch.noteBlocks) ? ch.noteBlocks : (Array.isArray(ch.sections) ? ch.sections : []);
    report.stats.lessons += lessons.length + (noteBlocks.length > 0 ? 1 : 0);

    lessons.forEach((ls, li) => {
      if (!ls || typeof ls !== 'object') {
        report.lessonErrors.push({ path: `chapters[${ci}].lessons[${li}]`, reason: 'Lesson must be an object' });
        return;
      }
      if (ls.mediaUrl) checkMediaRef(ls.mediaUrl, `chapters[${ci}].lessons[${li}].mediaUrl`);
      if (ls.videoUrl) checkMediaRef(ls.videoUrl, `chapters[${ci}].lessons[${li}].videoUrl`);
    });

    const subtopicQuizzes = [];
    if (Array.isArray(ch.subtopics)) {
      ch.subtopics.forEach((st, si) => {
        if (st && typeof st === 'object') {
          if (Array.isArray(st.quizzes)) subtopicQuizzes.push(...st.quizzes.map((q, qj) => ({ q, pool: `subtopics[${si}].quizzes[${qj}]` })));
          if (Array.isArray(st.questions) && st.questions.length > 0) subtopicQuizzes.push({ q: { quizId: `${chId}_sub_${si + 1}`, questions: st.questions }, pool: `subtopics[${si}].questions` });
        }
      });
    }

    const pools = [
      ...(Array.isArray(ch.quizzes) ? ch.quizzes.map((q, idx) => ({ q, pool: `quizzes[${idx}]` })) : []),
      ...(Array.isArray(ch.assessments) ? ch.assessments.map((q, idx) => ({ q, pool: `assessments[${idx}]` })) : []),
      ...(Array.isArray(ch.practiceExercises)
        ? ch.practiceExercises.map((q, idx) => ({ q, pool: `practiceExercises[${idx}]` }))
        : []),
      ...(Array.isArray(ch.questions) && ch.questions.length > 0 && !Array.isArray(ch.quizzes) && !Array.isArray(ch.assessments)
        ? [{ q: { quizId: `${chId}_quiz_1`, questions: ch.questions }, pool: 'questions' }]
        : []),
      ...subtopicQuizzes,
      ...(ch.chapterTest ? [{ q: ch.chapterTest, pool: 'chapterTest' }] : []),
    ];

    report.stats.quizzes += pools.length;

    pools.forEach(({ q, pool }) => {
      let quizObj = q;
      if (typeof q === 'string' && sidecarQuizzes[q]) {
        quizObj = sidecarQuizzes[q];
      }
      if (!quizObj || typeof quizObj !== 'object') return;
      const questions = Array.isArray(quizObj.questions) ? quizObj.questions : [];
      questions.forEach((rawQ, qi) => {
        report.stats.declaredQuestions++;
        const qPath = `chapters[${ci}].${pool}.questions[${qi}]`;
        if (!rawQ || typeof rawQ !== 'object') {
          report.rejectedQuestions.push({
            questionId: `unknown_${ci}_${qi}`,
            path: qPath,
            type: 'unknown',
            rejectedField: 'question',
            reason: 'Question entry is not a JSON object',
          });
          return;
        }
        const qid = String(rawQ.questionId || rawQ.id || `q_${ci}_${qi}`);
        if (seenQIds.has(qid)) {
          report.autoFixHints.push(`Duplicate questionId "${qid}" found at ${qPath}; ensure every question has a globally unique ID.`);
        }
        seenQIds.add(qid);

        const rawType = rawQ.type || rawQ.questionType || 'multiple_choice';
        const canonical = normalizeBtxType(rawType);
        if (!canonical) {
          report.unsupportedTypes.push({ questionId: qid, path: qPath, type: rawType });
          report.rejectedQuestions.push({
            questionId: qid,
            path: qPath,
            type: rawType,
            rejectedField: 'type',
            reason: `Unsupported BTX question type "${rawType}"`,
          });
          return;
        }

        const qText = rawQ.questionText || rawQ.question || rawQ.prompt || rawQ.questionLocalized || rawQ.title;
        if (!qText || (typeof qText === 'string' && !qText.trim())) {
          report.rejectedQuestions.push({
            questionId: qid,
            path: `${qPath}.questionText`,
            type: canonical,
            rejectedField: 'questionText',
            reason: 'Missing question / questionText / prompt',
          });
          return;
        }

        // Validate answer integrity mirroring CloudeX Stage 10
        const opts = Array.isArray(rawQ.options) ? rawQ.options : (Array.isArray(rawQ.choices) ? rawQ.choices : (Array.isArray(rawQ.items) ? rawQ.items : []));
        const singleChoiceSet = new Set(['multiple_choice', 'choose_best_sentence', 'odd_one_out', 'identify_incorrect_statement', 'scenario_based', 'assertion_reason', 'assertion_reason_mcq', 'true_false', 'formula_selection', 'fault_diagnosis', 'graph_interpretation', 'diagram_comparison', 'code_to_flowchart', 'confidence_check']);
        if (singleChoiceSet.has(canonical)) {
          const minOpts = canonical === 'true_false' ? 2 : 4;
          if (opts.length < minOpts && canonical !== 'confidence_check' && canonical !== 'true_false') {
            report.rejectedQuestions.push({
              questionId: qid,
              path: `${qPath}.options`,
              type: canonical,
              rejectedField: 'options',
              reason: `Expected at least ${minOpts} options, got ${opts.length}`,
            });
            return;
          }
          const idx = rawQ.correctOptionIndex ?? rawQ.correctIndex;
          const ca = rawQ.correctAnswer ?? rawQ.answer;
          if (idx == null && ca == null && canonical !== 'confidence_check') {
            report.rejectedQuestions.push({
              questionId: qid,
              path: `${qPath}.correctOptionIndex`,
              type: canonical,
              rejectedField: 'correctOptionIndex',
              reason: 'Missing correctOptionIndex / correctAnswer',
            });
            return;
          }
        }

        if (rawQ.mediaUrl) checkMediaRef(rawQ.mediaUrl, `${qPath}.mediaUrl`);
        if (rawQ.imageUrl) checkMediaRef(rawQ.imageUrl, `${qPath}.imageUrl`);
        if (rawQ.audioUrl) checkMediaRef(rawQ.audioUrl, `${qPath}.audioUrl`);
        if (rawQ.videoUrl) checkMediaRef(rawQ.videoUrl, `${qPath}.videoUrl`);

        const normalizedQ = { ...rawQ, id: qid, type: canonical };
        report.validQuestions.push(normalizedQ);
        report.stats.validQuestions++;
      });
    });
  });

  report.stats.rejectedQuestions = report.rejectedQuestions.length;
  report.questionErrors = report.rejectedQuestions;
  report.status =
    report.zipIntegrity.ok &&
    report.courseStatus.ok &&
    report.forbiddenFiles.length === 0 &&
    report.rejectedQuestions.length === 0 &&
    report.chapterErrors.length === 0
      ? 'valid'
      : report.stats.validQuestions > 0 && report.forbiddenFiles.length === 0
      ? 'warning'
      : 'invalid';

  return report;
}

export function analyzeMergeConflicts(existingCourse, incomingCourse) {
  const existingChapters = Array.isArray(existingCourse?.chapters) ? existingCourse.chapters : [];
  const incomingChapters = Array.isArray(incomingCourse?.chapters) ? incomingCourse.chapters : [];

  const existingChapterIds = new Set(existingChapters.map((c) => String(c.id || '')));
  const existingQuestionIds = new Set();
  for (const ch of existingChapters) {
    for (const qz of [...(ch.quizzes || []), ...(ch.practiceExercises || []), ch.chapterTest].filter(Boolean)) {
      for (const q of qz.questions || []) {
        if (q?.id) existingQuestionIds.add(String(q.id));
      }
    }
  }

  const duplicateChapters = [];
  const newChapters = [];
  const duplicateQuestions = [];

  for (const inc of incomingChapters) {
    const chId = String(inc?.id || '');
    if (chId && existingChapterIds.has(chId)) duplicateChapters.push(chId);
    else newChapters.push(chId || 'unnamed');

    for (const qz of [...(inc.quizzes || []), ...(inc.practiceExercises || []), inc.chapterTest].filter(Boolean)) {
      for (const q of qz.questions || []) {
        if (q?.id && existingQuestionIds.has(String(q.id))) {
          duplicateQuestions.push(String(q.id));
        }
      }
    }
  }

  return {
    duplicateChapters,
    newChapters,
    duplicateQuestions,
    safeToMerge: duplicateChapters.length === 0 && duplicateQuestions.length === 0,
  };
}

export function mergeCoursesSafe(existingCourse, incomingCourse, mode = 'append_skip_duplicates') {
  const existingChapters = Array.isArray(existingCourse?.chapters) ? [...existingCourse.chapters] : [];
  const incomingChapters = Array.isArray(incomingCourse?.chapters) ? incomingCourse.chapters : [];
  const byId = new Map(existingChapters.map((c, idx) => [String(c.id || ''), idx]));

  for (const inc of incomingChapters) {
    const chId = String(inc?.id || '');
    if (chId && byId.has(chId)) {
      if (mode === 'replace_matching') {
        existingChapters[byId.get(chId)] = inc;
      } else if (mode === 'rename_duplicates') {
        existingChapters.push({ ...inc, id: `${chId}_merged_${Date.now().toString(36)}` });
      }
      // append_skip_duplicates: preserve existing chapter untouched
    } else {
      existingChapters.push(inc);
    }
  }

  return {
    ...existingCourse,
    chapters: existingChapters,
    updatedAt: new Date().toISOString(),
  };
}
