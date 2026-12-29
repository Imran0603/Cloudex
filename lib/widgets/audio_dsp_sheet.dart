import 'dart:math' as math;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/bytex_audio_playback_service.dart';
import 'liquid_glass.dart';

class _StudioPalette {
  final bool isDark;
  final Color sheetBg;
  final Color wellBg;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color accent;
  final Color onAccent;
  final Color rail;
  final Color hairline;
  final Color selectedFill;
  final Color selectedText;

  const _StudioPalette({
    required this.isDark,
    required this.sheetBg,
    required this.wellBg,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.accent,
    required this.onAccent,
    required this.rail,
    required this.hairline,
    required this.selectedFill,
    required this.selectedText,
  });

  static const _StudioPalette dark = _StudioPalette(
    isDark: true,
    sheetBg: Color(0xFF111113),
    wellBg: Color(0xFF1A1A1E),
    textPrimary: Color(0xFFF4F4F2),
    textSecondary: Color(0xFFA3A3A8),
    textMuted: Color(0xFF8A8A93),
    accent: Color(0xFFF47840),
    onAccent: Color(0xFF111113),
    rail: Color(0xFF6A6A74),
    hairline: Color(0xFF28282E),
    selectedFill: Color(0xFFF4F4F2),
    selectedText: Color(0xFF111113),
  );

  static const _StudioPalette light = _StudioPalette(
    isDark: false,
    sheetBg: Color(0xFFF7F7F5),
    wellBg: Color(0xFFEBEBE7),
    textPrimary: Color(0xFF141416),
    textSecondary: Color(0xFF52525A),
    textMuted: Color(0xFF5E5E66),
    accent: Color(0xFFAD3B0D),
    onAccent: Color(0xFFFFFFFF),
    rail: Color(0xFF76767E),
    hairline: Color(0xFFD8D8D2),
    selectedFill: Color(0xFF141416),
    selectedText: Color(0xFFF7F7F5),
  );

  static _StudioPalette of(BuildContext context) {
    return Theme.of(context).brightness == Brightness.dark ? dark : light;
  }
}

class AudioDspSheet extends StatefulWidget {
  final int initialMode;

  const AudioDspSheet({super.key, this.initialMode = 0});

  static Future<void> show(BuildContext context, {int initialMode = 0}) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      useSafeArea: true,
      builder: (_) => AudioDspSheet(initialMode: initialMode),
    );
  }

  @override
  State<AudioDspSheet> createState() => _AudioDspSheetState();
}

class _AudioDspSheetState extends State<AudioDspSheet> {
  static const List<double> _bandFreqs = [
    32,
    64,
    125,
    250,
    500,
    1000,
    2000,
    4000,
    8000,
    16000,
  ];
  static const double _chartLeft = 30.0;
  static const double _chartRight = 12.0;
  static const double _chartTop = 14.0;
  static const double _chartBottom = 24.0;

  final BytexAudioPlaybackService _audioService =
      BytexAudioPlaybackService.instance;
  late AudioDspSettings _settings;
  late BeatSyncSettings _beatSync;
  late int _mode; // 0: Balance, 1: 10-Band EQ, 2: Beat Sync
  int? _draggingBandIndex;

  @override
  void initState() {
    super.initState();
    _settings = _audioService.dspSettings;
    _beatSync = _audioService.beatSyncSettings;
    _mode = widget.initialMode.clamp(0, 2);
  }

  void _apply(AudioDspSettings next, {bool persistNow = false}) {
    setState(() => _settings = next);
    _audioService.setDspSettings(next, persistNow: persistNow);
  }

  void _applyBeatSync(BeatSyncSettings next, {bool persistNow = false}) {
    setState(() => _beatSync = next);
    _audioService.setBeatSyncSettings(next, persistNow: persistNow);
  }

  void _resetBeatSync() {
    HapticFeedback.selectionClick();
    _applyBeatSync(BeatSyncSettings.off, persistNow: true);
  }

  String _beatSyncStatusLabel() {
    if (_beatSync.hapticEnabled && _beatSync.flashlightEnabled) {
      return 'Haptics & Flash';
    }
    if (_beatSync.hapticEnabled) return 'Haptics active';
    if (_beatSync.flashlightEnabled) return 'Flashlight active';
    return 'Off';
  }

  void _togglePower(bool turnOn) {
    HapticFeedback.selectionClick();
    if (!turnOn) {
      _apply(_settings.copyWith(enabled: false), persistNow: true);
      return;
    }
    final hasCustomCurve = _settings.bandsDb.any((b) => b.abs() >= 0.05) ||
        _settings.bassPunch >= 0.01 ||
        _settings.vocalClarity >= 0.01 ||
        _settings.soundstage >= 0.01 ||
        _settings.preampDb.abs() >= 0.05;
    if (hasCustomCurve) {
      _apply(_settings.copyWith(enabled: true), persistNow: true);
    } else {
      _apply(AudioDspSettings.studioPunch, persistNow: true);
    }
  }

  void _selectPreset(AudioDspPreset preset) {
    HapticFeedback.selectionClick();
    _apply(preset.settings, persistNow: true);
  }

  void _resetToFlat() {
    HapticFeedback.selectionClick();
    _apply(AudioDspSettings.flat, persistNow: true);
  }

  String _formatSigned(double db) {
    final normalized = db.abs() < 0.05 ? 0.0 : db;
    final prefix = normalized > 0.04 ? '+' : '';
    return '$prefix${normalized.toStringAsFixed(1)}';
  }

  String _activeProfileLabel() {
    if (!_settings.isActive) return 'Off';
    for (final preset in AudioDspSettings.presets) {
      if (preset.id == _settings.presetId) {
        return preset.label;
      }
    }
    return 'Custom';
  }

