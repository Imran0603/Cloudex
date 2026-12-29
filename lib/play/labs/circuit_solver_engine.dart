import 'dart:collection';
import 'dart:math' as math;

enum CircuitComponentKind {
  battery,
  resistor,
  led,
  diode,
  capacitor,
  transistorNpn,
  switchSpst,
  wire,
}

extension CircuitComponentKindX on CircuitComponentKind {
  String get label => switch (this) {
        CircuitComponentKind.battery => 'DC Supply',
        CircuitComponentKind.resistor => 'Resistor',
        CircuitComponentKind.led => 'LED',
        CircuitComponentKind.diode => 'Diode',
        CircuitComponentKind.capacitor => 'Capacitor',
        CircuitComponentKind.transistorNpn => 'NPN Transistor',
        CircuitComponentKind.switchSpst => 'Switch',
        CircuitComponentKind.wire => 'Wire',
      };
}

class CircuitComponentNode {
  final String id;
  final CircuitComponentKind kind;
  final String fromNode; // e.g. 'VCC', 'N1', 'N2', 'GND'
  final String toNode;
  final double value; // Volts, Ohms, or uF
  final bool closedOrForward; // Switch state or Diode polarity

  const CircuitComponentNode({
    required this.id,
    required this.kind,
    required this.fromNode,
    required this.toNode,
    this.value = 0,
    this.closedOrForward = true,
  });

  CircuitComponentNode copyWith({
    String? fromNode,
    String? toNode,
    double? value,
    bool? closedOrForward,
  }) {
    return CircuitComponentNode(
      id: id,
      kind: kind,
      fromNode: fromNode ?? this.fromNode,
      toNode: toNode ?? this.toNode,
      value: value ?? this.value,
      closedOrForward: closedOrForward ?? this.closedOrForward,
    );
  }
}

class CircuitSimulationResult {
  final bool hasClosedLoop;
  final bool isShortCircuit;
  final bool reversePolarityBlocked;
  final bool capacitorBlockingDc;
  final bool ledLit;
  final bool ledOverloaded;
  final double supplyVoltage;
  final double equivalentResistanceOhm;
  final double currentMa;
  final double ledForwardDropV;
  final Map<String, double> nodeVoltages;
  final String diagnosticMessage;

  const CircuitSimulationResult({
    required this.hasClosedLoop,
    required this.isShortCircuit,
    required this.reversePolarityBlocked,
    required this.capacitorBlockingDc,
    required this.ledLit,
    required this.ledOverloaded,
    required this.supplyVoltage,
    required this.equivalentResistanceOhm,
    required this.currentMa,
    required this.ledForwardDropV,
    required this.nodeVoltages,
    required this.diagnosticMessage,
  });
}

/// Pure Dart nodal electrical solver (separated from UI per Section 13 & 14).
/// Evaluates series/parallel paths from `VCC` to `GND`, KVL voltage drops,
/// Ohm's Law branch currents, diode bias, capacitor DC open behavior,
/// and short-circuit/open-circuit faults.
class CircuitSolver {
  const CircuitSolver();

