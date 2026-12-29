import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/quiz_learning_model.dart';
import '../services/learn_service.dart';
import '../theme/learn_design_system.dart';
import '../widgets/formatted_study_text.dart';

/// Dedicated Cheatsheet / Cheatnotes viewer for either a single [chapter]
/// or all chapters combined in [course] (when [chapter] is null).
class LearnCheatsheetScreen extends StatefulWidget {
  final LearningTopic course;
  final LearnChapter? chapter;
  final bool formulasOnly;
  final int? initialSubtopicIndex;

  const LearnCheatsheetScreen({
    super.key,
    required this.course,
    this.chapter,
    this.formulasOnly = false,
    this.initialSubtopicIndex,
  });

  @override
  State<LearnCheatsheetScreen> createState() => _LearnCheatsheetScreenState();
}

class _LearnCheatsheetScreenState extends State<LearnCheatsheetScreen> {
  String _query = '';
  int _draftChapterFilter = 0; // 0 = All, 1..N = Chapter
  int _draftSubtopicFilter = 0; // 0 = All subtopics, 1..S = Subtopic index+1
  late bool _draftFormulasOnly;

  @override
  void initState() {
    super.initState();
    _draftFormulasOnly = widget.formulasOnly;
    if (widget.initialSubtopicIndex != null) {
      _draftSubtopicFilter = widget.initialSubtopicIndex! + 1;
    }
  }

  String _prettify(String raw) =>
      FormattedStudyText.prettifyOutsideMath(raw);

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final learn = LearnService.instance;
    final lang = learn.langCode;
    final isMs = learn.preferredLanguage == LearnLanguage.ms;

    final chapters = widget.chapter != null
        ? [widget.chapter!]
        : widget.course.effectiveChapters;

    final q = _query.trim().toLowerCase();

    if (c.glassSkeuoDraft) {
      return _buildGlassSkeuoEditorialCheatsheet(
        context: context,
        c: c,
        learn: learn,
        lang: lang,
        isMs: isMs,
        chapters: chapters,
        q: q,
      );
    }

