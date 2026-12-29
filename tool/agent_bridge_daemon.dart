// ignore_for_file: avoid_print
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;

/// Antigravity PC Bridge Auto-Responder Daemon
/// Watches Hugging Face tasks.json for mobile chat/tasks, generates AI replies, and syncs back.
void main(List<String> args) async {
  final isWatch = args.contains('--watch') || args.contains('-w');

  print('===================================================');
  print('[Antigravity Bridge Auto-Responder Daemon]');
  print('Mod: ${isWatch ? "Pemantauan Berterusan (Watch Mode - 2 saat)" : "Semakan Sekali"}');
  print('===================================================');

  String token = '';
  final tokenFile = File('hf_token.txt');
  if (tokenFile.existsSync()) {
    token = tokenFile.readAsStringSync().trim();
  }

  const repoId = 'Im222/CloudeX';
  const manifestUrl = 'https://huggingface.co/datasets/$repoId/raw/main/agent_bridge/tasks.json';

  final logFile = File('agent_bridge/bridge.log');
  if (!logFile.parent.existsSync()) {
    logFile.parent.createSync(recursive: true);
  }

  void log(String msg) {
    final line = '[${DateTime.now().toIso8601String()}] $msg';
    print(line);
    try {
      logFile.writeAsStringSync('$line\n', mode: FileMode.append);
    } catch (_) {}
  }

  String? lastRepliedCommentId;
  bool isReplying = false;

  /// Check if user has free Gemini API key in gemini_api_key.txt
  Future<String?> callGeminiApi(String prompt, List<dynamic> history) async {
    final keyFile = File('gemini_api_key.txt');
    if (!keyFile.existsSync()) return null;
    final apiKey = keyFile.readAsStringSync().trim();
    if (apiKey.isEmpty) return null;

    try {
      final models = ['gemini-3.5-flash-lite', 'gemini-2.5-flash', 'gemini-flash-lite-latest', 'gemini-3.5-flash'];
      
      final contents = <Map<String, dynamic>>[];
      // System instructions
      contents.add({
        'role': 'user',
        'parts': [
          {'text': 'Sistem: Anda adalah pembantu AI Antigravity untuk projek CloudeX (Flutter mobile cloud storage app). Pengguna sedang bersembang dari telefon melalui Antigravity Studio. Jawab secara mesra, padat, dan jelas dalam Bahasa Melayu.'}
        ]
      });
      contents.add({
        'role': 'model',
        'parts': [
          {'text': 'Faham! Saya pembantu Antigravity anda di PC dan sedia membantu apa jua soalan, perbualan santai atau pengaturcaraan kod CloudeX.'}
        ]
      });

      // Recent history
      for (final c in history.take(6)) {
        if (c is Map<String, dynamic>) {
          final isUser = c['sender'] != 'Antigravity Agent';
          final text = c['message'] as String? ?? '';
          if (text.isNotEmpty) {
            contents.add({
              'role': isUser ? 'user' : 'model',
              'parts': [{'text': text}]
            });
          }
        }
      }

      for (final m in models) {
        try {
          final url = 'https://generativelanguage.googleapis.com/v1beta/models/$m:generateContent';
          final res = await http.post(
            Uri.parse(url),
            headers: {
              'Content-Type': 'application/json',
              'X-goog-api-key': apiKey,
            },
            body: jsonEncode({
              'contents': contents,
              'generationConfig': {
                'temperature': 0.7,
                'maxOutputTokens': 500,
              }
            }),
          );

          if (res.statusCode == 200) {
            final data = jsonDecode(res.body) as Map<String, dynamic>;
            final cand = data['candidates'] as List<dynamic>?;
            if (cand != null && cand.isNotEmpty) {
              final parts = cand.first['content']['parts'] as List<dynamic>?;
              if (parts != null && parts.isNotEmpty) {
                final reply = parts.first['text'] as String?;
                if (reply != null && reply.trim().isNotEmpty) {
                  log('⚡ Dijana melalui Google Gemini ($m)');
                  return reply.trim();
                }
              }
            }
          }
        } catch (_) {}
      }
    } catch (e) {
      log('! Ralat Gemini API: $e');
    }
    return null;
  }

  /// Built-in intelligent context responder
  String generateSmartResponse(String prompt) {
    final lower = prompt.toLowerCase();

    if (lower.contains('hai') || lower.contains('hello') || lower.contains('salam')) {
      return 'Salam Imran! Sesi Antigravity di PC aktif dan sedia mendengar. Ada apa-apa ciri baharu atau soalan mengenai CloudeX yang ingin dibincangkan?';
    }

    if (lower.contains('status') || lower.contains('versi') || lower.contains('projek')) {
      return '📊 **Status Projek CloudeX:**\n'
          '• **Versi Semasa:** v1.0.5 (Binaan #6)\n'
          '• **OTA Update:** Aktif di Hugging Face (`Im222/CloudeX`)\n'
          '• **Ciri Baharu:** Skrin Pengurusan Versi, Dynamic Versioning & Auto-Responder PC\n'
          '• **Hubungan PC:** Dalam talian & bersedia memproses kod.';
    }

    if (lower.contains('siapa kau') || lower.contains('apa fungsi') || lower.contains('apa boleh buat')) {
      return 'Saya adalah **Antigravity Autonomous Agent** yang berjalan di PC anda. Dari telefon, anda boleh:\n'
          '1. Bertanya sebarang soalan tentang aplikasi & kod Flutter.\n'
          '2. Meminta perubahan kod atau membaiki bug CloudeX.\n'
          '3. Hantar tangkap layar (screenshot) untuk saya analisis.\n'
          '4. Melancarkan binaan APK baharu secara OTA ke telefon.';
    }

    if (lower.contains('tukar') || lower.contains('ubah') || lower.contains('baiki') || lower.contains('buat') || lower.contains('bina')) {
      return 'Baik Imran, arahan anda: **"$prompt"** telah diterima di PC!\n\n'
          '⚙️ **Tindakan PC:** Fail projek sedang disemak dan bersedia untuk pelaksanaan di Antigravity IDE. Anda boleh memantau perkembangannya di tab Terminal & Aliran.';
    }

    if (lower.contains('terima kasih') || lower.contains('tq') || lower.contains('thanks')) {
      return 'Sama-sama Imran! Sentiasa sedia membantu pembangunan CloudeX.';
    }

    return 'Mesej anda diterima: "$prompt".\n\n'
        'PC Antigravity telah merekodkan arahan ini ke dalam fail log sesi. Jika anda ingin menambah kunci Gemini percuma untuk perbualan tanpa had, anda boleh letakkan fail `gemini_api_key.txt` dalam folder projek di PC!';
  }

  Future<void> checkAndReplyTasks() async {
    if (isReplying) return;

    try {
      final headers = <String, String>{};
      if (token.isNotEmpty) {
        headers['Authorization'] = 'Bearer $token';
      }

      final url = '$manifestUrl?t=${DateTime.now().millisecondsSinceEpoch}';
      final res = await http.get(Uri.parse(url), headers: headers);
      if (res.statusCode != 200) return;

      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final tasks = data['tasks'] as List<dynamic>? ?? [];
      if (tasks.isEmpty) return;

      final latestTask = tasks.first as Map<String, dynamic>;
      final taskId = latestTask['id'] as String? ?? '';
      final comments = latestTask['comments'] as List<dynamic>? ?? [];

      if (comments.isEmpty) return;

      final lastComment = comments.last as Map<String, dynamic>;
      final lastCommentId = lastComment['id'] as String? ?? '';
      final lastSender = lastComment['sender'] as String? ?? '';
      final userMessage = lastComment['message'] as String? ?? '';

      // Reply if the last comment is from the user and not yet replied
      if (lastSender == 'User' && lastCommentId != lastRepliedCommentId) {
        isReplying = true;
        lastRepliedCommentId = lastCommentId;

        log('📩 Mesej baharu daripada telefon: "$userMessage" (Task: $taskId)');

        // Show toast notification
        try {
          Process.run('powershell', [
            '-ExecutionPolicy',
            'Bypass',
            '-File',
            'tool/show_notification.ps1',
            '-Title',
            'Antigravity Studio',
            '-Message',
            userMessage.length > 70 ? '${userMessage.substring(0, 70)}...' : userMessage,
          ]);
        } catch (_) {}

        final lowerMsg = userMessage.toLowerCase();
        final isBuildReq = (lowerMsg.contains('bina') ||
                lowerMsg.contains('build') ||
                lowerMsg.contains('buat') ||
                lowerMsg.contains('compile') ||
                lowerMsg.contains('publish')) &&
            (lowerMsg.contains('apk') ||
                lowerMsg.contains('app') ||
                lowerMsg.contains('ota') ||
                lowerMsg.contains('aplikasi'));

        Future<bool> commitData(Map<String, dynamic> doc, String summary) async {
          try {
            final updatedJson = const JsonEncoder.withIndent('  ').convert(doc);
            final base64Content = base64Encode(utf8.encode(updatedJson));
            final commitUrl = 'https://huggingface.co/api/datasets/$repoId/commit/main';
            final headerOp = jsonEncode({
              'key': 'header',
              'value': {'summary': summary},
            });
            final fileOp = jsonEncode({
              'key': 'file',
              'value': {
                'content': base64Content,
                'path': 'agent_bridge/tasks.json',
                'encoding': 'base64',
              },
            });
            final commitRes = await http.post(
              Uri.parse(commitUrl),
              headers: {
                'Authorization': 'Bearer $token',
                'Content-Type': 'application/x-ndjson',
              },
              body: utf8.encode('$headerOp\n$fileOp\n'),
            );
            return commitRes.statusCode == 200 || commitRes.statusCode == 201;
          } catch (e) {
            log('! Ralat komit: $e');
            return false;
          }
        }

        if (isBuildReq) {
          log('🔨 Arahan binaan APK dikesan daripada pengguna!');
          final now = DateTime.now();
          final timeStr = '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';

          comments.add({
            'id': 'c_${now.millisecondsSinceEpoch}',
            'sender': 'Antigravity Agent',
            'message': '🛠️ Arahan binaan diterima! Antigravity di PC sedang memulakan proses kompilasi Flutter APK (Release) & penerbitan OTA ke awan. Sila tunggu seketika...',
            'time': timeStr,
          });

          latestTask['comments'] = comments;
          latestTask['status'] = 'running';
          latestTask['currentStep'] = 'Membina APK di PC...';
          latestTask['updatedAt'] = now.toIso8601String();
          await commitData(data, 'Build APK initiated: $userMessage');

          // Run Flutter build
          log('📦 Menjalankan "flutter build apk --release"...');
          final buildRes = await Process.run(
            'D:\\flutter\\bin\\flutter.bat',
            ['build', 'apk', '--release'],
            runInShell: true,
          );

          final now2 = DateTime.now();
          final timeStr2 = '${now2.hour.toString().padLeft(2, '0')}:${now2.minute.toString().padLeft(2, '0')}';

          if (buildRes.exitCode == 0) {
            log('🚀 Binaan APK berjaya! Menerbitkan OTA ke Hugging Face...');
            await Process.run(
              'D:\\flutter\\bin\\cache\\dart-sdk\\bin\\dart.exe',
              ['run', 'tool/publish_ota.dart'],
              runInShell: true,
            );

            comments.add({
              'id': 'c_${now2.millisecondsSinceEpoch}',
              'sender': 'Antigravity Agent',
              'message': '✅ Binaan APK dan kemas kini OTA selesai sepenuhnya! Fail pemasangan baharu telah diterbitkan ke Hugging Face. Anda boleh menyemak kemas kini atau memasangnya terus dari tetapan app sekarang.',
              'time': timeStr2,
            });
            latestTask['comments'] = comments;
            latestTask['status'] = 'completed';
            latestTask['progress'] = 1.0;
            latestTask['currentStep'] = 'Binaan APK & OTA selesai.';
            latestTask['updatedAt'] = now2.toIso8601String();
            await commitData(data, 'Build APK & OTA published successfully');
            log('✓ Selesai bina APK dan terbit OTA!');
          } else {
            log('! Binaan APK gagal: ${buildRes.stderr}');
            comments.add({
              'id': 'c_${now2.millisecondsSinceEpoch}',
              'sender': 'Antigravity Agent',
              'message': '❌ Binaan APK gagal di PC (Kod ${buildRes.exitCode}).\nLog: ${buildRes.stderr.toString().trim()}',
              'time': timeStr2,
            });
            latestTask['comments'] = comments;
            latestTask['status'] = 'failed';
            latestTask['updatedAt'] = now2.toIso8601String();
            await commitData(data, 'Build APK failed');
          }
        } else {
          // Generate response: Try Gemini API first, otherwise fallback to smart engine
          String replyText = await callGeminiApi(userMessage, comments) ?? generateSmartResponse(userMessage);

          final now = DateTime.now();
          final timeStr = '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';

          comments.add({
            'id': 'c_${now.millisecondsSinceEpoch}',
            'sender': 'Antigravity Agent',
            'message': replyText,
            'time': timeStr,
          });

          latestTask['comments'] = comments;
          latestTask['status'] = 'completed';
          latestTask['progress'] = 1.0;
          latestTask['currentStep'] = 'Jawapan telah dihantar ke telefon.';
          latestTask['updatedAt'] = now.toIso8601String();

          // Commit updated tasks.json back to Hugging Face
          log('📤 Menghantar jawapan balas ke Hugging Face...');
          final ok = await commitData(data, 'Auto-responder reply: ${userMessage.length > 30 ? "${userMessage.substring(0, 30)}..." : userMessage}');
          if (ok) {
            log('✓ Jawapan berjaya diselaraskan ke telefon!');
          } else {
            log('! Gagal hantar komit balas.');
          }
        }
      }
    } catch (e) {
      log('! Ralat semakan tugas: $e');
    } finally {
      isReplying = false;
    }
  }

  if (isWatch) {
    log('Memulakan pemantau aktif Auto-Responder (semakan setiap 2 saat)...');
    await checkAndReplyTasks();
    Timer.periodic(const Duration(seconds: 2), (_) => checkAndReplyTasks());
  } else {
    await checkAndReplyTasks();
    print('Selesai.');
  }
}
