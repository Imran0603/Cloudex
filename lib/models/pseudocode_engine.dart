import 'flowchart_model.dart';

enum PseudocodeIRKind {
  start,
  end,
  input,
  output,
  assign,
  ifBlock,
  whileBlock,
  forBlock,
  repeatBlock,
  callStmt,
  returnStmt,
}

class PseudocodeElseIfBranch {
  final int lineNumber;
  final String condition;
  final List<PseudocodeIRNode> body;

  const PseudocodeElseIfBranch({
    required this.lineNumber,
    required this.condition,
    this.body = const [],
  });
}

class PseudocodeIRNode {
  final PseudocodeIRKind kind;
  final int lineNumber;
  final String rawLine;
  final String target;
  final String expression;
  final List<PseudocodeIRNode> body;
  final List<PseudocodeElseIfBranch> elseIfBranches;
  final List<PseudocodeIRNode> elseBody;

  const PseudocodeIRNode({
    required this.kind,
    required this.lineNumber,
    required this.rawLine,
    this.target = '',
    this.expression = '',
    this.body = const [],
    this.elseIfBranches = const [],
    this.elseBody = const [],
  });
}

class PseudocodeDiagnostic {
  final int lineNumber;
  final String titleEn;
  final String titleMs;
  final String explanationEn;
  final String explanationMs;
  final String correctionEn;
  final String correctionMs;
  final bool isError;

  const PseudocodeDiagnostic({
    required this.lineNumber,
    required this.titleEn,
    required this.titleMs,
    required this.explanationEn,
    required this.explanationMs,
    required this.correctionEn,
    required this.correctionMs,
    this.isError = true,
  });

  String format(String lang) {
    final isMs = lang == 'ms';
    final title = isMs ? titleMs : titleEn;
    final exp = isMs ? explanationMs : explanationEn;
    final corr = isMs ? correctionMs : correctionEn;
    final lineLbl = isMs ? 'Ralat pada baris' : 'Error on line';
    final expLbl = isMs ? 'Penjelasan' : 'Explanation';
    final corrLbl = isMs ? 'Cadangan pembetulan' : 'Suggested correction';
    return '$lineLbl $lineNumber: $title\n$expLbl: $exp\n$corrLbl: $corr';
  }
}

class PseudocodeParseResult {
  final List<PseudocodeIRNode> ir;
  final List<PseudocodeDiagnostic> diagnostics;
  final bool hasStart;
  final bool hasEnd;
  final Set<String> variables;

  const PseudocodeParseResult({
    required this.ir,
    required this.diagnostics,
    required this.hasStart,
    required this.hasEnd,
    required this.variables,
  });

  List<PseudocodeDiagnostic> get errors =>
      diagnostics.where((d) => d.isError).toList();

  bool get isValidSyntax => errors.isEmpty && hasStart && hasEnd;
}

class PseudocodeEvaluationResult {
  final bool isCorrect;
  final bool requiresReview;
  final bool syntaxPassed;
  final bool logicPassed;
  final double scoreRatio;
  final List<String> missingStatements;
  final List<String> incorrectStatements;
  final List<PseudocodeDiagnostic> diagnostics;
  final String feedbackEn;
  final String feedbackMs;

  const PseudocodeEvaluationResult({
    required this.isCorrect,
    this.requiresReview = false,
    required this.syntaxPassed,
    required this.logicPassed,
    required this.scoreRatio,
    this.missingStatements = const [],
    this.incorrectStatements = const [],
    this.diagnostics = const [],
    required this.feedbackEn,
    required this.feedbackMs,
  });

  String feedback(String lang) {
    if (lang == 'bilingual') {
      return '$feedbackEn\n\n$feedbackMs';
    }
    return lang == 'ms' ? feedbackMs : feedbackEn;
  }
}

class _OpenBlock {
  final String kind; // 'IF', 'ELSEIF', 'ELSE', 'WHILE', 'FOR', 'REPEAT'
  final int lineNumber;
  final String rawLine;
  final String headerExpr;
  final List<PseudocodeIRNode> currentBody = [];
  final List<PseudocodeElseIfBranch> elseIfBranches = [];
  List<PseudocodeIRNode>? thenBody;
  bool inElse = false;
  String? activeElseIfCond;
  int? activeElseIfLine;

  _OpenBlock({
    required this.kind,
    required this.lineNumber,
    required this.rawLine,
    this.headerExpr = '',
  });
}

/// Real structured pseudocode parser & validator producing an IR tree
/// and beginner-friendly diagnostics.
class PseudocodeParser {
  static final RegExp _dangerousPattern = RegExp(
    r'\b(import\s+dart:|Process\.run|eval\s*\(|exec\s*\(|__import__|os\.system)\b',
    caseSensitive: false,
  );

