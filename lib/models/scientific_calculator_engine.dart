import 'dart:math' as math;
import 'math_expression_engine.dart';

/// Supported calculator modes in CloudeX Scientific Calculator (BTX v1.3.0).
enum CalculatorMode {
  basic,
  scientific,
  engineering,
  statistics,
  matrix,
  complex,
}

class CalculatorEvaluation {
  final bool isValid;
  final String displayResult;
  final double? numericValue;
  final String? secondaryReadout;
  final String? errorMessage;

  const CalculatorEvaluation({
    required this.isValid,
    required this.displayResult,
    this.numericValue,
    this.secondaryReadout,
    this.errorMessage,
  });
}

/// Safe mathematical parser & multi-mode evaluator extending [MathExpressionEngine].
/// Supports Basic, Scientific, Engineering (SI prefixes, impedance, phasors,
/// unit conversions), Statistics, 2x2 Matrix operations, and Complex Numbers.
class ScientificCalculatorEngine {
  ScientificCalculatorEngine._();

  static const Map<String, double> _siSuffixScale = {
    'G': 1e9,
    'M': 1e6,
    'k': 1e3,
    'm': 1e-3,
    'u': 1e-6,
    'µ': 1e-6,
    'n': 1e-9,
    'p': 1e-12,
  };

  static CalculatorEvaluation evaluate(
    String rawExpr, {
    CalculatorMode mode = CalculatorMode.scientific,
    bool useDegrees = true,
    double lastAns = 0,
  }) {
    final trimmed = rawExpr.trim();
    if (trimmed.isEmpty) {
      return const CalculatorEvaluation(
        isValid: false,
        displayResult: '0',
        errorMessage: 'Empty expression',
      );
    }

    try {
      switch (mode) {
        case CalculatorMode.statistics:
          return _evaluateStatistics(trimmed);
        case CalculatorMode.matrix:
          return _evaluateMatrix(trimmed);
        case CalculatorMode.complex:
          return _evaluateComplex(trimmed, useDegrees: useDegrees);
        case CalculatorMode.engineering:
          return _evaluateEngineering(trimmed,
              useDegrees: useDegrees, lastAns: lastAns);
        case CalculatorMode.basic:
        case CalculatorMode.scientific:
          return _evaluateStandard(trimmed,
              useDegrees: useDegrees, lastAns: lastAns);
      }
    } catch (e) {
      return CalculatorEvaluation(
        isValid: false,
        displayResult: 'Error',
        errorMessage: e.toString(),
      );
    }
  }

  static String formatNumber(double value) {
    if (value.isNaN || value.isInfinite) return 'Error';
    if (value.abs() < 1e-12) return '0';
    if ((value - value.roundToDouble()).abs() < 1e-9 && value.abs() < 1e12) {
      return value.round().toString();
    }
    return double.parse(value.toStringAsPrecision(10))
        .toString()
        .replaceFirst(RegExp(r'\.?0+$'), '');
  }

  static String formatEngineering(double value) {
    if (value == 0) return '0';
    final absVal = value.abs();
    const prefixes = <(double, String)>[
      (1e9, 'G'),
      (1e6, 'M'),
      (1e3, 'k'),
      (1.0, ''),
      (1e-3, 'm'),
      (1e-6, 'µ'),
      (1e-9, 'n'),
      (1e-12, 'p'),
    ];
    for (final (scale, sym) in prefixes) {
      if (absVal >= scale) {
        return '${formatNumber(value / scale)}$sym';
      }
    }
    return value.toStringAsExponential(3);
  }

  static String _expandSiPrefixes(String input) {
    return input.replaceAllMapped(
      RegExp(r'(\d+(?:\.\d+)?)([GMkmuµnp])(?![A-Za-z])'),
      (m) {
        final numPart = m.group(1)!;
        final prefix = m.group(2)!;
        final scale = _siSuffixScale[prefix];
        if (scale == null) return m.group(0)!;
        return '($numPart*$scale)';
      },
    );
  }

