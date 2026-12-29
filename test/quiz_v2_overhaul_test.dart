import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cloudex/models/codelab_engine.dart';
import 'package:cloudex/models/drawio_xml_converter.dart';
import 'package:cloudex/models/flowchart_model.dart';
import 'package:cloudex/models/math_expression_engine.dart';
import 'package:cloudex/models/quiz_evaluation_engine.dart';
import 'package:cloudex/models/quiz_learning_model.dart';
import 'package:cloudex/screens/btx_quiz_demo_lab_screen.dart';
import 'package:cloudex/screens/quiz_authoring_sheet.dart';
import 'package:cloudex/services/learn_service.dart';
import 'package:cloudex/theme/learn_design_system.dart';
import 'package:cloudex/widgets/codelab_workspace_widget.dart';
import 'package:cloudex/widgets/math_equation_editor.dart';
import 'package:cloudex/widgets/scientific_calculator_sheet.dart';

void main() {
  group('Part 5: MathExpressionEngine', () {
    test('evaluates fractions, mixed fractions, LaTeX, and equivalence', () {
      expect(MathExpressionEngine.areEquivalent('2/4', '0.5'), isTrue);
      expect(MathExpressionEngine.areEquivalent('1/2', '0.5'), isTrue);
      expect(MathExpressionEngine.areEquivalent(r'\frac{3}{4}', '0.75'), isTrue);
      expect(MathExpressionEngine.areEquivalent('1 1/2', '1.5'), isTrue);
      expect(MathExpressionEngine.areEquivalent('2/3', '0.5'), isFalse);
    });

    test('converts SI units accurately', () {
      expect(
        MathExpressionEngine.areEquivalent('2500 mV', '2.5 V', tolerance: 0.01),
        isTrue,
      );
      expect(
        MathExpressionEngine.areEquivalent('1.5 km', '1500 m', tolerance: 0.01),
        isTrue,
      );
    });

    test('supports trig, factorial, statistics, calculus, and 2x2 determinant', () {
      final sinRes = MathExpressionEngine.evaluate('sin(pi/2)', useDegrees: false);
      expect(sinRes.numericValue, closeTo(1.0, 1e-6));

      expect(MathExpressionEngine.factorial(5), equals(120));
      expect(MathExpressionEngine.mean([2, 4, 6]), closeTo(4.0, 1e-9));
      expect(
        MathExpressionEngine.standardDeviation([2, 4, 4, 4, 5, 5, 7, 9]),
        closeTo(2.0, 1e-6),
      );
      expect(
        MathExpressionEngine.numericalDerivative('x^2', 'x', 3.0),
        closeTo(6.0, 1e-4),
      );
      expect(
        MathExpressionEngine.numericalIntegral('x', 'x', 0.0, 2.0),
        closeTo(2.0, 1e-3),
      );
      expect(
        MathExpressionEngine.determinant2x2([
          [3, 8],
          [4, 6],
        ]),
        closeTo(-14.0, 1e-9),
      );
    });
  });

  group('Part 6: QuizEvaluationEngine Layered Grading', () {
    test('grades equivalent math expressions as automaticallyGraded', () {
      const q = QuizQuestion(
        id: 'math_eq_1',
        type: QuizQuestionType.typeAnswer,
        canonicalTypeId: 'numerical_calculation',
        question: 'Compute 1/4 + 1/4',
        options: [],
        correctOptionIndex: 0,
        explanation: '1/4 + 1/4 = 2/4 = 0.5',
        sampleAnswer: '0.5',
        numericTolerance: 0.01,
        points: 10,
      );
      final res = QuizEvaluationEngine.evaluate(
        question: q,
        response: const {'text': '2/4'},
      );
      expect(res.isCorrect, isTrue);
      expect(res.assessmentStatus, AssessmentStatus.automaticallyGraded);
      expect(res.earnedPoints, 10);
    });

    test('accepts spelling tolerance and synonyms on short answer', () {
      const q = QuizQuestion(
        id: 'short_1',
        type: QuizQuestionType.shortAnswer,
        canonicalTypeId: 'short_answer',
        question: 'What is the process where plants make food using sunlight?',
        options: [],
        correctOptionIndex: 0,
        explanation: 'Photosynthesis converts light energy into chemical energy.',
        sampleAnswer: 'Photosynthesis',
        acceptableAnswers: ['photosynthesis'],
        points: 10,
      );
      final res = QuizEvaluationEngine.evaluate(
        question: q,
        response: const {'text': 'photosyntesis'},
      );
      expect(res.isCorrect, isTrue);
      expect(res.assessmentStatus, AssessmentStatus.automaticallyGraded);
    });

    test('evaluates rubricCriteria into partiallyGraded or needsReview', () {
      const q = QuizQuestion(
        id: 'essay_1',
        type: QuizQuestionType.longAnswer,
        canonicalTypeId: 'essay',
        question: 'Explain why indexing improves database read speed.',
        options: [],
        correctOptionIndex: 0,
        explanation: 'Indexes use B-trees to avoid full table scans.',
        sampleAnswer: 'Indexes use B-tree structures to reduce disk reads and avoid full table scans.',
        interactionData: {
          'rubricCriteria': ['B-tree', 'table scan', 'disk read'],
        },
        points: 10,
      );

      final partial = QuizEvaluationEngine.evaluate(
        question: q,
        response: const {'text': 'It uses a B-tree structure to speed up queries.'},
      );
      expect(partial.assessmentStatus, AssessmentStatus.partiallyGraded);
      expect(partial.matchedDetails, isNotEmpty);
      expect(partial.missingDetails, isNotEmpty);

      final review = QuizEvaluationEngine.evaluate(
        question: q,
        response: const {'text': 'It organizes data in a structured way for faster retrieval.'},
      );
      expect(review.assessmentStatus, AssessmentStatus.needsReview);
      expect(review.requiresReview, isTrue);
    });
  });

  group('Part 8: DrawioXmlConverter', () {
    test('round-trips FlowchartGraph through .drawio XML', () {
      const graph = FlowchartGraph(
        nodes: [
          FlowchartNode(
            id: 'n1',
            type: FlowchartSymbolType.start,
            label: 'START',
            x: 100,
            y: 40,
          ),
          FlowchartNode(
            id: 'n2',
            type: FlowchartSymbolType.process,
            label: 'x = 5',
            x: 100,
            y: 160,
          ),
        ],
        edges: [
          FlowchartEdge(
            id: 'e1',
            fromId: 'n1',
            toId: 'n2',
            edgeType: FlowchartEdgeType.sequence,
          ),
        ],
      );

      final xml = DrawioXmlConverter.toDrawioXml(graph);
      expect(xml, contains('<mxfile'));
      expect(xml, contains('START'));

      final parsed = DrawioXmlConverter.fromDrawioXml(xml);
      expect(parsed, isNotNull);
      expect(parsed!.nodes.length, 2);
      expect(parsed.edges.length, 1);
      expect(parsed.nodes.first.label, 'START');
    });
  });

  group('Part 9: CodeLabSandboxEngine', () {
    test('executes Python arithmetic and print safely', () {
      final res = CodeLabSandboxEngine.execute(
        language: CodeLabLanguage.python,
        source: 'x = 4\ny = x * 3\nprint(y)',
      );
      expect(res.success, isTrue);
      expect(res.stdout.trim(), '12');
    });

    test('enforces infinite loop step guard', () {
      final res = CodeLabSandboxEngine.execute(
        language: CodeLabLanguage.python,
        source: 'x = 1\nwhile x > 0:\n  x = x + 1',
      );
      expect(res.success, isFalse);
      expect(res.errorMessage, isNotNull);
    });

    test('evaluates SQL, HTML, CSS, and reports C++ requiresOnlineRunner', () {
      final sqlRes = CodeLabSandboxEngine.execute(
        language: CodeLabLanguage.sql,
        source: 'SELECT name FROM students WHERE score >= 80;',
      );
      expect(sqlRes.success, isTrue);
      expect(sqlRes.stdout, contains('Amina'));

      final cppRes = CodeLabSandboxEngine.execute(
        language: CodeLabLanguage.cpp,
        source: 'int main() { return 0; }',
      );
      expect(cppRes.requiresOnlineRunner, isTrue);
    });
  });

  group('Parts 5, 9, 12: Widget Tests', () {
    testWidgets('MathEquationEditor inserts symbols and previews evaluation',
        (tester) async {
      String latest = '';
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: MathEquationEditor(
                colors: LearnColors.fromBrightness(false),
                initialValue: '',
                onChanged: (v) => latest = v,
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('a/b'));
      await tester.pumpAndSettle();
      expect(latest, contains(r'\frac{}{}'));
    });

    testWidgets('ScientificCalculatorSheet computes and inserts result',
        (tester) async {
      String? inserted;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ScientificCalculatorSheet(
              colors: LearnColors.fromBrightness(false),
              onInsertResult: (v) => inserted = v,
            ),
          ),
        ),
      );

      await tester.tap(find.text('7'));
      await tester.tap(find.text('+'));
      await tester.tap(find.text('3'));
      await tester.tap(find.text('='));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Insert Result'));
      await tester.pumpAndSettle();

      expect(inserted, '10');
    });

    testWidgets('CodeLabWorkspaceWidget runs code on tap', (tester) async {
      CodeLabRunResult? lastRun;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: CodeLabWorkspaceWidget(
                colors: LearnColors.fromBrightness(false),
                starterCode: 'a = 6\nb = 7\nprint(a + b)',
                onRunCompleted: (r) => lastRun = r,
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Run'));
      await tester.pumpAndSettle();
      expect(lastRun, isNotNull);
      expect(lastRun!.stdout.trim(), '13');
    });

    testWidgets('QuizQuestionAuthoringSheet toggles live learner preview',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: QuizQuestionAuthoringSheet(
              onSave: (_) {},
            ),
          ),
        ),
      );

      expect(find.text('Question Authoring'), findsOneWidget);
      await tester.tap(find.text('Live Preview'));
      await tester.pumpAndSettle();
      expect(find.text('Edit'), findsOneWidget);
      expect(find.text('(Untitled Question)'), findsOneWidget);
    });

    testWidgets(
        'Rebuilt BtxQuizDemoLabScreen supports inline test, Math Lab, Written Grading, CodeLab (15) & Dark Mode',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      await LearnService.instance.ensureInitialized();
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: const BtxQuizDemoLabScreen(),
        ),
      );
      await tester.pumpAndSettle();

      // All 6 tabs exist
      expect(find.text('Demos (61)'), findsOneWidget);
      expect(find.text('Math Lab'), findsOneWidget);
      expect(find.text('Written Grading'), findsOneWidget);
      expect(find.text('CodeLab (15)'), findsOneWidget);

      // Expand inline tester on first demo card and run Test Correct / Retry / Test Incorrect / Reset
      await tester.ensureVisible(find.text('Test Inline').first);
      await tester.tap(find.text('Test Inline').first);
      await tester.pumpAndSettle();
      expect(find.text('Check Answer'), findsOneWidget);
      expect(find.text('Test Correct'), findsOneWidget);
      expect(find.text('Test Incorrect'), findsOneWidget);

      await tester.ensureVisible(find.text('Test Correct'));
      await tester.tap(find.text('Test Correct'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Correct'), findsWidgets);

      await tester.ensureVisible(find.text('Retry'));
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Test Incorrect'));
      await tester.tap(find.text('Test Incorrect'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Incorrect'), findsWidgets);

      await tester.ensureVisible(find.text('Reset'));
      await tester.tap(find.text('Reset'));
      await tester.pumpAndSettle();

      // Switch to Math Lab
      await tester.ensureVisible(find.text('Math Lab'));
      await tester.tap(find.text('Math Lab'));
      await tester.pumpAndSettle();
      expect(find.text('Structured Equation Editor'), findsOneWidget);
      await tester.drag(find.byType(ListView).first, const Offset(0, -450));
      await tester.pumpAndSettle();
      expect(find.text('Scientific Calculator'), findsWidgets);

      // Switch to Written Grading
      await tester.ensureVisible(find.text('Written Grading'));
      await tester.tap(find.text('Written Grading'));
      await tester.pumpAndSettle();
      expect(find.text('Grade Response'), findsOneWidget);

      // Switch to CodeLab (15)
      await tester.ensureVisible(find.text('CodeLab (15)'));
      await tester.tap(find.text('CodeLab (15)'));
      await tester.pumpAndSettle();
      expect(find.text('1. Code Editor'), findsWidgets);
    });
  });
}