  static PseudocodeParseResult parse(String source) {
    final rawLines = source.split('\n');
    final rootNodes = <PseudocodeIRNode>[];
    final diagnostics = <PseudocodeDiagnostic>[];
    final stack = <_OpenBlock>[];
    final variables = <String>{};

    bool hasStart = false;
    bool hasEnd = false;

    void addNode(PseudocodeIRNode node) {
      if (stack.isEmpty) {
        rootNodes.add(node);
      } else {
        stack.last.currentBody.add(node);
      }
    }

    for (int i = 0; i < rawLines.length; i++) {
      final lineNum = i + 1;
      final trimmed = rawLines[i].trim();
      if (trimmed.isEmpty ||
          trimmed.startsWith('//') ||
          trimmed.startsWith('#')) {
        continue;
      }

      if (_dangerousPattern.hasMatch(trimmed)) {
        diagnostics.add(PseudocodeDiagnostic(
          lineNumber: lineNum,
          titleEn: 'Blocked unsafe expression.',
          titleMs: 'Ungkapan tidak selamat disekat.',
          explanationEn:
              'External system or code-execution commands are not allowed inside pseudocode.',
          explanationMs:
              'Arahan sistem luaran atau pelaksanaan kod tidak dibenarkan dalam pseudokod.',
          correctionEn: 'Use standard pseudocode keywords like INPUT, SET, OUTPUT.',
          correctionMs:
              'Gunakan kata kunci pseudokod standard seperti INPUT, SET, OUTPUT.',
        ));
        continue;
      }

      final upper = trimmed.toUpperCase();

      // START
      if (upper == 'START' || upper == 'BEGIN') {
        hasStart = true;
        addNode(PseudocodeIRNode(
          kind: PseudocodeIRKind.start,
          lineNumber: lineNum,
          rawLine: trimmed,
        ));
        continue;
      }

      // END / STOP
      if (upper == 'END' || upper == 'STOP') {
        hasEnd = true;
        addNode(PseudocodeIRNode(
          kind: PseudocodeIRKind.end,
          lineNumber: lineNum,
          rawLine: trimmed,
        ));
        continue;
      }

      // IF ... THEN
      if (upper == 'IF' || upper.startsWith('IF ')) {
        var cond = trimmed.substring(2).trim();
        if (cond.toUpperCase().endsWith(' THEN')) {
          cond = cond.substring(0, cond.length - 5).trim();
        } else if (cond.toUpperCase() == 'THEN') {
          cond = '';
        }
        if (cond.isEmpty) {
          diagnostics.add(PseudocodeDiagnostic(
            lineNumber: lineNum,
            titleEn: 'Missing condition in IF statement.',
            titleMs: 'Syarat tiada pada pernyataan IF.',
            explanationEn: 'An IF statement needs a condition to check, such as x > 0.',
            explanationMs: 'Pernyataan IF memerlukan syarat untuk disemak, seperti x > 0.',
            correctionEn: 'Write: IF condition THEN',
            correctionMs: 'Tulis: IF syarat THEN',
          ));
        }
        stack.add(_OpenBlock(
          kind: 'IF',
          lineNumber: lineNum,
          rawLine: trimmed,
          headerExpr: cond,
        ));
        continue;
      }

      // ELSE IF ... THEN
      if (upper.startsWith('ELSE IF') || upper.startsWith('ELSEIF')) {
        if (stack.isEmpty || stack.last.kind != 'IF') {
          diagnostics.add(PseudocodeDiagnostic(
            lineNumber: lineNum,
            titleEn: 'ELSE IF without matching IF.',
            titleMs: 'ELSE IF tanpa IF yang sepadan.',
            explanationEn: 'ELSE IF can only appear inside an open IF block.',
            explanationMs: 'ELSE IF hanya boleh digunakan di dalam blok IF yang dibuka.',
            correctionEn: 'Add an IF ... THEN statement before ELSE IF.',
            correctionMs: 'Tambah pernyataan IF ... THEN sebelum ELSE IF.',
          ));
          continue;
        }
        final top = stack.last;
        if (top.thenBody == null) {
          top.thenBody = List<PseudocodeIRNode>.from(top.currentBody);
        } else if (top.activeElseIfCond != null) {
          top.elseIfBranches.add(PseudocodeElseIfBranch(
            lineNumber: top.activeElseIfLine ?? lineNum,
            condition: top.activeElseIfCond!,
            body: List<PseudocodeIRNode>.from(top.currentBody),
          ));
        }
        top.currentBody.clear();
        final kwLen = upper.startsWith('ELSE IF') ? 7 : 6;
        var cond = trimmed.substring(kwLen).trim();
        if (cond.toUpperCase().endsWith(' THEN')) {
          cond = cond.substring(0, cond.length - 5).trim();
        }
        top.activeElseIfCond = cond;
        top.activeElseIfLine = lineNum;
        continue;
      }

      // ELSE
      if (upper == 'ELSE') {
        if (stack.isEmpty || stack.last.kind != 'IF') {
          diagnostics.add(PseudocodeDiagnostic(
            lineNumber: lineNum,
            titleEn: 'ELSE without matching IF.',
            titleMs: 'ELSE tanpa IF yang sepadan.',
            explanationEn: 'ELSE must belong to an open IF block.',
            explanationMs: 'ELSE mesti berada di dalam blok IF yang dibuka.',
            correctionEn: 'Start with IF ... THEN before using ELSE.',
            correctionMs: 'Mulakan dengan IF ... THEN sebelum menggunakan ELSE.',
          ));
          continue;
        }
        final top = stack.last;
        if (top.thenBody == null) {
          top.thenBody = List<PseudocodeIRNode>.from(top.currentBody);
        } else if (top.activeElseIfCond != null) {
          top.elseIfBranches.add(PseudocodeElseIfBranch(
            lineNumber: top.activeElseIfLine ?? lineNum,
            condition: top.activeElseIfCond!,
            body: List<PseudocodeIRNode>.from(top.currentBody),
          ));
          top.activeElseIfCond = null;
        }
        top.currentBody.clear();
        top.inElse = true;
        continue;
      }

      // ENDIF / END IF
      if (upper == 'ENDIF' || upper == 'END IF') {
        if (stack.isEmpty || stack.last.kind != 'IF') {
          diagnostics.add(PseudocodeDiagnostic(
            lineNumber: lineNum,
            titleEn: 'Unexpected ENDIF.',
            titleMs: 'ENDIF tidak dijangka.',
            explanationEn: 'There is no open IF block for this ENDIF to close.',
            explanationMs: 'Tiada blok IF yang dibuka untuk ditutup oleh ENDIF ini.',
            correctionEn: 'Remove the extra ENDIF or add a matching IF ... THEN.',
            correctionMs: 'Buang ENDIF tambahan atau tambah IF ... THEN yang sepadan.',
          ));
          continue;
        }
        final closed = stack.removeLast();
        var thenNodes = closed.thenBody;
        final elseIfs = List<PseudocodeElseIfBranch>.from(closed.elseIfBranches);
        var elseNodes = <PseudocodeIRNode>[];

        if (thenNodes == null) {
          thenNodes = List<PseudocodeIRNode>.from(closed.currentBody);
        } else if (closed.inElse) {
          elseNodes = List<PseudocodeIRNode>.from(closed.currentBody);
        } else if (closed.activeElseIfCond != null) {
          elseIfs.add(PseudocodeElseIfBranch(
            lineNumber: closed.activeElseIfLine ?? lineNum,
            condition: closed.activeElseIfCond!,
            body: List<PseudocodeIRNode>.from(closed.currentBody),
          ));
        }

        addNode(PseudocodeIRNode(
          kind: PseudocodeIRKind.ifBlock,
          lineNumber: closed.lineNumber,
          rawLine: closed.rawLine,
          expression: closed.headerExpr,
          body: thenNodes,
          elseIfBranches: elseIfs,
          elseBody: elseNodes,
        ));
        continue;
      }

      // WHILE ... DO
      if (upper == 'WHILE' || upper.startsWith('WHILE ')) {
        var cond = trimmed.substring(5).trim();
        if (cond.toUpperCase().endsWith(' DO')) {
          cond = cond.substring(0, cond.length - 3).trim();
        }
        if (cond.isEmpty) {
          diagnostics.add(PseudocodeDiagnostic(
            lineNumber: lineNum,
            titleEn: 'Missing condition in WHILE loop.',
            titleMs: 'Syarat tiada pada gelung WHILE.',
            explanationEn: 'A WHILE loop requires a condition to decide when to stop.',
            explanationMs: 'Gelung WHILE memerlukan syarat untuk berhenti.',
            correctionEn: 'Write: WHILE count <= 5 DO',
            correctionMs: 'Tulis: WHILE count <= 5 DO',
          ));
        }
        stack.add(_OpenBlock(
          kind: 'WHILE',
          lineNumber: lineNum,
          rawLine: trimmed,
          headerExpr: cond,
        ));
        continue;
      }

      // ENDWHILE / END WHILE
      if (upper == 'ENDWHILE' || upper == 'END WHILE') {
        if (stack.isEmpty || stack.last.kind != 'WHILE') {
          diagnostics.add(PseudocodeDiagnostic(
            lineNumber: lineNum,
            titleEn: 'Unexpected ENDWHILE.',
            titleMs: 'ENDWHILE tidak dijangka.',
            explanationEn: 'There is no open WHILE loop matching this ENDWHILE.',
            explanationMs: 'Tiada gelung WHILE yang sepadan dengan ENDWHILE ini.',
            correctionEn: 'Match every WHILE with one ENDWHILE.',
            correctionMs: 'Padankan setiap WHILE dengan satu ENDWHILE.',
          ));
          continue;
        }
        final closed = stack.removeLast();
        addNode(PseudocodeIRNode(
          kind: PseudocodeIRKind.whileBlock,
          lineNumber: closed.lineNumber,
          rawLine: closed.rawLine,
          expression: closed.headerExpr,
          body: List<PseudocodeIRNode>.from(closed.currentBody),
        ));
        continue;
      }

      // FOR ...
      if (upper == 'FOR' || upper.startsWith('FOR ')) {
        var expr = trimmed.substring(3).trim();
        if (expr.toUpperCase().endsWith(' DO')) {
          expr = expr.substring(0, expr.length - 3).trim();
        }
        stack.add(_OpenBlock(
          kind: 'FOR',
          lineNumber: lineNum,
          rawLine: trimmed,
          headerExpr: expr,
        ));
        continue;
      }

      // ENDFOR / END FOR / NEXT
      if (upper == 'ENDFOR' || upper == 'END FOR' || upper.startsWith('NEXT')) {
        if (stack.isEmpty || stack.last.kind != 'FOR') {
          diagnostics.add(PseudocodeDiagnostic(
            lineNumber: lineNum,
            titleEn: 'Unexpected ENDFOR.',
            titleMs: 'ENDFOR tidak dijangka.',
            explanationEn: 'There is no open FOR loop matching this ENDFOR.',
            explanationMs: 'Tiada gelung FOR yang sepadan dengan ENDFOR ini.',
            correctionEn: 'Match every FOR with one ENDFOR.',
            correctionMs: 'Padankan setiap FOR dengan satu ENDFOR.',
          ));
          continue;
        }
        final closed = stack.removeLast();
        addNode(PseudocodeIRNode(
          kind: PseudocodeIRKind.forBlock,
          lineNumber: closed.lineNumber,
          rawLine: closed.rawLine,
          expression: closed.headerExpr,
          body: List<PseudocodeIRNode>.from(closed.currentBody),
        ));
        continue;
      }

      // REPEAT
      if (upper == 'REPEAT') {
        stack.add(_OpenBlock(
          kind: 'REPEAT',
          lineNumber: lineNum,
          rawLine: trimmed,
        ));
        continue;
      }

      // UNTIL ...
      if (upper == 'UNTIL' || upper.startsWith('UNTIL ')) {
        if (stack.isEmpty || stack.last.kind != 'REPEAT') {
          diagnostics.add(PseudocodeDiagnostic(
            lineNumber: lineNum,
            titleEn: 'UNTIL without matching REPEAT.',
            titleMs: 'UNTIL tanpa REPEAT yang sepadan.',
            explanationEn: 'UNTIL closes a REPEAT loop.',
            explanationMs: 'UNTIL menutup gelung REPEAT.',
            correctionEn: 'Add REPEAT before the loop body.',
            correctionMs: 'Tambah REPEAT sebelum badan gelung.',
          ));
          continue;
        }
        final closed = stack.removeLast();
        final cond = trimmed.substring(5).trim();
        addNode(PseudocodeIRNode(
          kind: PseudocodeIRKind.repeatBlock,
          lineNumber: closed.lineNumber,
          rawLine: closed.rawLine,
          expression: cond,
          body: List<PseudocodeIRNode>.from(closed.currentBody),
        ));
        continue;
      }

      // INPUT / READ
      if (upper == 'INPUT' ||
          upper.startsWith('INPUT ') ||
          upper.startsWith('READ ')) {
        final kwLen = upper.startsWith('INPUT') ? 5 : 4;
        final target = trimmed.substring(kwLen).trim();
        if (target.isEmpty) {
          diagnostics.add(PseudocodeDiagnostic(
            lineNumber: lineNum,
            titleEn: 'Missing variable name after INPUT.',
            titleMs: 'Nama pemboleh ubah tiada selepas INPUT.',
            explanationEn: 'INPUT needs a variable to store the value entered by the user.',
            explanationMs: 'INPUT memerlukan pemboleh ubah untuk menyimpan nilai pengguna.',
            correctionEn: 'Example: INPUT number',
            correctionMs: 'Contoh: INPUT number',
          ));
        } else {
          variables.add(target.split(RegExp(r'[\s,]')).first);
        }
        addNode(PseudocodeIRNode(
          kind: PseudocodeIRKind.input,
          lineNumber: lineNum,
          rawLine: trimmed,
          target: target,
        ));
        continue;
      }

      // OUTPUT / PRINT / DISPLAY
      if (upper == 'OUTPUT' ||
          upper.startsWith('OUTPUT ') ||
          upper.startsWith('PRINT ') ||
          upper.startsWith('DISPLAY ')) {
        final kwLen = upper.startsWith('DISPLAY')
            ? 7
            : upper.startsWith('OUTPUT')
                ? 6
                : 5;
        final expr = trimmed.substring(kwLen).trim();
        if (expr.isEmpty) {
          diagnostics.add(PseudocodeDiagnostic(
            lineNumber: lineNum,
            titleEn: 'Missing value after OUTPUT.',
            titleMs: 'Nilai tiada selepas OUTPUT.',
            explanationEn: 'OUTPUT needs a message or variable to display.',
            explanationMs: 'OUTPUT memerlukan mesej atau pemboleh ubah untuk dipaparkan.',
            correctionEn: 'Example: OUTPUT "Hello", name',
            correctionMs: 'Contoh: OUTPUT "Hello", name',
          ));
        }
        addNode(PseudocodeIRNode(
          kind: PseudocodeIRKind.output,
          lineNumber: lineNum,
          rawLine: trimmed,
          expression: expr,
        ));
        continue;
      }

      // CALL / RETURN
      if (upper.startsWith('CALL ')) {
        addNode(PseudocodeIRNode(
          kind: PseudocodeIRKind.callStmt,
          lineNumber: lineNum,
          rawLine: trimmed,
          expression: trimmed.substring(5).trim(),
        ));
        continue;
      }
      if (upper == 'RETURN' || upper.startsWith('RETURN ')) {
        addNode(PseudocodeIRNode(
          kind: PseudocodeIRKind.returnStmt,
          lineNumber: lineNum,
          rawLine: trimmed,
          expression: trimmed.substring(6).trim(),
        ));
        continue;
      }

      // SET var = expr  OR  var = expr  OR  var <- expr
      final assignBody =
          upper.startsWith('SET ') ? trimmed.substring(4).trim() : trimmed;
      final eqMatch = RegExp(r'^([A-Za-z_][A-Za-z0-9_]*)\s*(?:=|<-|:=)\s*(.+)$')
          .firstMatch(assignBody);
      if (eqMatch != null) {
        final target = eqMatch.group(1)!;
        final expr = eqMatch.group(2)!.trim();
        variables.add(target);
        addNode(PseudocodeIRNode(
          kind: PseudocodeIRKind.assign,
          lineNumber: lineNum,
          rawLine: trimmed,
          target: target,
          expression: expr,
        ));
        continue;
      }

      // Fallback process/assignment statement
      addNode(PseudocodeIRNode(
        kind: PseudocodeIRKind.assign,
        lineNumber: lineNum,
        rawLine: trimmed,
        expression: assignBody,
      ));
    }

    // Check unclosed blocks on stack
    for (final open in stack.reversed) {
      final closer = switch (open.kind) {
        'IF' => 'ENDIF',
        'WHILE' => 'ENDWHILE',
        'FOR' => 'ENDFOR',
        'REPEAT' => 'UNTIL <condition>',
        _ => 'END',
      };
      diagnostics.add(PseudocodeDiagnostic(
        lineNumber: open.lineNumber,
        titleEn: 'Missing $closer.',
        titleMs: '$closer tidak ditemui.',
        explanationEn:
            'You started a ${open.kind} block on line ${open.lineNumber} but did not close it.',
        explanationMs:
            'Anda memulakan blok ${open.kind} pada baris ${open.lineNumber} tetapi tidak menutupnya.',
        correctionEn:
            'Add $closer after the final instruction inside the ${open.kind} block.',
        correctionMs:
            'Tambah $closer selepas arahan terakhir di dalam blok ${open.kind}.',
      ));
    }

    if (!hasStart) {
      diagnostics.add(const PseudocodeDiagnostic(
        lineNumber: 1,
        titleEn: 'Missing START.',
        titleMs: 'START tiada.',
        explanationEn: 'Every complete pseudocode program should begin with START.',
        explanationMs: 'Setiap pseudokod lengkap perlu bermula dengan START.',
        correctionEn: 'Add START at the very first line.',
        correctionMs: 'Tambah START pada baris pertama.',
      ));
    }
    if (!hasEnd) {
      diagnostics.add(PseudocodeDiagnostic(
        lineNumber: rawLines.length.clamp(1, 9999),
        titleEn: 'Missing END (or STOP).',
        titleMs: 'END (atau STOP) tiada.',
        explanationEn: 'Every complete pseudocode program should finish with END or STOP.',
        explanationMs: 'Setiap pseudokod lengkap perlu diakhiri dengan END atau STOP.',
        correctionEn: 'Add END on the final line.',
        correctionMs: 'Tambah END pada baris terakhir.',
      ));
    }

    return PseudocodeParseResult(
      ir: rootNodes,
      diagnostics: diagnostics,
      hasStart: hasStart,
      hasEnd: hasEnd,
      variables: variables,
    );
  }
}

