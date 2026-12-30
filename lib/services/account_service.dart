import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'backend_gateway_service.dart';
import 'cloudex_ai_hub.dart';
import 'hf_service.dart';
import 'messenger_service.dart';

/// Represents an independent CloudeX user account (Part 10).
/// Supports linking Email, Phone, and Google Account independently into one account.
class CloudeXAccount {
  final String cloudexId;
  final String username;
  final String displayName;
  final String email;
  final String? phone;
  final String? googleEmail;
  final String? courseCode;
  final int? studyYear;
  final int? studySemester;
  final int? uniStartYear;
  final int? uniEndYear;
  final int? studyDurationYears;
  final String? avatarPath;
  final String authMethod;
  final bool isSignedIn;
  final DateTime createdAt;
  final DateTime? lastSyncedAt;

  const CloudeXAccount({
    required this.cloudexId,
    required this.username,
    required this.displayName,
    required this.email,
    this.phone,
    this.googleEmail,
    this.courseCode,
    this.studyYear,
    this.studySemester,
    this.uniStartYear,
    this.uniEndYear,
    this.studyDurationYears,
    this.avatarPath,
    required this.authMethod,
    required this.isSignedIn,
    required this.createdAt,
    this.lastSyncedAt,
  });

  static bool _looksLikePhone(String raw) {
    final t = raw.trim();
    if (t.isEmpty || t.contains('@')) return false;
    final digits = t.replaceAll(RegExp(r'[\s\-\(\)]'), '');
    return t.startsWith('+') || RegExp(r'^\d{7,}$').hasMatch(digits);
  }

  String get emailValue => email.contains('@') ? email.trim() : '';
  String get phoneValue {
    final p = (phone ?? '').trim();
    if (p.isNotEmpty) return p;
    return _looksLikePhone(email) ? email.trim() : '';
  }

  String get googleEmailValue {
    final g = (googleEmail ?? '').trim();
    if (g.contains('@')) return g;
    if (authMethod.toLowerCase().contains('google') && email.contains('@')) {
      return email.trim();
    }
    return '';
  }

  bool get hasEmail => emailValue.isNotEmpty;
  bool get hasPhone => phoneValue.isNotEmpty;
  bool get hasGoogle => googleEmailValue.contains('@');
  int get linkedMethodsCount =>
      (hasEmail ? 1 : 0) + (hasPhone ? 1 : 0) + (hasGoogle ? 1 : 0);

  String get courseCodeValue => (courseCode ?? '').trim().toUpperCase();
  int get studyYearValue => studyYear ?? 0;
  int get studySemesterValue => studySemester ?? 0;
  int get uniStartYearValue => uniStartYear ?? 0;
  int get uniEndYearValue => uniEndYear ?? 0;
  int get studyDurationYearsValue {
    final d = studyDurationYears ?? 0;
    if (d > 0) return d;
    if (uniStartYearValue > 0 && uniEndYearValue > uniStartYearValue) {
      return uniEndYearValue - uniStartYearValue;
    }
    return 0;
  }

  bool get hasAcademicInfo =>
      courseCodeValue.isNotEmpty ||
      studyYearValue > 0 ||
      studySemesterValue > 0 ||
      uniStartYearValue > 0;
  String get academicSummary {
    final parts = <String>[];
    if (courseCodeValue.isNotEmpty) parts.add(courseCodeValue);
    if (studyYearValue > 0 && studySemesterValue > 0) {
      parts.add('Y$studyYearValue S$studySemesterValue');
    } else if (studyYearValue > 0) {
      parts.add('Year $studyYearValue');
    } else if (studySemesterValue > 0) {
      parts.add('Sem $studySemesterValue');
    }
    if (uniStartYearValue > 0 && uniEndYearValue > 0) {
      parts.add('$uniStartYearValue-$uniEndYearValue');
    }
    return parts.isEmpty ? 'Not set' : parts.join(' · ');
  }

  String get statusLabel => isSignedIn ? 'Signed In' : 'Signed Out';

  CloudeXAccount copyWith({
    String? cloudexId,
    String? username,
    String? displayName,
    String? email,
    String? phone,
    String? googleEmail,
    String? courseCode,
    int? studyYear,
    int? studySemester,
    int? uniStartYear,
    int? uniEndYear,
    int? studyDurationYears,
    bool clearEmail = false,
    bool clearPhone = false,
    bool clearGoogle = false,
    String? avatarPath,
    String? authMethod,
    bool? isSignedIn,
    DateTime? createdAt,
    DateTime? lastSyncedAt,
  }) {
    return CloudeXAccount(
      cloudexId: cloudexId ?? this.cloudexId,
      username: username ?? this.username,
      displayName: displayName ?? this.displayName,
      email: clearEmail ? '' : (email ?? this.email),
      phone: clearPhone ? '' : (phone ?? phoneValue),
      googleEmail: clearGoogle ? '' : (googleEmail ?? googleEmailValue),
      courseCode: courseCode ?? courseCodeValue,
      studyYear: studyYear ?? studyYearValue,
      studySemester: studySemester ?? studySemesterValue,
      uniStartYear: uniStartYear ?? uniStartYearValue,
      uniEndYear: uniEndYear ?? uniEndYearValue,
      studyDurationYears: studyDurationYears ?? studyDurationYearsValue,
      avatarPath: avatarPath ?? this.avatarPath,
      authMethod: authMethod ?? this.authMethod,
      isSignedIn: isSignedIn ?? this.isSignedIn,
      createdAt: createdAt ?? this.createdAt,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'cloudexId': cloudexId,
        'username': username,
        'displayName': displayName,
        'email': emailValue,
        'phone': phoneValue,
        'googleEmail': googleEmailValue,
        'courseCode': courseCodeValue,
        'studyYear': studyYearValue,
        'studySemester': studySemesterValue,
        'uniStartYear': uniStartYearValue,
        'uniEndYear': uniEndYearValue,
        'studyDurationYears': studyDurationYearsValue,
        'avatarPath': avatarPath,
        'authMethod': authMethod,
        'isSignedIn': isSignedIn,
        'createdAt': createdAt.toIso8601String(),
        'lastSyncedAt': lastSyncedAt?.toIso8601String(),
      };

  factory CloudeXAccount.fromJson(Map<String, dynamic> json) {
    final rawEmail = json['email']?.toString().trim() ?? '';
    final rawPhone = json['phone']?.toString().trim() ?? '';
    final rawGoogle = json['googleEmail']?.toString().trim() ?? '';
    final method = json['authMethod']?.toString() ?? 'Email & Password';

    String resolvedEmail = rawEmail;
    String resolvedPhone = rawPhone;
    String resolvedGoogle = rawGoogle;

    if (resolvedPhone.isEmpty && _looksLikePhone(rawEmail)) {
      resolvedPhone = rawEmail;
      resolvedEmail = '';
    }
    if (resolvedGoogle.isEmpty &&
        method.toLowerCase().contains('google') &&
        resolvedEmail.contains('@')) {
      resolvedGoogle = resolvedEmail;
    }

    return CloudeXAccount(
      cloudexId: json['cloudexId']?.toString() ?? 'BYTEX-10482',
      username: json['username']?.toString() ?? 'imranzainal',
      displayName: json['displayName']?.toString() ?? 'Imran Zainal',
      email: resolvedEmail,
      phone: resolvedPhone,
      googleEmail: resolvedGoogle,
      courseCode: json['courseCode']?.toString().trim().toUpperCase() ?? '',
      studyYear: int.tryParse(json['studyYear']?.toString() ?? '') ?? 0,
      studySemester:
          int.tryParse(json['studySemester']?.toString() ?? '') ?? 0,
      uniStartYear: int.tryParse(json['uniStartYear']?.toString() ?? '') ?? 0,
      uniEndYear: int.tryParse(json['uniEndYear']?.toString() ?? '') ?? 0,
      studyDurationYears:
          int.tryParse(json['studyDurationYears']?.toString() ?? '') ?? 0,
      avatarPath: json['avatarPath']?.toString(),
      authMethod: method,
      isSignedIn: json['isSignedIn'] == true,
      createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? '') ??
          DateTime.now(),
      lastSyncedAt: json['lastSyncedAt'] != null
          ? DateTime.tryParse(json['lastSyncedAt'].toString())
          : null,
    );
  }
}

