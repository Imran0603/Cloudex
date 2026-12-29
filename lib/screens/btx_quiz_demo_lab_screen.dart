import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/btx_capability_registry.dart';
import '../models/btx_demo_catalog.dart';
import '../models/flowchart_model.dart';
import '../models/pseudocode_engine.dart';
import '../models/quiz_learning_model.dart';
import '../services/learn_service.dart';
import '../theme/learn_design_system.dart';
import '../widgets/demo_lab_sections.dart';
import '../widgets/flowchart_builder_widget.dart';
import '../widgets/pseudocode_editor_widget.dart';
import 'learn_quiz_engine_screen.dart';

/// BTX Interactive Quiz Demo Lab & Pseudocode/Flowchart Playground (Sections 12–16).
/// Accessible from CloudeX Learn -> Tools -> BTX Tools -> Quiz Demo Lab,
/// and from BTX Studio.
/// All demo attempts are 100% isolated from production XP and course progress.
class BtxQuizDemoLabScreen extends StatefulWidget {
  final int initialTab;
  const BtxQuizDemoLabScreen({super.key, this.initialTab = 0});

  @override
  State<BtxQuizDemoLabScreen> createState() => _BtxQuizDemoLabScreenState();
}

class _BtxQuizDemoLabScreenState extends State<BtxQuizDemoLabScreen> {
  late int _activeTab; // 0 = Demos, 1 = Pseudocode Playground, 2 = Matrix
  BtxQuestionCategory? _selectedCategory;
  late final List<BtxDemoItem> _demos;
  late final List<PseudocodePlaygroundCase> _playgroundCases;

  // Isolated demo session tracking (never touches LearnService XP/progress)
  final Map<String, int> _demoAttempts = {};
  final Map<String, bool> _demoPassed = {};
  final Set<String> _expandedInlineIds = {};

  // Playground state
  int _selectedPlaygroundIndex = 0;
  String _pgPseudocode = '';
  FlowchartGraph _pgFlowchart = const FlowchartGraph();
  PseudocodeEvaluationResult? _pgPseudoResult;
  FlowchartEvaluationResult? _pgFlowResult;
  bool _pgShowSolution = false;

  @override
  void initState() {
    super.initState();
    _activeTab = widget.initialTab.clamp(0, 5);
    _demos = BtxDemoCatalog.buildAllDemos();
    _playgroundCases = BtxDemoCatalog.pseudocodePlaygroundCases();
    _loadPlaygroundCase(0);
  }

  void _loadPlaygroundCase(int idx) {
    final c = _playgroundCases[idx];
    setState(() {
      _selectedPlaygroundIndex = idx;
      _pgPseudocode = c.starterPseudocode;
      _pgFlowchart = c.starterFlowchart ?? const FlowchartGraph();
      _pgPseudoResult = null;
      _pgFlowResult = null;
      _pgShowSolution = false;
    });
  }