/// Evaluates student pseudocode structurally against a reference solution,
/// accepting logically equivalent variable names and formatting.
class PseudocodeEvaluator {
  static String _normalizeExpr(String raw, Map<String, String> varMap) {
    var out = raw.trim();
    // Replace mapped variable names using word boundaries
    varMap.forEach((studentVar, refVar) {
      out = out.replaceAll(
        RegExp('\\b${RegExp.escape(studentVar)}\\b', caseSensitive: false),
        refVar,
      );
    });
    return out
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll('<-', '=')
        .replaceAll(':=', '=')
        .replaceAll('==', '=')
        .replaceAll('"', "'")
        .toLowerCase();
  }

  static List<String> _flattenSignature(
    List<PseudocodeIRNode> nodes, {
    Map<String, String> varMap = const {},
  }) {
    final out = <String>[];
    for (final n in nodes) {
      switch (n.kind) {
        case PseudocodeIRKind.start:
          out.add('START');
          break;
        case PseudocodeIRKind.end:
          out.add('END');
          break;
        case PseudocodeIRKind.input:
          out.add('INPUT:${_normalizeExpr(n.target, varMap)}');
          break;
        case PseudocodeIRKind.output:
          out.add('OUTPUT:${_normalizeExpr(n.expression, varMap)}');
          break;
        case PseudocodeIRKind.assign:
          final t = _normalizeExpr(n.target, varMap);
          final e = _normalizeExpr(n.expression, varMap);
          out.add('ASSIGN:$t=$e');
          break;
        case PseudocodeIRKind.ifBlock:
          out.add('IF:${_normalizeExpr(n.expression, varMap)}');
          out.addAll(_flattenSignature(n.body, varMap: varMap));
          for (final eif in n.elseIfBranches) {
            out.add('ELSEIF:${_normalizeExpr(eif.condition, varMap)}');
            out.addAll(_flattenSignature(eif.body, varMap: varMap));
          }
          if (n.elseBody.isNotEmpty) {
            out.add('ELSE');
            out.addAll(_flattenSignature(n.elseBody, varMap: varMap));
          }
          out.add('ENDIF');
          break;
        case PseudocodeIRKind.whileBlock:
          out.add('WHILE:${_normalizeExpr(n.expression, varMap)}');
          out.addAll(_flattenSignature(n.body, varMap: varMap));
          out.add('ENDWHILE');
          break;
        case PseudocodeIRKind.forBlock:
          out.add('FOR:${_normalizeExpr(n.expression, varMap)}');
          out.addAll(_flattenSignature(n.body, varMap: varMap));
          out.add('ENDFOR');
          break;
        case PseudocodeIRKind.repeatBlock:
          out.add('REPEAT');
          out.addAll(_flattenSignature(n.body, varMap: varMap));
          out.add('UNTIL:${_normalizeExpr(n.expression, varMap)}');
          break;
        case PseudocodeIRKind.callStmt:
          out.add('CALL:${_normalizeExpr(n.expression, varMap)}');
          break;
        case PseudocodeIRKind.returnStmt:
          out.add('RETURN:${_normalizeExpr(n.expression, varMap)}');
          break;
      }
    }
    return out;
  }

