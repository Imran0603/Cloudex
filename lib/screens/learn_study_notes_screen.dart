import 'dart:async';
import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/quiz_learning_model.dart';
import '../services/btx_package_service.dart';
import '../services/learn_intelligence_engine.dart';
import '../services/learn_service.dart';
import '../theme/learn_design_system.dart';
import '../widgets/formatted_study_text.dart';
import '../widgets/learn_ai_teacher_sheet.dart';
import '../widgets/learn_diagram_canvas.dart';
import '../widgets/safe_svg_renderer.dart';
import 'learn_video_lesson_screen.dart';

/// Structured Study Notes Viewer (Task 6 / Section 7).
/// Supports headings, subheadings, paragraphs, bullet & numbered lists,
/// diagrams, tables, mathematical equations, code snippets, callouts,
/// definitions, key takeaways, summary sections, reading progress, bookmarking,
/// text search, and Previous / Next Chapter navigation.
class LearnStudyNotesScreen extends StatefulWidget {
  final LearningTopic course;
  final int initialChapterIndex;
  final int? initialSubtopicIndex;

  const LearnStudyNotesScreen({
    super.key,
    required this.course,
    required this.initialChapterIndex,
    this.initialSubtopicIndex,
  });

  @override
  State<LearnStudyNotesScreen> createState() => _LearnStudyNotesScreenState();
}

class _LearnStudyNotesScreenState extends State<LearnStudyNotesScreen> {
  late int _chapterIndex;
  late int _subtopicIndex;
  String? _selectedMiniTag; // null = All mini-subtopics, e.g. '1.1.1' = focus only 1.1.1 & its children
  int _draftContentFilter = 0; // 0: All, 1: Notes, 2: Formula, 3: Visual, 4: Cheatsheet
  bool _audioPlaying = false;
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _searchController = TextEditingController();
  bool _showSearchBar = false;
  String _searchQuery = '';
  double _scrollProgress = 0.15;
  Timer? _studyTimer;
  int _sessionSeconds = 0;
  final Set<String> _expandedBlockIds = {};
  final Map<String, GlobalKey> _blockKeys = {};

  List<LearnChapter> get _chapters => widget.course.effectiveChapters;
  LearnChapter get _chapter =>
      _chapters[_chapterIndex.clamp(0, _chapters.length - 1)];

