import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../theme/learn_design_system.dart';
import '../play_engine_service.dart';
import 'circuit_solver_engine.dart';

/// Interactive 2D Breadboard Circuit Builder + Virtual Digital Multimeter
/// backed by [CircuitSolver] nodal & KVL/KCL electrical evaluation.
class CircuitBuilderLabScreen extends StatefulWidget {
  const CircuitBuilderLabScreen({super.key});

  @override
  State<CircuitBuilderLabScreen> createState() =>
      _CircuitBuilderLabScreenState();
}

class _CircuitBuilderLabScreenState extends State<CircuitBuilderLabScreen> {
  final _solver = const CircuitSolver();
  int _challengeIdx = 0;
  String _dmmMode = 'V'; // V, mA, Ohm
  String _probeNode = 'N1';
  double _resistorInputOhm = 220;
  bool _switchClosed = true;
  late List<CircuitComponentNode> _components;

  static const _challenges = [
    (
      id: 'circuit_simple_led',
      title: '1. Simple LED Circuit',
      goal: 'Light up the red LED safely (1-25 mA) with 5V supply & series resistor.',
    ),
    (
      id: 'circuit_series',
      title: '2. Series Resistors',
      goal: 'Combine two resistors in series (VCC -> N1 -> N2 -> GND) and measure N1 drop.',
    ),
    (
      id: 'circuit_parallel',
      title: '3. Parallel Branches',
      goal: 'Connect parallel resistors across N1 -> GND to halve equivalent resistance.',
    ),
    (
      id: 'circuit_fault',
      title: '4. Short / Open Fault Diagnosis',
      goal: 'Observe wire short or open switch fault and restore safe LED operation.',
    ),
  ];

  @override
  void initState() {
    super.initState();
    _loadPreset(0);
  }

  void _loadPreset(int idx) {
    _challengeIdx = idx;
    _switchClosed = true;
    switch (idx) {
      case 0:
        _resistorInputOhm = 220;
        _components = [
          const CircuitComponentNode(
            id: 'bat1',
            kind: CircuitComponentKind.battery,
            fromNode: 'VCC',
            toNode: 'GND',
            value: 5.0,
          ),
          const CircuitComponentNode(
            id: 'sw1',
            kind: CircuitComponentKind.switchSpst,
            fromNode: 'VCC',
            toNode: 'N1',
            closedOrForward: true,
          ),
          CircuitComponentNode(
            id: 'r1',
            kind: CircuitComponentKind.resistor,
            fromNode: 'N1',
            toNode: 'N2',
            value: _resistorInputOhm,
          ),
          const CircuitComponentNode(
            id: 'led1',
            kind: CircuitComponentKind.led,
            fromNode: 'N2',
            toNode: 'GND',
            closedOrForward: true,
          ),
        ];
        break;
      case 1:
        _resistorInputOhm = 330;
        _components = [
          const CircuitComponentNode(
            id: 'bat1',
            kind: CircuitComponentKind.battery,
            fromNode: 'VCC',
            toNode: 'GND',
            value: 9.0,
          ),
          CircuitComponentNode(
            id: 'r1',
            kind: CircuitComponentKind.resistor,
            fromNode: 'VCC',
            toNode: 'N1',
            value: _resistorInputOhm,
          ),
          const CircuitComponentNode(
            id: 'r2',
            kind: CircuitComponentKind.resistor,
            fromNode: 'N1',
            toNode: 'GND',
            value: 330,
          ),
        ];
        break;
      case 2:
        _resistorInputOhm = 200;
        _components = [
          const CircuitComponentNode(
            id: 'bat1',
            kind: CircuitComponentKind.battery,
            fromNode: 'VCC',
            toNode: 'GND',
            value: 6.0,
          ),
          const CircuitComponentNode(
            id: 'w1',
            kind: CircuitComponentKind.wire,
            fromNode: 'VCC',
            toNode: 'N1',
          ),
          CircuitComponentNode(
            id: 'r1',
            kind: CircuitComponentKind.resistor,
            fromNode: 'N1',
            toNode: 'GND',
            value: _resistorInputOhm,
          ),
          const CircuitComponentNode(
            id: 'r2',
            kind: CircuitComponentKind.resistor,
            fromNode: 'N1',
            toNode: 'GND',
            value: 200,
          ),
        ];
        break;
      default:
        _resistorInputOhm = 100;
        _components = [
          const CircuitComponentNode(
            id: 'bat1',
            kind: CircuitComponentKind.battery,
            fromNode: 'VCC',
            toNode: 'GND',
            value: 5.0,
          ),
          const CircuitComponentNode(
            id: 'w_short',
            kind: CircuitComponentKind.wire,
            fromNode: 'VCC',
            toNode: 'GND',
          ),
          const CircuitComponentNode(
            id: 'led1',
            kind: CircuitComponentKind.led,
            fromNode: 'N1',
            toNode: 'GND',
            closedOrForward: true,
          ),
        ];
        break;
    }
  }

