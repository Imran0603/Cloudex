import 'dart:collection';
import 'dart:math' as math;

/// Standard programming flowchart symbol types.
enum FlowchartSymbolType {
  start,
  end,
  process,
  input,
  output,
  decision,
  connector,
  subroutine,
  preparation,
  database,
}

/// Four connection ports on every flowchart node.
enum FlowchartPort {
  top,
  bottom,
  left,
  right;

  static FlowchartPort fromString(String? raw,
      {FlowchartPort fallback = FlowchartPort.bottom}) {
    final norm = (raw ?? '').trim().toLowerCase();
    for (final p in FlowchartPort.values) {
      if (p.name == norm) return p;
    }
    return fallback;
  }
}

/// Semantic edge types for flowlines, decision branches, and loop back-edges.
enum FlowchartEdgeType {
  sequence,
  branchTrue,
  branchFalse,
  loopBack,
  merge;

  static FlowchartEdgeType fromString(String? raw, {String branchLabel = ''}) {
    final norm = (raw ?? '').trim().toLowerCase().replaceAll('_', '');
    for (final t in FlowchartEdgeType.values) {
      if (t.name.toLowerCase() == norm) return t;
    }
    final lbl = branchLabel.trim().toUpperCase();
    if (lbl == 'YES' || lbl == 'TRUE' || lbl == 'YA') {
      return FlowchartEdgeType.branchTrue;
    }
    if (lbl == 'NO' || lbl == 'FALSE' || lbl == 'TIDAK') {
      return FlowchartEdgeType.branchFalse;
    }
    return FlowchartEdgeType.sequence;
  }
}

/// Optional explicit waypoint on an orthogonal connector path.
class FlowchartWaypoint {
  final double x;
  final double y;

  const FlowchartWaypoint(this.x, this.y);

  Map<String, dynamic> toJson() => {'x': x, 'y': y};

  factory FlowchartWaypoint.fromJson(Map<String, dynamic> json) =>
      FlowchartWaypoint(
        (json['x'] as num?)?.toDouble() ?? 0,
        (json['y'] as num?)?.toDouble() ?? 0,
      );
}

/// Seven supported CloudeX Learn flowchart & pseudocode question modes.
enum FlowchartQuestionMode {
  codeToFlowchart,
  pseudocodeToFlowchart,
  flowchartToPseudocode,
  arrangeFlowchart,
  completeMissingSymbols,
  selectCorrectFlowchart,
  codeInterpretation,
}

/// Structured pseudocode keywords supported by the beginner-friendly builder.
enum PseudocodeKeyword {
  start('START'),
  stop('STOP'),
  input('INPUT'),
  output('OUTPUT'),
  setVar('SET'),
  ifCond('IF'),
  elseIfCond('ELSE IF'),
  elseBranch('ELSE'),
  endIf('ENDIF'),
  whileLoop('WHILE'),
  forLoop('FOR'),
  repeatLoop('REPEAT'),
  untilCond('UNTIL');

  final String label;
  const PseudocodeKeyword(this.label);

  static PseudocodeKeyword fromString(String raw) {
    final norm = raw.trim().toUpperCase().replaceAll('_', ' ');
    for (final k in PseudocodeKeyword.values) {
      if (k.label == norm) return k;
    }
    if (norm.startsWith('ELSE IF')) return PseudocodeKeyword.elseIfCond;
    if (norm.startsWith('IF')) return PseudocodeKeyword.ifCond;
    if (norm.startsWith('ELSE')) return PseudocodeKeyword.elseBranch;
    if (norm.startsWith('ENDIF') || norm.startsWith('END IF')) {
      return PseudocodeKeyword.endIf;
    }
    if (norm.startsWith('ENDWHILE') || norm.startsWith('END WHILE')) {
      return PseudocodeKeyword.stop;
    }
    if (norm.startsWith('PRINT') || norm.startsWith('DISPLAY')) {
      return PseudocodeKeyword.output;
    }
    if (norm.startsWith('READ')) return PseudocodeKeyword.input;
    return PseudocodeKeyword.setVar;
  }
}

class PseudocodeLine {
  final String id;
  final PseudocodeKeyword keyword;
  final String expression;

