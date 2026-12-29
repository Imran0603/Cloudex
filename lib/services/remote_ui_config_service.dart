import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/remote_ui_config.dart';

/// Fetches a bounded, data-only UI config. The last valid config is kept locally
/// so an offline or malformed response never leaves the app without a UI.
class RemoteUiConfigService extends ChangeNotifier with WidgetsBindingObserver {
  static const int _maxConfigBytes = 16 * 1024;
  static const Duration _requestTimeout = Duration(seconds: 6);
  static const Duration _minimumRefreshInterval = Duration(minutes: 5);

  RemoteUiConfig _config = RemoteUiConfig.defaults;
  RemoteUiConfig get config => _config;

  String _repoId = '';
  String _token = '';
  int _installedVersionCode = 0;
  DateTime? _lastRefreshAt;
  bool _isRefreshing = false;
  bool _observerAttached = false;

  Future<void> initialize({
    required String repoId,
    required String token,
    required int installedVersionCode,
  }) async {
    _repoId = repoId.trim();
    _token = token.trim();
    _installedVersionCode = installedVersionCode;

    if (!_observerAttached) {
      WidgetsBinding.instance.addObserver(this);
      _observerAttached = true;
    }

    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_cacheKey);
    if (raw == null || raw.isEmpty) return;

    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final cached = RemoteUiConfig.tryParse(decoded,
            installedVersionCode: _installedVersionCode);
        if (cached != null) _config = cached;
      }
    } catch (_) {
      // A damaged cache is ignored; built-in defaults stay available.
    }
  }

  String get _cacheKey => 'remote_ui_config_v1_${_repoId.toLowerCase()}';

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    final last = _lastRefreshAt;
    if (last == null ||
        DateTime.now().difference(last) >= _minimumRefreshInterval) {
      unawaited(refresh());
    }
  }

  Future<void> refresh() async {
    if (_isRefreshing || _installedVersionCode < 1) {
      return;
    }
    _isRefreshing = true;
    _lastRefreshAt = DateTime.now();

    final client = http.Client();
    try {
      final ts = DateTime.now().millisecondsSinceEpoch.toString();
      final candidateUrls = <Uri>[
        Uri.parse('https://cloudex.bytex.work/api/ota/ui-config?_=$ts'),
        if (_isValidRepoId(_repoId))
          Uri.https(
            'huggingface.co',
            '/datasets/${Uri.encodeComponent(_repoId.split('/').first)}/${Uri.encodeComponent(_repoId.split('/').last)}/resolve/main/app_updates/ui_config.json',
            {'_': ts},
          ),
      ];

      Uint8List? bytes;
      for (final uri in candidateUrls) {
        try {
          final request = http.Request('GET', uri)
            ..headers['Cache-Control'] = 'no-cache';
          if (_token.isNotEmpty && !uri.host.contains('cloudex.bytex.work')) {
            request.headers['Authorization'] = 'Bearer $_token';
          }
          final response = await client.send(request).timeout(_requestTimeout);
          if (response.statusCode != 200) continue;
          final contentLength = response.contentLength;
          if (contentLength != null && contentLength > _maxConfigBytes) {
            continue;
          }
          bytes =
              await _readLimited(response.stream).timeout(_requestTimeout);
          break;
        } catch (_) {}
      }
      if (bytes == null) return;
      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is! Map<String, dynamic>) return;
      final next = RemoteUiConfig.tryParse(decoded,
          installedVersionCode: _installedVersionCode);
      if (next == null) return;

      // Persist only after full validation. Any failure above preserves the
      // last-known-good value and never partially applies remote fields.
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_cacheKey, jsonEncode(next.toJson()));
      if (next.toJson().toString() != _config.toJson().toString()) {
        _config = next;
        notifyListeners();
      }
    } catch (error) {
      debugPrint('[Remote UI] Keeping last-known-good config: $error');
    } finally {
      client.close();
      _isRefreshing = false;
    }
  }

  bool _isValidRepoId(String value) =>
      RegExp(r'^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$').hasMatch(value);

  Future<Uint8List> _readLimited(Stream<List<int>> stream) async {
    final bytes = BytesBuilder(copy: false);
    var received = 0;
    await for (final chunk in stream) {
      received += chunk.length;
      if (received > _maxConfigBytes) {
        throw const FormatException('Config exceeds size limit');
      }
      bytes.add(chunk);
    }
    return bytes.takeBytes();
  }

  @override
  void dispose() {
    if (_observerAttached) WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
