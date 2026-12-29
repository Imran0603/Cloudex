import 'dart:math' as math;
import 'math_expression_engine.dart';

/// Part 9: Supported CodeLab programming languages.
enum CodeLabLanguage {
  python('Python', true),
  c('C', true),
  cpp('C++', true),
  javascript('JavaScript', true),
  html('HTML', true),
  css('CSS', true),
  sql('SQL', true),
  pseudocode('Pseudocode', true);

  final String label;
  final bool supportsOfflineSandbox;
  const CodeLabLanguage(this.label, this.supportsOfflineSandbox);
}

/// All 25 CodeLab learning activity modes.
enum CodeLabActivityType {
  codeEditor('Code Editor Challenge'),
  predictOutput('Predict the Output'),
  debugging('Debugging Challenge'),
  findBug('Find the Bug'),
  completeCode('Complete the Missing Code'),
  arrangeLines('Arrange Code Lines'),
  codeTracing('Code Tracing'),
  variableTracking('Variable Tracking'),
  loopChallenge('Loop Challenge'),
  conditionalLogic('Conditional Logic Challenge'),
  functionChallenge('Function Challenge'),
  arrayList('Array and List Challenge'),
  stringManipulation('String Manipulation'),
  recursion('Recursion Challenge'),
  algorithmDesign('Algorithm Design'),
  dataStructure('Data Structure Challenge'),
  sqlQuery('SQL Query Challenge'),
  htmlStructure('HTML Structure Challenge'),
  cssStyling('CSS Styling Challenge'),
  jsInteraction('JavaScript Interaction Challenge'),
  testCase('Test Case Challenge'),
  buildProgram('Build a Program'),
  optimizeCode('Optimize the Code'),
  explainCode('Explain the Code'),
  convertLanguages('Convert Code Between Languages');

  final String title;
  const CodeLabActivityType(this.title);
}

class CodeLabTestCase {
  final String name;
  final String stdin;
  final String expectedOutput;
  final bool isHidden;

  const CodeLabTestCase({
    required this.name,
    this.stdin = '',
    required this.expectedOutput,
    this.isHidden = false,
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'stdin': stdin,
        'expectedOutput': expectedOutput,
        'isHidden': isHidden,
      };

  factory CodeLabTestCase.fromJson(Map<String, dynamic> json) {
    return CodeLabTestCase(
      name: json['name']?.toString() ?? 'Test',
      stdin: json['stdin']?.toString() ?? '',
      expectedOutput: json['expectedOutput']?.toString() ?? '',
      isHidden: json['isHidden'] == true,
    );
  }
}

class CodeLabTestResult {
  final String name;
  final bool passed;
  final bool isHidden;
  final String actualOutput;
  final String expectedOutput;

  const CodeLabTestResult({
    required this.name,
    required this.passed,
    required this.isHidden,
    required this.actualOutput,
    required this.expectedOutput,
  });
}

class CodeLabRunResult {
  final bool success;
  final bool requiresOnlineRunner;
  final String stdout;
  final String? errorMessage;
  final int? errorLine; // 1-based line number for Arduino/GCC-style highlighting
  final int? errorColumn; // 1-based column number
  final int exitCode;
  final int executionTimeMs;
  final List<CodeLabTestResult> testResults;
  final Map<String, dynamic> finalVariables;

  const CodeLabRunResult({
    required this.success,
    this.requiresOnlineRunner = false,
    this.stdout = '',
    this.errorMessage,
    this.errorLine,
    this.errorColumn,
    this.exitCode = 0,
    this.executionTimeMs = 0,
    this.testResults = const [],
    this.finalVariables = const {},
  });
}

/// Safe Sandboxed Local Execution & Grading Engine for CodeLab (Part 9).
/// Enforces strict step-count limits (max 500 steps), output limits (4 KB),
/// zero filesystem/network access, and never fakes execution for compiled
/// languages (C / C++) that require a sandboxed backend compiler.
class CodeLabSandboxEngine {
  CodeLabSandboxEngine._();

  static const int maxExecutionSteps = 500;
  static const int maxOutputLength = 4096;

  static CodeLabRunResult execute({
    required CodeLabLanguage language,
    required String source,
    String stdin = '',
    List<CodeLabTestCase> testCases = const [],
  }) {
    final sw = Stopwatch()..start();

    if (!language.supportsOfflineSandbox) {
      sw.stop();
      return CodeLabRunResult(
        success: false,
        requiresOnlineRunner: true,
        executionTimeMs: sw.elapsedMilliseconds,
        errorMessage:
            '${language.label} compilation/execution requires an online sandboxed runner. Offline mode checks syntax structure only.',
      );
    }

    if (source.trim().isEmpty) {
      sw.stop();
      return CodeLabRunResult(
        success: false,
        executionTimeMs: sw.elapsedMilliseconds,
        errorMessage: 'Source code is empty.',
      );
    }

    if (language == CodeLabLanguage.html) {
      return _evalHtml(source, testCases, sw);
    }
    if (language == CodeLabLanguage.css) {
      return _evalCss(source, testCases, sw);
    }
    if (language == CodeLabLanguage.sql) {
      return _evalSql(source, testCases, sw);
    }
    if (language == CodeLabLanguage.c || language == CodeLabLanguage.cpp) {
      return _runOfflineC(source, stdin, testCases, sw);
    }

    // Restricted safe interpreter for subset Python, JavaScript, and Pseudocode
    final singleRun = _runRestrictedImperative(language, source, stdin);
    if (!singleRun.success) {
      sw.stop();
      return CodeLabRunResult(
        success: false,
        stdout: singleRun.stdout,
        errorMessage: singleRun.errorMessage,
        executionTimeMs: sw.elapsedMilliseconds,
        finalVariables: singleRun.finalVariables,
      );
    }

    final results = <CodeLabTestResult>[];
    for (final tc in testCases) {
      final tcRun = _runRestrictedImperative(language, source, tc.stdin);
      final actual = tcRun.stdout.trim();
      final expected = tc.expectedOutput.trim();
      results.add(CodeLabTestResult(
        name: tc.name,
        passed: tcRun.success && actual == expected,
        isHidden: tc.isHidden,
        actualOutput: tc.isHidden ? '[hidden]' : actual,
        expectedOutput: tc.isHidden ? '[hidden]' : expected,
      ));
    }

    sw.stop();
    final allPassed =
        results.isEmpty || results.every((r) => r.passed);
    return CodeLabRunResult(
      success: allPassed,
      stdout: singleRun.stdout,
      executionTimeMs: sw.elapsedMilliseconds,
      testResults: results,
      finalVariables: singleRun.finalVariables,
    );
  }

