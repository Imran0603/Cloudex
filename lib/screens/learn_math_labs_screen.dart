import 'dart:math' as math;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/learn_design_system.dart';
import '../widgets/tactile_quiz_kit.dart';

/// Native Flutter Math & Engineering Interactive Workspaces (Stitch 62-77).
/// Includes Complex Number Calculator + Argand Diagram, Matrix 2x2 Calculator,
/// Function Graphing Plotter, Vector 2D/3D Calculator, Engineering Unit Converter,
/// Statistics & Probability, Simultaneous Equation Solver, and Electrical Formula Solver.
class LearnMathLabsScreen extends StatefulWidget {
  final int initialTab;

  const LearnMathLabsScreen({super.key, this.initialTab = 0});

  @override
  State<LearnMathLabsScreen> createState() => _LearnMathLabsScreenState();
}

class _LearnMathLabsScreenState extends State<LearnMathLabsScreen> {
  late int _tabIndex;

  // 1. Complex Numbers State
  double _z1Re = 3, _z1Im = 4, _z2Re = 1, _z2Im = -2;
  int _complexOp = 0; // 0:+, 1:-, 2:*, 3:/

  // 2. Matrix 2x2 State
  double _mA11 = 2, _mA12 = 1, _mA21 = 4, _mA22 = 3;
  double _mB11 = 1, _mB12 = 0, _mB21 = 2, _mB22 = 5;
  int _matrixOp = 0; // 0: A+B, 1: A*B, 2: det/inv A

  // 3. Graphing State
  int _graphFn = 0; // 0: a*x^2+b*x+c, 1: a*sin(b*x)+c, 2: a*cos(b*x)+c
  double _gA = 1.0, _gB = 1.0, _gC = 0.0;

  // 4. Vector 3D State
  double _v1x = 3, _v1y = 4, _v1z = 0;
  double _v2x = 1, _v2y = 2, _v2z = 2;

  // 5. Unit Converter State
  int _unitCat = 0; // 0: Length, 1: Data, 2: Temperature, 3: Pressure
  double _unitVal = 100;

  // 6. Statistics State
  final TextEditingController _statsCtrl =
      TextEditingController(text: '12, 15, 18, 20, 22, 25, 28');

  // 7. Electrical & Ohm's Law State
  double _volt = 12.0, _r1 = 100.0, _r2 = 220.0;
  bool _parallel = false;

  static const _tabs = [
    (label: 'Nombor Kompleks', icon: CupertinoIcons.compass),
    (label: 'Matriks 2x2', icon: CupertinoIcons.square_grid_2x2),
    (label: 'Plot Graf', icon: CupertinoIcons.graph_square),
    (label: 'Vektor 3D', icon: CupertinoIcons.arrow_up_right_square),
    (label: 'Penukar Unit', icon: CupertinoIcons.arrow_right_arrow_left),
    (label: 'Statistik', icon: CupertinoIcons.chart_bar_alt_fill),
    (label: 'Litar Elektrik', icon: CupertinoIcons.bolt_circle),
  ];

  @override
  void initState() {
    super.initState();
    _tabIndex = widget.initialTab.clamp(0, _tabs.length - 1);
  }

