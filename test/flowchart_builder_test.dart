import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cloudex/models/flowchart_model.dart';
import 'package:cloudex/models/quiz_learning_model.dart';
import 'package:cloudex/screens/learn_quiz_engine_screen.dart';
import 'package:cloudex/services/btx_package_service.dart';
import 'package:cloudex/services/learn_service.dart';
import 'package:cloudex/widgets/flowchart_builder_widget.dart';

Uint8List _buildRawZip(Map<String, Uint8List> files) {
  final out = BytesBuilder(copy: false);
  final cd = BytesBuilder(copy: false);
  int offset = 0;
  for (final e in files.entries) {
    final name = utf8.encode(e.key);
    final data = e.value;
    final lfh = ByteData(30)
      ..setUint32(0, 0x04034b50, Endian.little)
      ..setUint16(4, 20, Endian.little)
      ..setUint16(6, 0x0800, Endian.little)
      ..setUint32(18, data.length, Endian.little)
      ..setUint32(22, data.length, Endian.little)
      ..setUint16(26, name.length, Endian.little);
    out.add(lfh.buffer.asUint8List());
    out.add(name);
    out.add(data);

    final cdh = ByteData(46)
      ..setUint32(0, 0x02014b50, Endian.little)
      ..setUint16(4, 20, Endian.little)
      ..setUint16(6, 20, Endian.little)
      ..setUint16(8, 0x0800, Endian.little)
      ..setUint32(20, data.length, Endian.little)
      ..setUint32(24, data.length, Endian.little)
      ..setUint16(28, name.length, Endian.little)
      ..setUint32(42, offset, Endian.little);
    cd.add(cdh.buffer.asUint8List());
    cd.add(name);
    offset += 30 + name.length + data.length;
  }
  final cdBytes = cd.toBytes();
  out.add(cdBytes);
  final eocd = ByteData(22)
    ..setUint32(0, 0x06054b50, Endian.little)
    ..setUint16(8, files.length, Endian.little)
    ..setUint16(10, files.length, Endian.little)
    ..setUint32(12, cdBytes.length, Endian.little)
    ..setUint32(16, offset, Endian.little);
  out.add(eocd.buffer.asUint8List());
  return out.toBytes();
}