  /// Converts a finite decimal like 0.5 or 0.3333333 into a LaTeX fraction
  /// such as `\frac{1}{2}` or `\frac{1}{3}` for the S⇔D display toggle.
  static String? toExactFractionTex(double value, {int maxDenom = 1000}) {
    if (!value.isFinite) return null;
    if ((value - value.roundToDouble()).abs() < 1e-9) return null;
    final sign = value < 0 ? '-' : '';
    final absVal = value.abs();
    int bestNum = 0;
    int bestDen = 1;
    double bestErr = double.infinity;
    for (int d = 2; d <= maxDenom; d++) {
      final n = (absVal * d).round();
      final err = (absVal - n / d).abs();
      if (err < bestErr) {
        bestErr = err;
        bestNum = n;
        bestDen = d;
        if (err < 1e-8) break;
      }
    }
    if (bestErr > 1e-6 || bestNum == 0) return null;
    return '$sign\\frac{$bestNum}{$bestDen}';
  }

  static String _preprocessStandard(String input, double lastAns) {
    var s = input
        .replaceAll('×', '*')
        .replaceAll('÷', '/')
        .replaceAll('−', '-')
        .replaceAll('π', 'pi')
        .replaceAll('Ans', '($lastAns)')
        .replaceAll('ANS', '($lastAns)');

    // Auto-close any unclosed parentheses (like real Casio/Desmos calculators)
    final openParens = '('.allMatches(s).length;
    final closeParens = ')'.allMatches(s).length;
    if (openParens > closeParens) {
      s = s + (')' * (openParens - closeParens));
    }

    // Replace percentage like 50% -> (50/100)
    s = s.replaceAllMapped(
      RegExp(r'(\d+(?:\.\d+)?)%'),
      (m) => '(${m.group(1)}/100)',
    );

    // Replace |expr| -> abs(expr)
    s = s.replaceAllMapped(
      RegExp(r'\|([^|]+)\|'),
      (m) => 'abs(${m.group(1)})',
    );

    // Replace nCr (e.g. 5C2) and nPr (e.g. 5P2)
    s = s.replaceAllMapped(
      RegExp(r'(\d+)([CP])(\d+)'),
      (m) {
        final n = int.tryParse(m.group(1)!) ?? -1;
        final op = m.group(2)!;
        final r = int.tryParse(m.group(3)!) ?? -1;
        if (n < 0 || r < 0 || r > n || n > 20) return 'NaN';
        int fact(int k) {
          int acc = 1;
          for (int i = 2; i <= k; i++) {
            acc *= i;
          }
          return acc;
        }
        final res = op == 'P'
            ? fact(n) ~/ fact(n - r)
            : fact(n) ~/ (fact(r) * fact(n - r));
        return res.toString();
      },
    );

    // Replace cbrt(x), sinh(x), cosh(x), tanh(x)
    s = s
        .replaceAllMapped(
          RegExp(r'cbrt\(([^()]+)\)'),
          (m) => '((${m.group(1)})^(1/3))',
        )
        .replaceAllMapped(
          RegExp(r'sinh\(([^()]+)\)'),
          (m) => '((e^(${m.group(1)})-e^(-(${m.group(1)})))/2)',
        )
        .replaceAllMapped(
          RegExp(r'cosh\(([^()]+)\)'),
          (m) => '((e^(${m.group(1)})+e^(-(${m.group(1)})))/2)',
        )
        .replaceAllMapped(
          RegExp(r'tanh\(([^()]+)\)'),
          (m) =>
              '((e^(${m.group(1)})-e^(-(${m.group(1)})))/(e^(${m.group(1)})+e^(-(${m.group(1)}))))',
        );

    // Replace n! -> factorial value
    s = s.replaceAllMapped(
      RegExp(r'(\d+)!'),
      (m) {
        final n = int.tryParse(m.group(1)!) ?? -1;
        if (n < 0 || n > 20) return 'NaN';
        int acc = 1;
        for (int i = 2; i <= n; i++) {
          acc *= i;
        }
        return acc.toString();
      },
    );

    return _expandSiPrefixes(s);
  }

