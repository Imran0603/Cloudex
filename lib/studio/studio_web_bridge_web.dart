import 'dart:convert';
import 'dart:js_interop';
import 'package:web/web.dart' as web;

@JS('cloudexGoogleSignInPopup')
external JSPromise<JSString>? _cloudexGoogleSignInPopup();

@JS('cloudexSendPhoneOtp')
external JSPromise<JSString>? _cloudexSendPhoneOtp(JSString phoneNumber);

@JS('cloudexVerifyPhoneOtp')
external JSPromise<JSString>? _cloudexVerifyPhoneOtp(JSString otpCode);

Future<Map<String, dynamic>> triggerWebSendPhoneOtp(String phoneNumber) async {
  try {
    final promise = _cloudexSendPhoneOtp(phoneNumber.toJS);
    if (promise == null) {
      return {
        'ok': false,
        'error': 'Firebase Phone Auth not loaded. Reload the page once.',
      };
    }
    final raw = (await promise.toDart).toDart;
    final decoded = jsonDecode(raw);
    if (decoded is Map<String, dynamic>) return decoded;
    return {'ok': false, 'error': 'Invalid SMS OTP response.'};
  } catch (e) {
    return {'ok': false, 'error': e.toString()};
  }
}

Future<Map<String, dynamic>> triggerWebVerifyPhoneOtp(String otpCode) async {
  try {
    final promise = _cloudexVerifyPhoneOtp(otpCode.toJS);
    if (promise == null) {
      return {
        'ok': false,
        'error': 'Firebase Phone Auth not loaded. Reload the page once.',
      };
    }
    final raw = (await promise.toDart).toDart;
    final decoded = jsonDecode(raw);
    if (decoded is Map<String, dynamic>) return decoded;
    return {'ok': false, 'error': 'Invalid SMS verification response.'};
  } catch (e) {
    return {'ok': false, 'error': e.toString()};
  }
}

Future<Map<String, dynamic>> triggerWebGoogleSignInPopup() async {
  try {
    final promise = _cloudexGoogleSignInPopup();
    if (promise == null) {
      return {
        'ok': false,
        'error': 'Google Sign-In popup bridge not loaded. Reload the page once.',
      };
    }
    final raw = (await promise.toDart).toDart;
    final decoded = jsonDecode(raw);
    if (decoded is Map<String, dynamic>) return decoded;
    return {'ok': false, 'error': 'Invalid Google Sign-In response.'};
  } catch (e) {
    return {'ok': false, 'error': e.toString()};
  }
}

typedef StudioBoardCallback = void Function(String board);
typedef StudioThemeCallback = void Function(bool isDark);
typedef StudioAccentCallback = void Function(String accent);

void Function() listenStudioBoardSwitch(
  StudioBoardCallback onBoard, {
  StudioThemeCallback? onTheme,
  StudioAccentCallback? onAccent,
}) {
  final fn = ((web.MessageEvent e) {
    try {
      final raw = e.data?.dartify();
      if (raw is Map) {
        if (raw['type'] == 'studio_board' && raw['board'] is String) {
          onBoard(raw['board'] as String);
        } else if (raw['type'] == 'studio_theme' && raw['isDark'] is bool && onTheme != null) {
          onTheme(raw['isDark'] as bool);
        } else if (raw['type'] == 'studio_accent' && raw['accent'] is String && onAccent != null) {
          onAccent(raw['accent'] as String);
        }
      }
    } catch (_) {}
  }).toJS;
  web.window.addEventListener('message', fn);
  return () => web.window.removeEventListener('message', fn);
}

void postStudioMention(String id, String title, String file) {
  try {
    web.window.parent?.postMessage(
      {'type': 'studio_mention', 'id': id, 'title': title, 'file': file}.jsify(),
      '*'.toJS,
    );
  } catch (_) {}
}
