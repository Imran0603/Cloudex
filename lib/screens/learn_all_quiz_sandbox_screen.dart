import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/btx_demo_catalog.dart';
import '../models/quiz_learning_model.dart';
import '../theme/learn_design_system.dart';
import '../widgets/tactile_quiz_kit.dart';
import 'btx_quiz_demo_lab_screen.dart';
import 'learn_arcade_modes_screen.dart';
import 'learn_codelab_studio_screen.dart';
import 'learn_math_labs_screen.dart';
import 'learn_quiz_engine_screen.dart';
import 'learn_simulators_screen.dart';

/// Clean, unified QA Test Sandbox for all 61 BTX Question Types & 4 Interactive Suites.
/// Isolated in one file so it can be removed cleanly after QA sign-off.
class LearnAllQuizSandboxScreen extends StatefulWidget {
  const LearnAllQuizSandboxScreen({super.key});

  @override
  State<LearnAllQuizSandboxScreen> createState() =>
      _LearnAllQuizSandboxScreenState();
}

class _LearnAllQuizSandboxScreenState extends State<LearnAllQuizSandboxScreen> {
  late final List<BtxDemoItem> _demos;
  int _segment = 0; // 0 = 61 Question Types, 1 = Interactive Labs
  String _query = '';

  @override
  void initState() {
    super.initState();
    _demos = BtxDemoCatalog.buildAllDemos();
  }

