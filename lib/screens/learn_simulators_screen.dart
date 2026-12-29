import 'dart:math' as math;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/learn_design_system.dart';
import '../widgets/tactile_quiz_kit.dart';

/// Native Flutter Engineering, Digital Logic & Physics Simulators (Stitch 78-86).
/// Includes Digital Logic Gate Simulator + Truth Table, Signal Waveform Oscilloscope,
/// Circuit & LED Simulator, and Physics Projectile Motion Simulator.
class LearnSimulatorsScreen extends StatefulWidget {
  final int initialTab;

  const LearnSimulatorsScreen({super.key, this.initialTab = 0});

  @override
  State<LearnSimulatorsScreen> createState() => _LearnSimulatorsScreenState();
}

class _LearnSimulatorsScreenState extends State<LearnSimulatorsScreen> {
  late int _tabIndex;

  // 1. Digital Logic Gate State
  bool _inA = true;
  bool _inB = false;
  int _gateIdx = 0; // AND, OR, XOR, NAND, NOR, XNOR
  static const _gates = ['AND', 'OR', 'XOR', 'NAND', 'NOR', 'XNOR'];

  // 2. Waveform Oscilloscope State
  int _waveType = 0; // 0: Sine, 1: Square, 2: Triangle, 3: Sawtooth
  double _freq = 2.0;
  double _amp = 3.0;
  double _phase = 0.0;

  // 3. Circuit & LED Breadboard State
  bool _switchOn = true;
  double _supplyV = 9.0;
  double _resistorOhm = 330.0;

  // 4. Physics Projectile State
  double _velocity = 25.0;
  double _angleDeg = 45.0;
  double _gravity = 9.81;

  static const _tabs = [
    (label: 'Gerbang Logik', icon: CupertinoIcons.square_stack_3d_up),
    (label: 'Osiloskop', icon: CupertinoIcons.waveform_path),
    (label: 'Litar & LED', icon: CupertinoIcons.lightbulb),
    (label: 'Kinematik Fizik', icon: CupertinoIcons.arrow_up_right),
  ];

  @override
  void initState() {
    super.initState();
    _tabIndex = widget.initialTab.clamp(0, _tabs.length - 1);
  }

