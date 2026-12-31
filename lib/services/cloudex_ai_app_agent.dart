import 'dart:io';
import 'package:cloudex_ai_core/cloudex_ai_core.dart';
import 'package:flutter/foundation.dart';
import '../models/messenger_models.dart';
import '../task/services/task_store.dart';
import 'account_service.dart';
import 'bytex_audio_playback_service.dart';
import 'cloud_state.dart';
import 'cloudex_ai_hub.dart';
import 'device_performance_service.dart';
import 'learn_service.dart';
import 'local_document_text_extractor.dart';
import 'messenger_service.dart';

/// Unified CloudeX Full-App AI Agent & `@CX-AI` Chat Mention Engine.
///
/// Gives EVERY AI in CloudeX (Cloud API keys & On-Device Local AI) live,
/// privacy-safe read & action access across the entire CloudeX ecosystem:
/// - Cloud Storage (`CloudState` public files & search — never leaks Private Vault)
/// - CloudeX Task (`CloudeXTaskStore` active/overdue tasks & live task creation)
/// - CloudeX Learn / eLearning (`LearnService` active courses, XP & streak)
/// - Music Studio (`BytexAudioPlaybackService` now-playing & pause/resume/next/prev)
/// - CloudeX Chat (`MessengerService` unread summary + full thread & file reading for `@CX-AI`)
/// - Settings & Device (`AccountService`, `DevicePerformanceService`, `CloudexAiHub`)
class CloudexAiAppAgent {
  CloudexAiAppAgent._();
  static final CloudexAiAppAgent instance = CloudexAiAppAgent._();

  static final RegExp mentionRegex = RegExp(
    r'@cx-?ai\b',
    caseSensitive: false,
  );

  /// Returns true if [text] tags `@CX-AI` (or `@cxai`).
  static bool containsMention(String text) => mentionRegex.hasMatch(text);

  /// Strips the `@CX-AI` tag to get the user's clean instruction.
  static String stripMention(String text) =>
      text.replaceAll(mentionRegex, '').trim();

