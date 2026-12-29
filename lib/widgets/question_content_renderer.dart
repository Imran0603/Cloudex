import 'package:flutter/material.dart';
import '../models/btx_capability_registry.dart';
import '../models/quiz_learning_model.dart';
import '../services/typography_service.dart';
import '../theme/learn_design_system.dart';
import 'bilingual_text_renderer.dart';
import 'formatted_study_text.dart';
import 'math_expression_renderer.dart';
import 'tactile_quiz_kit.dart';

/// Resolves the 7-part structured content hierarchy for any [QuizQuestion]
/// without ever merging the activity title, instruction, and question statement.
class QuestionLayoutController {
  QuestionLayoutController._();

  static ({String en, String ms}) resolveTitle(QuizQuestion q) {
    final enTitle = (q.displayTitleLocalized?['en'] ?? q.displayTitle ?? '').trim();
    final msTitle = (q.displayTitleLocalized?['ms'] ?? '').trim();
    ({String en, String ms}) base;
    if (enTitle.isNotEmpty || msTitle.isNotEmpty) {
      base = (en: enTitle, ms: msTitle);
    } else {
      final cap = BtxCapabilityRegistry.lookup(q.effectiveCanonicalTypeId);
      if (cap != null) {
        base = (en: cap.titleEn, ms: cap.titleMs);
      } else {
        base = (en: q.typeLabel, ms: q.typeLabel);
      }
    }
    if (q.isSpacedReviewQuestion) {
      final hasEnReview = base.en.toLowerCase().contains('review');
      final hasMsReview = base.ms.toLowerCase().contains('ulang kaji');
      return (
        en: hasEnReview
            ? base.en
            : 'Previous Subtopic Review · ${base.en}',
        ms: hasMsReview
            ? base.ms
            : 'Ulang Kaji Subtopik Lepas · ${base.ms.isNotEmpty ? base.ms : base.en}',
      );
    }
    return base;
  }

  static ({String en, String ms}) resolveInstruction(QuizQuestion q) {
    final enInst = (q.instructionsLocalized?['en'] ?? q.instructions ?? '').trim();
    final msInst = (q.instructionsLocalized?['ms'] ?? '').trim();
    if (enInst.isNotEmpty || msInst.isNotEmpty) {
      return (en: enInst, ms: msInst);
    }

    switch (q.effectiveCanonicalTypeId) {
      case 'fill_in_the_blank':
      case 'sentence_completion':
      case 'cloze_passage':
        return (
          en: 'Choose the correct term or enter your answer.',
          ms: 'Pilih istilah yang tepat atau masukkan jawapan anda.',
        );
      case 'numerical':
      case 'show_your_working':
      case 'unit_conversion':
      case 'problem_solving':
        return (
          en: 'Calculate the answer and enter the final value.',
          ms: 'Kira jawapan dan masukkan nilai akhir.',
        );
      case 'matching':
      case 'drag_to_match':
        return (
          en: 'Match each item on the left with its corresponding pair on the right.',
          ms: 'Padankan setiap item di sebelah kiri dengan pasangannya di sebelah kanan.',
        );
      case 'multiple_select':
        return (
          en: 'Select all options that apply.',
          ms: 'Pilih semua pilihan yang berkenaan.',
        );
      case 'true_false':
        return (
          en: 'Determine whether the statement is True or False.',
          ms: 'Tentukan sama ada pernyataan ini Benar atau Palsu.',
        );
      case 'short_answer':
      case 'long_answer':
      case 'explain_why':
        return (
          en: 'Write a clear, accurate response in your own words.',
          ms: 'Tulis jawapan yang jelas dan tepat dengan perkataan anda sendiri.',
        );
      default:
        return (
          en: 'Read the question carefully and complete the answer workspace below.',
          ms: 'Baca soalan dengan teliti dan lengkapkan ruang jawapan di bawah.',
        );
    }
  }

  /// Extracts a clean question statement without duplicating a merged title prefix.
  static ({String en, String ms}) resolveQuestionStatement(QuizQuestion q) {
    final enRaw = (q.questionLocalized?['en'] ?? q.question).trim();
    final msRaw = (q.questionLocalized?['ms'] ?? '').trim();
    final title = resolveTitle(q);

    String stripLeadingTitle(String text, String t) {
      if (t.isEmpty) return text;
      final prefixColon = '$t:';
      if (text.toLowerCase().startsWith(prefixColon.toLowerCase()) &&
          text.length > prefixColon.length + 2) {
        return text.substring(prefixColon.length).trim();
      }
      return text;
    }

    return (
      en: stripLeadingTitle(enRaw, title.en),
      ms: stripLeadingTitle(msRaw, title.ms),
    );
  }
}

