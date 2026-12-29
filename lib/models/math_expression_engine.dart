import 'dart:math' as math;

/// Result of parsing and evaluating a mathematical expression or unit-aware answer.
class MathEvalResult {
  final bool isValid;
  final double? numericValue;
  final String? normalizedUnit;
  final String? errorMessage;

  const MathEvalResult({
    required this.isValid,
    this.numericValue,
    this.normalizedUnit,
    this.errorMessage,
  });
}

/// Real recursive-descent mathematical expression parser & evaluator.
/// Powers both the Scientific Calculator (Part 5) and Mathematical Answer
/// equivalence grading (Part 6B: e.g. 2/4 == 0.5 == 1/2, SI units, sci notation).
class MathExpressionEngine {
  MathExpressionEngine._();

  static const Map<String, double> _siPrefixes = {
    'G': 1e9,
    'M': 1e6,
    'k': 1e3,
    'c': 1e-2,
    'm': 1e-3,
    'u': 1e-6,
    'µ': 1e-6,
    'μ': 1e-6,
    'n': 1e-9,
    'p': 1e-12,
  };

  /// Evaluates a math expression string (e.g. `2/4 + sqrt(9)`, `sin(30)`).
  static MathEvalResult evaluate(
    String rawInput, {
    bool useDegrees = true,
    Map<String, double> variables = const {},
  }) {
    final cleaned = _normalizeExpression(rawInput);
    if (cleaned.isEmpty) {
      return const MathEvalResult(
        isValid: false,
        errorMessage: 'Empty expression',
      );
    }
    try {
      final parser = _ExprParser(
        cleaned,
        useDegrees: useDegrees,
        variables: variables,
      );
      final value = parser.parseExpression();
      if (!parser.isAtEnd) {
        return MathEvalResult(
          isValid: false,
          errorMessage: 'Unexpected token near "${parser.remaining}"',
        );
      }
      if (value.isNaN || value.isInfinite) {
        return const MathEvalResult(
          isValid: false,
          errorMessage: 'Result is undefined or infinite (division by zero)',
        );
      }
      return MathEvalResult(isValid: true, numericValue: value);
    } catch (e) {
      return MathEvalResult(
        isValid: false,
        errorMessage: e.toString().replaceFirst('FormatException: ', ''),
      );
    }
  }

  /// Checks whether [studentRaw] is mathematically equivalent to [expectedRaw]
  /// within [tolerance], optionally converting SI units (e.g. `2500 mV` == `2.5 V`).
  static bool areEquivalent(
    String studentRaw,
    String expectedRaw, {
    double tolerance = 1e-4,
    String? expectedUnit,
    String? studentUnit,
    int? significantFigures,
    bool useDegrees = true,
  }) {
    final sParsed = _splitNumberAndUnit(studentRaw);
    final eParsed = _splitNumberAndUnit(expectedRaw);

    final sExpr = sParsed.$1;
    final eExpr = eParsed.$1;
    final sUnit = (studentUnit?.trim().isNotEmpty == true)
        ? studentUnit!.trim()
        : sParsed.$2;
    final eUnit = (expectedUnit?.trim().isNotEmpty == true)
        ? expectedUnit!.trim()
        : eParsed.$2;

    final sEval = evaluate(sExpr, useDegrees: useDegrees);
    final eEval = evaluate(eExpr, useDegrees: useDegrees);
    if (!sEval.isValid || !eEval.isValid) return false;

    double sVal = sEval.numericValue!;
    double eVal = eEval.numericValue!;

    if (eUnit.isNotEmpty || sUnit.isNotEmpty) {
      final converted = convertUnitIfCompatible(sVal, sUnit, eUnit);
      if (converted == null) return false;
      sVal = converted;
    }

    if (significantFigures != null && significantFigures > 0) {
      sVal = roundToSigFigs(sVal, significantFigures);
      eVal = roundToSigFigs(eVal, significantFigures);
    }

    return (sVal - eVal).abs() <= tolerance;
  }

