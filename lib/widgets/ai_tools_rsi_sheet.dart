import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../services/ai_recursive_self_improvement_service.dart';
import '../services/ai_tool_ecosystem_service.dart';
import '../services/system_notice_service.dart';
import '../theme/app_tokens.dart';
import 'liquid_glass.dart';

/// Clean iOS Liquid Glass Sheet to manage CloudeX's 120+ AI Tools Ecosystem
/// (HF Public Library + Autonomous Web Tool Discovery) and Advanced Recursive
/// Self-Improvement (RSI) engine.
class AiToolsRsiSheet extends StatefulWidget {
  final int initialTab; // 0 = Tools, 1 = RSI

  const AiToolsRsiSheet({super.key, this.initialTab = 0});

  static Future<void> show(BuildContext context, {int initialTab = 0}) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => AiToolsRsiSheet(initialTab: initialTab),
    );
  }

  @override
  State<AiToolsRsiSheet> createState() => _AiToolsRsiSheetState();
}

class _AiToolsRsiSheetState extends State<AiToolsRsiSheet> {
  final _tools = AiToolEcosystemService.instance;
  final _rsi = AiRecursiveSelfImprovementService.instance;
  final _searchCtrl = TextEditingController();

  late int _tab;
  String _selectedCategory = 'Semua';
  String _query = '';
  bool _discovering = false;
  bool _syncingHf = false;
  bool _evolving = false;

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab;
    _init();
  }

  Future<void> _init() async {
    await Future.wait([_tools.ensureLoaded(), _rsi.ensureLoaded()]);
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _syncHf() async {
    if (_syncingHf) return;
    setState(() => _syncingHf = true);
    final added = await _tools.syncFromHfPublicLibrary(force: true);
    if (mounted) {
      setState(() => _syncingHf = false);
      SystemNoticeService.instance.show(
        added > 0 ? '+$added tool HF baharu' : 'Pustaka HF terkini',
      );
    }
  }

  Future<void> _discoverNewTool() async {
    final q = _searchCtrl.text.trim();
    if (q.length < 3 || _discovering) {
      SystemNoticeService.instance.show('Taip nama tool dahulu');
      return;
    }
    setState(() => _discovering = true);
    final tool = await _tools.discoverAndInstallTool(q);
    if (mounted) {
      setState(() => _discovering = false);
      if (tool != null) {
        SystemNoticeService.instance.show('Dipasang: ${tool.name}');
      } else {
        SystemNoticeService.instance.show('Tool tidak ditemui');
      }
    }
  }

  Future<void> _runEvolution() async {
    if (_evolving) return;
    setState(() => _evolving = true);
    final evolved = await _rsi.runEvolutionCycle();
    if (mounted) {
      setState(() => _evolving = false);
      SystemNoticeService.instance.show(
        evolved > 0 ? 'RSI Gen ${_rsi.generation} dikemas kini' : 'RSI sudah optimum',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final isDark = palette.isDark;
    final sheetBg = isDark
        ? const Color(0xFF12141A).withValues(alpha: 0.92)
        : const Color(0xFFF7F8FA).withValues(alpha: 0.94);
    final hairline = isDark
        ? Colors.white.withValues(alpha: 0.10)
        : Colors.black.withValues(alpha: 0.08);
    final surface = isDark
        ? Colors.white.withValues(alpha: 0.06)
        : Colors.black.withValues(alpha: 0.04);

    return FractionallySizedBox(
      heightFactor: 0.86,
      child: LiquidGlass(
        blur: 24,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        tintColor: sheetBg,
        padding: EdgeInsets.zero,
        enableJellyFeedback: false,
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: palette.secondaryText.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _tab == 0
                                ? 'Ekosistem Tools AI'
                                : 'Recursive Self-Improvement',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: palette.primaryText,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _tab == 0
                                ? '${_tools.installedCount} aktif daripada ${_tools.totalCount} tools (HF + Web)'
                                : 'Gen ${_rsi.generation} · Purata ${_rsi.avgQualityScore.toStringAsFixed(0)}/100 · ${_rsi.totalSelfCorrections} auto-baiki',
                            style: TextStyle(
                              fontSize: 12,
                              color: palette.secondaryText,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (_tab == 0)
                      LiquidGlassCircleButton(
                        icon: _syncingHf
                            ? CupertinoIcons.hourglass
                            : CupertinoIcons.cloud_download,
                        size: 36,
                        iconSize: 17,
                        onTap: _syncHf,
                      ),
                  ],
                ),
              ),
              // Clean iOS Segmented Control
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: hairline),
                  ),
                  child: Row(
                    children: [
                      _segBtn(
                        label: 'Tools (${_tools.totalCount})',
                        selected: _tab == 0,
                        palette: palette,
                        onTap: () => setState(() => _tab = 0),
                      ),
                      _segBtn(
                        label: 'RSI Gen ${_rsi.generation}',
                        selected: _tab == 1,
                        palette: palette,
                        onTap: () => setState(() => _tab = 1),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: _tab == 0
                    ? _buildToolsTab(palette, surface, hairline)
                    : _buildRsiTab(palette, surface, hairline),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _segBtn({
    required String label,
    required bool selected,
    required AppPalette palette,
    required VoidCallback onTap,
  }) {
    final isDark = palette.isDark;
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: selected
                ? (isDark ? Colors.white : Colors.black)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: selected
                  ? (isDark ? Colors.black : Colors.white)
                  : palette.secondaryText,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildToolsTab(AppPalette palette, Color surface, Color hairline) {
    final isDark = palette.isDark;
    final cats = ['Semua', 'Aktif', ..._tools.categories];
    final qLower = _query.trim().toLowerCase();
    final filtered = _tools.allTools.where((t) {
      if (_selectedCategory == 'Aktif' && !t.installed) return false;
      if (_selectedCategory != 'Semua' &&
          _selectedCategory != 'Aktif' &&
          t.category != _selectedCategory) {
        return false;
      }
      if (qLower.isEmpty) return true;
      return t.name.toLowerCase().contains(qLower) ||
          t.description.toLowerCase().contains(qLower) ||
          t.category.toLowerCase().contains(qLower) ||
          t.keywords.any((k) => k.toLowerCase().contains(qLower));
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Row(
            children: [
              Expanded(
                child: Container(
                  height: 40,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: hairline),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        CupertinoIcons.search,
                        size: 16,
                        color: palette.secondaryText,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _searchCtrl,
                          onChanged: (v) => setState(() => _query = v),
                          style: TextStyle(
                            fontSize: 13.5,
                            color: palette.primaryText,
                          ),
                          decoration: InputDecoration(
                            hintText: 'Cari 120+ tool atau muat turun baharu...',
                            hintStyle: TextStyle(
                              fontSize: 13,
                              color: palette.secondaryText,
                            ),
                            border: InputBorder.none,
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              GestureDetector(
                onTap: _discoverNewTool,
                child: Container(
                  height: 40,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: isDark ? Colors.white : Colors.black,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  alignment: Alignment.center,
                  child: _discovering
                      ? CupertinoActivityIndicator(
                          radius: 8,
                          color: isDark ? Colors.black : Colors.white,
                        )
                      : Text(
                          'Auto-Cari',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: isDark ? Colors.black : Colors.white,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 34,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            scrollDirection: Axis.horizontal,
            itemCount: cats.length,
            separatorBuilder: (_, __) => const SizedBox(width: 6),
            itemBuilder: (_, idx) {
              final c = cats[idx];
              return LiquidGlassPill(
                label: c,
                selected: _selectedCategory == c,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                onTap: () => setState(() => _selectedCategory = c),
              );
            },
          ),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 22),
            itemCount: filtered.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (_, idx) {
              final tool = filtered[idx];
              final sourceTag = tool.source == 'web_discovered'
                  ? 'Web'
                  : (tool.source == 'builtin' ? 'Teras' : 'HF');
              return Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: hairline),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  tool.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: palette.primaryText,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: palette.primaryAccent
                                      .withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  sourceTag,
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                    color: palette.primaryAccent,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            tool.description,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: palette.secondaryText,
                              height: 1.3,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    GestureDetector(
                      onTap: () async {
                        if (tool.installed) {
                          await _tools.uninstallTool(tool.id);
                        } else {
                          await _tools.installTool(tool.id);
                          SystemNoticeService.instance.show('Tool dipasang');
                        }
                        if (mounted) setState(() {});
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: tool.installed
                              ? Colors.transparent
                              : (isDark ? Colors.white : Colors.black),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: tool.installed ? hairline : Colors.transparent,
                          ),
                        ),
                        child: Text(
                          tool.installed ? 'Aktif' : 'Pasang',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: tool.installed
                                ? palette.secondaryText
                                : (isDark ? Colors.black : Colors.white),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildRsiTab(AppPalette palette, Color surface, Color hairline) {
    final isDark = palette.isDark;
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
      children: [
        // Master RSI Switch
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: hairline),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Semakan & Baiki Kendiri Automatik',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: palette.primaryText,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Nilai kualiti jawapan, tapis kebocoran bahasa & evolusi peraturan dari maklum balas.',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: palette.secondaryText,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              CupertinoSwitch(
                value: _rsi.isEnabled,
                activeTrackColor: palette.primaryAccent,
                onChanged: (v) async {
                  await _rsi.setEnabled(v);
                  if (mounted) setState(() {});
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        // Telemetry Metrics Row
        Row(
          children: [
            _metricTile('Generasi', 'Gen ${_rsi.generation}', surface, hairline, palette),
            const SizedBox(width: 8),
            _metricTile('Skor Purata', '${_rsi.avgQualityScore.toStringAsFixed(0)}%', surface, hairline, palette),
            const SizedBox(width: 8),
            _metricTile('Auto-Baiki', '${_rsi.totalSelfCorrections}', surface, hairline, palette),
          ],
        ),
        const SizedBox(height: 12),
        GestureDetector(
          onTap: _runEvolution,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(
              color: isDark ? Colors.white : Colors.black,
              borderRadius: BorderRadius.circular(14),
            ),
            alignment: Alignment.center,
            child: _evolving
                ? CupertinoActivityIndicator(
                    radius: 9,
                    color: isDark ? Colors.black : Colors.white,
                  )
                : Text(
                    'Jalankan Evolusi & Audit Sekarang',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: isDark ? Colors.black : Colors.white,
                    ),
                  ),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'PRINSIP DIPELAJARI (${_rsi.rules.length})',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.6,
            color: palette.secondaryText,
          ),
        ),
        const SizedBox(height: 8),
        for (final rule in _rsi.rules) ...[
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: hairline),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${rule.category.toUpperCase()} · ${(rule.confidence * 100).round()}% keyakinan',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: palette.primaryAccent,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        rule.rule,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: palette.primaryText,
                          height: 1.38,
                        ),
                      ),
                    ],
                  ),
                ),
                GestureDetector(
                  onTap: () async {
                    await _rsi.deleteRule(rule.id);
                    if (mounted) setState(() {});
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(
                      CupertinoIcons.trash,
                      size: 16,
                      color: palette.secondaryText,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _metricTile(
    String label,
    String value,
    Color surface,
    Color hairline,
    AppPalette palette,
  ) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: hairline),
        ),
        child: Column(
          children: [
            Text(
              value,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: palette.primaryText,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                color: palette.secondaryText,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