/// Independent CloudeX Account System (Part 10).
/// Manages user identity, CloudeX ID (`BYTEX-XXXXX`), real Firebase & Cloudflare
/// authentication (Email/Password, Google Account Picker, Phone 6-Digit OTP),
/// and cloud metadata backup/restore across reinstalls.
class AccountService extends ChangeNotifier {
  static final AccountService instance = AccountService._internal();
  factory AccountService() => instance;
  AccountService._internal();

  static const _accountJsonKey = 'cloudex_account_v1';
  static const _passwordHashKey = 'cloudex_account_pw_hash_v1';
  static const _firstTimeSetupDoneKey = 'cloudex_first_time_setup_done_v1';
  static const _guestModeKey = 'cloudex_guest_mode_v1';
  static const _secureStorage = FlutterSecureStorage();

  CloudeXAccount _account = CloudeXAccount(
    cloudexId: 'BYTEX-10482',
    username: 'imranzainal',
    displayName: 'Imran Zainal',
    email: 'imran@bytex.cloud',
    authMethod: 'Email & Password',
    isSignedIn: false,
    createdAt: DateTime(2025, 1, 1),
  );

  bool _initialized = false;
  bool _hasCompletedFirstTimeSetup = false;
  bool _isGuest = false;

  CloudeXAccount get account => _account;
  bool get isInitialized => _initialized;
  bool get hasCompletedFirstTimeSetup => _hasCompletedFirstTimeSetup;
  bool get isGuest => _isGuest;

