import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../theme/learn_design_system.dart';
import '../formatted_study_text.dart';
import 'quiz_renderer_base.dart';

/// Category H (52-61): Open-Ended, Reflective & Rubric Renderers.
/// Types: short_answer, long_answer, explain_why, compare_contrast,
/// case_study, problem_solving, reflection, confidence_check,
/// self_assessment, peer_assessment.
class OpenEndedQuestionRenderer extends StatelessWidget {
  final QuizRendererProps props;
  const OpenEndedQuestionRenderer({super.key, required this.props});

  @override
  Widget build(BuildContext context) {
    final typeId = props.question.effectiveCanonicalTypeId;
    switch (typeId) {
      case 'long_answer':
        return _LongAnswerRenderer(props: props);
      case 'explain_why':
        return _ExplainWhyRenderer(props: props);
      case 'compare_contrast':
        return _CompareContrastRenderer(props: props);
      case 'case_study':
        return _CaseStudyRenderer(props: props);
      case 'problem_solving':
        return _ProblemSolvingRenderer(props: props);
      case 'reflection':
        return _ReflectionRenderer(props: props);
      case 'confidence_check':
        return _ConfidenceCheckRenderer(props: props);
      case 'subtopic_confidence':
        return _SubtopicConfidenceRenderer(props: props);
      case 'weak_topic_check':
        return _WeakTopicCheckRenderer(props: props);
      case 'self_assessment':
        return _SelfAssessmentRenderer(props: props);
      case 'peer_assessment':
        return _PeerAssessmentRenderer(props: props);
      case 'short_answer':
      default:
        return _ShortAnswerRenderer(props: props);
    }
  }
}

/// Clean native-style text input surface used across Open-Ended renderers.
class _TactileTextCard extends StatelessWidget {
  final Key fieldKey;
  final LearnColors colors;
  final String? label;
  final String initialValue;
  final String hintText;
  final String? prefixText;
  final int minLines;
  final int maxLines;
  final bool enabled;
  final bool showWordCount;
  final String lang;
  final ValueChanged<String> onChanged;

  const _TactileTextCard({
    required this.fieldKey,
    required this.colors,
    this.label,
    required this.initialValue,
    required this.hintText,
    this.prefixText,
    this.minLines = 2,
    this.maxLines = 4,
    required this.enabled,
    this.showWordCount = false,
    required this.lang,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = colors.isDark;
    final words = initialValue.trim().isEmpty
        ? 0
        : initialValue.trim().split(RegExp(r'\s+')).length;
    final wordLabel = lang == 'ms'
        ? '$words patah perkataan'
        : '$words ${words == 1 ? "word" : "words"}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (label != null && label!.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.only(left: 2, bottom: 6),
            child: Text(
              label!,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: colors.textSecondary,
              ),
            ),
          ),
        ],
        Container(
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF141923) : Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isDark ? const Color(0xFF262F40) : const Color(0xFFCFD8E6),
              width: 1.1,
            ),
          ),
          child: TextFormField(
            key: fieldKey,
            initialValue: initialValue,
            enabled: enabled,
            minLines: minLines,
            maxLines: maxLines,
            onChanged: onChanged,
            style: TextStyle(
              fontSize: 15,
              height: 1.45,
              color: colors.textPrimary,
            ),
            decoration: InputDecoration(
              prefixText: prefixText,
              prefixStyle: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: colors.textSecondary,
              ),
              hintText: hintText,
              hintStyle: TextStyle(
                fontSize: 14.5,
                color: colors.textMuted,
              ),
              border: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 13,
              ),
            ),
          ),
        ),
        if (showWordCount) ...[
          const SizedBox(height: 5),
          Text(
            wordLabel,
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: 11.5,
              color: colors.textMuted,
            ),
          ),
        ],
      ],
    );
  }
}

class _ShortAnswerRenderer extends StatelessWidget {
  final QuizRendererProps props;
  const _ShortAnswerRenderer({required this.props});

