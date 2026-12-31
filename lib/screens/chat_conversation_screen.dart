import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';
import '../models/messenger_models.dart';
import '../services/account_service.dart';
import '../services/bot_maker_service.dart';
import '../services/cloud_state.dart';
import '../services/cloudex_ai_app_agent.dart';
import '../services/friends_sharing_service.dart';
import '../services/learn_social_service.dart';
import '../services/live_photo_service.dart';
import '../services/messenger_service.dart';
import '../services/sticker_pack_service.dart';
import '../services/system_notice_service.dart';
import '../services/webrtc_call_service.dart';
import '../task/services/task_store.dart';
import '../widgets/apple_emoji_text.dart';
import '../widgets/ash_smoke_disintegrate.dart';
import '../widgets/chat_modern_cards.dart';
import '../widgets/chat_rich_embeds.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/live_photo_player_card.dart';
import '../widgets/messenger_attachment_sheets.dart';
import '../widgets/messenger_media_tray.dart';
import 'learn_social_screens.dart';
import 'webrtc_call_screen.dart';

class _ChatPalette {
  final bool isDark;
  final Color canvasBg;
  final Color chromeBg;
  final Color groupedSurface;
  final Color sheetBg;
  final Color divider;
  final Color bubbleSent;
  final Color bubbleReceived;
  final Color primaryText;
  final Color secondaryText;
  final Color blueAction;
  final Color onlineGreen;
  final Color destructiveRed;

  const _ChatPalette({
    required this.isDark,
    required this.canvasBg,
    required this.chromeBg,
    required this.groupedSurface,
    required this.sheetBg,
    required this.divider,
    required this.bubbleSent,
    required this.bubbleReceived,
    required this.primaryText,
    required this.secondaryText,
    required this.blueAction,
    required this.onlineGreen,
    required this.destructiveRed,
  });

  static const _ChatPalette dark = _ChatPalette(
    isDark: true,
    canvasBg: Color(0xFF000000),
    chromeBg: Color(0xFF141416),
    groupedSurface: Color(0xFF1C1C1E),
    sheetBg: Color(0xFF1C1C1E),
    divider: Color(0xFF2C2C2E),
    bubbleSent: Color(0xFF0A6CFF),
    bubbleReceived: Color(0xFF262629),
    primaryText: Color(0xFFFFFFFF),
    secondaryText: Color(0xFF98989F),
    blueAction: Color(0xFF4DA3FF),
    onlineGreen: Color(0xFF34C759),
    destructiveRed: Color(0xFFFF453A),
  );

  static const _ChatPalette light = _ChatPalette(
    isDark: false,
    canvasBg: Color(0xFFFFFFFF),
    chromeBg: Color(0xFFF7F7F9),
    groupedSurface: Color(0xFFF2F2F7),
    sheetBg: Color(0xFFFFFFFF),
    divider: Color(0xFFE5E5EA),
    bubbleSent: Color(0xFF0A6CFF),
    bubbleReceived: Color(0xFFE9E9EB),
    primaryText: Color(0xFF000000),
    secondaryText: Color(0xFF636366),
    blueAction: Color(0xFF0066CC),
    onlineGreen: Color(0xFF248A3D),
    destructiveRed: Color(0xFFD70015),
  );

  static _ChatPalette of(BuildContext context, {MessengerPreferences? prefs}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final base = isDark ? dark : light;
    final effectivePrefs = prefs ?? MessengerService.instance.preferences;
    Color bubbleSent;
    Color actionColor;
    switch (effectivePrefs.accentTheme) {
      case 'emerald':
        bubbleSent = const Color(0xFF047857);
        actionColor = isDark ? const Color(0xFF34D399) : const Color(0xFF047857);
        break;
      case 'coral':
        bubbleSent = const Color(0xFFC2410C);
        actionColor = isDark ? const Color(0xFFFB923C) : const Color(0xFFC2410C);
        break;
      case 'slate':
        bubbleSent = const Color(0xFF334155);
        actionColor = isDark ? const Color(0xFFCBD5E1) : const Color(0xFF334155);
        break;
      default:
        bubbleSent = isDark ? const Color(0xFF0A6CFF) : const Color(0xFF005CE6);
        actionColor = base.blueAction;
        break;
    }
    return _ChatPalette(
      isDark: base.isDark,
      canvasBg: base.canvasBg,
      chromeBg: base.chromeBg,
      groupedSurface: base.groupedSurface,
      sheetBg: base.sheetBg,
      divider: base.divider,
      bubbleSent: bubbleSent,
      bubbleReceived: base.bubbleReceived,
      primaryText: base.primaryText,
      secondaryText: base.secondaryText,
      blueAction: actionColor,
      onlineGreen: base.onlineGreen,
      destructiveRed: base.destructiveRed,
    );
  }
}

class ChatConversationScreen extends StatefulWidget {
  final ChatPeer peer;
  final String? threadIdOverride;
  final VoidCallback? onCloseEmbedded;

  const ChatConversationScreen({
    super.key,
    required this.peer,
    this.threadIdOverride,
    this.onCloseEmbedded,
  });

  @override
  State<ChatConversationScreen> createState() => _ChatConversationScreenState();
}