  /// Converts [value] from [fromUnit] to [toUnit] if both share the same base unit
  /// (e.g. `mV` -> `V`, `km` -> `m`, `mA` -> `A`, `kΩ` -> `Ω`).
  static double? convertUnitIfCompatible(
    double value,
    String fromUnit,
    String toUnit,
  ) {
    final f = fromUnit.trim();
    final t = toUnit.trim();
    if (f.isEmpty && t.isEmpty) return value;
    if (f.toLowerCase() == t.toLowerCase()) return value;
    if (f.isEmpty || t.isEmpty) return null;

    final fDecomp = _decomposeSiUnit(f);
    final tDecomp = _decomposeSiUnit(t);
    if (fDecomp.$2.toLowerCase() != tDecomp.$2.toLowerCase()) {
      return null;
    }
    return value * (fDecomp.$1 / tDecomp.$1);
  }

  static (double, String) _decomposeSiUnit(String unit) {
    if (unit.length >= 2 && _siPrefixes.containsKey(unit[0])) {
      final factor = _siPrefixes[unit[0]]!;
      return (factor, unit.substring(1));
    }
    return (1.0, unit);
  }

  static (String, String) _splitNumberAndUnit(String input) {
    final trimmed = input.trim();
    final match = RegExp(
      r'^([0-9+\-*/^().,\s×÷√πeE]+(?:\s*(?:sin|cos|tan|log|ln|sqrt|abs)\([^)]*\))?)\s*([a-zA-ZµμΩ°%]+)?$',
    ).firstMatch(trimmed);
    if (match != null) {
      return (
        (match.group(1) ?? trimmed).trim(),
        (match.group(2) ?? '').trim(),
      );
    }
    return (trimmed, '');
  }

  static double roundToSigFigs(double value, int sigFigs) {
    if (value == 0) return 0;
    final d = (math.log(value.abs()) / math.ln10).ceil();
    final power = sigFigs - d;
    final magnitude = math.pow(10, power).toDouble();
    return (value * magnitude).round() / magnitude;
  }

  static double factorial(int n) {
    if (n < 0 || n > 170) {
      throw const FormatException('Factorial out of range (0..170)');
    }
    double res = 1;
    for (int i = 2; i <= n; i++) {
      res *= i;
    }
    return res;
  }

  static double mean(List<double> values) {
    if (values.isEmpty) return 0;
    return values.reduce((a, b) => a + b) / values.length;
  }

  static double standardDeviation(List<double> values) {
    if (values.length < 2) return 0;
    final m = mean(values);
    final sumSq = values.fold<double>(
        0.0, (acc, v) => acc + math.pow(v - m, 2).toDouble());
    return math.sqrt(sumSq / values.length);
  }

  static double numericalDerivative(
    String expr,
    String variable,
    double atX, {
    bool useDegrees = false,
  }) {
    const h = 1e-5;
    final fPlus = evaluate(expr,
            useDegrees: useDegrees, variables: {variable: atX + h})
        .numericValue;
    final fMinus = evaluate(expr,
            useDegrees: useDegrees, variables: {variable: atX - h})
        .numericValue;
    if (fPlus == null || fMinus == null) {
      throw const FormatException('Cannot differentiate expression');
    }
    return (fPlus - fMinus) / (2 * h);
  }

  static double numericalIntegral(
    String expr,
    String variable,
    double a,
    double b, {
    int steps = 100,
    bool useDegrees = false,
  }) {
    final h = (b - a) / steps;
    double sum = 0.5 *
        ((evaluate(expr, useDegrees: useDegrees, variables: {variable: a})
                    .numericValue ??
                0) +
            (evaluate(expr, useDegrees: useDegrees, variables: {variable: b})
                    .numericValue ??
                0));
    for (int i = 1; i < steps; i++) {
      final x = a + i * h;
      sum += evaluate(expr, useDegrees: useDegrees, variables: {variable: x})
              .numericValue ??
          0;
    }
    return sum * h;
  }

