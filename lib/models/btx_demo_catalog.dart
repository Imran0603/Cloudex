import 'btx_capability_registry.dart';
import 'flowchart_model.dart';
import 'quiz_learning_model.dart';

class BtxDemoItem {
  final BtxQuestionCapability capability;
  final QuizQuestion? question;
  final String? unavailableReasonEn;
  final String? unavailableReasonMs;

  const BtxDemoItem({
    required this.capability,
    this.question,
    this.unavailableReasonEn,
    this.unavailableReasonMs,
  });

  bool get isRunnable =>
      capability.isGeneratableByAi && question != null;
}

class PseudocodePlaygroundCase {
  final int testNumber;
  final String id;
  final String titleEn;
  final String titleMs;
  final String problemEn;
  final String problemMs;
  final String modeTag;
  final String? referenceCode;
  final String starterPseudocode;
  final List<String> expectedPseudocode;
  final FlowchartGraph? starterFlowchart;
  final FlowchartGraph? expectedFlowchart;
  final QuizQuestion? interactiveQuestion;

  const PseudocodePlaygroundCase({
    required this.testNumber,
    required this.id,
    required this.titleEn,
    required this.titleMs,
    required this.problemEn,
    required this.problemMs,
    required this.modeTag,
    this.referenceCode,
    this.starterPseudocode = 'START\n  \nEND',
    this.expectedPseudocode = const [],
    this.starterFlowchart,
    this.expectedFlowchart,
    this.interactiveQuestion,
  });

  String title(String lang) {
    if (lang == 'bilingual') return '$titleEn\n$titleMs';
    return lang == 'ms' ? titleMs : titleEn;
  }

  String problem(String lang) {
    if (lang == 'bilingual') return '$problemEn\n\n$problemMs';
    return lang == 'ms' ? problemMs : problemEn;
  }
}

/// Built-in realistic bilingual educational demos for the BTX Interactive Quiz Demo Lab
/// and all 14 Pseudocode Playground test cases.
class BtxDemoCatalog {
  static List<BtxDemoItem> buildAllDemos() {
    return BtxCapabilityRegistry.allCapabilities.map((cap) {
      final base = _buildQuestionForCapability(cap);
      final q = cap.typeId == 'simulation_based'
          ? base.copyWith(
              canonicalTypeId: cap.typeId,
              question:
                  r'Adjust Voltage $V$ and Resistance $R$ to reach a safe target current of $I = 2.00\,\mathrm{A}$.',
              questionLocalized: const {
                'en':
                    r'Adjust Voltage $V$ and Resistance $R$ to reach a safe target current of $I = 2.00\,\mathrm{A}$.',
                'ms':
                    r'Laraskan Voltan $V$ dan Rintangan $R$ untuk mencapai arus sasaran selamat $I = 2.00\,\mathrm{A}$.',
              },
              sampleAnswer: r'$I = 2.00\,\mathrm{A}$ (e.g. $V = 12\,\mathrm{V}, R = 6\,\Omega$)',
              explanation:
                  r"By Ohm's Law ($I = V / R$), setting $V = 12\,\mathrm{V}$ and $R = 6\,\Omega$ yields $I = 2.00\,\mathrm{A}$.",
              explanationLocalized: const {
                'en':
                    r"By Ohm's Law ($I = V / R$), setting $V = 12\,\mathrm{V}$ and $R = 6\,\Omega$ yields $I = 2.00\,\mathrm{A}$.",
                'ms':
                    r'Mengikut Hukum Ohm ($I = V / R$), tetapan $V = 12\,\mathrm{V}$ dan $R = 6\,\Omega$ menghasilkan $I = 2.00\,\mathrm{A}$.',
              },
              interactionData: const {
                'simMode': 'circuit',
                'allowModePreview': true,
                'initialValues': {'voltage': 12.0, 'resistance': 10.0},
                'targetOutputs': {'current': 2.0},
                'enableCalculator': false,
                'enableMathKeyboard': false,
              },
            )
          : base.copyWith(
              canonicalTypeId: cap.typeId,
              interactionData: base.interactionData,
            );
      return BtxDemoItem(
        capability: cap,
        question: q,
      );
    }).toList();
  }