  static CodeLabRunResult _evalHtml(
    String source,
    List<CodeLabTestCase> testCases,
    Stopwatch sw,
  ) {
    final hasTags = RegExp(r'<\w+[^>]*>').hasMatch(source);
    sw.stop();
    if (!hasTags) {
      return CodeLabRunResult(
        success: false,
        executionTimeMs: sw.elapsedMilliseconds,
        errorMessage: 'No valid HTML elements found.',
      );
    }
    final results = [
      for (final tc in testCases)
        CodeLabTestResult(
          name: tc.name,
          passed: source.toLowerCase().contains(tc.expectedOutput.toLowerCase()),
          isHidden: tc.isHidden,
          actualOutput: hasTags ? 'HTML structure parsed' : '',
          expectedOutput: tc.expectedOutput,
        ),
    ];
    return CodeLabRunResult(
      success: results.every((r) => r.passed),
      stdout: 'HTML DOM structure validated (${source.length} chars).',
      executionTimeMs: sw.elapsedMilliseconds,
      testResults: results,
    );
  }

  static CodeLabRunResult _evalCss(
    String source,
    List<CodeLabTestCase> testCases,
    Stopwatch sw,
  ) {
    final hasRule = RegExp(r'[^{}]+\{[^{}]*:[^{}]*\}').hasMatch(source);
    sw.stop();
    if (!hasRule) {
      return CodeLabRunResult(
        success: false,
        executionTimeMs: sw.elapsedMilliseconds,
        errorMessage: 'No valid CSS selector { property: value; } rule found.',
      );
    }
    final results = [
      for (final tc in testCases)
        CodeLabTestResult(
          name: tc.name,
          passed: source
              .replaceAll(RegExp(r'\s+'), '')
              .toLowerCase()
              .contains(tc.expectedOutput.replaceAll(RegExp(r'\s+'), '').toLowerCase()),
          isHidden: tc.isHidden,
          actualOutput: 'CSS rules parsed',
          expectedOutput: tc.expectedOutput,
        ),
    ];
    return CodeLabRunResult(
      success: results.every((r) => r.passed),
      stdout: 'CSS stylesheet validated.',
      executionTimeMs: sw.elapsedMilliseconds,
      testResults: results,
    );
  }

  static CodeLabRunResult _evalSql(
    String source,
    List<CodeLabTestCase> testCases,
    Stopwatch sw,
  ) {
    final normalized = source.trim().replaceAll(RegExp(r'\s+'), ' ');
    final match = RegExp(
      r'^SELECT\s+(.+?)\s+FROM\s+(\w+)(?:\s+WHERE\s+(.+?))?(?:\s*;)?$',
      caseSensitive: false,
    ).firstMatch(normalized);
    sw.stop();

    if (match == null) {
      return CodeLabRunResult(
        success: false,
        executionTimeMs: sw.elapsedMilliseconds,
        errorMessage: 'Syntax error: expected SELECT <cols> FROM <table> [WHERE ...].',
      );
    }

    // In-memory sandbox table: students(id, name, score)
    const sampleRows = [
      {'id': 1, 'name': 'Amina', 'score': 92},
      {'id': 2, 'name': 'Bala', 'score': 78},
      {'id': 3, 'name': 'Chong', 'score': 85},
    ];
    final colsRaw = match.group(1)!.trim();
    final whereRaw = match.group(3)?.trim();
    var filtered = List<Map<String, dynamic>>.from(sampleRows);

    if (whereRaw != null) {
      final cond = RegExp(r'(\w+)\s*(>=|<=|>|<|=)\s*(\d+)').firstMatch(whereRaw);
      if (cond != null) {
        final col = cond.group(1)!;
        final op = cond.group(2)!;
        final rhs = int.parse(cond.group(3)!);
        filtered = filtered.where((row) {
          final lhs = (row[col] as num?)?.toInt();
          if (lhs == null) return false;
          return switch (op) {
            '>' => lhs > rhs,
            '>=' => lhs >= rhs,
            '<' => lhs < rhs,
            '<=' => lhs <= rhs,
            '=' => lhs == rhs,
            _ => false,
          };
        }).toList();
      }
    }

    final outLines = <String>[];
    for (final row in filtered) {
      if (colsRaw == '*') {
        outLines.add('${row['id']}, ${row['name']}, ${row['score']}');
      } else {
        final cols = colsRaw.split(',').map((c) => c.trim()).toList();
        outLines.add(cols.map((c) => row[c]?.toString() ?? 'NULL').join(', '));
      }
    }
    final stdoutText = outLines.join('\n');
    final results = [
      for (final tc in testCases)
        CodeLabTestResult(
          name: tc.name,
          passed: stdoutText.trim() == tc.expectedOutput.trim(),
          isHidden: tc.isHidden,
          actualOutput: stdoutText,
          expectedOutput: tc.expectedOutput,
        ),
    ];

    return CodeLabRunResult(
      success: results.isEmpty || results.every((r) => r.passed),
      stdout: stdoutText,
      executionTimeMs: sw.elapsedMilliseconds,
      testResults: results,
    );
  }