  static double determinant2x2(List<List<double>> m) =>
      m[0][0] * m[1][1] - m[0][1] * m[1][0];

  static String _normalizeExpression(String raw) {
    var s = raw.trim();
    // Handle mixed fractions like "1 1/2" -> "(1 + 1/2)"
    s = s.replaceAllMapped(
      RegExp(r'(\d+)\s+(\d+)/(\d+)'),
      (m) => '(${m[1]}+${m[2]}/${m[3]})',
    );
    // Handle LaTeX-style \frac{a}{b} -> ((a)/(b))
    s = s.replaceAllMapped(
      RegExp(r'\\frac\{([^}]+)\}\{([^}]+)\}'),
      (m) => '((${m[1]})/(${m[2]}))',
    );
    s = s.replaceAllMapped(
      RegExp(r'\\sqrt\{([^}]+)\}'),
      (m) => 'sqrt(${m[1]})',
    );
    return s
        .replaceAll('×10^', '*10^')
        .replaceAll('x10^', '*10^')
        .replaceAll('×', '*')
        .replaceAll('÷', '/')
        .replaceAll('−', '-')
        .replaceAll('π', 'pi')
        .replaceAll('°', '')
        .replaceAll('√(', 'sqrt(')
        .replaceAll('√', 'sqrt')
        .replaceAll('²', '^2')
        .replaceAll('³', '^3')
        .replaceAll('sin⁻¹', 'asin')
        .replaceAll('cos⁻¹', 'acos')
        .replaceAll('tan⁻¹', 'atan')
        .replaceAll('{', '(')
        .replaceAll('}', ')')
        .replaceAll('[', '(')
        .replaceAll(']', ')')
        .replaceAll(',', '');
  }
}

class _ExprParser {
  final String input;
  final bool useDegrees;
  final Map<String, double> variables;
  int _pos = 0;

  _ExprParser(
    this.input, {
    required this.useDegrees,
    required this.variables,
  });

  bool get isAtEnd {
    _skipWs();
    return _pos >= input.length;
  }

  String get remaining => input.substring(_pos);

  void _skipWs() {
    while (_pos < input.length && input[_pos].trim().isEmpty) {
      _pos++;
    }
  }

  double parseExpression() {
    var left = parseTerm();
    while (true) {
      _skipWs();
      if (_pos < input.length && input[_pos] == '+') {
        _pos++;
        left += parseTerm();
      } else if (_pos < input.length && input[_pos] == '-') {
        _pos++;
        left -= parseTerm();
      } else {
        break;
      }
    }
    return left;
  }

  double parseTerm() {
    var left = parsePower();
    while (true) {
      _skipWs();
      if (_pos < input.length && input[_pos] == '*') {
        _pos++;
        left *= parsePower();
      } else if (_pos < input.length && input[_pos] == '/') {
        _pos++;
        final right = parsePower();
        if (right == 0) throw const FormatException('Division by zero');
        left /= right;
      } else if (_pos < input.length && input[_pos] == '%') {
        _pos++;
        final right = parsePower();
        if (right == 0) throw const FormatException('Modulo by zero');
        left %= right;
      } else {
        break;
      }
    }
    return left;
  }

  double parsePower() {
    var base = parseUnary();
    _skipWs();
    if (_pos < input.length && input[_pos] == '^') {
      _pos++;
      final exp = parsePower();
      return math.pow(base, exp).toDouble();
    }
    return base;
  }

  double parseUnary() {
    _skipWs();
    if (_pos < input.length && input[_pos] == '+') {
      _pos++;
      return parseUnary();
    }
    if (_pos < input.length && input[_pos] == '-') {
      _pos++;
      return -parseUnary();
    }
    return parsePostfix();
  }

  double parsePostfix() {
    var val = parsePrimary();
    while (true) {
      _skipWs();
      if (_pos < input.length && input[_pos] == '!') {
        _pos++;
        val = MathExpressionEngine.factorial(val.round());
      } else {
        break;
      }
    }
    return val;
  }