  /// Builds a live, token-budgeted snapshot of the CloudeX app tailored to
  /// [userPrompt] so both Cloud AI and Local AI answer from REAL app state
  /// instead of fabricating/hallucinating.
  Future<String> buildLiveAppContext({
    required String userPrompt,
    CloudState? cloudState,
    bool compact = false,
  }) async {
    final lower = userPrompt.toLowerCase();
    final wantAll = RegExp(
      r'\b(semua|all|status|overview|ringkasan app|dashboard|cloudex|apa ada|setting|tetapan)\b',
    ).hasMatch(lower);
    final wantCloud = wantAll ||
        RegExp(r'\b(file|fail|cloud|storage|simpanan|folder|gambar|video|pdf|dokumen|cari|trash)\b')
            .hasMatch(lower);
    final wantTask = wantAll ||
        RegExp(r'\b(task|tugasan|kerja|todo|jadual|deadline|overdue|projek)\b')
            .hasMatch(lower);
    final wantLearn = wantAll ||
        RegExp(r'\b(learn|elearning|kursus|course|belajar|xp|streak|kuiz|quiz|bab|chapter)\b')
            .hasMatch(lower);
    final wantMusic = wantAll ||
        RegExp(r'\b(music|muzik|lagu|song|play|pause|stop|next|skip|studio|audio)\b')
            .hasMatch(lower);
    final wantChat = wantAll ||
        RegExp(r'\b(chat|mesej|message|unread|kawan|group|kumpulan)\b')
            .hasMatch(lower);
    final wantSettings = wantAll ||
        RegExp(r'\b(setting|tetapan|akaun|account|ram|device|phone|spec|ai core|model|provider)\b')
            .hasMatch(lower);

    final buf = StringBuffer();
    final acct = AccountService.instance.account;
    buf.writeln(
      'CloudeX Live App Context (User: ${acct.displayName.isEmpty ? "User" : acct.displayName}, ID: ${acct.cloudexId.isEmpty ? "guest" : acct.cloudexId}):',
    );

    // 1. CloudeX Task
    if (wantTask) {
      try {
        await CloudeXTaskStore.instance.ensureLoaded();
        final tasks = CloudeXTaskStore.instance.activeTasks;
        final open = tasks.where((t) => !t.isCompleted).toList();
        final now = DateTime.now();
        final overdue = open
            .where((t) => t.dueDate != null && t.dueDate!.isBefore(now))
            .length;
        final preview = open
            .take(compact ? 3 : 6)
            .map((t) => '${t.title} (${t.priority.name})')
            .join('; ');
        buf.writeln(
          '- Task: ${open.length} aktif ($overdue lewat).${preview.isNotEmpty ? ' Senarai: $preview' : ''}',
        );
      } catch (_) {}
    }

    // 2. Cloud Storage (public files only — never leaks Private Vault)
    if (wantCloud && cloudState != null) {
      try {
        final pubFiles = cloudState.publicActiveFiles;
        final trashCount = cloudState.trashFiles.length;
        final recentNames = pubFiles
            .take(compact ? 4 : 8)
            .map((f) => f.filename)
            .join(', ');
        buf.writeln(
          '- Cloud Storage: ${pubFiles.length} fail aktif, $trashCount di Trash.${recentNames.isNotEmpty ? ' Terkini: $recentNames' : ''}',
        );
      } catch (_) {}
    }

    // 3. eLearning / CloudeX Learn
    if (wantLearn) {
      try {
        final learn = LearnService.instance;
        final courses = learn.activeCourses;
        final titles = courses
            .take(compact ? 3 : 5)
            .map((c) => c.title)
            .join(', ');
        buf.writeln(
          '- eLearning: ${courses.length} kursus aktif, ${learn.totalXp} XP, streak ${learn.streakDays} hari.${titles.isNotEmpty ? ' Kursus: $titles' : ''}',
        );
      } catch (_) {}
    }

    // 4. Music Studio
    if (wantMusic) {
      try {
        final music = BytexAudioPlaybackService.instance;
        final track = music.currentTrack;
        buf.writeln(
          '- Music Studio: ${track != null ? '${track.filename} (${music.isPlaying ? "sedang dimainkan" : "dijeda"})' : "tiada lagu dimainkan"}.',
        );
      } catch (_) {}
    }

    // 5. CloudeX Chat
    if (wantChat) {
      try {
        final threads = MessengerService.instance.threads;
        final unread = threads.fold<int>(0, (sum, t) => sum + t.unreadCount);
        buf.writeln(
          '- Chat: ${threads.length} perbualan, $unread mesej belum dibaca.',
        );
      } catch (_) {}
    }

    // 6. Settings, Device & AI Core
    if (wantSettings) {
      try {
        final perf = DevicePerformanceService.instance;
        final ramGb = perf.profile.totalRamMb > 0
            ? (perf.profile.totalRamMb / 1024.0).round()
            : 0;
        final hub = CloudexAiHub.instance;
        final provCount = hub.core.vault.allCredentials
            .where((c) => c.isEnabled)
            .length;
        buf.writeln(
          '- Settings & Device: RAM ${ramGb}GB, ${perf.profile.cpuCores} teras, tier ${perf.renderTier.name}, $provCount penyedia AI aktif, ${hub.core.sharedBrain.memories.length} memori kongsi.',
        );
      } catch (_) {}
    }

    final result = buf.toString().trim();
    // Only return if at least one live module line was added
    if (!result.contains('\n- ')) return '';
    final maxChars = compact ? 340 : 1200;
    return result.length > maxChars
        ? '${result.substring(0, maxChars)}...'
        : result;
  }

  /// Executes real CloudeX app actions requested by the user or emitted by AI
  /// (`[[CX_ACTION:name|arg]]`) and returns a list of human-readable action confirmations.
  Future<List<String>> executeDirectOrTaggedActions({
    required String userPrompt,
    required String aiReply,
    String? threadId,
    String? senderName,
  }) async {
    final executed = <String>[];
    final lower = userPrompt.toLowerCase();

    // 1. Parse explicit [[CX_ACTION:type|payload]] tags from AI reply
    final tagRe = RegExp(r'\[\[CX_ACTION:([a-z_]+)(?:\|([^\]]*))?\]\]');
    final matches = tagRe.allMatches(aiReply).toList();
    for (final m in matches) {
      final act = (m.group(1) ?? '').trim().toLowerCase();
      final arg = (m.group(2) ?? '').trim();
      final note = await _runAction(
        action: act,
        arg: arg,
        threadId: threadId,
        senderName: senderName,
      );
      if (note != null) executed.add(note);
    }

    // 2. Fallback direct intent execution (so even small Local AI models can control the app!)
    if (executed.isEmpty) {
      if (RegExp(r'\b(pause|henti|stop)\s+(lagu|muzik|music)\b')
          .hasMatch(lower)) {
        final note = await _runAction(action: 'music_pause', arg: '');
        if (note != null) executed.add(note);
      } else if (RegExp(r'\b(play|sambung|resume|mainkan)\s+(lagu|muzik|music)\b')
          .hasMatch(lower)) {
        final note = await _runAction(action: 'music_resume', arg: '');
        if (note != null) executed.add(note);
      } else if (RegExp(r'\b(next|tukar|skip)\s+(lagu|muzik|music|track)\b')
          .hasMatch(lower)) {
        final note = await _runAction(action: 'music_next', arg: '');
        if (note != null) executed.add(note);
      } else if (RegExp(r'\b(prev|previous|sebelum)\s+(lagu|muzik|music|track)\b')
          .hasMatch(lower)) {
        final note = await _runAction(action: 'music_prev', arg: '');
        if (note != null) executed.add(note);
      } else {
        final taskMatch = RegExp(
          r'(?:buat|tambah|create|add)\s+task\s*(?:baru)?\s*[:\-]?\s*(.+)',
          caseSensitive: false,
        ).firstMatch(userPrompt);
        final title = taskMatch?.group(1)?.trim() ?? '';
        if (title.length >= 3) {
          final note = await _runAction(
            action: 'create_task',
            arg: title,
            threadId: threadId,
            senderName: senderName,
          );
          if (note != null) executed.add(note);
        }
      }
    }

    return executed;
  }

