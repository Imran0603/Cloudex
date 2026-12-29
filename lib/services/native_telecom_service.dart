import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:flutter/services.dart';

/// Bridges CloudeX Virtual Numbers & WebRTC calls with native OS diallers
/// (Android TelecomManager / ConnectionService self-managed Calling Account)
/// and constructs zero-cost browser Web Call URLs.
class NativeTelecomService {
  NativeTelecomService._internal();
  static final NativeTelecomService instance = NativeTelecomService._internal();

  static const MethodChannel _channel =
      MethodChannel('com.bytex.cloudex/audio_player');

  static const String webCallHost = 'https://cloudex.bytex.work';

  bool get isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Strips formatting from a virtual number into clean dialable digits.
  static String normalizeVirtualDigits(String virtualNumber) {
    return virtualNumber.replaceAll(RegExp(r'[^0-9]'), '');
  }

  /// Generates a free ($0) browser WebRTC call link for external callers
  /// who do not have the CloudeX app installed.
  static String buildFreeWebCallUrl(String virtualNumber) {
    final digits = normalizeVirtualDigits(virtualNumber);
    if (digits.isEmpty) return '$webCallHost/call/cloudex';
    return '$webCallHost/call/$digits';
  }

  /// Custom scheme link that wakes CloudeX directly on devices with the app.
  static Uri buildDeepCallUri(String virtualNumber, {bool video = false}) {
    final digits = normalizeVirtualDigits(virtualNumber);
    return Uri(
      scheme: 'cloudex',
      host: 'call',
      queryParameters: {
        'number': digits,
        if (video) 'video': 'true',
      },
    );
  }

  Future<Map<String, dynamic>> registerCallingAccount({
    required String virtualNumber,
    String label = 'CloudeX (Free)',
  }) async {
    if (!isAndroid) {
      return const {'supported': false, 'registered': false};
    }
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'registerPhoneDiallerAccount',
        {'label': label, 'virtualNumber': virtualNumber},
      );
      return raw ?? const {'supported': false, 'registered': false};
    } catch (_) {
      return const {'supported': false, 'registered': false};
    }
  }

  Future<Map<String, dynamic>> getCallingAccountStatus() async {
    if (!isAndroid) {
      return const {'supported': false, 'registered': false};
    }
    try {
      final raw = await _channel
          .invokeMapMethod<String, dynamic>('getPhoneDiallerStatus');
      return raw ?? const {'supported': false, 'registered': false};
    } catch (_) {
      return const {'supported': false, 'registered': false};
    }
  }

  Future<bool> openPhoneCallingAccounts() async {
    if (!isAndroid) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('openPhoneCallingAccounts');
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> saveVirtualContact({
    required String displayName,
    required String virtualNumber,
  }) async {
    if (!isAndroid) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('saveVirtualNumberContact', {
        'displayName': displayName,
        'virtualNumber': virtualNumber,
        'callUrl': buildFreeWebCallUrl(virtualNumber),
      });
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> reportIncomingCall({
    required String callId,
    required String callerName,
    required String callerNumber,
    bool isVideo = false,
  }) async {
    if (!isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('reportNativeIncomingCall', {
        'callId': callId,
        'callerName': callerName,
        'callerNumber': callerNumber,
        'isVideo': isVideo,
      });
    } catch (_) {}
  }

  Future<void> placeOutgoingCall({
    required String targetNumber,
    required String displayName,
    bool isVideo = false,
  }) async {
    if (!isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('placeNativeOutgoingCall', {
        'targetNumber': targetNumber,
        'displayName': displayName,
        'isVideo': isVideo,
      });
    } catch (_) {}
  }

  Future<void> markConnected() async {
    if (!isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('markNativeCallConnected');
    } catch (_) {}
  }

  Future<void> markDisconnected({bool local = true}) async {
    if (!isAndroid) return;
    try {
      await _channel.invokeMethod<bool>(
        'markNativeCallDisconnected',
        {'local': local},
      );
    } catch (_) {}
  }
}