  void _updateBandFromGraphOffset(Offset localPosition, Size size,
      {bool commit = false}) {
    final plotWidth = math.max(1.0, size.width - _chartLeft - _chartRight);
    final plotHeight = math.max(1.0, size.height - _chartTop - _chartBottom);
    final normX =
        ((localPosition.dx - _chartLeft) / plotWidth).clamp(0.0, 1.0);
    final normY =
        ((localPosition.dy - _chartTop) / plotHeight).clamp(0.0, 1.0);

    final logMin = math.log(32.0);
    final logSpan = math.log(16000.0) - logMin;
    final touchFreq = math.exp(logMin + normX * logSpan);

    int nearest = 0;
    double bestDist = double.infinity;
    for (int i = 0; i < _bandFreqs.length; i++) {
      final d = (math.log(_bandFreqs[i]) - math.log(touchFreq)).abs();
      if (d < bestDist) {
        bestDist = d;
        nearest = i;
      }
    }

    final rawDb = (0.5 - normY) * 24.0;
    final snappedDb = (rawDb * 2.0).round() / 2.0;
    final clampedDb = snappedDb.clamp(-12.0, 12.0).toDouble();

    setState(() {
      _draggingBandIndex = nearest;
    });
    _apply(_settings.copyWithBand(nearest, clampedDb), persistNow: commit);
  }

  void _finishGraphDrag() {
    if (_draggingBandIndex == null) return;
    setState(() => _draggingBandIndex = null);
    _audioService.setDspSettings(_settings, persistNow: true);
  }