  static Map<String, String> _buildAlphaVarMap(
    List<PseudocodeIRNode> student,
    List<PseudocodeIRNode> expected,
  ) {
    final sInputs = <String>[];
    final eInputs = <String>[];
    void collect(List<PseudocodeIRNode> nodes, List<String> bucket) {
      for (final n in nodes) {
        if ((n.kind == PseudocodeIRKind.input ||
                n.kind == PseudocodeIRKind.assign) &&
            n.target.isNotEmpty &&
            !bucket.contains(n.target)) {
          bucket.add(n.target);
        }
        collect(n.body, bucket);
        for (final b in n.elseIfBranches) {
          collect(b.body, bucket);
        }
        collect(n.elseBody, bucket);
      }
    }

    collect(student, sInputs);
    collect(expected, eInputs);
    final map = <String, String>{};
    for (int i = 0; i < sInputs.length && i < eInputs.length; i++) {
      if (sInputs[i].toLowerCase() != eInputs[i].toLowerCase()) {
        map[sInputs[i]] = eInputs[i];
      }
    }
    return map;
  }

  static PseudocodeEvaluationResult evaluate({
    required String studentSource,
    required List<String> expectedLines,
  }) {
    final studentParsed = PseudocodeParser.parse(studentSource);
    final expectedSource = expectedLines.join('\n');
    final expectedParsed = PseudocodeParser.parse(expectedSource);

    final syntaxPassed = studentParsed.isValidSyntax;
    final varMap = _buildAlphaVarMap(studentParsed.ir, expectedParsed.ir);
    final sSig = _flattenSignature(studentParsed.ir, varMap: varMap);
    final eSig = _flattenSignature(expectedParsed.ir);

    if (eSig.isEmpty) {
      return PseudocodeEvaluationResult(
        isCorrect: syntaxPassed,
        syntaxPassed: syntaxPassed,
        logicPassed: syntaxPassed,
        scoreRatio: syntaxPassed ? 1.0 : 0.0,
        diagnostics: studentParsed.diagnostics,
        feedbackEn: syntaxPassed
            ? 'Valid pseudocode structure!'
            : 'Syntax issues found. Review the line diagnostics below.',
        feedbackMs: syntaxPassed
            ? 'Struktur pseudokod sah!'
            : 'Ralat sintaks ditemui. Semak diagnostik baris di bawah.',
      );
    }

    int matches = 0;
    final missing = <String>[];
    final incorrect = <String>[];

    final sSet = sSig.toSet();
    final eSet = eSig.toSet();
    for (final step in eSig) {
      if (sSet.contains(step)) {
        matches++;
      } else {
        missing.add(step);
      }
    }
    for (final step in sSig) {
      if (!eSet.contains(step)) {
        incorrect.add(step);
      }
    }

    final exactOrder = sSig.length == eSig.length &&
        List.generate(eSig.length, (i) => sSig[i] == eSig[i]).every((v) => v);
    final ratio = (matches / eSig.length).clamp(0.0, 1.0);
    final logicPassed = exactOrder || (ratio >= 0.85 && missing.isEmpty);
    final isCorrect = syntaxPassed && logicPassed;

    // If syntax is valid and same structural blocks exist, mark requiresReview
    // when exact equivalence cannot be proven automatically.
    final sameControlCount =
        sSig.where((s) => s.startsWith('IF:') || s.startsWith('WHILE:') || s.startsWith('FOR:')).length ==
            eSig.where((s) => s.startsWith('IF:') || s.startsWith('WHILE:') || s.startsWith('FOR:')).length;
    final requiresReview = syntaxPassed && !isCorrect && ratio >= 0.65 && sameControlCount;

    return PseudocodeEvaluationResult(
      isCorrect: isCorrect,
      requiresReview: requiresReview,
      syntaxPassed: syntaxPassed,
      logicPassed: logicPassed,
      scoreRatio: ratio,
      missingStatements: missing,
      incorrectStatements: incorrect,
      diagnostics: studentParsed.diagnostics,
      feedbackEn: isCorrect
          ? 'Excellent! Your pseudocode syntax and logic match the expected solution.'
          : requiresReview
              ? 'Valid syntax (${(ratio * 100).round()}% structural match). Your alternative logic may be valid — compare with the reference solution.'
              : 'Found ${studentParsed.errors.length} syntax issue(s) and ${missing.length} missing logic step(s).',
      feedbackMs: isCorrect
          ? 'Cemerlang! Sintaks dan logik pseudokod anda sepadan dengan penyelesaian.'
          : requiresReview
              ? 'Sintaks sah (${(ratio * 100).round()}% padanan struktur). Logik alternatif anda mungkin betul — bandingkan dengan penyelesaian rujukan.'
              : 'Ditemui ${studentParsed.errors.length} ralat sintaks dan ${missing.length} langkah logik yang tertinggal.',
    );
  }
}

