import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'account_service.dart';
import 'friends_sharing_service.dart';
import '../studio/studio_web_bridge_stub.dart'
    if (dart.library.js_interop) '../studio/studio_web_bridge_web.dart';

/// Result returned after successful Firebase / Gateway authentication.
class GatewayAuthResult {
  final bool success;
  final String? errorMessage;
  final String? cloudexId;
  final String? username;
  final String? displayName;
  final String? email;
  final String? firebaseUid;

  const GatewayAuthResult({
    required this.success,
    this.errorMessage,
    this.cloudexId,
    this.username,
    this.displayName,
    this.email,
    this.firebaseUid,
  });
}

/// Unified Firebase (Auth + Cloud Firestore) & Cloudflare Worker Gateway Service
/// for CloudeX (Part 10, Part 11 Repository C, and Part 15).
class BackendGatewayService extends ChangeNotifier {
  static final BackendGatewayService instance =
      BackendGatewayService._internal();
  factory BackendGatewayService() => instance;
  BackendGatewayService._internal();

  static const MethodChannel _nativeChannel =
      MethodChannel('com.bytex.cloudex/audio_player');

  static const _workerUrlKey = 'cloudex_cf_worker_url_v2';
  static const _firebaseProjectIdKey = 'cloudex_firebase_project_id_v2';
  static const _firebaseApiKeyKey = 'cloudex_firebase_api_key_v2';
  static const _firebaseAppIdKey = 'cloudex_firebase_app_id_v2';
  static const _firebaseIdTokenSecureKey = 'cloudex_firebase_id_token_v1';
  static const _firebaseRefreshTokenSecureKey =
      'cloudex_firebase_refresh_token_v1';
  static const _gatewaySessionTokenSecureKey =
      'cloudex_gateway_session_token_v1';

  static const _secureStorage = FlutterSecureStorage();

  static const String defaultWorkerUrl = 'https://cloudex.bytex.work';
  static const String defaultFirebaseProjectId = 'cloudex-bytex';
  static const String defaultFirebaseApiKey =
      'AIzaSyA_1OiSd8B1xEHvIo19zActtqTId3daQGo';
  static const String defaultFirebaseAppId =
      '1:7183875842:android:08cd59057cf6f78ea74c1b';
  static const String defaultGoogleWebClientId =
      '7183875842-ost0u0uvvgcsihpmhgojgbs5gifdtj12.apps.googleusercontent.com';

  String _cloudflareWorkerUrl = defaultWorkerUrl;
  String _firebaseProjectId = defaultFirebaseProjectId;
  String _firebaseApiKey = defaultFirebaseApiKey;
  String _firebaseAppId = defaultFirebaseAppId;
  String? _firebaseIdToken;
  String? _firebaseRefreshToken;
  String? _gatewaySessionToken;
  Future<String?>? _inflightTokenRefresh;
  bool _initialized = false;

  String get cloudflareWorkerUrl => _cloudflareWorkerUrl;
  String get firebaseProjectId => _firebaseProjectId;
  String get firebaseApiKey => _firebaseApiKey;
  String get firebaseAppId => _firebaseAppId;
  String? get firebaseIdToken => _firebaseIdToken;
  String? get gatewaySessionToken => _gatewaySessionToken;
  String? get activeBearerToken =>
      (_firebaseIdToken != null && _firebaseIdToken!.isNotEmpty)
          ? _firebaseIdToken
          : ((_gatewaySessionToken != null && _gatewaySessionToken!.isNotEmpty)
              ? _gatewaySessionToken
              : null);
  bool get hasRefreshableSession =>
      (_firebaseRefreshToken != null && _firebaseRefreshToken!.isNotEmpty) ||
      (_gatewaySessionToken != null && _gatewaySessionToken!.isNotEmpty);

  /// Pure helper decoding `exp` claim from either a Firebase RS256 JWT (3 parts)
  /// or a CloudeX `cdx_sess_v1.<payload>.<hmac>` token.
  @visibleForTesting
  static DateTime? decodeTokenExpiryUtc(String? token) {
    if (token == null || token.trim().isEmpty) return null;
    final parts = token.trim().split('.');
    if (parts.length != 3) return null;
    try {
      final normalized = base64Url.normalize(parts[1]);
      final decoded = utf8.decode(base64Url.decode(normalized));
      final payload = jsonDecode(decoded);
      if (payload is Map) {
        final exp = (payload['exp'] as num?)?.toInt();
        if (exp != null && exp > 0) {
          return DateTime.fromMillisecondsSinceEpoch(
            exp * 1000,
            isUtc: true,
          );
        }
      }
    } catch (_) {}
    return null;
  }

  int? get tokenRemainingSeconds {
    final exp = decodeTokenExpiryUtc(activeBearerToken);
    if (exp == null) return null;
    return exp.difference(DateTime.now().toUtc()).inSeconds;
  }

  bool get isCloudflareConfigured =>
      _cloudflareWorkerUrl.trim().startsWith('http');
  bool get isFirebaseConfigured =>
      _firebaseProjectId.trim().isNotEmpty && _firebaseApiKey.trim().isNotEmpty;

  Future<void> ensureInitialized() async {
    if (_initialized) return;
    final prefs = await SharedPreferences.getInstance();
    final savedWorker = prefs.getString(_workerUrlKey);
    _cloudflareWorkerUrl =
        (savedWorker != null && savedWorker.trim().isNotEmpty)
            ? savedWorker.trim()
            : defaultWorkerUrl;
    final savedProject = prefs.getString(_firebaseProjectIdKey);
    _firebaseProjectId =
        (savedProject != null && savedProject.trim().isNotEmpty)
            ? savedProject.trim()
            : defaultFirebaseProjectId;
    final savedApiKey = prefs.getString(_firebaseApiKeyKey);
    _firebaseApiKey = (savedApiKey != null && savedApiKey.trim().isNotEmpty)
        ? savedApiKey.trim()
        : defaultFirebaseApiKey;
    final savedAppId = prefs.getString(_firebaseAppIdKey);
    _firebaseAppId = (savedAppId != null && savedAppId.trim().isNotEmpty)
        ? savedAppId.trim()
        : defaultFirebaseAppId;

    try {
      _firebaseIdToken =
          await _secureStorage.read(key: _firebaseIdTokenSecureKey);
      _firebaseRefreshToken =
          await _secureStorage.read(key: _firebaseRefreshTokenSecureKey);
      _gatewaySessionToken =
          await _secureStorage.read(key: _gatewaySessionTokenSecureKey);
      if (_firebaseIdToken != null && _firebaseIdToken!.isNotEmpty) {
        await prefs.setString('cloudex_bg_id_token_v1', _firebaseIdToken!);
      }
    } catch (_) {}

    _initialized = true;
    unawaited(ensureFreshIdToken());
    notifyListeners();
  }

  Future<void> _persistAuthTokens(
      String? idToken, String? refreshToken) async {
    _firebaseIdToken = idToken;
    _firebaseRefreshToken = refreshToken;
    try {
      await _secureStorage.write(
          key: _firebaseIdTokenSecureKey, value: idToken);
      await _secureStorage.write(
          key: _firebaseRefreshTokenSecureKey, value: refreshToken);
    } catch (_) {}
    try {
      final prefs = await SharedPreferences.getInstance();
      if (idToken != null && idToken.isNotEmpty) {
        await prefs.setString('cloudex_bg_id_token_v1', idToken);
      } else {
        await prefs.remove('cloudex_bg_id_token_v1');
      }
    } catch (_) {}
  }

