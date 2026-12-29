import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/codelab_engine.dart';
import '../theme/learn_design_system.dart';
import 'formatted_study_text.dart';

/// Interactive Coding Block Puzzle Widget (Dark & Light Mode).
/// Used for `code_ordering` and `block_based_programming` in both the
/// Playable Quiz Engine and the BTX Quiz Demo Lab.
///
/// Features:
/// - Color-coded code blocks by semantic role (comments, loops, I/O, assignments, start/end)
/// - Two-zone puzzle: Available Code Blocks tray + Numbered "Your Program" slots
/// - Supports both Drag-and-Drop and Tap-to-Place / Tap-to-Remove
/// - Live "Output (Run)" console with green Play button executing arranged blocks
class CodingBlockPuzzleWidget extends StatefulWidget {
  final List<String> availableBlocks;
  final List<String> currentSequence;
  final ValueChanged<List<String>> onSequenceChanged;
  final LearnColors colors;
  final String lang;
  final bool isLocked;
  final bool? isCorrectHighlight;
  final String sampleStdin;

  const CodingBlockPuzzleWidget({
    super.key,
    required this.availableBlocks,
    required this.currentSequence,
    required this.onSequenceChanged,
    required this.colors,
    this.lang = 'en',
    this.isLocked = false,
    this.isCorrectHighlight,
    this.sampleStdin = '5\n7\n',
  });

  @override
  State<CodingBlockPuzzleWidget> createState() =>
      _CodingBlockPuzzleWidgetState();
}

class _CodingBlockPuzzleWidgetState extends State<CodingBlockPuzzleWidget> {
  String? _runOutput;
  String? _runError;
  bool _hasRun = false;

  /// Returns the remaining unplaced blocks (respecting duplicates cleanly).
  List<String> _unplacedBlocks() {
    final remaining = List<String>.from(widget.availableBlocks);
    for (final placed in widget.currentSequence) {
      remaining.remove(placed);
    }
    return remaining;
  }

  void _placeBlock(String block, {int? atIndex}) {
    if (widget.isLocked) return;
    HapticFeedback.selectionClick();
    final next = List<String>.from(widget.currentSequence);
    if (atIndex != null && atIndex >= 0 && atIndex <= next.length) {
      next.insert(atIndex, block);
    } else {
      next.add(block);
    }
    setState(() => _hasRun = false);
    widget.onSequenceChanged(next);
  }

  void _removeAt(int index) {
    if (widget.isLocked) return;
    if (index < 0 || index >= widget.currentSequence.length) return;
    HapticFeedback.selectionClick();
    final next = List<String>.from(widget.currentSequence)..removeAt(index);
    setState(() => _hasRun = false);
    widget.onSequenceChanged(next);
  }

  void _reorderPlaced(int oldIndex, int newIndex) {
    if (widget.isLocked) return;
    if (oldIndex == newIndex) return;
    HapticFeedback.selectionClick();
    final next = List<String>.from(widget.currentSequence);
    if (oldIndex < 0 || oldIndex >= next.length) return;
    final item = next.removeAt(oldIndex);
    final target = newIndex.clamp(0, next.length);
    next.insert(target, item);
    setState(() => _hasRun = false);
    widget.onSequenceChanged(next);
  }

  void _resetAll() {
    if (widget.isLocked) return;
    HapticFeedback.lightImpact();
    setState(() {
      _hasRun = false;
      _runOutput = null;
      _runError = null;
    });
    widget.onSequenceChanged(const []);
  }