  CircuitSimulationResult solve(List<CircuitComponentNode> components) {
    final batteries =
        components.where((c) => c.kind == CircuitComponentKind.battery).toList();
    if (batteries.isEmpty) {
      return const CircuitSimulationResult(
        hasClosedLoop: false,
        isShortCircuit: false,
        reversePolarityBlocked: false,
        capacitorBlockingDc: false,
        ledLit: false,
        ledOverloaded: false,
        supplyVoltage: 0,
        equivalentResistanceOhm: 0,
        currentMa: 0,
        ledForwardDropV: 0,
        nodeVoltages: {'VCC': 0, 'GND': 0},
        diagnosticMessage: 'Add a DC Supply between VCC and GND to energize.',
      );
    }

    final supplyV = batteries.fold<double>(0.0, (s, b) => s + b.value);
    final passive = components
        .where((c) => c.kind != CircuitComponentKind.battery)
        .toList();

    // Build adjacency excluding open switches, reverse diodes, and DC-open capacitors.
    final activeEdges = <CircuitComponentNode>[];
    bool sawBlockedDiode = false;
    bool sawCapacitorInPath = false;
    bool sawOpenSwitch = false;

    for (final c in passive) {
      if (c.kind == CircuitComponentKind.switchSpst && !c.closedOrForward) {
        sawOpenSwitch = true;
        continue;
      }
      if ((c.kind == CircuitComponentKind.diode ||
              c.kind == CircuitComponentKind.led ||
              c.kind == CircuitComponentKind.transistorNpn) &&
          !c.closedOrForward) {
        sawBlockedDiode = true;
        continue;
      }
      if (c.kind == CircuitComponentKind.capacitor) {
        sawCapacitorInPath = true;
        continue;
      }
      activeEdges.add(c);
    }

    // BFS all simple conducting paths from VCC to GND to detect series/parallel branches.
    final paths = _findAllPaths('VCC', 'GND', activeEdges);
    if (paths.isEmpty) {
      final msg = sawOpenSwitch
          ? 'Open switch detected (0 mA). Close the switch to complete the circuit.'
          : sawBlockedDiode
              ? 'Reverse-biased semiconductor blocking current (0 mA).'
              : sawCapacitorInPath
                  ? 'Capacitor charged at steady-state DC (open branch, 0 mA).'
                  : 'Open circuit: connect a continuous conducting path from VCC to GND.';
      return CircuitSimulationResult(
        hasClosedLoop: false,
        isShortCircuit: false,
        reversePolarityBlocked: sawBlockedDiode,
        capacitorBlockingDc: sawCapacitorInPath,
        ledLit: false,
        ledOverloaded: false,
        supplyVoltage: supplyV,
        equivalentResistanceOhm: double.infinity,
        currentMa: 0,
        ledForwardDropV: 0,
        nodeVoltages: {'VCC': supplyV, 'N1': 0, 'N2': 0, 'GND': 0},
        diagnosticMessage: msg,
      );
    }

    // Compute per-branch conductance G = 1 / R_branch and KCL branch currents.
    double totalConductance = 0.0;
    double totalCurrentA = 0.0;
    double minBranchOhm = double.infinity;
    double maxLedDrop = 0.0;
    bool hasLedInClosedPath = false;

    for (final branch in paths) {
      double branchOhm = 0.0;
      double branchVf = 0.0;
      for (final edge in branch) {
        switch (edge.kind) {
          case CircuitComponentKind.resistor:
            branchOhm += math.max(0.0, edge.value);
            break;
          case CircuitComponentKind.led:
            hasLedInClosedPath = true;
            branchVf += 2.0;
            branchOhm += 12.0; // small dynamic LED resistance
            break;
          case CircuitComponentKind.diode:
            branchVf += 0.7;
            branchOhm += 5.0;
            break;
          case CircuitComponentKind.transistorNpn:
            branchVf += 0.2; // Vce(sat)
            branchOhm += 2.0;
            break;
          case CircuitComponentKind.wire:
          case CircuitComponentKind.switchSpst:
            branchOhm += 0.05;
            break;
          case CircuitComponentKind.battery:
          case CircuitComponentKind.capacitor:
            break;
        }
      }
      if (branchVf > maxLedDrop) maxLedDrop = branchVf;
      if (branchOhm < minBranchOhm) minBranchOhm = branchOhm;
      final effR = math.max(0.1, branchOhm);
      totalConductance += 1.0 / effR;
      if (supplyV > branchVf) {
        totalCurrentA += (supplyV - branchVf) / effR;
      }
    }

    final isShort = minBranchOhm < 1.0 && !hasLedInClosedPath;
    if (isShort) {
      return CircuitSimulationResult(
        hasClosedLoop: true,
        isShortCircuit: true,
        reversePolarityBlocked: false,
        capacitorBlockingDc: false,
        ledLit: false,
        ledOverloaded: false,
        supplyVoltage: supplyV,
        equivalentResistanceOhm: minBranchOhm,
        currentMa: (supplyV / math.max(0.05, minBranchOhm)) * 1000.0,
        ledForwardDropV: 0,
        nodeVoltages: {'VCC': supplyV, 'N1': supplyV * 0.5, 'GND': 0},
        diagnosticMessage:
            'FAULT: Short circuit across VCC->GND! Insert a series resistor.',
      );
    }

    final totalR =
        totalConductance > 0 ? (1.0 / totalConductance) : double.infinity;
    final currentMa = totalCurrentA * 1000.0;
    final ledOverload = hasLedInClosedPath && currentMa > 30.0;
    final ledLit = hasLedInClosedPath && currentMa >= 1.0 && !ledOverload;

    // Estimate intermediate node potentials by path traversal
    final nodeVoltages = <String, double>{'VCC': supplyV, 'GND': 0.0};
    final mainPath = paths.first;
    final pathTotalR = mainPath.fold<double>(
      0.0,
      (s, e) => s + (e.kind == CircuitComponentKind.resistor ? e.value : 10.0),
    );
    double accR = 0.0;
    String curNode = 'VCC';
    for (final edge in mainPath) {
      final r = edge.kind == CircuitComponentKind.resistor ? edge.value : 10.0;
      accR += r;
      final nextNode = edge.fromNode == curNode ? edge.toNode : edge.fromNode;
      if (nextNode != 'VCC' && nextNode != 'GND') {
        final frac = pathTotalR > 0 ? (1.0 - (accR / pathTotalR)) : 0.5;
        nodeVoltages[nextNode] = (supplyV * frac).clamp(0.0, supplyV);
      }
      curNode = nextNode;
    }

    final statusMsg = ledOverload
        ? 'OVERLOAD: LED current ${currentMa.toStringAsFixed(1)} mA exceeds 30 mA max! Increase resistance.'
        : ledLit
            ? 'LED conducting cleanly at ${currentMa.toStringAsFixed(1)} mA (R_eq = ${totalR.toStringAsFixed(1)} Ω).'
            : 'Circuit closed: I = ${currentMa.toStringAsFixed(1)} mA, R_eq = ${totalR.toStringAsFixed(1)} Ω.';

    return CircuitSimulationResult(
      hasClosedLoop: true,
      isShortCircuit: false,
      reversePolarityBlocked: false,
      capacitorBlockingDc: false,
      ledLit: ledLit,
      ledOverloaded: ledOverload,
      supplyVoltage: supplyV,
      equivalentResistanceOhm: totalR,
      currentMa: currentMa,
      ledForwardDropV: maxLedDrop,
      nodeVoltages: nodeVoltages,
      diagnosticMessage: statusMsg,
    );
  }

  List<List<CircuitComponentNode>> _findAllPaths(
    String start,
    String target,
    List<CircuitComponentNode> edges,
  ) {
    final results = <List<CircuitComponentNode>>[];
    final queue = Queue<({String node, List<CircuitComponentNode> path, Set<String> visitedNodes})>();
    queue.add((node: start, path: const [], visitedNodes: {start}));

    while (queue.isNotEmpty) {
      final cur = queue.removeFirst();
      if (cur.node == target && cur.path.isNotEmpty) {
        results.add(cur.path);
        continue;
      }
      for (final edge in edges) {
        String? next;
        if (edge.fromNode == cur.node) next = edge.toNode;
        if (edge.toNode == cur.node) next = edge.fromNode;
        if (next == null || cur.visitedNodes.contains(next)) continue;
        queue.add((
          node: next,
          path: [...cur.path, edge],
          visitedNodes: {...cur.visitedNodes, next},
        ));
      }
    }
    return results;
  }
}