  static CalculatorEvaluation _evaluateStandard(
    String input, {
    required bool useDegrees,
    required double lastAns,
  }) {
    final prepared = _preprocessStandard(input, lastAns);
    final res = MathExpressionEngine.evaluate(
      prepared,
      useDegrees: useDegrees,
      variables: {'ans': lastAns},
    );
    if (!res.isValid || res.numericValue == null || res.numericValue!.isNaN) {
      return CalculatorEvaluation(
        isValid: false,
        displayResult: 'Error',
        errorMessage: res.errorMessage ?? 'Invalid expression',
      );
    }
    final v = res.numericValue!;
    return CalculatorEvaluation(
      isValid: true,
      displayResult: formatNumber(v),
      numericValue: v,
    );
  }

  static CalculatorEvaluation _evaluateEngineering(
    String input, {
    required bool useDegrees,
    required double lastAns,
  }) {
    // Support unit conversion: convert(2.5, km, m)
    final convMatch = RegExp(
      r'^convert\(\s*([-+]?\d*\.?\d+)\s*,\s*([A-Za-z°]+)\s*,\s*([A-Za-z°]+)\s*\)$',
      caseSensitive: false,
    ).firstMatch(input);
    if (convMatch != null) {
      final val = double.parse(convMatch.group(1)!);
      final from = convMatch.group(2)!;
      final to = convMatch.group(3)!;
      final converted = convertUnit(val, from, to);
      if (converted == null) {
        return const CalculatorEvaluation(
          isValid: false,
          displayResult: 'Error',
          errorMessage: 'Unsupported unit conversion',
        );
      }
      return CalculatorEvaluation(
        isValid: true,
        displayResult: formatNumber(converted),
        numericValue: converted,
        secondaryReadout: '${formatNumber(converted)} $to',
      );
    }

    // Support impedance Z(R, X) -> sqrt(R^2 + X^2)
    final zMatch = RegExp(
      r'^(?:Z|imp)\(\s*([-+]?\d*\.?\d+[GMkmuµnp]?)\s*,\s*([-+]?\d*\.?\d+[GMkmuµnp]?)\s*\)$',
      caseSensitive: false,
    ).firstMatch(input);
    if (zMatch != null) {
      final r = _evaluateStandard(zMatch.group(1)!,
          useDegrees: useDegrees, lastAns: lastAns);
      final x = _evaluateStandard(zMatch.group(2)!,
          useDegrees: useDegrees, lastAns: lastAns);
      if (r.isValid && x.isValid) {
        final mag =
            math.sqrt(math.pow(r.numericValue!, 2) + math.pow(x.numericValue!, 2));
        final angle = math.atan2(x.numericValue!, r.numericValue!) * 180 / math.pi;
        return CalculatorEvaluation(
          isValid: true,
          displayResult: formatNumber(mag),
          numericValue: mag,
          secondaryReadout: '${formatEngineering(mag)}Ω ∠ ${formatNumber(angle)}°',
        );
      }
    }

    final std = _evaluateStandard(input,
        useDegrees: useDegrees, lastAns: lastAns);
    if (!std.isValid || std.numericValue == null) return std;
    return CalculatorEvaluation(
      isValid: true,
      displayResult: std.displayResult,
      numericValue: std.numericValue,
      secondaryReadout: 'ENG: ${formatEngineering(std.numericValue!)}',
    );
  }

  static double? convertUnit(double value, String from, String to) {
    final f = from.trim();
    final t = to.trim();
    if (f == t) return value;

    const lengthToMeters = {
      'km': 1000.0,
      'm': 1.0,
      'cm': 0.01,
      'mm': 0.001,
    };
    if (lengthToMeters.containsKey(f) && lengthToMeters.containsKey(t)) {
      return value * lengthToMeters[f]! / lengthToMeters[t]!;
    }

    const powerToWatts = {
      'MW': 1e6,
      'kW': 1e3,
      'W': 1.0,
      'mW': 1e-3,
    };
    if (powerToWatts.containsKey(f) && powerToWatts.containsKey(t)) {
      return value * powerToWatts[f]! / powerToWatts[t]!;
    }

    if (f.toLowerCase() == 'deg' && t.toLowerCase() == 'rad') {
      return value * math.pi / 180.0;
    }
    if (f.toLowerCase() == 'rad' && t.toLowerCase() == 'deg') {
      return value * 180.0 / math.pi;
    }
    return null;
  }

