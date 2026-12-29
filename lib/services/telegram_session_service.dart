import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

class TelegramCapturedMedia {
  final File file;
  final String filename;
  final String mimeType;

  const TelegramCapturedMedia({
    required this.file,
    required this.filename,
    required this.mimeType,
  });
}

class TelegramAutoDownloadResult {
  final TelegramCapturedMedia? media;
  final bool needsLogin;
  final bool needsInteractive;
  final String? error;

  const TelegramAutoDownloadResult({
    this.media,
    this.needsLogin = false,
    this.needsInteractive = false,
    this.error,
  });
}

/// Manages the user's one-time in-app Telegram Web session (for private
/// channel/group media downloads) with full Logout support in Settings -> Account.
class TelegramSessionService extends ChangeNotifier {
  TelegramSessionService._();
  static final TelegramSessionService instance = TelegramSessionService._();

  static const MethodChannel _channel =
      MethodChannel('com.bytex.cloudex/telegram_web');
  static const String _connectedPrefKey = 'cdx_telegram_web_connected_v1';
  static const String _connectedAtPrefKey = 'cdx_telegram_web_connected_at_v1';

  bool _loaded = false;
  bool _isConnected = false;
  DateTime? _connectedAt;

  bool get isConnected => _isConnected;
  DateTime? get connectedAt => _connectedAt;

  static bool isTelegramUrl(String raw) {
    final low = raw.trim().toLowerCase();
    return low.contains('t.me/') ||
        low.contains('telegram.me/') ||
        low.contains('telegram.dog/') ||
        low.contains('web.telegram.org');
  }

  static bool isPrivateTelegramUrl(String raw) {
    final low = raw.trim().toLowerCase();
    return RegExp(r'(?:t\.me|telegram\.me|telegram\.dog)/(?:c/\d+|joinchat/|\+)')
        .hasMatch(low);
  }

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      _isConnected = prefs.getBool(_connectedPrefKey) ?? false;
      final atStr = prefs.getString(_connectedAtPrefKey);
      _connectedAt = atStr != null ? DateTime.tryParse(atStr) : null;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _saveState(bool connected) async {
    _isConnected = connected;
    _connectedAt = connected ? DateTime.now() : null;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_connectedPrefKey, connected);
      if (_connectedAt != null) {
        await prefs.setString(
          _connectedAtPrefKey,
          _connectedAt!.toIso8601String(),
        );
      } else {
        await prefs.remove(_connectedAtPrefKey);
      }
    } catch (_) {}
    notifyListeners();
  }

  /// Opens the official Telegram Web login screen inside the app.
  Future<bool> login() async {
    await ensureLoaded();
    if (kIsWeb || !Platform.isAndroid) return false;
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>('openLogin');
      final connected = res?['connected'] == true;
      if (connected) {
        await _saveState(true);
      }
      return connected;
    } catch (_) {
      return false;
    }
  }

  /// Opens the authenticated Telegram session directly on a private post/channel
  /// and returns the captured media file ready to upload to CloudeX Cloud.
  Future<TelegramCapturedMedia?> downloadPrivateLink(String url) async {
    await ensureLoaded();
    if (kIsWeb || !Platform.isAndroid) return null;
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>(
        'openPrivateDownload',
        {'url': url.trim()},
      );
      if (res == null) return null;
      if (res['connected'] == true && !_isConnected) {
        await _saveState(true);
      }
      final filePath = (res['filePath'] ?? '').toString().trim();
      if (filePath.isEmpty) return null;
      final file = File(filePath);
      if (!await file.exists() || await file.length() == 0) return null;
      final filename = (res['filename'] ?? file.uri.pathSegments.last)
          .toString()
          .trim();
      final mimeType =
          (res['mimeType'] ?? 'application/octet-stream').toString().trim();
      return TelegramCapturedMedia(
        file: file,
        filename: filename.isNotEmpty ? filename : 'telegram_media',
        mimeType: mimeType,
      );
    } catch (_) {
      return null;
    }
  }

  /// Automatically downloads media from a private Telegram link in the background
  /// using the saved WebView session without opening Telegram UI.
  Future<TelegramAutoDownloadResult> autoDownloadPrivateLink(String url) async {
    await ensureLoaded();
    if (kIsWeb || !Platform.isAndroid) {
      return const TelegramAutoDownloadResult(
        error: 'Private Telegram download is supported on Android.',
      );
    }
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>(
        'downloadPrivateHeadless',
        {'url': url.trim()},
      );
      if (res == null) {
        return const TelegramAutoDownloadResult(
          needsInteractive: true,
          error: 'Tiada respons daripada sesi Telegram.',
        );
      }
      final needsLogin = res['needsLogin'] == true;
      if (needsLogin) {
        await _saveState(false);
        return TelegramAutoDownloadResult(
          needsLogin: true,
          error: (res['error'] ??
                  'Sesi Telegram tamat tempoh. Sila log masuk semula.')
              .toString(),
        );
      }
      if (res['connected'] == true && !_isConnected) {
        await _saveState(true);
      }
      final filePath = (res['filePath'] ?? '').toString().trim();
      if (filePath.isNotEmpty) {
        final file = File(filePath);
        if (await file.exists() && await file.length() > 0) {
          final filename = (res['filename'] ?? file.uri.pathSegments.last)
              .toString()
              .trim();
          final mimeType =
              (res['mimeType'] ?? 'application/octet-stream').toString().trim();
          return TelegramAutoDownloadResult(
            media: TelegramCapturedMedia(
              file: file,
              filename: filename.isNotEmpty ? filename : 'telegram_media',
              mimeType: mimeType,
            ),
          );
        }
      }
      return TelegramAutoDownloadResult(
        needsInteractive: res['needsInteractive'] == true,
        error: (res['error'] ?? 'Gagal memuat turun media Telegram private.')
            .toString(),
      );
    } catch (e) {
      return TelegramAutoDownloadResult(
        needsInteractive: true,
        error: e.toString().replaceFirst('Exception: ', ''),
      );
    }
  }

  /// Clears all Telegram Web cookies, storage, and session state.
  Future<bool> logout() async {
    await ensureLoaded();
    if (!kIsWeb && Platform.isAndroid) {
      try {
        await _channel.invokeMethod('logout');
      } catch (_) {}
    }
    await _saveState(false);
    return true;
  }
}