  void _runProgram() {
    HapticFeedback.mediumImpact();
    if (widget.currentSequence.isEmpty) {
      setState(() {
        _hasRun = true;
        _runOutput = null;
        _runError = widget.lang == 'ms'
            ? 'Sila susun blok kod ke dalam "Program Anda" terlebih dahulu.'
            : 'Place code blocks into "Your Program" first.';
      });
      return;
    }

    final joined = widget.currentSequence.join('\n');
    final isC = RegExp(
      r'(?:;\s*$|\b(?:int|float|double|void|char|printf|scanf|return)\b|Serial\.|#include)',
      multiLine: true,
    ).hasMatch(joined);

    final CodeLabRunResult res;
    if (isC) {
      res = CodeLabSandboxEngine.execute(
        language: CodeLabLanguage.c,
        source: joined,
        stdin: widget.sampleStdin,
      );
    } else {
      // Auto-indent lines following `for ...:` / `while ...:` / `if ...:` if needed,
      // and translate simple pseudocode tokens (START/END/SET/OUTPUT/INPUT) to Python.
      final normalizedLines = <String>[];
      int indent = 0;
      for (final rawLine in widget.currentSequence) {
        var line = rawLine.trimRight();
        final trimmed = line.trim();
        final lower = trimmed.toLowerCase();

        if (lower == 'start' || lower == 'begin') continue;
        if (lower == 'end' || lower == 'stop') continue;
        if (lower.startsWith('end for') ||
            lower.startsWith('endfor') ||
            lower.startsWith('end while') ||
            lower.startsWith('endif') ||
            lower.startsWith('end if')) {
          indent = (indent - 1).clamp(0, 4);
          continue;
        }

        if (lower.startsWith('set ')) {
          line = trimmed.substring(4);
        } else if (lower.startsWith('input ')) {
          final v = trimmed.substring(6).trim();
          line = '$v = 5';
        } else if (RegExp(r'^[A-Za-z_]\w*\s*=\s*input\(\s*\)$').hasMatch(trimmed)) {
          final v = trimmed.split('=').first.trim();
          line = '$v = 5';
        } else if (lower.startsWith('output ')) {
          final expr = trimmed.substring(7).trim();
          line = 'print($expr)';
        } else if (lower.startsWith('for ') && !trimmed.endsWith(':')) {
          final m = RegExp(r'^for\s+([a-zA-Z_]\w*)\s*=\s*(.+?)\s+to\s+(.+)$',
                  caseSensitive: false)
              .firstMatch(trimmed);
          if (m != null) {
            line = 'for ${m[1]} in range(${m[2]}, ${m[3]} + 1):';
          }
        }

        final hasLeadingSpace =
            rawLine.startsWith('  ') || rawLine.startsWith('\t');
        final effectiveLine =
            hasLeadingSpace ? rawLine : '${'    ' * indent}${line.trimLeft()}';
        normalizedLines.add(effectiveLine);

        if (effectiveLine.trimRight().endsWith(':')) {
          indent = (indent + 1).clamp(0, 4);
        }
      }

      res = CodeLabSandboxEngine.execute(
        language: CodeLabLanguage.python,
        source: normalizedLines.join('\n'),
        stdin: widget.sampleStdin,
      );
    }

    setState(() {
      _hasRun = true;
      if (res.success) {
        final sec = (res.executionTimeMs / 1000.0).toStringAsFixed(3);
        final out = res.stdout.trimRight();
        _runOutput = out.isEmpty
            ? 'Process returned 0 (0x0)   execution time : $sec s'
            : '$out\n\nProcess returned 0 (0x0)   execution time : $sec s';
        _runError = null;
      } else {
        _runOutput = res.stdout.trimRight().isEmpty ? null : res.stdout.trimRight();
        _runError = res.errorMessage ?? 'Execution error';
      }
    });
  }

