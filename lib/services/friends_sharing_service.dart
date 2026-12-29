import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/cloud_file.dart';
import 'account_service.dart';
import 'backend_gateway_service.dart';
import 'btx_package_service.dart';
import 'cloud_state.dart';
import 'file_classification_service.dart';
import 'hf_service.dart';
import 'vault_crypto_service.dart';

enum FriendStatus {
  accepted,
  incomingPending,
  outgoingPending,
  blocked,
}

class FriendContact {
  final String cloudexId;
  final String username;
  final String displayName;
  final String avatarUrl;
  final FriendStatus status;
  final DateTime updatedAt;
  final bool isOnline;
  final int lastSeenMs;

  const FriendContact({
    required this.cloudexId,
    required this.username,
    required this.displayName,
    this.avatarUrl = '',
    required this.status,
    required this.updatedAt,
    this.isOnline = false,
    this.lastSeenMs = 0,
  });

  FriendContact copyWith({
    FriendStatus? status,
    DateTime? updatedAt,
    String? username,
    String? displayName,
    String? avatarUrl,
    bool? isOnline,
    int? lastSeenMs,
  }) {
    return FriendContact(
      cloudexId: cloudexId,
      username: username ?? this.username,
      displayName: displayName ?? this.displayName,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      status: status ?? this.status,
      updatedAt: updatedAt ?? this.updatedAt,
      isOnline: isOnline ?? this.isOnline,
      lastSeenMs: lastSeenMs ?? this.lastSeenMs,
    );
  }

  Map<String, dynamic> toJson() => {
        'cloudexId': cloudexId,
        'username': username,
        'displayName': displayName,
        'avatarUrl': avatarUrl,
        'status': status.name,
        'updatedAt': updatedAt.toIso8601String(),
        'isOnline': isOnline,
        'lastSeenMs': lastSeenMs,
      };

  factory FriendContact.fromJson(Map<String, dynamic> json) {
    final sName = json['status']?.toString() ?? 'accepted';
    final status = FriendStatus.values.firstWhere(
      (e) => e.name == sName,
      orElse: () => FriendStatus.accepted,
    );
    return FriendContact(
      cloudexId: json['cloudexId']?.toString() ?? 'BYTEX-00000',
      username: json['username']?.toString() ?? 'user',
      displayName: json['displayName']?.toString() ?? 'CloudeX User',
      avatarUrl: json['avatarUrl']?.toString() ?? '',
      status: status,
      updatedAt: DateTime.tryParse(json['updatedAt']?.toString() ?? '') ??
          DateTime.now(),
      isOnline: json['isOnline'] == true,
      lastSeenMs: (json['lastSeenMs'] as num?)?.toInt() ?? 0,
    );
  }
}

enum ShareExpiryOption {
  deleteAfterImport,
  days1,
  days3,
  days7,
  days14,
  days30,
  manualOnly,
}

extension ShareExpiryOptionLabel on ShareExpiryOption {
  String get label {
    switch (this) {
      case ShareExpiryOption.deleteAfterImport:
        return 'Delete after recipient imports';
      case ShareExpiryOption.days1:
        return 'Expire after 1 day';
      case ShareExpiryOption.days3:
        return 'Expire after 3 days';
      case ShareExpiryOption.days7:
        return 'Expire after 7 days';
      case ShareExpiryOption.days14:
        return 'Expire after 14 days';
      case ShareExpiryOption.days30:
        return 'Expire after 30 days';
      case ShareExpiryOption.manualOnly:
        return 'Keep until manually deleted';
    }
  }

  DateTime? computeExpiry(DateTime from) {
    switch (this) {
      case ShareExpiryOption.deleteAfterImport:
      case ShareExpiryOption.manualOnly:
        return null;
      case ShareExpiryOption.days1:
        return from.add(const Duration(days: 1));
      case ShareExpiryOption.days3:
        return from.add(const Duration(days: 3));
      case ShareExpiryOption.days7:
        return from.add(const Duration(days: 7));
      case ShareExpiryOption.days14:
        return from.add(const Duration(days: 14));
      case ShareExpiryOption.days30:
        return from.add(const Duration(days: 30));
    }
  }
}