  @override
  Widget build(BuildContext context) {
    final text = props.response['text']?.toString() ?? '';
    return _TactileTextCard(
      fieldKey: ValueKey('sa_${props.question.id}'),
      colors: props.colors,
      initialValue: text,
      hintText: props.tr(
        'Write your answer...',
        'Tulis jawapan anda...',
      ),
      minLines: 3,
      maxLines: 5,
      enabled: !props.isLocked,
      lang: props.lang,
      onChanged: (v) => props.onResponseChanged({
        ...props.response,
        'text': v,
      }),
    );
  }
}

class _LongAnswerRenderer extends StatelessWidget {
  final QuizRendererProps props;
  const _LongAnswerRenderer({required this.props});

  @override
  Widget build(BuildContext context) {
    final c = props.colors;
    final text = props.response['text']?.toString() ?? '';
    final rubric = props.question.localizedRubric(props.lang);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (rubric.isNotEmpty) ...[
          RendererCard(
            colors: c,
            child: FormattedStudyText(
              text: 'Rubric: $rubric',
              colors: c,
              baseStyle: TextStyle(fontSize: 12.5, color: c.textSecondary),
            ),
          ),
          const SizedBox(height: 10),
        ],
        _TactileTextCard(
          fieldKey: ValueKey('la_${props.question.id}'),
          colors: c,
          initialValue: text,
          hintText: props.tr(
            'Write a detailed response...',
            'Tulis jawapan terperinci...',
          ),
          minLines: 5,
          maxLines: 8,
          showWordCount: true,
          enabled: !props.isLocked,
          lang: props.lang,
          onChanged: (v) => props.onResponseChanged({
            ...props.response,
            'text': v,
          }),
        ),
      ],
    );
  }
}

class _ExplainWhyRenderer extends StatelessWidget {
  final QuizRendererProps props;
  const _ExplainWhyRenderer({required this.props});

  @override
  Widget build(BuildContext context) {
    final text = props.response['text']?.toString() ?? '';
    return _TactileTextCard(
      fieldKey: ValueKey('ew_${props.question.id}'),
      colors: props.colors,
      initialValue: text,
      hintText: props.tr(
        'Explain the reason...',
        'Terangkan sebabnya...',
      ),
      minLines: 4,
      maxLines: 6,
      enabled: !props.isLocked,
      lang: props.lang,
      onChanged: (v) => props.onResponseChanged({
        ...props.response,
        'text': v,
      }),
    );
  }
}

class _CompareContrastRenderer extends StatelessWidget {
  final QuizRendererProps props;
  const _CompareContrastRenderer({required this.props});

  @override
  Widget build(BuildContext context) {
    final steps = Map<String, String>.from(
      (props.response['steps'] as Map?)?.map(
            (k, v) => MapEntry(k.toString(), v.toString()),
          ) ??
          {},
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _TactileTextCard(
          fieldKey: ValueKey('cc_sim_${props.question.id}'),
          colors: props.colors,
          label: props.tr('Similarities', 'Persamaan'),
          initialValue: steps['similarities'] ?? '',
          hintText: props.tr(
            'What do both have in common?',
            'Apakah ciri yang sama?',
          ),
          minLines: 2,
          maxLines: 4,
          enabled: !props.isLocked,
          lang: props.lang,
          onChanged: (v) {
            final next = Map<String, String>.from(steps);
            next['similarities'] = v;
            props.onResponseChanged({
              ...props.response,
              'steps': next,
            });
          },
        ),
        const SizedBox(height: 12),
        _TactileTextCard(
          fieldKey: ValueKey('cc_diff_${props.question.id}'),
          colors: props.colors,
          label: props.tr('Differences', 'Perbezaan'),
          initialValue: steps['differences'] ?? '',
          hintText: props.tr(
            'How do they differ?',
            'Bagaimanakah kedua-duanya berbeza?',
          ),
          minLines: 2,
          maxLines: 4,
          enabled: !props.isLocked,
          lang: props.lang,
          onChanged: (v) {
            final next = Map<String, String>.from(steps);
            next['differences'] = v;
            props.onResponseChanged({
              ...props.response,
              'steps': next,
            });
          },
        ),
      ],
    );
  }
}