  /// Semantic color palette per block type (matching reference UI).
  ({Color bg, Color border, Color text, Color badge}) _blockStyle(
      String code, LearnColors c) {
    final t = code.trim().toLowerCase();
    // Comment
    if (t.startsWith('#') || t.startsWith('//')) {
      return (
        bg: c.isDark ? const Color(0xFF143524) : const Color(0xFFDCFCE7),
        border: const Color(0xFF22C55E).withValues(alpha: 0.65),
        text: c.isDark ? const Color(0xFF86EFAC) : const Color(0xFF166534),
        badge: const Color(0xFF22C55E),
      );
    }
    // End / Stop
    if (t == 'end' || t == 'stop' || t.startsWith('end ')) {
      return (
        bg: c.isDark ? const Color(0xFF3A1820) : const Color(0xFFFEE2E2),
        border: const Color(0xFFEF4444).withValues(alpha: 0.65),
        text: c.isDark ? const Color(0xFFFCA5A5) : const Color(0xFF991B1B),
        badge: const Color(0xFFEF4444),
      );
    }
    // Loop / Control
    if (t.startsWith('for ') ||
        t.startsWith('while ') ||
        t.startsWith('if ') ||
        t.startsWith('else') ||
        t.startsWith('repeat')) {
      return (
        bg: c.isDark ? const Color(0xFF162C46) : const Color(0xFFDBEAFE),
        border: const Color(0xFF3B82F6).withValues(alpha: 0.65),
        text: c.isDark ? const Color(0xFF93C5FD) : const Color(0xFF1E40AF),
        badge: const Color(0xFF3B82F6),
      );
    }
    // Print / Output
    if (t.startsWith('print') || t.startsWith('output') || t.startsWith('cout')) {
      return (
        bg: c.isDark ? const Color(0xFF2B1E47) : const Color(0xFFEDE9FE),
        border: const Color(0xFF8B5CF6).withValues(alpha: 0.65),
        text: c.isDark ? const Color(0xFFC4B5FD) : const Color(0xFF5B21B6),
        badge: const Color(0xFF8B5CF6),
      );
    }
    // Start / Input
    if (t == 'start' || t.contains('input') || t.startsWith('cin')) {
      return (
        bg: c.isDark ? const Color(0xFF3B2810) : const Color(0xFFFEF3C7),
        border: const Color(0xFFF59E0B).withValues(alpha: 0.65),
        text: c.isDark ? const Color(0xFFFCD34D) : const Color(0xFF92400E),
        badge: const Color(0xFFF59E0B),
      );
    }
    // Assignment / Default
    return (
      bg: c.isDark ? const Color(0xFF103234) : const Color(0xFFCCFBF1),
      border: const Color(0xFF14B8A6).withValues(alpha: 0.65),
      text: c.isDark ? const Color(0xFF5EEAD4) : const Color(0xFF115E59),
      badge: const Color(0xFF14B8A6),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    final isMs = widget.lang == 'ms';
    final unplaced = _unplacedBlocks();
    final totalSlots = widget.availableBlocks.length;

    final Color programBorder = widget.isLocked
        ? (widget.isCorrectHighlight == true
            ? c.success
            : widget.isCorrectHighlight == false
                ? c.danger
                : c.border)
        : c.border;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. TOP: Terminal Program Drop Zone (see your program build immediately!)
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: const Color(0xFF000000),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: widget.isLocked ? programBorder : const Color(0xFF1F242D),
              width: widget.isLocked ? 1.8 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text(
                    isMs ? 'PROGRAM ANDA' : 'YOUR PROGRAM',
                    style: const TextStyle(
                      fontFamily: 'Roboto Mono',
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.8,
                      color: Color(0xFF6A737D),
                    ),
                  ),
                  const Spacer(),
                  if (!widget.isLocked && widget.currentSequence.isNotEmpty)
                    GestureDetector(
                      onTap: _resetAll,
                      child: Text(
                        isMs ? 'Set Semula' : 'Reset',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF3898EC),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              for (int slot = 0; slot < totalSlots; slot++)
                Padding(
                  padding: EdgeInsets.only(bottom: slot < totalSlots - 1 ? 5 : 0),
                  child: _buildProgramSlot(slot, c, isMs),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // 2. BOTTOM: Clean Tactile Code Block Bank (no muddy rainbow stripes!)
        if (unplaced.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              isMs ? 'BLOK KOD (KETIK UNTUK SUSUN)' : 'CODE BLOCKS (TAP TO PLACE)',
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.7,
                color: c.textMuted,
              ),
            ),
          ),
          for (int i = 0; i < unplaced.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: _buildDraggableBlock(
                block: unplaced[i],
                c: c,
                onTap: () => _placeBlock(unplaced[i]),
              ),
            ),
        ],
        const SizedBox(height: 10),

        // 3. Authentic Code::Blocks / Windows CMD Console Output
        Container(
          decoration: BoxDecoration(
            color: const Color(0xFF000000),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: const Color(0xFF2B303A), width: 1),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: const BoxDecoration(
                  color: Color(0xFF1A1E24),
                  border: Border(
                    bottom: BorderSide(color: Color(0xFF2B303A)),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.terminal_rounded,
                        size: 14, color: Color(0xFFCCCCCC)),
                    const SizedBox(width: 7),
                    const Expanded(
                      child: Text(
                        'main.exe',
                        style: TextStyle(
                          fontFamily: 'Roboto Mono',
                          fontSize: 11.5,
                          fontWeight: FontWeight.w400,
                          color: Color(0xFFCCCCCC),
                        ),
                      ),
                    ),
                    InkWell(
                      borderRadius: BorderRadius.circular(5),
                      onTap: _runProgram,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFF3898EC),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.play_arrow_rounded,
                                size: 14, color: Colors.white),
                            const SizedBox(width: 3),
                            Text(
                              isMs ? 'Jalan' : 'Run',
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(11),
                child: _hasRun
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (_runOutput != null)
                            Text(
                              _runOutput!,
                              style: const TextStyle(
                                fontFamily: 'Roboto Mono',
                                fontSize: 13,
                                fontWeight: FontWeight.w400,
                                height: 1.38,
                                color: Color(0xFFCCCCCC),
                              ),
                            ),
                          if (_runError != null)
                            Text(
                              _runError!,
                              style: const TextStyle(
                                fontFamily: 'Roboto Mono',
                                fontSize: 12.5,
                                fontWeight: FontWeight.w400,
                                height: 1.38,
                                color: Color(0xFFD84A4A),
                              ),
                            ),
                        ],
                      )
                    : Text(
                        isMs
                            ? 'Tekan Run untuk lihat output konsol...'
                            : 'Press Run to execute in console...',
                        style: const TextStyle(
                          fontFamily: 'Roboto Mono',
                          fontSize: 12,
                          color: Color(0xFF6A737D),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDraggableBlock({
    required String block,
    required LearnColors c,
    required VoidCallback onTap,
    int? placedIndex,
  }) {
    final isDark = c.isDark;
    final payload = _DragBlockPayload(block: block, fromSlot: placedIndex);
    final isPlaced = placedIndex != null;
    final cardBg = isPlaced
        ? const Color(0xFF121721)
        : (isDark ? const Color(0xFF1D2432) : Colors.white);
    final lipCol = isDark ? const Color(0xFF10151F) : const Color(0xFFD5DCE6);

    final child = Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: widget.isLocked ? null : onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isPlaced
                  ? const Color(0xFF283244)
                  : (isDark
                      ? const Color(0xFF2D3748)
                      : const Color(0xFFCBD5E1)),
            ),
            boxShadow: isPlaced
                ? null
                : [
                    BoxShadow(
                      color: lipCol,
                      offset: const Offset(0, 2),
                      blurRadius: 0,
                    ),
                  ],
          ),
          child: Row(
            children: [
              Icon(
                Icons.drag_indicator_rounded,
                size: 15,
                color: c.textMuted.withValues(alpha: 0.7),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: RichText(
                  text: TextSpan(
                    style: const TextStyle(
                      fontFamily: 'Roboto Mono',
                      fontSize: 13,
                      fontWeight: FontWeight.w400,
                      height: 1.3,
                    ),
                    children: TerminalCodeBlock.highlightLineSpans(block),
                  ),
                ),
              ),
              if (!widget.isLocked)
                Icon(
                  isPlaced ? Icons.close_rounded : Icons.add_rounded,
                  size: 16,
                  color: isPlaced ? const Color(0xFF8A9199) : c.secondaryBlue,
                ),
            ],
          ),
        ),
      ),
    );

    if (widget.isLocked) return child;

    return Draggable<_DragBlockPayload>(
      data: payload,
      feedback: Material(
        color: Colors.transparent,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 280),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: const Color(0xFF3898EC),
              borderRadius: BorderRadius.circular(10),
              boxShadow: const [
                BoxShadow(
                  color: Color(0xFF1D62A8),
                  offset: Offset(0, 3),
                  blurRadius: 0,
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.drag_indicator_rounded,
                    size: 15, color: Colors.white),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    block,
                    style: const TextStyle(
                      fontFamily: 'Roboto Mono',
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      childWhenDragging: Opacity(opacity: 0.30, child: child),
      child: child,
    );
  }

  Widget _buildProgramSlot(int slot, LearnColors c, bool isMs) {
    final hasBlock = slot < widget.currentSequence.length;
    final placedBlock = hasBlock ? widget.currentSequence[slot] : null;

    return DragTarget<_DragBlockPayload>(
      onWillAcceptWithDetails: (_) => !widget.isLocked,
      onAcceptWithDetails: (details) {
        final data = details.data;
        if (data.fromSlot == null) {
          _placeBlock(data.block, atIndex: slot);
        } else {
          _reorderPlaced(data.fromSlot!, slot);
        }
      },
      builder: (context, candidates, rejected) {
        final isHovering = candidates.isNotEmpty;
        return Row(
          children: [
            Container(
              width: 24,
              height: 24,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: (hasBlock || isHovering)
                    ? const Color(0xFF3898EC)
                    : const Color(0xFF1A212E),
                shape: BoxShape.circle,
              ),
              child: Text(
                '${slot + 1}',
                style: TextStyle(
                  fontFamily: 'Roboto Mono',
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: (hasBlock || isHovering)
                      ? Colors.white
                      : const Color(0xFF8A9199),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: hasBlock
                  ? _buildDraggableBlock(
                      block: placedBlock!,
                      c: c,
                      placedIndex: slot,
                      onTap: () => _removeAt(slot),
                    )
                  : Container(
                      height: 38,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: isHovering
                            ? const Color(0xFF19283D)
                            : const Color(0xFF0E131B),
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(
                          color: isHovering
                              ? const Color(0xFF3898EC)
                              : const Color(0xFF232B39),
                          width: isHovering ? 1.8 : 1.0,
                        ),
                      ),
                      child: Text(
                        isMs ? 'Lepas blok di sini' : 'Drop block here',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: isHovering
                              ? const Color(0xFF3898EC)
                              : const Color(0xFF6A737D),
                          fontWeight:
                              isHovering ? FontWeight.w700 : FontWeight.w500,
                        ),
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _DragBlockPayload {
  final String block;
  final int? fromSlot;
  const _DragBlockPayload({required this.block, this.fromSlot});
}