  static CalculatorEvaluation _evaluateStatistics(String input) {
    final fnMatch = RegExp(
      r'^(mean|avg|median|stdev|std|var|sum|min|max)\(([^)]+)\)$',
      caseSensitive: false,
    ).firstMatch(input);
    final fn = (fnMatch?.group(1) ?? 'mean').toLowerCase();
    final rawList = (fnMatch?.group(2) ?? input)
        .split(RegExp(r'[,;\s]+'))
        .where((s) => s.trim().isNotEmpty)
        .toList();
    final nums = <double>[];
    for (final s in rawList) {
      final v = double.tryParse(s.trim());
      if (v == null) {
        return CalculatorEvaluation(
          isValid: false,
          displayResult: 'Error',
          errorMessage: 'Invalid number "$s" in statistics input.',
        );
      }
      nums.add(v);
    }
    if (nums.isEmpty) {
      return const CalculatorEvaluation(
        isValid: false,
        displayResult: 'Error',
        errorMessage: 'Provide at least one numeric value.',
      );
    }

    final sum = nums.reduce((a, b) => a + b);
    final mean = sum / nums.length;
    final sorted = [...nums]..sort();
    final median = sorted.length.isOdd
        ? sorted[sorted.length ~/ 2]
        : (sorted[sorted.length ~/ 2 - 1] + sorted[sorted.length ~/ 2]) / 2.0;
    final variance = nums
            .map((x) => math.pow(x - mean, 2).toDouble())
            .reduce((a, b) => a + b) /
        nums.length;
    final stdev = math.sqrt(variance);

    final double out = switch (fn) {
      'sum' => sum,
      'median' => median,
      'var' => variance,
      'stdev' || 'std' => stdev,
      'min' => sorted.first,
      'max' => sorted.last,
      _ => mean,
    };

    return CalculatorEvaluation(
      isValid: true,
      displayResult: formatNumber(out),
      numericValue: out,
      secondaryReadout:
          'n=${nums.length} · μ=${formatNumber(mean)} · σ=${formatNumber(stdev)}',
    );
  }

  static List<List<double>>? _parseMatrix2x2(String raw) {
    final m = RegExp(
      r'\[\[\s*([^,\]]+)\s*,\s*([^\]]+)\s*\]\s*,\s*\[\s*([^,\]]+)\s*,\s*([^\]]+)\s*\]\]',
    ).firstMatch(raw.trim());
    if (m == null) return null;
    final a = double.tryParse(m.group(1)!);
    final b = double.tryParse(m.group(2)!);
    final c = double.tryParse(m.group(3)!);
    final d = double.tryParse(m.group(4)!);
    if (a == null || b == null || c == null || d == null) return null;
    return [
      [a, b],
      [c, d],
    ];
  }