class _CaseStudyRenderer extends StatelessWidget {
  final QuizRendererProps props;
  const _CaseStudyRenderer({required this.props});

  @override
  Widget build(BuildContext context) {
    final c = props.colors;
    final caseText =
        props.question.interactionData?['caseBackground']?.toString() ??
            props.question.localizedInstructions(props.lang);
    final steps = Map<String, String>.from(
      (props.response['steps'] as Map?)?.map(
            (k, v) => MapEntry(k.toString(), v.toString()),
          ) ??
          {},
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (caseText.isNotEmpty) ...[
          RendererCard(
            colors: c,
            child: FormattedStudyText(
              text: caseText,
              colors: c,
              baseStyle: TextStyle(fontSize: 14, color: c.textPrimary),
            ),
          ),
          const SizedBox(height: 12),
        ],
        _TactileTextCard(
          fieldKey: ValueKey('cs_ev_${props.question.id}'),
          colors: c,
          label: props.tr('Key Evidence', 'Bukti Utama'),
          initialValue: steps['evidence'] ?? '',
          hintText: props.tr('Cite the key facts from the case...',
              'Nyatakan fakta utama daripada kes...'),
          minLines: 2,
          maxLines: 4,
          enabled: !props.isLocked,
          lang: props.lang,
          onChanged: (v) {
            final next = Map<String, String>.from(steps);
            next['evidence'] = v;
            props.onResponseChanged({...props.response, 'steps': next});
          },
        ),
        const SizedBox(height: 12),
        _TactileTextCard(
          fieldKey: ValueKey('cs_rec_${props.question.id}'),
          colors: c,
          label: props.tr('Recommendation', 'Cadangan'),
          initialValue: steps['recommendation'] ?? '',
          hintText: props.tr('Propose the best action...',
              'Cadangkan tindakan terbaik...'),
          minLines: 2,
          maxLines: 4,
          enabled: !props.isLocked,
          lang: props.lang,
          onChanged: (v) {
            final next = Map<String, String>.from(steps);
            next['recommendation'] = v;
            props.onResponseChanged({...props.response, 'steps': next});
          },
        ),
      ],
    );
  }
}

class _ProblemSolvingRenderer extends StatelessWidget {
  final QuizRendererProps props;
  const _ProblemSolvingRenderer({required this.props});

  @override
  Widget build(BuildContext context) {
    final steps = Map<String, String>.from(
      (props.response['steps'] as Map?)?.map(
            (k, v) => MapEntry(k.toString(), v.toString()),
          ) ??
          {},
    );
    final fields = [
      ('given', props.tr('1. Given Data', '1. Maklumat Diberi')),
      ('required', props.tr('2. Required', '2. Dikehendaki')),
      ('working', props.tr('3. Solution Working', '3. Langkah Penyelesaian')),
      ('final', props.tr('4. Final Answer', '4. Jawapan Akhir')),
    ];
    return Column(
      children: [
        for (final f in fields)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _TactileTextCard(
              fieldKey: ValueKey('ps_${props.question.id}_${f.$1}'),
              colors: props.colors,
              label: f.$2,
              initialValue: steps[f.$1] ?? '',
              hintText: props.tr('Enter here...', 'Masukkan di sini...'),
              minLines: f.$1 == 'working' ? 3 : 1,
              maxLines: f.$1 == 'working' ? 5 : 2,
              enabled: !props.isLocked,
              lang: props.lang,
              onChanged: (v) {
                final next = Map<String, String>.from(steps);
                next[f.$1] = v;
                props.onResponseChanged({...props.response, 'steps': next});
              },
            ),
          ),
      ],
    );
  }
}

class _ReflectionRenderer extends StatelessWidget {
  final QuizRendererProps props;
  const _ReflectionRenderer({required this.props});