  @override
  void initState() {
    super.initState();
    _chapterIndex = widget.initialChapterIndex.clamp(0, _chapters.length - 1);
    _subtopicIndex = (widget.initialSubtopicIndex ?? 0).clamp(0, 99);
    final saved = LearnService.instance.readingProgressForChapter(_chapter.id);
    _scrollProgress = saved > 0.15 ? saved : 0.15;

    LearnService.instance.recordCourseAccess(
      widget.course.id,
      chapterId: _chapter.id,
      activityType: 'notes',
    );
    LearnService.instance.updateChapterReadingProgress(
      widget.course.id,
      _chapter.id,
      _scrollProgress,
    );
    LearnIntelligenceEngine.instance.ensureLoaded().then((_) {
      LearnIntelligenceEngine.instance.markSubtopicViewed(
        '${_chapter.id}::sub_${_subtopicIndex + 1}',
      );
    });

    _scrollController.addListener(_onScroll);
    _studyTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      _sessionSeconds += 15;
      LearnService.instance.addStudyTimeSeconds(15);
    });
  }

  @override
  void dispose() {
    _studyTimer?.cancel();
    if (_sessionSeconds < 15) {
      LearnService.instance.addStudyTimeSeconds(5);
    }
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final maxExtent = _scrollController.position.maxScrollExtent;
    final current = _scrollController.offset;
    final ratio = maxExtent <= 20
        ? 1.0
        : ((current / maxExtent) * 0.85 + 0.15).clamp(0.15, 1.0);
    if ((ratio - _scrollProgress).abs() >= 0.04) {
      setState(() => _scrollProgress = ratio);
      LearnService.instance.updateChapterReadingProgress(
        widget.course.id,
        _chapter.id,
        ratio,
      );
    }
  }

  void _switchChapter(int newIndex) {
    if (newIndex < 0 || newIndex >= _chapters.length) return;
    HapticFeedback.selectionClick();
    setState(() {
      _chapterIndex = newIndex;
      final saved =
          LearnService.instance.readingProgressForChapter(_chapter.id);
      _scrollProgress = saved > 0.15 ? saved : 0.15;
    });
    LearnService.instance.recordCourseAccess(
      widget.course.id,
      chapterId: _chapter.id,
      activityType: 'notes',
    );
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
  }

  Future<void> _markCompletedAndContinue() async {
    HapticFeedback.mediumImpact();
    await LearnService.instance.updateChapterReadingProgress(
      widget.course.id,
      _chapter.id,
      1.0,
    );
    if (!mounted) return;
    setState(() => _scrollProgress = 1.0);
    if (_chapterIndex + 1 < _chapters.length) {
      _switchChapter(_chapterIndex + 1);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Chapter reading completed (+20 XP).'),
        ),
      );
    }
  }

  List<StudyNoteBlock> get _blocks {
    final raw = _chapter.noteBlocks;
    if (raw.isNotEmpty) return raw;
    return [
      StudyNoteBlock(
        id: 'auto_h1',
        type: StudyNoteBlockType.heading,
        title: _chapter.title,
        content: _chapter.description.isNotEmpty
            ? _chapter.description
            : widget.course.summary,
      ),
      if (widget.course.keyNotes.isNotEmpty)
        StudyNoteBlock(
          id: 'auto_bullets',
          type: StudyNoteBlockType.bulletList,
          title: 'Key Concepts & Principles',
          items: widget.course.keyNotes,
        ),
    ];
  }

  bool _blockMatchesSearch(StudyNoteBlock b) {
    if (_searchQuery.trim().isEmpty) return true;
    final q = _searchQuery.trim().toLowerCase();
    final lang = LearnService.instance.langCode;
    if (b.localizedTitle(lang).toLowerCase().contains(q)) return true;
    if (b.localizedContent(lang).toLowerCase().contains(q)) return true;
    for (final item in b.localizedItems(lang)) {
      if (item.toLowerCase().contains(q)) return true;
    }
    for (final row in b.tableRows) {
      for (final cell in row) {
        if (cell.toLowerCase().contains(q)) return true;
      }
    }
    return false;
  }

  void _showChapterOutlineSheet(BuildContext context, LearnColors c) {
    HapticFeedback.selectionClick();
    final learn = LearnService.instance;
    final lang = learn.langCode;
    final isMs = learn.preferredLanguage == LearnLanguage.ms;
    final chNum = (_chapterIndex > 0 && _chapter.number <= 1)
        ? (_chapterIndex + 1)
        : (_chapter.number > 0 ? _chapter.number : _chapterIndex + 1);
    final subs = _chapter.localizedSubtopics(lang);

    // Build nested outline: Level 2 (1.1), Level 3 (1.1.1), Level 4 (1.1.1.1)
    final outline = <({
      String code,
      String title,
      int depth,
      int subIndex,
      String? blockId,
    })>[];

    for (int s = 0; s < subs.length; s++) {
      final subCode = '$chNum.${s + 1}';
      outline.add((
        code: subCode,
        title: subs[s],
        depth: 2,
        subIndex: s,
        blockId: null,
      ));
      final seenTags = <String>{};
      for (final b in _chapter.noteBlocks) {
        final tag = (b.stepTag ?? '').trim();
        if (!tag.startsWith('$subCode.')) continue;
        final rawTitle = b.localizedTitle(lang).trim();
        if (rawTitle.isEmpty) continue;
        if (!seenTags.add('$tag|$rawTitle')) continue;
        final clean = rawTitle
            .replaceFirst(RegExp(r'^\d+(?:\.\d+)+\s*'), '')
            .trim();
        final depth = tag.split('.').where((e) => e.isNotEmpty).length;
        outline.add((
          code: tag,
          title: clean.isNotEmpty ? clean : rawTitle,
          depth: depth,
          subIndex: s,
          blockId: b.id,
        ));
      }
    }

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: c.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.72,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 10),
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: c.border,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 10),
                child: Text(
                  isMs
                      ? 'Isi Kandungan · Bab $chNum'
                      : 'Table of Contents · Ch $chNum',
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Divider(color: c.divider, height: 1),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
                  itemCount: outline.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 2),
                  itemBuilder: (_, idx) {
                    final item = outline[idx];
                    final isActiveSub = item.subIndex == _subtopicIndex &&
                        item.depth == 2;
                    final indent = item.depth == 2
                        ? 0.0
                        : item.depth == 3
                            ? 16.0
                            : 32.0;
                    return InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        Navigator.of(ctx).pop();
                        setState(() => _subtopicIndex = item.subIndex);
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (item.blockId != null) {
                            final key = _blockKeys[item.blockId!];
                            if (key?.currentContext != null) {
                              Scrollable.ensureVisible(
                                key!.currentContext!,
                                duration: const Duration(milliseconds: 320),
                                curve: Curves.easeOutCubic,
                                alignment: 0.08,
                              );
                              return;
                            }
                          }
                          if (_scrollController.hasClients) {
                            _scrollController.animateTo(
                              0,
                              duration: const Duration(milliseconds: 240),
                              curve: Curves.easeOutCubic,
                            );
                          }
                        });
                      },
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(indent + 6, 8, 6, 8),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Text(
                              item.code,
                              style: TextStyle(
                                color: item.depth == 2
                                    ? c.primary
                                    : item.depth == 3
                                        ? c.textPrimary
                                        : c.textMuted,
                                fontSize: item.depth == 2 ? 12.2 : 11.2,
                                fontWeight: item.depth <= 3
                                    ? FontWeight.w800
                                    : FontWeight.w600,
                                fontFeatures: const [
                                  FontFeature.tabularFigures()
                                ],
                              ),
                            ),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Text(
                                item.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: isActiveSub
                                      ? c.primary
                                      : (item.depth == 2
                                          ? c.textPrimary
                                          : c.textSecondary),
                                  fontSize: item.depth == 2
                                      ? 13.5
                                      : item.depth == 3
                                          ? 12.6
                                          : 12.0,
                                  fontWeight: item.depth == 2
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showReadingSettingsSheet(BuildContext context, LearnColors c) {
    if (c.glassSkeuoDraft) {
      showModalBottomSheet<void>(
        context: context,
        backgroundColor: Colors.transparent,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setModalState) {
            final learn = LearnService.instance;
            final isMs = learn.preferredLanguage == LearnLanguage.ms;
            final bookmarked = learn.isChapterBookmarked(_chapter.id);

            Widget miniSegment<T>({
              required List<({T value, String label})> items,
              required T current,
              required Future<void> Function(T v) onPick,
            }) {
              return Container(
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  color: c.surfaceSecondary,
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(color: c.border.withValues(alpha: 0.75)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final item in items)
                      GestureDetector(
                        onTap: () async {
                          HapticFeedback.selectionClick();
                          await onPick(item.value);
                          setModalState(() {});
                          if (mounted) setState(() {});
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: current == item.value
                                ? c.surfaceElevated
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(7),
                            border: current == item.value
                                ? Border.all(color: c.border)
                                : null,
                          ),
                          child: Text(
                            item.label,
                            style: TextStyle(
                              color: current == item.value
                                  ? c.textPrimary
                                  : c.textMuted,
                              fontSize: 11.8,
                              fontWeight: current == item.value
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              );
            }

            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                  decoration: BoxDecoration(
                    color: c.surface,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: c.border),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 32,
                        height: 3.5,
                        decoration: BoxDecoration(
                          color: c.border,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                      const SizedBox(height: 10),
                      // Row 1: Bookmark
                      InkWell(
                        borderRadius: BorderRadius.circular(9),
                        onTap: () async {
                          HapticFeedback.selectionClick();
                          await learn.toggleBookmarkChapter(_chapter.id);
                          setModalState(() {});
                          if (mounted) setState(() {});
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 7),
                          child: Row(
                            children: [
                              Icon(
                                bookmarked
                                    ? CupertinoIcons.bookmark_fill
                                    : CupertinoIcons.bookmark,
                                size: 16,
                                color: bookmarked ? c.primary : c.textSecondary,
                              ),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Text(
                                  bookmarked
                                      ? (isMs ? 'Bab Ditanda' : 'Bookmarked')
                                      : (isMs ? 'Tanda Bab Ini' : 'Bookmark Chapter'),
                                  style: TextStyle(
                                    color: c.textPrimary,
                                    fontSize: 13.2,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              Text(
                                bookmarked ? 'On' : 'Off',
                                style: TextStyle(
                                  color: bookmarked ? c.primary : c.textMuted,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      Divider(color: c.divider, height: 10),
                      // Row 2: Explanation Level
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Row(
                          children: [
                            Text(
                              isMs ? 'Tahap' : 'Detail',
                              style: TextStyle(
                                color: c.textSecondary,
                                fontSize: 12.8,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const Spacer(),
                            miniSegment<LearnExplanationLevel>(
                              current: learn.explanationLevel,
                              items: [
                                (
                                  value: LearnExplanationLevel.simple,
                                  label: isMs ? 'Mudah' : 'Simple'
                                ),
                                (
                                  value: LearnExplanationLevel.standard,
                                  label: isMs ? 'Biasa' : 'Std'
                                ),
                                (
                                  value: LearnExplanationLevel.detailed,
                                  label: isMs ? 'Penuh' : 'Full'
                                ),
                              ],
                              onPick: learn.setExplanationLevel,
                            ),
                          ],
                        ),
                      ),
                      // Row 4: Text Size
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Row(
                          children: [
                            Text(
                              isMs ? 'Teks' : 'Text',
                              style: TextStyle(
                                color: c.textSecondary,
                                fontSize: 12.8,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const Spacer(),
                            miniSegment<LearnTextScalePreset>(
                              current: learn.textScalePreset,
                              items: const [
                                (value: LearnTextScalePreset.small, label: 'A-'),
                                (value: LearnTextScalePreset.standard, label: 'A'),
                                (value: LearnTextScalePreset.large, label: 'A+'),
                              ],
                              onPick: learn.setTextScalePreset,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      );
      return;
    }

    showModalBottomSheet(
      context: context,
      backgroundColor: c.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final learn = LearnService.instance;
            final isMs = learn.preferredLanguage == LearnLanguage.ms;
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isMs ? 'Tetapan Bacaan' : 'Reading Preferences',
                      style: LearnTypography.sectionTitle(c),
                    ),
                    const SizedBox(height: 12),
                    GestureDetector(
                      onTap: () async {
                        HapticFeedback.selectionClick();
                        await learn.toggleBookmarkChapter(_chapter.id);
                        setModalState(() {});
                        if (mounted) setState(() {});
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: c.surfaceSecondary,
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(color: c.border),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              learn.isChapterBookmarked(_chapter.id)
                                  ? CupertinoIcons.bookmark_fill
                                  : CupertinoIcons.bookmark,
                              size: 16,
                              color: learn.isChapterBookmarked(_chapter.id)
                                  ? c.primary
                                  : c.textSecondary,
                            ),
                            const SizedBox(width: 9),
                            Text(
                              learn.isChapterBookmarked(_chapter.id)
                                  ? (isMs ? 'Bab Ditanda (Bookmark)' : 'Chapter Bookmarked')
                                  : (isMs ? 'Tanda Bab Ini (Bookmark)' : 'Bookmark This Chapter'),
                              style: TextStyle(
                                color: c.textPrimary,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      isMs ? 'Bahasa Kandungan' : 'Content Language',
                      style: LearnTypography.overline(c),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: _prefChip(
                            c: c,
                            label: 'English (EN)',
                            selected: learn.preferredLanguage == LearnLanguage.en,
                            onTap: () async {
                              await learn.setPreferredLanguage(LearnLanguage.en);
                              setModalState(() {});
                              if (mounted) setState(() {});
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _prefChip(
                            c: c,
                            label: 'Bahasa Melayu (MS)',
                            selected: learn.preferredLanguage == LearnLanguage.ms,
                            onTap: () async {
                              await learn.setPreferredLanguage(LearnLanguage.ms);
                              setModalState(() {});
                              if (mounted) setState(() {});
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text(
                      isMs ? 'Tahap Penerangan' : 'Explanation Level',
                      style: LearnTypography.overline(c),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        for (final lvl in LearnExplanationLevel.values) ...[
                          Expanded(
                            child: _prefChip(
                              c: c,
                              label: switch (lvl) {
                                LearnExplanationLevel.simple =>
                                  isMs ? 'Mudah' : 'Simple',
                                LearnExplanationLevel.standard =>
                                  isMs ? 'Biasa' : 'Standard',
                                LearnExplanationLevel.detailed =>
                                  isMs ? 'Terperinci' : 'Detailed',
                              },
                              selected: learn.explanationLevel == lvl,
                              onTap: () async {
                                await learn.setExplanationLevel(lvl);
                                setModalState(() {});
                                if (mounted) setState(() {});
                              },
                            ),
                          ),
                          if (lvl != LearnExplanationLevel.values.last)
                            const SizedBox(width: 8),
                        ],
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text(
                      isMs ? 'Saiz Teks' : 'Text Size',
                      style: LearnTypography.overline(c),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        for (final sz in LearnTextScalePreset.values) ...[
                          Expanded(
                            child: _prefChip(
                              c: c,
                              label: switch (sz) {
                                LearnTextScalePreset.small =>
                                  isMs ? 'Kecil' : 'Small',
                                LearnTextScalePreset.standard =>
                                  isMs ? 'Asal' : 'Default',
                                LearnTextScalePreset.large =>
                                  isMs ? 'Besar' : 'Large',
                              },
                              selected: learn.textScalePreset == sz,
                              onTap: () async {
                                await learn.setTextScalePreset(sz);
                                setModalState(() {});
                                if (mounted) setState(() {});
                              },
                            ),
                          ),
                          if (sz != LearnTextScalePreset.values.last)
                            const SizedBox(width: 8),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _prefChip({
    required LearnColors c,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        decoration: BoxDecoration(
          color: selected ? c.accentSoft : c.surfaceSecondary,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? c.accent : c.border,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Center(
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? c.accent : c.textPrimary,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final learn = LearnService.instance;
    final lang = learn.langCode;
    final isMs = learn.preferredLanguage == LearnLanguage.ms;
    final scale = learn.textScaleMultiplier;
    final isBookmarked = learn.isChapterBookmarked(_chapter.id);
    final filteredBlocks = _blocks.where(_blockMatchesSearch).toList();
    final progressPct = (_scrollProgress * 100).round();
    final chNum = (_chapterIndex > 0 && _chapter.number <= 1)
        ? (_chapterIndex + 1)
        : (_chapter.number > 0 ? _chapter.number : _chapterIndex + 1);

    return Scaffold(
      backgroundColor: c.background,
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'learn_ai_teacher_fab',
        backgroundColor: c.accent,
        foregroundColor: Colors.white,
        icon: const Icon(CupertinoIcons.sparkles, size: 18),
        label: Text(
          isMs ? 'Tanya AI Cikgu' : 'Ask AI Teacher',
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
        ),
        onPressed: () {
          final snippet = _chapter.noteBlocks
              .take(8)
              .map((b) => '${b.localizedTitle(lang)}: ${b.localizedContent(lang)}')
              .join('\n\n');
          LearnAiTeacherSheet.show(
            context,
            courseTitle: widget.course.localizedTitle(lang),
            chapterTitle: _chapter.localizedTitle(lang),
            subtopicTitle: _chapter.localizedSubtopics(lang).isNotEmpty
                ? _chapter.localizedSubtopics(lang)[
                    _subtopicIndex.clamp(0, _chapter.localizedSubtopics(lang).length - 1)]
                : _chapter.localizedTitle(lang),
            sourceContext: snippet.length > 3500
                ? snippet.substring(0, 3500)
                : snippet,
            langCode: lang,
          );
        },
      ),
      appBar: CupertinoNavigationBar(
        backgroundColor: c.glassSkeuoDraft
            ? c.background.withValues(alpha: 0.94)
            : c.surface.withValues(alpha: 0.92),
        border: c.glassSkeuoDraft
            ? null
            : Border(bottom: BorderSide(color: c.border, width: 0.7)),
        leading: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => Navigator.of(context).pop(),
          child: Icon(CupertinoIcons.back, color: c.textPrimary),
        ),
        middle: Text(
          c.glassSkeuoDraft
              ? '${widget.course.courseCode} · ${isMs ? 'Bab' : 'Ch'} $chNum'
              : (isMs ? 'Nota Pengajian' : 'Study Notes'),
          style: TextStyle(
            color: c.textPrimary,
            fontWeight: FontWeight.w700,
            fontSize: 15,
          ),
        ),
        trailing: c.glassSkeuoDraft
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    onPressed: () => _showChapterOutlineSheet(context, c),
                    child: Icon(
                      CupertinoIcons.list_bullet_indent,
                      color: c.textSecondary,
                      size: 19,
                    ),
                  ),
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    onPressed: () {
                      setState(() {
                        _showSearchBar = !_showSearchBar;
                        if (!_showSearchBar) {
                          _searchController.clear();
                          _searchQuery = '';
                        }
                      });
                    },
                    child: Icon(
                      CupertinoIcons.search,
                      color: _showSearchBar ? c.primary : c.textSecondary,
                      size: 19,
                    ),
                  ),
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    onPressed: () => _showReadingSettingsSheet(context, c),
                    child: Icon(
                      CupertinoIcons.ellipsis_circle,
                      color: c.textSecondary,
                      size: 20,
                    ),
                  ),
                ],
              )
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CupertinoButton(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    onPressed: () async {
                      HapticFeedback.selectionClick();
                      await learn.setPreferredLanguage(
                        isMs ? LearnLanguage.en : LearnLanguage.ms,
                      );
                      if (mounted) setState(() {});
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(
                        color: c.accentSoft,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Text(
                        isMs ? 'MS' : 'EN',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: c.accent,
                        ),
                      ),
                    ),
                  ),
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    onPressed: () => _showReadingSettingsSheet(context, c),
                    child: Icon(
                      CupertinoIcons.textformat_size,
                      color: c.textPrimary,
                      size: 19,
                    ),
                  ),
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    onPressed: () {
                      setState(() {
                        _showSearchBar = !_showSearchBar;
                        if (!_showSearchBar) {
                          _searchController.clear();
                          _searchQuery = '';
                        }
                      });
                    },
                    child: Icon(
                      CupertinoIcons.search,
                      color: _showSearchBar ? c.accent : c.textPrimary,
                      size: 20,
                    ),
                  ),
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    onPressed: () async {
                      HapticFeedback.selectionClick();
                      await learn.toggleBookmarkChapter(_chapter.id);
                      if (mounted) setState(() {});
                    },
                    child: Icon(
                      isBookmarked
                          ? CupertinoIcons.bookmark_fill
                          : CupertinoIcons.bookmark,
                      color: isBookmarked ? c.accent : c.textPrimary,
                      size: 20,
                    ),
                  ),
                ],
              ),
      ),
      body: Column(
        children: [
          // Reading Progress Bar Header
          if (c.glassSkeuoDraft)
            LinearProgressIndicator(
              value: _scrollProgress,
              minHeight: 2,
              backgroundColor: c.divider.withValues(alpha: 0.45),
              valueColor: AlwaysStoppedAnimation<Color>(c.primary),
            )
          else
            Container(
              color: c.surface,
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${widget.course.title} • Chapter ${_chapter.number} of ${_chapters.length}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: LearnTypography.caption(c),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        '$progressPct% read',
                        style: TextStyle(
                          color: c.accent,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: LinearProgressIndicator(
                      value: _scrollProgress,
                      minHeight: 4,
                      backgroundColor: c.surfaceSecondary,
                      valueColor: AlwaysStoppedAnimation<Color>(c.accent),
                    ),
                  ),
                ],
              ),
            ),

          // Optional Search Bar
          if (_showSearchBar)
            Container(
              color: c.glassSkeuoDraft ? c.background : c.surface,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
              child: CupertinoSearchTextField(
                controller: _searchController,
                placeholder: 'Search within chapter notes, formulas, or terms...',
                style: TextStyle(color: c.textPrimary, fontSize: 14),
                onChanged: (val) => setState(() => _searchQuery = val),
              ),
            ),

          if (!c.glassSkeuoDraft) Divider(color: c.divider, height: 1),

          // Main Long-Form Editorial Content
          Expanded(
            child: ListView(
              controller: _scrollController,
              physics: const BouncingScrollPhysics(),
              padding: LearnResponsive.horizontalPadding(context)
                  .copyWith(top: 24, bottom: 100),
              children: [
                // Draft Mode: Subtopic-by-Subtopic Switcher (strictly inside this Chapter, never jumps to Ch 2)
                if (c.glassSkeuoDraft) ...[
                  () {
                    final rawSubs = _chapter.localizedSubtopics(lang);
                    final subs = rawSubs.isNotEmpty
                        ? rawSubs
                        : _chapter.description
                            .split(RegExp(r'[,;\n]'))
                            .map((e) => e.trim())
                            .where((e) => e.isNotEmpty)
                            .toList();
                    final chNum = (_chapterIndex > 0 && _chapter.number <= 1)
                        ? (_chapterIndex + 1)
                        : (_chapter.number > 0 ? _chapter.number : _chapterIndex + 1);
                    final safeSubIdx = subs.isEmpty
                        ? 0
                        : _subtopicIndex.clamp(0, subs.length - 1);
                    final activeSubTitle = subs.isNotEmpty
                        ? subs[safeSubIdx]
                        : _chapter.localizedTitle(lang);

                    // Match arbitrary hierarchical depth: 4.1, 4.1.1, or fallback suffix .1
                    final subCode = '$chNum.${safeSubIdx + 1}';
                    final taggedMatches = filteredBlocks.where((b) {
                      final tag = (b.stepTag ?? '').trim();
                      if (tag.isEmpty) return false;
                      return tag == subCode ||
                          tag.startsWith('$subCode.') ||
                          RegExp('^\\d+\\.${safeSubIdx + 1}(?:\\.|\$)')
                              .hasMatch(tag);
                    }).toList();
                    List<StudyNoteBlock> baseSubBlocks = filteredBlocks;
                    if (_searchQuery.trim().isEmpty) {
                      if (taggedMatches.isNotEmpty) {
                        baseSubBlocks = taggedMatches;
                      } else if (subs.length > 1 &&
                          filteredBlocks.length >= subs.length) {
                        final total = filteredBlocks.length;
                        final start = ((safeSubIdx * total) / subs.length)
                            .floor()
                            .clamp(0, total - 1);
                        final end = (((safeSubIdx + 1) * total) / subs.length)
                            .ceil()
                            .clamp(start + 1, total);
                        if (start < end) {
                          baseSubBlocks = filteredBlocks.sublist(start, end);
                        }
                      }
                    }

                    // Pure textbook mode: full explanation for this subtopic (Formula, Cheatsheet, Video, Audio are separated)
                    List<StudyNoteBlock> subBlocks = baseSubBlocks;

                    // Apply Detail level from ⋯ menu (Simple = concise essentials + always keep Level 3 section intros like 1.1.1!)
                    if (learn.explanationLevel == LearnExplanationLevel.simple) {
                      final seenLvl3 = <String>{};
                      final concise = subBlocks.where((b) {
                        final tag = (b.stepTag ?? '').trim();
                        final parts = tag.split('.').where((e) => e.isNotEmpty).toList();
                        final isFirstOfLvl3 = parts.length == 3 && seenLvl3.add(tag);
                        return isFirstOfLvl3 ||
                            b.type == StudyNoteBlockType.heading ||
                            b.type == StudyNoteBlockType.subheading ||
                            b.type == StudyNoteBlockType.equation ||
                            b.type == StudyNoteBlockType.definition ||
                            b.type == StudyNoteBlockType.calloutHighlight ||
                            b.type == StudyNoteBlockType.image ||
                            b.type == StudyNoteBlockType.diagram ||
                            b.type == StudyNoteBlockType.keyTakeaways ||
                            b.type == StudyNoteBlockType.summary;
                      }).toList();
                      if (concise.isNotEmpty) {
                        subBlocks = concise;
                      }
                    }

                    final cleanChapterName = _chapter
                        .localizedTitle(lang)
                        .replaceFirst(
                          RegExp(r'^(Ch|Chapter|Bab)\s*\d+\s*[:\-\.]?\s*',
                              caseSensitive: false),
                          '',
                        )
                        .trim();

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (subs.length > 1) ...[
                          SizedBox(
                            height: 34,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: subs.length,
                              separatorBuilder: (_, __) => const SizedBox(width: 7),
                              itemBuilder: (_, idx) {
                                final active = idx == safeSubIdx;
                                return GestureDetector(
                                  onTap: () {
                                    HapticFeedback.selectionClick();
                                    setState(() {
                                      _subtopicIndex = idx;
                                      _selectedMiniTag = null;
                                      _draftContentFilter = 0;
                                    });
                                    if (_scrollController.hasClients) {
                                      _scrollController.jumpTo(0);
                                    }
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 11),
                                    decoration: BoxDecoration(
                                      color: active ? c.primary : c.surface,
                                      borderRadius: BorderRadius.circular(9),
                                      border: Border.all(
                                        color: active ? c.primary : c.border,
                                      ),
                                    ),
                                    child: Center(
                                      child: Text(
                                        '$chNum.${idx + 1}',
                                        style: TextStyle(
                                          color: active ? c.onPrimary : c.textSecondary,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w800,
                                          fontFeatures: const [FontFeature.tabularFigures()],
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                          const SizedBox(height: 18),
                        ],
                        // Clean Textbook Header (Chapter + Subtopic number + Title + Hairline Rule)
                        Text(
                          '${isMs ? 'BAB' : 'CHAPTER'} $chNum · ${isMs ? 'SUBTOPIK' : 'SUBTOPIC'} $chNum.${safeSubIdx + 1}',
                          style: TextStyle(
                            color: c.primary,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.7,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          activeSubTitle,
                          style: LearnTypography.largeTitle(c).copyWith(
                            fontSize: 23.5 * scale,
                            height: 1.22,
                            letterSpacing: -0.35,
                          ),
                        ),
                        if (cleanChapterName.isNotEmpty &&
                            cleanChapterName.toLowerCase() !=
                                activeSubTitle.toLowerCase()) ...[
                          const SizedBox(height: 5),
                          Text(
                            cleanChapterName,
                            style: TextStyle(
                              color: c.textMuted,
                              fontSize: 13 * scale,
                              fontWeight: FontWeight.w500,
                              height: 1.35,
                            ),
                          ),
                        ],
                        // Extract distinct Level 3 mini-subtopics (1.1.1, 1.1.2, 1.1.3...) for calm focused reading
                        ...() {
                          final miniTags = <String>[];
                          for (final b in subBlocks) {
                            final tag = (b.stepTag ?? '').trim();
                            final parts = tag
                                .split('.')
                                .where((e) => e.isNotEmpty)
                                .toList();
                            if (parts.length >= 3) {
                              final lvl3 = parts.take(3).join('.');
                              if (!miniTags.contains(lvl3)) {
                                miniTags.add(lvl3);
                              }
                            }
                          }
                          final activeMini = (_selectedMiniTag != null &&
                                  miniTags.contains(_selectedMiniTag))
                              ? _selectedMiniTag
                              : null;
                          final displayedBlocks = activeMini == null
                              ? subBlocks
                              : subBlocks.where((b) {
                                  final tag = (b.stepTag ?? '').trim();
                                  return tag == activeMini ||
                                      tag.startsWith('$activeMini.');
                                }).toList();

                          String? lvl3Of(StudyNoteBlock b) {
                            final tag = (b.stepTag ?? '').trim();
                            final parts = tag
                                .split('.')
                                .where((e) => e.isNotEmpty)
                                .toList();
                            return parts.length >= 3
                                ? parts.take(3).join('.')
                                : null;
                          }

                          return <Widget>[
                            if (miniTags.length >= 2) ...[
                              const SizedBox(height: 14),
                              SizedBox(
                                height: 30,
                                child: ListView.separated(
                                  scrollDirection: Axis.horizontal,
                                  itemCount: miniTags.length + 1,
                                  separatorBuilder: (_, __) =>
                                      const SizedBox(width: 7),
                                  itemBuilder: (_, mIdx) {
                                    final isAll = mIdx == 0;
                                    final tag =
                                        isAll ? null : miniTags[mIdx - 1];
                                    final active = activeMini == tag;
                                    return GestureDetector(
                                      onTap: () {
                                        HapticFeedback.selectionClick();
                                        setState(() => _selectedMiniTag = tag);
                                      },
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                        ),
                                        decoration: BoxDecoration(
                                          color: active
                                              ? c.primarySoft
                                              : c.surface,
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          border: Border.all(
                                            color: active
                                                ? c.primary
                                                : c.border,
                                          ),
                                        ),
                                        child: Center(
                                          child: Text(
                                            isAll
                                                ? (isMs ? 'Semua' : 'All')
                                                : tag!,
                                            style: TextStyle(
                                              color: active
                                                  ? c.primary
                                                  : c.textSecondary,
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
                            ],
                            const SizedBox(height: 16),
                            Divider(color: c.divider, height: 1),
                            const SizedBox(height: 22),
                            if (displayedBlocks.isEmpty)
                              Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 32),
                                child: Center(
                                  child: Text(
                                    _searchQuery.trim().isNotEmpty
                                        ? 'No note sections match "$_searchQuery".'
                                        : (isMs
                                            ? 'Tiada nota untuk subtopik ini buat masa ini.'
                                            : 'No textbook notes for this subtopic yet.'),
                                    style: LearnTypography.subtitle(c),
                                  ),
                                ),
                              )
                            else
                              for (int bi = 0;
                                  bi < displayedBlocks.length;
                                  bi++) ...[
                                // Generous textbook section chapter-mark whenever a new Level 3 section starts (1.1.1, 1.1.2, 1.1.3)
                                if (lvl3Of(displayedBlocks[bi]) != null &&
                                    (bi == 0 ||
                                        lvl3Of(displayedBlocks[bi]) !=
                                            lvl3Of(displayedBlocks[bi - 1]))) ...[
                                  Padding(
                                    padding: EdgeInsets.only(
                                      top: bi == 0 ? 4 : 18,
                                      bottom: 18,
                                    ),
                                    child: Row(
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: c.primarySoft,
                                            borderRadius:
                                                BorderRadius.circular(6),
                                          ),
                                          child: Text(
                                            lvl3Of(displayedBlocks[bi])!,
                                            style: TextStyle(
                                              color: c.primary,
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w800,
                                              letterSpacing: 0.3,
                                              fontFeatures: const [
                                                FontFeature.tabularFigures()
                                              ],
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Divider(
                                            color: c.border.withValues(
                                              alpha: 0.7,
                                            ),
                                            thickness: 1.0,
                                            height: 1,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                                () {
                                  final block = displayedBlocks[bi];
                                  final tag = (block.stepTag ?? '').trim();
                                  final depth = tag.isEmpty
                                      ? 2
                                      : tag
                                          .split('.')
                                          .where((s) => s.isNotEmpty)
                                          .length;
                                  final blockKey = _blockKeys.putIfAbsent(
                                    block.id,
                                    () => GlobalKey(),
                                  );
                                  final contentWidget =
                                      _buildNoteBlock(block, c);
                                  if (depth >= 4) {
                                    return Padding(
                                      key: blockKey,
                                      padding: const EdgeInsets.only(
                                        left: 14,
                                        top: 4,
                                        bottom: 4,
                                      ),
                                      child: contentWidget,
                                    );
                                  }
                                  return KeyedSubtree(
                                    key: blockKey,
                                    child: contentWidget,
                                  );
                                }(),
                                const SizedBox(height: 28),
                              ],
                          ];
                        }(),
                        const SizedBox(height: 14),
                        // Subtopic-by-Subtopic Navigation Bar (NO Next Chapter!)
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: c.textPrimary,
                                  side: BorderSide(color: c.border),
                                  padding: const EdgeInsets.symmetric(vertical: 13),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(13),
                                  ),
                                ),
                                onPressed: safeSubIdx > 0
                                    ? () {
                                        HapticFeedback.selectionClick();
                                        setState(() => _subtopicIndex = safeSubIdx - 1);
                                        if (_scrollController.hasClients) {
                                          _scrollController.jumpTo(0);
                                        }
                                      }
                                    : null,
                                icon: const Icon(CupertinoIcons.chevron_back, size: 15),
                                label: Text(
                                  safeSubIdx > 0
                                      ? '$chNum.$safeSubIdx'
                                      : (isMs ? 'Sebelum' : 'Previous'),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: safeSubIdx + 1 < subs.length
                                  ? FilledButton.icon(
                                      style: FilledButton.styleFrom(
                                        backgroundColor: c.primary,
                                        foregroundColor: c.onPrimary,
                                        padding: const EdgeInsets.symmetric(vertical: 13),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(13),
                                        ),
                                      ),
                                      onPressed: () {
                                        HapticFeedback.selectionClick();
                                        setState(() => _subtopicIndex = safeSubIdx + 1);
                                        if (_scrollController.hasClients) {
                                          _scrollController.jumpTo(0);
                                        }
                                      },
                                      icon: const Icon(CupertinoIcons.chevron_forward, size: 15),
                                      label: Text(
                                        '${isMs ? 'Topik' : 'Next'} $chNum.${safeSubIdx + 2}',
                                      ),
                                    )
                                  : FilledButton.icon(
                                      style: FilledButton.styleFrom(
                                        backgroundColor: c.success,
                                        foregroundColor: Colors.white,
                                        padding: const EdgeInsets.symmetric(vertical: 13),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(13),
                                        ),
                                      ),
                                      onPressed: () async {
                                        HapticFeedback.mediumImpact();
                                        await LearnService.instance
                                            .updateChapterReadingProgress(
                                          widget.course.id,
                                          _chapter.id,
                                          1.0,
                                        );
                                        if (context.mounted) {
                                          Navigator.of(context).maybePop();
                                        }
                                      },
                                      icon: const Icon(CupertinoIcons.checkmark_alt, size: 16),
                                      label: Text(isMs ? 'Tamat Bab $chNum' : 'Finish Ch $chNum'),
                                    ),
                            ),
                          ],
                        ),
                      ],
                    );
                  }(),
                ] else ...[
                // Chapter Meta Badges
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    LearnPillBadge(
                      label: 'Chapter ${_chapter.number}',
                      icon: CupertinoIcons.book,
                    ),
                    if (_chapter.academicYear != null)
                      LearnPillBadge(
                        label: _chapter.academicYear!,
                        color: c.textSecondary,
                        backgroundColor: c.surfaceSecondary,
                      ),
                    if (_chapter.semester != null)
                      LearnPillBadge(
                        label: _chapter.semester!,
                        color: c.textSecondary,
                        backgroundColor: c.surfaceSecondary,
                      ),
                    LearnPillBadge(
                      label: _chapter.estimatedDuration,
                      icon: CupertinoIcons.clock,
                      color: c.textSecondary,
                      backgroundColor: c.surfaceSecondary,
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                Text(
                  _chapter.localizedTitle(lang),
                  style: LearnTypography.largeTitle(c).copyWith(
                    fontSize: 28 * scale,
                    height: 1.2,
                  ),
                ),
                if (_chapter.localizedDescription(lang).isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    _chapter.localizedDescription(lang),
                    style: LearnTypography.subtitle(c).copyWith(
                      fontSize: 15.5 * scale,
                      height: 1.5,
                    ),
                  ),
                ],
                const SizedBox(height: 20),
                Divider(color: c.divider, height: 1),
                const SizedBox(height: 22),

                if (filteredBlocks.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 40),
                    child: Center(
                      child: Text(
                        'No note sections match "$_searchQuery".',
                        style: LearnTypography.subtitle(c),
                      ),
                    ),
                  )
                else
                  for (final block in filteredBlocks) ...[
                    _buildNoteBlock(block, c),
                    const SizedBox(height: 22),
                  ],

                const SizedBox(height: 12),

                // Mark as Completed Button
                SizedBox(
                  width: double.infinity,
                  child: CupertinoButton(
                    color: c.accent,
                    borderRadius: BorderRadius.circular(14),
                    padding: const EdgeInsets.symmetric(vertical: 15),
                    onPressed: _markCompletedAndContinue,
                    child: Text(
                      _scrollProgress >= 0.99
                          ? 'Reading Completed ✓'
                          : 'Mark Notes as Read (+20 XP)',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 24),

                // Previous / Next Chapter Navigation Bar
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: c.textPrimary,
                          side: BorderSide(color: c.border),
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(13),
                          ),
                        ),
                        onPressed: _chapterIndex > 0
                            ? () => _switchChapter(_chapterIndex - 1)
                            : null,
                        icon: const Icon(CupertinoIcons.chevron_back, size: 16),
                        label: const Text('Previous Chapter'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: c.textPrimary,
                          side: BorderSide(color: c.border),
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(13),
                          ),
                        ),
                        onPressed: _chapterIndex + 1 < _chapters.length
                            ? () => _switchChapter(_chapterIndex + 1)
                            : null,
                        icon:
                            const Icon(CupertinoIcons.chevron_forward, size: 16),
                        label: const Text('Next Chapter'),
                      ),
                    ),
                  ],
                ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _prettifyFormula(String raw) =>
      FormattedStudyText.prettifyOutsideMath(raw);

  TextSpan _highlightCodeLine(String line, LearnColors c, double scale) {
    final baseStyle = LearnTypography.mono(c).copyWith(
      fontSize: 13.2 * scale,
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
        style: baseStyle.copyWith(color: cmtColor, fontStyle: FontStyle.italic),
      );
    }

    final tokenRegex = RegExp(
      r'(#\s*(?:include|define|ifdef|ifndef|endif|pragma)\b)|(<[a-zA-Z0-9_./]+\.h>)|("(?:\\.|[^"\\])*")|'
      r"('(?:\\.|[^'\\])*')|(//.*$)|"
      r'\b(int|void|float|double|char|long|short|unsigned|signed|bool|struct|typedef|enum|const|static|extern|auto|register|size_t)\b|'
      r'\b(return|if|else|for|while|do|switch|case|default|break|continue|sizeof|goto|def|class|import|from|as|in|not|and|or|function|let|var|final|SELECT|FROM|WHERE|JOIN|GROUP|ORDER|BY)\b|'
      r'\b([a-zA-Z_][a-zA-Z0-9_]*)(?=\s*\()|'
      r'\b(\d+(?:\.\d+)?)\b',
    );

    final spans = <TextSpan>[];
    int last = 0;
    for (final m in tokenRegex.allMatches(line)) {
      if (m.start > last) {
        spans.add(TextSpan(text: line.substring(last, m.start), style: baseStyle));
      }
      final tok = m.group(0)!;
      Color color = baseStyle.color!;
      FontStyle? fStyle;
      FontWeight? fWeight;
      if (m.group(1) != null) {
        color = preColor;
        fWeight = FontWeight.w600;
      } else if (m.group(2) != null || m.group(3) != null || m.group(4) != null) {
        color = strColor;
      } else if (m.group(5) != null) {
        color = cmtColor;
        fStyle = FontStyle.italic;
      } else if (m.group(6) != null) {
        color = typeColor;
        fWeight = FontWeight.w600;
      } else if (m.group(7) != null) {
        color = kwColor;
        fWeight = FontWeight.w600;
      } else if (m.group(8) != null) {
        color = fnColor;
      } else if (m.group(9) != null) {
        color = numColor;
      }
      spans.add(TextSpan(
        text: tok,
        style: baseStyle.copyWith(
          color: color,
          fontStyle: fStyle,
          fontWeight: fWeight,
        ),
      ));
      last = m.end;
    }
    if (last < line.length) {
      spans.add(TextSpan(text: line.substring(last), style: baseStyle));
    }
    if (spans.isEmpty) {
      spans.add(TextSpan(text: line, style: baseStyle));
    }
    return TextSpan(children: spans);
  }

  Widget _buildNoteImageCard(String imgPath, String caption, LearnColors c) {
    Widget inner;
    if (imgPath.startsWith('http://') || imgPath.startsWith('https://')) {
      inner = Image.network(
        imgPath,
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => _imageFallbackBox(c, imgPath),
      );
    } else if (imgPath.startsWith('assets/')) {
      inner = Image.asset(
        imgPath,
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => _imageFallbackBox(c, imgPath),
      );
    } else {
      inner = FutureBuilder<File?>(
        future: BtxPackageService.resolveLocalMediaFile(
          packageId: widget.course.packageId ?? '',
          relativePath: imgPath.replaceAll('\\', '/'),
        ),
        builder: (context, snap) {
          final file = snap.data;
          if (file != null && file.existsSync()) {
            if (file.path.toLowerCase().endsWith('.svg')) {
              return SafeSvgRenderer.file(
                file,
                fit: BoxFit.contain,
                fallbackColor: c.textMuted,
              );
            }
            return Image.file(file, fit: BoxFit.contain);
          }
          return _imageFallbackBox(c, imgPath);
        },
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: c.surfaceSecondary,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GestureDetector(
            onTap: () => _openZoomableImageModal(inner, caption, c),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 140, maxHeight: 280),
              child: Container(
                color: Colors.white.withValues(alpha: c.isDark ? 0.04 : 0.7),
                padding: const EdgeInsets.all(8),
                child: inner,
              ),
            ),
          ),
          if (caption.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: c.border, width: 0.7)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      caption,
                      style: LearnTypography.caption(c).copyWith(fontSize: 12.2),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(CupertinoIcons.arrow_up_left_arrow_down_right,
                      size: 14, color: c.textMuted),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _imageFallbackBox(LearnColors c, String label) {
    return SizedBox(
      height: 140,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(CupertinoIcons.photo, color: c.textMuted, size: 28),
            const SizedBox(height: 6),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: c.textMuted, fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }

  void _openZoomableImageModal(Widget imgWidget, String caption, LearnColors c) {
    showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.9),
      builder: (ctx) => Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          leading: IconButton(
            icon: const Icon(CupertinoIcons.xmark_circle_fill, color: Colors.white),
            onPressed: () => Navigator.of(ctx).pop(),
          ),
          title: Text(
            caption.isNotEmpty ? caption : 'Rajah / Diagram',
            style: const TextStyle(color: Colors.white, fontSize: 14),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        body: Center(
          child: InteractiveViewer(
            minScale: 0.8,
            maxScale: 5.0,
            child: imgWidget,
          ),
        ),
      ),
    );
  }

  Widget _buildNoteBlock(StudyNoteBlock b, LearnColors c) {
    final learn = LearnService.instance;
    final lang = learn.langCode;
    final isMs = learn.preferredLanguage == LearnLanguage.ms;
    final scale = learn.textScaleMultiplier;
    final title = _prettifyFormula(b.localizedTitle(lang));
    final content = b.type == StudyNoteBlockType.codeSnippet
        ? b.localizedContent(lang)
        : _prettifyFormula(b.localizedContent(lang));
    final items = b.localizedItems(lang).map(_prettifyFormula).toList();
    final extraDetail = _prettifyFormula(b.localizedExtraDetail(lang) ?? '');
    final readingStyle = LearnTypography.bodyReading(c).copyWith(
      fontSize: 16.5 * scale,
      height: 1.65,
    );
    final headingStyle = LearnTypography.sectionTitle(c).copyWith(
      fontSize: 23 * scale,
      height: 1.25,
    );
    final subheadingStyle = LearnTypography.title(c).copyWith(
      fontSize: 19 * scale,
      height: 1.3,
    );

    Widget wrapExtraDetail(Widget mainWidget) {
      Widget decorated = mainWidget;
      if ((b.contentOrigin != null && b.contentOrigin!.isNotEmpty) ||
          (b.sourceReference != null && b.sourceReference!.isNotEmpty)) {
        final originMeta = switch (b.contentOrigin) {
          'source_content' => (
              isMs ? 'Bahan Sumber' : 'Source Content',
              const Color(0xFF10B981)
            ),
          'teacher_explanation' => (
              isMs ? 'Penerangan Cikgu' : 'Teacher Explanation',
              const Color(0xFF3B82F6)
            ),
          'additional_method' => (
              isMs ? 'Kaedah Alternatif' : 'Additional Method',
              const Color(0xFF8B5CF6)
            ),
          'examination_insight' => (
              isMs ? 'Tip Peperiksaan' : 'Exam Insight',
              const Color(0xFFF59E0B)
            ),
          _ => (null, c.accent),
        };
        decorated = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  if (originMeta.$1 != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 2.5),
                      decoration: BoxDecoration(
                        color: originMeta.$2.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        originMeta.$1!,
                        style: TextStyle(
                          color: originMeta.$2,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  if (b.sourceReference != null &&
                      b.sourceReference!.trim().isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 2.5),
                      decoration: BoxDecoration(
                        color: c.surface,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: c.border),
                      ),
                      child: Text(
                        b.sourceReference!,
                        style: TextStyle(
                          color: c.textSecondary,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            mainWidget,
          ],
        );
      }
      if (extraDetail.isEmpty) return decorated;
      mainWidget = decorated;
      final isDefaultExpanded =
          learn.explanationLevel == LearnExplanationLevel.detailed;
      final isExpanded = _expandedBlockIds.contains(b.id) || isDefaultExpanded;
      if (c.glassSkeuoDraft) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            mainWidget,
            const SizedBox(height: 8),
            GestureDetector(
              onTap: () {
                HapticFeedback.selectionClick();
                setState(() {
                  if (_expandedBlockIds.contains(b.id)) {
                    _expandedBlockIds.remove(b.id);
                  } else {
                    _expandedBlockIds.add(b.id);
                  }
                });
              },
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    isExpanded
                        ? CupertinoIcons.chevron_down
                        : CupertinoIcons.chevron_right,
                    size: 13,
                    color: c.textMuted,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    isMs ? 'Penerangan lanjut' : 'How it works',
                    style: TextStyle(
                      fontSize: 12.5 * scale,
                      fontWeight: FontWeight.w600,
                      color: c.textMuted,
                    ),
                  ),
                ],
              ),
            ),
            if (isExpanded) ...[
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.only(left: 12),
                decoration: BoxDecoration(
                  border: Border(
                    left: BorderSide(color: c.border, width: 1.5),
                  ),
                ),
                child: FormattedStudyText(
                  text: extraDetail,
                  baseStyle: readingStyle.copyWith(
                    fontSize: 13.8 * scale,
                    color: c.textSecondary,
                    height: 1.55,
                  ),
                  colors: c,
                ),
              ),
            ],
          ],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          mainWidget,
          const SizedBox(height: 10),
          GestureDetector(
            onTap: () {
              HapticFeedback.selectionClick();
              setState(() {
                if (_expandedBlockIds.contains(b.id)) {
                  _expandedBlockIds.remove(b.id);
                } else {
                  _expandedBlockIds.add(b.id);
                }
              });
            },
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: c.accentSoft.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: c.accent.withValues(alpha: 0.3)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        isExpanded
                            ? CupertinoIcons.chevron_up_circle_fill
                            : CupertinoIcons.chevron_down_circle,
                        size: 16,
                        color: c.accent,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          isMs
                              ? 'Ketik untuk penerangan lanjut'
                              : 'Tap to understand how it works',
                          style: TextStyle(
                            fontSize: 13.5 * scale,
                            fontWeight: FontWeight.w600,
                            color: c.accent,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (isExpanded) ...[
                    const SizedBox(height: 8),
                    FormattedStudyText(
                      text: extraDetail,
                      baseStyle: readingStyle,
                      colors: c,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      );
    }

    switch (b.type) {
      case StudyNoteBlockType.heading:
        return wrapExtraDetail(Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (b.stepTag != null && b.stepTag!.isNotEmpty) ...[
              LearnPillBadge(label: b.stepTag!, icon: CupertinoIcons.list_number),
              const SizedBox(height: 8),
            ],
            if (title.isNotEmpty) ...[
              Text(title, style: headingStyle),
              const SizedBox(height: 10),
            ],
            if (content.isNotEmpty)
              FormattedStudyText(
                text: content,
                baseStyle: readingStyle,
                colors: c,
              ),
          ],
        ));

      case StudyNoteBlockType.subheading:
        return wrapExtraDetail(Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: subheadingStyle),
            if (content.isNotEmpty) ...[
              const SizedBox(height: 6),
              FormattedStudyText(
                text: content,
                baseStyle: readingStyle,
                colors: c,
              ),
            ],
          ],
        ));

      case StudyNoteBlockType.paragraph:
        return wrapExtraDetail(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (title.isNotEmpty) ...[
                Text(title, style: subheadingStyle),
                const SizedBox(height: 8),
              ],
              FormattedStudyText(
                text: content,
                baseStyle: readingStyle,
                colors: c,
              ),
            ],
          ),
        );

      case StudyNoteBlockType.bulletList:
        return wrapExtraDetail(Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (title.isNotEmpty) ...[
              Text(title, style: subheadingStyle),
              const SizedBox(height: 10),
            ],
            for (final item in items)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: c.accent,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FormattedStudyText(
                        text: item,
                        baseStyle: readingStyle,
                        colors: c,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ));

      case StudyNoteBlockType.numberedList:
        return wrapExtraDetail(Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (title.isNotEmpty) ...[
              Text(title, style: subheadingStyle),
              const SizedBox(height: 12),
            ],
            for (int i = 0; i < items.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 24,
                      height: 24,
                      decoration: BoxDecoration(
                        color: c.accentSoft,
                        shape: BoxShape.circle,
                      ),
                      child: Center(
                        child: Text(
                          '${i + 1}',
                          style: TextStyle(
                            color: c.accent,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FormattedStudyText(
                        text: items[i],
                        baseStyle: readingStyle,
                        colors: c,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ));

      case StudyNoteBlockType.diagram:
      case StudyNoteBlockType.image:
        final imgPath = (b.imageUrl ?? '').trim();
        final captionText = (b.caption ?? '').trim().isNotEmpty
            ? _prettifyFormula(b.caption!.trim())
            : content;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (title.isNotEmpty) ...[
              Text(title, style: subheadingStyle),
              const SizedBox(height: 10),
            ],
            if (imgPath.isNotEmpty)
              _buildNoteImageCard(imgPath, captionText, c)
            else
              LearnDiagramCanvas(
                diagramType: b.diagramType ?? 'stress_strain',
                caption: captionText,
              ),
          ],
        );

      case StudyNoteBlockType.table:
        if (c.glassSkeuoDraft) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (title.isNotEmpty) ...[
                Text(
                  title,
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 15 * scale,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
              ],
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minWidth: MediaQuery.sizeOf(context).width - 40,
                  ),
                  child: Table(
                    border: TableBorder(
                      horizontalInside: BorderSide(color: c.divider, width: 0.7),
                      bottom: BorderSide(color: c.divider, width: 0.7),
                    ),
                    children: [
                      for (int r = 0; r < b.tableRows.length; r++)
                        TableRow(
                          decoration: r == 0
                              ? BoxDecoration(
                                  border: Border(
                                    bottom: BorderSide(color: c.border, width: 1.2),
                                  ),
                                )
                              : null,
                          children: [
                            for (final cell in b.tableRows[r])
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                    vertical: 10, horizontal: 8),
                                child: FormattedStudyText(
                                  text: _prettifyFormula(cell),
                                  baseStyle: TextStyle(
                                    color: r == 0 ? c.textMuted : c.textPrimary,
                                    fontSize: r == 0 ? 11.5 * scale : 13.5 * scale,
                                    fontWeight:
                                        r == 0 ? FontWeight.w700 : FontWeight.w400,
                                    letterSpacing: r == 0 ? 0.3 : 0,
                                  ),
                                  colors: c,
                                ),
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (b.title.isNotEmpty) ...[
              Text(b.title, style: LearnTypography.title(c)),
              const SizedBox(height: 10),
            ],
            Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: c.border),
              ),
              clipBehavior: Clip.antiAlias,
              child: Table(
                border: TableBorder.symmetric(
                  inside: BorderSide(color: c.divider, width: 0.8),
                ),
                children: [
                  for (int r = 0; r < b.tableRows.length; r++)
                    TableRow(
                      decoration: BoxDecoration(
                        color: r == 0 ? c.surfaceSecondary : c.surface,
                      ),
                      children: [
                        for (final cell in b.tableRows[r])
                          Padding(
                            padding: const EdgeInsets.all(11),
                            child: FormattedStudyText(
                              text: _prettifyFormula(cell),
                              baseStyle: TextStyle(
                                color: c.textPrimary,
                                fontSize: 13,
                                fontWeight: r == 0
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                              ),
                              colors: c,
                            ),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          ],
        );

      case StudyNoteBlockType.equation:
        if (c.glassSkeuoDraft) {
          return wrapExtraDetail(Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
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
                      fontSize: 11.5 * scale,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.2,
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                FormattedStudyText.buildEquationBlockContent(
                  rawContent: content,
                  colors: c,
                  readingStyle: readingStyle.copyWith(
                    fontSize: 15.5 * scale,
                    height: 1.55,
                  ),
                  equationFontSize: 18 * scale,
                ),
              ],
            ),
          ));
        }
        return wrapExtraDetail(Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          decoration: BoxDecoration(
            color: c.surfaceSecondary,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: c.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (title.isNotEmpty) ...[
                Text(
                  title.toUpperCase(),
                  style: LearnTypography.overline(c).copyWith(color: c.accent),
                ),
                const SizedBox(height: 8),
              ],
              FormattedStudyText.buildEquationBlockContent(
                rawContent: content,
                colors: c,
                readingStyle: readingStyle.copyWith(
                  fontSize: 15.5 * scale,
                  height: 1.55,
                ),
                equationFontSize: 18 * scale,
              ),
            ],
          ),
        ));

      case StudyNoteBlockType.codeSnippet:
        return TerminalCodeBlock(
          code: content,
          fontSize: 13.5 * scale,
          header: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: const BoxDecoration(
              color: Color(0xFF0A0D12),
              border: Border(bottom: BorderSide(color: Color(0xFF1F242D))),
            ),
            child: Row(
              children: [
                Text(
                  (b.codeLanguage ?? 'CODE').toUpperCase(),
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    color: Color(0xFF22C55E),
                    fontSize: 10.8,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                  ),
                ),
                if (title.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFF8A9199),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ] else
                  const Spacer(),
                GestureDetector(
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: content));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Code copied to clipboard.')),
                    );
                  },
                  child: const Text(
                    'Copy',
                    style: TextStyle(
                      color: Color(0xFF3898EC),
                      fontSize: 11.8,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );

      case StudyNoteBlockType.calloutHighlight:
      case StudyNoteBlockType.definition:
        final isDef = b.type == StudyNoteBlockType.definition;
        if (c.glassSkeuoDraft) {
          final barColor = isDef ? c.primary : c.warning;
          return wrapExtraDetail(Container(
            width: double.infinity,
            padding: const EdgeInsets.only(left: 14, top: 2, bottom: 2),
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(color: barColor, width: 2.2),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title.isNotEmpty
                      ? title
                      : (isDef
                          ? (isMs ? 'Definisi' : 'Definition')
                          : (isMs ? 'Nota Penting' : 'Key Note')),
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 15 * scale,
                    fontWeight: FontWeight.w700,
                    height: 1.3,
                  ),
                ),
                const SizedBox(height: 4),
                FormattedStudyText(
                  text: content,
                  baseStyle: readingStyle.copyWith(
                    fontSize: 15 * scale,
                    color: c.textSecondary,
                    height: 1.6,
                  ),
                  colors: c,
                ),
              ],
            ),
          ));
        }
        return wrapExtraDetail(Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: isDef ? c.accentSoft : c.warningSoft,
            borderRadius: BorderRadius.circular(14),
            border: Border(
              left: BorderSide(
                color: isDef ? c.accent : c.warning,
                width: 3.5,
              ),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    isDef
                        ? CupertinoIcons.book_fill
                        : CupertinoIcons.lightbulb_fill,
                    size: 16,
                    color: isDef ? c.accent : c.warning,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      title.isNotEmpty
                          ? title
                          : (isDef
                              ? (isMs ? 'Definisi' : 'Definition')
                              : (isMs ? 'Nota Penting' : 'Important Highlight')),
                      style: subheadingStyle.copyWith(fontSize: 16 * scale),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              FormattedStudyText(
                text: content,
                baseStyle: readingStyle,
                colors: c,
              ),
            ],
          ),
        ));

      case StudyNoteBlockType.keyTakeaways:
      case StudyNoteBlockType.summary:
        if (c.glassSkeuoDraft) {
          return wrapExtraDetail(Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Divider(color: c.divider, height: 1),
              const SizedBox(height: 16),
              Text(
                (title.isNotEmpty
                        ? title
                        : (isMs ? 'Ringkasan Utama' : 'Key Takeaways'))
                    .toUpperCase(),
                style: TextStyle(
                  color: c.textMuted,
                  fontSize: 11 * scale,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.7,
                ),
              ),
              if (content.isNotEmpty) ...[
                const SizedBox(height: 8),
                FormattedStudyText(
                  text: content,
                  baseStyle: readingStyle.copyWith(fontSize: 15 * scale),
                  colors: c,
                ),
              ],
              if (items.isNotEmpty) ...[
                const SizedBox(height: 10),
                for (final item in items)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 9),
                          child: Container(
                            width: 4.5,
                            height: 4.5,
                            decoration: BoxDecoration(
                              color: c.textMuted,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: FormattedStudyText(
                            text: item,
                            baseStyle: readingStyle.copyWith(
                              fontSize: 15 * scale,
                              height: 1.55,
                            ),
                            colors: c,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ],
          ));
        }
        return wrapExtraDetail(LearnSurface(
          backgroundColor: c.surface,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    CupertinoIcons.checkmark_seal_fill,
                    color: c.success,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    title.isNotEmpty
                        ? title
                        : (isMs ? 'Ringkasan Utama' : 'Key Takeaways'),
                    style: subheadingStyle,
                  ),
                ],
              ),
              if (content.isNotEmpty) ...[
                const SizedBox(height: 10),
                FormattedStudyText(
                  text: content,
                  baseStyle: readingStyle,
                  colors: c,
                ),
              ],
              if (items.isNotEmpty) ...[
                const SizedBox(height: 10),
                for (final item in items)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          CupertinoIcons.check_mark,
                          size: 14,
                          color: c.success,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FormattedStudyText(
                            text: item,
                            baseStyle: readingStyle,
                            colors: c,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ],
          ),
        ));
    }
  }
}