  static CalculatorEvaluation _evaluateMatrix(String input) {
    final detMatch =
        RegExp(r'^det\((.+)\)$', caseSensitive: false).firstMatch(input);
    if (detMatch != null) {
      final mat = _parseMatrix2x2(detMatch.group(1)!);
      if (mat == null) {
        return const CalculatorEvaluation(
          isValid: false,
          displayResult: 'Error',
          errorMessage: 'Expected 2x2 matrix e.g. det([[1,2],[3,4]])',
        );
      }
      final det = mat[0][0] * mat[1][1] - mat[0][1] * mat[1][0];
      return CalculatorEvaluation(
        isValid: true,
        displayResult: formatNumber(det),
        numericValue: det,
        secondaryReadout: 'det(A) = ${formatNumber(det)}',
      );
    }

    final trMatch =
        RegExp(r'^trace\((.+)\)$', caseSensitive: false).firstMatch(input);
    if (trMatch != null) {
      final mat = _parseMatrix2x2(trMatch.group(1)!);
      if (mat == null) {
        return const CalculatorEvaluation(
          isValid: false,
          displayResult: 'Error',
          errorMessage: 'Expected 2x2 matrix e.g. trace([[1,2],[3,4]])',
        );
      }
      final tr = mat[0][0] + mat[1][1];
      return CalculatorEvaluation(
        isValid: true,
        displayResult: formatNumber(tr),
        numericValue: tr,
        secondaryReadout: 'tr(A) = ${formatNumber(tr)}',
      );
    }

    final binMatch = RegExp(
      r'^(\[\[.+?\]\])\s*([+\-*])\s*(\[\[.+?\]\])$',
    ).firstMatch(input);
    if (binMatch != null) {
      final a = _parseMatrix2x2(binMatch.group(1)!);
      final op = binMatch.group(2)!;
      final b = _parseMatrix2x2(binMatch.group(3)!);
      if (a != null && b != null) {
        List<List<double>> res;
        if (op == '+') {
          res = [
            [a[0][0] + b[0][0], a[0][1] + b[0][1]],
            [a[1][0] + b[1][0], a[1][1] + b[1][1]],
          ];
        } else if (op == '-') {
          res = [
            [a[0][0] - b[0][0], a[0][1] - b[0][1]],
            [a[1][0] - b[1][0], a[1][1] - b[1][1]],
          ];
        } else {
          res = [
            [
              a[0][0] * b[0][0] + a[0][1] * b[1][0],
              a[0][0] * b[0][1] + a[0][1] * b[1][1],
            ],
            [
              a[1][0] * b[0][0] + a[1][1] * b[1][0],
              a[1][0] * b[0][1] + a[1][1] * b[1][1],
            ],
          ];
        }
        final formatted =
            '[[${formatNumber(res[0][0])},${formatNumber(res[0][1])}],[${formatNumber(res[1][0])},${formatNumber(res[1][1])}]]';
        return CalculatorEvaluation(
          isValid: true,
          displayResult: formatted,
        );
      }
    }

    return const CalculatorEvaluation(
      isValid: false,
      displayResult: 'Error',
      errorMessage: 'Use det([[a,b],[c,d]]), trace(...), or A + B / A * B',
    );
  }

  static ({double re, double im})? _parseComplex(String raw) {
    final s = raw.replaceAll(' ', '');
    if (s.isEmpty) return null;
    // Pure real
    final pureReal = double.tryParse(s);
    if (pureReal != null) return (re: pureReal, im: 0.0);
    // Pure imaginary e.g. 4i, -2i, i
    final pureImMatch = RegExp(r'^([-+]?\d*(?:\.\d+)?)i$').firstMatch(s);
    if (pureImMatch != null) {
      final coef = pureImMatch.group(1)!;
      final im = (coef.isEmpty || coef == '+')
          ? 1.0
          : (coef == '-')
              ? -1.0
              : double.parse(coef);
      return (re: 0.0, im: im);
    }
    // a+bi or a-bi
    final fullMatch =
        RegExp(r'^([-+]?\d+(?:\.\d+)?)([-+]\d*(?:\.\d+)?)i$').firstMatch(s);
    if (fullMatch == null) return null;
    final re = double.parse(fullMatch.group(1)!);
    final imStr = fullMatch.group(2)!;
    final im = imStr == '+'
        ? 1.0
        : (imStr == '-' ? -1.0 : double.parse(imStr));
    return (re: re, im: im);
  }

  static String _formatComplex(double re, double im) {
    if (im.abs() < 1e-9) return formatNumber(re);
    if (re.abs() < 1e-9) return '${formatNumber(im)}i';
    final sign = im >= 0 ? ' + ' : ' - ';
    return '${formatNumber(re)}$sign${formatNumber(im.abs())}i';
  }