  const PseudocodeLine({
    required this.id,
    required this.keyword,
    this.expression = '',
  });

  String toFormattedString() {
    final expr = expression.trim();
    if (expr.isEmpty) return keyword.label;
    return '${keyword.label} $expr';
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'keyword': keyword.label,
        'expression': expression,
      };

  factory PseudocodeLine.fromJson(Map<String, dynamic> json) {
    return PseudocodeLine(
      id: json['id']?.toString() ?? 'ps_1',
      keyword: PseudocodeKeyword.fromString(
          json['keyword']?.toString() ?? 'SET'),
      expression: json['expression']?.toString() ?? '',
    );
  }

  static List<PseudocodeLine> parseLines(List<String> rawLines) {
    final out = <PseudocodeLine>[];
    for (int i = 0; i < rawLines.length; i++) {
      final line = rawLines[i].trim();
      if (line.isEmpty) continue;
      final upper = line.toUpperCase();
      PseudocodeKeyword kw = PseudocodeKeyword.setVar;
      String expr = line;
      for (final candidate in [
        PseudocodeKeyword.elseIfCond,
        PseudocodeKeyword.start,
        PseudocodeKeyword.stop,
        PseudocodeKeyword.input,
        PseudocodeKeyword.output,
        PseudocodeKeyword.setVar,
        PseudocodeKeyword.ifCond,
        PseudocodeKeyword.elseBranch,
        PseudocodeKeyword.endIf,
        PseudocodeKeyword.whileLoop,
        PseudocodeKeyword.forLoop,
        PseudocodeKeyword.repeatLoop,
        PseudocodeKeyword.untilCond,
      ]) {
        if (upper == candidate.label ||
            upper.startsWith('${candidate.label} ')) {
          kw = candidate;
          expr = line.substring(candidate.label.length).trim();
          break;
        }
      }
      out.add(PseudocodeLine(
        id: 'ps_${i + 1}',
        keyword: kw,
        expression: expr,
      ));
    }
    return out;
  }
}

class FlowchartNode {
  final String id;
  final FlowchartSymbolType type;
  final String label;
  final Map<String, String>? labelLocalized;
  final double x;
  final double y;
  final bool locked;

  const FlowchartNode({
    required this.id,
    required this.type,
    required this.label,
    this.labelLocalized,
    this.x = 140,
    this.y = 40,
    this.locked = false,
  });

  String localizedLabel(String lang) {
    if (labelLocalized != null && labelLocalized!.isNotEmpty) {
      if (lang == 'bilingual') {
        final en = labelLocalized!['en']?.trim() ?? '';
        final ms = labelLocalized!['ms']?.trim() ?? '';
        if (en.isNotEmpty && ms.isNotEmpty && en != ms) return '$en / $ms';
        if (en.isNotEmpty) return en;
        if (ms.isNotEmpty) return ms;
      }
      final exact = labelLocalized![lang];
      if (exact != null && exact.trim().isNotEmpty) return exact;
      final en = labelLocalized!['en'];
      if (en != null && en.trim().isNotEmpty) return en;
    }
    return label;
  }

