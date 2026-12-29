import 'dart:math' as math;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/learn_design_system.dart';
import '../widgets/tactile_quiz_kit.dart';

/// Native Flutter CodeLab, Terminal, Binary/Big-O & Flowchart Studio (Stitch 87-106).
class LearnCodeLabStudioScreen extends StatefulWidget {
  final int initialTab;

  const LearnCodeLabStudioScreen({super.key, this.initialTab = 0});

  @override
  State<LearnCodeLabStudioScreen> createState() => _LearnCodeLabStudioScreenState();
}

class _LearnCodeLabStudioScreenState extends State<LearnCodeLabStudioScreen> {
  late int _tabIndex;

  // 1. Pseudocode & Variable Tracer
  final TextEditingController _pseudoCtrl = TextEditingController(
    text: 'SET total = 0\nSET x = 4\nSET total = total + x * 3\nPRINT total',
  );
  List<Map<String, String>> _traceRows = [];
  List<String> _pseudoOut = [];

  // 2. Loop & Decision Flowchart Simulator
  int _loopLimit = 5;
  int _threshold = 3;

  // 3. Terminal & CLI Lab
  final TextEditingController _cmdCtrl = TextEditingController();
  final List<String> _termLines = [
    'CloudeX Linux Sandbox v1.0 (Taip "help" untuk senarai arahan)',
  ];
  final List<String> _virtualFiles = ['README.md', 'main.dart', 'schema.btx'];

  // 4. 8-Bit Binary / Hex + Big-O
  final List<bool> _bits = [false, false, true, false, true, false, true, false];
  double _bigON = 12;

  static const _tabs = [
    (label: 'Pseudokod', icon: CupertinoIcons.chevron_left_slash_chevron_right),
    (label: 'Gelung & Alir', icon: CupertinoIcons.arrow_branch),
    (label: 'Terminal CLI', icon: CupertinoIcons.command),
    (label: 'Binari & Big-O', icon: CupertinoIcons.number_square),
  ];

  @override
  void initState() {
    super.initState();
    _tabIndex = widget.initialTab.clamp(0, _tabs.length - 1);
    _runPseudocode();
  }

  @override
  void dispose() {
    _pseudoCtrl.dispose();
    _cmdCtrl.dispose();
    super.dispose();
  }

  void _runPseudocode() {
    final vars = <String, num>{};
    final rows = <Map<String, String>>[];
    final out = <String>[];
    final lines = _pseudoCtrl.text.split('\n');
    for (int i = 0; i < lines.length; i++) {
      final line = lines[i].trim();
      if (line.isEmpty) continue;
      final setMatch = RegExp(r'^SET\s+([a-zA-Z_]\w*)\s*=\s*(.+)$', caseSensitive: false)
          .firstMatch(line);
      if (setMatch != null) {
        final name = setMatch.group(1)!;
        final expr = setMatch.group(2)!;
        final val = _evalSimpleExpr(expr, vars);
        vars[name] = val;
        rows.add({'step': 'L${i + 1}', 'action': line, 'state': vars.toString()});
      } else if (RegExp(r'^PRINT\s+', caseSensitive: false).hasMatch(line)) {
        final key = line.replaceFirst(RegExp(r'^PRINT\s+', caseSensitive: false), '').trim();
        final v = vars.containsKey(key) ? vars[key].toString() : key;
        out.add(v);
        rows.add({'step': 'L${i + 1}', 'action': line, 'state': 'OUT: $v'});
      }
    }
    setState(() {
      _traceRows = rows;
      _pseudoOut = out;
    });
  }

  num _evalSimpleExpr(String expr, Map<String, num> vars) {
    var replaced = expr.trim();
    for (final e in vars.entries) {
      replaced = replaced.replaceAll(RegExp('\\b${e.key}\\b'), e.value.toString());
    }
    // Simple left-to-right evaluator supporting +, -, *, /
    final addParts = replaced.split('+');
    double sum = 0;
    for (final part in addParts) {
      final mulParts = part.trim().split('*');
      double prod = 1;
      for (final mp in mulParts) {
        prod *= double.tryParse(mp.trim()) ?? 0;
      }
      sum += prod;
    }
    return sum == sum.roundToDouble() ? sum.toInt() : sum;
  }

