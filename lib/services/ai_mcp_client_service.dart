import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class AiMcpToolInfo {
  final String name;
  final String description;

  const AiMcpToolInfo({required this.name, this.description = ''});

  Map<String, dynamic> toJson() => {'name': name, 'description': description};

  factory AiMcpToolInfo.fromJson(Map<String, dynamic> j) => AiMcpToolInfo(
        name: (j['name'] ?? '').toString(),
        description: (j['description'] ?? '').toString(),
      );
}

class AiMcpServerConfig {
  final String id;
  final String name;
  final String url;
  final String? bearerToken;
  final bool enabled;
  final List<AiMcpToolInfo> discoveredTools;

  const AiMcpServerConfig({
    required this.id,
    required this.name,
    required this.url,
    this.bearerToken,
    this.enabled = true,
    this.discoveredTools = const [],
  });

  AiMcpServerConfig copyWith({
    bool? enabled,
    List<AiMcpToolInfo>? discoveredTools,
  }) =>
      AiMcpServerConfig(
        id: id,
        name: name,
        url: url,
        bearerToken: bearerToken,
        enabled: enabled ?? this.enabled,
        discoveredTools: discoveredTools ?? this.discoveredTools,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'url': url,
        if (bearerToken != null && bearerToken!.isNotEmpty)
          'bearerToken': bearerToken,
        'enabled': enabled,
        'discoveredTools': discoveredTools.map((t) => t.toJson()).toList(),
      };

  factory AiMcpServerConfig.fromJson(Map<String, dynamic> j) =>
      AiMcpServerConfig(
        id: (j['id'] ?? '').toString(),
        name: (j['name'] ?? '').toString(),
        url: (j['url'] ?? '').toString(),
        bearerToken: j['bearerToken']?.toString(),
        enabled: j['enabled'] != false,
        discoveredTools: (j['discoveredTools'] is List)
            ? (j['discoveredTools'] as List)
                .whereType<Map>()
                .map((m) => AiMcpToolInfo.fromJson(Map<String, dynamic>.from(m)))
                .toList(growable: false)
            : const [],
      );
}

/// Real Model Context Protocol (MCP) Streamable HTTP / JSON-RPC 2.0 Client.
/// Connects CloudeX AI to any remote MCP server (`initialize`, `tools/list`,
/// `tools/call`) with Bearer auth support and persistent server management.
class AiMcpClientService {
  AiMcpClientService._();
  static final AiMcpClientService instance = AiMcpClientService._();

  static const String _prefsKey = 'cloudex_ai_mcp_servers_v1';

  bool _loaded = false;
  final List<AiMcpServerConfig> _servers = [];