  static QuizQuestion _buildQuestionForCapability(BtxQuestionCapability cap) {
    switch (cap.typeId) {
      case 'structured_problem_solving':
        return const QuizQuestion(
          id: 'demo_structured_problem_solving',
          canonicalTypeId: 'structured_problem_solving',
          type: QuizQuestionType.mathResponse,
          question:
              'A 4 kg trolley accelerates at 3 m/s² on a frictionless track. Extract the given info, write the formula, and calculate the net force acting on the trolley.',
          questionLocalized: {
            'en':
                'A 4 kg trolley accelerates at 3 m/s² on a frictionless track. Extract the given info, write the formula, and calculate the net force acting on the trolley.',
            'ms':
                'Sebuah troli berjisim 4 kg memecut pada 3 m/s² di atas landasan licin. Keluarkan maklumat diberi, tulis formula, dan kira daya paduan yang bertindak ke atas troli.',
          },
          sampleAnswer: '12',
          unit: 'N',
          numericTolerance: 0.05,
          explanation: 'Given m = 4 kg and a = 3 m/s². Using F = m × a = 4 × 3 = 12 N.',
          explanationLocalized: {
            'en': 'Given m = 4 kg and a = 3 m/s². Using F = m × a = 4 × 3 = 12 N.',
            'ms': 'Diberi m = 4 kg dan a = 3 m/s². Guna F = m × a = 4 × 3 = 12 N.',
          },
          interactionData: {
            'givens': [
              {'symbol': 'm', 'label': 'Mass (Jisim)', 'value': '4', 'unit': 'kg'},
              {'symbol': 'a', 'label': 'Acceleration (Pecutan)', 'value': '3', 'unit': 'm/s²'},
            ],
            'acceptedFormulas': ['F = m * a', 'F = ma', 'F = a * m', 'F = am'],
            'formulaHint': 'e.g. F = m × a',
            'expectedAnswer': 12.0,
          },
        );
      case 'multiple_choice':
      case 'confidence_check':
        return QuizQuestion(
          id: 'demo_${cap.typeId}',
          type: QuizQuestionType.multipleChoice,
          question: cap.typeId == 'confidence_check'
              ? 'How confident are you in applying Ohm\'s Law (V = I × R) to a series circuit?'
              : 'In a simple DC circuit, if voltage is 12 V and resistance is 4 Ω, what is the current?',
          questionLocalized: cap.typeId == 'confidence_check'
              ? {
                  'en':
                      'How confident are you in applying Ohm\'s Law (V = I × R) to a series circuit?',
                  'ms':
                      'Sejauh manakah keyakinan anda menggunakan Hukum Ohm (V = I × R) pada litar siri?',
                }
              : {
                  'en':
                      'In a simple DC circuit, if voltage is 12 V and resistance is 4 Ω, what is the current?',
                  'ms':
                      'Dalam litar DC ringkas, jika voltan ialah 12 V dan rintangan ialah 4 Ω, berapakah arus?',
                },
          options: cap.typeId == 'confidence_check'
              ? const [
                  'Very confident: I can solve and explain it',
                  'Confident: I can solve standard problems',
                  'Somewhat sure: I need a quick formula reminder',
                  'Not confident yet: I need beginner notes first',
                ]
              : const ['3 A', '4 A', '8 A', '48 A'],
          optionsLocalized: cap.typeId == 'confidence_check'
              ? const [
                  {
                    'en': 'Very confident: I can solve and explain it',
                    'ms': 'Sangat yakin: saya boleh selesai dan terangkan'
                  },
                  {
                    'en': 'Confident: I can solve standard problems',
                    'ms': 'Yakin: saya boleh selesaikan soalan biasa'
                  },
                  {
                    'en': 'Somewhat sure: I need a quick formula reminder',
                    'ms': 'Agak pasti: perlukan peringatan formula ringkas'
                  },
                  {
                    'en': 'Not confident yet: I need beginner notes first',
                    'ms': 'Belum yakin: perlukan nota asas dahulu'
                  },
                ]
              : const [
                  {'en': '3 A', 'ms': '3 A'},
                  {'en': '4 A', 'ms': '4 A'},
                  {'en': '8 A', 'ms': '8 A'},
                  {'en': '48 A', 'ms': '48 A'},
                ],
          correctOptionIndex: 0,
          explanation: cap.typeId == 'confidence_check'
              ? 'Confidence checks help CloudeX recommend targeted beginner revision.'
              : 'By Ohm\'s Law, I = V / R = 12 V / 4 Ω = 3 A.',
          explanationLocalized: {
            'en': cap.typeId == 'confidence_check'
                ? 'Confidence checks help CloudeX recommend targeted beginner revision.'
                : 'By Ohm\'s Law, I = V / R = 12 V / 4 Ω = 3 A.',
            'ms': cap.typeId == 'confidence_check'
                ? 'Semakan keyakinan membantu CloudeX mencadangkan ulang kaji asas.'
                : 'Mengikut Hukum Ohm, I = V / R = 12 V / 4 Ω = 3 A.',
          },
        );

      case 'multiple_select':
        return const QuizQuestion(
          id: 'demo_multiple_select',
          type: QuizQuestionType.multipleSelection,
          question:
              'Which TWO quantities are standard SI base units in Engineering Science?',
          questionLocalized: {
            'en':
                'Which TWO quantities are standard SI base units in Engineering Science?',
            'ms':
                'Manakah DUA kuantiti yang merupakan unit asas SI dalam Sains Kejuruteraan?',
          },
          options: ['Meter (m)', 'Kilogram (kg)', 'Watt (W)', 'Volt (V)'],
          optionsLocalized: [
            {'en': 'Meter (m)', 'ms': 'Meter (m)'},
            {'en': 'Kilogram (kg)', 'ms': 'Kilogram (kg)'},
            {'en': 'Watt (W)', 'ms': 'Watt (W)'},
            {'en': 'Volt (V)', 'ms': 'Volt (V)'},
          ],
          correctOptionIndices: [0, 1],
          explanation:
              'Meter and Kilogram are SI base units; Watt and Volt are derived units.',
          explanationLocalized: {
            'en':
                'Meter and Kilogram are SI base units; Watt and Volt are derived units.',
            'ms':
                'Meter dan Kilogram ialah unit asas SI; Watt dan Volt ialah unit terbitan.',
          },
        );

      case 'true_false':
        return const QuizQuestion(
          id: 'demo_true_false',
          type: QuizQuestionType.trueFalse,
          question:
              'In a series electrical circuit, the same current flows through every component.',
          questionLocalized: {
            'en':
                'In a series electrical circuit, the same current flows through every component.',
            'ms':
                'Dalam litar elektrik sesiri, arus yang sama mengalir melalui setiap komponen.',
          },
          options: ['True', 'False'],
          optionsLocalized: [
            {'en': 'True', 'ms': 'Benar'},
            {'en': 'False', 'ms': 'Palsu'},
          ],
          correctOptionIndex: 0,
          explanation:
              'A series circuit has only one single path for electric charge, so current is identical throughout.',
          explanationLocalized: {
            'en':
                'A series circuit has only one single path for electric charge, so current is identical throughout.',
            'ms':
                'Litar sesiri hanya mempunyai satu laluan arus, maka nilai arus adalah sama di setiap komponen.',
          },
        );

      case 'choose_best_sentence':
        return const QuizQuestion(
          id: 'demo_choose_best_sentence',
          type: QuizQuestionType.chooseBestSentence,
          question:
              'Choose the clearest and most accurate technical sentence explaining a resistor:',
          questionLocalized: {
            'en':
                'Choose the clearest and most accurate technical sentence explaining a resistor:',
            'ms':
                'Pilih ayat teknikal yang paling jelas dan tepat menerangkan perintang:',
          },
          options: [
            'A resistor limits electric current and creates a controlled voltage drop in a circuit.',
            'A resistor generates extra voltage whenever the battery is disconnected.',
            'A resistor stores magnetic energy forever without losing any heat.',
            'A resistor only works when connected to an AC power outlet.',
          ],
          optionsLocalized: [
            {
              'en':
                  'A resistor limits electric current and creates a controlled voltage drop in a circuit.',
              'ms':
                  'Perintang mengehadkan arus elektrik dan menghasilkan kejatuhan voltan terkawal dalam litar.'
            },
            {
              'en':
                  'A resistor generates extra voltage whenever the battery is disconnected.',
              'ms':
                  'Perintang menjana voltan tambahan apabila bateri diputuskan.'
            },
            {
              'en':
                  'A resistor stores magnetic energy forever without losing any heat.',
              'ms':
                  'Perintang menyimpan tenaga magnet selama-lamanya tanpa kehilangan haba.'
            },
            {
              'en':
                  'A resistor only works when connected to an AC power outlet.',
              'ms': 'Perintang hanya berfungsi apabila disambung ke soket AC.'
            },
          ],
          correctOptionIndex: 0,
          explanation:
              'Resistors oppose current flow (measured in Ohms) and dissipate electrical energy as heat.',
          explanationLocalized: {
            'en':
                'Resistors oppose current flow (measured in Ohms) and dissipate electrical energy as heat.',
            'ms':
                'Perintang menentang aliran arus (diukur dalam Ohm) dan membebaskan tenaga sebagai haba.',
          },
        );

      case 'diagram_comparison':
        return const QuizQuestion(
          id: 'demo_diagram_comparison',
          type: QuizQuestionType.multipleChoice,
          question:
              'How does total resistance in Diagram B compare to Diagram A?',
          questionLocalized: {
            'en':
                'How does total resistance in Diagram B compare to Diagram A?',
            'ms':
                'Bagaimanakah jumlah rintangan dalam Rajah B berbanding Rajah A?',
          },
          interactionData: {
            'diagramA': 'Series Circuit',
            'diagramB': 'Parallel Circuit',
            'visualA': 'series_circuit_2d',
            'visualB': 'parallel_circuit_2d',
          },
          options: [
            'Diagram B has lower total resistance than Diagram A',
            'Diagram B has higher total resistance than Diagram A',
            'Both diagrams have the exact same total resistance',
            'No current can flow through Diagram B',
          ],
          correctOptionIndex: 0,
          explanation:
              'In parallel (Diagram B), current splits across multiple paths, so total resistance is always lower than in series (Diagram A).',
          explanationLocalized: {
            'en':
                'In parallel (Diagram B), current splits across multiple paths, so total resistance is always lower than in series (Diagram A).',
            'ms':
                'Dalam litar selari (Rajah B), arus terbahagi kepada beberapa laluan, maka jumlah rintangan sentiasa lebih rendah berbanding litar bersiri (Rajah A).',
          },
        );

      case 'odd_one_out':
      case 'identify_incorrect_statement':
      case 'scenario_based':
      case 'assertion_reason':
      case 'assertion_reason_mcq':
      case 'formula_selection':
      case 'fault_diagnosis':
      case 'find_bug':
        return QuizQuestion(
          id: 'demo_${cap.typeId}',
          type: QuizQuestionType.multipleChoice,
          question: _specializedMcqPromptEn(cap.typeId),
          questionLocalized: {
            'en': _specializedMcqPromptEn(cap.typeId),
            'ms': _specializedMcqPromptMs(cap.typeId),
          },
          codeSnippet: cap.typeId == 'find_bug'
              ? 'total = 0\nfor i in range(1, 5):\n  total = total * i\nprint(total)'
              : null,
          interactionData: (cap.typeId == 'assertion_reason' ||
                  cap.typeId == 'assertion_reason_mcq')
              ? const {
                  'assertion': 'Copper is widely used for electrical house wiring.',
                  'reason':
                      'Copper has very low electrical resistance and high ductility.',
                }
              : cap.typeId == 'find_bug'
                  ? const {'language': 'sum_loop.py'}
                  : null,
          options: _specializedMcqOptions(cap.typeId),
          correctOptionIndex: cap.typeId == 'find_bug' ? 2 : 0,
          explanation:
              'Option A correctly addresses the ${cap.titleEn.toLowerCase()} concept.',
          explanationLocalized: {
            'en':
                'Option A correctly addresses the ${cap.titleEn.toLowerCase()} concept.',
            'ms':
                'Pilihan A menerangkan konsep ${cap.titleMs.toLowerCase()} dengan tepat.',
          },
        );

      case 'matching':
      case 'drag_to_match':
      case 'categorization':
      case 'code_tracing':
        return QuizQuestion(
          id: 'demo_${cap.typeId}',
          type: cap.typeId == 'drag_to_match' || cap.typeId == 'categorization'
              ? QuizQuestionType.dragAndDrop
              : QuizQuestionType.matching,
          question: cap.typeId == 'code_tracing'
              ? 'Trace the value of each variable as the code runs line by line.'
              : 'Match each electrical quantity with its correct SI unit:',
          questionLocalized: cap.typeId == 'code_tracing'
              ? {
                  'en':
                      'Trace the value of each variable as the code runs line by line.',
                  'ms':
                      'Jejak nilai setiap pemboleh ubah semasa kod dijalankan baris demi baris.',
                }
              : {
                  'en': 'Match each electrical quantity with its correct SI unit:',
                  'ms': 'Padankan setiap kuantiti elektrik dengan unit SI yang betul:',
                },
          codeSnippet: cap.typeId == 'code_tracing'
              ? 'x = 2\ny = x + 3\nx = y * 2'
              : null,
          interactionData: cap.typeId == 'code_tracing'
              ? const {
                  'traceVars': ['x', 'y', 'x'],
                  'expectedTrace': ['2', '5', '10'],
                }
              : null,
          matchingPairs: cap.typeId == 'code_tracing'
              ? const {
                  'Step 1 (x)': '2',
                  'Step 2 (y)': '5',
                  'Step 3 (x)': '10',
                }
              : const {
                  'Voltage': 'Volt (V)',
                  'Current': 'Ampere (A)',
                  'Resistance': 'Ohm (Ω)',
                  'Power': 'Watt (W)',
                },
          explanation: cap.typeId == 'code_tracing'
              ? 'x starts at 2, y becomes 2 + 3 = 5, and then x updates to 5 * 2 = 10.'
              : 'V is measured in Volts, I in Amperes, R in Ohms, and P in Watts.',
          explanationLocalized: {
            'en': cap.typeId == 'code_tracing'
                ? 'x starts at 2, y becomes 2 + 3 = 5, and then x updates to 5 * 2 = 10.'
                : 'V is measured in Volts, I in Amperes, R in Ohms, and P in Watts.',
            'ms': cap.typeId == 'code_tracing'
                ? 'x bermula dengan 2, y menjadi 2 + 3 = 5, dan x dikemas kini kepada 5 * 2 = 10.'
                : 'V diukur dalam Volt, I dalam Ampere, R dalam Ohm, dan P dalam Watt.',
          },
        );

      case 'code_ordering':
        return const QuizQuestion(
          id: 'demo_code_ordering',
          type: QuizQuestionType.processOrdering,
          question:
              'Arrange the code blocks to form a program that prints the numbers from 1 to 5:',
          questionLocalized: {
            'en':
                'Arrange the code blocks to form a program that prints the numbers from 1 to 5:',
            'ms':
                'Susun blok kod berikut untuk membentuk atur cara yang mencetak nombor 1 hingga 5:',
          },
          options: [
            '    print(i)',
            'for i in range(1, 6):',
            '# print numbers 1 to 5',
          ],
          correctOptionIndices: [2, 1, 0],
          explanation:
              'Start with the comment, then the for-loop header, and finally the indented print(i) statement inside the loop.',
          explanationLocalized: {
            'en':
                'Start with the comment, then the for-loop header, and finally the indented print(i) statement inside the loop.',
            'ms':
                'Mulakan dengan komen, diikuti gelung for, dan akhir sekali pernyataan print(i) yang diinden di dalam gelung.',
          },
        );

      case 'block_based_programming':
        return const QuizQuestion(
          id: 'demo_block_based_programming',
          type: QuizQuestionType.processOrdering,
          question:
              'Arrange the C code blocks in the correct order to compute and print the sum of 5 and 7:',
          questionLocalized: {
            'en':
                'Arrange the C code blocks in the correct order to compute and print the sum of 5 and 7:',
            'ms':
                'Susun blok kod C mengikut urutan yang betul untuk mengira dan mencetak jumlah 5 dan 7:',
          },
          options: [
            '  int sum = a + b;',
            '#include <stdio.h>',
            '  printf("Sum = %d\\n", sum);',
            'int main() {',
            '  int a = 5, b = 7;',
            '  return 0; }',
          ],
          correctOptionIndices: [1, 3, 4, 0, 2, 5],
          explanation:
              'A valid C program includes <stdio.h>, opens int main(), declares a and b, computes sum = a + b, prints it with printf, and returns 0.',
          explanationLocalized: {
            'en':
                'A valid C program includes <stdio.h>, opens int main(), declares a and b, computes sum = a + b, prints it with printf, and returns 0.',
            'ms':
                'Atur cara C yang sah bermula dengan #include <stdio.h>, membuka int main(), mengisytiharkan a dan b, mengira sum = a + b, mencetak dengan printf, dan menamatkan dengan return 0.',
          },
        );

      case 'code_write_run':
        return const QuizQuestion(
          id: 'demo_code_write_run',
          type: QuizQuestionType.codeQuestion,
          canonicalTypeId: 'code_write_run',
          question:
              'Write and run C code to calculate the sum of a = 5 and b = 7, then print "Sum = 12".',
          questionLocalized: {
            'en':
                'Write and run C code to calculate the sum of a = 5 and b = 7, then print "Sum = 12".',
            'ms':
                'Tulis dan jalankan kod C untuk mengira jumlah a = 5 dan b = 7, kemudian cetak "Sum = 12".',
          },
          codeSnippet:
              '#include <stdio.h>\n\nint main() {\n  int a = 5;\n  int b = 7;\n  int sum = a + b\n  printf("Sum = %d\\n", sum);\n  return 0;\n}',
          sampleAnswer: 'Sum = 12',
          acceptableAnswers: ['Sum = 12', '12'],
          interactionData: {
            'language': 'c',
            'expectedOutput': 'Sum = 12',
          },
          explanation:
              'Line 3 was missing a semicolon (;). Fixing it to "int sum = a + b;" allows the C program to compile and print "Sum = 12".',
          explanationLocalized: {
            'en':
                'Line 3 was missing a semicolon (;). Fixing it to "int sum = a + b;" allows the C program to compile and print "Sum = 12".',
            'ms':
                'Baris 3 tertinggal tanda koma bertitik (;). Membetulkannya kepada "int sum = a + b;" membolehkan atur cara C dijalankan dan mencetak "Sum = 12".',
          },
        );

      case 'sentence_ordering':
        return const QuizQuestion(
          id: 'demo_sentence_ordering',
          type: QuizQuestionType.sentenceOrdering,
          canonicalTypeId: 'sentence_ordering',
          question:
              'Arrange the segments to form a complete technical sentence:',
          questionLocalized: {
            'en':
                'Arrange the segments to form a complete technical sentence:',
            'ms':
                'Susun bahagian ayat berikut menjadi ayat teknikal yang lengkap:',
          },
          options: [
            'Electric current',
            'is the rate of flow',
            'of electric charge',
            'through a conductor.',
          ],
          explanation:
              'Electric current is defined as the rate of flow of electric charge through a conductor.',
          explanationLocalized: {
            'en':
                'Electric current is defined as the rate of flow of electric charge through a conductor.',
            'ms':
                'Arus elektrik ditakrifkan sebagai kadar pengaliran cas elektrik melalui konduktor.',
          },
        );

      case 'paragraph_ordering':
        return const QuizQuestion(
          id: 'demo_paragraph_ordering',
          type: QuizQuestionType.processOrdering,
          canonicalTypeId: 'paragraph_ordering',
          question:
              'Arrange these paragraphs into a logical technical explanation:',
          questionLocalized: {
            'en':
                'Arrange these paragraphs into a logical technical explanation:',
            'ms':
                'Susun perenggan berikut mengikut urutan penerangan yang logik:',
          },
          options: [
            'First, a solar panel absorbs sunlight and converts photons into DC electricity.',
            'Next, an inverter converts that DC output into AC power usable by home appliances.',
            'Finally, any surplus energy is stored in a battery bank or exported to the grid.',
          ],
          explanation:
              'A coherent explanation flows chronologically: generation (solar panel) → conversion (inverter) → storage/export.',
          explanationLocalized: {
            'en':
                'A coherent explanation flows chronologically: generation (solar panel) → conversion (inverter) → storage/export.',
            'ms':
                'Penerangan yang tersusun mengikut urutan kronologi: penjanaan (panel solar) → penukaran (inverter) → simpanan.',
          },
        );

      case 'process_sequencing':
        return const QuizQuestion(
          id: 'demo_process_sequencing',
          type: QuizQuestionType.processOrdering,
          canonicalTypeId: 'process_sequencing',
          question:
              'Arrange the lab steps in the correct order to measure resistance safely:',
          questionLocalized: {
            'en':
                'Arrange the lab steps in the correct order to measure resistance safely:',
            'ms':
                'Susun langkah makmal mengikut urutan yang betul untuk mengukur rintangan dengan selamat:',
          },
          options: [
            'Turn off the circuit power supply',
            'Disconnect one leg of the resistor',
            'Set the multimeter dial to Ohms (Ω)',
            'Place the probes across the resistor leads',
          ],
          explanation:
              'Always power off and isolate the resistor before switching the meter to Ω and measuring.',
          explanationLocalized: {
            'en':
                'Always power off and isolate the resistor before switching the meter to Ω and measuring.',
            'ms':
                'Sentiasa matikan kuasa dan asingkan perintang sebelum melaras meter ke Ω dan mengukur.',
          },
        );

      case 'ranking':
        return const QuizQuestion(
          id: 'demo_ranking',
          type: QuizQuestionType.processOrdering,
          canonicalTypeId: 'ranking',
          question:
              'Rank these metals from #1 (highest electrical conductivity) to #4 (lowest):',
          questionLocalized: {
            'en':
                'Rank these metals from #1 (highest electrical conductivity) to #4 (lowest):',
            'ms':
                'Susun logam berikut dari #1 (kekonduksian elektrik tertinggi) hingga #4 (terendah):',
          },
          options: [
            'Silver (Ag)',
            'Copper (Cu)',
            'Gold (Au)',
            'Aluminum (Al)',
          ],
          explanation:
              'Electrical conductivity order from highest to lowest: Silver > Copper > Gold > Aluminum.',
          explanationLocalized: {
            'en':
                'Electrical conductivity order from highest to lowest: Silver > Copper > Gold > Aluminum.',
            'ms':
                'Urutan kekonduksian elektrik dari tertinggi ke terendah: Perak > Kuprum > Emas > Aluminium.',
          },
        );

      case 'cloze_passage':
        return const QuizQuestion(
          id: 'demo_cloze_passage',
          type: QuizQuestionType.fillInBlank,
          question: 'Fill in the blanks to complete the passage.',
          questionLocalized: {
            'en': 'Fill in the blanks to complete the passage.',
            'ms': 'Isi tempat kosong untuk melengkapkan petikan.',
          },
          options: ['ampere', 'ohm', 'resistance', 'watt', 'capacitor'],
          interactionData: {
            'passage':
                'In a DC circuit, electric current is measured in ___ while electrical resistance is measured in ___. According to Ohm\'s Law, voltage equals current multiplied by ___.',
            'passageMs':
                'Dalam litar DC, arus elektrik diukur dalam unit ___ manakala rintangan elektrik diukur dalam unit ___. Mengikut Hukum Ohm, voltan bersamaan dengan arus didarab dengan ___.',
            'blanks': ['ampere', 'ohm', 'resistance'],
          },
          sampleAnswer: 'ampere, ohm, resistance',
          acceptableAnswers: ['ampere', 'ohm', 'resistance'],
          explanation:
              'Current is measured in ampere (A), resistance in ohm (Ω), and Ohm\'s Law is V = I × R (current × resistance).',
          explanationLocalized: {
            'en':
                'Current is measured in ampere (A), resistance in ohm (Ω), and Ohm\'s Law is V = I × R (current × resistance).',
            'ms':
                'Arus diukur dalam ampere (A), rintangan dalam ohm (Ω), dan Hukum Ohm ialah V = I × R (arus × rintangan).',
          },
        );

      case 'cloze_type':
        return const QuizQuestion(
          id: 'demo_cloze_type',
          type: QuizQuestionType.fillInBlank,
          question: 'Type the missing words to complete the passage.',
          questionLocalized: {
            'en': 'Type the missing words to complete the passage.',
            'ms': 'Taip perkataan yang hilang untuk melengkapkan petikan.',
          },
          options: [],
          interactionData: {
            'passage':
                'Water boils at ___ °C at standard atmospheric pressure. Its chemical formula is ___, made of hydrogen and ___.',
            'passageMs':
                'Air mendidih pada suhu ___ °C pada tekanan atmosfera piawai. Formula kimianya ialah ___, terdiri daripada hidrogen dan ___.',
            'blanks': ['100', 'H2O|h2o', 'oxygen|oksigen'],
          },
          sampleAnswer: '100, H2O, oxygen',
          acceptableAnswers: ['100', 'H2O', 'oxygen'],
          explanation:
              'Pure water boils at 100 °C at 1 atm, has formula H2O, and is composed of hydrogen and oxygen.',
          explanationLocalized: {
            'en':
                'Pure water boils at 100 °C at 1 atm, has formula H2O, and is composed of hydrogen and oxygen.',
            'ms':
                'Air tulen mendidih pada 100 °C pada 1 atm, mempunyai formula H2O, dan terdiri daripada hidrogen dan oksigen.',
          },
        );

      case 'equation_balancing':
        return const QuizQuestion(
          id: 'demo_equation_balancing',
          type: QuizQuestionType.mathResponse,
          canonicalTypeId: 'equation_balancing',
          question:
              r'Balance the chemical equation for water formation: $\mathrm{H}_2 + \mathrm{O}_2 \rightarrow \mathrm{H}_2\mathrm{O}$',
          questionLocalized: {
            'en':
                r'Balance the chemical equation for water formation: $\mathrm{H}_2 + \mathrm{O}_2 \rightarrow \mathrm{H}_2\mathrm{O}$',
            'ms':
                r'Seimbangkan persamaan kimia pembentukan air: $\mathrm{H}_2 + \mathrm{O}_2 \rightarrow \mathrm{H}_2\mathrm{O}$',
          },
          sampleAnswer: '2 H₂ + 1 O₂ → 2 H₂O',
          acceptableAnswers: ['2,1,2'],
          interactionData: {
            'terms': ['H₂', 'O₂', '→ H₂O'],
            'reactantCount': 2,
            'expectedCoefficients': [2, 1, 2],
            'enableCalculator': false,
            'enableMathKeyboard': false,
          },
          explanation:
              r'Two $\mathrm{H}_2$ molecules (4 H atoms) react with one $\mathrm{O}_2$ molecule (2 O atoms) to form two $\mathrm{H}_2\mathrm{O}$ molecules.',
          explanationLocalized: {
            'en':
                r'Two $\mathrm{H}_2$ molecules (4 H atoms) react with one $\mathrm{O}_2$ molecule (2 O atoms) to form two $\mathrm{H}_2\mathrm{O}$ molecules.',
            'ms':
                r'Dua molekul $\mathrm{H}_2$ (4 atom H) bertindak balas dengan satu molekul $\mathrm{O}_2$ (2 atom O) menghasilkan dua molekul $\mathrm{H}_2\mathrm{O}$.',
          },
        );

      case 'fill_in_blank':
      case 'sentence_completion':
      case 'equation_completion':
      case 'code_completion':
      case 'predict_output':
        return QuizQuestion(
          id: 'demo_${cap.typeId}',
          type: cap.typeId == 'equation_completion' ||
                  cap.typeId == 'equation_balancing'
              ? QuizQuestionType.mathResponse
              : QuizQuestionType.fillInBlank,
          question: switch (cap.typeId) {
            'equation_completion' => 'Complete Ohm\'s Law:  \$V = I \\times\$ ___',
            'equation_balancing' =>
              'Balance the coefficient:  ___ \$\\mathrm{H}_2 + \\mathrm{O}_2 \\rightarrow 2\\mathrm{H}_2\\mathrm{O}\$',
            'code_completion' =>
              'Complete the Python output statement:  ___("CloudeX")',
            'predict_output' =>
              'Predict the output of:  x = 4; y = 3; print(x * 2 + y)',
            _ => 'Complete the sentence: Resistance is measured in ___ (unit name).',
          },
          questionLocalized: {
            'en': switch (cap.typeId) {
              'equation_completion' => 'Complete Ohm\'s Law:  \$V = I \\times\$ ___',
              'equation_balancing' =>
                'Balance the coefficient:  ___ \$\\mathrm{H}_2 + \\mathrm{O}_2 \\rightarrow 2\\mathrm{H}_2\\mathrm{O}\$',
              'code_completion' =>
                'Complete the Python output statement:  ___("CloudeX")',
              'predict_output' =>
                'Predict the output of:  x = 4; y = 3; print(x * 2 + y)',
              _ =>
                'Complete the sentence: Resistance is measured in ___ (unit name).',
            },
            'ms': switch (cap.typeId) {
              'equation_completion' => 'Lengkapkan Hukum Ohm:  \$V = I \\times\$ ___',
              'equation_balancing' =>
                'Imbangkan pekali persamaan:  ___ \$\\mathrm{H}_2 + \\mathrm{O}_2 \\rightarrow 2\\mathrm{H}_2\\mathrm{O}\$',
              'code_completion' =>
                'Lengkapkan pernyataan output Python:  ___("CloudeX")',
              'predict_output' =>
                'Ramalkan output bagi:  x = 4; y = 3; print(x * 2 + y)',
              _ =>
                'Lengkapkan ayat: Rintangan diukur dalam unit ___.',
            },
          },
          sampleAnswer: switch (cap.typeId) {
            'equation_completion' => 'R',
            'equation_balancing' => '2',
            'code_completion' => 'print',
            'predict_output' => '11',
            _ => 'ohm',
          },
          acceptableAnswers: switch (cap.typeId) {
            'equation_completion' => const ['R', 'r', 'resistance'],
            'equation_balancing' => const ['2'],
            'code_completion' => const ['print'],
            'predict_output' => const ['11'],
            _ => const ['ohm', 'ohms', 'Ω'],
          },
          explanation: 'Check the exact formula, syntax, or SI unit name.',
          explanationLocalized: {
            'en': 'Check the exact formula, syntax, or SI unit name.',
            'ms': 'Semak formula, sintaks, atau nama unit SI yang tepat.',
          },
        );

      case 'show_your_working':
        return const QuizQuestion(
          id: 'demo_show_your_working',
          type: QuizQuestionType.shortAnswer,
          question:
              r'A $12\,\mathrm{V}$ battery is connected across a $4\,\Omega$ resistor. Show your working to find the current $I$.',
          questionLocalized: {
            'en':
                r'A $12\,\mathrm{V}$ battery is connected across a $4\,\Omega$ resistor. Show your working to find the current $I$.',
            'ms':
                r'Sebuah bateri $12\,\mathrm{V}$ disambungkan merentasi perintang $4\,\Omega$. Tunjukkan jalan kerja untuk mencari arus $I$.',
          },
          sampleAnswer: '3 A',
          acceptableAnswers: ['3 A', '3A', '3', 'I = V/R', '12/4'],
          explanation:
              r'Using Ohm’s Law: $I = \frac{V}{R} = \frac{12}{4} = 3\,\mathrm{A}$.',
          explanationLocalized: {
            'en':
                r'Using Ohm’s Law: $I = \frac{V}{R} = \frac{12}{4} = 3\,\mathrm{A}$.',
            'ms':
                r'Menggunakan Hukum Ohm: $I = \frac{V}{R} = \frac{12}{4} = 3\,\mathrm{A}$.',
          },
        );

      case 'numerical':
        return const QuizQuestion(
          id: 'demo_numerical',
          type: QuizQuestionType.mathResponse,
          question:
              'Use the scientific calculator to calculate:\n\$\$\\frac{\\sin 60^\\circ + \\cos 30^\\circ}{\\sqrt{3}}\$\$',
          questionLocalized: {
            'en':
                'Use the scientific calculator to calculate:\n\$\$\\frac{\\sin 60^\\circ + \\cos 30^\\circ}{\\sqrt{3}}\$\$',
            'ms':
                'Gunakan kalkulator saintifik untuk mengira:\n\$\$\\frac{\\sin 60^\\circ + \\cos 30^\\circ}{\\sqrt{3}}\$\$',
          },
          sampleAnswer: '1',
          numericTolerance: 0.005,
          interactionData: {'calculatorPermission': 'allowed'},
          explanation:
              'sin 60° = √3/2 ≈ 0.8660 and cos 30° = √3/2 ≈ 0.8660. Their sum is √3, so √3 / √3 = 1.',
          explanationLocalized: {
            'en':
                'sin 60° = √3/2 ≈ 0.8660 and cos 30° = √3/2 ≈ 0.8660. Their sum is √3, so √3 / √3 = 1.',
            'ms':
                'sin 60° = √3/2 ≈ 0.8660 dan cos 30° = √3/2 ≈ 0.8660. Hasil tambahnya ialah √3, maka √3 / √3 = 1.',
          },
        );

      case 'unit_conversion':
        return QuizQuestion(
          id: 'demo_${cap.typeId}',
          type: QuizQuestionType.mathResponse,
          question: 'Convert 2.5 kilowatts (kW) into watts (W).',
          questionLocalized: const {
            'en': 'Convert 2.5 kilowatts (kW) into watts (W).',
            'ms': 'Tukarkan 2.5 kilowatt (kW) kepada watt (W).',
          },
          sampleAnswer: '2500',
          numericTolerance: 0.05,
          unit: 'W',
          explanation: '1 kW = 1000 W, so 2.5 × 1000 = 2500 W.',
          explanationLocalized: const {
            'en': '1 kW = 1000 W, so 2.5 × 1000 = 2500 W.',
            'ms': '1 kW = 1000 W, maka 2.5 × 1000 = 2500 W.',
          },
        );

      case 'image_selection':
        return const QuizQuestion(
          id: 'demo_image_selection',
          type: QuizQuestionType.imageSelection,
          question: 'Which illustration represents Electrical Engineering?',
          questionLocalized: {
            'en': 'Which illustration represents Electrical Engineering?',
            'ms': 'Ilustrasi manakah yang mewakili Kejuruteraan Elektrik?',
          },
          options: [
            'Electrical Circuits',
            'Mathematics',
            'Programming',
            'Science Lab',
          ],
          optionImages: [
            'assets/images/subjects/subj_electrical.jpg',
            'assets/images/subjects/subj_math.jpg',
            'assets/images/subjects/subj_programming.jpg',
            'assets/images/subjects/subj_science.jpg',
          ],
          correctOptionIndex: 0,
          explanation:
              'The Electrical Circuits illustration depicts electronic components and circuit pathways.',
          explanationLocalized: {
            'en':
                'The Electrical Circuits illustration depicts electronic components and circuit pathways.',
            'ms':
                'Ilustrasi Litar Elektrik memaparkan komponen elektronik dan laluan litar.',
          },
        );

      case 'find_difference':
        return const QuizQuestion(
          id: 'demo_find_difference',
          type: QuizQuestionType.imageQuestion,
          canonicalTypeId: 'find_difference',
          question:
              'Compare Circuit A and Circuit B below. Select ALL true differences:',
          questionLocalized: {
            'en':
                'Compare Circuit A and Circuit B below. Select ALL true differences:',
            'ms':
                'Bandingkan Litar A dan Litar B di bawah. Pilih SEMUA perbezaan yang benar:',
          },
          interactionData: {
            'labelA': 'Circuit A (Series)',
            'labelB': 'Circuit B (Parallel)',
            'visualA': 'series_circuit_2d',
            'visualB': 'parallel_circuit_2d',
          },
          options: [
            'Circuit B splits current across two separate branches',
            'Circuit A shares the same current through both resistors',
            'Circuit A has a lower total resistance than Circuit B',
            'Circuit B has no DC voltage source',
          ],
          correctOptionIndices: [0, 1],
          explanation:
              'In Circuit A (series), both resistors carry the same current. In Circuit B (parallel), current divides across two independent branches.',
          explanationLocalized: {
            'en':
                'In Circuit A (series), both resistors carry the same current. In Circuit B (parallel), current divides across two independent branches.',
            'ms':
                'Dalam Litar A (siri), kedua-dua perintang membawa arus yang sama. Dalam Litar B (selari), arus terbahagi kepada dua cabang berasingan.',
          },
        );

      case 'graph_interpretation':
        return const QuizQuestion(
          id: 'demo_graph_interpretation',
          type: QuizQuestionType.imageQuestion,
          canonicalTypeId: 'graph_interpretation',
          question:
              'From the V-I graph below, what is the resistance (\$R = V / I\$) of the conductor?',
          questionLocalized: {
            'en':
                'From the V-I graph below, what is the resistance (\$R = V / I\$) of the conductor?',
            'ms':
                'Berdasarkan graf V-I di bawah, berapakah rintangan (\$R = V / I\$) konduktor tersebut?',
          },
          interactionData: {
            'xLabel': 'Current I (A)',
            'yLabel': 'Voltage V (V)',
            'xValues': [0.0, 0.5, 1.0, 1.5, 2.0],
            'points': [0.0, 2.0, 4.0, 6.0, 8.0],
          },
          options: [
            '\$4\\ \\Omega\$',
            '\$2\\ \\Omega\$',
            '\$0.25\\ \\Omega\$',
            '\$8\\ \\Omega\$',
          ],
          correctOptionIndex: 0,
          explanation:
              'The slope of the V-I graph is R = ΔV / ΔI = 8 V / 2 A = 4 Ω.',
          explanationLocalized: {
            'en':
                'The slope of the V-I graph is R = ΔV / ΔI = 8 V / 2 A = 4 Ω.',
            'ms':
                'Kecerunan graf V-I ialah R = ΔV / ΔI = 8 V / 2 A = 4 Ω.',
          },
        );

      case 'image_identification':
        return const QuizQuestion(
          id: 'demo_image_identification',
          type: QuizQuestionType.imageQuestion,
          canonicalTypeId: 'image_identification',
          question:
              'Identify the IEEE/IEC electronic component symbol shown below:',
          questionLocalized: {
            'en':
                'Identify the IEEE/IEC electronic component symbol shown below:',
            'ms': 'Kenal pasti simbol komponen elektronik IEEE/IEC di bawah:',
          },
          imageUrl: 'ee_symbol:op_amp',
          options: [
            'Operational Amplifier (Op-Amp)',
            'NPN Bipolar Transistor',
            'Logic XOR Gate',
            'Zener Diode',
          ],
          correctOptionIndex: 0,
          explanation:
              'The triangle with inverting (−) and non-inverting (+) inputs is the standard IEEE/IEC symbol for an Operational Amplifier.',
          explanationLocalized: {
            'en':
                'The triangle with inverting (−) and non-inverting (+) inputs is the standard IEEE/IEC symbol for an Operational Amplifier.',
            'ms':
                'Segi tiga dengan input penyongsang (−) dan bukan penyongsang (+) ialah simbol piawai IEEE/IEC bagi Penguat Operasi (Op-Amp).',
          },
        );

      case 'image_labelling':
        return const QuizQuestion(
          id: 'demo_image_labelling',
          type: QuizQuestionType.diagramQuestion,
          question: 'Label the three numbered components in the DC circuit:',
          questionLocalized: {
            'en': 'Label the three numbered components in the DC circuit:',
            'ms': 'Labelkan tiga komponen bernombor dalam litar DC berikut:',
          },
          diagramType: 'dc_circuit_2d',
          diagramHotspots: [
            DiagramHotspot(
                id: 'Pin 1', label: 'Battery', normalizedX: 0.30, normalizedY: 0.50),
            DiagramHotspot(
                id: 'Pin 2', label: 'Resistor', normalizedX: 0.50, normalizedY: 0.43),
            DiagramHotspot(
                id: 'Pin 3', label: 'LED', normalizedX: 0.70, normalizedY: 0.50),
          ],
          matchingPairs: {
            'Pin 1': 'Battery',
            'Pin 2': 'Resistor',
            'Pin 3': 'LED',
          },
          interactionData: {
            'pinOptions': {
              'Pin 1': ['Battery', 'Transformer', 'AC Generator', 'Fuse'],
              'Pin 2': ['Resistor', 'Inductor', 'Capacitor', 'Potentiometer'],
              'Pin 3': ['LED', 'Transistor', 'Switch', 'Buzzer'],
            },
          },
          options: ['Battery', 'Resistor', 'LED', 'Capacitor'],
          sampleAnswer: 'Pin 1: Battery, Pin 2: Resistor, Pin 3: LED',
          explanation:
              'Pin 1 is the DC Battery source, Pin 2 is the current-limiting Resistor, and Pin 3 is the LED load.',
          explanationLocalized: {
            'en':
                'Pin 1 is the DC Battery source, Pin 2 is the current-limiting Resistor, and Pin 3 is the LED load.',
            'ms':
                'Pin 1 ialah punca Bateri DC, Pin 2 ialah Perintang pengehad arus, dan Pin 3 ialah beban LED.',
          },
        );

      case 'image_labelling_type':
        return const QuizQuestion(
          id: 'demo_image_labelling_type',
          type: QuizQuestionType.diagramQuestion,
          question: 'Type the name of each numbered component in the DC circuit:',
          questionLocalized: {
            'en': 'Type the name of each numbered component in the DC circuit:',
            'ms': 'Taip nama setiap komponen bernombor dalam litar DC berikut:',
          },
          diagramType: 'dc_circuit_2d',
          diagramHotspots: [
            DiagramHotspot(
                id: 'Pin 1', label: 'Battery', normalizedX: 0.30, normalizedY: 0.50),
            DiagramHotspot(
                id: 'Pin 2', label: 'Resistor', normalizedX: 0.50, normalizedY: 0.43),
            DiagramHotspot(
                id: 'Pin 3', label: 'LED', normalizedX: 0.70, normalizedY: 0.50),
          ],
          matchingPairs: {
            'Pin 1': 'Battery',
            'Pin 2': 'Resistor',
            'Pin 3': 'LED',
          },
          interactionData: {
            'inputMode': 'type',
          },
          options: [],
          sampleAnswer: 'Pin 1: Battery, Pin 2: Resistor, Pin 3: LED',
          explanation:
              'Pin 1 is the Battery, Pin 2 is the Resistor, and Pin 3 is the LED.',
          explanationLocalized: {
            'en':
                'Pin 1 is the Battery, Pin 2 is the Resistor, and Pin 3 is the LED.',
            'ms':
                'Pin 1 ialah Bateri, Pin 2 ialah Perintang, dan Pin 3 ialah LED.',
          },
        );

      case 'diagram_completion':
        return const QuizQuestion(
          id: 'demo_diagram_completion',
          type: QuizQuestionType.diagramQuestion,
          canonicalTypeId: 'diagram_completion',
          question:
              'Complete the 3 stages of a regulated DC Power Supply block diagram:',
          questionLocalized: {
            'en':
                'Complete the 3 stages of a regulated DC Power Supply block diagram:',
            'ms':
                'Lengkapkan 3 peringkat rajah blok Bekalan Kuasa DC Terkawal:',
          },
          matchingPairs: {
            'Stage 1': 'Transformer',
            'Stage 2': 'Rectifier',
            'Stage 3': 'Regulator',
          },
          interactionData: {
            'slotOptions': {
              'Stage 1': ['Transformer', 'Oscillator', 'Amplifier'],
              'Stage 2': ['Rectifier', 'Inverter', 'Modulator'],
              'Stage 3': ['Regulator', 'Demodulator', 'Antenna'],
            },
          },
          explanation:
              'A linear DC power supply steps down AC voltage (Transformer), converts AC to DC (Rectifier), and stabilizes output (Regulator).',
          explanationLocalized: {
            'en':
                'A linear DC power supply steps down AC voltage (Transformer), converts AC to DC (Rectifier), and stabilizes output (Regulator).',
            'ms':
                'Bekalan kuasa DC menurunkan voltan AC (Transformer), menukar AC ke DC (Rectifier), dan menstabilkan output (Regulator).',
          },
        );

      case 'hotspot_identification':
        return const QuizQuestion(
          id: 'demo_diagram_labelling',
          type: QuizQuestionType.diagramQuestion,
          question: 'Tap the Resistor in the DC circuit diagram:',
          questionLocalized: {
            'en': 'Tap the Resistor in the DC circuit diagram:',
            'ms': 'Ketik komponen Perintang (Resistor) dalam rajah litar DC:',
          },
          diagramType: 'dc_circuit_hotspot',
          diagramHotspots: [
            DiagramHotspot(
                id: 'h_battery',
                label: 'Battery',
                normalizedX: 0.16,
                normalizedY: 0.50),
            DiagramHotspot(
                id: 'h_resistor',
                label: 'Resistor',
                normalizedX: 0.50,
                normalizedY: 0.22),
            DiagramHotspot(
                id: 'h_led',
                label: 'LED',
                normalizedX: 0.84,
                normalizedY: 0.50),
          ],
          targetHotspotId: 'h_resistor',
          sampleAnswer: 'Resistor (top zigzag symbol)',
          explanation:
              'The zigzag symbol along the top branch represents the current-limiting Resistor.',
          explanationLocalized: {
            'en':
                'The zigzag symbol along the top branch represents the current-limiting Resistor.',
            'ms':
                'Simbol zigzag di bahagian atas mewakili Perintang (Resistor) pengehad arus.',
          },
        );

      case 'pseudocode_completion':
        return const QuizQuestion(
          id: 'demo_pseudocode',
          type: QuizQuestionType.pseudocodeBuilder,
          canonicalTypeId: 'pseudocode_completion',
          question:
              'Write structured pseudocode to read a user\'s name and output a greeting.',
          questionLocalized: {
            'en':
                'Write structured pseudocode to read a user\'s name and output a greeting.',
            'ms':
                'Tulis pseudokod berstruktur untuk membaca nama pengguna dan memaparkan ucapan.',
          },
          starterPseudocode: [],
          expectedPseudocode: [
            'START',
            'INPUT name',
            'OUTPUT "Hello", name',
            'END',
          ],
          explanation:
              'Every complete pseudocode begins with START, reads INPUT, prints OUTPUT, and closes with END.',
          explanationLocalized: {
            'en':
                'Every complete pseudocode begins with START, reads INPUT, prints OUTPUT, and closes with END.',
            'ms':
                'Setiap pseudokod lengkap bermula dengan START, membaca INPUT, memaparkan OUTPUT, dan tamat dengan END.',
          },
        );

      case 'flowchart_to_pseudocode':
        return const QuizQuestion(
          id: 'demo_flowchart_to_pseudocode',
          type: QuizQuestionType.pseudocodeBuilder,
          canonicalTypeId: 'flowchart_to_pseudocode',
          question:
              'Convert the flowchart below into structured pseudocode:',
          questionLocalized: {
            'en': 'Convert the flowchart below into structured pseudocode:',
            'ms': 'Tukarkan carta alir di bawah kepada pseudokod berstruktur:',
          },
          starterFlowchart: FlowchartGraph(
            nodes: [
              FlowchartNode(
                  id: 'n1', type: FlowchartSymbolType.start, label: 'Start', x: 110, y: 12),
              FlowchartNode(
                  id: 'n2', type: FlowchartSymbolType.input, label: 'Input x', x: 104, y: 80),
              FlowchartNode(
                  id: 'n3', type: FlowchartSymbolType.output, label: 'Print x * 2', x: 104, y: 148),
            ],
            edges: [
              FlowchartEdge(id: 'e1', fromId: 'n1', toId: 'n2'),
              FlowchartEdge(id: 'e2', fromId: 'n2', toId: 'n3'),
            ],
          ),
          starterPseudocode: [],
          expectedPseudocode: ['START', 'INPUT x', 'OUTPUT x * 2', 'END'],
          explanation:
              'Each flowchart symbol maps directly to START, INPUT, OUTPUT, and END lines in pseudocode.',
          explanationLocalized: {
            'en':
                'Each flowchart symbol maps directly to START, INPUT, OUTPUT, and END lines in pseudocode.',
            'ms':
                'Setiap simbol carta alir dipetakan terus kepada baris START, INPUT, OUTPUT, dan END dalam pseudokod.',
          },
        );

      case 'flowchart_builder':
        return const QuizQuestion(
          id: 'demo_flowchart_builder',
          type: QuizQuestionType.flowchartBuilder,
          canonicalTypeId: 'flowchart_builder',
          flowchartMode: FlowchartQuestionMode.pseudocodeToFlowchart,
          question:
              'Build a flowchart for: Start → Input number → Decision (number ≥ 0?) → Output → End.',
          questionLocalized: {
            'en':
                'Build a flowchart for: Start → Input number → Decision (number ≥ 0?) → Output → End.',
            'ms':
                'Bina carta alir untuk: Mula → Input nombor → Keputusan (nombor ≥ 0?) → Output → Tamat.',
          },
          expectedFlowchart: FlowchartGraph(
            nodes: [
              FlowchartNode(
                  id: 'n1', type: FlowchartSymbolType.start, label: 'Start', x: 180, y: 20),
              FlowchartNode(
                  id: 'n2', type: FlowchartSymbolType.input, label: 'Input number', x: 174, y: 110),
              FlowchartNode(
                  id: 'n3', type: FlowchartSymbolType.end, label: 'End', x: 180, y: 220),
            ],
            edges: [
              FlowchartEdge(id: 'e1', fromId: 'n1', toId: 'n2'),
              FlowchartEdge(id: 'e2', fromId: 'n2', toId: 'n3'),
            ],
          ),
          explanation:
              'Start with a Terminator, add Input, Decision, Output, and close with End.',
          explanationLocalized: {
            'en':
                'Start with a Terminator, add Input, Decision, Output, and close with End.',
            'ms':
                'Mulakan dengan Terminator, tambah Input, Keputusan, Output, dan tamatkan dengan End.',
          },
        );

      case 'code_to_flowchart':
        return const QuizQuestion(
          id: 'demo_code_to_flowchart',
          type: QuizQuestionType.flowchartBuilder,
          canonicalTypeId: 'code_to_flowchart',
          flowchartMode: FlowchartQuestionMode.codeToFlowchart,
          question: 'Draw the flowchart that matches the C code below:',
          questionLocalized: {
            'en': 'Draw the flowchart that matches the C code below:',
            'ms': 'Lukiskan carta alir yang sepadan dengan kod C di bawah:',
          },
          codeSnippet:
              'int x = 5;\nif (x >= 0) {\n  printf("Positive");\n}\nreturn 0;',
          interactionData: {'language': 'c'},
          expectedFlowchart: FlowchartGraph(
            nodes: [
              FlowchartNode(
                  id: 'n1', type: FlowchartSymbolType.start, label: 'Start', x: 180, y: 20),
              FlowchartNode(
                  id: 'n2', type: FlowchartSymbolType.process, label: 'x = 5', x: 180, y: 100),
              FlowchartNode(
                  id: 'n3', type: FlowchartSymbolType.decision, label: 'x >= 0?', x: 180, y: 190),
            ],
            edges: [
              FlowchartEdge(id: 'e1', fromId: 'n1', toId: 'n2'),
              FlowchartEdge(id: 'e2', fromId: 'n2', toId: 'n3'),
            ],
          ),
          explanation:
              'Variable assignment uses Process (rectangle), if-condition uses Decision (diamond), and printf uses Output (parallelogram).',
          explanationLocalized: {
            'en':
                'Variable assignment uses Process (rectangle), if-condition uses Decision (diamond), and printf uses Output (parallelogram).',
            'ms':
                'Penetapan pemboleh ubah guna Process (segi empat tepat), syarat if guna Decision (berlian), dan printf guna Output (paralelogram).',
          },
        );

      case 'pseudocode_to_flowchart':
        return const QuizQuestion(
          id: 'demo_pseudocode_to_flowchart',
          type: QuizQuestionType.flowchartBuilder,
          canonicalTypeId: 'pseudocode_to_flowchart',
          flowchartMode: FlowchartQuestionMode.pseudocodeToFlowchart,
          question: 'Convert the pseudocode below into a flowchart:',
          questionLocalized: {
            'en': 'Convert the pseudocode below into a flowchart:',
            'ms': 'Tukarkan pseudokod di bawah kepada carta alir:',
          },
          starterPseudocode: [
            'START',
            '  INPUT temp',
            '  IF temp > 30 THEN',
            '    OUTPUT "Hot"',
            '  ENDIF',
            'END',
          ],
          expectedFlowchart: FlowchartGraph(
            nodes: [
              FlowchartNode(
                  id: 'n1', type: FlowchartSymbolType.start, label: 'Start', x: 180, y: 20),
              FlowchartNode(
                  id: 'n2', type: FlowchartSymbolType.input, label: 'Input temp', x: 174, y: 100),
              FlowchartNode(
                  id: 'n3', type: FlowchartSymbolType.decision, label: 'temp > 30?', x: 180, y: 190),
            ],
            edges: [
              FlowchartEdge(id: 'e1', fromId: 'n1', toId: 'n2'),
              FlowchartEdge(id: 'e2', fromId: 'n2', toId: 'n3'),
            ],
          ),
          explanation:
              'Map START/END to Terminators, INPUT/OUTPUT to Parallelograms, and IF to a Decision diamond.',
          explanationLocalized: {
            'en':
                'Map START/END to Terminators, INPUT/OUTPUT to Parallelograms, and IF to a Decision diamond.',
            'ms':
                'Petakan START/END kepada Terminator, INPUT/OUTPUT kepada Paralelogram, dan IF kepada berlian Keputusan.',
          },
        );

      case 'flowchart_error_correction':
        return const QuizQuestion(
          id: 'demo_flowchart_error_correction',
          type: QuizQuestionType.flowchartBuilder,
          canonicalTypeId: 'flowchart_error_correction',
          flowchartMode: FlowchartQuestionMode.completeMissingSymbols,
          question:
              'The flowchart below is disconnected. Fix the missing link so Input number connects to End.',
          questionLocalized: {
            'en':
                'The flowchart below is disconnected. Fix the missing link so Input number connects to End.',
            'ms':
                'Carta alir di bawah terputus. Betulkan sambungan yang hilang supaya Input number bersambung ke End.',
          },
          starterFlowchart: FlowchartGraph(
            nodes: [
              FlowchartNode(
                  id: 'n1', type: FlowchartSymbolType.start, label: 'Start', x: 180, y: 20),
              FlowchartNode(
                  id: 'n2', type: FlowchartSymbolType.input, label: 'Input number', x: 174, y: 110),
              FlowchartNode(
                  id: 'n3', type: FlowchartSymbolType.end, label: 'End', x: 180, y: 220),
            ],
            edges: [
              FlowchartEdge(id: 'e1', fromId: 'n1', toId: 'n2'),
            ],
          ),
          expectedFlowchart: FlowchartGraph(
            nodes: [
              FlowchartNode(
                  id: 'n1', type: FlowchartSymbolType.start, label: 'Start', x: 180, y: 20),
              FlowchartNode(
                  id: 'n2', type: FlowchartSymbolType.input, label: 'Input number', x: 174, y: 110),
              FlowchartNode(
                  id: 'n3', type: FlowchartSymbolType.end, label: 'End', x: 180, y: 220),
            ],
            edges: [
              FlowchartEdge(id: 'e1', fromId: 'n1', toId: 'n2'),
              FlowchartEdge(id: 'e2', fromId: 'n2', toId: 'n3'),
            ],
          ),
          explanation:
              'Connect Input number to End so every node lies on a valid flow path.',
          explanationLocalized: {
            'en':
                'Connect Input number to End so every node lies on a valid flow path.',
            'ms':
                'Sambungkan Input number ke End supaya aliran carta alir lengkap.',
          },
        );

      case 'audio_listening':
        return QuizQuestion(
          id: 'demo_audio_listening',
          type: QuizQuestionType.multipleChoice,
          canonicalTypeId: 'audio_listening',
          question:
              'Listen to the lab safety briefing. What should you do FIRST before measuring resistance?',
          questionLocalized: const {
            'en':
                'Listen to the lab safety briefing. What should you do FIRST before measuring resistance?',
            'ms':
                'Dengar taklimat keselamatan makmal. Apakah langkah PERTAMA sebelum mengukur rintangan?',
          },
          audioTranscript:
              'Before connecting an ohmmeter to a resistor, always switch off the circuit power supply and discharge any capacitors.',
          options: const [
            'Turn off the circuit power supply',
            'Increase the voltage to maximum',
            'Touch both probes with bare fingers',
          ],
          correctOptionIndex: 0,
          explanation:
              'Measuring resistance on a live circuit can give false readings or damage the multimeter.',
          explanationLocalized: const {
            'en':
                'Measuring resistance on a live circuit can give false readings or damage the multimeter.',
            'ms':
                'Mengukur rintangan pada litar hidup boleh memberi bacaan salah atau merosakkan multimeter.',
          },
        );

      case 'video_comprehension':
        return QuizQuestion(
          id: 'demo_video_comprehension',
          type: QuizQuestionType.multipleChoice,
          canonicalTypeId: 'video_comprehension',
          question:
              'Watch the short clip below. What biological process is the honeybee performing on the flower?',
          questionLocalized: const {
            'en':
                'Watch the short clip below. What biological process is the honeybee performing on the flower?',
            'ms':
                'Tonton klip ringkas di bawah. Apakah proses biologi yang dilakukan oleh lebah pada bunga tersebut?',
          },
          videoUrl:
              'https://flutter.github.io/assets-for-api-docs/assets/videos/bee.mp4',
          options: const [
            'Pollination while collecting nectar',
            'Photosynthesis in the roots',
            'Mitosis cell division',
          ],
          correctOptionIndex: 0,
          explanation:
              'As the bee collects nectar, pollen grains stick to its body and transfer between flowers (pollination).',
          explanationLocalized: const {
            'en':
                'As the bee collects nectar, pollen grains stick to its body and transfer between flowers (pollination).',
            'ms':
                'Semasa lebah mengumpul nektar, butir debunga melekat pada badannya dan dipindahkan ke bunga lain (pendebungaan).',
          },
        );

      case 'speech_pronunciation':
        return QuizQuestion(
          id: 'demo_speech_pronunciation',
          type: QuizQuestionType.shortAnswer,
          canonicalTypeId: 'speech_pronunciation',
          question: 'Practice pronouncing this key engineering term clearly:',
          questionLocalized: const {
            'en': 'Practice pronouncing this key engineering term clearly:',
            'ms': 'Berlatih menyebut istilah kejuruteraan ini dengan jelas:',
          },
          interactionData: const {
            'targetPhrase': 'Semiconductor',
            'phonetic': '/ˌsem.i.kənˈdʌk.tər/',
          },
          sampleAnswer: 'Semiconductor',
          explanation:
              'Clear pronunciation helps during technical presentations and viva assessments.',
          explanationLocalized: const {
            'en':
                'Clear pronunciation helps during technical presentations and viva assessments.',
            'ms':
                'Sebutan yang jelas membantu semasa pembentangan teknikal dan penilaian viva.',
          },
        );

      case 'transcription':
        return const QuizQuestion(
          id: 'demo_transcription',
          type: QuizQuestionType.audioQuestion,
          canonicalTypeId: 'transcription',
          question:
              'Listen to the audio clip and type the exact sentence you hear:',
          questionLocalized: {
            'en':
                'Listen to the audio clip and type the exact sentence you hear:',
            'ms':
                'Dengar klip audio dan taip ayat tepat yang anda dengar:',
          },
          sampleAnswer:
              'Always switch off the power supply before measuring resistance.',
          acceptableAnswers: [
            'switch off',
            'power supply',
            'measuring resistance',
          ],
          explanation:
              'Accurate transcription confirms you heard the exact technical instruction.',
          explanationLocalized: {
            'en':
                'Accurate transcription confirms you heard the exact technical instruction.',
            'ms':
                'Transkripsi yang tepat mengesahkan anda mendengar arahan teknikal dengan betul.',
          },
        );

      case 'short_answer':
        return const QuizQuestion(
          id: 'demo_short_answer',
          type: QuizQuestionType.shortAnswer,
          canonicalTypeId: 'short_answer',
          question:
              'Explain briefly why Ohm\'s Law (\$R = V / I\$) is useful when choosing a resistor for an LED.',
          questionLocalized: {
            'en':
                'Explain briefly why Ohm\'s Law (\$R = V / I\$) is useful when choosing a resistor for an LED.',
            'ms':
                'Terangkan secara ringkas mengapa Hukum Ohm (\$R = V / I\$) berguna semasa memilih perintang untuk LED.',
          },
          sampleAnswer:
              'It calculates the exact resistance needed to limit current and protect the LED from burning out.',
          acceptableAnswers: ['current', 'limit', 'resistance', 'protect', 'led'],
          explanation:
              'Without a current-limiting resistor calculated via Ohm\'s Law, excess current can damage the LED.',
          explanationLocalized: {
            'en':
                'Without a current-limiting resistor calculated via Ohm\'s Law, excess current can damage the LED.',
            'ms':
                'Tanpa perintang pengehad arus yang dikira menggunakan Hukum Ohm, arus berlebihan boleh merosakkan LED.',
          },
        );

      case 'compare_contrast':
        return const QuizQuestion(
          id: 'demo_compare_contrast',
          type: QuizQuestionType.shortAnswer,
          canonicalTypeId: 'compare_contrast',
          question:
              'Compare and contrast Series circuits and Parallel circuits.',
          questionLocalized: {
            'en':
                'Compare and contrast Series circuits and Parallel circuits.',
            'ms': 'Bandingkan dan bezakan antara litar Siri dan litar Selari.',
          },
          sampleAnswer:
              'Both carry electrical current from a source, but series has one path (same current) while parallel has multiple branches (same voltage).',
          acceptableAnswers: ['current', 'voltage', 'path', 'branch'],
          explanation:
              'In series circuits current is identical everywhere; in parallel circuits voltage is identical across every branch.',
          explanationLocalized: {
            'en':
                'In series circuits current is identical everywhere; in parallel circuits voltage is identical across every branch.',
            'ms':
                'Dalam litar siri arus adalah sama di semua titik; dalam litar selari voltan adalah sama pada setiap cabang.',
          },
        );

      case 'weak_topic_check':
        return const QuizQuestion(
          id: 'demo_weak_topic_check',
          type: QuizQuestionType.shortAnswer,
          canonicalTypeId: 'weak_topic_check',
          question:
              'Which subtopics would you like more practice on? We will tailor your next practice quiz to help you master them.',
          questionLocalized: {
            'en':
                'Which subtopics would you like more practice on? We will tailor your next practice quiz to help you master them.',
            'ms':
                'Subtopik manakah yang anda mahu lebih banyak latihan? Kami akan sesuaikan kuiz latihan seterusnya untuk bantu anda kuasainya.',
          },
          options: [
            'Ohm\'s Law Calculations (\$V = I \\times R\$)',
            'Series vs Parallel Resistance',
            'Kirchhoff\'s Voltage & Current Laws',
            'LED Current-Limiting Resistor Design',
          ],
          sampleAnswer: 'Adaptive practice preferences saved.',
          explanation:
              'Selected subtopics will be prioritized in your next personalized practice quiz.',
          explanationLocalized: {
            'en':
                'Selected subtopics will be prioritized in your next personalized practice quiz.',
            'ms':
                'Subtopik yang dipilih akan diutamakan dalam kuiz latihan peribadi anda seterusnya.',
          },
        );

      case 'subtopic_confidence':
        return const QuizQuestion(
          id: 'demo_subtopic_confidence',
          type: QuizQuestionType.shortAnswer,
          canonicalTypeId: 'subtopic_confidence',
          question:
              'Rate your confidence (1 = Need help, 5 = Mastered) for each subtopic below:',
          questionLocalized: {
            'en':
                'Rate your confidence (1 = Need help, 5 = Mastered) for each subtopic below:',
            'ms':
                'Nilai tahap keyakinan anda (1 = Perlu bantuan, 5 = Kuasai) bagi setiap subtopik di bawah:',
          },
          options: [
            'Ohm\'s Law (\$V = I \\times R\$)',
            'Series Circuits',
            'Parallel Circuits',
          ],
          sampleAnswer: 'Subtopic confidence profile recorded.',
          explanation:
              'Any subtopic rated 1 or 2 is automatically queued for extra personalized practice.',
          explanationLocalized: {
            'en':
                'Any subtopic rated 1 or 2 is automatically queued for extra personalized practice.',
            'ms':
                'Sebarang subtopik bertahap 1 atau 2 akan dimasukkan automatik ke latihan tambahan anda.',
          },
        );

      case 'self_assessment':
        return const QuizQuestion(
          id: 'demo_self_assessment',
          type: QuizQuestionType.shortAnswer,
          canonicalTypeId: 'self_assessment',
          question:
              'Check each skill you feel ready to perform before moving to the next module:',
          questionLocalized: {
            'en':
                'Check each skill you feel ready to perform before moving to the next module:',
            'ms':
                'Tandakan setiap kemahiran yang anda yakin boleh lakukan sebelum ke modul seterusnya:',
          },
          options: [
            'Calculate current using \$I = V / R\$',
            'Identify series vs parallel circuit branches',
            'Choose a safe current-limiting resistor for an LED',
          ],
          sampleAnswer: 'Self-assessment checklist completed.',
          explanation:
              'Review any unchecked skills before advancing to the next topic.',
          explanationLocalized: {
            'en':
                'Review any unchecked skills before advancing to the next topic.',
            'ms':
                'Semak semula kemahiran yang belum ditanda sebelum meneruskan ke topik seterusnya.',
          },
        );

      default:
        // Open-ended / Show Your Working / Reflection / Long Answer
        return QuizQuestion(
          id: 'demo_${cap.typeId}',
          type: cap.quizQuestionType ?? QuizQuestionType.shortAnswer,
          question:
              'Explain briefly why Ohm\'s Law is useful when choosing a resistor for an LED.',
          questionLocalized: {
            'en':
                'Explain briefly why Ohm\'s Law is useful when choosing a resistor for an LED.',
            'ms':
                'Terangkan secara ringkas mengapa Hukum Ohm berguna semasa memilih perintang untuk LED.',
          },
          sampleAnswer:
              'Ohm\'s Law (R = V / I) helps calculate the exact resistance needed to limit current and protect the LED from burning out.',
          acceptableAnswers: const ['current', 'limit', 'resistance', 'protect', 'led'],
          explanation:
              'Without a current-limiting resistor calculated via Ohm\'s Law, excess current can damage the LED.',
          explanationLocalized: {
            'en':
                'Without a current-limiting resistor calculated via Ohm\'s Law, excess current can damage the LED.',
            'ms':
                'Tanpa perintang pengehad arus yang dikira menggunakan Hukum Ohm, arus berlebihan boleh merosakkan LED.',
          },
        );
    }
  }