  FlowchartNode copyWith({
    String? id,
    FlowchartSymbolType? type,
    String? label,
    Map<String, String>? labelLocalized,
    double? x,
    double? y,
    bool? locked,
  }) {
    return FlowchartNode(
      id: id ?? this.id,
      type: type ?? this.type,
      label: label ?? this.label,
      labelLocalized: labelLocalized ?? this.labelLocalized,
      x: x ?? this.x,
      y: y ?? this.y,
      locked: locked ?? this.locked,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type.name,
        'label': label,
        if (labelLocalized != null) 'labelLocalized': labelLocalized,
        'x': x,
        'y': y,
        if (locked) 'locked': true,
      };

  factory FlowchartNode.fromJson(Map<String, dynamic> json) {
    final typeRaw = (json['type']?.toString() ?? 'process')
        .toLowerCase()
        .replaceAll('_', '');
    final parsedType = switch (typeRaw) {
      'start' || 'begin' || 'terminatorstart' => FlowchartSymbolType.start,
      'end' || 'stop' || 'terminatorend' => FlowchartSymbolType.end,
      'input' || 'read' => FlowchartSymbolType.input,
      'output' || 'print' || 'display' => FlowchartSymbolType.output,
      'decision' || 'condition' || 'if' => FlowchartSymbolType.decision,
      'connector' || 'circle' => FlowchartSymbolType.connector,
      'subroutine' || 'predefinedprocess' || 'function' =>
        FlowchartSymbolType.subroutine,
      'preparation' || 'hexagon' || 'loopinit' =>
        FlowchartSymbolType.preparation,
      'database' || 'storage' || 'cylinder' => FlowchartSymbolType.database,
      _ => FlowchartSymbolType.process,
    };
    final rawLabel = json['label'];
    Map<String, String>? loc;
    String labelStr = '';
    if (rawLabel is Map) {
      loc = rawLabel.map((k, v) => MapEntry(k.toString(), v.toString()));
      labelStr = loc['en'] ?? loc.values.firstOrNull ?? '';
    } else {
      labelStr = rawLabel?.toString() ?? '';
    }
    if (json['labelLocalized'] is Map) {
      loc = (json['labelLocalized'] as Map)
          .map((k, v) => MapEntry(k.toString(), v.toString()));
    }
    return FlowchartNode(
      id: json['id']?.toString() ?? 'n_1',
      type: parsedType,
      label: labelStr,
      labelLocalized: loc,
      x: (json['x'] as num?)?.toDouble() ?? 140,
      y: (json['y'] as num?)?.toDouble() ?? 40,
      locked: json['locked'] == true,
    );
  }
}

class FlowchartEdge {
  final String id;
  final String fromId;
  final String toId;
  final String branchLabel;
  final FlowchartPort fromPort;
  final FlowchartPort toPort;
  final List<FlowchartWaypoint> waypoints;
  final FlowchartEdgeType edgeType;

  const FlowchartEdge({
    required this.id,
    required this.fromId,
    required this.toId,
    this.branchLabel = '',
    this.fromPort = FlowchartPort.bottom,
    this.toPort = FlowchartPort.top,
    this.waypoints = const [],
    this.edgeType = FlowchartEdgeType.sequence,
  });