FlowchartGraph _expectedIfElseFlowchart() {
  return const FlowchartGraph(
    nodes: [
      FlowchartNode(id: 's', type: FlowchartSymbolType.start, label: 'Start', x: 100, y: 20),
      FlowchartNode(id: 'p1', type: FlowchartSymbolType.process, label: 'number = 10', x: 100, y: 90),
      FlowchartNode(id: 'd1', type: FlowchartSymbolType.decision, label: 'number > 0?', x: 100, y: 170),
      FlowchartNode(id: 'o1', type: FlowchartSymbolType.output, label: 'Positive', x: 20, y: 270),
      FlowchartNode(id: 'o2', type: FlowchartSymbolType.output, label: 'Negative', x: 200, y: 270),
      FlowchartNode(id: 'e', type: FlowchartSymbolType.end, label: 'End', x: 100, y: 360),
    ],
    edges: [
      FlowchartEdge(id: 'e1', fromId: 's', toId: 'p1'),
      FlowchartEdge(id: 'e2', fromId: 'p1', toId: 'd1'),
      FlowchartEdge(id: 'e3', fromId: 'd1', toId: 'o1', branchLabel: 'True'),
      FlowchartEdge(id: 'e4', fromId: 'd1', toId: 'o2', branchLabel: 'False'),
      FlowchartEdge(id: 'e5', fromId: 'o1', toId: 'e'),
      FlowchartEdge(id: 'e6', fromId: 'o2', toId: 'e'),
    ],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Flowchart & Pseudocode Logical Evaluator + Security', () {
    test('Ignores visual (x,y) coordinates and awards 100% for equivalent logic', () {
      final expected = _expectedIfElseFlowchart();
      // Completely different positions & node IDs
      const student = FlowchartGraph(
        nodes: [
          FlowchartNode(id: 'a', type: FlowchartSymbolType.start, label: 'Start', x: 320, y: 40),
          FlowchartNode(id: 'b', type: FlowchartSymbolType.process, label: 'number = 10', x: 10, y: 150),
          FlowchartNode(id: 'c', type: FlowchartSymbolType.decision, label: 'number > 0', x: 400, y: 220),
          FlowchartNode(id: 'd', type: FlowchartSymbolType.output, label: 'Output Positive', x: 15, y: 410),
          FlowchartNode(id: 'f', type: FlowchartSymbolType.output, label: 'Output Negative', x: 350, y: 410),
          FlowchartNode(id: 'g', type: FlowchartSymbolType.end, label: 'End', x: 200, y: 500),
        ],
        edges: [
          FlowchartEdge(id: 'x1', fromId: 'a', toId: 'b'),
          FlowchartEdge(id: 'x2', fromId: 'b', toId: 'c'),
          FlowchartEdge(id: 'x3', fromId: 'c', toId: 'd', branchLabel: 'Yes'),
          FlowchartEdge(id: 'x4', fromId: 'c', toId: 'f', branchLabel: 'No'),
          FlowchartEdge(id: 'x5', fromId: 'd', toId: 'g'),
          FlowchartEdge(id: 'x6', fromId: 'f', toId: 'g'),
        ],
      );

      final res = FlowchartEvaluator.evaluate(student: student, expected: expected);
      expect(res.scorePercent, 100);
      expect(res.isPassed, isTrue);
      expect(res.missingComponents, isEmpty);
      expect(res.incorrectConnections, isEmpty);
      expect(res.localizedTrace('en').join(' '), contains('diamond'));
      expect(res.localizedTrace('ms').join(' '), contains('berlian'));
    });

    test('Gives partial marks and identifies missing nodes & connections', () {
      final expected = _expectedIfElseFlowchart();
      const partialStudent = FlowchartGraph(
        nodes: [
          FlowchartNode(id: 'a', type: FlowchartSymbolType.start, label: 'Start'),
          FlowchartNode(id: 'b', type: FlowchartSymbolType.process, label: 'number = 10'),
          FlowchartNode(id: 'c', type: FlowchartSymbolType.decision, label: 'number > 0?'),
        ],
        edges: [
          FlowchartEdge(id: 'x1', fromId: 'a', toId: 'b'),
          FlowchartEdge(id: 'x2', fromId: 'b', toId: 'c'),
        ],
      );

      final res = FlowchartEvaluator.evaluate(
        student: partialStudent,
        expected: expected,
      );
      expect(res.scorePercent, inInclusiveRange(25, 65));
      expect(res.isPassed, isFalse);
      expect(res.missingComponents, isNotEmpty);
      expect(res.incorrectConnections, isNotEmpty);
    });

    test('Pseudocode evaluator supports partial marks and rejects unsafe constructs', () {
      final good = FlowchartSafeInterpreter.evaluatePseudocode(
        studentLines: const [
          PseudocodeLine(id: '1', keyword: PseudocodeKeyword.start),
          PseudocodeLine(id: '2', keyword: PseudocodeKeyword.setVar, expression: 'number = 10'),
          PseudocodeLine(id: '3', keyword: PseudocodeKeyword.ifCond, expression: 'number > 0 THEN'),
          PseudocodeLine(id: '4', keyword: PseudocodeKeyword.output, expression: '"Positive"'),
          PseudocodeLine(id: '5', keyword: PseudocodeKeyword.stop),
        ],
        expectedLines: const [
          'START',
          'SET number = 10',
          'IF number > 0 THEN',
          'OUTPUT "Positive"',
          'STOP',
        ],
      );
      expect(good.scorePercent, 100);
      expect(good.isPassed, isTrue);

      final unsafe = FlowchartSafeInterpreter.evaluatePseudocode(
        studentLines: const [
          PseudocodeLine(id: '1', keyword: PseudocodeKeyword.setVar, expression: 'import os; eval("1+1")'),
        ],
        expectedLines: const ['START'],
      );
      expect(unsafe.scorePercent, 0);
      expect(unsafe.isPassed, isFalse);
    });
  });

  group('BTX Validator 4-Option Rule & New Question Types', () {
    test('Rejects 2-option MCQ and accepts 4-option MCQ, Choose Best Sentence & Flowchart', () {
      final manifest = jsonEncode({
        'format': 'BTX',
        'formatVersion': '1.0',
        'packageId': 'btx_adv_quiz',
        'packageType': 'course',
        'title': 'Programming Logic',
        'createdAt': '2026-11-13T12:00:00Z',
        'files': ['manifest.json', 'course.json'],
      });

      final badMcqCourse = jsonEncode({
        'id': 'prog_1',
        'title': {'en': 'Programming Logic', 'ms': 'Logik Pengaturcaraan'},
        'chapters': [
          {
            'id': 'ch1',
            'title': {'en': 'Intro', 'ms': 'Pengenalan'},
            'quizzes': [
              {
                'id': 'qz1',
                'title': {'en': 'Quiz', 'ms': 'Kuiz'},
                'questions': [
                  {
                    'questionId': 'Q1',
                    'type': 'multiple_choice',
                    'question': {'en': 'Only 2 options?', 'ms': 'Hanya 2 pilihan?'},
                    'options': [
                      {'id': 'A', 'text': {'en': 'Opt A', 'ms': 'Pilihan A'}},
                      {'id': 'B', 'text': {'en': 'Opt B', 'ms': 'Pilihan B'}},
                    ],
                    'correctAnswer': 'A',
                    'explanation': {'en': 'Needs 4.', 'ms': 'Perlu 4.'},
                  },
                ],
              },
            ],
          },
        ],
      });

      final badZip = _buildRawZip({
        'manifest.json': Uint8List.fromList(utf8.encode(manifest)),
        'course.json': Uint8List.fromList(utf8.encode(badMcqCourse)),
      });
      final badRes = BtxPackageService.inspectBtxBytes(badZip, fileName: 'bad_2opt.zip');
      expect(badRes.isValid, isFalse);
      expect(badRes.errorMessage, contains('at least 4 options'));

      final validCourse = jsonEncode({
        'id': 'prog_2',
        'title': {'en': 'Programming Logic', 'ms': 'Logik Pengaturcaraan'},
        'chapters': [
          {
            'id': 'ch1',
            'title': {'en': 'Decisions', 'ms': 'Keputusan'},
            'quizzes': [
              {
                'id': 'qz1',
                'title': {'en': 'Practice', 'ms': 'Latihan'},
                'questions': [
                  {
                    'questionId': 'Q1',
                    'type': 'choose_best_sentence',
                    'question': {
                      'en': 'Choose the best explanation of an IF statement:',
                      'ms': 'Pilih ayat terbaik yang menerangkan penyataan IF:',
                    },
                    'options': [
                      {'id': 'A', 'text': {'en': 'It checks a condition before choosing a path.', 'ms': 'Ia menyemak syarat sebelum memilih laluan.'}},
                      {'id': 'B', 'text': {'en': 'It deletes variables from memory.', 'ms': 'Ia memadam pemboleh ubah dari memori.'}},
                      {'id': 'C', 'text': {'en': 'It only runs at the end of a file.', 'ms': 'Ia hanya berjalan di akhir fail.'}},
                      {'id': 'D', 'text': {'en': 'It converts text into binary images.', 'ms': 'Ia menukar teks kepada imej binari.'}},
                    ],
                    'correctAnswer': 'A',
                    'explanation': {'en': 'IF branches execution based on a boolean check.', 'ms': 'IF bercabang berdasarkan semakan syarat.'},
                  },
                  {
                    'questionId': 'Q2',
                    'type': 'flowchart_builder',
                    'flowchartMode': 'codeToFlowchart',
                    'question': {'en': 'Build the flowchart for number > 0.', 'ms': 'Bina carta alir untuk number > 0.'},
                    'codeSnippet': 'number = 10\nif number > 0:\n    print("Positive")\nelse:\n    print("Negative")',
                    'expectedFlowchart': _expectedIfElseFlowchart().toJson(),
                    'explanation': {'en': 'Diamond checks number > 0.', 'ms': 'Berlian menyemak number > 0.'},
                  },
                ],
              },
            ],
          },
        ],
      });

      final goodZip = _buildRawZip({
        'manifest.json': Uint8List.fromList(utf8.encode(manifest)),
        'course.json': Uint8List.fromList(utf8.encode(validCourse)),
      });
      final goodRes = BtxPackageService.inspectBtxBytes(goodZip, fileName: 'good_adv.zip');
      expect(goodRes.isValid, isTrue, reason: goodRes.errorMessage);
      expect(goodRes.report.isFullyBilingual, isTrue);
    });
  });

  group('Mobile Flowchart & Pseudocode UI Widget Tests', () {
    testWidgets('FlowchartBuilderWidget adds symbols, undoes, redoes, and clears on mobile screen',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      FlowchartGraph latest = const FlowchartGraph();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: FlowchartBuilderWidget(
                initialGraph: const FlowchartGraph(),
                onChanged: (g) => latest = g,
              ),
            ),
          ),
        ),
      );

      expect(find.text('Start'), findsOneWidget);
      await tester.tap(find.text('Start'));
      await tester.pumpAndSettle();
      expect(latest.nodes.length, 1);

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(latest.nodes.length, 0);

      await tester.tap(find.text('Redo'));
      await tester.pumpAndSettle();
      expect(latest.nodes.length, 1);

      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();
      expect(latest.nodes.length, 0);
    });

    testWidgets('LearnQuizEngineScreen renders FlowchartBuilder & Choose Best Sentence cleanly',
        (WidgetTester tester) async {
      await LearnService.instance.ensureInitialized();
      const ch = LearnChapter(
        id: 'ch_fc',
        number: 1,
        title: 'Flowcharts',
        assessments: [
          LearnQuizAssessment(
            id: 'qz_fc',
            title: 'Logic Lab',
            questions: [
              QuizQuestion(
                id: 'q_fc_1',
                type: QuizQuestionType.flowchartBuilder,
                flowchartMode: FlowchartQuestionMode.codeToFlowchart,
                question: 'Build a Start -> End flowchart',
                codeSnippet: 'print("Hi")',
                expectedFlowchart: FlowchartGraph(
                  nodes: [
                    FlowchartNode(id: 's', type: FlowchartSymbolType.start, label: 'Start'),
                    FlowchartNode(id: 'e', type: FlowchartSymbolType.end, label: 'End'),
                  ],
                  edges: [
                    FlowchartEdge(id: 'e1', fromId: 's', toId: 'e'),
                  ],
                ),
                explanation: 'Start connects to End.',
              ),
            ],
          ),
        ],
      );
      const course = LearningTopic(
        id: 'c_fc',
        title: 'Algorithms',
        category: 'CS',
        summary: 'Learn flowcharts.',
        videoUrl: '',
        videoDuration: '',
        keyNotes: [],
        questions: [],
        chapters: [ch],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: LearnQuizEngineScreen(
            course: course,
            chapter: ch,
            assessment: ch.assessments.first,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Build a Start -> End flowchart'), findsOneWidget);
      expect(find.text('Start'), findsOneWidget);
      expect(find.text('Decision'), findsOneWidget);
    });
  });
}