  Future<void> ensureInitialized() async {
    if (_initialized) return;
    await BackendGatewayService.instance.ensureInitialized();
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_accountJsonKey);
    final legacyAvatar = prefs.getString('profile_avatar_path');

    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        _account = CloudeXAccount.fromJson(decoded);
        if (legacyAvatar != null &&
            legacyAvatar.isNotEmpty &&
            _account.avatarPath == null) {
          _account = _account.copyWith(avatarPath: legacyAvatar);
        }
      } catch (_) {}
    } else {
      final legacyName = prefs.getString('profile_display_name');
      final disp =
          (legacyName != null && legacyName.isNotEmpty) ? legacyName : 'CloudeX User';
      final generatedId = _generateCloudeXId(disp);
      final uname = disp
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9]'), '')
          .padRight(4, 'x');
      _account = CloudeXAccount(
        cloudexId: generatedId,
        username: uname,
        displayName: disp,
        email: '$uname@bytex.work',
        avatarPath: legacyAvatar,
        authMethod: 'Local Profile',
        isSignedIn: false,
        createdAt: DateTime.now(),
      );
      await _persistAccount(prefs);
    }

    _hasCompletedFirstTimeSetup =
        prefs.getBool(_firstTimeSetupDoneKey) ?? false;
    _isGuest = prefs.getBool(_guestModeKey) ?? false;
    if (_account.isSignedIn && !_hasCompletedFirstTimeSetup) {
      _hasCompletedFirstTimeSetup = true;
      await prefs.setBool(_firstTimeSetupDoneKey, true);
    }

    _initialized = true;
    notifyListeners();
  }

  Future<void> _markSetupComplete({bool isGuest = false}) async {
    _hasCompletedFirstTimeSetup = true;
    _isGuest = isGuest;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_firstTimeSetupDoneKey, true);
    await prefs.setBool(_guestModeKey, isGuest);
  }

  /// Allows the user to enter CloudeX in Guest mode during first-time setup.
  Future<void> continueAsGuest() async {
    await ensureInitialized();
    _account = _account.copyWith(
      displayName: _account.displayName.isEmpty ? 'Guest User' : _account.displayName,
      authMethod: 'Guest',
      isSignedIn: false,
    );
    await _persistAccount();
    await _markSetupComplete(isGuest: true);
    notifyListeners();
  }

  static String _generateCloudeXId(String seed) {
    final digest = sha256.convert(utf8.encode('BYTEX:$seed')).bytes;
    final numVal =
        ((digest[0] << 16) | (digest[1] << 8) | digest[2]) % 90000 + 10000;
    return 'BYTEX-$numVal';
  }

  static String _hashPassword(String email, String password) {
    final normalized = '${email.trim().toLowerCase()}::$password::BYTEX_SALT_V1';
    return sha256.convert(utf8.encode(normalized)).toString();
  }

  static const _unifiedDirectoryKey = 'cloudex_unified_accounts_v1';

  static String _normalizePhone(String raw) {
    return raw.trim().replaceAll(RegExp(r'[^0-9+]'), '');
  }

  Future<Map<String, dynamic>> _loadUnifiedDirectory(
      [SharedPreferences? existingPrefs]) async {
    final prefs = existingPrefs ?? await SharedPreferences.getInstance();
    final raw = prefs.getString(_unifiedDirectoryKey);
    if (raw == null || raw.isEmpty) return <String, dynamic>{};
    try {
      return Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  Future<CloudeXAccount?> _lookupUnifiedAccount({
    String? email,
    String? phone,
  }) async {
    final dir = await _loadUnifiedDirectory();
    if (phone != null) {
      final norm = _normalizePhone(phone);
      if (norm.isNotEmpty && dir['phone:$norm'] is Map) {
        try {
          return CloudeXAccount.fromJson(
              Map<String, dynamic>.from(dir['phone:$norm'] as Map));
        } catch (_) {}
      }
    }
    if (email != null) {
      final clean = email.trim().toLowerCase();
      if (clean.contains('@') && dir['email:$clean'] is Map) {
        try {
          return CloudeXAccount.fromJson(
              Map<String, dynamic>.from(dir['email:$clean'] as Map));
        } catch (_) {}
      }
    }
    return null;
  }

  Future<void> _indexAccountInDirectory(
      CloudeXAccount acc, SharedPreferences prefs) async {
    if (!acc.isSignedIn && acc.linkedMethodsCount == 0) return;
    final dir = await _loadUnifiedDirectory(prefs);
    final snapshot = acc.toJson();
    if (acc.hasEmail) {
      dir['email:${acc.emailValue.toLowerCase()}'] = snapshot;
    }
    if (acc.hasPhone) {
      final norm = _normalizePhone(acc.phoneValue);
      if (norm.isNotEmpty) dir['phone:$norm'] = snapshot;
    }
    if (acc.hasGoogle) {
      dir['google:${acc.googleEmailValue.toLowerCase()}'] = snapshot;
    }
    await prefs.setString(_unifiedDirectoryKey, jsonEncode(dir));
  }

  Future<void> _persistAccount([SharedPreferences? existingPrefs]) async {
    final prefs = existingPrefs ?? await SharedPreferences.getInstance();
    await prefs.setString(_accountJsonKey, jsonEncode(_account.toJson()));
    await prefs.setString('profile_display_name', _account.displayName);
    if (_account.avatarPath != null) {
      await prefs.setString('profile_avatar_path', _account.avatarPath!);
    }
    if (_account.linkedMethodsCount > 0) {
      await _indexAccountInDirectory(_account, prefs);
    }
  }

  Future<void> updateProfile({
    String? displayName,
    String? username,
    String? email,
    String? courseCode,
    int? studyYear,
    int? studySemester,
    int? uniStartYear,
    int? uniEndYear,
    int? studyDurationYears,
    String? avatarPath,
  }) async {
    await ensureInitialized();
    _account = _account.copyWith(
      displayName: displayName != null && displayName.trim().isNotEmpty
          ? displayName.trim()
          : _account.displayName,
      username: username != null && username.trim().isNotEmpty
          ? username.trim().toLowerCase().replaceAll(' ', '')
          : _account.username,
      email: email != null && email.trim().isNotEmpty
          ? email.trim()
          : _account.email,
      courseCode: courseCode != null
          ? courseCode.trim().toUpperCase()
          : _account.courseCodeValue,
      studyYear: studyYear ?? _account.studyYearValue,
      studySemester: studySemester ?? _account.studySemesterValue,
      uniStartYear: uniStartYear ?? _account.uniStartYearValue,
      uniEndYear: uniEndYear ?? _account.uniEndYearValue,
      studyDurationYears:
          studyDurationYears ?? _account.studyDurationYearsValue,
      avatarPath: avatarPath ?? _account.avatarPath,
    );
    await _persistAccount();
    notifyListeners();
    try {
      await BackendGatewayService.instance.firestoreUpsertUserProfile(_account);
      await BackendGatewayService.instance.registerUserViaWorker(_account);
    } catch (_) {}
  }

  /// Registers a new account in Firebase (`cloudex-bytex`) + Cloudflare Worker (`https://cloudex.bytex.work`).
  Future<String?> signUpWithEmail({
    required String displayName,
    required String username,
    required String email,
    required String password,
    String? courseCode,
    int? studyYear,
    int? studySemester,
    int? uniStartYear,
    int? uniEndYear,
    int? studyDurationYears,
  }) async {
    await ensureInitialized();
    if (displayName.trim().isEmpty) return 'Display name is required.';
    if (username.trim().length < 3) {
      return 'Username must be at least 3 characters.';
    }
    if (!email.contains('@') || !email.contains('.')) {
      return 'Enter a valid email address.';
    }
    if (password.length < 6) {
      return 'Password must be at least 6 characters.';
    }

    final cleanEmail = email.trim().toLowerCase();
    final cleanUsername =
        username.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9_.]'), '');
    final id = _generateCloudeXId('$cleanEmail:$cleanUsername');

    final fbRes = await BackendGatewayService.instance.firebaseSignUp(
      email: cleanEmail,
      password: password,
      displayName: displayName.trim(),
      username: cleanUsername.isEmpty ? 'cloudex_user' : cleanUsername,
      cloudexId: id,
    );
    if (!fbRes.success) {
      return fbRes.errorMessage ?? 'Sign up failed.';
    }

    final pwHash = _hashPassword(cleanEmail, password);
    try {
      await _secureStorage.write(key: _passwordHashKey, value: pwHash);
    } catch (_) {}

    _account = CloudeXAccount(
      cloudexId: fbRes.cloudexId ?? id,
      username: fbRes.username ??
          (cleanUsername.isEmpty ? 'cloudex_user' : cleanUsername),
      displayName: fbRes.displayName ?? displayName.trim(),
      email: cleanEmail,
      courseCode: (courseCode ?? '').trim().toUpperCase(),
      studyYear: studyYear ?? 0,
      studySemester: studySemester ?? 0,
      uniStartYear: uniStartYear ?? 0,
      uniEndYear: uniEndYear ?? 0,
      studyDurationYears: studyDurationYears ?? 0,
      avatarPath: _account.avatarPath,
      authMethod: 'Email & Password',
      isSignedIn: true,
      createdAt: DateTime.now(),
      lastSyncedAt: DateTime.now(),
    );
    await _persistAccount();
    await _markSetupComplete();
    notifyListeners();
    try {
      await BackendGatewayService.instance.firestoreUpsertUserProfile(_account);
      await BackendGatewayService.instance.registerUserViaWorker(_account);
    } catch (_) {}
    return null;
  }

  /// Signs in an existing account via Firebase (`cloudex-bytex`) + Cloudflare Worker (`https://cloudex.bytex.work`).
  Future<String?> signInWithEmail({
    required String email,
    required String password,
  }) async {
    await ensureInitialized();
    if (!email.contains('@') || !email.contains('.')) {
      return 'Enter a valid email address.';
    }
    if (password.isEmpty) return 'Password is required.';

    final cleanEmail = email.trim().toLowerCase();
    final fbRes = await BackendGatewayService.instance.firebaseSignIn(
      email: cleanEmail,
      password: password,
    );
    if (!fbRes.success) {
      return fbRes.errorMessage ?? 'Invalid email or password.';
    }

    final candidateHash = _hashPassword(cleanEmail, password);
    try {
      await _secureStorage.write(key: _passwordHashKey, value: candidateHash);
    } catch (_) {}

    final emailPrefix = cleanEmail
        .split('@')
        .first
        .replaceAll(RegExp(r'[^a-z0-9_.]'), '');
    final niceName = emailPrefix
        .split(RegExp(r'[._]'))
        .where((s) => s.isNotEmpty)
        .map((s) => s[0].toUpperCase() + s.substring(1))
        .join(' ');

    final existingUnified = await _lookupUnifiedAccount(email: cleanEmail);
    final resolvedId = existingUnified?.cloudexId ??
        fbRes.cloudexId ??
        _generateCloudeXId(cleanEmail);
    _account = await _mergeRestoredProfile(
      resolvedId: resolvedId,
      cleanEmail: cleanEmail,
      fallbackUsername: existingUnified?.username ??
          fbRes.username ??
          (emailPrefix.isNotEmpty ? emailPrefix : 'cloudex_user'),
      fallbackDisplayName: existingUnified?.displayName ??
          fbRes.displayName ??
          (niceName.isNotEmpty ? niceName : cleanEmail),
      authMethod: 'Email & Password',
      googleEmail: existingUnified?.googleEmailValue,
    );
    await _persistAccount();
    await _markSetupComplete();
    notifyListeners();
    try {
      await BackendGatewayService.instance.firestoreUpsertUserProfile(_account);
      await BackendGatewayService.instance.registerUserViaWorker(_account);
    } catch (_) {}
    return null;
  }

  /// Restores any previously saved profile (local or Firestore) for [resolvedId] / [cleanEmail]
  /// BEFORE writing back to Firestore so re-login never wipes username, displayName, avatar,
  /// bound email/phone, or Hugging Face config.
  Future<CloudeXAccount> _mergeRestoredProfile({
    required String resolvedId,
    required String cleanEmail,
    required String fallbackUsername,
    required String fallbackDisplayName,
    required String authMethod,
    String? googleEmail,
    String? phone,
  }) async {
    final sameLocal = _account.cloudexId == resolvedId ||
        _account.emailValue.toLowerCase() == cleanEmail ||
        (_account.googleEmail ?? '').toLowerCase() == cleanEmail;

    Map<String, dynamic>? cloud;
    try {
      cloud = await BackendGatewayService.instance
          .firestoreFetchUserProfile(resolvedId);
    } catch (_) {}

    String pick(String? a, String? b, String fallback) {
      if (a != null && a.trim().isNotEmpty) return a.trim();
      if (b != null && b.trim().isNotEmpty) return b.trim();
      return fallback;
    }

    String cVaultAvatar = '';
    // Restore HF config (API key + all 3 datasets + AI Core vault + avatar) from Firestore, Worker PC Vault,
    // and automatic HF API Key 3-Dataset Structural Discovery if dataset IDs were lost!
    try {
      final prefs = await SharedPreferences.getInstance();
      String cRepo = (cloud?['hfRepoId'] as String? ?? '').trim();
      String cPc = (cloud?['hfPcRepoId'] as String? ?? '').trim();
      String cVault = (cloud?['hfVaultRepoId'] as String? ?? '').trim();
      String cSharing = (cloud?['hfSharingRepoId'] as String? ?? '').trim();
      String cTok = (cloud?['hfToken'] as String? ?? '').trim();

      if (cTok.isEmpty || cRepo.isEmpty || cVault.isEmpty || cPc.isEmpty ||
          (cloud?['avatarPath'] as String? ?? '').trim().isEmpty) {
        final lookupEmail = pick(
          cloud?['email'] as String?,
          cleanEmail,
          '',
        );
        final lookupGoogleEmail = pick(
          cloud?['googleEmail'] as String?,
          googleEmail,
          '',
        );
        final lookupPhone = pick(
          cloud?['phone'] as String?,
          phone,
          '',
        );
        final workerVault = await BackendGatewayService.instance
            .fetchPcVaultKey(
          cloudexId: resolvedId,
          email: lookupEmail,
          googleEmail: lookupGoogleEmail,
          phone: lookupPhone,
        );
        if (workerVault != null) {
          if (cTok.isEmpty) cTok = workerVault['hfToken'] ?? '';
          if (cRepo.isEmpty) cRepo = workerVault['phoneRepoId'] ?? '';
          if (cPc.isEmpty) cPc = workerVault['pcRepoId'] ?? '';
          if (cVault.isEmpty) cVault = workerVault['vaultRepoId'] ?? '';
          cVaultAvatar = (workerVault['avatarPath'] ?? '').trim();
          final aiVaultJson = (workerVault['aiVaultJson'] ?? '').trim();
          if (aiVaultJson.isNotEmpty) {
            await CloudexAiHub.instance.restoreFromBoundAccountJson(aiVaultJson);
          }
        }
      }

      if (cTok.isEmpty) {
        try {
          cTok = (await _secureStorage.read(key: 'hf_token') ?? '').trim();
        } catch (_) {}
        if (cTok.isEmpty) {
          cTok = (prefs.getString('hf_token') ?? '').trim();
        }
      }

      // If we have an HF API key (from cloud or local) but ANY of the 3 datasets
      // is missing, auto-detect all 3 datasets directly from the HF API key!
      if (cTok.isNotEmpty &&
          (cRepo.isEmpty ||
              cRepo == 'Im222/CloudeX' ||
              cPc.isEmpty ||
              cVault.isEmpty)) {
        try {
          final discovered = await HfService.ensureThreeRandomDatasets(
            token: cTok,
            createMissing: false,
          );
          final dPhone = (discovered['phoneRepoId'] ?? '').trim();
          final dPc = (discovered['pcRepoId'] ?? '').trim();
          final dVault = (discovered['vaultRepoId'] ?? '').trim();
          if ((cRepo.isEmpty || cRepo == 'Im222/CloudeX') && dPhone.isNotEmpty) {
            cRepo = dPhone;
          }
          if (cPc.isEmpty && dPc.isNotEmpty) cPc = dPc;
          if (cVault.isEmpty && dVault.isNotEmpty) cVault = dVault;
        } catch (_) {}
      }

      final curRepo = (prefs.getString('hf_repo_id') ?? '').trim();
      if (cRepo.isNotEmpty && (curRepo.isEmpty || curRepo == 'Im222/CloudeX')) {
        await prefs.setString('hf_repo_id', cRepo);
      }
      if (cPc.isNotEmpty && (prefs.getString('pc_repo_id') ?? '').trim().isEmpty) {
        await prefs.setString('pc_repo_id', cPc);
      }
      if (cVault.isNotEmpty &&
          (prefs.getString('vault_repo_id') ?? '').trim().isEmpty) {
        await prefs.setString('vault_repo_id', cVault);
        await prefs.setString('hf_vault_repo_id', cVault);
      }
      if (cSharing.isNotEmpty &&
          (prefs.getString('hf_sharing_repo_id') ?? '').trim().isEmpty) {
        await prefs.setString('hf_sharing_repo_id', cSharing);
      }
      if (cTok.isNotEmpty) {
        String existingTok = '';
        try {
          existingTok = (await _secureStorage.read(key: 'hf_token') ?? '').trim();
        } catch (_) {}
        if (existingTok.isEmpty) {
          try {
            await _secureStorage.write(key: 'hf_token', value: cTok);
          } catch (_) {}
          await prefs.setString('hf_token', cTok);
        }
      }
    } catch (_) {}

    return CloudeXAccount(
      cloudexId: resolvedId,
      username: pick(
        cloud?['username'] as String?,
        sameLocal ? _account.username : null,
        fallbackUsername,
      ),
      displayName: pick(
        cloud?['displayName'] as String?,
        sameLocal ? _account.displayName : null,
        fallbackDisplayName,
      ),
      email: pick(
        cloud?['email'] as String?,
        sameLocal ? _account.emailValue : null,
        cleanEmail,
      ),
      phone: pick(
        cloud?['phone'] as String?,
        sameLocal ? _account.phoneValue : null,
        '',
      ),
      googleEmail: pick(
        cloud?['googleEmail'] as String?,
        googleEmail ?? (sameLocal ? _account.googleEmail : null),
        googleEmail ?? '',
      ),
      avatarPath: pick(
        cloud?['avatarPath'] as String?,
        cVaultAvatar.isNotEmpty
            ? cVaultAvatar
            : (sameLocal ? _account.avatarPath : null),
        '',
      ),
      courseCode: pick(
        cloud?['courseCode'] as String?,
        sameLocal ? _account.courseCode : null,
        '',
      ),
      studyYear: (cloud?['studyYear'] as int?) ?? (sameLocal ? _account.studyYear : null),
      studySemester: (cloud?['studySemester'] as int?) ?? (sameLocal ? _account.studySemester : null),
      uniStartYear: (cloud?['uniStartYear'] as int?) ?? (sameLocal ? _account.uniStartYear : null),
      uniEndYear: (cloud?['uniEndYear'] as int?) ?? (sameLocal ? _account.uniEndYear : null),
      authMethod: authMethod,
      isSignedIn: true,
      createdAt: sameLocal ? _account.createdAt : DateTime.now(),
      lastSyncedAt: DateTime.now(),
    );
  }

  /// Opens the native Android Google Account Picker dialog and signs in with the chosen Google account.
  Future<String?> signInWithNativeGooglePicker() async {
    await ensureInitialized();
    final res = await BackendGatewayService.instance.signInWithNativeGooglePicker();
    if (!res.success) {
      return res.errorMessage ?? 'Google Sign-In was cancelled.';
    }

    final cleanEmail = (res.email ?? 'google@bytex.work').trim().toLowerCase();
    final resolvedId = res.cloudexId ?? _generateCloudeXId(cleanEmail);
    _account = await _mergeRestoredProfile(
      resolvedId: resolvedId,
      cleanEmail: cleanEmail,
      fallbackUsername: res.username ?? cleanEmail.split('@').first,
      fallbackDisplayName: res.displayName ?? cleanEmail,
      authMethod: 'Google Sign-In',
      googleEmail: cleanEmail,
    );
    await _persistAccount();
    await _markSetupComplete();
    notifyListeners();
    try {
      await BackendGatewayService.instance.firestoreUpsertUserProfile(_account);
      await BackendGatewayService.instance.registerUserViaWorker(_account);
    } catch (_) {}
    return null;
  }

  Future<void> signInWithGoogle({
    required String email,
    required String displayName,
  }) async {
    await ensureInitialized();
    final cleanEmail = email.trim().toLowerCase();
    final uname = cleanEmail
        .split('@')
        .first
        .replaceAll(RegExp(r'[^a-z0-9_.]'), '');
    final resolvedId = _account.isSignedIn
        ? _account.cloudexId
        : _generateCloudeXId(cleanEmail);
    _account = await _mergeRestoredProfile(
      resolvedId: resolvedId,
      cleanEmail: cleanEmail,
      fallbackUsername: uname.isEmpty ? 'google_user' : uname,
      fallbackDisplayName:
          displayName.trim().isNotEmpty ? displayName.trim() : cleanEmail,
      authMethod: 'Google Sign-In',
      googleEmail: cleanEmail,
    );
    await _persistAccount();
    await _markSetupComplete();
    notifyListeners();
    try {
      await BackendGatewayService.instance.firestoreUpsertUserProfile(_account);
      await BackendGatewayService.instance.registerUserViaWorker(_account);
    } catch (_) {}
  }

  static final Map<String, String> _pendingEmailCodes = <String, String>{};

  /// Sends (or generates) a 6-digit verification code for linking or unlinking Email.
  Future<String> sendEmailVerificationCode(String email) async {
    await ensureInitialized();
    final cleanEmail = email.trim().toLowerCase();
    final code = (100000 + Random().nextInt(900000)).toString();
    _pendingEmailCodes[cleanEmail] = code;
    return code;
  }

  /// Links or updates the account's Email address without overwriting Phone or Google Account.
  Future<String?> linkEmail(String email) async {
    await ensureInitialized();
    final cleanEmail = email.trim().toLowerCase();
    if (!cleanEmail.contains('@') || !cleanEmail.contains('.')) {
      return 'Enter a valid email address.';
    }
    _account = _account.copyWith(
      email: cleanEmail,
      lastSyncedAt: DateTime.now(),
    );
    await _persistAccount();
    notifyListeners();
    try {
      await BackendGatewayService.instance.firestoreUpsertUserProfile(_account);
      await BackendGatewayService.instance.registerUserViaWorker(_account);
    } catch (_) {}
    return null;
  }

  /// Verifies the 6-digit code and unlinks Email from this account.
  /// Requires at least one other sign-in method (Phone or Google) to remain linked.
  Future<String?> verifyEmailCodeAndUnlink({required String code}) async {
    await ensureInitialized();
    if (!_account.hasEmail) return 'No email is linked.';
    if (_account.linkedMethodsCount <= 1) {
      return 'Link Phone or Google Account first before unlinking Email.';
    }
    final cleanEmail = _account.emailValue.toLowerCase();
    final expected = _pendingEmailCodes[cleanEmail];
    if (expected == null || code.trim() != expected) {
      return 'Invalid 6-digit verification code.';
    }
    _pendingEmailCodes.remove(cleanEmail);
    final nextMethod = _account.hasGoogle
        ? 'Google Sign-In'
        : (_account.hasPhone ? 'Phone Number' : _account.authMethod);
    _account = _account.copyWith(
      clearEmail: true,
      authMethod: nextMethod,
      lastSyncedAt: DateTime.now(),
    );
    await _persistAccount();
    notifyListeners();
    try {
      await BackendGatewayService.instance.firestoreUpsertUserProfile(_account);
      await BackendGatewayService.instance.registerUserViaWorker(_account);
    } catch (_) {}
    return null;
  }

  /// Links a Google Account into the existing single CloudeX account without
  /// overwriting Email, Phone, CloudeX ID, or Username.
  Future<String?> linkGoogleAccount({
    required String email,
    String? displayName,
  }) async {
    await ensureInitialized();
    final cleanEmail = email.trim().toLowerCase();
    if (!cleanEmail.contains('@')) return 'Invalid Google email.';
    _account = _account.copyWith(
      googleEmail: cleanEmail,
      displayName: _account.displayName.trim().isEmpty &&
              (displayName ?? '').trim().isNotEmpty
          ? displayName!.trim()
          : _account.displayName,
      lastSyncedAt: DateTime.now(),
    );
    await _persistAccount();
    notifyListeners();
    try {
      await BackendGatewayService.instance.firestoreUpsertUserProfile(_account);
      await BackendGatewayService.instance.registerUserViaWorker(_account);
    } catch (_) {}
    return null;
  }

  /// Opens the native Android Google Account Picker and links Google to this single account.
  Future<String?> linkNativeGooglePicker() async {
    await ensureInitialized();
    final res = await BackendGatewayService.instance.signInWithNativeGooglePicker();
    if (!res.success) {
      return res.errorMessage ?? 'Google Sign-In was cancelled.';
    }
    final cleanEmail = (res.email ?? '').trim().toLowerCase();
    if (!cleanEmail.contains('@')) return 'Could not read Google email.';
    return linkGoogleAccount(email: cleanEmail, displayName: res.displayName);
  }

  /// Sends a 6-digit OTP verification challenge to the given phone number.
  Future<Map<String, dynamic>> sendPhoneOtp(String phoneNumber) async {
    await ensureInitialized();
    return await BackendGatewayService.instance.sendPhoneOtp(phoneNumber);
  }

  /// Verifies the 6-digit OTP code and links Phone to the existing single account
  /// without overwriting Email, Google Account, CloudeX ID, or Username.
  Future<String?> verifyPhoneOtpAndLink({
    required String phoneNumber,
    required String otpCode,
  }) async {
    await ensureInitialized();
    final res = await BackendGatewayService.instance.verifyPhoneOtp(
      phoneNumber: phoneNumber,
      otpCode: otpCode,
      displayName: _account.displayName,
      username: _account.username,
    );
    if (!res.success) {
      return res.errorMessage ?? 'Invalid verification code.';
    }
    _account = _account.copyWith(
      phone: phoneNumber.trim(),
      lastSyncedAt: DateTime.now(),
    );
    await _persistAccount();
    notifyListeners();
    try {
      await BackendGatewayService.instance.firestoreUpsertUserProfile(_account);
      await BackendGatewayService.instance.registerUserViaWorker(_account);
    } catch (_) {}
    return null;
  }

  /// Verifies the 6-digit SMS OTP and unlinks Phone from this account.
  /// Requires at least one other sign-in method (Email or Google) to remain linked.
  Future<String?> verifyPhoneOtpAndUnlink({required String otpCode}) async {
    await ensureInitialized();
    if (!_account.hasPhone) return 'No phone number is linked.';
    if (_account.linkedMethodsCount <= 1) {
      return 'Link Email or Google Account first before unlinking Phone.';
    }
    final res = await BackendGatewayService.instance.verifyPhoneOtp(
      phoneNumber: _account.phoneValue,
      otpCode: otpCode,
      displayName: _account.displayName,
      username: _account.username,
    );
    if (!res.success) {
      return res.errorMessage ?? 'Invalid verification code.';
    }
    final nextMethod = _account.hasEmail
        ? 'Email & Password'
        : (_account.hasGoogle ? 'Google Sign-In' : _account.authMethod);
    _account = _account.copyWith(
      clearPhone: true,
      authMethod: nextMethod,
      lastSyncedAt: DateTime.now(),
    );
    await _persistAccount();
    notifyListeners();
    try {
      await BackendGatewayService.instance.firestoreUpsertUserProfile(_account);
      await BackendGatewayService.instance.registerUserViaWorker(_account);
    } catch (_) {}
    return null;
  }

  /// Signs in using a linked Phone Number + Password by resolving the unified
  /// account's linked Email and authenticating with Firebase Auth.
  Future<String?> signInWithPhoneAndPassword({
    required String phoneNumber,
    required String password,
  }) async {
    await ensureInitialized();
    final normPhone = _normalizePhone(phoneNumber);
    if (normPhone.length < 8) {
      return 'Enter a valid phone number with country code (e.g. +60123456789).';
    }
    if (password.isEmpty) {
      return 'Password is required.';
    }

    CloudeXAccount? linked = await _lookupUnifiedAccount(phone: normPhone);
    if (linked == null &&
        _normalizePhone(_account.phoneValue) == normPhone &&
        _account.hasEmail) {
      linked = _account;
    }

    if (linked == null || !linked.hasEmail) {
      return 'No password login linked to this phone number. Use SMS Code instead.';
    }

    final fbRes = await BackendGatewayService.instance.firebaseSignIn(
      email: linked.emailValue,
      password: password,
    );
    if (!fbRes.success) {
      return fbRes.errorMessage ?? 'Invalid phone number or password.';
    }

    final restored = await _mergeRestoredProfile(
      resolvedId: linked.cloudexId,
      cleanEmail: linked.emailValue,
      fallbackUsername: linked.username,
      fallbackDisplayName: linked.displayName,
      authMethod: 'Phone & Password',
      googleEmail: linked.googleEmailValue,
      phone: normPhone,
    );
    _account = restored.copyWith(
      phone: normPhone,
      authMethod: 'Phone & Password',
      isSignedIn: true,
      lastSyncedAt: DateTime.now(),
    );
    await _persistAccount();
    await _markSetupComplete();
    notifyListeners();
    try {
      await BackendGatewayService.instance.firestoreUpsertUserProfile(_account);
      await BackendGatewayService.instance.registerUserViaWorker(_account);
    } catch (_) {}
    return null;
  }

  /// Verifies the 6-digit OTP code and signs in the user.
  Future<String?> verifyPhoneOtpAndSignIn({
    required String phoneNumber,
    required String otpCode,
    String? displayName,
    String? username,
    String? courseCode,
    int? studyYear,
    int? studySemester,
    int? uniStartYear,
    int? uniEndYear,
    int? studyDurationYears,
  }) async {
    await ensureInitialized();
    final res = await BackendGatewayService.instance.verifyPhoneOtp(
      phoneNumber: phoneNumber,
      otpCode: otpCode,
      displayName: displayName,
      username: username,
    );
    if (!res.success) {
      return res.errorMessage ?? 'Invalid verification code.';
    }

    final normPhone = _normalizePhone(phoneNumber);
    final existingUnified = await _lookupUnifiedAccount(phone: normPhone);
    final resolvedId = existingUnified?.cloudexId ??
        res.cloudexId ??
        _generateCloudeXId('PHONE:$normPhone');

    final restored = await _mergeRestoredProfile(
      resolvedId: resolvedId,
      cleanEmail: existingUnified?.emailValue ??
          (_account.isSignedIn ? _account.emailValue : ''),
      fallbackUsername: existingUnified?.username ?? res.username ?? 'phone_user',
      fallbackDisplayName:
          existingUnified?.displayName ?? res.displayName ?? phoneNumber.trim(),
      authMethod: 'Phone Number',
      phone: normPhone,
    );
    _account = restored.copyWith(
      phone: normPhone,
      courseCode: (courseCode ?? '').trim().isNotEmpty
          ? courseCode!.trim().toUpperCase()
          : restored.courseCodeValue,
      studyYear: (studyYear ?? 0) > 0 ? studyYear : restored.studyYearValue,
      studySemester:
          (studySemester ?? 0) > 0 ? studySemester : restored.studySemesterValue,
      uniStartYear:
          (uniStartYear ?? 0) > 0 ? uniStartYear : restored.uniStartYearValue,
      uniEndYear: (uniEndYear ?? 0) > 0 ? uniEndYear : restored.uniEndYearValue,
      studyDurationYears: (studyDurationYears ?? 0) > 0
          ? studyDurationYears
          : restored.studyDurationYearsValue,
      lastSyncedAt: DateTime.now(),
    );
    await _persistAccount();
    await _markSetupComplete();
    notifyListeners();
    try {
      await BackendGatewayService.instance.firestoreUpsertUserProfile(_account);
      await BackendGatewayService.instance.registerUserViaWorker(_account);
    } catch (_) {}
    return null;
  }

  /// Permanently deletes the CloudeX account on this device and optionally
  /// deletes the 3 Hugging Face datasets (`deleteCloudDatasets == true`).
  Future<Map<String, dynamic>> deleteAccountPermanently({
    required String hfToken,
    required List<String> datasetRepoIds,
    bool deleteCloudDatasets = false,
  }) async {
    await ensureInitialized();
    final deletingAccount = _account;
    int deletedDatasets = 0;
    if (deleteCloudDatasets && hfToken.trim().isNotEmpty) {
      final uniqueRepos = datasetRepoIds
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toSet();
      for (final repo in uniqueRepos) {
        final ok = await HfService.deleteDataset(
          token: hfToken,
          repoId: repo,
        );
        if (ok) deletedDatasets++;
      }
    }

    // Purge cloud account data across Cloudflare Worker directory, PC Vault, Messenger SQLite,
    // sharded eLearning profiles, Cloud Firestore, and Firebase Authentication!
    await BackendGatewayService.instance.purgeRemoteAccountData(
      cloudexId: deletingAccount.cloudexId,
      email: deletingAccount.emailValue,
      phone: deletingAccount.phoneValue,
    );
    MessengerService.instance.disconnect(clearData: true);

    await BackendGatewayService.instance.clearTokens();
    for (final key in const [
      _passwordHashKey,
      'hf_token',
      'vault_pin',
      'vault_pin_pbkdf2_hash_v2',
    ]) {
      try {
        await _secureStorage.delete(key: key);
      } catch (_) {}
    }

    final prefs = await SharedPreferences.getInstance();
    for (final key in const [
      _accountJsonKey,
      _unifiedDirectoryKey,
      _guestModeKey,
      'hf_token',
      'cloudex_bg_id_token_v1',
      'profile_display_name',
      'profile_avatar_path',
      'hf_repo_id',
      'pc_repo_id',
      'vault_repo_id',
      'hf_vault_repo_id',
      'hf_sharing_repo_id',
      'has_vault_pin_configured_v2',
      'vault_failed_attempts',
      'vault_lockout_until',
      'cdx_pending_cloud_ops_v1',
      'cdx_completed_cloud_ops_v1',
      'cdx_messenger_outbox_v1',
      'cdx_cloud_files_cache_v1',
      'cdx_recent_uploads_v1',
      'cdx_offline_pending_files_v1',
      'saved_gallery_folders_v1',
      'saved_media_albums_v1',
      'saved_trash_files_v1',
      'media_meta_cache',
      'studio_watch_progress_v1',
      'studio_last_watched_v1',
      'studio_favorite_ids_v1',
      'recent_opened_file_ids_v1',
    ]) {
      await prefs.remove(key);
    }

    _pendingEmailCodes.clear();
    _isGuest = true;
    _account = CloudeXAccount(
      cloudexId: _generateCloudeXId('guest_${DateTime.now().millisecondsSinceEpoch}'),
      username: 'guest',
      displayName: 'Guest',
      email: '',
      phone: '',
      googleEmail: '',
      authMethod: 'Guest',
      isSignedIn: false,
      createdAt: DateTime.now(),
    );
    notifyListeners();
    return {
      'deletedDatasets': deletedDatasets,
      'datasetsKept': !deleteCloudDatasets,
    };
  }

  /// Changes the password for the linked Email account via Firebase Auth
  /// and updates the local password hash.
  Future<String?> changePassword({
    required String currentPassword,
    required String newPassword,
    required String confirmPassword,
  }) async {
    await ensureInitialized();
    if (!_account.hasEmail) {
      return 'Link an Email address first to change your password.';
    }
    if (currentPassword.isEmpty) {
      return 'Enter your current password.';
    }
    if (newPassword.length < 6) {
      return 'New password must be at least 6 characters.';
    }
    if (newPassword != confirmPassword) {
      return 'New password and confirmation do not match.';
    }
    if (newPassword == currentPassword) {
      return 'New password must be different from your current password.';
    }

    final cleanEmail = _account.emailValue.toLowerCase();
    final err = await BackendGatewayService.instance.firebaseChangePassword(
      email: cleanEmail,
      currentPassword: currentPassword,
      newPassword: newPassword,
    );
    if (err != null) return err;

    final newHash = _hashPassword(cleanEmail, newPassword);
    try {
      await _secureStorage.write(key: _passwordHashKey, value: newHash);
    } catch (_) {}
    _account = _account.copyWith(lastSyncedAt: DateTime.now());
    await _persistAccount();
    notifyListeners();
    return null;
  }

  Future<String> requestAccountRecovery(String emailOrCloudeXId) async {
    await ensureInitialized();
    final input = emailOrCloudeXId.trim();
    if (input.isEmpty) {
      return 'Please enter your email address or CloudeX ID.';
    }
    final recoveryCode = (100000 + Random().nextInt(900000)).toString();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('cloudex_last_recovery_code', recoveryCode);
    final targetEmail = input.contains('@') ? input : _account.email;
    final sentFirebaseEmail = await BackendGatewayService.instance
        .firebaseSendPasswordReset(targetEmail);
    if (sentFirebaseEmail) {
      return 'Password reset email sent via Firebase to $targetEmail.';
    }
    return 'Recovery snapshot prepared for ${_account.cloudexId}. Verification code: $recoveryCode';
  }

  Future<void> signOut() async {
    await ensureInitialized();
    MessengerService.instance.disconnect(clearData: true);
    await BackendGatewayService.instance.clearTokens();
    for (final key in const [
      _passwordHashKey,
      'hf_token',
    ]) {
      try {
        await _secureStorage.delete(key: key);
      } catch (_) {}
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final k in const [
        'hf_token',
        'hf_repo_id',
        'pc_repo_id',
        'vault_repo_id',
        'hf_vault_repo_id',
        'hf_sharing_repo_id',
        'cloudex_bg_id_token_v1',
        'cdx_messenger_outbox_v1',
      ]) {
        await prefs.remove(k);
      }
    } catch (_) {}
    _account = _account.copyWith(isSignedIn: false);
    await _persistAccount();
    notifyListeners();
  }

  /// Backs up non-secret account metadata & preferences to Hugging Face so
  /// reinstalling the app and signing in restores user settings & references.
  Future<bool> backupAccountMetadataToCloud({
    required String repoId,
    required String hfToken,
    String? vaultRepoId,
    String? sharingRepoId,
  }) async {
    await ensureInitialized();
    if (repoId.trim().isEmpty || hfToken.trim().isEmpty) return false;
    try {
      final prefs = await SharedPreferences.getInstance();
      final payload = <String, dynamic>{
        'account': _account.toJson(),
        'repositories': {
          'generalRepoId': repoId,
          'vaultRepoId': vaultRepoId ?? prefs.getString('hf_vault_repo_id') ?? '',
          'sharingRepoId':
              sharingRepoId ?? prefs.getString('hf_sharing_repo_id') ?? '',
        },
        'preferences': {
          'themeMode': prefs.getString('appearance_theme_mode_v1'),
          'paletteId': prefs.getString('appearance_palette_v1'),
          'reduceMotion': prefs.getBool('appearance_reduce_motion_v1'),
          'wifiOnlyUploads': prefs.getBool('pref_wifi_only_uploads') ?? false,
          'backgroundRetry': prefs.getBool('pref_bg_upload_retry') ?? true,
          'autoThumbnails': prefs.getBool('pref_auto_thumbnails') ?? true,
        },
        'backedUpAt': DateTime.now().toIso8601String(),
      };
      final ok = await HfService.uploadTextContent(
        repoId: repoId,
        token: hfToken,
        targetPath: '.cloudex/accounts/${_account.cloudexId}.json',
        content: const JsonEncoder.withIndent('  ').convert(payload),
        commitMessage: 'Sync CloudeX account metadata (${_account.cloudexId})',
      );
      if (ok) {
        _account = _account.copyWith(lastSyncedAt: DateTime.now());
        await _persistAccount(prefs);
        notifyListeners();
      }
      return ok;
    } catch (_) {
      return false;
    }
  }

  /// Restores account metadata & preferences from Hugging Face dataset.
  Future<bool> restoreAccountMetadataFromCloud({
    required String repoId,
    required String hfToken,
    String? cloudexId,
  }) async {
    await ensureInitialized();
    if (repoId.trim().isEmpty || hfToken.trim().isEmpty) return false;
    try {
      final targetId = cloudexId ?? _account.cloudexId;
      final raw = await HfService.readTextFile(
        repoId: repoId,
        token: hfToken,
        path: '.cloudex/accounts/$targetId.json',
      );
      if (raw == null || raw.isEmpty) return false;
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final accountMap = decoded['account'] as Map<String, dynamic>?;
      if (accountMap != null) {
        _account = CloudeXAccount.fromJson(accountMap).copyWith(
          isSignedIn: true,
          lastSyncedAt: DateTime.now(),
        );
      }
      final prefs = await SharedPreferences.getInstance();
      final repos = decoded['repositories'] as Map<String, dynamic>?;
      if (repos != null) {
        final vRepo = repos['vaultRepoId']?.toString() ?? '';
        final sRepo = repos['sharingRepoId']?.toString() ?? '';
        if (vRepo.isNotEmpty) {
          await prefs.setString('hf_vault_repo_id', vRepo);
        }
        if (sRepo.isNotEmpty) {
          await prefs.setString('hf_sharing_repo_id', sRepo);
        }
      }
      await _persistAccount(prefs);
      notifyListeners();
      return true;
    } catch (_) {
      return false;
    }
  }
}