  Future<void> _verifyAndClaim(CircuitSimulationResult res) async {
    final challenge = _challenges[_challengeIdx];
    bool passed = false;
    if (_challengeIdx == 0) {
      passed = res.ledLit && !res.ledOverloaded;
    } else if (_challengeIdx == 1 || _challengeIdx == 2) {
      passed = res.hasClosedLoop && !res.isShortCircuit && res.currentMa > 0;
    } else {
      passed = !res.isShortCircuit && res.hasClosedLoop && res.currentMa < 30;
    }

    if (!passed) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Not solved yet: ${res.diagnosticMessage}')),
      );
      return;
    }
    final awarded =
        await PlayEngineService.instance.recordLabCompletion(challenge.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(awarded
            ? 'Verified! +45 XP awarded for ${challenge.title}.'
            : '${challenge.title} validated cleanly.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final sim = _solver.solve(_components);

    final String dmmReading = switch (_dmmMode) {
      'mA' => '${sim.currentMa.toStringAsFixed(2)} mA',
      'Ohm' => sim.equivalentResistanceOhm.isFinite
          ? '${sim.equivalentResistanceOhm.toStringAsFixed(1)} Ω'
          : 'OL (Open)',
      _ =>
        '${(sim.nodeVoltages[_probeNode] ?? 0.0).toStringAsFixed(2)} V ($_probeNode)',
    };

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
          '2D Circuit Builder & DMM',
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
                  return Material(
                    color: sel ? c.primary : c.surface,
                    borderRadius: BorderRadius.circular(10),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => setState(() => _loadPreset(idx)),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: sel ? c.primary : c.border),
                        ),
                        child: Text(
                          _challenges[idx].title,
                          style: TextStyle(
                            color: sel ? c.onPrimary : c.textPrimary,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 12),
            LearnSurface(
              padding: const EdgeInsets.all(14),
              child: Text(
                _challenges[_challengeIdx].goal,
                style: LearnTypography.bodyReading(c),
              ),
            ),
            const SizedBox(height: 14),

            // 2D Interactive Breadboard Schematic Canvas
            Container(
              height: 190,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: c.surfaceSecondary,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: c.border),
              ),
              child: CustomPaint(
                painter: _BreadboardPainter(
                  components: _components,
                  sim: sim,
                  c: c,
                ),
                child: const SizedBox.expand(),
              ),
            ),
            const SizedBox(height: 14),

            // Digital Multimeter Instrument
            LearnSurface(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Digital Multimeter', style: LearnTypography.title(c)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final mode in ['V', 'mA', 'Ohm'])
                        ChoiceChip(
                          label: Text(mode),
                          selected: _dmmMode == mode,
                          onSelected: (_) => setState(() => _dmmMode = mode),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0A1412),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: c.border),
                    ),
                    child: Text(
                      dmmReading,
                      style: const TextStyle(
                        color: Color(0xFF4ADE80),
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ),
                  if (_dmmMode == 'V') ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final n in ['VCC', 'N1', 'N2', 'GND'])
                          ChoiceChip(
                            label: Text('Probe $n'),
                            selected: _probeNode == n,
                            onSelected: (_) => setState(() => _probeNode = n),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 8),
                  Text(
                    sim.diagnosticMessage,
                    style: TextStyle(
                      color: sim.isShortCircuit || sim.ledOverloaded
                          ? c.danger
                          : (sim.hasClosedLoop ? c.success : c.warning),
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Component Workbench Controls
            LearnSurface(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Breadboard Components (${_components.length})',
                      style: LearnTypography.title(c)),
                  const SizedBox(height: 10),
                  for (int i = 0; i < _components.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${_components[i].kind.label} (${_components[i].fromNode} → ${_components[i].toNode})'
                              '${_components[i].kind == CircuitComponentKind.resistor ? ' · ${_components[i].value.toInt()} Ω' : ''}'
                              '${_components[i].kind == CircuitComponentKind.battery ? ' · ${_components[i].value.toStringAsFixed(1)} V' : ''}',
                              style: TextStyle(
                                color: c.textPrimary,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (_components[i].kind == CircuitComponentKind.switchSpst)
                            CupertinoSwitch(
                              value: _switchClosed,
                              onChanged: (v) {
                                HapticFeedback.selectionClick();
                                setState(() {
                                  _switchClosed = v;
                                  _components[i] = _components[i]
                                      .copyWith(closedOrForward: v);
                                });
                              },
                            ),
                          IconButton(
                            icon: Icon(CupertinoIcons.trash,
                                size: 17, color: c.danger),
                            onPressed: _components[i].kind ==
                                    CircuitComponentKind.battery
                                ? null
                                : () => setState(() => _components.removeAt(i)),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 8),
                  Text('Adjust R1 Resistance: ${_resistorInputOhm.toInt()} Ω',
                      style: LearnTypography.caption(c)),
                  Slider(
                    value: _resistorInputOhm,
                    min: 47,
                    max: 1000,
                    divisions: 20,
                    onChanged: (v) {
                      setState(() {
                        _resistorInputOhm = v;
                        final idx = _components.indexWhere(
                            (e) => e.kind == CircuitComponentKind.resistor);
                        if (idx >= 0) {
                          _components[idx] =
                              _components[idx].copyWith(value: v);
                        }
                      });
                    },
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      CloudeXSecondaryButton(
                        label: '+ Resistor (N1→GND)',
                        onPressed: () => setState(() {
                          _components.add(
                            CircuitComponentNode(
                              id: 'r_${DateTime.now().millisecondsSinceEpoch}',
                              kind: CircuitComponentKind.resistor,
                              fromNode: 'N1',
                              toNode: 'GND',
                              value: _resistorInputOhm,
                            ),
                          );
                        }),
                      ),
                      CloudeXSecondaryButton(
                        label: '+ Capacitor (N1→GND)',
                        onPressed: () => setState(() {
                          _components.add(
                            CircuitComponentNode(
                              id: 'c_${DateTime.now().millisecondsSinceEpoch}',
                              kind: CircuitComponentKind.capacitor,
                              fromNode: 'N1',
                              toNode: 'GND',
                              value: 100,
                            ),
                          );
                        }),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            CloudeXPrimaryButton(
              label: 'Validate Circuit Challenge',
              expand: true,
              onPressed: () => _verifyAndClaim(sim),
            ),
          ],
        ),
      ),
    );
  }
}

