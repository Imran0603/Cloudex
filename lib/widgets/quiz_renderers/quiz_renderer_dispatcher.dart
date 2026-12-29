import 'package:flutter/material.dart';
import '../../models/btx_capability_registry.dart';
import 'audio_video_renderers.dart';
import 'completion_renderers.dart';
import 'matching_ordering_renderers.dart';
import 'math_engineering_renderers.dart';
import 'open_ended_renderers.dart';
import 'programming_renderers.dart';
import 'quiz_renderer_base.dart';
import 'selection_renderers.dart';
import 'visual_renderers.dart';

/// Central single-seam dispatcher routing every canonical CloudeX Learn
/// question type by delegating directly to [BtxCapabilityRegistry.lookup].
class QuizRendererDispatcher extends StatelessWidget {
  final QuizRendererProps props;

  const QuizRendererDispatcher({super.key, required this.props});

  /// Canonical list of all registered question type IDs (sourced from registry).
  static List<String> get all61TypeIds => [
        for (final cap in BtxCapabilityRegistry.allCapabilities) cap.typeId,
      ];

  @override
  Widget build(BuildContext context) {
    final typeId = props.question.effectiveCanonicalTypeId;
    final category = BtxCapabilityRegistry.lookup(typeId)?.category;
    switch (category) {
      case BtxQuestionCategory.selection:
        return SelectionQuestionRenderer(props: props);
      case BtxQuestionCategory.matchingAndOrdering:
        return MatchingOrderingRenderer(props: props);
      case BtxQuestionCategory.completion:
        return CompletionQuestionRenderer(props: props);
      case BtxQuestionCategory.visual:
        return VisualQuestionRenderer(props: props);
      case BtxQuestionCategory.mathAndEngineering:
        return MathEngineeringRenderer(props: props);
      case BtxQuestionCategory.programming:
        return ProgrammingQuestionRenderer(props: props);
      case BtxQuestionCategory.audioAndVideo:
        return AudioVideoQuestionRenderer(props: props);
      case BtxQuestionCategory.openEnded:
        return OpenEndedQuestionRenderer(props: props);
      case null:
        return SelectionQuestionRenderer(props: props);
    }
  }
}