  @override
  Widget build(BuildContext context) {
    final text = props.response['text']?.toString() ?? '';
    return _TactileTextCard(
      fieldKey: ValueKey('ref_${props.question.id}'),
      colors: props.colors,
      initialValue: text,
      hintText: props.tr(
        'What was clearest or most challenging?',
        'Apakah yang paling jelas atau mencabar?',
      ),
      minLines: 4,
      maxLines: 6,
      enabled: !props.isLocked,
      lang: props.lang,
      onChanged: (v) =>
          props.onResponseChanged({...props.response, 'text': v}),
    );
  }
}

class _ConfidenceCheckRenderer extends StatelessWidget {
  final QuizRendererProps props;
  const _ConfidenceCheckRenderer({required this.props});

  @override
  Widget build(BuildContext context) {
    final c = props.colors;
    final isDark = c.isDark;
    final level = (props.response['confidenceLevel'] as int?) ?? 0;
    final titles = [
      props.tr('Need help', 'Perlukan bantuan'),
      props.tr('Unsure', 'Kurang pasti'),
      props.tr('Getting it', 'Mula faham'),
      props.tr('Confident', 'Yakin'),
      props.tr('Can teach it', 'Boleh ajar'),
    ];
    final descriptions = [
      props.tr('I need a refresher first.', 'Saya perlukan ulang kaji dahulu.'),
      props.tr('I recognize the idea, but still make mistakes.',
          'Saya kenal konsepnya, tetapi masih kerap tersilap.'),
      props.tr('I can solve basic questions with some thought.',
          'Saya boleh selesaikan soalan asas dengan sedikit masa.'),
      props.tr('I can solve standard problems on my own.',
          'Saya boleh selesaikan soalan standard sendiri.'),
      props.tr('I can explain this clearly to others.',
          'Saya boleh terangkan topik ini kepada orang lain.'),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            for (int i = 1; i <= 5; i++) ...[
              if (i > 1) const SizedBox(width: 8),
              Expanded(
                child: GestureDetector(
                  onTap: props.isLocked
                      ? null
                      : () {
                          HapticFeedback.selectionClick();
                          props.onResponseChanged({
                            ...props.response,
                            'confidenceLevel': i,
                          });
                        },
                  child: Container(
                    height: 52,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: level == i
                          ? c.secondaryBlue
                          : (isDark
                              ? const Color(0xFF1D2432)
                              : Colors.white),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: level == i
                            ? c.secondaryBlue
                            : (isDark
                                ? const Color(0xFF2E384A)
                                : const Color(0xFFCBD5E1)),
                        width: level == i ? 1.6 : 1.1,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: isDark
                              ? const Color(0xFF0E131B)
                              : const Color(0xFFD2DAE6),
                          offset: const Offset(0, 2.2),
                          blurRadius: 0,
                        ),
                      ],
                    ),
                    child: Text(
                      '$i',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: level == i ? Colors.white : c.textPrimary,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              props.tr('Not sure', 'Belum yakin'),
              style: TextStyle(fontSize: 12, color: c.textMuted),
            ),
            Text(
              props.tr('Very confident', 'Sangat yakin'),
              style: TextStyle(fontSize: 12, color: c.textMuted),
            ),
          ],
        ),
        if (level >= 1 && level <= 5) ...[
          const SizedBox(height: 14),
          Text(
            '${titles[level - 1]}: ${descriptions[level - 1]}',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w500,
              color: c.textSecondary,
            ),
          ),
        ],
      ],
    );
  }
}

class _SelfAssessmentRenderer extends StatelessWidget {
  final QuizRendererProps props;
  const _SelfAssessmentRenderer({required this.props});