  static CalculatorEvaluation _evaluateComplex(
    String input, {
    required bool useDegrees,
  }) {
    final absMatch =
        RegExp(r'^abs\(([^)]+)\)$', caseSensitive: false).firstMatch(input);
    if (absMatch != null) {
      final c = _parseComplex(absMatch.group(1)!);
      if (c != null) {
        final mag = math.sqrt(c.re * c.re + c.im * c.im);
        final angle = math.atan2(c.im, c.re) * (useDegrees ? 180 / math.pi : 1);
        return CalculatorEvaluation(
          isValid: true,
          displayResult: formatNumber(mag),
          numericValue: mag,
          secondaryReadout:
              '∠ ${formatNumber(angle)}${useDegrees ? '°' : ' rad'}',
        );
      }
    }

    final binMatch = RegExp(
      r'^\(([^)]+)\)\s*([+\-*/×÷])\s*\(([^)]+)\)$',
    ).firstMatch(input);
    if (binMatch != null) {
      final a = _parseComplex(binMatch.group(1)!);
      final op = binMatch.group(2)!;
      final b = _parseComplex(binMatch.group(3)!);
      if (a != null && b != null) {
        double re = 0;
        double im = 0;
        if (op == '+') {
          re = a.re + b.re;
          im = a.im + b.im;
        } else if (op == '-') {
          re = a.re - b.re;
          im = a.im - b.im;
        } else if (op == '*' || op == '×') {
          re = a.re * b.re - a.im * b.im;
          im = a.re * b.im + a.im * b.re;
        } else {
          final denom = b.re * b.re + b.im * b.im;
          if (denom == 0) {
            return const CalculatorEvaluation(
              isValid: false,
              displayResult: 'Error',
              errorMessage: 'Division by zero complex number',
            );
          }
          re = (a.re * b.re + a.im * b.im) / denom;
          im = (a.im * b.re - a.re * b.im) / denom;
        }
        final mag = math.sqrt(re * re + im * im);
        final angle = math.atan2(im, re) * (useDegrees ? 180 / math.pi : 1);
        return CalculatorEvaluation(
          isValid: true,
          displayResult: _formatComplex(re, im),
          numericValue: im.abs() < 1e-9 ? re : mag,
          secondaryReadout:
              '|z|=${formatNumber(mag)} ∠ ${formatNumber(angle)}${useDegrees ? '°' : ' rad'}',
        );
      }
    }

    final single = _parseComplex(input);
    if (single != null) {
      final mag = math.sqrt(single.re * single.re + single.im * single.im);
      final angle =
          math.atan2(single.im, single.re) * (useDegrees ? 180 / math.pi : 1);
      return CalculatorEvaluation(
        isValid: true,
        displayResult: _formatComplex(single.re, single.im),
        numericValue: single.im.abs() < 1e-9 ? single.re : mag,
        secondaryReadout:
            '|z|=${formatNumber(mag)} ∠ ${formatNumber(angle)}${useDegrees ? '°' : ' rad'}',
      );
    }

    return const CalculatorEvaluation(
      isValid: false,
      displayResult: 'Error',
      errorMessage: 'Use e.g. (3+4i) + (1-2i) or abs(3+4i)',
    );
  }
}

/// Pure-Dart mathematical solvers powering the 12-App Pro Scientific Calculator
/// (SPM Math/Add Math -> STPM/Matriculation -> Diploma -> Degree -> Master's).
class ProCalcSolvers {
  ProCalcSolvers._();

  static String fmt(double v) => ScientificCalculatorEngine.formatNumber(v);

  /// Error function erf(x) via Abramowitz & Stegun 7.1.26 (|err| < 1.5e-7).
  static double erf(double x) {
    final sign = x < 0 ? -1.0 : 1.0;
    final ax = x.abs();
    const a1 = 0.254829592;
    const a2 = -0.284496736;
    const a3 = 1.421413741;
    const a4 = -1.453152027;
    const a5 = 1.061405429;
    const p = 0.3275911;
    final t = 1.0 / (1.0 + p * ax);
    final y = 1.0 -
        (((((a5 * t + a4) * t) + a3) * t + a2) * t + a1) *
            t *
            math.exp(-ax * ax);
    return sign * y;
  }

  static double normalPdf(double x, double mu, double sigma) {
    if (sigma <= 0) return 0;
    final z = (x - mu) / sigma;
    return math.exp(-0.5 * z * z) / (sigma * math.sqrt(2 * math.pi));
  }

  static double normalCdf(double x, double mu, double sigma) {
    if (sigma <= 0) return 0;
    return 0.5 * (1.0 + erf((x - mu) / (sigma * math.sqrt2)));
  }

  static double _logGamma(int n) {
    double s = 0;
    for (int i = 2; i <= n; i++) {
      s += math.log(i);
    }
    return s;
  }