    return Scaffold(
      backgroundColor: c.background,
      appBar: CupertinoNavigationBar(
        backgroundColor: c.surface.withValues(alpha: 0.92),
        border: Border(bottom: BorderSide(color: c.border, width: 0.7)),
        leading: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => Navigator.of(context).pop(),
          child: Icon(CupertinoIcons.back, color: c.textPrimary),
        ),
        middle: Text(
          widget.chapter != null
              ? (isMs
                  ? 'Cheatsheet Bab ${widget.chapter!.number}'
                  : 'Chapter ${widget.chapter!.number} Cheatsheet')
              : (isMs
                  ? 'Cheatsheet Semua Bab'
                  : 'All-Chapters Cheatsheet'),
          style: TextStyle(color: c.textPrimary, fontWeight: FontWeight.w600),
        ),
        trailing: CupertinoButton(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          onPressed: () async {
            HapticFeedback.selectionClick();
            await learn.setPreferredLanguage(
              isMs ? LearnLanguage.en : LearnLanguage.ms,
            );
            if (mounted) setState(() {});
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: c.accentSoft,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              isMs ? 'MS' : 'EN',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: c.accent,
              ),
            ),
          ),
        ),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          14,
          16,
          MediaQuery.paddingOf(context).bottom + 28,
        ),
        children: [
          CupertinoSearchTextField(
            placeholder: isMs
                ? 'Cari formula, konsep atau kata kunci...'
                : 'Search formulas, concepts, or keywords...',
            onChanged: (v) => setState(() => _query = v),
          ),
          const SizedBox(height: 16),
          for (final ch in chapters) ...[
            _buildChapterCheatSection(ch, lang, isMs, q, c),
          ],
        ],
      ),
    );
  }

  Widget _buildChapterCheatSection(
    LearnChapter ch,
    String lang,
    bool isMs,
    String q,
    LearnColors c,
  ) {
    final blocks = ch.effectiveCheatsheet.where((b) {
      if (q.isEmpty) return true;
      return b.localizedTitle(lang).toLowerCase().contains(q) ||
          b.localizedContent(lang).toLowerCase().contains(q) ||
          b.localizedItems(lang).any((i) => i.toLowerCase().contains(q));
    }).toList();

    final formulaBlocks = blocks
        .where((b) =>
            b.type == StudyNoteBlockType.equation ||
            b.localizedContent(lang).contains(r'$') ||
            b.localizedContent(lang).contains('='))
        .toList();
    final noteBlocks =
        blocks.where((b) => !formulaBlocks.contains(b)).toList();

    final formulaQuestions = <QuizQuestion>[];
    for (final a in ch.assessments) {
      for (final qu in a.questions) {
        final sc = qu.supportingContent?.trim() ?? '';
        if (sc.isNotEmpty &&
            (q.isEmpty ||
                sc.toLowerCase().contains(q) ||
                qu.localizedQuestion(lang).toLowerCase().contains(q))) {
          formulaQuestions.add(qu);
        }
      }
    }

    if (formulaBlocks.isEmpty &&
        noteBlocks.isEmpty &&
        formulaQuestions.isEmpty) {
      return const SizedBox.shrink();
    }

    Widget buildBlockCard(StudyNoteBlock b, {bool isFormula = false}) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: LearnSurface(
          padding: const EdgeInsets.all(14),
          borderColor: isFormula ? c.accent.withValues(alpha: 0.45) : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (b.localizedTitle(lang).isNotEmpty) ...[
                Row(
                  children: [
                    Icon(
                      isFormula || b.type == StudyNoteBlockType.equation
                          ? CupertinoIcons.function
                          : CupertinoIcons.lightbulb_fill,
                      size: 16,
                      color: c.accent,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        b.localizedTitle(lang),
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: c.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
              ],
              if (b.localizedContent(lang).isNotEmpty)
                FormattedStudyText(
                  text: b.localizedContent(lang),
                  baseStyle: TextStyle(
                    fontSize: 14.5,
                    height: 1.5,
                    color: c.textPrimary,
                  ),
                  colors: c,
                ),
              for (final item in b.localizedItems(lang))
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: FormattedStudyText(
                    text: '• $item',
                    baseStyle: TextStyle(
                      fontSize: 14.5,
                      height: 1.45,
                      color: c.textPrimary,
                    ),
                    colors: c,
                  ),
                ),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 10, top: 4),
          child: Row(
            children: [
              LearnPillBadge(
                label: '${isMs ? 'Bab' : 'Chapter'} ${ch.number}',
                icon: CupertinoIcons.bolt_fill,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  ch.localizedTitle(lang),
                  style: LearnTypography.sectionTitle(c),
                ),
              ),
            ],
          ),
        ),
        if (formulaBlocks.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              isMs
                  ? 'Formula Penting Untuk Diingati'
                  : 'Key Formulas to Remember',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: c.accent,
              ),
            ),
          ),
          for (final fb in formulaBlocks) buildBlockCard(fb, isFormula: true),
        ],
        if (noteBlocks.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 8, top: 4),
            child: Text(
              isMs ? 'Isi Penting & Tip Pantas' : 'Key Points & Quick Tips',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: c.textSecondary,
              ),
            ),
          ),
          for (final nb in noteBlocks) buildBlockCard(nb),
        ],
        if (formulaQuestions.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: LearnSurface(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isMs ? 'Formula & Rujukan Kuiz' : 'Quiz Formulas & Quick Refs',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: c.accent,
                    ),
                  ),
                  const SizedBox(height: 8),
                  for (final fq in formulaQuestions.take(6))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: FormattedStudyText(
                        text: fq.supportingContent!,
                        baseStyle: TextStyle(
                          fontSize: 14,
                          height: 1.45,
                          color: c.textPrimary,
                        ),
                        colors: c,
                      ),
                    ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 8),
      ],
    );
  }

  Widget _buildGlassSkeuoEditorialCheatsheet({
    required BuildContext context,
    required LearnColors c,
    required LearnService learn,
    required String lang,
    required bool isMs,
    required List<LearnChapter> chapters,
    required String q,
  }) {
    final visibleChapters = <({int idx, LearnChapter ch})>[];
    for (int i = 0; i < chapters.length; i++) {
      if (_draftChapterFilter == 0 || _draftChapterFilter == i + 1) {
        visibleChapters.add((idx: i, ch: chapters[i]));
      }
    }

    int chNumberFor(LearnChapter ch, int idx) {
      if (idx > 0 && ch.number <= 1) return idx + 1;
      return ch.number > 0 ? ch.number : idx + 1;
    }

    String cleanTitle(LearnChapter ch) {
      final raw = ch.localizedTitle(lang).trim();
      final cleaned = raw
          .replaceFirst(RegExp(r'^(Ch|Chapter|Bab)\s*\d+\s*[:\-\.]?\s*', caseSensitive: false), '')
          .trim();
      return cleaned.isNotEmpty ? cleaned : raw;
    }

    return Scaffold(
      backgroundColor: c.background,
      appBar: CupertinoNavigationBar(
        backgroundColor: c.background.withValues(alpha: 0.94),
        border: null,
        leading: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => Navigator.of(context).maybePop(),
          child: Icon(CupertinoIcons.back, color: c.textPrimary),
        ),
        middle: Text(
          widget.chapter != null
              ? '${widget.course.courseCode} · ${_draftFormulasOnly ? 'Formulas' : 'Cheatsheet'}'
              : '${widget.course.courseCode} · ${_draftFormulasOnly ? (isMs ? 'Formula' : 'Formulas') : 'Cheatsheet'}',
          style: TextStyle(
            color: c.textPrimary,
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      body: ListView(
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          18,
          10,
          18,
          MediaQuery.paddingOf(context).bottom + 36,
        ),
        children: [
          // Compact Search
          CupertinoSearchTextField(
            placeholder: isMs
                ? 'Cari formula atau konsep...'
                : 'Search formulas or concepts...',
            style: TextStyle(color: c.textPrimary, fontSize: 13.5),
            onChanged: (v) => setState(() => _query = v),
          ),
          const SizedBox(height: 12),

          // Compact Mode Switcher (only shown when viewing All-Chapters master sheet)
          if (widget.chapter == null) ...[
            Row(
              children: [
                _quietTab(
                  c: c,
                  label: isMs ? 'Cheatsheet' : 'Cheatsheet',
                  active: !_draftFormulasOnly,
                  onTap: () => setState(() => _draftFormulasOnly = false),
                ),
                const SizedBox(width: 18),
                _quietTab(
                  c: c,
                  label: isMs ? 'Formula' : 'Formulas',
                  active: _draftFormulasOnly,
                  onTap: () => setState(() => _draftFormulasOnly = true),
                ),
              ],
            ),
            Divider(color: c.divider, height: 1),
          ],

          if (chapters.length > 1) ...[
            const SizedBox(height: 12),
            SizedBox(
              height: 30,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: chapters.length + 1,
                separatorBuilder: (_, __) => const SizedBox(width: 7),
                itemBuilder: (_, idx) {
                  final active = _draftChapterFilter == idx;
                  final label = idx == 0
                      ? (isMs ? 'Semua Bab' : 'All Chapters')
                      : '${isMs ? 'Bab' : 'Ch'} ${chNumberFor(chapters[idx - 1], idx - 1)}';
                  return GestureDetector(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() {
                        _draftChapterFilter = idx;
                        _draftSubtopicFilter = 0;
                      });
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        color: active ? c.primary : c.surface,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: active ? c.primary : c.border),
                      ),
                      child: Center(
                        child: Text(
                          label,
                          style: TextStyle(
                            color: active ? c.onPrimary : c.textSecondary,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],

          // Subtopic Filter Strip (when viewing a single chapter with subtopics)
          if (visibleChapters.length == 1 &&
              visibleChapters.first.ch.localizedSubtopics(lang).isNotEmpty) ...[
            () {
              final singleCh = visibleChapters.first.ch;
              final singleNum = chNumberFor(singleCh, visibleChapters.first.idx);
              final singleSubs = singleCh.localizedSubtopics(lang);
              return Padding(
                padding: const EdgeInsets.only(top: 10),
                child: SizedBox(
                  height: 30,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: singleSubs.length + 1,
                    separatorBuilder: (_, __) => const SizedBox(width: 7),
                    itemBuilder: (_, sIdx) {
                      final active = _draftSubtopicFilter == sIdx;
                      final label = sIdx == 0
                          ? (isMs ? 'Semua Topik' : 'All Subtopics')
                          : '$singleNum.$sIdx';
                      return GestureDetector(
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() => _draftSubtopicFilter = sIdx);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          decoration: BoxDecoration(
                            color: active ? c.primarySoft : c.surface,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: active ? c.primary : c.border,
                            ),
                          ),
                          child: Center(
                            child: Text(
                              label,
                              style: TextStyle(
                                color: active ? c.primary : c.textSecondary,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                fontFeatures: const [
                                  FontFeature.tabularFigures()
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              );
            }(),
          ],

          const SizedBox(height: 20),

          // Clean Editorial Sections per Chapter & Subtopic (ZERO dark boxes, ZERO lightbulbs!)
          for (final entry in visibleChapters) ...[
            () {
              final ch = entry.ch;
              final num = chNumberFor(ch, entry.idx);
              final subs = ch.localizedSubtopics(lang);

              // Keep Formula & Cheatsheet clean (never mix code snippets into Formula bands!)
              final rawCombined = <StudyNoteBlock>[...ch.effectiveCheatsheet];
              if (_draftFormulasOnly) {
                final seenTitles = rawCombined
                    .map((b) => '${b.title.trim().toLowerCase()}|${b.content.trim().toLowerCase()}')
                    .toSet();
                for (final nb in ch.noteBlocks) {
                  if (nb.type == StudyNoteBlockType.codeSnippet) continue;
                  if (nb.type != StudyNoteBlockType.equation &&
                      !nb.localizedContent(lang).contains(r'$')) {
                    continue;
                  }
                  final key = '${nb.title.trim().toLowerCase()}|${nb.content.trim().toLowerCase()}';
                  if (seenTitles.add(key)) {
                    rawCombined.add(nb);
                  }
                }
              }

              final blocks = rawCombined.where((b) {
                if (q.isEmpty) return true;
                return b.localizedTitle(lang).toLowerCase().contains(q) ||
                    b.localizedContent(lang).toLowerCase().contains(q) ||
                    b.localizedItems(lang).any((i) => i.toLowerCase().contains(q));
              }).toList();

              bool isCodeBlock(StudyNoteBlock b) =>
                  b.type == StudyNoteBlockType.codeSnippet;

              bool isFormulaBlock(StudyNoteBlock b) =>
                  !isCodeBlock(b) &&
                  (b.type == StudyNoteBlockType.equation ||
                      b.localizedContent(lang).contains(r'$') ||
                      b.localizedContent(lang).contains('='));

              final visibleBlocks = _draftFormulasOnly
                  ? blocks.where(isFormulaBlock).toList()
                  : blocks;

              // Bucket blocks cleanly into each subtopic (1.1..1.S)
              final Map<int, List<StudyNoteBlock>> subBuckets = {
                for (int s = 0; s < subs.length; s++) s: <StudyNoteBlock>[],
              };
              if (subs.isNotEmpty) {
                for (int i = 0; i < visibleBlocks.length; i++) {
                  final b = visibleBlocks[i];
                  int targetSub = -1;
                  final tag = (b.stepTag ?? '').trim();
                  for (int s = 0; s < subs.length; s++) {
                    final code = '$num.${s + 1}';
                    if (tag.contains(code) ||
                        b.localizedTitle(lang).contains(code)) {
                      targetSub = s;
                      break;
                    }
                  }
                  if (targetSub < 0) {
                    // Keyword match against subtopic words
                    final hay =
                        '${b.localizedTitle(lang)} ${b.localizedContent(lang)}'
                            .toLowerCase();
                    int bestHits = 0;
                    for (int s = 0; s < subs.length; s++) {
                      final words = subs[s]
                          .toLowerCase()
                          .split(RegExp(r'[^a-z0-9]+'))
                          .where((w) => w.length >= 4);
                      int hits = 0;
                      for (final w in words) {
                        if (hay.contains(w)) hits++;
                      }
                      if (hits > bestHits) {
                        bestHits = hits;
                        targetSub = s;
                      }
                    }
                  }
                  if (targetSub < 0) {
                    targetSub = i % subs.length;
                  }
                  subBuckets[targetSub]!.add(b);
                }
              }

              final selectedSubIdx =
                  (visibleChapters.length == 1 && _draftSubtopicFilter > 0)
                      ? (_draftSubtopicFilter - 1).clamp(0, subs.length - 1)
                      : null;
              final subIndicesToShow = subs.isEmpty
                  ? const <int>[]
                  : (selectedSubIdx != null
                      ? [selectedSubIdx]
                      : List<int>.generate(subs.length, (i) => i));

              return Padding(
                padding: const EdgeInsets.only(bottom: 26),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Clean Editorial Chapter Title
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          num.toString().padLeft(2, '0'),
                          style: TextStyle(
                            color: c.primary,
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            cleanTitle(ch),
                            style: TextStyle(
                              color: c.textPrimary,
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              height: 1.2,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    if (subIndicesToShow.isNotEmpty) ...[
                      for (final s in subIndicesToShow) ...[
                        // Calm, self-contained Subtopic Card (zero visual bleed between 1.1, 1.2, 1.3, 1.4!)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: LearnSurface(
                            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 7,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: c.primarySoft,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        '$num.${s + 1}',
                                        style: TextStyle(
                                          color: c.primary,
                                          fontSize: 11.2,
                                          fontWeight: FontWeight.w800,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures()
                                          ],
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 9),
                                    Expanded(
                                      child: Text(
                                        _prettify(subs[s]),
                                        style: TextStyle(
                                          color: c.textPrimary,
                                          fontSize: 14.2,
                                          fontWeight: FontWeight.w700,
                                          height: 1.25,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                if (subBuckets[s]!.isNotEmpty) ...[
                                  for (int bi = 0; bi < subBuckets[s]!.length; bi++) ...[
                                    if (isCodeBlock(subBuckets[s]![bi]))
                                      _buildSyntaxHighlightedCodeBox(c, subBuckets[s]![bi], lang)
                                    else if (isFormulaBlock(subBuckets[s]![bi]))
                                      _buildEditorialFormulaBand(c, subBuckets[s]![bi], lang)
                                    else
                                      _buildEditorialNoteEntry(c, subBuckets[s]![bi], lang),
                                    if (bi + 1 < subBuckets[s]!.length)
                                      Divider(
                                        color: c.divider.withValues(alpha: 0.55),
                                        height: 22,
                                      ),
                                  ],
                                ] else ...[
                                  Text(
                                    _draftFormulasOnly
                                        ? (isMs
                                            ? 'Tiada persamaan berasingan bagi topik $num.${s + 1}.'
                                            : 'No standalone equation for topic $num.${s + 1}.')
                                        : (isMs
                                            ? 'Fokus utama: ${_prettify(subs[s])}.'
                                            : 'Core focus: ${_prettify(subs[s])}.'),
                                    style: TextStyle(
                                      color: c.textMuted,
                                      fontSize: 12.8,
                                      height: 1.4,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ],
                    ] else if (visibleBlocks.isNotEmpty) ...[
                      for (final b in visibleBlocks) ...[
                        if (isCodeBlock(b))
                          _buildSyntaxHighlightedCodeBox(c, b, lang)
                        else if (isFormulaBlock(b))
                          _buildEditorialFormulaBand(c, b, lang)
                        else
                          _buildEditorialNoteEntry(c, b, lang),
                        const SizedBox(height: 14),
                      ],
                    ] else ...[
                      Text(
                        _draftFormulasOnly
                            ? (isMs
                                ? 'Tiada formula khusus untuk bab ini.'
                                : 'No standalone formulas in this chapter.')
                            : (isMs
                                ? 'Tiada ringkasan tambahan untuk bab ini.'
                                : 'No summary items for this chapter yet.'),
                        style: TextStyle(color: c.textMuted, fontSize: 13),
                      ),
                    ],
                  ],
                ),
              );
            }(),
          ],
        ],
      ),
    );
  }

  Widget _quietTab({
    required LearnColors c,
    required String label,
    required bool active,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Text(
              label,
              style: TextStyle(
                color: active ? c.textPrimary : c.textMuted,
                fontSize: 13,
                fontWeight: active ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ),
          Container(
            height: 2,
            width: active ? 24 : 0,
            decoration: BoxDecoration(
              color: c.primary,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEditorialFormulaBand(LearnColors c, StudyNoteBlock b, String lang) {
    final title = _prettify(b.localizedTitle(lang));
    final content = _prettify(b.localizedContent(lang));

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 6),
      decoration: BoxDecoration(
        border: Border.symmetric(
          horizontal: BorderSide(color: c.divider, width: 0.8),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (title.isNotEmpty) ...[
            Text(
              title,
              style: TextStyle(
                color: c.textMuted,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
          ],
          FormattedStudyText.buildEquationBlockContent(
            rawContent: content,
            colors: c,
            readingStyle: TextStyle(
              color: c.textPrimary,
              fontSize: 14.5,
              fontWeight: FontWeight.w600,
              height: 1.5,
            ),
            equationFontSize: 17,
          ),
        ],
      ),
    );
  }

  Widget _buildEditorialNoteEntry(LearnColors c, StudyNoteBlock b, String lang) {
    final title = _prettify(b.localizedTitle(lang));
    final content = _prettify(b.localizedContent(lang));
    final items = b.localizedItems(lang).map(_prettify).toList();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.only(left: 13, top: 2, bottom: 2),
      decoration: BoxDecoration(
        border: Border(left: BorderSide(color: c.border, width: 2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title.isNotEmpty) ...[
            Text(
              title,
              style: TextStyle(
                color: c.textPrimary,
                fontSize: 14.2,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
          ],
          if (content.isNotEmpty)
            FormattedStudyText(
              text: content,
              baseStyle: TextStyle(
                color: c.textSecondary,
                fontSize: 13.8,
                height: 1.5,
              ),
              colors: c,
            ),
          for (final item in items)
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 7),
                    child: Container(
                      width: 4,
                      height: 4,
                      decoration: BoxDecoration(
                        color: c.textMuted,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: FormattedStudyText(
                      text: item,
                      baseStyle: TextStyle(
                        color: c.textSecondary,
                        fontSize: 13.8,
                        height: 1.48,
                      ),
                      colors: c,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSyntaxHighlightedCodeBox(
    LearnColors c,
    StudyNoteBlock b,
    String lang,
  ) {
    final title = b.localizedTitle(lang).trim();
    final code = b.localizedContent(lang);
    final lines = code.split('\n');
    final langLabel =
        (b.codeLanguage?.trim().isNotEmpty ?? false) ? b.codeLanguage!.toUpperCase() : 'CODE';
    final bg = c.isDark ? const Color(0xFF0D1117) : const Color(0xFFF6F8FA);
    final headerBg = c.isDark ? const Color(0xFF161B22) : const Color(0xFFEAEEF2);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title.isNotEmpty) ...[
          Text(
            title,
            style: TextStyle(
              color: c.textPrimary,
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
        ],
        Container(
          width: double.infinity,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: c.border.withValues(alpha: 0.85)),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                  color: headerBg,
                  border: Border(
                    bottom: BorderSide(color: c.divider.withValues(alpha: 0.8)),
                  ),
                ),
                child: Row(
                  children: [
                    Text(
                      langLabel,
                      style: TextStyle(
                        color: c.textMuted,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                      ),
                    ),
                    const Spacer(),
                    GestureDetector(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        Clipboard.setData(ClipboardData(text: code));
                      },
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            CupertinoIcons.doc_on_doc,
                            size: 12.5,
                            color: c.textMuted,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            'Copy',
                            style: TextStyle(
                              color: c.textMuted,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(12, 11, 14, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (int i = 0; i < lines.length; i++)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 24,
                            child: Text(
                              '${i + 1}',
                              textAlign: TextAlign.right,
                              style: LearnTypography.mono(c).copyWith(
                                fontSize: 11.5,
                                height: 1.55,
                                color: c.textMuted.withValues(alpha: 0.55),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          RichText(
                            text: _highlightCodeLine(lines[i], c),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  TextSpan _highlightCodeLine(String line, LearnColors c) {
    final base = LearnTypography.mono(c).copyWith(
      fontSize: 12.8,
      height: 1.55,
      color: c.isDark ? const Color(0xFFE6EDF3) : const Color(0xFF24292F),
    );
    final kwColor = c.isDark ? const Color(0xFFFF7B72) : const Color(0xFFCF222E);
    final typeColor = c.isDark ? const Color(0xFF79C0FF) : const Color(0xFF0550AE);
    final fnColor = c.isDark ? const Color(0xFF56D4DD) : const Color(0xFF0A7B83);
    final strColor = c.isDark ? const Color(0xFF7EE787) : const Color(0xFF116329);
    final numColor = c.isDark ? const Color(0xFFF2CC60) : const Color(0xFF9A6700);
    final preColor = c.isDark ? const Color(0xFFFFA657) : const Color(0xFFBC4C00);
    final cmtColor = c.isDark ? const Color(0xFF8B949E) : const Color(0xFF6E7781);

    final trimmed = line.trimLeft();
    if (trimmed.startsWith('//') || trimmed.startsWith('/*') || trimmed.startsWith('*')) {
      return TextSpan(
        text: line,
        style: base.copyWith(color: cmtColor, fontStyle: FontStyle.italic),
      );
    }

    String codePart = line;
    String? inlineComment;
    final cmtIdx = line.indexOf('//');
    if (cmtIdx >= 0) {
      codePart = line.substring(0, cmtIdx);
      inlineComment = line.substring(cmtIdx);
    }

    const keywords = {
      'if', 'else', 'for', 'while', 'do', 'switch', 'case', 'default',
      'break', 'continue', 'return', 'const', 'static', 'struct', 'typedef',
      'sizeof', 'START', 'END', 'READ', 'PRINT', 'IF', 'THEN', 'ELSE', 'ENDIF',
    };
    const types = {
      'int', 'float', 'double', 'char', 'void', 'long', 'short', 'unsigned',
      'bool', 'size_t',
    };

    final tokenRegex = RegExp(
      r'(#\w+|<[a-zA-Z0-9_./]+>|"[^"]*"|' +
          r"'[^']*'|\b\d+(?:\.\d+)?\b|\b[A-Za-z_]\w*\b)",
    );

    final spans = <InlineSpan>[];
    int last = 0;
    for (final m in tokenRegex.allMatches(codePart)) {
      if (m.start > last) {
        spans.add(TextSpan(text: codePart.substring(last, m.start), style: base));
      }
      final tok = m.group(0)!;
      Color? col;
      if (tok.startsWith('#') || (tok.startsWith('<') && tok.endsWith('>'))) {
        col = preColor;
      } else if (tok.startsWith('"') || tok.startsWith("'")) {
        col = strColor;
      } else if (RegExp(r'^\d').hasMatch(tok)) {
        col = numColor;
      } else if (keywords.contains(tok)) {
        col = kwColor;
      } else if (types.contains(tok)) {
        col = typeColor;
      } else if (m.end < codePart.length && codePart[m.end] == '(') {
        col = fnColor;
      }
      spans.add(TextSpan(
        text: tok,
        style: col != null ? base.copyWith(color: col) : base,
      ));
      last = m.end;
    }
    if (last < codePart.length) {
      spans.add(TextSpan(text: codePart.substring(last), style: base));
    }
    if (inlineComment != null) {
      spans.add(TextSpan(
        text: inlineComment,
        style: base.copyWith(color: cmtColor, fontStyle: FontStyle.italic),
      ));
    }
    return TextSpan(children: spans, style: base);
  }
}