  @override
  Widget build(BuildContext context) {
    final c = props.colors;
    final isDark = c.isDark;
    final items = props.question.localizedOptions(props.lang).isNotEmpty
        ? props.question.localizedOptions(props.lang)
        : [
            props.tr('I can explain the core concept in simple words',
                'Saya boleh menerangkan konsep utama dengan mudah'),
            props.tr('I can solve a basic example independently',
                'Saya boleh menyelesaikan contoh asas secara kendiri'),
            props.tr('I can spot common mistakes in this topic',
                'Saya boleh mengenal pasti kesilapan biasa dalam topik ini'),
          ];
    final checked = ((props.response['selectedIndices'] as List?) ?? const [])
        .whereType<num>()
        .map((e) => e.toInt())
        .toSet();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (int i = 0; i < items.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: GestureDetector(
              onTap: props.isLocked
                  ? null
                  : () {
                      HapticFeedback.selectionClick();
                      final next = Set<int>.from(checked);
                      if (next.contains(i)) {
                        next.remove(i);
                      } else {
                        next.add(i);
                      }
                      props.onResponseChanged({
                        ...props.response,
                        'selectedIndices': next.toList()..sort(),
                      });
                    },
              child: Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: 14, vertical: 13),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF1D2432) : Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: checked.contains(i)
                        ? c.secondaryBlue
                        : (isDark
                            ? const Color(0xFF2E384A)
                            : const Color(0xFFCBD5E1)),
                    width: checked.contains(i) ? 1.6 : 1.1,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: isDark
                          ? const Color(0xFF0E131B)
                          : const Color(0xFFD2DAE6),
                      offset: const Offset(0, 2.2),
                      blurRadius: 0,
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        color: checked.contains(i)
                            ? c.secondaryBlue
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: checked.contains(i)
                              ? c.secondaryBlue
                              : (isDark
                                  ? const Color(0xFF475569)
                                  : const Color(0xFFCBD5E1)),
                          width: 1.6,
                        ),
                      ),
                      child: checked.contains(i)
                          ? const Icon(Icons.check_rounded,
                              size: 15, color: Colors.white)
                          : null,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FormattedStudyText(
                        text: items[i],
                        colors: c,
                        baseStyle: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w500,
                          color: c.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _PeerAssessmentRenderer extends StatelessWidget {
  final QuizRendererProps props;
  const _PeerAssessmentRenderer({required this.props});

  @override
  Widget build(BuildContext context) {
    final c = props.colors;
    final isDark = c.isDark;
    final sampleSubmission =
        props.question.interactionData?['peerSubmission']?.toString() ??
            props.question.sampleAnswer;
    final status =
        props.response['reviewStatus']?.toString() ?? 'pending_review';
    final criterionScores = Map<String, int>.from(
      (props.response['criterionScores'] as Map?)?.map(
            (k, v) => MapEntry(k.toString(), (v as num).toInt()),
          ) ??
          {},
    );
    final rawCriteria = props.question.interactionData?['rubricCriteria'];
    final criteria = (rawCriteria is List && rawCriteria.isNotEmpty)
        ? rawCriteria.map((e) => e.toString()).toList()
        : [
            props.tr('Concept Accuracy', 'Ketepatan Konsep'),
            props.tr('Clarity', 'Kejelasan'),
          ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RendererCard(
          colors: c,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                props.tr('Peer Answer', 'Jawapan Rakan'),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: c.textMuted,
                ),
              ),
              const SizedBox(height: 6),
              FormattedStudyText(
                text: sampleSubmission.isNotEmpty
                    ? sampleSubmission
                    : 'Sample student response for rubric evaluation.',
                colors: c,
                baseStyle: TextStyle(fontSize: 14.5, color: c.textPrimary),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        for (int i = 0; i < criteria.length; i++) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    criteria[i],
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: c.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (int s = 1; s <= 4; s++) ...[
                      if (s > 1) const SizedBox(width: 6),
                      GestureDetector(
                        onTap: props.isLocked
                            ? null
                            : () {
                                HapticFeedback.selectionClick();
                                final next =
                                    Map<String, int>.from(criterionScores);
                                next['c_$i'] = s;
                                final avg = (next.values
                                            .reduce((a, b) => a + b) /
                                        next.length)
                                    .round();
                                props.onResponseChanged({
                                  ...props.response,
                                  'criterionScores': next,
                                  'peerScore': avg,
                                  'reviewStatus': status == 'pending_review'
                                      ? 'reviewed'
                                      : status,
                                });
                              },
                        child: Container(
                          width: 34,
                          height: 34,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: criterionScores['c_$i'] == s
                                ? c.secondaryBlue
                                : (isDark
                                    ? const Color(0xFF1D2432)
                                    : Colors.white),
                            borderRadius: BorderRadius.circular(9),
                            border: Border.all(
                              color: criterionScores['c_$i'] == s
                                  ? c.secondaryBlue
                                  : (isDark
                                      ? const Color(0xFF2E384A)
                                      : const Color(0xFFCBD5E1)),
                            ),
                          ),
                          child: Text(
                            '$s',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: criterionScores['c_$i'] == s
                                  ? Colors.white
                                  : c.textPrimary,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 4),
        _TactileTextCard(
          fieldKey: ValueKey('peer_${props.question.id}'),
          colors: c,
          label: props.tr('Feedback', 'Maklum Balas'),
          initialValue: props.response['peerComment']?.toString() ?? '',
          hintText: props.tr(
            'Write helpful feedback...',
            'Tulis maklum balas yang membina...',
          ),
          minLines: 2,
          maxLines: 4,
          enabled: !props.isLocked,
          lang: props.lang,
          onChanged: (v) => props.onResponseChanged({
            ...props.response,
            'peerComment': v,
            'reviewStatus':
                v.trim().isNotEmpty ? 'feedback_submitted' : status,
          }),
        ),
      ],
    );
  }
}

/// Quiz Type #67: Weak Topic / Subtopic Check (`weak_topic_check`).
/// Student selects chapters/subtopics they still struggle with so CloudeX
/// automatically prioritizes adaptive practice and reports to the lecturer.
class _WeakTopicCheckRenderer extends StatelessWidget {
  final QuizRendererProps props;
  const _WeakTopicCheckRenderer({required this.props});

  @override
  Widget build(BuildContext context) {
    final c = props.colors;
    final isDark = c.isDark;
    final subtopics = props.question.localizedOptions(props.lang).isNotEmpty
        ? props.question.localizedOptions(props.lang)
        : [
            props.tr('Ohm\'s Law Calculations', 'Pengiraan Hukum Ohm'),
            props.tr('Series vs Parallel Circuits', 'Litar Siri vs Selari'),
            props.tr('Kirchhoff\'s Laws', 'Hukum Kirchhoff'),
            props.tr('LED Current Limiting', 'Pengehadan Arus LED'),
          ];
    final selectedSet = ((props.response['weakSubtopics'] as List?) ?? const [])
        .map((e) => e.toString())
        .toSet();
    final note = props.response['confusionNote']?.toString() ?? '';

    void toggleSubtopic(String topic) {
      if (props.isLocked) return;
      HapticFeedback.selectionClick();
      final next = Set<String>.from(selectedSet);
      if (next.contains(topic)) {
        next.remove(topic);
      } else {
        next.add(topic);
      }
      final ordered = subtopics.where(next.contains).toList();
      props.onResponseChanged({
        ...props.response,
        'weakSubtopics': ordered,
        'selectedIndices': [
          for (int i = 0; i < subtopics.length; i++)
            if (next.contains(subtopics[i])) i,
        ],
      });
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final topic in subtopics)
          Padding(
            padding: const EdgeInsets.only(bottom: 9),
            child: GestureDetector(
              onTap: () => toggleSubtopic(topic),
              child: Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF1D2432) : Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: selectedSet.contains(topic)
                        ? const Color(0xFFF59E0B)
                        : (isDark
                            ? const Color(0xFF2E384A)
                            : const Color(0xFFCBD5E1)),
                    width: selectedSet.contains(topic) ? 1.6 : 1.1,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: isDark
                          ? const Color(0xFF0E131B)
                          : const Color(0xFFD2DAE6),
                      offset: const Offset(0, 2.2),
                      blurRadius: 0,
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        color: selectedSet.contains(topic)
                            ? const Color(0xFFF59E0B)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: selectedSet.contains(topic)
                              ? const Color(0xFFF59E0B)
                              : (isDark
                                  ? const Color(0xFF475569)
                                  : const Color(0xFFCBD5E1)),
                          width: 1.6,
                        ),
                      ),
                      child: selectedSet.contains(topic)
                          ? const Icon(Icons.priority_high_rounded,
                              size: 14, color: Colors.white)
                          : null,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FormattedStudyText(
                        text: topic,
                        colors: c,
                        baseStyle: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: c.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        const SizedBox(height: 6),
        _TactileTextCard(
          fieldKey: ValueKey('wt_note_${props.question.id}'),
          colors: c,
          label: props.tr(
            'What part is confusing? (optional)',
            'Bahagian mana yang mengelirukan? (pilihan)',
          ),
          initialValue: note,
          hintText: props.tr(
            'Write any part you want more practice on...',
            'Tulis bahagian yang anda mahu lebih banyak latihan...',
          ),
          minLines: 2,
          maxLines: 3,
          enabled: !props.isLocked,
          lang: props.lang,
          onChanged: (v) => props.onResponseChanged({
            ...props.response,
            'confusionNote': v,
          }),
        ),
      ],
    );
  }
}

