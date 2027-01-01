import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:cloudex_ai_core/cloudex_ai_core.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_video_thumbnail_plus/flutter_video_thumbnail_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_to_text.dart';
import '../services/ai_agent_timer_service.dart';
import '../services/ai_autonomous_agent_service.dart';
import '../services/ai_chat_sessions_service.dart';
import '../services/ai_context_compactor_service.dart';
import '../services/ai_device_control_service.dart';
import '../services/ai_image_gen_service.dart';
import '../services/ai_language_dictionary_service.dart';
import '../services/ai_mcp_client_service.dart';
import '../services/ai_recursive_self_improvement_service.dart';
import '../services/ai_tool_ecosystem_service.dart';
import '../services/ai_voice_transcribe_service.dart';
import '../services/ai_apk_factory_service.dart';
import '../services/ai_web_builder_service.dart';
import '../services/ai_web_search_service.dart';
import '../services/cloud_state.dart';
import '../services/malay_shortform_normalizer.dart';
import 'ai_voice_live_screen.dart';
import '../services/cloudex_ai_app_agent.dart';
import '../services/cloudex_ai_hub.dart';
import '../services/local_document_text_extractor.dart';
import '../services/local_neural_tts_service.dart';
import '../services/messenger_service.dart';
import '../services/system_notice_service.dart';
import '../theme/app_tokens.dart';
import '../widgets/ai_autonomous_hub_sheet.dart';
import '../widgets/ai_canvas_sheet.dart';
import '../widgets/ai_rich_media_strip.dart';
import '../widgets/ai_rich_message_renderer.dart';
import '../widgets/ai_tools_rsi_sheet.dart';
import '../widgets/liquid_glass.dart';
import 'ai_core_settings_screen.dart';

enum _AiChatRouteMode { auto, localOnly, cloudOnly }

class _AiChatMessage {
  final String id;
  final bool isUser;
  final String text;
  final String? attachmentName;
  final String? attachmentType; // image | document | text_file
  final String? modelBadge;
  final int? latencyMs;
  final bool fromCache;
  final int feedback; // 0 = none, 1 = thumbs up, -1 = thumbs down
  final List<AiWebSource> webSources;
  final List<AiRichMediaCard> mediaCards;
  final DateTime createdAt;

  const _AiChatMessage({
    required this.id,
    required this.isUser,
    required this.text,
    this.attachmentName,
    this.attachmentType,
    this.modelBadge,
    this.latencyMs,
    this.fromCache = false,
    this.feedback = 0,
    this.webSources = const [],
    this.mediaCards = const [],
    required this.createdAt,
  });

  _AiChatMessage copyWith({int? feedback}) => _AiChatMessage(
        id: id,
        isUser: isUser,
        text: text,
        attachmentName: attachmentName,
        attachmentType: attachmentType,
        modelBadge: modelBadge,
        latencyMs: latencyMs,
        fromCache: fromCache,
        feedback: feedback ?? this.feedback,
        webSources: webSources,
        mediaCards: mediaCards,
        createdAt: createdAt,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'isUser': isUser,
        'text': text,
        if (attachmentName != null) 'attachmentName': attachmentName,
        if (attachmentType != null) 'attachmentType': attachmentType,
        if (modelBadge != null) 'modelBadge': modelBadge,
        if (latencyMs != null) 'latencyMs': latencyMs,
        'fromCache': fromCache,
        'feedback': feedback,
        if (webSources.isNotEmpty)
          'webSources': webSources.map((s) => s.toJson()).toList(),
        if (mediaCards.isNotEmpty)
          'mediaCards': mediaCards.map((c) => c.toJson()).toList(),
        'createdAt': createdAt.toIso8601String(),
      };

  factory _AiChatMessage.fromJson(Map<String, dynamic> j) => _AiChatMessage(
        id: (j['id'] ?? '').toString(),
        isUser: j['isUser'] == true,
        text: (j['text'] ?? '').toString(),
        attachmentName: j['attachmentName']?.toString(),
        attachmentType: j['attachmentType']?.toString(),
        modelBadge: j['modelBadge']?.toString(),
        latencyMs: (j['latencyMs'] as num?)?.toInt(),
        fromCache: j['fromCache'] == true,
        feedback: (j['feedback'] as num?)?.toInt() ?? 0,
        webSources: (j['webSources'] is List)
            ? (j['webSources'] as List)
                .whereType<Map>()
                .map((m) => AiWebSource.fromJson(Map<String, dynamic>.from(m)))
                .toList(growable: false)
            : const [],
        mediaCards: (j['mediaCards'] is List)
            ? (j['mediaCards'] as List)
                .whereType<Map>()
                .map((m) =>
                    AiRichMediaCard.fromJson(Map<String, dynamic>.from(m)))
                .toList(growable: false)
            : const [],
        createdAt: DateTime.tryParse((j['createdAt'] ?? '').toString()) ??
            DateTime.now(),
      );
}

class _PendingAttachment {
  final String name;
  final String path;
  final String mimeType;
  final String kind; // image | video | document | text_file
  final String? textContent;
  final String? base64Data;
  final List<String> extraBase64Frames;

  const _PendingAttachment({
    required this.name,
    required this.path,
    required this.mimeType,
    required this.kind,
    this.textContent,
    this.base64Data,
    this.extraBase64Frames = const [],
  });
}

/// Dedicated CloudeX AI Chat screen integrated directly inside CloudeX Chat.
/// Supports Auto (Smart Specialty), 100% Offline Local AI, and Cloud AI,
/// with Shared AI Brain memory, token-saving cache, and file/image attachments.
class CloudexAiChatScreen extends StatefulWidget {
  const CloudexAiChatScreen({super.key});

  @override
  State<CloudexAiChatScreen> createState() => _CloudexAiChatScreenState();
}

class _CloudexAiChatScreenState extends State<CloudexAiChatScreen> {

  final CloudexAiHub _hub = CloudexAiHub.instance;
  final TextEditingController _inputCtrl = TextEditingController();
  final FocusNode _inputFocusNode = FocusNode();
  final ScrollController _scrollCtrl = ScrollController();
  final SpeechToText _stt = SpeechToText();
  final LocalNeuralTtsService _neuralTts = LocalNeuralTtsService.instance;

  static const MethodChannel _urlLauncherChannel =
      MethodChannel('com.bytex.cloudex/audio_player');

  final List<_AiChatMessage> _messages = [];
  _AiChatRouteMode _routeMode = _AiChatRouteMode.auto;
  AiWebSearchMode _webMode = AiWebSearchMode.auto;
  _PendingAttachment? _pendingAttachment;
  String? _activeDocName;
  String? _activeDocText;
  String? _activeGeneratedFileName;
  String? _activeGeneratedFileContent;
  String? _activeGeneratedHtmlTitle;
  String? _activeGeneratedHtmlCode;
  bool _sending = false;
  bool _listening = false;
  bool _voiceLiveMode = false;
  bool _hasInputText = false;
  int _conversationGen = 0;
  String? _speakingMsgId;
  String? _webSearchStatus;
  String _streamingReplyText = '';
  StreamSubscription<Map<String, dynamic>>? _localStreamSub;

  static const _quickTools = <({String label, IconData icon, String prefix})>[
    (
      label: 'Cari Web',
      icon: CupertinoIcons.globe,
      prefix: 'Cari di internet tentang: ',
    ),
    (
      label: 'Ringkas',
      icon: CupertinoIcons.doc_plaintext,
      prefix: 'Ringkaskan teks atau fail ini: ',
    ),
    (
      label: 'Terjemah BM',
      icon: CupertinoIcons.textformat,
      prefix: 'Terjemahkan ke Bahasa Melayu Malaysia: ',
    ),
    (
      label: 'Jadi Task',
      icon: CupertinoIcons.checkmark_circle,
      prefix: 'Buat task daripada ini: ',
    ),
    (
      label: 'Buat Kuiz',
      icon: CupertinoIcons.book,
      prefix: 'Cipta 3 soalan kuiz ringkas beserta jawapan tentang: ',
    ),
    (
      label: 'Semak Kod',
      icon: CupertinoIcons.chevron_left_slash_chevron_right,
      prefix: 'Semak dan baiki kod ini: ',
    ),
  ];

  void _cycleWebMode() {
    setState(() {
      switch (_webMode) {
        case AiWebSearchMode.auto:
          _webMode = AiWebSearchMode.deepResearch;
          break;
        case AiWebSearchMode.deepResearch:
          _webMode = AiWebSearchMode.offline;
          break;
        case AiWebSearchMode.offline:
          _webMode = AiWebSearchMode.auto;
          break;
      }
    });
    final msg = switch (_webMode) {
      AiWebSearchMode.auto => 'Carian Web: Auto',
      AiWebSearchMode.deepResearch => 'Deep Research aktif',
      AiWebSearchMode.offline => 'Mod 100% Offline',
    };
    SystemNoticeService.instance.show(msg, type: SystemNoticeType.info);
  }

  Future<void> _openExternalUrl(String url) async {
    try {
      await _urlLauncherChannel.invokeMethod('openExternalUrl', {'url': url});
    } catch (_) {}
  }

  static const _starterPrompts = [
    'Berita teknologi terkini hari ini',
    'Susun jadual produktif untuk hari ini secara ringkas',
    'Terangkan perbezaan antara REST API dan WebSocket',
  ];

  @override
  void initState() {
    super.initState();
    _hub.ensureInitialized();
    _neuralTts.refreshInstalledVoices();
    AiRecursiveSelfImprovementService.instance.ensureLoaded().then((_) {
      if (mounted) setState(() {});
    });
    AiToolEcosystemService.instance.ensureLoaded().then((_) {
      if (mounted) {
        setState(() {});
        try {
          final cs = context.read<CloudState>();
          if (cs.repoId.trim().isNotEmpty && cs.hfToken.trim().isNotEmpty) {
            unawaited(
              AiToolEcosystemService.instance.restoreCustomSkillsFromUserHf(
                repoId: cs.repoId,
                token: cs.hfToken,
              ),
            );
          }
        } catch (_) {}
      }
    });
    _loadHistory();
    _inputCtrl.addListener(_onInputChanged);
    _localStreamSub = _hub.localLlmTokenStream.listen((event) {
      if (!mounted || !_sending) return;
      final type = (event['type'] ?? '').toString();
      if (type == 'reset') {
        setState(() => _streamingReplyText = '');
      } else if (type == 'chunk') {
        final chunk = (event['text'] ?? '').toString();
        if (chunk.isNotEmpty) {
          setState(() => _streamingReplyText += chunk);
          _scrollToBottom();
        }
      }
    });
  }

  void _onInputChanged() {
    final has = _inputCtrl.text.trim().isNotEmpty;
    if (has != _hasInputText && mounted) {
      setState(() => _hasInputText = has);
    }
  }