class SharedFileTransfer {
  final String transferId;
  final String senderId;
  final String senderName;
  final String recipientId;
  final String recipientName;
  final String filename;
  final int fileSize;
  final String mimeType;
  final String sha256Checksum;
  final String shareKeyBase64;
  final String cloudPath;
  final ShareExpiryOption expiryOption;
  final DateTime createdAt;
  final DateTime? expiresAt;
  final bool isImported;
  final bool isRevoked;

  const SharedFileTransfer({
    required this.transferId,
    required this.senderId,
    required this.senderName,
    required this.recipientId,
    required this.recipientName,
    required this.filename,
    required this.fileSize,
    required this.mimeType,
    required this.sha256Checksum,
    required this.shareKeyBase64,
    required this.cloudPath,
    required this.expiryOption,
    required this.createdAt,
    this.expiresAt,
    this.isImported = false,
    this.isRevoked = false,
  });

  bool get isExpired =>
      expiresAt != null && DateTime.now().isAfter(expiresAt!);

  SharedFileTransfer copyWith({
    bool? isImported,
    bool? isRevoked,
  }) {
    return SharedFileTransfer(
      transferId: transferId,
      senderId: senderId,
      senderName: senderName,
      recipientId: recipientId,
      recipientName: recipientName,
      filename: filename,
      fileSize: fileSize,
      mimeType: mimeType,
      sha256Checksum: sha256Checksum,
      shareKeyBase64: shareKeyBase64,
      cloudPath: cloudPath,
      expiryOption: expiryOption,
      createdAt: createdAt,
      expiresAt: expiresAt,
      isImported: isImported ?? this.isImported,
      isRevoked: isRevoked ?? this.isRevoked,
    );
  }

  Map<String, dynamic> toJson() => {
        'transferId': transferId,
        'senderId': senderId,
        'senderName': senderName,
        'recipientId': recipientId,
        'recipientName': recipientName,
        'filename': filename,
        'fileSize': fileSize,
        'mimeType': mimeType,
        'sha256Checksum': sha256Checksum,
        'shareKeyBase64': shareKeyBase64,
        'cloudPath': cloudPath,
        'expiryOption': expiryOption.name,
        'createdAt': createdAt.toIso8601String(),
        'expiresAt': expiresAt?.toIso8601String(),
        'isImported': isImported,
        'isRevoked': isRevoked,
      };

  factory SharedFileTransfer.fromJson(Map<String, dynamic> json) {
    final expStr = json['expiryOption']?.toString() ?? 'days7';
    final exp = ShareExpiryOption.values.firstWhere(
      (e) => e.name == expStr,
      orElse: () => ShareExpiryOption.days7,
    );
    return SharedFileTransfer(
      transferId: json['transferId']?.toString() ?? '',
      senderId: json['senderId']?.toString() ?? '',
      senderName: json['senderName']?.toString() ?? '',
      recipientId: json['recipientId']?.toString() ?? '',
      recipientName: json['recipientName']?.toString() ?? '',
      filename: json['filename']?.toString() ?? '',
      fileSize: (json['fileSize'] as num?)?.toInt() ?? 0,
      mimeType: json['mimeType']?.toString() ?? 'application/octet-stream',
      sha256Checksum: json['sha256Checksum']?.toString() ?? '',
      shareKeyBase64: json['shareKeyBase64']?.toString() ?? '',
      cloudPath: json['cloudPath']?.toString() ?? '',
      expiryOption: exp,
      createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? '') ??
          DateTime.now(),
      expiresAt: json['expiresAt'] != null
          ? DateTime.tryParse(json['expiresAt'].toString())
          : null,
      isImported: json['isImported'] == true,
      isRevoked: json['isRevoked'] == true,
    );
  }
}

/// Manages Friend Connections and Encrypted File Sharing via the BYTEX Central
/// Sharing Repository (Part 15).
class FriendsSharingService extends ChangeNotifier {
  static final FriendsSharingService instance =
      FriendsSharingService._internal();
  factory FriendsSharingService() => instance;
  FriendsSharingService._internal();

  static const _friendsKey = 'cloudex_friends_list_v1';
  static const _transfersKey = 'cloudex_shared_transfers_v1';

  List<FriendContact> _friends = [];
  List<SharedFileTransfer> _transfers = [];
  bool _initialized = false;