  bool _evalGate(int idx, bool a, bool b) {
    switch (idx) {
      case 0:
        return a && b;
      case 1:
        return a || b;
      case 2:
        return a != b;
      case 3:
        return !(a && b);
      case 4:
        return !(a || b);
      default:
        return a == b;
    }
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
                        'Simulator Kejuruteraan & Fizik',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                          color: c.textPrimary,
                        ),
                      ),
                      Text(
                        'Stitch Simulators 78-86 • Native Flutter',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: TactilePalette.pillFg(isDark),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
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
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                    decoration: BoxDecoration(
                      color: active ? TactilePalette.duoBlue : TactilePalette.cardBg(isDark),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: active ? TactilePalette.duoBlueBorder : TactilePalette.cardBorder(isDark),
                        width: 1.8,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: active ? TactilePalette.duoBlueBorder : TactilePalette.cardShadowLip(isDark),
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        Icon(_tabs[i].icon, size: 15, color: active ? Colors.white : TactilePalette.pillFg(isDark)),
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
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              physics: const BouncingScrollPhysics(),
              children: [
                if (_tabIndex == 0) _buildLogicLab(c, isDark),
                if (_tabIndex == 1) _buildWaveLab(c, isDark),
                if (_tabIndex == 2) _buildCircuitLab(c, isDark),
                if (_tabIndex == 3) _buildPhysicsLab(c, isDark),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // 1. Digital Logic Gate Simulator (Stitch #80)
  Widget _buildLogicLab(LearnColors c, bool isDark) {
    final out = _evalGate(_gateIdx, _inA, _inB);
    return Column(
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: List.generate(_gates.length, (i) {
            final sel = _gateIdx == i;
            return ChoiceChip(
              label: Text(_gates[i], style: TextStyle(fontWeight: FontWeight.w900, color: sel ? Colors.white : c.textPrimary)),
              selected: sel,
              selectedColor: TactilePalette.duoGreen,
              onSelected: (_) => setState(() => _gateIdx = i),
            );
          }),
        ),
        const SizedBox(height: 12),
        Tactile3DCard(
          isDark: isDark,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              Column(
                children: [
                  Text('Input A', style: TextStyle(fontWeight: FontWeight.w800, color: c.textSecondary)),
                  const SizedBox(height: 6),
                  SizedBox(
                    width: 82,
                    child: Tactile3DButton(
                      label: _inA ? '1 (HIGH)' : '0 (LOW)',
                      height: 44,
                      backgroundColor: _inA ? TactilePalette.duoGreen : TactilePalette.cardBg(isDark),
                      borderColor: _inA ? TactilePalette.duoGreenBorder : TactilePalette.cardBorder(isDark),
                      textColor: _inA ? Colors.white : c.textPrimary,
                      onPressed: () => setState(() => _inA = !_inA),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text('Input B', style: TextStyle(fontWeight: FontWeight.w800, color: c.textSecondary)),
                  const SizedBox(height: 6),
                  SizedBox(
                    width: 82,
                    child: Tactile3DButton(
                      label: _inB ? '1 (HIGH)' : '0 (LOW)',
                      height: 44,
                      backgroundColor: _inB ? TactilePalette.duoGreen : TactilePalette.cardBg(isDark),
                      borderColor: _inB ? TactilePalette.duoGreenBorder : TactilePalette.cardBorder(isDark),
                      textColor: _inB ? Colors.white : c.textPrimary,
                      onPressed: () => setState(() => _inB = !_inB),
                    ),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
                decoration: BoxDecoration(
                  color: TactilePalette.selectedBg(isDark),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: TactilePalette.duoBlue, width: 2),
                ),
                child: Text(
                  _gates[_gateIdx],
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: TactilePalette.selectedFg(isDark)),
                ),
              ),
              Column(
                children: [
                  Text('Output Q', style: TextStyle(fontWeight: FontWeight.w800, color: c.textSecondary)),
                  const SizedBox(height: 8),
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: 58,
                    height: 58,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: out ? TactilePalette.duoGreen : TactilePalette.pillBg(isDark),
                      border: Border.all(
                        color: out ? TactilePalette.duoGreenBorder : TactilePalette.cardBorder(isDark),
                        width: 3,
                      ),
                      boxShadow: out
                          ? [BoxShadow(color: TactilePalette.duoGreen.withValues(alpha: 0.55), blurRadius: 16)]
                          : null,
                    ),
                    child: Center(
                      child: Text(
                        out ? '1' : '0',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                          color: out ? Colors.white : c.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ],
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
              Text('Jadual Kebenaran (${_gates[_gateIdx]})',
                  style: TextStyle(fontWeight: FontWeight.w900, color: c.textPrimary)),
              const SizedBox(height: 8),
              for (final pair in const [(false, false), (false, true), (true, false), (true, true)])
                Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: (pair.$1 == _inA && pair.$2 == _inB)
                        ? TactilePalette.selectedBg(isDark)
                        : TactilePalette.pillBg(isDark),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      Text('A = ${pair.$1 ? 1 : 0}', style: TextStyle(fontWeight: FontWeight.w800, color: c.textPrimary)),
                      Text('B = ${pair.$2 ? 1 : 0}', style: TextStyle(fontWeight: FontWeight.w800, color: c.textPrimary)),
                      Text(
                        'Q = ${_evalGate(_gateIdx, pair.$1, pair.$2) ? 1 : 0}',
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          color: _evalGate(_gateIdx, pair.$1, pair.$2)
                              ? TactilePalette.duoGreen
                              : TactilePalette.duoRed,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  // 2. Signal Waveform Generator / Oscilloscope (Stitch #85)
  Widget _buildWaveLab(LearnColors c, bool isDark) {
    final waves = ['Sinus', 'Segi Empat', 'Segi Tiga', 'Gergaji'];
    return Column(
      children: [
        Wrap(
          spacing: 8,
          children: List.generate(4, (i) {
            final sel = _waveType == i;
            return ChoiceChip(
              label: Text(waves[i], style: TextStyle(fontWeight: FontWeight.w800, color: sel ? Colors.white : c.textPrimary)),
              selected: sel,
              selectedColor: TactilePalette.duoBlue,
              onSelected: (_) => setState(() => _waveType = i),
            );
          }),
        ),
        const SizedBox(height: 12),
        Tactile3DCard(
          isDark: true,
          backgroundColor: const Color(0xFF0A1412),
          borderColor: const Color(0xFF1E3A34),
          shadowColor: const Color(0xFF050A09),
          child: SizedBox(
            height: 200,
            width: double.infinity,
            child: CustomPaint(
              painter: _OscilloscopePainter(
                waveType: _waveType,
                freq: _freq,
                amp: _amp,
                phase: _phase,
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Tactile3DCard(
          isDark: isDark,
          child: Column(
            children: [
              _slider('Frekuensi (Hz)', _freq, 0.5, 8, (v) => setState(() => _freq = v), c),
              _slider('Amplitud (V)', _amp, 0.5, 5, (v) => setState(() => _amp = v), c),
              _slider('Fasa (rad)', _phase, 0, 6.28, (v) => setState(() => _phase = v), c),
            ],
          ),
        ),
      ],
    );
  }

  // 3. Circuit & LED Simulator (Stitch #79 & #84)
  Widget _buildCircuitLab(LearnColors c, bool isDark) {
    const ledVf = 2.0;
    final effV = _switchOn ? math.max(0.0, _supplyV - ledVf) : 0.0;
    final iMa = (_resistorOhm > 0 ? (effV / _resistorOhm) * 1000 : 0.0);
    final brightness = (iMa / 25.0).clamp(0.0, 1.0);
    final overloaded = iMa > 30.0;

    return Column(
      children: [
        Tactile3DCard(
          isDark: isDark,
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Suis Litar Utama', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: c.textPrimary)),
                  CupertinoSwitch(
                    value: _switchOn,
                    activeTrackColor: TactilePalette.duoGreen,
                    onChanged: (v) => setState(() => _switchOn = v),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                width: 84,
                height: 84,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: !_switchOn
                      ? TactilePalette.pillBg(isDark)
                      : overloaded
                          ? TactilePalette.duoRed
                          : TactilePalette.duoGreen.withValues(alpha: 0.25 + brightness * 0.75),
                  border: Border.all(
                    color: overloaded ? TactilePalette.duoRedBorder : TactilePalette.duoGreenBorder,
                    width: 3,
                  ),
                  boxShadow: _switchOn
                      ? [
                          BoxShadow(
                            color: (overloaded ? TactilePalette.duoRed : TactilePalette.duoGreen)
                                .withValues(alpha: brightness * 0.7),
                            blurRadius: 24,
                          )
                        ]
                      : null,
                ),
                child: Icon(
                  overloaded ? CupertinoIcons.exclamationmark_triangle_fill : CupertinoIcons.lightbulb_fill,
                  size: 38,
                  color: _switchOn ? Colors.white : c.textSecondary,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                !_switchOn
                    ? 'Litar Terbuka (0 mA)'
                    : overloaded
                        ? 'AMARAN: Arus Terlalu Tinggi (${iMa.toStringAsFixed(1)} mA)!'
                        : 'LED Menyala Normal (${iMa.toStringAsFixed(1)} mA)',
                style: TextStyle(
                  fontWeight: FontWeight.w900,
                  color: overloaded ? TactilePalette.duoRed : TactilePalette.duoGreen,
                ),
              ),
              const SizedBox(height: 12),
              _slider('Bekalan Voltan (V)', _supplyV, 3, 15, (v) => setState(() => _supplyV = v), c),
              _slider('Perintang Had Arus (Ohm)', _resistorOhm, 100, 1000, (v) => setState(() => _resistorOhm = v), c),
            ],
          ),
        ),
      ],
    );
  }

  // 4. Physics Projectile Motion Simulator (Stitch #81)
  Widget _buildPhysicsLab(LearnColors c, bool isDark) {
    final rad = _angleDeg * math.pi / 180.0;
    final tFlight = (2 * _velocity * math.sin(rad)) / _gravity;
    final hMax = (_velocity * _velocity * math.pow(math.sin(rad), 2)) / (2 * _gravity);
    final range = (_velocity * _velocity * math.sin(2 * rad)) / _gravity;

    return Column(
      children: [
        Tactile3DCard(
          isDark: isDark,
          child: SizedBox(
            height: 200,
            width: double.infinity,
            child: CustomPaint(
              painter: _ProjectilePainter(
                v0: _velocity,
                angleRad: rad,
                g: _gravity,
                isDark: isDark,
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Tactile3DCard(
          isDark: isDark,
          child: Column(
            children: [
              _slider('Halaju Awal v0 (m/s)', _velocity, 5, 50, (v) => setState(() => _velocity = v), c),
              _slider('Sudut Pelancaran (deg)', _angleDeg, 10, 85, (v) => setState(() => _angleDeg = v), c),
              _slider('Graviti g (m/s^2)', _gravity, 1.6, 20, (v) => setState(() => _gravity = v), c),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Tactile3DCard(
          isDark: isDark,
          backgroundColor: TactilePalette.correctBg(isDark),
          borderColor: TactilePalette.duoGreen,
          shadowColor: TactilePalette.duoGreenBorder,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _metric('Ketinggian Max', '${hMax.toStringAsFixed(1)} m', c),
              _metric('Julat (Range)', '${range.toStringAsFixed(1)} m', c),
              _metric('Masa Penerbangan', '${tFlight.toStringAsFixed(2)} s', c),
            ],
          ),
        ),
      ],
    );
  }

  Widget _metric(String label, String val, LearnColors c) {
    return Column(
      children: [
        Text(val, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: c.textPrimary)),
        Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: c.textSecondary)),
      ],
    );
  }

  Widget _slider(String label, double val, double min, double max, ValueChanged<double> onChanged, LearnColors c) {
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: c.textSecondary)),
            Text(val.toStringAsFixed(1), style: const TextStyle(fontWeight: FontWeight.w900, color: TactilePalette.duoBlueDark)),
          ],
        ),
        Slider(value: val.clamp(min, max), min: min, max: max, activeColor: TactilePalette.duoBlue, onChanged: onChanged),
      ],
    );
  }
}

class _OscilloscopePainter extends CustomPainter {
  final int waveType;
  final double freq, amp, phase;

  _OscilloscopePainter({required this.waveType, required this.freq, required this.amp, required this.phase});

  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()..color = const Color(0xFF184A3E)..strokeWidth = 1;
    for (int i = 1; i < 8; i++) {
      canvas.drawLine(Offset(size.width * i / 8, 0), Offset(size.width * i / 8, size.height), grid);
    }
    for (int i = 1; i < 6; i++) {
      canvas.drawLine(Offset(0, size.height * i / 6), Offset(size.width, size.height * i / 6), grid);
    }

    final midY = size.height / 2;
    final path = Path();
    for (double x = 0; x <= size.width; x += 2) {
      final t = (x / size.width) * 2 * math.pi * freq + phase;
      double v = 0;
      if (waveType == 0) {
        v = math.sin(t);
      } else if (waveType == 1) {
        v = math.sin(t) >= 0 ? 1.0 : -1.0;
      } else if (waveType == 2) {
        v = (2 / math.pi) * math.asin(math.sin(t));
      } else {
        v = 2 * ((t / (2 * math.pi)) - (t / (2 * math.pi) + 0.5).floor());
      }
      final y = midY - v * (amp / 5.5) * (size.height * 0.44);
      if (x == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0xFF58CC02)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.8,
    );
  }

  @override
  bool shouldRepaint(covariant _OscilloscopePainter old) => true;
}

class _ProjectilePainter extends CustomPainter {
  final double v0, angleRad, g;
  final bool isDark;

  _ProjectilePainter({required this.v0, required this.angleRad, required this.g, required this.isDark});

  @override
  void paint(Canvas canvas, Size size) {
    final groundY = size.height - 20;
    canvas.drawLine(
      Offset(12, groundY),
      Offset(size.width - 12, groundY),
      Paint()..color = (isDark ? Colors.white38 : Colors.black38)..strokeWidth = 2,
    );

    final tFlight = (2 * v0 * math.sin(angleRad)) / g;
    final range = math.max(1.0, (v0 * v0 * math.sin(2 * angleRad)) / g);
    final hMax = math.max(1.0, (v0 * v0 * math.pow(math.sin(angleRad), 2)) / (2 * g));
    final sx = (size.width - 40) / range;
    final sy = (size.height - 46) / hMax;

    final path = Path();
    for (int i = 0; i <= 60; i++) {
      final t = tFlight * (i / 60.0);
      final x = v0 * math.cos(angleRad) * t;
      final y = v0 * math.sin(angleRad) * t - 0.5 * g * t * t;
      final px = 20 + x * sx;
      final py = groundY - y * sy;
      if (i == 0) {
        path.moveTo(px, py);
      } else {
        path.lineTo(px, py);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = TactilePalette.duoBlue
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );
    canvas.drawCircle(Offset(20, groundY), 5, Paint()..color = TactilePalette.duoGreen);
    canvas.drawCircle(Offset(20 + range * sx, groundY), 5, Paint()..color = TactilePalette.duoOrange);
  }

  @override
  bool shouldRepaint(covariant _ProjectilePainter old) => true;
}