/// Converts between parsed Pseudocode IR and FlowchartGraph (with 4-direction ports
/// and loop back-edges), preserving actual control-flow logic.
class PseudocodeFlowchartConverter {
  static FlowchartGraph toFlowchart(String pseudocodeSource) {
    final parsed = PseudocodeParser.parse(pseudocodeSource);
    final nodes = <FlowchartNode>[];
    final edges = <FlowchartEdge>[];
    int nodeSeq = 1;
    int edgeSeq = 1;
    double cursorY = 30;
    const double centerX = 220;

    String nextNodeId() => 'fn_${nodeSeq++}';
    String nextEdgeId() => 'fe_${edgeSeq++}';

    List<String> emitBlock(
      List<PseudocodeIRNode> block,
      List<String> incomingIds, {
      double x = centerX,
      String firstBranchLabel = '',
      FlowchartPort firstFromPort = FlowchartPort.bottom,
    }) {
      var prevIds = incomingIds;
      var branchLbl = firstBranchLabel;
      var fromPort = firstFromPort;

      void linkTo(String targetId, {FlowchartPort toPort = FlowchartPort.top}) {
        for (final pId in prevIds) {
          edges.add(FlowchartEdge(
            id: nextEdgeId(),
            fromId: pId,
            toId: targetId,
            branchLabel: branchLbl,
            fromPort: fromPort,
            toPort: toPort,
            edgeType: FlowchartEdgeType.fromString(null, branchLabel: branchLbl),
          ));
          branchLbl = '';
          fromPort = FlowchartPort.bottom;
        }
      }

      for (final stmt in block) {
        switch (stmt.kind) {
          case PseudocodeIRKind.start:
            final id = nextNodeId();
            nodes.add(FlowchartNode(
              id: id,
              type: FlowchartSymbolType.start,
              label: 'START',
              x: x,
              y: cursorY,
            ));
            cursorY += 105;
            prevIds = [id];
            break;

          case PseudocodeIRKind.end:
            final id = nextNodeId();
            nodes.add(FlowchartNode(
              id: id,
              type: FlowchartSymbolType.end,
              label: 'END',
              x: x,
              y: cursorY,
            ));
            linkTo(id);
            cursorY += 105;
            prevIds = [id];
            break;

          case PseudocodeIRKind.input:
            final id = nextNodeId();
            nodes.add(FlowchartNode(
              id: id,
              type: FlowchartSymbolType.input,
              label: 'INPUT ${stmt.target}',
              x: x,
              y: cursorY,
            ));
            linkTo(id);
            cursorY += 105;
            prevIds = [id];
            break;

          case PseudocodeIRKind.output:
            final id = nextNodeId();
            nodes.add(FlowchartNode(
              id: id,
              type: FlowchartSymbolType.output,
              label: 'OUTPUT ${stmt.expression}',
              x: x,
              y: cursorY,
            ));
            linkTo(id);
            cursorY += 105;
            prevIds = [id];
            break;

          case PseudocodeIRKind.assign:
          case PseudocodeIRKind.callStmt:
          case PseudocodeIRKind.returnStmt:
            final id = nextNodeId();
            final lbl = stmt.target.isNotEmpty
                ? '${stmt.target} = ${stmt.expression}'
                : stmt.rawLine;
            nodes.add(FlowchartNode(
              id: id,
              type: FlowchartSymbolType.process,
              label: lbl,
              x: x,
              y: cursorY,
            ));
            linkTo(id);
            cursorY += 105;
            prevIds = [id];
            break;

          case PseudocodeIRKind.ifBlock:
            final decId = nextNodeId();
            nodes.add(FlowchartNode(
              id: decId,
              type: FlowchartSymbolType.decision,
              label: '${stmt.expression}?',
              x: x,
              y: cursorY,
            ));
            linkTo(decId);
            final branchStartY = cursorY + 115;
            cursorY = branchStartY;
            final thenExits = emitBlock(
              stmt.body,
              [decId],
              x: x - 110,
              firstBranchLabel: 'YES',
              firstFromPort: FlowchartPort.left,
            );
            final afterThenY = cursorY;
            cursorY = branchStartY;
            List<String> elseExits;
            if (stmt.elseBody.isNotEmpty) {
              elseExits = emitBlock(
                stmt.elseBody,
                [decId],
                x: x + 130,
                firstBranchLabel: 'NO',
                firstFromPort: FlowchartPort.right,
              );
            } else {
              elseExits = [decId];
            }
            cursorY = afterThenY > cursorY ? afterThenY : cursorY;
            final mergeId = nextNodeId();
            nodes.add(FlowchartNode(
              id: mergeId,
              type: FlowchartSymbolType.connector,
              label: 'Merge',
              x: x,
              y: cursorY,
            ));
            for (final tId in thenExits) {
              edges.add(FlowchartEdge(
                id: nextEdgeId(),
                fromId: tId,
                toId: mergeId,
                fromPort: FlowchartPort.bottom,
                toPort: FlowchartPort.left,
                edgeType: FlowchartEdgeType.merge,
              ));
            }
            for (final eId in elseExits) {
              final isDirectDecision = eId == decId;
              edges.add(FlowchartEdge(
                id: nextEdgeId(),
                fromId: eId,
                toId: mergeId,
                branchLabel: isDirectDecision ? 'NO' : '',
                fromPort: isDirectDecision ? FlowchartPort.right : FlowchartPort.bottom,
                toPort: FlowchartPort.right,
                edgeType: isDirectDecision
                    ? FlowchartEdgeType.branchFalse
                    : FlowchartEdgeType.merge,
              ));
            }
            cursorY += 95;
            prevIds = [mergeId];
            break;

          case PseudocodeIRKind.whileBlock:
          case PseudocodeIRKind.forBlock:
            final loopDecId = nextNodeId();
            nodes.add(FlowchartNode(
              id: loopDecId,
              type: FlowchartSymbolType.decision,
              label: '${stmt.expression}?',
              x: x,
              y: cursorY,
            ));
            linkTo(loopDecId);
            cursorY += 115;
            final bodyExits = emitBlock(
              stmt.body,
              [loopDecId],
              x: x,
              firstBranchLabel: 'YES',
              firstFromPort: FlowchartPort.bottom,
            );
            for (final bId in bodyExits) {
              edges.add(FlowchartEdge(
                id: nextEdgeId(),
                fromId: bId,
                toId: loopDecId,
                fromPort: FlowchartPort.left,
                toPort: FlowchartPort.left,
                edgeType: FlowchartEdgeType.loopBack,
              ));
            }
            prevIds = [loopDecId];
            branchLbl = 'NO';
            fromPort = FlowchartPort.right;
            break;

          case PseudocodeIRKind.repeatBlock:
            final bodyStartIndex = nodes.length;
            final bodyExits = emitBlock(stmt.body, prevIds, x: x);
            final firstBodyId = nodes.length > bodyStartIndex
                ? nodes[bodyStartIndex].id
                : (bodyExits.isNotEmpty ? bodyExits.first : '');
            final untilId = nextNodeId();
            nodes.add(FlowchartNode(
              id: untilId,
              type: FlowchartSymbolType.decision,
              label: '${stmt.expression}?',
              x: x,
              y: cursorY,
            ));
            for (final bId in bodyExits) {
              edges.add(FlowchartEdge(
                id: nextEdgeId(),
                fromId: bId,
                toId: untilId,
                fromPort: FlowchartPort.bottom,
                toPort: FlowchartPort.top,
              ));
            }
            if (firstBodyId.isNotEmpty) {
              edges.add(FlowchartEdge(
                id: nextEdgeId(),
                fromId: untilId,
                toId: firstBodyId,
                branchLabel: 'NO',
                fromPort: FlowchartPort.left,
                toPort: FlowchartPort.left,
                edgeType: FlowchartEdgeType.loopBack,
              ));
            }
            cursorY += 110;
            prevIds = [untilId];
            branchLbl = 'YES';
            fromPort = FlowchartPort.bottom;
            break;
        }
      }
      return prevIds;
    }

    emitBlock(parsed.ir, const []);
    return FlowchartGraph(nodes: nodes, edges: edges);
  }