  static double binomialPmf(int k, int n, double p) {
    if (k < 0 || k > n || p < 0 || p > 1) return 0;
    if (p == 0) return k == 0 ? 1 : 0;
    if (p == 1) return k == n ? 1 : 0;
    final logC = _logGamma(n) - _logGamma(k) - _logGamma(n - k);
    return math.exp(logC + k * math.log(p) + (n - k) * math.log(1 - p));
  }

  static double binomialCdf(int k, int n, double p) {
    double sum = 0;
    for (int i = 0; i <= k && i <= n; i++) {
      sum += binomialPmf(i, n, p);
    }
    return sum.clamp(0.0, 1.0);
  }

  static double poissonPmf(int k, double lambda) {
    if (k < 0 || lambda <= 0) return 0;
    return math.exp(-lambda + k * math.log(lambda) - _logGamma(k));
  }

  static double poissonCdf(int k, double lambda) {
    double sum = 0;
    for (int i = 0; i <= k; i++) {
      sum += poissonPmf(i, lambda);
    }
    return sum.clamp(0.0, 1.0);
  }

  /// 3x3 determinant from row-major 9-element list.
  static double det3x3(List<double> m) {
    return m[0] * (m[4] * m[8] - m[5] * m[7]) -
        m[1] * (m[3] * m[8] - m[5] * m[6]) +
        m[2] * (m[3] * m[7] - m[4] * m[6]);
  }

  /// 3x3 inverse via adjugate / determinant; returns null if singular.
  static List<double>? inv3x3(List<double> m) {
    final det = det3x3(m);
    if (det.abs() < 1e-12) return null;
    final invDet = 1.0 / det;
    return [
      (m[4] * m[8] - m[5] * m[7]) * invDet,
      (m[2] * m[7] - m[1] * m[8]) * invDet,
      (m[1] * m[5] - m[2] * m[4]) * invDet,
      (m[5] * m[6] - m[3] * m[8]) * invDet,
      (m[0] * m[8] - m[2] * m[6]) * invDet,
      (m[2] * m[3] - m[0] * m[5]) * invDet,
      (m[3] * m[7] - m[4] * m[6]) * invDet,
      (m[1] * m[6] - m[0] * m[7]) * invDet,
      (m[0] * m[4] - m[1] * m[3]) * invDet,
    ];
  }

  /// Solves ax^3 + bx^2 + cx + d = 0 (returns KaTeX string + insert text).
  static ({String tex, String insertText}) solveCubic(
    double a,
    double b,
    double c,
    double d,
  ) {
    if (a.abs() < 1e-12) {
      return (tex: r'\text{Use Quadratic } (a=0)', insertText: '0');
    }
    final b1 = b / a;
    final c1 = c / a;
    final d1 = d / a;
    final p = c1 - b1 * b1 / 3.0;
    final q = 2.0 * b1 * b1 * b1 / 27.0 - b1 * c1 / 3.0 + d1;
    final disc = (q * q) / 4.0 + (p * p * p) / 27.0;
    final shift = -b1 / 3.0;

    double cbrtSigned(double v) =>
        v >= 0 ? math.pow(v, 1.0 / 3.0).toDouble() : -math.pow(-v, 1.0 / 3.0).toDouble();

    if (disc > 1e-10) {
      final sq = math.sqrt(disc);
      final u = cbrtSigned(-q / 2.0 + sq);
      final v = cbrtSigned(-q / 2.0 - sq);
      final r1 = u + v + shift;
      final re = -(u + v) / 2.0 + shift;
      final im = (u - v).abs() * math.sqrt(3) / 2.0;
      return (
        tex: 'x_1=${fmt(r1)},\\; x_{2,3}=${fmt(re)}\\pm${fmt(im)}i',
        insertText: fmt(r1),
      );
    } else if (disc.abs() <= 1e-10) {
      final u = cbrtSigned(-q / 2.0);
      final r1 = 2 * u + shift;
      final r2 = -u + shift;
      return (
        tex: 'x_1=${fmt(r1)},\\; x_2=${fmt(r2)}',
        insertText: '${fmt(r1)}, ${fmt(r2)}',
      );
    } else {
      final r = math.sqrt((-p * p * p) / 27.0);
      final phi = math.acos((-q / (2.0 * r)).clamp(-1.0, 1.0));
      final m = 2.0 * math.pow(r, 1.0 / 3.0).toDouble();
      final x1 = m * math.cos(phi / 3.0) + shift;
      final x2 = m * math.cos((phi + 2 * math.pi) / 3.0) + shift;
      final x3 = m * math.cos((phi + 4 * math.pi) / 3.0) + shift;
      final roots = [x1, x2, x3]..sort();
      return (
        tex: 'x_1=${fmt(roots[0])},\\; x_2=${fmt(roots[1])},\\; x_3=${fmt(roots[2])}',
        insertText: '${fmt(roots[0])}, ${fmt(roots[1])}, ${fmt(roots[2])}',
      );
    }
  }