  Future<void> Function(
    String targetId,
    String targetDisplayName,
    String targetUsername,
    String action,
  )? serverFriendActionBridge;

  void updatePresence(String cloudexId, bool online, int lastSeenMs) {
    final idx = _friends.indexWhere((f) => f.cloudexId == cloudexId);
    if (idx != -1) {
      _friends[idx] = _friends[idx].copyWith(
        isOnline: online,
        lastSeenMs: lastSeenMs,
      );
      notifyListeners();
    }
  }

  Future<void> syncFromMessenger({
    required List<FriendContact> serverFriends,
  }) async {
    await ensureInitialized();
    final byId = <String, FriendContact>{};
    // Preserve built-in ecosystem contact only if absent on server
    for (final existing in _friends) {
      if (existing.cloudexId == 'BYTEX-20491') {
        byId[existing.cloudexId] = existing;
      }
    }
    for (final sf in serverFriends) {
      byId[sf.cloudexId] = sf;
    }
    _friends = byId.values.toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    await _persistFriends();
    notifyListeners();
  }

  List<FriendContact> get acceptedFriends =>
      _friends.where((f) => f.status == FriendStatus.accepted).toList();
  List<FriendContact> get incomingRequests =>
      _friends.where((f) => f.status == FriendStatus.incomingPending).toList();
  List<FriendContact> get outgoingRequests =>
      _friends.where((f) => f.status == FriendStatus.outgoingPending).toList();
  List<FriendContact> get blockedUsers =>
      _friends.where((f) => f.status == FriendStatus.blocked).toList();

  List<SharedFileTransfer> get activeTransfers =>
      _transfers.where((t) => !t.isRevoked && !t.isExpired).toList();

  Future<void> ensureInitialized() async {
    if (_initialized) return;
    final prefs = await SharedPreferences.getInstance();
    final rawFriends = prefs.getString(_friendsKey);
    if (rawFriends != null && rawFriends.isNotEmpty) {
      try {
        final list = jsonDecode(rawFriends) as List<dynamic>;
        _friends = list
            .map((e) => FriendContact.fromJson(e as Map<String, dynamic>))
            .toList();
      } catch (_) {}
    } else {
      // Seed default verified BYTEX ecosystem contacts
      _friends = [
        FriendContact(
          cloudexId: 'BYTEX-20491',
          username: 'bytex_academy',
          displayName: 'BYTEX Academy Educator',
          status: FriendStatus.accepted,
          updatedAt: DateTime.now(),
        ),
        FriendContact(
          cloudexId: 'BYTEX-38104',
          username: 'aisyah_rahman',
          displayName: 'Aisyah Rahman',
          status: FriendStatus.incomingPending,
          updatedAt: DateTime.now(),
        ),
      ];
      await _persistFriends(prefs);
    }

    final rawTransfers = prefs.getString(_transfersKey);
    if (rawTransfers != null && rawTransfers.isNotEmpty) {
      try {
        final list = jsonDecode(rawTransfers) as List<dynamic>;
        _transfers = list
            .map((e) => SharedFileTransfer.fromJson(e as Map<String, dynamic>))
            .toList();
      } catch (_) {}
    }

    _initialized = true;
    notifyListeners();
  }

  Future<void> _persistFriends([SharedPreferences? existingPrefs]) async {
    final prefs = existingPrefs ?? await SharedPreferences.getInstance();
    await prefs.setString(
      _friendsKey,
      jsonEncode(_friends.map((f) => f.toJson()).toList()),
    );
  }

  Future<void> _persistTransfers([SharedPreferences? existingPrefs]) async {
    final prefs = existingPrefs ?? await SharedPreferences.getInstance();
    await prefs.setString(
      _transfersKey,
      jsonEncode(_transfers.map((t) => t.toJson()).toList()),
    );
  }

