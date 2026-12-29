import 'dart:convert';
import 'dart:typed_data';

import 'package:cloudex/models/btx_capability_registry.dart';
import 'package:cloudex/models/btx_demo_catalog.dart';
import 'package:cloudex/models/flowchart_model.dart';
import 'package:cloudex/models/pseudocode_engine.dart';
import 'package:cloudex/models/quiz_learning_model.dart';
import 'package:cloudex/screens/btx_quiz_demo_lab_screen.dart';
import 'package:cloudex/services/appearance_service.dart';
import 'package:cloudex/services/btx_package_service.dart';
import 'package:cloudex/services/btx_prompt_library_service.dart';
import 'package:cloudex/services/learn_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Uint8List _buildMinimalZip(Map<String, Uint8List> files) {
  final out = BytesBuilder();
  final central = BytesBuilder();
  int offset = 0;

  for (final entry in files.entries) {
    final nameBytes = utf8.encode(entry.key);
    final data = entry.value;
    final crc = _crc32(data);

    final localHeader = ByteData(30);
    localHeader.setUint32(0, 0x04034B50, Endian.little);
    localHeader.setUint16(4, 20, Endian.little);
    localHeader.setUint16(6, 0, Endian.little);
    localHeader.setUint16(8, 0, Endian.little);
    localHeader.setUint16(10, 0, Endian.little);
    localHeader.setUint16(12, 0, Endian.little);
    localHeader.setUint32(14, crc, Endian.little);
    localHeader.setUint32(18, data.length, Endian.little);
    localHeader.setUint32(22, data.length, Endian.little);
    localHeader.setUint16(26, nameBytes.length, Endian.little);
    localHeader.setUint16(28, 0, Endian.little);

    final localBytes = localHeader.buffer.asUint8List();
    out.add(localBytes);
    out.add(nameBytes);
    out.add(data);

    final cdHeader = ByteData(46);
    cdHeader.setUint32(0, 0x02014B50, Endian.little);
    cdHeader.setUint16(4, 20, Endian.little);
    cdHeader.setUint16(6, 20, Endian.little);
    cdHeader.setUint16(8, 0, Endian.little);
    cdHeader.setUint16(10, 0, Endian.little);
    cdHeader.setUint16(12, 0, Endian.little);
    cdHeader.setUint16(14, 0, Endian.little);
    cdHeader.setUint32(16, crc, Endian.little);
    cdHeader.setUint32(20, data.length, Endian.little);
    cdHeader.setUint32(24, data.length, Endian.little);
    cdHeader.setUint16(28, nameBytes.length, Endian.little);
    cdHeader.setUint16(30, 0, Endian.little);
    cdHeader.setUint16(32, 0, Endian.little);
    cdHeader.setUint16(34, 0, Endian.little);
    cdHeader.setUint16(36, 0, Endian.little);
    cdHeader.setUint32(38, 0, Endian.little);
    cdHeader.setUint32(42, offset, Endian.little);

    central.add(cdHeader.buffer.asUint8List());
    central.add(nameBytes);

    offset += localBytes.length + nameBytes.length + data.length;
  }

  final cdBytes = central.toBytes();
  final eocd = ByteData(22);
  eocd.setUint32(0, 0x06054B50, Endian.little);
  eocd.setUint16(4, 0, Endian.little);
  eocd.setUint16(6, 0, Endian.little);
  eocd.setUint16(8, files.length, Endian.little);
  eocd.setUint16(10, files.length, Endian.little);
  eocd.setUint32(12, cdBytes.length, Endian.little);
  eocd.setUint32(16, offset, Endian.little);
  eocd.setUint16(20, 0, Endian.little);

  out.add(cdBytes);
  out.add(eocd.buffer.asUint8List());
  return out.toBytes();
}