class _BreadboardPainter extends CustomPainter {
  final List<CircuitComponentNode> components;
  final CircuitSimulationResult sim;
  final LearnColors c;

  _BreadboardPainter({
    required this.components,
    required this.sim,
    required this.c,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rails = {'VCC': 0.14, 'N1': 0.38, 'N2': 0.62, 'GND': 0.86};
    final railPaint = Paint()
      ..color = c.border
      ..strokeWidth = 2.0;

    rails.forEach((name, frac) {
      final y = size.height * frac;
      canvas.drawLine(Offset(38, y), Offset(size.width - 14, y), railPaint);
      final tp = TextPainter(
        text: TextSpan(
          text: name,
          style: TextStyle(
            color: name == 'VCC' ? c.primary : c.textSecondary,
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(4, y - tp.height / 2));
    });

    final stepX = (size.width - 70) / (components.length + 1);
    for (int i = 0; i < components.length; i++) {
      final comp = components[i];
      final x = 50 + stepX * (i + 1);
      final y1 = size.height * (rails[comp.fromNode] ?? 0.2);
      final y2 = size.height * (rails[comp.toNode] ?? 0.8);

      final wireColor = sim.isShortCircuit
          ? c.danger
          : sim.hasClosedLoop
              ? c.success
              : c.textSecondary;
      final wirePaint = Paint()
        ..color = wireColor
        ..strokeWidth = 2.6;
      canvas.drawLine(Offset(x, y1), Offset(x, y2), wirePaint);

      final mid = Offset(x, (y1 + y2) / 2);
      final badgeBg = Paint()
        ..color = comp.kind == CircuitComponentKind.led && sim.ledLit
            ? const Color(0xFFFF3B5C)
            : c.surfaceElevated;
      canvas.drawCircle(mid, 14, badgeBg);

      final tag = switch (comp.kind) {
        CircuitComponentKind.battery => 'V',
        CircuitComponentKind.resistor => 'R',
        CircuitComponentKind.led => 'LED',
        CircuitComponentKind.switchSpst => comp.closedOrForward ? 'SW' : 'OPN',
        CircuitComponentKind.capacitor => 'C',
        CircuitComponentKind.diode => 'D',
        CircuitComponentKind.transistorNpn => 'Q',
        CircuitComponentKind.wire => 'W',
      };
      final tp = TextPainter(
        text: TextSpan(
          text: tag,
          style: TextStyle(
            color: c.textPrimary,
            fontSize: 9.5,
            fontWeight: FontWeight.w800,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(mid.dx - tp.width / 2, mid.dy - tp.height / 2));
    }
  }

  @override
  bool shouldRepaint(covariant _BreadboardPainter oldDelegate) => true;
}