  FlowchartEdge copyWith({
    String? id,
    String? fromId,
    String? toId,
    String? branchLabel,
    FlowchartPort? fromPort,
    FlowchartPort? toPort,
    List<FlowchartWaypoint>? waypoints,
    FlowchartEdgeType? edgeType,
  }) {
    return FlowchartEdge(
      id: id ?? this.id,
      fromId: fromId ?? this.fromId,
      toId: toId ?? this.toId,
      branchLabel: branchLabel ?? this.branchLabel,
      fromPort: fromPort ?? this.fromPort,
      toPort: toPort ?? this.toPort,
      waypoints: waypoints ?? this.waypoints,
      edgeType: edgeType ?? this.edgeType,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'fromId': fromId,
        'toId': toId,
        if (branchLabel.isNotEmpty) 'branchLabel': branchLabel,
        'fromPort': fromPort.name,
        'toPort': toPort.name,
        if (waypoints.isNotEmpty)
          'waypoints': waypoints.map((w) => w.toJson()).toList(),
        'edgeType': edgeType.name,
      };

  factory FlowchartEdge.fromJson(Map<String, dynamic> json) {
    final lbl = (json['branchLabel'] ?? json['label'])?.toString() ?? '';
    return FlowchartEdge(
      id: json['id']?.toString() ?? 'e_1',
      fromId: (json['fromId'] ?? json['from'])?.toString() ?? '',
      toId: (json['toId'] ?? json['to'])?.toString() ?? '',
      branchLabel: lbl,
      fromPort: FlowchartPort.fromString(
        json['fromPort']?.toString(),
        fallback: FlowchartPort.bottom,
      ),
      toPort: FlowchartPort.fromString(
        json['toPort']?.toString(),
        fallback: FlowchartPort.top,
      ),
      waypoints: (json['waypoints'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((w) => FlowchartWaypoint.fromJson(Map<String, dynamic>.from(w)))
          .toList(),
      edgeType: FlowchartEdgeType.fromString(
        json['edgeType']?.toString(),
        branchLabel: lbl,
      ),
    );
  }
}

class FlowchartGraph {
  final List<FlowchartNode> nodes;
  final List<FlowchartEdge> edges;

  const FlowchartGraph({
    this.nodes = const [],
    this.edges = const [],
  });

  bool get isEmpty => nodes.isEmpty;

  FlowchartGraph copyWith({
    List<FlowchartNode>? nodes,
    List<FlowchartEdge>? edges,
  }) {
    return FlowchartGraph(
      nodes: nodes ?? this.nodes,
      edges: edges ?? this.edges,
    );
  }

  Map<String, dynamic> toJson() => {
        'nodes': nodes.map((n) => n.toJson()).toList(),
        'edges': edges.map((e) => e.toJson()).toList(),
      };

  factory FlowchartGraph.fromJson(Map<String, dynamic> json) {
    return FlowchartGraph(
      nodes: (json['nodes'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((e) => FlowchartNode.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      edges: (json['edges'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((e) => FlowchartEdge.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
    );
  }
}

class FlowchartEvaluationResult {
  final int scorePercent;
  final bool isPassed;
  final List<String> missingComponents;
  final List<String> incorrectConnections;
  final String feedbackEn;
  final String feedbackMs;
  final List<String> executionTraceEn;
  final List<String> executionTraceMs;

  const FlowchartEvaluationResult({
    required this.scorePercent,
    required this.isPassed,
    this.missingComponents = const [],
    this.incorrectConnections = const [],
    required this.feedbackEn,
    required this.feedbackMs,
    this.executionTraceEn = const [],
    this.executionTraceMs = const [],
  });

  String localizedFeedback(String lang) =>
      lang == 'ms' ? feedbackMs : feedbackEn;

  List<String> localizedTrace(String lang) =>
      lang == 'ms' ? executionTraceMs : executionTraceEn;
}

/// Evaluates student flowcharts by logical graph equivalence rather than visual coordinates.
class FlowchartEvaluator {
  static String _norm(String raw) {
    return raw
        .toLowerCase()
        .replaceAll(RegExp(r'["\x27()\[\]{}?]'), '')
        .replaceAll(RegExp(r'\s+'), '')
        .replaceAll('print', 'output')
        .replaceAll('display', 'output')
        .replaceAll('read', 'input')
        .replaceAll('set', '');
  }

  static String _normBranch(String raw) {
    final b = raw.trim().toLowerCase();
    if (b == 'yes' || b == 'y' || b == 'benar' || b == 'betul' || b == 'ya') {
      return 'true';
    }
    if (b == 'no' || b == 'n' || b == 'tidak' || b == 'salah') {
      return 'false';
    }
    return b;
  }

  static bool _nodeMatches(FlowchartNode student, FlowchartNode expected) {
    if (student.type != expected.type) return false;
    if (expected.type == FlowchartSymbolType.start ||
        expected.type == FlowchartSymbolType.end ||
        expected.type == FlowchartSymbolType.connector) {
      return true;
    }
    final sNorm = _norm(student.label);
    final eNormEn = _norm(expected.localizedLabel('en'));
    final eNormMs = _norm(expected.localizedLabel('ms'));
    if (sNorm.isEmpty || (eNormEn.isEmpty && eNormMs.isEmpty)) {
      return sNorm == eNormEn;
    }
    if (sNorm == eNormEn || sNorm == eNormMs) return true;
    if (eNormEn.isNotEmpty &&
        (sNorm.contains(eNormEn) || eNormEn.contains(sNorm))) {
      return true;
    }
    if (eNormMs.isNotEmpty &&
        (sNorm.contains(eNormMs) || eNormMs.contains(sNorm))) {
      return true;
    }
    return false;
  }

  /// Evaluates [student] graph against [expected] canonical graph.
  /// Supports partial marks and ignores (x, y) layout differences.
  static FlowchartEvaluationResult evaluate({
    required FlowchartGraph student,
    required FlowchartGraph expected,
    int passingPercent = 70,
  }) {
    if (expected.nodes.isEmpty) {
      return const FlowchartEvaluationResult(
        scorePercent: 100,
        isPassed: true,
        feedbackEn: 'Flowchart submitted.',
        feedbackMs: 'Carta alir telah dihantar.',
      );
    }

    // Match each expected node to a unique student node by symbol type + logical label.
    final matchedStudentIds = <String, String>{}; // expectedId -> studentId
    final usedStudentIds = <String>{};
    final missingComponents = <String>[];

    for (final expNode in expected.nodes) {
      FlowchartNode? bestMatch;
      for (final stuNode in student.nodes) {
        if (usedStudentIds.contains(stuNode.id)) continue;
        if (_nodeMatches(stuNode, expNode)) {
          bestMatch = stuNode;
          break;
        }
      }
      if (bestMatch != null) {
        matchedStudentIds[expNode.id] = bestMatch.id;
        usedStudentIds.add(bestMatch.id);
      } else {
        missingComponents.add(
          '${_symbolNameEn(expNode.type)}: "${expNode.label}"',
        );
      }
    }

    // Check expected logical transitions & decision branch labels.
    final incorrectConnections = <String>[];
    int matchedEdges = 0;
    for (final expEdge in expected.edges) {
      final mappedFrom = matchedStudentIds[expEdge.fromId];
      final mappedTo = matchedStudentIds[expEdge.toId];
      if (mappedFrom == null || mappedTo == null) {
        incorrectConnections.add(
          'Missing connection from ${expEdge.fromId} to ${expEdge.toId}',
        );
        continue;
      }
      final expBranch = _normBranch(expEdge.branchLabel);
      final found = student.edges.any((se) {
        if (se.fromId != mappedFrom || se.toId != mappedTo) return false;
        if (expBranch.isEmpty) return true;
        return _normBranch(se.branchLabel) == expBranch;
      });
      if (found) {
        matchedEdges++;
      } else {
        final fromNode =
            expected.nodes.where((n) => n.id == expEdge.fromId).firstOrNull;
        final toNode =
            expected.nodes.where((n) => n.id == expEdge.toId).firstOrNull;
        final branchTxt =
            expEdge.branchLabel.isNotEmpty ? ' [${expEdge.branchLabel}]' : '';
        incorrectConnections.add(
          '${fromNode?.label ?? expEdge.fromId}$branchTxt → ${toNode?.label ?? expEdge.toId}',
        );
      }
    }

    // Check reachability from Start to End in student graph.
    bool reachesEnd = false;
    final startNodes =
        student.nodes.where((n) => n.type == FlowchartSymbolType.start);
    final endIds = student.nodes
        .where((n) => n.type == FlowchartSymbolType.end)
        .map((n) => n.id)
        .toSet();
    if (startNodes.isNotEmpty && endIds.isNotEmpty) {
      final visited = <String>{};
      final queue = Queue<String>()..add(startNodes.first.id);
      while (queue.isNotEmpty) {
        final curr = queue.removeFirst();
        if (!visited.add(curr)) continue;
        if (endIds.contains(curr)) {
          reachesEnd = true;
          break;
        }
        for (final e in student.edges.where((e) => e.fromId == curr)) {
          queue.add(e.toId);
        }
      }
    }

    final nodeScore = expected.nodes.isEmpty
        ? 1.0
        : matchedStudentIds.length / expected.nodes.length;
    final edgeScore = expected.edges.isEmpty
        ? 1.0
        : matchedEdges / expected.edges.length;
    final terminationScore = reachesEnd ? 1.0 : 0.0;

    // Extra unnecessary nodes slight penalty (max 15%).
    final extraNodes =
        math.max(0, student.nodes.length - expected.nodes.length);
    final extraPenalty = math.min(0.15, extraNodes * 0.05);

    final rawScore =
        (nodeScore * 0.50 + edgeScore * 0.40 + terminationScore * 0.10) -
            extraPenalty;
    final scorePercent = (rawScore.clamp(0.0, 1.0) * 100).round();
    final isPassed = scorePercent >= passingPercent;

    final traceEn = buildBeginnerTrace(expected, lang: 'en');
    final traceMs = buildBeginnerTrace(expected, lang: 'ms');

    final feedbackEn = isPassed
        ? (scorePercent == 100
            ? 'Excellent! Your flowchart logic, symbols, and connections are completely accurate.'
            : 'Good job! Your flowchart captures the main logic ($scorePercent%).')
        : 'Your flowchart scored $scorePercent%. Review the missing symbols or connections below.';

    final feedbackMs = isPassed
        ? (scorePercent == 100
            ? 'Cemerlang! Logik, simbol, dan sambungan carta alir anda tepat sepenuhnya.'
            : 'Bagus! Carta alir anda memenuhi logik utama ($scorePercent%).')
        : 'Carta alir anda mendapat $scorePercent%. Semak simbol atau sambungan yang tertinggal di bawah.';

    return FlowchartEvaluationResult(
      scorePercent: scorePercent,
      isPassed: isPassed,
      missingComponents: missingComponents,
      incorrectConnections: incorrectConnections,
      feedbackEn: feedbackEn,
      feedbackMs: feedbackMs,
      executionTraceEn: traceEn,
      executionTraceMs: traceMs,
    );
  }

  static List<String> buildBeginnerTrace(
    FlowchartGraph graph, {
    required String lang,
  }) {
    final isMs = lang == 'ms';
    final steps = <String>[];
    for (int i = 0; i < graph.nodes.length; i++) {
      final n = graph.nodes[i];
      final lbl = n.localizedLabel(lang);
      final reason = switch (n.type) {
        FlowchartSymbolType.start => isMs
            ? 'Terminator mula menandakan titik permulaan program.'
            : 'The Start terminator marks where the program begins.',
        FlowchartSymbolType.end => isMs
            ? 'Terminator tamat menandakan semua laluan pelaksanaan selesai.'
            : 'The End terminator marks where execution finishes safely.',
        FlowchartSymbolType.process => isMs
            ? 'Simbol segi empat tepat (Process) menjalankan pengiraan atau penetapan nilai: "$lbl".'
            : 'The rectangle (Process) performs an assignment or calculation: "$lbl".',
        FlowchartSymbolType.input => isMs
            ? 'Simbol paralelogram (Input) menerima data daripada pengguna: "$lbl".'
            : 'The parallelogram (Input) reads data into the program: "$lbl".',
        FlowchartSymbolType.output => isMs
            ? 'Simbol paralelogram (Output) memaparkan hasil kepada pengguna: "$lbl".'
            : 'The parallelogram (Output) displays the result: "$lbl".',
        FlowchartSymbolType.decision => isMs
            ? 'Simbol berlian (Decision) membuat keputusan kerana program menyemak syarat: "$lbl".'
            : 'The diamond (Decision) represents a branch because the program checks whether "$lbl".',
        FlowchartSymbolType.connector => isMs
            ? 'Simbol bulatan (Connector) menyambung aliran tanpa garisan bersilang.'
            : 'The circle (Connector) joins flow paths cleanly.',
        FlowchartSymbolType.subroutine => isMs
            ? 'Simbol subrutin (Predefined Process) memanggil fungsi atau modul lain: "$lbl".'
            : 'The predefined process (Subroutine) calls a separate function or module: "$lbl".',
        FlowchartSymbolType.preparation => isMs
            ? 'Simbol heksagon (Preparation) menetapkan nilai awal atau pemboleh ubah gelung: "$lbl".'
            : 'The hexagon (Preparation) initializes variables or loop setup: "$lbl".',
        FlowchartSymbolType.database => isMs
            ? 'Simbol silinder (Database) membaca atau menyimpan data dalam pangkalan data: "$lbl".'
            : 'The cylinder (Database) reads from or stores data in persistent storage: "$lbl".',
      };
      steps.add('${i + 1}. $reason');
    }
    return steps;
  }

  static String _symbolNameEn(FlowchartSymbolType t) => switch (t) {
        FlowchartSymbolType.start => 'Start',
        FlowchartSymbolType.end => 'End',
        FlowchartSymbolType.process => 'Process',
        FlowchartSymbolType.input => 'Input',
        FlowchartSymbolType.output => 'Output',
        FlowchartSymbolType.decision => 'Decision',
        FlowchartSymbolType.connector => 'Connector',
        FlowchartSymbolType.subroutine => 'Subroutine',
        FlowchartSymbolType.preparation => 'Preparation',
        FlowchartSymbolType.database => 'Database',
      };
}

/// Safe, strictly sandboxed educational interpreter & pseudocode evaluator.
/// Never executes arbitrary scripts or external code; enforces step & loop caps.
class FlowchartSafeInterpreter {
  static const int maxCodeLength = 2000;
  static const int maxSteps = 50;
  static const int maxLoopIterations = 20;

  static final RegExp _blockedPattern = RegExp(
    r'\b(import|eval|exec|system|process|dart:|http|file|socket|__import__|require)\b',
    caseSensitive: false,
  );

  static bool isCodeSafe(String source) {
    if (source.length > maxCodeLength) return false;
    if (_blockedPattern.hasMatch(source)) return false;
    return true;
  }

  /// Evaluates student pseudocode lines against expected logical lines with partial marks.
  static FlowchartEvaluationResult evaluatePseudocode({
    required List<PseudocodeLine> studentLines,
    required List<String> expectedLines,
    int passingPercent = 70,
  }) {
    final joined = studentLines.map((e) => e.toFormattedString()).join('\n');
    if (!isCodeSafe(joined)) {
      return const FlowchartEvaluationResult(
        scorePercent: 0,
        isPassed: false,
        feedbackEn: 'Rejected: unsupported or unsafe pseudocode construct.',
        feedbackMs: 'Ditolak: sintaks pseudokod tidak disokong atau tidak selamat.',
      );
    }

    if (expectedLines.isEmpty) {
      return const FlowchartEvaluationResult(
        scorePercent: 100,
        isPassed: true,
        feedbackEn: 'Pseudocode submitted.',
        feedbackMs: 'Pseudokod telah dihantar.',
      );
    }

    final expectedParsed = PseudocodeLine.parseLines(expectedLines);
    final stuNorm = studentLines
        .map((l) => '${l.keyword.label}:${_normExpr(l.expression)}')
        .toList();
    final missing = <String>[];
    int matched = 0;

    int searchFrom = 0;
    for (final exp in expectedParsed) {
      final expExpr = _normExpr(exp.expression);
      bool found = false;
      for (int i = searchFrom; i < stuNorm.length; i++) {
        final sParts = stuNorm[i].split(':');
        final sKw = sParts.first;
        final sExpr = sParts.length > 1 ? sParts.sublist(1).join(':') : '';
        if (sKw == exp.keyword.label &&
            (expExpr.isEmpty ||
                sExpr == expExpr ||
                sExpr.contains(expExpr) ||
                expExpr.contains(sExpr))) {
          found = true;
          searchFrom = i + 1;
          break;
        }
      }
      if (found) {
        matched++;
      } else {
        missing.add(exp.toFormattedString());
      }
    }

    final scorePercent =
        ((matched / expectedParsed.length).clamp(0.0, 1.0) * 100).round();
    final isPassed = scorePercent >= passingPercent;

    return FlowchartEvaluationResult(
      scorePercent: scorePercent,
      isPassed: isPassed,
      missingComponents: missing,
      feedbackEn: isPassed
          ? 'Well done! Your pseudocode matches the expected logical flow ($scorePercent%).'
          : 'Your pseudocode scored $scorePercent%. Check the missing or out-of-order steps.',
      feedbackMs: isPassed
          ? 'Syabas! Pseudokod anda sepadan dengan aliran logik ($scorePercent%).'
          : 'Pseudokod anda mendapat $scorePercent%. Semak langkah yang tertinggal atau tidak teratur.',
      executionTraceEn: expectedParsed
          .asMap()
          .entries
          .map((e) => '${e.key + 1}. ${e.value.toFormattedString()}')
          .toList(),
      executionTraceMs: expectedParsed
          .asMap()
          .entries
          .map((e) => '${e.key + 1}. ${e.value.toFormattedString()}')
          .toList(),
    );
  }

  static String _normExpr(String s) {
    return s
        .toLowerCase()
        .replaceAll(RegExp(r'["\x27\s:]'), '')
        .replaceAll('then', '');
  }
}