  @override
  void dispose() {
    _statsCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final isDark = c.isDark;
    final topPad = MediaQuery.paddingOf(context).top;

    return Scaffold(
      backgroundColor: isDark ? c.background : const Color(0xFFFBF9F8),
      body: Column(
        children: [
          // Tactile Sticky Header
          Container(
            padding: EdgeInsets.fromLTRB(16, topPad + 10, 16, 12),
            decoration: BoxDecoration(
              color: isDark ? c.surface : Colors.white,
              border: Border(
                bottom: BorderSide(color: TactilePalette.cardBorder(isDark)),
              ),
            ),
            child: Row(
              children: [
                TactileIconButton3D(
                  icon: CupertinoIcons.xmark,
                  isDark: isDark,
                  onTap: () => Navigator.of(context).pop(),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Makmal Matematik & Kejuruteraan',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                          color: c.textPrimary,
                        ),
                      ),
                      Text(
                        'Stitch Workspace 62-77 • Native Flutter',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: TactilePalette.pillFg(isDark),
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF3A2D0C) : TactilePalette.duoAmberBg,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '+25 XP',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w900,
                      color: isDark
                          ? const Color(0xFFFDE68A)
                          : TactilePalette.duoAmberText,
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Horizontal Lab Selector Pills
          SizedBox(
            height: 54,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              itemCount: _tabs.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, i) {
                final active = _tabIndex == i;
                return GestureDetector(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _tabIndex = i);
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 140),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                    decoration: BoxDecoration(
                      color: active
                          ? TactilePalette.duoGreen
                          : TactilePalette.cardBg(isDark),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: active
                            ? TactilePalette.duoGreenBorder
                            : TactilePalette.cardBorder(isDark),
                        width: 1.8,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: active
                              ? TactilePalette.duoGreenBorder
                              : TactilePalette.cardShadowLip(isDark),
                          offset: const Offset(0, 3),
                          blurRadius: 0,
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _tabs[i].icon,
                          size: 15,
                          color: active ? Colors.white : TactilePalette.pillFg(isDark),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          _tabs[i].label,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: active ? Colors.white : c.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),

          // Active Lab Workspace
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              physics: const BouncingScrollPhysics(),
              children: [
                if (_tabIndex == 0) _buildComplexLab(c, isDark),
                if (_tabIndex == 1) _buildMatrixLab(c, isDark),
                if (_tabIndex == 2) _buildGraphLab(c, isDark),
                if (_tabIndex == 3) _buildVectorLab(c, isDark),
                if (_tabIndex == 4) _buildUnitLab(c, isDark),
                if (_tabIndex == 5) _buildStatsLab(c, isDark),
                if (_tabIndex == 6) _buildElectricalLab(c, isDark),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // 1. Complex Numbers + Live Argand Diagram (Stitch #70)
  Widget _buildComplexLab(LearnColors c, bool isDark) {
    double resRe = 0, resIm = 0;
    final ops = ['+', '-', 'x', '/'];
    if (_complexOp == 0) {
      resRe = _z1Re + _z2Re;
      resIm = _z1Im + _z2Im;
    } else if (_complexOp == 1) {
      resRe = _z1Re - _z2Re;
      resIm = _z1Im - _z2Im;
    } else if (_complexOp == 2) {
      resRe = _z1Re * _z2Re - _z1Im * _z2Im;
      resIm = _z1Re * _z2Im + _z1Im * _z2Re;
    } else {
      final denom = (_z2Re * _z2Re + _z2Im * _z2Im);
      if (denom != 0) {
        resRe = (_z1Re * _z2Re + _z1Im * _z2Im) / denom;
        resIm = (_z1Im * _z2Re - _z1Re * _z2Im) / denom;
      }
    }
    final mod = math.sqrt(resRe * resRe + resIm * resIm);
    final argRad = math.atan2(resIm, resRe);
    final argDeg = argRad * 180 / math.pi;

    String fmtC(double r, double im) {
      final sign = im >= 0 ? '+' : '-';
      return '${r.toStringAsFixed(2)} $sign ${im.abs().toStringAsFixed(2)}i';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TactileTopicXpBanner(
          topicLabel: 'Matematik Lanjutan • Nombor Kompleks',
          xpAmount: 25,
          isDark: isDark,
          topicIcon: CupertinoIcons.compass,
        ),
        const SizedBox(height: 12),
        Tactile3DCard(
          isDark: isDark,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('1. Masukan Nilai',
                  style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: c.textPrimary)),
              const SizedBox(height: 8),
              _sliderRow('z1 Real (a)', _z1Re, -8, 8, (v) => setState(() => _z1Re = v), c),
              _sliderRow('z1 Imag (b)', _z1Im, -8, 8, (v) => setState(() => _z1Im = v), c),
              _sliderRow('z2 Real (c)', _z2Re, -8, 8, (v) => setState(() => _z2Re = v), c),
              _sliderRow('z2 Imag (d)', _z2Im, -8, 8, (v) => setState(() => _z2Im = v), c),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Tactile3DCard(
          isDark: isDark,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('2. Pilih Operasi',
                  style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: c.textPrimary)),
              const SizedBox(height: 10),
              Row(
                children: List.generate(4, (i) {
                  final sel = _complexOp == i;
                  return Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(right: i < 3 ? 8 : 0),
                      child: Tactile3DButton(
                        label: ops[i],
                        height: 44,
                        backgroundColor: sel
                            ? TactilePalette.duoBlue
                            : TactilePalette.cardBg(isDark),
                        borderColor: sel
                            ? TactilePalette.duoBlueBorder
                            : TactilePalette.cardBorder(isDark),
                        textColor: sel ? Colors.white : c.textPrimary,
                        onPressed: () => setState(() => _complexOp = i),
                      ),
                    ),
                  );
                }),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Tactile3DCard(
          isDark: isDark,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('3. Rajah Argand (Langsung)',
                  style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: c.textPrimary)),
              const SizedBox(height: 10),
              SizedBox(
                height: 210,
                width: double.infinity,
                child: CustomPaint(
                  painter: _ArgandPainter(
                    z1Re: _z1Re,
                    z1Im: _z1Im,
                    z2Re: _z2Re,
                    z2Im: _z2Im,
                    resRe: resRe,
                    resIm: resIm,
                    isDark: isDark,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Tactile3DCard(
          isDark: isDark,
          backgroundColor: TactilePalette.correctBg(isDark),
          borderColor: TactilePalette.duoGreen,
          shadowColor: TactilePalette.duoGreenBorder,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('4. Hasil Pengiraan & Penukaran Bentuk',
                  style: TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 14,
                      color: TactilePalette.correctFg(isDark))),
              const SizedBox(height: 8),
              Text('Kartesian: z = ${fmtC(resRe, resIm)}',
                  style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17, color: c.textPrimary)),
              const SizedBox(height: 4),
              Text(
                'Modulus |z| = ${mod.toStringAsFixed(3)}   •   Argumen = ${argDeg.toStringAsFixed(1)} deg',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: c.textSecondary),
              ),
              const SizedBox(height: 4),
              Text(
                'Polar: ${mod.toStringAsFixed(2)}(cos ${argDeg.toStringAsFixed(1)} + i sin ${argDeg.toStringAsFixed(1)})',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: c.textSecondary),
              ),
              Text(
                'Eksponen: ${mod.toStringAsFixed(2)} * e^(${argRad.toStringAsFixed(2)}i)',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: c.textSecondary),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // 2. Matrix 2x2 Calculator (Stitch #64)
  Widget _buildMatrixLab(LearnColors c, bool isDark) {
    final detA = _mA11 * _mA22 - _mA12 * _mA21;
    final r11 = _matrixOp == 0
        ? _mA11 + _mB11
        : _matrixOp == 1
            ? _mA11 * _mB11 + _mA12 * _mB21
            : (detA != 0 ? _mA22 / detA : 0.0);
    final r12 = _matrixOp == 0
        ? _mA12 + _mB12
        : _matrixOp == 1
            ? _mA11 * _mB12 + _mA12 * _mB22
            : (detA != 0 ? -_mA12 / detA : 0.0);
    final r21 = _matrixOp == 0
        ? _mA21 + _mB21
        : _matrixOp == 1
            ? _mA21 * _mB11 + _mA22 * _mB21
            : (detA != 0 ? -_mA21 / detA : 0.0);
    final r22 = _matrixOp == 0
        ? _mA22 + _mB22
        : _matrixOp == 1
            ? _mA21 * _mB12 + _mA22 * _mB22
            : (detA != 0 ? _mA11 / detA : 0.0);

    return Column(
      children: [
        Tactile3DCard(
          isDark: isDark,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Matriks A (2x2)',
                  style: TextStyle(fontWeight: FontWeight.w900, color: c.textPrimary)),
              _sliderRow('a11', _mA11, -9, 9, (v) => setState(() => _mA11 = v), c),
              _sliderRow('a12', _mA12, -9, 9, (v) => setState(() => _mA12 = v), c),
              _sliderRow('a21', _mA21, -9, 9, (v) => setState(() => _mA21 = v), c),
              _sliderRow('a22', _mA22, -9, 9, (v) => setState(() => _mA22 = v), c),
              const Divider(),
              Text('Matriks B (2x2)',
                  style: TextStyle(fontWeight: FontWeight.w900, color: c.textPrimary)),
              _sliderRow('b11', _mB11, -9, 9, (v) => setState(() => _mB11 = v), c),
              _sliderRow('b12', _mB12, -9, 9, (v) => setState(() => _mB12 = v), c),
              _sliderRow('b21', _mB21, -9, 9, (v) => setState(() => _mB21 = v), c),
              _sliderRow('b22', _mB22, -9, 9, (v) => setState(() => _mB22 = v), c),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: Tactile3DButton(
                label: 'A + B',
                height: 44,
                backgroundColor: _matrixOp == 0 ? TactilePalette.duoBlue : TactilePalette.cardBg(isDark),
                borderColor: _matrixOp == 0 ? TactilePalette.duoBlueBorder : TactilePalette.cardBorder(isDark),
                textColor: _matrixOp == 0 ? Colors.white : c.textPrimary,
                onPressed: () => setState(() => _matrixOp = 0),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Tactile3DButton(
                label: 'A x B',
                height: 44,
                backgroundColor: _matrixOp == 1 ? TactilePalette.duoBlue : TactilePalette.cardBg(isDark),
                borderColor: _matrixOp == 1 ? TactilePalette.duoBlueBorder : TactilePalette.cardBorder(isDark),
                textColor: _matrixOp == 1 ? Colors.white : c.textPrimary,
                onPressed: () => setState(() => _matrixOp = 1),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Tactile3DButton(
                label: 'A^-1',
                height: 44,
                backgroundColor: _matrixOp == 2 ? TactilePalette.duoBlue : TactilePalette.cardBg(isDark),
                borderColor: _matrixOp == 2 ? TactilePalette.duoBlueBorder : TactilePalette.cardBorder(isDark),
                textColor: _matrixOp == 2 ? Colors.white : c.textPrimary,
                onPressed: () => setState(() => _matrixOp = 2),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Tactile3DCard(
          isDark: isDark,
          backgroundColor: TactilePalette.selectedBg(isDark),
          borderColor: TactilePalette.duoBlue,
          shadowColor: TactilePalette.duoBlueBorder,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('det(A) = ${detA.toStringAsFixed(2)}  •  Trace(A) = ${(_mA11 + _mA22).toStringAsFixed(2)}',
                  style: TextStyle(fontWeight: FontWeight.w800, color: TactilePalette.selectedFg(isDark))),
              const SizedBox(height: 10),
              Text(
                '[ ${r11.toStringAsFixed(2)}    ${r12.toStringAsFixed(2)} ]\n[ ${r21.toStringAsFixed(2)}    ${r22.toStringAsFixed(2)} ]',
                style: TextStyle(fontFamily: 'monospace', fontSize: 18, fontWeight: FontWeight.w900, color: c.textPrimary),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // 3. Interactive Function Grapher (Stitch #65)
  Widget _buildGraphLab(LearnColors c, bool isDark) {
    final labels = ['a*x^2 + b*x + c', 'a*sin(b*x) + c', 'a*cos(b*x) + c'];
    return Column(
      children: [
        Row(
          children: List.generate(3, (i) {
            final sel = _graphFn == i;
            return Expanded(
              child: Padding(
                padding: EdgeInsets.only(right: i < 2 ? 8 : 0),
                child: Tactile3DButton(
                  label: i == 0 ? 'Kuadratik' : i == 1 ? 'Sin(x)' : 'Cos(x)',
                  height: 42,
                  backgroundColor: sel ? TactilePalette.duoGreen : TactilePalette.cardBg(isDark),
                  borderColor: sel ? TactilePalette.duoGreenBorder : TactilePalette.cardBorder(isDark),
                  textColor: sel ? Colors.white : c.textPrimary,
                  onPressed: () => setState(() => _graphFn = i),
                ),
              ),
            );
          }),
        ),
        const SizedBox(height: 12),
        Tactile3DCard(
          isDark: isDark,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('f(x) = ${labels[_graphFn]}',
                  style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: c.textPrimary)),
              const SizedBox(height: 10),
              SizedBox(
                height: 220,
                width: double.infinity,
                child: CustomPaint(
                  painter: _GraphPlotPainter(
                    fnType: _graphFn,
                    a: _gA,
                    b: _gB,
                    cVal: _gC,
                    isDark: isDark,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              _sliderRow('Parameter a', _gA, -3, 3, (v) => setState(() => _gA = v), c),
              _sliderRow('Parameter b', _gB, -3, 3, (v) => setState(() => _gB = v), c),
              _sliderRow('Parameter c', _gC, -4, 4, (v) => setState(() => _gC = v), c),
            ],
          ),
        ),
      ],
    );
  }

  // 4. Vector 2D/3D Calculator (Stitch #69)
  Widget _buildVectorLab(LearnColors c, bool isDark) {
    final dot = _v1x * _v2x + _v1y * _v2y + _v1z * _v2z;
    final mag1 = math.sqrt(_v1x * _v1x + _v1y * _v1y + _v1z * _v1z);
    final mag2 = math.sqrt(_v2x * _v2x + _v2y * _v2y + _v2z * _v2z);
    final cx = _v1y * _v2z - _v1z * _v2y;
    final cy = _v1z * _v2x - _v1x * _v2z;
    final cz = _v1x * _v2y - _v1y * _v2x;
    final cosT = (mag1 > 0 && mag2 > 0) ? (dot / (mag1 * mag2)).clamp(-1.0, 1.0) : 0.0;
    final angleDeg = math.acos(cosT) * 180 / math.pi;

    return Column(
      children: [
        Tactile3DCard(
          isDark: isDark,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Vektor u & v (3D)',
                  style: TextStyle(fontWeight: FontWeight.w900, color: c.textPrimary)),
              _sliderRow('u.x', _v1x, -10, 10, (v) => setState(() => _v1x = v), c),
              _sliderRow('u.y', _v1y, -10, 10, (v) => setState(() => _v1y = v), c),
              _sliderRow('u.z', _v1z, -10, 10, (v) => setState(() => _v1z = v), c),
              const Divider(),
              _sliderRow('v.x', _v2x, -10, 10, (v) => setState(() => _v2x = v), c),
              _sliderRow('v.y', _v2y, -10, 10, (v) => setState(() => _v2y = v), c),
              _sliderRow('v.z', _v2z, -10, 10, (v) => setState(() => _v2z = v), c),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Tactile3DCard(
          isDark: isDark,
          backgroundColor: TactilePalette.correctBg(isDark),
          borderColor: TactilePalette.duoGreen,
          shadowColor: TactilePalette.duoGreenBorder,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Dot Product (u . v) = ${dot.toStringAsFixed(2)}',
                  style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16, color: c.textPrimary)),
              const SizedBox(height: 4),
              Text('Cross Product (u x v) = (${cx.toStringAsFixed(1)}, ${cy.toStringAsFixed(1)}, ${cz.toStringAsFixed(1)})',
                  style: TextStyle(fontWeight: FontWeight.w700, color: c.textSecondary)),
              const SizedBox(height: 4),
              Text('|u| = ${mag1.toStringAsFixed(2)}  •  |v| = ${mag2.toStringAsFixed(2)}  •  Sudut = ${angleDeg.toStringAsFixed(1)} deg',
                  style: TextStyle(fontWeight: FontWeight.w700, color: c.textSecondary)),
            ],
          ),
        ),
      ],
    );
  }

  // 5. Engineering Unit Converter (Stitch #66)
  Widget _buildUnitLab(LearnColors c, bool isDark) {
    final cats = ['Panjang (m)', 'Data (MB)', 'Suhu (C)', 'Tekanan (kPa)'];
    final List<(String, String)> rows = _unitCat == 0
        ? [
            ('Kilometer (km)', (_unitVal / 1000).toStringAsFixed(4)),
            ('Sentimeter (cm)', (_unitVal * 100).toStringAsFixed(2)),
            ('Milimeter (mm)', (_unitVal * 1000).toStringAsFixed(1)),
            ('Inci (in)', (_unitVal * 39.3701).toStringAsFixed(2)),
            ('Kaki (ft)', (_unitVal * 3.28084).toStringAsFixed(2)),
          ]
        : _unitCat == 1
            ? [
                ('Kilobyte (KB)', (_unitVal * 1024).toStringAsFixed(1)),
                ('Gigabyte (GB)', (_unitVal / 1024).toStringAsFixed(4)),
                ('Terabyte (TB)', (_unitVal / (1024 * 1024)).toStringAsFixed(6)),
                ('Megabit (Mb)', (_unitVal * 8).toStringAsFixed(1)),
              ]
            : _unitCat == 2
                ? [
                    ('Fahrenheit (F)', (_unitVal * 9 / 5 + 32).toStringAsFixed(2)),
                    ('Kelvin (K)', (_unitVal + 273.15).toStringAsFixed(2)),
                  ]
                : [
                    ('Pascal (Pa)', (_unitVal * 1000).toStringAsFixed(1)),
                    ('Bar', (_unitVal / 100).toStringAsFixed(4)),
                    ('PSI', (_unitVal * 0.145038).toStringAsFixed(3)),
                    ('Atmosfera (atm)', (_unitVal / 101.325).toStringAsFixed(4)),
                  ];

    return Column(
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: List.generate(cats.length, (i) {
            final sel = _unitCat == i;
            return ChoiceChip(
              label: Text(cats[i], style: TextStyle(fontWeight: FontWeight.w800, color: sel ? Colors.white : c.textPrimary)),
              selected: sel,
              selectedColor: TactilePalette.duoBlue,
              onSelected: (_) => setState(() => _unitCat = i),
            );
          }),
        ),
        const SizedBox(height: 12),
        Tactile3DCard(
          isDark: isDark,
          child: Column(
            children: [
              _sliderRow('Nilai Input', _unitVal, 0, 1000, (v) => setState(() => _unitVal = v), c),
              const Divider(),
              ...rows.map((r) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(r.$1, style: TextStyle(fontWeight: FontWeight.w700, color: c.textSecondary)),
                        Text(r.$2, style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16, color: c.textPrimary)),
                      ],
                    ),
                  )),
            ],
          ),
        ),
      ],
    );
  }

  // 6. Statistics Calculator (Stitch #68 & #74)
  Widget _buildStatsLab(LearnColors c, bool isDark) {
    final nums = _statsCtrl.text
        .split(RegExp(r'[,\s]+'))
        .map((s) => double.tryParse(s.trim()))
        .whereType<double>()
        .toList()
      ..sort();
    final n = nums.length;
    final mean = n > 0 ? nums.reduce((a, b) => a + b) / n : 0.0;
    final median = n == 0
        ? 0.0
        : (n.isOdd ? nums[n ~/ 2] : (nums[n ~/ 2 - 1] + nums[n ~/ 2]) / 2.0);
    final variance = n > 0
        ? nums.map((x) => (x - mean) * (x - mean)).reduce((a, b) => a + b) / n
        : 0.0;
    final stdDev = math.sqrt(variance);

    return Tactile3DCard(
      isDark: isDark,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Set Data (dipisahkan dengan koma)',
              style: TextStyle(fontWeight: FontWeight.w900, color: c.textPrimary)),
          const SizedBox(height: 8),
          TextField(
            controller: _statsCtrl,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              filled: true,
              fillColor: TactilePalette.pillBg(isDark),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
          const SizedBox(height: 14),
          _statRow('Bilangan Data (n)', '$n', c),
          _statRow('Min (Mean)', mean.toStringAsFixed(3), c),
          _statRow('Median', median.toStringAsFixed(3), c),
          _statRow('Varians (Populasi)', variance.toStringAsFixed(3), c),
          _statRow('Sisihan Piawai (Std Dev)', stdDev.toStringAsFixed(3), c),
          if (n > 0) _statRow('Julat (Min - Max)', '${nums.first} hingga ${nums.last}', c),
        ],
      ),
    );
  }

  // 7. Electrical & Electronics Calculator (Stitch #75 & #76)
  Widget _buildElectricalLab(LearnColors c, bool isDark) {
    final req = _parallel
        ? ((_r1 * _r2) / ((_r1 + _r2) == 0 ? 1 : (_r1 + _r2)))
        : (_r1 + _r2);
    final currentMa = (req > 0 ? (_volt / req) * 1000 : 0.0);
    final powerMw = _volt * currentMa;

    return Column(
      children: [
        Tactile3DCard(
          isDark: isDark,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Mod Perintang: ${_parallel ? "Selari (Parallel)" : "Siri (Series)"}',
                      style: TextStyle(fontWeight: FontWeight.w900, color: c.textPrimary)),
                  CupertinoSwitch(
                    value: _parallel,
                    activeTrackColor: TactilePalette.duoGreen,
                    onChanged: (v) => setState(() => _parallel = v),
                  ),
                ],
              ),
              _sliderRow('Voltan V (V)', _volt, 1, 24, (v) => setState(() => _volt = v), c),
              _sliderRow('Perintang R1 (Ohm)', _r1, 10, 1000, (v) => setState(() => _r1 = v), c),
              _sliderRow('Perintang R2 (Ohm)', _r2, 10, 1000, (v) => setState(() => _r2 = v), c),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Tactile3DCard(
          isDark: isDark,
          backgroundColor: TactilePalette.selectedBg(isDark),
          borderColor: TactilePalette.duoBlue,
          shadowColor: TactilePalette.duoBlueBorder,
          child: Column(
            children: [
              _statRow('Rintangan Setara (Req)', '${req.toStringAsFixed(2)} Ohm', c),
              _statRow('Arus Litar (I = V/Req)', '${currentMa.toStringAsFixed(2)} mA', c),
              _statRow('Kuasa Dilesapkan (P = VI)', '${powerMw.toStringAsFixed(1)} mW', c),
            ],
          ),
        ),
      ],
    );
  }

  Widget _sliderRow(
    String label,
    double value,
    double min,
    double max,
    ValueChanged<double> onChanged,
    LearnColors c,
  ) {
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: c.textSecondary)),
            Text(value.toStringAsFixed(1),
                style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13.5, color: TactilePalette.duoBlueDark)),
          ],
        ),
        Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          activeColor: TactilePalette.duoGreen,
          onChanged: onChanged,
        ),
      ],
    );
  }

  Widget _statRow(String label, String val, LearnColors c) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: TextStyle(fontWeight: FontWeight.w700, color: c.textSecondary)),
          Text(val, style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: c.textPrimary)),
        ],
      ),
    );
  }
}