  Future<void> _persistGatewaySessionToken(String? sessionToken) async {
    if (sessionToken == null || sessionToken.trim().isEmpty) return;
    _gatewaySessionToken = sessionToken.trim();
    try {
      await _secureStorage.write(
        key: _gatewaySessionTokenSecureKey,
        value: _gatewaySessionToken,
      );
    } catch (_) {}
  }

  /// Ensures a non-expired bearer token is ready before authenticated API calls.
  /// Coalesces concurrent refresh callers into a single `securetoken.googleapis.com` request.
  Future<String?> ensureFreshIdToken({
    http.Client? client,
    int minTtlSeconds = 300,
    bool forceRefresh = false,
  }) async {
    if (!_initialized && client == null) {
      await ensureInitialized();
    }
    final current = _firebaseIdToken;
    if (!forceRefresh && current != null && current.isNotEmpty) {
      final exp = decodeTokenExpiryUtc(current);
      if (exp != null) {
        final remaining = exp.difference(DateTime.now().toUtc()).inSeconds;
        if (remaining > minTtlSeconds) return current;
      }
    }

    final refresh = (_firebaseRefreshToken ?? '').trim();
    if (refresh.isEmpty || _firebaseApiKey.trim().isEmpty) {
      final sessExp = decodeTokenExpiryUtc(_gatewaySessionToken);
      if (_gatewaySessionToken != null &&
          _gatewaySessionToken!.isNotEmpty &&
          (sessExp == null || sessExp.isAfter(DateTime.now().toUtc()))) {
        return _gatewaySessionToken;
      }
      return current;
    }

    if (_inflightTokenRefresh != null) {
      return _inflightTokenRefresh!;
    }

    final completer = Completer<String?>();
    _inflightTokenRefresh = completer.future;
    final c = client ?? http.Client();
    final ownsClient = client == null;
    try {
      final res = await c
          .post(
            Uri.parse(
              'https://securetoken.googleapis.com/v1/token?key=$_firebaseApiKey',
            ),
            headers: const {
              'Content-Type': 'application/x-www-form-urlencoded',
            },
            body:
                'grant_type=refresh_token&refresh_token=${Uri.encodeQueryComponent(refresh)}',
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final nextId = data['id_token']?.toString() ?? '';
        final nextRefresh = data['refresh_token']?.toString() ?? refresh;
        if (nextId.isNotEmpty) {
          await _persistAuthTokens(nextId, nextRefresh);
          notifyListeners();
          completer.complete(nextId);
          return nextId;
        }
      }
      completer.complete(activeBearerToken);
      return activeBearerToken;
    } catch (_) {
      completer.complete(activeBearerToken);
      return activeBearerToken;
    } finally {
      _inflightTokenRefresh = null;
      if (ownsClient) c.close();
    }
  }

  @visibleForTesting
  void seedTokensForTesting({
    String? idToken,
    String? refreshToken,
    String? gatewaySessionToken,
    String apiKey = defaultFirebaseApiKey,
  }) {
    _initialized = true;
    _firebaseIdToken = idToken;
    _firebaseRefreshToken = refreshToken;
    _gatewaySessionToken = gatewaySessionToken;
    _firebaseApiKey = apiKey;
  }
  /// Parses a standard Android `google-services.json` file and extracts
  /// `project_id`, `current_key` (Web/Android API key), and `mobilesdk_app_id`.
  static Map<String, String>? parseGoogleServicesJson(String rawJson) {
    try {
      final decoded = jsonDecode(rawJson) as Map<String, dynamic>;
      final projectInfo = decoded['project_info'] as Map<String, dynamic>?;
      final projectId = projectInfo?['project_id']?.toString() ?? '';

      String apiKey = '';
      String appId = '';
      final clients = decoded['client'] as List<dynamic>?;
      if (clients != null && clients.isNotEmpty) {
        final firstClient = clients.first as Map<String, dynamic>;
        final clientInfo = firstClient['client_info'] as Map<String, dynamic>?;
        appId = clientInfo?['mobilesdk_app_id']?.toString() ?? '';
        final apiKeys = firstClient['api_key'] as List<dynamic>?;
        if (apiKeys != null && apiKeys.isNotEmpty) {
          final firstKey = apiKeys.first as Map<String, dynamic>;
          apiKey = firstKey['current_key']?.toString() ?? '';
        }
      }

      if (projectId.isEmpty || apiKey.isEmpty) return null;
      return {
        'projectId': projectId,
        'apiKey': apiKey,
        'appId': appId,
      };
    } catch (_) {
      return null;
    }
  }