  void _runTermCmd(String raw) {
    final cmd = raw.trim();
    if (cmd.isEmpty) return;
    HapticFeedback.lightImpact();
    final parts = cmd.split(RegExp(r'\s+'));
    final op = parts.first.toLowerCase();
    setState(() {
      _termLines.add('\$ $cmd');
      if (op == 'help') {
        _termLines.add('Arahan: help, ls, pwd, mkdir <nama>, touch <fail>, git status, echo <teks>, clear');
      } else if (op == 'ls') {
        _termLines.add(_virtualFiles.join('   '));
      } else if (op == 'pwd') {
        _termLines.add('/home/student/cloudex_lab');
      } else if (op == 'mkdir' && parts.length > 1) {
        _virtualFiles.add('${parts[1]}/');
        _termLines.add('Direktori ${parts[1]}/ dicipta.');
      } else if (op == 'touch' && parts.length > 1) {
        _virtualFiles.add(parts[1]);
        _termLines.add('Fail ${parts[1]} dicipta.');
      } else if (op == 'git' && parts.length > 1 && parts[1] == 'status') {
        _termLines.add('On branch main\nNothing to commit, working tree clean.');
      } else if (op == 'echo') {
        _termLines.add(parts.skip(1).join(' '));
      } else if (op == 'clear') {
        _termLines.clear();
      } else {
        _termLines.add('bash: $op: arahan tidak ditemui (taip "help")');
      }
      _cmdCtrl.clear();
    });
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
              border: Border(bottom: BorderSide(color: TactilePalette.cardBorder(isDark))),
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
                      Text('CodeLab & Studio Algoritma',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: c.textPrimary)),
                      Text('Stitch CodeLab 87-106 • Native Flutter',
                          style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: TactilePalette.pillFg(isDark))),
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
                  onTap: () => setState(() => _tabIndex = i),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                    decoration: BoxDecoration(
                      color: active ? TactilePalette.duoGreen : TactilePalette.cardBg(isDark),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: active ? TactilePalette.duoGreenBorder : TactilePalette.cardBorder(isDark),
                        width: 1.8,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: active ? TactilePalette.duoGreenBorder : TactilePalette.cardShadowLip(isDark),
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        Icon(_tabs[i].icon, size: 15, color: active ? Colors.white : TactilePalette.pillFg(isDark)),
                        const SizedBox(width: 6),
                        Text(_tabs[i].label,
                            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: active ? Colors.white : c.textPrimary)),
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
                if (_tabIndex == 0) _buildPseudoLab(c, isDark),
                if (_tabIndex == 1) _buildLoopLab(c, isDark),
                if (_tabIndex == 2) _buildTerminalLab(c, isDark),
                if (_tabIndex == 3) _buildBinaryBigOLab(c, isDark),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPseudoLab(LearnColors c, bool isDark) {
    return Column(
      children: [
        Tactile3DCard(
          isDark: isDark,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Editor Pseudokod', style: TextStyle(fontWeight: FontWeight.w900, color: c.textPrimary)),
              const SizedBox(height: 8),
              TextField(
                controller: _pseudoCtrl,
                maxLines: 5,
                style: TextStyle(fontFamily: 'monospace', fontSize: 13.5, color: c.textPrimary),
                decoration: InputDecoration(
                  filled: true,
                  fillColor: TactilePalette.pillBg(isDark),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
              const SizedBox(height: 12),
              Tactile3DButton(
                label: 'Jalankan & Surih Kod',
                trailingIcon: CupertinoIcons.play_fill,
                onPressed: _runPseudocode,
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
              Text('Jadual Surihan Pemboleh Ubah (Trace Table)',
                  style: TextStyle(fontWeight: FontWeight.w900, color: c.textPrimary)),
              const SizedBox(height: 8),
              ..._traceRows.map((r) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: TactilePalette.selectedBg(isDark),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(r['step']!,
                              style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12, color: TactilePalette.selectedFg(isDark))),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text('${r['action']}  =>  ${r['state']}',
                              style: TextStyle(fontFamily: 'monospace', fontSize: 12, color: c.textPrimary)),
                        ),
                      ],
                    ),
                  )),
              if (_pseudoOut.isNotEmpty) ...[
                const Divider(),
                Text('Output Konsol: ${_pseudoOut.join(', ')}',
                    style: const TextStyle(fontWeight: FontWeight.w900, color: TactilePalette.duoGreen)),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildLoopLab(LearnColors c, bool isDark) {
    final steps = List.generate(_loopLimit, (idx) {
      final i = idx + 1;
      final pass = i >= _threshold;
      return (i: i, pass: pass);
    });
    return Column(
      children: [
        Tactile3DCard(
          isDark: isDark,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Simulator Gelung (for i = 1..$_loopLimit) & Cabang (if i >= $_threshold)',
                  style: TextStyle(fontWeight: FontWeight.w900, color: c.textPrimary)),
              Slider(
                value: _loopLimit.toDouble(),
                min: 2,
                max: 8,
                divisions: 6,
                activeColor: TactilePalette.duoGreen,
                onChanged: (v) => setState(() => _loopLimit = v.round()),
              ),
              Slider(
                value: _threshold.toDouble(),
                min: 1,
                max: 8,
                divisions: 7,
                activeColor: TactilePalette.duoBlue,
                onChanged: (v) => setState(() => _threshold = v.round()),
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
              Text('Jejak Pelaksanaan Carta Alir', style: TextStyle(fontWeight: FontWeight.w900, color: c.textPrimary)),
              const SizedBox(height: 8),
              ...steps.map((s) => Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: s.pass ? TactilePalette.correctBg(isDark) : TactilePalette.selectedBg(isDark),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: s.pass ? TactilePalette.duoGreen : TactilePalette.duoBlue),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Iterasi i = ${s.i}', style: TextStyle(fontWeight: FontWeight.w900, color: c.textPrimary)),
                        Text(
                          s.pass ? 'TRUE -> Cabang Lulus' : 'FALSE -> Cabang Ulang',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 12.5,
                            color: s.pass ? TactilePalette.correctFg(isDark) : TactilePalette.selectedFg(isDark),
                          ),
                        ),
                      ],
                    ),
                  )),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTerminalLab(LearnColors c, bool isDark) {
    return Column(
      children: [
        Tactile3DCard(
          isDark: true,
          backgroundColor: const Color(0xFF0D1117),
          borderColor: const Color(0xFF30363D),
          shadowColor: const Color(0xFF05070A),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ..._termLines.map((l) => Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      l,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12.5,
                        color: l.startsWith('\$') ? const Color(0xFF58CC02) : const Color(0xFFE6EDF3),
                      ),
                    ),
                  )),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _cmdCtrl,
                      onSubmitted: _runTermCmd,
                      style: const TextStyle(fontFamily: 'monospace', color: Colors.white, fontSize: 13.5),
                      decoration: InputDecoration(
                        hintText: 'Taip arahan (cth: ls, mkdir app, git status)',
                        hintStyle: const TextStyle(color: Colors.white38, fontSize: 12.5),
                        filled: true,
                        fillColor: const Color(0xFF161B22),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 86,
                    child: Tactile3DButton(
                      label: 'RUN',
                      height: 48,
                      onPressed: () => _runTermCmd(_cmdCtrl.text),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildBinaryBigOLab(LearnColors c, bool isDark) {
    int dec = 0;
    for (int i = 0; i < 8; i++) {
      if (_bits[i]) dec += (1 << (7 - i));
    }
    final binStr = _bits.map((b) => b ? '1' : '0').join();
    final hexStr = '0x${dec.toRadixString(16).toUpperCase().padLeft(2, '0')}';

    return Column(
      children: [
        Tactile3DCard(
          isDark: isDark,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Suis 8-Bit Binari ke Perpuluhan & Hex',
                  style: TextStyle(fontWeight: FontWeight.w900, color: c.textPrimary)),
              const SizedBox(height: 10),
              Row(
                children: List.generate(8, (i) {
                  final on = _bits[i];
                  return Expanded(
                    child: GestureDetector(
                      onTap: () => setState(() => _bits[i] = !_bits[i]),
                      child: Container(
                        margin: const EdgeInsets.symmetric(horizontal: 2),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        decoration: BoxDecoration(
                          color: on ? TactilePalette.duoBlue : TactilePalette.pillBg(isDark),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: on ? TactilePalette.duoBlueBorder : TactilePalette.cardBorder(isDark),
                          ),
                        ),
                        child: Column(
                          children: [
                            Text(on ? '1' : '0',
                                style: TextStyle(fontWeight: FontWeight.w900, color: on ? Colors.white : c.textPrimary)),
                            Text('${1 << (7 - i)}',
                                style: TextStyle(fontSize: 9.5, color: on ? Colors.white70 : c.textSecondary)),
                          ],
                        ),
                      ),
                    ),
                  );
                }),
              ),
              const SizedBox(height: 12),
              Text('DEC: $dec   •   BIN: $binStr   •   HEX: $hexStr',
                  style: TextStyle(fontFamily: 'monospace', fontWeight: FontWeight.w900, fontSize: 15, color: c.textPrimary)),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Tactile3DCard(
          isDark: isDark,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Perbandingan Kompleksiti Big-O (n = ${_bigON.round()})',
                  style: TextStyle(fontWeight: FontWeight.w900, color: c.textPrimary)),
              Slider(
                value: _bigON,
                min: 2,
                max: 32,
                activeColor: TactilePalette.duoGreen,
                onChanged: (v) => setState(() => _bigON = v),
              ),
              const Text('O(1) = 1 operasi', style: TextStyle(fontWeight: FontWeight.w800, color: TactilePalette.duoGreen)),
              Text('O(log n) = ${(math.log(_bigON) / math.ln2).toStringAsFixed(1)} operasi',
                  style: const TextStyle(fontWeight: FontWeight.w800, color: TactilePalette.duoBlue)),
              Text('O(n) = ${_bigON.round()} operasi',
                  style: const TextStyle(fontWeight: FontWeight.w800, color: TactilePalette.duoOrange)),
              Text('O(n^2) = ${(_bigON * _bigON).round()} operasi',
                  style: const TextStyle(fontWeight: FontWeight.w800, color: TactilePalette.duoRed)),
            ],
          ),
        ),
      ],
    );
  }
}