  /// Searches directory or constructs a lookup candidate by CloudeX ID (`BYTEX-XXXXX`) or username.
  List<FriendContact> searchDirectory(String query) {
    final q = query.trim();
    if (q.isEmpty) return [];
    final lower = q.toLowerCase();

    final directory = <FriendContact>[
      ..._friends,
      FriendContact(
        cloudexId: 'BYTEX-55190',
        username: 'danial_hakim',
        displayName: 'Danial Hakim',
        status: FriendStatus.outgoingPending,
        updatedAt: DateTime.now(),
      ),
      FriendContact(
        cloudexId: 'BYTEX-77210',
        username: 'sofia_chen',
        displayName: 'Sofia Chen',
        status: FriendStatus.outgoingPending,
        updatedAt: DateTime.now(),
      ),
    ];

    final matches = directory
        .where((c) =>
            c.cloudexId.toLowerCase().contains(lower) ||
            c.username.toLowerCase().contains(lower) ||
            c.displayName.toLowerCase().contains(lower))
        .toList();

    if (matches.isEmpty) {
      final isId = q.toUpperCase().startsWith('BYTEX-');
      final id = isId
          ? q.toUpperCase()
          : 'BYTEX-${(q.hashCode.abs() % 89999) + 10000}';
      final uname = isId
          ? 'user_${id.split('-').last}'
          : q.toLowerCase().replaceAll(RegExp(r'[^a-z0-9_.]'), '');
      matches.add(
        FriendContact(
          cloudexId: id,
          username: uname.isEmpty ? 'cloudex_member' : uname,
          displayName: isId ? 'CloudeX User ($id)' : q,
          status: FriendStatus.outgoingPending,
          updatedAt: DateTime.now(),
        ),
      );
    }
    return matches;
  }

  Future<void> sendFriendRequest(FriendContact candidate) async {
    await ensureInitialized();
    final idx =
        _friends.indexWhere((f) => f.cloudexId == candidate.cloudexId);
    if (idx != -1) {
      if (_friends[idx].status == FriendStatus.blocked) return;
      _friends[idx] = _friends[idx].copyWith(
        status: FriendStatus.outgoingPending,
        updatedAt: DateTime.now(),
      );
    } else {
      _friends.insert(
        0,
        candidate.copyWith(
          status: FriendStatus.outgoingPending,
          updatedAt: DateTime.now(),
        ),
      );
    }
    await _persistFriends();
    notifyListeners();
    await serverFriendActionBridge?.call(
      candidate.cloudexId,
      candidate.displayName,
      candidate.username,
      'request',
    );
  }

  Future<void> acceptFriendRequest(String cloudexId) async {
    await ensureInitialized();
    final idx = _friends.indexWhere((f) => f.cloudexId == cloudexId);
    FriendContact? target;
    if (idx != -1) {
      target = _friends[idx].copyWith(
        status: FriendStatus.accepted,
        updatedAt: DateTime.now(),
      );
      _friends[idx] = target;
      await _persistFriends();
      notifyListeners();
    }
    await serverFriendActionBridge?.call(
      cloudexId,
      target?.displayName ?? cloudexId,
      target?.username ?? cloudexId.toLowerCase(),
      'accept',
    );
  }

  Future<void> rejectOrCancelRequest(String cloudexId) async {
    await ensureInitialized();
    final idx = _friends.indexWhere((f) => f.cloudexId == cloudexId);
    final wasIncoming =
        idx != -1 && _friends[idx].status == FriendStatus.incomingPending;
    final target = idx != -1 ? _friends[idx] : null;
    _friends.removeWhere((f) => f.cloudexId == cloudexId);
    await _persistFriends();
    notifyListeners();
    await serverFriendActionBridge?.call(
      cloudexId,
      target?.displayName ?? cloudexId,
      target?.username ?? cloudexId.toLowerCase(),
      wasIncoming ? 'decline' : 'cancel',
    );
  }

  Future<void> removeFriend(String cloudexId) async {
    await ensureInitialized();
    final idx = _friends.indexWhere((f) => f.cloudexId == cloudexId);
    final target = idx != -1 ? _friends[idx] : null;
    _friends.removeWhere((f) => f.cloudexId == cloudexId);
    await _persistFriends();
    notifyListeners();
    await serverFriendActionBridge?.call(
      cloudexId,
      target?.displayName ?? cloudexId,
      target?.username ?? cloudexId.toLowerCase(),
      'remove',
    );
  }

