import 'dart:io';
import 'package:cloudex_ai_core/cloudex_ai_core.dart';
import 'package:flutter/foundation.dart';
import '../models/messenger_models.dart';
import '../task/services/task_store.dart';
import 'account_service.dart';
import 'ai_web_search_service.dart';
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
        RegExp(r'\b(file|fail|cloud|storage|simpanan|folder|gambar|video|pdf|dokumen|cari|trash|susun|organize)\b')
            .hasMatch(lower);
    final wantTask = wantAll ||
        RegExp(r'\b(task|tugasan|kerja|todo|jadual|deadline|overdue|projek)\b')
            .hasMatch(lower);
    final wantLearn = wantAll ||
        RegExp(r'\b(learn|elearning|kursus|course|belajar|xp|streak|kuiz|quiz|bab|chapter|nota|flashcard)\b')
            .hasMatch(lower);
    final wantMusic = wantAll ||
        RegExp(r'\b(music|muzik|lagu|song|play|pause|stop|next|skip|studio|audio|lirik|lyrics|mood)\b')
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

    // 0. Exact Offline Math / Unit Conversion / Live Date-Time Helper
    final mathResult = tryEvaluateOfflineMath(userPrompt);
    if (mathResult != null) {
      buf.writeln('- Kalkulator Tepat (Offline): $mathResult');
    }
    final unitOrTime = tryEvaluateOfflineUnitOrTime(userPrompt);
    if (unitOrTime != null) {
      buf.writeln('- Info Tepat (Offline): $unitOrTime');
    }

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
        final searchMatch = RegExp(
          r'(?:cari|search|find)\s+(?:fail|file|dokumen)\s+([^\n?!.]{2,40})',
          caseSensitive: false,
        ).firstMatch(userPrompt);
        if (searchMatch != null) {
          final kw = searchMatch.group(1)!.trim().toLowerCase();
          final hits = pubFiles
              .where((f) => f.filename.toLowerCase().contains(kw))
              .take(8)
              .map((f) =>
                  '${f.filename} (${(f.size / 1024).toStringAsFixed(1)} KB)')
              .join(', ');
          buf.writeln(
            '- Carian Fail "$kw": ${hits.isEmpty ? "tiada fail dijumpai" : hits}.',
          );
        }
        if (RegExp(r'\b(susun|organize|kategori|folder)\b').hasMatch(lower)) {
          int docs = 0, imgs = 0, vids = 0, auds = 0, others = 0;
          for (final f in pubFiles) {
            final n = f.filename.toLowerCase();
            if (n.endsWith('.pdf') ||
                n.endsWith('.doc') ||
                n.endsWith('.docx') ||
                n.endsWith('.txt') ||
                n.endsWith('.xlsx') ||
                n.endsWith('.pptx')) {
              docs++;
            } else if (n.endsWith('.jpg') ||
                n.endsWith('.jpeg') ||
                n.endsWith('.png') ||
                n.endsWith('.webp')) {
              imgs++;
            } else if (n.endsWith('.mp4') ||
                n.endsWith('.mkv') ||
                n.endsWith('.mov')) {
              vids++;
            } else if (n.endsWith('.mp3') ||
                n.endsWith('.wav') ||
                n.endsWith('.m4a') ||
                n.endsWith('.flac')) {
              auds++;
            } else {
              others++;
            }
          }
          buf.writeln(
            '- Pecahan Fail Cloud: $docs dokumen, $imgs gambar, $vids video, $auds audio, $others lain-lain.',
          );
        }
        final recentNames = pubFiles
            .take(compact ? 4 : 8)
            .map((f) => f.filename)
            .join(', ');
        buf.writeln(
          '- Cloud Storage: ${pubFiles.length} fail aktif, $trashCount di Trash.${recentNames.isNotEmpty ? ' Terkini: $recentNames' : ''}',
        );
      } catch (_) {}
    }

    // 3. eLearning / CloudeX Learn (includes keyNotes for offline quiz/flashcard tutoring)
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
        if (courses.isNotEmpty) {
          final matched = courses.firstWhere(
            (c) => lower.contains(c.title.toLowerCase()),
            orElse: () => courses.first,
          );
          if (matched.keyNotes.isNotEmpty) {
            final notes = matched.keyNotes.take(compact ? 2 : 4).join(' | ');
            buf.writeln('- Nota Kursus "${matched.title}": $notes');
          }
        }
      } catch (_) {}
    }

    // 4. Music Studio (includes live track + synced lyrics excerpt for offline translation/mood)
    if (wantMusic) {
      try {
        final music = BytexAudioPlaybackService.instance;
        final track = music.currentTrack;
        buf.writeln(
          '- Music Studio: ${track != null ? '${track.filename} (${music.isPlaying ? "sedang dimainkan" : "dijeda"}, ${music.playlist.length} lagu dalam senarai)' : "tiada lagu dimainkan"}.',
        );
        final lyrics = music.currentLyrics;
        if (lyrics != null &&
            lyrics.lines.isNotEmpty &&
            RegExp(r'\b(lirik|lyrics|maksud|terjemah|mood|lagu)\b')
                .hasMatch(lower)) {
          final startIdx = (music.activeLyricIndex - 1)
              .clamp(0, (lyrics.lines.length - 1).clamp(0, lyrics.lines.length));
          final excerpt = lyrics.lines
              .skip(startIdx)
              .take(compact ? 4 : 8)
              .map((l) => l.text.trim())
              .where((t) => t.isNotEmpty)
              .join(' / ');
          if (excerpt.isNotEmpty) {
            buf.writeln('- Petikan Lirik Semasa: $excerpt');
          }
        }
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
    final maxChars = compact ? 380 : 1200;
    return result.length > maxChars
        ? '${result.substring(0, maxChars)}...'
        : result;
  }

  /// Exact 100% offline math evaluator (handles +, -, *, ×, /, ÷, %, parentheses)
  /// so even small 0.5B–1.5B Local AI models never get calculations wrong.
  static String? tryEvaluateOfflineMath(String prompt) {
    final pctMatch = RegExp(
      r'(\d+(?:\.\d+)?)\s*%\s*(?:of|daripada|dari)\s*(\d+(?:\.\d+)?)',
      caseSensitive: false,
    ).firstMatch(prompt);
    if (pctMatch != null) {
      final p = double.tryParse(pctMatch.group(1)!);
      final v = double.tryParse(pctMatch.group(2)!);
      if (p != null && v != null) {
        final ans = (p / 100.0) * v;
        return '$p% daripada $v = ${_fmtNum(ans)}';
      }
    }

    final exprMatch = RegExp(
      r'(\(?\s*-?\d+(?:\.\d+)?\s*(?:[+\-*/×÷]\s*\(?\s*-?\d+(?:\.\d+)?\s*\)?)+\s*\)?)',
    ).firstMatch(prompt);
    if (exprMatch == null) return null;
    final rawExpr = exprMatch.group(1)!.trim();
    // Reject ISO dates (2026-12-31) or hyphenated phone/ID codes
    if (RegExp(r'^\d{4}-\d{1,2}-\d{1,2}$').hasMatch(rawExpr) ||
        RegExp(r'^\d{2,4}-\d{3,4}-\d{3,4}$').hasMatch(rawExpr)) {
      return null;
    }
    final norm = rawExpr.replaceAll('×', '*').replaceAll('÷', '/');
    try {
      final val = _MathExprParser(norm).parse();
      if (val != null && val.isFinite) {
        return '$rawExpr = ${_fmtNum(val)}';
      }
    } catch (_) {}
    return null;
  }

  /// Exact 100% offline live Date/Time (device local clock) & Unit Converter.
  static String? tryEvaluateOfflineUnitOrTime(String prompt) {
    final lower = prompt.toLowerCase();
    if (RegExp(r'\b(pukul berapa|jam berapa|tarikh hari ini|hari apa|what time|what date|today date)\b')
        .hasMatch(lower)) {
      final now = DateTime.now();
      const days = [
        'Isnin',
        'Selasa',
        'Rabu',
        'Khamis',
        'Jumaat',
        'Sabtu',
        'Ahad',
      ];
      const months = [
        'Jan',
        'Feb',
        'Mac',
        'Apr',
        'Mei',
        'Jun',
        'Jul',
        'Ogo',
        'Sep',
        'Okt',
        'Nov',
        'Dis',
      ];
      final hh = now.hour.toString().padLeft(2, '0');
      final mm = now.minute.toString().padLeft(2, '0');
      return 'Hari ini ${days[now.weekday - 1]}, ${now.day} ${months[now.month - 1]} ${now.year}, jam $hh:$mm.';
    }

    final unitMatch = RegExp(
      r'(\d+(?:\.\d+)?)\s*(km|miles?|mi|kg|lbs?|cm|inch(?:es)?|in|c|°c|f|°f|mb|gb)\s*(?:to|ke|kepada|in|dalam)\s*(km|miles?|mi|kg|lbs?|cm|inch(?:es)?|in|c|°c|f|°f|mb|gb)\b',
      caseSensitive: false,
    ).firstMatch(lower);
    if (unitMatch != null) {
      final v = double.tryParse(unitMatch.group(1)!);
      final from = unitMatch.group(2)!.replaceAll('°', '');
      final to = unitMatch.group(3)!.replaceAll('°', '');
      if (v != null) {
        double? out;
        if (from == 'km' && (to.startsWith('mi'))) out = v * 0.621371;
        if (from.startsWith('mi') && to == 'km') out = v * 1.60934;
        if (from == 'kg' && to.startsWith('lb')) out = v * 2.20462;
        if (from.startsWith('lb') && to == 'kg') out = v * 0.453592;
        if (from == 'cm' && to.startsWith('in')) out = v / 2.54;
        if (from.startsWith('in') && to == 'cm') out = v * 2.54;
        if (from == 'c' && to == 'f') out = (v * 9 / 5) + 32;
        if (from == 'f' && to == 'c') out = (v - 32) * 5 / 9;
        if (from == 'mb' && to == 'gb') out = v / 1024.0;
        if (from == 'gb' && to == 'mb') out = v * 1024.0;
        if (out != null) {
          return '${_fmtNum(v)} $from = ${_fmtNum(out)} $to';
        }
      }
    }
    return null;
  }

  static String _fmtNum(double v) {
    if (v == v.roundToDouble()) return v.round().toString();
    return v.toStringAsFixed(2).replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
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
    final isQuestionOrNegation = userPrompt.contains('?') ||
        RegExp(r'\b(jangan|tak\s*nak|tidak\s*mau|don\x27t|dont|macam\s*mana|bagaimana|how\s+to|boleh\s+tak|can\s+you\s+explain)\b')
            .hasMatch(lower);
    if (executed.isEmpty && !isQuestionOrNegation) {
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
        final completeMatch = RegExp(
          r'(?:siapkan|selesaikan|tanda siap|complete|finish)\s+task\s*[:\-]?\s*(.+)',
          caseSensitive: false,
        ).firstMatch(userPrompt);
        final completeTitle = completeMatch?.group(1)?.trim() ?? '';
        if (completeTitle.length >= 2) {
          final note = await _runAction(
            action: 'complete_task',
            arg: completeTitle,
          );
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
        case 'complete_task':
          if (arg.isEmpty) return null;
          await CloudeXTaskStore.instance.ensureLoaded();
          final kw = arg.toLowerCase();
          final target = CloudeXTaskStore.instance.activeTasks
              .where((t) =>
                  !t.isCompleted && t.title.toLowerCase().contains(kw))
              .firstOrNull;
          if (target == null) return null;
          await CloudeXTaskStore.instance.toggleTaskCompleted(target.id);
          return '☑️ Task ditanda siap: "${target.title}"';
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

    // 3. Advanced Multi-Source Web Search & Live Webpage Reader (auto-triggered for live info/URLs)
    AiWebSearchResult? webResult;
    if (AiWebSearchService.shouldAutoSearch(question)) {
      webResult = await AiWebSearchService.instance.search(
        prompt: question,
        deep: AiWebSearchService.extractFirstUrl(question) != null,
        maxResults: 4,
      );
    }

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
    if (webResult != null && webResult.sources.isNotEmpty) {
      final webCtx = webResult.buildContextForAi(compact: false);
      if (webCtx.isNotEmpty) {
        fullPrompt
          ..writeln()
          ..writeln(webCtx);
      }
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
              'Anda ialah @CX-AI, pembantu pintar rasmi dalam CloudeX yang mempunyai akses penuh kepada chat ini, ekosistem CloudeX (Cloud Storage, Task, eLearning, Music Studio, Chat, Settings), dan Carian Web Terkini. '
              'Jawab dalam Bahasa Melayu Malaysia yang natural (guna "boleh, tak, nak, awak/kau", BUKAN Bahasa Indonesia seperti "bisa, Anda, membutuhkan") atau English jika user guna English. '
              'Jika ada Hasil Carian Internet Terkini, gunakan fakta tersebut dan rujuk [1], [2]. '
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
      final sourcesFooter = (webResult != null && webResult.sources.isNotEmpty)
          ? '\n\n🌐 Sumber:\n${webResult.sources.take(3).map((s) => '[${s.index}] ${s.title} (${s.domain})\n${s.url}').join('\n')}'
          : '';
      replyText = '✨ @CX-AI\n$cleanBody$actionFooter$sourcesFooter';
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

  /// Collects privacy-safe in-app rich media cards (Music Studio tracks &
  /// public Cloud Storage files — never Private Vault or Trash) relevant to
  /// [userPrompt] so CloudeX AI can embed interactive cards directly in chat.
  List<AiRichMediaCard> collectRichAppMediaCards({
    required String userPrompt,
    CloudState? cloudState,
  }) {
    final lower = userPrompt.toLowerCase();
    final cards = <AiRichMediaCard>[];
    final seenIds = <String>{};

    final wantMusic = RegExp(
      r'\b(lagu|muzik|music|song|songs|track|tracks|audio|mp3|playlist|studio|mainkan|play|dengar|listen)\b',
    ).hasMatch(lower);
    final wantFiles = RegExp(
      r'\b(fail|file|files|dokumen|document|pdf|docx|xlsx|cloud|storage|simpanan|folder|cari fail|fail saya|my file|my files)\b',
    ).hasMatch(lower);

    if (!wantMusic && !wantFiles) return const [];

    const stopWords = {
      'tolong', 'boleh', 'sila', 'cari', 'carikan', 'tunjuk', 'tunjukkan',
      'bagi', 'mainkan', 'play', 'dengar', 'listen', 'lagu', 'muzik', 'music',
      'song', 'songs', 'track', 'audio', 'playlist', 'studio', 'fail', 'file',
      'files', 'dokumen', 'document', 'cloud', 'storage', 'saya', 'aku', 'my',
      'yang', 'ada', 'dalam', 'di', 'kat', 'untuk', 'dengan', 'the', 'and',
      'for', 'find', 'show', 'open', 'buka', 'please', 'nak', 'mahu',
    };
    final tokens = lower
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .split(RegExp(r'\s+'))
        .where((w) => w.length >= 2 && !stopWords.contains(w))
        .toList();

    bool matchesTokens(String haystack) {
      if (tokens.isEmpty) return true;
      final h = haystack.toLowerCase();
      return tokens.any((t) => h.contains(t));
    }

    // 1. Music Studio tracks (playlist + public audio files in Cloud Storage)
    if (wantMusic) {
      final music = BytexAudioPlaybackService.instance;
      final candidates = <dynamic>[
        if (music.currentTrack != null) music.currentTrack!,
        ...music.playlist,
      ];
      if (cloudState != null) {
        for (final f in cloudState.publicActiveFiles) {
          final isAudio = f.mimeType.startsWith('audio/') ||
              const {'mp3', 'm4a', 'flac', 'wav', 'aac', 'ogg', 'opus'}
                  .contains(f.extension.toLowerCase());
          if (isAudio) candidates.add(f);
        }
      }
      int added = 0;
      for (final f in candidates) {
        if (added >= 3) break;
        final id = f.id as String;
        if (seenIds.contains('music:$id')) continue;
        final name = f.filename as String;
        if (!matchesTokens(name)) continue;
        seenIds.add('music:$id');
        final cleanTitle = name.replaceFirst(RegExp(r'\.[^.]+$'), '');
        final dur = (f.formattedDuration as String).trim();
        final sub = dur.isNotEmpty && dur != '0:00'
            ? 'Music Studio · $dur'
            : 'Music Studio · ${f.formattedSize}';
        cards.add(
          AiRichMediaCard(
            type: 'music',
            title: cleanTitle,
            subtitle: sub,
            url: f.downloadUrl as String,
            thumbnailUrl: f.thumbnailUrl as String?,
            fileId: id,
          ),
        );
        added++;
      }
    }

    // 2. Public Cloud Storage files (never Private Vault or Trash)
    if (wantFiles && cloudState != null) {
      int added = 0;
      for (final f in cloudState.publicActiveFiles) {
        if (added >= 3) break;
        if (seenIds.contains('file:${f.id}')) continue;
        final hay = '${f.filename} ${f.path} ${f.extension} ${f.aiSummary ?? ''}';
        if (!matchesTokens(hay)) continue;
        seenIds.add('file:${f.id}');
        final extLabel =
            f.extension.isEmpty ? 'FILE' : f.extension.toUpperCase();
        cards.add(
          AiRichMediaCard(
            type: 'file',
            title: f.filename,
            subtitle: '${f.formattedSize} · $extLabel',
            url: f.downloadUrl,
            thumbnailUrl: f.thumbnailUrl,
            fileId: f.id,
          ),
        );
        added++;
      }
    }

    return cards;
  }

  /// Plays a Music Studio track card directly from CloudeX AI Chat.
  Future<bool> playMusicCardById(
    String fileId, {
    CloudState? cloudState,
  }) async {
    final music = BytexAudioPlaybackService.instance;
    final playlist = music.playlist;
    for (final f in playlist) {
      if (f.id == fileId) {
        await music.playTrack(
          track: f,
          playlist: playlist,
          token: cloudState?.hfToken,
        );
        return true;
      }
    }
    if (cloudState != null) {
      final audioFiles = cloudState.publicActiveFiles
          .where((f) =>
              f.mimeType.startsWith('audio/') ||
              const {'mp3', 'm4a', 'flac', 'wav', 'aac', 'ogg', 'opus'}
                  .contains(f.extension.toLowerCase()))
          .toList();
      for (final f in audioFiles) {
        if (f.id == fileId) {
          await music.playTrack(
            track: f,
            playlist: audioFiles,
            token: cloudState.hfToken,
          );
          return true;
        }
      }
    }
    return false;
  }
}

/// Lightweight, 100% offline recursive-descent arithmetic evaluator
/// supporting +, -, *, /, unary minus, and parentheses.
class _MathExprParser {
  final String _s;
  int _pos = 0;

  _MathExprParser(this._s);

  double? parse() {
    final val = _parseExpr();
    _skipWs();
    if (_pos != _s.length) return null;
    return val;
  }

  void _skipWs() {
    while (_pos < _s.length && _s.codeUnitAt(_pos) <= 32) {
      _pos++;
    }
  }

  double _parseExpr() {
    var left = _parseTerm();
    while (true) {
      _skipWs();
      if (_pos < _s.length && _s[_pos] == '+') {
        _pos++;
        left += _parseTerm();
      } else if (_pos < _s.length && _s[_pos] == '-') {
        _pos++;
        left -= _parseTerm();
      } else {
        break;
      }
    }
    return left;
  }

  double _parseTerm() {
    var left = _parseFactor();
    while (true) {
      _skipWs();
      if (_pos < _s.length && _s[_pos] == '*') {
        _pos++;
        left *= _parseFactor();
      } else if (_pos < _s.length && _s[_pos] == '/') {
        _pos++;
        final right = _parseFactor();
        if (right == 0) throw StateError('Division by zero');
        left /= right;
      } else {
        break;
      }
    }
    return left;
  }

  double _parseFactor() {
    _skipWs();
    if (_pos < _s.length && _s[_pos] == '-') {
      _pos++;
      return -_parseFactor();
    }
    if (_pos < _s.length && _s[_pos] == '+') {
      _pos++;
      return _parseFactor();
    }
    if (_pos < _s.length && _s[_pos] == '(') {
      _pos++;
      final val = _parseExpr();
      _skipWs();
      if (_pos < _s.length && _s[_pos] == ')') _pos++;
      return val;
    }
    final start = _pos;
    while (_pos < _s.length &&
        ((_s.codeUnitAt(_pos) >= 48 && _s.codeUnitAt(_pos) <= 57) ||
            _s[_pos] == '.')) {
      _pos++;
    }
    if (_pos == start) throw StateError('Unexpected token');
    return double.parse(_s.substring(start, _pos));
  }
}