  @override
  void dispose() {
    _localStreamSub?.cancel();
    _inputCtrl.removeListener(_onInputChanged);
    _stt.stop();
    _neuralTts.stop();
    _inputCtrl.dispose();
    _inputFocusNode.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _toggleVoiceLiveMode() async {
    await _stt.stop();
    await _neuralTts.stop();
    if (mounted) {
      setState(() {
        _listening = false;
        _speakingMsgId = null;
        _voiceLiveMode = true;
      });
    }
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => AiVoiceLiveScreen(
          activeModelLabel: '$_engineShortLabel · $_webShortLabel',
          onSendVoiceTurn: (spokenText) => _sendMessage(spokenText),
        ),
      ),
    );
    if (mounted) {
      setState(() {
        _voiceLiveMode = false;
        _listening = false;
      });
    }
  }

  Future<void> _toggleVoiceInput() async {
    // On Android, use native MediaRecorder + Cloudflare Whisper 7-language STT
    // so voice typing works reliably on Xiaomi/HyperOS and all Android ROMs.
    if (Platform.isAndroid) {
      if (_listening) {
        if (mounted) setState(() => _listening = false);
        SystemNoticeService.instance.show(
          'Menyalin suara (Whisper 7 Bahasa)...',
          type: SystemNoticeType.info,
        );
        final rec = await MessengerService.instance.stopVoiceRecording();
        final path = (rec?['path'] ?? '').toString().trim();
        if (path.isEmpty) {
          SystemNoticeService.instance.show(
            'Rakaman suara terlalu pendek',
            type: SystemNoticeType.warning,
          );
          return;
        }
        final res = await AiVoiceTranscribeService.instance
            .transcribeAudioFile(path, language: 'auto');
        try {
          final f = File(path);
          if (await f.exists()) await f.delete();
        } catch (_) {}
        if (!mounted) return;
        if (res == null || res.text.trim().isEmpty) {
          SystemNoticeService.instance.show(
            'Tiada suara jelas dikesan — cuba rakam semula',
            type: SystemNoticeType.warning,
          );
          return;
        }
        final existing = _inputCtrl.text.trim();
        final combined =
            existing.isEmpty ? res.text.trim() : '$existing ${res.text.trim()}';
        _inputCtrl.value = TextEditingValue(
          text: combined,
          selection: TextSelection.collapsed(offset: combined.length),
        );
        return;
      }

      await _neuralTts.stop();
      if (mounted && _speakingMsgId != null) {
        setState(() => _speakingMsgId = null);
      }
      final started = await MessengerService.instance.startVoiceRecording();
      if (!started) {
        SystemNoticeService.instance.show(
          'Benarkan akses mikrofon dalam Tetapan telefon',
          type: SystemNoticeType.warning,
        );
        return;
      }
      if (mounted) setState(() => _listening = true);
      SystemNoticeService.instance.show(
        'Merakam suara... Tekan mikrofon semula untuk tamat',
        type: SystemNoticeType.info,
      );
      return;
    }

    // Non-Android fallback
    if (_listening) {
      await _stt.stop();
      if (mounted) setState(() => _listening = false);
      return;
    }
    try {
      await _neuralTts.stop();
      if (mounted && _speakingMsgId != null) {
        setState(() => _speakingMsgId = null);
      }
      final ok = await _stt.initialize(
        onStatus: (s) {
          if ((s == 'done' || s == 'notListening') && mounted) {
            setState(() => _listening = false);
          }
        },
        onError: (_) {
          if (mounted) setState(() => _listening = false);
        },
      );
      if (!ok) {
        SystemNoticeService.instance.show(
          'Mikrofon tidak tersedia',
          type: SystemNoticeType.warning,
        );
        return;
      }
      if (mounted) setState(() => _listening = true);
      await _stt.listen(
        listenOptions: SpeechListenOptions(
          listenMode: ListenMode.confirmation,
          partialResults: true,
          cancelOnError: false,
        ),
        onResult: (res) {
          if (!mounted) return;
          _inputCtrl.value = TextEditingValue(
            text: res.recognizedWords,
            selection: TextSelection.collapsed(
              offset: res.recognizedWords.length,
            ),
          );
        },
      );
    } catch (_) {
      if (mounted) setState(() => _listening = false);
    }
  }

  Future<void> _toggleSpeakMessage(_AiChatMessage msg) async {
    if (_speakingMsgId == msg.id) {
      await _neuralTts.stop();
      if (mounted) setState(() => _speakingMsgId = null);
      return;
    }
    try {
      if (mounted) setState(() => _speakingMsgId = msg.id);
      await _neuralTts.speak(
        msg.text,
        onComplete: () {
          if (!mounted) return;
          setState(() => _speakingMsgId = null);
          if (_voiceLiveMode && !_sending && !_listening) {
            Future.delayed(const Duration(milliseconds: 350), () {
              if (mounted && _voiceLiveMode && !_sending && !_listening) {
                _toggleVoiceInput();
              }
            });
          }
        },
      );
    } catch (_) {
      if (mounted) setState(() => _speakingMsgId = null);
    }
  }

  Future<void> _loadHistory() async {
    try {
      final sessions = AiChatSessionsService.instance;
      await sessions.ensureLoaded();
      final prefs = await SharedPreferences.getInstance();
      final key = sessions.storageKeyForSession(sessions.activeSessionId);
      final raw = prefs.getString(key);
      if (mounted) {
        setState(() {
          _messages.clear();
          if (raw != null && raw.isNotEmpty) {
            final decoded = jsonDecode(raw);
            if (decoded is List) {
              _messages.addAll(decoded
                  .whereType<Map>()
                  .map((m) =>
                      _AiChatMessage.fromJson(Map<String, dynamic>.from(m))));
            }
          }
        });
      }
    } catch (_) {}
  }

  Future<void> _saveHistory() async {
    try {
      final sessions = AiChatSessionsService.instance;
      await sessions.ensureLoaded();
      final prefs = await SharedPreferences.getInstance();
      final trimmed = _messages.length > 60
          ? _messages.sublist(_messages.length - 60)
          : _messages;
      final key = sessions.storageKeyForSession(sessions.activeSessionId);
      await prefs.setString(
        key,
        jsonEncode(trimmed.map((m) => m.toJson()).toList()),
      );
      final firstUser = _messages
          .where((m) => m.isUser && m.text.trim().isNotEmpty)
          .firstOrNull;
      await sessions.updateActiveSessionMeta(
        firstUserPrompt: firstUser?.text ?? '',
        messageCount: trimmed.length,
      );
    } catch (_) {}
  }

  Future<void> _switchSession(String sessionId) async {
    _conversationGen++;
    await AiChatSessionsService.instance.selectSession(sessionId);
    setState(() {
      _sending = false;
      _webSearchStatus = null;
      _streamingReplyText = '';
      _activeDocName = null;
      _activeDocText = null;
      _activeGeneratedFileName = null;
      _activeGeneratedFileContent = null;
      _activeGeneratedHtmlTitle = null;
      _activeGeneratedHtmlCode = null;
    });
    await _loadHistory();
  }

  Future<void> _startNewSession() async {
    _conversationGen++;
    await AiChatSessionsService.instance.createNewSession();
    setState(() {
      _messages.clear();
      _sending = false;
      _webSearchStatus = null;
      _streamingReplyText = '';
      _activeDocName = null;
      _activeDocText = null;
      _activeGeneratedFileName = null;
      _activeGeneratedFileContent = null;
      _activeGeneratedHtmlTitle = null;
      _activeGeneratedHtmlCode = null;
    });
    await _saveHistory();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent + 120,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _pickAttachment() async {
    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.any,
        allowMultiple: false,
      );
      final file = picked?.files.firstOrNull;
      final path = file?.path?.trim() ?? '';
      if (path.isEmpty) return;

      final name = file?.name ?? path.split('/').last;
      final lower = name.toLowerCase();
      final ioFile = File(path);
      final fileLen = await ioFile.length();

      // Video understanding for BOTH Local AI & Cloud AI:
      // Extract multi-timestamp keyframes + run offline OCR on frames + pass keyframe JPEG to Vision AI.
      final isVideo = lower.endsWith('.mp4') ||
          lower.endsWith('.mov') ||
          lower.endsWith('.mkv') ||
          lower.endsWith('.webm') ||
          lower.endsWith('.avi') ||
          lower.endsWith('.3gp');
      if (isVideo) {
        if (fileLen > 50 * 1024 * 1024) {
          SystemNoticeService.instance.show(
            'Video melebihi had 50 MB',
            type: SystemNoticeType.warning,
          );
          return;
        }
        SystemNoticeService.instance.show(
          'Menganalisis bingkai video...',
          type: SystemNoticeType.info,
        );
        final tmpDir = await getTemporaryDirectory();
        String? primaryFramePath;
        Uint8List? primaryFrameBytes;
        final extraFrames = <String>[];
        final ocrSnippets = <String>[];
        for (final tsMs in const [800, 3000, 6500]) {
          try {
            final framePath = await FlutterVideoThumbnailPlus.thumbnailFile(
              video: path,
              thumbnailPath: tmpDir.path,
              imageFormat: ImageFormat.jpeg,
              maxHeight: 512,
              maxWidth: 512,
              quality: 85,
              timeMs: tsMs,
            );
            if (framePath == null) continue;
            final frameFile = File(framePath);
            if (!await frameFile.exists()) continue;
            final fBytes = await frameFile.readAsBytes();
            if (primaryFramePath == null) {
              primaryFramePath = framePath;
              primaryFrameBytes = fBytes;
            } else {
              extraFrames.add(base64Encode(fBytes));
            }
            final frameOcr = (await _hub.ocrImageOffline(framePath)).trim();
            if (frameOcr.isNotEmpty && !ocrSnippets.contains(frameOcr)) {
              ocrSnippets.add('[Saat ${(tsMs / 1000).toStringAsFixed(1)}s] $frameOcr');
            }
          } catch (_) {}
        }
        if (!mounted) return;
        if (primaryFramePath == null || primaryFrameBytes == null) {
          SystemNoticeService.instance.show(
            'Gagal mengekstrak bingkai video',
            type: SystemNoticeType.warning,
          );
          return;
        }
        final sizeMb = (fileLen / (1024 * 1024)).toStringAsFixed(1);
        final videoCtx = [
          'Maklumat video: "$name" ($sizeMb MB). ${1 + extraFrames.length} bingkai visual video (awal/tengah/akhir) telah diekstrak untuk analisis keseluruhan.',
          if (ocrSnippets.isNotEmpty)
            'Teks/sarikata yang dikesan dalam video:\n${ocrSnippets.join('\n')}',
        ].join('\n\n');
        setState(() {
          _pendingAttachment = _PendingAttachment(
            name: name,
            path: primaryFramePath!,
            mimeType: 'image/jpeg',
            kind: 'video',
            base64Data: base64Encode(primaryFrameBytes!),
            extraBase64Frames: extraFrames,
            textContent: videoCtx,
          );
        });
        SystemNoticeService.instance.show(
          ocrSnippets.isNotEmpty
              ? 'Bingkai & teks video sedia dibaca AI'
              : 'Bingkai video sedia dianalisis AI',
          type: SystemNoticeType.success,
        );
        return;
      }

      // Limit non-video attachment size to 8MB before reading into RAM
      if (fileLen > 8 * 1024 * 1024) {
        SystemNoticeService.instance.show(
          'Fail melebihi had 8 MB',
          type: SystemNoticeType.warning,
        );
        return;
      }
      final bytes = await ioFile.readAsBytes();
      if (!mounted) return;

      if (lower.endsWith('.jpg') ||
          lower.endsWith('.jpeg') ||
          lower.endsWith('.png') ||
          lower.endsWith('.webp')) {
        final mime = lower.endsWith('.png')
            ? 'image/png'
            : (lower.endsWith('.webp') ? 'image/webp' : 'image/jpeg');
        final ocrText = await _hub.ocrImageOffline(path);
        setState(() {
          _pendingAttachment = _PendingAttachment(
            name: name,
            path: path,
            mimeType: mime,
            kind: 'image',
            base64Data: base64Encode(bytes),
            textContent: ocrText.isNotEmpty ? ocrText : null,
          );
        });
        if (ocrText.isNotEmpty) {
          SystemNoticeService.instance.show(
            'Teks gambar diekstrak (OCR)',
            type: SystemNoticeType.success,
          );
        }
        return;
      }

      if (lower.endsWith('.pdf') ||
          LocalDocumentTextExtractor.isSupportedDocument(name)) {
        var extracted = LocalDocumentTextExtractor.extractText(bytes, name);
        final isPdf = lower.endsWith('.pdf');
        // If PDF is scanned OR uses CID/Type0 subsetted fonts yielding unreadable gibberish,
        // automatically run 100% offline Android PdfRenderer + ML Kit OCR!
        if (isPdf &&
            (extracted.isEmpty ||
                !LocalDocumentTextExtractor.looksLikeReadableText(extracted))) {
          SystemNoticeService.instance.show(
            'Imbas teks PDF (OCR)...',
            type: SystemNoticeType.info,
          );
          final ocrText = await _hub.ocrPdfOffline(path, maxPages: 6);
          if (ocrText.trim().isNotEmpty) {
            extracted = ocrText.trim();
          }
        }
        if (!isPdf && extracted.isEmpty) {
          SystemNoticeService.instance.show(
            'Teks dokumen tidak dapat dibaca',
            type: SystemNoticeType.warning,
          );
          return;
        }
        setState(() {
          _pendingAttachment = _PendingAttachment(
            name: name,
            path: path,
            mimeType: isPdf ? 'application/pdf' : 'text/plain',
            kind: isPdf ? 'document' : 'text_file',
            base64Data: isPdf ? base64Encode(bytes) : null,
            textContent: extracted.isNotEmpty ? extracted : null,
          );
        });
        return;
      }

      // Text / code / markdown / JSON / CSV files — readable by BOTH Cloud & Local AI!
      final text = utf8.decode(bytes, allowMalformed: true);
      if (text.trim().isEmpty) {
        SystemNoticeService.instance.show(
          'Fail kosong atau tak disokong',
          type: SystemNoticeType.warning,
        );
        return;
      }
      setState(() {
        _pendingAttachment = _PendingAttachment(
          name: name,
          path: path,
          mimeType: 'text/plain',
          kind: 'text_file',
          textContent: text,
        );
      });
    } catch (e) {
      SystemNoticeService.instance.show(
        'Gagal lampirkan fail',
        type: SystemNoticeType.error,
      );
    }
  }

  /// Handles images/screenshots pasted directly from the Android keyboard
  /// clipboard (Gboard, Xiaomi/HyperOS Keyboard, Samsung Keyboard) into the
  /// chat typing box, attaching them immediately with automatic offline OCR.
  Future<void> _handleKeyboardImageInserted(
    KeyboardInsertedContent content,
  ) async {
    try {
      final bytes = content.data;
      if (bytes == null || bytes.isEmpty) return;
      if (bytes.length > 8 * 1024 * 1024) {
        SystemNoticeService.instance.show(
          'Gambar melebihi had 8 MB',
          type: SystemNoticeType.warning,
        );
        return;
      }
      final mime = content.mimeType.toLowerCase();
      final ext = mime.contains('png')
          ? 'png'
          : (mime.contains('webp')
              ? 'webp'
              : (mime.contains('gif') ? 'gif' : 'jpg'));
      final normalizedMime = ext == 'png'
          ? 'image/png'
          : (ext == 'webp'
              ? 'image/webp'
              : (ext == 'gif' ? 'image/gif' : 'image/jpeg'));
      final tmpDir = await getTemporaryDirectory();
      final name = 'Tampal_${DateTime.now().millisecondsSinceEpoch}.$ext';
      final outPath = '${tmpDir.path}/$name';
      await File(outPath).writeAsBytes(bytes, flush: true);
      final ocrText = await _hub.ocrImageOffline(outPath);
      if (!mounted) return;
      setState(() {
        _pendingAttachment = _PendingAttachment(
          name: name,
          path: outPath,
          mimeType: normalizedMime,
          kind: 'image',
          base64Data: base64Encode(bytes),
          textContent: ocrText.isNotEmpty ? ocrText : null,
        );
      });
      SystemNoticeService.instance.show(
        ocrText.isNotEmpty
            ? 'Gambar ditampal & teks diekstrak (OCR)'
            : 'Gambar ditampal dari papan kekunci',
        type: SystemNoticeType.success,
      );
    } catch (_) {
      SystemNoticeService.instance.show(
        'Gagal tampal gambar dari papan kekunci',
        type: SystemNoticeType.error,
      );
    }
  }

  Future<String?> _sendMessage([String? presetText]) async {
    if (_sending) return null;
    final rawText = (presetText ?? _inputCtrl.text).trim();
    final att = _pendingAttachment;
    if (rawText.isEmpty && att == null) return null;

    // Guard against accidentally sending an unfinished tool prefix like "Cari di internet tentang:"
    if (att == null &&
        rawText.endsWith(':') &&
        _quickTools.any((t) => rawText == t.prefix.trim())) {
      SystemNoticeService.instance.show(
        'Taip topik dulu',
        type: SystemNoticeType.warning,
      );
      _inputFocusNode.requestFocus();
      return null;
    }

    // In Local-Only Offline mode:
    // - Multimodal `.litertlm` vision models (LFM3-VL, Gemma 3/4) can see ANY photo directly!
    // - Text-only local models use offline OCR for images & scanned PDFs, plus native parser for DOCX/DOC/PPTX/XLSX/PDF/TXT.
    final canUseLocalVision = att != null &&
        (att.kind == 'image' || att.kind == 'video') &&
        _hub.activeLocalModelSupportsVision;
    if (_routeMode == _AiChatRouteMode.localOnly &&
        att != null &&
        !canUseLocalVision &&
        (att.textContent ?? '').trim().isEmpty) {
      SystemNoticeService.instance.show(
        (att.kind == 'image' || att.kind == 'video')
            ? 'Guna model Vision/Cloud'
            : 'PDF tiada teks. Guna Cloud AI',
        type: SystemNoticeType.warning,
      );
      return null;
    }

    _inputCtrl.clear();
    final userMsg = _AiChatMessage(
      id: 'u_${DateTime.now().microsecondsSinceEpoch}',
      isUser: true,
      text: rawText.isEmpty ? 'Analisis lampiran ini.' : rawText,
      attachmentName: att?.name,
      attachmentType: att?.kind,
      createdAt: DateTime.now(),
    );

    CloudState? cloudState;
    try {
      cloudState = context.read<CloudState>();
    } catch (_) {}

    final reqGen = _conversationGen;
    setState(() {
      _messages.add(userMsg);
      _pendingAttachment = null;
      _sending = true;
      _streamingReplyText = '';
    });
    _scrollToBottom();
    await _saveHistory();

    try {
      await _hub.ensureInitialized();

      // 1-Paste Custom Skill Installer: supports `npx skills add owner/repo`,
      // GitHub/Hugging Face URLs, or attached `SKILL.md` files directly in chat.
      final installedSkill =
          await AiToolEcosystemService.instance.tryInstallSkillFromChat(
        prompt: userMsg.text,
        attachedFileName: att?.name,
        attachedFileText: att?.textContent,
        onStatus: (status) {
          if (mounted && _conversationGen == reqGen) {
            setState(() => _streamingReplyText = status);
          }
        },
      );
      if (installedSkill != null) {
        if (!mounted || _conversationGen != reqGen) return null;
        bool hfBackedUp = false;
        if (cloudState != null &&
            cloudState.repoId.trim().isNotEmpty &&
            cloudState.hfToken.trim().isNotEmpty) {
          hfBackedUp = await AiToolEcosystemService.instance
              .syncCustomSkillsToUserHf(
            repoId: cloudState.repoId,
            token: cloudState.hfToken,
          );
        }
        if (!mounted || _conversationGen != reqGen) return null;
        final confirmMsg = _AiChatMessage(
          id: 'ai_skill_${DateTime.now().microsecondsSinceEpoch}',
          isUser: false,
          text:
              'Skill baharu **${installedSkill.name}** berjaya dipasang dan diaktifkan untuk semua AI (Cloud & Local)!\n\n'
              '- **Kategori:** ${installedSkill.category}\n'
              '- **Sumber:** `${installedSkill.source}`\n'
              '- **Penerangan:** ${installedSkill.description}\n'
              '- **Kata kunci auto-aktif:** `${installedSkill.keywords.take(5).join('`, `')}`\n'
              '- **Storan:** Disimpan pada peranti${hfBackedUp ? ' & disandarkan ke Hugging Face anda (`CloudeX_AI/custom_skills.json`)' : ''}.\n\n'
              'Terus taip arahan berkaitan untuk menggunakannya sekarang.',
          modelBadge: 'Skill Installer',
          createdAt: DateTime.now(),
        );
        setState(() {
          _messages.add(confirmMsg);
          _sending = false;
          _streamingReplyText = '';
        });
        await _saveHistory();
        _scrollToBottom();
        return confirmMsg.text;
      }

      // Autonomous AI Agent Background Timer & Check-Back (works for ALL AI modes)
      final timerReq = AiAgentTimerService.parseTimerRequest(userMsg.text);
      if (timerReq != null) {
        final job = AiAgentTimerService.instance.scheduleTimer(
          duration: timerReq.duration,
          taskDescription: timerReq.task,
          checkUrl: timerReq.url,
          onCompleted: (doneJob, report) async {
            if (!mounted) return;
            final checkMsg = _AiChatMessage(
              id: 'ai_timer_done_${DateTime.now().microsecondsSinceEpoch}',
              isUser: false,
              text: '**Semakan Autonomi Selesai** (${AiAgentTimerService.formatDuration(doneJob.duration)})\n\n$report',
              modelBadge: 'Agent Timer',
              createdAt: DateTime.now(),
            );
            setState(() => _messages.add(checkMsg));
            await _saveHistory();
            _scrollToBottom();
            SystemNoticeService.instance.show(
              'Timer AI Agent tamat — semakan siap',
              type: SystemNoticeType.success,
            );
          },
        );
        final ackMsg = _AiChatMessage(
          id: 'ai_timer_start_${DateTime.now().microsecondsSinceEpoch}',
          isUser: false,
          text:
              'Baik, **AI Agent Timer** telah ditetapkan selama **${AiAgentTimerService.formatDuration(job.duration)}** di belakang tadbir.\n\n'
              '- **Tugasan:** ${job.taskDescription}\n'
              '${job.checkUrl != null ? '- **Sasaran Semakan:** `${job.checkUrl}`\n' : ''}'
              'Awak boleh teruskan kerja atau sembang seperti biasa — sebaik sahaja timer tamat, saya akan semak balik dan balas terus di sini.',
          modelBadge: 'Agent Timer',
          createdAt: DateTime.now(),
        );
        if (!mounted || _conversationGen != reqGen) return null;
        setState(() {
          _messages.add(ackMsg);
          _sending = false;
          _streamingReplyText = '';
        });
        await _saveHistory();
        _scrollToBottom();
        return ackMsg.text;
      }

      final isLocalMode = _routeMode == _AiChatRouteMode.localOnly;
      final hasCloudBackend =
          _hub.core.vault.budgetConfig.connectionMode !=
                  AiConnectionMode.clientSideByok ||
              _hub.core.vault.allCredentials
                  .any((c) => c.isUsable && c.providerId != 'local_on_device');
      // True when Auto mode will actually execute on Local AI (no Cloud API key configured)
      final isLocalTarget =
          isLocalMode || (_routeMode == _AiChatRouteMode.auto && !hasCloudBackend);

      final expandedUserText = isLocalTarget
          ? MalayShortformNormalizer.expandForLocalAi(userMsg.text)
          : userMsg.text;
      String promptBody = expandedUserText;

      final newlyExtracted =
          att != null && (att.textContent ?? '').trim().isNotEmpty;
      if (newlyExtracted) {
        _activeDocName = att.name;
        _activeDocText = att.textContent!.trim();
      }
      final refersToActiveDoc = !newlyExtracted &&
          _activeDocText != null &&
          _activeDocText!.isNotEmpty &&
          RegExp(
            r'\b(pdf|fail|dokumen|ringkas|ringkasan|rumus|baca|isi|kandungan|bahagian|soalan|tajuk|maksud|terang|jelas|tadi|file|summary|summarize|document)\b',
            caseSensitive: false,
          ).hasMatch(expandedUserText);

      final hasExtractedText = newlyExtracted || refersToActiveDoc;
      final isRepairingActiveWebApp = _activeGeneratedHtmlCode != null &&
          RegExp(
            r'\b(xboleh|x\s+boleh|tak\s+boleh|tidak\s+boleh|tak\s+jalan|x\s+jalan|rosak|error|ralat|repair|betul|betulkan|baiki|perbaiki|fix|ubah|tukar|tambah|buang|blank|putih|crash|gagal|game\s+tu|web\s+tu|app\s+tu|3d\s+tu|design\s+tu|buatkan|buat\s+semula|cuba\s+lagi|tadi)\b',
            caseSensitive: false,
          ).hasMatch(expandedUserText);
      if (hasExtractedText) {
        final maxChars = isLocalTarget ? 2400 : 14000;
        final docName = newlyExtracted ? att.name : (_activeDocName ?? 'Dokumen');
        final rawDoc = newlyExtracted ? att.textContent!.trim() : _activeDocText!;
        final snippet = MalayShortformNormalizer.extractRelevantSnippet(
          rawDoc,
          expandedUserText,
          maxChars: maxChars,
        );
        // Put extracted text FIRST so small local models read the actual file content
        promptBody = isRepairingActiveWebApp
            ? '[APLIKASI/GAME TERKINI YANG KAU BINA: "${_activeGeneratedHtmlTitle ?? 'Web App'}"]\n'
                '${_activeGeneratedHtmlCode!.length > (isLocalTarget ? 1600 : 8000) ? '${_activeGeneratedHtmlCode!.substring(0, isLocalTarget ? 1600 : 8000)}\n...[dipendekkan]' : _activeGeneratedHtmlCode!}\n'
                '[TAMAT KOD TERKINI]\n\n'
                '[TEKS/RALAT DARI GAMBAR/FAIL LAMPIRAN "$docName"]\n$snippet\n[TAMAT LAMPIRAN]\n\n'
                'ARAHAN WAJIB: Pengguna laporkan hasil di atas rosak/ralat atau minta diperbaiki. JANGAN tanya soalan balik dan JANGAN beri 1 baris cadangan sahaja — TERUS betulkan punca ralat dan hasilkan SEMULA satu fail HTML penuh yang boleh terus dijalankan dalam blok ```html ... ``` (jika Three.js 3D, guna import dari "https://esm.sh/three@0.170.0").\n'
                'Mesej pengguna: $expandedUserText'
            : '[ISI FAIL "$docName" YANG DILAMPIRKAN PENGGUNA]\n$snippet\n[TAMAT ISI FAIL]\n\nSoalan pengguna (jawab terus dan ringkas berdasarkan isi fail di atas sahaja; JANGAN kata tak boleh baca PDF): $expandedUserText';
      } else if (isRepairingActiveWebApp) {
        final maxHtmlChars = isLocalTarget ? 1800 : 10000;
        final htmlBody = _activeGeneratedHtmlCode!.length > maxHtmlChars
            ? '${_activeGeneratedHtmlCode!.substring(0, maxHtmlChars)}\n...[dipendekkan]'
            : _activeGeneratedHtmlCode!;
        promptBody =
            '[APLIKASI/GAME TERKINI YANG KAU BINA: "${_activeGeneratedHtmlTitle ?? 'Web App'}"]\n$htmlBody\n[TAMAT KOD TERKINI]\n\n'
            'ARAHAN WAJIB: Pengguna laporkan hasil web/game/design di atas tidak boleh digunakan atau minta diubah/dibaiki. JANGAN tanya soalan balik seperti "macam mana nak test?" — TERUS betulkan punca masalah dan hasilkan SEMULA satu fail HTML lengkap yang terus boleh dimain/diguna dalam blok ```html ... ``` (jika Three.js 3D, guna import dari "https://esm.sh/three@0.170.0").\n'
            'Mesej pengguna: $expandedUserText';
      } else if (_activeGeneratedFileName != null &&
          _activeGeneratedFileContent != null &&
          RegExp(
            r'\b(betul|betulkan|ubah|tukar|tambah|buang|edit|baikit|baiki|perbaiki|fix|update|revise|salah|fail|pdf|word|docx|json|csv|tadi)\b',
            caseSensitive: false,
          ).hasMatch(expandedUserText)) {
        final maxGenChars = isLocalTarget ? 2200 : 12000;
        final genBody = _activeGeneratedFileContent!.length > maxGenChars
            ? '${_activeGeneratedFileContent!.substring(0, maxGenChars)}\n...[dipendekkan]'
            : _activeGeneratedFileContent!;
        promptBody =
            '[FAIL TERKINI YANG KAU JANA: "$_activeGeneratedFileName"]\n$genBody\n[TAMAT FAIL TERKINI]\n\nPermintaan pembetulan pengguna (kemas kini dan hasilkan semula fail lengkap dalam blok ```file:$_activeGeneratedFileName): $expandedUserText';
      }

      // Build clean structured multi-turn history + automatic rolling context
      // compaction so BOTH Cloud AI and Local AI remember long conversations.
      final isShortGreeting = RegExp(
        r'^(yo|hai|hi|hello|helo|salam|assalamualaikum|bro|wey|oi|test|testing)[!?. ]*$',
        caseSensitive: false,
      ).hasMatch(userMsg.text.trim());
      final isShortConfirmation = RegExp(
        r'^(ya|ye|yes|ok|oke|boleh|ya\s+boleh|ya\s+buat|buat\s+je|buat\s+sahaja|teruskan|proceed|go)[!?. ]*$',
        caseSensitive: false,
      ).hasMatch(userMsg.text.trim());
      final maxTurns = isLocalTarget ? 6 : 8;
      final maxTurnChars = isLocalTarget ? 360 : 600;
      final historyTurns = <Map<String, String>>[];
      String compactedMemoryBlock = '';
      String recalledOlderBlock = '';
      // Isolate fresh file attachments on Local AI so old turns never confuse PDF reading
      final isolateFreshLocalFile =
          isLocalTarget && newlyExtracted && !isRepairingActiveWebApp;
      if (_messages.length > 1 && !isShortGreeting && !isolateFreshLocalFile) {
        final windowStart =
            (_messages.length - 1 - maxTurns).clamp(0, _messages.length - 1);
        if (windowStart > 0) {
          final olderTurns = _messages
              .sublist(0, windowStart)
              .where((m) =>
                  m.modelBadge != 'Error' && m.text.trim().isNotEmpty)
              .map((m) => {
                    'role': m.isUser ? 'user' : 'assistant',
                    'text': m.text.trim(),
                  })
              .toList(growable: false);
          // Layer 2: Episodic Recall — if user refers back to an OLD topic way up in chat
          recalledOlderBlock = AiContextCompactorService.recallRelevantOlderTurns(
            olderTurns: olderTurns,
            currentQuery: expandedUserText,
            isLocal: isLocalTarget,
          );
          final prevSummary =
              AiChatSessionsService.instance.getActiveCompactedSummary();
          final compacted = AiContextCompactorService.compactOlderTurns(
            olderTurns: olderTurns,
            existingSummary: prevSummary,
            compactForLocal: isLocalTarget,
          );
          if (compacted.isNotEmpty) {
            unawaited(
              AiChatSessionsService.instance
                  .saveActiveCompactedSummary(compacted),
            );
            compactedMemoryBlock = AiContextCompactorService.buildPromptBlock(
              compacted,
              isLocal: isLocalTarget,
            );
          }
        } else {
          final savedSummary =
              AiChatSessionsService.instance.getActiveCompactedSummary();
          if (savedSummary.isNotEmpty) {
            compactedMemoryBlock = AiContextCompactorService.buildPromptBlock(
              savedSummary,
              isLocal: isLocalTarget,
            );
          }
        }
        final slice = _messages
            .sublist(windowStart, _messages.length - 1)
            .where((m) {
          final l = m.text.toLowerCase();
          return m.modelBadge != 'Error' &&
              !m.text.contains(r'\n\n\n') &&
              !l.contains('tidak boleh baca pdf') &&
              !l.contains('tidak boleh membaca pdf') &&
              !l.contains('cannot read pdf') &&
              !l.contains('keperluan keamalan') &&
              !l.contains('tolol') &&
              !l.contains('nak aku buat macam mana') &&
              m.text.trim().isNotEmpty;
        });
        String? lastAssistantText;
        for (final m in slice) {
          var rawTurnText = m.text.trim();
          // Collapse bulky HTML/SVG fences in prior assistant turns into a crisp
          // summary so the history token window preserves actual conversation topic.
          if (!m.isUser && rawTurnText.contains('```')) {
            rawTurnText = rawTurnText.replaceAllMapped(
              RegExp(r'```(?:html|htm|svg)\s*\n([\s\S]*?)```',
                  caseSensitive: false),
              (match) {
                final inner = match.group(1) ?? '';
                final t = AiWebBuilderService.extractTitleFromHtml(
                  inner,
                  fallback: 'Web/Game Interaktif',
                );
                return '[Kod HTML/Visual "$t" telah dijana]';
              },
            );
          }
          final clean = rawTurnText.length > maxTurnChars
              ? '${rawTurnText.substring(0, maxTurnChars)}...'
              : rawTurnText;
          if (!m.isUser) {
            if (lastAssistantText != null &&
                clean.toLowerCase() == lastAssistantText.toLowerCase()) {
              continue; // skip duplicate parrot turns
            }
            lastAssistantText = clean;
          }
          historyTurns.add({
            'role': m.isUser ? 'user' : 'assistant',
            'text': clean,
          });
        }
      }
      // On Local AI, skip prepending old compacted memory on short confirmations
      // ("ya boleh", "ya buat") so the immediately preceding turn stays in focus!
      if (recalledOlderBlock.isNotEmpty) {
        promptBody = '$recalledOlderBlock\n\n$promptBody';
      } else if (compactedMemoryBlock.isNotEmpty &&
          !(isLocalTarget && isShortConfirmation)) {
        promptBody = '$compactedMemoryBlock\n\n$promptBody';
      }

      // Inject live CloudeX Full-App Context when user asks about Cloud, Task, Learn, Music, Chat, or Settings
      final liveAppCtx = await CloudexAiAppAgent.instance.buildLiveAppContext(
        userPrompt: userMsg.text,
        cloudState: cloudState,
        compact: isLocalTarget,
      );
      if (liveAppCtx.isNotEmpty) {
        promptBody = '$liveAppCtx\n\n$promptBody';
      }

      // 0. Fast-path Text-to-Image generation ("lukis ...", "jana gambar ...")
      final imagePrompt = AiImageGenService.extractImagePrompt(userMsg.text);
      if (imagePrompt != null && att == null) {
        if (mounted) {
          setState(() => _webSearchStatus = 'Menjana gambar AI (Flux)...');
        }
        final imgRes =
            await AiImageGenService.instance.generateImage(imagePrompt);
        if (mounted && reqGen == _conversationGen && imgRes != null) {
          final imgMsg = _AiChatMessage(
            id: 'a_${DateTime.now().microsecondsSinceEpoch}',
            isUser: false,
            text:
                'Siap! Ini gambar yang dijana untuk **"${imgRes.prompt}"**.\nTekan pada gambar untuk simpan atau kongsi.',
            modelBadge: 'Cloudflare AI · ${imgRes.model}',
            mediaCards: [imgRes.card],
            createdAt: DateTime.now(),
          );
          setState(() {
            _messages.add(imgMsg);
            _sending = false;
            _webSearchStatus = null;
          });
          _scrollToBottom();
          await _saveHistory();
          return null;
        }
        if (mounted) setState(() => _webSearchStatus = null);
      }

      // Personal Cloud Storage RAG Knowledge Base (skip when user is querying an attached/active document)
      await AiAutonomousAgentService.instance.ensureLoaded();
      final ragCtx = hasExtractedText
          ? ''
          : AiAutonomousAgentService.instance.buildPersonalRagContext(
              userPrompt: userMsg.text,
              cloudState: cloudState,
              compact: isLocalTarget,
            );
      if (ragCtx.isNotEmpty) {
        promptBody = '$ragCtx\n\n$promptBody';
      }

      // 7-Language Hybrid Cloud + Offline Dictionary (BM, EN, ZH, KO, JA, TH, AR)
      final dictCtx = hasExtractedText
          ? ''
          : await AiLanguageDictionaryService.instance
              .buildDictionaryContextIfNeeded(userMsg.text);
      if (dictCtx.isNotEmpty) {
        promptBody = '$dictCtx\n\n$promptBody';
      }

      final usedMediaCards = <AiRichMediaCard>[
        if (!hasExtractedText)
          ...CloudexAiAppAgent.instance.collectRichAppMediaCards(
            userPrompt: userMsg.text,
            cloudState: cloudState,
          ),
      ];
      List<AiWebSource> usedWebSources = const [];
      String? usedToolBadge;
      bool handledByDevice = false;

      // Autonomous Multi-Step Agent (compound tasks, Morning Briefing, Automations)
      final multiPlan =
          await AiAutonomousAgentService.instance.tryRunMultiStepAgent(
        prompt: userMsg.text,
        cloudState: cloudState,
        onStatus: (s) {
          if (mounted) setState(() => _webSearchStatus = s);
        },
      );
      if (multiPlan != null) {
        promptBody = '${multiPlan.aggregatedContext}\n\n$promptBody';
        usedMediaCards.addAll(multiPlan.mediaCards);
        usedWebSources = multiPlan.webSources;
        usedToolBadge = 'Agent (${multiPlan.steps.length} langkah)';
      } else {
        // Single-step Native GPS Location & Safe Android Phone Control
        final deviceOutcome =
            await AiDeviceControlService.instance.tryHandlePrompt(userMsg.text);
        if (deviceOutcome != null) {
          handledByDevice = true;
          promptBody = '${deviceOutcome.contextForAi}\n\n$promptBody';
          usedMediaCards.addAll(deviceOutcome.mediaCards);
          usedToolBadge = deviceOutcome.actionSummary;
        }

        // Connected MCP Servers (JSON-RPC 2.0 tools/call)
        final mcpOutput = await AiMcpClientService.instance
            .tryInvokeMatchingMcpTool(userMsg.text);
        if (mcpOutput != null) {
          promptBody = '$mcpOutput\n\n$promptBody';
          usedToolBadge ??= 'MCP';
        }
      }

      // 150+ AI Tool Ecosystem — Auto-resolve, auto-download from HF/Web if missing, and execute!
      final toolResult = multiPlan != null
          ? null
          : await AiToolEcosystemService.instance.resolveAndRunToolForPrompt(
              userMsg.text,
              onStatus: (status) {
                if (mounted) setState(() => _webSearchStatus = status);
              },
            );
      if (toolResult != null) {
        promptBody = '${toolResult.contextOutput}\n\n$promptBody';
        usedMediaCards.addAll(toolResult.mediaCards);
        usedToolBadge = toolResult.autoDownloaded
            ? 'Tool +${toolResult.tool.name}'
            : 'Tool: ${toolResult.tool.name}';
        if (toolResult.autoDownloaded && mounted) {
          SystemNoticeService.instance
              .show('Tool dipasang: ${toolResult.tool.name}');
        }
      }

      // Detect short follow-up search confirmations ("ya cari", "cari link", "ya")
      // when the previous AI turn offered to search or give more info — combine
      // with the previous user topic so live web search actually runs!
      String effectiveWebQuery = userMsg.text;
      bool isFollowUpWebSearch = false;
      if (_webMode != AiWebSearchMode.offline &&
          !isRepairingActiveWebApp &&
          _messages.length >= 3) {
        final lowerTrim = userMsg.text.trim().toLowerCase();
        final prevAi = _messages
            .sublist(0, _messages.length - 1)
            .reversed
            .where((m) => !m.isUser && m.modelBadge != 'Error')
            .firstOrNull;
        final prevAiOfferedSearch = prevAi != null &&
            RegExp(
              r'(bantu\s+cari|cari\s+link|maklumat\s+lanjut|boleh\s+cari|search\s+for|find\s+the\s+link)',
              caseSensitive: false,
            ).hasMatch(prevAi.text);
        final userConfirmedSearch = RegExp(
              r'^(ya\s+cari|ye\s+cari|cari|carikan|cari\s+link|boleh\s+cari|yes\s+search|search\s+it)[!?. ]*$',
            ).hasMatch(lowerTrim) ||
            (prevAiOfferedSearch &&
                RegExp(r'^(ya|ye|yes|ok|oke|boleh|teruskan)[!?. ]*$')
                    .hasMatch(lowerTrim));
        if (userConfirmedSearch) {
          final prevTopicMsg = _messages
              .sublist(0, _messages.length - 1)
              .reversed
              .where((m) =>
                  m.isUser &&
                  m.text.trim().length >= 8 &&
                  !RegExp(r'^(ya|ye|yes|ok|oke|boleh|ya\s+cari|cari)[!?. ]*$',
                          caseSensitive: false)
                      .hasMatch(m.text.trim()))
              .firstOrNull;
          if (prevTopicMsg != null) {
            final cleanPrev =
                AiWebSearchService.optimizeQuery(prevTopicMsg.text);
            effectiveWebQuery =
                cleanPrev.isNotEmpty ? cleanPrev : prevTopicMsg.text.trim();
            isFollowUpWebSearch = true;
          }
        }
      }

      // Advanced Multi-Source Web Search & Live Webpage Reader (works for BOTH Local AI & Cloud AI!)
      // NEVER spam web search when Device GPS/Control or an internal tool already handled the prompt!
      final shouldSearchWeb = multiPlan == null &&
          !handledByDevice &&
          toolResult == null &&
          !isRepairingActiveWebApp &&
          (_webMode == AiWebSearchMode.deepResearch ||
              (_webMode == AiWebSearchMode.auto &&
                  !hasExtractedText &&
                  dictCtx.isEmpty &&
                  (isFollowUpWebSearch ||
                      AiWebSearchService.shouldAutoSearch(userMsg.text))));
      if (shouldSearchWeb) {
        final isDeep = _webMode == AiWebSearchMode.deepResearch;
        if (mounted) {
          setState(() {
            _webSearchStatus = isDeep
                ? 'Deep Research: membaca halaman web...'
                : 'Mencari di web (Tavily · Brave · Berita)...';
          });
        }
        final webResult = await AiWebSearchService.instance.search(
          prompt: effectiveWebQuery,
          deep: isDeep,
          maxResults: isDeep ? 5 : 4,
        );
        if (mounted) {
          setState(() => _webSearchStatus = null);
        }
        if (webResult != null &&
            (webResult.sources.isNotEmpty || webResult.media.isNotEmpty)) {
          usedWebSources = webResult.sources;
          usedMediaCards.addAll(webResult.media);
          final webCtx = webResult.buildContextForAi(compact: isLocalTarget);
          if (webCtx.isNotEmpty) {
            promptBody = '$webCtx\n\nSoalan pengguna: $promptBody';
          }
        }
      } else if (mounted && _webSearchStatus != null) {
        setState(() => _webSearchStatus = null);
      }

      // Always preserve conversation history so multi-turn chats stay connected
      // (only clear when a brand-new unrelated web search needs clean focus).
      final effectiveHistory =
          (isLocalTarget && usedWebSources.isNotEmpty && !hasExtractedText)
              ? historyTurns.length > 2
                  ? historyTurns.sublist(historyTurns.length - 2)
                  : historyTurns
              : historyTurns;

      // For Cloud AI adapters that take a single prompt string, include compact transcript
      // (NEVER double-embed transcript when targeting Local AI, which uses native initialMessages!)
      if (!isLocalTarget && effectiveHistory.isNotEmpty) {
        final recent = effectiveHistory
            .map((t) =>
                '${t['role'] == 'user' ? "User" : "Assistant"}: ${t['text']}')
            .join('\n');
        promptBody =
            'Recent conversation:\n$recent\n\nCurrent message:\n$promptBody';
      }

      // Only attach raw binary base64 (image / video keyframe / scanned PDF) when NOT using Local AI text extraction
      final isVisualAtt = att != null && (att.kind == 'image' || att.kind == 'video');
      final sendBinaryAttachment =
          !isLocalTarget && att != null && att.base64Data != null;
      final localVisionPath = isVisualAtt ? att.path : null;
      final attachments = <AiAttachment>[
        if (sendBinaryAttachment) ...[
          AiAttachment(
            mimeType: att.mimeType,
            base64Data: att.base64Data!,
            filename: att.name,
          ),
          for (int fi = 0; fi < att.extraBase64Frames.length; fi++)
            AiAttachment(
              mimeType: 'image/jpeg',
              base64Data: att.extraBase64Frames[fi],
              filename: '${att.name}_frame_${fi + 2}.jpg',
            ),
        ],
      ];

      final taskType = (sendBinaryAttachment || canUseLocalVision) && isVisualAtt
          ? AiTaskType.analyzeImage
          : (sendBinaryAttachment && att.kind == 'document'
              ? AiTaskType.analyzeDocument
              : AiTaskType.generateText);

      final rsi = AiRecursiveSelfImprovementService.instance;
      final rsiRulesBlock = rsi.buildSystemPromptAddendum(compact: isLocalTarget);
      final isWebBuilder =
          AiWebBuilderService.isWebBuilderPrompt(userMsg.text) ||
              isRepairingActiveWebApp;
      final isApkBuilder = AiApkFactoryService.isApkBuilderPrompt(userMsg.text);
      final now = DateTime.now();
      final dateCtx =
          'Tarikh semasa: ${now.day}/${now.month}/${now.year}, jam ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}.';
      final lowerExpanded = expandedUserText.toLowerCase();
      final wantsPoll = RegExp(r'\b(poll|undian|undi|kuiz|pilih|pilihan|rancangan)\b')
          .hasMatch(lowerExpanded);
      final wantsChart = RegExp(r'\b(graf|graph|carta|chart|pie|bar|line|donut|statistik)\b')
          .hasMatch(lowerExpanded);
      final wantsFlowchart = RegExp(r'\b(carta\s+alir|flowchart|mermaid|aliran|diagram)\b')
          .hasMatch(lowerExpanded);
      final wantsTemplate = RegExp(r'\b(templat|template|resume|cv|invois|invoice|cadangan|surat\s+rasmi)\b')
          .hasMatch(lowerExpanded);
      final wantsFile = RegExp(r'\b(pdf|word|docx|excel|xlsx|json|csv|fail|file)\b')
          .hasMatch(lowerExpanded);
      final asksCapabilities = RegExp(
        r'\b(boleh\s+buat\s+apa|apa\s+kemampuan|apa\s+skill|apa\s+fungsi|apa\s+kau\s+boleh|who\s+are\s+you|what\s+can\s+you\s+do|what\s+you\s+can\s+do|your\s+skills|have\s+many\s+skills|explore\s+your\s+skills|senarai\s+skill)\b',
      ).hasMatch(lowerExpanded);
      final isStructuredLocalTask =
          hasExtractedText || wantsPoll || wantsChart || wantsFlowchart || wantsTemplate || wantsFile || isWebBuilder || isApkBuilder;

      // For small Local AI (1B–4B), inject ONLY the exact skill needed for this turn
      // so 80% of attention stays focused on natural reasoning & clean Malaysian Malay.
      final localSkillAddendum = <String>[
        dateCtx,
        if (asksCapabilities)
          AiToolEcosystemService.instance.buildSelfIntrospectionSnapshot(
            isLocal: true,
            activeModelName: _engineShortLabel,
          ),
        if (wantsPoll)
          'Untuk buat undian, guna blok ```poll dengan JSON sah: {"question":"Soalan jelas","category":"Undian","multiSelect":false,"options":["Pilihan 1","Pilihan 2","Pilihan 3"]}. Guna perkataan BM sebenar yang jelas (cth Ya/Tidak).',
        if (wantsChart)
          'Untuk buat graf, guna blok ```chart dengan JSON sah: {"type":"bar","title":"Tajuk","labels":["A","B"],"values":[10,20]}.',
        if (wantsFlowchart)
          'Untuk carta alir, guna blok ```flowchart dengan sintaks: A[Mula] --> B{Semak?} -->|Ya| C[Tamat].',
        if (wantsTemplate)
          'Untuk templat, guna blok ```template dengan isi Markdown tersusun.',
        if (wantsFile && !hasExtractedText)
          'Jika pengguna minta jana fail baru, bungkus isi fail dalam blok ```file:nama_fail.ext (cth ```file:laporan.pdf atau ```file:data.json).',
      ].join(' ');

      const universalRichSkillsFull =
          'KEMAHIRAN & ALAT CLOUDEX AI (KAU TAHU SEMUA KEMAMPUAN INI DAN GUNA BILA RELEVAN):\n'
          '- Membaca & menganalisis fail pengguna (PDF, DOCX, teks, gambar, video 3-bingkai, OCR) serta mengingati isi fail sepanjang perbualan.\n'
          '- Platform Cloud, DevOps & CLI Mastery: Data langsung GitHub API & arahan `gh`/`git`/Actions, carian langsung Hugging Face Hub (model/dataset) & `huggingface-cli`, Cloudflare Workers/D1/R2/DO & `npx wrangler`, Firebase CLI & Firestore Rules, Flutter/Dart/Gradle/ADB, Linux/Docker/Nginx, Ujian API HTTP langsung & `curl`, serta Audit Keselamatan OWASP.\n'
          '- Studio Kreatif 3D & 2D: Three.js 3D/WebGL (PBR + OrbitControls), Enjin Game 2D/3D Canvas (fizik + Web Audio SFX + kawalan sentuh), Studio Video Animasi 2D/3D (eksport .webm dengan MediaRecorder), Shader GLSL, Pereka Logo/Poster SVG, Beatmaker Web Audio, Slide Pembentangan 16:9, & Simulator Fizik/Sains.\n'
          '- Bina Web App 1-tap Deploy (`cloudex.bytex.work/apps/<slug>`) dan bina APK Android di Cloud (Mod Pantas Web-to-APK & Mod Penuh Flutter APK melalui `apk_project`).\n'
          '- Carian Internet langsung & Deep Research, 140+ AI Tools, MCP Client, GPS & kawalan telefon, Music Studio, CloudeX Task, SQL/API Architect, Regex/Big-O, & Kalkulator Kewangan/Zakat/KWSP Malaysia.\n'
          '- Jadual Markdown (`| Kolum | ... |`), Undian/Soalan/Rancangan interaktif (```poll ...```), Graf (```chart ...```), Carta Alir (```flowchart ...```), Templat (```template ...```), dan fail muat turun on-demand (```file:nama_fail.ext) bila diminta.\n'
          '- Suara Live bebas tangan & 14 Suara Neural offline (Lelaki & Perempuan untuk 7 bahasa).';
      final baseSystemPrompt = isLocalTarget
          ? 'Kau CloudeX AI yang waras, sopan, dan menyelesaikan masalah terus. Jawab ikut Bahasa Melayu Malaysia (Kamus Dewan DBP: "boleh, tak, nak, awak/kau"; JANGAN Indonesia, JANGAN menghina pengguna). Kekalkan istilah teknikal Inggeris (API, cloud, server, bug, deploy, cache, framework, PDF, APK). SELESAIKAN TERUS: JANGAN SEKALI-KALI suruh pengguna install pakej sendiri, masuk laman web sendiri, atau baiki sendiri apabila kau boleh terus tulis kod lengkap yang dibaiki atau beri jawapan sebenar sekarang! JANGAN tulis janji kosong ("Saya akan cari...", "Jika awak ingin saya boleh...") dan JANGAN ulang perenggan jawapan yang sama jika pengguna balas "ya" atau "masih sama". Jika ada Hasil Carian Internet, [ISI FAIL], [APLIKASI/GAME TERKINI], atau [RUJUKAN MESEJ LAMA DI ATAS], gunakan data itu tepat-tepat tanpa reka fakta.'
          : 'You are CloudeX AI — a sharp, calm, action-first problem-solving assistant. $dateCtx '
              'ACTION-FIRST (NEVER PASS THE BUCK): Solve the user\'s problem directly right now. NEVER tell the user to install packages themselves, visit websites themselves, or fix code themselves when you can output the complete working fix or real web-grounded answer immediately. NEVER write hollow promises ("Saya akan cari...", "Jika awak ingin...") without delivering the actual result, and NEVER repeat a previous paragraph verbatim on follow-ups ("ya", "ya cari", "masih sama"). '
              'STRICT ANTI-HALLUCINATION (TOKEN-EFFICIENT): Think silently and concisely without verbose filler; NEVER fabricate facts, release years, album names, numbers, URLs, files, or API outputs. If data is unavailable, state clearly "Saya tidak pasti / tiada data sahih untuk ini". '
              'AMBIGUITY & SHORT-CHAT HANDLING: If the user sends a vague, fragmentary, nonsensical, or off-topic message, stay sane and helpful — ask 1 crisp clarifying question or offer 2 likely interpretations based on context; NEVER parrot or mock the user. When [RECALLED EARLIER CHAT MESSAGES] is present, seamlessly answer using that earlier context. '
              'LANGUAGE (KAMUS DEWAN DBP): In Malay, use natural Malaysian Malay ("boleh, tak, nak, awak/kau, perlukan, macam mana"), NEVER Indonesian ("bisa, Anda, membutuhkan, berbicara, nggak, gimana"). NEVER force-translate standard English technical terms (keep API, cloud, server, database, cache, bug, deploy, commit, framework, shader, render, prompt, token, offline, online, PDF, APK, UI/UX, timer). '
              'DESIGN ANTI-SLOP: For UI/UX/Web/App design, enforce clean typography hierarchy, 1 disciplined accent color, WCAG >=4.5:1 contrast, mobile-first layout, and zero generic AI-slop purple gradients or filler copy. '
              'Capabilities: Cloud Storage, Task, eLearning, Music Studio, Chat, 150+ AI Tools, Polyglot Coding (all languages), Live GitHub/HF/HTTP APIs, DevOps CLI mastery, Three.js 3D & 2D Game/Video (.webm) Studio, Cloud APK Factory, on-demand PDF/Word/Excel/JSON, Charts/Flowcharts/Polls, Voice Live (7 languages), 14 Male/Female Neural Voices, Auto Context Compaction + Episodic Recall, and Autonomous Agent Timers. '
              'Ground answers in provided context/web/tool outputs with citations [1], [2]. Action tags: [[CX_ACTION:create_task|Title]], [[CX_ACTION:music_pause]], [[CX_ACTION:music_resume]], [[CX_ACTION:music_next]], [[CX_ACTION:music_prev]], or [[CX_ACTION:agent_timer|seconds|task_or_url]].';
      final fullSystemPrompt = [
        baseSystemPrompt,
        isLocalTarget ? localSkillAddendum : universalRichSkillsFull,
        if (isWebBuilder)
          AiWebBuilderService.buildStudioSystemInstruction(userMsg.text),
        if (isApkBuilder) AiApkFactoryService.apkBuilderSystemInstruction,
        if (rsiRulesBlock.isNotEmpty) rsiRulesBlock,
      ].join('\n\n');

      final req = AiRequest(
        productId: 'cloudhat_ai',
        taskId: isApkBuilder
            ? 'ai_apk_factory'
            : (isWebBuilder ? 'ai_web_builder' : 'ai_chat'),
        taskType: taskType,
        systemPrompt: fullSystemPrompt,
        prompt: promptBody,
        conversationHistory: effectiveHistory,
        attachments: attachments,
        localImagePath: localVisionPath,
        requiredModalities: {
          AiModality.text,
          if (sendBinaryAttachment &&
              (att.kind == 'image' || att.kind == 'video'))
            AiModality.image,
          if (sendBinaryAttachment && att.kind == 'document')
            AiModality.document,
        },
        preferredProviderId: isLocalMode ? 'local_on_device' : null,
        localOnlyPrivacy: isLocalMode,
        bypassCache: hasExtractedText ||
            usedWebSources.isNotEmpty ||
            liveAppCtx.isNotEmpty ||
            dictCtx.isNotEmpty ||
            toolResult != null ||
            isWebBuilder ||
            isApkBuilder ||
            usedMediaCards.isNotEmpty,
        allowedProviderIds: _routeMode == _AiChatRouteMode.cloudOnly
            ? const {
                'gemini',
                'cloudflare_ai',
                'openai',
                'anthropic',
                'groq',
                'openrouter',
                'custom',
              }
            : null,
        maxOutputTokens: isLocalTarget
            ? (isStructuredLocalTask ? 1536 : 768)
            : (isWebBuilder || isApkBuilder ? 4096 : 1536),
        temperature: isLocalTarget
            ? (isStructuredLocalTask ? 0.55 : 0.68)
            : (isWebBuilder || isApkBuilder ? 0.35 : 0.45),
      );

      final res = await _hub.core.execute(req);
      if (!mounted || reqGen != _conversationGen) return null;

      // Recursive Self-Improvement (RSI) Self-Critique & Bounded Refinement Pass
      String bestReplyRaw = res.text;
      bool rsiRefined = false;
      if (rsi.isEnabled && !isWebBuilder && bestReplyRaw.trim().isNotEmpty) {
        final isMalay = RegExp(
          r'\b(apa|siapa|mana|bila|macam|boleh|tak|nak|saya|aku|kau|tolong|cari|buat|kira|terjemah|bagaimana|kenapa|berapa)\b',
          caseSensitive: false,
        ).hasMatch(userMsg.text);
        final hasGrounded = hasExtractedText ||
            usedWebSources.isNotEmpty ||
            dictCtx.isNotEmpty ||
            toolResult != null;
        final eval = rsi.evaluateReply(
          userPrompt: userMsg.text,
          reply: bestReplyRaw,
          hasGroundedContext: hasGrounded,
          isMalayPrompt: isMalay,
        );
        int? refinedScore;
        // Run 1 bounded recursive refinement pass when Cloud AI trips a rubric
        if (eval.needsRefinement && !isLocalTarget) {
          try {
            if (mounted) {
              setState(() => _webSearchStatus = 'RSI: menyemak & membaiki jawapan...');
            }
            final critiqueReq = AiRequest(
              productId: 'cloudhat_ai',
              taskId: 'ai_rsi_refine',
              taskType: AiTaskType.generateText,
              systemPrompt: fullSystemPrompt,
              prompt: rsi.buildCritiquePrompt(
                userPrompt: userMsg.text,
                draftReply: bestReplyRaw,
                eval: eval,
              ),
              bypassCache: true,
              allowedProviderIds: req.allowedProviderIds,
              maxOutputTokens: 1024,
              temperature: 0.3,
            );
            final refinedRes = await _hub.core.execute(critiqueReq);
            if (mounted &&
                reqGen == _conversationGen &&
                refinedRes.text.trim().isNotEmpty) {
              final eval2 = rsi.evaluateReply(
                userPrompt: userMsg.text,
                reply: refinedRes.text,
                hasGroundedContext: hasGrounded,
                isMalayPrompt: isMalay,
              );
              if (eval2.overallScore >= eval.overallScore) {
                bestReplyRaw = refinedRes.text;
                refinedScore = eval2.overallScore;
                rsiRefined = true;
              }
            }
          } catch (_) {}
        }
        unawaited(
          rsi.recordEvaluation(
            eval: eval,
            wasRefined: rsiRefined,
            refinedScore: refinedScore,
          ),
        );
      }

      // Avoid double-executing direct actions already executed by Multi-Step Agent
      final actions = multiPlan != null
          ? const <String>[]
          : await CloudexAiAppAgent.instance.executeDirectOrTaggedActions(
              userPrompt: userMsg.text,
              aiReply: bestReplyRaw,
              threadId: 'cloudex_ai_chat',
              senderName: 'CloudeX AI',
            );
      if (!mounted || reqGen != _conversationGen) return null;

      final aiTimerTag = AiAgentTimerService.parseActionTag(bestReplyRaw);
      if (aiTimerTag != null) {
        AiAgentTimerService.instance.scheduleTimer(
          duration: aiTimerTag.duration,
          taskDescription: aiTimerTag.task,
          checkUrl: aiTimerTag.url,
          onCompleted: (doneJob, report) async {
            if (!mounted) return;
            final checkMsg = _AiChatMessage(
              id: 'ai_timer_done_${DateTime.now().microsecondsSinceEpoch}',
              isUser: false,
              text:
                  '**Semakan Autonomi Selesai** (${AiAgentTimerService.formatDuration(doneJob.duration)})\n\n$report',
              modelBadge: 'Agent Timer',
              createdAt: DateTime.now(),
            );
            setState(() => _messages.add(checkMsg));
            await _saveHistory();
            _scrollToBottom();
            SystemNoticeService.instance.show(
              'Timer AI Agent tamat — semakan siap',
              type: SystemNoticeType.success,
            );
          },
        );
      }

      var cleanReply = CloudexAiAppAgent.stripActionTags(bestReplyRaw);
      if (res.providerId.startsWith('local_on_device')) {
        cleanReply = MalayShortformNormalizer.polishLocalAiReply(cleanReply);
      }
      final finalReplyText = actions.isEmpty
          ? cleanReply
          : '$cleanReply\n\n${actions.join('\n')}';

      // Remember latest AI-generated ```file:nama.ext block so natural follow-up
      // revision requests in chat ("betulkan fail tadi...") work seamlessly.
      final genFileMatch = RegExp(
        r'```file:([^\n`]+)\n([\s\S]*?)```',
        caseSensitive: false,
      ).allMatches(finalReplyText).lastOrNull;
      if (genFileMatch != null) {
        final fname = (genFileMatch.group(1) ?? '').trim();
        final fbody = (genFileMatch.group(2) ?? '').trim();
        if (fname.isNotEmpty && fbody.isNotEmpty) {
          _activeGeneratedFileName = fname;
          _activeGeneratedFileContent = fbody;
        }
      }
      // Remember latest AI-generated HTML/Game/Web/SVG artifact so natural
      // follow-up repair requests ("xboleh guna", "repair balik", "tukar warna")
      // immediately give the AI the exact code it just built!
      final genHtml = AiWebBuilderService.extractHtmlFromReply(finalReplyText);
      if (genHtml != null && genHtml.isNotEmpty) {
        _activeGeneratedHtmlCode = genHtml;
        _activeGeneratedHtmlTitle = AiWebBuilderService.extractTitleFromHtml(
          genHtml,
          fallback: 'Aplikasi/Game Terkini',
        );
      }

      final fromCache = res.providerId.contains('(cached)') || res.latencyMs == 0;
      String displayModel = res.modelId;
      if (res.providerId.startsWith('local_on_device')) {
        final localCred = _hub.core.vault.allCredentials
            .where((c) => c.providerId == 'local_on_device' && c.isEnabled)
            .firstOrNull;
        final rawPath = (localCred?.customEndpoint ?? localCred?.apiKey ?? '').trim();
        if (rawPath.isNotEmpty) {
          displayModel = rawPath.split('/').last;
        }
      }
      final badgeParts = <String>[
        '${res.providerId} · $displayModel',
        if (usedToolBadge != null) usedToolBadge,
        if (usedWebSources.isNotEmpty) 'Web',
        if (rsiRefined) 'RSI Gen ${rsi.generation}',
      ];
      final aiMsg = _AiChatMessage(
        id: 'a_${DateTime.now().microsecondsSinceEpoch}',
        isUser: false,
        text: finalReplyText,
        modelBadge: badgeParts.join(' · '),
        latencyMs: res.latencyMs,
        fromCache: fromCache,
        webSources: usedWebSources,
        mediaCards: usedMediaCards,
        createdAt: DateTime.now(),
      );

      if (mounted && reqGen == _conversationGen) {
        setState(() {
          _messages.add(aiMsg);
          _sending = false;
          _webSearchStatus = null;
          _streamingReplyText = '';
        });
        _scrollToBottom();
        await _saveHistory();
      }
      return finalReplyText;
    } catch (e) {
      if (mounted && reqGen == _conversationGen) {
        final errMsg = _AiChatMessage(
          id: 'e_${DateTime.now().microsecondsSinceEpoch}',
          isUser: false,
          text:
              'Gagal mendapat jawapan AI: ${e.toString().replaceFirst('AiCoreException(', '').replaceFirst('): ', ' — ')}\n\nTip: Semak provider / model aktif dalam AI Core Settings (ikon gear di atas).',
          modelBadge: 'Error',
          createdAt: DateTime.now(),
        );
        setState(() {
          _messages.add(errMsg);
          _sending = false;
          _webSearchStatus = null;
          _streamingReplyText = '';
        });
        _scrollToBottom();
      }
      return null;
    }
  }

  String get _engineShortLabel => switch (_routeMode) {
        _AiChatRouteMode.auto => 'Auto',
        _AiChatRouteMode.localOnly => 'Local',
        _AiChatRouteMode.cloudOnly => 'Cloud',
      };

  String get _webShortLabel => switch (_webMode) {
        AiWebSearchMode.auto => 'Web Auto',
        AiWebSearchMode.deepResearch => 'Deep Research',
        AiWebSearchMode.offline => 'Offline',
      };

  void _showModePickerSheet(AppPalette palette) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? const Color(0xFF1C1C1E) : const Color(0xFFF2F2F7);
    final cardBg = isDark ? const Color(0xFF2C2C2E) : Colors.white;

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: sheetBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          Widget buildOptionRow({
            required String title,
            required String subtitle,
            required bool selected,
            required VoidCallback onTap,
            bool showDivider = true,
          }) {
            return Column(
              children: [
                InkWell(
                  onTap: () {
                    onTap();
                    setSheetState(() {});
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 13),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                style: TextStyle(
                                  color: palette.primaryText,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                subtitle,
                                style: TextStyle(
                                  color: palette.mutedText,
                                  fontSize: 12.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (selected)
                          Icon(
                            CupertinoIcons.checkmark,
                            size: 18,
                            color: palette.primaryText,
                          ),
                      ],
                    ),
                  ),
                ),
                if (showDivider)
                  Divider(
                    height: 0.5,
                    indent: 16,
                    color: palette.border.withValues(alpha: 0.6),
                  ),
              ],
            );
          }

          return SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: palette.mutedText.withValues(alpha: 0.35),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Padding(
                    padding: const EdgeInsets.only(left: 4, bottom: 8),
                    child: Text(
                      'ENJIN AI',
                      style: TextStyle(
                        color: palette.mutedText,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.4,
                      ),
                    ),
                  ),
                  Container(
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      children: [
                        buildOptionRow(
                          title: 'Auto',
                          subtitle: 'Pilih model terbaik secara automatik',
                          selected: _routeMode == _AiChatRouteMode.auto,
                          onTap: () =>
                              setState(() => _routeMode = _AiChatRouteMode.auto),
                        ),
                        buildOptionRow(
                          title: 'Local AI',
                          subtitle: 'Berjalan terus di peranti (jimat token)',
                          selected: _routeMode == _AiChatRouteMode.localOnly,
                          onTap: () => setState(
                              () => _routeMode = _AiChatRouteMode.localOnly),
                        ),
                        buildOptionRow(
                          title: 'Cloud AI',
                          subtitle: 'Guna penyedia API awan & vision penuh',
                          selected: _routeMode == _AiChatRouteMode.cloudOnly,
                          onTap: () => setState(
                              () => _routeMode = _AiChatRouteMode.cloudOnly),
                          showDivider: false,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Padding(
                    padding: const EdgeInsets.only(left: 4, bottom: 8),
                    child: Text(
                      'CAPAIAN INTERNET',
                      style: TextStyle(
                        color: palette.mutedText,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.4,
                      ),
                    ),
                  ),
                  Container(
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      children: [
                        buildOptionRow(
                          title: 'Web Auto',
                          subtitle: 'Cari web bila perlukan maklumat terkini',
                          selected: _webMode == AiWebSearchMode.auto,
                          onTap: () =>
                              setState(() => _webMode = AiWebSearchMode.auto),
                        ),
                        buildOptionRow(
                          title: 'Deep Research',
                          subtitle: 'Cari & baca isi penuh halaman web teratas',
                          selected: _webMode == AiWebSearchMode.deepResearch,
                          onTap: () => setState(
                              () => _webMode = AiWebSearchMode.deepResearch),
                        ),
                        buildOptionRow(
                          title: 'Offline Sahaja',
                          subtitle: 'Tiada carian internet dilakukan',
                          selected: _webMode == AiWebSearchMode.offline,
                          onTap: () => setState(
                              () => _webMode = AiWebSearchMode.offline),
                          showDivider: false,
                        ),
                      ],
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

  void _showComposerToolsSheet(AppPalette palette) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? const Color(0xFF1C1C1E) : const Color(0xFFF2F2F7);
    final cardBg = isDark ? const Color(0xFF2C2C2E) : Colors.white;

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: sheetBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: palette.mutedText.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Container(
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () {
                    Navigator.pop(ctx);
                    _pickAttachment();
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 14),
                    child: Row(
                      children: [
                        Icon(CupertinoIcons.paperclip,
                            size: 20, color: palette.primaryText),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Lampirkan Fail atau Gambar',
                                style: TextStyle(
                                  color: palette.primaryText,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'PDF, Word, Excel, gambar (OCR & Vision), kod',
                                style: TextStyle(
                                  color: palette.mutedText,
                                  fontSize: 12.5,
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
              const SizedBox(height: 14),
              Padding(
                padding: const EdgeInsets.only(left: 4, bottom: 8),
                child: Text(
                  'TINDAKAN PANTAS',
                  style: TextStyle(
                    color: palette.mutedText,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
              Container(
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  children: [
                    for (int i = 0; i < _quickTools.length; i++) ...[
                      InkWell(
                        onTap: () {
                          Navigator.pop(ctx);
                          final tool = _quickTools[i];
                          final cur = _inputCtrl.text.trim();
                          final next = cur.isEmpty
                              ? tool.prefix
                              : '${tool.prefix}$cur';
                          _inputCtrl.value = TextEditingValue(
                            text: next,
                            selection: TextSelection.collapsed(
                              offset: next.length,
                            ),
                          );
                          _inputFocusNode.requestFocus();
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 13),
                          child: Row(
                            children: [
                              Icon(_quickTools[i].icon,
                                  size: 18, color: palette.secondaryText),
                              const SizedBox(width: 12),
                              Text(
                                _quickTools[i].label,
                                style: TextStyle(
                                  color: palette.primaryText,
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (i < _quickTools.length - 1)
                        Divider(
                          height: 0.5,
                          indent: 46,
                          color: palette.border.withValues(alpha: 0.6),
                        ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final isDark = palette.isDark;
    final subtleSurface =
        isDark ? const Color(0xFF1C1C1E) : const Color(0xFFF2F2F7);
    final hairline =
        isDark ? Colors.white.withValues(alpha: 0.10) : Colors.black.withValues(alpha: 0.08);
    final highContrastBg = isDark ? Colors.white : const Color(0xFF111113);
    final highContrastFg = isDark ? const Color(0xFF111113) : Colors.white;
    const webActiveColor = Color(0xFF0A84FF);

    final canSend = !_sending && (_hasInputText || _pendingAttachment != null);

    return Scaffold(
      backgroundColor: palette.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        titleSpacing: 6,
        leadingWidth: 52,
        leading: Center(
          child: LiquidGlassCircleButton(
            icon: CupertinoIcons.back,
            size: 36,
            iconSize: 17,
            onTap: () => Navigator.maybePop(context),
          ),
        ),
        title: LiquidGlass(
          onTap: () => _showModePickerSheet(palette),
          blur: 18,
          borderRadius: BorderRadius.circular(20),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          tintColor: isDark
              ? const Color(0xFF1A1F2E).withValues(alpha: 0.56)
              : Colors.white.withValues(alpha: 0.72),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  'CloudeX AI',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.primaryText,
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  '$_engineShortLabel · $_webShortLabel',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.mutedText,
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(width: 3),
              Icon(
                CupertinoIcons.chevron_down,
                size: 11,
                color: palette.mutedText,
              ),
            ],
          ),
        ),
        actions: [
          Center(
            child: LiquidGlassCircleButton(
              icon: CupertinoIcons.bolt_horizontal_circle,
              size: 36,
              iconSize: 17,
              onTap: () => AiAutonomousHubSheet.show(
                context,
                onRunPrompt: (p) => _sendMessage(p),
                onSelectSession: _switchSession,
                onCreateNewSession: _startNewSession,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Center(
            child: LiquidGlassCircleButton(
              icon: CupertinoIcons.slider_horizontal_3,
              size: 36,
              iconSize: 17,
              onTap: () => Navigator.push(
                context,
                CupertinoPageRoute(
                  builder: (_) => const AiCoreSettingsScreen(),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: _messages.isEmpty
                ? _buildEmptyState(palette, subtleSurface, hairline)
                : ListView.builder(
                    controller: _scrollCtrl,
                    padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
                    itemCount: _messages.length + (_sending ? 1 : 0),
                    itemBuilder: (_, idx) {
                      if (idx == _messages.length) {
                        final liveText = _streamingReplyText.trim();
                        return Padding(
                          padding: const EdgeInsets.only(top: 6, bottom: 16),
                          child: liveText.isNotEmpty
                              ? Text(
                                  '$liveText ▍',
                                  style: TextStyle(
                                    color: palette.primaryText,
                                    fontSize: 15.5,
                                    height: 1.52,
                                  ),
                                )
                              : Row(
                                  children: [
                                    const CupertinoActivityIndicator(radius: 7),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        _webSearchStatus ??
                                            (_routeMode ==
                                                    _AiChatRouteMode.localOnly
                                                ? 'Menjana jawapan...'
                                                : 'Berfikir...'),
                                        style: TextStyle(
                                          color: palette.mutedText,
                                          fontSize: 14,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                        );
                      }
                      return _buildBubble(
                        palette,
                        subtleSurface,
                        hairline,
                        _messages[idx],
                      );
                    },
                  ),
          ),
          if (_pendingAttachment != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: subtleSurface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: hairline),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _pendingAttachment!.kind == 'image'
                            ? CupertinoIcons.photo
                            : CupertinoIcons.doc_text,
                        size: 15,
                        color: palette.primaryText,
                      ),
                      const SizedBox(width: 8),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 220),
                        child: Text(
                          _pendingAttachment!.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.primaryText,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      GestureDetector(
                        onTap: () => setState(() => _pendingAttachment = null),
                        child: Icon(
                          CupertinoIcons.xmark_circle_fill,
                          size: 17,
                          color: palette.mutedText,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
              child: LiquidGlass(
                blur: 20,
                refractStrength: 8.5,
                borderRadius: BorderRadius.circular(28),
                padding: const EdgeInsets.fromLTRB(6, 5, 6, 5),
                enableJellyFeedback: false,
                tintColor: isDark
                    ? const Color(0xFF1A1E28).withValues(alpha: 0.62)
                    : Colors.white.withValues(alpha: 0.78),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    SizedBox(
                      width: 36,
                      height: 36,
                      child: IconButton(
                        tooltip: 'Lampirkan fail & tindakan pantas',
                        padding: EdgeInsets.zero,
                        icon: Icon(
                          CupertinoIcons.add,
                          color: palette.primaryText,
                          size: 21,
                        ),
                        onPressed: _sending
                            ? null
                            : () => _showComposerToolsSheet(palette),
                      ),
                    ),
                    SizedBox(
                      width: 34,
                      height: 36,
                      child: IconButton(
                        tooltip: 'Tukar mod carian web ($_webShortLabel)',
                        padding: EdgeInsets.zero,
                        icon: Icon(
                          _webMode == AiWebSearchMode.deepResearch
                              ? CupertinoIcons.search_circle_fill
                              : CupertinoIcons.globe,
                          color: _webMode == AiWebSearchMode.offline
                              ? palette.mutedText.withValues(alpha: 0.55)
                              : webActiveColor,
                          size: 20,
                        ),
                        onPressed: _sending ? null : _cycleWebMode,
                      ),
                    ),
                    Expanded(
                      child: TextField(
                        controller: _inputCtrl,
                        focusNode: _inputFocusNode,
                        minLines: 1,
                        maxLines: 5,
                        textAlignVertical: TextAlignVertical.center,
                        contentInsertionConfiguration:
                            ContentInsertionConfiguration(
                          allowedMimeTypes: const <String>[
                            'image/png',
                            'image/jpeg',
                            'image/jpg',
                            'image/webp',
                            'image/gif',
                          ],
                          onContentInserted: _handleKeyboardImageInserted,
                        ),
                        style: TextStyle(
                          color: palette.primaryText,
                          fontSize: 15.5,
                          height: 1.35,
                        ),
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => _sendMessage(),
                        decoration: InputDecoration(
                          hintText: _listening
                              ? 'Mendengar...'
                              : 'Tanya apa sahaja...',
                          hintStyle: TextStyle(
                            color: palette.mutedText,
                            fontSize: 15.5,
                          ),
                          isDense: true,
                          isCollapsed: true,
                          border: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 10,
                          ),
                        ),
                      ),
                    ),
                    if (_sending)
                      GestureDetector(
                        onTap: _stopGeneration,
                        child: Container(
                          width: 36,
                          height: 36,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: highContrastBg,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            CupertinoIcons.stop_fill,
                            size: 15,
                            color: highContrastFg,
                          ),
                        ),
                      )
                    else if (!canSend) ...[
                      SizedBox(
                        width: 36,
                        height: 36,
                        child: IconButton(
                          tooltip: _listening ? 'Henti suara' : 'Input suara',
                          padding: EdgeInsets.zero,
                          icon: Icon(
                            _listening
                                ? CupertinoIcons.stop_circle_fill
                                : CupertinoIcons.mic,
                            color: _listening
                                ? const Color(0xFFFF453A)
                                : palette.secondaryText,
                            size: 20,
                          ),
                          onPressed: _toggleVoiceInput,
                        ),
                      ),
                      const SizedBox(width: 2),
                      GestureDetector(
                        onTap: _toggleVoiceLiveMode,
                        child: Container(
                          width: 36,
                          height: 36,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: _voiceLiveMode
                                ? const Color(0xFF30D158)
                                : highContrastBg,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            CupertinoIcons.waveform,
                            size: 18,
                            color: _voiceLiveMode
                                ? Colors.white
                                : highContrastFg,
                          ),
                        ),
                      ),
                    ] else
                      GestureDetector(
                        onTap: () => _sendMessage(),
                        child: Container(
                          width: 36,
                          height: 36,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: highContrastBg,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            CupertinoIcons.arrow_up,
                            size: 18,
                            color: highContrastFg,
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

  Widget _buildEmptyState(
    AppPalette palette,
    Color subtleSurface,
    Color hairline,
  ) {
    final isDark = palette.isDark;
    final tools = AiToolEcosystemService.instance;
    final rsi = AiRecursiveSelfImprovementService.instance;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(22, 20, 22, 32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              'Apa yang boleh aku bantu?',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: palette.primaryText,
                fontSize: 24,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.4,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '$_engineShortLabel · $_webShortLabel · Memori Kongsi',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: palette.mutedText,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                LiquidGlassPill(
                  label: '${tools.totalCount} Tools AI',
                  icon: CupertinoIcons.square_grid_2x2,
                  selected: false,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 7,
                  ),
                  onTap: () async {
                    await AiToolsRsiSheet.show(context, initialTab: 0);
                    if (mounted) setState(() {});
                  },
                ),
                LiquidGlassPill(
                  label: 'RSI Gen ${rsi.generation}',
                  icon: CupertinoIcons.arrow_2_circlepath,
                  selected: rsi.isEnabled,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 7,
                  ),
                  onTap: () async {
                    await AiToolsRsiSheet.show(context, initialTab: 1);
                    if (mounted) setState(() {});
                  },
                ),
                LiquidGlassPill(
                  label: 'Automasi & MCP',
                  icon: CupertinoIcons.bolt_horizontal_circle,
                  selected: false,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 7,
                  ),
                  onTap: () => AiAutonomousHubSheet.show(
                    context,
                    initialTab: 0,
                    onRunPrompt: (p) => _sendMessage(p),
                    onSelectSession: _switchSession,
                    onCreateNewSession: _startNewSession,
                  ),
                ),
                LiquidGlassPill(
                  label: 'Sejarah Chat',
                  icon: CupertinoIcons.chat_bubble_2,
                  selected: false,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 7,
                  ),
                  onTap: () => AiAutonomousHubSheet.show(
                    context,
                    initialTab: 3,
                    onRunPrompt: (p) => _sendMessage(p),
                    onSelectSession: _switchSession,
                    onCreateNewSession: _startNewSession,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 22),
            LiquidGlass(
              blur: 18,
              refractStrength: 7.5,
              borderRadius: BorderRadius.circular(20),
              padding: EdgeInsets.zero,
              enableJellyFeedback: false,
              tintColor: isDark
                  ? const Color(0xFF181C26).withValues(alpha: 0.52)
                  : Colors.white.withValues(alpha: 0.72),
              child: Column(
                children: [
                  for (int i = 0; i < _starterPrompts.length; i++) ...[
                    InkWell(
                      borderRadius: BorderRadius.vertical(
                        top: i == 0 ? const Radius.circular(20) : Radius.zero,
                        bottom: i == _starterPrompts.length - 1
                            ? const Radius.circular(20)
                            : Radius.zero,
                      ),
                      onTap: () => _sendMessage(_starterPrompts[i]),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 14),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                _starterPrompts[i],
                                style: TextStyle(
                                  color: palette.primaryText,
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Icon(
                              CupertinoIcons.chevron_right,
                              size: 14,
                              color: palette.mutedText,
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (i < _starterPrompts.length - 1)
                      Divider(height: 0.5, indent: 16, color: hairline),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBubble(
    AppPalette palette,
    Color subtleSurface,
    Color hairline,
    _AiChatMessage msg,
  ) {
    final isUser = msg.isUser;
    if (isUser) {
      return Align(
        alignment: Alignment.centerRight,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Container(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.of(context).size.width * 0.78,
                ),
                padding:
                    const EdgeInsets.symmetric(horizontal: 15, vertical: 11),
                decoration: BoxDecoration(
                  color: subtleSurface,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (msg.attachmentName != null) ...[
                      Container(
                        margin: const EdgeInsets.only(bottom: 7),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 9, vertical: 5),
                        decoration: BoxDecoration(
                          color: palette.background.withValues(alpha: 0.65),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: hairline),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              msg.attachmentType == 'image'
                                  ? CupertinoIcons.photo
                                  : (msg.attachmentType == 'video'
                                      ? CupertinoIcons.videocam_fill
                                      : CupertinoIcons.doc_text),
                              size: 13,
                              color: palette.secondaryText,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                msg.attachmentName!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: palette.primaryText,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    SelectableText(
                      msg.text,
                      style: TextStyle(
                        color: palette.primaryText,
                        fontSize: 15.5,
                        height: 1.45,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 3),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _actionIcon(
                    icon: CupertinoIcons.doc_on_doc,
                    color: palette.mutedText.withValues(alpha: 0.75),
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: msg.text));
                      SystemNoticeService.instance.show(
                        'Mesej disalin',
                        type: SystemNoticeType.info,
                      );
                    },
                  ),
                  _actionIcon(
                    icon: CupertinoIcons.pencil,
                    color: palette.mutedText.withValues(alpha: 0.75),
                    onTap: () => _editUserMessage(msg),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    // ChatGPT + iOS editorial borderless AI response
    final cleanBadge = (msg.modelBadge ?? '')
        .replaceAll('local_on_device · ', '')
        .replaceAll(' · 🌐 Web', ' · Web');

    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AiRichMessageRenderer(
            text: msg.text,
            palette: palette,
            onOpenUrl: _openExternalUrl,
            onSubmitPoll: (voteText) => _sendMessage(voteText),
            baseStyle: TextStyle(
              color: palette.primaryText,
              fontSize: 15.5,
              height: 1.54,
            ),
          ),
          if (msg.mediaCards.isNotEmpty)
            AiRichMediaStrip(
              cards: msg.mediaCards,
              isDark: palette.isDark,
              textColor: palette.primaryText,
              secondaryText: palette.secondaryText,
              accentColor: palette.primaryAccent,
              onOpenUrl: _openExternalUrl,
              onPlayMusic: (card) async {
                CloudState? cs;
                try {
                  cs = context.read<CloudState>();
                } catch (_) {}
                if (card.fileId != null && card.fileId!.isNotEmpty) {
                  final ok = await CloudexAiAppAgent.instance
                      .playMusicCardById(card.fileId!, cloudState: cs);
                  if (ok) {
                    SystemNoticeService.instance.show('Lagu dimainkan');
                    return;
                  }
                }
                if (card.url.isNotEmpty) {
                  await _openExternalUrl(card.url);
                } else {
                  SystemNoticeService.instance.show('Lagu tiada');
                }
              },
              onOpenFile: (card) async {
                if (card.url.isNotEmpty) {
                  await _openExternalUrl(card.url);
                } else {
                  SystemNoticeService.instance.show('Fail di Cloud Storage');
                }
              },
            ),
          if (msg.webSources.isNotEmpty) ...[
            const SizedBox(height: 12),
            SizedBox(
              height: 54,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: msg.webSources.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (_, idx) {
                  final src = msg.webSources[idx];
                  return InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => _openExternalUrl(src.url),
                    child: Container(
                      width: 196,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 11, vertical: 8),
                      decoration: BoxDecoration(
                        color: subtleSurface,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: hairline),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            src.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: palette.primaryText,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '[${src.index}] ${src.domain}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: palette.mutedText,
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
          if (msg.modelBadge != null) ...[
            if (AiWebBuilderService.extractHtmlFromReply(msg.text) != null ||
                AiApkFactoryService.extractFlutterProjectFromReply(msg.text) !=
                    null) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  if (AiWebBuilderService.extractHtmlFromReply(msg.text) !=
                      null)
                    GestureDetector(
                      onTap: () async {
                        final html =
                            AiWebBuilderService.extractHtmlFromReply(msg.text);
                        if (html == null) return;
                        SystemNoticeService.instance.show('Menyiar web app...');
                        final app = await AiWebBuilderService.instance
                            .deployLiveWebApp(html: html);
                        if (app != null) {
                          SystemNoticeService.instance
                              .show('Live: ${app.slug}');
                          await _openExternalUrl(app.url);
                        } else {
                          SystemNoticeService.instance
                              .show('Gagal deploy web');
                        }
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: palette.primaryAccent.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: palette.primaryAccent.withValues(alpha: 0.45),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(CupertinoIcons.globe,
                                size: 12, color: palette.primaryAccent),
                            const SizedBox(width: 5),
                            Text(
                              'Deploy Live',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: palette.primaryAccent,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  GestureDetector(
                    onTap: () => _launchApkFactoryBuild(msg.text),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF059669).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color:
                              const Color(0xFF059669).withValues(alpha: 0.45),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(CupertinoIcons.cube_box_fill,
                              size: 12, color: Color(0xFF059669)),
                          const SizedBox(width: 5),
                          Text(
                            AiApkFactoryService.extractFlutterProjectFromReply(
                                        msg.text) !=
                                    null
                                ? 'Bina Flutter APK'
                                : 'Bina APK (Cloud)',
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF059669),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 10),
            Row(
              children: [
                _actionIcon(
                  icon: _speakingMsgId == msg.id
                      ? CupertinoIcons.speaker_2_fill
                      : CupertinoIcons.speaker_2,
                  color: _speakingMsgId == msg.id
                      ? palette.primaryText
                      : palette.mutedText,
                  onTap: () => _toggleSpeakMessage(msg),
                ),
                _actionIcon(
                  icon: CupertinoIcons.doc_on_doc,
                  color: palette.mutedText,
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: msg.text));
                    SystemNoticeService.instance.show(
                      'Disalin',
                      type: SystemNoticeType.info,
                    );
                  },
                ),
                _actionIcon(
                  icon: CupertinoIcons.arrow_counterclockwise,
                  color: palette.mutedText,
                  onTap: () => _regenerateAiMessage(msg),
                ),
                _actionIcon(
                  icon: CupertinoIcons.doc_richtext,
                  color: palette.mutedText,
                  onTap: () => AiCanvasSheet.show(
                    context,
                    content: msg.text,
                    title: 'AI Canvas',
                    onOpenUrl: _openExternalUrl,
                  ),
                ),
                _actionIcon(
                  icon: msg.feedback == 1
                      ? CupertinoIcons.hand_thumbsup_fill
                      : CupertinoIcons.hand_thumbsup,
                  color: msg.feedback == 1
                      ? palette.primaryText
                      : palette.mutedText,
                  onTap: () => _handleMessageFeedback(msg, true),
                ),
                _actionIcon(
                  icon: msg.feedback == -1
                      ? CupertinoIcons.hand_thumbsdown_fill
                      : CupertinoIcons.hand_thumbsdown,
                  color: msg.feedback == -1
                      ? const Color(0xFFFF453A)
                      : palette.mutedText,
                  onTap: () => _handleMessageFeedback(msg, false),
                ),
                _actionIcon(
                  icon: CupertinoIcons.pencil,
                  color: palette.mutedText,
                  onTap: () => _openTeachCorrectionDialog(msg),
                ),
                _actionIcon(
                  icon: CupertinoIcons.pin,
                  color: palette.mutedText,
                  onTap: () async {
                    await _hub.addSharedMemory(
                      topic: 'CloudeX AI Chat',
                      content: msg.text.length > 220
                          ? '${msg.text.substring(0, 220)}...'
                          : msg.text,
                      pinned: false,
                    );
                    SystemNoticeService.instance.show(
                      'Disimpan ke Memori AI',
                      type: SystemNoticeType.success,
                    );
                  },
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    msg.fromCache
                        ? 'Cache · 0ms'
                        : '$cleanBadge${msg.latencyMs != null ? ' · ${(msg.latencyMs! / 1000).toStringAsFixed(1)}s' : ''}',
                    textAlign: TextAlign.end,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: palette.mutedText,
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  void _stopGeneration() {
    if (!_sending) return;
    HapticFeedback.lightImpact();
    _conversationGen++;
    final partial = _streamingReplyText.trim();
    setState(() {
      if (partial.isNotEmpty) {
        _messages.add(_AiChatMessage(
          id: 'a_${DateTime.now().microsecondsSinceEpoch}',
          isUser: false,
          text: partial,
          modelBadge: '$_engineShortLabel · Dihentikan',
          createdAt: DateTime.now(),
        ));
      }
      _sending = false;
      _webSearchStatus = null;
      _streamingReplyText = '';
    });
    if (partial.isNotEmpty) {
      unawaited(_saveHistory());
    }
    SystemNoticeService.instance.show(
      'Penjanaan dihentikan',
      type: SystemNoticeType.info,
    );
  }

  Future<void> _editUserMessage(_AiChatMessage msg) async {
    if (_sending) _stopGeneration();
    final ctrl = TextEditingController(text: msg.text);
    final edited = await showCupertinoDialog<String>(
      context: context,
      builder: (dCtx) => CupertinoAlertDialog(
        title: const Text('Sunting Mesej'),
        content: Padding(
          padding: const EdgeInsets.only(top: 10),
          child: CupertinoTextField(
            controller: ctrl,
            autofocus: true,
            minLines: 2,
            maxLines: 6,
            placeholder: 'Taip mesej yang disunting...',
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(dCtx),
            child: const Text('Batal'),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(dCtx, ctrl.text.trim()),
            child: const Text('Hantar Semula'),
          ),
        ],
      ),
    );
    if (edited == null || edited.isEmpty || !mounted) return;
    final idx = _messages.indexWhere((m) => m.id == msg.id);
    if (idx < 0) return;
    setState(() {
      _messages.removeRange(idx, _messages.length);
    });
    await _saveHistory();
    await _sendMessage(edited);
  }

  Future<void> _regenerateAiMessage(_AiChatMessage msg) async {
    if (_sending) return;
    final idx = _messages.indexWhere((m) => m.id == msg.id);
    if (idx <= 0) return;
    // Find the preceding user message
    int userIdx = -1;
    for (int i = idx - 1; i >= 0; i--) {
      if (_messages[i].isUser) {
        userIdx = i;
        break;
      }
    }
    if (userIdx < 0) return;
    final promptText = _messages[userIdx].text;
    setState(() {
      _messages.removeRange(userIdx, _messages.length);
    });
    await _saveHistory();
    await _sendMessage(promptText);
  }

  Future<void> _launchApkFactoryBuild(String replyText,
      {String? tokenOverride}) async {
    final flutterPayload =
        AiApkFactoryService.extractFlutterProjectFromReply(replyText);
    final html = AiWebBuilderService.extractHtmlFromReply(replyText);
    if (flutterPayload == null && html == null) return;

    final mode = flutterPayload != null ? 'flutter' : 'web';
    final appName = flutterPayload?.appName ?? 'CloudeX Mini App';
    SystemNoticeService.instance.show(
      mode == 'flutter'
          ? 'Menghantar projek Flutter ke Cloud APK Factory...'
          : 'Menghantar Web App ke Cloud APK Factory...',
    );

    final res = await AiApkFactoryService.instance.triggerBuild(
      mode: mode,
      appName: appName,
      html: html,
      files: flutterPayload?.files,
      githubTokenOverride: tokenOverride,
    );

    if (!mounted) return;
    if (res.needsToken) {
      final ctrl = TextEditingController(
        text: await AiApkFactoryService.instance.getSavedGithubToken(),
      );
      if (!mounted) return;
      final saved = await showCupertinoDialog<String>(
        context: context,
        builder: (dCtx) => CupertinoAlertDialog(
          title: const Text('GitHub Token Diperlukan'),
          content: Column(
            children: [
              const SizedBox(height: 6),
              const Text(
                'Masukkan GitHub Personal Access Token (scope: repo & workflow) sekali sahaja untuk aktifkan Cloud APK Factory.',
                style: TextStyle(fontSize: 12.5),
              ),
              const SizedBox(height: 10),
              CupertinoTextField(
                controller: ctrl,
                placeholder: 'ghp_...',
                obscureText: true,
              ),
            ],
          ),
          actions: [
            CupertinoDialogAction(
              onPressed: () => Navigator.pop(dCtx),
              child: const Text('Batal'),
            ),
            CupertinoDialogAction(
              isDefaultAction: true,
              onPressed: () => Navigator.pop(dCtx, ctrl.text.trim()),
              child: const Text('Simpan & Bina'),
            ),
          ],
        ),
      );
      if (saved != null && saved.isNotEmpty) {
        await AiApkFactoryService.instance.saveGithubToken(saved);
        await _launchApkFactoryBuild(replyText, tokenOverride: saved);
      }
      return;
    }

    if (res.job == null) {
      SystemNoticeService.instance.show(
        res.error ?? 'Gagal memulakan binaan APK',
        type: SystemNoticeType.error,
      );
      return;
    }

    final job = res.job!;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _ApkBuildStatusSheet(
        job: job,
        onOpenUrl: _openExternalUrl,
      ),
    );
  }

  Widget _actionIcon({
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Icon(icon, size: 15, color: color),
      ),
    );
  }

  String _findPrecedingUserPrompt(String aiMsgId) {
    final idx = _messages.indexWhere((m) => m.id == aiMsgId);
    if (idx <= 0) return '';
    for (int i = idx - 1; i >= 0; i--) {
      if (_messages[i].isUser) {
        return _messages[i].text.trim();
      }
    }
    return '';
  }

  Future<void> _openTeachCorrectionDialog(_AiChatMessage msg) async {
    final userPrompt = _findPrecedingUserPrompt(msg.id);
    final promptCtrl = TextEditingController(text: userPrompt);
    final answerCtrl = TextEditingController(text: msg.text);

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Ajar / Betulkan AI'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Tulis jawapan sebenar untuk disimpan ke Memori Latihan AI (chat asal kekal tidak diubah). AI akan belajar & ikut contoh ini untuk jawapan akan datang.',
                style: TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: promptCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Soalan User',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: answerCtrl,
                maxLines: 4,
                decoration: const InputDecoration(
                  labelText: 'Jawapan Betul (Simpan ke Memori)',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Simpan ke Memori'),
          ),
        ],
      ),
    );

    final q = promptCtrl.text.trim();
    final a = answerCtrl.text.trim();
    promptCtrl.dispose();
    answerCtrl.dispose();

    if (saved == true && q.isNotEmpty && a.isNotEmpty) {
      await _hub.teachAiExample(
        prompt: q,
        idealResponse: a,
        source: 'correction',
      );
      await AiRecursiveSelfImprovementService.instance.learnFromCorrection(
        userPrompt: q,
        badReply: msg.text,
        idealReply: a,
      );
      SystemNoticeService.instance.show(
        'Disimpan & RSI berevolusi',
        type: SystemNoticeType.success,
      );
    }
  }

  Future<void> _handleMessageFeedback(
    _AiChatMessage msg,
    bool isPositive,
  ) async {
    final targetVal = isPositive ? 1 : -1;
    if (msg.feedback == targetVal) return;

    final badge = msg.modelBadge ?? '';
    final parts = badge.split(' · ');
    final providerId = parts.isNotEmpty ? parts.first.trim() : 'unknown';
    final modelId = parts.length > 1 ? parts[1].trim() : 'unknown';

    final idx = _messages.indexWhere((m) => m.id == msg.id);
    if (idx >= 0 && mounted) {
      setState(() {
        _messages[idx] = _messages[idx].copyWith(feedback: targetVal);
      });
      unawaited(_saveHistory());
    }

    await _hub.recordAiFeedback(
      providerId: providerId,
      modelId: modelId,
      isPositive: isPositive,
    );
    unawaited(
      AiRecursiveSelfImprovementService.instance.recordUserFeedback(
        positive: isPositive,
      ),
    );
    // Auto-capture 👍 replies into the user's training dataset
    if (isPositive) {
      final userPrompt = _findPrecedingUserPrompt(msg.id);
      if (userPrompt.isNotEmpty && msg.text.trim().isNotEmpty) {
        await _hub.teachAiExample(
          prompt: userPrompt,
          idealResponse: msg.text.trim(),
          source: 'thumbs_up',
        );
      }
    }
    SystemNoticeService.instance.show(
      isPositive ? 'AI & RSI belajar 👍' : 'AI & RSI catat 👎',
      type: SystemNoticeType.info,
    );
  }
}

class _ApkBuildStatusSheet extends StatefulWidget {
  final AiApkBuildJob job;
  final Future<void> Function(String url) onOpenUrl;

  const _ApkBuildStatusSheet({
    required this.job,
    required this.onOpenUrl,
  });

  @override
  State<_ApkBuildStatusSheet> createState() => _ApkBuildStatusSheetState();
}

class _ApkBuildStatusSheetState extends State<_ApkBuildStatusSheet> {
  Timer? _timer;
  AiApkBuildStatus? _status;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _poll();
    _timer = Timer.periodic(const Duration(seconds: 8), (_) => _poll());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _poll() async {
    if (_checking) return;
    _checking = true;
    final st = await AiApkFactoryService.instance.checkStatus(widget.job);
    _checking = false;
    if (!mounted) return;
    setState(() => _status = st);
    if (st.releaseReady || st.conclusion == 'failure') {
      _timer?.cancel();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF16171B) : Colors.white;
    final textPrimary = isDark ? Colors.white : const Color(0xFF111827);
    final textMuted =
        isDark ? Colors.white.withValues(alpha: 0.65) : const Color(0xFF6B7280);
    final st = _status;
    final ready = st?.releaseReady == true;
    final failed = st?.conclusion == 'failure';

    return SafeArea(
      child: Container(
        margin: const EdgeInsets.all(12),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  ready
                      ? CupertinoIcons.checkmark_seal_fill
                      : (failed
                          ? CupertinoIcons.xmark_circle_fill
                          : CupertinoIcons.cube_box_fill),
                  color: ready
                      ? const Color(0xFF059669)
                      : (failed
                          ? const Color(0xFFDC2626)
                          : const Color(0xFF2563EB)),
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Cloud APK Factory · ${widget.job.appName}',
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      color: textPrimary,
                    ),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: () => Navigator.pop(context),
                  icon: Icon(CupertinoIcons.xmark, size: 16, color: textMuted),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Mod: ${widget.job.mode == 'flutter' ? 'Flutter Penuh (3–6 min)' : 'Web-to-APK Pantas (1–2 min)'} · ${widget.job.packageId}',
              style: TextStyle(fontSize: 12.5, color: textMuted),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                if (!ready && !failed) ...[
                  const SizedBox(
                    width: 15,
                    height: 15,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Text(
                    ready
                        ? 'APK siap dibina! Tekan butang di bawah untuk muat turun & pasang.'
                        : (failed
                            ? 'Binaan gagal di GitHub Actions. Buka log untuk semak ralat.'
                            : 'Status Cloud: ${st?.status ?? 'queued'}...'),
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      color: textPrimary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => widget.onOpenUrl(
                      st?.runUrl.isNotEmpty == true
                          ? st!.runUrl
                          : widget.job.actionsUrl,
                    ),
                    child: const Text('Lihat Log Cloud'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: ready
                        ? () => widget.onOpenUrl(
                              st?.apkUrl.isNotEmpty == true
                                  ? st!.apkUrl
                                  : widget.job.expectedApkUrl,
                            )
                        : _poll,
                    child: Text(ready ? 'Muat Turun APK' : 'Semak Status'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

