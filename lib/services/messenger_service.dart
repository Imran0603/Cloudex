import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import '../models/cloud_file.dart';
import '../models/messenger_models.dart';
import 'account_service.dart';
import 'backend_gateway_service.dart';
import 'friends_sharing_service.dart';
import 'vault_crypto_service.dart';

class MessengerService extends ChangeNotifier {
  static final MessengerService instance = MessengerService._internal();
  factory MessengerService() => instance;
  MessengerService._internal();

  static const MethodChannel _nativeChannel =
      MethodChannel('com.bytex.cloudex/audio_player');

  static const int maxDirectMediaBytes =
      0; // Unlimited (streamed via LFS chunks)
  static const int _rawBinaryThresholdBytes = 2 * 1024 * 1024;
  static const int _streamChunkSizeBytes = 16 * 1024 * 1024; // 16 MB per slice

  final List<ChatThreadSummary> _threads = [];
  final Map<String, List<ChatMessage>> _messagesByThread = {};
  int _outgoingMessageSequence = 0;
  final List<CallLogEntry> _callLogs = [];
  final List<SmartInviteLink> _invites = [];
  final Set<String> _onlineUserIds = {};
  final Set<String> _starredMessageIds = {};
  final Map<String, String> _peerStatusNotes = {};
  String _selfStatusNote = '';
  int _selfStatusUpdatedAtMs = 0;
  int _scheduledCount = 0;
  String? _cachedFcmToken;
  String? _lastSyncedFcmKey;
  final Map<String, Timer> _typingClearTimers = {};
  final Set<String> _dismissedCallIds = {};
  final Map<String, String> _groupAvatarPaths = {};
  static const String _outboxPrefsKey = 'cdx_messenger_outbox_v1';
  final List<Map<String, dynamic>> _pendingOutbox = [];
  bool _flushingOutbox = false;

  int get pendingOutboxCount => _pendingOutbox.length;

  @visibleForTesting
  List<Map<String, dynamic>> get pendingOutboxSnapshot =>
      List.unmodifiable(_pendingOutbox);