  /// Reverse conversion: FlowchartGraph -> structured pseudocode lines.
  static String fromFlowchart(FlowchartGraph graph) {
    if (graph.isEmpty) return 'START\nEND';
    final nodeMap = {for (final n in graph.nodes) n.id: n};
    final outEdges = <String, List<FlowchartEdge>>{};
    for (final e in graph.edges) {
      outEdges.putIfAbsent(e.fromId, () => []).add(e);
    }

    final start = graph.nodes.firstWhere(
      (n) => n.type == FlowchartSymbolType.start,
      orElse: () => graph.nodes.first,
    );

    final lines = <String>[];
    final visited = <String>{};

    void walk(String nodeId, int indent) {
      if (!nodeMap.containsKey(nodeId) || visited.contains(nodeId)) return;
      visited.add(nodeId);
      final node = nodeMap[nodeId]!;
      final pad = '  ' * indent;
      final outs = outEdges[nodeId] ?? const [];

      switch (node.type) {
        case FlowchartSymbolType.start:
          lines.add('${pad}START');
          if (outs.isNotEmpty) walk(outs.first.toId, indent);
          break;
        case FlowchartSymbolType.end:
          lines.add('${pad}END');
          break;
        case FlowchartSymbolType.input:
          final lbl = node.label.toUpperCase().startsWith('INPUT')
              ? node.label
              : 'INPUT ${node.label}';
          lines.add('$pad$lbl');
          if (outs.isNotEmpty) walk(outs.first.toId, indent);
          break;
        case FlowchartSymbolType.output:
          final lbl = node.label.toUpperCase().startsWith('OUTPUT')
              ? node.label
              : 'OUTPUT ${node.label}';
          lines.add('$pad$lbl');
          if (outs.isNotEmpty) walk(outs.first.toId, indent);
          break;
        case FlowchartSymbolType.process:
          final lbl = node.label.toUpperCase().startsWith('SET ')
              ? node.label
              : (node.label.contains('=') ? 'SET ${node.label}' : node.label);
          lines.add('$pad$lbl');
          if (outs.isNotEmpty) walk(outs.first.toId, indent);
          break;
        case FlowchartSymbolType.connector:
          if (outs.isNotEmpty) walk(outs.first.toId, indent);
          break;
        case FlowchartSymbolType.subroutine:
          lines.add('${pad}CALL ${node.label}');
          if (outs.isNotEmpty) walk(outs.first.toId, indent);
          break;
        case FlowchartSymbolType.preparation:
          lines.add('${pad}SET ${node.label}');
          if (outs.isNotEmpty) walk(outs.first.toId, indent);
          break;
        case FlowchartSymbolType.database:
          lines.add('${pad}STORE ${node.label}');
          if (outs.isNotEmpty) walk(outs.first.toId, indent);
          break;
        case FlowchartSymbolType.decision:
          final cond = node.label.replaceAll('?', '').trim();
          final yesEdge = outs.where((e) {
            final b = e.branchLabel.toUpperCase();
            return b == 'YES' || b == 'TRUE' || b == 'YA';
          }).firstOrNull ??
              (outs.isNotEmpty ? outs.first : null);
          final noEdge = outs.where((e) {
            final b = e.branchLabel.toUpperCase();
            return b == 'NO' || b == 'FALSE' || b == 'TIDAK';
          }).firstOrNull ??
              (outs.length > 1 ? outs[1] : null);

          lines.add('${pad}IF $cond THEN');
          if (yesEdge != null) walk(yesEdge.toId, indent + 1);
          if (noEdge != null && noEdge.toId != yesEdge?.toId) {
            lines.add('${pad}ELSE');
            walk(noEdge.toId, indent + 1);
          }
          lines.add('${pad}ENDIF');
          break;
      }
    }

    walk(start.id, 0);
    if (!lines.any((l) => l.trim().toUpperCase() == 'END' || l.trim().toUpperCase() == 'STOP')) {
      lines.add('END');
    }
    return lines.join('\n');
  }
}
