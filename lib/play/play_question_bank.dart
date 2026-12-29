import '../models/quiz_learning_model.dart';
import '../services/learn_service.dart';
import 'play_game_models.dart';

/// Question paired with its originating course & chapter context.
class PlayScopedQuestion {
  final QuizQuestion question;
  final LearningTopic course;
  final LearnChapter chapter;

  const PlayScopedQuestion({
    required this.question,
    required this.course,
    required this.chapter,
  });
}

/// Deterministic flashcard item sourced from course notes & chapter cheatsheets.
class PlayFlashcardItem {
  final String id;
  final String courseId;
  final String subject;
  final String title;
  final String content;

  const PlayFlashcardItem({
    required this.id,
    required this.courseId,
    required this.subject,
    required this.title,
    required this.content,
  });
}

/// Mistake entry referencing original question ID without duplicating question payloads.
class PlayMistakeGroup {
  final LearningTopic course;
  final List<QuizQuestion> questions;

  const PlayMistakeGroup({
    required this.course,
    required this.questions,
  });
}

/// Unified question bank query helper backed exclusively by [LearnService].
/// Preserves existing question IDs and never generates fake questions when empty.
class PlayQuestionBank {
  final LearnService _learn;

  PlayQuestionBank([LearnService? learnService])
      : _learn = learnService ?? LearnService.instance;

  List<LearningTopic> resolveScopedCourses(String scopeId) {
    final active = _learn.activeCourses;
    if (scopeId == 'all') return active;
    if (scopeId == 'saved') {
      final bookmarkedCourseIds = _learn.bookmarkedLessons
          .map((item) => item.course.id)
          .toSet();
      return active.where((c) => bookmarkedCourseIds.contains(c.id)).toList();
    }
    return active.where((c) => c.id == scopeId).toList();
  }

  String scopeLabel(String scopeId) {
    if (scopeId == 'all') return 'All Subjects';
    if (scopeId == 'saved') return 'Saved Collection';
    final match = _learn.getCourseById(scopeId);
    if (match == null) return 'All Subjects';
    return match.courseCode.trim().isNotEmpty
        ? match.courseCode.trim()
        : match.localizedTitle(_learn.langCode);
  }

  bool _matchesCategory(
    QuizQuestion q,
    PlayQuestionCategoryFilter category,
  ) {
    if (category == PlayQuestionCategoryFilter.all) return true;
    final canonical = q.effectiveCanonicalTypeId;
    switch (category) {
      case PlayQuestionCategoryFilter.calculation:
        return q.type == QuizQuestionType.mathResponse ||
            canonical == 'numeric_problem' ||
            canonical == 'formula_selection' ||
            canonical == 'equation_balancing' ||
            (q.unit?.trim().isNotEmpty ?? false);
      case PlayQuestionCategoryFilter.labAndCode:
        return q.type == QuizQuestionType.codeQuestion ||
            q.type == QuizQuestionType.flowchartBuilder ||
            q.type == QuizQuestionType.pseudocodeBuilder ||
            q.type == QuizQuestionType.diagramQuestion ||
            canonical == 'simulation_based' ||
            canonical == 'code_ordering' ||
            canonical == 'predict_output' ||
            canonical == 'fault_diagnosis' ||
            (q.codeSnippet?.trim().isNotEmpty ?? false) ||
            (q.diagramType?.trim().isNotEmpty ?? false);
      case PlayQuestionCategoryFilter.concept:
        return !_matchesCategory(q, PlayQuestionCategoryFilter.calculation) &&
            !_matchesCategory(q, PlayQuestionCategoryFilter.labAndCode);
      case PlayQuestionCategoryFilter.all:
        return true;
    }
  }

