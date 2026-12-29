import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../models/flowchart_model.dart';
import '../../theme/learn_design_system.dart';
import '../play_engine_service.dart';

/// Phase 5 Interactive Flowchart Puzzle & Step-by-Step Execution Lab.
class FlowchartPuzzleLabScreen extends StatefulWidget {
  const FlowchartPuzzleLabScreen({super.key});

  @override
  State<FlowchartPuzzleLabScreen> createState() =>
      _FlowchartPuzzleLabScreenState();
}

class _FlowchartPuzzleLabScreenState extends State<FlowchartPuzzleLabScreen> {
  int _puzzleIdx = 0;
  late List<({String id, FlowchartSymbolType type, String label})> _orderedSteps;
  int _sampleInput = 75;
  List<String> _traceLog = const [];
  String? _hintText;

  static const _puzzles = [
    (
      id: 'flow_pass_fail',
      title: '1. Exam Pass/Fail Decision',
      prompt: 'Order the symbols from Start -> Input Score -> Check >= 50 -> Output -> End.',
      hint: 'Every flowchart begins with START, reads INPUT, evaluates a Decision, outputs, and stops.',
      expectedIds: ['start', 'input', 'decision', 'output', 'end'],
    ),
    (
      id: 'flow_sum_loop',
      title: '2. Sum Accumulator',
      prompt: 'Arrange initializing sum = 0 -> reading N -> adding to sum -> printing total -> End.',
      hint: 'Initialize variables in a Process block right after START before adding INPUT.',
      expectedIds: ['start', 'init', 'input', 'add', 'output', 'end'],
    ),
  ];

  @override
  void initState() {
    super.initState();
    _loadPuzzle(0);
  }

  void _loadPuzzle(int idx) {
    _puzzleIdx = idx;
    _traceLog = const [];
    _hintText = null;
    if (idx == 0) {
      _orderedSteps = [
        (id: 'input', type: FlowchartSymbolType.input, label: 'INPUT score'),
        (id: 'start', type: FlowchartSymbolType.start, label: 'START'),
        (
          id: 'decision',
          type: FlowchartSymbolType.decision,
          label: 'IF score >= 50',
        ),
        (id: 'end', type: FlowchartSymbolType.end, label: 'STOP'),
        (
          id: 'output',
          type: FlowchartSymbolType.output,
          label: 'OUTPUT PASS / FAIL',
        ),
      ];
    } else {
      _orderedSteps = [
        (id: 'init', type: FlowchartSymbolType.process, label: 'SET sum = 0'),
        (id: 'start', type: FlowchartSymbolType.start, label: 'START'),
        (id: 'add', type: FlowchartSymbolType.process, label: 'SET sum = sum + n'),
        (id: 'input', type: FlowchartSymbolType.input, label: 'INPUT n'),
        (id: 'end', type: FlowchartSymbolType.end, label: 'STOP'),
        (id: 'output', type: FlowchartSymbolType.output, label: 'OUTPUT sum'),
      ];
    }
  }

  void _executeFlowchart() async {
    final p = _puzzles[_puzzleIdx];
    final currentIds = _orderedSteps.map((s) => s.id).toList();
    final trace = <String>[];

    bool valid = true;
    for (int i = 0; i < currentIds.length; i++) {
      if (i >= p.expectedIds.length || currentIds[i] != p.expectedIds[i]) {
        valid = false;
        break;
      }
    }

    if (!valid) {
      setState(() {
        _traceLog = [
          'Validation Error: Execution sequence mismatch.',
          'Check START placement and ensure INPUT precedes Process/Decision.',
        ];
      });
      return;
    }

    if (_puzzleIdx == 0) {
      trace.add('1. START');
      trace.add('2. INPUT score = $_sampleInput');
      trace.add('3. DECISION (score >= 50) -> ${_sampleInput >= 50 ? 'TRUE' : 'FALSE'}');
      trace.add('4. OUTPUT ${_sampleInput >= 50 ? 'PASS' : 'FAIL'}');
      trace.add('5. STOP');
    } else {
      trace.add('1. START');
      trace.add('2. sum = 0');
      trace.add('3. INPUT n = $_sampleInput');
      trace.add('4. sum = 0 + $_sampleInput = $_sampleInput');
      trace.add('5. OUTPUT sum ($_sampleInput)');
      trace.add('6. STOP');
    }

    final awarded =
        await PlayEngineService.instance.recordLabCompletion(p.id, xp: 40);
    if (!mounted) return;
    setState(() => _traceLog = trace);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(awarded
            ? 'Flowchart executed! +40 XP awarded.'
            : 'Flowchart validated & executed.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final p = _puzzles[_puzzleIdx];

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
          'Flowchart Puzzle Lab',
          style: TextStyle(color: c.textPrimary, fontWeight: FontWeight.w700),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            Wrap(
              spacing: 8,
              children: [
                for (int i = 0; i < _puzzles.length; i++)
                  ChoiceChip(
                    label: Text(_puzzles[i].title),
                    selected: _puzzleIdx == i,
                    onSelected: (_) => setState(() => _loadPuzzle(i)),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            LearnSurface(
              padding: const EdgeInsets.all(14),
              child: Text(p.prompt, style: LearnTypography.bodyReading(c)),
            ),
            const SizedBox(height: 12),
            Text('Drag Handles to Connect Flow Order',
                style: LearnTypography.title(c)),
            const SizedBox(height: 8),
            ReorderableListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _orderedSteps.length,
              onReorderItem: (oldIndex, newIndex) {
                setState(() {
                  final item = _orderedSteps.removeAt(oldIndex);
                  _orderedSteps.insert(newIndex, item);
                });
              },
              itemBuilder: (_, idx) {
                final step = _orderedSteps[idx];
                return Padding(
                  key: ValueKey('${p.id}_${step.id}'),
                  padding: const EdgeInsets.only(bottom: 8),
                  child: LearnSurface(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        StatusBadge(
                          label: step.type.name.toUpperCase(),
                          kind: LearnStatusKind.info,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            step.label,
                            style: TextStyle(
                              color: c.textPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Icon(CupertinoIcons.line_horizontal_3,
                            color: c.textSecondary),
                      ],
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 10),
            Text('Test Input Value: $_sampleInput',
                style: LearnTypography.caption(c)),
            Slider(
              value: _sampleInput.toDouble(),
              min: 0,
              max: 100,
              divisions: 20,
              onChanged: (v) => setState(() => _sampleInput = v.round()),
            ),
            Row(
              children: [
                Expanded(
                  child: CloudeXSecondaryButton(
                    label: 'Hint',
                    onPressed: () => setState(() => _hintText = p.hint),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: CloudeXPrimaryButton(
                    label: 'Validate & Run',
                    onPressed: _executeFlowchart,
                  ),
                ),
              ],
            ),
            if (_hintText != null) ...[
              const SizedBox(height: 10),
              LearnSurface(
                padding: const EdgeInsets.all(12),
                child: Text(_hintText!, style: TextStyle(color: c.warning)),
              ),
            ],
            if (_traceLog.isNotEmpty) ...[
              const SizedBox(height: 12),
              LearnSurface(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Execution Trace', style: LearnTypography.title(c)),
                    const SizedBox(height: 6),
                    for (final line in _traceLog)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(line, style: LearnTypography.caption(c)),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