  List<AiMcpServerConfig> get servers => List.unmodifiable(_servers);
  int get totalConnectedTools => _servers
      .where((s) => s.enabled)
      .fold(0, (acc, s) => acc + s.discoveredTools.length);

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw != null && raw.isNotEmpty) {
        final list = jsonDecode(raw);
        if (list is List) {
          _servers
            ..clear()
            ..addAll(
              list
                  .whereType<Map>()
                  .map((m) => AiMcpServerConfig.fromJson(Map<String, dynamic>.from(m)))
                  .where((s) => s.url.startsWith('http')),
            );
        }
      }
    } catch (_) {}
  }

  Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefsKey,
        jsonEncode(_servers.map((s) => s.toJson()).toList()),
      );
    } catch (_) {}
  }

  Future<Map<String, dynamic>?> _rpcCall(
    AiMcpServerConfig server,
    String method,
    Map<String, dynamic> params,
  ) async {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json, text/event-stream',
      if (server.bearerToken != null && server.bearerToken!.trim().isNotEmpty)
        'Authorization': 'Bearer ${server.bearerToken!.trim()}',
    };
    final res = await http
        .post(
          Uri.parse(server.url),
          headers: headers,
          body: jsonEncode({
            'jsonrpc': '2.0',
            'id': DateTime.now().millisecondsSinceEpoch,
            'method': method,
            'params': params,
          }),
        )
        .timeout(const Duration(seconds: 7));
    if (res.statusCode < 200 || res.statusCode >= 300) return null;

    var body = res.body.trim();
    // Handle SSE response frames ("data: {...}") if server streams JSON-RPC
    if (body.startsWith('event:') || body.startsWith('data:')) {
      final dataLine = body
          .split('\n')
          .map((l) => l.trim())
          .lastWhere((l) => l.startsWith('data:'), orElse: () => '');
      if (dataLine.isEmpty) return null;
      body = dataLine.substring(5).trim();
    }
    final decoded = jsonDecode(body);
    return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
  }

  /// Adds & connects a remote MCP server, running `initialize` + `tools/list`.
  Future<AiMcpServerConfig> addAndConnectServer({
    required String name,
    required String url,
    String? bearerToken,
  }) async {
    await ensureLoaded();
    final cfg = AiMcpServerConfig(
      id: 'mcp_${DateTime.now().microsecondsSinceEpoch}',
      name: name.trim().isEmpty ? Uri.tryParse(url)?.host ?? 'MCP Server' : name.trim(),
      url: url.trim(),
      bearerToken: bearerToken?.trim(),
      enabled: true,
    );
    final tools = await _discoverTools(cfg);
    final saved = cfg.copyWith(discoveredTools: tools);
    _servers.insert(0, saved);
    await _save();
    return saved;
  }

  Future<List<AiMcpToolInfo>> _discoverTools(AiMcpServerConfig cfg) async {
    try {
      await _rpcCall(cfg, 'initialize', {
        'protocolVersion': '2024-11-05',
        'capabilities': {},
        'clientInfo': {'name': 'CloudeX-AI', 'version': '1.0'},
      });
      final res = await _rpcCall(cfg, 'tools/list', {});
      final rawTools = (res?['result'] is Map) ? res!['result']['tools'] : null;
      if (rawTools is List) {
        return rawTools
            .whereType<Map>()
            .map((m) => AiMcpToolInfo(
                  name: (m['name'] ?? '').toString(),
                  description: (m['description'] ?? '').toString(),
                ))
            .where((t) => t.name.isNotEmpty)
            .toList(growable: false);
      }
    } catch (_) {}
    return const [];
  }

  Future<int> refreshServerTools(String serverId) async {
    await ensureLoaded();
    final idx = _servers.indexWhere((s) => s.id == serverId);
    if (idx < 0) return 0;
    final tools = await _discoverTools(_servers[idx]);
    _servers[idx] = _servers[idx].copyWith(discoveredTools: tools);
    await _save();
    return tools.length;
  }

  Future<void> toggleServer(String serverId, bool enabled) async {
    await ensureLoaded();
    final idx = _servers.indexWhere((s) => s.id == serverId);
    if (idx >= 0) {
      _servers[idx] = _servers[idx].copyWith(enabled: enabled);
      await _save();
    }
  }

  Future<void> removeServer(String serverId) async {
    await ensureLoaded();
    _servers.removeWhere((s) => s.id == serverId);
    await _save();
  }

  /// Calls an MCP tool if the user prompt explicitly mentions an active MCP
  /// server or one of its discovered tools.
  Future<String?> tryInvokeMatchingMcpTool(String prompt) async {
    await ensureLoaded();
    final active = _servers.where((s) => s.enabled && s.discoveredTools.isNotEmpty);
    if (active.isEmpty) return null;
    final lower = prompt.toLowerCase();

    for (final server in active) {
      for (final tool in server.discoveredTools) {
        final tLower = tool.name.toLowerCase();
        if (lower.contains(tLower) ||
            (lower.contains('mcp') &&
                lower.contains(server.name.toLowerCase()))) {
          try {
            final res = await _rpcCall(server, 'tools/call', {
              'name': tool.name,
              'arguments': {'query': prompt, 'input': prompt},
            });
            final result = res?['result'];
            if (result != null) {
              final text = jsonEncode(result);
              final clipped =
                  text.length > 900 ? '${text.substring(0, 900)}...' : text;
              return 'Hasil MCP Tool (${server.name} · ${tool.name}): $clipped';
            }
          } catch (_) {}
        }
      }
    }
    return null;
  }
}