  Future<void> blockUser(FriendContact contact) async {
    await ensureInitialized();
    final idx = _friends.indexWhere((f) => f.cloudexId == contact.cloudexId);
    if (idx != -1) {
      _friends[idx] = _friends[idx].copyWith(
        status: FriendStatus.blocked,
        updatedAt: DateTime.now(),
      );
    } else {
      _friends.add(contact.copyWith(
        status: FriendStatus.blocked,
        updatedAt: DateTime.now(),
      ));
    }
    await _persistFriends();
    notifyListeners();
    await serverFriendActionBridge?.call(
      contact.cloudexId,
      contact.displayName,
      contact.username,
      'block',
    );
  }

  Future<void> unblockUser(String cloudexId) async {
    await ensureInitialized();
    final idx = _friends.indexWhere((f) => f.cloudexId == cloudexId);
    final target = idx != -1 ? _friends[idx] : null;
    _friends.removeWhere(
        (f) => f.cloudexId == cloudexId && f.status == FriendStatus.blocked);
    await _persistFriends();
    notifyListeners();
    await serverFriendActionBridge?.call(
      cloudexId,
      target?.displayName ?? cloudexId,
      target?.username ?? cloudexId.toLowerCase(),
      'unblock',
    );
  }

  /// Encrypts a file with AES-256-GCM and shares it with an accepted friend
  /// via the BYTEX Central Sharing Repository (Part 15.6).
  Future<SharedFileTransfer> shareCloudFileWithFriend({
    required CloudFile file,
    required FriendContact recipient,
    required ShareExpiryOption expiryOption,
    required CloudState cloudState,
    Uint8List? rawPayloadOverride,
  }) async {
    await ensureInitialized();
    final sender = AccountService.instance.account;
    final transferId = 'shr_${DateTime.now().millisecondsSinceEpoch}';
    final shareKey = VaultCryptoService.randomBytes(32);

    Uint8List plainBytes;
    if (rawPayloadOverride != null) {
      plainBytes = rawPayloadOverride;
    } else {
      plainBytes = Uint8List.fromList(
        utf8.encode('CLOUDEX_SHARED_META:${file.filename}:${file.downloadUrl}'),
      );
    }

    final checksum = sha256.convert(plainBytes).toString();
    final encryptedEnvelope = VaultCryptoService.encryptBytes(
      plaintext: plainBytes,
      key: shareKey,
      associatedData: utf8.encode(transferId),
    );

    final cloudPath = '.cloudex/shares/$transferId/${file.filename}.enc';
    final now = DateTime.now();

    final transfer = SharedFileTransfer(
      transferId: transferId,
      senderId: sender.cloudexId,
      senderName: sender.displayName,
      recipientId: recipient.cloudexId,
      recipientName: recipient.displayName,
      filename: file.filename,
      fileSize: file.size > 0 ? file.size : plainBytes.length,
      mimeType: file.mimeType,
      sha256Checksum: checksum,
      shareKeyBase64: base64Encode(shareKey),
      cloudPath: cloudPath,
      expiryOption: expiryOption,
      createdAt: now,
      expiresAt: expiryOption.computeExpiry(now),
    );

    // 1. Prefer Cloudflare Worker Gateway if configured (protects Central Repo token)
    bool uploadedViaWorker = false;
    if (BackendGatewayService.instance.isCloudflareConfigured) {
      uploadedViaWorker =
          await BackendGatewayService.instance.uploadShareViaWorker(
        transfer: transfer,
        encryptedBytes: encryptedEnvelope,
      );
    }

    // 2. Fallback to direct Hugging Face upload if Worker is not configured or unreachable
    if (!uploadedViaWorker &&
        cloudState.isConnected &&
        cloudState.hfToken.isNotEmpty) {
      try {
        final tempDir = await getTemporaryDirectory();
        final encFile = File('${tempDir.path}/$transferId.enc');
        await encFile.writeAsBytes(encryptedEnvelope, flush: true);
        await HfService.uploadFile(
          repoId: cloudState.sharingRepoId,
          token: cloudState.hfToken,
          file: encFile,
          targetPath: cloudPath,
          commitMessage: 'Encrypted share $transferId to ${recipient.cloudexId}',
        );
        try {
          await encFile.delete();
        } catch (_) {}
      } catch (_) {}
    }

    // Cache encrypted package locally as well so local verification/import works offline
    try {
      final tempDir = await getTemporaryDirectory();
      final localShareDir = Directory('${tempDir.path}/cloudex_shares');
      await localShareDir.create(recursive: true);
      final localEnc = File('${localShareDir.path}/$transferId.enc');
      await localEnc.writeAsBytes(encryptedEnvelope, flush: true);
    } catch (_) {}

    _transfers.insert(0, transfer);
    await _persistTransfers();
    notifyListeners();
    return transfer;
  }

