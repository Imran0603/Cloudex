import 'package:cloudex/models/matching_interaction_controller.dart';
import 'package:cloudex/models/quiz_evaluation_engine.dart';
import 'package:cloudex/models/quiz_learning_model.dart';
import 'package:cloudex/models/scientific_calculator_engine.dart';
import 'package:cloudex/services/typography_service.dart';
import 'package:cloudex/theme/learn_design_system.dart';
import 'package:cloudex/widgets/bilingual_text_renderer.dart';
import 'package:cloudex/widgets/math_expression_renderer.dart';
import 'package:cloudex/widgets/question_content_renderer.dart';
import 'package:cloudex/widgets/quiz_renderers/matching_ordering_renderers.dart';
import 'package:cloudex/widgets/quiz_renderers/quiz_renderer_base.dart';
import 'package:cloudex/widgets/scientific_calculator_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('BTX v1.3.0 Typography & FontRegistry', () {
    test('provides all 5 font categories with non-empty fallbacks & licenses', () {
      expect(FontRegistry.all.length, 5);
      for (final f in FontRegistry.all) {
        expect(f.fontFamily, isNotEmpty);
        expect(f.fallbackFamilies, isNotEmpty);
        expect(f.licenseInfo, isNotEmpty);
      }
      final light = LearnColors.fromBrightness(false);
      final dark = LearnColors.fromBrightness(true);
      expect(
        TypographyService.styleFor(TypographyRole.questionTitle, light)
            .fontWeight,
        FontWeight.w600,
      );
      expect(
        TypographyService.styleFor(TypographyRole.translation, dark).fontStyle,
        FontStyle.italic,
      );
      expect(
        TypographyService.styleFor(TypographyRole.code, dark)
            .fontFamilyFallback,
        contains('monospace'),
      );
    });
  });

  group('BTX v1.3.0 Content Hierarchy & Bilingual Display', () {
    testWidgets('separates title, instruction, question statement & bilingual translation',
        (tester) async {
      final colors = LearnColors.fromBrightness(false);
      const q = QuizQuestion(
        id: 'q_hier_1',
        type: QuizQuestionType.fillInBlank,
        canonicalTypeId: 'fill_in_the_blank',
        displayTitle: 'Complete the Statement',
        displayTitleLocalized: {
          'en': 'Complete the Statement',
          'ms': 'Lengkapkan Pernyataan',
        },
        instructions: 'Choose the correct term or enter your answer.',
        instructionsLocalized: {
          'en': 'Choose the correct term or enter your answer.',
          'ms': 'Pilih istilah yang tepat atau masukkan jawapan anda.',
        },
        question:
            'The ratio of yield stress to allowable working stress is called the Factor of ______.',
        questionLocalized: {
          'en':
              'The ratio of yield stress to allowable working stress is called the Factor of ______.',
          'ms':
              'Nisbah tegasan alah kepada tegasan kerja yang dibenarkan dikenali sebagai Faktor ______.',
        },
        explanation: 'Factor of Safety = Yield Stress / Working Stress.',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(size: Size(340, 700)),
            child: Scaffold(
              body: SingleChildScrollView(
                child: QuestionContentRenderer(
                  question: q,
                  langMode: 'bilingual',
                  colors: colors,
                  answerWorkspace: const Text('Answer Box'),
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.text('Complete the Statement'), findsOneWidget);
      expect(find.text('Lengkapkan Pernyataan'), findsOneWidget);
      expect(
          find.text('Choose the correct term or enter your answer.'),
          findsOneWidget);
      expect(
        find.textContaining('The ratio of yield stress'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Nisbah tegasan alah'),
        findsOneWidget,
      );

      // Verify secondary translation is italic and smaller than primary
      final primaryText = tester.widget<Text>(
          find.textContaining('The ratio of yield stress'));
      final secondaryText =
          tester.widget<Text>(find.textContaining('Nisbah tegasan alah'));
      expect(secondaryText.style?.fontStyle, FontStyle.italic);
      expect(
        (secondaryText.style?.fontSize ?? 16) <
            (primaryText.style?.fontSize ?? 16),
        isTrue,
      );
    });

    test('BilingualTextRenderer respects en, ms, and priority order', () {
      const en = 'English Text';
      const ms = 'Teks Melayu';
      final colors = LearnColors.fromBrightness(true);

      final enOnly = BilingualTextRenderer(
        enText: en,
        msText: ms,
        langMode: 'en',
        colors: colors,
      ).resolvePair();
      expect(enOnly.primary, en);
      expect(enOnly.secondary, isNull);

      final msOnly = BilingualTextRenderer(
        enText: en,
        msText: ms,
        langMode: 'ms',
        colors: colors,
      ).resolvePair();
      expect(msOnly.primary, ms);
      expect(msOnly.secondary, isNull);

      final msFirst = BilingualTextRenderer(
        enText: en,
        msText: ms,
        langMode: 'bilingual',
        priority: BilingualPriority.malayFirst,
        colors: colors,
      ).resolvePair();
      expect(msFirst.primary, ms);
      expect(msFirst.secondary, en);
    });
  });

  group('BTX v1.3.0 Scientific Calculator Engine & Workspace', () {
    test('evaluates Basic, Scientific, Engineering, Statistics, Matrix & Complex', () {
      expect(
        ScientificCalculatorEngine.evaluate('24 / 8').numericValue,
        closeTo(3.0, 1e-6),
      );
      expect(
        ScientificCalculatorEngine.evaluate('sin(30)', useDegrees: true)
            .numericValue,
        closeTo(0.5, 1e-6),
      );
      expect(
        ScientificCalculatorEngine.evaluate('3 × 10^8').numericValue,
        closeTo(3e8, 1e-2),
      );
      expect(
        ScientificCalculatorEngine.evaluate('sqrt(144)').numericValue,
        closeTo(12.0, 1e-6),
      );
      expect(
        ScientificCalculatorEngine.evaluate('(12 + 8) / 4').numericValue,
        closeTo(5.0, 1e-6),
      );
      expect(
        ScientificCalculatorEngine.evaluate('5!').numericValue,
        closeTo(120.0, 1e-6),
      );

      // Engineering
      expect(
        ScientificCalculatorEngine.evaluate('3k + 500',
                mode: CalculatorMode.engineering)
            .numericValue,
        closeTo(3500.0, 1e-6),
      );
      expect(
        ScientificCalculatorEngine.evaluate('Z(3, 4)',
                mode: CalculatorMode.engineering)
            .numericValue,
        closeTo(5.0, 1e-6),
      );
      expect(
        ScientificCalculatorEngine.evaluate('convert(2.5, km, m)',
                mode: CalculatorMode.engineering)
            .numericValue,
        closeTo(2500.0, 1e-6),
      );

      // Statistics
      expect(
        ScientificCalculatorEngine.evaluate('mean(10, 20, 30)',
                mode: CalculatorMode.statistics)
            .numericValue,
        closeTo(20.0, 1e-6),
      );

      // Matrix 2x2
      expect(
        ScientificCalculatorEngine.evaluate('det([[1,2],[3,4]])',
                mode: CalculatorMode.matrix)
            .numericValue,
        closeTo(-2.0, 1e-6),
      );

      // Complex
      final cRes = ScientificCalculatorEngine.evaluate('(3+4i) + (1-2i)',
          mode: CalculatorMode.complex);
      expect(cRes.isValid, isTrue);
      expect(cRes.displayResult, '4 + 2i');

      // Invalid
      expect(
        ScientificCalculatorEngine.evaluate('(((',
                mode: CalculatorMode.scientific)
            .isValid,
        isFalse,
      );
    });

    testWidgets('CalculatorWorkspace switches modes and transfers result',
        (tester) async {
      String? inserted;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CalculatorWorkspace(
              colors: LearnColors.fromBrightness(true),
              onInsertResult: (val) => inserted = val,
            ),
          ),
        ),
      );

      expect(find.text('Engineering'), findsOneWidget);
      expect(find.text('Statistics'), findsOneWidget);
      expect(find.text('Matrix'), findsOneWidget);
      expect(find.text('Complex'), findsOneWidget);

      await tester.tap(find.text('2'));
      await tester.tap(find.text('4'));
      await tester.tap(find.text('÷'));
      await tester.tap(find.text('8'));
      await tester.tap(find.text('='));
      await tester.pump();

      expect(find.text('= 3'), findsOneWidget);
      await tester.tap(find.text('Insert Result'));
      await tester.pump();
      expect(inserted, '3');
    });
  });

  group('BTX v1.3.0 MathExpressionRenderer', () {
    testWidgets('renders fractions, roots, integrals, matrices and Greek symbols cleanly',
        (tester) async {
      final colors = LearnColors.fromBrightness(false);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                MathExpressionRenderer(
                  expression: r'\frac{\sin 60^\circ + \cos 30^\circ}{\sqrt{3}}',
                  colors: colors,
                  displayMode: true,
                ),
                MathExpressionRenderer(
                  expression: r'\int_{0}^{1} x^{2} dx + \sum_{i=1}^{n} \alpha_i',
                  colors: colors,
                  displayMode: true,
                ),
                MathExpressionRenderer(
                  expression: r'\begin{bmatrix} 1 & 2 \\ 3 & 4 \end{bmatrix}',
                  colors: colors,
                  displayMode: true,
                ),
              ],
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('BTX v1.3.0 Matching Tap + Drag Controller & Renderer', () {
    test('MatchingInteractionController assigns, replaces, removes & resets pairs', () {
      const q = QuizQuestion(
        id: 'q_match_ctrl',
        type: QuizQuestionType.matching,
        canonicalTypeId: 'matching',
        question: 'Match quantities',
        matchingPairs: {'Voltage': 'Volt', 'Current': 'Ampere'},
        explanation: 'V -> Volt, I -> Ampere',
      );
      final ctrl = MatchingInteractionController.fromQuestion(q);
      expect(ctrl.tapEnabled, isTrue);
      expect(ctrl.dragEnabled, isTrue);

      var pairs = ctrl.assignPair({}, 'Voltage', 'Volt');
      expect(pairs['Voltage'], 'Volt');

      // Replace pair
      pairs = ctrl.assignPair(pairs, 'Voltage', 'Ampere');
      expect(pairs['Voltage'], 'Ampere');

      // Remove pair
      pairs = ctrl.removePair(pairs, 'Voltage');
      expect(pairs, isEmpty);
    });

    testWidgets('Matching renderer supports tap-to-pair, replacement & reset',
        (tester) async {
      Map<String, dynamic> response = {};
      const q = QuizQuestion(
        id: 'q_match_ui',
        type: QuizQuestionType.matching,
        canonicalTypeId: 'matching',
        question: 'Match SI units',
        matchingPairs: {'Voltage': 'Volt', 'Current': 'Ampere'},
        explanation: 'Standard SI units',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => MatchingOrderingRenderer(
                props: QuizRendererProps(
                  question: q,
                  lang: 'en',
                  colors: LearnColors.fromBrightness(false),
                  phase: QuizInteractionPhase.editing,
                  response: response,
                  onResponseChanged: (next) => setState(() => response = next),
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.text('0/2'), findsOneWidget);
      await tester.tap(find.text('Voltage'));
      await tester.pump();
      await tester.tap(find.text('Volt'));
      await tester.pump();
      expect((response['pairs'] as Map)['Voltage'], 'Volt');
      expect(find.text('1/2'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.refresh_rounded));
      await tester.pump();
      expect((response['pairs'] as Map), isEmpty);
    });
  });
}