/// Renders the structured BTX v1.3.0 Question Content Hierarchy:
/// 1. Question/Activity Title
/// 2. Short Instruction
/// 3. Question Statement (+ dedicated MathExpressionRenderer when math syntax exists)
/// 4. Supporting Content (optional formula/passage)
/// 5. Answer Workspace
/// 6. Optional Hint
/// 7. Optional Check Answer action
class QuestionContentRenderer extends StatelessWidget {
  final QuizQuestion question;
  final String langMode; // 'en' | 'ms' | 'bilingual'
  final BilingualPriority bilingualPriority;
  final LearnColors colors;
  final Widget? supportingMedia;
  final Widget answerWorkspace;
  final Widget? hintSection;
  final Widget? checkAnswerAction;
  final bool showHintChip;
  final bool hideHeader;

  const QuestionContentRenderer({
    super.key,
    required this.question,
    required this.langMode,
    this.bilingualPriority = BilingualPriority.englishFirst,
    required this.colors,
    this.supportingMedia,
    required this.answerWorkspace,
    this.hintSection,
    this.checkAnswerAction,
    this.showHintChip = true,
    this.hideHeader = false,
  });

  /// Builds only the pinned question title + statement block so the quiz screen
  /// can keep the question fixed at the top while the answer workspace scrolls.
  static Widget buildPinnedQuestionHeader({
    required QuizQuestion question,
    required String langMode,
    required LearnColors colors,
  }) {
    final title = QuestionLayoutController.resolveTitle(question);
    final statement = QuestionLayoutController.resolveQuestionStatement(question);
    final typeLabel =
        langMode == 'ms' && title.ms.isNotEmpty ? title.ms : title.en;
    final stemText =
        langMode == 'ms' && statement.ms.isNotEmpty ? statement.ms : statement.en;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (typeLabel.isNotEmpty) ...[
          Text(
            typeLabel.toUpperCase(),
            style: TextStyle(
              color: colors.textMuted,
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.7,
            ),
          ),
          const SizedBox(height: 5),
        ],
        FormattedStudyText(
          text: stemText,
          colors: colors,
          baseStyle: TextStyle(
            color: colors.textPrimary,
            fontSize: 18.5,
            fontWeight: FontWeight.w800,
            height: 1.32,
            letterSpacing: -0.25,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final title = QuestionLayoutController.resolveTitle(question);
    final statement = QuestionLayoutController.resolveQuestionStatement(question);
    final suppEn =
        (question.supportingContentLocalized?['en'] ?? question.supportingContent ?? '')
            .trim();
    final suppMs = (question.supportingContentLocalized?['ms'] ?? '').trim();
    final answerLabelEn =
        (question.answerPromptLocalized?['en'] ?? question.answerPrompt ?? '').trim();
    final answerLabelMs = (question.answerPromptLocalized?['ms'] ?? '').trim();

    final typeLabel =
        langMode == 'ms' && title.ms.isNotEmpty ? title.ms : title.en;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!hideHeader) ...[
          if (typeLabel.isNotEmpty) ...[
            Text(
              typeLabel.toUpperCase(),
              style: TextStyle(
                color: colors.textMuted,
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.7,
              ),
            ),
            const SizedBox(height: 6),
          ],
          FormattedStudyText(
            text: langMode == 'ms' && statement.ms.isNotEmpty
                ? statement.ms
                : statement.en,
            colors: colors,
            baseStyle: TextStyle(
              color: colors.textPrimary,
              fontSize: 20,
              fontWeight: FontWeight.w800,
              height: 1.32,
              letterSpacing: -0.25,
            ),
          ),
        ],
        if (suppEn.isNotEmpty || suppMs.isNotEmpty) ...[
          if (!hideHeader) const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.only(left: 12, top: 2, bottom: 2),
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: colors.border, width: 2)),
            ),
            child: BilingualTextRenderer(
              enText: suppEn,
              msText: suppMs,
              langMode: langMode,
              priority: bilingualPriority,
              colors: colors,
              primaryRole: TypographyRole.instruction,
              gap: 3,
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (supportingMedia != null) ...[
          if (!hideHeader) const SizedBox(height: 14),
          supportingMedia!,
          const SizedBox(height: 12),
        ],
        if ((question.codeSnippet ?? '').trim().isNotEmpty &&
            !const {
              'find_bug',
              'code_tracing',
              'predict_output',
              'code_completion',
              'code_write_run',
              'flowchart_builder',
              'code_to_flowchart',
            }.contains(question.effectiveCanonicalTypeId)) ...[
          if (!hideHeader) const SizedBox(height: 12),
          TerminalCodeBlock(code: question.codeSnippet!.trim()),
          const SizedBox(height: 12),
        ],
        if (answerLabelEn.isNotEmpty || answerLabelMs.isNotEmpty) ...[
          if (!hideHeader) const SizedBox(height: 14),
          BilingualTextRenderer(
            enText: answerLabelEn,
            msText: answerLabelMs,
            langMode: langMode,
            priority: bilingualPriority,
            colors: colors,
            primaryRole: TypographyRole.instruction,
            gap: 2,
          ),
          const SizedBox(height: 10),
        ],
        if (!hideHeader) const SizedBox(height: 18),
        answerWorkspace,
        if (hintSection != null) ...[
          const SizedBox(height: 12),
          hintSection!,
        ],
        if (checkAnswerAction != null) ...[
          const SizedBox(height: 16),
          checkAnswerAction!,
        ],
      ],
    );
  }
}

