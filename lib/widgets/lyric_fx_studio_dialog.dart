import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/cloud_file.dart';
import '../models/lyric_model.dart';
import '../models/lyric_fx_model.dart';
import '../services/lyric_fx_service.dart';
import '../services/lyrics_service.dart';
import '../services/bytex_audio_playback_service.dart';

/// Studio Penyunting Keyframe & Animasi Abjad Lirik (Lyric FX Studio)
/// Membolehkan pengguna menetapkan secara manual:
/// - Minit / Saat bila animasi bermula
/// - Lirik mana & abjad mana
/// - Posisi mana (Tengah, Kiri, Kanan)
/// - Animasi mana (Pulse, Bertukar Warna, Disappear, Mengecil, Bounce, Glow)
/// - Eksport / Import ke format YAML bersepadu (termasuk Standard & Enhanced LRC)
class LyricFxStudioDialog extends StatefulWidget {
  final CloudFile file;

  const LyricFxStudioDialog({super.key, required this.file});

  static Future<void> show(BuildContext context, {required CloudFile file}) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => LyricFxStudioDialog(file: file),
    );
  }

  @override
  State<LyricFxStudioDialog> createState() => _LyricFxStudioDialogState();
}

class _LyricFxStudioDialogState extends State<LyricFxStudioDialog>
    with SingleTickerProviderStateMixin {
  late TabController _tabCtrl;
  LyricFxDocument? _doc;
  SongLyrics? _lyrics;
  bool _loading = true;

  // Keyframe Editor Form State
  int _selectedLineIndex = 0;
  Duration _currentTime = Duration.zero;
  String _selectedPosition = 'center';
  final Set<int> _selectedCharIndices = {};
  LyricFxAnimationType _selectedAnim = LyricFxAnimationType.pulse;
  String _selectedColorHex = '#A855F7';

  final List<String> _presetColors = [
    '#A855F7', // Purple
    '#FF2D55', // Apple Pink/Red
    '#0A84FF', // Electric Blue
    '#30D158', // Neon Green
    '#FF9F0A', // Amber Orange
    '#64D2FF', // Cyan
  ];

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 2, vsync: this);
    _loadData();
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    final lyrics = await LyricsService().getLyrics(widget.file);
    final doc = await LyricFxService().getDocument(widget.file);

    // Initial time from player position if active
    final playbackPos = BytexAudioPlaybackService.instance.position;

    if (mounted) {
      setState(() {
        _lyrics = lyrics;
        _doc = doc;
        _currentTime =
            playbackPos > Duration.zero ? playbackPos : Duration.zero;
        _loading = false;
        if (lyrics != null && lyrics.lines.isNotEmpty) {
          final activeLine = lyrics.getActiveLineIndex(_currentTime);
          _selectedLineIndex = activeLine >= 0 ? activeLine : 0;
        }
      });
    }
  }

  void _syncCurrentPlaybackTime() {
    final pos = BytexAudioPlaybackService.instance.position;
    setState(() {
      _currentTime = pos;
      if (_lyrics != null && _lyrics!.lines.isNotEmpty) {
        final active = _lyrics!.getActiveLineIndex(pos);
        if (active >= 0) _selectedLineIndex = active;
      }
    });
    HapticFeedback.mediumImpact();
  }

  Future<void> _saveCurrentKeyframe() async {
    if (_doc == null || _lyrics == null || _lyrics!.lines.isEmpty) return;

    final lineText = _lyrics!.lines[_selectedLineIndex].text;
    final List<LyricCharFx> charFxs = [];

    if (_selectedCharIndices.isEmpty) {
      // Apply to all characters in this line
      for (int i = 0; i < lineText.length; i++) {
        final ch = lineText[i];
        if (ch.trim().isEmpty) continue;
        charFxs.add(LyricCharFx(
          char: ch,
          animation: _selectedAnim,
          colorHex: _selectedAnim == LyricFxAnimationType.colorShift
              ? _selectedColorHex
              : null,
        ));
      }
    } else {
      // Apply to chosen character indices
      for (final idx in _selectedCharIndices) {
        if (idx < lineText.length) {
          charFxs.add(LyricCharFx(
            char: lineText[idx],
            animation: _selectedAnim,
            colorHex: _selectedAnim == LyricFxAnimationType.colorShift
                ? _selectedColorHex
                : null,
          ));
        }
      }
    }

    final newKeyframe = LyricFxKeyframe(
      time: _currentTime,
      lineIndex: _selectedLineIndex,
      position: _selectedPosition,
      charEffects: charFxs,
    );

    await LyricFxService().saveKeyframe(widget.file, newKeyframe);
    await _loadData();

    if (mounted) {
      HapticFeedback.mediumImpact();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Keyframe ${newKeyframe.formattedTimestamp} saved.'),
          duration: const Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
          backgroundColor: const Color(0xFF1E1E22),
        ),
      );
    }
  }

  void _showYamlViewer() {
    if (_doc == null) return;
    final yamlString = _doc!.toYaml();

    showCupertinoModalPopup(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title:
            const Text('Complete YAML specification (Standard + Enhanced LRC + FX)'),
        message: Text(
          'This YAML contains Standard and Enhanced LRC lyrics, plus all character-animation settings.\nCopy or save it for later.',
          style: TextStyle(color: Colors.white.withValues(alpha: 0.7)),
        ),
        actions: [
          CupertinoActionSheetAction(
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(CupertinoIcons.doc_on_clipboard, size: 18),
                SizedBox(width: 8),
                Text('Copy YAML text to clipboard'),
              ],
            ),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: yamlString));
              Navigator.pop(ctx);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('YAML text copied to clipboard.')),
              );
            },
          ),
          CupertinoActionSheetAction(
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(CupertinoIcons.film, color: Color(0xFFA855F7), size: 18),
                SizedBox(width: 8),
                Text('Copy .ASS Format (Karaoke / VLC / MX Player)'),
              ],
            ),
            onPressed: () {
              final assString = _doc!.toAss();
              Clipboard.setData(ClipboardData(text: assString));
              Navigator.pop(ctx);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                    content: Text(
                        'ASS subtitle copied. Ready for an external player.')),
              );
            },
          ),
          CupertinoActionSheetAction(
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(CupertinoIcons.square_arrow_down, size: 18),
                SizedBox(width: 8),
                Text('Import / Paste New YAML'),
              ],
            ),
            onPressed: () {
              Navigator.pop(ctx);
              _showImportYamlDialog();
            },
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Close'),
        ),
      ),
    );
  }

  void _showImportYamlDialog() {
    final textCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E22),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Import YAML Format',
            style: TextStyle(color: Colors.white, fontSize: 17)),
        content: SizedBox(
          width: double.maxFinite,
          height: 250,
          child: TextField(
            controller: textCtrl,
            maxLines: null,
            expands: true,
            style: const TextStyle(
                color: Colors.white, fontSize: 12, fontFamily: 'monospace'),
            decoration: InputDecoration(
              hintText: 'Paste lyrics YAML here…',
              hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.3)),
              filled: true,
              fillColor: Colors.black.withValues(alpha: 0.4),
              border:
                  OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child:
                const Text('Cancel', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFA855F7)),
            onPressed: () async {
              final content = textCtrl.text.trim();
              if (content.isNotEmpty) {
                Navigator.pop(ctx);
                await LyricFxService().importFromYaml(widget.file, content);
                await _loadData();
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('YAML loaded.')),
                  );
                }
              }
            },
            child:
                const Text('Import now', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);

    return Container(
      height: media.size.height * 0.88,
      decoration: const BoxDecoration(
        color: Color(0xFF141416),
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Column(
        children: [
          // Drag indicator
          Container(
            margin: const EdgeInsets.only(top: 10, bottom: 6),
            width: 38,
            height: 4.5,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.25),
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          // Header Bar
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: const Color(0xFFA855F7).withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(CupertinoIcons.sparkles,
                      color: Color(0xFFA855F7), size: 18),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Lyrics FX & Animation Studio (YAML)',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.bold),
                      ),
                      Text(
                        'Configure position, timing, and character animations',
                        style: TextStyle(color: Colors.white54, fontSize: 11),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(CupertinoIcons.doc_text,
                      color: Color(0xFFA855F7), size: 20),
                  tooltip: 'View / Export YAML',
                  onPressed: _showYamlViewer,
                ),
                IconButton(
                  icon: const Icon(CupertinoIcons.xmark,
                      color: Colors.white54, size: 20),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),

          // Tab Bar
          TabBar(
            controller: _tabCtrl,
            indicatorColor: const Color(0xFFA855F7),
            labelColor: const Color(0xFFA855F7),
            unselectedLabelColor: Colors.white54,
            tabs: const [
              Tab(text: 'Keyframe Editor'),
              Tab(text: 'Saved Keyframes'),
            ],
          ),

          Expanded(
            child: _loading
                ? const Center(
                    child: CupertinoActivityIndicator(color: Colors.white))
                : TabBarView(
                    controller: _tabCtrl,
                    children: [
                      _buildEditorTab(),
                      _buildKeyframeListTab(),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildEditorTab() {
    if (_lyrics == null || _lyrics!.lines.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(CupertinoIcons.music_note_list,
                  color: Colors.white.withValues(alpha: 0.4), size: 48),
              const SizedBox(height: 12),
              const Text(
                'This track has no lyrics yet.',
                style: TextStyle(color: Colors.white70, fontSize: 14),
              ),
              const SizedBox(height: 6),
              const Text(
                'Add Standard LRC lyrics first.',
                style: TextStyle(color: Colors.white38, fontSize: 12),
              ),
            ],
          ),
        ),
      );
    }

    final lines = _lyrics!.lines;
    final currentLine = lines[_selectedLineIndex];
    final currentText = currentLine.text;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 30),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Section 1: Timestamp & Playback Sync
          _buildSectionHeader(
              '1. Timestamp', CupertinoIcons.time),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
            ),
            child: Row(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                        color: const Color(0xFFA855F7).withValues(alpha: 0.4)),
                  ),
                  child: Text(
                    _formatTime(_currentTime),
                    style: const TextStyle(
                      color: Color(0xFFA855F7),
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'monospace',
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor:
                          const Color(0xFFA855F7).withValues(alpha: 0.2),
                      foregroundColor: const Color(0xFFA855F7),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                      elevation: 0,
                    ),
                    icon: const Icon(CupertinoIcons.play_circle, size: 16),
                    label: const Text('Use Current Time',
                        style: TextStyle(
                            fontSize: 12, fontWeight: FontWeight.bold)),
                    onPressed: _syncCurrentPlaybackTime,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),

          // Section 2: Choose a lyric line
          _buildSectionHeader(
              '2. Choose a lyric line', CupertinoIcons.text_quote),
          Container(
            height: 110,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.04),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
            ),
            child: ListView.builder(
              itemCount: lines.length,
              itemBuilder: (ctx, i) {
                final isSelected = i == _selectedLineIndex;
                final l = lines[i];
                return InkWell(
                  onTap: () {
                    setState(() {
                      _selectedLineIndex = i;
                      _selectedCharIndices.clear();
                    });
                  },
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    color: isSelected
                        ? const Color(0xFFA855F7).withValues(alpha: 0.18)
                        : Colors.transparent,
                    child: Row(
                      children: [
                        Text(
                          l.formattedTimestamp,
                          style: TextStyle(
                            color: isSelected
                                ? const Color(0xFFA855F7)
                                : Colors.white38,
                            fontSize: 11,
                            fontFamily: 'monospace',
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            l.text,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: isSelected ? Colors.white : Colors.white70,
                              fontSize: 12.5,
                              fontWeight: isSelected
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 18),

          // Section 3: Pilih Abjad Spesifik (Character Picker)
          _buildSectionHeader(
              '3. Choose characters to animate', CupertinoIcons.pencil),
          Text(
            'Select specific characters, or leave empty to include every character on this line:',
            style: TextStyle(
                color: Colors.white.withValues(alpha: 0.5), fontSize: 11),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 5,
            runSpacing: 6,
            children: List.generate(currentText.length, (idx) {
              final ch = currentText[idx];
              if (ch == ' ') return const SizedBox(width: 8);
              final isChosen = _selectedCharIndices.contains(idx);

              return GestureDetector(
                onTap: () {
                  setState(() {
                    if (isChosen) {
                      _selectedCharIndices.remove(idx);
                    } else {
                      _selectedCharIndices.add(idx);
                    }
                  });
                },
                child: Container(
                  width: 32,
                  height: 36,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: isChosen
                        ? const Color(0xFFA855F7)
                        : Colors.white.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: isChosen
                          ? Colors.white
                          : Colors.white.withValues(alpha: 0.15),
                      width: isChosen ? 1.5 : 1,
                    ),
                  ),
                  child: Text(
                    ch,
                    style: TextStyle(
                      color: isChosen ? Colors.white : Colors.white70,
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                  ),
                ),
              );
            }),
          ),
          const SizedBox(height: 18),

          // Section 4: Position / Alignment
          _buildSectionHeader(
              '4. Alignment / Position', CupertinoIcons.move),
          Row(
            children: [
              _buildPositionButton(
                  'left', 'Left', CupertinoIcons.text_alignleft),
              const SizedBox(width: 10),
              _buildPositionButton(
                  'center', 'Center', CupertinoIcons.text_aligncenter),
              const SizedBox(width: 10),
              _buildPositionButton(
                  'right', 'Right', CupertinoIcons.text_alignright),
            ],
          ),
          const SizedBox(height: 18),

          // Section 5: Animation Effects
          _buildSectionHeader('5. Character Animation Effect', CupertinoIcons.bolt),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: LyricFxAnimationType.values.map((anim) {
              final isSel = _selectedAnim == anim;
              return ChoiceChip(
                label: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(anim.icon,
                        size: 14,
                        color: isSel ? Colors.white : const Color(0xFFA855F7)),
                    const SizedBox(width: 6),
                    Text(anim.displayName,
                        style: TextStyle(
                            color: isSel ? Colors.white : Colors.white70,
                            fontSize: 11.5)),
                  ],
                ),
                selected: isSel,
                selectedColor: const Color(0xFFA855F7),
                backgroundColor: Colors.white.withValues(alpha: 0.06),
                onSelected: (_) => setState(() => _selectedAnim = anim),
              );
            }).toList(),
          ),

          // Color picker if ColorShift selected
          if (_selectedAnim == LyricFxAnimationType.colorShift) ...[
            const SizedBox(height: 14),
            Text(
              'Choose a target color:',
              style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.7), fontSize: 11.5),
            ),
            const SizedBox(height: 8),
            Row(
              children: _presetColors.map((c) {
                final isColorSel = _selectedColorHex == c;
                final col =
                    Color(int.parse('FF${c.replaceAll('#', '')}', radix: 16));
                return GestureDetector(
                  onTap: () => setState(() => _selectedColorHex = c),
                  child: Container(
                    margin: const EdgeInsets.only(right: 10),
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: col,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: isColorSel ? Colors.white : Colors.transparent,
                        width: 2.5,
                      ),
                      boxShadow: isColorSel
                          ? [
                              BoxShadow(
                                  color: col.withValues(alpha: 0.6),
                                  blurRadius: 10,
                                  spreadRadius: 1)
                            ]
                          : null,
                    ),
                  ),
                );
              }).toList(),
            ),
          ],

          const SizedBox(height: 24),

          // Save Keyframe Button
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFA855F7),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16)),
              ),
              icon: const Icon(CupertinoIcons.checkmark_alt, size: 18),
              label: const Text('Save this keyframe to YAML',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
              onPressed: _saveCurrentKeyframe,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildKeyframeListTab() {
    final keyframes = _doc?.keyframes ?? [];

    if (keyframes.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(CupertinoIcons.layers,
                  color: Colors.white.withValues(alpha: 0.3), size: 48),
              const SizedBox(height: 12),
              const Text('No keyframes saved yet.',
                  style: TextStyle(color: Colors.white70, fontSize: 14)),
              const SizedBox(height: 6),
              const Text(
                'Use the “Keyframe editor” tab to add text animations.',
                style: TextStyle(color: Colors.white38, fontSize: 11),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
      itemCount: keyframes.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (ctx, i) {
        final k = keyframes[i];
        final lineText =
            (_lyrics != null && k.lineIndex < _lyrics!.lines.length)
                ? _lyrics!.lines[k.lineIndex].text
                : 'Line ${k.lineIndex + 1}';

        return Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFFA855F7).withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  k.formattedTimestamp,
                  style: const TextStyle(
                      color: Color(0xFFA855F7),
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                      fontFamily: 'monospace'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      lineText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Position: ${k.position.toUpperCase()} • ${k.charEffects.length} animated chars',
                      style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.5),
                          fontSize: 11),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(CupertinoIcons.trash,
                    color: Colors.redAccent, size: 18),
                onPressed: () async {
                  await LyricFxService().deleteKeyframe(widget.file, i);
                  await _loadData();
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildSectionHeader(String title, IconData icon) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Icon(icon, color: const Color(0xFFA855F7), size: 15),
          const SizedBox(width: 6),
          Text(
            title,
            style: const TextStyle(
                color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }

  Widget _buildPositionButton(String posId, String label, IconData icon) {
    final isSel = _selectedPosition == posId;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _selectedPosition = posId),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: isSel
                ? const Color(0xFFA855F7)
                : Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
                color:
                    isSel ? Colors.white : Colors.white.withValues(alpha: 0.1)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon,
                  size: 14, color: isSel ? Colors.white : Colors.white70),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                    color: isSel ? Colors.white : Colors.white70,
                    fontSize: 12,
                    fontWeight: FontWeight.bold),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _formatTime(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    final ms = ((d.inMilliseconds % 1000) ~/ 10).toString().padLeft(2, '0');
    return '$m:$s.$ms';
  }
}