  double parsePrimary() {
    _skipWs();
    if (_pos >= input.length) {
      throw const FormatException('Unexpected end of expression');
    }

    final ch = input[_pos];
    if (ch == '(') {
      _pos++;
      final val = parseExpression();
      _skipWs();
      if (_pos >= input.length || input[_pos] != ')') {
        throw const FormatException('Missing closing parenthesis');
      }
      _pos++;
      return val;
    }

    if (ch == '|') {
      _pos++;
      final val = parseExpression();
      _skipWs();
      if (_pos >= input.length || input[_pos] != '|') {
        throw const FormatException('Missing closing |');
      }
      _pos++;
      return val.abs();
    }

    if (RegExp(r'[0-9.]').hasMatch(ch)) {
      final start = _pos;
      while (_pos < input.length &&
          RegExp(r'[0-9.]').hasMatch(input[_pos])) {
        _pos++;
      }
      if (_pos < input.length &&
          (input[_pos] == 'e' || input[_pos] == 'E')) {
        final expStart = _pos;
        _pos++;
        if (_pos < input.length &&
            (input[_pos] == '+' || input[_pos] == '-')) {
          _pos++;
        }
        if (_pos < input.length && RegExp(r'[0-9]').hasMatch(input[_pos])) {
          while (_pos < input.length && RegExp(r'[0-9]').hasMatch(input[_pos])) {
            _pos++;
          }
        } else {
          _pos = expStart;
        }
      }
      return double.parse(input.substring(start, _pos));
    }

    if (RegExp(r'[a-zA-Z_]').hasMatch(ch)) {
      final start = _pos;
      while (_pos < input.length &&
          RegExp(r'[a-zA-Z0-9_]').hasMatch(input[_pos])) {
        _pos++;
      }
      final ident = input.substring(start, _pos);
      final lower = ident.toLowerCase();

      if (variables.containsKey(ident)) return variables[ident]!;
      if (lower == 'pi') return math.pi;
      if (lower == 'e') return math.e;

      _skipWs();
      if (_pos < input.length && input[_pos] == '(') {
        _pos++;
        final arg = parseExpression();
        _skipWs();
        if (_pos >= input.length || input[_pos] != ')') {
          throw FormatException('Missing ) after $ident(');
        }
        _pos++;
        return _evalFunc(lower, arg);
      }

      throw FormatException('Unknown symbol "$ident"');
    }

    throw FormatException('Unexpected character "$ch"');
  }

  double _evalFunc(String name, double arg) {
    final rad = useDegrees ? arg * math.pi / 180.0 : arg;
    switch (name) {
      case 'sin':
        return math.sin(rad);
      case 'cos':
        return math.cos(rad);
      case 'tan':
        return math.tan(rad);
      case 'asin':
        final v = math.asin(arg);
        return useDegrees ? v * 180.0 / math.pi : v;
      case 'acos':
        final v = math.acos(arg);
        return useDegrees ? v * 180.0 / math.pi : v;
      case 'atan':
        final v = math.atan(arg);
        return useDegrees ? v * 180.0 / math.pi : v;
      case 'sqrt':
        if (arg < 0) throw const FormatException('Square root of negative');
        return math.sqrt(arg);
      case 'abs':
        return arg.abs();
      case 'ln':
        if (arg <= 0) throw const FormatException('ln domain error');
        return math.log(arg);
      case 'log':
        if (arg <= 0) throw const FormatException('log domain error');
        return math.log(arg) / math.ln10;
      case 'log2':
        if (arg <= 0) throw const FormatException('log2 domain error');
        return math.log(arg) / math.ln2;
      case 'sinh':
        return (math.exp(arg) - math.exp(-arg)) / 2.0;
      case 'cosh':
        return (math.exp(arg) + math.exp(-arg)) / 2.0;
      case 'tanh':
        final ep = math.exp(arg);
        final em = math.exp(-arg);
        return (ep - em) / (ep + em);
      default:
        throw FormatException('Unknown function "$name"');
    }
  }
}