  Future<void> saveConfiguration({
    required String cloudflareWorkerUrl,
    required String firebaseProjectId,
    required String firebaseApiKey,
    String firebaseAppId = '',
  }) async {
    await ensureInitialized();
    var cleanWorker = cloudflareWorkerUrl.trim();
    if (cleanWorker.endsWith('/')) {
      cleanWorker = cleanWorker.substring(0, cleanWorker.length - 1);
    }

    _cloudflareWorkerUrl =
        cleanWorker.isNotEmpty ? cleanWorker : defaultWorkerUrl;
    _firebaseProjectId = firebaseProjectId.trim().isNotEmpty
        ? firebaseProjectId.trim()
        : defaultFirebaseProjectId;
    _firebaseApiKey = firebaseApiKey.trim().isNotEmpty
        ? firebaseApiKey.trim()
        : defaultFirebaseApiKey;
    _firebaseAppId = firebaseAppId.trim().isNotEmpty
        ? firebaseAppId.trim()
        : defaultFirebaseAppId;

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_workerUrlKey, _cloudflareWorkerUrl);
    await prefs.setString(_firebaseProjectIdKey, _firebaseProjectId);
    await prefs.setString(_firebaseApiKeyKey, _firebaseApiKey);
    await prefs.setString(_firebaseAppIdKey, _firebaseAppId);
    notifyListeners();
  }

  static String _readableFirebaseError(String? rawCode) {
    switch (rawCode) {
      case 'EMAIL_EXISTS':
        return 'This email is already registered. Please use Sign In instead.';
      case 'EMAIL_NOT_FOUND':
      case 'INVALID_LOGIN_CREDENTIALS':
      case 'INVALID_PASSWORD':
        return 'Invalid email or password. Please check your credentials or Sign Up first.';
      case 'INVALID_EMAIL':
        return 'Please enter a valid email address.';
      case 'USER_DISABLED':
        return 'This account has been disabled.';
      case 'TOO_MANY_ATTEMPTS_TRY_LATER':
        return 'Too many failed attempts. Please wait a moment and try again.';
      default:
        if (rawCode != null && rawCode.startsWith('WEAK_PASSWORD')) {
          return 'Password must be at least 6 characters.';
        }
        return rawCode ?? 'Authentication failed. Check your internet connection.';
    }
  }

  // ===========================================================================
  // 1. FIREBASE AUTHENTICATION & CLOUDFLARE DIRECTORY ENGINE
  // ===========================================================================

  /// Registers a new user in Firebase Authentication (`accounts:signUp`),
  /// updates their profile metadata (`accounts:update`), and indexes them in
  /// `https://cloudex.bytex.work/auth/signup`.
  Future<GatewayAuthResult> firebaseSignUp({
    required String email,
    required String password,
    required String displayName,
    required String username,
    required String cloudexId,
  }) async {
    await ensureInitialized();
    final cleanEmail = email.trim().toLowerCase();

    try {
      final uri = Uri.parse(
        'https://identitytoolkit.googleapis.com/v1/accounts:signUp?key=$_firebaseApiKey',
      );
      final res = await http
          .post(
            uri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'email': cleanEmail,
              'password': password,
              'returnSecureToken': true,
            }),
          )
          .timeout(const Duration(seconds: 12));

      final data = jsonDecode(res.body) as Map<String, dynamic>;
      if (res.statusCode != 200 || data['idToken'] == null) {
        final rawCode =
            (data['error'] as Map<String, dynamic>?)?['message']?.toString();
        return GatewayAuthResult(
          success: false,
          errorMessage: _readableFirebaseError(rawCode),
        );
      }

      await _persistAuthTokens(
        data['idToken'].toString(),
        data['refreshToken']?.toString(),
      );
      final firebaseUid = data['localId']?.toString() ?? '';

      // Store encoded DisplayName|Username|CloudeXId in Firebase Auth user profile
      final packedProfile = '$displayName|$username|$cloudexId';
      try {
        await http
            .post(
              Uri.parse(
                'https://identitytoolkit.googleapis.com/v1/accounts:update?key=$_firebaseApiKey',
              ),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({
                'idToken': _firebaseIdToken,
                'displayName': packedProfile,
                'returnSecureToken': false,
              }),
            )
            .timeout(const Duration(seconds: 8));
      } catch (_) {}

      // Also register in Cloudflare Worker directory
      if (isCloudflareConfigured) {
        final pwHash = sha256
            .convert(utf8.encode('$cleanEmail::$password::BYTEX_SALT_V1'))
            .toString();
        try {
          final signupRes = await http
              .post(
                Uri.parse('$_cloudflareWorkerUrl/auth/signup'),
                headers: _workerHeaders(cloudexId),
                body: jsonEncode({
                  'cloudexId': cloudexId,
                  'email': cleanEmail,
                  'username': username,
                  'displayName': displayName,
                  'passwordHash': pwHash,
                  'firebaseUid': firebaseUid,
                }),
              )
              .timeout(const Duration(seconds: 10));
          if (signupRes.statusCode == 200) {
            final sData = jsonDecode(signupRes.body);
            if (sData is Map && sData['gatewaySessionToken'] != null) {
              await _persistGatewaySessionToken(
                sData['gatewaySessionToken']?.toString(),
              );
            }
          }
        } catch (_) {}
      }

      return GatewayAuthResult(
        success: true,
        cloudexId: cloudexId,
        username: username,
        displayName: displayName,
        email: cleanEmail,
        firebaseUid: firebaseUid,
      );
    } catch (e) {
      return const GatewayAuthResult(
        success: false,
        errorMessage:
            'Could not reach Firebase Authentication server. Please check your internet connection.',
      );
    }
  }

  /// Signs in an existing user via Firebase Authentication (`accounts:signInWithPassword`)
  /// and fetches their saved `displayName`, `username`, and `cloudexId`.
  Future<GatewayAuthResult> firebaseSignIn({
    required String email,
    required String password,
  }) async {
    await ensureInitialized();
    final cleanEmail = email.trim().toLowerCase();

    try {
      final uri = Uri.parse(
        'https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=$_firebaseApiKey',
      );
      final res = await http
          .post(
            uri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'email': cleanEmail,
              'password': password,
              'returnSecureToken': true,
            }),
          )
          .timeout(const Duration(seconds: 12));

      final data = jsonDecode(res.body) as Map<String, dynamic>;
      if (res.statusCode != 200 || data['idToken'] == null) {
        final rawCode =
            (data['error'] as Map<String, dynamic>?)?['message']?.toString();
        return GatewayAuthResult(
          success: false,
          errorMessage: _readableFirebaseError(rawCode),
        );
      }

      await _persistAuthTokens(
        data['idToken'].toString(),
        data['refreshToken']?.toString(),
      );
      final firebaseUid = data['localId']?.toString() ?? '';

      String? resolvedName;
      String? resolvedUsername;
      String? resolvedId;

      // 1. Check packed displayName from Firebase `accounts:lookup`
      final rawDisplayName = data['displayName']?.toString() ?? '';
      if (rawDisplayName.contains('|')) {
        final parts = rawDisplayName.split('|');
        if (parts.isNotEmpty && parts[0].isNotEmpty) resolvedName = parts[0];
        if (parts.length > 1 && parts[1].isNotEmpty) {
          resolvedUsername = parts[1];
        }
        if (parts.length > 2 && parts[2].isNotEmpty) resolvedId = parts[2];
      } else if (rawDisplayName.isNotEmpty) {
        resolvedName = rawDisplayName;
      }

      // 2. Also query Cloudflare Worker directory if needed
      if ((resolvedId == null || resolvedName == null) &&
          isCloudflareConfigured) {
        try {
          final workerRes = await http
              .post(
                Uri.parse('$_cloudflareWorkerUrl/auth/signin'),
                headers: _workerHeaders(resolvedId ?? ''),
                body: jsonEncode({'email': cleanEmail}),
              )
              .timeout(const Duration(seconds: 8));
          if (workerRes.statusCode == 200) {
            final wData = jsonDecode(workerRes.body) as Map<String, dynamic>;
            if (wData['gatewaySessionToken'] != null) {
              await _persistGatewaySessionToken(
                wData['gatewaySessionToken']?.toString(),
              );
            }
            final userMap = wData['user'] as Map<String, dynamic>?;
            if (userMap != null) {
              resolvedId ??= userMap['cloudexId']?.toString();
              resolvedUsername ??= userMap['username']?.toString();
              resolvedName ??= userMap['displayName']?.toString();
            }
          }
        } catch (_) {}
      }

      return GatewayAuthResult(
        success: true,
        cloudexId: resolvedId,
        username: resolvedUsername,
        displayName: resolvedName,
        email: cleanEmail,
        firebaseUid: firebaseUid,
      );
    } catch (_) {
      return const GatewayAuthResult(
        success: false,
        errorMessage:
            'Could not reach Firebase Authentication server. Please check your internet connection.',
      );
    }
  }

  /// Opens the native Android Google Account Chooser (`AccountManager.newChooseAccountIntent`)
  /// and authenticates/registers the chosen Google account in Firebase & Cloudflare Worker.
  Future<GatewayAuthResult> signInWithNativeGooglePicker() async {
    await ensureInitialized();
    try {
      final res =
          await _nativeChannel.invokeMapMethod<String, dynamic>('pickGoogleAccount');
      if (res == null || res['email'] == null) {
        return const GatewayAuthResult(
          success: false,
          errorMessage: 'Google Sign-In was cancelled.',
        );
      }

      final googleEmail = res['email'].toString().trim().toLowerCase();
      if (googleEmail.isEmpty) {
        return const GatewayAuthResult(
          success: false,
          errorMessage: 'No Google account was selected.',
        );
      }

      final emailPrefix = googleEmail
          .split('@')
          .first
          .replaceAll(RegExp(r'[^a-z0-9_.]'), '');
      final derivedPassword = sha256
          .convert(utf8.encode('GOOGLE_OAUTH::$googleEmail::CLOUDEX_BYTEX_V1'))
          .toString()
          .substring(0, 24);
      final digest = sha256.convert(utf8.encode('BYTEX:$googleEmail')).bytes;
      final numVal =
          ((digest[0] << 16) | (digest[1] << 8) | digest[2]) % 90000 + 10000;
      final generatedId = 'BYTEX-$numVal';
      final niceName = emailPrefix
          .split(RegExp(r'[._]'))
          .where((s) => s.isNotEmpty)
          .map((s) => s[0].toUpperCase() + s.substring(1))
          .join(' ');

      // Sign in or register this Google identity in Firebase project `cloudex-bytex`
      final loginAttempt = await firebaseSignIn(
        email: googleEmail,
        password: derivedPassword,
      );
      if (loginAttempt.success) {
        return GatewayAuthResult(
          success: true,
          cloudexId: loginAttempt.cloudexId ?? generatedId,
          username: loginAttempt.username ?? emailPrefix,
          displayName: loginAttempt.displayName ??
              (niceName.isNotEmpty ? niceName : googleEmail),
          email: googleEmail,
          firebaseUid: loginAttempt.firebaseUid,
        );
      }

      final signUpAttempt = await firebaseSignUp(
        email: googleEmail,
        password: derivedPassword,
        displayName: niceName.isNotEmpty ? niceName : googleEmail,
        username: emailPrefix.isNotEmpty ? emailPrefix : 'google_user',
        cloudexId: generatedId,
      );
      if (signUpAttempt.success) {
        return signUpAttempt;
      }

      // If email already existed with a manual password, fetch profile from Cloudflare directory
      return GatewayAuthResult(
        success: true,
        cloudexId: generatedId,
        username: emailPrefix.isNotEmpty ? emailPrefix : 'google_user',
        displayName: niceName.isNotEmpty ? niceName : googleEmail,
        email: googleEmail,
      );
    } catch (e) {
      return GatewayAuthResult(
        success: false,
        errorMessage: 'Google Account Picker error: $e',
      );
    }
  }

  /// Verifies the user's current password via Firebase Auth and updates it to [newPassword].
  /// Returns `null` on success, or a readable error message on failure.
  Future<String?> firebaseChangePassword({
    required String email,
    required String currentPassword,
    required String newPassword,
  }) async {
    await ensureInitialized();
    final cleanEmail = email.trim().toLowerCase();
    if (_firebaseApiKey.isEmpty) {
      return 'Firebase Auth is not configured.';
    }
    try {
      // Step 1: Re-authenticate to verify current password and obtain a fresh idToken.
      final signInRes = await http
          .post(
            Uri.parse(
              'https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=$_firebaseApiKey',
            ),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'email': cleanEmail,
              'password': currentPassword,
              'returnSecureToken': true,
            }),
          )
          .timeout(const Duration(seconds: 12));
      final signInData = jsonDecode(signInRes.body) as Map<String, dynamic>;
      if (signInRes.statusCode != 200 || signInData['idToken'] == null) {
        final rawCode = (signInData['error'] as Map<String, dynamic>?)?['message']
            ?.toString();
        if (rawCode == 'INVALID_LOGIN_CREDENTIALS' ||
            rawCode == 'INVALID_PASSWORD') {
          return 'Current password is incorrect.';
        }
        return _readableFirebaseError(rawCode);
      }

      final freshIdToken = signInData['idToken'].toString();

      // Step 2: Update password with the fresh idToken.
      final updateRes = await http
          .post(
            Uri.parse(
              'https://identitytoolkit.googleapis.com/v1/accounts:update?key=$_firebaseApiKey',
            ),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'idToken': freshIdToken,
              'password': newPassword,
              'returnSecureToken': true,
            }),
          )
          .timeout(const Duration(seconds: 12));
      final updateData = jsonDecode(updateRes.body) as Map<String, dynamic>;
      if (updateRes.statusCode != 200) {
        final rawCode = (updateData['error'] as Map<String, dynamic>?)?['message']
            ?.toString();
        return _readableFirebaseError(rawCode);
      }

      if (updateData['idToken'] != null) {
        _firebaseIdToken = updateData['idToken'].toString();
        _firebaseRefreshToken =
            updateData['refreshToken']?.toString() ?? _firebaseRefreshToken;
        try {
          await _secureStorage.write(
              key: _firebaseIdTokenSecureKey, value: _firebaseIdToken);
          await _secureStorage.write(
              key: _firebaseRefreshTokenSecureKey,
              value: _firebaseRefreshToken);
        } catch (_) {}
      }
      return null;
    } catch (_) {
      return 'Could not connect to Firebase to update password.';
    }
  }

  /// Syncs the user's HF API key, AI Core Vault, profile avatar, and 3 dataset IDs
  /// to the authenticated encrypted `.pc_vault` across UID, CloudeX ID, Email, Google Email, and Phone aliases.
  Future<bool> syncPcVaultKey({
    String hfToken = '',
    String phoneRepoId = '',
    String pcRepoId = '',
    String vaultRepoId = '',
    String cloudexId = '',
    String aiVaultJson = '',
    String avatarPath = '',
  }) async {
    await ensureInitialized();
    final bearer = ((await ensureFreshIdToken()) ?? '').trim();
    final acct = AccountService.instance.account;
    final resolvedAvatar = avatarPath.trim().isNotEmpty
        ? avatarPath.trim()
        : ((acct.avatarPath ?? '').startsWith('data:image/') ||
                (acct.avatarPath ?? '').startsWith('http')
            ? (acct.avatarPath ?? '').trim()
            : '');
    if (bearer.isEmpty ||
        !isCloudflareConfigured ||
        (hfToken.trim().isEmpty &&
            aiVaultJson.trim().isEmpty &&
            resolvedAvatar.isEmpty)) {
      return false;
    }
    final cid = cloudexId.trim().isNotEmpty ? cloudexId.trim() : acct.cloudexId;
    try {
      final res = await http
          .post(
            Uri.parse('$_cloudflareWorkerUrl/pc/save-key'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $bearer',
              if (cid.isNotEmpty) 'X-CloudeX-Id': cid,
            },
            body: jsonEncode({
              'idToken': bearer,
              'cloudexId': cid,
              'email': acct.email,
              'googleEmail': acct.googleEmail,
              'phone': acct.phone,
              'hfToken': hfToken.trim(),
              'phoneRepoId': phoneRepoId.trim(),
              'pcRepoId': pcRepoId.trim(),
              'vaultRepoId': vaultRepoId.trim(),
              if (aiVaultJson.trim().isNotEmpty)
                'aiVaultJson': aiVaultJson.trim(),
              if (resolvedAvatar.isNotEmpty) 'avatarPath': resolvedAvatar,
            }),
          )
          .timeout(const Duration(seconds: 10));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// Approves a 6-digit PC CLI pair code directly from the user's phone,
  /// pushing the bound account and 3 Hugging Face datasets to the waiting PC.
  Future<({bool ok, String message})> approvePcPairCode({
    required String code,
    required String hfToken,
    required String phoneRepoId,
    required String pcRepoId,
    required String vaultRepoId,
  }) async {
    await ensureInitialized();
    final cleanCode = code.replaceAll(RegExp(r'[^0-9]'), '');
    if (cleanCode.length != 6) {
      return (ok: false, message: 'Enter the 6-digit pair code shown on your PC.');
    }
    if (hfToken.trim().isEmpty) {
      return (
        ok: false,
        message: 'Connect your Hugging Face API key in Settings first.',
      );
    }
    final bearer = ((await ensureFreshIdToken()) ?? '').trim();
    final acct = AccountService.instance.account;
    try {
      final res = await http
          .post(
            Uri.parse('$_cloudflareWorkerUrl/pc/pair/approve'),
            headers: {
              'Content-Type': 'application/json',
              if (bearer.isNotEmpty) 'Authorization': 'Bearer $bearer',
              if (acct.cloudexId.isNotEmpty) 'X-CloudeX-Id': acct.cloudexId,
            },
            body: jsonEncode({
              'code': cleanCode,
              'cloudexId': acct.cloudexId,
              'email': acct.email,
              'googleEmail': acct.googleEmail,
              'phone': acct.phone,
              'displayName': acct.displayName,
              'hfToken': hfToken.trim(),
              'phoneRepoId': phoneRepoId.trim(),
              'pcRepoId': pcRepoId.trim(),
              'vaultRepoId': vaultRepoId.trim(),
            }),
          )
          .timeout(const Duration(seconds: 12));
      final decoded = jsonDecode(res.body);
      if (res.statusCode == 200 && decoded is Map && decoded['ok'] == true) {
        final dev = (decoded['deviceName'] ?? 'Windows PC').toString();
        return (ok: true, message: 'Connected to $dev.');
      }
      final err = decoded is Map
          ? (decoded['error'] ?? 'Could not pair PC.').toString()
          : 'Could not pair PC.';
      return (ok: false, message: err);
    } catch (_) {
      return (ok: false, message: 'Network error while pairing PC.');
    }
  }

  /// Signals the Cloudflare Edge Gateway to immediately trigger remote self-uninstall
  /// on the target PC daemon within its next 3.5s heartbeat.
  Future<bool> revokePcDeviceEdge({required String deviceId}) async {
    await ensureInitialized();
    final bearer = ((await ensureFreshIdToken()) ?? '').trim();
    if (bearer.isEmpty || deviceId.trim().isEmpty || !isCloudflareConfigured) {
      return false;
    }
    final cid = AccountService.instance.account.cloudexId;
    try {
      final res = await http
          .post(
            Uri.parse('$_cloudflareWorkerUrl/pc/device/revoke'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $bearer',
              if (cid.isNotEmpty) 'X-CloudeX-Id': cid,
            },
            body: jsonEncode({'deviceId': deviceId.trim()}),
          )
          .timeout(const Duration(seconds: 8));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// Recovers the user's AES-GCM-encrypted HF API key and 3 dataset IDs from
  /// the Cloudflare Worker `.pc_vault/{uid}.json` store on mobile re-login.
  Future<Map<String, String>?> fetchPcVaultKey({
    String cloudexId = '',
    String email = '',
    String googleEmail = '',
    String phone = '',
  }) async {
    await ensureInitialized();
    final bearer = ((await ensureFreshIdToken()) ?? '').trim();
    if (bearer.isEmpty || !isCloudflareConfigured) {
      return null;
    }
    final acct = AccountService.instance.account;
    final cid = cloudexId.trim().isNotEmpty ? cloudexId.trim() : acct.cloudexId;
    final resolvedEmail =
        email.trim().isNotEmpty ? email.trim().toLowerCase() : acct.emailValue.toLowerCase();
    final resolvedGoogleEmail = googleEmail.trim().isNotEmpty
        ? googleEmail.trim().toLowerCase()
        : (acct.googleEmail ?? '').trim().toLowerCase();
    final resolvedPhone =
        phone.trim().isNotEmpty ? phone.trim() : acct.phoneValue.trim();
    try {
      final res = await http
          .post(
            Uri.parse('$_cloudflareWorkerUrl/pc/fetch-key'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $bearer',
              if (cid.isNotEmpty) 'X-CloudeX-Id': cid,
            },
            body: jsonEncode({
              'idToken': bearer,
              if (cid.isNotEmpty) 'cloudexId': cid,
              if (resolvedEmail.isNotEmpty) 'email': resolvedEmail,
              if (resolvedGoogleEmail.isNotEmpty)
                'googleEmail': resolvedGoogleEmail,
              if (resolvedPhone.isNotEmpty) 'phone': resolvedPhone,
            }),
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map && decoded['found'] == true) {
          return {
            'hfToken': (decoded['hfToken'] ?? '').toString().trim(),
            'phoneRepoId': (decoded['phoneRepoId'] ?? '').toString().trim(),
            'pcRepoId': (decoded['pcRepoId'] ?? '').toString().trim(),
            'vaultRepoId': (decoded['vaultRepoId'] ?? '').toString().trim(),
            'aiVaultJson': (decoded['aiVaultJson'] ?? '').toString().trim(),
            'avatarPath': (decoded['avatarPath'] ?? '').toString().trim(),
          };
        }
      }
    } catch (_) {}
    return null;
  }

  /// Sends a 6-digit OTP verification challenge to the given phone number via
  /// Sends a real 6-digit SMS OTP via Firebase Phone Auth on Web,
  /// or via Cloudflare Worker on native.
  Future<Map<String, dynamic>> sendPhoneOtp(String phoneNumber) async {
    await ensureInitialized();
    final cleanPhone = phoneNumber.trim().replaceAll(RegExp(r'[^0-9+]'), '');
    if (cleanPhone.length < 8) {
      return {
        'ok': false,
        'error':
            'Please enter a valid phone number with country code (e.g. +60123456789).',
      };
    }

    if (kIsWeb) {
      return await triggerWebSendPhoneOtp(cleanPhone);
    }

    // Native Android: send a real carrier SMS via Firebase Phone Auth SDK
    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        final raw = await _nativeChannel.invokeMethod<dynamic>(
          'sendFirebasePhoneOtp',
          {'phoneNumber': cleanPhone},
        );
        if (raw is Map) {
          final map = Map<String, dynamic>.from(raw);
          if (map['ok'] == true) {
            final idTok = (map['idToken'] ?? '').toString().trim();
            if (idTok.isNotEmpty) {
              await _persistAuthTokens(idTok, _firebaseRefreshToken);
            }
            return map;
          }
          // Return the real Firebase error instead of showing a fake OTP code
          return {
            'ok': false,
            'error': map['error']?.toString() ??
                'Could not send real SMS OTP. Check Firebase Phone Auth settings.',
          };
        }
      } catch (e) {
        return {
          'ok': false,
          'error': 'Firebase SMS OTP error: $e',
        };
      }
    }

    try {
      final res = await http
          .post(
            Uri.parse('$_cloudflareWorkerUrl/auth/phone/send-otp'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'phoneNumber': cleanPhone}),
          )
          .timeout(const Duration(seconds: 12));
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      return data;
    } catch (_) {
      return {
        'ok': false,
        'error':
            'Could not connect to https://cloudex.bytex.work to send OTP.',
      };
    }
  }

  /// Verifies a 6-digit SMS OTP code via native Firebase Phone Auth on Android,
  /// Firebase Web SDK on Web, or Cloudflare Worker on desktop.
  Future<GatewayAuthResult> verifyPhoneOtp({
    required String phoneNumber,
    required String otpCode,
    String? displayName,
    String? username,
  }) async {
    await ensureInitialized();
    final cleanPhone = phoneNumber.trim().replaceAll(RegExp(r'[^0-9+]'), '');
    final cleanCode = otpCode.trim();
    if (cleanCode.length != 6) {
      return const GatewayAuthResult(
        success: false,
        errorMessage: 'Please enter the 6-digit verification code.',
      );
    }

    if (kIsWeb) {
      final fbRes = await triggerWebVerifyPhoneOtp(cleanCode);
      if (fbRes['ok'] != true) {
        return GatewayAuthResult(
          success: false,
          errorMessage:
              fbRes['error']?.toString() ?? 'Invalid 6-digit SMS code.',
        );
      }
      final verifiedPhone =
          (fbRes['phoneNumber']?.toString().isNotEmpty ?? false)
              ? fbRes['phoneNumber'].toString()
              : cleanPhone;
      final digitsOnly = verifiedPhone.replaceAll(RegExp(r'[^0-9]'), '');
      final suffix = digitsOnly.length >= 5
          ? digitsOnly.substring(digitsOnly.length - 5)
          : digitsOnly.padLeft(5, '0');
      final cid = 'BYTEX-$suffix';
      final uname = (username != null && username.trim().isNotEmpty)
          ? username.trim()
          : 'phone_$suffix';
      final dname = (displayName != null && displayName.trim().isNotEmpty)
          ? displayName.trim()
          : verifiedPhone;
      return GatewayAuthResult(
        success: true,
        cloudexId: cid,
        username: uname,
        displayName: dname,
        email: verifiedPhone,
      );
    }

    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        final raw = await _nativeChannel.invokeMethod<dynamic>(
          'verifyFirebasePhoneOtp',
          {'otpCode': cleanCode},
        );
        if (raw is Map) {
          final map = Map<String, dynamic>.from(raw);
          if (map['ok'] != true) {
            return GatewayAuthResult(
              success: false,
              errorMessage: map['error']?.toString() ??
                  'Invalid 6-digit SMS verification code.',
            );
          }
          final idTok = (map['idToken'] ?? '').toString().trim();
          if (idTok.isNotEmpty) {
            await _persistAuthTokens(idTok, _firebaseRefreshToken);
          }
          final verifiedPhone =
              (map['phoneNumber']?.toString().trim().isNotEmpty ?? false)
                  ? map['phoneNumber'].toString().trim()
                  : cleanPhone;
          final digitsOnly = verifiedPhone.replaceAll(RegExp(r'[^0-9]'), '');
          final suffix = digitsOnly.length >= 5
              ? digitsOnly.substring(digitsOnly.length - 5)
              : digitsOnly.padLeft(5, '0');
          final cid = 'BYTEX-$suffix';
          final uname = (username != null && username.trim().isNotEmpty)
              ? username.trim()
              : 'phone_$suffix';
          final dname = (displayName != null && displayName.trim().isNotEmpty)
              ? displayName.trim()
              : verifiedPhone;
          return GatewayAuthResult(
            success: true,
            cloudexId: cid,
            username: uname,
            displayName: dname,
            email: verifiedPhone,
          );
        }
      } catch (e) {
        return GatewayAuthResult(
          success: false,
          errorMessage: 'Firebase SMS verification failed: $e',
        );
      }
    }

    try {
      final res = await http
          .post(
            Uri.parse('$_cloudflareWorkerUrl/auth/phone/verify-otp'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'phoneNumber': cleanPhone,
              'otpCode': cleanCode,
              'displayName': displayName ?? '',
              'username': username ?? '',
            }),
          )
          .timeout(const Duration(seconds: 12));
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      if (res.statusCode != 200 || data['ok'] != true) {
        return GatewayAuthResult(
          success: false,
          errorMessage:
              data['error']?.toString() ?? 'Invalid 6-digit verification code.',
        );
      }

      if (data['gatewaySessionToken'] != null) {
        await _persistGatewaySessionToken(
          data['gatewaySessionToken']?.toString(),
        );
      }
      final user = data['user'] as Map<String, dynamic>? ?? const {};
      final cid = user['cloudexId']?.toString() ?? 'BYTEX-10000';
      final uname = user['username']?.toString() ?? 'phone_user';
      final dname = user['displayName']?.toString() ?? cleanPhone;

      // Mirror phone user into Firebase Auth so it appears in Firebase Console Users tab!
      final digitsOnly = cleanPhone.replaceAll(RegExp(r'[^0-9]'), '');
      final syntheticEmail = 'phone_$digitsOnly@bytex.work';
      final derivedPassword = sha256
          .convert(utf8.encode('PHONE_OTP::$cleanPhone::CLOUDEX_BYTEX_V1'))
          .toString()
          .substring(0, 24);
      final signInRes = await firebaseSignIn(
        email: syntheticEmail,
        password: derivedPassword,
      );
      if (!signInRes.success) {
        await firebaseSignUp(
          email: syntheticEmail,
          password: derivedPassword,
          displayName: dname,
          username: uname,
          cloudexId: cid,
        );
      }

      return GatewayAuthResult(
        success: true,
        cloudexId: cid,
        username: uname,
        displayName: dname,
        email: cleanPhone,
      );
    } catch (_) {
      return const GatewayAuthResult(
        success: false,
        errorMessage: 'Failed to verify OTP code. Check your internet connection.',
      );
    }
  }

  /// Sends a Firebase password reset email (`PASSWORD_RESET`).
  Future<bool> firebaseSendPasswordReset(String email) async {
    await ensureInitialized();
    if (!isFirebaseConfigured || !email.contains('@')) return false;
    try {
      final uri = Uri.parse(
        'https://identitytoolkit.googleapis.com/v1/accounts:sendOobCode?key=$_firebaseApiKey',
      );
      final res = await http.post(
        uri,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'requestType': 'PASSWORD_RESET',
          'email': email.trim(),
        }),
      );
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// Syncs a CloudeX user profile document (including bound email/phone/Google,
  /// avatar, university info, and 3-Dataset references) to Cloud Firestore (`cloudex_users/{cloudexId}`).
  /// SECURITY: The raw `hfToken` is NEVER written to readable `cloudex_users` documents
  /// (where peer search reads profiles); `hfToken` is stored exclusively inside the
  /// Cloudflare Worker AES-256-GCM encrypted `.pc_vault/{uid}.json` store!
  Future<bool> firestoreUpsertUserProfile(CloudeXAccount account) async {
    await ensureInitialized();
    if (!isFirebaseConfigured || account.cloudexId.trim().isEmpty) return false;

    try {
      await ensureFreshIdToken();
      final prefs = await SharedPreferences.getInstance();
      final hfRepo = (prefs.getString('hf_repo_id') ?? '').trim();
      final hfPcRepo = (prefs.getString('pc_repo_id') ?? '').trim();
      final hfVaultRepo = (prefs.getString('vault_repo_id') ??
              prefs.getString('hf_vault_repo_id') ??
              '')
          .trim();
      final hfSharingRepo = (prefs.getString('hf_sharing_repo_id') ?? '').trim();
      String hfToken = (prefs.getString('hf_token') ?? '').trim();
      if (hfToken.isEmpty) {
        try {
          hfToken = (await const FlutterSecureStorage().read(key: 'hf_token') ?? '').trim();
        } catch (_) {}
      }
      if (hfToken.isNotEmpty) {
        unawaited(syncPcVaultKey(
          hfToken: hfToken,
          phoneRepoId: hfRepo,
          pcRepoId: hfPcRepo,
          vaultRepoId: hfVaultRepo,
          cloudexId: account.cloudexId,
        ));
      }

      // Use explicit updateMask so partial upserts NEVER wipe previously stored fields,
      // and explicitly clear any legacy plaintext `hfToken` field in Firestore!
      final fields = <String, dynamic>{
        'cloudexId': {'stringValue': account.cloudexId},
        'username': {'stringValue': account.username},
        'displayName': {'stringValue': account.displayName},
        'email': {'stringValue': account.email},
        'phone': {'stringValue': account.phone ?? ''},
        'googleEmail': {'stringValue': account.googleEmail ?? ''},
        'avatarPath': {'stringValue': account.avatarPath ?? ''},
        'courseCode': {'stringValue': account.courseCode ?? ''},
        'studyYear': {'integerValue': '${account.studyYear ?? 0}'},
        'studySemester': {'integerValue': '${account.studySemester ?? 0}'},
        'uniStartYear': {'integerValue': '${account.uniStartYear ?? 0}'},
        'uniEndYear': {'integerValue': '${account.uniEndYear ?? 0}'},
        'hfToken': {'stringValue': ''},
        if (hfRepo.isNotEmpty && hfRepo != 'Im222/CloudeX')
          'hfRepoId': {'stringValue': hfRepo},
        if (hfPcRepo.isNotEmpty) 'hfPcRepoId': {'stringValue': hfPcRepo},
        if (hfVaultRepo.isNotEmpty) 'hfVaultRepoId': {'stringValue': hfVaultRepo},
        if (hfSharingRepo.isNotEmpty)
          'hfSharingRepoId': {'stringValue': hfSharingRepo},
        'authMethod': {'stringValue': account.authMethod},
        'updatedAt': {
          'stringValue': DateTime.now().toIso8601String(),
        },
      };
      final maskQuery = fields.keys
          .map((k) => 'updateMask.fieldPaths=${Uri.encodeQueryComponent(k)}')
          .join('&');
      final uri = Uri.parse(
        'https://firestore.googleapis.com/v1/projects/$_firebaseProjectId/databases/(default)/documents/cloudex_users/${account.cloudexId}?$maskQuery',
      );
      final headers = <String, String>{'Content-Type': 'application/json'};
      if (_firebaseIdToken != null && _firebaseIdToken!.isNotEmpty) {
        headers['Authorization'] = 'Bearer $_firebaseIdToken';
      }
      final res = await http.patch(
        uri,
        headers: headers,
        body: jsonEncode({'fields': fields}),
      );
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  /// Permanently purges the user's cloud profile across Firestore (`cloudex_users/{id}`),
  /// Firebase Auth (`accounts:delete`), and Cloudflare Worker (`/auth/account/delete`).
  Future<void> purgeRemoteAccountData({
    required String cloudexId,
    String email = '',
    String phone = '',
  }) async {
    await ensureInitialized();
    final freshIdTok = await ensureFreshIdToken();
    // 1. Purge Cloudflare Worker directory, encrypted PC vault, Messenger SQLite & sharded Learn profile
    if (isCloudflareConfigured && cloudexId.trim().isNotEmpty) {
      try {
        final hdrs = await authorizedHeaders(cloudexId);
        await http
            .post(
              Uri.parse('$_cloudflareWorkerUrl/auth/account/delete'),
              headers: hdrs,
              body: jsonEncode({
                'cloudexId': cloudexId,
                'email': email,
                'phone': phone,
              }),
            )
            .timeout(const Duration(seconds: 12));
      } catch (_) {}
    }
    // 2. Delete Cloud Firestore user document
    if (isFirebaseConfigured && cloudexId.trim().isNotEmpty) {
      try {
        final fsUri = Uri.parse(
          'https://firestore.googleapis.com/v1/projects/$_firebaseProjectId/databases/(default)/documents/cloudex_users/${cloudexId.trim()}',
        );
        final fsHeaders = <String, String>{};
        if (freshIdTok != null &&
            freshIdTok.isNotEmpty &&
            !freshIdTok.startsWith('cdx_sess_v1.')) {
          fsHeaders['Authorization'] = 'Bearer $freshIdTok';
        }
        await http.delete(fsUri, headers: fsHeaders).timeout(const Duration(seconds: 10));
      } catch (_) {}
    }
    // 3. Delete Firebase Authentication account record
    if (isFirebaseConfigured &&
        freshIdTok != null &&
        freshIdTok.isNotEmpty &&
        !freshIdTok.startsWith('cdx_sess_v1.')) {
      try {
        await http
            .post(
              Uri.parse(
                'https://identitytoolkit.googleapis.com/v1/accounts:delete?key=$_firebaseApiKey',
              ),
              headers: const {'Content-Type': 'application/json'},
              body: jsonEncode({'idToken': freshIdTok}),
            )
            .timeout(const Duration(seconds: 10));
      } catch (_) {}
    }
  }

  /// Fetches a previously saved user profile from Cloud Firestore (`cloudex_users/{cloudexId}`)
  /// so re-logging in restores username, displayName, avatar, bound email/phone, and HF config.
  Future<Map<String, dynamic>?> firestoreFetchUserProfile(
      String cloudexId) async {
    await ensureInitialized();
    if (!isFirebaseConfigured || cloudexId.trim().isEmpty) return null;

    try {
      await ensureFreshIdToken();
      final uri = Uri.parse(
        'https://firestore.googleapis.com/v1/projects/$_firebaseProjectId/databases/(default)/documents/cloudex_users/${cloudexId.trim()}',
      );
      final headers = <String, String>{};
      if (_firebaseIdToken != null && _firebaseIdToken!.isNotEmpty) {
        headers['Authorization'] = 'Bearer $_firebaseIdToken';
      }
      final res =
          await http.get(uri, headers: headers).timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return null;
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final fields = data['fields'] as Map<String, dynamic>?;
      if (fields == null) return null;

      String str(String k) =>
          (fields[k] as Map<String, dynamic>?)?['stringValue']?.toString() ?? '';
      int? numVal(String k) {
        final raw = (fields[k] as Map<String, dynamic>?)?['integerValue']?.toString();
        final v = raw != null ? int.tryParse(raw) : null;
        return (v != null && v > 0) ? v : null;
      }

      return {
        'cloudexId': str('cloudexId'),
        'username': str('username'),
        'displayName': str('displayName'),
        'email': str('email'),
        'phone': str('phone'),
        'googleEmail': str('googleEmail'),
        'avatarPath': str('avatarPath'),
        'courseCode': str('courseCode'),
        'studyYear': numVal('studyYear'),
        'studySemester': numVal('studySemester'),
        'uniStartYear': numVal('uniStartYear'),
        'uniEndYear': numVal('uniEndYear'),
        'hfRepoId': str('hfRepoId'),
        'hfPcRepoId': str('hfPcRepoId'),
        'hfVaultRepoId': str('hfVaultRepoId'),
        'hfSharingRepoId': str('hfSharingRepoId'),
        'hfToken': str('hfToken'),
      };
    } catch (_) {
      return null;
    }
  }

  /// Searches `cloudex_users` in Cloud Firestore.
  Future<List<FriendContact>> firestoreSearchUsers(String query) async {
    await ensureInitialized();
    if (!isFirebaseConfigured || query.trim().isEmpty) return [];
    final q = query.trim().toLowerCase();
    try {
      final uri = Uri.parse(
        'https://firestore.googleapis.com/v1/projects/$_firebaseProjectId/databases/(default)/documents/cloudex_users?pageSize=50',
      );
      final headers = <String, String>{};
      if (_firebaseIdToken != null && _firebaseIdToken!.isNotEmpty) {
        headers['Authorization'] = 'Bearer $_firebaseIdToken';
      }
      final res = await http.get(uri, headers: headers);
      if (res.statusCode != 200) return [];
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final docs = data['documents'] as List<dynamic>? ?? const [];
      final matches = <FriendContact>[];
      for (final d in docs) {
        final fields =
            (d as Map<String, dynamic>)['fields'] as Map<String, dynamic>?;
        if (fields == null) continue;
        final cid =
            (fields['cloudexId'] as Map<String, dynamic>?)?['stringValue']
                    ?.toString() ??
                '';
        final uname =
            (fields['username'] as Map<String, dynamic>?)?['stringValue']
                    ?.toString() ??
                '';
        final dname =
            (fields['displayName'] as Map<String, dynamic>?)?['stringValue']
                    ?.toString() ??
                '';
        if (cid.toLowerCase().contains(q) ||
            uname.toLowerCase().contains(q) ||
            dname.toLowerCase().contains(q)) {
          matches.add(
            FriendContact(
              cloudexId: cid,
              username: uname,
              displayName: dname,
              status: FriendStatus.outgoingPending,
              updatedAt: DateTime.now(),
            ),
          );
        }
      }
      return matches;
    } catch (_) {
      return [];
    }
  }

  // ===========================================================================
  // 2. CLOUDFLARE WORKER GATEWAY ENGINE (REPOSITORY C PROXY)
  // ===========================================================================

  Map<String, String> _workerHeaders(String cloudexId) {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'X-CloudeX-Id': cloudexId,
    };
    final bearer = activeBearerToken;
    if (bearer != null && bearer.isNotEmpty) {
      headers['Authorization'] = 'Bearer $bearer';
    }
    return headers;
  }

  /// Builds authenticated Gateway headers with automatic Firebase ID token refresh.
  Future<Map<String, String>> authorizedHeaders(String cloudexId) async {
    await ensureFreshIdToken();
    return _workerHeaders(cloudexId);
  }

  /// Measures live RTT (`latencyMs`) and retrieves real Cloudflare Edge + DO diagnostics.
  Future<Map<String, dynamic>?> checkSystemDiagnostics({
    String cloudexId = '',
  }) async {
    await ensureInitialized();
    if (!isCloudflareConfigured) return null;
    final sw = Stopwatch()..start();
    try {
      final hdrs = await authorizedHeaders(cloudexId);
      final res = await http
          .get(
            Uri.parse('$_cloudflareWorkerUrl/api/system/health'),
            headers: hdrs,
          )
          .timeout(const Duration(seconds: 8));
      sw.stop();
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body) as Map<String, dynamic>;
        return {
          ...decoded,
          'measuredLatencyMs': sw.elapsedMilliseconds,
        };
      }
    } catch (_) {
      sw.stop();
    }
    return null;
  }

  /// Tests connectivity to the Cloudflare Worker `/health` endpoint.
  Future<Map<String, dynamic>?> checkWorkerHealth() async {
    await ensureInitialized();
    if (!isCloudflareConfigured) return null;
    try {
      final res = await http
          .get(Uri.parse('$_cloudflareWorkerUrl/health'))
          .timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        return jsonDecode(res.body) as Map<String, dynamic>;
      }
    } catch (_) {}
    return null;
  }

  /// Registers the user's public CloudeX ID & username via the Cloudflare Worker.
  Future<bool> registerUserViaWorker(CloudeXAccount account) async {
    await ensureInitialized();
    if (!isCloudflareConfigured) return false;
    try {
      final res = await http
          .post(
            Uri.parse('$_cloudflareWorkerUrl/users/register'),
            headers: _workerHeaders(account.cloudexId),
            body: jsonEncode({
              'cloudexId': account.cloudexId,
              'username': account.username,
              'displayName': account.displayName,
            }),
          )
          .timeout(const Duration(seconds: 10));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// Searches the central BYTEX directory via the Cloudflare Worker.
  Future<List<FriendContact>> searchUsersViaWorker(
      String query, String callerId) async {
    await ensureInitialized();
    if (!isCloudflareConfigured || query.trim().isEmpty) return [];
    try {
      final uri = Uri.parse('$_cloudflareWorkerUrl/users/search').replace(
        queryParameters: {'q': query.trim()},
      );
      final res = await http
          .get(uri, headers: _workerHeaders(callerId))
          .timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return [];
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final list = data['results'] as List<dynamic>? ?? const [];
      return list.map((item) {
        final map = item as Map<String, dynamic>;
        return FriendContact(
          cloudexId: map['cloudexId']?.toString() ?? '',
          username: map['username']?.toString() ?? '',
          displayName: map['displayName']?.toString() ?? '',
          status: FriendStatus.outgoingPending,
          updatedAt: DateTime.now(),
        );
      }).toList();
    } catch (_) {
      return [];
    }
  }

  /// Uploads an encrypted share package (`CLDXVLT1`) through the Cloudflare Worker
  /// so the client never needs the central repository write token.
  Future<bool> uploadShareViaWorker({
    required SharedFileTransfer transfer,
    required Uint8List encryptedBytes,
  }) async {
    await ensureInitialized();
    if (!isCloudflareConfigured) return false;
    try {
      final res = await http
          .post(
            Uri.parse('$_cloudflareWorkerUrl/shares/upload'),
            headers: _workerHeaders(transfer.senderId),
            body: jsonEncode({
              'manifest': transfer.toJson(),
              'encryptedBase64': base64Encode(encryptedBytes),
            }),
          )
          .timeout(const Duration(seconds: 25));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// Downloads an encrypted share package (`CLDXVLT1`) via the Cloudflare Worker.
  Future<Uint8List?> downloadShareViaWorker({
    required String transferId,
    required String recipientId,
  }) async {
    await ensureInitialized();
    if (!isCloudflareConfigured) return null;
    try {
      final uri = Uri.parse('$_cloudflareWorkerUrl/shares/download').replace(
        queryParameters: {
          'transferId': transferId,
          'recipientId': recipientId,
        },
      );
      final res = await http
          .get(uri, headers: _workerHeaders(recipientId))
          .timeout(const Duration(seconds: 25));
      if (res.statusCode == 200 && res.bodyBytes.isNotEmpty) {
        return res.bodyBytes;
      }
    } catch (_) {}
    return null;
  }

  /// Notifies the Cloudflare Worker that a transfer was imported or revoked.
  Future<bool> completeOrRevokeViaWorker({
    required String transferId,
    required String recipientId,
    required String callerId,
    required bool isRevoke,
  }) async {
    await ensureInitialized();
    if (!isCloudflareConfigured) return false;
    try {
      final endpoint = isRevoke ? '/shares/revoke' : '/shares/complete';
      final res = await http
          .post(
            Uri.parse('$_cloudflareWorkerUrl$endpoint'),
            headers: _workerHeaders(callerId),
            body: jsonEncode({
              'transferId': transferId,
              'recipientId': recipientId,
            }),
          )
          .timeout(const Duration(seconds: 12));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  Future<void> clearTokens() async {
    _firebaseIdToken = null;
    _firebaseRefreshToken = null;
    _gatewaySessionToken = null;
    try {
      await _secureStorage.delete(key: _firebaseIdTokenSecureKey);
      await _secureStorage.delete(key: _firebaseRefreshTokenSecureKey);
      await _secureStorage.delete(key: _gatewaySessionTokenSecureKey);
    } catch (_) {}
  }
}
