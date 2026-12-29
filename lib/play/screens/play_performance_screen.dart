import 'dart:math' as math;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../services/learn_service.dart';
import '../../theme/learn_design_system.dart';
import '../play_engine_service.dart';

/// Phase 6 Personal Performance, Achievements & Analytics Dashboard.
/// Every number & chart bar is computed exclusively from real recorded activity.
class PlayPerformanceScreen extends StatefulWidget {
  const PlayPerformanceScreen({super.key});

  @override
  State<PlayPerformanceScreen> createState() => _PlayPerformanceScreenState();
}

class _PlayPerformanceScreenState extends State<PlayPerformanceScreen> {
  final LearnService _learn = LearnService.instance;
  final PlayEngineService _play = PlayEngineService.instance;

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final attempts = _learn.quizAttempts;
    final pb = _play.personalBest;
    final level = _learn.levelInfo;
    final achievements = _play.evaluateAchievements(_learn);
    final avgAccuracy = attempts.isEmpty
        ? null
        : (attempts.fold<int>(0, (s, a) => s + a.scorePercent) /
                attempts.length)
            .round();

    // Real 7-day XP / question activity computed from actual attempt timestamps.
    final now = DateTime.now();
    final dailyCounts = List<int>.filled(7, 0);
    for (final a in attempts) {
      final daysAgo = DateTime(now.year, now.month, now.day)
          .difference(
            DateTime(a.completedAt.year, a.completedAt.month, a.completedAt.day),
          )
          .inDays;
      if (daysAgo >= 0 && daysAgo < 7) {
        dailyCounts[6 - daysAgo] += a.totalQuestions;
      }
    }

