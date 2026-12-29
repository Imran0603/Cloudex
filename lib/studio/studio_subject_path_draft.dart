import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/quiz_learning_model.dart';
import '../screens/learn_chapter_screen.dart';
import '../screens/learn_cheatsheet_screen.dart';
import '../screens/learn_quiz_engine_screen.dart';
import '../screens/learn_study_notes_screen.dart';
import '../screens/learn_video_lesson_screen.dart';
import '../services/five_round_quiz_engine.dart';
import '../services/learn_service.dart';
import '../theme/learn_design_system.dart';
import '../widgets/formatted_study_text.dart';
import '../widgets/subject_source_files_panel.dart';
import 'studio_media_draft_screens.dart';

/// Duolingo-inspired calm, ultra-clear Subject & Chapter Learning Path
/// for the isolated Modern Skeuomorphism + Controlled Glassmorphism draft.
/// Zero clutter: Unit Banner -> Winding Topik Kecil 3D Nodes -> Calm Action Sheet.

int _displayChapterNum(LearnChapter ch, int index) {
  if (index > 0 && ch.number <= 1) return index + 1;
  return ch.number > 0 ? ch.number : index + 1;
}

String _cleanChapterTitle(LearnChapter ch, String lang) {
  final raw = ch.localizedTitle(lang).trim();
  final cleaned = raw
      .replaceFirst(RegExp(r'^(Ch|Chapter|Bab)\s*\d+\s*[:\-\.]?\s*', caseSensitive: false), '')
      .trim();
  return cleaned.isNotEmpty ? cleaned : raw;
}

List<String> _resolveSubtopics(LearnChapter ch, String lang) {
  final direct = ch.localizedSubtopics(lang);
  if (direct.isNotEmpty) return direct;
  if (ch.description.trim().isNotEmpty) {
    return ch.description
        .split(RegExp(r'[,;\n]'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .take(5)
        .toList();
  }
  return const [];
}

List<LearnVideoLesson> _resolveVideos(LearningTopic course, LearnChapter ch) {
  final vids = ch.videoLessons.where((v) => v.videoUrl.trim().isNotEmpty).toList();
  if (vids.isNotEmpty) return vids;
  if (course.videoUrl.trim().isNotEmpty) {
    return [
      LearnVideoLesson(
        id: '${ch.id}_vid_fallback',
        title: '${ch.title} (Video)',
        description: ch.description,
        videoUrl: course.videoUrl,
        durationLabel: course.videoDuration,
      ),
    ];
  }
  return const [];
}

List<StudyNoteBlock> _resolveFormulas(LearnChapter ch, String lang) {
  return ch.effectiveCheatsheet.where((b) {
    final content = b.localizedContent(lang);
    return b.type == StudyNoteBlockType.equation ||
        content.contains(r'$') ||
        content.contains('=');
  }).toList();
}

/// Tracks Duolingo-style 5-round mastery & 3-star rating per snake node.
class _NodeMasteryRecord {
  final int completedRounds; // 0..5
  final int scoreSum;
  final int attemptCount;

  const _NodeMasteryRecord({
    this.completedRounds = 0,
    this.scoreSum = 0,
    this.attemptCount = 0,
  });

  int get avgAccuracy =>
      attemptCount <= 0 ? 0 : (scoreSum / attemptCount).round().clamp(0, 100);

  /// 1..3 stars earned once all 5 rounds are completed (0 if not yet 5/5).
  int get stars {
    if (completedRounds < 5) return 0;
    final acc = avgAccuracy;
    if (acc >= 88) return 3;
    if (acc >= 65) return 2;
    return 1;
  }

  Map<String, dynamic> toJson() => {
        'r': completedRounds,
        's': scoreSum,
        'c': attemptCount,
      };

  factory _NodeMasteryRecord.fromJson(Map<String, dynamic> json) {
    return _NodeMasteryRecord(
      completedRounds: (json['r'] as num?)?.toInt() ?? 0,
      scoreSum: (json['s'] as num?)?.toInt() ?? 0,
      attemptCount: (json['c'] as num?)?.toInt() ?? 0,
    );
  }
}

class _DuolingoNodeMasteryStore {
  _DuolingoNodeMasteryStore._();
  static final _DuolingoNodeMasteryStore instance = _DuolingoNodeMasteryStore._();
  static const _prefsKey = 'cloudex_duolingo_node_mastery_v1';

  final Map<String, _NodeMasteryRecord> _records = {};
  bool _loaded = false;

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          decoded.forEach((k, v) {
            if (v is Map<String, dynamic>) {
              _records[k] = _NodeMasteryRecord.fromJson(v);
            }
          });
        }
      }
    } catch (_) {}
  }

  _NodeMasteryRecord get(String key) =>
      _records[key] ?? const _NodeMasteryRecord();

  Future<FiveRoundCompletionDecision> recordRound(
    String key,
    int scorePercent, {
    int? attemptedRound,
    int passingThreshold = FiveRoundQuizEngine.defaultPassingThreshold,
  }) async {
    final prev = get(key);
    final roundNum = attemptedRound ?? (prev.completedRounds + 1).clamp(1, 5);
    final decision = FiveRoundQuizEngine.evaluateRoundCompletion(
      currentCompletedRounds: prev.completedRounds,
      attemptedRoundNumber: roundNum,
      scorePercent: scorePercent.clamp(0, 100),
      passingThreshold: passingThreshold,
    );
    final next = _NodeMasteryRecord(
      completedRounds: decision.nextCompletedRounds,
      scoreSum: prev.scoreSum + scorePercent.clamp(0, 100),
      attemptCount: prev.attemptCount + 1,
    );
    _records[key] = next;
    try {
      final prefs = await SharedPreferences.getInstance();
      final payload = _records.map((k, v) => MapEntry(k, v.toJson()));
      await prefs.setString(_prefsKey, jsonEncode(payload));
    } catch (_) {}
    return decision;
  }
}

