import 'dart:math' as math;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/drawio_xml_converter.dart';
import '../models/flowchart_model.dart';
import '../theme/learn_design_system.dart';

/// Interactive Flowchart Canvas & Editor for CloudeX Learn.
/// Supports touch dragging, tap-to-connect directional arrows, decision branch labels,
/// zoom/pan, undo/redo, clear, and read-only preview rendering.
class FlowchartBuilderWidget extends StatefulWidget {
  final FlowchartGraph initialGraph;
  final ValueChanged<FlowchartGraph>? onChanged;
  final bool readOnly;
  final String lang;
  final double height;

  const FlowchartBuilderWidget({
    super.key,
    required this.initialGraph,
    this.onChanged,
    this.readOnly = false,
    this.lang = 'en',
    this.height = 360,
  });

  @override
  State<FlowchartBuilderWidget> createState() => _FlowchartBuilderWidgetState();
}

class _FlowchartBuilderWidgetState extends State<FlowchartBuilderWidget> {
  late FlowchartGraph _graph;
  final List<FlowchartGraph> _undoStack = [];
  final List<FlowchartGraph> _redoStack = [];
  final TransformationController _transformController =
      TransformationController();

  String? _selectedNodeId;
  String? _connectingFromId;
  FlowchartPort _connectingFromPort = FlowchartPort.bottom;
  Offset? _dragLineEnd;
  bool _isDraggingItem = false;
  int _nextIdSeq = 100;

  bool get _isMs => widget.lang == 'ms';

  @override
  void initState() {
    super.initState();
    _graph = widget.initialGraph;
    _nextIdSeq = _graph.nodes.length + 10;
  }