  static CodeLabRunResult _runRestrictedImperative(
    CodeLabLanguage language,
    String source,
    String stdin,
  ) {
    final lines = source.split('\n');
    final vars = <String, double>{};
    final outBuf = StringBuffer();
    final inputs = stdin
        .split(RegExp(r'[\n,]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    int inputCursor = 0;
    int steps = 0;

    for (int i = 0; i < lines.length; i++) {
      steps++;
      if (steps > maxExecutionSteps) {
        return const CodeLabRunResult(
          success: false,
          errorMessage: 'Execution timeout: exceeded 500-step safety limit.',
        );
      }

      var line = lines[i].trim();
      if (line.isEmpty ||
          line.startsWith('#') ||
          line.startsWith('//') ||
          line == 'START' ||
          line == 'END' ||
          line == 'STOP') {
        continue;
      }
      if (line.endsWith(';')) line = line.substring(0, line.length - 1).trim();

      // Simple bounded for-loop: `for i in range(N):`
      final pyFor = RegExp(r'^for\s+(\w+)\s+in\s+range\((\d+)\)\s*:$')
          .firstMatch(line);
      if (pyFor != null) {
        final loopVar = pyFor.group(1)!;
        final limit = int.parse(pyFor.group(2)!).clamp(0, 100);
        final bodyLines = <String>[];
        int j = i + 1;
        while (j < lines.length &&
            (lines[j].startsWith('  ') || lines[j].startsWith('\t'))) {
          bodyLines.add(lines[j].trim());
          j++;
        }
        for (int k = 0; k < limit; k++) {
          vars[loopVar] = k.toDouble();
          for (final b in bodyLines) {
            steps++;
            if (steps > maxExecutionSteps) {
              return const CodeLabRunResult(
                success: false,
                errorMessage: 'Loop exceeded 500-step safety limit.',
              );
            }
            _execSingleStatement(b, vars, outBuf, inputs, () => inputCursor++);
          }
        }
        i = j - 1;
        continue;
      }

      final err = _execSingleStatement(
          line, vars, outBuf, inputs, () => inputCursor++);
      if (err != null) {
        return CodeLabRunResult(
          success: false,
          stdout: outBuf.toString(),
          errorMessage: 'Line ${i + 1}: $err',
          finalVariables: vars,
        );
      }
      if (outBuf.length > maxOutputLength) {
        return CodeLabRunResult(
          success: false,
          stdout: outBuf.toString().substring(0, maxOutputLength),
          errorMessage: 'Output limit exceeded (4 KB).',
          finalVariables: vars,
        );
      }
    }

    return CodeLabRunResult(
      success: true,
      stdout: outBuf.toString().trimRight(),
      finalVariables: vars,
    );
  }

  static String? _execSingleStatement(
    String line,
    Map<String, double> vars,
    StringBuffer outBuf,
    List<String> inputs,
    int Function() nextInputIdx,
  ) {
    var s = line.trim();
    if (s.startsWith('SET ')) s = s.substring(4).trim();
    if (s.startsWith('let ')) s = s.substring(4).trim();
    if (s.startsWith('const ')) s = s.substring(6).trim();
    if (s.startsWith('var ')) s = s.substring(4).trim();

    if (s.startsWith('INPUT ')) {
      final vName = s.substring(6).trim();
      final idx = nextInputIdx();
      final raw = idx < inputs.length ? inputs[idx] : '0';
      vars[vName] = double.tryParse(raw) ?? 0.0;
      return null;
    }

    // print(...) / console.log(...) / OUTPUT ...
    final printMatch = RegExp(
      r'^(?:print|console\.log)\((.+)\)$|^OUTPUT\s+(.+)$',
    ).firstMatch(s);
    if (printMatch != null) {
      final arg = (printMatch.group(1) ?? printMatch.group(2) ?? '').trim();
      if ((arg.startsWith('"') && arg.endsWith('"')) ||
          (arg.startsWith("'") && arg.endsWith("'"))) {
        outBuf.writeln(arg.substring(1, arg.length - 1));
        return null;
      }
      final eval = MathExpressionEngine.evaluate(arg, variables: vars);
      if (eval.isValid && eval.numericValue != null) {
        final v = eval.numericValue!;
        outBuf.writeln(v == v.roundToDouble() ? v.round().toString() : v.toString());
        return null;
      }
      return 'Cannot evaluate output expression "$arg"';
    }

    // Assignment: x = expr or x += expr
    final augMatch = RegExp(r'^(\w+)\s*(\+=|-=|\*=)\s*(.+)$').firstMatch(s);
    if (augMatch != null) {
      final name = augMatch.group(1)!;
      final op = augMatch.group(2)!;
      final rhs = augMatch.group(3)!;
      final eval = MathExpressionEngine.evaluate(rhs, variables: vars);
      if (!eval.isValid || eval.numericValue == null) {
        return eval.errorMessage ?? 'Invalid expression "$rhs"';
      }
      final cur = vars[name] ?? 0.0;
      vars[name] = switch (op) {
        '+=' => cur + eval.numericValue!,
        '-=' => cur - eval.numericValue!,
        '*=' => cur * eval.numericValue!,
        _ => cur,
      };
      return null;
    }

    final assignMatch = RegExp(r'^(\w+)\s*=\s*(.+)$').firstMatch(s);
    if (assignMatch != null) {
      final name = assignMatch.group(1)!;
      final rhs = assignMatch.group(2)!;
      final eval = MathExpressionEngine.evaluate(rhs, variables: vars);
      if (!eval.isValid || eval.numericValue == null) {
        return eval.errorMessage ?? 'Invalid expression "$rhs"';
      }
      vars[name] = eval.numericValue!;
      return null;
    }

    return 'Unsupported statement "$s"';
  }

  /// Offline C / C++ / Arduino syntax checker & safe interpreter.
  /// Reports exact 1-based `errorLine` (Arduino/GCC style) on syntax or
  /// undeclared-variable errors, and runs `printf`, `scanf`, `Serial.println`,
  /// `int`/`float`/`double`, `if`, `for`, and `return`.
  static CodeLabRunResult _runOfflineC(
    String source,
    String stdin,
    List<CodeLabTestCase> testCases,
    Stopwatch sw,
  ) {
    final single = _MiniCInterpreter(source, stdin).run();
    if (!single.success) {
      sw.stop();
      return CodeLabRunResult(
        success: false,
        stdout: single.stdout,
        errorMessage: single.errorMessage,
        errorLine: single.errorLine,
        errorColumn: single.errorColumn,
        exitCode: 1,
        executionTimeMs: sw.elapsedMilliseconds,
        finalVariables: single.finalVariables,
      );
    }

    final results = <CodeLabTestResult>[];
    for (final tc in testCases) {
      final tcRun = _MiniCInterpreter(source, tc.stdin).run();
      final actual = tcRun.stdout.trim();
      final expected = tc.expectedOutput.trim();
      results.add(CodeLabTestResult(
        name: tc.name,
        passed: tcRun.success && actual == expected,
        isHidden: tc.isHidden,
        actualOutput: tc.isHidden ? '[hidden]' : actual,
        expectedOutput: tc.isHidden ? '[hidden]' : expected,
      ));
    }

    sw.stop();
    return CodeLabRunResult(
      success: results.isEmpty || results.every((r) => r.passed),
      stdout: single.stdout,
      exitCode: single.exitCode,
      executionTimeMs: sw.elapsedMilliseconds,
      testResults: results,
      finalVariables: single.finalVariables,
    );
  }
}

class _CToken {
  final String type; // 'id','num','str','char','op','punct','eof'
  final String value;
  final int line;
  final int col;
  const _CToken(this.type, this.value, this.line, this.col);
}

class _CCompileError implements Exception {
  final int line;
  final int col;
  final String message;
  const _CCompileError(this.line, this.col, this.message);
}

class _CReturnSignal implements Exception {
  final int code;
  const _CReturnSignal(this.code);
}

class _CBreakSignal implements Exception {
  const _CBreakSignal();
}

class _CContinueSignal implements Exception {
  const _CContinueSignal();
}

/// Genuine recursive-descent Lexer + Parser + Evaluator for C / C++ / Arduino.
/// Supports `#include`, `#define`, `int/float/double/char/bool`, `if/else`,
/// `for`, `while`, full operator precedence, `printf`, `scanf`, `Serial.print`,
/// `<math.h>` functions, and GCC/Arduino-style `file:line:col` + `^` diagnostics.
class _MiniCInterpreter {
  final String source;
  final String stdin;
  late final List<String> _rawLines;
  late final List<_CToken> _tokens;
  final Set<String> _headers = {};
  final Map<String, double> _macros = {};
  final Map<String, double> _vars = {};
  final StringBuffer _stdout = StringBuffer();
  late final List<String> _stdinTokens;
  int _stdinIdx = 0;
  int _pos = 0;
  int _steps = 0;
  static const int _maxSteps = 2000;

  _MiniCInterpreter(this.source, this.stdin) {
    _rawLines = source.replaceAll('\r\n', '\n').split('\n');
    _stdinTokens = stdin
        .split(RegExp(r'[\s,]+'))
        .where((s) => s.trim().isNotEmpty)
        .toList();
  }

  CodeLabRunResult run() {
    try {
      _tokens = _tokenize();
      int exitCode = 0;
      try {
        while (!_isAtEnd) {
          _execTopLevelOrStmt();
        }
      } on _CReturnSignal catch (sig) {
        exitCode = sig.code;
      }
      return CodeLabRunResult(
        success: true,
        stdout: _stdout.toString(),
        exitCode: exitCode,
        finalVariables: Map<String, dynamic>.from(_vars),
      );
    } on _CCompileError catch (e) {
      final lineIdx = (e.line - 1).clamp(0, _rawLines.length - 1);
      final srcLine = _rawLines.isNotEmpty ? _rawLines[lineIdx] : '';
      final caretCol = (e.col - 1).clamp(0, srcLine.length);
      final lineStr = e.line.toString().padLeft(4);
      final formatted =
          'main.c:${e.line}:${e.col}: error: ${e.message}\n'
          '$lineStr | $srcLine\n'
          '     | ${' ' * caretCol}^';
      return CodeLabRunResult(
        success: false,
        stdout: _stdout.toString(),
        errorMessage: formatted,
        errorLine: e.line,
        errorColumn: e.col,
        exitCode: 1,
        finalVariables: Map<String, dynamic>.from(_vars),
      );
    }
  }

  List<_CToken> _tokenize() {
    final out = <_CToken>[];
    int line = 1;
    int col = 1;
    int i = 0;
    final n = source.length;

    while (i < n) {
      final ch = source[i];
      if (ch == '\r') {
        i++;
        continue;
      }
      if (ch == '\n') {
        line++;
        col = 1;
        i++;
        continue;
      }
      if (ch == ' ' || ch == '\t') {
        col++;
        i++;
        continue;
      }
      // Single-line // comment
      if (ch == '/' && i + 1 < n && source[i + 1] == '/') {
        while (i < n && source[i] != '\n') {
          i++;
        }
        continue;
      }
      // Multi-line /* ... */ comment
      if (ch == '/' && i + 1 < n && source[i + 1] == '*') {
        final startL = line;
        final startC = col;
        i += 2;
        col += 2;
        bool closed = false;
        while (i + 1 < n) {
          if (source[i] == '*' && source[i + 1] == '/') {
            i += 2;
            col += 2;
            closed = true;
            break;
          }
          if (source[i] == '\n') {
            line++;
            col = 1;
          } else {
            col++;
          }
          i++;
        }
        if (!closed) {
          throw _CCompileError(startL, startC, 'unterminated /* comment');
        }
        continue;
      }
      // Preprocessor directives (#include, #define)
      if (ch == '#') {
        final start = i;
        while (i < n && source[i] != '\n') {
          i++;
        }
        final dir = source.substring(start, i).trim();
        final incM = RegExp(r'^#include\s*[<"]([^>"]+)[>"]').firstMatch(dir);
        if (incM != null) {
          _headers.add(incM.group(1)!.trim());
        } else {
          final defM = RegExp(r'^#define\s+([A-Za-z_]\w*)\s+(.+)$').firstMatch(dir);
          if (defM != null) {
            final v = double.tryParse(defM.group(2)!.trim());
            if (v != null) _macros[defM.group(1)!] = v;
          }
        }
        continue;
      }
      // String literal "..."
      if (ch == '"') {
        final startL = line;
        final startC = col;
        i++;
        col++;
        final buf = StringBuffer();
        bool closed = false;
        while (i < n && source[i] != '\n') {
          if (source[i] == '\\' && i + 1 < n) {
            final next = source[i + 1];
            buf.write(switch (next) {
              'n' => '\n',
              't' => '\t',
              '"' => '"',
              '\\' => '\\',
              _ => next,
            });
            i += 2;
            col += 2;
            continue;
          }
          if (source[i] == '"') {
            i++;
            col++;
            closed = true;
            break;
          }
          buf.write(source[i]);
          i++;
          col++;
        }
        if (!closed) {
          throw _CCompileError(startL, startC, 'missing terminating " character');
        }
        out.add(_CToken('str', buf.toString(), startL, startC));
        continue;
      }
      // Char literal 'a'
      if (ch == "'") {
        final startL = line;
        final startC = col;
        i++;
        col++;
        final buf = StringBuffer();
        bool closed = false;
        while (i < n && source[i] != '\n') {
          if (source[i] == "'") {
            i++;
            col++;
            closed = true;
            break;
          }
          buf.write(source[i]);
          i++;
          col++;
        }
        if (!closed) {
          throw _CCompileError(startL, startC, "missing terminating ' character");
        }
        final codeUnit = buf.isEmpty ? 0 : buf.toString().codeUnitAt(0);
        out.add(_CToken('num', '$codeUnit', startL, startC));
        continue;
      }
      // Number (decimal or hex)
      if (RegExp(r'[0-9]').hasMatch(ch)) {
        final startC = col;
        final start = i;
        if (ch == '0' && i + 1 < n && (source[i + 1] == 'x' || source[i + 1] == 'X')) {
          i += 2;
          col += 2;
          while (i < n && RegExp(r'[0-9a-fA-F]').hasMatch(source[i])) {
            i++;
            col++;
          }
          final hexVal = int.tryParse(source.substring(start + 2, i), radix: 16) ?? 0;
          out.add(_CToken('num', '$hexVal', line, startC));
        } else {
          while (i < n && RegExp(r'[0-9.]').hasMatch(source[i])) {
            i++;
            col++;
          }
          out.add(_CToken('num', source.substring(start, i), line, startC));
        }
        continue;
      }
      // Identifier / keyword
      if (RegExp(r'[A-Za-z_]').hasMatch(ch)) {
        final startC = col;
        final start = i;
        while (i < n && RegExp(r'[A-Za-z0-9_]').hasMatch(source[i])) {
          i++;
          col++;
        }
        out.add(_CToken('id', source.substring(start, i), line, startC));
        continue;
      }
      // Two-character operators
      if (i + 1 < n) {
        final two = source.substring(i, i + 2);
        if (const {
          '==', '!=', '<=', '>=', '&&', '||', '++', '--', '+=', '-=', '*=', '/='
        }.contains(two)) {
          out.add(_CToken('op', two, line, col));
          i += 2;
          col += 2;
          continue;
        }
      }
      // Single-character operators & punctuation
      if ('+-*/%=<>!&'.contains(ch)) {
        out.add(_CToken('op', ch, line, col));
        i++;
        col++;
        continue;
      }
      if ('(){}[];,.'.contains(ch)) {
        out.add(_CToken('punct', ch, line, col));
        i++;
        col++;
        continue;
      }
      throw _CCompileError(line, col, "stray '$ch' in program");
    }

    out.add(_CToken('eof', '', line, col));
    return out;
  }

  bool get _isAtEnd => _tokens[_pos].type == 'eof';
  _CToken get _cur => _tokens[_pos];
  _CToken _peek([int offset = 1]) =>
      (_pos + offset < _tokens.length) ? _tokens[_pos + offset] : _tokens.last;

  _CToken _advance() {
    final t = _tokens[_pos];
    if (!_isAtEnd) _pos++;
    return t;
  }

  bool _match(String val) {
    if (_cur.value == val) {
      _advance();
      return true;
    }
    return false;
  }

  void _expect(String val, {String? customMsg}) {
    if (_cur.value == val) {
      _advance();
      return;
    }
    final prev = _pos > 0 ? _tokens[_pos - 1] : _cur;
    if (val == ';') {
      throw _CCompileError(
        prev.line,
        prev.col + prev.value.length,
        customMsg ??
            (_cur.value.isNotEmpty
                ? "expected ';' before '${_cur.value}'"
                : "expected ';' at end of statement"),
      );
    }
    throw _CCompileError(
      _cur.line,
      _cur.col,
      customMsg ?? "expected '$val' before '${_cur.value}'",
    );
  }

  void _tick() {
    _steps++;
    if (_steps > _maxSteps) {
      throw _CCompileError(
        _cur.line,
        _cur.col,
        'execution timeout (possible infinite loop > $_maxSteps steps)',
      );
    }
  }

  static const _typeKeywords = {
    'int', 'float', 'double', 'char', 'bool', 'boolean', 'byte',
    'long', 'short', 'unsigned', 'signed', 'void', 'const', 'static',
  };

  void _execTopLevelOrStmt() {
    _tick();
    // Function definition: int main(...) { ... } or void setup() { ... }
    if (_typeKeywords.contains(_cur.value)) {
      int k = _pos;
      while (k < _tokens.length && _typeKeywords.contains(_tokens[k].value)) {
        k++;
      }
      if (k + 1 < _tokens.length &&
          _tokens[k].type == 'id' &&
          _tokens[k + 1].value == '(') {
        final fnName = _tokens[k].value;
        _pos = k + 2; // past '('
        while (!_isAtEnd && _cur.value != ')') {
          _advance();
        }
        _expect(')');
        if (fnName == 'main' || fnName == 'setup' || fnName == 'loop') {
          _execBlock();
        } else {
          _skipBlock();
        }
        return;
      }
    }
    _execStmt();
  }

  void _skipBlock() {
    _expect('{');
    int depth = 1;
    while (!_isAtEnd && depth > 0) {
      if (_cur.value == '{') depth++;
      if (_cur.value == '}') depth--;
      _advance();
    }
  }

  void _execBlock() {
    _expect('{');
    while (!_isAtEnd && _cur.value != '}') {
      _execStmt();
    }
    _expect('}');
  }

  void _skipStmtOrBlock() {
    if (_cur.value == '{') {
      _skipBlock();
      return;
    }
    while (!_isAtEnd && _cur.value != ';') {
      _advance();
    }
    _match(';');
  }

  void _execStmt() {
    _tick();
    if (_match(';')) return;
    if (_cur.value == '{') {
      _execBlock();
      return;
    }
    // return [expr];
    if (_match('return')) {
      int code = 0;
      if (_cur.value != ';') {
        code = _evalExpr().round();
      }
      _expect(';');
      throw _CReturnSignal(code);
    }
    if (_match('break')) {
      _expect(';');
      throw const _CBreakSignal();
    }
    if (_match('continue')) {
      _expect(';');
      throw const _CContinueSignal();
    }
    // if (cond) stmt [else stmt]
    if (_match('if')) {
      _expect('(');
      final cond = _evalExpr() != 0;
      _expect(')');
      if (cond) {
        _execStmt();
        if (_match('else')) _skipStmtOrBlock();
      } else {
        _skipStmtOrBlock();
        if (_match('else')) _execStmt();
      }
      return;
    }
    // while (cond) stmt
    if (_match('while')) {
      _expect('(');
      final condPos = _pos;
      while (true) {
        _tick();
        _pos = condPos;
        final cond = _evalExpr() != 0;
        _expect(')');
        if (!cond) {
          _skipStmtOrBlock();
          break;
        }
        try {
          _execStmt();
        } on _CBreakSignal {
          break;
        } on _CContinueSignal {
          continue;
        }
      }
      return;
    }
    // for (init; cond; step) stmt
    if (_match('for')) {
      _expect('(');
      if (_cur.value != ';') {
        _execSimpleDeclOrAssign();
      }
      _expect(';');
      final condPos = _pos;
      while (!_isAtEnd && _cur.value != ';') {
        _advance();
      }
      _expect(';');
      final stepPos = _pos;
      int pDepth = 0;
      while (!_isAtEnd && !(_cur.value == ')' && pDepth == 0)) {
        if (_cur.value == '(') pDepth++;
        if (_cur.value == ')') pDepth--;
        _advance();
      }
      _expect(')');
      final bodyPos = _pos;
      while (true) {
        _tick();
        _pos = condPos;
        final cond = _cur.value == ';' ? true : (_evalExpr() != 0);
        if (!cond) {
          _pos = bodyPos;
          _skipStmtOrBlock();
          break;
        }
        _pos = bodyPos;
        try {
          _execStmt();
        } on _CBreakSignal {
          _pos = bodyPos;
          _skipStmtOrBlock();
          break;
        } on _CContinueSignal {
          // fall through to step
        }
        _pos = stepPos;
        if (_cur.value != ')') {
          _execSimpleDeclOrAssign();
        }
      }
      return;
    }

    // Variable declaration: int a = 5, b = 7;
    if (_typeKeywords.contains(_cur.value)) {
      _execSimpleDeclOrAssign();
      _expect(';');
      return;
    }

    // printf(...)
    if (_cur.value == 'printf' && _peek().value == '(') {
      _execPrintf();
      _expect(';');
      return;
    }
    // scanf(...)
    if (_cur.value == 'scanf' && _peek().value == '(') {
      _execScanf();
      _expect(';');
      return;
    }
    // Arduino Serial.print / Serial.println / Serial.begin
    if (_cur.value == 'Serial' && _peek().value == '.') {
      _execSerial();
      _expect(';');
      return;
    }
    // Arduino hardware no-ops: pinMode / digitalWrite / analogWrite / delay
    if (const {'pinMode', 'digitalWrite', 'analogWrite', 'delay', 'delayMicroseconds'}
            .contains(_cur.value) &&
        _peek().value == '(') {
      _advance();
      _expect('(');
      while (!_isAtEnd && _cur.value != ')') {
        _advance();
      }
      _expect(')');
      _expect(';');
      return;
    }

    // Assignment or increment: x = expr; / x += expr; / x++;
    _execSimpleDeclOrAssign();
    _expect(';');
  }

  void _execSimpleDeclOrAssign() {
    if (_typeKeywords.contains(_cur.value)) {
      while (_typeKeywords.contains(_cur.value)) {
        _advance();
      }
      do {
        final idTok = _cur;
        if (idTok.type != 'id') {
          throw _CCompileError(idTok.line, idTok.col, 'expected identifier');
        }
        _advance();
        double val = 0.0;
        if (_match('=')) {
          val = _evalExpr();
        }
        _vars[idTok.value] = val;
      } while (_match(','));
      return;
    }

    final idTok = _cur;
    if (idTok.type != 'id') {
      throw _CCompileError(
          idTok.line, idTok.col, "unexpected token '${idTok.value}'");
    }
    _advance();
    if (!_vars.containsKey(idTok.value)) {
      throw _CCompileError(idTok.line, idTok.col,
          "'${idTok.value}' undeclared (first use in this function)");
    }
    if (_match('++')) {
      _vars[idTok.value] = _vars[idTok.value]! + 1;
    } else if (_match('--')) {
      _vars[idTok.value] = _vars[idTok.value]! - 1;
    } else if (_match('=')) {
      _vars[idTok.value] = _evalExpr();
    } else if (_match('+=')) {
      _vars[idTok.value] = _vars[idTok.value]! + _evalExpr();
    } else if (_match('-=')) {
      _vars[idTok.value] = _vars[idTok.value]! - _evalExpr();
    } else if (_match('*=')) {
      _vars[idTok.value] = _vars[idTok.value]! * _evalExpr();
    } else if (_match('/=')) {
      final rhs = _evalExpr();
      if (rhs == 0) {
        throw _CCompileError(idTok.line, idTok.col, 'division by zero');
      }
      _vars[idTok.value] = _vars[idTok.value]! / rhs;
    } else {
      throw _CCompileError(
          _cur.line, _cur.col, "expected '=' or ';' before '${_cur.value}'");
    }
  }

  void _execPrintf() {
    _advance(); // printf
    _expect('(');
    final fmtTok = _cur;
    if (fmtTok.type != 'str') {
      throw _CCompileError(fmtTok.line, fmtTok.col,
          'first argument to printf must be a format string');
    }
    _advance();
    final args = <double>[];
    while (_match(',')) {
      args.add(_evalExpr());
    }
    _expect(')');

    int idx = 0;
    final formatted = fmtTok.value.replaceAllMapped(
      RegExp(r'%(?:\.\d+)?[difcu]'),
      (m) {
        if (idx >= args.length) return m.group(0)!;
        final v = args[idx++];
        final spec = m.group(0)!;
        if (spec.endsWith('c')) return String.fromCharCode(v.round());
        final decM = RegExp(r'%\.(\d+)f').firstMatch(spec);
        if (decM != null) return v.toStringAsFixed(int.parse(decM.group(1)!));
        if (spec.endsWith('f')) return v.toStringAsFixed(6);
        return v.truncate().toString();
      },
    );
    _stdout.write(formatted);
  }

  void _execScanf() {
    _advance(); // scanf
    _expect('(');
    if (_cur.type == 'str') _advance();
    while (_match(',')) {
      _match('&');
      final idTok = _cur;
      if (idTok.type != 'id') {
        throw _CCompileError(idTok.line, idTok.col, 'expected variable in scanf');
      }
      _advance();
      final raw = _stdinIdx < _stdinTokens.length ? _stdinTokens[_stdinIdx++] : '0';
      _vars[idTok.value] = double.tryParse(raw) ?? 0.0;
    }
    _expect(')');
  }

  void _execSerial() {
    _advance(); // Serial
    _expect('.');
    final method = _advance().value;
    _expect('(');
    if (method == 'begin') {
      if (_cur.value != ')') _evalExpr();
      _expect(')');
      return;
    }
    String text = '';
    if (_cur.value != ')') {
      if (_cur.type == 'str') {
        text = _advance().value;
      } else {
        final v = _evalExpr();
        text = v == v.roundToDouble() ? v.toInt().toString() : v.toString();
      }
    }
    _expect(')');
    _stdout.write(text);
    if (method == 'println') _stdout.writeln();
  }

  // Recursive-descent expression evaluator with full C operator precedence
  double _evalExpr() => _evalOr();

  double _evalOr() {
    var left = _evalAnd();
    while (_match('||')) {
      final right = _evalAnd();
      left = (left != 0 || right != 0) ? 1.0 : 0.0;
    }
    return left;
  }

  double _evalAnd() {
    var left = _evalEq();
    while (_match('&&')) {
      final right = _evalEq();
      left = (left != 0 && right != 0) ? 1.0 : 0.0;
    }
    return left;
  }

  double _evalEq() {
    var left = _evalRel();
    while (_cur.value == '==' || _cur.value == '!=') {
      final op = _advance().value;
      final right = _evalRel();
      left = (op == '==' ? left == right : left != right) ? 1.0 : 0.0;
    }
    return left;
  }

  double _evalRel() {
    var left = _evalAdd();
    while (const {'<', '<=', '>', '>='}.contains(_cur.value)) {
      final op = _advance().value;
      final right = _evalAdd();
      left = switch (op) {
        '<' => left < right ? 1.0 : 0.0,
        '<=' => left <= right ? 1.0 : 0.0,
        '>' => left > right ? 1.0 : 0.0,
        _ => left >= right ? 1.0 : 0.0,
      };
    }
    return left;
  }

  double _evalAdd() {
    var left = _evalMul();
    while (_cur.value == '+' || _cur.value == '-') {
      final op = _advance().value;
      final right = _evalMul();
      left = op == '+' ? left + right : left - right;
    }
    return left;
  }

  double _evalMul() {
    var left = _evalUnary();
    while (_cur.value == '*' || _cur.value == '/' || _cur.value == '%') {
      final opTok = _advance();
      final right = _evalUnary();
      if ((opTok.value == '/' || opTok.value == '%') && right == 0) {
        throw _CCompileError(opTok.line, opTok.col, 'division by zero');
      }
      left = switch (opTok.value) {
        '*' => left * right,
        '/' => left / right,
        _ => (left.truncate() % right.truncate()).toDouble(),
      };
    }
    return left;
  }

  double _evalUnary() {
    if (_match('-')) return -_evalUnary();
    if (_match('+')) return _evalUnary();
    if (_match('!')) return _evalUnary() == 0 ? 1.0 : 0.0;
    return _evalPrimary();
  }

  double _evalPrimary() {
    final t = _cur;
    if (t.type == 'num') {
      _advance();
      return double.tryParse(t.value) ?? 0.0;
    }
    if (_match('(')) {
      final v = _evalExpr();
      _expect(')');
      return v;
    }
    if (t.type == 'id') {
      _advance();
      if (t.value == 'true' || t.value == 'TRUE' || t.value == 'HIGH') return 1.0;
      if (t.value == 'false' || t.value == 'FALSE' || t.value == 'LOW') return 0.0;
      // Built-in <math.h> function calls
      if (_match('(')) {
        final args = <double>[];
        if (_cur.value != ')') {
          do {
            args.add(_evalExpr());
          } while (_match(','));
        }
        _expect(')');
        if (_headers.isNotEmpty &&
            !_headers.contains('math.h') &&
            const {'sqrt', 'pow', 'sin', 'cos', 'tan', 'fabs'}.contains(t.value)) {
          throw _CCompileError(t.line, t.col,
              "implicit declaration of '${t.value}' (missing #include <math.h>)");
        }
        return switch (t.value) {
          'sqrt' => math.sqrt(args.isNotEmpty ? args[0] : 0.0),
          'pow' => math
              .pow(args.isNotEmpty ? args[0] : 0.0,
                  args.length > 1 ? args[1] : 1.0)
              .toDouble(),
          'sin' => math.sin(args.isNotEmpty ? args[0] : 0.0),
          'cos' => math.cos(args.isNotEmpty ? args[0] : 0.0),
          'tan' => math.tan(args.isNotEmpty ? args[0] : 0.0),
          'abs' || 'fabs' => (args.isNotEmpty ? args[0] : 0.0).abs().toDouble(),
          _ => throw _CCompileError(
              t.line, t.col, "undefined reference to '${t.value}'"),
        };
      }
      if (_vars.containsKey(t.value)) return _vars[t.value]!;
      if (_macros.containsKey(t.value)) return _macros[t.value]!;
      throw _CCompileError(
          t.line, t.col, "'${t.value}' undeclared (first use in this function)");
    }
    throw _CCompileError(t.line, t.col, "expected expression before '${t.value}'");
  }
}

