import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../theme/learn_design_system.dart';
import '../play_engine_service.dart';

enum LogicGateType { and, or, not, nand, nor, xor, xnor }

extension LogicGateTypeX on LogicGateType {
  String get label => name.toUpperCase();

  bool evaluate(bool a, bool b) => switch (this) {
        LogicGateType.and => a && b,
        LogicGateType.or => a || b,
        LogicGateType.not => !a,
        LogicGateType.nand => !(a && b),
        LogicGateType.nor => !(a || b),
        LogicGateType.xor => a != b,
        LogicGateType.xnor => a == b,
      };
}

/// Interactive Multi-Gate Combinational Logic Workbench + Live Truth Table
/// supporting all 7 standard logic gates and guided logic challenges.
class LogicGateLabScreen extends StatefulWidget {
  const LogicGateLabScreen({super.key});

  @override
  State<LogicGateLabScreen> createState() => _LogicGateLabScreenState();
}

class _LogicGateLabScreenState extends State<LogicGateLabScreen> {
  bool _inA = true;
  bool _inB = false;
  bool _inC = false;
  LogicGateType _gate1 = LogicGateType.xor;
  LogicGateType _gate2 = LogicGateType.and;
  bool _cascadeGate1ToGate2 = true;
  int _challengeIdx = 0;

  static const _challenges = [
    (
      id: 'logic_half_adder_sum',
      title: '1. Half Adder (Sum + Carry)',
      goal: 'Configure Gate 1 = XOR (Sum) and cascade or pair Gate 2 = AND for Carry.',
      expectedGate1: LogicGateType.xor,
      expectedGate2: LogicGateType.and,
    ),
    (
      id: 'logic_nand_universal',
      title: '2. NAND Inverter Chain',
      goal: 'Build Gate 1 = NAND followed by Gate 2 = NOT to recover AND logic.',
      expectedGate1: LogicGateType.nand,
      expectedGate2: LogicGateType.not,
    ),
    (
      id: 'logic_xnor_comp',
      title: '3. Equality Detector',
      goal: 'Configure Gate 1 = XNOR so output = 1 whenever A equals B.',
      expectedGate1: LogicGateType.xnor,
      expectedGate2: LogicGateType.or,
    ),
  ];

  bool _evalStage(bool a, bool b, bool cIn) {
    final g1 = _gate1.evaluate(a, b);
    return _cascadeGate1ToGate2
        ? _gate2.evaluate(g1, cIn)
        : _gate2.evaluate(a, b);
  }

  Future<void> _verifyLogicChallenge() async {
    final ch = _challenges[_challengeIdx];
    final ok = _gate1 == ch.expectedGate1 && _gate2 == ch.expectedGate2;
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Set Gate 1 to ${ch.expectedGate1.label} and Gate 2 to ${ch.expectedGate2.label}.',
          ),
        ),
      );
      return;
    }
    final awarded =
        await PlayEngineService.instance.recordLabCompletion(ch.id, xp: 40);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(awarded
            ? 'Logic Challenge Solved! +40 XP awarded.'
            : 'Logic configuration verified.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final g1Out = _gate1.evaluate(_inA, _inB);
    final finalOut = _evalStage(_inA, _inB, _inC);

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
          'Logic Gate Workbench',
          style: TextStyle(color: c.textPrimary, fontWeight: FontWeight.w700),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            SizedBox(
              height: 40,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _challenges.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (_, idx) {
                  final sel = _challengeIdx == idx;
                  return ChoiceChip(
                    label: Text(_challenges[idx].title),
                    selected: sel,
                    onSelected: (_) => setState(() => _challengeIdx = idx),
                  );
                },
              ),
            ),
            const SizedBox(height: 10),
            LearnSurface(
              padding: const EdgeInsets.all(13),
              child: Text(_challenges[_challengeIdx].goal,
                  style: LearnTypography.bodyReading(c)),
            ),
            const SizedBox(height: 14),

            // Input toggles & Output Probe
            LearnSurface(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Live Signal Inputs & Probes',
                      style: LearnTypography.title(c)),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      _pinToggle('IN A', _inA, c,
                          () => setState(() => _inA = !_inA)),
                      const SizedBox(width: 8),
                      _pinToggle('IN B', _inB, c,
                          () => setState(() => _inB = !_inB)),
                      const SizedBox(width: 8),
                      _pinToggle('IN C', _inC, c,
                          () => setState(() => _inC = !_inC)),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: StatusBadge(
                          label: 'Gate 1 (${_gate1.label}): ${g1Out ? 1 : 0}',
                          kind: g1Out
                              ? LearnStatusKind.completed
                              : LearnStatusKind.notStarted,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: StatusBadge(
                          label:
                              'OUT (${_gate2.label}): ${finalOut ? 1 : 0}',
                          kind: finalOut
                              ? LearnStatusKind.completed
                              : LearnStatusKind.error,
                        ),
                      ),
                    ],
                  ),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    value: _cascadeGate1ToGate2,
                    title: Text(
                      'Connect Gate 1 output into Gate 2 input',
                      style: TextStyle(color: c.textPrimary, fontSize: 13.5),
                    ),
                    onChanged: (v) =>
                        setState(() => _cascadeGate1ToGate2 = v),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Gate Selectors
            LearnSurface(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Select Gate 1', style: LearnTypography.title(c)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final g in LogicGateType.values)
                        ChoiceChip(
                          label: Text(g.label),
                          selected: _gate1 == g,
                          onSelected: (_) {
                            HapticFeedback.selectionClick();
                            setState(() => _gate1 = g);
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text('Select Gate 2', style: LearnTypography.title(c)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final g in LogicGateType.values)
                        ChoiceChip(
                          label: Text(g.label),
                          selected: _gate2 == g,
                          onSelected: (_) {
                            HapticFeedback.selectionClick();
                            setState(() => _gate2 = g);
                          },
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Auto-Generated Live Truth Table
            LearnSurface(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Generated Truth Table', style: LearnTypography.title(c)),
                  const SizedBox(height: 8),
                  for (final row in const [
                    (false, false),
                    (false, true),
                    (true, false),
                    (true, true),
                  ])
                    Container(
                      margin: const EdgeInsets.only(bottom: 6),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: c.surfaceElevated,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('A=${row.$1 ? 1 : 0}  B=${row.$2 ? 1 : 0}  C=${_inC ? 1 : 0}',
                              style: TextStyle(color: c.textPrimary)),
                          Text(
                            'G1=${_gate1.evaluate(row.$1, row.$2) ? 1 : 0} · OUT=${_evalStage(row.$1, row.$2, _inC) ? 1 : 0}',
                            style: TextStyle(
                              color: _evalStage(row.$1, row.$2, _inC)
                                  ? c.success
                                  : c.textSecondary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            CloudeXPrimaryButton(
              label: 'Check Logic Challenge',
              expand: true,
              onPressed: _verifyLogicChallenge,
            ),
          ],
        ),
      ),
    );
  }

  Widget _pinToggle(
    String label,
    bool value,
    LearnColors c,
    VoidCallback onTap,
  ) {
    return Expanded(
      child: Material(
        color: value ? c.primary : c.surfaceElevated,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: Container(
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: value ? c.primary : c.border),
            ),
            child: Text(
              '$label: ${value ? 1 : 0}',
              style: TextStyle(
                color: value ? c.onPrimary : c.textPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