  /// Collects unique questions across active courses using original IDs.
  List<PlayScopedQuestion> queryScopedQuestions({
    String scopeId = 'all',
    String? chapterId,
    PlayDifficultyFilter difficulty = PlayDifficultyFilter.all,
    PlayQuestionCategoryFilter category = PlayQuestionCategoryFilter.all,
    bool shuffle = true,
    bool progressiveDifficulty = false,
    bool prioritizeWeakAndMistakes = false,
    int? limit,
  }) {
    final courses = resolveScopedCourses(scopeId);
    if (courses.isEmpty) return const [];

    final bookmarkedChapters = _learn.bookmarkedChapterIds;
    final seenIds = <String>{};
    final collected = <PlayScopedQuestion>[];

    for (final course in courses) {
      final chapters = course.effectiveChapters;
      if (chapters.isEmpty) continue;
      final fallbackChapter = chapters.first;

      for (final ch in chapters) {
        if (chapterId != null && ch.id != chapterId) continue;
        if (scopeId == 'saved' &&
            bookmarkedChapters.isNotEmpty &&
            !bookmarkedChapters.contains(ch.id)) {
          continue;
        }
        for (final assessment in ch.assessments) {
          for (final q in assessment.questions) {
            if (!difficulty.matches(q.difficulty)) continue;
            if (!_matchesCategory(q, category)) continue;
            if (seenIds.add(q.id)) {
              collected.add(
                PlayScopedQuestion(
                  question: q,
                  course: course,
                  chapter: ch,
                ),
              );
            }
          }
        }
      }

      if (chapterId == null) {
        for (final q in course.questions) {
          if (!difficulty.matches(q.difficulty)) continue;
          if (!_matchesCategory(q, category)) continue;
          if (seenIds.add(q.id)) {
            collected.add(
              PlayScopedQuestion(
                question: q,
                course: course,
                chapter: fallbackChapter,
              ),
            );
          }
        }
        if (course.finalAssessment != null) {
          for (final q in course.finalAssessment!.questions) {
            if (!difficulty.matches(q.difficulty)) continue;
            if (!_matchesCategory(q, category)) continue;
            if (seenIds.add(q.id)) {
              collected.add(
                PlayScopedQuestion(
                  question: q,
                  course: course,
                  chapter: fallbackChapter,
                ),
              );
            }
          }
        }
      }
    }

    if (collected.isEmpty) return const [];

    if (shuffle) {
      collected.shuffle();
    }

    if (progressiveDifficulty) {
      int rank(String d) {
        final lower = d.trim().toLowerCase();
        if (lower == 'easy' || lower == 'basic') return 0;
        if (lower == 'hard' || lower == 'advanced' || lower == 'expert') {
          return 2;
        }
        return 1;
      }

      collected.sort(
        (a, b) => rank(a.question.difficulty).compareTo(
          rank(b.question.difficulty),
        ),
      );
    } else if (prioritizeWeakAndMistakes) {
      final mistakes = _learn.mistakeQuestionIds;
      final weakCourses = <String>{
        for (final a in _learn.quizAttempts)
          if (a.scorePercent < 70) a.courseId,
      };
      int priority(PlayScopedQuestion item) {
        int score = 0;
        if (mistakes.contains(item.question.id)) score += 4;
        if (weakCourses.contains(item.course.id)) score += 2;
        if (!_learn.isChapterCompleted(item.chapter.id)) score += 1;
        return score;
      }

      collected.sort((a, b) => priority(b).compareTo(priority(a)));
    }

    if (limit != null && limit > 0 && collected.length > limit) {
      return collected.sublist(0, limit);
    }
    return collected;
  }

  /// Collects flashcard items from course notes & chapter cheatsheets.
  List<PlayFlashcardItem> collectFlashcards({String scopeId = 'all'}) {
    final lang = _learn.langCode;
    final courses = resolveScopedCourses(scopeId);
    final cards = <PlayFlashcardItem>[];

    for (final c in courses) {
      final code = c.courseCode.trim().isNotEmpty ? c.courseCode.trim() : c.title;
      for (int i = 0; i < c.keyNotes.length; i++) {
        final note = c.keyNotes[i].trim();
        if (note.isNotEmpty) {
          cards.add(
            PlayFlashcardItem(
              id: 'note_${c.id}_$i',
              courseId: c.id,
              subject: code,
              title: c.localizedTitle(lang),
              content: note,
            ),
          );
        }
      }
      for (final ch in c.effectiveChapters) {
        final items = ch.effectiveCheatsheet;
        for (int i = 0; i < items.length; i++) {
          final item = items[i];
          final body = item.localizedContent(lang).trim();
          if (body.isNotEmpty) {
            final itemTitle = item.localizedTitle(lang).trim();
            cards.add(
              PlayFlashcardItem(
                id: 'cheat_${c.id}_${ch.id}_$i',
                courseId: c.id,
                subject: code,
                title: itemTitle.isNotEmpty
                    ? itemTitle
                    : 'Ch ${ch.number}: ${ch.localizedTitle(lang)}',
                content: body,
              ),
            );
          }
        }
      }
    }
    return cards;
  }

  /// Groups saved mistakes by subject using original question IDs only.
  List<PlayMistakeGroup> groupMistakesBySubject({String scopeId = 'all'}) {
    final mistakeIds = _learn.mistakeQuestionIds;
    if (mistakeIds.isEmpty) return const [];

    final courses = resolveScopedCourses(scopeId);
    final groups = <PlayMistakeGroup>[];
    final seenGlobal = <String>{};

    for (final c in courses) {
      final found = <QuizQuestion>[];
      for (final q in c.questions) {
        if (mistakeIds.contains(q.id) && seenGlobal.add(q.id)) {
          found.add(q);
        }
      }
      for (final ch in c.effectiveChapters) {
        for (final a in ch.assessments) {
          for (final q in a.questions) {
            if (mistakeIds.contains(q.id) && seenGlobal.add(q.id)) {
              found.add(q);
            }
          }
        }
      }
      if (c.finalAssessment != null) {
        for (final q in c.finalAssessment!.questions) {
          if (mistakeIds.contains(q.id) && seenGlobal.add(q.id)) {
            found.add(q);
          }
        }
      }
      if (found.isNotEmpty) {
        groups.add(PlayMistakeGroup(course: c, questions: found));
      }
    }
    return groups;
  }
}
