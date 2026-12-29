import 'package:cloudex/models/btx_capability_registry.dart';
import 'package:cloudex/models/btx_demo_catalog.dart';
import 'package:cloudex/models/quiz_evaluation_engine.dart';
import 'package:cloudex/models/quiz_learning_model.dart';
import 'package:cloudex/theme/learn_design_system.dart';
import 'package:cloudex/widgets/quiz_renderers/quiz_renderer_base.dart';
import 'package:cloudex/widgets/quiz_renderers/quiz_renderer_dispatcher.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Phase 2 Design System Tokens', () {
    test('Light & Dark palettes match specification hex values', () {
      final light = LearnColors.fromBrightness(false);
      expect(light.background, const Color(0xFFF5F7FC));
      expect(light.surface, const Color(0xFFFFFFFF));
      expect(light.surfaceSecondary, const Color(0xFFEDF2FA));
      expect(light.textPrimary, const Color(0xFF182235));
      expect(light.accent, const Color(0xFF3478F6));
      expect(light.success, const Color(0xFF159B65));
      expect(light.warning, const Color(0xFFE8A52A));
      expect(light.danger, const Color(0xFFDE4854));
      expect(light.specialPurple, const Color(0xFF8058D6));

      final dark = LearnColors.fromBrightness(true);
      expect(dark.background, const Color(0xFF080B12));
      expect(dark.surface, const Color(0xFF141923));
      expect(dark.surfaceSecondary, const Color(0xFF1C2533));
      expect(dark.textPrimary, const Color(0xFFF5F7FC));
      expect(dark.accent, const Color(0xFF69A0FF));
      expect(dark.success, const Color(0xFF46D69A));
      expect(dark.warning, const Color(0xFFFFD166));
      expect(dark.danger, const Color(0xFFFF727A));
      expect(dark.specialPurple, const Color(0xFFB28BFF));
    });
  });

  group('All 61 Question Types Registry & Demo Coverage', () {
    test('Dispatcher covers all 61 canonical types 1-to-1', () {
      expect(QuizRendererDispatcher.all61TypeIds.length, 61);
      final registryIds =
          BtxCapabilityRegistry.allCapabilities.map((c) => c.typeId).toSet();
      expect(registryIds.length, 61);
      expect(
        QuizRendererDispatcher.all61TypeIds.toSet(),
        equals(registryIds),
      );
    });

    test('All 60 supported demos are runnable and speech_pronunciation is deferred', () {
      final demos = BtxDemoCatalog.buildAllDemos();
      expect(demos.length, 61);
      for (final d in demos) {
        if (d.capability.typeId == 'speech_pronunciation') {
          expect(d.isRunnable, isFalse,
              reason: 'speech_pronunciation must be planned/deferred');
        } else {
          expect(d.isRunnable, isTrue, reason: '${d.capability.typeId} runnable');
        }
        expect(d.question?.effectiveCanonicalTypeId, d.capability.typeId);
      }
    });

    testWidgets('All 61 renderers build in Light & Dark Mode without errors',
        (tester) async {
      final demos = BtxDemoCatalog.buildAllDemos();
      for (final isDark in [false, true]) {
        final colors = LearnColors.fromBrightness(isDark);
        for (final demo in demos) {
          final q = demo.question!;
          await tester.pumpWidget(
            MaterialApp(
              theme: isDark ? ThemeData.dark() : ThemeData.light(),
              home: Scaffold(
                body: SingleChildScrollView(
                  child: QuizRendererDispatcher(
                    props: QuizRendererProps(
                      question: q,
                      lang: 'bilingual',
                      colors: colors,
                      phase: QuizInteractionPhase.initial,
                      response: const {},
                      onResponseChanged: (_) {},
                    ),
                  ),
                ),
              ),
            ),
          );
          expect(
            find.byType(QuizRendererDispatcher),
            findsOneWidget,
            reason:
                'Failed rendering ${q.effectiveCanonicalTypeId} (isDark=$isDark)',
          );
        }
      }
    });
  });

  group('QuizEvaluationEngine Strategies', () {
    test('unit_conversion awards partial credit for numeric match + wrong unit',
        () {
      const q = QuizQuestion(
        id: 'uc1',
        question: 'Convert 2500 mV to V',
        type: QuizQuestionType.mathResponse,
        canonicalTypeId: 'unit_conversion',
        acceptableAnswers: ['2.5'],
        unit: 'V',
        explanation: '2500 / 1000 = 2.5 V',
      );
      final full = QuizEvaluationEngine.evaluate(
        question: q,
        response: {'text': '2.5', 'unit': 'V'},
      );
      expect(full.isCorrect, isTrue);
      expect(full.scoreRatio, 1.0);

      final partial = QuizEvaluationEngine.evaluate(
        question: q,
        response: {'text': '2.5', 'unit': 'mV'},
      );
      expect(partial.isCorrect, isFalse);
      expect(partial.isPartiallyCorrect, isTrue);
      expect(partial.scoreRatio, 0.5);
    });

    test('simulation_based grades computed simulationOutputs accurately', () {
      const q = QuizQuestion(
        id: 'sim1',
        question: 'Set V and R so I = 2.0 A',
        canonicalTypeId: 'simulation_based',
        explanation: 'I = V / R',
        interactionData: {
          'targetOutputs': {'current': 2.0},
        },
      );
      final ok = QuizEvaluationEngine.evaluate(
        question: q,
        response: {
          'simulationOutputs': {'current': 2.0, 'power': 12.0},
        },
      );
      expect(ok.isCorrect, isTrue);
    });

    test('equation_balancing grades stoichiometric coefficients', () {
      const q = QuizQuestion(
        id: 'eb1',
        question: 'Balance H2 + O2 -> H2O',
        canonicalTypeId: 'equation_balancing',
        explanation: '2 H2 + 1 O2 -> 2 H2O',
        interactionData: {
          'expectedCoefficients': [2, 1, 2],
        },
      );
      final ok = QuizEvaluationEngine.evaluate(
        question: q,
        response: {
          'coefficients': [2, 1, 2],
        },
      );
      expect(ok.isCorrect, isTrue);
    });

    test('confidence_check never penalizes score', () {
      const q = QuizQuestion(
        id: 'cc1',
        question: 'How confident are you?',
        canonicalTypeId: 'confidence_check',
        explanation: 'Self-check',
      );
      final res = QuizEvaluationEngine.evaluate(
        question: q,
        response: {'confidenceLevel': 2},
      );
      expect(res.countsTowardScore, isFalse);
      expect(res.isCorrect, isTrue);
    });

    test('QuizQuestion JSON round-trip preserves canonicalTypeId & payload', () {
      const q = QuizQuestion(
        id: 'rt1',
        question: 'Assertion vs Reason',
        canonicalTypeId: 'assertion_reason',
        interactionData: {'assertion': 'A', 'reason': 'R'},
        explanation: 'Exp',
      );
      final restored = QuizQuestion.fromJson(q.toJson());
      expect(restored.canonicalTypeId, 'assertion_reason');
      expect(restored.interactionData?['assertion'], 'A');
      expect(restored.effectiveCanonicalTypeId, 'assertion_reason');
    });
  });
}