  /// Solves quadratic inequality ax^2 + bx + c [op] 0 where op in {>, >=, <, <=}.
  static ({String tex, String insertText}) solveQuadraticInequality(
    double a,
    double b,
    double c,
    String op,
  ) {
    if (a.abs() < 1e-12) {
      return (tex: r'a \neq 0 \text{ required}', insertText: '');
    }
    final strict = op == '>' || op == '<';
    final greater = op == '>' || op == '>=';
    final wantSameSignAsA = (a > 0) == greater;
    final lt = strict ? '<' : r'\le';
    final gt = strict ? '>' : r'\ge';
    final disc = b * b - 4 * a * c;

    if (disc < -1e-12) {
      return wantSameSignAsA
          ? (tex: r'x \in \mathbb{R} \text{ (All real)}', insertText: 'All real')
          : (tex: r'\text{No real solution } (\varnothing)', insertText: 'No solution');
    }
    if (disc.abs() <= 1e-12) {
      final r = fmt(-b / (2 * a));
      if (wantSameSignAsA) {
        return strict
            ? (tex: 'x \\neq $r', insertText: 'x != $r')
            : (tex: r'x \in \mathbb{R}', insertText: 'All real');
      } else {
        return strict
            ? (tex: r'\varnothing', insertText: 'No solution')
            : (tex: 'x = $r', insertText: 'x = $r');
      }
    }
    final s1 = (-b - math.sqrt(disc)) / (2 * a);
    final s2 = (-b + math.sqrt(disc)) / (2 * a);
    final lo = fmt(math.min(s1, s2));
    final hi = fmt(math.max(s1, s2));
    if (wantSameSignAsA) {
      return (
        tex: 'x $lt $lo \\;\\text{ or }\\; x $gt $hi',
        insertText: 'x ${strict ? '<' : '<='} $lo or x ${strict ? '>' : '>='} $hi',
      );
    } else {
      return (
        tex: '$lo $lt x $lt $hi',
        insertText: '$lo ${strict ? '<' : '<='} x ${strict ? '<' : '<='} $hi',
      );
    }
  }

  /// Unit converter across 6 Science & Engineering categories.
  static double convertUnit(double val, String category, String from, String to) {
    if (from == to) return val;
    if (category == 'Temp') {
      double cVal = from == '°C'
          ? val
          : (from == '°F' ? (val - 32) * 5 / 9 : val - 273.15);
      return to == '°C'
          ? cVal
          : (to == '°F' ? cVal * 9 / 5 + 32 : cVal + 273.15);
    }
    const tables = <String, Map<String, double>>{
      'Length': {'mm': 1e-3, 'cm': 1e-2, 'm': 1.0, 'km': 1e3, 'in': 0.0254, 'ft': 0.3048},
      'Mass': {'mg': 1e-6, 'g': 1e-3, 'kg': 1.0, 'lb': 0.45359237, 'oz': 0.0283495},
      'Energy': {'J': 1.0, 'kJ': 1e3, 'cal': 4.184, 'kWh': 3.6e6, 'eV': 1.602176634e-19},
      'Pressure': {'Pa': 1.0, 'kPa': 1e3, 'bar': 1e5, 'atm': 101325.0, 'psi': 6894.757},
      'Data': {'B': 1.0, 'KB': 1024.0, 'MB': 1048576.0, 'GB': 1073741824.0},
    };
    final tbl = tables[category];
    if (tbl == null || !tbl.containsKey(from) || !tbl.containsKey(to)) return val;
    return val * tbl[from]! / tbl[to]!;
  }
}