  static String _specializedMcqPromptEn(String typeId) {
    return switch (typeId) {
      'odd_one_out' => 'Select the ODD ONE OUT among these electrical components:',
      'identify_incorrect_statement' =>
        'Identify the INCORRECT statement about SI units:',
      'scenario_based' =>
        'An LED in a 5 V circuit glows dimly then burns out quickly. What is the best action?',
      'assertion_reason' => 'Judge each statement below.',
      'assertion_reason_mcq' => 'Choose the best conclusion.',
      'formula_selection' =>
        'Which formula calculates electrical power using voltage and current?',
      'fault_diagnosis' =>
        'A lamp does not light up and the fuse is blown. What is the most likely fault?',
      'find_bug' =>
        'Which issue causes the loop below to compute 0 instead of the sum 1+2+3+4?',
      _ => 'Select the most accurate technical option:',
    };
  }

  static String _specializedMcqPromptMs(String typeId) {
    return switch (typeId) {
      'odd_one_out' => 'Pilih SATU item yang BERBEZA antara komponen elektrik berikut:',
      'identify_incorrect_statement' =>
        'Kenal pasti pernyataan yang SALAH tentang unit SI:',
      'scenario_based' =>
        'Sebuah LED dalam litar 5 V menyala terang seketika lalu terbakar. Apakah tindakan terbaik?',
      'assertion_reason' => 'Nilaikan setiap pernyataan di bawah.',
      'assertion_reason_mcq' => 'Pilih kesimpulan yang paling tepat.',
      'formula_selection' =>
        'Formula manakah mengira kuasa elektrik menggunakan voltan dan arus?',
      'fault_diagnosis' =>
        'Lampu tidak menyala dan fius didapati putus. Apakah punca kerosakan paling mungkin?',
      'find_bug' =>
        'Apakah ralat yang menyebabkan gelung di bawah menghasilkan 0 dan bukannya jumlah 1+2+3+4?',
      _ => 'Pilih pilihan teknikal yang paling tepat:',
    };
  }