  /// Strips internal `[[CX_ACTION:...]]` tags before displaying the AI reply.
  static String stripActionTags(String text) =>
      text.replaceAll(RegExp(r'\[\[CX_ACTION:[^\]]+\]\]'), '').trim();

  Future<String?> _runAction({
    required String action,
    required String arg,
    String? threadId,
    String? senderName,
  }) async {
    try {
      switch (action) {
        case 'music_pause':
          await BytexAudioPlaybackService.instance.pause();
          return '⏸️ Music Studio dijeda';
        case 'music_resume':
          await BytexAudioPlaybackService.instance.resume();
          return '▶️ Music Studio disambung';
        case 'music_next':
          await BytexAudioPlaybackService.instance.skipNext();
          return '⏭️ Tukar ke lagu seterusnya';
        case 'music_prev':
          await BytexAudioPlaybackService.instance.skipPrevious();
          return '⏮️ Kembali ke lagu sebelum';
        case 'create_task':
          if (arg.isEmpty) return null;
          final ownerId = AccountService.instance.account.cloudexId;
          final item = await CloudeXTaskStore.instance
              .createTaskFromCloudhatMessage(
            messageText: arg,
            threadId: threadId ?? 'cx_ai',
            senderName: senderName ?? 'CX-AI',
            ownerId: ownerId.isEmpty ? 'local_user' : ownerId,
          );
          return '✅ Task dicipta: "${item.title}"';
        default:
          return null;
      }
    } catch (e) {
      debugPrint('CloudexAiAppAgent action "$action" failed: $e');
      return null;
    }
  }