class _ChatConversationScreenState extends State<ChatConversationScreen>
    with WidgetsBindingObserver {
  static const List<String> _tapbacks = [
    '❤️',
    '👍',
    '👎',
    '😂',
    '‼️',
    '❓',
  ];

  static const _avatarColors = <Color>[
    Color(0xFF0A6CFF),
    Color(0xFF1D8348),
    Color(0xFF6C5CE7),
    Color(0xFFD97706),
    Color(0xFFDB2777),
    Color(0xFF0E7490),
  ];

  Color _avatarColor(String seed) {
    final hash = seed.codeUnits.fold<int>(0, (a, b) => a + b);
    return _avatarColors[hash % _avatarColors.length];
  }

  final MessengerService _messenger = MessengerService.instance;
  final TextEditingController _inputCtrl = TextEditingController();
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _inputFocus = FocusNode();
  final ScrollController _scrollCtrl = ScrollController();
  final Map<String, Future<File>> _mediaFutures = {};

  late final String _threadId;
  ChatReplyPreview? _replyingTo;
  ChatMessage? _editingMessage;
  bool _showSearch = false;
  String _searchQuery = '';
  bool _hasTypedText = false;
  bool _isUploading = false;
  bool _showMediaTray = false;
  bool _showScrollToBottom = false;
  int _pinnedCursor = 0;
  final AudioPlayer _stickerPlayer = AudioPlayer();
  String? _playingStickerMsgId;
  final Set<String> _ashDeletingIds = {};
  final Map<String, bool> _ashDeleteForEveryone = {};
  final GlobalKey _callBtnKey = GlobalKey();
  static const MethodChannel _nativeDeviceChannel =
      MethodChannel('com.bytex.cloudex/audio_player');

  bool _isRecordingVoice = false;
  int _recordElapsedMs = 0;
  final List<double> _recordWaveform = [];
  Timer? _recordTicker;

  Timer? _typingIdleTimer;
  bool _sentTypingTrue = false;
  Timer? _countdownTicker;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _messenger.enterMessengerSurface();
    final myId = AccountService.instance.account.cloudexId;
    _threadId = widget.threadIdOverride ??
        MessengerService.threadIdFor(myId, widget.peer.cloudexId);
    _messenger.setActiveOpenThread(_threadId);
    _refreshMessages();

    _inputCtrl.addListener(_onInputChanged);
    _scrollCtrl.addListener(_onScrollChanged);
    _messenger.addListener(_onMessengerUpdated);

    _countdownTicker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final msgs = _messenger.messagesForThread(_threadId);
      if (msgs.any((m) => m.expiresAtMs != null)) {
        setState(() {});
      }
    });
  }

  Future<void> _refreshMessages() async {
    await _messenger.loadThreadMessages(_threadId);
    await _messenger.markThreadRead(_threadId);
  }

  void _onMessengerUpdated() {
    if (!mounted) return;
    final myId = AccountService.instance.account.cloudexId;
    final thread = _messenger.threadById(_threadId);
    final msgs = _messenger.messagesForThread(_threadId);
    final isGroup = thread?.isGroup == true || _threadId.startsWith('grp_');
    final hasUnreadFromPeer = isGroup
        ? msgs.any((m) =>
            m.senderId != myId &&
            !m.viewedBy.contains(myId) &&
            m.msgType != ChatMessageType.system &&
            !m.viewOnce)
        : msgs.any(
            (m) => m.recipientId == myId && m.status != 'read' && !m.viewOnce,
          );
    if (hasUnreadFromPeer) {
      unawaited(_messenger.markThreadRead(_threadId));
    }
  }

  void _onInputChanged() {
    final nonEmpty = _inputCtrl.text.trim().isNotEmpty;
    if (nonEmpty != _hasTypedText) {
      setState(() => _hasTypedText = nonEmpty);
    }
    if (nonEmpty && !_sentTypingTrue) {
      _sentTypingTrue = true;
      _messenger.sendTyping(
        threadId: _threadId,
        peerId: widget.peer.cloudexId,
        isTyping: true,
      );
    }
    _typingIdleTimer?.cancel();
    _typingIdleTimer = Timer(const Duration(seconds: 2), () {
      if (_sentTypingTrue) {
        _sentTypingTrue = false;
        _messenger.sendTyping(
          threadId: _threadId,
          peerId: widget.peer.cloudexId,
          isTyping: false,
        );
      }
    });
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

  void _onScrollChanged() {
    if (!_scrollCtrl.hasClients) return;
    final shouldShow = _scrollCtrl.offset > 280;
    if (shouldShow != _showScrollToBottom && mounted) {
      setState(() => _showScrollToBottom = shouldShow);
    }
  }

  void _scrollToBottom() {
    if (!_scrollCtrl.hasClients) return;
    HapticFeedback.selectionClick();
    _scrollCtrl.animateTo(
      0,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _messenger.setActiveOpenThread(null);
    _messenger.exitMessengerSurface();
    _messenger.removeListener(_onMessengerUpdated);
    if (_sentTypingTrue) {
      _messenger.sendTyping(
        threadId: _threadId,
        peerId: widget.peer.cloudexId,
        isTyping: false,
      );
    }
    _typingIdleTimer?.cancel();
    _recordTicker?.cancel();
    _countdownTicker?.cancel();
    if (_isRecordingVoice) {
      unawaited(_messenger.cancelVoiceRecording());
    }
    _scrollCtrl.dispose();
    _inputCtrl.dispose();
    _searchCtrl.dispose();
    _inputFocus.dispose();
    _stickerPlayer.dispose();
    super.dispose();
  }

  ChatPeer _livePeer() {
    final thread = _messenger.threadById(_threadId);
    if (thread != null) return thread.peer;
    return widget.peer.copyWith(
      online: _messenger.onlineUserIds.contains(widget.peer.cloudexId),
    );
  }

  Future<void> _sendTextOrEdit({bool silent = false}) async {
    final text = _inputCtrl.text.trim();
    if (text.isEmpty) return;

    HapticFeedback.lightImpact();
    _inputCtrl.clear();
    _sentTypingTrue = false;
    _messenger.sendTyping(
      threadId: _threadId,
      peerId: widget.peer.cloudexId,
      isTyping: false,
    );

    if (_editingMessage != null) {
      final target = _editingMessage!;
      setState(() => _editingMessage = null);
      await _messenger.editMessage(
        threadId: _threadId,
        messageId: target.id,
        newText: text,
      );
      return;
    }

    final reply = _replyingTo;
    setState(() => _replyingTo = null);
    final peer = _livePeer();
    await _messenger.sendTextMessage(
      peer: peer,
      threadId: _threadId,
      text: text,
      replyTo: reply,
      silent: silent,
    );
    if (CloudexAiAppAgent.containsMention(text)) {
      CloudState? cloudState;
      try {
        cloudState = context.read<CloudState>();
      } catch (_) {}
      SystemNoticeService.instance.show(
        '@CX-AI sedang fikir...',
        type: SystemNoticeType.info,
      );
      unawaited(
        CloudexAiAppAgent.instance.handleChatMention(
          threadId: _threadId,
          threadPeer: peer,
          userText: text,
          cloudState: cloudState,
        ),
      );
    } else if (peer.cloudexId.startsWith('BOT-')) {
      unawaited(
        BotMakerService.instance.triggerBotReplyInThread(
          threadId: _threadId,
          botId: peer.cloudexId,
          userText: text,
        ),
      );
    }
  }

  Future<void> _handleScheduleSend(DateTime deliverAt) async {
    final text = _inputCtrl.text.trim();
    if (text.isEmpty) return;
    HapticFeedback.mediumImpact();
    final reply = _replyingTo;
    _inputCtrl.clear();
    setState(() => _replyingTo = null);
    final scheduled = await _messenger.scheduleTextMessage(
      peer: _livePeer(),
      threadId: _threadId,
      text: text,
      deliverAt: deliverAt,
      replyTo: reply,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          scheduled != null
              ? 'Scheduled for ${DateFormat('dd MMM · HH:mm').format(deliverAt.toLocal())}'
              : 'Could not schedule message. Check connection.',
        ),
        action: scheduled != null
            ? SnackBarAction(
                label: 'Queue',
                onPressed: () => showScheduledQueueSheet(
                  context: context,
                  threadId: _threadId,
                ),
              )
            : null,
      ),
    );
  }

  Future<void> _sendSticker(CloudeXSticker sticker) async {
    HapticFeedback.lightImpact();
    final reply = _replyingTo;
    setState(() => _replyingTo = null);
    await _messenger.sendTextMessage(
      peer: _livePeer(),
      threadId: _threadId,
      text: sticker.encodeMessagePayload(),
      replyTo: reply,
    );
  }

  Future<void> _toggleStickerAudio(String msgId, CloudeXSticker sticker) async {
    if (!sticker.hasAudio || kIsWeb) return;
    try {
      if (_playingStickerMsgId == msgId) {
        await _stickerPlayer.stop();
        if (mounted) setState(() => _playingStickerMsgId = null);
        return;
      }
      await _stickerPlayer.stop();
      setState(() => _playingStickerMsgId = msgId);
      _stickerPlayer.onPlayerComplete.first.then((_) {
        if (mounted && _playingStickerMsgId == msgId) {
          setState(() => _playingStickerMsgId = null);
        }
      });
      await _stickerPlayer.play(DeviceFileSource(sticker.audioPath!));
    } catch (_) {
      if (mounted) setState(() => _playingStickerMsgId = null);
    }
  }

  Future<void> _startVoiceRecord() async {
    HapticFeedback.mediumImpact();
    final started = await _messenger.startVoiceRecording();
    if (!started) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Microphone permission required to record voice notes.',
            ),
          ),
        );
      }
      return;
    }

    setState(() {
      _isRecordingVoice = true;
      _recordElapsedMs = 0;
      _recordWaveform.clear();
    });

    _recordTicker?.cancel();
    _recordTicker = Timer.periodic(const Duration(milliseconds: 120), (_) async {
      if (!mounted || !_isRecordingVoice) return;
      final amp = await _messenger.getVoiceAmplitude();
      if (!mounted || !_isRecordingVoice) return;
      setState(() {
        _recordElapsedMs += 120;
        _recordWaveform.add(amp.clamp(0.08, 1.0));
        if (_recordWaveform.length > 36) {
          _recordWaveform.removeAt(0);
        }
      });
    });
  }

  Future<void> _cancelVoiceRecord() async {
    HapticFeedback.selectionClick();
    _recordTicker?.cancel();
    setState(() {
      _isRecordingVoice = false;
      _recordElapsedMs = 0;
      _recordWaveform.clear();
    });
    await _messenger.cancelVoiceRecording();
  }

  Future<void> _finishAndSendVoice() async {
    _recordTicker?.cancel();
    final waveSnapshot = List<double>.from(_recordWaveform);
    setState(() {
      _isRecordingVoice = false;
      _recordElapsedMs = 0;
      _recordWaveform.clear();
    });

    final res = await _messenger.stopVoiceRecording();
    if (res == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Hold longer to send a voice message.'),
          ),
        );
      }
      return;
    }

    final path = res['path']?.toString() ?? '';
    final durationMs = (res['durationMs'] as num?)?.toInt() ?? 1000;
    if (path.isEmpty) return;

    await _uploadAndSendFile(
      file: File(path),
      msgType: ChatMessageType.voiceNote,
      durationMs: durationMs,
      waveform: waveSnapshot.isNotEmpty
          ? waveSnapshot
          : const [0.3, 0.6, 0.8, 0.5, 0.7, 0.4, 0.65],
    );
  }

  Future<void> _uploadAndSendFile({
    required File file,
    required ChatMessageType msgType,
    int? durationMs,
    List<double>? waveform,
    bool viewOnce = false,
  }) async {
    setState(() => _isUploading = true);
    final reply = _replyingTo;
    setState(() => _replyingTo = null);

    try {
      await _messenger.sendMediaFile(
        peer: _livePeer(),
        threadId: _threadId,
        file: file,
        msgType: msgType,
        durationMs: durationMs,
        waveform: waveform,
        viewOnce: viewOnce,
        replyTo: reply,
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isUploading = false);
    }
  }

  Future<void> _pickMedia({required bool viewOnce}) async {
    final cloudState = Provider.of<CloudState>(context, listen: false);
    final res = await MessengerInAppGallerySheet.show(
      context,
      cloudState: cloudState,
    );
    if (res == null || !mounted) return;

    if (res.localFile != null) {
      if (res.isLivePhoto &&
          res.pairedVideoPath != null &&
          res.pairedVideoPath!.isNotEmpty) {
        final livePhoto = CloudeXLivePhoto(
          photoPath: res.localFile!.path,
          videoPath: res.pairedVideoPath!,
          label: 'Live Photo',
        );
        final reply = _replyingTo;
        setState(() => _replyingTo = null);
        await _messenger.sendTextMessage(
          peer: _livePeer(),
          threadId: _threadId,
          text: livePhoto.encodeMessagePayload(),
          replyTo: reply,
        );
        return;
      }
      await _showMediaPreviewOptionsSheet(
        file: res.localFile!,
        msgType: res.isVideo ? ChatMessageType.video : ChatMessageType.image,
        initialViewOnce: viewOnce,
      );
      return;
    }

    if (res.cloudFile != null) {
      final reply = _replyingTo;
      setState(() => _replyingTo = null);
      await _messenger.sendCloudFile(
        peer: _livePeer(),
        threadId: _threadId,
        cloudFile: res.cloudFile!,
        replyTo: reply,
      );
    }
  }

  Future<void> _captureWithCamera(String mode) async {
    String? path;
    if (!kIsWeb && Platform.isAndroid) {
      try {
        path = await _nativeDeviceChannel.invokeMethod<String>(
          'captureMediaWithCamera',
          {'mode': mode},
        );
      } catch (_) {}
    }
    if (path == null || path.isEmpty) {
      final res = await FilePicker.platform.pickFiles(
        type: mode == 'photo' ? FileType.image : FileType.video,
      );
      path = res?.files.single.path;
    }
    if (path == null || path.isEmpty) return;
    final lower = path.toLowerCase();
    final isVideo = mode != 'photo' ||
        lower.endsWith('.mp4') ||
        lower.endsWith('.mov') ||
        lower.endsWith('.mkv') ||
        lower.endsWith('.webm');
    await _showMediaPreviewOptionsSheet(
      file: File(path),
      msgType: isVideo ? ChatMessageType.video : ChatMessageType.image,
      isVideoNote: mode == 'video_note',
    );
  }

  Future<void> _showCameraActionMenu() async {
    HapticFeedback.selectionClick();
    final palette = _ChatPalette.of(context);
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: LiquidGlass(
            materialLevel: 3,
            blur: 22,
            refractStrength: 9.0,
            chromaticStrength: 0.45,
            enableJellyFeedback: false,
            borderRadius: BorderRadius.circular(22),
            tintColor: (palette.isDark
                    ? const Color(0xFF1A1B20)
                    : const Color(0xFFFFFFFF))
                .withValues(alpha: palette.isDark ? 0.90 : 0.94),
            border: Border.all(
              color: palette.isDark
                  ? Colors.white.withValues(alpha: 0.14)
                  : Colors.black.withValues(alpha: 0.08),
            ),
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: Icon(CupertinoIcons.camera_fill,
                      color: palette.primaryText),
                  title: Text('Take Photo',
                      style: TextStyle(
                          color: palette.primaryText,
                          fontWeight: FontWeight.w600)),
                  onTap: () {
                    Navigator.pop(ctx);
                    _captureWithCamera('photo');
                  },
                ),
                Divider(height: 1, indent: 52, color: palette.divider),
                ListTile(
                  leading: Icon(CupertinoIcons.videocam_fill,
                      color: palette.primaryText),
                  title: Text('Record Video',
                      style: TextStyle(
                          color: palette.primaryText,
                          fontWeight: FontWeight.w600)),
                  onTap: () {
                    Navigator.pop(ctx);
                    _captureWithCamera('video');
                  },
                ),
                Divider(height: 1, indent: 52, color: palette.divider),
                ListTile(
                  leading: Icon(CupertinoIcons.video_camera_solid,
                      color: palette.primaryText),
                  title: Text('Record Video Note',
                      style: TextStyle(
                          color: palette.primaryText,
                          fontWeight: FontWeight.w600)),
                  subtitle: Text('Quick circular video message (up to 60s)',
                      style: TextStyle(
                          color: palette.secondaryText, fontSize: 12)),
                  onTap: () {
                    Navigator.pop(ctx);
                    _captureWithCamera('video_note');
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showMediaPreviewOptionsSheet({
    required File file,
    required ChatMessageType msgType,
    bool initialViewOnce = false,
    bool isVideoNote = false,
  }) async {
    if (!mounted) return;
    final palette = _ChatPalette.of(context);
    bool viewOnce = initialViewOnce;
    final threadTimer = _messenger.threadById(_threadId)?.vanishSeconds ?? 0;
    VanishModeOption selectedTimer = VanishModeOption.values
            .where((o) => o.seconds == threadTimer)
            .firstOrNull ??
        VanishModeOption.off;
    final fileName = file.path.split(Platform.pathSeparator).last;

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
            child: LiquidGlass(
              materialLevel: 3,
              blur: 24,
              refractStrength: 9.0,
              chromaticStrength: 0.45,
              enableJellyFeedback: false,
              borderRadius: BorderRadius.circular(24),
              tintColor: (palette.isDark
                      ? const Color(0xFF1A1B20)
                      : const Color(0xFFFFFFFF))
                  .withValues(alpha: palette.isDark ? 0.92 : 0.95),
              border: Border.all(
                color: palette.isDark
                    ? Colors.white.withValues(alpha: 0.16)
                    : Colors.black.withValues(alpha: 0.08),
              ),
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: msgType == ChatMessageType.image && !kIsWeb
                            ? Image.file(
                                file,
                                width: 54,
                                height: 54,
                                fit: BoxFit.cover,
                              )
                            : Container(
                                width: 54,
                                height: 54,
                                color: palette.groupedSurface,
                                child: Icon(
                                  isVideoNote
                                      ? CupertinoIcons.video_camera_solid
                                      : CupertinoIcons.play_rectangle_fill,
                                  color: palette.primaryText,
                                ),
                              ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isVideoNote
                                  ? 'Video Note Ready'
                                  : msgType == ChatMessageType.video
                                      ? 'Video Ready'
                                      : 'Photo Ready',
                              style: TextStyle(
                                color: palette.primaryText,
                                fontSize: 15.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              fileName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: palette.secondaryText,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => setModalState(() => viewOnce = !viewOnce),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: palette.groupedSurface.withValues(alpha: 0.7),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: viewOnce
                              ? palette.primaryText.withValues(alpha: 0.35)
                              : palette.divider,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            CupertinoIcons.flame_fill,
                            size: 18,
                            color: viewOnce
                                ? const Color(0xFFF59E0B)
                                : palette.secondaryText,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'View Once',
                              style: TextStyle(
                                color: palette.primaryText,
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          CupertinoSwitch(
                            value: viewOnce,
                            onChanged: (v) => setModalState(() => viewOnce = v),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'TEMPORARY CHAT TIMER',
                    style: TextStyle(
                      color: palette.secondaryText,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.6,
                    ),
                  ),
                  const SizedBox(height: 8),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final opt in VanishModeOption.values) ...[
                          GestureDetector(
                            onTap: () =>
                                setModalState(() => selectedTimer = opt),
                            child: Container(
                              margin: const EdgeInsets.only(right: 8),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 7),
                              decoration: BoxDecoration(
                                color: selectedTimer == opt
                                    ? (palette.isDark
                                        ? Colors.white
                                        : const Color(0xFF18181B))
                                    : palette.groupedSurface,
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(color: palette.divider),
                              ),
                              child: Text(
                                opt.label,
                                style: TextStyle(
                                  color: selectedTimer == opt
                                      ? (palette.isDark
                                          ? const Color(0xFF111318)
                                          : Colors.white)
                                      : palette.primaryText,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: CupertinoButton(
                      color: palette.isDark
                          ? const Color(0xFFF4F4F6)
                          : const Color(0xFF18181B),
                      borderRadius: BorderRadius.circular(14),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      onPressed: () async {
                        Navigator.pop(ctx);
                        if (selectedTimer.seconds != threadTimer) {
                          await _messenger.setVanishTimer(
                            threadId: _threadId,
                            option: selectedTimer,
                          );
                        }
                        await _uploadAndSendFile(
                          file: file,
                          msgType: msgType,
                          viewOnce: viewOnce,
                        );
                      },
                      child: Text(
                        'Send',
                        style: TextStyle(
                          color: palette.isDark
                              ? const Color(0xFF111318)
                              : Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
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

  Future<void> _sendLocationAttachment() async {
    double? lat;
    double? lng;
    if (!kIsWeb && Platform.isAndroid) {
      try {
        final coords = await _nativeDeviceChannel
            .invokeMapMethod<dynamic, dynamic>('getCurrentDeviceLocation');
        if (coords != null && coords['lat'] != null && coords['lng'] != null) {
          lat = (coords['lat'] as num).toDouble();
          lng = (coords['lng'] as num).toDouble();
        }
      } catch (_) {}
    }
    if (!mounted) return;
    final picked = await MessengerLocationShareSheet.show(
      context,
      initialLat: lat,
      initialLng: lng,
    );
    if (picked == null || !mounted) return;

    final reply = _replyingTo;
    setState(() => _replyingTo = null);
    final String mapUrl;
    if (picked.lat != null && picked.lng != null) {
      mapUrl =
          'https://maps.google.com/?q=${picked.lat!.toStringAsFixed(6)},${picked.lng!.toStringAsFixed(6)}';
    } else {
      mapUrl = 'https://maps.google.com/?q=${Uri.encodeComponent(picked.label)}';
    }
    final durLabel = picked.durationMinutes < 60
        ? '${picked.durationMinutes} min'
        : '${picked.durationMinutes ~/ 60} hour';
    final header = picked.isLive
        ? '📍 Live Location ($durLabel) · ${picked.label}'
        : '📍 ${picked.label}';
    await _messenger.sendTextMessage(
      peer: _livePeer(),
      threadId: _threadId,
      text: '$header\n$mapUrl',
      replyTo: reply,
    );
  }

  Future<void> _pickAudioOrFile({required bool audioOnly}) async {
    if (audioOnly) {
      final audioFile = await MessengerInAppAudioSheet.show(context);
      if (audioFile == null || !mounted) return;
      await _uploadAndSendFile(
        file: audioFile,
        msgType: ChatMessageType.audio,
      );
      return;
    }
    final res = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const [
        'pdf', 'doc', 'docx', 'odt', 'rtf', 'xls', 'xlsx', 'ods', 'csv',
        'ppt', 'pptx', 'odp', 'txt', 'md', 'zip', 'rar', '7z', 'btx', 'apk',
      ],
    );
    final path = res?.files.single.path;
    if (path == null) return;
    await _uploadAndSendFile(
      file: File(path),
      msgType: ChatMessageType.file,
    );
  }

  Future<void> _pickFromCloudStorage() async {
    final cloudState = Provider.of<CloudState>(context, listen: false);
    final picked = await MessengerInAppCloudPickerSheet.show(
      context,
      cloudState: cloudState,
    );
    if (picked == null || !mounted) return;
    final reply = _replyingTo;
    setState(() => _replyingTo = null);
    await _messenger.sendCloudFile(
      peer: _livePeer(),
      threadId: _threadId,
      cloudFile: picked,
      replyTo: reply,
    );
  }

  void _showAttachmentMenu() {
    HapticFeedback.selectionClick();
    final palette = _ChatPalette.of(context);
    final items = <({
      IconData icon,
      String label,
      VoidCallback onTap,
    })>[
      (
        icon: CupertinoIcons.photo,
        label: 'Gallery',
        onTap: () => _pickMedia(viewOnce: false),
      ),
      (
        icon: CupertinoIcons.camera,
        label: 'Camera',
        onTap: () => _captureWithCamera('photo'),
      ),
      (
        icon: CupertinoIcons.doc,
        label: 'Document',
        onTap: () => _pickAudioOrFile(audioOnly: false),
      ),
      (
        icon: CupertinoIcons.music_note,
        label: 'Audio',
        onTap: () => _pickAudioOrFile(audioOnly: true),
      ),
      (
        icon: CupertinoIcons.location,
        label: 'Location',
        onTap: _sendLocationAttachment,
      ),
      (
        icon: CupertinoIcons.cloud_upload,
        label: 'Cloud',
        onTap: _pickFromCloudStorage,
      ),
      (
        icon: CupertinoIcons.chart_bar_square,
        label: 'Poll',
        onTap: () => showCreatePollSheet(
          context: context,
          peer: _livePeer(),
          threadId: _threadId,
        ),
      ),
      (
        icon: CupertinoIcons.checkmark_square,
        label: 'Checklist',
        onTap: () => showCreateChecklistSheet(
          context: context,
          peer: _livePeer(),
          threadId: _threadId,
        ),
      ),
      (
        icon: CupertinoIcons.person_crop_rectangle,
        label: 'Contact',
        onTap: () => showShareContactSheet(
          context: context,
          peer: _livePeer(),
          threadId: _threadId,
        ),
      ),
      (
        icon: CupertinoIcons.clock,
        label: 'Scheduled',
        onTap: () => showScheduledQueueSheet(
          context: context,
          threadId: _threadId,
        ),
      ),
    ];

    final tileSurface =
        palette.isDark ? const Color(0xFF23252C) : const Color(0xFFF1F3F6);
    final tileBorder =
        palette.isDark ? const Color(0xFF333640) : const Color(0xFFD8DEE8);

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.25),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: LiquidGlass(
            materialLevel: 3,
            blur: 24,
            refractStrength: 10.0,
            chromaticStrength: 0.45,
            enableJellyFeedback: false,
            borderRadius: BorderRadius.circular(24),
            tintColor: (palette.isDark
                    ? const Color(0xFF1B1C22)
                    : const Color(0xFFFFFFFF))
                .withValues(alpha: palette.isDark ? 0.90 : 0.94),
            border: Border.all(
              color: palette.isDark
                  ? Colors.white.withValues(alpha: 0.14)
                  : Colors.black.withValues(alpha: 0.08),
            ),
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 34,
                  height: 4,
                  decoration: BoxDecoration(
                    color: palette.divider,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 14),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: items.length,
                  gridDelegate:
                      const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 4,
                    mainAxisSpacing: 14,
                    crossAxisSpacing: 8,
                    childAspectRatio: 0.92,
                  ),
                  itemBuilder: (_, idx) {
                    final item = items[idx];
                    return GestureDetector(
                      onTap: () {
                        Navigator.pop(ctx);
                        item.onTap();
                      },
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: tileSurface,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: tileBorder, width: 1),
                            ),
                            child: Icon(
                              item.icon,
                              color: palette.primaryText,
                              size: 22,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            item.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: palette.primaryText,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showVanishTimerSheet() {
    final palette = _ChatPalette.of(context);
    final currentSec = _messenger.threadById(_threadId)?.vanishSeconds ?? 0;

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Material(
        color: palette.sheetBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        clipBehavior: Clip.antiAlias,
        child: Container(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
          decoration: BoxDecoration(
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
                  const SizedBox(height: 14),
                  Text(
                    'Temporary Chat',
                    style: TextStyle(
                      color: palette.primaryText,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'New messages delete for both participants after the chosen timer.',
                    style: TextStyle(
                      color: palette.secondaryText,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 10),
                  for (final opt in VanishModeOption.values)
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 2),
                      leading: Icon(
                        opt == VanishModeOption.off
                            ? CupertinoIcons.nosign
                            : CupertinoIcons.timer,
                        color: currentSec == opt.seconds
                            ? palette.blueAction
                            : palette.secondaryText,
                      ),
                      title: Text(
                        opt.label,
                        style: TextStyle(
                          color: palette.primaryText,
                          fontWeight: currentSec == opt.seconds
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                      ),
                      trailing: currentSec == opt.seconds
                          ? Icon(
                              CupertinoIcons.checkmark_alt,
                              color: palette.blueAction,
                            )
                          : null,
                      onTap: () {
                        Navigator.pop(ctx);
                        _messenger.setVanishTimer(
                            threadId: _threadId, option: opt);
                      },
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showAnchoredCallMenu() async {
    HapticFeedback.selectionClick();
    final palette = _ChatPalette.of(context);
    final box = _callBtnKey.currentContext?.findRenderObject() as RenderBox?;
    final pos = box?.localToGlobal(Offset.zero) ?? const Offset(250, 54);
    final size = box?.size ?? const Size(40, 40);
    final top = pos.dy + size.height + 6;
    final screenW = MediaQuery.of(context).size.width;
    final rightOffset =
        (screenW - (pos.dx + size.width)).clamp(12.0, screenW - 190);

    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Dismiss',
      barrierColor: Colors.black.withValues(alpha: 0.18),
      transitionDuration: const Duration(milliseconds: 140),
      pageBuilder: (ctx, _, __) => Stack(
        children: [
          Positioned(
            top: top,
            right: rightOffset,
            width: 172,
            child: Material(
              color: Colors.transparent,
              child: LiquidGlass(
                materialLevel: 3,
                blur: 22,
                refractStrength: 9.0,
                chromaticStrength: 0.45,
                enableJellyFeedback: false,
                borderRadius: BorderRadius.circular(16),
                tintColor: (palette.isDark
                        ? const Color(0xFF1D1E24)
                        : const Color(0xFFFFFFFF))
                    .withValues(alpha: palette.isDark ? 0.90 : 0.95),
                border: Border.all(
                  color: palette.isDark
                      ? Colors.white.withValues(alpha: 0.16)
                      : Colors.black.withValues(alpha: 0.08),
                ),
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    InkWell(
                      onTap: () {
                        Navigator.pop(ctx);
                        _initiateCall(isVideo: false);
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 10),
                        child: Row(
                          children: [
                            Icon(CupertinoIcons.phone_fill,
                                size: 16, color: palette.primaryText),
                            const SizedBox(width: 10),
                            Text(
                              'Voice Call',
                              style: TextStyle(
                                color: palette.primaryText,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Divider(height: 1, indent: 40, color: palette.divider),
                    InkWell(
                      onTap: () {
                        Navigator.pop(ctx);
                        _initiateCall(isVideo: true);
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 10),
                        child: Row(
                          children: [
                            Icon(CupertinoIcons.videocam_fill,
                                size: 17, color: palette.primaryText),
                            const SizedBox(width: 10),
                            Text(
                              'Video Call',
                              style: TextStyle(
                                color: palette.primaryText,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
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

  Future<void> _initiateCall({required bool isVideo}) async {
    HapticFeedback.mediumImpact();
    final peer = _livePeer();
    final nav = Navigator.of(context);
    final started = await WebRtcCallService.instance.startCall(
      peer,
      isVideo: isVideo,
    );
    if (!started) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not start call. Check camera and microphone permissions.',
            ),
          ),
        );
      }
      return;
    }
    if (mounted) {
      await nav.push(
        CupertinoPageRoute(builder: (_) => const WebRtcCallScreen()),
      );
    }
  }

  void _startReply(ChatMessage msg) {
    HapticFeedback.selectionClick();
    final myId = AccountService.instance.account.cloudexId;
    setState(() {
      _editingMessage = null;
      _replyingTo = ChatReplyPreview(
        messageId: msg.id,
        senderId: msg.senderId,
        senderName: msg.senderId == myId ? 'You' : _livePeer().displayName,
        previewText: msg.previewSummary,
        msgType: msg.msgType,
      );
    });
    _inputFocus.requestFocus();
  }

  void _showMessageActions(ChatMessage msg) {
    HapticFeedback.mediumImpact();
    final myId = AccountService.instance.account.cloudexId;
    final isMe = msg.senderId == myId;
    final palette = _ChatPalette.of(context);

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Material(
        color: palette.sheetBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        clipBehavior: Clip.antiAlias,
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: palette.divider, width: 0.5)),
          ),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!msg.deletedForEveryone) ...[
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: _tapbacks.map((tapback) {
                        final reacted =
                            msg.reactions[tapback]?.contains(myId) ?? false;
                        return Semantics(
                          button: true,
                          label: 'React $tapback',
                          child: InkWell(
                            borderRadius: BorderRadius.circular(22),
                            onTap: () {
                              Navigator.pop(ctx);
                              _messenger.toggleReaction(
                                threadId: _threadId,
                                messageId: msg.id,
                                emoji: tapback,
                              );
                            },
                            child: Container(
                              width: 44,
                              height: 44,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: reacted
                                    ? palette.bubbleSent
                                    : palette.groupedSurface,
                                shape: BoxShape.circle,
                              ),
                              child: Text(
                                tapback,
                                style: const TextStyle(fontSize: 20),
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 12),
                    Divider(color: palette.divider, height: 1),
                  ],
                  if (!msg.deletedForEveryone) ...[
                    ListTile(
                      leading:
                          Icon(CupertinoIcons.reply, color: palette.primaryText),
                      title: Text('Reply',
                          style: TextStyle(color: palette.primaryText)),
                      onTap: () {
                        Navigator.pop(ctx);
                        _startReply(msg);
                      },
                    ),
                    if (msg.body.isNotEmpty)
                      ListTile(
                        leading: Icon(
                          CupertinoIcons.doc_on_doc,
                          color: palette.primaryText,
                        ),
                        title: Text(
                          'Copy Text',
                          style: TextStyle(color: palette.primaryText),
                        ),
                        onTap: () {
                          Navigator.pop(ctx);
                          Clipboard.setData(ClipboardData(text: msg.body));
                        },
                      ),
                    if (msg.body.trim().isNotEmpty)
                      ListTile(
                        leading: Icon(
                          CupertinoIcons.checkmark_seal_fill,
                          color: palette.primaryText,
                        ),
                        title: Text(
                          'Add to CloudeX Task',
                          style: TextStyle(color: palette.primaryText),
                        ),
                        onTap: () async {
                          Navigator.pop(ctx);
                          await CloudeXTaskStore.instance.ensureLoaded();
                          await CloudeXTaskStore.instance
                              .createTaskFromCloudhatMessage(
                            messageText: msg.body.trim(),
                            senderName: isMe ? 'You' : _livePeer().displayName,
                            threadId: _threadId,
                            ownerId: myId,
                          );
                          SystemNoticeService.instance.show(
                            'Added message to CloudeX Task!',
                            type: SystemNoticeType.success,
                          );
                        },
                      ),
                    if (isMe && msg.msgType == ChatMessageType.text)
                      ListTile(
                        leading: Icon(
                          CupertinoIcons.pencil,
                          color: palette.primaryText,
                        ),
                        title: Text(
                          'Edit Message',
                          style: TextStyle(color: palette.primaryText),
                        ),
                        onTap: () {
                          Navigator.pop(ctx);
                          setState(() {
                            _replyingTo = null;
                            _editingMessage = msg;
                            _inputCtrl.text = msg.body;
                          });
                          _inputFocus.requestFocus();
                        },
                      ),
                    ListTile(
                      leading: Icon(
                        _messenger.isMessageStarred(msg.id)
                            ? CupertinoIcons.star_slash_fill
                            : CupertinoIcons.star_fill,
                        color: const Color(0xFFD97706),
                      ),
                      title: Text(
                        _messenger.isMessageStarred(msg.id)
                            ? 'Unstar Message'
                            : 'Star Message',
                        style: TextStyle(color: palette.primaryText),
                      ),
                      onTap: () {
                        Navigator.pop(ctx);
                        _messenger.toggleStarMessage(
                          threadId: _threadId,
                          messageId: msg.id,
                        );
                      },
                    ),
                    if (!_threadId.startsWith('saved__'))
                      ListTile(
                        leading: Icon(
                          CupertinoIcons.bookmark_fill,
                          color: palette.primaryText,
                        ),
                        title: Text(
                          'Save to Saved Messages',
                          style: TextStyle(color: palette.primaryText),
                        ),
                        onTap: () async {
                          Navigator.pop(ctx);
                          await _messenger.saveMessageToSavedMessages(msg);
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Saved to Saved Messages.'),
                              ),
                            );
                          }
                        },
                      ),
                    ListTile(
                      leading: Icon(
                        msg.pinned
                            ? CupertinoIcons.pin_slash
                            : CupertinoIcons.pin_fill,
                        color: palette.primaryText,
                      ),
                      title: Text(
                        msg.pinned ? 'Unpin Message' : 'Pin Message',
                        style: TextStyle(color: palette.primaryText),
                      ),
                      onTap: () {
                        Navigator.pop(ctx);
                        _messenger.togglePinMessage(
                          threadId: _threadId,
                          messageId: msg.id,
                        );
                      },
                    ),
                    ListTile(
                      leading: Icon(
                        CupertinoIcons.arrowshape_turn_up_right_fill,
                        color: palette.primaryText,
                      ),
                      title: Text(
                        'Forward',
                        style: TextStyle(color: palette.primaryText),
                      ),
                      onTap: () {
                        Navigator.pop(ctx);
                        _showForwardSheet(msg);
                      },
                    ),
                  ],
                  ListTile(
                    leading: Icon(
                      CupertinoIcons.delete,
                      color: palette.destructiveRed,
                    ),
                    title: Text(
                      'Delete for Me',
                      style: TextStyle(color: palette.destructiveRed),
                    ),
                    onTap: () {
                      Navigator.pop(ctx);
                      HapticFeedback.mediumImpact();
                      setState(() {
                        _ashDeleteForEveryone[msg.id] = false;
                        _ashDeletingIds.add(msg.id);
                      });
                    },
                  ),
                  if (isMe && !msg.deletedForEveryone)
                    ListTile(
                      leading: Icon(
                        CupertinoIcons.trash_fill,
                        color: palette.destructiveRed,
                      ),
                      title: Text(
                        'Delete for Everyone',
                        style: TextStyle(
                          color: palette.destructiveRed,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      onTap: () {
                        Navigator.pop(ctx);
                        HapticFeedback.mediumImpact();
                        setState(() {
                          _ashDeleteForEveryone[msg.id] = true;
                          _ashDeletingIds.add(msg.id);
                        });
                      },
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _showForwardSheet(ChatMessage msg) {
    final friends = FriendsSharingService.instance.acceptedFriends;
    final palette = _ChatPalette.of(context);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Material(
        color: palette.sheetBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        clipBehavior: Clip.antiAlias,
        child: Container(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 20),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: palette.divider, width: 0.5)),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Forward to Friend',
                  style: TextStyle(
                    color: palette.primaryText,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 10),
                if (friends.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    child: Text(
                      'No accepted friends yet.',
                      style: TextStyle(color: palette.secondaryText),
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 320),
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: friends.length,
                      itemBuilder: (_, idx) {
                        final f = friends[idx];
                        return ListTile(
                          title: Text(
                            f.displayName,
                            style: TextStyle(color: palette.primaryText),
                          ),
                          subtitle: Text(
                            '@${f.username}',
                            style: TextStyle(color: palette.secondaryText),
                          ),
                          trailing: Icon(
                            CupertinoIcons.paperplane_fill,
                            color: palette.blueAction,
                            size: 18,
                          ),
                          onTap: () async {
                            Navigator.pop(ctx);
                            await _messenger.forwardMessage(
                              source: msg,
                              targetPeer: MessengerService.peerFromContact(f),
                            );
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text('Forwarded to ${f.displayName}'),
                                ),
                              );
                            }
                          },
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showChatInfoSheet() {
    final palette = _ChatPalette.of(context);
    final peer = _livePeer();
    final initialThread = _messenger.threadById(_threadId);
    final isGroup = initialThread?.isGroup == true || _threadId.startsWith('grp_');
    final myId = AccountService.instance.account.cloudexId;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => AnimatedBuilder(
        animation: _messenger,
        builder: (ctx, _) {
          final thread = _messenger.threadById(_threadId);
          final sharedEntries = _messenger.collectSharedItems(threadId: _threadId);
          final mediaMsgs = _messenger
              .messagesForThread(_threadId)
              .where((m) =>
                  !m.deletedForEveryone &&
                  !m.viewOnce &&
                  (m.msgType == ChatMessageType.image ||
                      m.msgType == ChatMessageType.video ||
                      m.msgType == ChatMessageType.audio ||
                      m.msgType == ChatMessageType.file ||
                      m.msgType == ChatMessageType.cloudFile))
              .toList()
              .reversed
              .toList();
          final title = thread?.displayTitle ?? peer.displayName;
          final amGroupAdmin = isGroup &&
              (thread?.members.any((m) => m.cloudexId == myId && m.isAdmin) ?? false);

          return Material(
            color: palette.sheetBg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            clipBehavior: Clip.antiAlias,
            child: Container(
              height: MediaQuery.of(ctx).size.height * 0.80,
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 20),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: palette.divider, width: 0.5)),
              ),
              child: SafeArea(
                top: false,
                child: ListView(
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
                    Center(
                      child: CircleAvatar(
                        radius: 36,
                        backgroundColor: _avatarColor(title),
                        child: isGroup
                            ? const Icon(
                                CupertinoIcons.group_solid,
                                color: Colors.white,
                                size: 32,
                              )
                            : Text(
                                title.characters.first.toUpperCase(),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 28,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Center(
                      child: Text(
                        title,
                        style: TextStyle(
                          color: palette.primaryText,
                          fontSize: 21,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Center(
                      child: Text(
                        isGroup
                            ? '${thread?.memberCount ?? 1} members'
                            : '@${peer.username} · ${peer.cloudexId}',
                        style: TextStyle(color: palette.secondaryText, fontSize: 13),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        if (!isGroup) ...[
                          Expanded(
                            child: _buildContactInfoButton(
                              palette: palette,
                              icon: CupertinoIcons.phone_fill,
                              label: 'audio',
                              onTap: () {
                                Navigator.pop(ctx);
                                _initiateCall(isVideo: false);
                              },
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _buildContactInfoButton(
                              palette: palette,
                              icon: CupertinoIcons.videocam_fill,
                              label: 'video',
                              onTap: () {
                                Navigator.pop(ctx);
                                _initiateCall(isVideo: true);
                              },
                            ),
                          ),
                          const SizedBox(width: 10),
                        ],
                        Expanded(
                          child: _buildContactInfoButton(
                            palette: palette,
                            icon: CupertinoIcons.search,
                            label: 'search',
                            onTap: () {
                              Navigator.pop(ctx);
                              setState(() => _showSearch = true);
                            },
                          ),
                        ),
                        if (isGroup) ...[
                          const SizedBox(width: 10),
                          Expanded(
                            child: _buildContactInfoButton(
                              palette: palette,
                              icon: CupertinoIcons.link,
                              label: 'invite',
                              onTap: () async {
                                final inv = await _messenger.createSmartInvite(
                                  kind: 'group',
                                  targetId: _threadId,
                                  title: title,
                                );
                                if (inv != null && ctx.mounted) {
                                  Clipboard.setData(
                                      ClipboardData(text: inv.shareUrl));
                                  ScaffoldMessenger.of(ctx).showSnackBar(
                                    SnackBar(
                                        content: Text(
                                            'Group invite copied: ${inv.code}')),
                                  );
                                }
                              },
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 18),
                    Material(
                      color: palette.groupedSurface,
                      borderRadius: BorderRadius.circular(12),
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          ListTile(
                            leading: Icon(CupertinoIcons.timer,
                                color: palette.blueAction),
                            title: Text(
                              'Temporary Chat',
                              style: TextStyle(color: palette.primaryText),
                            ),
                            subtitle: Text(
                              (thread?.vanishMode ?? VanishModeOption.off).label,
                              style: TextStyle(color: palette.secondaryText),
                            ),
                            trailing: Icon(
                              CupertinoIcons.chevron_forward,
                              color: palette.secondaryText,
                              size: 16,
                            ),
                            onTap: () {
                              Navigator.pop(ctx);
                              _showVanishTimerSheet();
                            },
                          ),
                          Divider(color: palette.divider, height: 1, indent: 52),
                          SwitchListTile(
                            secondary: Icon(CupertinoIcons.pin_fill,
                                color: palette.blueAction),
                            title: Text('Pin Conversation',
                                style: TextStyle(color: palette.primaryText)),
                            activeThumbColor: Colors.white,
                            activeTrackColor: palette.bubbleSent,
                            value: thread?.isPinned ?? false,
                            onChanged: (v) => _messenger.updateThreadPrefs(
                              threadId: _threadId,
                              pinned: v,
                            ),
                          ),
                          Divider(color: palette.divider, height: 1, indent: 52),
                          SwitchListTile(
                            secondary: Icon(CupertinoIcons.bell_slash_fill,
                                color: palette.blueAction),
                            title: Text('Mute Notifications',
                                style: TextStyle(color: palette.primaryText)),
                            activeThumbColor: Colors.white,
                            activeTrackColor: palette.bubbleSent,
                            value: thread?.isMuted ?? false,
                            onChanged: (v) => _messenger.updateThreadPrefs(
                              threadId: _threadId,
                              muted: v,
                            ),
                          ),
                          Divider(color: palette.divider, height: 1, indent: 52),
                          SwitchListTile(
                            secondary: Icon(CupertinoIcons.lock_fill,
                                color: palette.blueAction),
                            title: Text('Lock & Hide Chat',
                                style: TextStyle(color: palette.primaryText)),
                            activeThumbColor: Colors.white,
                            activeTrackColor: palette.bubbleSent,
                            value: thread?.isLocked ?? false,
                            onChanged: (v) => _messenger.updateThreadPrefs(
                              threadId: _threadId,
                              locked: v,
                            ),
                          ),
                          Divider(color: palette.divider, height: 1, indent: 52),
                          ListTile(
                            leading: Icon(
                              CupertinoIcons.trash,
                              color: palette.destructiveRed,
                            ),
                            title: Text(
                              'Clear Chat History (My Device)',
                              style: TextStyle(color: palette.destructiveRed),
                            ),
                            onTap: () async {
                              Navigator.pop(ctx);
                              await _messenger.clearThread(_threadId);
                            },
                          ),
                        ],
                      ),
                    ),
                    if (isGroup && thread != null) ...[
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          Text(
                            'GROUP MEMBERS (${thread.members.length})',
                            style: TextStyle(
                              color: palette.secondaryText,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const Spacer(),
                          CupertinoButton(
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(44, 32),
                            onPressed: () =>
                                _showRenameGroupDialog(ctx, title),
                            child: Text(
                              'Rename',
                              style: TextStyle(
                                color: palette.blueAction,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          CupertinoButton(
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(44, 32),
                            onPressed: () =>
                                _showAddGroupMemberSheet(ctx, thread),
                            child: Text(
                              'Add',
                              style: TextStyle(
                                color: palette.blueAction,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Material(
                        color: palette.groupedSurface,
                        borderRadius: BorderRadius.circular(12),
                        clipBehavior: Clip.antiAlias,
                        child: Column(
                          children: [
                            for (int i = 0; i < thread.members.length; i++) ...[
                              if (i > 0)
                                Divider(
                                    color: palette.divider, height: 1, indent: 52),
                              ListTile(
                                leading: CircleAvatar(
                                  radius: 17,
                                  backgroundColor:
                                      _avatarColor(thread.members[i].displayName),
                                  child: Text(
                                    thread.members[i].displayName.characters.first
                                        .toUpperCase(),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                title: Text(
                                  thread.members[i].cloudexId == myId
                                      ? '${thread.members[i].displayName} (You)'
                                      : thread.members[i].displayName,
                                  style: TextStyle(
                                    color: palette.primaryText,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                subtitle: Text(
                                  thread.members[i].isAdmin ? 'Admin' : 'Member',
                                  style: TextStyle(
                                    color: palette.secondaryText,
                                    fontSize: 12,
                                  ),
                                ),
                                trailing: (amGroupAdmin &&
                                        thread.members[i].cloudexId != myId)
                                    ? IconButton(
                                        tooltip: 'Remove member',
                                        icon: Icon(
                                          CupertinoIcons.minus_circle,
                                          color: palette.destructiveRed,
                                          size: 20,
                                        ),
                                        onPressed: () =>
                                            _messenger.updateGroupChat(
                                          threadId: _threadId,
                                          action: 'remove_member',
                                          targetUserId:
                                              thread.members[i].cloudexId,
                                        ),
                                      )
                                    : null,
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      CupertinoButton(
                        color: palette.groupedSurface,
                        borderRadius: BorderRadius.circular(12),
                        onPressed: () async {
                          Navigator.pop(ctx);
                          await _messenger.updateGroupChat(
                            threadId: _threadId,
                            action: 'leave',
                          );
                          if (mounted) Navigator.of(context).maybePop();
                        },
                        child: Text(
                          'Leave Group',
                          style: TextStyle(
                            color: palette.destructiveRed,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 18),
                    Padding(
                      padding: const EdgeInsets.only(left: 4, bottom: 8),
                      child: Text(
                        'SHARED MEDIA, FILES & LINKS (${mediaMsgs.length + sharedEntries.where((e) => e.kind == SharedMediaKind.link).length})',
                        style: TextStyle(
                          color: palette.secondaryText,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                if (mediaMsgs.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: palette.groupedSurface,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      'No media or files shared in this conversation yet.',
                      style:
                          TextStyle(color: palette.secondaryText, fontSize: 13.5),
                    ),
                  )
                else
                  Material(
                    color: palette.groupedSurface,
                    borderRadius: BorderRadius.circular(12),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        for (int i = 0; i < mediaMsgs.take(20).length; i++) ...[
                          if (i > 0)
                            Divider(
                                color: palette.divider, height: 1, indent: 52),
                          Builder(builder: (_) {
                            final m = mediaMsgs[i];
                            return ListTile(
                              leading: Icon(
                                m.msgType == ChatMessageType.image
                                    ? CupertinoIcons.photo
                                    : (m.msgType == ChatMessageType.video
                                        ? CupertinoIcons.play_rectangle
                                        : (m.msgType == ChatMessageType.audio
                                            ? CupertinoIcons.music_note
                                            : CupertinoIcons.doc)),
                                color: palette.blueAction,
                              ),
                              title: Text(
                                m.attachment?.filename ?? m.previewSummary,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: palette.primaryText,
                                  fontSize: 14,
                                ),
                              ),
                              subtitle: Text(
                                m.attachment?.formattedSize ??
                                    DateFormat.yMd().format(m.createdAt),
                                style: TextStyle(
                                  color: palette.secondaryText,
                                  fontSize: 12.5,
                                ),
                              ),
                              onTap: () {
                                Navigator.pop(ctx);
                                _openAttachment(m);
                              },
                            );
                          }),
                        ],
                      ],
                    ),
                  ),
                if (sharedEntries
                    .where((e) => e.kind == SharedMediaKind.link)
                    .isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Material(
                    color: palette.groupedSurface,
                    borderRadius: BorderRadius.circular(12),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        for (final link in sharedEntries
                            .where((e) => e.kind == SharedMediaKind.link)
                            .take(10))
                          ListTile(
                            leading: Icon(CupertinoIcons.link,
                                color: palette.blueAction, size: 18),
                            title: Text(
                              link.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: palette.primaryText,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: Text(
                              link.url ?? '',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: palette.secondaryText,
                                fontSize: 12,
                              ),
                            ),
                            onTap: () {
                              if (link.url != null) {
                                Clipboard.setData(
                                    ClipboardData(text: link.url!));
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                      content: Text('Link copied to clipboard.')),
                                );
                              }
                            },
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
      },
    ),
    );
  }

  Future<void> _showRenameGroupDialog(BuildContext ctx, String currentName) async {
    final palette = _ChatPalette.of(context);
    final ctrl = TextEditingController(text: currentName);
    await showDialog<void>(
      context: ctx,
      builder: (dCtx) => AlertDialog(
        backgroundColor: palette.sheetBg,
        title: Text('Rename Group', style: TextStyle(color: palette.primaryText)),
        content: TextField(
          controller: ctrl,
          style: TextStyle(color: palette.primaryText),
          decoration: const InputDecoration(hintText: 'Group name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dCtx),
            child: Text('Cancel', style: TextStyle(color: palette.secondaryText)),
          ),
          TextButton(
            onPressed: () async {
              final next = ctrl.text.trim();
              Navigator.pop(dCtx);
              if (next.isNotEmpty) {
                await _messenger.updateGroupChat(
                  threadId: _threadId,
                  action: 'rename',
                  name: next,
                );
              }
            },
            child: Text('Save', style: TextStyle(color: palette.blueAction)),
          ),
        ],
      ),
    );
  }

  Future<void> _showAddGroupMemberSheet(
    BuildContext ctx,
    ChatThreadSummary thread,
  ) async {
    final palette = _ChatPalette.of(context);
    final existingIds = thread.members.map((m) => m.cloudexId).toSet();
    final available = FriendsSharingService.instance.acceptedFriends
        .where((f) => !existingIds.contains(f.cloudexId))
        .toList();
    await showModalBottomSheet<void>(
      context: ctx,
      backgroundColor: palette.sheetBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (mCtx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'Add Member to Group',
                style: TextStyle(
                  color: palette.primaryText,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (available.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                child: Text(
                  'All accepted friends are already in this group.',
                  style: TextStyle(color: palette.secondaryText),
                ),
              )
            else
              for (final f in available)
                ListTile(
                  leading: CircleAvatar(
                    backgroundColor: _avatarColor(f.displayName),
                    child: Text(
                      f.displayName.characters.first.toUpperCase(),
                      style: const TextStyle(color: Colors.white),
                    ),
                  ),
                  title: Text(f.displayName,
                      style: TextStyle(color: palette.primaryText)),
                  subtitle: Text('@${f.username}',
                      style: TextStyle(color: palette.secondaryText)),
                  onTap: () async {
                    Navigator.pop(mCtx);
                    await _messenger.updateGroupChat(
                      threadId: _threadId,
                      action: 'add_member',
                      targetUserId: f.cloudexId,
                    );
                  },
                ),
          ],
        ),
      ),
    );
  }

  Widget _buildContactInfoButton({
    required _ChatPalette palette,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        constraints: const BoxConstraints(minHeight: 60),
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
        decoration: BoxDecoration(
          color: palette.groupedSurface,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: palette.blueAction, size: 20),
            const SizedBox(height: 5),
            Text(
              label,
              style: TextStyle(
                color: palette.blueAction,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<File> _getAttachmentFuture(ChatMessage msg) {
    return _mediaFutures.putIfAbsent(
      msg.id,
      () => _messenger.downloadAndDecryptAttachment(msg.attachment!),
    );
  }

  Future<void> _openAttachment(ChatMessage msg) async {
    final att = msg.attachment;
    if (att == null) return;
    try {
      final file = await _getAttachmentFuture(msg);
      if (!mounted) return;

      if (msg.msgType == ChatMessageType.image) {
        await showDialog<void>(
          context: context,
          barrierColor: Colors.black,
          builder: (dCtx) => Scaffold(
            backgroundColor: Colors.black,
            appBar: AppBar(
              backgroundColor: Colors.black,
              foregroundColor: Colors.white,
              title: Text(
                msg.viewOnce ? 'View Once Photo' : att.filename,
                style: const TextStyle(fontSize: 15),
              ),
              actions: [
                if (!msg.viewOnce)
                  IconButton(
                    icon: const Icon(CupertinoIcons.share),
                    onPressed: () => SharePlus.instance
                        .share(ShareParams(files: [XFile(file.path)])),
                  ),
              ],
            ),
            body: Center(
              child: InteractiveViewer(child: Image.file(file)),
            ),
          ),
        );
      } else if (msg.msgType == ChatMessageType.video) {
        await Navigator.of(context).push(
          CupertinoPageRoute(
            builder: (_) => _ChatVideoPlayerScreen(
              file: file,
              title: msg.viewOnce ? 'View Once Video' : att.filename,
            ),
          ),
        );
      } else {
        const channel = MethodChannel('com.bytex.cloudex/audio_player');
        final opened = await channel.invokeMethod<bool>('openFileExternal', {
          'filePath': file.path,
          'mimeType': att.mimeType,
        });
        if (opened != true) {
          await SharePlus.instance
              .share(ShareParams(files: [XFile(file.path)]));
        }
      }

      if (msg.viewOnce) {
        await _messenger.markThreadRead(_threadId, viewedMessageId: msg.id);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not open media: $e')),
        );
      }
    }
  }

  String _formatTimestampHeader(DateTime dt) {
    final local = dt.toLocal();
    final now = DateTime.now();
    final timeStr = DateFormat('HH:mm').format(local);
    final today = DateTime(now.year, now.month, now.day);
    final msgDay = DateTime(local.year, local.month, local.day);
    final dayDiff = today.difference(msgDay).inDays;

    if (dayDiff == 0) return 'Today · $timeStr';
    if (dayDiff == 1) return 'Yesterday · $timeStr';
    if (local.year == now.year) {
      return '${DateFormat('dd MMM').format(local)} · $timeStr';
    }
    return '${DateFormat('dd/MM/yy').format(local)} · $timeStr';
  }

  String _formatRemainingExpiry(int expiresAtMs) {
    final rem =
        ((expiresAtMs - DateTime.now().millisecondsSinceEpoch) / 1000).ceil();
    if (rem <= 0) return '0s';
    if (rem < 60) return '${rem}s';
    if (rem < 3600) return '${(rem / 60).ceil()}m';
    if (rem < 86400) return '${(rem / 3600).ceil()}h';
    return '${(rem / 86400).ceil()}d';
  }

  @override
  Widget build(BuildContext context) {
    final palette = _ChatPalette.of(context);
    final myId = AccountService.instance.account.cloudexId;

    return AnimatedBuilder(
      animation: _messenger,
      builder: (context, _) {
        final peer = _livePeer();
        final thread = _messenger.threadById(_threadId);
        final isTyping = thread?.isPeerTyping ?? false;
        final vanishMode = thread?.vanishMode ?? VanishModeOption.off;

        final allMsgs = _messenger.messagesForThread(_threadId);
        final activeMsgs = allMsgs.where((m) => !m.deletedForEveryone);
        final visibleMsgs = _searchQuery.trim().isEmpty
            ? activeMsgs.toList()
            : activeMsgs
                .where(
                  (m) =>
                      m.body
                          .toLowerCase()
                          .contains(_searchQuery.toLowerCase()) ||
                      (m.attachment?.filename
                              .toLowerCase()
                              .contains(_searchQuery.toLowerCase()) ??
                          false),
                )
                .toList();

        int lastOutgoingIdx = -1;
        for (int i = visibleMsgs.length - 1; i >= 0; i--) {
          final m = visibleMsgs[i];
          if (m.senderId == myId &&
              m.msgType != ChatMessageType.system &&
              m.msgType != ChatMessageType.callEvent) {
            lastOutgoingIdx = i;
            break;
          }
        }

        final pinnedMsgs = allMsgs
            .where((m) => m.pinned && !m.deletedForEveryone)
            .toList();
        final activePinnedIdx = pinnedMsgs.isEmpty
            ? 0
            : (_pinnedCursor % pinnedMsgs.length);
        final latestPinned =
            pinnedMsgs.isNotEmpty ? pinnedMsgs[activePinnedIdx] : null;
        final showTypingRow = isTyping && _searchQuery.trim().isEmpty;

        return Scaffold(
          backgroundColor: palette.canvasBg,
          body: SafeArea(
            child: Column(
              children: [
                // 4 Separated Liquid Glass Bubbles Header (Back | Profile | Call | Search)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      // Bubble 1: Back
                      Semantics(
                        button: true,
                        label: 'Back',
                        child: GestureDetector(
                          onTap: () {
                            if (widget.onCloseEmbedded != null) {
                              widget.onCloseEmbedded!();
                            } else {
                              Navigator.of(context).pop();
                            }
                          },
                          child: LiquidGlass(
                            materialLevel: 2,
                            blur: 18,
                            refractStrength: 8.0,
                            chromaticStrength: 0.45,
                            enableJellyFeedback: false,
                            borderRadius: BorderRadius.circular(999),
                            tintColor: palette.groupedSurface.withValues(
                                alpha: palette.isDark ? 0.72 : 0.88),
                            border: Border.all(
                              color: palette.isDark
                                  ? Colors.white.withValues(alpha: 0.14)
                                  : Colors.black.withValues(alpha: 0.08),
                            ),
                            padding: const EdgeInsets.all(10),
                            child: Icon(
                              CupertinoIcons.chevron_back,
                              color: palette.primaryText,
                              size: 20,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      // Bubble 2: Profile Pill
                      Expanded(
                        child: Center(
                          child: Semantics(
                            button: true,
                            excludeSemantics: true,
                            label: (thread?.isGroup == true ||
                                    _threadId.startsWith('grp_'))
                                ? 'Group info for ${thread?.displayTitle ?? peer.displayName}'
                                : 'Contact info for ${peer.displayName}',
                            child: GestureDetector(
                              onTap: _showChatInfoSheet,
                              child: LiquidGlass(
                                materialLevel: 2,
                                blur: 18,
                                refractStrength: 8.0,
                                chromaticStrength: 0.45,
                                enableJellyFeedback: false,
                                borderRadius: BorderRadius.circular(999),
                                tintColor: palette.groupedSurface.withValues(
                                    alpha: palette.isDark ? 0.72 : 0.88),
                                border: Border.all(
                                  color: palette.isDark
                                      ? Colors.white.withValues(alpha: 0.14)
                                      : Colors.black.withValues(alpha: 0.08),
                                ),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 6),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Stack(
                                      clipBehavior: Clip.none,
                                      children: [
                                        () {
                                          final customGroupPhoto =
                                              (thread?.isGroup == true &&
                                                      !kIsWeb)
                                                  ? _messenger
                                                      .groupAvatarPathFor(
                                                          _threadId)
                                                  : null;
                                          final hasGroupPhoto =
                                              customGroupPhoto != null &&
                                                  File(customGroupPhoto)
                                                      .existsSync();
                                          return CircleAvatar(
                                            radius: 14,
                                            backgroundColor: _avatarColor(
                                                thread?.displayTitle ??
                                                    peer.displayName),
                                            backgroundImage: hasGroupPhoto
                                                ? FileImage(
                                                    File(customGroupPhoto))
                                                : null,
                                            child: hasGroupPhoto
                                                ? null
                                                : ((thread?.isGroup == true ||
                                                        _threadId
                                                            .startsWith('grp_'))
                                                    ? const Icon(
                                                        CupertinoIcons
                                                            .group_solid,
                                                        color: Colors.white,
                                                        size: 14,
                                                      )
                                                    : Text(
                                                        peer.displayName
                                                            .characters
                                                            .first
                                                            .toUpperCase(),
                                                        style: const TextStyle(
                                                          color: Colors.white,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                          fontSize: 12,
                                                        ),
                                                      )),
                                          );
                                        }(),
                                        if (!(thread?.isGroup == true) &&
                                            peer.online)
                                          Positioned(
                                            right: -1,
                                            bottom: -1,
                                            child: Container(
                                              width: 9,
                                              height: 9,
                                              decoration: BoxDecoration(
                                                color: palette.onlineGreen,
                                                shape: BoxShape.circle,
                                                border: Border.all(
                                                  color: palette.chromeBg,
                                                  width: 1.5,
                                                ),
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(width: 8),
                                    Flexible(
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Flexible(
                                                child: Text(
                                                  thread?.displayTitle ??
                                                      peer.displayName,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    color: palette.primaryText,
                                                    fontSize: 13.5,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 2),
                                              Icon(
                                                CupertinoIcons.chevron_forward,
                                                size: 10.5,
                                                color: palette.secondaryText,
                                              ),
                                            ],
                                          ),
                                          if (isTyping ||
                                              vanishMode !=
                                                  VanishModeOption.off ||
                                              (thread?.isGroup == true))
                                            Text(
                                              isTyping
                                                  ? 'Typing...'
                                                  : vanishMode !=
                                                          VanishModeOption.off
                                                      ? 'Temporary · ${vanishMode.label}'
                                                      : '${thread?.memberCount ?? 1} members',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: isTyping
                                                    ? palette.onlineGreen
                                                    : palette.secondaryText,
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w500,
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
                        ),
                      ),
                      const SizedBox(width: 8),
                      // Bubble 3: Call (opens anchored compact 2-option menu)
                      Semantics(
                        button: true,
                        label: 'Call options',
                        child: GestureDetector(
                          key: _callBtnKey,
                          onTap: _showAnchoredCallMenu,
                          child: LiquidGlass(
                            materialLevel: 2,
                            blur: 18,
                            refractStrength: 8.0,
                            chromaticStrength: 0.45,
                            enableJellyFeedback: false,
                            borderRadius: BorderRadius.circular(999),
                            tintColor: palette.groupedSurface.withValues(
                                alpha: palette.isDark ? 0.72 : 0.88),
                            border: Border.all(
                              color: palette.isDark
                                  ? Colors.white.withValues(alpha: 0.14)
                                  : Colors.black.withValues(alpha: 0.08),
                            ),
                            padding: const EdgeInsets.all(10),
                            child: Icon(
                              CupertinoIcons.phone_fill,
                              color: palette.primaryText,
                              size: 19,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      // Bubble 4: Search
                      Semantics(
                        button: true,
                        label: 'Search messages',
                        child: GestureDetector(
                          onTap: () =>
                              setState(() => _showSearch = !_showSearch),
                          child: LiquidGlass(
                            materialLevel: 2,
                            blur: 18,
                            refractStrength: 8.0,
                            chromaticStrength: 0.45,
                            enableJellyFeedback: false,
                            borderRadius: BorderRadius.circular(999),
                            tintColor: palette.groupedSurface.withValues(
                                alpha: palette.isDark ? 0.72 : 0.88),
                            border: Border.all(
                              color: palette.isDark
                                  ? Colors.white.withValues(alpha: 0.14)
                                  : Colors.black.withValues(alpha: 0.08),
                            ),
                            padding: const EdgeInsets.all(10),
                            child: Icon(
                              CupertinoIcons.search,
                              color: palette.primaryText,
                              size: 19,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                if (_showSearch)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 8, 8, 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: CupertinoSearchTextField(
                            controller: _searchCtrl,
                            autofocus: true,
                            placeholder: 'Search messages',
                            style: TextStyle(
                                color: palette.primaryText, fontSize: 14.5),
                            backgroundColor: palette.groupedSurface,
                            onChanged: (v) => setState(() => _searchQuery = v),
                          ),
                        ),
                        CupertinoButton(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          minimumSize: const Size(48, 44),
                          onPressed: () => setState(() {
                            _showSearch = false;
                            _searchQuery = '';
                            _searchCtrl.clear();
                          }),
                          child: Text(
                            'Done',
                            style: TextStyle(
                              color: palette.blueAction,
                              fontWeight: FontWeight.w600,
                              fontSize: 15,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                if (latestPinned != null)
                  InkWell(
                    onTap: pinnedMsgs.length > 1
                        ? () {
                            HapticFeedback.selectionClick();
                            setState(() {
                              _pinnedCursor =
                                  (_pinnedCursor + 1) % pinnedMsgs.length;
                            });
                          }
                        : null,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 8),
                      decoration: BoxDecoration(
                        color: palette.groupedSurface,
                        border: Border(
                          bottom:
                              BorderSide(color: palette.divider, width: 0.5),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            CupertinoIcons.pin_fill,
                            color: palette.blueAction,
                            size: 14,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              pinnedMsgs.length > 1
                                  ? 'Pinned (${activePinnedIdx + 1}/${pinnedMsgs.length}): ${latestPinned.previewSummary}'
                                  : 'Pinned: ${latestPinned.previewSummary}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: palette.primaryText,
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          CupertinoButton(
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(44, 36),
                            onPressed: () => _messenger.togglePinMessage(
                              threadId: _threadId,
                              messageId: latestPinned.id,
                            ),
                            child: Icon(
                              CupertinoIcons.xmark,
                              color: palette.secondaryText,
                              size: 15,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                if (_isUploading)
                  LinearProgressIndicator(
                    minHeight: 2,
                    color: palette.bubbleSent,
                  ),

                // Message Thread
                Expanded(
                  child: Stack(
                    children: [
                      Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 680),
                          child: visibleMsgs.isEmpty && !showTypingRow
                              ? Center(
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 32),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          _threadId.startsWith('saved__')
                                              ? CupertinoIcons.bookmark_fill
                                              : CupertinoIcons.chat_bubble_2,
                                          color: palette.secondaryText,
                                          size: 40,
                                        ),
                                        const SizedBox(height: 12),
                                        Text(
                                          _threadId.startsWith('saved__')
                                              ? 'Saved Messages'
                                              : 'Say hi to ${peer.displayName}',
                                          style: TextStyle(
                                            color: palette.primaryText,
                                            fontSize: 16,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          _threadId.startsWith('saved__')
                                              ? 'Keep personal cloud notes, files, checklists, links, and forwarded messages synced across devices.'
                                              : 'Messages, voice notes, polls, checklists, calls, and files sync directly between you.',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            color: palette.secondaryText,
                                            fontSize: 13.5,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                )
                              : ListView.builder(
                                  controller: _scrollCtrl,
                                  reverse: true,
                              physics: const BouncingScrollPhysics(),
                              padding: const EdgeInsets.fromLTRB(10, 12, 10, 12),
                              itemCount:
                                  visibleMsgs.length + (showTypingRow ? 1 : 0),
                              itemBuilder: (_, revIdx) {
                                if (showTypingRow && revIdx == 0) {
                                  return _buildTypingBubble(palette);
                                }
                                final msgListOffset =
                                    showTypingRow ? revIdx - 1 : revIdx;
                                final idx =
                                    visibleMsgs.length - 1 - msgListOffset;
                                final msg = visibleMsgs[idx];
                                final prev =
                                    idx > 0 ? visibleMsgs[idx - 1] : null;
                                final next = idx < visibleMsgs.length - 1
                                    ? visibleMsgs[idx + 1]
                                    : null;

                                final showTimestampHeader = prev == null ||
                                    (msg.createdAtMs - prev.createdAtMs) >
                                        15 * 60 * 1000;

                                if (msg.msgType == ChatMessageType.system ||
                                    msg.msgType == ChatMessageType.callEvent) {
                                  return Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (showTimestampHeader)
                                        _buildTimestampHeader(
                                          msg.createdAt,
                                          palette,
                                        ),
                                      _buildCenterNotice(msg, palette),
                                    ],
                                  );
                                }

                                final isMe = msg.senderId == myId;
                                final nextSameSender = next != null &&
                                    next.senderId == msg.senderId &&
                                    next.msgType != ChatMessageType.system &&
                                    next.msgType != ChatMessageType.callEvent &&
                                    (next.createdAtMs - msg.createdAtMs) <=
                                        5 * 60 * 1000;
                                final prevSameSender = prev != null &&
                                    prev.senderId == msg.senderId &&
                                    prev.msgType != ChatMessageType.system &&
                                    prev.msgType != ChatMessageType.callEvent &&
                                    (msg.createdAtMs - prev.createdAtMs) <=
                                        5 * 60 * 1000;

                                return Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (showTimestampHeader)
                                      _buildTimestampHeader(
                                        msg.createdAt,
                                        palette,
                                      ),
                                    AshSmokeDisintegrate(
                                      key: ValueKey('ash_${msg.id}'),
                                      disintegrating:
                                          _ashDeletingIds.contains(msg.id),
                                      isDark: palette.isDark,
                                      onCompleted: () {
                                        final forEveryone =
                                            _ashDeleteForEveryone[msg.id] ??
                                                true;
                                        if (mounted) {
                                          setState(() {
                                            _ashDeletingIds.remove(msg.id);
                                            _ashDeleteForEveryone
                                                .remove(msg.id);
                                          });
                                        }
                                        _messenger.deleteMessage(
                                          threadId: _threadId,
                                          messageId: msg.id,
                                          forEveryone: forEveryone,
                                        );
                                      },
                                      child: _buildMessageBubble(
                                        msg: msg,
                                        isMe: isMe,
                                        myId: myId,
                                        isGroupEnd: !nextSameSender,
                                        isGroupStart: !prevSameSender,
                                        isLatestOutgoing: idx == lastOutgoingIdx,
                                        palette: palette,
                                      ),
                                    ),
                                  ],
                                );
                              },
                            ),
                    ),
                  ),
                      if (_showScrollToBottom)
                        Positioned(
                          right: 16,
                          bottom: 12,
                          child: Semantics(
                            button: true,
                            label: 'Jump to latest message',
                            child: GestureDetector(
                              onTap: _scrollToBottom,
                              child: Container(
                                width: 44,
                                height: 44,
                                decoration: BoxDecoration(
                                  color: palette.groupedSurface,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: palette.divider,
                                    width: 1,
                                  ),
                                ),
                                child: Icon(
                                  CupertinoIcons.chevron_down,
                                  color: palette.primaryText,
                                  size: 19,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),

                // Reply / Edit Banner
                if (_replyingTo != null || _editingMessage != null)
                  Container(
                    padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
                    decoration: BoxDecoration(
                      color: palette.chromeBg,
                      border: Border(
                        top: BorderSide(color: palette.divider, width: 0.5),
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 3,
                          height: 30,
                          decoration: BoxDecoration(
                            color: palette.bubbleSent,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _editingMessage != null
                                    ? 'Editing message'
                                    : 'Replying to ${_replyingTo!.senderName}',
                                style: TextStyle(
                                  color: palette.blueAction,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                _editingMessage != null
                                    ? _editingMessage!.body
                                    : _replyingTo!.previewText,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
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
                          onPressed: () => setState(() {
                            _replyingTo = null;
                            _editingMessage = null;
                            _inputCtrl.clear();
                          }),
                          child: Icon(
                            CupertinoIcons.xmark_circle_fill,
                            color: palette.secondaryText,
                            size: 20,
                          ),
                        ),
                      ],
                    ),
                  ),

                // Glass Slot 2: Authentic iMessage Composer Bar
                _buildComposerBar(palette),
                if (_showMediaTray)
                  MessengerMediaTray(
                    onEmojiSelected: (emoji) {
                      final text = _inputCtrl.text;
                      final sel = _inputCtrl.selection;
                      final start = sel.isValid ? sel.start : text.length;
                      final end = sel.isValid ? sel.end : text.length;
                      final next = text.replaceRange(start, end, emoji);
                      _inputCtrl.value = TextEditingValue(
                        text: next,
                        selection: TextSelection.collapsed(
                          offset: start + emoji.length,
                        ),
                      );
                    },
                    onBackspace: () {
                      final chars = _inputCtrl.text.characters;
                      if (chars.isEmpty) return;
                      final next = chars.skipLast(1).toString();
                      _inputCtrl.value = TextEditingValue(
                        text: next,
                        selection: TextSelection.collapsed(offset: next.length),
                      );
                    },
                    onStickerSelected: _sendSticker,
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildTimestampHeader(DateTime dt, _ChatPalette palette) {
    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 6),
      child: Center(
        child: Text(
          _formatTimestampHeader(dt),
          style: TextStyle(
            color: palette.secondaryText,
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }

  Widget _buildTypingBubble(_ChatPalette palette) {
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 6),
      child: Align(
        alignment: Alignment.centerLeft,
        child: CustomPaint(
          painter: _IMessageBubblePainter(
            color: palette.bubbleReceived,
            isMe: false,
            hasTail: true,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 16, 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _typingDot(palette.secondaryText.withValues(alpha: 0.5)),
                const SizedBox(width: 5),
                _typingDot(palette.secondaryText.withValues(alpha: 0.75)),
                const SizedBox(width: 5),
                _typingDot(palette.secondaryText),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _typingDot(Color color) {
    return Container(
      width: 7,
      height: 7,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }

  Widget _buildCenterNotice(ChatMessage msg, _ChatPalette palette) {
    String label = msg.body;
    IconData? icon;
    if (msg.msgType == ChatMessageType.callEvent) {
      try {
        final map = jsonDecode(msg.body) as Map<String, dynamic>;
        final isVideo = map['callType'] == 'video';
        final st = map['status']?.toString() ?? 'ended';
        final dur = (map['durationSec'] as num?)?.toInt() ?? 0;
        final kind = isVideo ? 'Video Call' : 'Audio Call';
        if (dur > 0) {
          final m = (dur ~/ 60).toString().padLeft(2, '0');
          final s = (dur % 60).toString().padLeft(2, '0');
          label = '$kind · $m:$s';
        } else if (st == 'declined') {
          label = '$kind Declined';
        } else if (st == 'missed') {
          label = 'Missed $kind';
        } else {
          label = kind;
        }
        icon = isVideo
            ? CupertinoIcons.videocam_fill
            : CupertinoIcons.phone_fill;
      } catch (_) {
        label = 'Call';
        icon = CupertinoIcons.phone_fill;
      }
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Center(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, color: palette.secondaryText, size: 12.5),
              const SizedBox(width: 5),
            ],
            Flexible(
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: palette.secondaryText,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String? _receiptLabel(ChatMessage msg, _ChatPalette palette) {
    if (msg.deletedForEveryone) return null;
    switch (msg.status) {
      case 'sending':
        return 'Sending...';
      case 'failed':
        return 'Not Delivered';
      case 'read':
        return 'Read ${DateFormat.Hm().format(msg.createdAt)}';
      default:
        return 'Delivered';
    }
  }

  Widget _buildMessageBubble({
    required ChatMessage msg,
    required bool isMe,
    required String myId,
    required bool isGroupEnd,
    required bool isGroupStart,
    required bool isLatestOutgoing,
    required _ChatPalette palette,
  }) {
    final bubbleColor = msg.deletedForEveryone
        ? palette.groupedSurface
        : (isMe ? palette.bubbleSent : palette.bubbleReceived);
    final textColor = msg.deletedForEveryone
        ? palette.secondaryText
        : (isMe ? Colors.white : palette.primaryText);
    final subtleColor = msg.deletedForEveryone
        ? palette.secondaryText
        : (isMe
            ? Colors.white.withValues(alpha: 0.78)
            : palette.secondaryText);

    final isPlainImage = msg.msgType == ChatMessageType.image &&
        !msg.viewOnce &&
        !msg.deletedForEveryone &&
        msg.body.isEmpty &&
        msg.replyTo == null &&
        msg.forwardedFrom == null &&
        msg.expiresAtMs == null;

    final leftPad = !isMe && isGroupEnd ? 19.0 : (isPlainImage ? 5.0 : 14.0);
    final rightPad = isMe && isGroupEnd ? 19.0 : (isPlainImage ? 5.0 : 14.0);
    final topPad = isPlainImage ? 5.0 : 9.0;
    final bottomPad = isPlainImage ? 5.0 : 9.0;

    final isStarred =
        !msg.deletedForEveryone && _messenger.isMessageStarred(msg.id);
    final showReceipt = isMe && isLatestOutgoing && !msg.deletedForEveryone;
    final receiptText = showReceipt ? _receiptLabel(msg, palette) : null;
    final showBelowMeta = showReceipt ||
        isStarred ||
        (msg.silent && !msg.deletedForEveryone) ||
        (msg.edited && !msg.deletedForEveryone);

    return Dismissible(
      key: ValueKey('msg_swipe_${msg.id}'),
      direction: DismissDirection.startToEnd,
      confirmDismiss: (_) async {
        _startReply(msg);
        return false;
      },
      background: Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.only(left: 16),
          child: Icon(
            CupertinoIcons.reply,
            color: palette.secondaryText,
            size: 20,
          ),
        ),
      ),
      child: Padding(
        padding: EdgeInsets.only(
          top: msg.reactions.isNotEmpty && !msg.deletedForEveryone
              ? 14
              : (isGroupStart ? 6 : 2),
          bottom: showBelowMeta ? 4 : (isGroupEnd ? 4 : 2),
        ),
        child: Column(
          crossAxisAlignment:
              isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!isMe &&
                !msg.deletedForEveryone &&
                isGroupStart &&
                (_messenger.threadById(_threadId)?.isGroup == true ||
                    _threadId.startsWith('grp_')))
              Padding(
                padding: const EdgeInsets.only(left: 14, bottom: 3),
                child: Text(
                  _messenger.resolveSenderDisplayName(
                    msg.senderId,
                    thread: _messenger.threadById(_threadId),
                  ),
                  style: TextStyle(
                    color: palette.secondaryText,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            Align(
              alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
              child: GestureDetector(
                onDoubleTap: msg.deletedForEveryone
                    ? null
                    : () {
                        HapticFeedback.lightImpact();
                        _messenger.toggleReaction(
                          threadId: _threadId,
                          messageId: msg.id,
                          emoji: '❤️',
                        );
                      },
                onLongPress: () => _showMessageActions(msg),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: MediaQuery.of(context).size.width * 0.76,
                      ),
                      child: CustomPaint(
                        painter: _IMessageBubblePainter(
                          color: bubbleColor,
                          isMe: isMe,
                          hasTail: isGroupEnd,
                        ),
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(
                            leftPad,
                            topPad,
                            rightPad,
                            bottomPad,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (msg.forwardedFrom != null &&
                                  !msg.deletedForEveryone)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 4),
                                  child: Text(
                                    'Forwarded',
                                    style: TextStyle(
                                      color: subtleColor,
                                      fontSize: 11,
                                      fontStyle: FontStyle.italic,
                                    ),
                                  ),
                                ),
                              if (msg.replyTo != null &&
                                  !msg.deletedForEveryone)
                                Container(
                                  margin: const EdgeInsets.only(bottom: 6),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isMe
                                        ? Colors.black.withValues(alpha: 0.18)
                                        : palette.canvasBg
                                            .withValues(alpha: 0.55),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border(
                                      left: BorderSide(
                                        color: isMe
                                            ? Colors.white
                                            : palette.blueAction,
                                        width: 2.5,
                                      ),
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        msg.replyTo!.senderName,
                                        style: TextStyle(
                                          color: isMe
                                              ? Colors.white
                                              : palette.blueAction,
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      Text(
                                        msg.replyTo!.previewText,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: subtleColor,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              _buildBubbleBody(
                                  msg, isMe, myId, textColor, subtleColor),
                              if (!msg.deletedForEveryone) ...[
                                const SizedBox(height: 3),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (msg.expiresAtMs != null) ...[
                                      Icon(
                                        CupertinoIcons.timer,
                                        color: subtleColor,
                                        size: 10.5,
                                      ),
                                      const SizedBox(width: 3),
                                      Text(
                                        _formatRemainingExpiry(
                                            msg.expiresAtMs!),
                                        style: TextStyle(
                                          color: subtleColor,
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                    ],
                                    Text(
                                      DateFormat('HH:mm')
                                          .format(msg.createdAt.toLocal()),
                                      style: TextStyle(
                                        color: subtleColor,
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w500,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (msg.reactions.isNotEmpty && !msg.deletedForEveryone)
                      Positioned(
                        top: -12,
                        left: isMe ? 8 : null,
                        right: isMe ? null : 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2.5,
                          ),
                          decoration: BoxDecoration(
                            color: palette.bubbleReceived,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: palette.canvasBg,
                              width: 1.5,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: msg.reactions.entries.map((e) {
                              return Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 2),
                                child: AppleEmojiText(
                                  e.value.length > 1
                                      ? '${e.key}${e.value.length}'
                                      : e.key,
                                  style: TextStyle(
                                    color: palette.primaryText,
                                    fontSize: 12,
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (showBelowMeta)
              Padding(
                padding: EdgeInsets.only(
                  top: 3,
                  right: isMe ? 10 : 0,
                  left: isMe ? 0 : 10,
                ),
                child: msg.status == 'failed' && showReceipt
                    ? InkWell(
                        borderRadius: BorderRadius.circular(6),
                        onTap: () => _messenger.retryFailedMessage(
                          msg.threadId,
                          msg.id,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 4, vertical: 2),
                          child: Text(
                            'Failed · Tap to retry',
                            style: TextStyle(
                              color: palette.destructiveRed,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      )
                    : Text(
                        [
                          if (isStarred) 'Starred',
                          if (msg.silent && !msg.deletedForEveryone) 'Silent',
                          if (msg.edited && !msg.deletedForEveryone) 'Edited',
                          if (receiptText != null) receiptText,
                        ].join(' · '),
                        style: TextStyle(
                          color: palette.secondaryText,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildBubbleBody(
    ChatMessage msg,
    bool isMe,
    String myId,
    Color textColor,
    Color subtleColor,
  ) {
    final palette = _ChatPalette.of(context);
    if (msg.deletedForEveryone) {
      return Text(
        'Message was deleted',
        style: TextStyle(
          color: subtleColor,
          fontSize: 14,
          fontStyle: FontStyle.italic,
        ),
      );
    }

    final parsedLoc = ParsedChatLocation.tryParse(msg.body);
    if (parsedLoc != null) {
      return ChatLocationBubbleCard(location: parsedLoc, isMe: isMe);
    }

    final livePhoto = CloudeXLivePhoto.tryDecodePayload(msg.body);
    if (livePhoto != null) {
      return LivePhotoPlayerCard(
        photoPath: livePhoto.photoPath,
        videoPath: livePhoto.videoPath,
      );
    }

    final sticker = CloudeXSticker.tryDecodePayload(msg.body);
    if (sticker != null) {
      final hasLocalVid = !kIsWeb &&
          sticker.isVideo &&
          sticker.videoPath != null &&
          sticker.videoPath!.isNotEmpty &&
          File(sticker.videoPath!).existsSync();
      final hasLocalImg = !kIsWeb &&
          sticker.imagePath != null &&
          sticker.imagePath!.isNotEmpty &&
          File(sticker.imagePath!).existsSync();
      final isPlaying = _playingStickerMsgId == msg.id;

      if (hasLocalVid) {
        return _InlineVideoStickerCard(
          videoFile: File(sticker.videoPath!),
          label: sticker.label,
          textColor: textColor,
        );
      }

      return GestureDetector(
        onTap: sticker.hasAudio ? () => _toggleStickerAudio(msg.id, sticker) : null,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment:
              isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                if (hasLocalImg)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: Image.file(
                      File(sticker.imagePath!),
                      width: 156,
                      height: 156,
                      fit: BoxFit.cover,
                    ),
                  )
                else if (sticker.emoji.isNotEmpty)
                  Text(sticker.emoji, style: const TextStyle(fontSize: 56))
                else
                  Container(
                    width: 132,
                    height: 132,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: Colors.black26,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: const Icon(CupertinoIcons.sparkles,
                        color: Colors.white70, size: 32),
                  ),
                if (sticker.hasAudio)
                  Positioned(
                    right: 8,
                    bottom: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: isPlaying
                            ? const Color(0xFF16A34A)
                            : Colors.black.withValues(alpha: 0.72),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            isPlaying
                                ? CupertinoIcons.stop_fill
                                : CupertinoIcons.speaker_2_fill,
                            size: 11,
                            color: Colors.white,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            isPlaying ? 'Playing' : 'Sound',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            if (sticker.label.isNotEmpty) ...[
              const SizedBox(height: 5),
              Text(
                sticker.label,
                style: TextStyle(
                  color: textColor,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ],
        ),
      );
    }

    if (msg.viewOnce &&
        (msg.msgType == ChatMessageType.image ||
            msg.msgType == ChatMessageType.video)) {
      final alreadyViewed = msg.viewedBy.contains(myId) && !isMe;
      return GestureDetector(
        onTap: alreadyViewed ? null : () => _openAttachment(msg),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              alreadyViewed
                  ? CupertinoIcons.checkmark_circle_fill
                  : CupertinoIcons.flame_fill,
              color: isMe ? Colors.white : const Color(0xFFD97706),
              size: 18,
            ),
            const SizedBox(width: 8),
            Text(
              alreadyViewed
                  ? 'Opened'
                  : (msg.msgType == ChatMessageType.video
                      ? 'View Once Video'
                      : 'View Once Photo'),
              style: TextStyle(
                color: textColor,
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      );
    }

    switch (msg.msgType) {
      case ChatMessageType.text:
      case ChatMessageType.system:
      case ChatMessageType.callEvent:
        final scale = _messenger.preferences.fontScaleFactor;
        final extractedUrl = extractFirstUrl(msg.body);
        final textWidget = AppleEmojiText(
          msg.body,
          enlargeEmojiOnly: true,
          style: TextStyle(
            color: textColor,
            fontSize: 15.5 * scale,
            height: 1.3,
          ),
        );
        if (extractedUrl == null || msg.msgType != ChatMessageType.text) {
          return textWidget;
        }
        final url = extractedUrl;
        final uri = Uri.tryParse(url);
        final isInvite = uri?.host.contains('cloudex.bytex.work') == true &&
            (uri?.path.startsWith('/invite/') ?? false);
        final isStudyGroupCard = msg.body.contains('[Study Group Invite]');
        final sgCodeMatch =
            RegExp(r'Code:\s*([A-Z0-9]{4,12})', caseSensitive: false)
                .firstMatch(msg.body);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            textWidget,
            if (!isStudyGroupCard && !isInvite)
              ChatLinkPreviewCard(url: url, isMe: isMe)
            else ...[
              const SizedBox(height: 8),
              InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () async {
                if (isStudyGroupCard || isInvite) {
                  String? joinCode = sgCodeMatch?.group(1)?.toUpperCase();
                  Map<String, dynamic>? res;
                  if (isInvite) {
                    res = await _messenger.redeemSmartInvite(url);
                    final inv = res['invite'];
                    if (inv is Map && inv['kind'] == 'study_group') {
                      final payload = inv['payload'];
                      if (payload is Map &&
                          payload['joinCode']?.toString().isNotEmpty == true) {
                        joinCode = payload['joinCode'].toString().toUpperCase();
                      }
                    }
                  }
                  if (joinCode != null && joinCode.isNotEmpty) {
                    final joined = await LearnSocialService.instance
                        .joinOrSaveGroupByCode(joinCode);
                    if (!mounted) return;
                    Navigator.of(context).push(
                      CupertinoPageRoute(
                        builder: (_) =>
                            LearnStudyGroupDetailScreen(groupId: joined.id),
                      ),
                    );
                    return;
                  }
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(res?['ok'] == true
                            ? 'Invite redeemed successfully.'
                            : (res?['error']?.toString() ??
                                'Could not redeem invite.')),
                      ),
                    );
                  }
                } else {
                  Clipboard.setData(ClipboardData(text: url));
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Copied link to clipboard.')),
                    );
                  }
                }
              },
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: isMe
                      ? Colors.black.withValues(alpha: 0.20)
                      : palette.canvasBg.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isStudyGroupCard
                          ? CupertinoIcons.book_fill
                          : (isInvite
                              ? CupertinoIcons.sparkles
                              : CupertinoIcons.link),
                      color: isMe ? Colors.white : palette.blueAction,
                      size: 15,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isStudyGroupCard
                                ? 'Open Study Group in CloudeX Learn'
                                : (isInvite
                                    ? 'CloudeX Smart Invite'
                                    : (uri?.host ?? 'Web Link')),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: isMe ? Colors.white : palette.primaryText,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            isStudyGroupCard
                                ? 'Tap to join study workspace'
                                : (isInvite ? 'Tap to join or open' : url),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: subtleColor,
                              fontSize: 11.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            ],
          ],
        );
      case ChatMessageType.image:
        final att = msg.attachment;
        if (att == null) {
          return Text('Photo', style: TextStyle(color: textColor));
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GestureDetector(
              onTap: () => _openAttachment(msg),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: FutureBuilder<File>(
                  future: _getAttachmentFuture(msg),
                  builder: (_, snap) {
                    if (snap.hasData) {
                      return ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: 230,
                          maxHeight: 260,
                        ),
                        child: Image.file(snap.data!, fit: BoxFit.cover),
                      );
                    }
                    return Container(
                      width: 210,
                      height: 150,
                      color: palette.groupedSurface,
                      alignment: Alignment.center,
                      child: snap.hasError
                          ? Icon(
                              CupertinoIcons.exclamationmark_triangle,
                              color: textColor,
                            )
                          : CupertinoActivityIndicator(color: textColor),
                    );
                  },
                ),
              ),
            ),
            if (msg.body.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 6, 8, 2),
                child: Text(
                  msg.body,
                  style: TextStyle(color: textColor, fontSize: 15),
                ),
              ),
          ],
        );
      case ChatMessageType.video:
        final att = msg.attachment;
        return GestureDetector(
          onTap: () => _openAttachment(msg),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.22),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  CupertinoIcons.play_fill,
                  color: textColor,
                  size: 19,
                ),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      att?.filename ?? 'Video clip',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: textColor,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      'Tap to play · ${att?.formattedSize ?? ''}',
                      style: TextStyle(color: subtleColor, fontSize: 12),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      case ChatMessageType.voiceNote:
      case ChatMessageType.audio:
        return _VoiceAudioPlayerTile(
          msg: msg,
          isMe: isMe,
          textColor: textColor,
          subtleColor: subtleColor,
          loadFile: () => _getAttachmentFuture(msg),
        );
      case ChatMessageType.poll:
        if (msg.poll == null) {
          return Text(msg.body, style: TextStyle(color: textColor));
        }
        return ChatPollBubbleCard(
          msg: msg,
          poll: msg.poll!,
          isMe: isMe,
          myId: myId,
        );
      case ChatMessageType.checklist:
        if (msg.checklist == null) {
          return Text(msg.body, style: TextStyle(color: textColor));
        }
        return ChatChecklistBubbleCard(
          msg: msg,
          checklist: msg.checklist!,
          isMe: isMe,
        );
      case ChatMessageType.contactCard:
        if (msg.contactCard == null) {
          return Text(msg.body, style: TextStyle(color: textColor));
        }
        return ChatContactBubbleCard(
          contact: msg.contactCard!,
          isMe: isMe,
          onMessageTap: (targetPeer) {
            if (targetPeer.cloudexId.isEmpty) return;
            Navigator.of(context).push(
              CupertinoPageRoute(
                builder: (_) => ChatConversationScreen(peer: targetPeer),
              ),
            );
          },
        );
      case ChatMessageType.file:
      case ChatMessageType.cloudFile:
        final att = msg.attachment;
        final isCloud = msg.msgType == ChatMessageType.cloudFile;
        return GestureDetector(
          onTap: () => _openAttachment(msg),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  isCloud
                      ? CupertinoIcons.cloud_download_fill
                      : CupertinoIcons.doc_fill,
                  color: textColor,
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      att?.filename ?? 'Shared file',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: textColor,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      '${att?.formattedSize ?? ''} · ${isCloud ? 'CloudeX Cloud' : 'Encrypted'}',
                      style: TextStyle(color: subtleColor, fontSize: 12),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
    }
  }

  Widget _buildComposerBar(_ChatPalette palette) {
    final pillBg =
        palette.isDark ? const Color(0xFF1C1C1E) : const Color(0xFFFFFFFF);
    final plusBg =
        palette.isDark ? const Color(0xFF2C2C2E) : const Color(0xFFE5E5EA);

    if (_isRecordingVoice) {
      final secs = (_recordElapsedMs / 1000).floor();
      final m = (secs ~/ 60).toString().padLeft(2, '0');
      final s = (secs % 60).toString().padLeft(2, '0');
      return LiquidGlass(
        materialLevel: 2,
        blur: 22,
        refractStrength: 10.0,
        chromaticStrength: 0.8,
        enableJellyFeedback: false,
        customShadows: const [],
        borderRadius: BorderRadius.zero,
        tintColor: palette.chromeBg.withValues(alpha: 0.88),
        border: Border(
          top: BorderSide(color: palette.divider, width: 0.5),
        ),
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
        child: Row(
          children: [
            Semantics(
              button: true,
              label: 'Cancel recording',
              child: CupertinoButton(
                padding: EdgeInsets.zero,
                minimumSize: const Size(44, 44),
                onPressed: _cancelVoiceRecord,
                child: Icon(
                  CupertinoIcons.trash_fill,
                  color: palette.destructiveRed,
                  size: 20,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: palette.destructiveRed,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '$m:$s',
              style: TextStyle(
                color: palette.primaryText,
                fontSize: 14,
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: SizedBox(
                height: 26,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: _recordWaveform.map((amp) {
                    return Container(
                      width: 3,
                      height: 6 + (amp * 18),
                      margin: const EdgeInsets.symmetric(horizontal: 1.5),
                      decoration: BoxDecoration(
                        color: palette.bubbleSent,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Semantics(
              button: true,
              label: 'Send voice recording',
              child: InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: _finishAndSendVoice,
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: palette.bubbleSent,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    CupertinoIcons.arrow_up,
                    color: Colors.white,
                    size: 19,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Semantics(
            button: true,
            label: 'Add attachment or timer',
            child: GestureDetector(
              onTap: _showAttachmentMenu,
              child: LiquidGlass(
                materialLevel: 2,
                blur: 20,
                refractStrength: 8.0,
                chromaticStrength: 0.6,
                enableJellyFeedback: false,
                borderRadius: BorderRadius.circular(999),
                tintColor: plusBg.withValues(alpha: palette.isDark ? 0.72 : 0.84),
                padding: const EdgeInsets.all(9),
                child: Icon(
                  CupertinoIcons.plus,
                  color: palette.primaryText,
                  size: 20,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: LiquidGlass(
              materialLevel: 2,
              blur: 22,
              refractStrength: 9.0,
              chromaticStrength: 0.6,
              enableJellyFeedback: false,
              borderRadius: BorderRadius.circular(24),
              tintColor: pillBg.withValues(alpha: palette.isDark ? 0.76 : 0.86),
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 3, 0, 3),
                    child: Semantics(
                      button: true,
                      label: 'Emoji and stickers',
                      child: InkWell(
                        borderRadius: BorderRadius.circular(18),
                        onTap: () {
                          HapticFeedback.selectionClick();
                          if (!_showMediaTray) {
                            _inputFocus.unfocus();
                          }
                          setState(() => _showMediaTray = !_showMediaTray);
                        },
                        child: SizedBox(
                          width: 34,
                          height: 34,
                          child: Icon(
                            _showMediaTray
                                ? CupertinoIcons.keyboard
                                : CupertinoIcons.smiley,
                            color: _showMediaTray
                                ? palette.primaryText
                                : palette.secondaryText,
                            size: 20,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(0, 3, 2, 3),
                    child: Tooltip(
                      message: 'Tag @CX-AI',
                      child: InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: () {
                          HapticFeedback.selectionClick();
                          final cur = _inputCtrl.text;
                          if (!CloudexAiAppAgent.containsMention(cur)) {
                            final next = cur.trim().isEmpty
                                ? '@CX-AI '
                                : '@CX-AI $cur';
                            _inputCtrl.value = TextEditingValue(
                              text: next,
                              selection: TextSelection.collapsed(
                                offset: next.length,
                              ),
                            );
                          }
                          _inputFocus.requestFocus();
                        },
                        child: const SizedBox(
                          width: 30,
                          height: 34,
                          child: Icon(
                            CupertinoIcons.sparkles,
                            color: Color(0xFF10B981),
                            size: 18,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: TextField(
                      controller: _inputCtrl,
                      focusNode: _inputFocus,
                      onTap: () {
                        if (_showMediaTray) {
                          setState(() => _showMediaTray = false);
                        }
                      },
                      minLines: 1,
                      maxLines: 5,
                      textAlignVertical: TextAlignVertical.center,
                      textCapitalization: TextCapitalization.sentences,
                      style: TextStyle(
                        color: palette.primaryText,
                        fontSize: 15.5,
                      ),
                      decoration: InputDecoration(
                        hintText: 'Message',
                        hintStyle: TextStyle(
                          color: palette.secondaryText,
                          fontSize: 15.5,
                        ),
                        border: InputBorder.none,
                        isDense: true,
                        contentPadding:
                            const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                      ),
                    ),
                  ),
                  if (!_hasTypedText)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Semantics(
                        button: true,
                        label: 'Camera and video notes',
                        child: InkWell(
                          borderRadius: BorderRadius.circular(18),
                          onTap: _showCameraActionMenu,
                          child: SizedBox(
                            width: 34,
                            height: 34,
                            child: Icon(
                              CupertinoIcons.camera_fill,
                              color: palette.secondaryText,
                              size: 19,
                            ),
                          ),
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(2, 3, 4, 3),
                    child: Semantics(
                      button: true,
                      label: _hasTypedText
                          ? 'Send message (long-press for silent or schedule)'
                          : 'Record voice message',
                      child: InkWell(
                        borderRadius: BorderRadius.circular(18),
                        onTap:
                            _hasTypedText ? _sendTextOrEdit : _startVoiceRecord,
                        onLongPress: _hasTypedText && _editingMessage == null
                            ? () {
                                HapticFeedback.mediumImpact();
                                showScheduleOrSilentSendSheet(
                                  context: context,
                                  onSendSilently: () =>
                                      _sendTextOrEdit(silent: true),
                                  onScheduleAt: _handleScheduleSend,
                                  onViewScheduledQueue: () =>
                                      showScheduledQueueSheet(
                                    context: context,
                                    threadId: _threadId,
                                  ),
                                );
                              }
                            : null,
                        child: SizedBox(
                          width: 36,
                          height: 34,
                          child: Center(
                            child: Container(
                              width: 30,
                              height: 30,
                              decoration: BoxDecoration(
                                color: _hasTypedText
                                    ? palette.bubbleSent
                                    : Colors.transparent,
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                _hasTypedText
                                    ? CupertinoIcons.arrow_up
                                    : CupertinoIcons.mic_fill,
                                color: _hasTypedText
                                    ? Colors.white
                                    : palette.secondaryText,
                                size: _hasTypedText ? 17 : 19,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _IMessageBubblePainter extends CustomPainter {
  final Color color;
  final bool isMe;
  final bool hasTail;

  _IMessageBubblePainter({
    required this.color,
    required this.isMe,
    required this.hasTail,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    if (!hasTail || w < 28 || h < 24) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Offset.zero & size,
          const Radius.circular(18),
        ),
        paint,
      );
      return;
    }

    const r = 18.0;
    const tailW = 6.0;
    final path = Path();

    if (isMe) {
      final bodyRight = w - tailW;
      path
        ..moveTo(r, 0)
        ..lineTo(bodyRight - r, 0)
        ..quadraticBezierTo(bodyRight, 0, bodyRight, r)
        ..lineTo(bodyRight, h - 10)
        ..quadraticBezierTo(bodyRight, h - 2, w, h)
        ..quadraticBezierTo(bodyRight - 1, h + 0.5, bodyRight - 7, h - 3)
        ..quadraticBezierTo(bodyRight - 11, h, bodyRight - r, h)
        ..lineTo(r, h)
        ..quadraticBezierTo(0, h, 0, h - r)
        ..lineTo(0, r)
        ..quadraticBezierTo(0, 0, r, 0)
        ..close();
    } else {
      const bodyLeft = tailW;
      path
        ..moveTo(bodyLeft + r, 0)
        ..lineTo(w - r, 0)
        ..quadraticBezierTo(w, 0, w, r)
        ..lineTo(w, h - r)
        ..quadraticBezierTo(w, h, w - r, h)
        ..lineTo(bodyLeft + r, h)
        ..quadraticBezierTo(bodyLeft + 11, h, bodyLeft + 7, h - 3)
        ..quadraticBezierTo(bodyLeft + 1, h + 0.5, 0, h)
        ..quadraticBezierTo(bodyLeft, h - 2, bodyLeft, h - 10)
        ..lineTo(bodyLeft, r)
        ..quadraticBezierTo(bodyLeft, 0, bodyLeft + r, 0)
        ..close();
    }

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _IMessageBubblePainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.isMe != isMe ||
        oldDelegate.hasTail != hasTail;
  }
}

class _VoiceAudioPlayerTile extends StatefulWidget {
  final ChatMessage msg;
  final bool isMe;
  final Color textColor;
  final Color subtleColor;
  final Future<File> Function() loadFile;

  const _VoiceAudioPlayerTile({
    required this.msg,
    required this.isMe,
    required this.textColor,
    required this.subtleColor,
    required this.loadFile,
  });

  @override
  State<_VoiceAudioPlayerTile> createState() => _VoiceAudioPlayerTileState();
}

class _VoiceAudioPlayerTileState extends State<_VoiceAudioPlayerTile> {
  final AudioPlayer _player = AudioPlayer();
  bool _isLoading = false;
  bool _isPlaying = false;
  double _speed = 1.0;
  Duration _pos = Duration.zero;
  Duration _dur = Duration.zero;
  StreamSubscription? _posSub;
  StreamSubscription? _durSub;
  StreamSubscription? _doneSub;

  @override
  void initState() {
    super.initState();
    final attDur = widget.msg.attachment?.durationMs ?? 0;
    if (attDur > 0) {
      _dur = Duration(milliseconds: attDur);
    }
    _posSub = _player.onPositionChanged.listen((p) {
      if (mounted) setState(() => _pos = p);
    });
    _durSub = _player.onDurationChanged.listen((d) {
      if (mounted && d.inMilliseconds > 0) setState(() => _dur = d);
    });
    _doneSub = _player.onPlayerComplete.listen((_) {
      if (mounted) {
        setState(() {
          _isPlaying = false;
          _pos = Duration.zero;
        });
      }
    });
  }

  @override
  void dispose() {
    _posSub?.cancel();
    _durSub?.cancel();
    _doneSub?.cancel();
    _player.dispose();
    super.dispose();
  }

  Future<void> _togglePlay() async {
    if (_isLoading) return;
    if (_isPlaying) {
      await _player.pause();
      setState(() => _isPlaying = false);
      return;
    }

    setState(() => _isLoading = true);
    try {
      final file = await widget.loadFile();
      await _player.setPlaybackRate(_speed);
      await _player.play(DeviceFileSource(file.path));
      if (mounted) setState(() => _isPlaying = true);
    } catch (_) {
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _cycleSpeed() async {
    HapticFeedback.selectionClick();
    final next = _speed == 1.0 ? 1.5 : (_speed == 1.5 ? 2.0 : 1.0);
    setState(() => _speed = next);
    if (_isPlaying) {
      try {
        await _player.setPlaybackRate(next);
      } catch (_) {}
    }
  }

  String _fmtDur(Duration d) {
    final s = d.inSeconds;
    final mins = (s ~/ 60).toString();
    final secs = (s % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  @override
  Widget build(BuildContext context) {
    final att = widget.msg.attachment;
    final isVoice = widget.msg.msgType == ChatMessageType.voiceNote;
    final totalMs = _dur.inMilliseconds;
    final progress =
        totalMs > 0 ? (_pos.inMilliseconds / totalMs).clamp(0.0, 1.0) : 0.0;
    final bars = att?.waveform ??
        const [0.35, 0.7, 0.5, 0.9, 0.6, 0.4, 0.8, 0.65, 0.45, 0.75, 0.55, 0.4];

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          button: true,
          label: _isPlaying ? 'Pause audio' : 'Play audio',
          child: InkWell(
            borderRadius: BorderRadius.circular(22),
            onTap: _togglePlay,
            child: Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              child: Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.2),
                  shape: BoxShape.circle,
                ),
                child: _isLoading
                    ? Padding(
                        padding: const EdgeInsets.all(9),
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: widget.textColor,
                        ),
                      )
                    : Icon(
                        _isPlaying
                            ? CupertinoIcons.pause_fill
                            : CupertinoIcons.play_fill,
                        color: widget.textColor,
                        size: 17,
                      ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!isVoice)
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 165),
                child: Text(
                  att?.filename ?? 'Audio',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: widget.textColor,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            SizedBox(
              height: 22,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: List.generate(bars.length.clamp(8, 22), (i) {
                  final frac = (i + 1) / bars.length.clamp(8, 22);
                  final filled = frac <= progress;
                  return Container(
                    width: 3,
                    height: 6 + (bars[i % bars.length] * 14),
                    margin: const EdgeInsets.symmetric(horizontal: 1.5),
                    decoration: BoxDecoration(
                      color: filled
                          ? widget.textColor
                          : widget.subtleColor.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  );
                }),
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _isPlaying ? _fmtDur(_pos) : _fmtDur(_dur),
                  style: TextStyle(
                    color: widget.subtleColor,
                    fontSize: 11.5,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(width: 8),
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: _cycleSpeed,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      _speed == 1.5
                          ? '1.5x'
                          : (_speed == 2.0 ? '2x' : '1x'),
                      style: TextStyle(
                        color: widget.textColor,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}

class _ChatVideoPlayerScreen extends StatefulWidget {
  final File file;
  final String title;

  const _ChatVideoPlayerScreen({required this.file, required this.title});

  @override
  State<_ChatVideoPlayerScreen> createState() => _ChatVideoPlayerScreenState();
}

class _ChatVideoPlayerScreenState extends State<_ChatVideoPlayerScreen> {
  late final VideoPlayerController _ctrl;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _ctrl = VideoPlayerController.file(widget.file)
      ..initialize().then((_) {
        if (mounted) {
          setState(() => _ready = true);
          _ctrl.play();
        }
      });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(widget.title, style: const TextStyle(fontSize: 15)),
      ),
      body: Center(
        child: !_ready
            ? const CupertinoActivityIndicator(color: Colors.white)
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: AspectRatio(
                      aspectRatio: _ctrl.value.aspectRatio,
                      child: VideoPlayer(_ctrl),
                    ),
                  ),
                  VideoProgressIndicator(_ctrl, allowScrubbing: true),
                  IconButton(
                    icon: Icon(
                      _ctrl.value.isPlaying
                          ? CupertinoIcons.pause_fill
                          : CupertinoIcons.play_fill,
                      color: Colors.white,
                      size: 32,
                    ),
                    onPressed: () {
                      setState(() {
                        if (_ctrl.value.isPlaying) {
                          _ctrl.pause();
                        } else {
                          _ctrl.play();
                        }
                      });
                    },
                  ),
                ],
              ),
      ),
    );
  }
}

/// Looping inline Video Sticker bubble with sound toggle (tap to unmute/mute sound).
class _InlineVideoStickerCard extends StatefulWidget {
  final File videoFile;
  final String label;
  final Color textColor;

  const _InlineVideoStickerCard({
    required this.videoFile,
    required this.label,
    required this.textColor,
  });

  @override
  State<_InlineVideoStickerCard> createState() =>
      _InlineVideoStickerCardState();
}

class _InlineVideoStickerCardState extends State<_InlineVideoStickerCard> {
  late final VideoPlayerController _ctrl;
  bool _ready = false;
  bool _soundOn = false;

  @override
  void initState() {
    super.initState();
    _ctrl = VideoPlayerController.file(widget.videoFile)
      ..initialize().then((_) {
        if (!mounted) return;
        _ctrl.setLooping(true);
        _ctrl.setVolume(0.0);
        _ctrl.play();
        setState(() => _ready = true);
      });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _toggleSound() {
    HapticFeedback.selectionClick();
    setState(() => _soundOn = !_soundOn);
    _ctrl.setVolume(_soundOn ? 1.0 : 0.0);
    if (_soundOn) {
      _ctrl.seekTo(Duration.zero);
      _ctrl.play();
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: _toggleSound,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: SizedBox(
              width: 164,
              height: 164,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (_ready)
                    FittedBox(
                      fit: BoxFit.cover,
                      child: SizedBox(
                        width: _ctrl.value.size.width,
                        height: _ctrl.value.size.height,
                        child: VideoPlayer(_ctrl),
                      ),
                    )
                  else
                    Container(
                      color: Colors.black26,
                      alignment: Alignment.center,
                      child: const CupertinoActivityIndicator(color: Colors.white),
                    ),
                  Positioned(
                    right: 8,
                    bottom: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 4),
                      decoration: BoxDecoration(
                        color: _soundOn
                            ? const Color(0xFF16A34A)
                            : Colors.black.withValues(alpha: 0.72),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _soundOn
                                ? CupertinoIcons.speaker_2_fill
                                : CupertinoIcons.speaker_slash_fill,
                            size: 11,
                            color: Colors.white,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            _soundOn ? 'Sound ON' : 'Tap Sound',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (widget.label.isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(
              widget.label,
              style: TextStyle(
                color: widget.textColor,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