  static List<String> _specializedMcqOptions(String typeId) {
    return switch (typeId) {
      'odd_one_out' => const ['Wooden Ruler', 'Resistor', 'Capacitor', 'Inductor'],
      'identify_incorrect_statement' => const [
        'Mass is measured in Newtons (N)',
        'Length is measured in Meters (m)',
        'Time is measured in Seconds (s)',
        'Current is measured in Amperes (A)',
      ],
      'scenario_based' => const [
        'Add a current-limiting resistor in series with the LED',
        'Double the battery voltage to 10 V',
        'Remove all wires and connect directly to AC mains',
        'Replace the LED with a thicker copper wire',
      ],
      'assertion_reason' || 'assertion_reason_mcq' => const [
        'Both true, Reason explains Assertion',
        'Assertion is true, Reason is false',
        'Assertion is false, Reason is true',
        'Both Assertion and Reason are false',
      ],
      'formula_selection' => const [
          r'$P = V \times I$',
          r'$P = \frac{V}{I}$',
          r'$P = \frac{I}{R}$',
          r'$P = V + I$',
        ],
      'fault_diagnosis' => const [
        'Short circuit causing excessive current',
        'Open switch in parallel branch',
        'Clean battery terminals',
        'Low room temperature',
      ],
      'find_bug' => const [
        'Line 3 multiplies by i instead of adding i (0 * i stays 0)',
        'range(1, 5) is invalid Python syntax',
        'print(total) must be inside the loop',
        'total cannot start at 0',
      ],
      _ => const [
        'Correct technical answer (Option A)',
        'Plausible distractor B',
        'Plausible distractor C',
        'Plausible distractor D',
      ],
    };
  }