int _crc32(Uint8List bytes) {
  int crc = 0xFFFFFFFF;
  for (final b in bytes) {
    crc ^= b;
    for (int i = 0; i < 8; i++) {
      final mask = -(crc & 1);
      crc = (crc >> 1) ^ (0xEDB88320 & mask);
    }
  }
  return crc ^ 0xFFFFFFFF;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Phase 2 & 3: Capability Registry, Language Modes & Prompt Library', () {
    test('Capability Registry tracks all 61 question types and v1.2.0 support states', () {
      expect(BtxCapabilityRegistry.totalCount, equals(61));
      expect(
        BtxCapabilityRegistry.countByState(QuestionSupportState.fullySupported),
        equals(60),
      );
      expect(
        BtxCapabilityRegistry.countByState(QuestionSupportState.partiallySupported),
        equals(0),
      );
      expect(
        BtxCapabilityRegistry.countByState(QuestionSupportState.planned),
        equals(1),
      );
      expect(
        BtxCapabilityRegistry.countByState(QuestionSupportState.unsupported),
        equals(0),
      );
      expect(BtxCapabilityRegistry.isSupportedForRuntime('simulation_based'),
          isTrue);
      expect(BtxCapabilityRegistry.isSupportedForRuntime('peer_assessment'),
          isTrue);
      expect(BtxCapabilityRegistry.isSupportedForRuntime('flowchart_builder'),
          isTrue);
      expect(BtxCapabilityRegistry.isSupportedForRuntime('speech_pronunciation'),
          isFalse);
      expect(BtxExtendedCapabilityRegistry.allExtensions.length, equals(9));
      expect(BtxExtendedCapabilityRegistry.lookup('cloudex_typography_system'),
          isNotNull);
      expect(BtxExtendedCapabilityRegistry.lookup('scientific_calculator'),
          isNotNull);
      expect(BtxExtendedCapabilityRegistry.lookup('code_block_puzzle'),
          isNotNull);
    });

    test('Validator rejects unknown/unsupported types from Capability Registry', () {
      final manifest = jsonEncode({
        'format': 'BTX',
        'formatVersion': '1.0',
        'packageId': 'btx_planned_check',
        'packageType': 'course',
        'title': 'Planned Check',
        'packageName': 'Planned Check',
        'createdAt': '2026-11-13T10:00:00Z',
        'files': ['manifest.json', 'course.json'],
      });
      final course = jsonEncode({
        'id': 'c_planned',
        'title': {'en': 'Planned Test', 'ms': 'Ujian Terancang'},
        'chapters': [
          {
            'id': 'ch1',
            'title': {'en': 'Ch 1', 'ms': 'Bab 1'},
            'quizzes': [
              {
                'id': 'qz1',
                'title': {'en': 'Quiz 1', 'ms': 'Kuiz 1'},
                'questions': [
                  {
                    'questionId': 'Q_UNSUP',
                    'type': 'hologram_3d_ar',
                    'question': {'en': 'Hol', 'ms': 'Hol'},
                  },
                ],
              },
            ],
          },
        ],
      });
      final bytes = _buildMinimalZip({
        'manifest.json': Uint8List.fromList(utf8.encode(manifest)),
        'course.json': Uint8List.fromList(utf8.encode(course)),
      });
      final res = BtxPackageService.inspectBtxBytes(bytes, fileName: 'unsup.zip');
      expect(res.isValid, isFalse);
      expect(res.errorMessage, contains('hologram_3d_ar'));
    });

    test('BtxLocalization supports en, ms, and bilingual modes cleanly', () {
      final loc = {'en': 'Resistor', 'ms': 'Perintang'};
      expect(BtxLocalization.resolve(loc, '', 'en'), equals('Resistor'));
      expect(BtxLocalization.resolve(loc, '', 'ms'), equals('Perintang'));
      expect(
        BtxLocalization.resolve(loc, '', 'bilingual'),
        equals('Resistor\nPerintang'),
      );
    });

    test('Prompt Library preserves v1.0.0–v1.2.0 and exposes v2.0.0 as latest', () async {
      expect(BtxPromptLibraryService.allPrompts.length, equals(4));
      expect(BtxPromptLibraryService.latestPrompt.version, equals('2.0.0'));
      final md = await BtxPromptLibraryService.loadPromptMarkdown();
      expect(md, contains('OFFICIAL CLOUDEX BTX CREATOR PROMPT v2.0.0'));
      expect(md, contains('COMPLETE JSON EXAMPLES FOR SUPPORTED QUIZ PATTERNS'));
    });
  });

  group('Phase 5 & 6: Pseudocode Parser, Evaluator & 4-Direction Flowchart', () {
    test('PseudocodeParser catches missing ENDIF with line-level diagnostic', () {
      const broken = '''
START
  INPUT score
  IF score >= 50 THEN
    OUTPUT "Pass"
END
''';
      final parsed = PseudocodeParser.parse(broken);
      expect(parsed.isValidSyntax, isFalse);
      expect(
        parsed.errors.any((e) => e.titleEn.contains('Missing ENDIF')),
        isTrue,
      );
    });

    test('PseudocodeEvaluator accepts logically equivalent variable names', () {
      const student = '''
START
  INPUT num1
  INPUT num2
  SET sum = num1 + num2
  OUTPUT sum
END
''';
      final eval = PseudocodeEvaluator.evaluate(
        studentSource: student,
        expectedLines: const [
          'START',
          'INPUT A',
          'INPUT B',
          'SET total = A + B',
          'OUTPUT total',
          'END',
        ],
      );
      expect(eval.syntaxPassed, isTrue);
      expect(eval.isCorrect, isTrue);
    });

    test('PseudocodeFlowchartConverter builds 4-port graph with loop back-edge and reverses cleanly', () {
      const whileCode = '''
START
  SET count = 1
  WHILE count <= 5 DO
    OUTPUT count
    SET count = count + 1
  ENDWHILE
END
''';
      final graph = PseudocodeFlowchartConverter.toFlowchart(whileCode);
      expect(graph.nodes.length, greaterThanOrEqualTo(5));
      expect(
        graph.edges.any((e) => e.edgeType == FlowchartEdgeType.loopBack),
        isTrue,
      );

      final json = graph.toJson();
      final restored = FlowchartGraph.fromJson(json);
      expect(restored.edges.length, equals(graph.edges.length));
      expect(
        restored.edges.any((e) => e.fromPort == FlowchartPort.left),
        isTrue,
      );

      final reversed = PseudocodeFlowchartConverter.fromFlowchart(graph);
      expect(reversed, contains('START'));
      expect(reversed, contains('END'));
    });
  });

  group('Phase 7: Quiz Demo Lab & 14 Pseudocode Playground Cases', () {
    test('BtxDemoCatalog exposes 61 demos and 14 Pseudocode Playground cases', () {
      final demos = BtxDemoCatalog.buildAllDemos();
      final pg = BtxDemoCatalog.pseudocodePlaygroundCases();
      expect(demos.length, equals(61));
      expect(pg.length, equals(14));
    });

    testWidgets('BtxQuizDemoLabScreen renders Demos, Playground (14) & Matrix tabs', (tester) async {
      final appearance = AppearanceService();
      await appearance.initialize();
      await LearnService.instance.ensureInitialized();

      await tester.pumpWidget(
        const MaterialApp(
          home: BtxQuizDemoLabScreen(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('BTX Quiz Demo Lab'), findsOneWidget);
      expect(find.text('Demos (61)'), findsOneWidget);
      expect(find.text('Playground (14)'), findsOneWidget);

      await tester.tap(find.text('Playground (14)'));
      await tester.pumpAndSettle();
      expect(find.text('Pseudocode Editor'), findsOneWidget);
      expect(find.text('Test 1: Input & Output'), findsOneWidget);

      await tester.tap(find.text('Matrix'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Live Capability Matrix'), findsOneWidget);
    });
  });
}