  Future<void> _openQuestionDemo(BtxDemoItem item) async {
    final q = item.question;
    if (q == null) return;
    HapticFeedback.selectionClick();

    final demoCourse = LearningTopic(
      id: 'btx_demo_sandbox',
      title: 'BTX Quiz Demo Lab',
      category: item.capability.category.labelEn,
      summary: 'Isolated interactive demo sandbox.',
      videoUrl: '',
      videoDuration: '0:00',
      keyNotes: const [],
      questions: [q],
    );
    final demoChapter = LearnChapter(
      id: 'btx_demo_ch_${item.capability.typeId}',
      number: 1,
      title: item.capability.titleEn,
      description: item.capability.interactionSummary,
    );
    final demoAssessment = LearnQuizAssessment(
      id: 'btx_demo_qz_${item.capability.typeId}',
      title: item.capability.titleEn,
      kind: LearnAssessmentKind.interactiveQuiz,
      questions: [q],
      config: const GamificationConfig(
        enableXp: false,
        enableHearts: false,
        enableTimer: false,
      ),
    );

    await Navigator.of(context).push(
      CupertinoPageRoute(
        builder: (_) => LearnQuizEngineScreen(
          course: demoCourse,
          chapter: demoChapter,
          assessment: demoAssessment,
          isDemoMode: true,
        ),
      ),
    );

    if (mounted) {
      setState(() {
        _demoAttempts[item.capability.typeId] =
            (_demoAttempts[item.capability.typeId] ?? 0) + 1;
        _demoPassed[item.capability.typeId] = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final learn = LearnService.instance;
    final lang = learn.langCode;
    final isMs = lang == 'ms';

    return Scaffold(
      backgroundColor: c.background,
      appBar: CupertinoNavigationBar(
        backgroundColor: c.surface,
        border: Border(bottom: BorderSide(color: c.border, width: 0.5)),
        middle: Text(
          isMs ? 'Makmal Demo Kuiz BTX' : 'BTX Quiz Demo Lab',
          style: TextStyle(
            color: c.textPrimary,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
        trailing: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () async {
            HapticFeedback.selectionClick();
            final next = learn.preferredLanguage == LearnLanguage.en
                ? LearnLanguage.ms
                : learn.preferredLanguage == LearnLanguage.ms
                    ? LearnLanguage.bilingual
                    : LearnLanguage.en;
            await learn.setPreferredLanguage(next);
            if (mounted) setState(() {});
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: c.accentSoft,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              learn.preferredLanguage == LearnLanguage.ms
                  ? 'MS'
                  : learn.preferredLanguage == LearnLanguage.bilingual
                      ? 'EN+MS'
                      : 'EN',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: c.accent,
              ),
            ),
          ),
        ),
      ),
      body: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Row(
              children: [
                for (final tab in [
                  (0, isMs ? 'Demo (61)' : 'Demos (61)'),
                  (1, isMs ? 'Pseudokod (14)' : 'Playground (14)'),
                  (2, isMs ? 'Matriks' : 'Matrix'),
                  (3, isMs ? 'Makmal Matematik' : 'Math Lab'),
                  (4, isMs ? 'Penilaian Bertulis' : 'Written Grading'),
                  (5, 'CodeLab (15)'),
                ]) ...[
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(
                        tab.$2,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: _activeTab == tab.$1 ? Colors.white : c.textPrimary,
                        ),
                      ),
                      selected: _activeTab == tab.$1,
                      selectedColor: c.accent,
                      backgroundColor: c.surface,
                      onSelected: (_) {
                        HapticFeedback.selectionClick();
                        setState(() => _activeTab = tab.$1);
                      },
                    ),
                  ),
                ],
              ],
            ),
          ),
          Expanded(
            child: switch (_activeTab) {
              0 => _buildDemosTab(c, lang),
              1 => _buildPseudocodePlaygroundTab(c, lang),
              2 => _buildCapabilityMatrixTab(c, lang),
              3 => DemoLabMathSection(colors: c, lang: lang),
              4 => DemoLabWrittenGradingSection(colors: c, lang: lang),
              _ => DemoLabCodeLabSection(colors: c, lang: lang),
            },
          ),
        ],
      ),
    );
  }

  Widget _buildDemosTab(LearnColors c, String lang) {
    final isMs = lang == 'ms';
    final total = BtxCapabilityRegistry.totalCount;
    final full = BtxCapabilityRegistry.countByState(
        QuestionSupportState.fullySupported);
    final partial = BtxCapabilityRegistry.countByState(
        QuestionSupportState.partiallySupported);
    final planned =
        BtxCapabilityRegistry.countByState(QuestionSupportState.planned);
    final testedCount = _demoAttempts.length;

    final filtered = _selectedCategory == null
        ? _demos
        : _demos
            .where((d) => d.capability.category == _selectedCategory)
            .toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      children: [
        // Capability Dashboard + Visual Badges
        LearnSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isMs
                    ? 'Papan Pemuka Keupayaan BTX (Terasing dari XP)'
                    : 'BTX Capability Dashboard (Isolated Sandbox)',
                style: LearnTypography.sectionTitle(c),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  LearnPillBadge(
                    label: '61+ Types',
                    icon: CupertinoIcons.square_grid_2x2_fill,
                    color: c.accent,
                    backgroundColor: c.accentSoft,
                  ),
                  LearnPillBadge(
                    label: 'Interactive',
                    icon: CupertinoIcons.bolt_fill,
                    color: c.warning,
                    backgroundColor: c.warningSoft,
                  ),
                  LearnPillBadge(
                    label: 'Academic',
                    icon: CupertinoIcons.book_fill,
                    color: c.specialPurple,
                    backgroundColor: c.specialPurple.withValues(alpha: 0.14),
                  ),
                  LearnPillBadge(
                    label: 'Offline / Online',
                    icon: CupertinoIcons.checkmark_shield_fill,
                    color: c.success,
                    backgroundColor: c.successSoft,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  _StatBox(label: 'Total', value: '$total', color: c.accent, c: c),
                  const SizedBox(width: 8),
                  _StatBox(label: 'Full', value: '$full', color: c.success, c: c),
                  const SizedBox(width: 8),
                  _StatBox(label: 'Partial', value: '$partial', color: c.warning, c: c),
                  const SizedBox(width: 8),
                  _StatBox(label: 'Planned', value: '$planned', color: c.textSecondary, c: c),
                  const SizedBox(width: 8),
                  _StatBox(label: 'Tested', value: '$testedCount', color: c.accent, c: c),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Category Filter Chips
        SizedBox(
          height: 36,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              _CatChip(
                label: isMs ? 'Semua' : 'All',
                selected: _selectedCategory == null,
                c: c,
                onTap: () => setState(() => _selectedCategory = null),
              ),
              for (final cat in BtxQuestionCategory.values) ...[
                const SizedBox(width: 8),
                _CatChip(
                  label: cat.label(lang),
                  selected: _selectedCategory == cat,
                  c: c,
                  onTap: () => setState(() => _selectedCategory = cat),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),

        for (int idx = 0; idx < filtered.length; idx++) ...[
          if (idx == 0 ||
              filtered[idx].capability.category !=
                  filtered[idx - 1].capability.category) ...[
            if (idx > 0) const SizedBox(height: 6),
            Builder(builder: (_) {
              final cat = filtered[idx].capability.category;
              final (p, s) =
                  LearnCategoryPalette.colorsForKey(cat.labelEn, c.isDark);
              return LearnCategoryBanner(
                title: cat.label(lang),
                badgeText:
                    '${filtered.where((d) => d.capability.category == cat).length}',
                primary: p,
                secondary: s,
              );
            }),
            const SizedBox(height: 10),
          ],
          _buildDemoCard(filtered[idx], c, lang),
          const SizedBox(height: 10),
        ],
      ],
    );
  }

  Widget _buildDemoCard(BtxDemoItem item, LearnColors c, String lang) {
    final cap = item.capability;
    final isMs = lang == 'ms';
    final attempts = _demoAttempts[cap.typeId] ?? 0;
    final isExpanded = _expandedInlineIds.contains(cap.typeId);
    final status = resolveDemoLabStatus(item);
    final (catPrimary, _) =
        LearnCategoryPalette.colorsForKey(cap.category.labelEn, c.isDark);

    final (badgeText, badgeColor) = switch (status) {
      DemoLabSupportStatus.working => (status.label, c.success),
      DemoLabSupportStatus.partiallyWorking => (status.label, c.warning),
      DemoLabSupportStatus.requiresExternalService =>
        (status.label, c.specialPurple),
      DemoLabSupportStatus.notImplemented => (status.label, c.textSecondary),
    };

    return LearnSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              LearnNumberedBadge(number: cap.number, color: catPrimary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  cap.title(lang),
                  style: LearnTypography.title(c),
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  badgeText,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: badgeColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'type: ${cap.typeId} · ${cap.category.label(lang)}',
            style: LearnTypography.caption(c),
          ),
          const SizedBox(height: 6),
          Text(
            cap.interactionSummary,
            style: LearnTypography.bodyReading(c),
          ),
          const SizedBox(height: 10),
          if (item.isRunnable) ...[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton.icon(
                  onPressed: () => setState(() {
                    if (isExpanded) {
                      _expandedInlineIds.remove(cap.typeId);
                    } else {
                      _expandedInlineIds.add(cap.typeId);
                    }
                  }),
                  icon: Icon(
                    isExpanded
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.play_arrow_rounded,
                    size: 17,
                  ),
                  label: Text(isExpanded
                      ? (isMs ? 'Tutup Penguji' : 'Hide Tester')
                      : (isMs ? 'Uji Secara Langsung' : 'Test Inline')),
                ),
                OutlinedButton(
                  onPressed: () => _openQuestionDemo(item),
                  child: Text(isMs ? 'Skrin Penuh' : 'Full Screen'),
                ),
                if (attempts > 0)
                  Text(
                    isMs
                        ? 'Dicuba: $attempts× (${_demoPassed[cap.typeId] == true ? 'Lulus' : 'Disemak'})'
                        : 'Tested: $attempts× (${_demoPassed[cap.typeId] == true ? 'Passed' : 'Checked'})',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: _demoPassed[cap.typeId] == true
                          ? c.success
                          : c.warning,
                    ),
                  ),
              ],
            ),
            if (isExpanded)
              DemoLabInlineQuestionTester(
                item: item,
                colors: c,
                lang: lang,
                onEvaluated: (passed) {
                  setState(() {
                    _demoAttempts[cap.typeId] =
                        (_demoAttempts[cap.typeId] ?? 0) + 1;
                    _demoPassed[cap.typeId] = passed;
                  });
                },
              ),
          ] else
            Text(
              isMs
                  ? (item.unavailableReasonMs ?? 'Tidak tersedia.')
                  : (item.unavailableReasonEn ?? 'Unavailable.'),
              style: TextStyle(
                fontSize: 12,
                fontStyle: FontStyle.italic,
                color: c.textSecondary,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildPseudocodePlaygroundTab(LearnColors c, String lang) {
    final isMs = lang == 'ms';
    final current = _playgroundCases[_selectedPlaygroundIndex];

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      children: [
        // 14 Test Cases Horizontal Selector
        SizedBox(
          height: 38,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: _playgroundCases.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (ctx, i) {
              final item = _playgroundCases[i];
              final selected = i == _selectedPlaygroundIndex;
              return GestureDetector(
                onTap: () {
                  HapticFeedback.selectionClick();
                  _loadPlaygroundCase(i);
                },
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: selected ? c.accent : c.surface,
                    borderRadius: BorderRadius.circular(10),
                    border:
                        Border.all(color: selected ? c.accent : c.border),
                  ),
                  child: Text(
                    'Test ${item.testNumber}: ${item.modeTag}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: selected ? Colors.white : c.textPrimary,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 12),

        // Problem Statement Card
        LearnSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(current.title(lang), style: LearnTypography.sectionTitle(c)),
              const SizedBox(height: 6),
              Text(current.problem(lang), style: LearnTypography.bodyReading(c)),
              if ((current.referenceCode ?? '').isNotEmpty) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0E131B),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    current.referenceCode!,
                    style: LearnTypography.mono(c).copyWith(
                      color: const Color(0xFFE6EDF3),
                      fontSize: 12.5,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Interactive Question Runner for Trace Table / Predict Output (Tests 12 & 13)
        if (current.interactiveQuestion != null) ...[
          LearnSurface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isMs ? 'Aktiviti Interaktif' : 'Interactive Activity',
                  style: LearnTypography.title(c),
                ),
                const SizedBox(height: 8),
                CupertinoButton(
                  color: c.accent,
                  borderRadius: BorderRadius.circular(12),
                  onPressed: () {
                    final q = current.interactiveQuestion!;
                    Navigator.of(context).push(
                      CupertinoPageRoute(
                        builder: (_) => LearnQuizEngineScreen(
                          course: LearningTopic(
                            id: 'pg_sandbox',
                            title: 'Pseudocode Playground',
                            category: 'Programming',
                            summary: '',
                            videoUrl: '',
                            videoDuration: '0:00',
                            keyNotes: const [],
                            questions: [q],
                          ),
                          chapter: LearnChapter(
                            id: 'pg_ch_${current.id}',
                            number: 1,
                            title: current.title(lang),
                            description: current.problem(lang),
                          ),
                          assessment: LearnQuizAssessment(
                            id: 'pg_qz_${current.id}',
                            title: current.title(lang),
                            kind: LearnAssessmentKind.interactiveQuiz,
                            questions: [q],
                            config: const GamificationConfig(
                              enableXp: false,
                              enableHearts: false,
                            ),
                          ),
                          isDemoMode: true,
                        ),
                      ),
                    );
                  },
                  child: Text(
                    isMs ? 'Mula Aktiviti' : 'Start Interactive Activity',
                    style: const TextStyle(color: Colors.white),
                  ),
                ),
              ],
            ),
          ),
        ] else ...[
          // Pseudocode Editor (for Pseudocode tests)
          if (current.expectedPseudocode.isNotEmpty) ...[
            LearnSurface(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isMs ? 'Editor Pseudokod' : 'Pseudocode Editor',
                    style: LearnTypography.title(c),
                  ),
                  const SizedBox(height: 10),
                  PseudocodeEditorWidget(
                    initialCode: _pgPseudocode,
                    expectedPseudocode: current.expectedPseudocode,
                    lang: lang,
                    onChanged: (v) => _pgPseudocode = v,
                    onGenerateFlowchart: (graph) {
                      setState(() => _pgFlowchart = graph);
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],

          // Flowchart Canvas (for Flowchart tests OR generated from Pseudocode)
          if (current.starterFlowchart != null ||
              current.expectedFlowchart != null ||
              _pgFlowchart.nodes.isNotEmpty) ...[
            LearnSurface(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          isMs
                              ? 'Pembina Carta Alir (4-Arah)'
                              : 'Flowchart Builder (4-Direction)',
                          style: LearnTypography.title(c),
                        ),
                      ),
                      if (current.expectedPseudocode.isNotEmpty)
                        CupertinoButton(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          onPressed: () {
                            setState(() {
                              _pgPseudocode =
                                  PseudocodeFlowchartConverter.fromFlowchart(
                                      _pgFlowchart);
                            });
                          },
                          child: Text(
                            isMs ? 'Ke Pseudokod' : 'To Pseudocode',
                            style: TextStyle(fontSize: 12, color: c.accent),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  FlowchartBuilderWidget(
                    initialGraph: _pgFlowchart,
                    lang: lang,
                    height: 320,
                    onChanged: (g) => _pgFlowchart = g,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],

          // Submit, Reset, Reference Solution Buttons
          Row(
            children: [
              Expanded(
                child: CupertinoButton(
                  color: c.accent,
                  borderRadius: BorderRadius.circular(12),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  onPressed: () {
                    HapticFeedback.mediumImpact();
                    setState(() {
                      if (current.expectedPseudocode.isNotEmpty) {
                        _pgPseudoResult = PseudocodeEvaluator.evaluate(
                          studentSource: _pgPseudocode,
                          expectedLines: current.expectedPseudocode,
                        );
                      }
                      if (current.expectedFlowchart != null) {
                        _pgFlowResult = FlowchartEvaluator.evaluate(
                          student: _pgFlowchart,
                          expected: current.expectedFlowchart!,
                        );
                      }
                    });
                  },
                  child: Text(
                    isMs ? 'Hantar Jawapan' : 'Submit Answer',
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              CupertinoButton(
                color: c.surface,
                borderRadius: BorderRadius.circular(12),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                onPressed: () => _loadPlaygroundCase(_selectedPlaygroundIndex),
                child: Text(
                  isMs ? 'Set Semula' : 'Reset',
                  style: TextStyle(color: c.textPrimary),
                ),
              ),
              const SizedBox(width: 8),
              CupertinoButton(
                color: c.surface,
                borderRadius: BorderRadius.circular(12),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                onPressed: () =>
                    setState(() => _pgShowSolution = !_pgShowSolution),
                child: Text(
                  isMs ? 'Rujukan' : 'Solution',
                  style: TextStyle(color: c.accent),
                ),
              ),
            ],
          ),

          if (_pgPseudoResult != null) ...[
            const SizedBox(height: 12),
            LearnSurface(
              child: Text(
                _pgPseudoResult!.feedback(lang),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: _pgPseudoResult!.isCorrect ? c.success : c.danger,
                ),
              ),
            ),
          ],

          if (_pgFlowResult != null) ...[
            const SizedBox(height: 12),
            LearnSurface(
              child: Text(
                '${_pgFlowResult!.localizedFeedback(lang)} (${_pgFlowResult!.scorePercent}%)',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: _pgFlowResult!.isPassed ? c.success : c.danger,
                ),
              ),
            ),
          ],

          if (_pgShowSolution && current.expectedPseudocode.isNotEmpty) ...[
            const SizedBox(height: 12),
            LearnSurface(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isMs ? 'Penyelesaian Rujukan' : 'Reference Solution',
                    style: LearnTypography.title(c),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    current.expectedPseudocode.join('\n'),
                    style: LearnTypography.mono(c).copyWith(fontSize: 12.5),
                  ),
                ],
              ),
            ),
          ],
        ],
      ],
    );
  }

  Widget _buildCapabilityMatrixTab(LearnColors c, String lang) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      children: [
        LearnSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Live Capability Matrix (${BtxCapabilityRegistry.totalCount} Types)',
                style: LearnTypography.sectionTitle(c),
              ),
              const SizedBox(height: 4),
              Text(
                'Reflects actual registry state and demos tested in this session.',
                style: LearnTypography.caption(c),
              ),
              const SizedBox(height: 10),
              for (final item in _demos) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: Text(
                          '${item.capability.number}. ${item.capability.title(lang)}',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: c.textPrimary,
                          ),
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: Text(
                          resolveDemoLabStatus(item).label,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: switch (resolveDemoLabStatus(item)) {
                              DemoLabSupportStatus.working => c.success,
                              DemoLabSupportStatus.partiallyWorking => c.warning,
                              DemoLabSupportStatus.requiresExternalService =>
                                c.specialPurple,
                              DemoLabSupportStatus.notImplemented =>
                                c.textSecondary,
                            },
                          ),
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: Text(
                          _demoPassed[item.capability.typeId] == true
                              ? 'Tested ✓'
                              : (item.isRunnable ? 'Ready' : 'N/A'),
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: _demoPassed[item.capability.typeId] == true
                                ? c.success
                                : c.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _StatBox extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  final LearnColors c;

  const _StatBox({
    required this.label,
    required this.value,
    required this.color,
    required this.c,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: c.surfaceSecondary,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          children: [
            Text(
              value,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(fontSize: 10.5, color: c.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

class _CatChip extends StatelessWidget {
  final String label;
  final bool selected;
  final LearnColors c;
  final VoidCallback onTap;

  const _CatChip({
    required this.label,
    required this.selected,
    required this.c,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? c.accent : c.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: selected ? c.accent : c.border),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: selected ? Colors.white : c.textPrimary,
          ),
        ),
      ),
    );
  }
}
