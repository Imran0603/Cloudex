import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../models/quiz_learning_model.dart';
import '../../screens/learn_management_screen.dart';
import '../../services/learn_service.dart';
import '../../theme/learn_design_system.dart';
import '../play_engine_service.dart';
import '../play_game_models.dart';
import '../play_question_bank.dart';
import 'play_multiplayer_screen.dart';

/// Section 11 Role-Gated Play Content & Challenge Management Console.
/// Ordinary students see read-only notice and cannot alter platform challenges.
class PlayAdminScreen extends StatefulWidget {
  const PlayAdminScreen({super.key});

  @override
  State<PlayAdminScreen> createState() => _PlayAdminScreenState();
}

class _PlayAdminScreenState extends State<PlayAdminScreen> {
  final LearnService _learn = LearnService.instance;
  final PlayEngineService _play = PlayEngineService.instance;
  final TextEditingController _titleCtrl = TextEditingController();
  String _courseId = 'all';
  PlayDifficultyFilter _difficulty = PlayDifficultyFilter.all;
  int _count = 10;
  int _bonusXp = 100;
  bool _previewValidated = false;

  @override
  void dispose() {
    _titleCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final canManage = _learn.currentRole.canManageCourses;
    final matchingPool = PlayQuestionBank(_learn).queryScopedQuestions(
      scopeId: _courseId,
      difficulty: _difficulty,
      shuffle: false,
    );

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
          'Play Content & Admin',
          style: TextStyle(color: c.textPrimary, fontWeight: FontWeight.w700),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            if (!canManage)
              LearnEmptyState(
                icon: CupertinoIcons.lock_shield_fill,
                title: 'Administrator / Instructor Access Required',
                message:
                    'Your current role (${_learn.currentRole.label}) has read-only access and cannot modify platform challenges or tournaments.',
              )
            else ...[
              LearnSurface(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Create & Validate Challenge',
                        style: LearnTypography.sectionTitle(c)),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _titleCtrl,
                      style: TextStyle(color: c.textPrimary),
                      onChanged: (_) =>
                          setState(() => _previewValidated = false),
                      decoration: InputDecoration(
                        labelText: 'Challenge Title',
                        hintText: 'e.g. Midterm Circuit Sprint',
                        filled: true,
                        fillColor: c.surfaceElevated,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(11),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('All Subjects'),
                          selected: _courseId == 'all',
                          onSelected: (_) => setState(() {
                            _courseId = 'all';
                            _previewValidated = false;
                          }),
                        ),
                        for (final course in _learn.activeCourses)
                          ChoiceChip(
                            label: Text(course.courseCode.isNotEmpty
                                ? course.courseCode
                                : course.title),
                            selected: _courseId == course.id,
                            onSelected: (_) => setState(() {
                              _courseId = course.id;
                              _previewValidated = false;
                            }),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final diff in PlayDifficultyFilter.values)
                          ChoiceChip(
                            label: Text(diff.label),
                            selected: _difficulty == diff,
                            onSelected: (_) => setState(() {
                              _difficulty = diff;
                              _previewValidated = false;
                            }),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final qCount in [5, 10, 15, 20])
                          ChoiceChip(
                            label: Text('$qCount Qs'),
                            selected: _count == qCount,
                            onSelected: (_) => setState(() {
                              _count = qCount;
                              _previewValidated = false;
                            }),
                          ),
                        for (final xp in [50, 100, 150, 250])
                          ChoiceChip(
                            label: Text('+$xp XP'),
                            selected: _bonusXp == xp,
                            onSelected: (_) => setState(() => _bonusXp = xp),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Validation Preview: ${matchingPool.length} matching questions found in bank.',
                      style: TextStyle(
                        color:
                            matchingPool.isEmpty ? c.danger : c.textSecondary,
                        fontSize: 12.5,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: CloudeXSecondaryButton(
                            label: _previewValidated
                                ? 'Validated OK'
                                : 'Preview & Validate',
                            onPressed: () {
                              if (matchingPool.isEmpty ||
                                  _titleCtrl.text.trim().isEmpty) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Enter a title and ensure >0 questions match before publishing.',
                                    ),
                                  ),
                                );
                                return;
                              }
                              setState(() => _previewValidated = true);
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: CloudeXPrimaryButton(
                            label: 'Publish Challenge',
                            onPressed: !_previewValidated
                                ? null
                                : () async {
                                    await _play.publishAdminChallenge(
                                      PlayPublishedChallenge(
                                        id: 'chg_${DateTime.now().millisecondsSinceEpoch}',
                                        title: _titleCtrl.text.trim(),
                                        courseId: _courseId,
                                        difficulty: _difficulty,
                                        questionCount: _count,
                                        bonusXp: _bonusXp,
                                        validated: true,
                                        createdAt: DateTime.now(),
                                      ),
                                    );
                                    _titleCtrl.clear();
                                    if (mounted) {
                                      setState(() => _previewValidated = false);
                                    }
                                  },
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: CloudeXSecondaryButton(
                      label: 'Manage Tournaments',
                      onPressed: () => Navigator.of(context).push(
                        LearnMotion.route(
                          const PlayMultiplayerScreen(initialTab: 1),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: CloudeXSecondaryButton(
                      label: 'Question Bank & BTX',
                      onPressed: () => Navigator.of(context).push(
                        LearnMotion.route(const LearnManagementScreen()),
                      ),
                    ),
                  ),
                ],
              ),
              if (_play.adminChallenges.isNotEmpty) ...[
                const SizedBox(height: 18),
                Text('Published Challenges',
                    style: LearnTypography.sectionTitle(c)),
                const SizedBox(height: 8),
                for (final ch in _play.adminChallenges)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: LearnSurface(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(ch.title,
                                    style: TextStyle(
                                        color: c.textPrimary,
                                        fontWeight: FontWeight.w700)),
                                Text('+${ch.bonusXp} XP · ${ch.questionCount} Qs',
                                    style: LearnTypography.caption(c)),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: Icon(CupertinoIcons.trash,
                                size: 18, color: c.danger),
                            onPressed: () async {
                              await _play.deleteAdminChallenge(ch.id);
                              if (mounted) setState(() {});
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
