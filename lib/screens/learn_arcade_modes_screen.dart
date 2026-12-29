import 'dart:math' as math;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/learn_service.dart';
import '../theme/learn_design_system.dart';
import '../widgets/tactile_quiz_kit.dart';

/// Native Flutter Gamified Arcade Modes (Stitch 107-118).
/// Includes Memory Match (Protocols & Ports), Daily Lucky Wheel (animated CustomPainter),
/// and Daily Quests & Badges Showcase wired to real LearnService XP and streak.
class LearnArcadeModesScreen extends StatefulWidget {
  final int initialTab;

  const LearnArcadeModesScreen({super.key, this.initialTab = 0});

  @override
  State<LearnArcadeModesScreen> createState() => _LearnArcadeModesScreenState();
}

class _LearnArcadeModesScreenState extends State<LearnArcadeModesScreen>
    with SingleTickerProviderStateMixin {
  late int _tabIndex;

  // 1. Memory Match State (Stitch #114)
  static const _memoryPairs = [
    ('HTTP', 'Port 80'),
    ('HTTPS', 'Port 443'),
    ('SSH', 'Port 22'),
    ('DNS', 'Port 53'),
    ('FTP', 'Port 21'),
    ('SMTP', 'Port 25'),
  ];
  late List<({int pairId, String label})> _cards;
  final Set<int> _matchedIndices = {};
  int? _firstFlip;
  int? _secondFlip;
  int _moves = 0;

  // 2. Lucky Wheel State (Stitch #117)
  late AnimationController _wheelCtrl;
  double _wheelAngle = 0;
  double _targetAngle = 0;
  String? _lastPrize;
  static const _prizes = [
    '+25 XP',
    '+50 XP',
    'Streak +1',
    '+100 XP',
    'Bonus Star',
    '+15 XP',
  ];

  static const _tabs = [
    (label: 'Padanan Memori', icon: CupertinoIcons.square_grid_2x2_fill),
    (label: 'Roda Bertuah', icon: CupertinoIcons.circle_grid_hex_fill),
    (label: 'Misi & Lencana', icon: CupertinoIcons.rosette),
  ];

  @override
  void initState() {
    super.initState();
    _tabIndex = widget.initialTab.clamp(0, _tabs.length - 1);
    _resetMemoryGame();
    _wheelCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    )..addListener(() {
        setState(() {
          final t = Curves.easeOutCubic.transform(_wheelCtrl.value);
          _wheelAngle = _targetAngle * t;
        });
      });
  }

  @override
  void dispose() {
    _wheelCtrl.dispose();
    super.dispose();
  }

  void _resetMemoryGame() {
    final deck = <({int pairId, String label})>[];
    for (int i = 0; i < _memoryPairs.length; i++) {
      deck.add((pairId: i, label: _memoryPairs[i].$1));
      deck.add((pairId: i, label: _memoryPairs[i].$2));
    }
    deck.shuffle(math.Random());
    _cards = deck;
    _matchedIndices.clear();
    _firstFlip = null;
    _secondFlip = null;
    _moves = 0;
  }

  void _tapCard(int index) {
    if (_matchedIndices.contains(index) || _firstFlip == index || _secondFlip != null) {
      return;
    }
    HapticFeedback.selectionClick();
    setState(() {
      if (_firstFlip == null) {
        _firstFlip = index;
      } else {
        _secondFlip = index;
        _moves++;
        if (_cards[_firstFlip!].pairId == _cards[_secondFlip!].pairId) {
          _matchedIndices.add(_firstFlip!);
          _matchedIndices.add(_secondFlip!);
          _firstFlip = null;
          _secondFlip = null;
          HapticFeedback.mediumImpact();
        } else {
          Future.delayed(const Duration(milliseconds: 650), () {
            if (mounted) {
              setState(() {
                _firstFlip = null;
                _secondFlip = null;
              });
            }
          });
        }
      }
    });
  }

  void _spinWheel() {
    if (_wheelCtrl.isAnimating) return;
    HapticFeedback.heavyImpact();
    final rnd = math.Random();
    final idx = rnd.nextInt(_prizes.length);
    final slice = (2 * math.pi) / _prizes.length;
    _targetAngle = 2 * math.pi * 4 + (idx * slice) + slice / 2;
    _lastPrize = null;
    _wheelCtrl.reset();
    _wheelCtrl.forward().then((_) {
      if (mounted) {
        setState(() => _lastPrize = _prizes[idx]);
      }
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
                      Text('Arena Permainan & Ganjaran',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: c.textPrimary)),
                      Text('Stitch Arcade 107-118 • Native Flutter',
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
                      color: active ? TactilePalette.duoOrange : TactilePalette.cardBg(isDark),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: active ? TactilePalette.duoOrangeBorder : TactilePalette.cardBorder(isDark),
                        width: 1.8,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: active ? TactilePalette.duoOrangeBorder : TactilePalette.cardShadowLip(isDark),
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
                if (_tabIndex == 0) _buildMemoryGame(c, isDark),
                if (_tabIndex == 1) _buildLuckyWheel(c, isDark),
                if (_tabIndex == 2) _buildQuestsBadges(c, isDark),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMemoryGame(LearnColors c, bool isDark) {
    final won = _matchedIndices.length == _cards.length;
    return Column(
      children: [
        TactileTopicXpBanner(
          topicLabel: 'Padanan Memori • Protokol & Port',
          xpAmount: 30,
          isDark: isDark,
          topicIcon: CupertinoIcons.square_grid_2x2_fill,
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('Langkah: $_moves  •  Padanan: ${_matchedIndices.length ~/ 2}/${_memoryPairs.length}',
                style: TextStyle(fontWeight: FontWeight.w800, color: c.textPrimary)),
            TextButton(
              onPressed: () => setState(_resetMemoryGame),
              child: const Text('Mula Semula', style: TextStyle(fontWeight: FontWeight.w900)),
            ),
          ],
        ),
        const SizedBox(height: 8),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 1.05,
          ),
          itemCount: _cards.length,
          itemBuilder: (context, i) {
            final matched = _matchedIndices.contains(i);
            final flipped = matched || _firstFlip == i || _secondFlip == i;
            return GestureDetector(
              onTap: () => _tapCard(i),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                decoration: BoxDecoration(
                  color: matched
                      ? TactilePalette.correctBg(isDark)
                      : flipped
                          ? TactilePalette.selectedBg(isDark)
                          : TactilePalette.cardBg(isDark),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: matched
                        ? TactilePalette.duoGreen
                        : flipped
                            ? TactilePalette.duoBlue
                            : TactilePalette.cardBorder(isDark),
                    width: 2,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: matched
                          ? TactilePalette.duoGreenBorder
                          : flipped
                              ? TactilePalette.duoBlueBorder
                              : TactilePalette.cardShadowLip(isDark),
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Center(
                  child: Text(
                    flipped ? _cards[i].label : '?',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: flipped ? 14 : 24,
                      fontWeight: FontWeight.w900,
                      color: matched
                          ? TactilePalette.correctFg(isDark)
                          : flipped
                              ? TactilePalette.selectedFg(isDark)
                              : TactilePalette.pillFg(isDark),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        if (won) ...[
          const SizedBox(height: 14),
          Tactile3DCard(
            isDark: isDark,
            backgroundColor: TactilePalette.correctBg(isDark),
            borderColor: TactilePalette.duoGreen,
            shadowColor: TactilePalette.duoGreenBorder,
            child: Column(
              children: [
                Text('Tahniah! Semua Padanan Selesai dalam $_moves Langkah!',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: TactilePalette.correctFg(isDark))),
                const SizedBox(height: 10),
                Tactile3DButton(label: 'Main Lagi', onPressed: () => setState(_resetMemoryGame)),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildLuckyWheel(LearnColors c, bool isDark) {
    return Column(
      children: [
        Tactile3DCard(
          isDark: isDark,
          child: Column(
            children: [
              Text('Roda Bertuah Harian',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: c.textPrimary)),
              const SizedBox(height: 6),
              const Icon(CupertinoIcons.arrowtriangle_down_fill, color: TactilePalette.duoRed, size: 26),
              SizedBox(
                width: 230,
                height: 230,
                child: Transform.rotate(
                  angle: _wheelAngle,
                  child: CustomPaint(painter: _LuckyWheelPainter(prizes: _prizes)),
                ),
              ),
              const SizedBox(height: 16),
              if (_lastPrize != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text('Ganjaran Anda: $_lastPrize!',
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: TactilePalette.duoGreen)),
                ),
              Tactile3DButton(
                label: _wheelCtrl.isAnimating ? 'Sedang Berputar...' : 'Putar Roda Sekarang',
                backgroundColor: TactilePalette.duoOrange,
                borderColor: TactilePalette.duoOrangeBorder,
                onPressed: _wheelCtrl.isAnimating ? null : _spinWheel,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildQuestsBadges(LearnColors c, bool isDark) {
    final learn = LearnService.instance;
    final quests = learn.dailyQuests;
    return Column(
      children: [
        Tactile3DCard(
          isDark: isDark,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              Column(
                children: [
                  const Icon(CupertinoIcons.flame_fill, color: TactilePalette.duoOrange, size: 28),
                  Text('${learn.streakDays} Hari', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16, color: c.textPrimary)),
                  Text('Streak Semasa', style: TextStyle(fontSize: 11.5, color: c.textSecondary)),
                ],
              ),
              Column(
                children: [
                  const Icon(CupertinoIcons.bolt_fill, color: TactilePalette.duoAmberIcon, size: 28),
                  Text('${learn.totalXp} XP', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16, color: c.textPrimary)),
                  Text('Jumlah XP', style: TextStyle(fontSize: 11.5, color: c.textSecondary)),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        ...quests.map((q) {
          final pct = q.target > 0 ? (q.current / q.target).clamp(0.0, 1.0) : 0.0;
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Tactile3DCard(
              isDark: isDark,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(q.title, style: TextStyle(fontWeight: FontWeight.w900, color: c.textPrimary)),
                      ),
                      Text('+${q.rewardXp} XP',
                          style: const TextStyle(fontWeight: FontWeight.w900, color: TactilePalette.duoOrange)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TactileGlossyProgressBar(value: pct, isDark: isDark, height: 12),
                  const SizedBox(height: 5),
                  Text('${q.current} / ${q.target}', style: TextStyle(fontSize: 12, color: c.textSecondary)),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }
}

class _LuckyWheelPainter extends CustomPainter {
  final List<String> prizes;

  _LuckyWheelPainter({required this.prizes});

  static const _colors = [
    TactilePalette.duoGreen,
    TactilePalette.duoBlue,
    TactilePalette.duoOrange,
    Color(0xFF7C3AED),
    TactilePalette.duoRed,
    Color(0xFF0D9488),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 4;
    final sweep = (2 * math.pi) / prizes.length;
    for (int i = 0; i < prizes.length; i++) {
      final start = -math.pi / 2 + i * sweep;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        start,
        sweep,
        true,
        Paint()..color = _colors[i % _colors.length],
      );
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        start,
        sweep,
        true,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5,
      );
    }
    canvas.drawCircle(center, 18, Paint()..color = Colors.white);
    canvas.drawCircle(center, 11, Paint()..color = TactilePalette.duoOrange);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