  void _launchQuestions(String title, List<QuizQuestion> questions) {
    if (questions.isEmpty) return;
    HapticFeedback.selectionClick();
    final demoCourse = LearningTopic(
      id: 'test_sandbox_course',
      title: 'Quiz Test Sandbox',
      courseCode: 'TEST-61',
      category: 'Sandbox',
      summary: 'Temporary QA sandbox for all 61 BTX question types.',
      videoUrl: '',
      videoDuration: '0:00',
      keyNotes: const [],
      questions: questions,
    );
    final demoChapter = LearnChapter(
      id: 'test_sandbox_ch',
      number: 1,
      title: title,
      description: 'Temporary QA sandbox session',
      assessments: const [],
    );
    Navigator.of(context).push(
      LearnMotion.route(
        LearnQuizEngineScreen(
          course: demoCourse,
          chapter: demoChapter,
          assessment: LearnQuizAssessment(
            id: 'sandbox_${DateTime.now().millisecondsSinceEpoch}',
            title: title,
            kind: LearnAssessmentKind.practiceExercise,
            questions: questions,
            config: const GamificationConfig(
              enableXp: true,
              xpPerCorrectAnswer: 15,
              enableHearts: true,
              randomizeQuestions: false,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final isDark = c.isDark;
    final topPad = MediaQuery.paddingOf(context).top;
    final allQs = _demos.map((d) => d.question).whereType<QuizQuestion>().toList();
    final filtered = _demos.where((d) {
      if (_query.trim().isEmpty) return true;
      final q = _query.toLowerCase();
      return d.capability.typeId.toLowerCase().contains(q) ||
          d.capability.titleEn.toLowerCase().contains(q) ||
          d.capability.titleMs.toLowerCase().contains(q);
    }).toList();

    return Scaffold(
      backgroundColor: c.background,
      body: Column(
        children: [
          // Clean CloudeX Header
          Container(
            padding: EdgeInsets.fromLTRB(16, topPad + 10, 16, 12),
            decoration: BoxDecoration(
              color: c.surface,
              border: Border(bottom: BorderSide(color: c.border, width: 0.8)),
            ),
            child: Row(
              children: [
                TactileIconButton3D(
                  icon: CupertinoIcons.back,
                  isDark: isDark,
                  onTap: () => Navigator.of(context).pop(),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Quiz & Lab Test Sandbox',
                          style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: c.textPrimary)),
                      Text('Mod Ujian Sementara • ${allQs.length} jenis kuiz',
                          style: TextStyle(fontSize: 12, color: c.textSecondary)),
                    ],
                  ),
                ),
              ],
            ),
          ),

          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
              physics: const BouncingScrollPhysics(),
              children: [
                // Primary Action Card
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: c.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: c.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Ujian Pantas Semua Jenis Kuiz',
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: c.textPrimary)),
                      const SizedBox(height: 4),
                      Text(
                        'Jalankan semua ${allQs.length} jenis soalan BTX dalam satu sesi atau pilih mengikut senarai di bawah.',
                        style: TextStyle(fontSize: 13, height: 1.4, color: c.textSecondary),
                      ),
                      const SizedBox(height: 12),
                      Tactile3DButton(
                        label: 'Mula Sesi Penuh (${allQs.length} Soalan)',
                        trailingIcon: CupertinoIcons.play_fill,
                        backgroundColor: TactilePalette.duoBlue,
                        borderColor: TactilePalette.duoBlueBorder,
                        onPressed: () => _launchQuestions('All ${allQs.length} BTX Types', allQs),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // Clean Segmented Switch
                CupertinoSlidingSegmentedControl<int>(
                  groupValue: _segment,
                  backgroundColor: c.surfaceSecondary,
                  thumbColor: c.surface,
                  children: {
                    0: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text('61 Jenis Kuiz', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.textPrimary)),
                    ),
                    1: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text('Makmal & Arena', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.textPrimary)),
                    ),
                  },
                  onValueChanged: (v) {
                    if (v != null) setState(() => _segment = v);
                  },
                ),
                const SizedBox(height: 14),

                if (_segment == 0) ...[
                  CupertinoSearchTextField(
                    placeholder: 'Cari jenis kuiz (cth: matching, flowchart, audio)...',
                    style: TextStyle(color: c.textPrimary, fontSize: 14),
                    onChanged: (v) => setState(() => _query = v),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    decoration: BoxDecoration(
                      color: c.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: c.border),
                    ),
                    child: Column(
                      children: List.generate(filtered.length, (i) {
                        final item = filtered[i];
                        final q = item.question;
                        return Column(
                          children: [
                            ListTile(
                              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                              leading: Container(
                                width: 32,
                                height: 32,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: TactilePalette.selectedBg(isDark),
                                  borderRadius: BorderRadius.circular(9),
                                ),
                                child: Text(
                                  '${i + 1}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: TactilePalette.selectedFg(isDark),
                                  ),
                                ),
                              ),
                              title: Text(
                                item.capability.titleEn,
                                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c.textPrimary),
                              ),
                              subtitle: Text(
                                item.capability.titleMs,
                                style: TextStyle(fontSize: 12, color: c.textSecondary),
                              ),
                              trailing: CupertinoButton(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                minimumSize: Size.zero,
                                color: TactilePalette.selectedBg(isDark),
                                borderRadius: BorderRadius.circular(9),
                                onPressed: q == null
                                    ? null
                                    : () => _launchQuestions(item.capability.titleEn, [q]),
                                child: Text(
                                  'Test',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w800,
                                    color: TactilePalette.selectedFg(isDark),
                                  ),
                                ),
                              ),
                            ),
                            if (i < filtered.length - 1)
                              Divider(height: 1, indent: 58, color: c.border),
                          ],
                        );
                      }),
                    ),
                  ),
                ] else ...[
                  _labTile(
                    c,
                    isDark,
                    icon: CupertinoIcons.compass_fill,
                    title: 'Makmal Matematik & Kejuruteraan',
                    subtitle: 'Nombor Kompleks + Rajah Argand, Matriks, Graf, Vektor, Unit, Statistik, Litar',
                    onTap: () => Navigator.of(context).push(LearnMotion.route(const LearnMathLabsScreen())),
                  ),
                  _labTile(
                    c,
                    isDark,
                    icon: CupertinoIcons.waveform_path,
                    title: 'Simulator Litar, Logik & Fizik',
                    subtitle: 'Gerbang Logik + Jadual Kebenaran, Osiloskop, Litar LED, Kinematik Projektil',
                    onTap: () => Navigator.of(context).push(LearnMotion.route(const LearnSimulatorsScreen())),
                  ),
                  _labTile(
                    c,
                    isDark,
                    icon: CupertinoIcons.chevron_left_slash_chevron_right,
                    title: 'CodeLab, Terminal & Algoritma',
                    subtitle: 'Studio Pseudokod, Simulator Gelung, Terminal CLI, Binari 8-Bit & Big-O',
                    onTap: () => Navigator.of(context).push(LearnMotion.route(const LearnCodeLabStudioScreen())),
                  ),
                  _labTile(
                    c,
                    isDark,
                    icon: CupertinoIcons.gamecontroller_fill,
                    title: 'Arena Permainan & Ganjaran',
                    subtitle: 'Padanan Memori Protokol & Port, Roda Bertuah Harian, Misi & XP',
                    onTap: () => Navigator.of(context).push(LearnMotion.route(const LearnArcadeModesScreen())),
                  ),
                  _labTile(
                    c,
                    isDark,
                    icon: CupertinoIcons.lab_flask,
                    title: 'BTX Demo Lab & Pseudocode Playground',
                    subtitle: 'Matriks keupayaan 61 jenis soalan dan ujian carta alir interaktif',
                    onTap: () => Navigator.of(context).push(LearnMotion.route(const BtxQuizDemoLabScreen())),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _labTile(
    LearnColors c,
    bool isDark, {
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: c.border),
          ),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: TactilePalette.selectedBg(isDark),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, size: 20, color: TactilePalette.selectedFg(isDark)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: c.textPrimary)),
                    const SizedBox(height: 2),
                    Text(subtitle, style: TextStyle(fontSize: 12, height: 1.35, color: c.textSecondary)),
                  ],
                ),
              ),
              Icon(CupertinoIcons.chevron_right, size: 16, color: c.textMuted),
            ],
          ),
        ),
      ),
    );
  }
}
