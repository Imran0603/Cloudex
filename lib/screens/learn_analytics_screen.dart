import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/quiz_learning_model.dart';
import '../services/learn_service.dart';
import '../theme/learn_design_system.dart';

/// Learning Progress, Gamification & Analytics Dashboard (Tasks 9, 10 & 13).
/// Displays overall learning progress, course completion percentage,
/// XP & daily streak, achievement badges, recent quiz performance,
/// Instructor subjective grading queue, and General Storage cloud sync.
class LearnAnalyticsScreen extends StatefulWidget {
  const LearnAnalyticsScreen({super.key});

  @override
  State<LearnAnalyticsScreen> createState() => _LearnAnalyticsScreenState();
}

class _LearnAnalyticsScreenState extends State<LearnAnalyticsScreen> {
  Future<void> _syncWithCloud() async {
    HapticFeedback.selectionClick();
    final ok = await LearnService.instance.syncProgressWithCloud();
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'Learning progress synchronized with CloudeX eLearning cloud.'
              : 'Saved locally. Sign in to sync learning progress online.',
        ),
      ),
    );
  }

  IconData _achievementIcon(String name) {
    switch (name) {
      case 'flag':
        return CupertinoIcons.flag_fill;
      case 'bolt':
        return CupertinoIcons.bolt_fill;
      case 'flame':
        return CupertinoIcons.flame_fill;
      case 'star':
        return CupertinoIcons.star_fill;
      case 'rosette':
        return CupertinoIcons.rosette;
      case 'graduationcap':
        return CupertinoIcons.book_circle_fill;
      default:
        return CupertinoIcons.rosette;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final learn = LearnService.instance;
    final overallPct = (learn.overallProgress * 100).round();
    final dailyProgress =
        (learn.todayXp / (learn.dailyXpGoal <= 0 ? 100 : learn.dailyXpGoal))
            .clamp(0.0, 1.0);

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
          'Learning Progress & Analytics',
          style: TextStyle(color: c.textPrimary, fontWeight: FontWeight.w600),
        ),
        trailing: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: learn.isSyncing ? null : _syncWithCloud,
          child: learn.isSyncing
              ? const CupertinoActivityIndicator(radius: 9)
              : Icon(CupertinoIcons.cloud_upload, color: c.accent, size: 20),
        ),
      ),
      body: ListView(
        physics: const BouncingScrollPhysics(),
        padding: LearnResponsive.horizontalPadding(context)
            .copyWith(top: 22, bottom: 90),
        children: [
          // Top Gamification & Streak Summary Card
          LearnSurface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _buildHeroMetric(
                        c,
                        icon: CupertinoIcons.flame_fill,
                        iconColor: c.streakFlame,
                        value: '${learn.streakDays} Days',
                        label: 'Daily Streak',
                      ),
                    ),
                    Expanded(
                      child: _buildHeroMetric(
                        c,
                        icon: CupertinoIcons.bolt_fill,
                        iconColor: c.xpGold,
                        value: '${learn.totalXp} XP',
                        label: 'Total Experience',
                      ),
                    ),
                    Expanded(
                      child: _buildHeroMetric(
                        c,
                        icon: CupertinoIcons.clock_fill,
                        iconColor: c.accent,
                        value: '${learn.totalTimeSpentMinutes} min',
                        label: 'Study Time',
                      ),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Divider(color: c.divider, height: 1),
                ),
                Row(
                  children: [
                    Text(
                      'Daily XP Goal (${learn.todayXp} / ${learn.dailyXpGoal} XP)',
                      style: LearnTypography.caption(c).copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Spacer(),
                    CupertinoButton(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(44, 24),
                      onPressed: () => _showGoalPicker(c, learn),
                      child: Text(
                        'Adjust Goal',
                        style: TextStyle(
                          color: c.accent,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: dailyProgress,
                    minHeight: 7,
                    backgroundColor: c.surfaceSecondary,
                    valueColor: AlwaysStoppedAnimation<Color>(c.xpGold),
                  ),
                ),
              ],
            ),
          ),

          // Overall Course Progress Breakdown
          LearnSectionHeader(
            title: 'Course Completion ($overallPct% Overall)',
            subtitle: 'Progress across your enrolled and active subjects',
          ),
          LearnSurface(
            child: Column(
              children: [
                for (int i = 0; i < learn.activeCourses.length; i++) ...[
                  if (i > 0)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Divider(color: c.divider, height: 1),
                    ),
                  _buildCourseProgressRow(learn.activeCourses[i], c, learn),
                ],
              ],
            ),
          ),

          // Achievement Badges
          const LearnSectionHeader(
            title: 'Achievements & Milestones',
            subtitle: 'Unlocked rewards from quizzes, streaks & chapters',
          ),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: learn.achievements.length,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: LearnResponsive.isTablet(context) ? 3 : 2,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 1.35,
            ),
            itemBuilder: (context, index) {
              final ach = learn.achievements[index];
              return LearnSurface(
                padding: const EdgeInsets.all(14),
                backgroundColor:
                    ach.unlocked ? c.surface : c.surfaceSecondary,
                borderColor: ach.unlocked ? c.accent : c.border,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: ach.unlocked
                                ? c.accentSoft
                                : c.border.withValues(alpha: 0.4),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            _achievementIcon(ach.iconName),
                            size: 18,
                            color: ach.unlocked ? c.accent : c.textMuted,
                          ),
                        ),
                        const Spacer(),
                        if (ach.unlocked)
                          Icon(CupertinoIcons.checkmark_seal_fill,
                              color: c.success, size: 16),
                      ],
                    ),
                    const Spacer(),
                    Text(
                      ach.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: LearnTypography.title(c).copyWith(
                        fontSize: 14,
                        color: ach.unlocked ? c.textPrimary : c.textMuted,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      ach.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: LearnTypography.caption(c).copyWith(fontSize: 11.5),
                    ),
                  ],
                ),
              );
            },
          ),

          // Recent Quiz Performance
          const LearnSectionHeader(
            title: 'Recent Quiz Performance',
            subtitle: 'Scores, accuracy, and XP from completed assessments',
          ),
          if (learn.quizAttempts.isEmpty)
            LearnSurface(
              child: Text(
                'No quiz attempts recorded yet. Complete any chapter quiz to view your accuracy analytics here.',
                style: LearnTypography.subtitle(c),
              ),
            )
          else
            Column(
              children: [
                for (final att in learn.quizAttempts.take(8)) ...[
                  LearnSurface(
                    padding: const EdgeInsets.all(15),
                    child: Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: att.scorePercent >= 60
                                ? c.successSoft
                                : c.warningSoft,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Center(
                            child: Text(
                              '${att.scorePercent}%',
                              style: TextStyle(
                                color: att.scorePercent >= 60
                                    ? c.success
                                    : c.warning,
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                att.assessmentTitle,
                                style: LearnTypography.title(c)
                                    .copyWith(fontSize: 14.5),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                '${att.correctCount}/${att.totalQuestions} correct • ${att.durationSeconds}s',
                                style: LearnTypography.caption(c),
                              ),
                            ],
                          ),
                        ),
                        LearnPillBadge(
                          label: '+${att.xpEarned} XP',
                          color: c.xpGold,
                          backgroundColor: c.surfaceSecondary,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
              ],
            ),

          // Instructor Subjective Grading Queue (Section 6 & 11)
          if (learn.currentRole.canManageCourses &&
              learn.subjectiveQueue.isNotEmpty) ...[
            const LearnSectionHeader(
              title: 'Instructor Grading Queue',
              subtitle: 'Manual review for Short & Long Answer submissions',
            ),
            for (final sub in learn.subjectiveQueue) ...[
              LearnSurface(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        LearnPillBadge(
                          label: sub.status.toUpperCase(),
                          color: sub.status == 'approved'
                              ? c.success
                              : c.warning,
                          backgroundColor: sub.status == 'approved'
                              ? c.successSoft
                              : c.warningSoft,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'By ${sub.learnerName}',
                            style: LearnTypography.caption(c),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(sub.questionText,
                        style: LearnTypography.title(c).copyWith(fontSize: 14.5)),
                    const SizedBox(height: 6),
                    Text(
                      'Learner Answer: "${sub.learnerAnswer}"',
                      style: TextStyle(color: c.textPrimary, fontSize: 13.5),
                    ),
                    if (sub.status == 'pending') ...[
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () async {
                                await learn.gradeSubjectiveSubmission(
                                  submissionId: sub.id,
                                  approved: false,
                                  awardedPoints: 0,
                                  feedback: 'Please expand on key concepts.',
                                );
                                if (mounted) setState(() {});
                              },
                              child: const Text('Needs Revision'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: CupertinoButton(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              color: c.success,
                              onPressed: () async {
                                await learn.gradeSubjectiveSubmission(
                                  submissionId: sub.id,
                                  approved: true,
                                  awardedPoints: 20,
                                  feedback: 'Well-structured response.',
                                );
                                if (mounted) setState(() {});
                              },
                              child: const Text(
                                'Approve (+20 XP)',
                                style: TextStyle(
                                    color: Colors.white, fontSize: 13.5),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildHeroMetric(
    LearnColors c, {
    required IconData icon,
    required Color iconColor,
    required String value,
    required String label,
  }) {
    return Column(
      children: [
        Icon(icon, color: iconColor, size: 22),
        const SizedBox(height: 6),
        Text(
          value,
          style: TextStyle(
            color: c.textPrimary,
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 2),
        Text(label, style: LearnTypography.caption(c).copyWith(fontSize: 11.5)),
      ],
    );
  }

  Widget _buildCourseProgressRow(
    LearningTopic course,
    LearnColors c,
    LearnService learn,
  ) {
    final prog = learn.courseProgress(course.id);
    final pct = (prog * 100).round();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                course.title,
                style: LearnTypography.title(c).copyWith(fontSize: 14.5),
              ),
            ),
            Text(
              '$pct%',
              style: TextStyle(
                color: prog >= 1.0 ? c.success : c.accent,
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: LinearProgressIndicator(
            value: prog,
            minHeight: 5,
            backgroundColor: c.surfaceSecondary,
            valueColor: AlwaysStoppedAnimation<Color>(
              prog >= 1.0 ? c.success : c.accent,
            ),
          ),
        ),
      ],
    );
  }

  void _showGoalPicker(LearnColors c, LearnService learn) {
    showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: const Text('Select Daily XP Goal'),
        message: const Text('Choose your daily learning target.'),
        actions: [
          for (final g in [50, 100, 200, 300])
            CupertinoActionSheetAction(
              onPressed: () async {
                Navigator.pop(ctx);
                await learn.setDailyXpGoal(g);
                if (mounted) setState(() {});
              },
              child: Text('$g XP per day'),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel'),
        ),
      ),
    );
  }
}

