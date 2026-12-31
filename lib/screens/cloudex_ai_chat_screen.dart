import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:cloudex_ai_core/cloudex_ai_core.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_to_text.dart';
import '../services/ai_web_search_service.dart';
import '../services/cloud_state.dart';
import '../services/cloudex_ai_app_agent.dart';
import '../services/cloudex_ai_hub.dart';
import '../services/local_document_text_extractor.dart';
import '../services/system_notice_service.dart';
import '../theme/app_tokens.dart';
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
        createdAt: DateTime.tryParse((j['createdAt'] ?? '').toString()) ??
            DateTime.now(),
      );
}

class _PendingAttachment {
  final String name;
  final String path;
  final String mimeType;
  final String kind; // image | document | text_file
  final String? textContent;
  final String? base64Data;

  const _PendingAttachment({
    required this.name,
    required this.path,
    required this.mimeType,
    required this.kind,
    this.textContent,
    this.base64Data,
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
  static const _historyPrefsKey = 'cloudex_ai_chat_history_v1';

  final CloudexAiHub _hub = CloudexAiHub.instance;
  final TextEditingController _inputCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  final SpeechToText _stt = SpeechToText();
  final FlutterTts _tts = FlutterTts();

  static const MethodChannel _urlLauncherChannel =
      MethodChannel('com.bytex.cloudex/audio_player');

  final List<_AiChatMessage> _messages = [];
  _AiChatRouteMode _routeMode = _AiChatRouteMode.auto;
  AiWebSearchMode _webMode = AiWebSearchMode.auto;
  _PendingAttachment? _pendingAttachment;
  bool _sending = false;
  bool _listening = false;
  bool _voiceLiveMode = false;
  String? _speakingMsgId;
  String? _webSearchStatus;
  String _streamingReplyText = '';
  StreamSubscription<Map<String, dynamic>>? _localStreamSub;

  static const _quickTools = <({String label, String prefix})>[
    (label: '🌐 Cari Web', prefix: 'Cari di internet info terkini tentang: '),
    (label: '📝 Ringkas', prefix: 'Ringkaskan teks/fail ini secara padat: '),
    (label: '🌐 Terjemah', prefix: 'Terjemahkan ke Bahasa Melayu Malaysia yang natural: '),
    (label: '✅ Jadi Task', prefix: 'Buat task daripada ini: '),
    (label: '🎓 Buat Kuiz', prefix: 'Cipta 3 soalan kuiz ringkas beserta jawapan tentang: '),
    (label: '💻 Semak Kod', prefix: 'Semak & baiki kod ini: '),
    (label: '✉️ Draf', prefix: 'Tulis draf mesej sopan dalam BM Malaysia untuk: '),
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
    'Hai! Kenalkan diri kau dan model apa yang aktif sekarang.',
    'Susun jadual produktif untuk hari ini secara ringkas.',
    'Tulis contoh fungsi Flutter yang bersih untuk simpan data.',
    'Terjemahkan: "CloudeX helps me organize files, chat, and tasks in one place." ke BM.',
  ];

  @override
  void initState() {
    super.initState();
    _hub.ensureInitialized();
    _loadHistory();
    _localStreamSub = _hub.localLlmTokenStream.listen((event) {
      if (!mounted || !_sending) return;
      final type = (event['type'] ?? '').toString();
      if (type == 'chunk') {
        final chunk = (event['text'] ?? '').toString();
        if (chunk.isNotEmpty) {
          setState(() => _streamingReplyText += chunk);
          _scrollToBottom();
        }
      }
    });
    _tts.setCompletionHandler(() {
      if (!mounted) return;
      setState(() => _speakingMsgId = null);
      if (_voiceLiveMode && !_sending && !_listening) {
        Future.delayed(const Duration(milliseconds: 350), () {
          if (mounted && _voiceLiveMode && !_sending && !_listening) {
            _toggleVoiceInput();
          }
        });
      }
    });
  }

  @override
  void dispose() {
    _localStreamSub?.cancel();
    _stt.stop();
    _tts.stop();
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _toggleVoiceLiveMode() async {
    if (_voiceLiveMode) {
      await _stt.stop();
      await _tts.stop();
      if (mounted) {
        setState(() {
          _voiceLiveMode = false;
          _listening = false;
          _speakingMsgId = null;
        });
      }
      SystemNoticeService.instance.show(
        'Mod Suara Live tamat',
        type: SystemNoticeType.info,
      );
      return;
    }
    setState(() => _voiceLiveMode = true);
    SystemNoticeService.instance.show(
      'Mod Suara Live aktif',
      type: SystemNoticeType.success,
    );
    await _toggleVoiceInput();
  }

  Future<void> _toggleVoiceInput() async {
    if (_listening) {
      await _stt.stop();
      if (mounted) setState(() => _listening = false);
      return;
    }
    try {
      await _tts.stop();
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
        if (_voiceLiveMode && mounted) {
          setState(() => _voiceLiveMode = false);
        }
        SystemNoticeService.instance.show(
          'Mikrofon tidak tersedia',
          type: SystemNoticeType.warning,
        );
        return;
      }
      if (mounted) setState(() => _listening = true);
      await _stt.listen(
        localeId: 'ms_MY',
        onResult: (res) {
          if (!mounted) return;
          _inputCtrl.value = TextEditingValue(
            text: res.recognizedWords,
            selection: TextSelection.collapsed(
              offset: res.recognizedWords.length,
            ),
          );
          if (_voiceLiveMode &&
              res.finalResult &&
              res.recognizedWords.trim().isNotEmpty &&
              !_sending) {
            _sendMessage(res.recognizedWords.trim());
          }
        },
      );
    } catch (_) {
      if (mounted) setState(() => _listening = false);
    }
  }

  Future<void> _toggleSpeakMessage(_AiChatMessage msg) async {
    if (_speakingMsgId == msg.id) {
      await _tts.stop();
      if (mounted) setState(() => _speakingMsgId = null);
      return;
    }
    try {
      await _tts.stop();
      await _tts.setLanguage('ms-MY');
      await _tts.setSpeechRate(0.52);
      if (mounted) setState(() => _speakingMsgId = msg.id);
      await _tts.speak(msg.text);
    } catch (_) {
      if (mounted) setState(() => _speakingMsgId = null);
    }
  }

  Future<void> _loadHistory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_historyPrefsKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          if (mounted) {
            setState(() {
              _messages
                ..clear()
                ..addAll(decoded
                    .whereType<Map>()
                    .map((m) => _AiChatMessage.fromJson(
                        Map<String, dynamic>.from(m))));
            });
          }
        }
      }
    } catch (_) {}
  }

  Future<void> _saveHistory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final trimmed = _messages.length > 60
          ? _messages.sublist(_messages.length - 60)
          : _messages;
      await prefs.setString(
        _historyPrefsKey,
        jsonEncode(trimmed.map((m) => m.toJson()).toList()),
      );
    } catch (_) {}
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
      final bytes = await ioFile.readAsBytes();

      // Limit attachment size to 8MB for safety
      if (bytes.length > 8 * 1024 * 1024) {
        SystemNoticeService.instance.show(
          'Fail terlalu besar (maksimum 8 MB untuk analisis AI).',
          type: SystemNoticeType.warning,
        );
        return;
      }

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
        // If PDF is a scanned image-only PDF (0 embedded text), run 100% offline Android OCR!
        if (isPdf && extracted.isEmpty) {
          SystemNoticeService.instance.show(
            'Imbas teks PDF (OCR)...',
            type: SystemNoticeType.info,
          );
          extracted = await _hub.ocrPdfOffline(path, maxPages: 3);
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

  Future<void> _sendMessage([String? presetText]) async {
    if (_sending) return;
    final rawText = (presetText ?? _inputCtrl.text).trim();
    final att = _pendingAttachment;
    if (rawText.isEmpty && att == null) return;

    // In Local-Only Offline mode:
    // - Multimodal `.litertlm` vision models (LFM3-VL, Gemma 3/4) can see ANY photo directly!
    // - Text-only local models use offline OCR for images & scanned PDFs, plus native parser for DOCX/DOC/PPTX/XLSX/PDF/TXT.
    final canUseLocalVision =
        att != null && att.kind == 'image' && _hub.activeLocalModelSupportsVision;
    if (_routeMode == _AiChatRouteMode.localOnly &&
        att != null &&
        !canUseLocalVision &&
        (att.textContent ?? '').trim().isEmpty) {
      SystemNoticeService.instance.show(
        att.kind == 'image'
            ? 'Guna model Vision/Cloud'
            : 'PDF tiada teks. Guna Cloud AI',
        type: SystemNoticeType.warning,
      );
      return;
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

      final isLocalMode = _routeMode == _AiChatRouteMode.localOnly;

      String promptBody = userMsg.text;
      final hasExtractedText =
          att != null && (att.textContent ?? '').trim().isNotEmpty;
      if (hasExtractedText) {
        final maxChars = isLocalMode ? 1800 : 14000;
        final rawDoc = att.textContent!.trim();
        final snippet = rawDoc.length > maxChars
            ? '${rawDoc.substring(0, maxChars)}\n...[truncated]'
            : rawDoc;
        promptBody =
            '${userMsg.text}\n\n--- Fail: ${att.name} ---\n$snippet\n--- Tamat Fail ---';
      }

      // Build clean structured multi-turn history so BOTH Cloud AI and Local AI
      // remember the conversation — deduplicating identical repeated assistant
      // lines so small local models never lock into a parrot loop!
      final maxTurns = isLocalMode ? 4 : 8;
      final maxTurnChars = isLocalMode ? 200 : 600;
      final historyTurns = <Map<String, String>>[];
      if (_messages.length > 1) {
        final slice = _messages
            .sublist(
              (_messages.length - 1 - maxTurns).clamp(0, _messages.length - 1),
              _messages.length - 1,
            )
            .where((m) =>
                m.modelBadge != 'Error' &&
                !m.text.contains(r'\n\n\n') &&
                m.text.trim().isNotEmpty);
        String? lastAssistantText;
        for (final m in slice) {
          final clean = m.text.trim().length > maxTurnChars
              ? '${m.text.trim().substring(0, maxTurnChars)}...'
              : m.text.trim();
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

      // For Cloud AI adapters that take a single prompt string, include compact transcript
      if (!isLocalMode && historyTurns.isNotEmpty) {
        final recent = historyTurns
            .map((t) =>
                '${t['role'] == 'user' ? "User" : "Assistant"}: ${t['text']}')
            .join('\n');
        promptBody =
            'Recent conversation:\n$recent\n\nCurrent message:\n$promptBody';
      }

      // Inject live CloudeX Full-App Context when user asks about Cloud, Task, Learn, Music, Chat, or Settings
      CloudState? cloudState;
      try {
        cloudState = context.read<CloudState>();
      } catch (_) {}
      final liveAppCtx = await CloudexAiAppAgent.instance.buildLiveAppContext(
        userPrompt: userMsg.text,
        cloudState: cloudState,
        compact: isLocalMode,
      );
      if (liveAppCtx.isNotEmpty) {
        promptBody = '$liveAppCtx\n\n$promptBody';
      }

      // Advanced Multi-Source Web Search & Live Webpage Reader (works for BOTH Local AI & Cloud AI!)
      List<AiWebSource> usedWebSources = const [];
      final shouldSearchWeb = _webMode == AiWebSearchMode.deepResearch ||
          (_webMode == AiWebSearchMode.auto &&
              AiWebSearchService.shouldAutoSearch(userMsg.text));
      if (shouldSearchWeb) {
        final isDeep = _webMode == AiWebSearchMode.deepResearch;
        if (mounted) {
          setState(() {
            _webSearchStatus = isDeep
                ? 'Deep Research: membaca halaman web...'
                : 'Mencari di web (Bing · DuckDuckGo · Berita)...';
          });
        }
        final webResult = await AiWebSearchService.instance.search(
          prompt: userMsg.text,
          deep: isDeep,
          maxResults: isDeep ? 5 : 4,
        );
        if (mounted) {
          setState(() => _webSearchStatus = null);
        }
        if (webResult != null && webResult.sources.isNotEmpty) {
          usedWebSources = webResult.sources;
          final webCtx = webResult.buildContextForAi(compact: isLocalMode);
          if (webCtx.isNotEmpty) {
            promptBody = '$webCtx\n\n$promptBody';
          }
        }
      }

      // Only attach raw binary base64 (image / scanned PDF) when NOT using Local AI text extraction
      final sendBinaryAttachment =
          !isLocalMode && att != null && att.base64Data != null;
      final localVisionPath =
          att != null && att.kind == 'image' ? att.path : null;
      final attachments = <AiAttachment>[
        if (sendBinaryAttachment)
          AiAttachment(
            mimeType: att.mimeType,
            base64Data: att.base64Data!,
            filename: att.name,
          ),
      ];

      final taskType = (sendBinaryAttachment || canUseLocalVision) &&
              att.kind == 'image'
          ? AiTaskType.analyzeImage
          : (sendBinaryAttachment && att.kind == 'document'
              ? AiTaskType.analyzeDocument
              : AiTaskType.generateText);

      final req = AiRequest(
        productId: 'cloudhat_ai',
        taskId: 'ai_chat',
        taskType: taskType,
        systemPrompt: isLocalMode
            ? 'Kau ialah CloudeX AI, pembantu mesra dan santai dalam Bahasa Melayu Malaysia (guna "aku/kau" atau "saya/awak", elak Bahasa Indonesia). Balas secara natural, ringkas dan membantu. Jika ada Hasil Carian Internet Terkini di atas, jawab berdasarkan fakta terkini itu dan sebut nombor sumber [1], [2].'
            : 'You are CloudeX AI with full access to the CloudeX ecosystem (Cloud Storage, Task, eLearning, Music Studio, Chat, Settings) and Live Web Search. Reply naturally, clearly, and concisely in the same language as the user. When replying in Malay, strictly use natural Malaysian Malay ("boleh, tak, nak, awak/kau, perlukan, macam mana"), NEVER Indonesian ("bisa, Anda, membutuhkan, berbicara, nggak, gimana"). When Live Web Search results are provided, ground your answer in them and cite sources like [1], [2]. Do not invent files, tasks, or data that are not in context. If asked to create a task or control Music Studio, you may append [[CX_ACTION:create_task|Title]], [[CX_ACTION:music_pause]], [[CX_ACTION:music_resume]], [[CX_ACTION:music_next]], or [[CX_ACTION:music_prev]].',
        prompt: promptBody,
        conversationHistory: historyTurns,
        attachments: attachments,
        localImagePath: localVisionPath,
        requiredModalities: {
          AiModality.text,
          if (sendBinaryAttachment && att.kind == 'image') AiModality.image,
          if (sendBinaryAttachment && att.kind == 'document')
            AiModality.document,
        },
        preferredProviderId:
            isLocalMode ? 'local_on_device' : null,
        localOnlyPrivacy: isLocalMode,
        allowedProviderIds: _routeMode == _AiChatRouteMode.cloudOnly
            ? const {
                'gemini',
                'cloudflare_ai',
                'openai',
                'anthropic',
                'groq',
                'openrouter',
                'custom_openai',
              }
            : null,
        maxOutputTokens: isLocalMode ? 320 : 1024,
        temperature: isLocalMode ? 0.65 : 0.45,
      );

      final res = await _hub.core.execute(req);
      final actions = await CloudexAiAppAgent.instance
          .executeDirectOrTaggedActions(
        userPrompt: userMsg.text,
        aiReply: res.text,
        threadId: 'cloudex_ai_chat',
        senderName: 'CloudeX AI',
      );
      final cleanReply = CloudexAiAppAgent.stripActionTags(res.text);
      final finalReplyText = actions.isEmpty
          ? cleanReply
          : '$cleanReply\n\n${actions.join('\n')}';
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
      final aiMsg = _AiChatMessage(
        id: 'a_${DateTime.now().microsecondsSinceEpoch}',
        isUser: false,
        text: finalReplyText,
        modelBadge: usedWebSources.isNotEmpty
            ? '${res.providerId} · $displayModel · 🌐 Web'
            : '${res.providerId} · $displayModel',
        latencyMs: res.latencyMs,
        fromCache: fromCache,
        webSources: usedWebSources,
        createdAt: DateTime.now(),
      );

      if (mounted) {
        setState(() {
          _messages.add(aiMsg);
          _sending = false;
          _webSearchStatus = null;
          _streamingReplyText = '';
        });
        _scrollToBottom();
        await _saveHistory();
        if (_voiceLiveMode) {
          unawaited(_toggleSpeakMessage(aiMsg));
        }
      }
    } catch (e) {
      if (mounted) {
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
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final accent = palette.primaryAccent;
    const localColor = Color(0xFF10B981);

    return Scaffold(
      backgroundColor: palette.background,
      appBar: AppBar(
        backgroundColor: palette.background,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [accent, localColor],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(11),
              ),
              child: const Icon(
                CupertinoIcons.sparkles,
                color: Colors.white,
                size: 18,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'CloudeX AI',
                    style: TextStyle(
                      color: palette.primaryText,
                      fontWeight: FontWeight.w800,
                      fontSize: 16.5,
                    ),
                  ),
                  Text(
                    'Shared Brain · Cloud & Offline Local AI',
                    style: TextStyle(
                      color: palette.mutedText,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: _voiceLiveMode
                ? 'Hentikan Mod Suara Live'
                : 'Mod Suara Live (Hands-Free)',
            icon: Icon(
              _voiceLiveMode
                  ? CupertinoIcons.waveform_circle_fill
                  : CupertinoIcons.waveform_circle,
              color: _voiceLiveMode ? localColor : palette.primaryText,
              size: 22,
            ),
            onPressed: _toggleVoiceLiveMode,
          ),
          IconButton(
            tooltip: 'AI Core Settings',
            icon: Icon(CupertinoIcons.slider_horizontal_3,
                color: palette.primaryText, size: 20),
            onPressed: () => Navigator.push(
              context,
              CupertinoPageRoute(builder: (_) => const AiCoreSettingsScreen()),
            ),
          ),
          if (_messages.isNotEmpty)
            IconButton(
              tooltip: 'Kosongkan Chat',
              icon: Icon(CupertinoIcons.trash,
                  color: palette.mutedText, size: 19),
              onPressed: () async {
                setState(() => _messages.clear());
                await _saveHistory();
              },
            ),
        ],
      ),
      body: Column(
        children: [
          // Mode selector bar
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(14, 2, 14, 8),
            child: Row(
              children: [
                _modePill(
                  palette,
                  label: '✨ Auto (Smart)',
                  selected: _routeMode == _AiChatRouteMode.auto,
                  color: accent,
                  onTap: () => setState(() => _routeMode = _AiChatRouteMode.auto),
                ),
                const SizedBox(width: 8),
                _modePill(
                  palette,
                  label: '📱 Local AI (Offline)',
                  selected: _routeMode == _AiChatRouteMode.localOnly,
                  color: localColor,
                  onTap: () =>
                      setState(() => _routeMode = _AiChatRouteMode.localOnly),
                ),
                const SizedBox(width: 8),
                _modePill(
                  palette,
                  label: '☁️ Cloud AI (Gambar & PDF)',
                  selected: _routeMode == _AiChatRouteMode.cloudOnly,
                  color: const Color(0xFF6366F1),
                  onTap: () =>
                      setState(() => _routeMode = _AiChatRouteMode.cloudOnly),
                ),
                const SizedBox(width: 8),
                _modePill(
                  palette,
                  label: switch (_webMode) {
                    AiWebSearchMode.auto => '🌐 Web: Auto',
                    AiWebSearchMode.deepResearch => '🔎 Deep Research',
                    AiWebSearchMode.offline => '📴 Web: Off',
                  },
                  selected: _webMode != AiWebSearchMode.offline,
                  color: _webMode == AiWebSearchMode.deepResearch
                      ? const Color(0xFFF59E0B)
                      : const Color(0xFF0EA5E9),
                  onTap: _cycleWebMode,
                ),
              ],
            ),
          ),
          Divider(height: 1, color: palette.border),
          Expanded(
            child: _messages.isEmpty
                ? _buildEmptyState(palette, accent)
                : ListView.builder(
                    controller: _scrollCtrl,
                    padding: const EdgeInsets.fromLTRB(14, 14, 14, 20),
                    itemCount: _messages.length + (_sending ? 1 : 0),
                    itemBuilder: (_, idx) {
                      if (idx == _messages.length) {
                        final liveText = _streamingReplyText.trim();
                        return Align(
                          alignment: Alignment.centerLeft,
                          child: Container(
                            constraints: BoxConstraints(
                              maxWidth:
                                  MediaQuery.of(context).size.width * 0.84,
                            ),
                            margin: const EdgeInsets.only(top: 6),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 10),
                            decoration: BoxDecoration(
                              color: palette.secondarySurface,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: liveText.isNotEmpty
                                    ? localColor.withValues(alpha: 0.45)
                                    : palette.border,
                              ),
                            ),
                            child: liveText.isNotEmpty
                                ? Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '$liveText ▍',
                                        style: TextStyle(
                                          color: palette.primaryText,
                                          fontSize: 14,
                                          height: 1.42,
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const CupertinoActivityIndicator(
                                              radius: 6),
                                          const SizedBox(width: 6),
                                          Text(
                                            'Streaming live (offline)...',
                                            style: TextStyle(
                                              color: localColor,
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  )
                                : Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const CupertinoActivityIndicator(
                                          radius: 8),
                                      const SizedBox(width: 10),
                                      Flexible(
                                        child: Text(
                                          _webSearchStatus ??
                                              (_routeMode ==
                                                      _AiChatRouteMode.localOnly
                                                  ? 'Local AI sedang berfikir...'
                                                  : 'CloudeX AI sedang menjana jawapan...'),
                                          style: TextStyle(
                                            color: _webSearchStatus != null
                                                ? const Color(0xFF0EA5E9)
                                                : palette.secondaryText,
                                            fontSize: 12.5,
                                            fontWeight: _webSearchStatus != null
                                                ? FontWeight.w700
                                                : FontWeight.normal,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                          ),
                        );
                      }
                      return _buildBubble(palette, accent, _messages[idx]);
                    },
                  ),
          ),
          if (_pendingAttachment != null)
            Container(
              margin: const EdgeInsets.fromLTRB(14, 4, 14, 4),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: palette.secondarySurface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: accent.withValues(alpha: 0.45)),
              ),
              child: Row(
                children: [
                  Icon(
                    _pendingAttachment!.kind == 'image'
                        ? CupertinoIcons.photo_fill
                        : CupertinoIcons.doc_text_fill,
                    size: 16,
                    color: accent,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _pendingAttachment!.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.primaryText,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    constraints: const BoxConstraints(),
                    padding: EdgeInsets.zero,
                    icon: Icon(CupertinoIcons.xmark_circle_fill,
                        size: 18, color: palette.mutedText),
                    onPressed: () => setState(() => _pendingAttachment = null),
                  ),
                ],
              ),
            ),
          // 1-Tap Offline & Cloud Super-Tools bar
          SizedBox(
            height: 36,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
              itemCount: _quickTools.length,
              separatorBuilder: (_, __) => const SizedBox(width: 6),
              itemBuilder: (_, idx) {
                final tool = _quickTools[idx];
                return ActionChip(
                  visualDensity: VisualDensity.compact,
                  backgroundColor: palette.secondarySurface,
                  side: BorderSide(color: palette.border),
                  label: Text(
                    tool.label,
                    style: TextStyle(
                      color: palette.primaryText,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  onPressed: _sending
                      ? null
                      : () {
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
                        },
                );
              },
            ),
          ),
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
              decoration: BoxDecoration(
                color: palette.primarySurface,
                border: Border(top: BorderSide(color: palette.border)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  IconButton(
                    tooltip: 'Lampirkan PDF / Word / Gambar (OCR) / Kod',
                    icon: Icon(CupertinoIcons.plus_circle_fill,
                        color: accent, size: 28),
                    onPressed: _sending ? null : _pickAttachment,
                  ),
                  IconButton(
                    tooltip: _listening ? 'Henti rakaman suara' : 'Cakap dengan AI (Suara)',
                    icon: Icon(
                      _listening
                          ? CupertinoIcons.mic_circle_fill
                          : CupertinoIcons.mic_fill,
                      color: _listening
                          ? const Color(0xFFEF4444)
                          : palette.secondaryText,
                      size: 24,
                    ),
                    onPressed: _sending ? null : _toggleVoiceInput,
                  ),
                  Expanded(
                    child: TextField(
                      controller: _inputCtrl,
                      minLines: 1,
                      maxLines: 4,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _sendMessage(),
                      decoration: InputDecoration(
                        hintText: _listening
                            ? 'Sedang mendengar suara...'
                            : (_routeMode == _AiChatRouteMode.localOnly
                                ? 'Tanya Local AI (offline + OCR)...'
                                : 'Tanya CloudeX AI atau lampirkan fail/gambar...'),
                        hintStyle: TextStyle(
                          color: palette.mutedText,
                          fontSize: 13.5,
                        ),
                        isDense: true,
                        filled: true,
                        fillColor: palette.secondarySurface,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(20),
                          borderSide: BorderSide(color: palette.border),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(20),
                          borderSide: BorderSide(color: palette.border),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton.filled(
                    style: IconButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: _sending ? null : () => _sendMessage(),
                    icon: const Icon(CupertinoIcons.arrow_up, size: 18),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _modePill(
    AppPalette palette, {
    required String label,
    required bool selected,
    required Color color,
    required VoidCallback onTap,
  }) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      selectedColor: color,
      labelStyle: TextStyle(
        color: selected ? Colors.white : palette.primaryText,
        fontSize: 12,
        fontWeight: FontWeight.w700,
      ),
      onSelected: (_) => onTap(),
    );
  }

  Widget _buildEmptyState(AppPalette palette, Color accent) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 32, 20, 24),
      children: [
        Center(
          child: Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [accent, const Color(0xFF10B981)],
              ),
              borderRadius: BorderRadius.circular(18),
            ),
            child: const Icon(
              CupertinoIcons.sparkles,
              color: Colors.white,
              size: 30,
            ),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          'CloudeX AI Chat',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: palette.primaryText,
            fontSize: 19,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Uji AI Cloud API Key, Hosted Gateway, atau Local AI Offline terus di sini. Semua AI kongsi satu otak memori & cache jimat token.',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: palette.secondaryText,
            fontSize: 13,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 18),
        for (final prompt in _starterPrompts)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => _sendMessage(prompt),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: palette.secondarySurface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: palette.border),
                ),
                child: Row(
                  children: [
                    Icon(CupertinoIcons.chat_bubble_text_fill,
                        size: 16, color: accent),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        prompt,
                        style: TextStyle(
                          color: palette.primaryText,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildBubble(
    AppPalette palette,
    Color accent,
    _AiChatMessage msg,
  ) {
    final isUser = msg.isUser;
    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.84,
        ),
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
        decoration: BoxDecoration(
          color: isUser ? accent : palette.secondarySurface,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(18),
            topRight: const Radius.circular(18),
            bottomLeft: Radius.circular(isUser ? 18 : 5),
            bottomRight: Radius.circular(isUser ? 5 : 18),
          ),
          border: isUser ? null : Border.all(color: palette.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (msg.attachmentName != null) ...[
              Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      msg.attachmentType == 'image'
                          ? CupertinoIcons.photo
                          : CupertinoIcons.doc_text,
                      size: 13,
                      color: isUser ? Colors.white : accent,
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        msg.attachmentName!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: isUser ? Colors.white : palette.primaryText,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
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
                color: isUser ? Colors.white : palette.primaryText,
                fontSize: 13.5,
                height: 1.42,
              ),
            ),
            if (!isUser && msg.webSources.isNotEmpty) ...[
              const SizedBox(height: 8),
              SizedBox(
                height: 46,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: msg.webSources.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 6),
                  itemBuilder: (_, idx) {
                    final src = msg.webSources[idx];
                    return InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => _openExternalUrl(src.url),
                      child: Container(
                        width: 175,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 5),
                        decoration: BoxDecoration(
                          color: palette.background.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: const Color(0xFF0EA5E9)
                                .withValues(alpha: 0.35),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 4, vertical: 1),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF0EA5E9)
                                        .withValues(alpha: 0.16),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    '[${src.index}] ${src.badgeLabel}',
                                    style: const TextStyle(
                                      color: Color(0xFF0EA5E9),
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Text(
                                    src.domain,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: palette.mutedText,
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              src.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: palette.primaryText,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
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
            if (!isUser && msg.modelBadge != null) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      msg.fromCache
                          ? '⚡ Cache Hit · 0 tokens · 0ms'
                          : '${msg.modelBadge}${msg.latencyMs != null ? ' · ${msg.latencyMs}ms' : ''}',
                      style: TextStyle(
                        color: msg.fromCache
                            ? const Color(0xFF10B981)
                            : palette.mutedText,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  InkWell(
                    onTap: () => _toggleSpeakMessage(msg),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 5),
                      child: Icon(
                        _speakingMsgId == msg.id
                            ? CupertinoIcons.speaker_2_fill
                            : CupertinoIcons.speaker_2,
                        size: 14,
                        color: _speakingMsgId == msg.id
                            ? accent
                            : palette.mutedText,
                      ),
                    ),
                  ),
                  InkWell(
                    onTap: () => _openTeachCorrectionDialog(msg),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 5),
                      child: Icon(
                        CupertinoIcons.pencil,
                        size: 14,
                        color: accent,
                      ),
                    ),
                  ),
                  InkWell(
                    onTap: () => _handleMessageFeedback(msg, true),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 5),
                      child: Icon(
                        msg.feedback == 1
                            ? CupertinoIcons.hand_thumbsup_fill
                            : CupertinoIcons.hand_thumbsup,
                        size: 14,
                        color: msg.feedback == 1
                            ? const Color(0xFF10B981)
                            : palette.mutedText,
                      ),
                    ),
                  ),
                  InkWell(
                    onTap: () => _handleMessageFeedback(msg, false),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 5),
                      child: Icon(
                        msg.feedback == -1
                            ? CupertinoIcons.hand_thumbsdown_fill
                            : CupertinoIcons.hand_thumbsdown,
                        size: 14,
                        color: msg.feedback == -1
                            ? const Color(0xFFEF4444)
                            : palette.mutedText,
                      ),
                    ),
                  ),
                  InkWell(
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: msg.text));
                      SystemNoticeService.instance.show(
                        'Disalin',
                        type: SystemNoticeType.info,
                      );
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 5),
                      child: Icon(CupertinoIcons.doc_on_doc,
                          size: 14, color: palette.mutedText),
                    ),
                  ),
                  InkWell(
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
                    child: Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: Icon(CupertinoIcons.pin_fill,
                          size: 14, color: accent),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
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
      SystemNoticeService.instance.show(
        'Disimpan ke Memori AI',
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
      isPositive ? 'AI belajar 👍' : 'AI catat 👎',
      type: SystemNoticeType.info,
    );
  }
}