/// Quiz Type #68: Confidence per Subtopic (`subtopic_confidence`).
/// Rates each subtopic 1-5; any subtopic rated 1 or 2 is automatically flagged
/// for adaptive practice and synced to the lecturer dashboard.
class _SubtopicConfidenceRenderer extends StatelessWidget {
  final QuizRendererProps props;
  const _SubtopicConfidenceRenderer({required this.props});

  @override
  Widget build(BuildContext context) {
    final c = props.colors;
    final isDark = c.isDark;
    final subtopics = props.question.localizedOptions(props.lang).isNotEmpty
        ? props.question.localizedOptions(props.lang)
        : [
            props.tr('Ohm\'s Law', 'Hukum Ohm'),
            props.tr('Series Circuits', 'Litar Siri'),
            props.tr('Parallel Circuits', 'Litar Selari'),
          ];
    final ratings = Map<String, int>.from(
      (props.response['subtopicRatings'] as Map?)?.map(
            (k, v) => MapEntry(k.toString(), (v as num).toInt()),
          ) ??
          const <String, int>{},
    );

    void setRating(String topic, int val) {
      if (props.isLocked) return;
      HapticFeedback.selectionClick();
      final next = Map<String, int>.from(ratings);
      next[topic] = val;
      final weak = next.entries
          .where((e) => e.value <= 2)
          .map((e) => e.key)
          .toList();
      props.onResponseChanged({
        ...props.response,
        'subtopicRatings': next,
        'weakSubtopics': weak,
      });
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final topic in subtopics)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF141923) : Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: isDark
                    ? const Color(0xFF262F40)
                    : const Color(0xFFCFD8E6),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FormattedStudyText(
                  text: topic,
                  colors: c,
                  baseStyle: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: c.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    for (int s = 1; s <= 5; s++) ...[
                      if (s > 1) const SizedBox(width: 6),
                      Expanded(
                        child: GestureDetector(
                          onTap: () => setRating(topic, s),
                          child: Container(
                            height: 36,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: ratings[topic] == s
                                  ? (s <= 2
                                      ? const Color(0xFFF59E0B)
                                      : c.secondaryBlue)
                                  : (isDark
                                      ? const Color(0xFF1D2432)
                                      : const Color(0xFFF1F5F9)),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: ratings[topic] == s
                                    ? (s <= 2
                                        ? const Color(0xFFF59E0B)
                                        : c.secondaryBlue)
                                    : (isDark
                                        ? const Color(0xFF2E384A)
                                        : const Color(0xFFCBD5E1)),
                              ),
                            ),
                            child: Text(
                              '$s',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: ratings[topic] == s
                                    ? Colors.white
                                    : c.textPrimary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }
}