  @override
  Widget build(BuildContext context) {
    final palette = _StudioPalette.of(context);
    final media = MediaQuery.of(context);
    final bottomInset = media.padding.bottom;
    final animDuration = media.disableAnimations
        ? Duration.zero
        : const Duration(milliseconds: 120);

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).maybePop(),
      },
      child: Focus(
        autofocus: true,
        child: Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: LiquidGlass(
              materialLevel: 3,
              blur: 28,
              refractStrength: 12.0,
              chromaticStrength: 1.0,
              enableJellyFeedback: false,
              customShadows: const [],
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(24)),
              tintColor: palette.sheetBg
                  .withValues(alpha: palette.isDark ? 0.94 : 0.95),
              padding: EdgeInsets.zero,
              child: SafeArea(
                top: false,
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(18, 10, 18, 16 + bottomInset),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 36,
                          height: 4,
                          decoration: BoxDecoration(
                            color: palette.rail,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      _buildHeader(palette),
                      const SizedBox(height: 14),
                      if (_mode != 2) ...[
                        _buildResponseCanvas(palette),
                        const SizedBox(height: 14),
                      ],
                      _ModeSegmentedSwitch(
                        palette: palette,
                        selectedIndex: _mode,
                        duration: animDuration,
                        onSelected: (index) {
                          HapticFeedback.selectionClick();
                          setState(() => _mode = index);
                        },
                      ),
                      if (_mode != 2) ...[
                        const SizedBox(height: 10),
                        _buildPresetRow(palette, animDuration),
                      ],
                      const SizedBox(height: 14),
                      if (_mode == 0)
                        _buildBalanceDeck(palette)
                      else if (_mode == 1)
                        _buildGraphicEqDeck(palette)
                      else
                        _buildBeatSyncDeck(palette),
                      if (!_audioService.isDspSupported) ...[
                        const SizedBox(height: 10),
                        Text(
                          _mode == 2
                              ? 'Settings are saved. Live beat haptics and flashlight run on Android.'
                              : 'Settings are saved. Live audio processing runs on Android.',
                          style: TextStyle(
                            color: palette.textSecondary,
                            fontSize: 12.5,
                            height: 1.35,
                          ),
                        ),
                      ],
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: ElevatedButton(
                          onPressed: () => Navigator.of(context).maybePop(),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: palette.accent,
                            foregroundColor: palette.onAccent,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          child: const Text(
                            'Close',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(_StudioPalette palette) {
    final isBeatSyncTab = _mode == 2;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isBeatSyncTab ? 'Beat Sync' : 'Sound',
                style: TextStyle(
                  color: palette.textPrimary,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                isBeatSyncTab ? _beatSyncStatusLabel() : _activeProfileLabel(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: palette.textSecondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
        Semantics(
          button: true,
          label: isBeatSyncTab
              ? 'Reset beat sync settings'
              : 'Reset sound settings',
          child: TextButton(
            onPressed: isBeatSyncTab ? _resetBeatSync : _resetToFlat,
            style: TextButton.styleFrom(
              foregroundColor: palette.textSecondary,
              minimumSize: const Size(48, 44),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            child: const Text(
              'Reset',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        if (!isBeatSyncTab) ...[
          const SizedBox(width: 4),
          Semantics(
            label: 'Sound processing',
            toggled: _settings.enabled,
            child: SizedBox(
              height: 44,
              child: Center(
                child: CupertinoSwitch(
                  value: _settings.enabled,
                  activeTrackColor: palette.accent,
                  onChanged: _togglePower,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildResponseCanvas(_StudioPalette palette) {
    final activeIdx = _draggingBandIndex;
    final activeReadout = activeIdx != null
        ? '${AudioDspSettings.bandLabels[activeIdx]} Hz  ${_formatSigned(_settings.bandsDb[activeIdx])} dB'
        : null;

    return Container(
      height: 152,
      width: double.infinity,
      decoration: BoxDecoration(
        color: palette.wellBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: palette.hairline, width: 1),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = Size(constraints.maxWidth, constraints.maxHeight);
          return Stack(
            children: [
              Positioned.fill(
                child: Semantics(
                  label: 'Frequency response graph',
                  hint: 'Drag across the graph to adjust frequency gain',
                  child: Listener(
                    onPointerDown: (e) =>
                        _updateBandFromGraphOffset(e.localPosition, size),
                    onPointerMove: (e) =>
                        _updateBandFromGraphOffset(e.localPosition, size),
                    onPointerUp: (_) => _finishGraphDrag(),
                    onPointerCancel: (_) => _finishGraphDrag(),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onVerticalDragStart: (_) {},
                      onVerticalDragUpdate: (_) {},
                      onHorizontalDragStart: (_) {},
                      onHorizontalDragUpdate: (_) {},
                      child: CustomPaint(
                        painter: _EqCurvePainter(
                          palette: palette,
                          settings: _settings,
                          activeBandIndex: _draggingBandIndex,
                          chartLeft: _chartLeft,
                          chartRight: _chartRight,
                          chartTop: _chartTop,
                          chartBottom: _chartBottom,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (activeReadout != null)
                Positioned(
                  right: 10,
                  top: 8,
                  child: IgnorePointer(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: palette.sheetBg,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: palette.hairline),
                      ),
                      child: Text(
                        activeReadout,
                        style: TextStyle(
                          color: palette.textPrimary,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildPresetRow(_StudioPalette palette, Duration animDuration) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: List.generate(AudioDspSettings.presets.length, (index) {
          final preset = AudioDspSettings.presets[index];
          final selected = _settings.presetId == preset.id &&
              (_settings.enabled || preset.id == 'flat');
          return Padding(
            padding: EdgeInsets.only(
              right: index < AudioDspSettings.presets.length - 1 ? 8 : 0,
            ),
            child: Semantics(
              button: true,
              selected: selected,
              label: preset.label,
              child: InkWell(
                onTap: () => _selectPreset(preset),
                borderRadius: BorderRadius.circular(8),
                child: AnimatedContainer(
                  duration: animDuration,
                  constraints:
                      const BoxConstraints(minWidth: 56, minHeight: 44),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: selected ? palette.selectedFill : palette.wellBg,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: selected ? palette.selectedFill : palette.rail,
                      width: selected ? 1.5 : 1.0,
                    ),
                  ),
                  child: Text(
                    preset.label,
                    style: TextStyle(
                      color: selected
                          ? palette.selectedText
                          : palette.textPrimary,
                      fontSize: 13,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildBalanceDeck(_StudioPalette palette) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _buildFaderRow(
          palette: palette,
          title: 'Bass Punch',
          description: 'Sub weight and kick impact',
          valueLabel: '${(_settings.bassPunch * 100).round()}%',
          value: _settings.bassPunch,
          min: 0.0,
          max: 1.0,
          step: 0.05,
          bipolar: false,
          onChanged: (v) => _apply(
            _settings.copyWith(
              enabled: true,
              presetId: 'custom',
              bassPunch: v,
            ),
          ),
        ),
        Divider(height: 1, thickness: 1, color: palette.hairline),
        _buildFaderRow(
          palette: palette,
          title: 'Vocal Clarity',
          description: 'Keeps voices clear in the center',
          valueLabel: '${(_settings.vocalClarity * 100).round()}%',
          value: _settings.vocalClarity,
          min: 0.0,
          max: 1.0,
          step: 0.05,
          bipolar: false,
          onChanged: (v) => _apply(
            _settings.copyWith(
              enabled: true,
              presetId: 'custom',
              vocalClarity: v,
            ),
          ),
        ),
        Divider(height: 1, thickness: 1, color: palette.hairline),
        _buildFaderRow(
          palette: palette,
          title: 'Soundstage',
          description: 'Widens instruments left and right',
          valueLabel: '${(_settings.soundstage * 100).round()}%',
          value: _settings.soundstage,
          min: 0.0,
          max: 1.0,
          step: 0.05,
          bipolar: false,
          onChanged: (v) => _apply(
            _settings.copyWith(
              enabled: true,
              presetId: 'custom',
              soundstage: v,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildGraphicEqDeck(_StudioPalette palette) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: List.generate(AudioDspSettings.bandCount, (i) {
              final db = _settings.bandsDb[i];
              final isBandActive = _settings.enabled && db.abs() >= 0.05;
              return SizedBox(
                width: 52,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _formatSigned(db),
                      style: TextStyle(
                        color: isBandActive
                            ? palette.textPrimary
                            : palette.textMuted,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 6),
                    _StudioVerticalFader(
                      palette: palette,
                      value: db,
                      min: -12.0,
                      max: 12.0,
                      step: 0.5,
                      enabled: _settings.enabled,
                      semanticLabel:
                          '${AudioDspSettings.bandLabels[i]} Hz band',
                      semanticValue: '${_formatSigned(db)} dB',
                      formatValue: (v) => '${_formatSigned(v)} dB',
                      onChanged: (v) => _apply(_settings.copyWithBand(i, v)),
                      onChangeEnd: () => _audioService.setDspSettings(
                        _settings,
                        persistNow: true,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      AudioDspSettings.bandLabels[i],
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              );
            }),
          ),
        ),
        const SizedBox(height: 12),
        Divider(height: 1, thickness: 1, color: palette.hairline),
        _buildFaderRow(
          palette: palette,
          title: 'Pre-Amp',
          description: 'Output level trim',
          valueLabel: '${_formatSigned(_settings.preampDb)} dB',
          value: _settings.preampDb,
          min: -6.0,
          max: 6.0,
          step: 0.5,
          bipolar: true,
          onChanged: (v) => _apply(
            _settings.copyWith(
              enabled: true,
              presetId: 'custom',
              preampDb: v,
            ),
          ),
        ),
        Divider(height: 1, thickness: 1, color: palette.hairline),
        _buildToggleRow(
          palette: palette,
          title: 'Subsonic Cut (28 Hz)',
          description: 'Trims low speaker rattle',
          semanticLabel: 'Subsonic Cut 28 Hz',
          value: _settings.subsonicFilter,
          onChanged: (v) {
            HapticFeedback.selectionClick();
            _apply(
              _settings.copyWith(subsonicFilter: v),
              persistNow: true,
            );
          },
        ),
      ],
    );
  }

  Widget _buildBeatSyncDeck(_StudioPalette palette) {
    final caps = _audioService.beatSyncCapabilities;
    final canHaptic = !_audioService.isDspSupported || caps.hasVibrator;
    final canFlash = !_audioService.isDspSupported || caps.hasFlashlight;
    final isVocal = _beatSync.isVocalMode;
    final isMelody = _beatSync.isMelodyMode;
    final isMelodyBeat = !isVocal && isMelody;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Response Feel',
                          style: TextStyle(
                            color: palette.textPrimary,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          isVocal
                              ? 'Isolates lead vocal and melody notes with clean silent rests'
                              : isMelodyBeat
                                  ? 'Distinct haptic textures and light cues for melody, kick, and snare'
                                  : 'Fires crisp pulses on kick and snare hits only',
                          style: TextStyle(
                            color: palette.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Container(
                height: 44,
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: palette.wellBg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: palette.hairline, width: 1),
                ),
                child: Row(
                  children: [
                    _buildSyncFeelButton(
                      palette: palette,
                      label: 'Melody',
                      selected: isVocal,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        _applyBeatSync(
                          _beatSync.copyWith(
                            syncMode: BeatSyncSettings.modeVocal,
                          ),
                          persistNow: true,
                        );
                      },
                    ),
                    _buildSyncFeelButton(
                      palette: palette,
                      label: 'Melody & Beat',
                      selected: isMelodyBeat,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        _applyBeatSync(
                          _beatSync.copyWith(
                            syncMode: BeatSyncSettings.modeMelody,
                          ),
                          persistNow: true,
                        );
                      },
                    ),
                    _buildSyncFeelButton(
                      palette: palette,
                      label: 'Beat Only',
                      selected: !isMelody,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        _applyBeatSync(
                          _beatSync.copyWith(
                            syncMode: BeatSyncSettings.modeBeat,
                          ),
                          persistNow: true,
                        );
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Divider(height: 1, thickness: 1, color: palette.hairline),
        _buildToggleRow(
          palette: palette,
          title: 'Music Haptics',
          description: canHaptic
              ? (isVocal
                  ? 'Multi-texture vocal melody notes with clean phrasing gaps'
                  : isMelodyBeat
                      ? 'Distinct pitch notes, deep kick thuds, and snare double-snaps'
                      : 'Pulses phone vibration to bass and drums')
              : 'Vibration motor is unavailable on this device',
          semanticLabel: 'Music Haptics',
          value: canHaptic ? _beatSync.hapticEnabled : false,
          onChanged: canHaptic
              ? (v) {
                  HapticFeedback.selectionClick();
                  _applyBeatSync(
                    _beatSync.copyWith(hapticEnabled: v),
                    persistNow: true,
                  );
                }
              : null,
        ),
        _buildFaderRow(
          palette: palette,
          title: 'Haptic Strength',
          description: isVocal
              ? 'Dynamic expression for melody phrasing and rises'
              : isMelodyBeat
                  ? 'Dynamic range for melody gestures and drum textures'
                  : 'Impact force for kick and snare hits',
          valueLabel: '${(_beatSync.hapticIntensity * 100).round()}%',
          value: _beatSync.hapticIntensity,
          min: 0.15,
          max: 1.0,
          step: 0.05,
          bipolar: false,
          enabledOverride: canHaptic && _beatSync.hapticEnabled,
          interactive: canHaptic,
          onChanged: (v) => _applyBeatSync(
            _beatSync.copyWith(hapticEnabled: true, hapticIntensity: v),
          ),
          onChangeEndOverride: () =>
              _audioService.setBeatSyncSettings(_beatSync, persistNow: true),
        ),
        Divider(height: 1, thickness: 1, color: palette.hairline),
        _buildToggleRow(
          palette: palette,
          title: 'Flashlight Sync',
          description: canFlash
              ? (isVocal
                  ? 'Note-by-note melody flashes with pitch-black rests'
                  : isMelodyBeat
                      ? 'High-contrast melody brightness and beat flashes, dark on rests'
                      : 'Pulses rear LED on beats, stops on pause')
              : 'Camera flash is unavailable on this device',
          semanticLabel: 'Flashlight Sync',
          value: canFlash ? _beatSync.flashlightEnabled : false,
          onChanged: canFlash
              ? (v) {
                  HapticFeedback.selectionClick();
                  _applyBeatSync(
                    _beatSync.copyWith(flashlightEnabled: v),
                    persistNow: true,
                  );
                }
              : null,
        ),
        _buildFaderRow(
          palette: palette,
          title: 'Flash Brightness',
          description: caps.hasVariableTorch
              ? 'Controls LED modulation level and peak brightness'
              : 'Controls melody pulse sensitivity and flash length',
          valueLabel: '${(_beatSync.flashlightIntensity * 100).round()}%',
          value: _beatSync.flashlightIntensity,
          min: 0.15,
          max: 1.0,
          step: 0.05,
          bipolar: false,
          enabledOverride: canFlash && _beatSync.flashlightEnabled,
          interactive: canFlash,
          onChanged: (v) => _applyBeatSync(
            _beatSync.copyWith(flashlightEnabled: true, flashlightIntensity: v),
          ),
          onChangeEndOverride: () =>
              _audioService.setBeatSyncSettings(_beatSync, persistNow: true),
        ),
        Divider(height: 1, thickness: 1, color: palette.hairline),
        _buildFaderRow(
          palette: palette,
          title: 'Sync Timing',
          description: 'Fine-tune for Bluetooth or speaker offset',
          valueLabel: _beatSync.syncDelayMs > 0
              ? '+${_beatSync.syncDelayMs} ms'
              : '${_beatSync.syncDelayMs} ms',
          value: _beatSync.syncDelayMs.toDouble(),
          min: -200.0,
          max: 200.0,
          step: 5.0,
          bipolar: true,
          enabledOverride: _beatSync.isActive,
          formatValueOverride: (v) {
            final ms = v.round();
            return ms > 0 ? '+$ms ms' : '$ms ms';
          },
          onChanged: (v) => _applyBeatSync(
            _beatSync.copyWith(syncDelayMs: v.round()),
          ),
          onChangeEndOverride: () =>
              _audioService.setBeatSyncSettings(_beatSync, persistNow: true),
        ),
      ],
    );
  }

  Widget _buildSyncFeelButton({
    required _StudioPalette palette,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(7),
          child: AnimatedContainer(
            duration: MediaQuery.of(context).disableAnimations
                ? Duration.zero
                : const Duration(milliseconds: 140),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            decoration: BoxDecoration(
              color: selected ? palette.selectedFill : Colors.transparent,
              borderRadius: BorderRadius.circular(7),
            ),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: selected ? palette.selectedText : palette.textSecondary,
                fontSize: 12,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildToggleRow({
    required _StudioPalette palette,
    required String title,
    required String description,
    required String semanticLabel,
    required bool value,
    required ValueChanged<bool>? onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  description,
                  style: TextStyle(
                    color: palette.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          Semantics(
            label: semanticLabel,
            toggled: value,
            enabled: onChanged != null,
            child: SizedBox(
              height: 48,
              child: Center(
                child: CupertinoSwitch(
                  value: value,
                  activeTrackColor: palette.accent,
                  onChanged: onChanged,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFaderRow({
    required _StudioPalette palette,
    required String title,
    required String description,
    required String valueLabel,
    required double value,
    required double min,
    required double max,
    required double step,
    required bool bipolar,
    required ValueChanged<double> onChanged,
    bool? enabledOverride,
    bool interactive = true,
    String Function(double)? formatValueOverride,
    VoidCallback? onChangeEndOverride,
  }) {
    final active = enabledOverride ?? _settings.enabled;
    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      description,
                      style: TextStyle(
                        color: palette.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                valueLabel,
                style: TextStyle(
                  color: active ? palette.textPrimary : palette.textSecondary,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          _StudioFader(
            palette: palette,
            value: value,
            min: min,
            max: max,
            step: step,
            bipolar: bipolar,
            enabled: active,
            interactive: interactive,
            semanticLabel: title,
            semanticValue: valueLabel,
            formatValue: formatValueOverride ??
                (v) => bipolar
                    ? '${_formatSigned(v)} dB'
                    : '${(v * 100).round()}%',
            onChanged: onChanged,
            onChangeEnd: onChangeEndOverride ??
                () => _audioService.setDspSettings(_settings, persistNow: true),
          ),
        ],
      ),
    );
  }
}

class _ModeSegmentedSwitch extends StatelessWidget {
  final _StudioPalette palette;
  final int selectedIndex;
  final Duration duration;
  final ValueChanged<int> onSelected;

  const _ModeSegmentedSwitch({
    required this.palette,
    required this.selectedIndex,
    required this.duration,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    const labels = ['Balance', '10-Band EQ', 'Beat Sync'];
    return Container(
      height: 44,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: palette.wellBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: palette.hairline, width: 1),
      ),
      child: Row(
        children: List.generate(labels.length, (i) {
          final isSelected = selectedIndex == i;
          return Expanded(
            child: Semantics(
              button: true,
              selected: isSelected,
              label: labels[i],
              child: InkWell(
                onTap: () => onSelected(i),
                borderRadius: BorderRadius.circular(7),
                child: AnimatedContainer(
                  duration: duration,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color:
                        isSelected ? palette.selectedFill : Colors.transparent,
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Text(
                    labels[i],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: isSelected
                          ? palette.selectedText
                          : palette.textSecondary,
                      fontSize: 13,
                      fontWeight:
                          isSelected ? FontWeight.w700 : FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }
}

class _StudioFader extends StatefulWidget {
  final _StudioPalette palette;
  final double value;
  final double min;
  final double max;
  final double step;
  final bool bipolar;
  final bool enabled;
  final bool interactive;
  final String semanticLabel;
  final String semanticValue;
  final String Function(double) formatValue;
  final ValueChanged<double> onChanged;
  final VoidCallback onChangeEnd;

  const _StudioFader({
    required this.palette,
    required this.value,
    required this.min,
    required this.max,
    required this.step,
    required this.bipolar,
    required this.enabled,
    this.interactive = true,
    required this.semanticLabel,
    required this.semanticValue,
    required this.formatValue,
    required this.onChanged,
    required this.onChangeEnd,
  });

  @override
  State<_StudioFader> createState() => _StudioFaderState();
}

class _StudioFaderState extends State<_StudioFader> {
  static const double _thumbW = 14.0;
  bool _focused = false;

  double _snap(double raw) {
    final stepped = (raw / widget.step).round() * widget.step;
    return stepped.clamp(widget.min, widget.max).toDouble();
  }

  void _updateFromDx(double dx, double width) {
    final travel = math.max(1.0, width - _thumbW);
    final t = ((dx - _thumbW * 0.5) / travel).clamp(0.0, 1.0);
    final raw = widget.min + t * (widget.max - widget.min);
    final next = _snap(raw);
    if ((next - widget.value).abs() > 1e-6) {
      widget.onChanged(next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final span = math.max(1e-6, widget.max - widget.min);
    final t = ((widget.value - widget.min) / span).clamp(0.0, 1.0);

    return Focus(
      canRequestFocus: widget.interactive,
      onFocusChange: (f) => setState(() => _focused = f),
      onKeyEvent: (_, event) {
        if (!widget.interactive) return KeyEventResult.ignored;
        if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
          return KeyEventResult.ignored;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowRight ||
            event.logicalKey == LogicalKeyboardKey.arrowUp) {
          widget.onChanged(_snap(widget.value + widget.step));
          widget.onChangeEnd();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowLeft ||
            event.logicalKey == LogicalKeyboardKey.arrowDown) {
          widget.onChanged(_snap(widget.value - widget.step));
          widget.onChangeEnd();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Semantics(
        slider: true,
        enabled: widget.interactive,
        label: widget.semanticLabel,
        value: widget.semanticValue,
        increasedValue: widget.formatValue(_snap(widget.value + widget.step)),
        decreasedValue: widget.formatValue(_snap(widget.value - widget.step)),
        onIncrease: widget.interactive
            ? () {
                widget.onChanged(_snap(widget.value + widget.step));
                widget.onChangeEnd();
              }
            : null,
        onDecrease: widget.interactive
            ? () {
                widget.onChanged(_snap(widget.value - widget.step));
                widget.onChangeEnd();
              }
            : null,
        child: MouseRegion(
          cursor: widget.interactive
              ? SystemMouseCursors.click
              : SystemMouseCursors.basic,
          child: SizedBox(
            height: 48,
            width: double.infinity,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final w = constraints.maxWidth;
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: widget.interactive
                      ? (d) {
                          _updateFromDx(d.localPosition.dx, w);
                          widget.onChangeEnd();
                        }
                      : null,
                  onHorizontalDragStart: widget.interactive
                      ? (d) => _updateFromDx(d.localPosition.dx, w)
                      : null,
                  onHorizontalDragUpdate: widget.interactive
                      ? (d) => _updateFromDx(d.localPosition.dx, w)
                      : null,
                  onHorizontalDragEnd:
                      widget.interactive ? (_) => widget.onChangeEnd() : null,
                  onHorizontalDragCancel:
                      widget.interactive ? widget.onChangeEnd : null,
                  child: Container(
                    decoration: _focused
                        ? BoxDecoration(
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: widget.palette.accent,
                              width: 1.5,
                            ),
                          )
                        : null,
                    child: CustomPaint(
                      painter: _HorizontalFaderPainter(
                        palette: widget.palette,
                        fraction: t,
                        bipolar: widget.bipolar,
                        enabled: widget.enabled,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _HorizontalFaderPainter extends CustomPainter {
  final _StudioPalette palette;
  final double fraction;
  final bool bipolar;
  final bool enabled;

  _HorizontalFaderPainter({
    required this.palette,
    required this.fraction,
    required this.bipolar,
    required this.enabled,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const thumbW = 14.0;
    const thumbH = 24.0;
    const left = thumbW * 0.5;
    final right = size.width - thumbW * 0.5;
    final travel = math.max(1.0, right - left);
    final cy = size.height * 0.5;
    final thumbX = left + travel * fraction;

    final trackRRect = RRect.fromRectAndRadius(
      Rect.fromLTRB(left, cy - 2.0, right, cy + 2.0),
      const Radius.circular(2.0),
    );
    canvas.drawRRect(trackRRect, Paint()..color = palette.rail);

    if (bipolar) {
      final zeroX = left + travel * 0.5;
      canvas.drawRect(
        Rect.fromCenter(center: Offset(zeroX, cy), width: 2, height: 10),
        Paint()..color = palette.textMuted,
      );
    }

    final activeStart = bipolar ? left + travel * 0.5 : left;
    final fillLeft = math.min(activeStart, thumbX);
    final fillRight = math.max(activeStart, thumbX);
    if (fillRight - fillLeft > 0.5) {
      final fillColor = enabled ? palette.accent : palette.textSecondary;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(fillLeft, cy - 2.0, fillRight, cy + 2.0),
          const Radius.circular(2.0),
        ),
        Paint()..color = fillColor,
      );
    }

    final capRect = Rect.fromCenter(
      center: Offset(thumbX, cy),
      width: thumbW,
      height: thumbH,
    );
    final capRRect =
        RRect.fromRectAndRadius(capRect, const Radius.circular(4.0));
    canvas.drawRRect(capRRect, Paint()..color = palette.textPrimary);
    canvas.drawRRect(
      capRRect,
      Paint()
        ..color = palette.sheetBg
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
    canvas.drawLine(
      Offset(thumbX, cy - 6.0),
      Offset(thumbX, cy + 6.0),
      Paint()
        ..color = palette.sheetBg
        ..strokeWidth = 1.6,
    );
  }

  @override
  bool shouldRepaint(covariant _HorizontalFaderPainter oldDelegate) {
    return oldDelegate.fraction != fraction ||
        oldDelegate.enabled != enabled ||
        oldDelegate.bipolar != bipolar ||
        oldDelegate.palette.isDark != palette.isDark;
  }
}

class _StudioVerticalFader extends StatefulWidget {
  final _StudioPalette palette;
  final double value;
  final double min;
  final double max;
  final double step;
  final bool enabled;
  final String semanticLabel;
  final String semanticValue;
  final String Function(double) formatValue;
  final ValueChanged<double> onChanged;
  final VoidCallback onChangeEnd;

  const _StudioVerticalFader({
    required this.palette,
    required this.value,
    required this.min,
    required this.max,
    required this.step,
    required this.enabled,
    required this.semanticLabel,
    required this.semanticValue,
    required this.formatValue,
    required this.onChanged,
    required this.onChangeEnd,
  });

  @override
  State<_StudioVerticalFader> createState() => _StudioVerticalFaderState();
}

class _StudioVerticalFaderState extends State<_StudioVerticalFader> {
  static const double _thumbH = 14.0;
  bool _focused = false;

  double _snap(double raw) {
    final stepped = (raw / widget.step).round() * widget.step;
    return stepped.clamp(widget.min, widget.max).toDouble();
  }

  void _updateFromDy(double dy, double height) {
    final travel = math.max(1.0, height - _thumbH);
    final tFromTop = ((dy - _thumbH * 0.5) / travel).clamp(0.0, 1.0);
    final normValue = 1.0 - tFromTop;
    final next = _snap(widget.min + normValue * (widget.max - widget.min));
    if ((next - widget.value).abs() > 1e-6) {
      widget.onChanged(next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final span = math.max(1e-6, widget.max - widget.min);
    final norm = ((widget.value - widget.min) / span).clamp(0.0, 1.0);

    return Focus(
      onFocusChange: (f) => setState(() => _focused = f),
      onKeyEvent: (_, event) {
        if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
          return KeyEventResult.ignored;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
          widget.onChanged(_snap(widget.value + widget.step));
          widget.onChangeEnd();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
          widget.onChanged(_snap(widget.value - widget.step));
          widget.onChangeEnd();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Semantics(
        slider: true,
        label: widget.semanticLabel,
        value: widget.semanticValue,
        increasedValue: widget.formatValue(_snap(widget.value + widget.step)),
        decreasedValue: widget.formatValue(_snap(widget.value - widget.step)),
        onIncrease: () {
          widget.onChanged(_snap(widget.value + widget.step));
          widget.onChangeEnd();
        },
        onDecrease: () {
          widget.onChanged(_snap(widget.value - widget.step));
          widget.onChangeEnd();
        },
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: SizedBox(
            width: 52,
            height: 156,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final h = constraints.maxHeight;
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (d) {
                    _updateFromDy(d.localPosition.dy, h);
                    widget.onChangeEnd();
                  },
                  onVerticalDragStart: (d) =>
                      _updateFromDy(d.localPosition.dy, h),
                  onVerticalDragUpdate: (d) =>
                      _updateFromDy(d.localPosition.dy, h),
                  onVerticalDragEnd: (_) => widget.onChangeEnd(),
                  onVerticalDragCancel: widget.onChangeEnd,
                  child: Container(
                    decoration: _focused
                        ? BoxDecoration(
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: widget.palette.accent,
                              width: 1.5,
                            ),
                          )
                        : null,
                    child: CustomPaint(
                      painter: _VerticalFaderPainter(
                        palette: widget.palette,
                        normValue: norm,
                        enabled: widget.enabled,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _VerticalFaderPainter extends CustomPainter {
  final _StudioPalette palette;
  final double normValue;
  final bool enabled;

  _VerticalFaderPainter({
    required this.palette,
    required this.normValue,
    required this.enabled,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const thumbW = 28.0;
    const thumbH = 14.0;
    const top = thumbH * 0.5;
    final bottom = size.height - thumbH * 0.5;
    final travel = math.max(1.0, bottom - top);
    final cx = size.width * 0.5;
    final zeroY = top + travel * 0.5;
    final thumbY = top + travel * (1.0 - normValue);

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(cx - 2.0, top, cx + 2.0, bottom),
        const Radius.circular(2.0),
      ),
      Paint()..color = palette.rail,
    );

    canvas.drawRect(
      Rect.fromCenter(center: Offset(cx, zeroY), width: 12, height: 2),
      Paint()..color = palette.textMuted,
    );

    final fillTop = math.min(zeroY, thumbY);
    final fillBottom = math.max(zeroY, thumbY);
    if (fillBottom - fillTop > 0.5) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(cx - 2.0, fillTop, cx + 2.0, fillBottom),
          const Radius.circular(2.0),
        ),
        Paint()..color = enabled ? palette.accent : palette.textSecondary,
      );
    }

    final capRect = Rect.fromCenter(
      center: Offset(cx, thumbY),
      width: thumbW,
      height: thumbH,
    );
    final capRRect =
        RRect.fromRectAndRadius(capRect, const Radius.circular(4.0));
    canvas.drawRRect(capRRect, Paint()..color = palette.textPrimary);
    canvas.drawRRect(
      capRRect,
      Paint()
        ..color = palette.sheetBg
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
    canvas.drawLine(
      Offset(cx - 7.0, thumbY),
      Offset(cx + 7.0, thumbY),
      Paint()
        ..color = palette.sheetBg
        ..strokeWidth = 1.6,
    );
  }

  @override
  bool shouldRepaint(covariant _VerticalFaderPainter oldDelegate) {
    return oldDelegate.normValue != normValue ||
        oldDelegate.enabled != enabled ||
        oldDelegate.palette.isDark != palette.isDark;
  }
}

class _EqCurvePainter extends CustomPainter {
  static const List<double> _bandFreqs = [
    32,
    64,
    125,
    250,
    500,
    1000,
    2000,
    4000,
    8000,
    16000,
  ];
  static const List<(double, String)> _xTicks = [
    (64, '64'),
    (250, '250'),
    (1000, '1k'),
    (4000, '4k'),
    (16000, '16k'),
  ];

  final _StudioPalette palette;
  final AudioDspSettings settings;
  final int? activeBandIndex;
  final double chartLeft;
  final double chartRight;
  final double chartTop;
  final double chartBottom;

  _EqCurvePainter({
    required this.palette,
    required this.settings,
    required this.activeBandIndex,
    required this.chartLeft,
    required this.chartRight,
    required this.chartTop,
    required this.chartBottom,
  });

  double _xForFreq(double freqHz, double plotWidth) {
    final logMin = math.log(32.0);
    final logSpan = math.log(16000.0) - logMin;
    final norm = ((math.log(freqHz) - logMin) / logSpan).clamp(0.0, 1.0);
    return chartLeft + norm * plotWidth;
  }

  double _combinedGainAt(double freqHz) {
    if (!settings.enabled) return 0.0;
    final logF = math.log(freqHz);
    const double sigmaOct = 0.62;
    const double sigmaLn = sigmaOct * 0.69314718;

    double eqSum = 0.0;
    double weightSum = 0.0;
    for (int i = 0; i < _bandFreqs.length; i++) {
      final d = logF - math.log(_bandFreqs[i]);
      final w = math.exp(-(d * d) / (2.0 * sigmaLn * sigmaLn));
      eqSum += settings.bandsDb[i] * w;
      weightSum += w;
    }
    double db = weightSum > 1e-6 ? (eqSum / math.max(1.0, weightSum * 0.9)) : 0;

    // Bass Punch sub warmth + 235 Hz mud carve + Vocal Clarity + Air response
    final subShape = math.exp(-math.pow((logF - math.log(72.0)) / 0.68, 2));
    db += settings.bassPunch * 2.2 * subShape;

    final lowAvg =
        (settings.bandsDb[0] + settings.bandsDb[1] + settings.bandsDb[2]) / 3.0;
    final mudDepth = math.min(
      2.4,
      math.max(0.0, lowAvg) * 0.25 + settings.vocalClarity * 1.1,
    );
    final mudShape = math.exp(-math.pow((logF - math.log(235.0)) / 0.36, 2));
    db -= mudDepth * mudShape;

    final presShape =
        math.exp(-math.pow((logF - math.log(2650.0)) / 0.52, 2));
    final bodyShape = math.exp(-math.pow((logF - math.log(880.0)) / 0.58, 2));
    final airShape =
        1.0 / (1.0 + math.exp(-(logF - math.log(9200.0)) / 0.35));
    db += settings.vocalClarity *
        (3.8 * presShape + 1.4 * bodyShape + 1.6 * airShape);

    return db.clamp(-12.0, 12.0);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final plotWidth = math.max(1.0, size.width - chartLeft - chartRight);
    final plotHeight = math.max(1.0, size.height - chartTop - chartBottom);
    final zeroY = chartTop + plotHeight * 0.5;

    final gridPaint = Paint()
      ..color = palette.hairline
      ..strokeWidth = 1.0;

    // Horizontal reference grid (+6, 0, -6 dB)
    for (final normY in [0.25, 0.5, 0.75]) {
      final y = chartTop + plotHeight * normY;
      canvas.drawLine(
        Offset(chartLeft, y),
        Offset(chartLeft + plotWidth, y),
        gridPaint,
      );
    }

    // Crossover hairlines @ 170 Hz & 3400 Hz
    final crossPaint = Paint()
      ..color = palette.hairline
      ..strokeWidth = 0.8;
    for (final crossHz in [170.0, 3400.0]) {
      final x = _xForFreq(crossHz, plotWidth);
      canvas.drawLine(
        Offset(x, chartTop),
        Offset(x, chartTop + plotHeight),
        crossPaint,
      );
    }

    // Left axis labels (+12, 0, -12)
    final axisStyle = TextStyle(
      color: palette.textMuted,
      fontSize: 11,
      fontWeight: FontWeight.w500,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    void paintLeftLabel(String text, double yCenter) {
      final tp = TextPainter(
        text: TextSpan(text: text, style: axisStyle),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
        canvas,
        Offset(chartLeft - tp.width - 5, yCenter - tp.height * 0.5),
      );
    }

    paintLeftLabel('+12', chartTop + 4);
    paintLeftLabel('0', zeroY);
    paintLeftLabel('-12', chartTop + plotHeight - 4);

    // Bottom frequency labels
    for (final (freq, label) in _xTicks) {
      final x = _xForFreq(freq, plotWidth);
      final tp = TextPainter(
        text: TextSpan(text: label, style: axisStyle),
        textDirection: TextDirection.ltr,
      )..layout();
      final clampedX =
          (x - tp.width * 0.5).clamp(chartLeft, size.width - tp.width - 4);
      tp.paint(canvas, Offset(clampedX, chartTop + plotHeight + 5));
    }

    // Smooth frequency response path (72 log samples)
    const sampleCount = 72;
    final logMin = math.log(32.0);
    final logSpan = math.log(16000.0) - logMin;
    final pts = <Offset>[];
    for (int k = 0; k < sampleCount; k++) {
      final frac = k / (sampleCount - 1);
      final freq = math.exp(logMin + frac * logSpan);
      final db = _combinedGainAt(freq);
      final x = chartLeft + frac * plotWidth;
      final y = zeroY - (db / 12.0) * (plotHeight * 0.45);
      pts.add(Offset(x, y));
    }

    final linePath = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (int i = 0; i < pts.length - 1; i++) {
      final p0 = pts[i];
      final p1 = pts[i + 1];
      final midX = (p0.dx + p1.dx) * 0.5;
      linePath.cubicTo(midX, p0.dy, midX, p1.dy, p1.dx, p1.dy);
    }

    final activeStroke =
        settings.enabled ? palette.accent : palette.rail;

    if (settings.enabled) {
      final fillPath = Path.from(linePath)
        ..lineTo(pts.last.dx, zeroY)
        ..lineTo(pts.first.dx, zeroY)
        ..close();
      canvas.drawPath(
        fillPath,
        Paint()
          ..color = activeStroke.withValues(alpha: 0.14)
          ..style = PaintingStyle.fill,
      );
    }

    canvas.drawPath(
      linePath,
      Paint()
        ..color = activeStroke
        ..strokeWidth = 2.0
        ..style = PaintingStyle.stroke,
    );

    // Subtle band handle points & active drag cursor
    for (int i = 0; i < _bandFreqs.length; i++) {
      final x = _xForFreq(_bandFreqs[i], plotWidth);
      final bandDb = settings.enabled ? settings.bandsDb[i] : 0.0;
      final y = zeroY - (bandDb / 12.0) * (plotHeight * 0.45);
      final isDragged = activeBandIndex == i;

      if (isDragged) {
        canvas.drawLine(
          Offset(x, chartTop),
          Offset(x, chartTop + plotHeight),
          Paint()
            ..color = palette.accent.withValues(alpha: 0.45)
            ..strokeWidth = 1.0,
        );
        canvas.drawCircle(Offset(x, y), 6.0, Paint()..color = palette.accent);
        canvas.drawCircle(
          Offset(x, y),
          2.6,
          Paint()..color = palette.sheetBg,
        );
      } else {
        canvas.drawCircle(
          Offset(x, y),
          2.2,
          Paint()
            ..color = settings.enabled ? palette.textPrimary : palette.textMuted,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _EqCurvePainter oldDelegate) {
    if (oldDelegate.palette.isDark != palette.isDark ||
        oldDelegate.activeBandIndex != activeBandIndex ||
        oldDelegate.settings.enabled != settings.enabled ||
        (oldDelegate.settings.bassPunch - settings.bassPunch).abs() > 0.005 ||
        (oldDelegate.settings.vocalClarity - settings.vocalClarity).abs() >
            0.005 ||
        (oldDelegate.settings.soundstage - settings.soundstage).abs() > 0.005) {
      return true;
    }
    for (int i = 0; i < settings.bandsDb.length; i++) {
      if ((oldDelegate.settings.bandsDb[i] - settings.bandsDb[i]).abs() >
          0.01) {
        return true;
      }
    }
    return false;
  }
}
