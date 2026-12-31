import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:local_auth/local_auth.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import '../models/cloud_file.dart';
import '../models/messenger_models.dart';
import '../services/account_service.dart';
import '../services/cloud_state.dart';
import '../services/friends_sharing_service.dart';
import '../services/messenger_service.dart';
import '../services/webrtc_call_service.dart';
import '../theme/app_tokens.dart';
import '../widgets/chat_modern_cards.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/adaptive_layout.dart';
import 'bot_maker_screen.dart';
import 'chat_conversation_screen.dart';
import 'cloudex_ai_chat_screen.dart';
import 'messages_settings_screen.dart';
import 'new_chat_and_group_screen.dart';
import 'webrtc_call_screen.dart';

class _IMessagePalette {
  final bool isDark;
  final Color canvasBg;
  final Color groupedSurface;
  final Color divider;
  final Color primaryText;
  final Color secondaryText;
  final Color blueAction;
  final Color blueFill;
  final Color segmentThumb;
  final Color onlineGreen;
  final Color destructiveRed;

  const _IMessagePalette({
    required this.isDark,
    required this.canvasBg,
    required this.groupedSurface,
    required this.divider,
    required this.primaryText,
    required this.secondaryText,
    required this.blueAction,
    required this.blueFill,
    required this.segmentThumb,
    required this.onlineGreen,
    required this.destructiveRed,
  });

  static const _IMessagePalette dark = _IMessagePalette(
    isDark: true,
    canvasBg: Color(0xFF000000),
    groupedSurface: Color(0xFF1C1C1E),
    divider: Color(0xFF2C2C2E),
    primaryText: Color(0xFFFFFFFF),
    secondaryText: Color(0xFF98989F),
    blueAction: Color(0xFFE5E7EB),
    blueFill: Color(0xFF3A3A3C),
    segmentThumb: Color(0xFF3A3A3C),
    onlineGreen: Color(0xFF34C759),
    destructiveRed: Color(0xFFFF453A),
  );

  static const _IMessagePalette light = _IMessagePalette(
    isDark: false,
    canvasBg: Color(0xFFFFFFFF),
    groupedSurface: Color(0xFFF2F2F7),
    divider: Color(0xFFE5E5EA),
    primaryText: Color(0xFF000000),
    secondaryText: Color(0xFF636366),
    blueAction: Color(0xFF1F2937),
    blueFill: Color(0xFF27272A),
    segmentThumb: Color(0xFFFFFFFF),
    onlineGreen: Color(0xFF248A3D),
    destructiveRed: Color(0xFFD70015),
  );

  static _IMessagePalette of(BuildContext context,
      {MessengerPreferences? prefs}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final base = isDark ? dark : light;
    final accent = prefs?.accentTheme ?? 'mono';
    Color customFill;
    Color customAction;
    switch (accent) {
      case 'emerald':
        customFill = const Color(0xFF047857);
        customAction = isDark ? const Color(0xFF34D399) : const Color(0xFF047857);
        break;
      case 'coral':
        customFill = const Color(0xFFC2410C);
        customAction = isDark ? const Color(0xFFFB923C) : const Color(0xFFC2410C);
        break;
      case 'slate':
        customFill = const Color(0xFF334155);
        customAction = isDark ? const Color(0xFFCBD5E1) : const Color(0xFF334155);
        break;
      case 'mono':
      default:
        customFill = base.blueFill;
        customAction = base.blueAction;
        break;
    }
    return _IMessagePalette(
      isDark: base.isDark,
      canvasBg: base.canvasBg,
      groupedSurface: base.groupedSurface,
      divider: base.divider,
      primaryText: base.primaryText,
      secondaryText: base.secondaryText,
      blueAction: customAction,
      blueFill: customFill,
      segmentThumb: base.segmentThumb,
      onlineGreen: base.onlineGreen,
      destructiveRed: base.destructiveRed,
    );
  }
}

class FriendsSharingScreen extends StatefulWidget {
  final CloudFile? initialFileToShare;

  const FriendsSharingScreen({super.key, this.initialFileToShare});

  @override
  State<FriendsSharingScreen> createState() => _FriendsSharingScreenState();
}