  /// Handles `@CX-AI` mentions inside any CloudeX Chat conversation (1-on-1 or Group).
  /// Reads the thread's messages & shared files + live CloudeX app context,
  /// executes any requested app actions, and posts the `🤖 CX-AI` reply directly in chat.
  Future<void> handleChatMention({
    required String threadId,
    required ChatPeer threadPeer,
    required String userText,
    CloudState? cloudState,
  }) async {
    final hub = CloudexAiHub.instance;
    await hub.ensureInitialized();

    final cleanQuestion = stripMention(userText);
    final question = cleanQuestion.isEmpty
        ? 'Ringkaskan perbualan terkini dalam chat ini.'
        : cleanQuestion;

    final myId = AccountService.instance.account.cloudexId;
    final myName = AccountService.instance.account.displayName.isEmpty
        ? 'User'
        : AccountService.instance.account.displayName;

    // 1. Read recent messages & shared files from this exact chat thread
    final allMsgs = MessengerService.instance.messagesForThread(threadId);
    final recentMsgs = allMsgs
        .where((m) => !m.deletedForEveryone && !m.isExpired)
        .toList();
    final tail = recentMsgs.length > 25
        ? recentMsgs.sublist(recentMsgs.length - 25)
        : recentMsgs;

    final chatBuf = StringBuffer();
    final historyTurns = <Map<String, String>>[];
    int fileSnippetsAdded = 0;

    for (final m in tail) {
      final isMe = m.senderId == myId;
      final isAi = m.senderId == 'CX-AI';
      final who = isAi
          ? 'CX-AI'
          : (isMe ? myName : threadPeer.displayName);
      final body = m.body.trim();
      final att = m.attachment;
      final attInfo = att != null
          ? ' [Fail: ${att.filename} (${(att.sizeBytes / 1024).toStringAsFixed(1)} KB, ${att.mimeType})]'
          : '';

      if (body.isNotEmpty || attInfo.isNotEmpty) {
        chatBuf.writeln('$who: $body$attInfo');
        if (historyTurns.length < 6 && body.isNotEmpty) {
          historyTurns.add({
            'role': isAi ? 'assistant' : 'user',
            'text': '$who: ${body.length > 180 ? '${body.substring(0, 180)}...' : body}',
          });
        }
      }

      // If a readable text/code/PDF/DOCX/DOC/Office file is cached locally, include a safe snippet
      if (att != null &&
          fileSnippetsAdded < 2 &&
          att.mediaPath != null &&
          att.mediaPath!.trim().isNotEmpty) {
        final lowerName = att.filename.toLowerCase();
        final isReadable = att.mimeType.startsWith('text/') ||
            LocalDocumentTextExtractor.isSupportedDocument(att.filename) ||
            lowerName.endsWith('.txt') ||
            lowerName.endsWith('.md') ||
            lowerName.endsWith('.json') ||
            lowerName.endsWith('.csv') ||
            lowerName.endsWith('.dart') ||
            lowerName.endsWith('.py') ||
            lowerName.endsWith('.js');
        if (isReadable) {
          try {
            final f = File(att.mediaPath!);
            if (await f.exists() && await f.length() < 4 * 1024 * 1024) {
              final rawBytes = await f.readAsBytes();
              final extracted = LocalDocumentTextExtractor.extractText(
                rawBytes,
                att.filename,
              );
              final snippet = extracted.length > 1400
                  ? '${extracted.substring(0, 1400)}...'
                  : extracted;
              if (snippet.trim().isNotEmpty) {
                chatBuf.writeln(
                    '--- Isi Fail ${att.filename} ---\n$snippet\n--- Tamat Fail ---');
                fileSnippetsAdded++;
              }
            }
          } catch (_) {}
        }
      }
    }

    // 2. Build live full-app snapshot (Cloud, Task, Learn, Music, Chat, Settings)
    final appCtx = await buildLiveAppContext(
      userPrompt: question,
      cloudState: cloudState,
      compact: false,
    );

    final fullPrompt = StringBuffer()
      ..writeln('=== Perbualan Chat "${threadPeer.displayName}" ===')
      ..writeln(chatBuf.toString().trim().isEmpty
          ? '(Tiada mesej sebelum ini)'
          : chatBuf.toString().trim())
      ..writeln('=== Tamat Chat ===');
    if (appCtx.isNotEmpty) {
      fullPrompt
        ..writeln()
        ..writeln(appCtx);
    }
    fullPrompt
      ..writeln()
      ..writeln('Permintaan user kepada @CX-AI: $question');

    String replyText;
    try {
      final res = await hub.core.execute(
        AiRequest(
          productId: 'cloudhat_ai_mention',
          taskId: 'cx_ai_chat_mention',
          taskType: AiTaskType.generateText,
          systemPrompt:
              'Anda ialah @CX-AI, pembantu pintar rasmi dalam CloudeX yang mempunyai akses penuh kepada chat ini dan ekosistem CloudeX (Cloud Storage, Task, eLearning, Music Studio, Chat, Settings). '
              'Jawab dalam Bahasa Melayu Malaysia yang natural (guna "boleh, tak, nak, awak/kau", BUKAN Bahasa Indonesia seperti "bisa, Anda, membutuhkan") atau English jika user guna English. '
              'JANGAN mereka-reka fakta atau mesej yang tiada dalam konteks chat/app. '
              'Jika user suruh buat tindakan app, anda boleh tambah tag di hujung jawapan: [[CX_ACTION:create_task|Tajuk Task]], [[CX_ACTION:music_pause]], [[CX_ACTION:music_resume]], [[CX_ACTION:music_next]], atau [[CX_ACTION:music_prev]].',
          prompt: fullPrompt.toString(),
          conversationHistory: historyTurns,
          maxOutputTokens: 512,
          temperature: 0.35,
        ),
      );

      final actions = await executeDirectOrTaggedActions(
        userPrompt: question,
        aiReply: res.text,
        threadId: threadId,
        senderName: myName,
      );
      final cleanBody = stripActionTags(res.text);
      final actionFooter =
          actions.isEmpty ? '' : '\n\n${actions.join('\n')}';
      replyText = '✨ @CX-AI\n$cleanBody$actionFooter';
    } catch (e) {
      replyText =
          '✨ @CX-AI\nMaaf, AI belum sedia buat masa ini. Sila pastikan sekurang-kurangnya satu penyedia AI (Cloud API atau Local AI) aktif di AI Core Settings.';
    }

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final aiMessage = ChatMessage(
      id: 'cxai_$nowMs',
      threadId: threadId,
      senderId: 'CX-AI',
      recipientId: myId.isEmpty ? 'local_user' : myId,
      msgType: ChatMessageType.text,
      body: replyText,
      status: 'delivered',
      createdAtMs: nowMs,
    );

    await MessengerService.instance.injectLocalBotMessage(
      threadId: threadId,
      botPeer: threadPeer,
      message: aiMessage,
    );
  }
}