class _ArgandPainter extends CustomPainter {
  final double z1Re, z1Im, z2Re, z2Im, resRe, resIm;
  final bool isDark;

  _ArgandPainter({
    required this.z1Re,
    required this.z1Im,
    required this.z2Re,
    required this.z2Im,
    required this.resRe,
    required this.resIm,
    required this.isDark,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final maxCoord = [z1Re.abs(), z1Im.abs(), z2Re.abs(), z2Im.abs(), resRe.abs(), resIm.abs(), 5.0]
        .reduce(math.max);
    final scale = (math.min(size.width, size.height) * 0.42) / maxCoord;

    final gridPaint = Paint()
      ..color = (isDark ? Colors.white : Colors.black).withValues(alpha: 0.08)
      ..strokeWidth = 1;
    for (int i = -4; i <= 4; i++) {
      final dx = cx + i * (size.width / 10);
      final dy = cy + i * (size.height / 10);
      canvas.drawLine(Offset(dx, 0), Offset(dx, size.height), gridPaint);
      canvas.drawLine(Offset(0, dy), Offset(size.width, dy), gridPaint);
    }

    final axisPaint = Paint()
      ..color = isDark ? Colors.white54 : Colors.black54
      ..strokeWidth = 1.6;
    canvas.drawLine(Offset(0, cy), Offset(size.width, cy), axisPaint);
    canvas.drawLine(Offset(cx, 0), Offset(cx, size.height), axisPaint);

    void drawVec(double r, double im, Color color, double strokeW) {
      final pt = Offset(cx + r * scale, cy - im * scale);
      canvas.drawLine(
        Offset(cx, cy),
        pt,
        Paint()
          ..color = color
          ..strokeWidth = strokeW
          ..strokeCap = StrokeCap.round,
      );
      canvas.drawCircle(pt, 5, Paint()..color = color);
    }

    drawVec(z1Re, z1Im, TactilePalette.duoBlue, 2.5);
    drawVec(z2Re, z2Im, TactilePalette.duoOrange, 2.5);
    drawVec(resRe, resIm, TactilePalette.duoGreen, 3.6);
  }

  @override
  bool shouldRepaint(covariant _ArgandPainter old) => true;
}

class _GraphPlotPainter extends CustomPainter {
  final int fnType;
  final double a, b, cVal;
  final bool isDark;

  _GraphPlotPainter({
    required this.fnType,
    required this.a,
    required this.b,
    required this.cVal,
    required this.isDark,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final axis = Paint()
      ..color = isDark ? Colors.white38 : Colors.black38
      ..strokeWidth = 1.4;
    canvas.drawLine(Offset(0, cy), Offset(size.width, cy), axis);
    canvas.drawLine(Offset(cx, 0), Offset(cx, size.height), axis);

    final path = Path();
    bool started = false;
    final scaleX = size.width / 12.0;
    final scaleY = size.height / 10.0;
    for (double px = 0; px <= size.width; px += 2) {
      final x = (px - cx) / scaleX;
      final y = fnType == 0
          ? (a * x * x + b * x + cVal)
          : fnType == 1
              ? (a * math.sin(b * x) + cVal)
              : (a * math.cos(b * x) + cVal);
      final py = cy - y * scaleY;
      if (py.isFinite && py >= -40 && py <= size.height + 40) {
        if (!started) {
          path.moveTo(px, py);
          started = true;
        } else {
          path.lineTo(px, py);
        }
      } else {
        started = false;
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = TactilePalette.duoGreen
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _GraphPlotPainter old) => true;
}