  @override
  void didUpdateWidget(covariant FlowchartBuilderWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.readOnly && oldWidget.initialGraph != widget.initialGraph) {
      _graph = widget.initialGraph;
    }
  }

  @override
  void dispose() {
    _transformController.dispose();
    super.dispose();
  }

  void _commitGraph(FlowchartGraph next, {bool recordUndo = true}) {
    if (recordUndo) {
      _undoStack.add(_graph);
      if (_undoStack.length > 30) _undoStack.removeAt(0);
      _redoStack.clear();
    }
    setState(() {
      _graph = next;
    });
    widget.onChanged?.call(next);
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    HapticFeedback.selectionClick();
    final prev = _undoStack.removeLast();
    _redoStack.add(_graph);
    setState(() {
      _graph = prev;
      _selectedNodeId = null;
      _connectingFromId = null;
    });
    widget.onChanged?.call(prev);
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    HapticFeedback.selectionClick();
    final next = _redoStack.removeLast();
    _undoStack.add(_graph);
    setState(() {
      _graph = next;
      _selectedNodeId = null;
      _connectingFromId = null;
    });
    widget.onChanged?.call(next);
  }

  void _clearCanvas() {
    HapticFeedback.mediumImpact();
    final lockedNodes = _graph.nodes.where((n) => n.locked).toList();
    final lockedIds = lockedNodes.map((n) => n.id).toSet();
    final keptEdges = _graph.edges
        .where((e) => lockedIds.contains(e.fromId) && lockedIds.contains(e.toId))
        .toList();
    _commitGraph(FlowchartGraph(nodes: lockedNodes, edges: keptEdges));
    setState(() {
      _selectedNodeId = null;
      _connectingFromId = null;
    });
  }

  void _addSymbol(FlowchartSymbolType type) {
    HapticFeedback.selectionClick();
    final defaultLabel = switch (type) {
      FlowchartSymbolType.start => _isMs ? 'Mula' : 'Start',
      FlowchartSymbolType.end => _isMs ? 'Tamat' : 'End',
      FlowchartSymbolType.process => _isMs ? 'Proses' : 'Process',
      FlowchartSymbolType.input => _isMs ? 'Input / Output' : 'Input / Output',
      FlowchartSymbolType.output => _isMs ? 'Output' : 'Output',
      FlowchartSymbolType.decision => _isMs ? 'Syarat?' : 'Condition?',
      FlowchartSymbolType.connector => 'A',
      FlowchartSymbolType.subroutine => _isMs ? 'Fungsi()' : 'Subroutine()',
      FlowchartSymbolType.preparation => _isMs ? 'i = 0' : 'Init i = 0',
      FlowchartSymbolType.database => _isMs ? 'Data' : 'Database',
    };
    // Place neatly inside visible canvas without overlapping existing nodes
    double nx = 96.0;
    double ny = 36.0;
    for (int attempt = 0; attempt < 20; attempt++) {
      final overlaps = _graph.nodes.any(
        (n) => (n.x - nx).abs() < 60 && (n.y - ny).abs() < 55,
      );
      if (!overlaps) break;
      ny += 74.0;
      if (ny > 360.0) {
        ny = 36.0;
        nx = (nx + 145.0) > 360.0 ? 40.0 : nx + 145.0;
      }
    }
    final newNode = FlowchartNode(
      id: 'n_${_nextIdSeq++}',
      type: type,
      label: defaultLabel,
      x: nx,
      y: ny,
    );
    _commitGraph(
      _graph.copyWith(nodes: [..._graph.nodes, newNode]),
    );
    setState(() {
      _selectedNodeId = newNode.id;
      _connectingFromId = null;
      _dragLineEnd = null;
    });
  }

  Future<void> _editNodeLabel(FlowchartNode node) async {
    if (node.locked || widget.readOnly) return;
    final ctrl = TextEditingController(text: node.label);
    final updated = await showCupertinoDialog<String>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text(_isMs ? 'Sunting Label Simbol' : 'Edit Symbol Label'),
        content: Padding(
          padding: const EdgeInsets.only(top: 10),
          child: CupertinoTextField(
            controller: ctrl,
            autofocus: true,
            placeholder: _isMs ? 'Contoh: number > 0' : 'e.g. number > 0',
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(_isMs ? 'Batal' : 'Cancel'),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: Text(_isMs ? 'Simpan' : 'Save'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (updated == null || updated.isEmpty) return;
    final nextNodes = _graph.nodes
        .map((n) => n.id == node.id ? n.copyWith(label: updated) : n)
        .toList();
    _commitGraph(_graph.copyWith(nodes: nextNodes));
  }

  Future<void> _connectNodes({
    required String fromId,
    required FlowchartPort fromPort,
    required String toId,
    required FlowchartPort toPort,
  }) async {
    if (fromId == toId) return;
    final fromNode = _graph.nodes.where((n) => n.id == fromId).firstOrNull;
    final toNode = _graph.nodes.where((n) => n.id == toId).firstOrNull;
    if (fromNode == null || toNode == null) return;

    String branchLabel = '';
    if (fromNode.type == FlowchartSymbolType.decision) {
      branchLabel = await showCupertinoModalPopup<String>(
            context: context,
            builder: (ctx) => CupertinoActionSheet(
              title: Text(_isMs
                  ? 'Pilih Cabang Keputusan'
                  : 'Select Decision Branch'),
              actions: [
                CupertinoActionSheetAction(
                  onPressed: () => Navigator.of(ctx).pop('YES'),
                  child: const Text('YES / TRUE'),
                ),
                CupertinoActionSheetAction(
                  onPressed: () => Navigator.of(ctx).pop('NO'),
                  child: const Text('NO / FALSE'),
                ),
              ],
              cancelButton: CupertinoActionSheetAction(
                onPressed: () => Navigator.of(ctx).pop(''),
                child: Text(_isMs ? 'Tiada Label' : 'No Label'),
              ),
            ),
          ) ??
          '';
    }

    final isLoopBack = toNode.y + 12 < fromNode.y;
    final edgeType = isLoopBack
        ? FlowchartEdgeType.loopBack
        : FlowchartEdgeType.fromString(null, branchLabel: branchLabel);

    final filteredEdges = _graph.edges
        .where((e) =>
            !(e.fromId == fromId && e.toId == toId && e.fromPort == fromPort))
        .toList();
    final newEdge = FlowchartEdge(
      id: 'e_${_nextIdSeq++}',
      fromId: fromId,
      toId: toId,
      branchLabel: branchLabel,
      fromPort: fromPort,
      toPort: toPort,
      edgeType: edgeType,
    );
    _commitGraph(_graph.copyWith(edges: [...filteredEdges, newEdge]));
    if (mounted) {
      setState(() {
        _connectingFromId = null;
        _dragLineEnd = null;
        _selectedNodeId = toId;
      });
    }
  }

  Future<void> _handlePortTap(FlowchartNode node, FlowchartPort port) async {
    if (widget.readOnly) return;
    HapticFeedback.selectionClick();
    if (_connectingFromId == null) {
      setState(() {
        _connectingFromId = node.id;
        _connectingFromPort = port;
        _selectedNodeId = node.id;
      });
      return;
    }
    if (_connectingFromId == node.id) {
      setState(() {
        _connectingFromId = null;
        _dragLineEnd = null;
      });
      return;
    }
    await _connectNodes(
      fromId: _connectingFromId!,
      fromPort: _connectingFromPort,
      toId: node.id,
      toPort: port,
    );
  }

  void _handlePortDragEnd(
    FlowchartNode sourceNode,
    FlowchartPort sourcePort,
    Offset dropCanvasPos,
  ) {
    if (widget.readOnly) {
      setState(() => _dragLineEnd = null);
      return;
    }
    FlowchartNode? hitNode;
    for (final candidate in _graph.nodes) {
      if (candidate.id == sourceNode.id) continue;
      final size = _nodeBoxSize(candidate.type);
      final rect = Rect.fromLTWH(
        candidate.x - 16,
        candidate.y - 16,
        size.width + 32,
        size.height + 32,
      );
      if (rect.contains(dropCanvasPos)) {
        hitNode = candidate;
        break;
      }
    }
    setState(() => _dragLineEnd = null);
    if (hitNode == null) return;

    // Pick closest port on hitNode to dropCanvasPos
    FlowchartPort bestPort = FlowchartPort.top;
    double bestDist = double.infinity;
    for (final p in FlowchartPort.values) {
      final anchor = _portAnchor(hitNode, p);
      final d = (anchor - dropCanvasPos).distance;
      if (d < bestDist) {
        bestDist = d;
        bestPort = p;
      }
    }
    _connectNodes(
      fromId: sourceNode.id,
      fromPort: sourcePort,
      toId: hitNode.id,
      toPort: bestPort,
    );
  }

  Future<void> _handleNodeTap(FlowchartNode node) async {
    if (widget.readOnly) return;
    HapticFeedback.selectionClick();

    if (_connectingFromId != null) {
      final fromId = _connectingFromId!;
      if (fromId == node.id) {
        setState(() {
          _connectingFromId = null;
          _dragLineEnd = null;
        });
        return;
      }
      final fromNode = _graph.nodes.where((n) => n.id == fromId).firstOrNull;
      final defaultToPort = (fromNode != null && node.y + 12 < fromNode.y)
          ? FlowchartPort.left
          : FlowchartPort.top;
      await _connectNodes(
        fromId: fromId,
        fromPort: _connectingFromPort,
        toId: node.id,
        toPort: defaultToPort,
      );
      return;
    }

    if (_selectedNodeId == node.id && !node.locked) {
      await _editNodeLabel(node);
      return;
    }

    setState(() {
      _selectedNodeId = node.id;
    });
  }

  void _deleteSelectedNode() {
    if (_selectedNodeId == null) return;
    final target =
        _graph.nodes.where((n) => n.id == _selectedNodeId).firstOrNull;
    if (target == null || target.locked) return;
    HapticFeedback.mediumImpact();
    _commitGraph(
      FlowchartGraph(
        nodes: _graph.nodes.where((n) => n.id != target.id).toList(),
        edges: _graph.edges
            .where((e) => e.fromId != target.id && e.toId != target.id)
            .toList(),
      ),
    );
    setState(() => _selectedNodeId = null);
  }

  void _zoomBy(double factor) {
    final current = _transformController.value.clone();
    final nextScale = (current.getMaxScaleOnAxis() * factor).clamp(0.6, 2.0);
    _transformController.value = Matrix4.identity()
      ..scaleByDouble(nextScale, nextScale, 1.0, 1.0);
  }

  Future<void> _exportDrawioXml() async {
    final xml = DrawioXmlConverter.toDrawioXml(_graph);
    await Clipboard.setData(ClipboardData(text: xml));
    if (!mounted) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_isMs ? 'Eksport Draw.io (.drawio)' : 'Draw.io XML Exported'),
        content: SingleChildScrollView(
          child: SelectableText(
            xml,
            style: const TextStyle(fontFamily: 'Roboto Mono', fontSize: 11.5),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(_isMs ? 'Tutup (Disalin)' : 'Close (Copied)'),
          ),
        ],
      ),
    );
  }

  Future<void> _importDrawioXml() async {
    final ctrl = TextEditingController();
    final imported = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_isMs ? 'Import XML Draw.io' : 'Import Draw.io XML'),
        content: TextField(
          controller: ctrl,
          maxLines: 7,
          style: const TextStyle(fontFamily: 'Roboto Mono', fontSize: 11.5),
          decoration: InputDecoration(
            hintText: _isMs
                ? 'Tampal kandungan <mxfile>...</mxfile> di sini'
                : 'Paste <mxfile>...</mxfile> XML here',
            border: const OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(_isMs ? 'Batal' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: Text(_isMs ? 'Import' : 'Import'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (imported == null || imported.trim().isEmpty) return;
    final parsed = DrawioXmlConverter.fromDrawioXml(imported);
    if (parsed != null && parsed.nodes.isNotEmpty) {
      _commitGraph(parsed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final selectedNode = _selectedNodeId == null
        ? null
        : _graph.nodes.where((n) => n.id == _selectedNodeId).firstOrNull;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!widget.readOnly) ...[
          // Single-row visual Flowchart Shape Palette (draw.io / FigJam style)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              color: c.isDark ? const Color(0xFF141923) : const Color(0xFFE6ECF4),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: c.border),
            ),
            child: Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final sym in const [
                          FlowchartSymbolType.start,
                          FlowchartSymbolType.process,
                          FlowchartSymbolType.input,
                          FlowchartSymbolType.decision,
                          FlowchartSymbolType.subroutine,
                          FlowchartSymbolType.preparation,
                          FlowchartSymbolType.database,
                          FlowchartSymbolType.connector,
                        ]) ...[
                          _MiniShapePaletteTile(
                            type: sym,
                            isDark: c.isDark,
                            onTap: () => _addSymbol(sym),
                          ),
                          const SizedBox(width: 6),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                _MiniActionButton(
                  icon: CupertinoIcons.arrow_uturn_left,
                  label: '',
                  c: c,
                  enabled: _undoStack.isNotEmpty,
                  onTap: _undo,
                ),
                const SizedBox(width: 4),
                _MiniActionButton(
                  icon: CupertinoIcons.arrow_uturn_right,
                  label: '',
                  c: c,
                  enabled: _redoStack.isNotEmpty,
                  onTap: _redo,
                ),
                const SizedBox(width: 4),
                _MiniActionButton(
                  icon: CupertinoIcons.trash,
                  label: '',
                  danger: selectedNode != null && !selectedNode.locked,
                  c: c,
                  onTap: (selectedNode != null && !selectedNode.locked)
                      ? _deleteSelectedNode
                      : _clearCanvas,
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],

        // Interactive Pan/Zoom Flowchart Canvas
        Container(
          height: widget.height,
          width: double.infinity,
          decoration: BoxDecoration(
            color: c.surfaceSecondary,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: _connectingFromId != null ? c.accent : c.border,
              width: _connectingFromId != null ? 1.6 : 1,
            ),
          ),
          child: Stack(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(15),
                child: InteractiveViewer(
                  transformationController: _transformController,
                  panEnabled: !_isDraggingItem,
                  minScale: 0.6,
                  maxScale: 2.0,
                  boundaryMargin: const EdgeInsets.all(120),
                  constrained: false,
                  child: SizedBox(
                    width: 640,
                    height: 620,
                    child: Stack(
                      children: [
                        // Tap empty canvas to cleanly deselect / cancel connecting mode
                        Positioned.fill(
                          child: GestureDetector(
                            behavior: HitTestBehavior.translucent,
                            onTap: () {
                              if (_selectedNodeId != null ||
                                  _connectingFromId != null) {
                                setState(() {
                                  _selectedNodeId = null;
                                  _connectingFromId = null;
                                  _dragLineEnd = null;
                                });
                              }
                            },
                            child: CustomPaint(
                              painter: _FlowchartCanvasPainter(
                                graph: _graph,
                                c: c,
                                selectedNodeId: _selectedNodeId,
                                connectingFromId: _connectingFromId,
                                connectingFromPort: _connectingFromPort,
                                dragLineEnd: _dragLineEnd,
                              ),
                            ),
                          ),
                        ),
                        for (final node in _graph.nodes)
                          Positioned(
                            left: node.x,
                            top: node.y,
                            child: GestureDetector(
                              onTap: () => _handleNodeTap(node),
                              onPanStart: widget.readOnly
                                  ? null
                                  : (_) {
                                      _undoStack.add(_graph);
                                      if (_undoStack.length > 30) {
                                        _undoStack.removeAt(0);
                                      }
                                      _redoStack.clear();
                                      setState(() {
                                        _isDraggingItem = true;
                                        _selectedNodeId = node.id;
                                        _connectingFromId = null;
                                      });
                                    },
                              onPanUpdate: widget.readOnly
                                  ? null
                                  : (details) {
                                      final scale = _transformController.value
                                          .getMaxScaleOnAxis()
                                          .clamp(0.5, 3.0);
                                      final nextNodes = _graph.nodes.map((n) {
                                        if (n.id != node.id) return n;
                                        return n.copyWith(
                                          x: (n.x + details.delta.dx / scale)
                                              .clamp(10.0, 500.0),
                                          y: (n.y + details.delta.dy / scale)
                                              .clamp(10.0, 540.0),
                                        );
                                      }).toList();
                                      _commitGraph(
                                        _graph.copyWith(nodes: nextNodes),
                                        recordUndo: false,
                                      );
                                    },
                              onPanEnd: widget.readOnly
                                  ? null
                                  : (_) =>
                                      setState(() => _isDraggingItem = false),
                              onPanCancel: widget.readOnly
                                  ? null
                                  : () =>
                                      setState(() => _isDraggingItem = false),
                              child: _FlowchartNodeOverlay(
                                node: node,
                                lang: widget.lang,
                                isSelected: _selectedNodeId == node.id,
                                isConnectingSource:
                                    _connectingFromId == node.id,
                                c: c,
                              ),
                            ),
                          ),
                        if (!widget.readOnly)
                          for (final node in _graph.nodes)
                            if (_selectedNodeId == node.id ||
                                _connectingFromId != null)
                              for (final port in FlowchartPort.values)
                                _buildPortHandle(node, port, c),
                      ],
                    ),
                  ),
                ),
              ),
              if (!widget.readOnly)
                Positioned(
                  right: 10,
                  bottom: 10,
                  child: Row(
                    children: [
                      _ZoomIconBtn(
                        icon: CupertinoIcons.minus,
                        c: c,
                        onTap: () => _zoomBy(0.85),
                      ),
                      const SizedBox(width: 6),
                      _ZoomIconBtn(
                        icon: CupertinoIcons.plus,
                        c: c,
                        onTap: () => _zoomBy(1.15),
                      ),
                    ],
                  ),
                ),
              if (_graph.nodes.isEmpty)
                Center(
                  child: Text(
                    _isMs
                        ? 'Ketik simbol di atas untuk membina carta alir'
                        : 'Tap symbols above to start building your flowchart',
                    style: LearnTypography.caption(c),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPortHandle(
    FlowchartNode node,
    FlowchartPort port,
    LearnColors c,
  ) {
    final anchor = _portAnchor(node, port);
    final isActiveSource =
        _connectingFromId == node.id && _connectingFromPort == port;
    return Positioned(
      left: anchor.dx - 14,
      top: anchor.dy - 14,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _handlePortTap(node, port),
        onPanStart: (_) {
          HapticFeedback.selectionClick();
          setState(() {
            _isDraggingItem = true;
            _connectingFromId = node.id;
            _connectingFromPort = port;
            _dragLineEnd = anchor;
          });
        },
        onPanUpdate: (details) {
          final scale = _transformController.value
              .getMaxScaleOnAxis()
              .clamp(0.5, 3.0);
          setState(() {
            _dragLineEnd = (_dragLineEnd ?? anchor) + (details.delta / scale);
          });
        },
        onPanEnd: (_) {
          final endPos = _dragLineEnd;
          setState(() => _isDraggingItem = false);
          if (endPos != null) {
            _handlePortDragEnd(node, port, endPos);
          } else {
            setState(() {
              _connectingFromId = null;
              _dragLineEnd = null;
            });
          }
        },
        onPanCancel: () => setState(() {
          _isDraggingItem = false;
          _dragLineEnd = null;
        }),
        child: SizedBox(
          width: 28,
          height: 28,
          child: Center(
            child: Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                color: isActiveSource
                    ? const Color(0xFFF59E0B)
                    : const Color(0xFF3898EC),
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FlowchartNodeOverlay extends StatelessWidget {
  final FlowchartNode node;
  final String lang;
  final bool isSelected;
  final bool isConnectingSource;
  final LearnColors c;

  const _FlowchartNodeOverlay({
    required this.node,
    required this.lang,
    required this.isSelected,
    required this.isConnectingSource,
    required this.c,
  });

  @override
  Widget build(BuildContext context) {
    final size = _nodeBoxSize(node.type);
    return SizedBox(
      width: size.width,
      height: size.height,
      child: CustomPaint(
        painter: _SingleShapePainter(
          type: node.type,
          c: c,
          isSelected: isSelected,
          isConnectingSource: isConnectingSource,
        ),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            child: Text(
              node.localizedLabel(lang),
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Size _nodeBoxSize(FlowchartSymbolType type) {
  return switch (type) {
    FlowchartSymbolType.start ||
    FlowchartSymbolType.end =>
      const Size(124, 44),
    FlowchartSymbolType.decision => const Size(140, 72),
    FlowchartSymbolType.connector => const Size(48, 48),
    _ => const Size(136, 52),
  };
}

class _SingleShapePainter extends CustomPainter {
  final FlowchartSymbolType type;
  final LearnColors c;
  final bool isSelected;
  final bool isConnectingSource;

  _SingleShapePainter({
    required this.type,
    required this.c,
    required this.isSelected,
    required this.isConnectingSource,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final fillPaint = Paint()
      ..color = switch (type) {
        FlowchartSymbolType.start ||
        FlowchartSymbolType.end =>
          const Color(0xFF1E8E5A),
        FlowchartSymbolType.decision => const Color(0xFFD97706),
        FlowchartSymbolType.input ||
        FlowchartSymbolType.output =>
          const Color(0xFF2563EB),
        FlowchartSymbolType.process => const Color(0xFF4F46E5),
        FlowchartSymbolType.subroutine => const Color(0xFF0284C7),
        FlowchartSymbolType.preparation => const Color(0xFF7C3AED),
        FlowchartSymbolType.database => const Color(0xFF0D9488),
        _ => const Color(0xFF334155),
      }
      ..style = PaintingStyle.fill;

    final borderPaint = Paint()
      ..color = isConnectingSource
          ? const Color(0xFFF59E0B)
          : (isSelected
              ? Colors.white
              : switch (type) {
                  FlowchartSymbolType.start ||
                  FlowchartSymbolType.end =>
                    const Color(0xFF27B86A),
                  FlowchartSymbolType.decision => const Color(0xFFF59E0B),
                  FlowchartSymbolType.input ||
                  FlowchartSymbolType.output =>
                    const Color(0xFF3898EC),
                  FlowchartSymbolType.process => const Color(0xFF6366F1),
                  FlowchartSymbolType.subroutine => const Color(0xFF38BDF8),
                  FlowchartSymbolType.preparation => const Color(0xFFA78BFA),
                  FlowchartSymbolType.database => const Color(0xFF2DD4BF),
                  _ => const Color(0xFF64748B),
                })
      ..strokeWidth = (isSelected || isConnectingSource) ? 2.4 : 1.4
      ..style = PaintingStyle.stroke;

    final rect = Offset.zero & size;
    switch (type) {
      case FlowchartSymbolType.start:
      case FlowchartSymbolType.end:
        final rrect =
            RRect.fromRectAndRadius(rect, Radius.circular(size.height / 2));
        canvas.drawRRect(rrect, fillPaint);
        canvas.drawRRect(rrect, borderPaint);
        break;
      case FlowchartSymbolType.process:
        final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(8));
        canvas.drawRRect(rrect, fillPaint);
        canvas.drawRRect(rrect, borderPaint);
        break;
      case FlowchartSymbolType.input:
      case FlowchartSymbolType.output:
        const skew = 14.0;
        final path = Path()
          ..moveTo(skew, 0)
          ..lineTo(size.width, 0)
          ..lineTo(size.width - skew, size.height)
          ..lineTo(0, size.height)
          ..close();
        canvas.drawPath(path, fillPaint);
        canvas.drawPath(path, borderPaint);
        break;
      case FlowchartSymbolType.decision:
        final path = Path()
          ..moveTo(size.width / 2, 0)
          ..lineTo(size.width, size.height / 2)
          ..lineTo(size.width / 2, size.height)
          ..lineTo(0, size.height / 2)
          ..close();
        canvas.drawPath(path, fillPaint);
        canvas.drawPath(path, borderPaint);
        break;
      case FlowchartSymbolType.connector:
        final center = Offset(size.width / 2, size.height / 2);
        final r = math.min(size.width, size.height) / 2;
        canvas.drawCircle(center, r, fillPaint);
        canvas.drawCircle(center, r, borderPaint);
        break;
      case FlowchartSymbolType.subroutine:
        final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(6));
        canvas.drawRRect(rrect, fillPaint);
        canvas.drawRRect(rrect, borderPaint);
        final barP = Paint()
          ..color = Colors.white.withValues(alpha: 0.75)
          ..strokeWidth = 1.6;
        canvas.drawLine(Offset(11, 0), Offset(11, size.height), barP);
        canvas.drawLine(
            Offset(size.width - 11, 0), Offset(size.width - 11, size.height), barP);
        break;
      case FlowchartSymbolType.preparation:
        const cut = 14.0;
        final path = Path()
          ..moveTo(cut, 0)
          ..lineTo(size.width - cut, 0)
          ..lineTo(size.width, size.height / 2)
          ..lineTo(size.width - cut, size.height)
          ..lineTo(cut, size.height)
          ..lineTo(0, size.height / 2)
          ..close();
        canvas.drawPath(path, fillPaint);
        canvas.drawPath(path, borderPaint);
        break;
      case FlowchartSymbolType.database:
        const ry = 8.0;
        final body = Path()
          ..moveTo(0, ry)
          ..lineTo(0, size.height - ry)
          ..arcToPoint(Offset(size.width, size.height - ry),
              radius: Radius.elliptical(size.width / 2, ry), clockwise: false)
          ..lineTo(size.width, ry)
          ..arcToPoint(Offset(0, ry),
              radius: Radius.elliptical(size.width / 2, ry), clockwise: false)
          ..close();
        canvas.drawPath(body, fillPaint);
        canvas.drawPath(body, borderPaint);
        canvas.drawOval(
          Rect.fromLTWH(0, 0, size.width, ry * 2),
          borderPaint,
        );
        break;
    }
  }

  @override
  bool shouldRepaint(covariant _SingleShapePainter oldDelegate) {
    return oldDelegate.type != type ||
        oldDelegate.isSelected != isSelected ||
        oldDelegate.isConnectingSource != isConnectingSource;
  }
}

Offset _portAnchor(FlowchartNode node, FlowchartPort port) {
  final size = _nodeBoxSize(node.type);
  return switch (port) {
    FlowchartPort.top => Offset(node.x + size.width / 2, node.y),
    FlowchartPort.bottom =>
      Offset(node.x + size.width / 2, node.y + size.height),
    FlowchartPort.left => Offset(node.x, node.y + size.height / 2),
    FlowchartPort.right => Offset(node.x + size.width, node.y + size.height / 2),
  };
}

/// Computes orthogonal 90-degree waypoints between two ports, avoiding node
/// overlap and routing backward loop edges cleanly around the side.
List<Offset> _computeOrthogonalPoints(
  FlowchartNode from,
  FlowchartNode to,
  FlowchartEdge edge,
) {
  final start = _portAnchor(from, edge.fromPort);
  final end = _portAnchor(to, edge.toPort);

  if (edge.waypoints.isNotEmpty) {
    return [
      start,
      ...edge.waypoints.map((w) => Offset(w.x, w.y)),
      end,
    ];
  }

  const stub = 18.0;
  final sOut = switch (edge.fromPort) {
    FlowchartPort.top => Offset(start.dx, start.dy - stub),
    FlowchartPort.bottom => Offset(start.dx, start.dy + stub),
    FlowchartPort.left => Offset(start.dx - stub, start.dy),
    FlowchartPort.right => Offset(start.dx + stub, start.dy),
  };
  final eIn = switch (edge.toPort) {
    FlowchartPort.top => Offset(end.dx, end.dy - stub),
    FlowchartPort.bottom => Offset(end.dx, end.dy + stub),
    FlowchartPort.left => Offset(end.dx - stub, end.dy),
    FlowchartPort.right => Offset(end.dx + stub, end.dy),
  };

  // Loop-back or upward arrow: route cleanly along the outer lane
  final isBackward =
      edge.edgeType == FlowchartEdgeType.loopBack || end.dy < start.dy - 8;
  if (isBackward) {
    final useRightLane = edge.fromPort == FlowchartPort.right ||
        edge.toPort == FlowchartPort.right;
    final laneX = useRightLane
        ? math.max(sOut.dx, eIn.dx) + 48
        : math.min(sOut.dx, eIn.dx) - 48;
    return [
      start,
      sOut,
      Offset(laneX, sOut.dy),
      Offset(laneX, eIn.dy),
      eIn,
      end,
    ];
  }

  // Standard orthogonal 90-degree elbow routing
  final fromHorizontal = edge.fromPort == FlowchartPort.left ||
      edge.fromPort == FlowchartPort.right;
  final toHorizontal =
      edge.toPort == FlowchartPort.left || edge.toPort == FlowchartPort.right;

  if (fromHorizontal && !toHorizontal) {
    return [start, Offset(eIn.dx, start.dy), end];
  }
  if (!fromHorizontal && toHorizontal) {
    return [start, Offset(start.dx, end.dy), end];
  }
  if ((start.dx - end.dx).abs() < 2 && !fromHorizontal && !toHorizontal) {
    return [start, end];
  }
  if (fromHorizontal && toHorizontal) {
    final midX = (sOut.dx + eIn.dx) / 2;
    return [start, sOut, Offset(midX, sOut.dy), Offset(midX, eIn.dy), eIn, end];
  }
  final midY = (sOut.dy + eIn.dy) / 2;
  return [start, sOut, Offset(sOut.dx, midY), Offset(eIn.dx, midY), eIn, end];
}

class _FlowchartCanvasPainter extends CustomPainter {
  final FlowchartGraph graph;
  final LearnColors c;
  final String? selectedNodeId;
  final String? connectingFromId;
  final FlowchartPort connectingFromPort;
  final Offset? dragLineEnd;

  _FlowchartCanvasPainter({
    required this.graph,
    required this.c,
    this.selectedNodeId,
    this.connectingFromId,
    this.connectingFromPort = FlowchartPort.bottom,
    this.dragLineEnd,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // Subtle dot grid
    final dotPaint = Paint()..color = c.border.withValues(alpha: 0.45);
    for (double x = 20; x < size.width; x += 28) {
      for (double y = 20; y < size.height; y += 28) {
        canvas.drawCircle(Offset(x, y), 1.1, dotPaint);
      }
    }

    for (final edge in graph.edges) {
      final from = graph.nodes.where((n) => n.id == edge.fromId).firstOrNull;
      final to = graph.nodes.where((n) => n.id == edge.toId).firstOrNull;
      if (from == null || to == null) continue;

      final pts = _computeOrthogonalPoints(from, to, edge);
      if (pts.length < 2) continue;

      final edgeColor = switch (edge.edgeType) {
        FlowchartEdgeType.branchTrue => c.success,
        FlowchartEdgeType.branchFalse => c.danger,
        FlowchartEdgeType.loopBack => c.warning,
        _ => c.accent,
      };

      final linePaint = Paint()
        ..color = edgeColor
        ..strokeWidth = 2.0
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;

      final arrowFill = Paint()
        ..color = edgeColor
        ..style = PaintingStyle.fill;

      final path = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (int i = 1; i < pts.length; i++) {
        path.lineTo(pts[i].dx, pts[i].dy);
      }
      canvas.drawPath(path, linePaint);

      // Arrowhead aligned to final orthogonal segment
      final prev = pts[pts.length - 2];
      final end = pts.last;
      final angle = math.atan2(end.dy - prev.dy, end.dx - prev.dx);
      const arrowSize = 8.5;
      final p1 = Offset(
        end.dx - arrowSize * math.cos(angle - math.pi / 6),
        end.dy - arrowSize * math.sin(angle - math.pi / 6),
      );
      final p2 = Offset(
        end.dx - arrowSize * math.cos(angle + math.pi / 6),
        end.dy - arrowSize * math.sin(angle + math.pi / 6),
      );
      final head = Path()
        ..moveTo(end.dx, end.dy)
        ..lineTo(p1.dx, p1.dy)
        ..lineTo(p2.dx, p2.dy)
        ..close();
      canvas.drawPath(head, arrowFill);

      if (edge.branchLabel.isNotEmpty) {
        final midIdx = pts.length ~/ 2;
        final labelAnchor = Offset(
          (pts[midIdx - 1].dx + pts[midIdx].dx) / 2,
          (pts[midIdx - 1].dy + pts[midIdx].dy) / 2,
        );
        final tp = TextPainter(
          text: TextSpan(
            text: ' ${edge.branchLabel} ',
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: edgeColor,
              backgroundColor: c.surface,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, labelAnchor - Offset(tp.width / 2, tp.height / 2));
      }
    }

    // Active drag-to-connect preview
    if (connectingFromId != null && dragLineEnd != null) {
      final src =
          graph.nodes.where((n) => n.id == connectingFromId).firstOrNull;
      if (src != null) {
        final start = _portAnchor(src, connectingFromPort);
        final previewPaint = Paint()
          ..color = c.warning
          ..strokeWidth = 2.0
          ..style = PaintingStyle.stroke;
        final midY = (start.dy + dragLineEnd!.dy) / 2;
        final p = Path()
          ..moveTo(start.dx, start.dy)
          ..lineTo(start.dx, midY)
          ..lineTo(dragLineEnd!.dx, midY)
          ..lineTo(dragLineEnd!.dx, dragLineEnd!.dy);
        canvas.drawPath(p, previewPaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _FlowchartCanvasPainter oldDelegate) {
    return oldDelegate.graph != graph ||
        oldDelegate.selectedNodeId != selectedNodeId ||
        oldDelegate.connectingFromId != connectingFromId ||
        oldDelegate.dragLineEnd != dragLineEnd;
  }
}

class _SymbolPaletteButton extends StatelessWidget {
  final FlowchartSymbolType type;
  final bool isMs;
  final LearnColors c;
  final VoidCallback onTap;

  const _SymbolPaletteButton({
    required this.type,
    required this.isMs,
    required this.c,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final label = switch (type) {
      FlowchartSymbolType.start => isMs ? 'Mula' : 'Start',
      FlowchartSymbolType.end => isMs ? 'Tamat' : 'End',
      FlowchartSymbolType.process => isMs ? 'Proses' : 'Process',
      FlowchartSymbolType.input => 'Input',
      FlowchartSymbolType.output => 'Output',
      FlowchartSymbolType.decision => isMs ? 'Keputusan' : 'Decision',
      FlowchartSymbolType.connector => isMs ? 'Penyambung' : 'Connector',
      FlowchartSymbolType.subroutine => isMs ? 'Subrutin' : 'Subroutine',
      FlowchartSymbolType.preparation => isMs ? 'Persediaan' : 'Preparation',
      FlowchartSymbolType.database => isMs ? 'Pangkalan Data' : 'Database',
    };
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: c.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(CupertinoIcons.add_circled, size: 14, color: c.accent),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: c.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final LearnColors c;
  final VoidCallback onTap;
  final bool active;
  final bool danger;
  final bool enabled;

  const _MiniActionButton({
    required this.icon,
    required this.label,
    required this.c,
    required this.onTap,
    this.active = false,
    this.danger = false,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final fg = !enabled
        ? c.textMuted
        : (danger ? c.danger : (active ? Colors.white : c.textPrimary));
    final bg = active ? c.accent : c.surface;
    return GestureDetector(
      onTap: enabled ? onTap : null,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: active ? c.accent : c.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13.5, color: fg),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: fg,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ZoomIconBtn extends StatelessWidget {
  final IconData icon;
  final LearnColors c;
  final VoidCallback onTap;

  const _ZoomIconBtn({
    required this.icon,
    required this.c,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          color: c.surface,
          shape: BoxShape.circle,
          border: Border.all(color: c.border),
        ),
        child: Icon(icon, size: 16, color: c.textPrimary),
      ),
    );
  }
}

/// Beginner-friendly structured Pseudocode Editor supporting standard keywords.
class PseudocodeBuilderWidget extends StatefulWidget {
  final List<PseudocodeLine> initialLines;
  final ValueChanged<List<PseudocodeLine>> onChanged;
  final String lang;

  const PseudocodeBuilderWidget({
    super.key,
    required this.initialLines,
    required this.onChanged,
    this.lang = 'en',
  });

  @override
  State<PseudocodeBuilderWidget> createState() =>
      _PseudocodeBuilderWidgetState();
}

class _PseudocodeBuilderWidgetState extends State<PseudocodeBuilderWidget> {
  late List<PseudocodeLine> _lines;
  final List<List<PseudocodeLine>> _undoStack = [];
  int _seq = 1;

  bool get _isMs => widget.lang == 'ms';

  @override
  void initState() {
    super.initState();
    _lines = List<PseudocodeLine>.from(widget.initialLines);
    _seq = _lines.length + 10;
  }

  void _updateLines(List<PseudocodeLine> next) {
    _undoStack.add(List<PseudocodeLine>.from(_lines));
    if (_undoStack.length > 25) _undoStack.removeAt(0);
    setState(() => _lines = next);
    widget.onChanged(next);
  }

  void _addKeyword(PseudocodeKeyword kw) {
    HapticFeedback.selectionClick();
    final defaultExpr = switch (kw) {
      PseudocodeKeyword.input => 'number',
      PseudocodeKeyword.output => '"Positive"',
      PseudocodeKeyword.setVar => 'x = 0',
      PseudocodeKeyword.ifCond => 'number > 0 THEN',
      PseudocodeKeyword.elseIfCond => 'number == 0 THEN',
      PseudocodeKeyword.whileLoop => 'count < 5',
      PseudocodeKeyword.forLoop => 'i = 1 TO 5',
      PseudocodeKeyword.untilCond => 'done == TRUE',
      _ => '',
    };
    _updateLines([
      ..._lines,
      PseudocodeLine(
        id: 'ps_${_seq++}',
        keyword: kw,
        expression: defaultExpr,
      ),
    ]);
  }

  Future<void> _editExpression(int index) async {
    final line = _lines[index];
    final ctrl = TextEditingController(text: line.expression);
    final result = await showCupertinoDialog<String>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text('${line.keyword.label} ${_isMs ? 'Ungkapan' : 'Expression'}'),
        content: Padding(
          padding: const EdgeInsets.only(top: 10),
          child: CupertinoTextField(
            controller: ctrl,
            autofocus: true,
            placeholder: _isMs ? 'Masukkan ungkapan...' : 'Enter expression...',
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(_isMs ? 'Batal' : 'Cancel'),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: Text(_isMs ? 'Simpan' : 'Save'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (result == null) return;
    final next = List<PseudocodeLine>.from(_lines);
    next[index] = PseudocodeLine(
      id: line.id,
      keyword: line.keyword,
      expression: result,
    );
    _updateLines(next);
  }

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    int indent = 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final kw in PseudocodeKeyword.values) ...[
                GestureDetector(
                  onTap: () => _addKeyword(kw),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: c.accentSoft,
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(color: c.accent.withValues(alpha: 0.3)),
                    ),
                    child: Text(
                      kw.label,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: c.accent,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            _MiniActionButton(
              icon: CupertinoIcons.arrow_uturn_left,
              label: 'Undo',
              c: c,
              enabled: _undoStack.isNotEmpty,
              onTap: () {
                if (_undoStack.isEmpty) return;
                final prev = _undoStack.removeLast();
                setState(() => _lines = prev);
                widget.onChanged(prev);
              },
            ),
            const SizedBox(width: 8),
            _MiniActionButton(
              icon: CupertinoIcons.clear,
              label: _isMs ? 'Kosongkan' : 'Clear',
              c: c,
              onTap: () => _updateLines([]),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: c.surfaceSecondary,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: c.border),
          ),
          child: _lines.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Center(
                    child: Text(
                      _isMs
                          ? 'Ketik kata kunci di atas untuk membina pseudokod'
                          : 'Tap keywords above to build your pseudocode',
                      style: LearnTypography.caption(c),
                    ),
                  ),
                )
              : Column(
                  children: [
                    for (int i = 0; i < _lines.length; i++) ...[
                      Builder(
                        builder: (context) {
                          final line = _lines[i];
                          if (line.keyword == PseudocodeKeyword.elseBranch ||
                              line.keyword == PseudocodeKeyword.elseIfCond ||
                              line.keyword == PseudocodeKeyword.endIf ||
                              line.keyword == PseudocodeKeyword.untilCond ||
                              line.keyword == PseudocodeKeyword.stop) {
                            indent = math.max(0, indent - 1);
                          }
                          final currentIndent = indent;
                          if (line.keyword == PseudocodeKeyword.start ||
                              line.keyword == PseudocodeKeyword.ifCond ||
                              line.keyword == PseudocodeKeyword.elseIfCond ||
                              line.keyword == PseudocodeKeyword.elseBranch ||
                              line.keyword == PseudocodeKeyword.whileLoop ||
                              line.keyword == PseudocodeKeyword.forLoop ||
                              line.keyword == PseudocodeKeyword.repeatLoop) {
                            indent++;
                          }
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Row(
                              children: [
                                SizedBox(width: currentIndent * 14.0),
                                Expanded(
                                  child: GestureDetector(
                                    onTap: () => _editExpression(i),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10, vertical: 8),
                                      decoration: BoxDecoration(
                                        color: c.surface,
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(color: c.border),
                                      ),
                                      child: Text(
                                        line.toFormattedString(),
                                        style: LearnTypography.mono(c)
                                            .copyWith(fontSize: 13),
                                      ),
                                    ),
                                  ),
                                ),
                                IconButton(
                                  icon: Icon(CupertinoIcons.arrow_up,
                                      size: 16, color: c.textSecondary),
                                  onPressed: i == 0
                                      ? null
                                      : () {
                                          final next =
                                              List<PseudocodeLine>.from(_lines);
                                          final item = next.removeAt(i);
                                          next.insert(i - 1, item);
                                          _updateLines(next);
                                        },
                                ),
                                IconButton(
                                  icon: Icon(CupertinoIcons.trash,
                                      size: 16, color: c.danger),
                                  onPressed: () {
                                    final next =
                                        List<PseudocodeLine>.from(_lines)
                                          ..removeAt(i);
                                    _updateLines(next);
                                  },
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ],
                  ],
                ),
        ),
      ],
    );
  }
}

class _MiniShapePaletteTile extends StatelessWidget {
  final FlowchartSymbolType type;
  final bool isDark;
  final VoidCallback onTap;

  const _MiniShapePaletteTile({
    required this.type,
    required this.isDark,
    required this.onTap,
  });

  String get _tooltip => switch (type) {
        FlowchartSymbolType.start || FlowchartSymbolType.end => 'Start / End',
        FlowchartSymbolType.process => 'Process',
        FlowchartSymbolType.input || FlowchartSymbolType.output => 'Input / Output',
        FlowchartSymbolType.decision => 'Decision',
        FlowchartSymbolType.subroutine => 'Subroutine / Function',
        FlowchartSymbolType.preparation => 'Preparation / Loop Init',
        FlowchartSymbolType.database => 'Database / Storage',
        FlowchartSymbolType.connector => 'Connector',
      };

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: _tooltip,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 36,
          height: 28,
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1D2432) : Colors.white,
            borderRadius: BorderRadius.circular(7),
            border: Border.all(
              color: isDark ? const Color(0xFF2E384A) : const Color(0xFFCBD5E1),
            ),
          ),
          child: CustomPaint(painter: _MiniShapePainter(type: type)),
        ),
      ),
    );
  }
}

class _MiniShapePainter extends CustomPainter {
  final FlowchartSymbolType type;
  const _MiniShapePainter({required this.type});

  @override
  void paint(Canvas canvas, Size size) {
    final fill = Paint()
      ..color = switch (type) {
        FlowchartSymbolType.start ||
        FlowchartSymbolType.end =>
          const Color(0xFF1E8E5A),
        FlowchartSymbolType.process => const Color(0xFF4F46E5),
        FlowchartSymbolType.input ||
        FlowchartSymbolType.output =>
          const Color(0xFF2563EB),
        FlowchartSymbolType.decision => const Color(0xFFD97706),
        FlowchartSymbolType.subroutine => const Color(0xFF0284C7),
        FlowchartSymbolType.preparation => const Color(0xFF7C3AED),
        FlowchartSymbolType.database => const Color(0xFF0D9488),
        FlowchartSymbolType.connector => const Color(0xFF64748B),
      }
      ..style = PaintingStyle.fill;

    final rect = Offset.zero & size;
    switch (type) {
      case FlowchartSymbolType.start:
      case FlowchartSymbolType.end:
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, Radius.circular(size.height / 2)),
          fill,
        );
        break;
      case FlowchartSymbolType.process:
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, const Radius.circular(3)),
          fill,
        );
        break;
      case FlowchartSymbolType.input:
      case FlowchartSymbolType.output:
        final p = Path()
          ..moveTo(5, 0)
          ..lineTo(size.width, 0)
          ..lineTo(size.width - 5, size.height)
          ..lineTo(0, size.height)
          ..close();
        canvas.drawPath(p, fill);
        break;
      case FlowchartSymbolType.decision:
        final p = Path()
          ..moveTo(size.width / 2, 0)
          ..lineTo(size.width, size.height / 2)
          ..lineTo(size.width / 2, size.height)
          ..lineTo(0, size.height / 2)
          ..close();
        canvas.drawPath(p, fill);
        break;
      case FlowchartSymbolType.connector:
        canvas.drawCircle(
          Offset(size.width / 2, size.height / 2),
          size.height * 0.44,
          fill,
        );
        break;
      case FlowchartSymbolType.subroutine:
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, const Radius.circular(2.5)),
          fill,
        );
        final bar = Paint()
          ..color = Colors.white.withValues(alpha: 0.85)
          ..strokeWidth = 1.2;
        canvas.drawLine(Offset(4.5, 1), Offset(4.5, size.height - 1), bar);
        canvas.drawLine(
            Offset(size.width - 4.5, 1), Offset(size.width - 4.5, size.height - 1), bar);
        break;
      case FlowchartSymbolType.preparation:
        final p = Path()
          ..moveTo(5, 0)
          ..lineTo(size.width - 5, 0)
          ..lineTo(size.width, size.height / 2)
          ..lineTo(size.width - 5, size.height)
          ..lineTo(5, size.height)
          ..lineTo(0, size.height / 2)
          ..close();
        canvas.drawPath(p, fill);
        break;
      case FlowchartSymbolType.database:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(2, 2, size.width - 4, size.height - 4),
            const Radius.circular(4),
          ),
          fill,
        );
        canvas.drawOval(
          Rect.fromLTWH(2, 1, size.width - 4, 5),
          Paint()
            ..color = Colors.white.withValues(alpha: 0.75)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.1,
        );
        break;
    }
  }

  @override
  bool shouldRepaint(covariant _MiniShapePainter old) => old.type != type;
}