  @visibleForTesting
  Future<void> clearOutboxForTesting() async {
    _pendingOutbox.clear();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_outboxPrefsKey);
    } catch (_) {}
  }

  @visibleForTesting
  Future<void> enqueueOutboxForTesting(Map<String, dynamic> entry) async {
    await _enqueueOutboxEntry(entry);
  }

  Future<void> _loadPendingOutbox() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_outboxPrefsKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          _pendingOutbox
            ..clear()
            ..addAll(
              decoded
                  .whereType<Map>()
                  .map((m) => Map<String, dynamic>.from(m)),
            );
        }
      }
    } catch (_) {}
  }

  Future<void> _persistPendingOutbox() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_outboxPrefsKey, jsonEncode(_pendingOutbox));
    } catch (_) {}
  }

  Future<void> _enqueueOutboxEntry(Map<String, dynamic> entry) async {
    final id = entry['id']?.toString() ?? '';
    if (id.isEmpty) return;
    _pendingOutbox.removeWhere((e) => e['id']?.toString() == id);
    _pendingOutbox.add(entry);
    if (_pendingOutbox.length > 200) {
      _pendingOutbox.removeRange(0, _pendingOutbox.length - 200);
    }
    await _persistPendingOutbox();
  }

  Future<void> _removeOutboxEntry(String id) async {
    final before = _pendingOutbox.length;
    _pendingOutbox.removeWhere((e) => e['id']?.toString() == id);
    if (_pendingOutbox.length != before) {
      await _persistPendingOutbox();
    }
  }

  /// Flushes queued offline outgoing chat messages FIFO with server-side idempotency (`id`).
  Future<int> flushPendingOutbox({http.Client? client}) async {
    if (_flushingOutbox || _pendingOutbox.isEmpty) return 0;
    final account = AccountService.instance.account;
    final senderId = account.cloudexId.isNotEmpty
        ? account.cloudexId
        : (_connectedUserId ?? '');
    if (senderId.isEmpty) return 0;

    _flushingOutbox = true;
    int delivered = 0;
    final c = client ?? http.Client();
    final ownsClient = client == null;
    try {
      await BackendGatewayService.instance.ensureFreshIdToken();
      final snapshot = List<Map<String, dynamic>>.from(_pendingOutbox);
      for (final item in snapshot) {
        final msgId = item['id']?.toString() ?? '';
        final threadId = item['threadId']?.toString() ?? '';
        final payloadJson = item['payloadJson']?.toString() ?? '';
        if (msgId.isEmpty || payloadJson.isEmpty) {
          await _removeOutboxEntry(msgId);
          continue;
        }
        try {
          final res = await c
              .post(
                Uri.parse('$_baseHttpUrl/messenger/messages/send'),
                headers: _headers(senderId),
                body: payloadJson,
              )
              .timeout(const Duration(seconds: 12));
          if (res.statusCode == 200) {
            await _removeOutboxEntry(msgId);
            delivered += 1;
            final data = jsonDecode(res.body) as Map<String, dynamic>;
            final rawSaved = data['message'] as Map<String, dynamic>?;
            if (rawSaved != null && threadId.isNotEmpty) {
              _ingestIncomingMessage(threadId, ChatMessage.fromJson(rawSaved));
            }
          } else if (res.statusCode == 403 || res.statusCode == 404) {
            // Permanent rejection (blocked or deleted group): drop from outbox
            await _removeOutboxEntry(msgId);
            if (threadId.isNotEmpty) _markMessageFailed(threadId, msgId);
          } else {
            break;
          }
        } catch (_) {
          break;
        }
      }
    } finally {
      _flushingOutbox = false;
      if (ownsClient) c.close();
      if (delivered > 0) notifyListeners();
    }
    return delivered;
  }

  String? groupAvatarPathFor(String threadId) {
    final p = _groupAvatarPaths[threadId];
    return (p != null && p.isNotEmpty) ? p : null;
  }

  Future<void> setGroupAvatarPath(String threadId, String path) async {
    if (path.isEmpty) {
      _groupAvatarPaths.remove(threadId);
    } else {
      _groupAvatarPaths[threadId] = path;
    }
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('cdx_group_avatars', jsonEncode(_groupAvatarPaths));
    } catch (_) {}
  }

  Future<void> _loadGroupAvatarPaths() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('cdx_group_avatars');
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          _groupAvatarPaths.clear();
          decoded.forEach((k, v) {
            if (k != null && v != null && v.toString().isNotEmpty) {
              _groupAvatarPaths[k.toString()] = v.toString();
            }
          });
        }
      }
    } catch (_) {}
  }

  final StreamController<Map<String, dynamic>> _callSignalController =
      StreamController<Map<String, dynamic>>.broadcast();

  MessengerPreferences _preferences = const MessengerPreferences();
  DateTime? _lastSyncedAt;
  bool _isSyncing = false;
  String? _syncError;

  IncomingCallSignal? _incomingCall;
  String? _connectedUserId;
  String? _activeOpenThreadId;
  bool _isInitializing = false;
  bool _wsConnected = false;
  int _reconnectAttempts = 0;
  final Set<String> _notifiedMessageIds = {};
  bool _initialBootstrapSeeded = false;

  WebSocketChannel? _wsChannel;
  StreamSubscription? _wsSub;
  Timer? _pingTimer;
  Timer? _reconnectTimer;
  Timer? _pollTimer;
  Timer? _expirySweepTimer;

  List<ChatThreadSummary> get threads => List.unmodifiable(_threads);
  List<CallLogEntry> get callLogs => List.unmodifiable(_callLogs);
  List<SmartInviteLink> get invites => List.unmodifiable(_invites);
  MessengerPreferences get preferences => _preferences;
  DateTime? get lastSyncedAt => _lastSyncedAt;
  bool get isSyncing => _isSyncing;
  String? get syncError => _syncError;
  Set<String> get onlineUserIds => Set.unmodifiable(_onlineUserIds);
  Set<String> get starredMessageIds => Set.unmodifiable(_starredMessageIds);
  String get selfStatusNote => _selfStatusNote;
  int get selfStatusUpdatedAtMs => _selfStatusUpdatedAtMs;
  int get scheduledCount => _scheduledCount;

  bool isMessageStarred(String messageId) =>
      _starredMessageIds.contains(messageId);

  String statusNoteForUser(String cloudexId) {
    if (cloudexId.isEmpty) return '';
    if (cloudexId == AccountService.instance.account.cloudexId) {
      return _selfStatusNote;
    }
    return _peerStatusNotes[cloudexId] ?? '';
  }

  @visibleForTesting
  static String buildFcmDedupeKey(String userId, String fcmToken) =>
      '${userId.trim()}::${fcmToken.trim()}';

  static String savedThreadIdFor(String userId) => 'saved__${userId.trim()}';

  ChatPeer savedMessagesPeerForCurrentUser() {
    final myId = AccountService.instance.account.cloudexId.trim();
    final sid = savedThreadIdFor(myId.isEmpty ? 'local' : myId);
    return ChatPeer(
      cloudexId: sid,
      username: 'saved',
      displayName: 'Saved Messages',
      online: true,
      lastSeenMs: DateTime.now().millisecondsSinceEpoch,
      statusNote: 'Personal cloud notes & saved items',
    );
  }
  IncomingCallSignal? get incomingCall => _incomingCall;
  Stream<Map<String, dynamic>> get onCallSignal => _callSignalController.stream;
  bool get isSocketConnected => _wsConnected;

  int get totalUnreadCount => _threads.where((t) => !t.isArchived).fold<int>(
        0,
        (sum, t) =>
            sum +
            (t.unreadCount > 0 ? t.unreadCount : (t.markedUnread ? 1 : 0)),
      );

  List<ChatMessage> messagesForThread(String threadId) =>
      List.unmodifiable(_messagesByThread[threadId] ?? const []);

  ChatThreadSummary? threadById(String threadId) {
    for (final t in _threads) {
      if (t.threadId == threadId) return t;
    }
    return null;
  }

  static String threadIdFor(String a, String b) {
    final sa = a.trim();
    final sb = b.trim();
    if (sa.startsWith('saved__')) return sa;
    if (sb.startsWith('saved__')) return sb;
    if (sa.isNotEmpty && sa == sb) return 'saved__$sa';
    return sa.compareTo(sb) <= 0 ? '${sa}__$sb' : '${sb}__$sa';
  }

  static ChatPeer peerFromContact(FriendContact c) => ChatPeer(
        cloudexId: c.cloudexId,
        username: c.username,
        displayName: c.displayName,
        online: c.isOnline ||
            MessengerService.instance.onlineUserIds.contains(c.cloudexId),
        lastSeenMs: c.lastSeenMs,
        statusNote: MessengerService.instance.statusNoteForUser(c.cloudexId),
      );

  static String _mimeFromFilename(String filename) {
    final lower = filename.toLowerCase();
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.webp')) return 'image/webp';
    if (lower.endsWith('.gif')) return 'image/gif';
    if (lower.endsWith('.mp4')) return 'video/mp4';
    if (lower.endsWith('.mov')) return 'video/quicktime';
    if (lower.endsWith('.m4a') || lower.endsWith('.aac')) return 'audio/mp4';
    if (lower.endsWith('.mp3')) return 'audio/mpeg';
    if (lower.endsWith('.wav')) return 'audio/wav';
    if (lower.endsWith('.flac')) return 'audio/flac';
    if (lower.endsWith('.pdf')) return 'application/pdf';
    if (lower.endsWith('.btx')) return 'application/vnd.bytex.btx';
    return 'application/octet-stream';
  }

  String get _baseHttpUrl => BackendGatewayService.instance.cloudflareWorkerUrl;

  Uri _wsUriForAccount(CloudeXAccount account) {
    final httpUri = Uri.parse(_baseHttpUrl);
    final wsScheme = httpUri.scheme == 'http' ? 'ws' : 'wss';
    return httpUri.replace(
      scheme: wsScheme,
      path: '/messenger/ws',
      queryParameters: {
        'userId': account.cloudexId,
        'displayName': account.displayName,
        'username': account.username,
      },
    );
  }

  Map<String, String> _headers(String userId) {
    final h = <String, String>{
      'Content-Type': 'application/json',
      'X-CloudeX-Id': userId,
    };
    final token = BackendGatewayService.instance.activeBearerToken;
    if (token != null && token.isNotEmpty) {
      h['Authorization'] = 'Bearer $token';
    }
    final fcm = _cachedFcmToken?.trim();
    if (fcm != null && fcm.isNotEmpty) {
      h['X-FCM-Token'] = fcm;
    }
    return h;
  }

  Future<void> initializeForCurrentAccount() async {
    await BackendGatewayService.instance.ensureInitialized();
    await FriendsSharingService.instance.ensureInitialized();

    FriendsSharingService.instance.serverFriendActionBridge ??=
        performFriendAction;

    final account = AccountService.instance.account;
    if (!account.isSignedIn || account.cloudexId.isEmpty) {
      disconnect();
      return;
    }

    if (_connectedUserId == account.cloudexId && !_isInitializing) {
      unawaited(bootstrap());
      unawaited(_syncFcmDeviceToken(account.cloudexId));
      return;
    }

    _isInitializing = true;
    disconnect(clearData: true);
    _connectedUserId = account.cloudexId;

    try {
      await _loadLocalCache(account.cloudexId);
      await _loadPendingOutbox();
      await _loadGroupAvatarPaths();
      _startTimers();
      _connectWebSocket(account);
      unawaited(_syncFcmDeviceToken(account.cloudexId));
      await bootstrap();
      unawaited(flushPendingOutbox());
      unawaited(_syncFcmDeviceToken(account.cloudexId));
    } finally {
      _isInitializing = false;
    }
  }

  Future<void> _syncFcmDeviceToken(String userId, {bool force = false}) async {
    final cleanUid = userId.trim();
    if (kIsWeb || !Platform.isAndroid || cleanUid.isEmpty) return;
    try {
      String? token = await _nativeChannel.invokeMethod<String>('getFcmToken');
      if (token == null || token.trim().isEmpty) {
        await Future<void>.delayed(const Duration(seconds: 2));
        token = await _nativeChannel.invokeMethod<String>('getFcmToken');
      }
      final cleanToken = token?.trim() ?? '';
      if (cleanToken.isEmpty) return;
      _cachedFcmToken = cleanToken;

      final dedupeKey = buildFcmDedupeKey(cleanUid, cleanToken);
      if (!force && dedupeKey == _lastSyncedFcmKey) {
        return;
      }
      await BackendGatewayService.instance.ensureFreshIdToken();
      final res = await http
          .post(
            Uri.parse('$_baseHttpUrl/messenger/device-token'),
            headers: _headers(cleanUid),
            body: jsonEncode({
              'userId': cleanUid,
              'fcmToken': cleanToken,
              'platform': 'android',
            }),
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        _lastSyncedFcmKey = dedupeKey;
      }
    } catch (_) {}
  }

  Future<Map<String, dynamic>> sendTestClosedAppPush({
    int delaySeconds = 5,
  }) async {
    final account = AccountService.instance.account;
    if (!account.isSignedIn || account.cloudexId.isEmpty) {
      return {'ok': false, 'error': 'Sign in with CloudeX ID first.'};
    }
    try {
      await _syncFcmDeviceToken(account.cloudexId, force: true);
      await BackendGatewayService.instance.ensureFreshIdToken();
      final res = await http
          .post(
            Uri.parse('$_baseHttpUrl/messenger/test-push'),
            headers: _headers(account.cloudexId),
            body: jsonEncode({
              'userId': account.cloudexId,
              'fcmToken': _cachedFcmToken ?? '',
              'delayMs': (delaySeconds * 1000).clamp(0, 8000),
            }),
          )
          .timeout(const Duration(seconds: 12));
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      return data;
    } catch (e) {
      return {'ok': false, 'error': e.toString()};
    }
  }

  String? get activeOpenThreadId => _activeOpenThreadId;

  void setActiveOpenThread(String? threadId) {
    _activeOpenThreadId = threadId;
    if (!kIsWeb && Platform.isAndroid) {
      unawaited(
        _nativeChannel
            .invokeMethod('setActiveChatThread', {'threadId': threadId ?? ''})
            .catchError((_) {}),
      );
    }
    if (threadId != null) {
      final idx = _threads.indexWhere((t) => t.threadId == threadId);
      if (idx != -1 && _threads[idx].unreadCount > 0) {
        _threads[idx] = _threads[idx].copyWith(unreadCount: 0);
        notifyListeners();
      }
    }
  }

  int _surfaceDepth = 0;
  bool _messengerPageActive = false;
  bool get isMessengerPageActive => _messengerPageActive;

  void enterMessengerSurface() {
    _surfaceDepth++;
    setMessengerPageActive(true);
  }

  void exitMessengerSurface() {
    if (_surfaceDepth > 0) _surfaceDepth--;
    if (_surfaceDepth == 0) {
      setMessengerPageActive(false);
    }
  }

  /// Keeps real-time WebSocket open for instant calls & messages while updating online presence.
  void setMessengerPageActive(bool active) {
    if (_messengerPageActive == active) return;
    _messengerPageActive = active;
    final account = AccountService.instance.account;
    if (!account.isSignedIn || account.cloudexId.isEmpty) return;

    if (!_wsConnected) {
      _connectWebSocket(account);
    } else {
      try {
        _wsChannel?.sink
            .add(jsonEncode({'type': 'presence_state', 'online': active}));
      } catch (_) {}
    }
    if (active) {
      unawaited(bootstrap(quiet: true));
    }
  }

  void _startTimers() {
    _expirySweepTimer?.cancel();
    _expirySweepTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      _sweepExpiredLocally();
    });

    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 6), (_) {
      if (_connectedUserId != null && _pendingOutbox.isNotEmpty) {
        unawaited(flushPendingOutbox());
      }
      if (_connectedUserId != null &&
          (!_wsConnected || _activeOpenThreadId != null)) {
        unawaited(bootstrap(quiet: true));
        if (_activeOpenThreadId != null && !_wsConnected) {
          unawaited(loadThreadMessages(_activeOpenThreadId!));
        }
      }
    });
  }

  void _sweepExpiredLocally() {
    final now = DateTime.now().millisecondsSinceEpoch;
    bool changed = false;

    for (final entry in _messagesByThread.entries) {
      final before = entry.value.length;
      entry.value.removeWhere(
        (m) => m.expiresAtMs != null && now >= m.expiresAtMs!,
      );
      if (entry.value.length != before) {
        changed = true;
        final idx = _threads.indexWhere((t) => t.threadId == entry.key);
        if (idx != -1) {
          _threads[idx] = _threads[idx].copyWith(
            lastMessage: entry.value.isNotEmpty ? entry.value.last : null,
            clearLastMessage: entry.value.isEmpty,
          );
        }
      }
    }

    if (changed) {
      notifyListeners();
    }
  }

  void _connectWebSocket(CloudeXAccount account) {
    _reconnectTimer?.cancel();
    _wsSub?.cancel();
    try {
      _wsChannel?.sink.close();
    } catch (_) {}

    try {
      final uri = _wsUriForAccount(account);
      final channel = WebSocketChannel.connect(uri);
      _wsChannel = channel;
      _wsConnected = true;
      _reconnectAttempts = 0;
      if (_pendingOutbox.isNotEmpty) {
        unawaited(flushPendingOutbox());
      }
      if (!_messengerPageActive) {
        try {
          channel.sink
              .add(jsonEncode({'type': 'presence_state', 'online': false}));
        } catch (_) {}
      }

      _wsSub = channel.stream.listen(
        (dynamic raw) {
          if (raw is String) {
            _handleSocketPayload(raw);
          }
        },
        onError: (_) {
          _wsConnected = false;
          notifyListeners();
          _scheduleReconnect();
        },
        onDone: () {
          _wsConnected = false;
          notifyListeners();
          _scheduleReconnect();
        },
        cancelOnError: false,
      );

      _pingTimer?.cancel();
      _pingTimer = Timer.periodic(const Duration(seconds: 25), (_) {
        try {
          _wsChannel?.sink.add(jsonEncode({'type': 'ping'}));
        } catch (_) {
          _wsConnected = false;
          _scheduleReconnect();
        }
      });
    } catch (_) {
      _wsConnected = false;
      _scheduleReconnect();
    }
  }

  void _scheduleReconnect() {
    final account = AccountService.instance.account;
    if (!account.isSignedIn || _connectedUserId == null) return;
    _reconnectTimer?.cancel();
    final sec = (2 * (_reconnectAttempts + 1)).clamp(2, 16);
    _reconnectAttempts++;
    _reconnectTimer = Timer(Duration(seconds: sec), () {
      if (_connectedUserId == account.cloudexId && !_wsConnected) {
        _connectWebSocket(account);
      }
    });
  }

  void _handleSocketPayload(String raw) {
    try {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      final type = data['type']?.toString() ?? '';

      switch (type) {
        case 'pong':
          _wsConnected = true;
          break;
        case 'presence':
          final uid = data['userId']?.toString() ?? '';
          final online = data['online'] == true;
          final lastSeen = (data['lastSeen'] as num?)?.toInt() ?? 0;
          if (uid.isNotEmpty) {
            if (online) {
              _onlineUserIds.add(uid);
            } else {
              _onlineUserIds.remove(uid);
            }
            for (int i = 0; i < _threads.length; i++) {
              final cur = _threads[i];
              if (cur.isGroup) {
                final updatedMembers = cur.members
                    .map((m) => m.cloudexId == uid
                        ? m.copyWith(online: online, lastSeenMs: lastSeen)
                        : m)
                    .toList();
                final anyOnline = updatedMembers
                    .any((m) => m.cloudexId != _connectedUserId && m.online);
                _threads[i] = cur.copyWith(
                  members: updatedMembers,
                  peer: cur.peer.copyWith(online: anyOnline),
                );
              } else if (cur.peer.cloudexId == uid) {
                _threads[i] = cur.copyWith(
                  peer: cur.peer.copyWith(
                    online: online,
                    lastSeenMs: lastSeen,
                  ),
                );
              }
            }
            FriendsSharingService.instance
                .updatePresence(uid, online, lastSeen);
            notifyListeners();
          }
          break;
        case 'typing':
          final tid = data['threadId']?.toString() ?? '';
          final uid = data['userId']?.toString() ?? '';
          final isTyping = data['isTyping'] == true;
          final idx = _threads.indexWhere((t) => t.threadId == tid);
          if (idx != -1 && uid != _connectedUserId) {
            _threads[idx] = _threads[idx].copyWith(isPeerTyping: isTyping);
            _typingClearTimers[tid]?.cancel();
            if (isTyping) {
              _typingClearTimers[tid] = Timer(const Duration(seconds: 4), () {
                final k = _threads.indexWhere((t) => t.threadId == tid);
                if (k != -1) {
                  _threads[k] = _threads[k].copyWith(isPeerTyping: false);
                  notifyListeners();
                }
              });
            }
            notifyListeners();
          }
          break;
        case 'friends_updated':
        case 'bootstrap_refresh':
          unawaited(bootstrap(quiet: true));
          break;
        case 'status_updated':
          final uid = data['userId']?.toString() ?? '';
          final note = data['statusNote']?.toString() ?? '';
          final ts = (data['statusUpdatedAt'] as num?)?.toInt() ?? 0;
          if (uid.isNotEmpty) {
            if (note.isEmpty) {
              _peerStatusNotes.remove(uid);
            } else {
              _peerStatusNotes[uid] = note;
            }
            for (int i = 0; i < _threads.length; i++) {
              if (_threads[i].peer.cloudexId == uid) {
                _threads[i] = _threads[i].copyWith(
                  peer: _threads[i].peer.copyWith(
                        statusNote: note,
                        statusUpdatedAtMs: ts,
                      ),
                );
              }
            }
            notifyListeners();
          }
          break;
        case 'message_new':
          final tid = data['threadId']?.toString() ?? '';
          final rawMsg = data['message'] as Map<String, dynamic>?;
          if (tid.isNotEmpty && rawMsg != null) {
            _ingestIncomingMessage(tid, ChatMessage.fromJson(rawMsg));
          }
          break;
        case 'message_updated':
          final tid = data['threadId']?.toString() ?? '';
          final rawMsg = data['message'] as Map<String, dynamic>?;
          if (tid.isNotEmpty && rawMsg != null) {
            _updateMessageInCache(tid, ChatMessage.fromJson(rawMsg));
          }
          break;
        case 'message_deleted':
          final tid = data['threadId']?.toString() ?? '';
          final mid = data['messageId']?.toString() ?? '';
          final mode = data['mode']?.toString() ?? 'me';
          _handleMessageDeleted(tid, mid, mode);
          break;
        case 'messages_read':
          final tid = data['threadId']?.toString() ?? '';
          final readerId = data['readerId']?.toString() ?? '';
          final rows = data['updatedRows'] as List<dynamic>? ?? const [];
          _handleMessagesReadEvent(tid, readerId, rows);
          break;
        case 'messages_expired':
          final tid = data['threadId']?.toString() ?? '';
          final ids = (data['expiredIds'] as List<dynamic>? ?? const [])
              .map((e) => e.toString())
              .toSet();
          if (tid.isNotEmpty && ids.isNotEmpty) {
            _messagesByThread[tid]?.removeWhere((m) => ids.contains(m.id));
            _refreshThreadLastMessage(tid);
            notifyListeners();
          }
          break;
        case 'thread_updated':
          final tid = data['threadId']?.toString() ?? '';
          final vanishSec = (data['vanishSeconds'] as num?)?.toInt() ?? 0;
          final idx = _threads.indexWhere((t) => t.threadId == tid);
          if (idx != -1) {
            _threads[idx] = _threads[idx].copyWith(vanishSeconds: vanishSec);
            notifyListeners();
          }
          break;
        case 'call_incoming':
          final callMap = data['call'] as Map<String, dynamic>?;
          if (callMap != null) {
            final sig = IncomingCallSignal.fromJson(callMap);
            if (!_dismissedCallIds.contains(sig.callId)) {
              _incomingCall = sig;
              _callSignalController.add(data);
              unawaited(_showNativeIncomingCall(sig));
              notifyListeners();
            }
          }
          break;
        case 'call_answered':
        case 'call_ice':
        case 'call_renegotiate':
        case 'call_ended':
          if (type == 'call_ended') {
            final cid = data['callId']?.toString() ?? '';
            if (cid.isNotEmpty) _dismissedCallIds.add(cid);
            if (_incomingCall?.callId == cid) {
              _incomingCall = null;
              unawaited(_dismissNativeIncomingCall());
            }
            unawaited(bootstrap(quiet: true));
          }
          _callSignalController.add(data);
          notifyListeners();
          break;
      }
    } catch (_) {}
  }

  void presentIncomingCall(IncomingCallSignal sig) {
    if (sig.callId.trim().isEmpty) return;
    _dismissedCallIds.remove(sig.callId);
    _incomingCall = sig;
    notifyListeners();
  }

  void clearIncomingCall([String? callId]) {
    if (callId != null && callId.isNotEmpty) {
      _dismissedCallIds.add(callId);
    }
    _incomingCall = null;
    unawaited(_dismissNativeIncomingCall());
    notifyListeners();
  }

  Future<void> _showNativeIncomingCall(IncomingCallSignal sig) async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _nativeChannel.invokeMethod('showSystemIncomingCall', {
        'callId': sig.callId,
        'callerId': sig.callerId,
        'callerName': sig.callerName,
        'isVideo': sig.isVideo,
      });
    } catch (_) {}
  }

  Future<void> _dismissNativeIncomingCall() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _nativeChannel.invokeMethod('dismissSystemIncomingCall');
    } catch (_) {}
  }

  Future<bool> startScreenShareService() async {
    if (kIsWeb || !Platform.isAndroid) return true;
    try {
      final ok =
          await _nativeChannel.invokeMethod<bool>('startScreenShareService');
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> stopScreenShareService() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _nativeChannel.invokeMethod('stopScreenShareService');
    } catch (_) {}
  }

  void sendCallRenegotiate({
    required String callId,
    required String toId,
    required Map<String, dynamic> sdp,
  }) {
    if (_wsConnected && _wsChannel != null) {
      try {
        _wsChannel!.sink.add(
          jsonEncode({
            'type': 'call_renegotiate',
            'callId': callId,
            'toId': toId,
            'sdp': sdp,
          }),
        );
      } catch (_) {}
    }
  }

  Future<void> showNativeChatNotification({
    required String senderName,
    required String body,
    required String threadId,
    String senderAvatarUrl = '',
  }) async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _nativeChannel.invokeMethod('showNativeChatNotification', {
        'senderName': senderName,
        'body': body,
        'threadId': threadId,
        'senderAvatarUrl': senderAvatarUrl,
      });
    } catch (_) {}
  }

  Future<bool> isIgnoringBatteryOptimizations() async {
    if (kIsWeb || !Platform.isAndroid) return true;
    try {
      final res = await _nativeChannel.invokeMethod<bool>(
        'isIgnoringBatteryOptimizations',
      );
      return res == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> requestBatteryOptimizationExemption() async {
    if (kIsWeb || !Platform.isAndroid) return true;
    try {
      final res = await _nativeChannel.invokeMethod<bool>(
        'requestBatteryOptimizationExemption',
      );
      return res == true;
    } catch (_) {
      return false;
    }
  }

  void _ingestIncomingMessage(String threadId, ChatMessage msg) {
    final list = _messagesByThread.putIfAbsent(threadId, () => []);
    final existingIdx = list.indexWhere((m) => m.id == msg.id);
    if (existingIdx != -1) {
      list[existingIdx] = msg;
    } else {
      list.add(msg);
    }
    list.sort((a, b) => a.createdAtMs.compareTo(b.createdAtMs));

    final myId = _connectedUserId ?? '';
    final isUnread = msg.senderId != myId && _activeOpenThreadId != threadId;
    final tIdx = _threads.indexWhere((t) => t.threadId == threadId);

    if (tIdx != -1) {
      final cur = _threads[tIdx];
      _threads[tIdx] = cur.copyWith(
        lastMessage: msg,
        updatedAtMs: msg.createdAtMs,
        unreadCount: isUnread ? cur.unreadCount + 1 : cur.unreadCount,
        isPeerTyping: false,
      );
      _sortThreads();
    } else {
      unawaited(bootstrap(quiet: true));
    }

    unawaited(_maybeNotifyIncomingMessage(threadId, msg));
    unawaited(_saveThreadCache(threadId));
    notifyListeners();
  }

  Future<void> _maybeNotifyIncomingMessage(
    String threadId,
    ChatMessage msg, {
    ChatThreadSummary? threadHint,
  }) async {
    if (kIsWeb || !Platform.isAndroid) return;
    final myId = (_connectedUserId?.isNotEmpty == true)
        ? _connectedUserId!
        : AccountService.instance.account.cloudexId;
    if (msg.senderId == myId ||
        _activeOpenThreadId == threadId ||
        msg.msgType == ChatMessageType.system ||
        msg.deletedForEveryone) {
      return;
    }
    if (!_notifiedMessageIds.add(msg.id)) return;
    if (_notifiedMessageIds.length > 240) {
      _notifiedMessageIds.remove(_notifiedMessageIds.first);
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!(prefs.getBool('pref_notify_friends') ?? true)) return;
    } catch (_) {}

    final thread = threadHint ?? threadById(threadId);
    if (thread?.isMuted == true) return;
    final senderName =
        (thread != null && thread.isGroup && thread.groupName.isNotEmpty)
            ? thread.groupName
            : (thread?.peer.displayName.isNotEmpty == true
                ? thread!.peer.displayName
                : 'CloudeX Message');
    final senderAvatarUrl = thread?.peer.avatarUrl ?? '';

    String formatCallEventPreview(String rawBody) {
      try {
        final decoded = jsonDecode(rawBody);
        if (decoded is Map) {
          final isVid = decoded['callType']?.toString() == 'video';
          final status = decoded['status']?.toString() ?? 'ended';
          final dur = (decoded['durationSec'] as num?)?.toInt() ?? 0;
          final label = isVid ? 'Video call' : 'Voice call';
          if (status == 'missed') return 'Missed $label';
          if (status == 'declined') return 'Declined $label';
          if (dur > 0) {
            final m = (dur ~/ 60).toString().padLeft(2, '0');
            final s = (dur % 60).toString().padLeft(2, '0');
            return '$label · $m:$s';
          }
          return label;
        }
      } catch (_) {}
      return 'Call ended';
    }

    final preview = msg.viewOnce
        ? 'Sent a View Once media'
        : msg.msgType == ChatMessageType.callEvent
            ? formatCallEventPreview(msg.body)
            : (msg.body.trim().isNotEmpty
                ? msg.body.trim()
                : switch (msg.msgType) {
                    ChatMessageType.image => 'Sent a photo',
                    ChatMessageType.video => 'Sent a video',
                    ChatMessageType.audio ||
                    ChatMessageType.voiceNote =>
                      'Sent a voice message',
                    ChatMessageType.file => 'Sent a file',
                    ChatMessageType.cloudFile => 'Shared from CloudeX Cloud',
                    _ => 'New message',
                  });

    await showNativeChatNotification(
      senderName: senderName,
      body: preview,
      threadId: threadId,
      senderAvatarUrl: senderAvatarUrl,
    );
  }

  void _updateMessageInCache(String threadId, ChatMessage updated) {
    final list = _messagesByThread[threadId];
    if (list != null) {
      final idx = list.indexWhere((m) => m.id == updated.id);
      if (idx != -1) {
        list[idx] = updated;
      }
    }
    _refreshThreadLastMessage(threadId);
    unawaited(_saveThreadCache(threadId));
    notifyListeners();
  }

  void _handleMessageDeleted(String threadId, String messageId, String mode) {
    final list = _messagesByThread[threadId];
    if (list != null) {
      // Remove cleanly without leaving a "Message was deleted" tombstone on either side.
      list.removeWhere((m) => m.id == messageId);
    }
    _refreshThreadLastMessage(threadId);
    unawaited(_saveThreadCache(threadId));
    notifyListeners();
  }

  void _handleMessagesReadEvent(
    String threadId,
    String readerId,
    List<dynamic> rows,
  ) {
    final list = _messagesByThread[threadId];
    final updatesById = <String, Map<String, dynamic>>{};
    for (final r in rows) {
      if (r is Map) {
        final m = Map<String, dynamic>.from(r);
        final id = m['id']?.toString() ?? '';
        if (id.isNotEmpty) updatesById[id] = m;
      }
    }

    if (list != null) {
      for (int i = 0; i < list.length; i++) {
        final msg = list[i];
        final row = updatesById[msg.id];
        if (row != null) {
          final viewedBy = (row['viewedBy'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList();
          list[i] = msg.copyWith(
            status: 'read',
            expiresAtMs: (row['expiresAt'] as num?)?.toInt(),
            viewedBy: viewedBy,
          );
        } else if (msg.recipientId == readerId && msg.status != 'read') {
          list[i] = msg.copyWith(status: 'read');
        }
      }
    }

    if (readerId == _connectedUserId) {
      final tIdx = _threads.indexWhere((t) => t.threadId == threadId);
      if (tIdx != -1) {
        _threads[tIdx] = _threads[tIdx].copyWith(unreadCount: 0);
      }
    }
    notifyListeners();
  }

  void _refreshThreadLastMessage(String threadId) {
    final tIdx = _threads.indexWhere((t) => t.threadId == threadId);
    final list = _messagesByThread[threadId];
    if (tIdx != -1 && list != null) {
      _threads[tIdx] = _threads[tIdx].copyWith(
        lastMessage: list.isNotEmpty ? list.last : null,
        clearLastMessage: list.isEmpty,
      );
    }
  }

  void _sortThreads() {
    _threads.sort((a, b) {
      if (a.isPinned != b.isPinned) return a.isPinned ? -1 : 1;
      return b.updatedAtMs.compareTo(a.updatedAtMs);
    });
  }

  Future<void> bootstrap({bool quiet = false}) async {
    final account = AccountService.instance.account;
    if (!account.isSignedIn || account.cloudexId.isEmpty) return;

    _isSyncing = true;
    if (!quiet) notifyListeners();
    try {
      final uri = Uri.parse('$_baseHttpUrl/messenger/bootstrap').replace(
        queryParameters: {
          'userId': account.cloudexId,
          'displayName': account.displayName,
          'username': account.username,
        },
      );
      final res = await http
          .get(uri, headers: _headers(account.cloudexId))
          .timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) {
        _syncError = 'Sync returned ${res.statusCode}';
        return;
      }

      final data = jsonDecode(res.body) as Map<String, dynamic>;
      if (data['ok'] != true) {
        _syncError = data['error']?.toString() ?? 'Sync rejected by server';
        return;
      }
      _syncError = null;
      await _applyBootstrapData(data);
    } catch (e) {
      _syncError = e.toString();
      if (!quiet) notifyListeners();
    } finally {
      _isSyncing = false;
      notifyListeners();
    }
  }

  Future<void> syncAccountNow() async {
    final account = AccountService.instance.account;
    if (!account.isSignedIn || account.cloudexId.isEmpty) {
      _syncError = 'Sign in with CloudeX ID first';
      notifyListeners();
      return;
    }
    if (!_wsConnected) {
      _connectWebSocket(account);
    }
    await bootstrap(quiet: false);
  }

  Future<void> _applyBootstrapData(Map<String, dynamic> data) async {
    final onlineRaw = data['onlineUserIds'] as List<dynamic>? ?? const [];
    _onlineUserIds
      ..clear()
      ..addAll(onlineRaw.map((e) => e.toString()));

    final rawThreads = data['threads'] as List<dynamic>? ?? const [];
    final typingCopy = <String, bool>{
      for (final t in _threads) t.threadId: t.isPeerTyping,
    };

    _threads
      ..clear()
      ..addAll(
        rawThreads.map((e) {
          final parsed =
              ChatThreadSummary.fromJson(Map<String, dynamic>.from(e as Map));
          return parsed.copyWith(
              isPeerTyping: typingCopy[parsed.threadId] ?? false);
        }),
      );
    _sortThreads();

    final myId = AccountService.instance.account.cloudexId;
    for (final t in _threads) {
      final lm = t.lastMessage;
      if (lm == null) continue;
      if (!_initialBootstrapSeeded) {
        _notifiedMessageIds.add(lm.id);
      } else if (t.unreadCount > 0 && lm.senderId != myId) {
        unawaited(_maybeNotifyIncomingMessage(t.threadId, lm, threadHint: t));
      }
    }
    _initialBootstrapSeeded = true;

    final rawLogs = data['callLogs'] as List<dynamic>? ?? const [];
    _callLogs
      ..clear()
      ..addAll(
        rawLogs.map(
          (e) => CallLogEntry.fromJson(Map<String, dynamic>.from(e as Map)),
        ),
      );

    final rawFriends = data['friends'] as List<dynamic>? ?? const [];
    _peerStatusNotes.clear();
    for (final item in rawFriends) {
      if (item is Map) {
        final cid = item['cloudexId']?.toString() ?? '';
        final note = item['statusNote']?.toString() ?? '';
        if (cid.isNotEmpty && note.isNotEmpty) {
          _peerStatusNotes[cid] = note;
        }
      }
    }
    for (final t in _threads) {
      if (!t.isGroup && t.peer.statusNote.isNotEmpty) {
        _peerStatusNotes[t.peer.cloudexId] = t.peer.statusNote;
      }
    }

    final rawSelfStatus = data['selfStatus'];
    if (rawSelfStatus is Map) {
      _selfStatusNote = rawSelfStatus['statusNote']?.toString() ?? '';
      _selfStatusUpdatedAtMs =
          (rawSelfStatus['statusUpdatedAt'] as num?)?.toInt() ?? 0;
    }
    final rawStarred = data['starredMessageIds'];
    if (rawStarred is List) {
      _starredMessageIds
        ..clear()
        ..addAll(rawStarred.map((e) => e.toString()).where((s) => s.isNotEmpty));
    }
    _scheduledCount = (data['scheduledCount'] as num?)?.toInt() ?? 0;
    final reqMap = data['requests'] as Map<String, dynamic>? ?? const {};
    final incomingRaw = reqMap['incoming'] as List<dynamic>? ?? const [];
    final outgoingRaw = reqMap['outgoing'] as List<dynamic>? ?? const [];
    final blockedRaw = reqMap['blocked'] as List<dynamic>? ?? const [];

    final mergedContacts = <FriendContact>[
      ...rawFriends.map((e) => _contactFromServerMap(e, FriendStatus.accepted)),
      ...incomingRaw
          .map((e) => _contactFromServerMap(e, FriendStatus.incomingPending)),
      ...outgoingRaw
          .map((e) => _contactFromServerMap(e, FriendStatus.outgoingPending)),
      ...blockedRaw.map((e) => _contactFromServerMap(e, FriendStatus.blocked)),
    ];
    await FriendsSharingService.instance.syncFromMessenger(
      serverFriends: mergedContacts,
    );

    final rawIncomingCall = data['activeIncomingCall'] as Map<String, dynamic>?;
    if (rawIncomingCall != null) {
      final sig = IncomingCallSignal.fromJson(rawIncomingCall);
      if (!_dismissedCallIds.contains(sig.callId) &&
          _incomingCall?.callId != sig.callId) {
        _incomingCall = sig;
        unawaited(_showNativeIncomingCall(sig));
        _callSignalController
            .add({'type': 'call_incoming', 'call': rawIncomingCall});
      }
    } else if (_incomingCall != null) {
      _incomingCall = null;
      unawaited(_dismissNativeIncomingCall());
    }

    final rawSettings = data['settings'] as Map<String, dynamic>?;
    if (rawSettings != null) {
      _preferences = MessengerPreferences.fromJson(rawSettings);
      await _savePreferencesCache();
    }

    final rawInvites = data['invites'] as List<dynamic>? ?? const [];
    _invites
      ..clear()
      ..addAll(
        rawInvites.whereType<Map>().map(
              (e) => SmartInviteLink.fromJson(Map<String, dynamic>.from(e)),
            ),
      );
    _lastSyncedAt = DateTime.now();

    await _saveThreadsListCache();
    notifyListeners();
  }

  FriendContact _contactFromServerMap(dynamic item, FriendStatus fallback) {
    final map = Map<String, dynamic>.from(item as Map);
    final cid = map['cloudexId']?.toString() ?? '';
    return FriendContact(
      cloudexId: cid,
      username: map['username']?.toString() ?? cid.toLowerCase(),
      displayName: map['displayName']?.toString() ?? cid,
      status: fallback,
      updatedAt: DateTime.tryParse(map['updatedAt']?.toString() ?? '') ??
          DateTime.now(),
      isOnline: map['online'] == true || _onlineUserIds.contains(cid),
      lastSeenMs: (map['lastSeen'] as num?)?.toInt() ?? 0,
    );
  }

  Future<List<FriendContact>> searchUsers(String query) async {
    final q = query.trim();
    if (q.isEmpty) return [];
    final myId = AccountService.instance.account.cloudexId;
    final results = <FriendContact>[];
    final seen = <String>{};

    try {
      final uri = Uri.parse('$_baseHttpUrl/messenger/users/search').replace(
        queryParameters: {'q': q, 'userId': myId},
      );
      final res = await http
          .get(uri, headers: _headers(myId))
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final list = data['results'] as List<dynamic>? ?? const [];
        for (final item in list) {
          final c = _contactFromServerMap(item, FriendStatus.outgoingPending);
          if (c.cloudexId.isNotEmpty &&
              c.cloudexId != myId &&
              seen.add(c.cloudexId)) {
            results.add(c);
          }
        }
      }
    } catch (_) {}

    // Merge local fallback search for offline responsiveness
    for (final c in FriendsSharingService.instance.searchDirectory(q)) {
      if (c.cloudexId != myId && seen.add(c.cloudexId)) {
        results.add(c);
      }
    }
    return results;
  }

  Future<void> performFriendAction(
    String targetId,
    String targetDisplayName,
    String targetUsername,
    String action,
  ) async {
    final account = AccountService.instance.account;
    if (!account.isSignedIn || account.cloudexId.isEmpty) return;
    try {
      final res = await http
          .post(
            Uri.parse('$_baseHttpUrl/messenger/friends/action'),
            headers: _headers(account.cloudexId),
            body: jsonEncode({
              'userId': account.cloudexId,
              'callerDisplayName': account.displayName,
              'callerUsername': account.username,
              'targetId': targetId,
              'targetDisplayName': targetDisplayName,
              'targetUsername': targetUsername,
              'action': action,
            }),
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final boot = data['bootstrap'] as Map<String, dynamic>?;
        if (boot != null && boot['ok'] == true) {
          await _applyBootstrapData(boot);
        }
      }
    } catch (_) {}
  }

  Future<int> loadThreadMessages(String threadId) async {
    final myId = AccountService.instance.account.cloudexId;
    if (myId.isEmpty) return 0;

    try {
      final uri = Uri.parse('$_baseHttpUrl/messenger/threads/messages').replace(
        queryParameters: {'threadId': threadId, 'userId': myId, 'limit': '120'},
      );
      final res = await http
          .get(uri, headers: _headers(myId))
          .timeout(const Duration(seconds: 12));
      if (res.statusCode != 200)
        return threadById(threadId)?.vanishSeconds ?? 0;
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      if (data['ok'] != true) return 0;

      final vanishSeconds = (data['vanishSeconds'] as num?)?.toInt() ?? 0;
      final rawStarred = data['starredMessageIds'];
      if (rawStarred is List) {
        for (final id in rawStarred) {
          final s = id?.toString() ?? '';
          if (s.isNotEmpty) _starredMessageIds.add(s);
        }
      }
      final rawMsgs = data['messages'] as List<dynamic>? ?? const [];
      final parsed = rawMsgs
          .map((e) => ChatMessage.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();

      _messagesByThread[threadId] = parsed;
      final idx = _threads.indexWhere((t) => t.threadId == threadId);
      if (idx != -1) {
        _threads[idx] = _threads[idx].copyWith(
          vanishSeconds: vanishSeconds,
          lastMessage: parsed.isNotEmpty ? parsed.last : null,
          clearLastMessage: parsed.isEmpty,
        );
      }
      await _saveThreadCache(threadId);
      notifyListeners();
      return vanishSeconds;
    } catch (_) {
      return threadById(threadId)?.vanishSeconds ?? 0;
    }
  }

  Future<void> markThreadRead(
    String threadId, {
    String? viewedMessageId,
  }) async {
    final myId = AccountService.instance.account.cloudexId;
    if (myId.isEmpty) return;

    final idx = _threads.indexWhere((t) => t.threadId == threadId);
    if (idx != -1 &&
        (_threads[idx].unreadCount > 0 || _threads[idx].markedUnread)) {
      _threads[idx] = _threads[idx].copyWith(
        unreadCount: 0,
        markedUnread: false,
      );
      unawaited(_saveThreadsListCache());
      notifyListeners();
    }

    try {
      await http
          .post(
            Uri.parse('$_baseHttpUrl/messenger/messages/read'),
            headers: _headers(myId),
            body: jsonEncode({
              'threadId': threadId,
              'userId': myId,
              if (viewedMessageId != null) 'viewedMessageId': viewedMessageId,
            }),
          )
          .timeout(const Duration(seconds: 10));
    } catch (_) {}
  }

  Future<void> sendTextMessage({
    required ChatPeer peer,
    required String text,
    String? threadId,
    ChatReplyPreview? replyTo,
    bool silent = false,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    await _sendStructuredMessage(
      peer: peer,
      threadId: threadId,
      msgType: ChatMessageType.text,
      body: trimmed,
      replyTo: replyTo,
      silent: silent,
    );
  }

  Future<void> sendPollMessage({
    required ChatPeer peer,
    required String question,
    required List<String> options,
    String? threadId,
    bool allowMultiple = false,
    bool anonymous = false,
    bool silent = false,
  }) async {
    final cleanQuestion = question.trim();
    final cleanOpts = options
        .map((o) => o.trim())
        .where((o) => o.isNotEmpty)
        .take(8)
        .toList();
    if (cleanQuestion.isEmpty || cleanOpts.length < 2) return;
    final poll = ChatPollData(
      question: cleanQuestion,
      options: [
        for (int i = 0; i < cleanOpts.length; i++)
          ChatPollOption(id: 'opt_$i', text: cleanOpts[i]),
      ],
      allowMultiple: allowMultiple,
      anonymous: anonymous,
    );
    await _sendStructuredMessage(
      peer: peer,
      threadId: threadId,
      msgType: ChatMessageType.poll,
      body: cleanQuestion,
      poll: poll,
      silent: silent,
    );
  }

  Future<void> votePoll({
    required String threadId,
    required String messageId,
    required List<String> optionIds,
  }) async {
    final myId = AccountService.instance.account.cloudexId;
    if (myId.isEmpty) return;
    final selected = optionIds.map((e) => e.trim()).where((e) => e.isNotEmpty).toSet();

    final list = _messagesByThread[threadId];
    if (list != null) {
      final idx = list.indexWhere((m) => m.id == messageId);
      if (idx != -1 && list[idx].poll != null) {
        final curPoll = list[idx].poll!;
        bool singleAssigned = false;
        final updatedOpts = curPoll.options.map((opt) {
          final withoutMe = opt.voterIds.where((v) => v != myId).toList();
          bool includeMe = selected.contains(opt.id);
          if (!curPoll.allowMultiple && includeMe) {
            if (singleAssigned) {
              includeMe = false;
            } else {
              singleAssigned = true;
            }
          }
          return opt.copyWith(
            voterIds: includeMe ? [...withoutMe, myId] : withoutMe,
          );
        }).toList();
        list[idx] = list[idx].copyWith(
          poll: ChatPollData(
            question: curPoll.question,
            options: updatedOpts,
            allowMultiple: curPoll.allowMultiple,
            anonymous: curPoll.anonymous,
            closed: curPoll.closed,
          ),
        );
        notifyListeners();
      }
    }

    try {
      final res = await http
          .post(
            Uri.parse('$_baseHttpUrl/messenger/messages/poll-vote'),
            headers: _headers(myId),
            body: jsonEncode({
              'messageId': messageId,
              'userId': myId,
              'optionIds': selected.toList(),
            }),
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final rawMsg = data['message'] as Map<String, dynamic>?;
        if (rawMsg != null) {
          _updateMessageInCache(threadId, ChatMessage.fromJson(rawMsg));
        }
      }
    } catch (_) {}
  }

  Future<void> sendChecklistMessage({
    required ChatPeer peer,
    required String title,
    required List<String> items,
    String? threadId,
    bool silent = false,
  }) async {
    final cleanTitle = title.trim().isEmpty ? 'Shared Checklist' : title.trim();
    final cleanItems =
        items.map((e) => e.trim()).where((e) => e.isNotEmpty).take(16).toList();
    if (cleanItems.isEmpty) return;
    final checklist = ChatChecklistData(
      title: cleanTitle,
      items: [
        for (int i = 0; i < cleanItems.length; i++)
          ChatChecklistItem(id: 'chk_$i', text: cleanItems[i]),
      ],
    );
    await _sendStructuredMessage(
      peer: peer,
      threadId: threadId,
      msgType: ChatMessageType.checklist,
      body: cleanTitle,
      checklist: checklist,
      silent: silent,
    );
  }

  Future<void> toggleChecklistItem({
    required String threadId,
    required String messageId,
    required String itemId,
  }) async {
    final account = AccountService.instance.account;
    if (account.cloudexId.isEmpty) return;

    final list = _messagesByThread[threadId];
    bool? nextDone;
    if (list != null) {
      final idx = list.indexWhere((m) => m.id == messageId);
      if (idx != -1 && list[idx].checklist != null) {
        final cur = list[idx].checklist!;
        final now = DateTime.now().millisecondsSinceEpoch;
        final updatedItems = cur.items.map((it) {
          if (it.id != itemId) return it;
          final toggled = !it.done;
          nextDone = toggled;
          return it.copyWith(
            done: toggled,
            checkedBy: toggled ? account.displayName : '',
            checkedAtMs: toggled ? now : 0,
          );
        }).toList();
        list[idx] = list[idx].copyWith(
          checklist: ChatChecklistData(title: cur.title, items: updatedItems),
        );
        notifyListeners();
      }
    }

    try {
      final res = await http
          .post(
            Uri.parse('$_baseHttpUrl/messenger/messages/checklist-toggle'),
            headers: _headers(account.cloudexId),
            body: jsonEncode({
              'messageId': messageId,
              'userId': account.cloudexId,
              'userName': account.displayName,
              'itemId': itemId,
              if (nextDone != null) 'done': nextDone,
            }),
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final rawMsg = data['message'] as Map<String, dynamic>?;
        if (rawMsg != null) {
          _updateMessageInCache(threadId, ChatMessage.fromJson(rawMsg));
        }
      }
    } catch (_) {}
  }

  Future<void> sendContactCardMessage({
    required ChatPeer peer,
    required ChatContactCardData contact,
    String? threadId,
    bool silent = false,
  }) async {
    await _sendStructuredMessage(
      peer: peer,
      threadId: threadId,
      msgType: ChatMessageType.contactCard,
      body: '${contact.displayName} (@${contact.username})',
      contactCard: contact,
      silent: silent,
    );
  }

  Future<bool> updateStatusNote(String note) async {
    final account = AccountService.instance.account;
    if (!account.isSignedIn || account.cloudexId.isEmpty) return false;
    final clean = note.replaceAll(RegExp(r'\s+'), ' ').trim();
    final trimmed = clean.length > 60 ? clean.substring(0, 60) : clean;
    _selfStatusNote = trimmed;
    _selfStatusUpdatedAtMs =
        trimmed.isEmpty ? 0 : DateTime.now().millisecondsSinceEpoch;
    notifyListeners();
    try {
      final res = await http
          .post(
            Uri.parse('$_baseHttpUrl/messenger/status/update'),
            headers: _headers(account.cloudexId),
            body: jsonEncode({
              'userId': account.cloudexId,
              'displayName': account.displayName,
              'username': account.username,
              'statusNote': trimmed,
            }),
          )
          .timeout(const Duration(seconds: 10));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  Future<void> toggleStarMessage({
    required String threadId,
    required String messageId,
  }) async {
    final myId = AccountService.instance.account.cloudexId;
    if (myId.isEmpty || messageId.isEmpty) return;
    final nextStarred = !_starredMessageIds.contains(messageId);
    if (nextStarred) {
      _starredMessageIds.add(messageId);
    } else {
      _starredMessageIds.remove(messageId);
    }
    notifyListeners();

    try {
      await http
          .post(
            Uri.parse('$_baseHttpUrl/messenger/messages/star'),
            headers: _headers(myId),
            body: jsonEncode({
              'userId': myId,
              'messageId': messageId,
              'starred': nextStarred,
            }),
          )
          .timeout(const Duration(seconds: 10));
    } catch (_) {}
  }

  Future<List<StarredMessageEntry>> fetchStarredMessages() async {
    final myId = AccountService.instance.account.cloudexId;
    if (myId.isEmpty) return const [];
    try {
      final uri = Uri.parse('$_baseHttpUrl/messenger/messages/starred').replace(
        queryParameters: {'userId': myId},
      );
      final res = await http
          .get(uri, headers: _headers(myId))
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final items = data['items'] as List<dynamic>? ?? const [];
        final parsed = items
            .whereType<Map>()
            .map((e) => StarredMessageEntry.fromJson(Map<String, dynamic>.from(e)))
            .toList();
        _starredMessageIds
          ..clear()
          ..addAll(parsed.map((e) => e.message.id));
        notifyListeners();
        return parsed;
      }
    } catch (_) {}
    return const [];
  }

  Future<void> saveMessageToSavedMessages(ChatMessage source) async {
    final myId = AccountService.instance.account.cloudexId;
    if (myId.isEmpty) return;
    final savedPeer = savedMessagesPeerForCurrentUser();
    final savedThreadId = savedThreadIdFor(myId);
    final fromLabel = source.senderId == myId
        ? 'You'
        : resolveSenderDisplayName(source.senderId);
    await _sendStructuredMessage(
      peer: savedPeer,
      threadId: savedThreadId,
      msgType: source.msgType,
      body: source.body,
      attachment: source.attachment,
      poll: source.poll,
      checklist: source.checklist,
      contactCard: source.contactCard,
      forwardedFrom: source.forwardedFrom ?? fromLabel,
      silent: true,
    );
  }

  Future<ScheduledChatMessage?> scheduleTextMessage({
    required ChatPeer peer,
    required String text,
    required DateTime deliverAt,
    String? threadId,
    ChatReplyPreview? replyTo,
    bool silent = false,
  }) async {
    final account = AccountService.instance.account;
    final trimmed = text.trim();
    if (!account.isSignedIn || account.cloudexId.isEmpty || trimmed.isEmpty) {
      return null;
    }
    final effectiveThreadId = (threadId != null && threadId.isNotEmpty)
        ? threadId
        : threadIdFor(account.cloudexId, peer.cloudexId);
    final effectiveRecipient = effectiveThreadId.startsWith('grp_')
        ? effectiveThreadId
        : (effectiveThreadId.startsWith('saved__')
            ? account.cloudexId
            : peer.cloudexId);
    try {
      await BackendGatewayService.instance.ensureFreshIdToken();
      final res = await http
          .post(
            Uri.parse('$_baseHttpUrl/messenger/messages/schedule'),
            headers: _headers(account.cloudexId),
            body: jsonEncode({
              'threadId': effectiveThreadId,
              'senderId': account.cloudexId,
              'senderName': account.displayName,
              'recipientId': effectiveRecipient,
              'msgType': 'text',
              'body': trimmed,
              if (replyTo != null) 'replyTo': replyTo.toJson(),
              'silent': silent,
              'deliverAt': deliverAt.millisecondsSinceEpoch,
            }),
          )
          .timeout(const Duration(seconds: 12));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        if (data['ok'] == true && data['scheduled'] is Map) {
          _scheduledCount += 1;
          notifyListeners();
          return ScheduledChatMessage.fromJson(
            Map<String, dynamic>.from(data['scheduled'] as Map),
          );
        }
      }
    } catch (_) {}
    return null;
  }

  Future<List<ScheduledChatMessage>> listScheduledMessages({
    String? threadId,
  }) async {
    final myId = AccountService.instance.account.cloudexId;
    if (myId.isEmpty) return const [];
    try {
      final uri =
          Uri.parse('$_baseHttpUrl/messenger/messages/scheduled').replace(
        queryParameters: {
          'userId': myId,
          if (threadId != null && threadId.isNotEmpty) 'threadId': threadId,
        },
      );
      final res = await http
          .get(uri, headers: _headers(myId))
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final list = data['scheduled'] as List<dynamic>? ?? const [];
        return list
            .whereType<Map>()
            .map((e) =>
                ScheduledChatMessage.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  Future<bool> cancelScheduledMessage(String scheduledId) async {
    final myId = AccountService.instance.account.cloudexId;
    if (myId.isEmpty || scheduledId.isEmpty) return false;
    try {
      final res = await http
          .post(
            Uri.parse('$_baseHttpUrl/messenger/messages/scheduled/cancel'),
            headers: _headers(myId),
            body: jsonEncode({
              'userId': myId,
              'scheduledId': scheduledId,
            }),
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        if (_scheduledCount > 0) _scheduledCount -= 1;
        notifyListeners();
        return true;
      }
    } catch (_) {}
    return false;
  }

  Future<void> sendMediaFile({
    required ChatPeer peer,
    required File file,
    required ChatMessageType msgType,
    String? threadId,
    String caption = '',
    int? durationMs,
    List<double>? waveform,
    bool viewOnce = false,
    ChatReplyPreview? replyTo,
  }) async {
    final account = AccountService.instance.account;
    if (!account.isSignedIn || account.cloudexId.isEmpty) {
      throw StateError('Please sign in first.');
    }
    if (!await file.exists()) {
      throw StateError('Selected file no longer exists on device.');
    }

    final fileSize = await file.length();
    final effectiveThreadId = (threadId != null && threadId.isNotEmpty)
        ? threadId
        : threadIdFor(account.cloudexId, peer.cloudexId);
    final filename = file.path.split(RegExp(r'[/\\]')).last;
    final mediaId = 'med_${DateTime.now().millisecondsSinceEpoch}_$fileSize';
    final scope = effectiveThreadId.startsWith('grp_')
        ? effectiveThreadId
        : 'dm_${peer.cloudexId}';
    final category = _mediaCategoryFolder(msgType, filename);
    final key = VaultCryptoService.randomBytes(32);

    final String mediaPath;
    if (fileSize <= _streamChunkSizeBytes) {
      final bytes = await file.readAsBytes();
      final encrypted = VaultCryptoService.encryptBytes(
        plaintext: bytes,
        key: key,
        associatedData: utf8.encode(mediaId),
      );
      mediaPath = await _uploadEncryptedBlob(
        accountId: account.cloudexId,
        threadId: effectiveThreadId,
        scope: scope,
        category: category,
        mediaId: mediaId,
        encrypted: encrypted,
      );
    } else {
      // Unlimited file size: encrypt & upload in 16 MB chunks to per-user HF LFS
      final raf = await file.open();
      final partPaths = <String>[];
      try {
        int offset = 0;
        int partIdx = 0;
        while (offset < fileSize) {
          final chunkLen = (fileSize - offset) > _streamChunkSizeBytes
              ? _streamChunkSizeBytes
              : (fileSize - offset);
          final rawChunk = await raf.read(chunkLen);
          final partMediaId = '${mediaId}_p$partIdx';
          final encChunk = VaultCryptoService.encryptBytes(
            plaintext: rawChunk,
            key: key,
            associatedData: utf8.encode(partMediaId),
          );
          final partPath = await _uploadEncryptedBlob(
            accountId: account.cloudexId,
            threadId: effectiveThreadId,
            scope: scope,
            category: 'parts',
            mediaId: partMediaId,
            encrypted: encChunk,
          );
          partPaths.add(partPath);
          offset += rawChunk.length;
          partIdx++;
        }
      } finally {
        await raf.close();
      }

      final manifestBytes = utf8.encode(jsonEncode({
        'v': 1,
        'cloudexChunkedMedia': true,
        'totalBytes': fileSize,
        'parts': partPaths,
      }));
      final encManifest = VaultCryptoService.encryptBytes(
        plaintext: Uint8List.fromList(manifestBytes),
        key: key,
        associatedData: utf8.encode(mediaId),
      );
      mediaPath = await _uploadEncryptedBlob(
        accountId: account.cloudexId,
        threadId: effectiveThreadId,
        scope: scope,
        category: category,
        mediaId: mediaId,
        encrypted: encManifest,
      );
    }

    final attachment = ChatAttachment(
      filename: filename,
      mimeType: _mimeFromFilename(filename),
      sizeBytes: fileSize,
      mediaPath: mediaPath,
      encryptionKeyBase64: base64Encode(key),
      associatedData: mediaId,
      durationMs: durationMs,
      waveform: waveform,
    );

    await _sendStructuredMessage(
      peer: peer,
      threadId: effectiveThreadId,
      msgType: msgType,
      body: caption.trim(),
      attachment: attachment,
      viewOnce: viewOnce,
      replyTo: replyTo,
    );
  }

  String _mediaCategoryFolder(ChatMessageType type, String filename) {
    final lower = filename.toLowerCase();
    if (type == ChatMessageType.image ||
        lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.png') ||
        lower.endsWith('.webp') ||
        lower.endsWith('.gif') ||
        lower.endsWith('.heic')) {
      return 'photos';
    }
    if (type == ChatMessageType.video ||
        lower.endsWith('.mp4') ||
        lower.endsWith('.mov') ||
        lower.endsWith('.mkv') ||
        lower.endsWith('.webm')) {
      return 'videos';
    }
    if (type == ChatMessageType.audio ||
        type == ChatMessageType.voiceNote ||
        lower.endsWith('.mp3') ||
        lower.endsWith('.m4a') ||
        lower.endsWith('.wav') ||
        lower.endsWith('.aac') ||
        lower.endsWith('.ogg') ||
        lower.endsWith('.flac')) {
      return 'audio';
    }
    return 'documents';
  }

  Future<String> _uploadEncryptedBlob({
    required String accountId,
    required String threadId,
    required String scope,
    required String category,
    required String mediaId,
    required Uint8List encrypted,
  }) async {
    if (encrypted.length <= _rawBinaryThresholdBytes) {
      final rawUri =
          Uri.parse('$_baseHttpUrl/messenger/media/upload-raw').replace(
        queryParameters: {
          'threadId': threadId,
          'scope': scope,
          'category': category,
          'mediaId': mediaId,
        },
      );
      final rawHeaders = {
        ..._headers(accountId),
        'Content-Type': 'application/octet-stream',
      };
      final uploadRes = await http
          .post(rawUri, headers: rawHeaders, body: encrypted)
          .timeout(const Duration(seconds: 60));
      if (uploadRes.statusCode != 200) {
        throw StateError(
            'Failed to upload encrypted media (${uploadRes.statusCode}).');
      }
      final upData = jsonDecode(uploadRes.body) as Map<String, dynamic>;
      final path = upData['mediaPath']?.toString() ?? '';
      if (upData['ok'] != true || path.isEmpty) {
        throw StateError('Media gateway did not accept upload.');
      }
      return path;
    }

    final oid = sha256.convert(encrypted).toString();
    final initRes = await http
        .post(
          Uri.parse('$_baseHttpUrl/messenger/media/lfs-init'),
          headers: _headers(accountId),
          body: jsonEncode({
            'threadId': threadId,
            'scope': scope,
            'category': category,
            'mediaId': mediaId,
            'oid': oid,
            'size': encrypted.length,
          }),
        )
        .timeout(const Duration(seconds: 30));
    if (initRes.statusCode != 200) {
      throw StateError(
          'Failed to initialize LFS upload (${initRes.statusCode}).');
    }
    final initData = jsonDecode(initRes.body) as Map<String, dynamic>;
    final mediaPath = initData['mediaPath']?.toString() ?? '';
    if (initData['ok'] != true || mediaPath.isEmpty) {
      throw StateError('LFS media gateway rejected upload initialization.');
    }

    final uploadUrl = initData['uploadUrl']?.toString() ?? '';
    if (uploadUrl.isNotEmpty) {
      final rawHeaders =
          (initData['uploadHeaders'] as Map<String, dynamic>?) ?? {};
      final putHeaders = <String, String>{};
      rawHeaders.forEach((k, v) => putHeaders[k] = v.toString());
      final putRes = await http
          .put(Uri.parse(uploadUrl), headers: putHeaders, body: encrypted)
          .timeout(const Duration(minutes: 10));
      if (putRes.statusCode < 200 || putRes.statusCode >= 300) {
        throw StateError('LFS storage PUT failed (${putRes.statusCode}).');
      }
    }

    final commitRes = await http
        .post(
          Uri.parse('$_baseHttpUrl/messenger/media/lfs-commit'),
          headers: _headers(accountId),
          body: jsonEncode({
            'mediaPath': mediaPath,
            'oid': oid,
            'size': encrypted.length,
            'mediaId': mediaId,
          }),
        )
        .timeout(const Duration(seconds: 30));
    if (commitRes.statusCode != 200) {
      throw StateError(
          'Failed to finalize LFS media (${commitRes.statusCode}).');
    }
    final commitData = jsonDecode(commitRes.body) as Map<String, dynamic>;
    if (commitData['ok'] != true) {
      throw StateError('LFS commit verification failed.');
    }
    return mediaPath;
  }

  Future<void> sendCloudFile({
    required ChatPeer peer,
    required CloudFile cloudFile,
    String? threadId,
    String caption = '',
    ChatReplyPreview? replyTo,
  }) async {
    final attachment = ChatAttachment(
      filename: cloudFile.filename,
      mimeType: cloudFile.mimeType,
      sizeBytes: cloudFile.size,
      cloudDownloadUrl: cloudFile.downloadUrl,
      durationMs: cloudFile.durationMs ??
          (cloudFile.duration != null ? cloudFile.duration! * 1000 : null),
    );
    await _sendStructuredMessage(
      peer: peer,
      threadId: threadId,
      msgType: ChatMessageType.cloudFile,
      body: caption.trim(),
      attachment: attachment,
      replyTo: replyTo,
    );
  }

  Future<void> forwardMessage({
    required ChatMessage source,
    required ChatPeer targetPeer,
    String? targetThreadId,
  }) async {
    final myId = AccountService.instance.account.cloudexId;
    final fromLabel = source.senderId == myId ? 'You' : source.senderId;
    await _sendStructuredMessage(
      peer: targetPeer,
      threadId: targetThreadId,
      msgType: source.msgType,
      body: source.body,
      attachment: source.attachment,
      poll: source.poll,
      checklist: source.checklist,
      contactCard: source.contactCard,
      forwardedFrom: source.forwardedFrom ?? fromLabel,
    );
  }

  Future<void> _sendStructuredMessage({
    required ChatPeer peer,
    String? threadId,
    required ChatMessageType msgType,
    required String body,
    ChatAttachment? attachment,
    ChatPollData? poll,
    ChatChecklistData? checklist,
    ChatContactCardData? contactCard,
    ChatReplyPreview? replyTo,
    String? forwardedFrom,
    bool viewOnce = false,
    bool silent = false,
  }) async {
    final account = AccountService.instance.account;
    if (!account.isSignedIn || account.cloudexId.isEmpty) return;

    final effectiveThreadId = (threadId != null && threadId.isNotEmpty)
        ? threadId
        : threadIdFor(account.cloudexId, peer.cloudexId);
    final effectiveRecipient = effectiveThreadId.startsWith('grp_')
        ? effectiveThreadId
        : (effectiveThreadId.startsWith('saved__')
            ? account.cloudexId
            : peer.cloudexId);
    final now = DateTime.now().millisecondsSinceEpoch;
    final msgId =
        'msg_${now}_${_outgoingMessageSequence++}_${account.cloudexId.hashCode.abs() % 9999}';

    final localMsg = ChatMessage(
      id: msgId,
      threadId: effectiveThreadId,
      senderId: account.cloudexId,
      recipientId: effectiveRecipient,
      msgType: msgType,
      body: body,
      attachment: attachment,
      poll: poll,
      checklist: checklist,
      contactCard: contactCard,
      replyTo: replyTo,
      forwardedFrom: forwardedFrom,
      status: 'sending',
      silent: silent,
      viewOnce: viewOnce,
      createdAtMs: now,
    );

    if (_threads.indexWhere((t) => t.threadId == effectiveThreadId) == -1) {
      _threads.insert(
        0,
        ChatThreadSummary(
          threadId: effectiveThreadId,
          peer: peer,
          updatedAtMs: now,
          lastMessage: localMsg,
        ),
      );
    }
    _ingestIncomingMessage(effectiveThreadId, localMsg);

    final mediaJson = localMsg.structuredMediaJson;
    final payload = jsonEncode({
      'id': msgId,
      'clientMessageId': msgId,
      'threadId': effectiveThreadId,
      'senderId': account.cloudexId,
      'senderName': account.displayName,
      'senderUsername': account.username,
      'recipientId': effectiveRecipient,
      'msgType': msgType.name,
      'body': body,
      if (mediaJson != null) 'media': mediaJson,
      if (replyTo != null) 'replyTo': replyTo.toJson(),
      if (forwardedFrom != null) 'forwardedFrom': forwardedFrom,
      'viewOnce': viewOnce,
      if (silent) 'silent': true,
    });
    await _enqueueOutboxEntry({
      'id': msgId,
      'threadId': effectiveThreadId,
      'payloadJson': payload,
      'queuedAtMs': now,
    });
    await BackendGatewayService.instance.ensureFreshIdToken();
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        final res = await http
            .post(
              Uri.parse('$_baseHttpUrl/messenger/messages/send'),
              headers: _headers(account.cloudexId),
              body: payload,
            )
            .timeout(const Duration(seconds: 15));
        if (res.statusCode == 200) {
          await _removeOutboxEntry(msgId);
          final data = jsonDecode(res.body) as Map<String, dynamic>;
          final rawSaved = data['message'] as Map<String, dynamic>?;
          if (rawSaved != null) {
            _ingestIncomingMessage(
                effectiveThreadId, ChatMessage.fromJson(rawSaved));
          }
          return;
        }
        if (res.statusCode >= 400 && res.statusCode < 500) {
          if (res.statusCode == 403 || res.statusCode == 404) {
            await _removeOutboxEntry(msgId);
          }
          break;
        }
      } catch (_) {
        if (attempt == 2) break;
      }
      await Future.delayed(Duration(milliseconds: 900 * (attempt + 1)));
    }
    _markMessageFailed(effectiveThreadId, msgId);
  }

  void _markMessageFailed(String threadId, String msgId) {
    final list = _messagesByThread[threadId];
    if (list == null) return;
    final idx = list.indexWhere((m) => m.id == msgId);
    if (idx != -1) {
      list[idx] = list[idx].copyWith(status: 'failed');
      notifyListeners();
    }
  }

  Future<bool> sendTextToThread({
    required String threadId,
    required String body,
  }) async {
    final thread = threadById(threadId);
    if (thread == null || body.trim().isEmpty) return false;
    await _sendStructuredMessage(
      peer: thread.peer,
      threadId: threadId,
      msgType: ChatMessageType.text,
      body: body.trim(),
    );
    final list = _messagesByThread[threadId];
    if (list == null || list.isEmpty) return false;
    return list.last.status != 'failed';
  }

  Future<bool> retryFailedMessage(String threadId, String messageId) async {
    final account = AccountService.instance.account;
    if (!account.isSignedIn || account.cloudexId.isEmpty) return false;
    final list = _messagesByThread[threadId];
    if (list == null) return false;
    final idx = list.indexWhere((m) => m.id == messageId);
    if (idx == -1) return false;
    final msg = list[idx];
    if (msg.status != 'failed') return true;

    list[idx] = msg.copyWith(status: 'sending');
    notifyListeners();

    try {
      final res = await http
          .post(
            Uri.parse('$_baseHttpUrl/messenger/messages/send'),
            headers: _headers(account.cloudexId),
            body: jsonEncode({
              'id': msg.id,
              'threadId': threadId,
              'senderId': account.cloudexId,
              'senderName': account.displayName,
              'senderUsername': account.username,
              'recipientId': msg.recipientId,
              'msgType': msg.msgType.name,
              'body': msg.body,
              if (msg.structuredMediaJson != null)
                'media': msg.structuredMediaJson,
              if (msg.replyTo != null) 'replyTo': msg.replyTo!.toJson(),
              if (msg.forwardedFrom != null) 'forwardedFrom': msg.forwardedFrom,
              'viewOnce': msg.viewOnce,
              if (msg.silent) 'silent': true,
            }),
          )
          .timeout(const Duration(seconds: 15));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final rawSaved = data['message'] as Map<String, dynamic>?;
        if (rawSaved != null) {
          _ingestIncomingMessage(threadId, ChatMessage.fromJson(rawSaved));
          return true;
        }
      }
      _markMessageFailed(threadId, messageId);
      return false;
    } catch (_) {
      _markMessageFailed(threadId, messageId);
      return false;
    }
  }

  Future<Map<String, dynamic>?> createResourceGrant({
    required String fileId,
    required String fileName,
    required String scope,
    required String targetId,
    String permission = 'view',
    int expiresInHours = 168,
  }) async {
    final account = AccountService.instance.account;
    if (!account.isSignedIn || account.cloudexId.isEmpty) return null;
    try {
      final res = await http
          .post(
            Uri.parse('$_baseHttpUrl/messenger/grants/create'),
            headers: _headers(account.cloudexId),
            body: jsonEncode({
              'ownerId': account.cloudexId,
              'fileId': fileId,
              'fileName': fileName,
              'scope': scope,
              'targetId': targetId,
              'permission': permission,
              'expiresInHours': expiresInHours,
            }),
          )
          .timeout(const Duration(seconds: 12));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        if (data['ok'] == true && data['grant'] is Map) {
          return Map<String, dynamic>.from(data['grant'] as Map);
        }
      }
    } catch (_) {}
    return null;
  }

  Future<bool> revokeResourceGrant(String grantId) async {
    final account = AccountService.instance.account;
    if (!account.isSignedIn || account.cloudexId.isEmpty) return false;
    try {
      final res = await http
          .post(
            Uri.parse('$_baseHttpUrl/messenger/grants/revoke'),
            headers: _headers(account.cloudexId),
            body: jsonEncode({
              'ownerId': account.cloudexId,
              'grantId': grantId,
            }),
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        return data['ok'] == true;
      }
    } catch (_) {}
    return false;
  }

  Future<File> downloadAndDecryptAttachment(ChatAttachment attachment) async {
    final tempDir = await getTemporaryDirectory();
    final mediaDir = Directory('${tempDir.path}/messenger_media');
    if (!await mediaDir.exists()) {
      await mediaDir.create(recursive: true);
    }
    final safeName =
        attachment.filename.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final prefix =
        attachment.associatedData ?? attachment.filename.hashCode.toString();
    final cachedFile = File('${mediaDir.path}/${prefix}_$safeName');
    if (await cachedFile.exists() && await cachedFile.length() > 0) {
      return cachedFile;
    }

    if (attachment.cloudDownloadUrl != null &&
        attachment.cloudDownloadUrl!.isNotEmpty) {
      final res = await http
          .get(Uri.parse(attachment.cloudDownloadUrl!))
          .timeout(const Duration(seconds: 60));
      if (res.statusCode != 200) {
        throw StateError(
            'Failed to download CloudeX file (${res.statusCode}).');
      }
      await cachedFile.writeAsBytes(res.bodyBytes, flush: true);
      return cachedFile;
    }

    if (attachment.mediaPath == null ||
        attachment.encryptionKeyBase64 == null) {
      throw StateError('Missing attachment decryption metadata.');
    }

    final myId = AccountService.instance.account.cloudexId;
    final uri = Uri.parse('$_baseHttpUrl/messenger/media/download').replace(
      queryParameters: {'path': attachment.mediaPath!},
    );
    final res = await http
        .get(uri, headers: _headers(myId))
        .timeout(const Duration(minutes: 5));
    if (res.statusCode != 200 || res.bodyBytes.isEmpty) {
      throw StateError('Media missing or expired (${res.statusCode}).');
    }

    final keyBytes = base64Decode(attachment.encryptionKeyBase64!);
    final decrypted = VaultCryptoService.decryptBytes(
      envelope: res.bodyBytes,
      key: keyBytes,
      associatedData: attachment.associatedData != null
          ? utf8.encode(attachment.associatedData!)
          : null,
    );

    // Check if this is a chunked media manifest (> 16 MB unlimited transfer)
    if (decrypted.length < 65536 &&
        decrypted.isNotEmpty &&
        decrypted.first == 0x7b) {
      try {
        final decoded = jsonDecode(utf8.decode(decrypted));
        if (decoded is Map &&
            decoded['cloudexChunkedMedia'] == true &&
            decoded['parts'] is List) {
          final parts =
              (decoded['parts'] as List).map((e) => e.toString()).toList();
          final sink = cachedFile.openWrite();
          try {
            for (int i = 0; i < parts.length; i++) {
              final partUri =
                  Uri.parse('$_baseHttpUrl/messenger/media/download').replace(
                queryParameters: {'path': parts[i]},
              );
              final partRes = await http
                  .get(partUri, headers: _headers(myId))
                  .timeout(const Duration(minutes: 10));
              if (partRes.statusCode != 200 || partRes.bodyBytes.isEmpty) {
                throw StateError(
                    'Missing media part $i (${partRes.statusCode}).');
              }
              final partPlain = VaultCryptoService.decryptBytes(
                envelope: partRes.bodyBytes,
                key: keyBytes,
                associatedData: attachment.associatedData != null
                    ? utf8.encode('${attachment.associatedData}_p$i')
                    : null,
              );
              sink.add(partPlain);
            }
          } finally {
            await sink.close();
          }
          return cachedFile;
        }
      } catch (e) {
        if (e is StateError) rethrow;
      }
    }

    await cachedFile.writeAsBytes(decrypted, flush: true);
    return cachedFile;
  }

  Future<void> editMessage({
    required String threadId,
    required String messageId,
    required String newText,
  }) async {
    final myId = AccountService.instance.account.cloudexId;
    final list = _messagesByThread[threadId];
    if (list != null) {
      final idx = list.indexWhere((m) => m.id == messageId);
      if (idx != -1) {
        list[idx] = list[idx].copyWith(body: newText, edited: true);
        _refreshThreadLastMessage(threadId);
        notifyListeners();
      }
    }
    try {
      await http.post(
        Uri.parse('$_baseHttpUrl/messenger/messages/edit'),
        headers: _headers(myId),
        body: jsonEncode({
          'messageId': messageId,
          'userId': myId,
          'body': newText,
        }),
      );
    } catch (_) {}
  }

  Future<void> toggleReaction({
    required String threadId,
    required String messageId,
    required String emoji,
  }) async {
    final myId = AccountService.instance.account.cloudexId;
    final list = _messagesByThread[threadId];
    if (list != null) {
      final idx = list.indexWhere((m) => m.id == messageId);
      if (idx != -1) {
        final next = Map<String, List<String>>.from(
          list[idx].reactions.map((k, v) => MapEntry(k, List<String>.from(v))),
        );
        final arr = next[emoji] ?? <String>[];
        if (arr.contains(myId)) {
          arr.remove(myId);
        } else {
          arr.add(myId);
        }
        if (arr.isEmpty) {
          next.remove(emoji);
        } else {
          next[emoji] = arr;
        }
        list[idx] = list[idx].copyWith(reactions: next);
        notifyListeners();
      }
    }
    try {
      await http.post(
        Uri.parse('$_baseHttpUrl/messenger/messages/react'),
        headers: _headers(myId),
        body: jsonEncode({
          'messageId': messageId,
          'userId': myId,
          'emoji': emoji,
        }),
      );
    } catch (_) {}
  }

  Future<void> togglePinMessage({
    required String threadId,
    required String messageId,
  }) async {
    final myId = AccountService.instance.account.cloudexId;
    final list = _messagesByThread[threadId];
    if (list != null) {
      final idx = list.indexWhere((m) => m.id == messageId);
      if (idx != -1) {
        list[idx] = list[idx].copyWith(pinned: !list[idx].pinned);
        notifyListeners();
      }
    }
    try {
      await http.post(
        Uri.parse('$_baseHttpUrl/messenger/messages/pin'),
        headers: _headers(myId),
        body: jsonEncode({'messageId': messageId, 'userId': myId}),
      );
    } catch (_) {}
  }

  Future<void> deleteMessage({
    required String threadId,
    required String messageId,
    required bool forEveryone,
  }) async {
    final myId = AccountService.instance.account.cloudexId;
    _handleMessageDeleted(threadId, messageId, forEveryone ? 'everyone' : 'me');
    try {
      await http.post(
        Uri.parse('$_baseHttpUrl/messenger/messages/delete'),
        headers: _headers(myId),
        body: jsonEncode({
          'messageId': messageId,
          'userId': myId,
          'mode': forEveryone ? 'everyone' : 'me',
        }),
      );
    } catch (_) {}
  }

  Future<void> setVanishTimer({
    required String threadId,
    required VanishModeOption option,
  }) async {
    final account = AccountService.instance.account;
    final idx = _threads.indexWhere((t) => t.threadId == threadId);
    if (idx != -1) {
      _threads[idx] = _threads[idx].copyWith(vanishSeconds: option.seconds);
      notifyListeners();
    }
    try {
      await http.post(
        Uri.parse('$_baseHttpUrl/messenger/threads/vanish'),
        headers: _headers(account.cloudexId),
        body: jsonEncode({
          'threadId': threadId,
          'userId': account.cloudexId,
          'userName': account.displayName,
          'vanishSeconds': option.seconds,
        }),
      );
    } catch (_) {}
  }

  Future<void> clearThread(String threadId) async {
    final myId = AccountService.instance.account.cloudexId;
    _messagesByThread[threadId]?.clear();
    _refreshThreadLastMessage(threadId);
    await _saveThreadCache(threadId);
    notifyListeners();
    try {
      await http.post(
        Uri.parse('$_baseHttpUrl/messenger/threads/clear'),
        headers: _headers(myId),
        body: jsonEncode({'threadId': threadId, 'userId': myId}),
      );
    } catch (_) {}
  }

  void sendTyping({
    required String threadId,
    required String peerId,
    required bool isTyping,
  }) {
    final myId = _connectedUserId;
    if (myId == null || myId.isEmpty) return;
    if (_wsConnected && _wsChannel != null) {
      try {
        _wsChannel!.sink.add(
          jsonEncode({
            'type': 'typing',
            'threadId': threadId,
            'peerId': peerId,
            'isTyping': isTyping,
          }),
        );
        return;
      } catch (_) {}
    }
    unawaited(
      http.post(
        Uri.parse('$_baseHttpUrl/messenger/typing'),
        headers: _headers(myId),
        body: jsonEncode({
          'threadId': threadId,
          'userId': myId,
          'peerId': peerId,
          'isTyping': isTyping,
        }),
      ),
    );
  }

  // Native Voice Recording & Call Permissions
  Future<bool> requestCallPermissions({bool video = false}) async {
    if (kIsWeb || !Platform.isAndroid) return true;
    try {
      final ok = await _nativeChannel.invokeMethod<bool>(
        'requestCallPermissions',
        {'video': video},
      );
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> startVoiceRecording() async {
    if (kIsWeb || !Platform.isAndroid) return false;
    final permitted = await requestCallPermissions(video: false);
    if (!permitted) return false;
    try {
      final res = await _nativeChannel
          .invokeMapMethod<String, dynamic>('startVoiceRecord');
      return res?['ok'] == true;
    } catch (_) {
      return false;
    }
  }

  Future<Map<String, dynamic>?> stopVoiceRecording() async {
    if (kIsWeb || !Platform.isAndroid) return null;
    try {
      final res = await _nativeChannel
          .invokeMapMethod<String, dynamic>('stopVoiceRecord');
      if (res != null && res['ok'] == true) {
        return res;
      }
    } catch (_) {}
    return null;
  }

  Future<void> cancelVoiceRecording() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _nativeChannel.invokeMethod('cancelVoiceRecord');
    } catch (_) {}
  }

  Future<double> getVoiceAmplitude() async {
    if (kIsWeb || !Platform.isAndroid) return 0.0;
    try {
      final amp =
          await _nativeChannel.invokeMethod<double>('getVoiceAmplitude');
      return amp ?? 0.0;
    } catch (_) {
      return 0.0;
    }
  }

  // WebRTC Call Signaling HTTP + WS Relay
  Future<bool> sendCallStart({
    required String callId,
    required ChatPeer peer,
    required String callType,
    required Map<String, dynamic> offer,
  }) async {
    final account = AccountService.instance.account;
    try {
      final res = await http
          .post(
            Uri.parse('$_baseHttpUrl/messenger/calls/start'),
            headers: _headers(account.cloudexId),
            body: jsonEncode({
              'callId': callId,
              'callerId': account.cloudexId,
              'callerName': account.displayName,
              'calleeId': peer.cloudexId,
              'calleeName': peer.displayName,
              'callType': callType,
              'offer': offer,
            }),
          )
          .timeout(const Duration(seconds: 12));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  Future<List<Map<String, dynamic>>> sendCallAnswer({
    required String callId,
    required Map<String, dynamic> answer,
  }) async {
    final myId = AccountService.instance.account.cloudexId;
    try {
      final res = await http
          .post(
            Uri.parse('$_baseHttpUrl/messenger/calls/answer'),
            headers: _headers(myId),
            body: jsonEncode({
              'callId': callId,
              'calleeId': myId,
              'answer': answer,
            }),
          )
          .timeout(const Duration(seconds: 12));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final rawIce = data['callerIce'] as List<dynamic>? ?? const [];
        return rawIce.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      }
    } catch (_) {}
    return [];
  }

  void sendCallIce({
    required String callId,
    required String toId,
    required Map<String, dynamic> candidate,
  }) {
    final myId = AccountService.instance.account.cloudexId;
    if (_wsConnected && _wsChannel != null) {
      try {
        _wsChannel!.sink.add(
          jsonEncode({
            'type': 'call_ice',
            'callId': callId,
            'toId': toId,
            'candidate': candidate,
          }),
        );
        return;
      } catch (_) {}
    }
    unawaited(
      http.post(
        Uri.parse('$_baseHttpUrl/messenger/calls/ice'),
        headers: _headers(myId),
        body: jsonEncode({
          'callId': callId,
          'fromId': myId,
          'candidate': candidate,
        }),
      ),
    );
  }

  Future<Map<String, dynamic>?> fetchCallState(String callId) async {
    final myId = AccountService.instance.account.cloudexId;
    try {
      final uri = Uri.parse('$_baseHttpUrl/messenger/calls/state').replace(
        queryParameters: {'callId': callId},
      );
      final res = await http
          .get(uri, headers: _headers(myId))
          .timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        return jsonDecode(res.body) as Map<String, dynamic>;
      }
    } catch (_) {}
    return null;
  }

  Future<void> sendCallEnd({
    required String callId,
    required String reason,
    int durationSec = 0,
  }) async {
    clearIncomingCall(callId);
    final myId = AccountService.instance.account.cloudexId;
    try {
      await http
          .post(
            Uri.parse('$_baseHttpUrl/messenger/calls/end'),
            headers: _headers(myId),
            body: jsonEncode({
              'callId': callId,
              'userId': myId,
              'reason': reason,
              'durationSec': durationSec,
            }),
          )
          .timeout(const Duration(seconds: 10));
      unawaited(bootstrap(quiet: true));
    } catch (_) {}
  }

  Future<void> _loadLocalCache(String userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final rawSettings = prefs.getString('bytex_msg_prefs_$userId');
      if (rawSettings != null && rawSettings.isNotEmpty) {
        final decoded = jsonDecode(rawSettings);
        if (decoded is Map) {
          _preferences = MessengerPreferences.fromJson(
            Map<String, dynamic>.from(decoded),
          );
        }
      }
      final rawThreads = prefs.getString('bytex_msg_threads_$userId');
      if (rawThreads != null && rawThreads.isNotEmpty) {
        final decoded = jsonDecode(rawThreads) as List<dynamic>;
        _threads
          ..clear()
          ..addAll(
            decoded.map(
              (e) => ChatThreadSummary.fromJson(
                  Map<String, dynamic>.from(e as Map)),
            ),
          );
        _sortThreads();
        for (final t in _threads) {
          final rawMsgs =
              prefs.getString('bytex_msg_items_${userId}_${t.threadId}');
          if (rawMsgs != null && rawMsgs.isNotEmpty) {
            final msgList = jsonDecode(rawMsgs) as List<dynamic>;
            _messagesByThread[t.threadId] = msgList
                .map((e) =>
                    ChatMessage.fromJson(Map<String, dynamic>.from(e as Map)))
                .toList();
          }
        }
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> _savePreferencesCache() async {
    final userId =
        _connectedUserId ?? AccountService.instance.account.cloudexId;
    if (userId.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'bytex_msg_prefs_$userId',
        jsonEncode(_preferences.toJson()),
      );
    } catch (_) {}
  }

  Future<void> _saveThreadsListCache() async {
    final userId = _connectedUserId;
    if (userId == null || userId.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'bytex_msg_threads_$userId',
        jsonEncode(_threads.map((t) => t.toJson()).toList()),
      );
    } catch (_) {}
  }

  Future<void> _saveThreadCache(String threadId) async {
    final userId = _connectedUserId;
    if (userId == null || userId.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = _messagesByThread[threadId] ?? const [];
      final trimmed = list.length > 60 ? list.sublist(list.length - 60) : list;
      await prefs.setString(
        'bytex_msg_items_${userId}_$threadId',
        jsonEncode(trimmed.map((m) => m.toJson()).toList()),
      );
      await _saveThreadsListCache();
    } catch (_) {}
  }

  /// Appends a local bot response message directly into [threadId] and updates
  /// the thread summary so users can chat live with their custom bots.
  Future<void> injectLocalBotMessage({
    required String threadId,
    required ChatPeer botPeer,
    required ChatMessage message,
  }) async {
    final list = _messagesByThread.putIfAbsent(threadId, () => <ChatMessage>[]);
    list.add(message);
    final idx = _threads.indexWhere((t) => t.threadId == threadId);
    final summary = ChatThreadSummary(
      threadId: threadId,
      peer: botPeer,
      lastMessage: message,
      updatedAtMs: message.createdAtMs,
      unreadCount: 0,
    );
    if (idx >= 0) {
      _threads[idx] = summary;
    } else {
      _threads.insert(0, summary);
    }
    notifyListeners();
    await _saveThreadCache(threadId);
  }

  Future<String?> createGroupChat({
    required String name,
    required List<String> memberIds,
    String avatarColor = '#0A6CFF',
    String? localAvatarPath,
  }) async {
    final account = AccountService.instance.account;
    final cleanName = name.trim();
    if (!account.isSignedIn || account.cloudexId.isEmpty || cleanName.isEmpty) {
      return null;
    }

    try {
      final res = await http
          .post(
            Uri.parse('$_baseHttpUrl/messenger/groups/create'),
            headers: _headers(account.cloudexId),
            body: jsonEncode({
              'creatorId': account.cloudexId,
              'creatorName': account.displayName,
              'name': cleanName,
              'memberIds': memberIds,
              'avatarColor': avatarColor,
            }),
          )
          .timeout(const Duration(seconds: 12));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        if (data['ok'] == true) {
          final boot = data['bootstrap'] as Map<String, dynamic>?;
          if (boot != null) await _applyBootstrapData(boot);
          final tid = data['threadId']?.toString();
          if (tid != null &&
              localAvatarPath != null &&
              localAvatarPath.isNotEmpty) {
            await setGroupAvatarPath(tid, localAvatarPath);
          }
          return tid;
        }
      }
    } catch (_) {}

    // Offline/test-friendly local fallback
    final now = DateTime.now().millisecondsSinceEpoch;
    final threadId = 'grp_${now}_local';
    final members = <GroupMemberInfo>[
      GroupMemberInfo(
        cloudexId: account.cloudexId,
        username: account.username,
        displayName: account.displayName,
        online: true,
        role: 'admin',
        joinedAtMs: now,
      ),
      for (final fid in memberIds)
        () {
          final c = FriendsSharingService.instance.acceptedFriends
              .where((x) => x.cloudexId == fid)
              .firstOrNull;
          return GroupMemberInfo(
            cloudexId: fid,
            username: c?.username ?? fid,
            displayName: c?.displayName ?? fid,
            online: c?.isOnline ?? false,
            role: 'member',
            joinedAtMs: now,
          );
        }(),
    ];
    _threads.insert(
      0,
      ChatThreadSummary(
        threadId: threadId,
        peer: ChatPeer(
          cloudexId: threadId,
          username: threadId,
          displayName: cleanName,
          online: true,
        ),
        isGroup: true,
        groupName: cleanName,
        avatarColor: avatarColor,
        members: members,
        updatedAtMs: now,
      ),
    );
    if (localAvatarPath != null && localAvatarPath.isNotEmpty) {
      await setGroupAvatarPath(threadId, localAvatarPath);
    }
    _sortThreads();
    unawaited(_saveThreadsListCache());
    notifyListeners();
    return threadId;
  }

  Future<bool> updateGroupChat({
    required String threadId,
    required String action,
    String? name,
    String? targetUserId,
    bool? isAdmin,
  }) async {
    final account = AccountService.instance.account;
    if (account.cloudexId.isEmpty) return false;
    try {
      final res = await http
          .post(
            Uri.parse('$_baseHttpUrl/messenger/groups/update'),
            headers: _headers(account.cloudexId),
            body: jsonEncode({
              'threadId': threadId,
              'userId': account.cloudexId,
              'userName': account.displayName,
              'action': action,
              if (name != null) 'name': name,
              if (targetUserId != null) 'targetUserId': targetUserId,
              if (isAdmin != null) 'isAdmin': isAdmin,
            }),
          )
          .timeout(const Duration(seconds: 12));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        if (data['ok'] == true) {
          final boot = data['bootstrap'] as Map<String, dynamic>?;
          if (boot != null) await _applyBootstrapData(boot);
          return true;
        }
      }
    } catch (_) {}

    final idx = _threads.indexWhere((t) => t.threadId == threadId);
    if (idx == -1) return false;
    final cur = _threads[idx];
    if (action == 'rename' && name != null && name.trim().isNotEmpty) {
      _threads[idx] = cur.copyWith(
        groupName: name.trim(),
        peer: cur.peer.copyWith(displayName: name.trim()),
      );
    } else if (action == 'leave') {
      _threads.removeAt(idx);
    }
    notifyListeners();
    return true;
  }

  Future<void> updateThreadPrefs({
    required String threadId,
    bool? pinned,
    bool? archived,
    bool? muted,
    bool? markedUnread,
    bool? locked,
  }) async {
    final idx = _threads.indexWhere((t) => t.threadId == threadId);
    if (idx != -1) {
      final cur = _threads[idx];
      _threads[idx] = cur.copyWith(
        isPinned: pinned ?? cur.isPinned,
        isArchived: archived ?? cur.isArchived,
        isMuted: muted ?? cur.isMuted,
        markedUnread: markedUnread ?? cur.markedUnread,
        isLocked: locked ?? cur.isLocked,
      );
      _sortThreads();
      unawaited(_saveThreadsListCache());
      notifyListeners();
    }

    final myId = AccountService.instance.account.cloudexId;
    if (myId.isEmpty) return;
    try {
      await http
          .post(
            Uri.parse('$_baseHttpUrl/messenger/threads/prefs'),
            headers: _headers(myId),
            body: jsonEncode({
              'userId': myId,
              'threadId': threadId,
              if (pinned != null) 'pinned': pinned,
              if (archived != null) 'archived': archived,
              if (muted != null) 'muted': muted,
              if (markedUnread != null) 'markedUnread': markedUnread,
              if (locked != null) 'locked': locked,
            }),
          )
          .timeout(const Duration(seconds: 10));
    } catch (_) {}
  }

  Future<void> updatePreferences(MessengerPreferences nextPrefs) async {
    _preferences = nextPrefs;
    await _savePreferencesCache();
    notifyListeners();

    final myId = AccountService.instance.account.cloudexId;
    if (myId.isEmpty) return;
    try {
      await http
          .post(
            Uri.parse('$_baseHttpUrl/messenger/settings/update'),
            headers: _headers(myId),
            body: jsonEncode({
              'userId': myId,
              ...nextPrefs.toJson(),
            }),
          )
          .timeout(const Duration(seconds: 10));
    } catch (_) {}
  }

  Future<SmartInviteLink?> createSmartInvite({
    required String kind,
    String? targetId,
    String? title,
    Map<String, dynamic>? payload,
    int expiresInHours = 168,
  }) async {
    final account = AccountService.instance.account;
    if (account.cloudexId.isEmpty) return null;
    try {
      final res = await http
          .post(
            Uri.parse('$_baseHttpUrl/messenger/invites/create'),
            headers: _headers(account.cloudexId),
            body: jsonEncode({
              'creatorId': account.cloudexId,
              'creatorName': account.displayName,
              'kind': kind,
              'targetId': targetId ?? account.cloudexId,
              'title': title ?? '',
              'payload': payload ?? const <String, dynamic>{},
              'expiresInHours': expiresInHours,
            }),
          )
          .timeout(const Duration(seconds: 12));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        if (data['ok'] == true && data['invite'] is Map) {
          final inv = SmartInviteLink.fromJson(
            Map<String, dynamic>.from(data['invite'] as Map),
          );
          _invites.removeWhere((i) => i.code == inv.code);
          _invites.insert(0, inv);
          notifyListeners();
          return inv;
        }
      }
    } catch (_) {}
    return null;
  }

  Future<Map<String, dynamic>> redeemSmartInvite(String rawCodeOrUrl) async {
    final account = AccountService.instance.account;
    if (!account.isSignedIn || account.cloudexId.isEmpty) {
      return {'ok': false, 'error': 'Sign in with CloudeX ID first.'};
    }
    try {
      final res = await http
          .post(
            Uri.parse('$_baseHttpUrl/messenger/invites/redeem'),
            headers: _headers(account.cloudexId),
            body: jsonEncode({
              'code': rawCodeOrUrl.trim(),
              'userId': account.cloudexId,
              'displayName': account.displayName,
              'username': account.username,
            }),
          )
          .timeout(const Duration(seconds: 12));
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      if (res.statusCode == 200 && data['ok'] == true) {
        final boot = data['bootstrap'] as Map<String, dynamic>?;
        if (boot != null) await _applyBootstrapData(boot);
        return data;
      }
      return {
        'ok': false,
        'error': data['error']?.toString() ?? 'Could not redeem invite link.',
      };
    } catch (e) {
      return {'ok': false, 'error': e.toString()};
    }
  }

  Future<List<GlobalMessageSearchHit>> searchMessagesGlobal(
      String query) async {
    final clean = query.trim();
    if (clean.isEmpty) return const [];
    final lower = clean.toLowerCase();
    final hits = <GlobalMessageSearchHit>[];
    final seenIds = <String>{};

    // Instant local hits first
    for (final entry in _messagesByThread.entries) {
      final thread = threadById(entry.key);
      for (final msg in entry.value.reversed) {
        if (msg.deletedForEveryone || msg.msgType == ChatMessageType.system) {
          continue;
        }
        final haystack =
            '${msg.body} ${msg.attachment?.filename ?? ''}'.toLowerCase();
        if (haystack.contains(lower) && seenIds.add(msg.id)) {
          hits.add(
            GlobalMessageSearchHit(
              threadId: entry.key,
              senderName:
                  resolveSenderDisplayName(msg.senderId, thread: thread),
              message: msg,
            ),
          );
        }
      }
    }

    final myId = AccountService.instance.account.cloudexId;
    if (myId.isNotEmpty) {
      try {
        final uri = Uri.parse('$_baseHttpUrl/messenger/messages/search')
            .replace(queryParameters: {'userId': myId, 'q': clean});
        final res = await http
            .get(uri, headers: _headers(myId))
            .timeout(const Duration(seconds: 8));
        if (res.statusCode == 200) {
          final data = jsonDecode(res.body) as Map<String, dynamic>;
          final remoteHits = data['hits'] as List<dynamic>? ?? const [];
          for (final item in remoteHits.whereType<Map>()) {
            final parsed = GlobalMessageSearchHit.fromJson(
                Map<String, dynamic>.from(item));
            if (seenIds.add(parsed.message.id)) {
              hits.add(parsed);
            }
          }
        }
      } catch (_) {}
    }

    hits.sort((a, b) => b.message.createdAtMs.compareTo(a.message.createdAtMs));
    return hits.take(40).toList();
  }

  List<SharedMediaEntry> collectSharedItems({String? threadId}) {
    final urlRegex = RegExp(r'https?://[^\s]+', caseSensitive: false);
    final items = <SharedMediaEntry>[];
    final entries = threadId != null
        ? [
            MapEntry(
                threadId, _messagesByThread[threadId] ?? const <ChatMessage>[])
          ]
        : _messagesByThread.entries;

    for (final entry in entries) {
      final thread = threadById(entry.key);
      for (final msg in entry.value) {
        if (msg.deletedForEveryone || msg.msgType == ChatMessageType.system) {
          continue;
        }
        final senderName =
            resolveSenderDisplayName(msg.senderId, thread: thread);
        if (msg.msgType == ChatMessageType.cloudFile &&
            msg.attachment != null) {
          items.add(
            SharedMediaEntry(
              id: 'cf_${msg.id}',
              threadId: entry.key,
              kind: SharedMediaKind.cloudFile,
              title: msg.attachment!.filename,
              subtitle: thread?.displayTitle ?? senderName,
              senderName: senderName,
              timestampMs: msg.createdAtMs,
              url: msg.attachment!.cloudDownloadUrl,
              sizeBytes: msg.attachment!.sizeBytes,
              message: msg,
            ),
          );
        } else if (msg.attachment != null &&
            (msg.msgType == ChatMessageType.image ||
                msg.msgType == ChatMessageType.video ||
                msg.msgType == ChatMessageType.audio ||
                msg.msgType == ChatMessageType.voiceNote ||
                msg.msgType == ChatMessageType.file)) {
          items.add(
            SharedMediaEntry(
              id: 'med_${msg.id}',
              threadId: entry.key,
              kind: SharedMediaKind.media,
              title: msg.attachment!.filename,
              subtitle: thread?.displayTitle ?? senderName,
              senderName: senderName,
              timestampMs: msg.createdAtMs,
              sizeBytes: msg.attachment!.sizeBytes,
              message: msg,
            ),
          );
        }
        final match = urlRegex.firstMatch(msg.body);
        if (match != null) {
          final url = match.group(0)!;
          final host = Uri.tryParse(url)?.host ?? url;
          items.add(
            SharedMediaEntry(
              id: 'lnk_${msg.id}',
              threadId: entry.key,
              kind: SharedMediaKind.link,
              title: host.isNotEmpty ? host : url,
              subtitle: url,
              senderName: senderName,
              timestampMs: msg.createdAtMs,
              url: url,
              message: msg,
            ),
          );
        }
      }
    }
    items.sort((a, b) => b.timestampMs.compareTo(a.timestampMs));
    return items;
  }

  String resolveSenderDisplayName(String senderId,
      {ChatThreadSummary? thread}) {
    final myId = AccountService.instance.account.cloudexId;
    if (senderId == myId && myId.isNotEmpty) return 'You';
    if (thread != null) {
      for (final m in thread.members) {
        if (m.cloudexId == senderId) return m.displayName;
      }
      if (!thread.isGroup && thread.peer.cloudexId == senderId) {
        return thread.peer.displayName;
      }
    }
    for (final c in FriendsSharingService.instance.acceptedFriends) {
      if (c.cloudexId == senderId) return c.displayName;
    }
    return senderId;
  }

  Future<List<Map<String, dynamic>>> fetchLinkedDevices() async {
    final account = AccountService.instance.account;
    if (!account.isSignedIn || account.cloudexId.isEmpty) return const [];
    try {
      final res = await http
          .get(
            Uri.parse(
                '$_baseHttpUrl/messenger/devices/list?userId=${Uri.encodeComponent(account.cloudexId)}'),
            headers: _headers(account.cloudexId),
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final raw = data['devices'] as List<dynamic>? ?? const [];
        return raw
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  Future<List<Map<String, dynamic>>> pairLinkedDevice({
    required String pairCode,
    String deviceName = 'CloudeX Web Portal',
    String platform = 'web',
  }) async {
    final account = AccountService.instance.account;
    if (!account.isSignedIn || account.cloudexId.isEmpty) return const [];
    try {
      final res = await http
          .post(
            Uri.parse('$_baseHttpUrl/messenger/devices/pair'),
            headers: _headers(account.cloudexId),
            body: jsonEncode({
              'userId': account.cloudexId,
              'pairCode': pairCode.trim().toUpperCase(),
              'deviceName': deviceName,
              'platform': platform,
            }),
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final raw = data['devices'] as List<dynamic>? ?? const [];
        return raw
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  Future<List<Map<String, dynamic>>> revokeLinkedDevice(String deviceId) async {
    final account = AccountService.instance.account;
    if (!account.isSignedIn || account.cloudexId.isEmpty) return const [];
    try {
      final res = await http
          .post(
            Uri.parse('$_baseHttpUrl/messenger/devices/revoke'),
            headers: _headers(account.cloudexId),
            body: jsonEncode({
              'userId': account.cloudexId,
              'deviceId': deviceId,
            }),
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final raw = data['devices'] as List<dynamic>? ?? const [];
        return raw
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  Future<Map<String, dynamic>?> fetchOrProvisionVirtualNumber() async {
    final account = AccountService.instance.account;
    if (account.cloudexId.isEmpty) return null;
    try {
      final res = await http
          .get(
            Uri.parse(
                '$_baseHttpUrl/messenger/virtual-number/get?userId=${Uri.encodeComponent(account.cloudexId)}'),
            headers: _headers(account.cloudexId),
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        if (data['ok'] == true && data['virtualNumber'] is Map) {
          return Map<String, dynamic>.from(data['virtualNumber'] as Map);
        }
      }
    } catch (_) {}
    return null;
  }

  Future<Map<String, dynamic>?> rotateVirtualNumber() async {
    final account = AccountService.instance.account;
    if (account.cloudexId.isEmpty) return null;
    try {
      final res = await http
          .post(
            Uri.parse('$_baseHttpUrl/messenger/virtual-number/rotate'),
            headers: _headers(account.cloudexId),
            body: jsonEncode({'userId': account.cloudexId}),
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        if (data['ok'] == true && data['virtualNumber'] is Map) {
          return Map<String, dynamic>.from(data['virtualNumber'] as Map);
        }
      }
    } catch (_) {}
    return null;
  }

  Future<Map<String, dynamic>?> updateVirtualNumberSettings({
    bool? quietMode,
    bool? allowUnknown,
  }) async {
    final account = AccountService.instance.account;
    if (account.cloudexId.isEmpty) return null;
    try {
      final res = await http
          .post(
            Uri.parse('$_baseHttpUrl/messenger/virtual-number/settings'),
            headers: _headers(account.cloudexId),
            body: jsonEncode({
              'userId': account.cloudexId,
              if (quietMode != null) 'quietMode': quietMode,
              if (allowUnknown != null) 'allowUnknown': allowUnknown,
            }),
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        if (data['ok'] == true && data['virtualNumber'] is Map) {
          return Map<String, dynamic>.from(data['virtualNumber'] as Map);
        }
      }
    } catch (_) {}
    return null;
  }

  /// Resolves a CloudeX virtual number into public alias profile details
  /// so deep links (`cloudex://call?number=...`) or Phone Dialler Recents
  /// can place a free internet call without exposing real phone numbers.
  Future<Map<String, dynamic>?> lookupVirtualNumber(String number) async {
    final clean = number.replaceAll(RegExp(r'[^0-9+]'), '');
    if (clean.isEmpty) return null;
    try {
      final account = AccountService.instance.account;
      final res = await http
          .get(
            Uri.parse(
                '$_baseHttpUrl/messenger/virtual-number/lookup?number=${Uri.encodeComponent(clean)}'),
            headers: _headers(account.cloudexId),
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        if (data['ok'] == true && data['target'] is Map) {
          return Map<String, dynamic>.from(data['target'] as Map);
        }
      }
    } catch (_) {}
    return null;
  }

  void disconnect({bool clearData = false}) {
    _pingTimer?.cancel();
    _reconnectTimer?.cancel();
    _pollTimer?.cancel();
    _expirySweepTimer?.cancel();
    for (final t in _typingClearTimers.values) {
      t.cancel();
    }
    _typingClearTimers.clear();
    _wsSub?.cancel();
    try {
      _wsChannel?.sink.close();
    } catch (_) {}
    _wsChannel = null;
    _wsConnected = false;
    _connectedUserId = null;
    _activeOpenThreadId = null;

    if (clearData) {
      _threads.clear();
      _messagesByThread.clear();
      _callLogs.clear();
      _invites.clear();
      _onlineUserIds.clear();
      _starredMessageIds.clear();
      _peerStatusNotes.clear();
      _selfStatusNote = '';
      _selfStatusUpdatedAtMs = 0;
      _scheduledCount = 0;
      _incomingCall = null;
      _preferences = const MessengerPreferences();
      _lastSyncedAt = null;
      _syncError = null;
      notifyListeners();
    }
  }
}