class _FriendsSharingScreenState extends State<FriendsSharingScreen>
    with WidgetsBindingObserver {
  final FriendsSharingService _service = FriendsSharingService.instance;
  final MessengerService _messenger = MessengerService.instance;
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  final GlobalKey _moreBtnKey = GlobalKey();
  final LocalAuthentication _localAuth = LocalAuthentication();
  int _activeTab = 0; // 0: Messages, 1: Calls, 2: Requests, 3: Shared
  String _inboxFilter = 'all'; // all | unread | groups | archived | locked
  String _sharedFilter = 'all'; // all | cloud | media | links | transfers
  bool _isSearchingRemote = false;
  ChatPeer? _selectedPeer;
  String? _selectedThreadId;
  Timer? _searchDebounce;
  List<FriendContact> _searchResults = [];
  List<GlobalMessageSearchHit> _messageHits = [];

  static const _avatarColors = <Color>[
    Color(0xFF0A6CFF),
    Color(0xFF1D8348),
    Color(0xFF047857),
    Color(0xFFD97706),
    Color(0xFFC2410C),
    Color(0xFF0E7490),
  ];

  Color _avatarColor(String seed, {String? hexOverride}) {
    if (hexOverride != null && hexOverride.startsWith('#') && hexOverride.length == 7) {
      final parsed = int.tryParse(hexOverride.substring(1), radix: 16);
      if (parsed != null) return Color(0xFF000000 | parsed);
    }
    final hash = seed.codeUnits.fold<int>(0, (a, b) => a + b);
    return _avatarColors[hash % _avatarColors.length];
  }

  Widget _buildAvatarBadge({
    required String displayName,
    String? avatarUrl,
    String? localGroupPath,
    bool isGroup = false,
    double radius = 26,
    Color? bgOverride,
  }) {
    final bgColor = bgOverride ?? _avatarColor(displayName);
    final initial =
        displayName.trim().isNotEmpty ? displayName.trim().characters.first.toUpperCase() : 'C';
    final fallbackChild = isGroup
        ? Icon(
            CupertinoIcons.group_solid,
            color: Colors.white,
            size: radius * 0.85,
          )
        : Text(
            initial,
            style: TextStyle(
              color: Colors.white,
              fontSize: radius * 0.70,
              fontWeight: FontWeight.w700,
            ),
          );

    ImageProvider? imgProvider;
    final cleanLocal = localGroupPath?.trim() ?? '';
    final cleanAvatar = avatarUrl?.trim() ?? '';

    if (cleanLocal.isNotEmpty && !kIsWeb && File(cleanLocal).existsSync()) {
      imgProvider = FileImage(File(cleanLocal));
    } else if (cleanAvatar.startsWith('http://') ||
        cleanAvatar.startsWith('https://')) {
      imgProvider = CachedNetworkImageProvider(cleanAvatar);
    } else if (cleanAvatar.startsWith('data:image/') &&
        cleanAvatar.contains('base64,')) {
      try {
        final b64 = cleanAvatar.split('base64,').last.trim();
        imgProvider = MemoryImage(base64Decode(b64));
      } catch (_) {}
    } else if (cleanAvatar.isNotEmpty &&
        !kIsWeb &&
        File(cleanAvatar).existsSync()) {
      imgProvider = FileImage(File(cleanAvatar));
    }

    return CircleAvatar(
      radius: radius,
      backgroundColor: bgColor,
      backgroundImage: imgProvider,
      onBackgroundImageError: imgProvider != null ? (_, __) {} : null,
      child: imgProvider != null ? null : fallbackChild,
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _messenger.enterMessengerSurface();
    _service.ensureInitialized().then((_) {
      if (mounted) {
        setState(() {});
        if (widget.initialFileToShare != null) {
          _showShareFileModal(context, initialFile: widget.initialFileToShare);
        }
      }
    });
    unawaited(_messenger.initializeForCurrentAccount());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _messenger.setMessengerPageActive(true);
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      _messenger.setMessengerPageActive(false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _messenger.exitMessengerSurface();
    _searchDebounce?.cancel();
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _onSearchChanged(String val) {
    final trimmed = val.trim();
    _searchDebounce?.cancel();
    if (trimmed.isEmpty) {
      setState(() {
        _isSearchingRemote = false;
        _searchResults = [];
        _messageHits = [];
      });
      return;
    }
    setState(() {
      _isSearchingRemote = true;
      _searchResults = _service.searchDirectory(trimmed);
    });
    _searchDebounce = Timer(const Duration(milliseconds: 240), () async {
      final results = await Future.wait([
        _messenger.searchUsers(trimmed),
        _messenger.searchMessagesGlobal(trimmed),
      ]);
      if (!mounted || _searchCtrl.text.trim() != trimmed) return;
      setState(() {
        _isSearchingRemote = false;
        _searchResults = results[0] as List<FriendContact>;
        _messageHits = results[1] as List<GlobalMessageSearchHit>;
      });
    });
  }

  Future<bool> _ensureThreadUnlocked(ChatThreadSummary thread) async {
    if (!thread.isLocked) return true;
    try {
      final supported = await _localAuth.isDeviceSupported();
      final canBiometrics = await _localAuth.canCheckBiometrics;
      if (supported && canBiometrics) {
        final ok = await _localAuth.authenticate(
          localizedReason: 'Unlock "${thread.displayTitle}"',
          options: const AuthenticationOptions(biometricOnly: false),
        );
        return ok;
      }
    } catch (_) {}

    if (!mounted) return false;
    final palette = _IMessagePalette.of(context, prefs: _messenger.preferences);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: palette.groupedSurface,
        title: Text(
          'Unlock Locked Chat',
          style: TextStyle(color: palette.primaryText),
        ),
        content: Text(
          'Open protected conversation "${thread.displayTitle}"?',
          style: TextStyle(color: palette.secondaryText),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text('Cancel', style: TextStyle(color: palette.secondaryText)),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text('Unlock', style: TextStyle(color: palette.blueAction)),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  Future<void> _openChat(ChatPeer peer, {String? threadIdOverride}) async {
    if (AdaptiveLayout.useSidebarRail(context)) {
      setState(() {
        _selectedPeer = peer;
        _selectedThreadId = threadIdOverride;
      });
      return;
    }
    await Navigator.of(context).push(
      CupertinoPageRoute(
        builder: (_) => ChatConversationScreen(
          peer: peer,
          threadIdOverride: threadIdOverride,
        ),
      ),
    );
  }

  Future<void> _openThread(ChatThreadSummary thread) async {
    if (!await _ensureThreadUnlocked(thread)) return;
    if (!mounted) return;
    await _openChat(
      thread.peer,
      threadIdOverride: thread.threadId,
    );
  }

  Future<void> _startDirectCall(ChatPeer peer, {required bool isVideo}) async {
    final nav = Navigator.of(context);
    final ok = await WebRtcCallService.instance.startCall(
      peer,
      isVideo: isVideo,
    );
    if (ok && mounted) {
      await nav.push(
        CupertinoPageRoute(builder: (_) => const WebRtcCallScreen()),
      );
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Could not start call. Check microphone and camera permissions.',
          ),
        ),
      );
    }
  }

  // Removed inline _showComposeMenu & _showCreateGroupSheet -> moved to NewChatAndGroupScreen

  Future<void> _showSmartInvitesSheet(
    BuildContext context,
    CloudState cloudState,
  ) async {
    final palette = _IMessagePalette.of(context, prefs: _messenger.preferences);
    final codeCtrl = TextEditingController();
    String statusMsg = '';
    bool busy = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: palette.canvasBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              18,
              16,
              18,
              18 + MediaQuery.of(ctx).viewInsets.bottom,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'CloudeX Smart Invites',
                          style: TextStyle(
                            color: palette.primaryText,
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(ctx),
                        icon: Icon(CupertinoIcons.xmark_circle_fill,
                            color: palette.secondaryText),
                      ),
                    ],
                  ),
                  Text(
                    'Share a secure link to connect friends, join groups, or deliver a file.',
                    style:
                        TextStyle(color: palette.secondaryText, fontSize: 13.5),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: CupertinoButton(
                          color: palette.blueFill,
                          borderRadius: BorderRadius.circular(12),
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          onPressed: busy
                              ? null
                              : () async {
                                  setModalState(() {
                                    busy = true;
                                    statusMsg = '';
                                  });
                                  final inv =
                                      await _messenger.createSmartInvite(
                                    kind: 'friend',
                                    title:
                                        'Add ${AccountService.instance.account.displayName} on CloudeX',
                                  );
                                  setModalState(() {
                                    busy = false;
                                    statusMsg = inv != null
                                        ? 'Invite created: ${inv.shareUrl}'
                                        : 'Could not generate invite right now.';
                                  });
                                },
                          child: const Text(
                            'Create Friend Link',
                            style: TextStyle(
                                color: Colors.white,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      if (cloudState.allFiles.isNotEmpty)
                        Expanded(
                          child: CupertinoButton(
                            color: palette.groupedSurface,
                            borderRadius: BorderRadius.circular(12),
                            padding: const EdgeInsets.symmetric(vertical: 11),
                            onPressed: busy
                                ? null
                                : () async {
                                    final f = cloudState.allFiles.first;
                                    setModalState(() {
                                      busy = true;
                                      statusMsg = '';
                                    });
                                    final inv =
                                        await _messenger.createSmartInvite(
                                      kind: 'cloud_file',
                                      targetId: f.id,
                                      title: f.filename,
                                      payload: {
                                        'filename': f.filename,
                                        'downloadUrl': f.downloadUrl,
                                      },
                                    );
                                    setModalState(() {
                                      busy = false;
                                      statusMsg = inv != null
                                          ? 'File link created: ${inv.shareUrl}'
                                          : 'Could not generate file link.';
                                    });
                                  },
                            child: Text(
                              'Share Latest File',
                              style: TextStyle(
                                  color: palette.blueAction,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'REDEEM INVITE CODE OR URL',
                    style: TextStyle(
                      color: palette.secondaryText,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.6,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: CupertinoTextField(
                          controller: codeCtrl,
                          placeholder: 'Enter code (e.g. CX7A9B2C)',
                          placeholderStyle:
                              TextStyle(color: palette.secondaryText),
                          style: TextStyle(color: palette.primaryText),
                          padding: const EdgeInsets.all(11),
                          decoration: BoxDecoration(
                            color: palette.groupedSurface,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: palette.divider),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      CupertinoButton(
                        color: palette.blueFill,
                        borderRadius: BorderRadius.circular(12),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 11),
                        onPressed: busy
                            ? null
                            : () async {
                                final raw = codeCtrl.text.trim();
                                if (raw.isEmpty) return;
                                setModalState(() {
                                  busy = true;
                                  statusMsg = '';
                                });
                                final res =
                                    await _messenger.redeemSmartInvite(raw);
                                setModalState(() {
                                  busy = false;
                                  statusMsg = res['ok'] == true
                                      ? 'Joined successfully.'
                                      : (res['error']?.toString() ??
                                          'Invalid code.');
                                });
                                final tid = res['threadId']?.toString() ?? '';
                                if (res['ok'] == true && tid.isNotEmpty) {
                                  if (ctx.mounted) Navigator.pop(ctx);
                                  final t = _messenger.threadById(tid);
                                  if (t != null && mounted) await _openThread(t);
                                }
                              },
                        child: const Text(
                          'Redeem',
                          style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                              fontSize: 13.5),
                        ),
                      ),
                    ],
                  ),
                  if (statusMsg.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      statusMsg,
                      style: TextStyle(
                          color: palette.blueAction,
                          fontSize: 13,
                          fontWeight: FontWeight.w500),
                    ),
                  ],
                  if (_messenger.invites.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Text(
                      'YOUR ACTIVE INVITE LINKS',
                      style: TextStyle(
                        color: palette.secondaryText,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                      ),
                    ),
                    const SizedBox(height: 8),
                    for (final inv in _messenger.invites.take(4))
                      Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: palette.groupedSurface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: palette.divider),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    inv.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        color: palette.primaryText,
                                        fontWeight: FontWeight.w600,
                                        fontSize: 13.5),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${inv.code} · ${inv.usesCount} uses',
                                    style: TextStyle(
                                        color: palette.secondaryText,
                                        fontSize: 12),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: 'Copy invite URL',
                              icon: Icon(CupertinoIcons.doc_on_doc,
                                  color: palette.blueAction, size: 18),
                              onPressed: () {
                                Clipboard.setData(
                                    ClipboardData(text: inv.shareUrl));
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                      content: Text('Invite link copied.')),
                                );
                              },
                            ),
                            IconButton(
                              tooltip: 'Share invite URL',
                              icon: Icon(CupertinoIcons.share,
                                  color: palette.blueAction, size: 18),
                              onPressed: () => SharePlus.instance.share(
                                ShareParams(
                                  text: 'Join me on CloudeX: ${inv.shareUrl}',
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // Removed bottom-sheet _showMessengerSettingsSheet -> replaced with full-screen MessagesSettingsScreen

  Future<void> _showThreadActionsSheet(
    ChatThreadSummary thread,
    List<FriendContact> friends,
  ) async {
    final palette = _IMessagePalette.of(context, prefs: _messenger.preferences);
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: palette.groupedSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(
                thread.isPinned
                    ? CupertinoIcons.pin_slash
                    : CupertinoIcons.pin_fill,
                color: palette.blueAction,
              ),
              title: Text(
                thread.isPinned ? 'Unpin Chat' : 'Pin Chat',
                style: TextStyle(color: palette.primaryText),
              ),
              onTap: () {
                Navigator.pop(ctx);
                _messenger.updateThreadPrefs(
                  threadId: thread.threadId,
                  pinned: !thread.isPinned,
                );
              },
            ),
            ListTile(
              leading: Icon(
                thread.hasUnread
                    ? CupertinoIcons.checkmark_circle
                    : CupertinoIcons.circle_fill,
                color: palette.blueAction,
              ),
              title: Text(
                thread.hasUnread ? 'Mark as Read' : 'Mark as Unread',
                style: TextStyle(color: palette.primaryText),
              ),
              onTap: () {
                Navigator.pop(ctx);
                if (thread.hasUnread) {
                  _messenger.markThreadRead(thread.threadId);
                } else {
                  _messenger.updateThreadPrefs(
                    threadId: thread.threadId,
                    markedUnread: true,
                  );
                }
              },
            ),
            ListTile(
              leading: Icon(
                thread.isMuted
                    ? CupertinoIcons.bell_fill
                    : CupertinoIcons.bell_slash_fill,
                color: palette.blueAction,
              ),
              title: Text(
                thread.isMuted ? 'Unmute Notifications' : 'Mute Notifications',
                style: TextStyle(color: palette.primaryText),
              ),
              onTap: () {
                Navigator.pop(ctx);
                _messenger.updateThreadPrefs(
                  threadId: thread.threadId,
                  muted: !thread.isMuted,
                );
              },
            ),
            ListTile(
              leading: Icon(
                thread.isArchived
                    ? CupertinoIcons.tray_arrow_up_fill
                    : CupertinoIcons.archivebox_fill,
                color: palette.blueAction,
              ),
              title: Text(
                thread.isArchived ? 'Unarchive Chat' : 'Archive Chat',
                style: TextStyle(color: palette.primaryText),
              ),
              onTap: () {
                Navigator.pop(ctx);
                _messenger.updateThreadPrefs(
                  threadId: thread.threadId,
                  archived: !thread.isArchived,
                );
              },
            ),
            ListTile(
              leading: Icon(
                thread.isLocked
                    ? CupertinoIcons.lock_open_fill
                    : CupertinoIcons.lock_fill,
                color: palette.blueAction,
              ),
              title: Text(
                thread.isLocked ? 'Unlock Chat' : 'Lock Chat',
                style: TextStyle(color: palette.primaryText),
              ),
              onTap: () {
                Navigator.pop(ctx);
                _messenger.updateThreadPrefs(
                  threadId: thread.threadId,
                  locked: !thread.isLocked,
                );
              },
            ),
            if (!thread.isGroup) ...[
              () {
                final matching = friends
                    .where((f) => f.cloudexId == thread.peer.cloudexId)
                    .toList();
                if (matching.isEmpty) return const SizedBox.shrink();
                return ListTile(
                  leading: Icon(CupertinoIcons.person_crop_circle,
                      color: palette.blueAction),
                  title: Text('View Contact Profile',
                      style: TextStyle(color: palette.primaryText)),
                  onTap: () {
                    Navigator.pop(ctx);
                    _openFriendProfile(context, matching.first);
                  },
                );
              }(),
            ],
            ListTile(
              leading: Icon(CupertinoIcons.trash, color: palette.destructiveRed),
              title: Text('Clear Chat History',
                  style: TextStyle(color: palette.destructiveRed)),
              onTap: () {
                Navigator.pop(ctx);
                _messenger.clearThread(thread.threadId);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showShareFileModal(BuildContext context,
      {CloudFile? initialFile, FriendContact? initialFriend}) async {
    final cloudState = Provider.of<CloudState>(context, listen: false);
    final palette = _IMessagePalette.of(context, prefs: _messenger.preferences);
    final availableFiles =
        cloudState.allFiles.where((f) => !f.isDeleted).toList();
    final friends = _service.acceptedFriends;

    if (friends.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Add and accept a friend first to share files.'),
        ),
      );
      return;
    }

    CloudFile? selectedFile =
        initialFile ?? (availableFiles.isNotEmpty ? availableFiles.first : null);
    File? pickedLocalFile;
    FriendContact selectedFriend = initialFriend ?? friends.first;
    ShareExpiryOption selectedExpiry = ShareExpiryOption.days7;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setModalState) => Container(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          decoration: BoxDecoration(
            color: palette.isDark
                ? const Color(0xFF1C1C1E)
                : const Color(0xFFFFFFFF),
            borderRadius:
                const BorderRadius.vertical(top: Radius.circular(20)),
            border: Border(top: BorderSide(color: palette.divider, width: 0.5)),
          ),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: palette.divider,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Icon(CupertinoIcons.lock_shield_fill,
                          color: palette.blueAction, size: 22),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Encrypted File Share',
                          style: TextStyle(
                            color: palette.primaryText,
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Encrypted with AES-256-GCM on your device before sending.',
                    style:
                        TextStyle(color: palette.secondaryText, fontSize: 13),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Recipient',
                    style: TextStyle(
                      color: palette.secondaryText,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final f in friends)
                        InkWell(
                          onTap: () =>
                              setModalState(() => selectedFriend = f),
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            constraints: const BoxConstraints(minHeight: 44),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 10),
                            decoration: BoxDecoration(
                              color: selectedFriend.cloudexId == f.cloudexId
                                  ? palette.blueFill
                                  : palette.groupedSurface,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              '${f.displayName} (${f.cloudexId})',
                              style: TextStyle(
                                color: selectedFriend.cloudexId == f.cloudexId
                                    ? Colors.white
                                    : palette.primaryText,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'File',
                    style: TextStyle(
                      color: palette.secondaryText,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (availableFiles.isEmpty &&
                      selectedFile == null &&
                      pickedLocalFile == null)
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: palette.groupedSurface,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'No files in Cloud Storage yet. Pick a file from your device to encrypt and send.',
                              style: TextStyle(
                                color: palette.secondaryText,
                                fontSize: 13,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          TextButton.icon(
                            onPressed: () async {
                              final res = await FilePicker.platform.pickFiles();
                              final path = res?.files.firstOrNull?.path;
                              if (path != null && path.isNotEmpty) {
                                setModalState(() {
                                  pickedLocalFile = File(path);
                                });
                              }
                            },
                            icon: Icon(
                              CupertinoIcons.folder_open,
                              size: 16,
                              color: palette.primaryText,
                            ),
                            label: Text(
                              'Pick File',
                              style: TextStyle(
                                color: palette.primaryText,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  else if (pickedLocalFile != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: palette.groupedSurface,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            CupertinoIcons.doc_fill,
                            size: 18,
                            color: palette.primaryText,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              pickedLocalFile!.path
                                  .split(RegExp(r'[/\\]'))
                                  .last,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: palette.primaryText,
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () async {
                              final res = await FilePicker.platform.pickFiles();
                              final path = res?.files.firstOrNull?.path;
                              if (path != null && path.isNotEmpty) {
                                setModalState(() {
                                  pickedLocalFile = File(path);
                                });
                              }
                            },
                            child: Text(
                              'Change',
                              style: TextStyle(color: palette.primaryText),
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 2),
                      decoration: BoxDecoration(
                        color: palette.groupedSurface,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<CloudFile>(
                          value: selectedFile,
                          isExpanded: true,
                          dropdownColor: palette.groupedSurface,
                          items: [
                            if (initialFile != null &&
                                !availableFiles
                                    .any((e) => e.id == initialFile.id))
                              DropdownMenuItem(
                                value: initialFile,
                                child: Text(
                                  initialFile.filename,
                                  style: TextStyle(
                                      color: palette.primaryText,
                                      fontSize: 14),
                                ),
                              ),
                            for (final cf in availableFiles.take(30))
                              DropdownMenuItem(
                                value: cf,
                                child: Text(
                                  '${cf.filename} (${cf.formattedSize})',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      color: palette.primaryText,
                                      fontSize: 14),
                                ),
                              ),
                          ],
                          onChanged: (v) =>
                              setModalState(() => selectedFile = v),
                        ),
                      ),
                    ),
                  const SizedBox(height: 16),
                  Text(
                    'Expiration',
                    style: TextStyle(
                      color: palette.secondaryText,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                    decoration: BoxDecoration(
                      color: palette.groupedSurface,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<ShareExpiryOption>(
                        value: selectedExpiry,
                        isExpanded: true,
                        dropdownColor: palette.groupedSurface,
                        items: [
                          for (final opt in ShareExpiryOption.values)
                            DropdownMenuItem(
                              value: opt,
                              child: Text(
                                opt.label,
                                style: TextStyle(
                                    color: palette.primaryText, fontSize: 14),
                              ),
                            ),
                        ],
                        onChanged: (v) {
                          if (v != null) {
                            setModalState(() => selectedExpiry = v);
                          }
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: palette.blueFill,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: (selectedFile == null && pickedLocalFile == null)
                          ? null
                          : () async {
                              final localToSend = pickedLocalFile;
                              final cloudToSend = selectedFile;
                              Navigator.pop(sheetCtx);
                              if (localToSend != null) {
                                await _messenger.sendMediaFile(
                                  peer: MessengerService.peerFromContact(
                                      selectedFriend),
                                  file: localToSend,
                                  msgType: ChatMessageType.file,
                                );
                                if (context.mounted) {
                                  final name = localToSend.path
                                      .split(RegExp(r'[/\\]'))
                                      .last;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      backgroundColor:
                                          AppSemanticColors.success,
                                      content: Text(
                                        'Encrypted "$name" sent to ${selectedFriend.displayName}.',
                                      ),
                                    ),
                                  );
                                }
                                return;
                              }
                              if (cloudToSend == null) return;
                              await _service.shareCloudFileWithFriend(
                                file: cloudToSend,
                                recipient: selectedFriend,
                                expiryOption: selectedExpiry,
                                cloudState: cloudState,
                              );
                              if (context.mounted) {
                                setState(() => _activeTab = 3);
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    backgroundColor: AppSemanticColors.success,
                                    content: Text(
                                      'Encrypted "${cloudToSend.filename}" shared with ${selectedFriend.displayName}.',
                                    ),
                                  ),
                                );
                              }
                            },
                      icon: const Icon(CupertinoIcons.paperplane_fill, size: 17),
                      label: const Text(
                        'Encrypt and Send',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _openFriendProfile(BuildContext context, FriendContact friend) {
    Navigator.of(context).push(
      CupertinoPageRoute(
        builder: (_) => _FriendProfileScreen(
          contact: friend,
          avatarColor: _avatarColor(friend.displayName),
          service: _service,
          onShareWithFriend: (f) =>
              _showShareFileModal(context, initialFriend: f),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette =
        _IMessagePalette.of(context, prefs: MessengerService.instance.preferences);
    final myAccount = context.watch<AccountService>().account;
    final cloudState = context.watch<CloudState>();

    return AnimatedBuilder(
      animation: Listenable.merge([_service, _messenger]),
      builder: (context, _) {
        final friends = _service.acceptedFriends;
        final incoming = _service.incomingRequests;
        final outgoing = _service.outgoingRequests;
        final blocked = _service.blockedUsers;
        final transfers = _service.activeTransfers;
        final callLogs = _messenger.callLogs;
        final requestTotal = incoming.length + outgoing.length;
        final isSearching = _searchCtrl.text.trim().isNotEmpty;
        final syncing = _messenger.isSyncing;
        final syncErr = _messenger.syncError;

        final isTabletSplit = AdaptiveLayout.useSidebarRail(context);
        final inboxPane = Stack(
          children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Compact monochrome header matching CloudeX Cloud density
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 10, 14, 8),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    GestureDetector(
                                      onLongPress: () {
                                        HapticFeedback.heavyImpact();
                                        _openHiddenLockedChats(
                                            friends, myAccount.cloudexId, palette);
                                      },
                                      child: Text(
                                        'Messages',
                                        style: TextStyle(
                                          color: palette.primaryText,
                                          fontSize: 23,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: -0.45,
                                          height: 1.08,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    InkWell(
                                      borderRadius: BorderRadius.circular(6),
                                      onTap: () {
                                        HapticFeedback.selectionClick();
                                        Clipboard.setData(
                                          ClipboardData(
                                              text: myAccount.cloudexId),
                                        );
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
                                          SnackBar(
                                            content: Text(
                                              'Copied ${myAccount.cloudexId} to clipboard.',
                                            ),
                                          ),
                                        );
                                      },
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          if (syncErr != null) ...[
                                            Container(
                                              width: 6,
                                              height: 6,
                                              decoration: BoxDecoration(
                                                shape: BoxShape.circle,
                                                color: palette.destructiveRed,
                                              ),
                                            ),
                                            const SizedBox(width: 5),
                                          ],
                                          Flexible(
                                            child: Text(
                                              syncing
                                                  ? 'Syncing...'
                                                  : 'ID · ${myAccount.cloudexId}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: palette.secondaryText,
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w500,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          Icon(
                                            CupertinoIcons.doc_on_doc,
                                            color: palette.secondaryText,
                                            size: 11.5,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              // Compact Monochrome Liquid Glass Options button
                              GestureDetector(
                                key: _moreBtnKey,
                                onTap: () => _showMoreActionsSheet(
                                  context,
                                  blocked,
                                  cloudState,
                                ),
                                child: LiquidGlass(
                                  materialLevel: 2,
                                  blur: 18,
                                  refractStrength: 8.0,
                                  chromaticStrength: 0.4,
                                  enableJellyFeedback: false,
                                  borderRadius: BorderRadius.circular(999),
                                  tintColor: palette.groupedSurface.withValues(
                                    alpha: palette.isDark ? 0.68 : 0.84,
                                  ),
                                  padding: const EdgeInsets.all(7.5),
                                  child: Icon(
                                    CupertinoIcons.ellipsis,
                                    color: palette.primaryText,
                                    size: 17,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),

                        // Compact Rounded Search Field
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                          child: Container(
                            decoration: BoxDecoration(
                              color: palette.isDark
                                  ? const Color(0xFF14161B)
                                  : const Color(0xFFEEEEF2),
                              borderRadius: BorderRadius.circular(11),
                              border: Border.all(
                                color: palette.isDark
                                    ? Colors.white.withValues(alpha: 0.08)
                                    : Colors.black.withValues(alpha: 0.06),
                                width: 0.9,
                              ),
                            ),
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: CupertinoSearchTextField(
                              controller: _searchCtrl,
                              focusNode: _searchFocus,
                              placeholder: 'Search',
                              placeholderStyle: TextStyle(
                                color: palette.secondaryText,
                                fontSize: 13,
                              ),
                              style: TextStyle(
                                color: palette.primaryText,
                                fontSize: 13,
                              ),
                              itemSize: 16,
                              itemColor: palette.secondaryText,
                              backgroundColor: Colors.transparent,
                              borderRadius: BorderRadius.circular(11),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 6.5,
                              ),
                              onChanged: _onSearchChanged,
                              onSuffixTap: () {
                                _searchCtrl.clear();
                                _onSearchChanged('');
                                _searchFocus.unfocus();
                              },
                            ),
                          ),
                        ),

                        // Search Directory Results vs Clear 4-Tab Bar + Inbox
                        if (isSearching)
                          Expanded(
                            child: _buildSearchResults(friends, palette),
                          )
                        else ...[
                          // Compact 4-Tab Segmented Bar (Messages | Calls | Requests | Shared)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                            child: Container(
                              decoration: BoxDecoration(
                                color: palette.isDark
                                    ? const Color(0xFF14161B)
                                    : const Color(0xFFEAECEF),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: palette.isDark
                                      ? Colors.white.withValues(alpha: 0.08)
                                      : Colors.black.withValues(alpha: 0.06),
                                  width: 0.9,
                                ),
                              ),
                              padding: const EdgeInsets.all(2.5),
                              child: Row(
                                children: [
                                  _buildTopTabBtn('Messages', 0, palette),
                                  _buildTabHairline(0, 1, palette),
                                  _buildTopTabBtn('Calls', 1, palette),
                                  _buildTabHairline(1, 2, palette),
                                  _buildTopTabBtn(
                                    incoming.isNotEmpty
                                        ? 'Requests (${incoming.length})'
                                        : 'Requests',
                                    2,
                                    palette,
                                  ),
                                  _buildTabHairline(2, 3, palette),
                                  _buildTopTabBtn(
                                    transfers.isNotEmpty
                                        ? 'Shared (${transfers.length})'
                                        : 'Shared',
                                    3,
                                    palette,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          Expanded(
                            child: ListView(
                              physics: const BouncingScrollPhysics(),
                              padding: const EdgeInsets.only(top: 2, bottom: 96),
                              children: [
                                if (_activeTab == 0) ...[
                                  _buildActiveFriendsAndNotesStrip(
                                    friends,
                                    myAccount,
                                    palette,
                                  ),
                                  _buildInboxFilterPills(palette),
                                  const SizedBox(height: 6),
                                  if (_inboxFilter == 'starred')
                                    _buildStarredMessagesInbox(palette)
                                  else
                                    _buildChatsInbox(
                                      friends,
                                      myAccount.cloudexId,
                                      palette,
                                    ),
                                ] else if (_activeTab == 1)
                                  _buildCallsTab(callLogs, palette)
                                else if (_activeTab == 2)
                                  _buildRequestsList(
                                    incoming,
                                    outgoing,
                                    blocked,
                                    palette,
                                    requestTotal,
                                  )
                                else
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 16),
                                    child: _buildSharedWithYouHub(
                                      transfers,
                                      cloudState,
                                      palette,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),

                    // Bottom-Right Circular Liquid Glass (+) FAB for Friends List & Create Group
                    if (!isSearching)
                      Positioned(
                        right: 18,
                        bottom: 18,
                        child: Semantics(
                          button: true,
                          label: 'Friends list and create group',
                          child: GestureDetector(
                            onTap: () {
                              HapticFeedback.selectionClick();
                              Navigator.of(context).push(
                                CupertinoPageRoute(
                                  builder: (_) => NewChatAndGroupScreen(
                                    onSelectFriend: (friend) => _openChat(
                                      MessengerService.peerFromContact(friend),
                                    ),
                                    onGroupCreated: (thread) =>
                                        _openThread(thread),
                                    onAddFriendById: () {
                                      Navigator.of(context).pop();
                                      Future.delayed(
                                        const Duration(milliseconds: 140),
                                        () {
                                          if (mounted) {
                                            _searchFocus.requestFocus();
                                          }
                                        },
                                      );
                                    },
                                  ),
                                ),
                              );
                            },
                            child: LiquidGlass(
                              materialLevel: 3,
                              blur: 22,
                              refractStrength: 10.0,
                              chromaticStrength: 0.5,
                              enableJellyFeedback: false,
                              borderRadius: BorderRadius.circular(999),
                              tintColor: (palette.isDark
                                      ? const Color(0xFF2C2C30)
                                      : const Color(0xFF18181B))
                                  .withValues(alpha: palette.isDark ? 0.86 : 0.90),
                              padding: const EdgeInsets.all(16),
                              child: const Icon(
                                CupertinoIcons.add,
                                color: Colors.white,
                                size: 24,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                );

        return Scaffold(
          backgroundColor: palette.canvasBg,
          body: SafeArea(
            child: isTabletSplit
                ? Row(
                    children: [
                      SizedBox(width: 368, child: inboxPane),
                      Container(width: 1, color: palette.divider),
                      Expanded(
                        child: _selectedPeer != null
                            ? ChatConversationScreen(
                                key: ValueKey(
                                  'split_${_selectedThreadId ?? _selectedPeer!.cloudexId}',
                                ),
                                peer: _selectedPeer!,
                                threadIdOverride: _selectedThreadId,
                                onCloseEmbedded: () => setState(() {
                                  _selectedPeer = null;
                                  _selectedThreadId = null;
                                }),
                              )
                            : Center(
                                child: ConstrainedBox(
                                  constraints:
                                      const BoxConstraints(maxWidth: 360),
                                  child: Padding(
                                    padding: const EdgeInsets.all(24),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Container(
                                          width: 60,
                                          height: 60,
                                          decoration: BoxDecoration(
                                            color: palette.groupedSurface,
                                            shape: BoxShape.circle,
                                            border: Border.all(
                                                color: palette.divider),
                                          ),
                                          child: Icon(
                                            CupertinoIcons.chat_bubble_2_fill,
                                            color: palette.blueAction,
                                            size: 28,
                                          ),
                                        ),
                                        const SizedBox(height: 16),
                                        Text(
                                          'Cloudhat Messages',
                                          style: TextStyle(
                                            color: palette.primaryText,
                                            fontSize: 20,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          'Select a conversation on the left, or start a new encrypted chat, group call, or free virtual-number call.',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            color: palette.secondaryText,
                                            fontSize: 13.5,
                                            height: 1.4,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                      ),
                    ],
                  )
                : Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 680),
                      child: inboxPane,
                    ),
                  ),
          ),
        );
      },
    );
  }

  Widget _buildTabHairline(int leftIdx, int rightIdx, _IMessagePalette palette) {
    final hide = _activeTab == leftIdx || _activeTab == rightIdx;
    return Container(
      width: 1,
      height: 14,
      color: hide
          ? Colors.transparent
          : (palette.isDark
              ? Colors.white.withValues(alpha: 0.12)
              : Colors.black.withValues(alpha: 0.10)),
    );
  }

  Widget _buildTopTabBtn(String label, int index, _IMessagePalette palette) {
    final selected = _activeTab == index;
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.selectionClick();
          setState(() => _activeTab = index);
        },
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 5.5, horizontal: 4),
          decoration: selected
              ? BoxDecoration(
                  color: palette.isDark
                      ? const Color(0xFF2F323B)
                      : Colors.white,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: palette.isDark
                        ? Colors.white.withValues(alpha: 0.16)
                        : Colors.black.withValues(alpha: 0.08),
                    width: 0.9,
                  ),
                )
              : null,
          child: Center(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: selected
                    ? (palette.isDark ? Colors.white : const Color(0xFF111318))
                    : palette.secondaryText,
                fontSize: 11.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showMoreActionsSheet(
    BuildContext context,
    List<FriendContact> blocked,
    CloudState cloudState,
  ) async {
    final palette = _IMessagePalette.of(context, prefs: _messenger.preferences);
    final box = _moreBtnKey.currentContext?.findRenderObject() as RenderBox?;
    final anchorPos = box?.localToGlobal(Offset.zero) ?? const Offset(280, 62);
    final anchorSize = box?.size ?? const Size(40, 40);
    final menuTop = anchorPos.dy + anchorSize.height + 8;

    Widget itemRow({
      required IconData icon,
      required String label,
      required VoidCallback onTap,
    }) {
      return InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          child: Row(
            children: [
              Icon(icon, size: 17, color: palette.primaryText),
              const SizedBox(width: 11),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.primaryText,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Dismiss',
      barrierColor: Colors.black.withValues(alpha: 0.25),
      transitionDuration: const Duration(milliseconds: 150),
      pageBuilder: (ctx, _, __) => Stack(
        children: [
          Positioned(
            top: menuTop,
            right: 16,
            width: 244,
            child: Material(
              color: Colors.transparent,
              child: LiquidGlass(
                materialLevel: 3,
                blur: 24,
                refractStrength: 10,
                chromaticStrength: 0.45,
                enableJellyFeedback: false,
                borderRadius: BorderRadius.circular(18),
                tintColor: (palette.isDark
                        ? const Color(0xFF1D1E24)
                        : const Color(0xFFFFFFFF))
                    .withValues(alpha: palette.isDark ? 0.90 : 0.95),
                border: Border.all(
                  color: palette.isDark
                      ? Colors.white.withValues(alpha: 0.16)
                      : Colors.black.withValues(alpha: 0.08),
                ),
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    itemRow(
                      icon: CupertinoIcons.chevron_left_slash_chevron_right,
                      label: 'Bot Maker & API',
                      onTap: () {
                        Navigator.pop(ctx);
                        Navigator.of(context).push(
                          CupertinoPageRoute(
                            builder: (_) => const BotMakerScreen(),
                          ),
                        );
                      },
                    ),
                    Divider(height: 1, indent: 42, color: palette.divider),
                    itemRow(
                      icon: CupertinoIcons.lock_shield,
                      label: 'Share Cloud File',
                      onTap: () {
                        Navigator.pop(ctx);
                        _showShareFileModal(context);
                      },
                    ),
                    Divider(height: 1, indent: 42, color: palette.divider),
                    itemRow(
                      icon: CupertinoIcons.link,
                      label: 'Smart Invites & Links',
                      onTap: () {
                        Navigator.pop(ctx);
                        _showSmartInvitesSheet(context, cloudState);
                      },
                    ),
                    Divider(height: 1, indent: 42, color: palette.divider),
                    itemRow(
                      icon: CupertinoIcons.arrow_2_circlepath,
                      label: 'Sync Messages Now',
                      onTap: () {
                        Navigator.pop(ctx);
                        _messenger.syncAccountNow();
                      },
                    ),
                    Divider(height: 1, indent: 42, color: palette.divider),
                    itemRow(
                      icon: CupertinoIcons.gear,
                      label: 'Settings & Privacy',
                      onTap: () {
                        Navigator.pop(ctx);
                        Navigator.of(context).push(
                          CupertinoPageRoute(
                            builder: (_) => const MessagesSettingsScreen(),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchResults(
      List<FriendContact> friends, _IMessagePalette palette) {
    if (_searchResults.isEmpty && _messageHits.isEmpty) {
      return Center(
        child: _isSearchingRemote
            ? const CupertinoActivityIndicator()
            : Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Text(
                  'No matches found for "${_searchCtrl.text.trim()}".',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: palette.secondaryText,
                    fontSize: 14,
                  ),
                ),
              ),
      );
    }

    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 6),
      children: [
        if (_searchResults.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
            child: Text(
              'PEOPLE DIRECTORY',
              style: TextStyle(
                color: palette.secondaryText,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.6,
              ),
            ),
          ),
          for (int i = 0; i < _searchResults.length; i++) ...[
            if (i > 0)
              Divider(
                color: palette.divider,
                height: 1,
                thickness: 0.5,
                indent: 76,
              ),
            () {
              final candidate = _searchResults[i];
              final isAccepted = friends.any(
                (f) => f.cloudexId == candidate.cloudexId,
              );
              return ListTile(
                onTap: () {
                  if (isAccepted) {
                    _openChat(MessengerService.peerFromContact(candidate));
                  } else {
                    _openFriendProfile(context, candidate);
                  }
                },
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                leading: _buildAvatarBadge(
                  displayName: candidate.displayName,
                  avatarUrl: candidate.avatarUrl,
                  radius: 23,
                ),
                title: Text(
                  candidate.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.primaryText,
                    fontWeight: FontWeight.w600,
                    fontSize: 15.5,
                  ),
                ),
                subtitle: Text(
                  '@${candidate.username} · ${candidate.cloudexId}',
                  style: TextStyle(
                    color: palette.secondaryText,
                    fontSize: 13,
                  ),
                ),
                trailing: CupertinoButton(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  minimumSize: const Size(64, 44),
                  color: palette.blueFill,
                  borderRadius: BorderRadius.circular(18),
                  onPressed: () async {
                    if (isAccepted) {
                      await _openChat(MessengerService.peerFromContact(candidate));
                      return;
                    }
                    await _service.sendFriendRequest(candidate);
                    _searchCtrl.clear();
                    _searchFocus.unfocus();
                    setState(() {
                      _searchResults = [];
                      _messageHits = [];
                      _activeTab = 2;
                    });
                  },
                  child: Text(
                    isAccepted ? 'Chat' : 'Add',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              );
            }(),
          ],
        ],
        if (_messageHits.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
            child: Text(
              'MESSAGES',
              style: TextStyle(
                color: palette.secondaryText,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.6,
              ),
            ),
          ),
          for (int i = 0; i < _messageHits.length; i++) ...[
            if (i > 0)
              Divider(
                color: palette.divider,
                height: 1,
                thickness: 0.5,
                indent: 76,
              ),
            () {
              final hit = _messageHits[i];
              final thread = _messenger.threadById(hit.threadId);
              final title = thread?.displayTitle ?? hit.senderName;
              return ListTile(
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                onTap: () {
                  if (thread != null) {
                    _openThread(thread);
                  } else {
                    _openChat(
                      ChatPeer(
                        cloudexId: hit.message.senderId,
                        username: hit.message.senderId,
                        displayName: hit.senderName,
                      ),
                      threadIdOverride: hit.threadId,
                    );
                  }
                },
                leading: CircleAvatar(
                  radius: 21,
                  backgroundColor: _avatarColor(title),
                  child: Icon(
                    thread?.isGroup == true
                        ? CupertinoIcons.group_solid
                        : CupertinoIcons.chat_bubble_text_fill,
                    color: Colors.white,
                    size: 18,
                  ),
                ),
                title: Row(
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.primaryText,
                          fontWeight: FontWeight.w600,
                          fontSize: 15,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _formatChatTime(hit.message.createdAtMs),
                      style: TextStyle(
                        color: palette.secondaryText,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
                subtitle: Text(
                  '${hit.senderName}: ${hit.message.previewSummary}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.secondaryText,
                    fontSize: 13.5,
                  ),
                ),
              );
            }(),
          ],
        ],
      ],
    );
  }

  String _formatChatTime(int tsMs) {
    if (tsMs <= 0) return '';
    final dt = DateTime.fromMillisecondsSinceEpoch(tsMs).toLocal();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final msgDay = DateTime(dt.year, dt.month, dt.day);
    final dayDiff = today.difference(msgDay).inDays;
    if (dayDiff == 0) {
      return DateFormat('HH:mm').format(dt);
    }
    if (dayDiff == 1) {
      return 'Yesterday';
    }
    if (dayDiff > 1 && dayDiff < 7) {
      return DateFormat('EEE').format(dt);
    }
    return DateFormat('dd/MM/yy').format(dt);
  }

  Widget _buildActiveFriendsAndNotesStrip(
    List<FriendContact> friends,
    CloudeXAccount myAccount,
    _IMessagePalette palette,
  ) {
    final myNote = _messenger.selfStatusNote;
    final sortedFriends = List<FriendContact>.from(friends)
      ..sort((a, b) {
        final aNote = _messenger.statusNoteForUser(a.cloudexId).isNotEmpty;
        final bNote = _messenger.statusNoteForUser(b.cloudexId).isNotEmpty;
        if (aNote != bNote) return aNote ? -1 : 1;
        final aOn = a.isOnline || _messenger.onlineUserIds.contains(a.cloudexId);
        final bOn = b.isOnline || _messenger.onlineUserIds.contains(b.cloudexId);
        if (aOn != bOn) return aOn ? -1 : 1;
        return b.lastSeenMs.compareTo(a.lastSeenMs);
      });

    Widget stripTile({
      required Widget avatar,
      required String label,
      String? noteBubble,
      required VoidCallback onTap,
    }) {
      return Semantics(
        button: true,
        label: noteBubble != null && noteBubble.isNotEmpty
            ? '$label, status note: $noteBubble'
            : label,
        child: GestureDetector(
          onTap: onTap,
          child: SizedBox(
            width: 74,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (noteBubble != null && noteBubble.isNotEmpty)
                  Container(
                    margin: const EdgeInsets.only(bottom: 4),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(
                      color: palette.groupedSurface,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: palette.divider, width: 0.8),
                    ),
                    child: Text(
                      noteBubble,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: palette.primaryText,
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  )
                else
                  const SizedBox(height: 22),
                avatar,
                const SizedBox(height: 5),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: palette.primaryText,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return SizedBox(
      height: 102,
      child: ListView(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 2),
        children: [
          stripTile(
            noteBubble: 'Cloud',
            label: 'Saved',
            avatar: Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: palette.isDark
                    ? const Color(0xFF0A6CFF)
                    : const Color(0xFF005CE6),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                CupertinoIcons.bookmark_fill,
                color: Colors.white,
                size: 21,
              ),
            ),
            onTap: () {
              HapticFeedback.selectionClick();
              final savedPeer = _messenger.savedMessagesPeerForCurrentUser();
              _openChat(
                savedPeer,
                threadIdOverride: savedPeer.cloudexId,
              );
            },
          ),
          const SizedBox(width: 8),
          stripTile(
            noteBubble: myNote.isNotEmpty ? myNote : '+ Note',
            label: 'Your Note',
            avatar: Stack(
              clipBehavior: Clip.none,
              children: [
                _buildAvatarBadge(
                  displayName: myAccount.displayName.isNotEmpty
                      ? myAccount.displayName
                      : 'Me',
                  avatarUrl: '',
                  radius: 24,
                ),
                Positioned(
                  right: -2,
                  bottom: -2,
                  child: Container(
                    width: 18,
                    height: 18,
                    decoration: BoxDecoration(
                      color: palette.groupedSurface,
                      shape: BoxShape.circle,
                      border: Border.all(color: palette.divider),
                    ),
                    child: Icon(
                      myNote.isNotEmpty
                          ? CupertinoIcons.pencil
                          : CupertinoIcons.add,
                      size: 11,
                      color: palette.primaryText,
                    ),
                  ),
                ),
              ],
            ),
            onTap: () {
              HapticFeedback.selectionClick();
              showStatusNoteSheet(context);
            },
          ),
          for (final f in sortedFriends.take(18)) ...[
            const SizedBox(width: 8),
            () {
              final online = f.isOnline ||
                  _messenger.onlineUserIds.contains(f.cloudexId);
              final note = _messenger.statusNoteForUser(f.cloudexId);
              return stripTile(
                noteBubble: note.isNotEmpty ? note : null,
                label: f.displayName.split(' ').first,
                avatar: Stack(
                  children: [
                    _buildAvatarBadge(
                      displayName: f.displayName,
                      avatarUrl: f.avatarUrl,
                      radius: 24,
                    ),
                    if (online)
                      Positioned(
                        right: 1,
                        bottom: 1,
                        child: Container(
                          width: 12,
                          height: 12,
                          decoration: BoxDecoration(
                            color: palette.onlineGreen,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: palette.canvasBg,
                              width: 2,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                onTap: () => _openChat(MessengerService.peerFromContact(f)),
              );
            }(),
          ],
        ],
      ),
    );
  }

  Widget _buildStarredMessagesInbox(_IMessagePalette palette) {
    return FutureBuilder<List<StarredMessageEntry>>(
      future: _messenger.fetchStarredMessages(),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting &&
            !snap.hasData) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 48),
            child: Center(child: CupertinoActivityIndicator()),
          );
        }
        final items = snap.data ?? const <StarredMessageEntry>[];
        if (items.isEmpty) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 52, horizontal: 32),
            child: Center(
              child: Column(
                children: [
                  Icon(
                    CupertinoIcons.star,
                    color: palette.secondaryText,
                    size: 36,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'No Starred Messages',
                    style: TextStyle(
                      color: palette.primaryText,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Long-press any important chat bubble and tap Star Message to bookmark it here.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: palette.secondaryText,
                      fontSize: 13.5,
                    ),
                  ),
                ],
              ),
            ),
          );
        }
        return Column(
          children: [
            for (int i = 0; i < items.length; i++) ...[
              if (i > 0)
                Divider(
                  color: palette.divider,
                  height: 1,
                  indent: 72,
                ),
              () {
                final entry = items[i];
                final thread = _messenger.threadById(entry.threadId);
                final title = thread?.displayTitle ?? entry.senderName;
                return ListTile(
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  leading: CircleAvatar(
                    radius: 22,
                    backgroundColor: const Color(0xFFD97706),
                    child: const Icon(
                      CupertinoIcons.star_fill,
                      color: Colors.white,
                      size: 18,
                    ),
                  ),
                  title: Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.primaryText,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Text(
                        _formatChatTime(entry.message.createdAtMs),
                        style: TextStyle(
                          color: palette.secondaryText,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                  subtitle: Text(
                    '${entry.senderName}: ${entry.message.previewSummary}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: palette.secondaryText,
                      fontSize: 13.5,
                    ),
                  ),
                  onTap: () {
                    if (thread != null) {
                      _openThread(thread);
                    } else if (entry.threadId.startsWith('saved__')) {
                      final sp = _messenger.savedMessagesPeerForCurrentUser();
                      _openChat(sp, threadIdOverride: entry.threadId);
                    } else {
                      _openChat(
                        ChatPeer(
                          cloudexId: entry.message.senderId,
                          username: entry.message.senderId.toLowerCase(),
                          displayName: entry.senderName,
                        ),
                        threadIdOverride: entry.threadId,
                      );
                    }
                  },
                );
              }(),
            ],
          ],
        );
      },
    );
  }

  Widget _buildInboxFilterPills(_IMessagePalette palette) {
    final filters = <(String, String)>[
      ('all', 'All'),
      ('unread', 'Unread'),
      ('groups', 'Groups'),
      ('starred', 'Starred'),
    ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Row(
        children: [
          for (int idx = 0; idx < filters.length; idx++) ...[
            if (idx > 0) const SizedBox(width: 8),
            () {
              final key = filters[idx].$1;
              final label = filters[idx].$2;
              final selected = _inboxFilter == key;
              return Semantics(
                button: true,
                selected: selected,
                label: 'Filter $label chats',
                child: GestureDetector(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _inboxFilter = key);
                  },
                  child: LiquidGlass(
                    materialLevel: selected ? 3 : 1,
                    blur: selected ? 18 : 14,
                    refractStrength: selected ? 8.0 : 5.0,
                    chromaticStrength: 0.4,
                    enableJellyFeedback: false,
                    customShadows: selected
                        ? [
                            BoxShadow(
                              color: Colors.black.withValues(
                                  alpha: palette.isDark ? 0.45 : 0.12),
                              blurRadius: 8,
                              offset: const Offset(0, 3),
                            ),
                          ]
                        : const [],
                    borderRadius: BorderRadius.circular(999),
                    border: selected
                        ? Border.all(
                            color: palette.isDark
                                ? Colors.white.withValues(alpha: 0.30)
                                : Colors.black.withValues(alpha: 0.14),
                            width: 0.9,
                          )
                        : null,
                    tintColor: selected
                        ? (palette.isDark
                            ? const Color(0xFF343640).withValues(alpha: 0.92)
                            : const Color(0xFFFFFFFF).withValues(alpha: 0.96))
                        : palette.groupedSurface
                            .withValues(alpha: palette.isDark ? 0.58 : 0.80),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 7),
                    child: Text(
                      label,
                      style: TextStyle(
                        color: selected
                            ? (palette.isDark
                                ? Colors.white
                                : const Color(0xFF111318))
                            : palette.primaryText,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              );
            }(),
          ],
        ],
      ),
    );
  }

  Widget _buildChatsInbox(
    List<FriendContact> friends,
    String myId,
    _IMessagePalette palette,
  ) {
    final threadByIdMap = <String, ChatThreadSummary>{
      for (final t in _messenger.threads) t.threadId: t,
    };

    for (final f in friends) {
      final tid = MessengerService.threadIdFor(myId, f.cloudexId);
      threadByIdMap.putIfAbsent(
        tid,
        () => ChatThreadSummary(
          threadId: tid,
          peer: MessengerService.peerFromContact(f),
          updatedAtMs: f.updatedAt.millisecondsSinceEpoch,
        ),
      );
    }

    final archivedThreads = threadByIdMap.values
        .where((t) => t.isArchived && !t.isLocked)
        .toList()
      ..sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));

    final inbox = threadByIdMap.values.where((t) {
      if (t.isLocked || t.isArchived) return false;
      switch (_inboxFilter) {
        case 'unread':
          return t.hasUnread;
        case 'groups':
          return t.isGroup;
        default:
          return true;
      }
    }).toList()
      ..sort((a, b) {
        if (a.isPinned != b.isPinned) return a.isPinned ? -1 : 1;
        return b.updatedAtMs.compareTo(a.updatedAtMs);
      });

    Widget buildPinnedAiChatTile() {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => Navigator.of(context).push(
            CupertinoPageRoute(builder: (_) => const CloudexAiChatScreen()),
          ),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
            decoration: BoxDecoration(
              color: palette.groupedSurface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: palette.blueAction.withValues(alpha: 0.35),
                width: 0.9,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Color(0xFF3B82F6), Color(0xFF10B981)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    CupertinoIcons.sparkles,
                    color: Colors.white,
                    size: 21,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            'CloudeX AI',
                            style: TextStyle(
                              color: palette.primaryText,
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 1.5),
                            decoration: BoxDecoration(
                              color: const Color(0xFF10B981)
                                  .withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: const Text(
                              'CLOUD & OFFLINE',
                              style: TextStyle(
                                color: Color(0xFF10B981),
                                fontSize: 9,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Chat dengan AI, baca fail/gambar, atau uji Local AI offline',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.secondaryText,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  CupertinoIcons.chevron_right,
                  color: palette.secondaryText,
                  size: 15,
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (inbox.isEmpty && archivedThreads.isEmpty) {
      return Column(
        children: [
          if (_inboxFilter == 'all') buildPinnedAiChatTile(),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 32),
            child: Center(
              child: Column(
                children: [
                  Icon(
                    CupertinoIcons.chat_bubble_2,
                    color: palette.secondaryText,
                    size: 38,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _inboxFilter == 'all'
                        ? 'No Messages Yet'
                        : 'No ${_inboxFilter[0].toUpperCase()}${_inboxFilter.substring(1)} Chats',
                    style: TextStyle(
                      color: palette.primaryText,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _inboxFilter == 'all'
                        ? 'Search above by ID or username, or create a group chat or invite link.'
                        : 'Chats matching this filter appear here.',
                    textAlign: TextAlign.center,
                    style:
                        TextStyle(color: palette.secondaryText, fontSize: 13.5),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    }

    return Column(
      children: [
        if (_inboxFilter == 'all') buildPinnedAiChatTile(),
        if (_inboxFilter == 'all' && archivedThreads.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => _openArchivedChatsSheet(archivedThreads, friends, myId, palette),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                decoration: BoxDecoration(
                  color: palette.groupedSurface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: palette.divider, width: 0.7),
                ),
                child: Row(
                  children: [
                    Icon(
                      CupertinoIcons.archivebox_fill,
                      size: 18,
                      color: palette.blueAction,
                    ),
                    const SizedBox(width: 12),
                    Text(
                      'Archived',
                      style: TextStyle(
                        color: palette.primaryText,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '${archivedThreads.length}',
                      style: TextStyle(
                        color: palette.secondaryText,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      CupertinoIcons.chevron_right,
                      size: 14,
                      color: palette.secondaryText,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
        for (int i = 0; i < inbox.length; i++) ...[
          if (i > 0)
            Divider(
              color: palette.divider,
              height: 1,
              thickness: 0.5,
              indent: 84,
            ),
          Dismissible(
            key: ValueKey('archive_${inbox[i].threadId}'),
            direction: DismissDirection.endToStart,
            background: Container(
              color: palette.blueFill,
              alignment: Alignment.centerRight,
              padding: const EdgeInsets.symmetric(horizontal: 22),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(CupertinoIcons.archivebox_fill,
                      color: Colors.white, size: 18),
                  SizedBox(width: 6),
                  Text(
                    'Archive',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            confirmDismiss: (_) async {
              HapticFeedback.mediumImpact();
              final target = inbox[i];
              await _messenger.updateThreadPrefs(
                threadId: target.threadId,
                archived: true,
              );
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('Archived "${target.displayTitle}"'),
                    action: SnackBarAction(
                      label: 'Undo',
                      onPressed: () {
                        _messenger.updateThreadPrefs(
                          threadId: target.threadId,
                          archived: false,
                        );
                      },
                    ),
                  ),
                );
              }
              return false;
            },
            child: _buildInboxTile(inbox[i], friends, myId, palette),
          ),
        ],
      ],
    );
  }

  Future<void> _openArchivedChatsSheet(
    List<ChatThreadSummary> archived,
    List<FriendContact> friends,
    String myId,
    _IMessagePalette palette,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: palette.canvasBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => AnimatedBuilder(
        animation: _messenger,
        builder: (ctx, _) {
          final currentArchived = _messenger.threads
              .where((t) => t.isArchived && !t.isLocked)
              .toList()
            ..sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));
          return SafeArea(
            child: SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.72,
              child: Column(
                children: [
                  const SizedBox(height: 10),
                  Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: palette.divider,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
                    child: Row(
                      children: [
                        Text(
                          'Archived Chats (${currentArchived.length})',
                          style: TextStyle(
                            color: palette.primaryText,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const Spacer(),
                        IconButton(
                          onPressed: () => Navigator.pop(ctx),
                          icon: Icon(CupertinoIcons.xmark_circle_fill,
                              color: palette.secondaryText),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: currentArchived.isEmpty
                        ? Center(
                            child: Text(
                              'No archived chats',
                              style: TextStyle(color: palette.secondaryText),
                            ),
                          )
                        : ListView.separated(
                            itemCount: currentArchived.length,
                            separatorBuilder: (_, __) => Divider(
                              color: palette.divider,
                              height: 1,
                              indent: 84,
                            ),
                            itemBuilder: (_, idx) {
                              final t = currentArchived[idx];
                              return Dismissible(
                                key: ValueKey('unarchive_${t.threadId}'),
                                direction: DismissDirection.endToStart,
                                background: Container(
                                  color: palette.onlineGreen,
                                  alignment: Alignment.centerRight,
                                  padding: const EdgeInsets.symmetric(horizontal: 20),
                                  child: const Text(
                                    'Unarchive',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                confirmDismiss: (_) async {
                                  await _messenger.updateThreadPrefs(
                                    threadId: t.threadId,
                                    archived: false,
                                  );
                                  return false;
                                },
                                child: _buildInboxTile(t, friends, myId, palette),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _openHiddenLockedChats(
    List<FriendContact> friends,
    String myId,
    _IMessagePalette palette,
  ) async {
    final lockedThreads = _messenger.threads
        .where((t) => t.isLocked)
        .toList()
      ..sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));
    if (lockedThreads.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No locked chats. Long-press any chat to Lock it privately.'),
          ),
        );
      }
      return;
    }
    final unlocked = await _ensureThreadUnlocked(lockedThreads.first);
    if (!unlocked || !mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: palette.canvasBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => AnimatedBuilder(
        animation: _messenger,
        builder: (ctx, _) {
          final currentLocked = _messenger.threads
              .where((t) => t.isLocked)
              .toList()
            ..sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));
          return SafeArea(
            child: SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.68,
              child: Column(
                children: [
                  const SizedBox(height: 10),
                  Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: palette.divider,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
                    child: Row(
                      children: [
                        Icon(CupertinoIcons.lock_shield_fill,
                            size: 18, color: palette.blueAction),
                        const SizedBox(width: 8),
                        Text(
                          'Locked Chats (${currentLocked.length})',
                          style: TextStyle(
                            color: palette.primaryText,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const Spacer(),
                        IconButton(
                          onPressed: () => Navigator.pop(ctx),
                          icon: Icon(CupertinoIcons.xmark_circle_fill,
                              color: palette.secondaryText),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ListView.separated(
                      itemCount: currentLocked.length,
                      separatorBuilder: (_, __) => Divider(
                        color: palette.divider,
                        height: 1,
                        indent: 84,
                      ),
                      itemBuilder: (_, idx) =>
                          _buildInboxTile(currentLocked[idx], friends, myId, palette),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildInboxTile(
    ChatThreadSummary thread,
    List<FriendContact> friends,
    String myId,
    _IMessagePalette palette,
  ) {
    final isSaved = thread.threadId.startsWith('saved__');
    final peer = thread.peer;
    final online = !thread.isGroup &&
        !isSaved &&
        (peer.online || _messenger.onlineUserIds.contains(peer.cloudexId));
    final last = thread.lastMessage;
    final fontScale = _messenger.preferences.fontScaleFactor;

    String preview;
    if (thread.isLocked) {
      preview = 'Locked conversation · Tap to unlock';
    } else if (thread.isPeerTyping) {
      preview = 'Typing...';
    } else if (last != null) {
      final senderLabel = last.senderId == myId
          ? 'You'
          : _messenger.resolveSenderDisplayName(last.senderId, thread: thread);
      final showPrefix = last.msgType != ChatMessageType.system &&
          last.msgType != ChatMessageType.callEvent &&
          (last.senderId == myId || thread.isGroup);
      preview =
          showPrefix ? '$senderLabel: ${last.previewSummary}' : last.previewSummary;
    } else if (thread.isGroup) {
      preview = '${thread.memberCount} members';
    } else {
      preview = '@${peer.username}';
    }

    FriendContact? matchedFriend;
    for (final f in friends) {
      if (f.cloudexId == peer.cloudexId) {
        matchedFriend = f;
        break;
      }
    }
    final resolvedTitle = (!thread.isGroup &&
            matchedFriend != null &&
            matchedFriend.displayName.trim().isNotEmpty &&
            (thread.displayTitle == peer.cloudexId ||
                thread.displayTitle.trim().isEmpty))
        ? matchedFriend.displayName
        : thread.displayTitle;
    final resolvedUsername = peer.username.isNotEmpty
        ? peer.username
        : (matchedFriend?.username ?? '');
    final resolvedAvatarUrl = peer.avatarUrl.trim().isNotEmpty
        ? peer.avatarUrl.trim()
        : (matchedFriend?.avatarUrl.trim() ?? '');

    final baseColor = _avatarColor(
      resolvedTitle,
      hexOverride: thread.isGroup ? thread.avatarColor : null,
    );

    final isOutgoing = last != null && last.senderId == myId;
    final unreadCount =
        thread.unreadCount > 0 ? thread.unreadCount : (thread.hasUnread ? 1 : 0);

    return InkWell(
      onTap: () => _openThread(thread),
      onLongPress: () => _showThreadActionsSheet(thread, friends),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 11, 16, 11),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Stack(
              children: [
                if (isSaved)
                  CircleAvatar(
                    radius: 26,
                    backgroundColor: palette.isDark
                        ? const Color(0xFF0A6CFF)
                        : const Color(0xFF005CE6),
                    child: const Icon(
                      CupertinoIcons.bookmark_fill,
                      color: Colors.white,
                      size: 22,
                    ),
                  )
                else
                  _buildAvatarBadge(
                    displayName: resolvedTitle,
                    avatarUrl: resolvedAvatarUrl,
                    localGroupPath: thread.isGroup && !kIsWeb
                        ? _messenger.groupAvatarPathFor(thread.threadId)
                        : null,
                    isGroup: thread.isGroup,
                    radius: 26,
                    bgOverride: baseColor,
                  ),
                if (online)
                  Positioned(
                    right: 1,
                    bottom: 1,
                    child: Container(
                      width: 13,
                      height: 13,
                      decoration: BoxDecoration(
                        color: palette.onlineGreen,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: palette.canvasBg,
                          width: 2.2,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          resolvedTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.primaryText,
                            fontWeight: thread.hasUnread
                                ? FontWeight.w700
                                : FontWeight.w600,
                            fontSize: 15.5 * fontScale,
                            letterSpacing: -0.2,
                          ),
                        ),
                      ),
                      if (!thread.isGroup &&
                          resolvedUsername.isNotEmpty &&
                          resolvedUsername.toLowerCase() !=
                              resolvedTitle.toLowerCase()) ...[
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            '@$resolvedUsername',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: palette.secondaryText,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                      if (thread.isGroup) ...[
                        const SizedBox(width: 5),
                        Text(
                          '(${thread.memberCount})',
                          style: TextStyle(
                            color: palette.secondaryText,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                      if (thread.isMuted) ...[
                        const SizedBox(width: 5),
                        Icon(
                          CupertinoIcons.bell_slash_fill,
                          color: palette.secondaryText,
                          size: 12.5,
                        ),
                      ],
                      if (thread.isLocked) ...[
                        const SizedBox(width: 5),
                        Icon(
                          CupertinoIcons.lock_fill,
                          color: palette.secondaryText,
                          size: 12.5,
                        ),
                      ],
                      if (thread.vanishSeconds != 0) ...[
                        const SizedBox(width: 5),
                        Icon(
                          CupertinoIcons.timer,
                          color: palette.blueAction,
                          size: 13.5,
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      if (isOutgoing && !thread.isLocked && !thread.isPeerTyping) ...[
                        Icon(
                          last.status == 'read' || last.status == 'delivered'
                              ? Icons.done_all_rounded
                              : Icons.done_rounded,
                          size: 15,
                          color: last.status == 'read'
                              ? palette.blueAction
                              : palette.secondaryText,
                        ),
                        const SizedBox(width: 4),
                      ],
                      Expanded(
                        child: Text(
                          preview,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: thread.isPeerTyping
                                ? palette.blueAction
                                : (thread.hasUnread
                                    ? palette.primaryText
                                    : palette.secondaryText),
                            fontWeight: thread.hasUnread
                                ? FontWeight.w600
                                : FontWeight.w400,
                            fontSize: 13.8 * fontScale,
                            height: 1.25,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  last != null
                      ? _formatChatTime(last.createdAtMs)
                      : _formatChatTime(thread.updatedAtMs),
                  style: TextStyle(
                    color: unreadCount > 0
                        ? palette.blueAction
                        : palette.secondaryText,
                    fontSize: 11.5,
                    fontWeight: unreadCount > 0
                        ? FontWeight.w700
                        : FontWeight.w500,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 5),
                SizedBox(
                  height: 20,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (thread.isPinned) ...[
                        Icon(
                          CupertinoIcons.pin_fill,
                          color: palette.secondaryText,
                          size: 12.5,
                        ),
                        if (unreadCount > 0) const SizedBox(width: 5),
                      ],
                      if (unreadCount > 0)
                        Container(
                          height: 20,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          constraints: const BoxConstraints(minWidth: 20),
                          decoration: BoxDecoration(
                            color: palette.blueFill,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            unreadCount > 99 ? '99+' : '$unreadCount',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              height: 1.0,
                              fontWeight: FontWeight.w700,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCallsTab(
    List<CallLogEntry> callLogs,
    _IMessagePalette palette,
  ) {
    if (callLogs.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 64, horizontal: 28),
        child: Center(
          child: Column(
            children: [
              Icon(
                CupertinoIcons.phone,
                color: palette.secondaryText,
                size: 38,
              ),
              const SizedBox(height: 12),
              Text(
                'No Recent Calls',
                style: TextStyle(
                  color: palette.primaryText,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Open a conversation to start an audio or video call.',
                textAlign: TextAlign.center,
                style: TextStyle(color: palette.secondaryText, fontSize: 13.5),
              ),
            ],
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: LiquidGlass(
        materialLevel: 1,
        blur: 16,
        refractStrength: 7.0,
        chromaticStrength: 0.35,
        enableJellyFeedback: false,
        borderRadius: BorderRadius.circular(18),
        tintColor: palette.groupedSurface
            .withValues(alpha: palette.isDark ? 0.68 : 0.88),
        border: Border.all(
          color: palette.isDark
              ? Colors.white.withValues(alpha: 0.12)
              : Colors.black.withValues(alpha: 0.08),
        ),
        padding: EdgeInsets.zero,
        child: Material(
          color: Colors.transparent,
          child: Column(
            children: [
              for (int i = 0; i < callLogs.length; i++) ...[
                if (i > 0)
                  Divider(color: palette.divider, height: 1, indent: 68),
                ListTile(
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                  leading: _buildAvatarBadge(
                    displayName: callLogs[i].peer.displayName,
                    avatarUrl: callLogs[i].peer.avatarUrl,
                    radius: 21,
                  ),
                  title: Text(
                    callLogs[i].peer.displayName,
                    style: TextStyle(
                      color: (callLogs[i].status == 'missed' ||
                              callLogs[i].status == 'declined')
                          ? palette.destructiveRed
                          : palette.primaryText,
                      fontWeight: FontWeight.w600,
                      fontSize: 15.5,
                    ),
                  ),
                  subtitle: Row(
                    children: [
                      Icon(
                        callLogs[i].isOutgoing
                            ? CupertinoIcons.arrow_up_right
                            : CupertinoIcons.arrow_down_left,
                        size: 13,
                        color: palette.secondaryText,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '${callLogs[i].isVideo ? 'Video' : 'Audio'} · ${_formatChatTime(callLogs[i].startedAtMs)}',
                        style: TextStyle(
                          color: palette.secondaryText,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CupertinoButton(
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(44, 44),
                        onPressed: () =>
                            _startDirectCall(callLogs[i].peer, isVideo: false),
                        child: Icon(
                          CupertinoIcons.phone_fill,
                          color: palette.primaryText,
                          size: 20,
                        ),
                      ),
                      CupertinoButton(
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(44, 44),
                        onPressed: () =>
                            _startDirectCall(callLogs[i].peer, isVideo: true),
                        child: Icon(
                          CupertinoIcons.videocam_fill,
                          color: palette.primaryText,
                          size: 22,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRequestsList(
    List<FriendContact> incoming,
    List<FriendContact> outgoing,
    List<FriendContact> blocked,
    _IMessagePalette palette,
    int requestTotal,
  ) {
    if (requestTotal == 0 && blocked.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 64),
        child: Center(
          child: Text(
            'No pending friend requests.',
            style: TextStyle(color: palette.secondaryText, fontSize: 14),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (incoming.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
              child: Text(
                'INCOMING',
                style: TextStyle(
                  color: palette.secondaryText,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            LiquidGlass(
              materialLevel: 1,
              blur: 16,
              refractStrength: 7.0,
              chromaticStrength: 0.35,
              enableJellyFeedback: false,
              borderRadius: BorderRadius.circular(18),
              tintColor: palette.groupedSurface
                  .withValues(alpha: palette.isDark ? 0.68 : 0.88),
              border: Border.all(
                color: palette.isDark
                    ? Colors.white.withValues(alpha: 0.12)
                    : Colors.black.withValues(alpha: 0.08),
              ),
              padding: EdgeInsets.zero,
              child: Material(
                color: Colors.transparent,
                child: Column(
                  children: [
                    for (int i = 0; i < incoming.length; i++) ...[
                      if (i > 0)
                        Divider(color: palette.divider, height: 1, indent: 68),
                      InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => _openFriendProfile(context, incoming[i]),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 10),
                          child: Row(
                            children: [
                              _buildAvatarBadge(
                                displayName: incoming[i].displayName,
                                avatarUrl: incoming[i].avatarUrl,
                                radius: 21,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      incoming[i].displayName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: palette.primaryText,
                                        fontWeight: FontWeight.w600,
                                        fontSize: 15.5,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '@${incoming[i].username}',
                                      style: TextStyle(
                                        color: palette.secondaryText,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              CupertinoButton(
                                padding: EdgeInsets.zero,
                                minimumSize: const Size(44, 44),
                                onPressed: () => _service.rejectOrCancelRequest(
                                    incoming[i].cloudexId),
                                child: Icon(
                                  CupertinoIcons.xmark_circle,
                                  color: palette.secondaryText,
                                  size: 22,
                                ),
                              ),
                              const SizedBox(width: 4),
                              GestureDetector(
                                onTap: () => _service
                                    .acceptFriendRequest(incoming[i].cloudexId),
                                child: LiquidGlass(
                                  materialLevel: 3,
                                  blur: 14,
                                  enableJellyFeedback: false,
                                  borderRadius: BorderRadius.circular(18),
                                  tintColor: (palette.isDark
                                          ? const Color(0xFFF4F4F6)
                                          : const Color(0xFF18181B))
                                      .withValues(alpha: 0.94),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 14, vertical: 8),
                                  child: Text(
                                    'Accept',
                                    style: TextStyle(
                                      color: palette.isDark
                                          ? const Color(0xFF111318)
                                          : Colors.white,
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
          if (outgoing.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
              child: Text(
                'SENT',
                style: TextStyle(
                  color: palette.secondaryText,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            LiquidGlass(
              materialLevel: 1,
              blur: 16,
              refractStrength: 7.0,
              chromaticStrength: 0.35,
              enableJellyFeedback: false,
              borderRadius: BorderRadius.circular(18),
              tintColor: palette.groupedSurface
                  .withValues(alpha: palette.isDark ? 0.68 : 0.88),
              border: Border.all(
                color: palette.isDark
                    ? Colors.white.withValues(alpha: 0.12)
                    : Colors.black.withValues(alpha: 0.08),
              ),
              padding: EdgeInsets.zero,
              child: Material(
                color: Colors.transparent,
                child: Column(
                  children: [
                    for (int i = 0; i < outgoing.length; i++) ...[
                      if (i > 0)
                        Divider(color: palette.divider, height: 1, indent: 68),
                      ListTile(
                        onTap: () => _openFriendProfile(context, outgoing[i]),
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 4),
                        leading: _buildAvatarBadge(
                          displayName: outgoing[i].displayName,
                          avatarUrl: outgoing[i].avatarUrl,
                          radius: 21,
                        ),
                        title: Text(
                          outgoing[i].displayName,
                          style: TextStyle(
                            color: palette.primaryText,
                            fontWeight: FontWeight.w600,
                            fontSize: 15.5,
                          ),
                        ),
                        subtitle: Text(
                          'Pending · ${outgoing[i].cloudexId}',
                          style: TextStyle(
                            color: palette.secondaryText,
                            fontSize: 13,
                          ),
                        ),
                        trailing: TextButton(
                          style: TextButton.styleFrom(
                            minimumSize: const Size(64, 44),
                          ),
                          onPressed: () => _service
                              .rejectOrCancelRequest(outgoing[i].cloudexId),
                          child: Text(
                            'Cancel',
                            style: TextStyle(
                              color: palette.destructiveRed,
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
          if (blocked.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
              child: Text(
                'BLOCKED',
                style: TextStyle(
                  color: palette.secondaryText,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            LiquidGlass(
              materialLevel: 1,
              blur: 16,
              refractStrength: 7.0,
              chromaticStrength: 0.35,
              enableJellyFeedback: false,
              borderRadius: BorderRadius.circular(18),
              tintColor: palette.groupedSurface
                  .withValues(alpha: palette.isDark ? 0.68 : 0.88),
              border: Border.all(
                color: palette.isDark
                    ? Colors.white.withValues(alpha: 0.12)
                    : Colors.black.withValues(alpha: 0.08),
              ),
              padding: EdgeInsets.zero,
              child: Material(
                color: Colors.transparent,
                child: Column(
                  children: [
                    for (int i = 0; i < blocked.length; i++) ...[
                      if (i > 0)
                        Divider(color: palette.divider, height: 1, indent: 16),
                      ListTile(
                        onTap: () => _openFriendProfile(context, blocked[i]),
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 2),
                        title: Text(
                          blocked[i].displayName,
                          style: TextStyle(color: palette.primaryText),
                        ),
                        subtitle: Text(
                          blocked[i].cloudexId,
                          style: TextStyle(
                            color: palette.secondaryText,
                            fontSize: 13,
                          ),
                        ),
                        trailing: TextButton(
                          style: TextButton.styleFrom(
                            minimumSize: const Size(64, 44),
                          ),
                          onPressed: () =>
                              _service.unblockUser(blocked[i].cloudexId),
                          child: Text(
                            'Unblock',
                            style: TextStyle(color: palette.primaryText),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSharedWithYouHub(
    List<SharedFileTransfer> transfers,
    CloudState cloudState,
    _IMessagePalette palette,
  ) {
    final chatShared = _messenger.collectSharedItems();
    final filterChips = <(String, String)>[
      ('all', 'All'),
      ('cloud', 'Cloud Files'),
      ('media', 'Media'),
      ('links', 'Links'),
      ('transfers', 'Transfers'),
    ];

    final filteredChat = chatShared.where((item) {
      if (_sharedFilter == 'cloud') return item.kind == SharedMediaKind.cloudFile;
      if (_sharedFilter == 'media') return item.kind == SharedMediaKind.media;
      if (_sharedFilter == 'links') return item.kind == SharedMediaKind.link;
      if (_sharedFilter == 'transfers') return false;
      return true;
    }).toList();

    final showTransfers =
        _sharedFilter == 'all' || _sharedFilter == 'transfers';
    final hasAny =
        filteredChat.isNotEmpty || (showTransfers && transfers.isNotEmpty);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Shared With You',
                style: TextStyle(
                  color: palette.primaryText,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            GestureDetector(
              onTap: () => _showSmartInvitesSheet(context, cloudState),
              child: LiquidGlass(
                materialLevel: 2,
                blur: 18,
                refractStrength: 8.0,
                chromaticStrength: 0.4,
                enableJellyFeedback: false,
                borderRadius: BorderRadius.circular(999),
                tintColor: palette.groupedSurface
                    .withValues(alpha: palette.isDark ? 0.78 : 0.92),
                border: Border.all(
                  color: palette.isDark
                      ? Colors.white.withValues(alpha: 0.16)
                      : Colors.black.withValues(alpha: 0.08),
                ),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                child: Text(
                  'Create File Link',
                  style: TextStyle(
                    color: palette.primaryText,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 40,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: filterChips.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, idx) {
              final k = filterChips[idx].$1;
              final label = filterChips[idx].$2;
              final selected = _sharedFilter == k;
              return GestureDetector(
                onTap: () => setState(() => _sharedFilter = k),
                child: LiquidGlass(
                  materialLevel: selected ? 3 : 1,
                  blur: selected ? 18 : 14,
                  refractStrength: selected ? 8.0 : 5.0,
                  chromaticStrength: 0.35,
                  enableJellyFeedback: false,
                  borderRadius: BorderRadius.circular(999),
                  border: selected
                      ? Border.all(
                          color: palette.isDark
                              ? Colors.white.withValues(alpha: 0.28)
                              : Colors.black.withValues(alpha: 0.14),
                          width: 0.9,
                        )
                      : null,
                  tintColor: selected
                      ? (palette.isDark
                          ? const Color(0xFF343640).withValues(alpha: 0.92)
                          : const Color(0xFFFFFFFF).withValues(alpha: 0.96))
                      : palette.groupedSurface
                          .withValues(alpha: palette.isDark ? 0.58 : 0.80),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                  child: Center(
                    child: Text(
                      label,
                      style: TextStyle(
                        color: selected
                            ? (palette.isDark
                                ? Colors.white
                                : const Color(0xFF111318))
                            : palette.primaryText,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 14),
        if (!hasAny)
          _buildTransfersList(const [], cloudState, palette)
        else ...[
          if (filteredChat.isNotEmpty) ...[
            Text(
              'FROM CONVERSATIONS',
              style: TextStyle(
                color: palette.secondaryText,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.6,
              ),
            ),
            const SizedBox(height: 8),
            LiquidGlass(
              materialLevel: 1,
              blur: 16,
              refractStrength: 7.0,
              chromaticStrength: 0.35,
              enableJellyFeedback: false,
              borderRadius: BorderRadius.circular(18),
              tintColor: palette.groupedSurface
                  .withValues(alpha: palette.isDark ? 0.68 : 0.88),
              border: Border.all(
                color: palette.isDark
                    ? Colors.white.withValues(alpha: 0.12)
                    : Colors.black.withValues(alpha: 0.08),
              ),
              padding: EdgeInsets.zero,
              child: Material(
                color: Colors.transparent,
                child: Column(
                  children: [
                    for (int i = 0; i < filteredChat.length; i++) ...[
                      if (i > 0)
                        Divider(color: palette.divider, height: 1, indent: 16),
                      _buildSharedConversationRow(
                        filteredChat[i],
                        cloudState,
                        palette,
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],
          if (showTransfers && transfers.isNotEmpty) ...[
            Text(
              'DIRECT E2EE TRANSFERS',
              style: TextStyle(
                color: palette.secondaryText,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.6,
              ),
            ),
            const SizedBox(height: 8),
            _buildTransfersList(transfers, cloudState, palette),
          ],
        ],
      ],
    );
  }

  Widget _buildSharedConversationRow(
    SharedMediaEntry item,
    CloudState cloudState,
    _IMessagePalette palette,
  ) {
    final icon = item.kind == SharedMediaKind.cloudFile
        ? CupertinoIcons.cloud_fill
        : item.kind == SharedMediaKind.link
            ? CupertinoIcons.link
            : CupertinoIcons.photo_fill;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: palette.blueFill.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(icon, color: palette.blueAction, size: 19),
      ),
      title: Text(
        item.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: palette.primaryText,
          fontSize: 14.5,
          fontWeight: FontWeight.w600,
        ),
      ),
      subtitle: Text(
        '${item.senderName} · ${_formatChatTime(item.timestampMs)}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: palette.secondaryText, fontSize: 12.5),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (item.url != null && item.url!.isNotEmpty)
            IconButton(
              tooltip: 'Copy link',
              icon: Icon(
                CupertinoIcons.doc_on_doc,
                color: palette.blueAction,
                size: 18,
              ),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: item.url!));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Copied link to clipboard.')),
                );
              },
            ),
          IconButton(
            tooltip: 'Open conversation',
            icon: Icon(
              CupertinoIcons.chat_bubble_text_fill,
              color: palette.blueAction,
              size: 18,
            ),
            onPressed: () {
              final thread = _messenger.threadById(item.threadId);
              if (thread != null) _openThread(thread);
            },
          ),
        ],
      ),
    );
  }

  Widget _buildTransfersList(
    List<SharedFileTransfer> transfers,
    CloudState cloudState,
    _IMessagePalette palette,
  ) {
    if (transfers.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 64, horizontal: 28),
        child: Center(
          child: Column(
            children: [
              Icon(
                CupertinoIcons.paperplane,
                color: palette.secondaryText,
                size: 36,
              ),
              const SizedBox(height: 12),
              Text(
                'No Shared Files',
                style: TextStyle(
                  color: palette.primaryText,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Encrypted files you send or receive appear here.',
                textAlign: TextAlign.center,
                style: TextStyle(color: palette.secondaryText, fontSize: 13.5),
              ),
              const SizedBox(height: 18),
              CupertinoButton(
                color: palette.blueFill,
                borderRadius: BorderRadius.circular(18),
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                minimumSize: const Size(120, 44),
                onPressed: () => _showShareFileModal(context),
                child: const Text(
                  'Share a File',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: palette.groupedSurface,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          for (int i = 0; i < transfers.length; i++) ...[
            if (i > 0)
              Divider(color: palette.divider, height: 1, indent: 16),
            _buildTransferRow(transfers[i], cloudState, palette),
          ],
        ],
      ),
    );
  }

  Widget _buildTransferRow(
    SharedFileTransfer t,
    CloudState cloudState,
    _IMessagePalette palette,
  ) {
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(CupertinoIcons.lock_shield_fill,
                  color: palette.blueAction, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  t.filename,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.primaryText,
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                  ),
                ),
              ),
              Text(
                t.isImported ? 'Imported' : 'Encrypted',
                style: TextStyle(
                  color:
                      t.isImported ? palette.onlineGreen : palette.blueAction,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            '${t.senderName} to ${t.recipientName}',
            style: TextStyle(color: palette.secondaryText, fontSize: 13),
          ),
          const SizedBox(height: 2),
          Text(
            '${t.expiryOption.label} · SHA ${t.sha256Checksum.substring(0, 10)}',
            style: TextStyle(color: palette.secondaryText, fontSize: 12),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(64, 44)),
                onPressed: () =>
                    _service.revokeTransfer(t.transferId, cloudState),
                child: Text(
                  'Remove',
                  style: TextStyle(
                    color: palette.destructiveRed,
                    fontSize: 13.5,
                  ),
                ),
              ),
              if (!t.isImported) ...[
                const SizedBox(width: 8),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: palette.blueFill,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    minimumSize: const Size(100, 44),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: () async {
                    try {
                      final result = await _service.importSharedTransfer(
                        transfer: t,
                        cloudState: cloudState,
                      );
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            backgroundColor: AppSemanticColors.success,
                            content: Text(
                              'Verified and imported "${t.filename}" into ${result.categoryLabel}.',
                            ),
                          ),
                        );
                      }
                    } catch (e) {
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            backgroundColor: AppSemanticColors.error,
                            content: Text('Import failed: $e'),
                          ),
                        );
                      }
                    }
                  },
                  icon: const Icon(CupertinoIcons.arrow_down_doc, size: 15),
                  label: const Text(
                    'Import',
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _FriendProfileScreen extends StatelessWidget {
  final FriendContact contact;
  final Color avatarColor;
  final FriendsSharingService service;
  final void Function(FriendContact friend) onShareWithFriend;

  const _FriendProfileScreen({
    required this.contact,
    required this.avatarColor,
    required this.service,
    required this.onShareWithFriend,
  });

  FriendContact _resolveLiveContact() {
    for (final list in [
      service.acceptedFriends,
      service.incomingRequests,
      service.outgoingRequests,
      service.blockedUsers,
    ]) {
      for (final f in list) {
        if (f.cloudexId == contact.cloudexId) return f;
      }
    }
    return contact;
  }

  String _statusLabel(FriendStatus status) {
    switch (status) {
      case FriendStatus.accepted:
        return 'Connected';
      case FriendStatus.incomingPending:
        return 'Incoming Request';
      case FriendStatus.outgoingPending:
        return 'Request Sent';
      case FriendStatus.blocked:
        return 'Blocked';
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette =
        _IMessagePalette.of(context, prefs: MessengerService.instance.preferences);
    final cloudState = context.watch<CloudState>();

    return AnimatedBuilder(
      animation: service,
      builder: (context, _) {
        final live = _resolveLiveContact();
        final isAccepted =
            service.acceptedFriends.any((f) => f.cloudexId == live.cloudexId);
        final isIncoming =
            service.incomingRequests.any((f) => f.cloudexId == live.cloudexId);
        final isOutgoing =
            service.outgoingRequests.any((f) => f.cloudexId == live.cloudexId);
        final isBlocked =
            service.blockedUsers.any((f) => f.cloudexId == live.cloudexId);

        final status = isAccepted
            ? FriendStatus.accepted
            : (isIncoming
                ? FriendStatus.incomingPending
                : (isOutgoing
                    ? FriendStatus.outgoingPending
                    : (isBlocked ? FriendStatus.blocked : live.status)));

        final sharedWithFriend = service.activeTransfers
            .where((t) =>
                t.senderId == live.cloudexId || t.recipientId == live.cloudexId)
            .toList();

        return Scaffold(
          backgroundColor: palette.canvasBg,
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 2, 8, 0),
                      child: SizedBox(
                        height: 44,
                        child: Row(
                          children: [
                            CupertinoButton(
                              padding: EdgeInsets.zero,
                              minimumSize: const Size(44, 44),
                              onPressed: () => Navigator.of(context).pop(),
                              child: Icon(
                                CupertinoIcons.chevron_back,
                                color: palette.blueAction,
                                size: 25,
                              ),
                            ),
                            const Spacer(),
                            CupertinoButton(
                              padding: EdgeInsets.zero,
                              minimumSize: const Size(44, 44),
                              onPressed: () => _showContactActions(
                                context,
                                live,
                                isAccepted,
                                isBlocked,
                                palette,
                              ),
                              child: Icon(
                                CupertinoIcons.ellipsis_circle,
                                color: palette.blueAction,
                                size: 22,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Expanded(
                      child: ListView(
                        physics: const BouncingScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 36),
                        children: [
                          Center(
                            child: Column(
                              children: [
                                CircleAvatar(
                                  radius: 44,
                                  backgroundColor: avatarColor,
                                  child: Text(
                                    live.displayName.characters.first
                                        .toUpperCase(),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 34,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  live.displayName,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: palette.primaryText,
                                    fontSize: 26,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.4,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  '@${live.username} · ${_statusLabel(status)}',
                                  style: TextStyle(
                                    color: palette.secondaryText,
                                    fontSize: 14,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 20),
                          // iOS Contact Action Squircles
                          Row(
                            children: [
                              if (isAccepted) ...[
                                Expanded(
                                  child: _buildContactTile(
                                    icon: CupertinoIcons.chat_bubble_fill,
                                    label: 'message',
                                    surface: palette.groupedSurface,
                                    iconColor: palette.blueAction,
                                    textColor: palette.blueAction,
                                    onTap: () {
                                      Navigator.of(context).push(
                                        CupertinoPageRoute(
                                          builder: (_) =>
                                              ChatConversationScreen(
                                            peer: MessengerService
                                                .peerFromContact(live),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: _buildContactTile(
                                    icon: CupertinoIcons.phone_fill,
                                    label: 'call',
                                    surface: palette.groupedSurface,
                                    iconColor: palette.blueAction,
                                    textColor: palette.blueAction,
                                    onTap: () async {
                                      final nav = Navigator.of(context);
                                      final ok = await WebRtcCallService
                                          .instance
                                          .startCall(
                                        MessengerService.peerFromContact(live),
                                        isVideo: false,
                                      );
                                      if (ok && context.mounted) {
                                        await nav.push(
                                          CupertinoPageRoute(
                                            builder: (_) =>
                                                const WebRtcCallScreen(),
                                          ),
                                        );
                                      }
                                    },
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: _buildContactTile(
                                    icon: CupertinoIcons.videocam_fill,
                                    label: 'video',
                                    surface: palette.groupedSurface,
                                    iconColor: palette.blueAction,
                                    textColor: palette.blueAction,
                                    onTap: () async {
                                      final nav = Navigator.of(context);
                                      final ok = await WebRtcCallService
                                          .instance
                                          .startCall(
                                        MessengerService.peerFromContact(live),
                                        isVideo: true,
                                      );
                                      if (ok && context.mounted) {
                                        await nav.push(
                                          CupertinoPageRoute(
                                            builder: (_) =>
                                                const WebRtcCallScreen(),
                                          ),
                                        );
                                      }
                                    },
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: _buildContactTile(
                                    icon: CupertinoIcons.paperplane_fill,
                                    label: 'file',
                                    surface: palette.groupedSurface,
                                    iconColor: palette.blueAction,
                                    textColor: palette.blueAction,
                                    onTap: () => onShareWithFriend(live),
                                  ),
                                ),
                              ] else if (isIncoming) ...[
                                Expanded(
                                  child: _buildContactTile(
                                    icon: CupertinoIcons.checkmark_alt,
                                    label: 'accept',
                                    surface: palette.blueFill,
                                    iconColor: Colors.white,
                                    textColor: Colors.white,
                                    onTap: () => service
                                        .acceptFriendRequest(live.cloudexId),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: _buildContactTile(
                                    icon: CupertinoIcons.xmark,
                                    label: 'decline',
                                    surface: palette.groupedSurface,
                                    iconColor: palette.destructiveRed,
                                    textColor: palette.destructiveRed,
                                    onTap: () async {
                                      await service.rejectOrCancelRequest(
                                          live.cloudexId);
                                      if (context.mounted) {
                                        Navigator.of(context).pop();
                                      }
                                    },
                                  ),
                                ),
                              ] else if (isOutgoing) ...[
                                Expanded(
                                  child: _buildContactTile(
                                    icon: CupertinoIcons.xmark_circle_fill,
                                    label: 'cancel request',
                                    surface: palette.groupedSurface,
                                    iconColor: palette.destructiveRed,
                                    textColor: palette.destructiveRed,
                                    onTap: () async {
                                      await service.rejectOrCancelRequest(
                                          live.cloudexId);
                                      if (context.mounted) {
                                        Navigator.of(context).pop();
                                      }
                                    },
                                  ),
                                ),
                              ] else if (isBlocked) ...[
                                Expanded(
                                  child: _buildContactTile(
                                    icon: CupertinoIcons.hand_raised_slash_fill,
                                    label: 'unblock',
                                    surface: palette.groupedSurface,
                                    iconColor: palette.blueAction,
                                    textColor: palette.blueAction,
                                    onTap: () =>
                                        service.unblockUser(live.cloudexId),
                                  ),
                                ),
                              ] else ...[
                                Expanded(
                                  child: _buildContactTile(
                                    icon: CupertinoIcons.person_badge_plus_fill,
                                    label: 'add friend',
                                    surface: palette.blueFill,
                                    iconColor: Colors.white,
                                    textColor: Colors.white,
                                    onTap: () => service.sendFriendRequest(live),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 22),
                          // Inset Grouped Details
                          Container(
                            decoration: BoxDecoration(
                              color: palette.groupedSurface,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Column(
                              children: [
                                _buildInfoRow(
                                  label: 'CloudeX ID',
                                  value: live.cloudexId,
                                  palette: palette,
                                  onTap: () {
                                    Clipboard.setData(
                                      ClipboardData(text: live.cloudexId),
                                    );
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content:
                                            Text('Copied ${live.cloudexId}'),
                                      ),
                                    );
                                  },
                                ),
                                Divider(
                                    color: palette.divider,
                                    height: 1,
                                    indent: 16),
                                _buildInfoRow(
                                  label: 'Username',
                                  value: '@${live.username}',
                                  palette: palette,
                                ),
                                Divider(
                                    color: palette.divider,
                                    height: 1,
                                    indent: 16),
                                _buildInfoRow(
                                  label: 'Encryption',
                                  value: 'AES-256-GCM',
                                  palette: palette,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 22),
                          Padding(
                            padding: const EdgeInsets.only(left: 4, bottom: 8),
                            child: Text(
                              'SHARED FILES',
                              style: TextStyle(
                                color: palette.secondaryText,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Material(
                            color: palette.groupedSurface,
                            borderRadius: BorderRadius.circular(12),
                            clipBehavior: Clip.antiAlias,
                            child: sharedWithFriend.isEmpty
                                ? Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 16,
                                    ),
                                    child: Text(
                                      'No shared files with ${live.displayName} yet.',
                                      style: TextStyle(
                                        color: palette.secondaryText,
                                        fontSize: 14,
                                      ),
                                    ),
                                  )
                                : Column(
                                    children: [
                                      for (int i = 0;
                                          i < sharedWithFriend.length;
                                          i++) ...[
                                        if (i > 0)
                                          Divider(
                                            color: palette.divider,
                                            height: 1,
                                            indent: 52,
                                          ),
                                        ListTile(
                                          leading: Icon(
                                            CupertinoIcons.doc_fill,
                                            color: palette.blueAction,
                                            size: 21,
                                          ),
                                          title: Text(
                                            sharedWithFriend[i].filename,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: palette.primaryText,
                                              fontSize: 14.5,
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                          subtitle: Text(
                                            sharedWithFriend[i].isImported
                                                ? 'Imported'
                                                : sharedWithFriend[i]
                                                    .expiryOption
                                                    .label,
                                            style: TextStyle(
                                              color: palette.secondaryText,
                                              fontSize: 12.5,
                                            ),
                                          ),
                                          trailing:
                                              sharedWithFriend[i].isImported
                                                  ? null
                                                  : TextButton(
                                                      onPressed: () async {
                                                        await service
                                                            .importSharedTransfer(
                                                          transfer:
                                                              sharedWithFriend[
                                                                  i],
                                                          cloudState:
                                                              cloudState,
                                                        );
                                                      },
                                                      child: Text(
                                                        'Import',
                                                        style: TextStyle(
                                                          color: palette
                                                              .blueAction,
                                                          fontWeight:
                                                              FontWeight.w600,
                                                        ),
                                                      ),
                                                    ),
                                        ),
                                      ],
                                    ],
                                  ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  void _showContactActions(
    BuildContext context,
    FriendContact live,
    bool isAccepted,
    bool isBlocked,
    _IMessagePalette palette,
  ) {
    showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        actions: [
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(ctx);
              Clipboard.setData(ClipboardData(text: live.cloudexId));
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('Copied ${live.cloudexId}')),
              );
            },
            child: Text('Copy ID (${live.cloudexId})'),
          ),
          if (isAccepted)
            CupertinoActionSheetAction(
              isDestructiveAction: true,
              onPressed: () async {
                Navigator.pop(ctx);
                await service.removeFriend(live.cloudexId);
                if (context.mounted) Navigator.of(context).pop();
              },
              child: const Text('Remove Friend'),
            ),
          if (isBlocked)
            CupertinoActionSheetAction(
              onPressed: () async {
                Navigator.pop(ctx);
                await service.unblockUser(live.cloudexId);
              },
              child: const Text('Unblock User'),
            )
          else
            CupertinoActionSheetAction(
              isDestructiveAction: true,
              onPressed: () async {
                Navigator.pop(ctx);
                await service.blockUser(live);
              },
              child: const Text('Block User'),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel'),
        ),
      ),
    );
  }

  Widget _buildContactTile({
    required IconData icon,
    required String label,
    required Color surface,
    required Color iconColor,
    required Color textColor,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        constraints: const BoxConstraints(minHeight: 62),
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: iconColor, size: 21),
            const SizedBox(height: 5),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: textColor,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInfoRow({
    required String label,
    required String value,
    required _IMessagePalette palette,
    VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Text(
              label,
              style: TextStyle(
                color: palette.secondaryText,
                fontSize: 15,
              ),
            ),
            const Spacer(),
            Text(
              value,
              style: TextStyle(
                color: palette.primaryText,
                fontSize: 15,
                fontWeight: FontWeight.w500,
              ),
            ),
            if (onTap != null) ...[
              const SizedBox(width: 6),
              Icon(
                CupertinoIcons.doc_on_doc,
                color: palette.blueAction,
                size: 14,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
