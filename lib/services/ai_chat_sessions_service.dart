import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

class AiChatSessionMeta {
  final String id;
  final String title;
  final bool pinned;
  final int messageCount;
  final DateTime updatedAt;
  final String compactedSummary;

  const AiChatSessionMeta({
    required this.id,
    required this.title,
    this.pinned = false,
    this.messageCount = 0,
    required this.updatedAt,
    this.compactedSummary = '',
  });

  AiChatSessionMeta copyWith({
    String? title,
    bool? pinned,
    int? messageCount,
    DateTime? updatedAt,
    String? compactedSummary,
  }) =>
      AiChatSessionMeta(
        id: id,
        title: title ?? this.title,
        pinned: pinned ?? this.pinned,
        messageCount: messageCount ?? this.messageCount,
        updatedAt: updatedAt ?? this.updatedAt,
        compactedSummary: compactedSummary ?? this.compactedSummary,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'pinned': pinned,
        'messageCount': messageCount,
        'updatedAt': updatedAt.toIso8601String(),
        if (compactedSummary.isNotEmpty) 'compactedSummary': compactedSummary,
      };

  factory AiChatSessionMeta.fromJson(Map<String, dynamic> j) =>
      AiChatSessionMeta(
        id: (j['id'] ?? '').toString(),
        title: (j['title'] ?? 'Perbualan Baharu').toString(),
        pinned: j['pinned'] == true,
        messageCount: (j['messageCount'] as num?)?.toInt() ?? 0,
        updatedAt: DateTime.tryParse((j['updatedAt'] ?? '').toString()) ??
            DateTime.now(),
        compactedSummary: (j['compactedSummary'] ?? '').toString(),
      );
}

/// Multi-Session ChatGPT-style thread manager for CloudeX AI Chat.
class AiChatSessionsService {
  AiChatSessionsService._();
  static final AiChatSessionsService instance = AiChatSessionsService._();

  static const String _indexKey = 'cloudex_ai_sessions_index_v1';
  static const String _activeKey = 'cloudex_ai_active_session_v1';

  bool _loaded = false;
  String _activeSessionId = 'default';
  final List<AiChatSessionMeta> _sessions = [];

  String get activeSessionId => _activeSessionId;

  List<AiChatSessionMeta> get sessions {
    final copy = [..._sessions];
    copy.sort((a, b) {
      if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
      return b.updatedAt.compareTo(a.updatedAt);
    });
    return copy;
  }

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      _activeSessionId = prefs.getString(_activeKey) ?? 'default';
      final raw = prefs.getString(_indexKey);
      if (raw != null && raw.isNotEmpty) {
        final list = jsonDecode(raw);
        if (list is List) {
          _sessions
            ..clear()
            ..addAll(
              list
                  .whereType<Map>()
                  .map((m) =>
                      AiChatSessionMeta.fromJson(Map<String, dynamic>.from(m)))
                  .where((s) => s.id.isNotEmpty),
            );
        }
      }
      if (_sessions.isEmpty) {
        _sessions.add(
          AiChatSessionMeta(
            id: _activeSessionId,
            title: 'Perbualan Utama',
            updatedAt: DateTime.now(),
          ),
        );
      }
    } catch (_) {}
  }

  Future<void> _saveIndex() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_activeKey, _activeSessionId);
      await prefs.setString(
        _indexKey,
        jsonEncode(_sessions.map((s) => s.toJson()).toList()),
      );
    } catch (_) {}
  }

  String storageKeyForSession(String sessionId) =>
      sessionId == 'default'
          ? 'cloudex_ai_chat_history_v1'
          : 'cloudex_ai_chat_session_$sessionId';

  Future<String> createNewSession() async {
    await ensureLoaded();
    final id = 's_${DateTime.now().millisecondsSinceEpoch}';
    _activeSessionId = id;
    _sessions.insert(
      0,
      AiChatSessionMeta(
        id: id,
        title: 'Perbualan Baharu',
        updatedAt: DateTime.now(),
      ),
    );
    await _saveIndex();
    return id;
  }

  Future<void> selectSession(String id) async {
    await ensureLoaded();
    _activeSessionId = id;
    await _saveIndex();
  }

  Future<void> updateActiveSessionMeta({
    required String firstUserPrompt,
    required int messageCount,
  }) async {
    await ensureLoaded();
    final idx = _sessions.indexWhere((s) => s.id == _activeSessionId);
    final cleanTitle = firstUserPrompt.trim().isEmpty
        ? 'Perbualan Baharu'
        : (firstUserPrompt.trim().length > 42
            ? '${firstUserPrompt.trim().substring(0, 42)}...'
            : firstUserPrompt.trim());
    if (idx >= 0) {
      final current = _sessions[idx];
      _sessions[idx] = current.copyWith(
        title: current.title == 'Perbualan Baharu' ||
                current.title == 'Perbualan Utama'
            ? cleanTitle
            : current.title,
        messageCount: messageCount,
        updatedAt: DateTime.now(),
      );
    } else {
      _sessions.insert(
        0,
        AiChatSessionMeta(
          id: _activeSessionId,
          title: cleanTitle,
          messageCount: messageCount,
          updatedAt: DateTime.now(),
        ),
      );
    }
    await _saveIndex();
  }

  String getActiveCompactedSummary() {
    final idx = _sessions.indexWhere((s) => s.id == _activeSessionId);
    if (idx < 0) return '';
    return _sessions[idx].compactedSummary;
  }

  Future<void> saveActiveCompactedSummary(String summary) async {
    await ensureLoaded();
    final idx = _sessions.indexWhere((s) => s.id == _activeSessionId);
    if (idx >= 0) {
      if (_sessions[idx].compactedSummary == summary) return;
      _sessions[idx] = _sessions[idx].copyWith(compactedSummary: summary);
      await _saveIndex();
    }
  }

  Future<void> togglePin(String id) async {
    await ensureLoaded();
    final idx = _sessions.indexWhere((s) => s.id == id);
    if (idx >= 0) {
      _sessions[idx] = _sessions[idx].copyWith(pinned: !_sessions[idx].pinned);
      await _saveIndex();
    }
  }

  Future<void> deleteSession(String id) async {
    await ensureLoaded();
    _sessions.removeWhere((s) => s.id == id);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(storageKeyForSession(id));
    } catch (_) {}
    if (_activeSessionId == id) {
      if (_sessions.isEmpty) {
        await createNewSession();
      } else {
        _activeSessionId = _sessions.first.id;
      }
    }
    await _saveIndex();
  }
}