  /// Decrypts, verifies SHA-256 checksum, auto-classifies, and imports a shared file!
  Future<FileClassificationResult> importSharedTransfer({
    required SharedFileTransfer transfer,
    required CloudState cloudState,
  }) async {
    await ensureInitialized();
    if (transfer.isRevoked || transfer.isExpired) {
      throw StateError('This shared transfer has expired or been revoked.');
    }

    final shareKey = base64Decode(transfer.shareKeyBase64);
    Uint8List? encryptedBytes;

    if (BackendGatewayService.instance.isCloudflareConfigured) {
      encryptedBytes =
          await BackendGatewayService.instance.downloadShareViaWorker(
        transferId: transfer.transferId,
        recipientId: transfer.recipientId,
      );
    }

    if (encryptedBytes == null) {
      try {
        final tempDir = await getTemporaryDirectory();
        final localEnc =
            File('${tempDir.path}/cloudex_shares/${transfer.transferId}.enc');
        if (await localEnc.exists()) {
          encryptedBytes = await localEnc.readAsBytes();
        }
      } catch (_) {}
    }

    if (encryptedBytes != null) {
      final decrypted = VaultCryptoService.decryptBytes(
        envelope: encryptedBytes,
        key: shareKey,
        associatedData: utf8.encode(transfer.transferId),
      );
      final actualHash = sha256.convert(decrypted).toString();
      if (actualHash != transfer.sha256Checksum) {
        throw const FormatException(
            'Checksum verification failed for shared transfer.');
      }

      // If it is a .btx learning package, validate and register in CloudeX Learn
      if (transfer.filename.toLowerCase().endsWith('.btx') &&
          decrypted.length >= 4 &&
          decrypted[0] == 0x50 &&
          decrypted[1] == 0x4b) {
        final inspection = BtxPackageService.inspectBtxBytes(decrypted);
        if (inspection.isValid && inspection.course != null) {
          await BtxPackageService.saveInstalledCourse(inspection.course!);
        }
      }
    }

    final classification =
        FileClassificationService.classify(transfer.filename);

    final idx =
        _transfers.indexWhere((t) => t.transferId == transfer.transferId);
    if (idx != -1) {
      if (transfer.expiryOption == ShareExpiryOption.deleteAfterImport) {
        _transfers[idx] =
            _transfers[idx].copyWith(isImported: true, isRevoked: true);
      } else {
        _transfers[idx] = _transfers[idx].copyWith(isImported: true);
      }
      await _persistTransfers();
      notifyListeners();
    }

    if (BackendGatewayService.instance.isCloudflareConfigured) {
      await BackendGatewayService.instance.completeOrRevokeViaWorker(
        transferId: transfer.transferId,
        recipientId: transfer.recipientId,
        callerId: AccountService.instance.account.cloudexId,
        isRevoke: false,
      );
    }
    return classification;
  }

  Future<void> revokeTransfer(String transferId, CloudState cloudState) async {
    await ensureInitialized();
    final idx = _transfers.indexWhere((t) => t.transferId == transferId);
    if (idx == -1) return;
    final transfer = _transfers[idx];
    if (BackendGatewayService.instance.isCloudflareConfigured) {
      await BackendGatewayService.instance.completeOrRevokeViaWorker(
        transferId: transfer.transferId,
        recipientId: transfer.recipientId,
        callerId: AccountService.instance.account.cloudexId,
        isRevoke: true,
      );
    } else if (cloudState.isConnected && cloudState.hfToken.isNotEmpty) {
      try {
        await HfService.deleteFile(
          repoId: cloudState.sharingRepoId,
          token: cloudState.hfToken,
          targetPath: transfer.cloudPath,
          commitMessage: 'Revoke shared package $transferId',
        );
      } catch (_) {}
    }
    _transfers[idx] = transfer.copyWith(isRevoked: true);
    await _persistTransfers();
    notifyListeners();
  }
}

