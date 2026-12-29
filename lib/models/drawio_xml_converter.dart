import 'flowchart_model.dart';

/// Part 8: Bidirectional Draw.io / diagrams.net (.drawio mxfile) XML Converter.
/// Preserves CloudeX's structured [FlowchartGraph] internally while enabling
/// offline import and export of compatible `.drawio` XML files.
class DrawioXmlConverter {
  DrawioXmlConverter._();

  /// Exports [graph] to a valid `.drawio` XML document.
  static String toDrawioXml(FlowchartGraph graph, {String pageName = 'Page-1'}) {
    final buf = StringBuffer();
    buf.writeln('<mxfile host="CloudeX" modified="${DateTime.now().toIso8601String()}" version="2.0">');
    buf.writeln('  <diagram id="cloudex_fc" name="${_esc(pageName)}">');
    buf.writeln('    <mxGraphModel dx="1000" dy="800" grid="1" gridSize="10" guides="1">');
    buf.writeln('      <root>');
    buf.writeln('        <mxCell id="0" />');
    buf.writeln('        <mxCell id="1" parent="0" />');

    for (final node in graph.nodes) {
      final style = _styleForType(node.type);
      buf.writeln(
        '        <mxCell id="${_esc(node.id)}" value="${_esc(node.label)}" style="$style" vertex="1" parent="1">',
      );
      buf.writeln(
        '          <mxGeometry x="${node.x.toStringAsFixed(1)}" y="${node.y.toStringAsFixed(1)}" width="140.0" height="56.0" as="geometry" />',
      );
      buf.writeln('        </mxCell>');
    }

    for (final edge in graph.edges) {
      final label = edge.branchLabel;
      buf.writeln(
        '        <mxCell id="${_esc(edge.id)}" value="${_esc(label)}" style="edgeStyle=orthogonalEdgeStyle;rounded=0;html=1;" edge="1" parent="1" source="${_esc(edge.fromId)}" target="${_esc(edge.toId)}">',
      );
      buf.writeln('          <mxGeometry relative="1" as="geometry" />');
      buf.writeln('        </mxCell>');
    }

    buf.writeln('      </root>');
    buf.writeln('    </mxGraphModel>');
    buf.writeln('  </diagram>');
    buf.writeln('</mxfile>');
    return buf.toString();
  }

  /// Imports and validates a `.drawio` XML string into [FlowchartGraph].
  /// Returns `null` if the XML is malformed or contains no `<mxCell` elements.
  static FlowchartGraph? fromDrawioXml(String xml) {
    final trimmed = xml.trim();
    if (!trimmed.contains('<mxCell')) return null;

    final nodes = <FlowchartNode>[];
    final edges = <FlowchartEdge>[];

    final cellMatches = RegExp(
      r'<mxCell\b([^>]*?)\/>|<mxCell\b([^>]*)>([\s\S]*?)<\/mxCell>',
      multiLine: true,
    ).allMatches(trimmed);

    for (final m in cellMatches) {
      final rawAttrs = m.group(1) ?? m.group(2) ?? '';
      final attrs = _parseAttrs(rawAttrs);
      final body = m.group(3) ?? '';
      final id = attrs['id'] ?? '';
      if (id == '0' || id == '1' || id.isEmpty) continue;

      final value = _unescape(attrs['value'] ?? '');
      final style = attrs['style'] ?? '';
      final isEdge = attrs['edge'] == '1' ||
          (attrs.containsKey('source') && attrs.containsKey('target'));

      if (isEdge) {
        final fromId = attrs['source'] ?? '';
        final toId = attrs['target'] ?? '';
        if (fromId.isNotEmpty && toId.isNotEmpty) {
          edges.add(FlowchartEdge(
            id: id,
            fromId: fromId,
            toId: toId,
            branchLabel: value,
          ));
        }
      } else if (attrs['vertex'] == '1' || body.contains('<mxGeometry')) {
        final geomMatch = RegExp(r'<mxGeometry\b([^>]*)\/?>').firstMatch(body);
        final gAttrs =
            geomMatch != null ? _parseAttrs(geomMatch.group(1) ?? '') : const <String, String>{};
        final x = double.tryParse(gAttrs['x'] ?? '') ?? 100.0;
        final y = double.tryParse(gAttrs['y'] ?? '') ?? 100.0;

        nodes.add(FlowchartNode(
          id: id,
          type: _typeFromStyle(style, value),
          label: value,
          x: x,
          y: y,
        ));
      }
    }

    if (nodes.isEmpty) return null;
    return FlowchartGraph(nodes: nodes, edges: edges);
  }

  static String _styleForType(FlowchartSymbolType type) {
    switch (type) {
      case FlowchartSymbolType.start:
      case FlowchartSymbolType.end:
        return 'ellipse;whiteSpace=wrap;html=1;';
      case FlowchartSymbolType.decision:
        return 'rhombus;whiteSpace=wrap;html=1;';
      case FlowchartSymbolType.input:
      case FlowchartSymbolType.output:
        return 'shape=parallelogram;perimeter=parallelogramPerimeter;whiteSpace=wrap;html=1;';
      case FlowchartSymbolType.connector:
        return 'ellipse;aspect=fixed;whiteSpace=wrap;html=1;';
      case FlowchartSymbolType.subroutine:
        return 'shape=process;whiteSpace=wrap;html=1;';
      case FlowchartSymbolType.preparation:
        return 'shape=hexagon;perimeter=hexagonPerimeter2;whiteSpace=wrap;html=1;';
      case FlowchartSymbolType.database:
        return 'shape=cylinder3;whiteSpace=wrap;html=1;';
      case FlowchartSymbolType.process:
        return 'rounded=0;whiteSpace=wrap;html=1;';
    }
  }

  static FlowchartSymbolType _typeFromStyle(String style, String label) {
    final lower = style.toLowerCase();
    final lLower = label.trim().toLowerCase();
    if (lower.contains('rhombus')) return FlowchartSymbolType.decision;
    if (lower.contains('parallelogram')) {
      if (lLower.startsWith('output') ||
          lLower.startsWith('print') ||
          lLower.startsWith('display')) {
        return FlowchartSymbolType.output;
      }
      return FlowchartSymbolType.input;
    }
    if (lower.contains('ellipse')) {
      if (lLower == 'end' || lLower == 'stop' || lLower == 'tamat') {
        return FlowchartSymbolType.end;
      }
      if (lower.contains('aspect=fixed')) {
        return FlowchartSymbolType.connector;
      }
      return FlowchartSymbolType.start;
    }
    return FlowchartSymbolType.process;
  }

  static Map<String, String> _parseAttrs(String raw) {
    final map = <String, String>{};
    for (final m in RegExp(r'(\w+)="([^"]*)"').allMatches(raw)) {
      map[m.group(1)!] = m.group(2)!;
    }
    return map;
  }

  static String _esc(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');

  static String _unescape(String s) => s
      .replaceAll('&quot;', '"')
      .replaceAll('&gt;', '>')
      .replaceAll('&lt;', '<')
      .replaceAll('&amp;', '&');
}