    return Scaffold(
      backgroundColor: c.background,
      appBar: AppBar(
        backgroundColor: c.background,
        elevation: 0,
        leading: IconButton(
          icon: Icon(CupertinoIcons.back, color: c.textPrimary),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          'My Performance',
          style: TextStyle(color: c.textPrimary, fontWeight: FontWeight.w700),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            // Level & Active Title Banner
            LearnSurface(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Level ${level.level} · ${_play.equippedTitle}',
                          style: TextStyle(
                            color: c.textPrimary,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      StatusBadge(
                        label: '${_learn.streakDays}d Streak',
                        kind: LearnStatusKind.inProgress,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  AnimatedProgressBar(
                    value: level.progress.clamp(0.03, 1.0),
                    height: 8,
                    color: c.primary,
                    trackColor: c.surfaceElevated,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${_learn.totalXp} Total XP · ${_learn.totalTimeSpentMinutes}m total study time',
                    style: LearnTypography.caption(c),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Overview Stat Row
            Row(
              children: [
                Expanded(
                  child: _metricBox(c, '${attempts.length}', 'Quizzes'),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _metricBox(
                    c,
                    avgAccuracy == null ? '--' : '$avgAccuracy%',
                    'Avg Accuracy',
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _metricBox(
                    c,
                    '${_play.completedLabChallengeIds.length}',
                    'Labs Solved',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),

            // Real 7-Day Question Activity Graph
            Text('7-Day Activity (Questions)', style: LearnTypography.sectionTitle(c)),
            const SizedBox(height: 8),
            LearnSurface(
              padding: const EdgeInsets.all(14),
              child: SizedBox(
                height: 130,
                child: CustomPaint(
                  painter: _WeeklyActivityPainter(counts: dailyCounts, c: c),
                  child: const SizedBox.expand(),
                ),
              ),
            ),
            const SizedBox(height: 18),

            // Personal Bests
            Text('Personal Records', style: LearnTypography.sectionTitle(c)),
            const SizedBox(height: 8),
            LearnSurface(
              padding: const EdgeInsets.all(14),
              child: Column(
                children: [
                  _recordRow(c, 'Timed Sprint Best', '${pb.timedSprintBestScore}% (${pb.timedSprintBestXp} XP)'),
                  _recordRow(c, 'Speed Battle Best', '${pb.speedBattleBestScore} pts · Max Combo ${pb.speedBattleBestCombo}'),
                  _recordRow(c, 'Survival Best Streak', '${pb.survivalBestStreak} consecutive'),
                  _recordRow(c, 'Boss Challenge Stage', 'Stage ${pb.bossHighestStage}/5'),
                  _recordRow(c, 'Exam Sessions Completed', '${pb.examSessionsCompleted}'),
                  _recordRow(c, 'Quiz Duels Won', '${pb.duelsWon}/${pb.duelsPlayed}'),
                ],
              ),
            ),
            const SizedBox(height: 18),

            // Subject Mastery Breakdown
            Text('Subject Progress', style: LearnTypography.sectionTitle(c)),
            const SizedBox(height: 8),
            for (final course in _learn.activeCourses)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: LearnSurface(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              course.localizedTitle(_learn.langCode),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: c.textPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Text(
                            '${(_learn.courseProgress(course.id) * 100).round()}%',
                            style: TextStyle(
                              color: c.primary,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      AnimatedProgressBar(
                        value: _learn.courseProgress(course.id).clamp(0.02, 1.0),
                        height: 6,
                        color: c.primary,
                        trackColor: c.surfaceElevated,
                      ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 18),

            // Unified Achievements & Title Rewards
            Text('Achievements & Titles', style: LearnTypography.sectionTitle(c)),
            const SizedBox(height: 8),
            for (final ach in achievements)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: LearnSurface(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Icon(
                        ach.unlocked
                            ? CupertinoIcons.rosette
                            : CupertinoIcons.lock_fill,
                        color: ach.unlocked ? c.xpGold : c.textMuted,
                        size: 22,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              ach.title,
                              style: TextStyle(
                                color: c.textPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              ach.description,
                              style: LearnTypography.caption(c),
                            ),
                          ],
                        ),
                      ),
                      if (ach.unlocked)
                        TextButton(
                          onPressed: () async {
                            await _play.equipTitle(ach.rewardTitle);
                            if (mounted) setState(() {});
                          },
                          child: Text(
                            _play.equippedTitle == ach.rewardTitle
                                ? 'Equipped'
                                : 'Equip "${ach.rewardTitle}"',
                            style: TextStyle(
                              color: c.primary,
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _metricBox(LearnColors c, String val, String lbl) {
    return LearnSurface(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
      child: Column(
        children: [
          Text(val,
              style: TextStyle(
                  color: c.textPrimary,
                  fontSize: 20,
                  fontWeight: FontWeight.w800)),
          const SizedBox(height: 2),
          Text(lbl, style: LearnTypography.caption(c)),
        ],
      ),
    );
  }

  Widget _recordRow(LearnColors c, String title, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(
              child: Text(title,
                  style: TextStyle(color: c.textSecondary, fontSize: 13))),
          Text(value,
              style: TextStyle(
                  color: c.textPrimary,
                  fontSize: 13,
                  fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

class _WeeklyActivityPainter extends CustomPainter {
  final List<int> counts;
  final LearnColors c;

  _WeeklyActivityPainter({required this.counts, required this.c});

  @override
  void paint(Canvas canvas, Size size) {
    final maxVal = counts.fold<int>(1, math.max);
    final colW = size.width / 7;
    const labels = ['6d', '5d', '4d', '3d', '2d', '1d', 'Now'];
    for (int i = 0; i < 7; i++) {
      final frac = counts[i] / maxVal;
      final barH = math.max(4.0, (size.height - 26) * frac);
      final left = i * colW + (colW * 0.25);
      final width = colW * 0.5;
      final top = (size.height - 22) - barH;
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(left, top, width, barH),
        const Radius.circular(6),
      );
      canvas.drawRRect(
        rect,
        Paint()..color = counts[i] > 0 ? c.primary : c.surfaceElevated,
      );
      final tp = TextPainter(
        text: TextSpan(
          text: labels[i],
          style: TextStyle(color: c.textMuted, fontSize: 10),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(left + (width - tp.width) / 2, size.height - 16));
    }
  }

  @override
  bool shouldRepaint(covariant _WeeklyActivityPainter old) => true;
}