  /// All 14 interactive Pseudocode Playground test cases (Section 14).
  static List<PseudocodePlaygroundCase> pseudocodePlaygroundCases() {
    return [
      const PseudocodePlaygroundCase(
        testNumber: 1,
        id: 'ps_t1',
        titleEn: 'Test 1 — Basic Input and Output',
        titleMs: 'Ujian 1 — Input dan Output Asas',
        problemEn: 'Ask the user to enter their name and display a greeting.',
        problemMs: 'Minta pengguna memasukkan nama dan paparkan ucapan.',
        modeTag: 'Input & Output',
        starterPseudocode: 'START\n  INPUT name\n  \nEND',
        expectedPseudocode: ['START', 'INPUT name', 'OUTPUT "Hello", name', 'END'],
      ),
      const PseudocodePlaygroundCase(
        testNumber: 2,
        id: 'ps_t2',
        titleEn: 'Test 2 — Simple Calculation',
        titleMs: 'Ujian 2 — Pengiraan Mudah',
        problemEn: 'Ask the user to enter two numbers (A and B) and calculate their sum.',
        problemMs: 'Minta pengguna masukkan dua nombor (A dan B) dan kira jumlahnya.',
        modeTag: 'Variables & Arithmetic',
        starterPseudocode: 'START\n  INPUT A\n  INPUT B\n  \nEND',
        expectedPseudocode: ['START', 'INPUT A', 'INPUT B', 'SET total = A + B', 'OUTPUT total', 'END'],
      ),
      const PseudocodePlaygroundCase(
        testNumber: 3,
        id: 'ps_t3',
        titleEn: 'Test 3 — IF / ELSE',
        titleMs: 'Ujian 3 — IF / ELSE',
        problemEn: 'Determine whether an input number is Positive or Negative.',
        problemMs: 'Tentukan sama ada nombor input adalah Positif atau Negatif.',
        modeTag: 'Decision Branching',
        starterPseudocode: 'START\n  INPUT number\n  IF number >= 0 THEN\n    OUTPUT "Positive"\n  ELSE\n    \n  ENDIF\nEND',
        expectedPseudocode: [
          'START',
          'INPUT number',
          'IF number >= 0 THEN',
          'OUTPUT "Positive"',
          'ELSE',
          'OUTPUT "Negative"',
          'ENDIF',
          'END',
        ],
      ),
      const PseudocodePlaygroundCase(
        testNumber: 4,
        id: 'ps_t4',
        titleEn: 'Test 4 — Nested IF',
        titleMs: 'Ujian 4 — IF Bersarang',
        problemEn: 'Determine whether a student mark (>=80 Distinction, >=50 Pass, else Fail).',
        problemMs: 'Tentukan gred pelajar (>=80 Cemerlang, >=50 Lulus, selainnya Gagal).',
        modeTag: 'Nested Condition',
        starterPseudocode: 'START\n  INPUT mark\n  IF mark >= 50 THEN\n    IF mark >= 80 THEN\n      OUTPUT "Distinction"\n    ELSE\n      OUTPUT "Pass"\n    ENDIF\n  ELSE\n    OUTPUT "Fail"\n  ENDIF\nEND',
        expectedPseudocode: [
          'START',
          'INPUT mark',
          'IF mark >= 50 THEN',
          'IF mark >= 80 THEN',
          'OUTPUT "Distinction"',
          'ELSE',
          'OUTPUT "Pass"',
          'ENDIF',
          'ELSE',
          'OUTPUT "Fail"',
          'ENDIF',
          'END',
        ],
      ),
      const PseudocodePlaygroundCase(
        testNumber: 5,
        id: 'ps_t5',
        titleEn: 'Test 5 — WHILE Loop',
        titleMs: 'Ujian 5 — Gelung WHILE',
        problemEn: 'Display numbers from 1 to 5 using a WHILE loop.',
        problemMs: 'Paparkan nombor 1 hingga 5 menggunakan gelung WHILE.',
        modeTag: 'WHILE Loop',
        starterPseudocode: 'START\n  SET count = 1\n  WHILE count <= 5 DO\n    OUTPUT count\n    SET count = count + 1\n  ENDWHILE\nEND',
        expectedPseudocode: [
          'START',
          'SET count = 1',
          'WHILE count <= 5 DO',
          'OUTPUT count',
          'SET count = count + 1',
          'ENDWHILE',
          'END',
        ],
      ),
      const PseudocodePlaygroundCase(
        testNumber: 6,
        id: 'ps_t6',
        titleEn: 'Test 6 — FOR Loop',
        titleMs: 'Ujian 6 — Gelung FOR',
        problemEn: 'Display multiplication table values for 2 (2 * i for i = 1 to 5).',
        problemMs: 'Paparkan nilai sifir 2 (2 * i untuk i = 1 hingga 5).',
        modeTag: 'FOR Loop',
        starterPseudocode: 'START\n  FOR i = 1 TO 5 DO\n    OUTPUT 2 * i\n  ENDFOR\nEND',
        expectedPseudocode: [
          'START',
          'FOR i = 1 TO 5 DO',
          'OUTPUT 2 * i',
          'ENDFOR',
          'END',
        ],
      ),
      const PseudocodePlaygroundCase(
        testNumber: 7,
        id: 'ps_t7',
        titleEn: 'Test 7 — REPEAT / UNTIL',
        titleMs: 'Ujian 7 — Gelung REPEAT / UNTIL',
        problemEn: 'Repeat asking for a positive number until number > 0.',
        problemMs: 'Ulang minta nombor positif sehingga nombor > 0.',
        modeTag: 'REPEAT-UNTIL',
        starterPseudocode: 'START\n  REPEAT\n    INPUT number\n  UNTIL number > 0\n  OUTPUT number\nEND',
        expectedPseudocode: [
          'START',
          'REPEAT',
          'INPUT number',
          'UNTIL number > 0',
          'OUTPUT number',
          'END',
        ],
      ),
      const PseudocodePlaygroundCase(
        testNumber: 8,
        id: 'ps_t8',
        titleEn: 'Test 8 — Find & Fix Syntax Error',
        titleMs: 'Ujian 8 — Cari & Betulkan Ralat Sintaks',
        problemEn: 'This pseudocode is missing ENDIF and END. Run Validation and fix the errors!',
        problemMs: 'Pseudokod ini kehilangan ENDIF dan END. Jalankan Semak Sintaks dan betulkan!',
        modeTag: 'Debug Syntax',
        starterPseudocode: 'START\n  INPUT score\n  IF score >= 50 THEN\n    OUTPUT "Pass"\n  ELSE\n    OUTPUT "Fail"',
        expectedPseudocode: [
          'START',
          'INPUT score',
          'IF score >= 50 THEN',
          'OUTPUT "Pass"',
          'ELSE',
          'OUTPUT "Fail"',
          'ENDIF',
          'END',
        ],
      ),
      const PseudocodePlaygroundCase(
        testNumber: 9,
        id: 'ps_t9',
        titleEn: 'Test 9 — Code to Pseudocode',
        titleMs: 'Ujian 9 — Kod ke Pseudokod',
        problemEn: 'Translate the Python snippet into structured CloudeX pseudocode.',
        problemMs: 'Terjemahkan kod Python di bawah kepada pseudokod berstruktur.',
        modeTag: 'Code -> Pseudocode',
        referenceCode: 'age = int(input())\nif age >= 18:\n    print("Adult")\nelse:\n    print("Minor")',
        starterPseudocode: 'START\n  \nEND',
        expectedPseudocode: [
          'START',
          'INPUT age',
          'IF age >= 18 THEN',
          'OUTPUT "Adult"',
          'ELSE',
          'OUTPUT "Minor"',
          'ENDIF',
          'END',
        ],
      ),
      const PseudocodePlaygroundCase(
        testNumber: 10,
        id: 'ps_t10',
        titleEn: 'Test 10 — Pseudocode to Flowchart',
        titleMs: 'Ujian 10 — Pseudokod ke Carta Alir',
        problemEn: 'Generate or build the matching flowchart from the given pseudocode.',
        problemMs: 'Jana atau bina carta alir yang sepadan daripada pseudokod diberi.',
        modeTag: 'Pseudocode -> Flowchart',
        referenceCode: 'START\n  INPUT x\n  SET y = x * 2\n  OUTPUT y\nEND',
        starterFlowchart: const FlowchartGraph(
          nodes: [
            FlowchartNode(id: 'n1', type: FlowchartSymbolType.start, label: 'START', x: 180, y: 20),
            FlowchartNode(id: 'n2', type: FlowchartSymbolType.input, label: 'INPUT x', x: 174, y: 110),
          ],
        ),
        expectedFlowchart: const FlowchartGraph(
          nodes: [
            FlowchartNode(id: 'n1', type: FlowchartSymbolType.start, label: 'START', x: 180, y: 20),
            FlowchartNode(id: 'n2', type: FlowchartSymbolType.input, label: 'INPUT x', x: 174, y: 110),
            FlowchartNode(id: 'n3', type: FlowchartSymbolType.process, label: 'y = x * 2', x: 174, y: 200),
            FlowchartNode(id: 'n4', type: FlowchartSymbolType.output, label: 'OUTPUT y', x: 174, y: 290),
            FlowchartNode(id: 'n5', type: FlowchartSymbolType.end, label: 'END', x: 180, y: 380),
          ],
          edges: [
            FlowchartEdge(id: 'e1', fromId: 'n1', toId: 'n2'),
            FlowchartEdge(id: 'e2', fromId: 'n2', toId: 'n3'),
            FlowchartEdge(id: 'e3', fromId: 'n3', toId: 'n4'),
            FlowchartEdge(id: 'e4', fromId: 'n4', toId: 'n5'),
          ],
        ),
      ),
      const PseudocodePlaygroundCase(
        testNumber: 11,
        id: 'ps_t11',
        titleEn: 'Test 11 — Flowchart to Pseudocode',
        titleMs: 'Ujian 11 — Carta Alir ke Pseudokod',
        problemEn: 'Inspect the flowchart below and write the matching pseudocode.',
        problemMs: 'Teliti carta alir di bawah dan tulis pseudokod yang sepadan.',
        modeTag: 'Flowchart -> Pseudocode',
        starterFlowchart: const FlowchartGraph(
          nodes: [
            FlowchartNode(id: 'n1', type: FlowchartSymbolType.start, label: 'START', x: 180, y: 20),
            FlowchartNode(id: 'n2', type: FlowchartSymbolType.input, label: 'INPUT n', x: 174, y: 110),
            FlowchartNode(id: 'n3', type: FlowchartSymbolType.output, label: 'OUTPUT n', x: 174, y: 200),
            FlowchartNode(id: 'n4', type: FlowchartSymbolType.end, label: 'END', x: 180, y: 290),
          ],
          edges: [
            FlowchartEdge(id: 'e1', fromId: 'n1', toId: 'n2'),
            FlowchartEdge(id: 'e2', fromId: 'n2', toId: 'n3'),
            FlowchartEdge(id: 'e3', fromId: 'n3', toId: 'n4'),
          ],
        ),
        starterPseudocode: 'START\n  \nEND',
        expectedPseudocode: ['START', 'INPUT n', 'OUTPUT n', 'END'],
      ),
      PseudocodePlaygroundCase(
        testNumber: 12,
        id: 'ps_t12',
        titleEn: 'Test 12 — Code Tracing',
        titleMs: 'Ujian 12 — Jejak Kod',
        problemEn: 'Complete the variable trace table for the pseudocode.',
        problemMs: 'Lengkapkan jadual jejak pemboleh ubah bagi pseudokod.',
        modeTag: 'Trace Table',
        interactiveQuestion: _buildQuestionForCapability(
          BtxCapabilityRegistry.lookup('code_tracing')!,
        ),
      ),
      PseudocodePlaygroundCase(
        testNumber: 13,
        id: 'ps_t13',
        titleEn: 'Test 13 — Predict the Output',
        titleMs: 'Ujian 13 — Ramal Output',
        problemEn: 'Read the pseudocode and predict the exact printed output.',
        problemMs: 'Baca pseudokod dan ramalkan output tepat yang dicetak.',
        modeTag: 'Predict Output',
        interactiveQuestion: _buildQuestionForCapability(
          BtxCapabilityRegistry.lookup('predict_output')!,
        ),
      ),
      const PseudocodePlaygroundCase(
        testNumber: 14,
        id: 'ps_t14',
        titleEn: 'Test 14 — Flowchart Error Correction',
        titleMs: 'Ujian 14 — Pembetulan Ralat Carta Alir',
        problemEn: 'Repair the missing connection from Input to End in this flowchart.',
        problemMs: 'Baiki sambungan yang hilang dari Input ke Tamat dalam carta alir ini.',
        modeTag: 'Flowchart Repair',
        starterFlowchart: const FlowchartGraph(
          nodes: [
            FlowchartNode(id: 'n1', type: FlowchartSymbolType.start, label: 'Start', x: 180, y: 20),
            FlowchartNode(id: 'n2', type: FlowchartSymbolType.input, label: 'Input x', x: 174, y: 110),
            FlowchartNode(id: 'n3', type: FlowchartSymbolType.end, label: 'End', x: 180, y: 220),
          ],
          edges: [
            FlowchartEdge(id: 'e1', fromId: 'n1', toId: 'n2'),
          ],
        ),
        expectedFlowchart: const FlowchartGraph(
          nodes: [
            FlowchartNode(id: 'n1', type: FlowchartSymbolType.start, label: 'Start', x: 180, y: 20),
            FlowchartNode(id: 'n2', type: FlowchartSymbolType.input, label: 'Input x', x: 174, y: 110),
            FlowchartNode(id: 'n3', type: FlowchartSymbolType.end, label: 'End', x: 180, y: 220),
          ],
          edges: [
            FlowchartEdge(id: 'e1', fromId: 'n1', toId: 'n2'),
            FlowchartEdge(id: 'e2', fromId: 'n2', toId: 'n3'),
          ],
        ),
      ),
    ];
  }
}