void _openTopicSheet({
  required BuildContext context,
  required LearnColors c,
  required LearningTopic course,
  required LearnChapter chapter,
  required int chapterIndex,
  required String topicCode,
  required String topicTitle,
  required bool isMs,
  int completedRounds = 0,
  int stars = 0,
  int avgAccuracy = 0,
  bool includesSpacedReview = false,
  required VoidCallback onStartQuiz,
  required VoidCallback onOpenNotes,
  required VoidCallback onOpenFormula,
  required VoidCallback onOpenCheatsheet,
  required VoidCallback onOpenVideo,
  required VoidCallback onOpenPodcast,
}) {
  HapticFeedback.selectionClick();
  showModalBottomSheet<void>(
    context: context,
    backgroundColor: c.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: c.border,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              '${isMs ? 'TOPIK' : 'TOPIC'} $topicCode · ${isMs ? 'BAB' : 'CH'} ${chapter.number}',
              style: TextStyle(
                color: c.primary,
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.7,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              topicTitle,
              style: TextStyle(
                color: c.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w800,
                height: 1.2,
              ),
            ),
            () {
              // Extract nested mini-subtopics (1.1.1, 1.1.1.1, 1.1.2...) belonging to this subtopic
              final lang = LearnService.instance.langCode;
              final seen = <String>{};
              final nested = <({String code, String title, int depth})>[];
              for (final b in chapter.noteBlocks) {
                final tag = (b.stepTag ?? '').trim();
                if (!tag.startsWith('$topicCode.')) continue;
                final rawTitle = b.localizedTitle(lang).trim();
                if (rawTitle.isEmpty || !seen.add(tag)) continue;
                final clean = rawTitle
                    .replaceFirst(RegExp(r'^\d+(?:\.\d+)+\s*'), '')
                    .trim();
                final depth = tag.split('.').where((s) => s.isNotEmpty).length;
                nested.add((
                  code: tag,
                  title: clean.isNotEmpty ? clean : rawTitle,
                  depth: depth,
                ));
              }
              if (nested.isEmpty) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final item in nested.take(5))
                      Padding(
                        padding: EdgeInsets.only(
                          left: item.depth >= 4 ? 14.0 : 0.0,
                          bottom: 4,
                        ),
                        child: Row(
                          children: [
                            Text(
                              item.code,
                              style: TextStyle(
                                color: item.depth >= 4 ? c.textMuted : c.primary,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                fontFeatures: const [
                                  FontFeature.tabularFigures()
                                ],
                              ),
                            ),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                item.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: c.textSecondary,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              );
            }(),
            const SizedBox(height: 14),
            // Round progress & spaced-repetition note
            Row(
              children: [
                Text(
                  completedRounds >= 5
                      ? (isMs
                          ? 'Tamat 5/5 Pusingan · Purata $avgAccuracy%'
                          : 'Mastered 5/5 Rounds · Avg $avgAccuracy%')
                      : (isMs
                          ? 'Pusingan ${completedRounds + 1} daripada 5'
                          : 'Round ${completedRounds + 1} of 5'),
                  style: TextStyle(
                    color: completedRounds >= 5 ? c.success : c.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                if (completedRounds >= 5)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (int i = 0; i < 3; i++)
                        Padding(
                          padding: const EdgeInsets.only(left: 2),
                          child: Icon(
                            CupertinoIcons.star_fill,
                            size: 14,
                            color: i < stars ? c.xpGold : c.border,
                          ),
                        ),
                    ],
                  )
                else if (completedRounds == 0)
                  Text(
                    isMs ? 'Nota dulu sebelum mula' : 'Quick note before Round 1',
                    style: TextStyle(
                      color: c.primary,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  )
                else if (includesSpacedReview)
                  Text(
                    isMs ? 'Campur ulang kaji topik lepas' : 'Mixed with past review',
                    style: TextStyle(
                      color: c.textMuted,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            // Primary Tactile 3D Quiz Button
            _TactileActionButton(
              label: completedRounds >= 5
                  ? (isMs ? 'Ulang Kaji Kuiz (Tingkat Bintang)' : 'Practice Again (Boost Stars)')
                  : completedRounds == 0
                      ? (isMs ? 'Mula Pusingan 1/5' : 'Start Round 1/5')
                      : (isMs
                          ? 'Sambung Pusingan ${completedRounds + 1}/5'
                          : 'Continue Round ${completedRounds + 1}/5'),
              icon: CupertinoIcons.play_fill,
              backgroundColor: c.primary,
              lipColor: c.primaryPressed,
              foregroundColor: c.onPrimary,
              onTap: () {
                Navigator.pop(ctx);
                onStartQuiz();
              },
            ),
            const SizedBox(height: 14),
            // Clean 5-Format Study Row (Nota | Formula | Cheatsheet | Video | Podcast)
            Row(
              children: [
                Expanded(
                  child: _MiniStudyIconBtn(
                    c: c,
                    icon: CupertinoIcons.doc_text_fill,
                    label: isMs ? 'Nota' : 'Notes',
                    onTap: () {
                      Navigator.pop(ctx);
                      onOpenNotes();
                    },
                  ),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: _MiniStudyIconBtn(
                    c: c,
                    icon: CupertinoIcons.function,
                    label: 'Formula',
                    onTap: () {
                      Navigator.pop(ctx);
                      onOpenFormula();
                    },
                  ),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: _MiniStudyIconBtn(
                    c: c,
                    icon: CupertinoIcons.square_list_fill,
                    label: 'Cheat',
                    onTap: () {
                      Navigator.pop(ctx);
                      onOpenCheatsheet();
                    },
                  ),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: _MiniStudyIconBtn(
                    c: c,
                    icon: CupertinoIcons.play_rectangle_fill,
                    label: 'Video',
                    onTap: () {
                      Navigator.pop(ctx);
                      onOpenVideo();
                    },
                  ),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: _MiniStudyIconBtn(
                    c: c,
                    icon: CupertinoIcons.headphones,
                    label: 'Audio',
                    onTap: () {
                      Navigator.pop(ctx);
                      onOpenPodcast();
                    },
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

void _showChapterPodcastSheet({
  required BuildContext context,
  required LearnColors c,
  required LearnChapter chapter,
  required bool isMs,
}) {
  final audios = chapter.audioLessons;
  bool playing = false;
  int selected = 0;

  showModalBottomSheet<void>(
    context: context,
    backgroundColor: c.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSheetState) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: c.border,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Icon(CupertinoIcons.headphones, color: c.primary, size: 22),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isMs ? 'Podcast Audio Study' : 'Audio Study Podcast',
                            style: TextStyle(
                              color: c.textPrimary,
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            '${isMs ? 'Bab' : 'Chapter'} ${chapter.number}',
                            style: TextStyle(color: c.textMuted, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                if (audios.isNotEmpty) ...[
                  for (int i = 0; i < audios.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: GestureDetector(
                        onTap: () => setSheetState(() {
                          selected = i;
                          playing = !playing;
                        }),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
                          decoration: BoxDecoration(
                            color: selected == i ? c.surfaceElevated : c.surfaceSecondary,
                            borderRadius: BorderRadius.circular(13),
                            border: Border.all(
                              color: selected == i ? c.primary : c.border,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                selected == i && playing
                                    ? CupertinoIcons.pause_circle_fill
                                    : CupertinoIcons.play_circle_fill,
                                color: c.primary,
                                size: 26,
                              ),
                              const SizedBox(width: 11),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      audios[i].title,
                                      style: TextStyle(
                                        color: c.textPrimary,
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    if (audios[i].description.isNotEmpty)
                                      Text(
                                        audios[i].description,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: c.textSecondary,
                                          fontSize: 11.5,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              Text(
                                audios[i].durationLabel,
                                style: TextStyle(
                                  color: c.textSecondary,
                                  fontSize: 12,
                                  fontFeatures: const [FontFeature.tabularFigures()],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ] else ...[
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: c.surfaceSecondary,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: c.border),
                    ),
                    child: Text(
                      isMs
                          ? 'Belum ada episod audio untuk Bab ${chapter.number}. Pensyarah boleh muat naik audio di BTX Studio.'
                          : 'No audio episode attached to Chapter ${chapter.number} yet.',
                      style: TextStyle(
                        color: c.textSecondary,
                        fontSize: 13,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    ),
  );
}

class _TactileActionButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color backgroundColor;
  final Color lipColor;
  final Color foregroundColor;
  final VoidCallback onTap;

  const _TactileActionButton({
    required this.label,
    required this.icon,
    required this.backgroundColor,
    required this.lipColor,
    required this.foregroundColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.only(bottom: 4),
        decoration: BoxDecoration(
          color: lipColor,
          borderRadius: BorderRadius.circular(15),
        ),
        child: Container(
          height: 48,
          decoration: BoxDecoration(
            color: backgroundColor,
            borderRadius: BorderRadius.circular(15),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 17, color: foregroundColor),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  color: foregroundColor,
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniStudyIconBtn extends StatelessWidget {
  final LearnColors c;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _MiniStudyIconBtn({
    required this.c,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: c.surfaceSecondary,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: c.border),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: c.textPrimary),
            const SizedBox(height: 5),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: c.textSecondary,
                fontSize: 10.8,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Duolingo-style Unit / Chapter Banner with a single crisp Guidebook icon on the right.
class _ChapterUnitBanner extends StatelessWidget {
  final LearnColors c;
  final LearnChapter chapter;
  final int chapterIndex;
  final String lang;
  final bool isMs;
  final bool isPrimaryUnit;
  final VoidCallback onTapGuidebook;
  final VoidCallback? onTapBanner;

  const _ChapterUnitBanner({
    required this.c,
    required this.chapter,
    this.chapterIndex = 0,
    required this.lang,
    required this.isMs,
    required this.isPrimaryUnit,
    required this.onTapGuidebook,
    this.onTapBanner,
  });

  @override
  Widget build(BuildContext context) {
    final chNum = _displayChapterNum(chapter, chapterIndex);
    final chTitle = _cleanChapterTitle(chapter, lang);
    final bg = isPrimaryUnit ? c.primary : c.surface;
    final lip = isPrimaryUnit
        ? c.primaryPressed
        : (c.isDark ? const Color(0xFF0B0E13) : const Color(0xFFC5CCD8));
    final titleColor = isPrimaryUnit ? c.onPrimary : c.textPrimary;
    final subColor = isPrimaryUnit
        ? c.onPrimary.withValues(alpha: 0.82)
        : c.textMuted;

    return GestureDetector(
      onTap: onTapBanner,
      child: Container(
        padding: const EdgeInsets.only(bottom: 4),
        decoration: BoxDecoration(
          color: lip,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(18),
            border: isPrimaryUnit ? null : Border.all(color: c.border, width: 1),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${isMs ? 'BAB' : 'CHAPTER'} $chNum · ${chapter.estimatedDuration}',
                      style: TextStyle(
                        color: subColor,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.7,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      chTitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: titleColor,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        height: 1.2,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              // Single calm Guidebook button (Nota, Formula, Cheatsheet)
              GestureDetector(
                onTap: onTapGuidebook,
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: isPrimaryUnit
                        ? Colors.black.withValues(alpha: 0.18)
                        : c.surfaceElevated,
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(
                      color: isPrimaryUnit
                          ? Colors.white.withValues(alpha: 0.25)
                          : c.border,
                    ),
                  ),
                  child: Icon(
                    CupertinoIcons.book_fill,
                    size: 19,
                    color: isPrimaryUnit ? c.onPrimary : c.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Tactile 3D Stepping Node (Duolingo-inspired simplicity with Modern Skeuomorphism depth).
class _PathStepNode extends StatelessWidget {
  final LearnColors c;
  final double horizontalAlign; // -0.38 .. +0.38 for calm winding path
  final String code;
  final String label;
  final IconData icon;
  final bool isActive;
  final bool isCompleted;
  final bool isCheckpoint;
  final String? startBadge;
  final int completedRounds; // 0..5 Duolingo segmented ring
  final int totalRounds;
  final int stars; // 0..3 shown underneath when 5/5 completed
  final int avgAccuracy;
  final VoidCallback onTap;

  const _PathStepNode({
    required this.c,
    required this.horizontalAlign,
    required this.code,
    required this.label,
    required this.icon,
    required this.isActive,
    required this.isCompleted,
    this.isCheckpoint = false,
    this.startBadge,
    this.completedRounds = 0,
    this.totalRounds = 5,
    this.stars = 0,
    this.avgAccuracy = 0,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final Color topColor;
    final Color lipColor;
    final Color iconColor;

    if (isCompleted) {
      topColor = c.success;
      lipColor = const Color(0xFF147A43);
      iconColor = Colors.white;
    } else if (isActive) {
      topColor = c.primary;
      lipColor = c.primaryPressed;
      iconColor = c.onPrimary;
    } else if (isCheckpoint) {
      topColor = c.isDark ? const Color(0xFF282D38) : const Color(0xFFE6EAF2);
      lipColor = c.isDark ? const Color(0xFF14171E) : const Color(0xFFC2C9D6);
      iconColor = c.warning;
    } else {
      topColor = c.surfaceElevated;
      lipColor = c.isDark ? const Color(0xFF12161E) : const Color(0xFFC5CCD8);
      iconColor = c.textSecondary;
    }

    return Align(
      alignment: Alignment(horizontalAlign, 0),
      child: GestureDetector(
        onTap: onTap,
        child: SizedBox(
          width: 175,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (startBadge != null) ...[
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4),
                  decoration: BoxDecoration(
                    color: c.surface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: c.primary.withValues(alpha: 0.5), width: 1.2),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: c.isDark ? 0.35 : 0.08),
                        blurRadius: 8,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: Text(
                    startBadge!,
                    style: TextStyle(
                      color: c.primary,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.6,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
              ],
              // 3D Tactile Circle Button with Duolingo 5-Segment Outer Progress Ring
              Stack(
                alignment: Alignment.center,
                children: [
                  if (!isCheckpoint)
                    SizedBox(
                      width: 84,
                      height: 84,
                      child: CustomPaint(
                        painter: _FiveSegmentRingPainter(
                          completedSegments: isCompleted ? totalRounds : completedRounds,
                          totalSegments: totalRounds,
                          activeColor: (isCompleted || completedRounds >= totalRounds)
                              ? c.success
                              : c.primary,
                          trackColor: c.border.withValues(alpha: c.isDark ? 0.65 : 0.85),
                        ),
                      ),
                    )
                  else if (isActive)
                    Container(
                      width: 82,
                      height: 82,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: c.primary.withValues(alpha: 0.28),
                          width: 3,
                        ),
                      ),
                    ),
                  Container(
                    width: 68,
                    height: 66,
                    padding: const EdgeInsets.only(bottom: 5),
                    decoration: BoxDecoration(
                      color: lipColor,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: c.isDark ? 0.38 : 0.12),
                          blurRadius: 10,
                          offset: const Offset(0, 5),
                        ),
                      ],
                    ),
                    child: Container(
                      decoration: BoxDecoration(
                        color: topColor,
                        shape: BoxShape.circle,
                        border: (!isActive && !isCompleted)
                            ? Border.all(color: c.border, width: 1)
                            : null,
                      ),
                      child: Center(
                        child: Icon(
                          isCompleted ? CupertinoIcons.checkmark_alt : icon,
                          size: isCheckpoint ? 25 : 23,
                          color: iconColor,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              // 3-Star Mastery Display (after 5/5 rounds) OR subtle round progress
              if (!isCheckpoint && completedRounds >= totalRounds) ...[
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (int sIdx = 0; sIdx < 3; sIdx++)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 1.5),
                        child: Icon(
                          CupertinoIcons.star_fill,
                          size: 13.5,
                          color: sIdx < stars
                              ? c.xpGold
                              : c.textMuted.withValues(alpha: 0.35),
                        ),
                      ),
                    if (avgAccuracy > 0) ...[
                      const SizedBox(width: 4),
                      Text(
                        '$avgAccuracy%',
                        style: TextStyle(
                          color: stars <= 1 ? c.danger : c.textMuted,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
              ] else if (!isCheckpoint && completedRounds > 0) ...[
                Text(
                  '$completedRounds/$totalRounds',
                  style: TextStyle(
                    color: c.primary,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 2),
              ],
              Text(
                code.isNotEmpty ? '$code  $label' : label,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: isActive ? c.textPrimary : c.textSecondary,
                  fontSize: 12.2,
                  fontWeight: isActive ? FontWeight.w700 : FontWeight.w600,
                  height: 1.25,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Clean Duolingo-style Subject Detail Screen (Draft Mode Only)
class GlassSkeuoSubjectPathView extends StatefulWidget {
  final LearningTopic course;
  final List<({int index, LearnChapter chapter})> filteredChapters;
  final double progress;
  final int progressPct;
  final bool isEnrolled;
  final VoidCallback onToggleEnroll;
  final VoidCallback onExportBtx;
  final VoidCallback onStartMixedQuiz;
  final VoidCallback onStartFinalAssessment;
  final void Function(int chapterIndex, int formatTab) onOpenChapter;
  final VoidCallback onLanguageChanged;

  const GlassSkeuoSubjectPathView({
    super.key,
    required this.course,
    required this.filteredChapters,
    required this.progress,
    required this.progressPct,
    required this.isEnrolled,
    required this.onToggleEnroll,
    required this.onExportBtx,
    required this.onStartMixedQuiz,
    required this.onStartFinalAssessment,
    required this.onOpenChapter,
    required this.onLanguageChanged,
  });

  @override
  State<GlassSkeuoSubjectPathView> createState() => _GlassSkeuoSubjectPathViewState();
}

class _GlassSkeuoSubjectPathViewState extends State<GlassSkeuoSubjectPathView> {
  int _topTab = 0; // 0: Laluan, 1: Bahan, 2: Ujian
  int _resourceTab = 0; // 0: Nota, 1: Formula, 2: Cheatsheet, 3: Video, 4: Podcast
  int? _expandedLibChapter; // Only 1 chapter expanded at a time in Library

  static const _curve = [0.0, -0.34, -0.42, -0.18, 0.24, 0.38, 0.14];

  void _openNotes(int chapterIndex, {int initialSubtopicIndex = 0}) {
    Navigator.of(context)
        .push(
          CupertinoPageRoute(
            builder: (_) => LearnStudyNotesScreen(
              course: widget.course,
              initialChapterIndex: chapterIndex,
              initialSubtopicIndex: initialSubtopicIndex,
            ),
          ),
        )
        .then((_) {
      if (mounted) setState(() {});
    });
  }

  void _openCheatsheet(
    LearnChapter? ch, {
    bool formulasOnly = false,
    int? initialSubtopicIndex,
  }) {
    Navigator.of(context)
        .push(
          CupertinoPageRoute(
            builder: (_) => LearnCheatsheetScreen(
              course: widget.course,
              chapter: ch,
              formulasOnly: formulasOnly,
              initialSubtopicIndex: initialSubtopicIndex,
            ),
          ),
        )
        .then((_) {
      if (mounted) setState(() {});
    });
  }

  void _openVideo(LearnChapter ch, int chapterIndex) {
    Navigator.of(context)
        .push(
          CupertinoPageRoute(
            builder: (_) => DraftVideoStudyScreen(
              course: widget.course,
              chapter: ch,
              initialVideoIndex: 0,
            ),
          ),
        )
        .then((_) {
      if (mounted) setState(() {});
    });
  }

  void _openPodcast(LearnChapter ch) {
    Navigator.of(context)
        .push(
          CupertinoPageRoute(
            builder: (_) => DraftPodcastStudyScreen(
              course: widget.course,
              chapter: ch,
            ),
          ),
        )
        .then((_) {
      if (mounted) setState(() {});
    });
  }

  void _showSubjectInfoSheet(LearnColors c, String lang, bool isMs) {
    HapticFeedback.selectionClick();
    final course = widget.course;
    final chapters = course.effectiveChapters;

    int totalQuestions = course.questions.length;
    bool hasNotes = course.keyNotes.isNotEmpty;
    bool hasFormula = false;
    bool hasCheatsheet = false;
    bool hasVideo = course.videoUrl.trim().isNotEmpty;
    bool hasAudio = false;
    for (final ch in chapters) {
      if (ch.noteBlocks.isNotEmpty) hasNotes = true;
      if (ch.effectiveCheatsheet.isNotEmpty) hasCheatsheet = true;
      if (_resolveFormulas(ch, lang).isNotEmpty) hasFormula = true;
      if (ch.videoLessons.any((v) => v.videoUrl.trim().isNotEmpty)) {
        hasVideo = true;
      }
      if (ch.audioLessons.isNotEmpty) hasAudio = true;
      for (final a in ch.assessments) {
        totalQuestions += a.questions.length;
      }
    }

    final lecturer = (course.author != null && course.author!.trim().isNotEmpty)
        ? course.author!.trim()
        : 'CloudeX Faculty';
    final semParts = <String>[
      if (course.semester != null && course.semester!.trim().isNotEmpty)
        course.semester!.trim(),
      if (course.academicYear != null && course.academicYear!.trim().isNotEmpty)
        course.academicYear!.trim(),
    ];
    final semYear = semParts.isNotEmpty
        ? semParts.join(' · ')
        : (isMs ? 'Umum / Semua Tahun' : 'General / All Years');
    final programme = course.category.trim().isNotEmpty
        ? course.category.trim()
        : (isMs ? 'Umum' : 'General');
    final summary = course.localizedSummary(lang).trim();

    final materialTags = <String>[
      if (hasNotes) isMs ? 'Nota' : 'Notes',
      if (hasFormula) 'Formula',
      if (hasCheatsheet) 'Cheatsheet',
      if (hasVideo) 'Video',
      if (hasAudio) 'Audio',
      if (totalQuestions > 0) isMs ? 'Kuiz' : 'Quiz',
    ];

    Widget infoRow(IconData icon, String label, String value) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 15, color: c.textMuted),
            const SizedBox(width: 10),
            SizedBox(
              width: 110,
              child: Text(
                label,
                style: TextStyle(
                  color: c.textMuted,
                  fontSize: 12.2,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Expanded(
              child: Text(
                value,
                textAlign: TextAlign.right,
                style: TextStyle(
                  color: c.textPrimary,
                  fontSize: 12.8,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      );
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
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.78,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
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
                const SizedBox(height: 16),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: c.primarySoft,
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Text(
                        course.courseCode.trim().isNotEmpty
                            ? course.courseCode.trim()
                            : 'COURSE',
                        style: TextStyle(
                          color: c.primary,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      course.difficultyLevel,
                      style: TextStyle(
                        color: c.textMuted,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  course.localizedTitle(lang),
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    height: 1.22,
                  ),
                ),
                if (summary.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    summary,
                    style: TextStyle(
                      color: c.textSecondary,
                      fontSize: 13.2,
                      height: 1.48,
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                Divider(color: c.divider, height: 1),
                infoRow(
                  CupertinoIcons.person_fill,
                  isMs ? 'Pensyarah' : 'Lecturer',
                  lecturer,
                ),
                Divider(color: c.divider.withValues(alpha: 0.5), height: 1),
                infoRow(
                  CupertinoIcons.calendar,
                  isMs ? 'Sem / Tahun' : 'Sem / Year',
                  semYear,
                ),
                Divider(color: c.divider.withValues(alpha: 0.5), height: 1),
                infoRow(
                  CupertinoIcons.book_fill,
                  isMs ? 'Program / Kursus' : 'Course / Program',
                  programme,
                ),
                Divider(color: c.divider.withValues(alpha: 0.5), height: 1),
                infoRow(
                  CupertinoIcons.clock,
                  isMs ? 'Skop & Masa' : 'Scope & Time',
                  '${chapters.length} ${isMs ? 'Bab' : 'Ch'} · $totalQuestions ${isMs ? 'Soalan' : 'Qs'} · ${course.estimatedDuration}',
                ),
                if (materialTags.isNotEmpty) ...[
                  Divider(color: c.divider.withValues(alpha: 0.5), height: 1),
                  Padding(
                    padding: const EdgeInsets.only(top: 11, bottom: 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isMs ? 'Bahan Tersedia' : 'Available Materials',
                          style: TextStyle(
                            color: c.textMuted,
                            fontSize: 11.8,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final tag in materialTags)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: c.surfaceSecondary,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: c.border.withValues(alpha: 0.7),
                                  ),
                                ),
                                child: Text(
                                  tag,
                                  style: TextStyle(
                                    color: c.textPrimary,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
                if (course.learningObjectives.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Divider(color: c.divider, height: 1),
                  const SizedBox(height: 11),
                  Text(
                    isMs ? 'Hasil Pembelajaran' : 'Learning Outcomes',
                    style: TextStyle(
                      color: c.textMuted,
                      fontSize: 11.8,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.3,
                    ),
                  ),
                  const SizedBox(height: 7),
                  for (final obj in course.learningObjectives)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 5),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Container(
                              width: 4,
                              height: 4,
                              decoration: BoxDecoration(
                                color: c.primary,
                                shape: BoxShape.circle,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              obj,
                              style: TextStyle(
                                color: c.textSecondary,
                                fontSize: 12.8,
                                height: 1.4,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  int _estimateChapterMinutes(LearnChapter ch) {
    int qCount = 0;
    for (final a in ch.assessments) {
      qCount += a.questions.length;
    }
    final mins = (qCount * 1) +
        (ch.noteBlocks.length * 2) +
        (ch.videoLessons.length * 10) +
        (ch.audioLessons.length * 6);
    return mins;
  }

  String _formatDurationMins(int mins, String fallback, bool isMs) {
    if (mins <= 0) return fallback;
    if (mins < 60) return '$mins min';
    final hrs = mins / 60.0;
    final rounded = (hrs * 2).round() / 2.0; // nearest 0.5 hr
    final label = rounded == rounded.roundToDouble()
        ? '${rounded.toInt()}'
        : rounded.toStringAsFixed(1);
    return isMs ? '$label jam' : '$label hrs';
  }

  int _chapterProgressPercent(
    LearnService learn,
    LearnChapter ch,
    int chIdx,
    String lang,
  ) {
    if (learn.isChapterCompleted(ch.id)) return 100;
    final chNum = _displayChapterNum(ch, chIdx);
    final subs = _resolveSubtopics(ch, lang);
    final nodeCodes = <String>[];
    for (int s = 0; s < subs.length; s++) {
      final subCode = '$chNum.${s + 1}';
      final seen = <String>{};
      for (final b in ch.noteBlocks) {
        final tag = (b.stepTag ?? '').trim();
        if (!tag.startsWith('$subCode.')) continue;
        final parts = tag.split('.').where((e) => e.isNotEmpty).toList();
        if (parts.length < 3) continue;
        final lvl3 = parts.take(3).join('.');
        if (seen.add(lvl3)) nodeCodes.add(lvl3);
      }
      if (seen.isEmpty) nodeCodes.add(subCode);
    }

    int roundsPct = 0;
    if (nodeCodes.isNotEmpty) {
      int doneRounds = 0;
      for (final code in nodeCodes) {
        doneRounds += _DuolingoNodeMasteryStore.instance
            .get('${widget.course.id}|${ch.id}|$code')
            .completedRounds;
      }
      roundsPct = ((doneRounds / (nodeCodes.length * 5)) * 100).round();
    }
    final readPct = (learn.readingProgressForChapter(ch.id) * 100).round();
    return math.max(roundsPct, readPct).clamp(0, 100);
  }

  bool _isChapterMastered(
    LearnService learn,
    LearnChapter ch,
    int chIdx,
    String lang,
  ) {
    if (learn.isChapterCompleted(ch.id)) return true;
    final chNum = _displayChapterNum(ch, chIdx);
    final subs = _resolveSubtopics(ch, lang);
    if (subs.isEmpty) return false;

    final nodeCodes = <String>[];
    for (int s = 0; s < subs.length; s++) {
      final subCode = '$chNum.${s + 1}';
      final seen = <String>{};
      for (final b in ch.noteBlocks) {
        final tag = (b.stepTag ?? '').trim();
        if (!tag.startsWith('$subCode.')) continue;
        final parts = tag.split('.').where((e) => e.isNotEmpty).toList();
        if (parts.length < 3) continue;
        final lvl3 = parts.take(3).join('.');
        if (seen.add(lvl3)) nodeCodes.add(lvl3);
      }
      if (seen.isEmpty) nodeCodes.add(subCode);
    }
    if (nodeCodes.isEmpty) return false;
    return nodeCodes.every(
      (code) =>
          _DuolingoNodeMasteryStore.instance
              .get('${widget.course.id}|${ch.id}|$code')
              .completedRounds >=
          5,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final learn = LearnService.instance;
    final lang = learn.langCode;
    final isMs = learn.preferredLanguage == LearnLanguage.ms;

    // Determine which chapter is the active next chapter (first uncompleted chapter!)
    int activeChapterIdx = -1;
    for (int i = 0; i < widget.filteredChapters.length; i++) {
      final entry = widget.filteredChapters[i];
      if (!_isChapterMastered(learn, entry.chapter, entry.index, lang)) {
        activeChapterIdx = i;
        break;
      }
    }

    int totalMins = widget.course.questions.length;
    for (final entry in widget.filteredChapters) {
      totalMins += _estimateChapterMinutes(entry.chapter);
    }
    final courseDurationLabel = _formatDurationMins(
      totalMins,
      widget.course.estimatedDuration,
      isMs,
    );

    return Scaffold(
      backgroundColor: c.background,
      appBar: CupertinoNavigationBar(
        backgroundColor: c.surface.withValues(alpha: 0.94),
        border: Border(bottom: BorderSide(color: c.border, width: 0.7)),
        leading: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => Navigator.of(context).maybePop(),
          child: Icon(CupertinoIcons.back, color: c.textPrimary),
        ),
        middle: Text(
          widget.course.courseCode,
          style: TextStyle(
            color: c.textPrimary,
            fontWeight: FontWeight.w800,
            fontSize: 15.5,
          ),
        ),
        trailing: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => _showSubjectInfoSheet(c, lang, isMs),
          child: Icon(
            CupertinoIcons.info_circle,
            color: c.textSecondary,
            size: 19,
          ),
        ),
      ),
      body: Column(
        children: [
          // Calm Minimalist Top Header: Subject Title + Enroll/Unenroll + Progress + 3-Tab Switcher
          Container(
            padding: const EdgeInsets.fromLTRB(16, 13, 16, 12),
            decoration: BoxDecoration(
              color: c.surface,
              border: Border(bottom: BorderSide(color: c.border, width: 0.7)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.course.localizedTitle(lang),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: c.textPrimary,
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              height: 1.2,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${widget.filteredChapters.length} ${isMs ? 'Bab' : 'Chapters'} · $courseDurationLabel · ${widget.progressPct}%',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: c.textMuted,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              fontFeatures: const [
                                FontFeature.tabularFigures()
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    // Clear Enroll / Unenroll Toggle Button
                    GestureDetector(
                      onTap: widget.onToggleEnroll,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                        decoration: BoxDecoration(
                          color: widget.isEnrolled ? c.surfaceElevated : c.primary,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: widget.isEnrolled ? c.border : c.primary,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              widget.isEnrolled
                                  ? CupertinoIcons.checkmark_circle_fill
                                  : CupertinoIcons.plus_circle_fill,
                              size: 14,
                              color: widget.isEnrolled ? c.success : c.onPrimary,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              widget.isEnrolled
                                  ? (isMs ? 'Unenroll' : 'Unenroll')
                                  : (isMs ? 'Enroll' : 'Enroll'),
                              style: TextStyle(
                                color: widget.isEnrolled ? c.textPrimary : c.onPrimary,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                AnimatedProgressBar(
                  value: widget.progress,
                  height: 5,
                  color: c.primary,
                ),
                const SizedBox(height: 12),
                // Clean 3-Segment Switcher (Bab | Bahan | Ujian)
                Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: c.surfaceSecondary,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: c.border.withValues(alpha: 0.8)),
                  ),
                  child: Row(
                    children: [
                      _segmentBtn(c, 0, isMs ? 'Bab' : 'Chapters'),
                      _segmentBtn(c, 1, isMs ? 'Bahan' : 'Library'),
                      _segmentBtn(c, 2, isMs ? 'Ujian' : 'Exam'),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Main Scrollable Body
          Expanded(
            child: _topTab == 0
                ? _buildChapterListTab(c, learn, lang, isMs, activeChapterIdx)
                : (_topTab == 1
                    ? _buildLibraryTab(c, learn, lang, isMs)
                    : _buildExamTab(c, learn, isMs)),
          ),
        ],
      ),
    );
  }

  Widget _segmentBtn(LearnColors c, int index, String label) {
    final active = _topTab == index;
    return Expanded(
      child: GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          setState(() => _topTab = index);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: active ? c.surfaceElevated : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
            border: active ? Border.all(color: c.border) : null,
          ),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                color: active ? c.textPrimary : c.textMuted,
                fontSize: 12.8,
                fontWeight: active ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildChapterListTab(
    LearnColors c,
    LearnService learn,
    String lang,
    bool isMs,
    int activeChapterIdx,
  ) {
    final liveCourse = learn.getCourseById(widget.course.id) ?? widget.course;
    final srcCount = liveCourse.sourceMaterials.length;

    return ListView.separated(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 84),
      itemCount: widget.filteredChapters.length + 1,
      separatorBuilder: (_, __) => const SizedBox(height: 11),
      itemBuilder: (context, i) {
        if (i == widget.filteredChapters.length) {
          return _SimpleFlatRow(
            c: c,
            icon: CupertinoIcons.doc_on_doc_fill,
            title: isMs
                ? 'Fail Asal Subjek (Slide / PDF / Gambar)'
                : 'Original Subject Files (Slides / PDF / Images)',
            subtitle: srcCount == 0
                ? (isMs
                    ? 'Ketuk untuk lampirkan slide atau PDF asal kuliah'
                    : 'Tap to attach original lecture slides, PDFs or images')
                : '$srcCount ${isMs ? 'fail dilampirkan · Ketuk untuk buka atau tambah' : 'file(s) attached · Tap to open or add'}',
            trailing: srcCount == 0 ? '+' : '$srcCount',
            accented: srcCount > 0,
            onTap: () {
              HapticFeedback.selectionClick();
              setState(() {
                _topTab = 1;
                _resourceTab = 5;
              });
            },
          );
        }
        final entry = widget.filteredChapters[i];
        final ch = entry.chapter;
        final chNum = _displayChapterNum(ch, entry.index);
        final chTitle = _cleanChapterTitle(ch, lang);
        final isDone = _isChapterMastered(learn, ch, entry.index, lang);
        final isCurrent = !isDone && i == activeChapterIdx;
        final subtopics = _resolveSubtopics(ch, lang);
        final readPct = isDone
            ? 100
            : _chapterProgressPercent(learn, ch, entry.index, lang);
        final chDurationLabel = _formatDurationMins(
          _estimateChapterMinutes(ch),
          ch.estimatedDuration,
          isMs,
        );

        return LearnSurface(
          onTap: () {
            HapticFeedback.selectionClick();
            widget.onOpenChapter(entry.index, 0);
          },
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          borderColor: isDone
              ? c.success.withValues(alpha: 0.55)
              : (isCurrent ? c.primary.withValues(alpha: 0.5) : null),
          child: Row(
            children: [
              // Tactile 3D Chapter Number Badge
              Container(
                width: 44,
                height: 46,
                padding: const EdgeInsets.only(bottom: 3),
                decoration: BoxDecoration(
                  color: isDone
                      ? const Color(0xFF147A43)
                      : (isCurrent
                          ? c.primaryPressed
                          : (c.isDark
                              ? const Color(0xFF10131A)
                              : const Color(0xFFC5CCD8))),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Container(
                  decoration: BoxDecoration(
                    color: isDone
                        ? c.success
                        : (isCurrent ? c.primary : c.surfaceElevated),
                    borderRadius: BorderRadius.circular(13),
                    border: (!isDone && !isCurrent)
                        ? Border.all(color: c.border, width: 0.8)
                        : null,
                  ),
                  child: Center(
                    child: isDone
                        ? const Icon(CupertinoIcons.checkmark_alt,
                            color: Colors.white, size: 19)
                        : Text(
                            chNum.toString().padLeft(2, '0'),
                            style: TextStyle(
                              color: isCurrent ? c.onPrimary : c.textPrimary,
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                  ),
                ),
              ),
              const SizedBox(width: 13),
              // Clean Chapter Title + Meta + Subtle Progress
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${isMs ? 'BAB' : 'CHAPTER'} $chNum',
                      style: TextStyle(
                        color: isDone
                            ? c.success
                            : (isCurrent ? c.primary : c.textMuted),
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      chTitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: c.textPrimary,
                        fontSize: 14.8,
                        fontWeight: FontWeight.w700,
                        height: 1.22,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      '${subtopics.length} ${isMs ? 'topik kecil' : 'subtopics'} · $chDurationLabel · $readPct%',
                      style: TextStyle(
                        color: c.textMuted,
                        fontSize: 11.6,
                        fontWeight: FontWeight.w500,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                CupertinoIcons.chevron_forward,
                size: 16,
                color: isDone
                    ? c.success
                    : (isCurrent ? c.primary : c.textMuted),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildLibraryTab(
    LearnColors c,
    LearnService learn,
    String lang,
    bool isMs,
  ) {
    final filters = [
      (icon: CupertinoIcons.doc_text_fill, label: isMs ? 'Nota' : 'Notes'),
      (icon: CupertinoIcons.function, label: 'Formula'),
      (icon: CupertinoIcons.square_list_fill, label: 'Cheatsheet'),
      (icon: CupertinoIcons.play_rectangle_fill, label: 'Video'),
      (icon: CupertinoIcons.headphones, label: 'Podcast'),
      (icon: CupertinoIcons.doc_on_doc_fill, label: isMs ? 'Fail Asal' : 'Source Files'),
    ];

    final safeTab = _resourceTab.clamp(0, filters.length - 1);
    final activeFilterLabel = filters[safeTab].label;
    final liveCourse = learn.getCourseById(widget.course.id) ?? widget.course;

    bool chapterHasResource(LearnChapter ch) {
      if (safeTab == 0) return ch.noteBlocks.isNotEmpty;
      if (safeTab == 1) return _resolveFormulas(ch, lang).isNotEmpty;
      if (safeTab == 2) return ch.effectiveCheatsheet.isNotEmpty;
      if (safeTab == 3) return _resolveVideos(widget.course, ch).isNotEmpty;
      if (safeTab == 4) return ch.audioLessons.isNotEmpty;
      return true;
    }

    final hasAnyForTab = widget.filteredChapters.any(
      (entry) => chapterHasResource(entry.chapter),
    );

    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 84),
      children: [
        // Compact 5-pill filter bar
        SizedBox(
          height: 35,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: filters.length,
            separatorBuilder: (_, __) => const SizedBox(width: 6),
            itemBuilder: (context, idx) {
              final active = _resourceTab == idx;
              return GestureDetector(
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() {
                    _resourceTab = idx;
                    _expandedLibChapter = null;
                  });
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  padding: const EdgeInsets.symmetric(horizontal: 11),
                  decoration: BoxDecoration(
                    color: active ? c.primary : c.surface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: active ? c.primary : c.border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        filters[idx].icon,
                        size: 13.5,
                        color: active ? c.onPrimary : c.textSecondary,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        filters[idx].label,
                        style: TextStyle(
                          color: active ? c.onPrimary : c.textPrimary,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 16),

        if (safeTab == 5)
          SubjectSourceFilesPanel(
            course: liveCourse,
            onChanged: () {
              if (mounted) setState(() {});
            },
          )
        else if (!hasAnyForTab) ...[
          LearnSurface(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 28),
            child: Column(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: c.surfaceSecondary,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: c.border.withValues(alpha: 0.7)),
                  ),
                  child: Icon(
                    filters[_resourceTab].icon,
                    size: 20,
                    color: c.textMuted,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  isMs
                      ? 'Tiada $activeFilterLabel untuk subjek ini'
                      : 'No $activeFilterLabel available',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  isMs
                      ? 'Subjek ini belum mempunyai bahan $activeFilterLabel buat masa ini.'
                      : 'This subject does not include $activeFilterLabel materials.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: c.textMuted,
                    fontSize: 12.2,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ] else ...[
          // Distinct Master Shortcut for Formula vs Cheatsheet
          if (_resourceTab == 1) ...[
            _SimpleFlatRow(
              c: c,
              icon: CupertinoIcons.function,
              title: isMs
                  ? 'Himpunan Formula Semua Bab'
                  : 'All-Chapters Formula Sheet',
              subtitle: isMs
                  ? 'Semua persamaan & formula merentas ${widget.filteredChapters.length} bab'
                  : 'All equations & key formulas across ${widget.filteredChapters.length} chapters',
              trailing: isMs ? 'Lihat' : 'View',
              accented: true,
              onTap: () => _openCheatsheet(null, formulasOnly: true),
            ),
            const SizedBox(height: 16),
          ] else if (_resourceTab == 2) ...[
            _SimpleFlatRow(
              c: c,
              icon: CupertinoIcons.square_list_fill,
              title: isMs
                  ? 'Cheatsheet Semua Bab'
                  : 'All-Chapters Master Cheatsheet',
              subtitle: isMs
                  ? 'Nota kilat, peraturan & tip peperiksaan merentas ${widget.filteredChapters.length} bab'
                  : 'Exam tips, rules & quick revision across ${widget.filteredChapters.length} chapters',
              trailing: isMs ? 'Buka' : 'Open',
              accented: true,
              onTap: () => _openCheatsheet(null, formulasOnly: false),
            ),
            const SizedBox(height: 16),
          ],

          // Clean Section Label
          Padding(
            padding: const EdgeInsets.only(bottom: 10, left: 2),
            child: Row(
              children: [
                Text(
                  '$activeFilterLabel ${isMs ? 'Mengikut Bab' : 'by Chapter'}',
                  style: TextStyle(
                    color: c.textMuted,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.4,
                  ),
                ),
                const Spacer(),
                Text(
                  '${widget.filteredChapters.length} ${isMs ? 'bab' : 'chapters'}',
                  style: TextStyle(
                    color: c.textMuted,
                    fontSize: 11.2,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),

          // 1 ultra-clean card per chapter (zero duplicated chapter headings!)
          for (int i = 0; i < widget.filteredChapters.length; i++) ...[
            _buildSingleResourceRow(
              c,
              learn,
              widget.filteredChapters[i].chapter,
              widget.filteredChapters[i].index,
              lang,
              isMs,
            ),
            if (i + 1 < widget.filteredChapters.length)
              const SizedBox(height: 10),
          ],
        ],
      ],
    );
  }

  Widget _buildSingleResourceRow(
    LearnColors c,
    LearnService learn,
    LearnChapter ch,
    int chapterIndex,
    String lang,
    bool isMs,
  ) {
    final chNum = _displayChapterNum(ch, chapterIndex);
    final chTitle = _cleanChapterTitle(ch, lang);
    final subtopics = _resolveSubtopics(ch, lang);
    final subPreview = subtopics.take(2).join(' · ');

    String subtitle;
    String trailing;
    bool hasContent = true;
    VoidCallback onTap;

    if (_resourceTab == 0) {
      hasContent = ch.noteBlocks.isNotEmpty;
      final pct = (learn.readingProgressForChapter(ch.id) * 100).round();
      subtitle = hasContent
          ? (subPreview.isNotEmpty
              ? subPreview
              : '${subtopics.length} ${isMs ? 'topik kecil' : 'subtopics'}')
          : (isMs ? 'Tiada nota untuk bab ini' : 'No notes for this chapter');
      trailing = hasContent ? '$pct%' : (isMs ? 'Tiada' : 'None');
      onTap = () => _openNotes(chapterIndex);
    } else if (_resourceTab == 1) {
      final formulas = _resolveFormulas(ch, lang);
      hasContent = formulas.isNotEmpty;
      subtitle = hasContent
          ? '${formulas.length} ${isMs ? 'formula & persamaan utama' : 'key formulas & equations'}'
          : (isMs ? 'Tiada formula untuk bab ini' : 'No formulas for this chapter');
      trailing = hasContent ? (isMs ? 'Lihat' : 'View') : (isMs ? 'Tiada' : 'None');
      onTap = () => _openCheatsheet(ch, formulasOnly: true);
    } else if (_resourceTab == 2) {
      hasContent = ch.effectiveCheatsheet.isNotEmpty;
      subtitle = hasContent
          ? '${ch.effectiveCheatsheet.length} ${isMs ? 'nota kilat & tip peperiksaan' : 'quick notes & exam tips'}'
          : (isMs ? 'Tiada cheatsheet untuk bab ini' : 'No cheatsheet for this chapter');
      trailing = hasContent ? (isMs ? 'Buka' : 'Open') : (isMs ? 'Tiada' : 'None');
      onTap = () => _openCheatsheet(ch);
    } else if (_resourceTab == 3) {
      final vids = _resolveVideos(widget.course, ch);
      hasContent = vids.isNotEmpty;
      subtitle = vids.isNotEmpty
          ? '${vids.length} video · ${vids.first.durationLabel}'
          : (isMs ? 'Tiada video untuk bab ini' : 'No video for this chapter');
      trailing = vids.isNotEmpty ? (isMs ? 'Tonton' : 'Watch') : (isMs ? 'Tiada' : 'None');
      onTap = () => _openVideo(ch, chapterIndex);
    } else {
      final audios = ch.audioLessons;
      hasContent = audios.isNotEmpty;
      subtitle = audios.isNotEmpty
          ? '${audios.first.title} · ${audios.first.durationLabel}'
          : (isMs ? 'Tiada audio untuk bab ini' : 'No audio for this chapter');
      trailing = audios.isNotEmpty ? (isMs ? 'Dengar' : 'Play') : (isMs ? 'Tiada' : 'None');
      onTap = () => _openPodcast(ch);
    }

    final canExpandSubtopics =
        hasContent &&
            (_resourceTab == 0 || _resourceTab == 1 || _resourceTab == 2) &&
            subtopics.isNotEmpty;
    final isExpanded = canExpandSubtopics && _expandedLibChapter == chapterIndex;

    final allChLabel = _resourceTab == 0
        ? (isMs ? 'Semua Nota Bab $chNum' : 'All Chapter $chNum Notes')
        : _resourceTab == 1
            ? (isMs ? 'Semua Formula Bab $chNum' : 'All Chapter $chNum Formulas')
            : (isMs ? 'Semua Cheatsheet Bab $chNum' : 'All Chapter $chNum Cheatsheet');

    return LearnSurface(
      onTap: canExpandSubtopics
          ? () {
              HapticFeedback.selectionClick();
              setState(() {
                _expandedLibChapter = isExpanded ? null : chapterIndex;
              });
            }
          : onTap,
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 13),
      borderColor: isExpanded ? c.primary.withValues(alpha: 0.45) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: isExpanded
                      ? c.primarySoft
                      : (hasContent ? c.surfaceElevated : c.surfaceSecondary),
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(
                    color: isExpanded
                        ? c.primary.withValues(alpha: 0.5)
                        : c.border.withValues(alpha: 0.75),
                  ),
                ),
                child: Center(
                  child: Text(
                    chNum.toString().padLeft(2, '0'),
                    style: TextStyle(
                      color: isExpanded
                          ? c.primary
                          : (hasContent ? c.textPrimary : c.textMuted),
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      chTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: hasContent ? c.textPrimary : c.textSecondary,
                        fontSize: 14.2,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      canExpandSubtopics
                          ? '${subtopics.length} ${isMs ? 'subtopik' : 'subtopics'} · $subtitle'
                          : subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: c.textMuted,
                        fontSize: 11.8,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              if (canExpandSubtopics)
                AnimatedRotation(
                  turns: isExpanded ? 0.5 : 0.0,
                  duration: const Duration(milliseconds: 180),
                  child: Icon(
                    CupertinoIcons.chevron_down,
                    size: 16,
                    color: isExpanded ? c.primary : c.textMuted,
                  ),
                )
              else
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                  decoration: BoxDecoration(
                    color: hasContent ? c.surfaceElevated : c.surfaceSecondary,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: c.border.withValues(alpha: 0.7)),
                  ),
                  child: Text(
                    trailing,
                    style: TextStyle(
                      color: hasContent ? c.textPrimary : c.textMuted,
                      fontSize: 11.2,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
            ],
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: !isExpanded
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(12, 6, 10, 6),
                      decoration: BoxDecoration(
                        color: c.surfaceSecondary,
                        borderRadius: BorderRadius.circular(12),
                        border:
                            Border.all(color: c.border.withValues(alpha: 0.6)),
                      ),
                      child: Column(
                        children: [
                          InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: onTap,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Row(
                                children: [
                                  Icon(
                                    _resourceTab == 1
                                        ? CupertinoIcons.function
                                        : (_resourceTab == 2
                                            ? CupertinoIcons.square_list_fill
                                            : CupertinoIcons.doc_text_fill),
                                    size: 14,
                                    color: c.primary,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      allChLabel,
                                      style: TextStyle(
                                        color: c.primary,
                                        fontSize: 12.6,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  Icon(
                                    CupertinoIcons.chevron_forward,
                                    size: 13,
                                    color: c.primary,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          Divider(
                            color: c.divider.withValues(alpha: 0.75),
                            height: 1,
                          ),
                          for (int s = 0; s < subtopics.length; s++) ...[
                            InkWell(
                              borderRadius: BorderRadius.circular(8),
                              onTap: () {
                                HapticFeedback.selectionClick();
                                if (_resourceTab == 0) {
                                  _openNotes(chapterIndex,
                                      initialSubtopicIndex: s);
                                } else if (_resourceTab == 1) {
                                  _openCheatsheet(
                                    ch,
                                    formulasOnly: true,
                                    initialSubtopicIndex: s,
                                  );
                                } else {
                                  _openCheatsheet(
                                    ch,
                                    formulasOnly: false,
                                    initialSubtopicIndex: s,
                                  );
                                }
                              },
                              child: Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 9),
                                child: Row(
                                  children: [
                                    SizedBox(
                                      width: 28,
                                      child: Text(
                                        '$chNum.${s + 1}',
                                        style: TextStyle(
                                          color: c.textMuted,
                                          fontSize: 11.8,
                                          fontWeight: FontWeight.w800,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures()
                                          ],
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Expanded(
                                      child: Text(
                                        subtopics[s],
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: c.textPrimary,
                                          fontSize: 12.8,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Icon(
                                      CupertinoIcons.chevron_forward,
                                      size: 12.5,
                                      color: c.textMuted,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            if (s + 1 < subtopics.length)
                              Divider(
                                color: c.divider.withValues(alpha: 0.45),
                                height: 1,
                              ),
                          ],
                        ],
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  List<QuizQuestion> _courseMistakeQuestions(LearnService learn) {
    final ids = learn.mistakeQuestionIds;
    if (ids.isEmpty) return const [];
    final out = <QuizQuestion>[];
    final seen = <String>{};
    for (final q in widget.course.questions) {
      if (ids.contains(q.id) && seen.add(q.id)) out.add(q);
    }
    for (final ch in widget.course.effectiveChapters) {
      for (final a in ch.assessments) {
        for (final q in a.questions) {
          if (ids.contains(q.id) && seen.add(q.id)) out.add(q);
        }
      }
    }
    return out;
  }

  void _startChapterTest(LearnChapter ch, int chapterIndex, bool isMs) {
    final chNum = _displayChapterNum(ch, chapterIndex);
    final chTitle = _cleanChapterTitle(ch, LearnService.instance.langCode);
    final pool = <QuizQuestion>[];
    final seen = <String>{};

    // Gather ALL quiz questions learned in this exact chapter
    for (final a in ch.assessments) {
      for (final q in a.questions) {
        if (seen.add(q.id)) pool.add(q);
      }
    }
    // Fallback to course questions only if this chapter has no dedicated questions yet
    if (pool.isEmpty) {
      for (final q in widget.course.questions) {
        if (seen.add(q.id)) pool.add(q);
      }
    }

    if (pool.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isMs
                ? 'Tiada soalan kuiz untuk Bab $chNum lagi.'
                : 'No quiz questions available for Chapter $chNum yet.',
          ),
        ),
      );
      return;
    }

    final testId = ch.chapterTests.isNotEmpty
        ? ch.chapterTests.first.id
        : '${ch.id}_test';

    final assessment = LearnQuizAssessment(
      id: testId,
      title: isMs ? 'Ujian Bab $chNum · $chTitle' : 'Chapter $chNum Test · $chTitle',
      description: isMs
          ? 'Semua soalan kuiz merangkumi Bab $chNum.'
          : 'All quiz questions covering Chapter $chNum.',
      kind: LearnAssessmentKind.chapterTest,
      questions: pool,
      config: widget.course.gamification.copyWith(
        enableTimer: true,
        timeLimitSeconds: 480,
        passingPercentage: 70,
        randomizeQuestions: true,
        completionBonusXp: 60,
      ),
    );

    Navigator.of(context)
        .push(
          CupertinoPageRoute(
            builder: (_) => LearnQuizEngineScreen(
              course: widget.course,
              chapter: ch,
              assessment: assessment,
            ),
          ),
        )
        .then((_) {
      if (mounted) setState(() {});
    });
  }

  void _startMistakeRetest(List<QuizQuestion> mistakes, bool isMs) {
    if (mistakes.isEmpty) return;
    final assessment = LearnQuizAssessment(
      id: '${widget.course.id}_mistake_revision',
      title: isMs
          ? '${widget.course.courseCode} · Ulang Kaji Soalan Salah'
          : '${widget.course.courseCode} · Mistake Revision Test',
      description: isMs
          ? 'Uji semula semua soalan yang pernah dijawab salah dalam subjek ini.'
          : 'Re-test every question you previously missed in this subject.',
      kind: LearnAssessmentKind.practiceExercise,
      questions: mistakes,
      config: widget.course.gamification.copyWith(
        enableHearts: false,
        enableTimer: false,
        allowRetryIncorrect: true,
        randomizeQuestions: true,
        completionBonusXp: 50,
      ),
    );
    Navigator.of(context)
        .push(
          CupertinoPageRoute(
            builder: (_) => LearnQuizEngineScreen(
              course: widget.course,
              chapter: widget.course.effectiveChapters.first,
              assessment: assessment,
            ),
          ),
        )
        .then((_) {
      if (mounted) setState(() {});
    });
  }

  void _openMistakeReviewSheet(LearnColors c, LearnService learn, bool isMs) {
    final lang = learn.langCode;
    HapticFeedback.selectionClick();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: c.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final mistakes = _courseMistakeQuestions(learn);
          return DraggableScrollableSheet(
            initialChildSize: mistakes.isEmpty ? 0.42 : 0.78,
            minChildSize: 0.35,
            maxChildSize: 0.92,
            expand: false,
            builder: (_, scrollCtrl) => SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 38,
                        height: 4,
                        decoration: BoxDecoration(
                          color: c.border,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                isMs ? 'Semak & Ulang Kaji Salah' : 'Review & Retest Mistakes',
                                style: TextStyle(
                                  color: c.textPrimary,
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                mistakes.isEmpty
                                    ? (isMs
                                        ? 'Tiada soalan salah direkodkan untuk ${widget.course.courseCode}'
                                        : 'No wrong answers recorded for ${widget.course.courseCode}')
                                    : '${mistakes.length} ${isMs ? 'soalan perlu diulang kaji' : 'questions ready for revision'}',
                                style: TextStyle(color: c.textSecondary, fontSize: 12.2),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.pop(ctx),
                          icon: Icon(CupertinoIcons.xmark_circle_fill, color: c.textMuted),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (mistakes.isNotEmpty) ...[
                      _TactileActionButton(
                        label: isMs
                            ? 'Uji Semula ${mistakes.length} Soalan Salah'
                            : 'Retest ${mistakes.length} Wrong Questions',
                        icon: CupertinoIcons.arrow_counterclockwise,
                        backgroundColor: c.primary,
                        lipColor: c.primaryPressed,
                        foregroundColor: c.onPrimary,
                        onTap: () {
                          Navigator.pop(ctx);
                          _startMistakeRetest(mistakes, isMs);
                        },
                      ),
                      const SizedBox(height: 14),
                      Expanded(
                        child: ListView.separated(
                          controller: scrollCtrl,
                          itemCount: mistakes.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 10),
                          itemBuilder: (_, idx) {
                            final q = mistakes[idx];
                            final qText = q.localizedQuestion(lang);
                            final expText = q.localizedExplanation(lang);
                            final opts = q.localizedOptions(lang);
                            final ansText = (q.correctOptionIndex >= 0 &&
                                    q.correctOptionIndex < opts.length)
                                ? opts[q.correctOptionIndex]
                                : (q.sampleAnswer.isNotEmpty
                                    ? q.sampleAnswer
                                    : (q.acceptableAnswers.isNotEmpty
                                        ? q.acceptableAnswers.first
                                        : ''));
                            return Container(
                              padding: const EdgeInsets.all(13),
                              decoration: BoxDecoration(
                                color: c.surfaceSecondary,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: c.border),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Text(
                                        '#${idx + 1}',
                                        style: TextStyle(
                                          color: c.primary,
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w800,
                                          fontFeatures: const [FontFeature.tabularFigures()],
                                        ),
                                      ),
                                      const Spacer(),
                                      GestureDetector(
                                        onTap: () async {
                                          HapticFeedback.selectionClick();
                                          await learn.clearMistake(q.id);
                                          setSheetState(() {});
                                          if (mounted) setState(() {});
                                        },
                                        child: Text(
                                          isMs ? 'Tanda Faham' : 'Mark Resolved',
                                          style: TextStyle(
                                            color: c.success,
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  FormattedStudyText(
                                    text: qText,
                                    colors: c,
                                    baseStyle: TextStyle(
                                      color: c.textPrimary,
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                      height: 1.35,
                                    ),
                                  ),
                                  if (ansText.isNotEmpty) ...[
                                    const SizedBox(height: 8),
                                    Container(
                                      width: double.infinity,
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10, vertical: 7),
                                      decoration: BoxDecoration(
                                        color: c.successSoft,
                                        borderRadius: BorderRadius.circular(9),
                                      ),
                                      child: FormattedStudyText(
                                        text:
                                            '${isMs ? 'Jawapan' : 'Answer'}: $ansText',
                                        colors: c,
                                        baseStyle: TextStyle(
                                          color: c.success,
                                          fontSize: 12.2,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ],
                                  if (expText.isNotEmpty) ...[
                                    const SizedBox(height: 7),
                                    FormattedStudyText(
                                      text: expText,
                                      colors: c,
                                      baseStyle: TextStyle(
                                        color: c.textSecondary,
                                        fontSize: 12,
                                        height: 1.38,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                    ] else ...[
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: c.surfaceSecondary,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: c.border),
                        ),
                        child: Column(
                          children: [
                            Icon(CupertinoIcons.checkmark_seal_fill,
                                color: c.success, size: 30),
                            const SizedBox(height: 8),
                            Text(
                              isMs
                                  ? 'Semua Bersih!'
                                  : 'All Clear!',
                              style: TextStyle(
                                color: c.textPrimary,
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              isMs
                                  ? 'Mana-mana soalan yang anda jawab salah dalam kuiz subjek ini akan disimpan automatik di sini untuk semakan dan ujian semula.'
                                  : 'Any question you miss in this subject will automatically appear here for review and re-testing.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: c.textSecondary,
                                fontSize: 12.4,
                                height: 1.4,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildExamTab(LearnColors c, LearnService learn, bool isMs) {
    final lang = learn.langCode;
    final qCount = (widget.course.finalAssessment?.questions ?? widget.course.questions).length;
    final best = learn.bestScoreForAssessment(
      widget.course.finalAssessment?.id ?? '${widget.course.id}_final_exam',
    );
    final totalChapters = widget.filteredChapters.length;
    final mistakes = _courseMistakeQuestions(learn);

    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 84),
      children: [
        // 1. Featured Final Exam Card
        LearnSurface(
          padding: const EdgeInsets.all(16),
          borderColor: c.primary.withValues(alpha: 0.4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: c.primarySoft,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: c.primary.withValues(alpha: 0.35)),
                    ),
                    child: Icon(CupertinoIcons.rosette, color: c.primary, size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isMs ? 'PEPERIKSAAN AKHIR' : 'FINAL EXAMINATION',
                          style: TextStyle(
                            color: c.primary,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.7,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isMs ? 'Ujian Komprehensif Subjek' : 'Comprehensive Subject Exam',
                          style: TextStyle(
                            color: c.textPrimary,
                            fontSize: 15.8,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: c.surfaceSecondary,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: c.border),
                    ),
                    child: Text(
                      '$best%',
                      style: TextStyle(
                        color: best >= 65 ? c.success : c.textPrimary,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                '$qCount ${isMs ? 'soalan' : 'questions'} · $totalChapters ${isMs ? 'bab' : 'chapters'} · ${isMs ? 'Bermasa 10 min' : '10 min timed'}',
                style: TextStyle(
                  color: c.textSecondary,
                  fontSize: 12.2,
                  fontWeight: FontWeight.w500,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 14),
              _TactileActionButton(
                label: isMs ? 'Mula Peperiksaan Akhir' : 'Start Final Exam',
                icon: CupertinoIcons.play_fill,
                backgroundColor: c.primary,
                lipColor: c.primaryPressed,
                foregroundColor: c.onPrimary,
                onTap: widget.onStartFinalAssessment,
              ),
            ],
          ),
        ),

        const SizedBox(height: 12),

        // 2. Mistake Review & Revision Card (Moved here from Play!)
        LearnSurface(
          onTap: () => _openMistakeReviewSheet(c, learn, isMs),
          padding: const EdgeInsets.all(14),
          borderColor: mistakes.isNotEmpty
              ? c.warning.withValues(alpha: 0.45)
              : null,
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: mistakes.isNotEmpty ? c.warningSoft : c.successSoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  mistakes.isNotEmpty
                      ? CupertinoIcons.arrow_counterclockwise_circle_fill
                      : CupertinoIcons.checkmark_seal_fill,
                  color: mistakes.isNotEmpty ? c.warning : c.success,
                  size: 21,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isMs ? 'Semak & Ulang Kaji Salah' : 'Mistake Review & Revision',
                      style: TextStyle(
                        color: c.textPrimary,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      mistakes.isNotEmpty
                          ? (isMs
                              ? '${mistakes.length} soalan salah sedia disemak & diuji semula'
                              : '${mistakes.length} missed questions ready to review & retest')
                          : (isMs
                              ? 'Tiada kesilapan direkodkan · Semua bersih'
                              : 'No mistakes recorded · All clear'),
                      style: TextStyle(
                        color: c.textSecondary,
                        fontSize: 11.8,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: mistakes.isNotEmpty ? c.warningSoft : c.surfaceElevated,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: mistakes.isNotEmpty
                        ? c.warning.withValues(alpha: 0.45)
                        : c.border,
                  ),
                ),
                child: Text(
                  mistakes.isNotEmpty
                      ? '${mistakes.length}'
                      : (isMs ? 'Semak' : 'Review'),
                  style: TextStyle(
                    color: mistakes.isNotEmpty ? c.warning : c.textPrimary,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 12),

        // 3. Two-Column Quick Prep Row (Mixed Quiz + Master Sheet)
        Row(
          children: [
            Expanded(
              child: LearnSurface(
                onTap: widget.onStartMixedQuiz,
                padding: const EdgeInsets.all(13),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: c.surfaceElevated,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(CupertinoIcons.shuffle, size: 17, color: c.textPrimary),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      isMs ? 'Kuiz Campuran' : 'Mixed Quiz',
                      style: TextStyle(
                        color: c.textPrimary,
                        fontSize: 13.8,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isMs ? 'Soalan rawak semua bab' : 'Shuffled all chapters',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: c.textMuted, fontSize: 11.4),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: LearnSurface(
                onTap: () => _openCheatsheet(null),
                padding: const EdgeInsets.all(13),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: c.surfaceElevated,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(CupertinoIcons.bolt_fill, size: 17, color: c.warning),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      isMs ? 'Cheatsheet Penuh' : 'Master Sheet',
                      style: TextStyle(
                        color: c.textPrimary,
                        fontSize: 13.8,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isMs ? 'Semua formula & tip' : 'All formulas & tips',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: c.textMuted, fontSize: 11.4),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),

        const SizedBox(height: 20),

        // 3. Chapter Mastery Tests Section
        Padding(
          padding: const EdgeInsets.only(bottom: 10, left: 2),
          child: Text(
            isMs ? 'UJIAN MENGIKUT BAB' : 'CHAPTER TESTS',
            style: TextStyle(
              color: c.textMuted,
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.6,
            ),
          ),
        ),
        for (int i = 0; i < widget.filteredChapters.length; i++) ...[
          () {
            final entry = widget.filteredChapters[i];
            final ch = entry.chapter;
            final chNum = _displayChapterNum(ch, entry.index);
            final chTitle = _cleanChapterTitle(ch, lang);
            final testId = ch.chapterTests.isNotEmpty
                ? ch.chapterTests.first.id
                : '${ch.id}_test';
            final score = learn.bestScoreForAssessment(testId);
            final passed = score >= 70;

            return LearnSurface(
              onTap: () => _startChapterTest(ch, entry.index, isMs),
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: passed ? c.successSoft : c.surfaceElevated,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Center(
                      child: passed
                          ? Icon(CupertinoIcons.checkmark_alt, color: c.success, size: 17)
                          : Text(
                              chNum.toString().padLeft(2, '0'),
                              style: TextStyle(
                                color: c.textPrimary,
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          chTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: c.textPrimary,
                            fontSize: 13.8,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${isMs ? 'Ujian Bab' : 'Chapter Test'} $chNum · ${isMs ? 'Terbaik' : 'Best'} $score%',
                          style: TextStyle(
                            color: c.textMuted,
                            fontSize: 11.5,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(CupertinoIcons.chevron_forward, size: 15, color: c.textMuted),
                ],
              ),
            );
          }(),
          if (i + 1 < widget.filteredChapters.length) const SizedBox(height: 9),
        ],
      ],
    );
  }
}

class _SimpleFlatRow extends StatelessWidget {
  final LearnColors c;
  final IconData icon;
  final String title;
  final String subtitle;
  final String trailing;
  final bool accented;
  final VoidCallback onTap;

  const _SimpleFlatRow({
    required this.c,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.trailing,
    this.accented = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return LearnSurface(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      borderColor: accented ? c.primary.withValues(alpha: 0.4) : null,
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: accented ? c.primarySoft : c.surfaceElevated,
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(
              icon,
              size: 19,
              color: accented ? c.primary : c.textPrimary,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: c.textSecondary, fontSize: 12),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            trailing,
            style: TextStyle(
              color: accented ? c.primary : c.textMuted,
              fontSize: 12.2,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

/// Clean Duolingo-style Chapter Workspace (Draft Mode Only)
class GlassSkeuoChapterPathView extends StatelessWidget {
  final LearningTopic course;
  final List<LearnChapter> chapters;
  final int chapterIndex;
  final bool isBookmarked;
  final bool isChapterDone;
  final int readingPct;
  final List<LearnQuizAssessment> quizzes;
  final List<LearnQuizAssessment> chapterTests;
  final List<LearnVideoLesson> videos;
  final ValueChanged<int> onSelectChapter;
  final VoidCallback onToggleLanguage;
  final VoidCallback onToggleBookmark;
  final VoidCallback onOpenNotes;
  final VoidCallback onOpenCheatsheet;
  final VoidCallback onOpenVideo;
  final ValueChanged<LearnQuizAssessment> onStartQuiz;

  const GlassSkeuoChapterPathView({
    super.key,
    required this.course,
    required this.chapters,
    required this.chapterIndex,
    required this.isBookmarked,
    required this.isChapterDone,
    required this.readingPct,
    required this.quizzes,
    required this.chapterTests,
    required this.videos,
    required this.onSelectChapter,
    required this.onToggleLanguage,
    required this.onToggleBookmark,
    required this.onOpenNotes,
    required this.onOpenCheatsheet,
    required this.onOpenVideo,
    required this.onStartQuiz,
  });

  static const _curve = [0.0, -0.44, 0.0, 0.44];

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final learn = LearnService.instance;
    final lang = learn.langCode;
    final isMs = learn.preferredLanguage == LearnLanguage.ms;
    final chapter = chapters[chapterIndex.clamp(0, chapters.length - 1)];
    final chNum = _displayChapterNum(chapter, chapterIndex);
    final subtopics = _resolveSubtopics(chapter, lang);

    void openSubtopicNotes(int subIdx) {
      Navigator.of(context).push(
        CupertinoPageRoute(
          builder: (_) => LearnStudyNotesScreen(
            course: course,
            initialChapterIndex: chapterIndex,
            initialSubtopicIndex: subIdx,
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: c.background,
      appBar: CupertinoNavigationBar(
        backgroundColor: c.surface.withValues(alpha: 0.94),
        border: Border(bottom: BorderSide(color: c.border, width: 0.7)),
        leading: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => Navigator.of(context).maybePop(),
          child: Icon(CupertinoIcons.back, color: c.textPrimary),
        ),
        middle: Text(
          '${isMs ? 'Bab' : 'Chapter'} $chNum',
          style: TextStyle(color: c.textPrimary, fontWeight: FontWeight.w800),
        ),
        trailing: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: onToggleBookmark,
          child: Icon(
            isBookmarked ? CupertinoIcons.bookmark_fill : CupertinoIcons.bookmark,
            color: isBookmarked ? c.primary : c.textSecondary,
            size: 19,
          ),
        ),
      ),
      body: StitchDotGridBackdrop(
        child: FutureBuilder<void>(
          future: _DuolingoNodeMasteryStore.instance.ensureLoaded(),
          builder: (ctx, _) => StatefulBuilder(
            builder: (ctx, refreshPath) {
              // Build all chapter questions pool for spaced-repetition round mixing
              final allChapterQuestions = <QuizQuestion>[];
              final seenQ = <String>{};
              void addQ(Iterable<QuizQuestion> list) {
                for (final q in list) {
                  if (seenQ.add(q.id)) allChapterQuestions.add(q);
                }
              }
              for (final a in chapter.assessments) {
                addQ(a.questions);
              }
              addQ(course.questions);

              bool isSubjectiveOrTypedQuestion(QuizQuestion q) {
                if (q.isSubjective) return true;
                final tid = q.effectiveCanonicalTypeId.toLowerCase();
                const typedIds = {
                  'numerical',
                  'math_response',
                  'fill_in_blank',
                  'fill_in_the_blank',
                  'short_answer',
                  'long_answer',
                  'explain_why',
                  'show_your_working',
                  'structured_problem_solving',
                  'unit_conversion',
                  'problem_solving',
                  'calculation_steps',
                  'equation_completion',
                  'cloze_type',
                  'code_completion',
                  'code_write_run',
                  'flowchart_builder',
                  'pseudocode_completion',
                };
                if (q.type == QuizQuestionType.mathResponse ||
                    q.type == QuizQuestionType.typeAnswer ||
                    q.type == QuizQuestionType.shortAnswer ||
                    q.type == QuizQuestionType.longAnswer ||
                    q.type == QuizQuestionType.flowchartBuilder ||
                    q.type == QuizQuestionType.pseudocodeBuilder) {
                  return true;
                }
                if (q.type == QuizQuestionType.fillInBlank &&
                    (q.options.isEmpty || q.correctOptionIndex < 0)) {
                  return true;
                }
                return typedIds.contains(tid) &&
                    (q.options.isEmpty || q.correctOptionIndex < 0);
              }

              int difficultyRank(QuizQuestion q) {
                final d = q.difficulty.trim().toLowerCase();
                if (d.contains('easy') ||
                    d.contains('basic') ||
                    d.contains('senang') ||
                    d.contains('mudah')) {
                  return 0;
                }
                if (d.contains('medium') ||
                    d.contains('inter') ||
                    d.contains('sederhana')) {
                  return 1;
                }
                if (d.contains('hard') ||
                    d.contains('adv') ||
                    d.contains('susah') ||
                    d.contains('trick') ||
                    d.contains('trap')) {
                  return 2;
                }
                if (d.contains('expert') ||
                    d.contains('pakar') ||
                    d.contains('boss')) {
                  return 3;
                }
                return 1;
              }

              List<QuizQuestion> sortObjectiveFirstEasyToHard(
                Iterable<QuizQuestion> src,
              ) {
                final list = List<QuizQuestion>.from(src);
                final indexMap = <String, int>{
                  for (int i = 0; i < list.length; i++) list[i].id: i,
                };
                list.sort((a, b) {
                  final subjA = isSubjectiveOrTypedQuestion(a) ? 1 : 0;
                  final subjB = isSubjectiveOrTypedQuestion(b) ? 1 : 0;
                  if (subjA != subjB) return subjA.compareTo(subjB);
                  final diffA = difficultyRank(a);
                  final diffB = difficultyRank(b);
                  if (diffA != diffB) return diffA.compareTo(diffB);
                  return (indexMap[a.id] ?? 0).compareTo(indexMap[b.id] ?? 0);
                });
                return list;
              }

              bool matchesSubtopicTag(
                String? rawTag,
                String targetCode,
                int targetSubIndex,
              ) {
                final tag = (rawTag ?? '').trim();
                if (tag.isEmpty) return false;
                if (tag == targetCode || tag.startsWith('$targetCode.')) {
                  return true;
                }
                final targetParts = targetCode.split('.');
                if (targetParts.length == 2) {
                  return RegExp('^\\d+\\.${targetSubIndex + 1}(?:\\.|\$)')
                      .hasMatch(tag);
                }
                return false;
              }

              List<StudyNoteBlock> resolveBlocksForNode({
                required String nodeCode,
                required String nodeTitle,
                required int subIndex,
              }) {
                final nonEmptyBlocks = chapter.noteBlocks
                    .where((b) =>
                        b.localizedContent(lang).trim().isNotEmpty ||
                        b.localizedItems(lang).isNotEmpty)
                    .toList();
                if (nonEmptyBlocks.isEmpty) return const [];

                final tagged = nonEmptyBlocks
                    .where((b) => matchesSubtopicTag(b.stepTag, nodeCode, subIndex))
                    .toList();
                if (tagged.isNotEmpty) return tagged;

                final cleanWords = nodeTitle
                    .toLowerCase()
                    .replaceFirst(RegExp(r'^\d+(?:\.\d+)+\s*'), '')
                    .split(RegExp(r'[^a-z0-9]+'))
                    .where((w) => w.length >= 4)
                    .toList();
                if (cleanWords.isNotEmpty) {
                  final keywordMatched = nonEmptyBlocks.where((b) {
                    final hay =
                        '${b.localizedTitle(lang)} ${b.localizedContent(lang)}'
                            .toLowerCase();
                    if (hay.contains(nodeCode.toLowerCase())) return true;
                    int hits = 0;
                    for (final w in cleanWords) {
                      if (hay.contains(w)) hits++;
                    }
                    return hits >= math.min(2, cleanWords.length);
                  }).toList();
                  if (keywordMatched.isNotEmpty) return keywordMatched;
                }

                if (subtopics.length > 1) {
                  final total = nonEmptyBlocks.length;
                  final start =
                      ((subIndex * total) / subtopics.length).floor().clamp(0, total - 1);
                  final end = math
                      .max(
                        start + 1,
                        (((subIndex + 1) * total) / subtopics.length).ceil(),
                      )
                      .clamp(1, total);
                  return nonEmptyBlocks.sublist(start, end);
                }
                return nonEmptyBlocks;
              }

              LearnQuizAssessment? findDedicatedQuizForNode(
                String targetCode,
                int targetNodeIdx,
                int totalNodes,
                int targetSubIdx,
              ) {
                for (final a in chapter.assessments) {
                  if (a.kind == LearnAssessmentKind.chapterTest) continue;
                  if (matchesSubtopicTag(
                    a.targetSubtopic,
                    targetCode,
                    targetSubIdx,
                  )) {
                    return a;
                  }
                  final idLow = a.id.toLowerCase();
                  final titleLow = a.title.toLowerCase();
                  if (idLow.contains('sub_${targetSubIdx + 1}') ||
                      idLow.contains('sub${targetSubIdx + 1}_') ||
                      idLow.endsWith('sub${targetSubIdx + 1}') ||
                      titleLow.contains(targetCode.toLowerCase())) {
                    return a;
                  }
                }
                if (quizzes.length >= totalNodes && targetNodeIdx < quizzes.length) {
                  return quizzes[targetNodeIdx];
                }
                return null;
              }

              List<QuizQuestion> resolveDedicatedQuestionsForNode({
                required String targetCode,
                required int targetNodeIdx,
                required int totalNodes,
                required int targetSubIdx,
              }) {
                final dedicatedQuiz = findDedicatedQuizForNode(
                  targetCode,
                  targetNodeIdx,
                  totalNodes,
                  targetSubIdx,
                );
                if (dedicatedQuiz != null && dedicatedQuiz.questions.isNotEmpty) {
                  return List<QuizQuestion>.from(dedicatedQuiz.questions);
                }
                final taggedQs = allChapterQuestions
                    .where(
                      (q) => matchesSubtopicTag(
                        q.subtopicTag,
                        targetCode,
                        targetSubIdx,
                      ),
                    )
                    .toList();
                if (taggedQs.isNotEmpty) return taggedQs;

                if (allChapterQuestions.isEmpty) return const [];
                final safeTotal = math.max(1, totalNodes);
                if (allChapterQuestions.length >= safeTotal) {
                  final start =
                      ((targetNodeIdx * allChapterQuestions.length) / safeTotal)
                          .floor()
                          .clamp(0, allChapterQuestions.length - 1);
                  final end = math
                      .max(
                        start + 1,
                        (((targetNodeIdx + 1) * allChapterQuestions.length) /
                                safeTotal)
                            .floor(),
                      )
                      .clamp(1, allChapterQuestions.length);
                  return allChapterQuestions.sublist(start, end);
                }
                return [
                  allChapterQuestions[targetNodeIdx % allChapterQuestions.length],
                ];
              }

              void startSpacedRepetitionRound({
                required String nodeKey,
                required String nodeCode,
                required String nodeTitle,
                required int nodeIdx,
                required int totalNodes,
                required int subIndex,
                required int roundNumber, // 1..5
                bool fromPreRoundNotes = false,
                List<({String code, int subIdx})> orderedNodes = const [],
              }) {
                final pool = allChapterQuestions;
                if (pool.isEmpty) {
                  if (quizzes.isNotEmpty) {
                    onStartQuiz(quizzes[subIndex % quizzes.length]);
                  }
                  return;
                }

                final rawNodeQs = resolveDedicatedQuestionsForNode(
                  targetCode: nodeCode,
                  targetNodeIdx: nodeIdx,
                  totalNodes: totalNodes,
                  targetSubIdx: subIndex,
                );
                final authoredReviews = rawNodeQs
                    .where((q) => q.isSpacedReviewQuestion)
                    .toList();
                final coreNewSubtopicQs = rawNodeQs
                    .where((q) => !q.isSpacedReviewQuestion)
                    .toList();
                final effectiveNewQs = coreNewSubtopicQs.isNotEmpty
                    ? coreNewSubtopicQs
                    : rawNodeQs;

                final usedIds = <String>{};
                final reviewGateQs = <QuizQuestion>[];

                // When entering Subtopic 2+ (including Round 1!), start with 1-2 review questions
                // from previous subtopics before introducing the new subtopic's questions.
                if (nodeIdx > 0) {
                  if (authoredReviews.isNotEmpty) {
                    final sortedAuthored =
                        sortObjectiveFirstEasyToHard(authoredReviews);
                    final offset = (roundNumber - 1) % sortedAuthored.length;
                    final rotated = [
                      ...sortedAuthored.sublist(offset),
                      ...sortedAuthored.sublist(0, offset),
                    ];
                    for (final rq in rotated.take(2)) {
                      if (usedIds.add(rq.id)) reviewGateQs.add(rq);
                    }
                  } else {
                    final prevCandidates = <QuizQuestion>[];
                    // Prioritize immediately preceding subtopic first, then earlier ones
                    for (int p = nodeIdx - 1; p >= 0; p--) {
                      final prevMeta = p < orderedNodes.length
                          ? orderedNodes[p]
                          : (code: '$chNum.${p + 1}', subIdx: p);
                      final prevQs = resolveDedicatedQuestionsForNode(
                        targetCode: prevMeta.code,
                        targetNodeIdx: p,
                        totalNodes: totalNodes,
                        targetSubIdx: prevMeta.subIdx,
                      ).where((q) => !q.isSpacedReviewQuestion).toList();
                      // Prefer objective questions for smooth warm-up revision
                      final prevObj = prevQs
                          .where((q) => !isSubjectiveOrTypedQuestion(q))
                          .toList();
                      for (final pq in [...prevObj, ...prevQs]) {
                        if (!effectiveNewQs.any((nq) => nq.id == pq.id) &&
                            !prevCandidates.any(( ex) => ex.id == pq.id)) {
                          prevCandidates.add(pq);
                        }
                      }
                    }
                    if (prevCandidates.isNotEmpty) {
                      final targetReviewCount =
                          prevCandidates.length >= 2 ? 2 : 1;
                      final startOffset =
                          ((roundNumber - 1) * targetReviewCount) %
                              prevCandidates.length;
                      for (int k = 0;
                          k < prevCandidates.length &&
                              reviewGateQs.length < targetReviewCount;
                          k++) {
                        final picked = prevCandidates[
                            (startOffset + k) % prevCandidates.length];
                        if (usedIds.add(picked.id)) {
                          final existingData = picked.interactionData ?? const {};
                          reviewGateQs.add(
                            picked.copyWith(
                              interactionData: {
                                ...existingData,
                                'isReview': true,
                              },
                            ),
                          );
                        }
                      }
                    }
                  }
                }

                // Separate new subtopic questions into Objective (first) and Subjective/Typed (last),
                // each ordered strictly from Easy -> Hard/Tricky.
                final sortedNew = sortObjectiveFirstEasyToHard(effectiveNewQs);
                final objPool = sortedNew
                    .where((q) =>
                        !isSubjectiveOrTypedQuestion(q) &&
                        !usedIds.contains(q.id))
                    .toList();
                final subjPool = sortedNew
                    .where((q) =>
                        isSubjectiveOrTypedQuestion(q) &&
                        !usedIds.contains(q.id))
                    .toList();

                List<QuizQuestion> selectWindow(
                  List<QuizQuestion> bucket,
                  int desired,
                ) {
                  if (bucket.isEmpty || desired <= 0) return const [];
                  if (bucket.length <= desired) return bucket;
                  final rngOffset =
                      ((roundNumber - 1) * 2) % bucket.length;
                  final rotated = [
                    ...bucket.sublist(rngOffset),
                    ...bucket.sublist(0, rngOffset),
                  ];
                  return sortObjectiveFirstEasyToHard(rotated.take(desired));
                }

                final maxNewQuestions = reviewGateQs.isNotEmpty ? 6 : 8;
                final desiredSubj = subjPool.isEmpty
                    ? 0
                    : math.min(2, math.max(1, subjPool.length));
                final desiredObj = math.max(1, maxNewQuestions - desiredSubj);

                final chosenObj = selectWindow(objPool, desiredObj);
                final chosenSubj = selectWindow(subjPool, desiredSubj);

                final roundQs = <QuizQuestion>[
                  ...reviewGateQs,
                  ...chosenObj,
                  ...chosenSubj,
                ];
                for (final q in roundQs) {
                  usedIds.add(q.id);
                }

                // Top up only if this subtopic had fewer than 3 questions total, keeping Objective -> Subjective order
                if (roundQs.length < 3 && sortedNew.length > roundQs.length) {
                  for (final extra in sortedNew) {
                    if (roundQs.length >= 4) break;
                    if (usedIds.add(extra.id)) roundQs.add(extra);
                  }
                }

                final dedicatedQuiz = findDedicatedQuizForNode(
                  nodeCode,
                  nodeIdx,
                  totalNodes,
                  subIndex,
                );
                final subBlocks = resolveBlocksForNode(
                  nodeCode: nodeCode,
                  nodeTitle: nodeTitle,
                  subIndex: subIndex,
                );
                final scopedPrimerCards = (dedicatedQuiz != null &&
                        dedicatedQuiz.preQuizCards.isNotEmpty)
                    ? dedicatedQuiz.preQuizCards
                    : <PreQuizPrimerCard>[
                        if (subBlocks.isNotEmpty)
                          PreQuizPrimerCard(
                            title: '$nodeCode · $nodeTitle',
                            badge: isMs ? 'Nota Subtopik' : 'Subtopic Briefing',
                            bullets: subBlocks
                                .take(3)
                                .map((b) {
                                  final t = b.localizedTitle(lang).trim();
                                  final body = b.localizedContent(lang).trim();
                                  final firstItem =
                                      b.localizedItems(lang).firstOrNull ?? '';
                                  final text = body.isNotEmpty ? body : firstItem;
                                  return t.isNotEmpty && text.isNotEmpty
                                      ? '**$t:** $text'
                                      : (text.isNotEmpty ? text : t);
                                })
                                .where((s) => s.trim().isNotEmpty)
                                .toList(),
                          ),
                      ];

                final engineAssessment =
                    FiveRoundQuizEngine.resolveRoundAssessment(
                  chapter: chapter,
                  nodeKey: nodeKey,
                  subtopicCode: nodeCode,
                  subtopicIndex: nodeIdx,
                  roundNumber: roundNumber,
                  isMs: isMs,
                  baseConfig: course.gamification,
                  fallbackPrimerCards: scopedPrimerCards,
                );
                final roundAssessment = engineAssessment.questions.isNotEmpty
                    ? engineAssessment
                    : LearnQuizAssessment(
                        id: '${nodeKey}_r$roundNumber',
                        title:
                            '$nodeCode · ${isMs ? 'Pusingan' : 'Round'} $roundNumber/5',
                        kind: LearnAssessmentKind.interactiveQuiz,
                        questions: roundQs,
                        preQuizCards: scopedPrimerCards,
                        targetSubtopic: nodeCode,
                        roundNumber: roundNumber,
                        passingThreshold:
                            FiveRoundQuizEngine.defaultPassingThreshold,
                        config: course.gamification.copyWith(
                          randomizeQuestions: false,
                        ),
                      );

                final prevAttemptCount = learn.quizAttempts.length;
                Navigator.of(context)
                    .push(
                      CupertinoPageRoute(
                        builder: (_) => LearnQuizEngineScreen(
                          course: course,
                          chapter: chapter,
                          assessment: roundAssessment,
                          preserveQuestionOrder: true,
                          showPreQuizPrimer: !fromPreRoundNotes,
                        ),
                      ),
                    )
                    .then((_) async {
                  if (learn.quizAttempts.length > prevAttemptCount) {
                    final latest = learn.quizAttempts.first;
                    await _DuolingoNodeMasteryStore.instance.recordRound(
                      nodeKey,
                      latest.scorePercent,
                      attemptedRound: roundNumber,
                      passingThreshold: roundAssessment.effectivePassingPercentage,
                    );
                    refreshPath(() {});
                  }
                });
              }

              void openPreRoundNotesScreen({
                required String nodeKey,
                required String nodeCode,
                required String nodeTitle,
                required int nodeIdx,
                required int totalNodes,
                required int subIndex,
                List<({String code, int subIdx})> orderedNodes = const [],
              }) {
                // Collect dedicated concept notes strictly for THIS subtopic before Round 1
                final previewBlocks = resolveBlocksForNode(
                  nodeCode: nodeCode,
                  nodeTitle: nodeTitle,
                  subIndex: subIndex,
                ).take(6).toList();

                Navigator.of(context).push(
                  CupertinoPageRoute<void>(
                    builder: (screenCtx) => Scaffold(
                      backgroundColor: c.background,
                      appBar: CupertinoNavigationBar(
                        backgroundColor: c.background.withValues(alpha: 0.94),
                        border: null,
                        leading: CupertinoButton(
                          padding: EdgeInsets.zero,
                          onPressed: () => Navigator.of(screenCtx).maybePop(),
                          child: Icon(CupertinoIcons.back, color: c.textPrimary),
                        ),
                        middle: Text(
                          '$nodeCode · ${isMs ? 'Nota Ringkas' : 'Quick Notes'}',
                          style: TextStyle(
                            color: c.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      body: Column(
                        children: [
                          Expanded(
                            child: ListView(
                              physics: const BouncingScrollPhysics(),
                              padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
                              children: [
                                Text(
                                  '${isMs ? 'SEBELUM MULA PUSINGAN 1/5' : 'BEFORE ROUND 1 OF 5'} · $nodeCode',
                                  style: TextStyle(
                                    color: c.primary,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.65,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                FormattedStudyText(
                                  text: nodeTitle,
                                  colors: c,
                                  baseStyle: TextStyle(
                                    color: c.textPrimary,
                                    fontSize: 22,
                                    fontWeight: FontWeight.w800,
                                    height: 1.22,
                                    letterSpacing: -0.3,
                                  ),
                                ),
                                const SizedBox(height: 16),
                                Divider(color: c.divider, height: 1),
                                const SizedBox(height: 20),
                                for (int bi = 0; bi < previewBlocks.length; bi++) ...[
                                  () {
                                    final b = previewBlocks[bi];
                                    final bTitle = b.localizedTitle(lang).trim();
                                    final bContent = b.localizedContent(lang).trim();
                                    final bItems = b.localizedItems(lang);
                                    return Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        if (bTitle.isNotEmpty) ...[
                                          FormattedStudyText(
                                            text: bTitle,
                                            colors: c,
                                            baseStyle: TextStyle(
                                              color: c.textPrimary,
                                              fontSize: 15,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          const SizedBox(height: 6),
                                        ],
                                        if (bContent.isNotEmpty)
                                          b.type == StudyNoteBlockType.equation
                                              ? FormattedStudyText
                                                  .buildEquationBlockContent(
                                                  rawContent: bContent,
                                                  colors: c,
                                                  readingStyle: TextStyle(
                                                    color: c.textSecondary,
                                                    fontSize: 14.2,
                                                    height: 1.58,
                                                  ),
                                                )
                                              : FormattedStudyText(
                                                  text: bContent,
                                                  colors: c,
                                                  baseStyle: TextStyle(
                                                    color: c.textSecondary,
                                                    fontSize: 14.2,
                                                    height: 1.58,
                                                  ),
                                                ),
                                        if (bItems.isNotEmpty) ...[
                                          if (bContent.isNotEmpty)
                                            const SizedBox(height: 6),
                                          for (final item in bItems.take(4))
                                            Padding(
                                              padding: const EdgeInsets.only(bottom: 6),
                                              child: Row(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Padding(
                                                    padding: const EdgeInsets.only(top: 8),
                                                    child: Container(
                                                      width: 4.5,
                                                      height: 4.5,
                                                      decoration: BoxDecoration(
                                                        color: c.primary,
                                                        shape: BoxShape.circle,
                                                      ),
                                                    ),
                                                  ),
                                                  const SizedBox(width: 9),
                                                  Expanded(
                                                    child: FormattedStudyText(
                                                      text: item,
                                                      colors: c,
                                                      baseStyle: TextStyle(
                                                        color: c.textSecondary,
                                                        fontSize: 13.8,
                                                        height: 1.5,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                        ],
                                      ],
                                    );
                                  }(),
                                  if (bi + 1 < previewBlocks.length)
                                    const SizedBox(height: 22),
                                ],
                              ],
                            ),
                          ),
                          // Sticky Ready -> Start Quiz Dock
                          Container(
                            padding: EdgeInsets.fromLTRB(
                              20,
                              12,
                              20,
                              MediaQuery.paddingOf(screenCtx).bottom + 16,
                            ),
                            decoration: BoxDecoration(
                              color: c.background,
                              border: Border(
                                top: BorderSide(color: c.divider, width: 0.7),
                              ),
                            ),
                            child: _TactileActionButton(
                              label: isMs
                                  ? 'Sedia · Mula Kuiz (1/5)'
                                  : 'Ready · Start Quiz (1/5)',
                              icon: CupertinoIcons.play_fill,
                              backgroundColor: c.primary,
                              lipColor: c.primaryPressed,
                              foregroundColor: c.onPrimary,
                              onTap: () {
                                Navigator.of(screenCtx).pop();
                                startSpacedRepetitionRound(
                                  nodeKey: nodeKey,
                                  nodeCode: nodeCode,
                                  nodeTitle: nodeTitle,
                                  nodeIdx: nodeIdx,
                                  totalNodes: totalNodes,
                                  subIndex: subIndex,
                                  roundNumber: 1,
                                  fromPreRoundNotes: true,
                                  orderedNodes: orderedNodes,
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

              return ListView(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 84),
                children: [
          // Chapter Banner (Strictly THIS chapter only; go back out to pick another chapter)
          _ChapterUnitBanner(
            c: c,
            chapter: chapter,
            chapterIndex: chapterIndex,
            lang: lang,
            isMs: isMs,
            isPrimaryUnit: true,
            onTapGuidebook: () => openSubtopicNotes(0),
          ),
          const SizedBox(height: 14),

          // Quick 5-Format Study Strip (Nota | Formula | Cheat | Video | Audio)
          Row(
            children: [
              Expanded(
                child: _MiniStudyIconBtn(
                  c: c,
                  icon: CupertinoIcons.doc_text_fill,
                  label: isMs ? 'Nota' : 'Notes',
                  onTap: () => openSubtopicNotes(0),
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: _MiniStudyIconBtn(
                  c: c,
                  icon: CupertinoIcons.function,
                  label: 'Formula',
                  onTap: () {
                    Navigator.of(context).push(
                      CupertinoPageRoute(
                        builder: (_) => LearnCheatsheetScreen(
                          course: course,
                          chapter: chapter,
                          formulasOnly: true,
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: _MiniStudyIconBtn(
                  c: c,
                  icon: CupertinoIcons.square_list_fill,
                  label: 'Cheat',
                  onTap: onOpenCheatsheet,
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: _MiniStudyIconBtn(
                  c: c,
                  icon: CupertinoIcons.play_rectangle_fill,
                  label: 'Video',
                  onTap: () {
                    Navigator.of(context).push(
                      CupertinoPageRoute(
                        builder: (_) => DraftVideoStudyScreen(
                          course: course,
                          chapter: chapter,
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: _MiniStudyIconBtn(
                  c: c,
                  icon: CupertinoIcons.headphones,
                  label: 'Audio',
                  onTap: () {
                    Navigator.of(context).push(
                      CupertinoPageRoute(
                        builder: (_) => DraftPodcastStudyScreen(
                          course: course,
                          chapter: chapter,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),

          const SizedBox(height: 22),

          // Duolingo-style Deep Winding Snake Path:
          // Section Divider (Subtopic 1.1) -> Mini-Subtopic 3D Snake Nodes (1.1.1, 1.1.2, 1.1.3)
          // (With Level 4 micro-subtopics 1.1.1.1 inside each node's sheet!)
          ...() {
            final widgets = <Widget>[];
            int globalNodeIdx = 0;

            List<({String code, String title})> miniTopicsFor(String subCode) {
              final seen = <String>{};
              final out = <({String code, String title})>[];
              for (final b in chapter.noteBlocks) {
                final tag = (b.stepTag ?? '').trim();
                if (!tag.startsWith('$subCode.')) continue;
                final parts = tag.split('.').where((e) => e.isNotEmpty).toList();
                if (parts.length < 3) continue;
                final lvl3Code = parts.take(3).join('.');
                if (!seen.add(lvl3Code)) continue;
                final rawTitle = b.localizedTitle(lang).trim();
                final clean = rawTitle
                    .replaceFirst(RegExp(r'^\d+(?:\.\d+)+\s*'), '')
                    .trim();
                out.add((
                  code: lvl3Code,
                  title: clean.isNotEmpty ? clean : rawTitle,
                ));
              }
              return out;
            }

            final allOrderedNodes = <({String code, int subIdx})>[];
            for (int idx = 0; idx < subtopics.length; idx++) {
              final sc = '$chNum.${idx + 1}';
              final m = miniTopicsFor(sc);
              if (m.isNotEmpty) {
                for (final item in m) {
                  allOrderedNodes.add((code: item.code, subIdx: idx));
                }
              } else {
                allOrderedNodes.add((code: sc, subIdx: idx));
              }
            }

            final anyDeep = List.generate(
              subtopics.length,
              (s) => miniTopicsFor('$chNum.${s + 1}').isNotEmpty,
            ).any((e) => e);

            for (int s = 0; s < subtopics.length; s++) {
              final subCode = '$chNum.${s + 1}';
              final minis = miniTopicsFor(subCode);

              if (anyDeep) {
                // Clean Duolingo Section Divider for Subtopic (e.g. ── 1.1 Computer Organization ──)
                widgets.add(
                  Padding(
                    padding: EdgeInsets.only(top: s == 0 ? 0 : 10, bottom: 20),
                    child: Row(
                      children: [
                        Expanded(
                          child: Divider(
                            color: c.divider.withValues(alpha: 0.85),
                            thickness: 1,
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 230),
                            child: Text(
                              '$subCode · ${subtopics[s]}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: c.textSecondary,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.2,
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          child: Divider(
                            color: c.divider.withValues(alpha: 0.85),
                            thickness: 1,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }

              final nodes = minis.isNotEmpty
                  ? minis
                  : [(code: subCode, title: subtopics[s])];

              // Pre-count total nodes in chapter for spaced-repetition partitioning
              final totalNodesInChapter = List.generate(subtopics.length, (idx) {
                final m = miniTopicsFor('$chNum.${idx + 1}');
                return m.isNotEmpty ? m.length : 1;
              }).fold<int>(0, (a, b) => a + b);

              for (int ni = 0; ni < nodes.length; ni++) {
                final node = nodes[ni];
                final nIdx = globalNodeIdx++;
                final nodeKey = '${course.id}|${chapter.id}|${node.code}';
                final mastery = _DuolingoNodeMasteryStore.instance.get(nodeKey);
                final nodeCompleted = isChapterDone || mastery.completedRounds >= 5;
                final isFirstIncomplete = !nodeCompleted &&
                    (nIdx == 0 ||
                        _DuolingoNodeMasteryStore.instance
                                .get('${course.id}|${chapter.id}|${nodes.first.code}')
                                .completedRounds >=
                            5);
                final currAlign = _curve[nIdx % _curve.length];

                widgets.add(
                  _PathStepNode(
                    c: c,
                    horizontalAlign: currAlign,
                    code: node.code,
                    label: node.title,
                    icon: nIdx == 0
                        ? CupertinoIcons.star_fill
                        : CupertinoIcons.book_fill,
                    isActive: (nIdx == 0 && !nodeCompleted) ||
                        (mastery.completedRounds > 0 && !nodeCompleted) ||
                        isFirstIncomplete,
                    isCompleted: nodeCompleted,
                    completedRounds: nodeCompleted ? 5 : mastery.completedRounds,
                    totalRounds: 5,
                    stars: mastery.stars > 0
                        ? mastery.stars
                        : (isChapterDone ? 3 : 0),
                    avgAccuracy: mastery.avgAccuracy,
                    startBadge: (nIdx == 0 && mastery.completedRounds == 0 && !nodeCompleted)
                        ? (isMs ? 'MULA' : 'START')
                        : null,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      final nextRound = mastery.completedRounds >= 5
                          ? ((mastery.attemptCount % 5) + 1)
                          : (mastery.completedRounds + 1);
                      if (mastery.completedRounds == 0) {
                        // Direct full-screen quick notes -> straight to Round 1/5 quiz (no 5-option sheet!)
                        openPreRoundNotesScreen(
                          nodeKey: nodeKey,
                          nodeCode: node.code,
                          nodeTitle: node.title,
                          nodeIdx: nIdx,
                          totalNodes: totalNodesInChapter,
                          subIndex: s,
                          orderedNodes: allOrderedNodes,
                        );
                      } else {
                        // Rounds 2..5 or repeat practice launch straight into spaced-repetition quiz
                        startSpacedRepetitionRound(
                          nodeKey: nodeKey,
                          nodeCode: node.code,
                          nodeTitle: node.title,
                          nodeIdx: nIdx,
                          totalNodes: totalNodesInChapter,
                          subIndex: s,
                          roundNumber: nextRound,
                          orderedNodes: allOrderedNodes,
                        );
                      }
                    },
                  ),
                );

                // Graceful sweeping Duolingo snake road connector between consecutive nodes
                // (drawn across sections AND into the final Checkpoint Test node so imported
                // AI BTX courses NEVER lose the winding dashed road!).
                final hasNextNode = nIdx + 1 < totalNodesInChapter;
                final nextAlign = hasNextNode
                    ? _curve[(nIdx + 1) % _curve.length]
                    : 0.0; // Sweep cleanly into centered Chapter Test checkpoint
                widgets.add(
                  SizedBox(
                    height: 46,
                    width: double.infinity,
                    child: CustomPaint(
                      painter: _DashedPathConnectorPainter(
                        fromAlign: currAlign,
                        toAlign: nextAlign,
                        color: nodeCompleted
                            ? c.success
                            : c.textMuted.withValues(alpha: 0.55),
                        trackColor: nodeCompleted
                            ? c.success.withValues(alpha: 0.14)
                            : c.border.withValues(alpha: 0.25),
                      ),
                    ),
                  ),
                );
              }
            }
            return widgets;
          }(),

          // Checkpoint Test Node
          _PathStepNode(
            c: c,
            horizontalAlign: 0.0,
            code: '',
            label: isMs ? 'Ujian Bab $chNum' : 'Chapter $chNum Test',
            icon: CupertinoIcons.rosette,
            isActive: false,
            isCompleted: isChapterDone,
            isCheckpoint: true,
            onTap: () {
              if (chapterTests.isNotEmpty) {
                onStartQuiz(chapterTests.first);
              } else if (quizzes.isNotEmpty) {
                onStartQuiz(quizzes.first);
              }
            },
          ),
        ],
      );
            },
          ),
        ),
      ),
    );
  }
}

/// Paints the Duolingo-style 5-segment outer progress ring around each circular node.
class _FiveSegmentRingPainter extends CustomPainter {
  final int completedSegments;
  final int totalSegments;
  final Color activeColor;
  final Color trackColor;

  const _FiveSegmentRingPainter({
    required this.completedSegments,
    required this.totalSegments,
    required this.activeColor,
    required this.trackColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) / 2) - 3.0;
    final rect = Rect.fromCircle(center: center, radius: radius);

    const double gapAngle = 0.19; // Crisp gap between the 5 arcs
    final double fullPerSegment = (2 * math.pi) / totalSegments;
    final double sweepAngle = fullPerSegment - gapAngle;

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.8
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;

    final activePaint = Paint()
      ..color = activeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.2
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;

    for (int i = 0; i < totalSegments; i++) {
      final startAngle = -math.pi / 2 + (i * fullPerSegment) + (gapAngle / 2);
      final isFilled = i < completedSegments;
      canvas.drawArc(
        rect,
        startAngle,
        sweepAngle,
        false,
        isFilled ? activePaint : trackPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _FiveSegmentRingPainter oldDelegate) {
    return oldDelegate.completedSegments != completedSegments ||
        oldDelegate.totalSegments != totalSegments ||
        oldDelegate.activeColor != activeColor ||
        oldDelegate.trackColor != trackColor;
  }
}

/// Paints a proper, studio-grade sweeping S-curve path track + crisp dashed centerline
/// connecting consecutive Duolingo snake nodes smoothly.
class _DashedPathConnectorPainter extends CustomPainter {
  final double fromAlign;
  final double toAlign;
  final Color color;
  final Color trackColor;

  const _DashedPathConnectorPainter({
    required this.fromAlign,
    required this.toAlign,
    required this.color,
    required this.trackColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // Match Align(alignment: Alignment(align, 0)) of a 175px-wide _PathStepNode
    const double childWidth = 175.0;
    final double usable = math.max(0.0, size.width - childWidth);
    final double x1 = (childWidth / 2) + ((fromAlign + 1) / 2) * usable;
    final double x2 = (childWidth / 2) + ((toAlign + 1) / 2) * usable;

    final path = Path()
      ..moveTo(x1, 0)
      ..cubicTo(
        x1,
        size.height * 0.62,
        x2,
        size.height * 0.38,
        x2,
        size.height,
      );

    // 1. Soft underlying road ribbon so the curve reads cleanly as a proper path
    canvas.drawPath(
      path,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 9.0
        ..strokeCap = StrokeCap.round
        ..isAntiAlias = true,
    );

    // 2. Crisp dashed centerline running down the middle of the ribbon
    final dashPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;

    const double dashLen = 6.5;
    const double gapLen = 7.5;
    for (final metric in path.computeMetrics()) {
      double dist = 4.0;
      final end = metric.length - 4.0;
      while (dist < end) {
        final next = math.min(dist + dashLen, end);
        canvas.drawPath(metric.extractPath(dist, next), dashPaint);
        dist += dashLen + gapLen;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedPathConnectorPainter oldDelegate) {
    return oldDelegate.fromAlign != fromAlign ||
        oldDelegate.toAlign != toAlign ||
        oldDelegate.color != color ||
        oldDelegate.trackColor != trackColor;
  }
}
