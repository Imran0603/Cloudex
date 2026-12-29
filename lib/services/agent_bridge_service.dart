import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/agent_task.dart';
import 'hf_service.dart';
import 'ota_notification_service.dart';

/// Multitask Autonomous Agent Bridge Service
/// Supports instant chat, task checkpoints, undo, cancel, background cloud sync, and OTA deployment.
class AgentBridgeService extends ChangeNotifier {
  static final AgentBridgeService _instance = AgentBridgeService._internal();
  factory AgentBridgeService() => _instance;
  AgentBridgeService._internal();

  List<AgentTask> _tasks = [];
  final List<AgentTask> _undoHistory = [];
  String? _activeTaskId;
  bool _isLoading = false;
  bool _isSending = false;
  bool _isGenerating = false;
  bool _isWaitingForPcReply = false; // true = burst polling aktif
  String _uploadStatus = '';
  double _uploadProgress = 0.0;
  Timer? _pollingTimer;
  Timer? _burstTimer; // burst polling selepas hantar mesej
  int _burstCount = 0;
  String? _lastUserCommentId; // untuk detect bila PC dah jawab
  String? _repoId;
  String? _token;

  List<AgentTask> get tasks => List.unmodifiable(_tasks);
  AgentTask? get activeTask {
    if (_activeTaskId != null) {
      try {
        return _tasks.firstWhere((t) => t.id == _activeTaskId);
      } catch (_) {}
    }
    return _tasks.isNotEmpty ? _tasks.first : null;
  }

  bool get isLoading => _isLoading;
  bool get isSending => _isSending;
  bool get isGenerating => _isGenerating;
  bool get isWaitingForPcReply => _isWaitingForPcReply;
  bool get canUndo => _undoHistory.isNotEmpty;
  String get uploadStatus => _uploadStatus;
  double get uploadProgress => _uploadProgress;

  static const String _tasksFilePath = 'agent_bridge/tasks.json';
  static const String _attachmentsDir = 'agent_bridge/attachments';
  static const String _localPrefsKey = 'cloudex_agent_tasks_cache_v2';

  /// Initialize service, load cache, and start background sync
  Future<void> init({required String repoId, String token = ''}) async {
    _repoId = repoId;
    _token = token;
    await _loadFromLocalCache();
    await fetchTasks(repoId: repoId, token: token);
    startPolling(repoId: repoId, token: token);
  }

  /// Start periodic sync timer — default 2 saat (lebih laju dari 8 saat sebelum ini)
  void startPolling({
    required String repoId,
    String token = '',
    Duration interval = const Duration(seconds: 2),
  }) {
    _pollingTimer?.cancel();
    _pollingTimer = Timer.periodic(interval, (_) {
      fetchTasks(repoId: repoId, token: token, silent: true);
    });
  }

  /// Burst polling — poll setiap 1 saat selama max 30 saat selepas hantar mesej
  /// Berhenti secara automatik bila jawapan PC diterima
  void _startBurstPolling() {
    _burstTimer?.cancel();
    _burstCount = 0;
    _isWaitingForPcReply = true;
    notifyListeners();

    _burstTimer = Timer.periodic(const Duration(seconds: 1), (_) async {
      _burstCount++;

      if (_repoId != null) {
        await fetchTasks(
          repoId: _repoId!,
          token: _token ?? '',
          silent: true,
          checkForPcReply: true,
        );
      }

      // Berhenti selepas 30 saat jika tiada respons dari PC
      if (_burstCount >= 30 && _isWaitingForPcReply) {
        _burstTimer?.cancel();
        _burstTimer = null;
        _isWaitingForPcReply = false;
        _isGenerating = false;

        final cur = activeTask;
        if (cur != null &&
            cur.comments.isNotEmpty &&
            cur.comments.last.sender == 'User') {
          final timeoutComment = AgentComment(
            id: 'c_${DateTime.now().millisecondsSinceEpoch}',
            sender: 'Antigravity Agent',
            message:
                '⚠️ Antigravity PC did not respond within 30 seconds. Make sure the PC daemon (agent_bridge_daemon) is running.',
            time: DateFormat('HH:mm').format(DateTime.now()),
          );
          final updatedComments = List<AgentComment>.from(cur.comments)
            ..add(timeoutComment);
          final updated = cur.copyWith(
              comments: updatedComments,
              status: 'pending',
              currentStep: 'Waiting for PC connection');
          final idx = _tasks.indexWhere((t) => t.id == cur.id);
          if (idx != -1) _tasks[idx] = updated;
          _saveToLocalCache();
        }
        notifyListeners();
      }
    });
  }

  void _stopBurstPolling() {
    _burstTimer?.cancel();
    _burstTimer = null;
    _isWaitingForPcReply = false;
    _isGenerating = false;
    notifyListeners();
  }

  void stopPolling() {
    _pollingTimer?.cancel();
    _pollingTimer = null;
    _stopBurstPolling();
  }

  void setActiveTask(String taskId) {
    _activeTaskId = taskId;
    notifyListeners();
  }

  /// Ensures an active task always exists in memory and returns it
  AgentTask ensureActiveTask(
      {String defaultPrompt = 'Antigravity Studio Session'}) {
    final cur = activeTask;
    if (cur != null) return cur;

    final now = DateTime.now();
    final newId = 'session_${now.millisecondsSinceEpoch}';
    final newTask = AgentTask(
      id: newId,
      createdAt: now,
      updatedAt: now,
      prompt: defaultPrompt,
      attachments: [],
      status: 'idle',
      progress: 1.0,
      currentStep: 'Ready to help.',
      logs: [
        AgentLog(
          time: DateFormat('HH:mm:ss').format(now),
          message: 'Session started.',
          type: 'info',
        ),
      ],
      comments: [
        AgentComment(
          id: 'c_${now.millisecondsSinceEpoch}',
          sender: 'Antigravity Agent',
          message:
              'Hello! I am your Antigravity Studio AI assistant. How can I help you today?',
          time: DateFormat('HH:mm').format(now),
        ),
      ],
    );

    _tasks.insert(0, newTask);
    _activeTaskId = newId;
    _saveToLocalCache();
    notifyListeners();
    return newTask;
  }

  /// Add a comment to active task safely and notify all UI listeners
  void addCommentToActiveTask(AgentComment comment) {
    final cur = ensureActiveTask();
    final updatedComments = List<AgentComment>.from(cur.comments)..add(comment);
    final updated = cur.copyWith(
      comments: updatedComments,
      updatedAt: DateTime.now(),
    );
    final idx = _tasks.indexWhere((t) => t.id == cur.id);
    if (idx != -1) {
      _tasks[idx] = updated;
    } else {
      _tasks.insert(0, updated);
      _activeTaskId = updated.id;
    }
    _saveToLocalCache();
    notifyListeners();
  }

  /// Clear messages in active session
  void clearActiveTaskComments() {
    final cur = activeTask;
    if (cur != null) {
      final updated = cur.copyWith(comments: [], logs: []);
      final idx = _tasks.indexWhere((t) => t.id == cur.id);
      if (idx != -1) _tasks[idx] = updated;
      _saveToLocalCache();
      notifyListeners();
    }
  }

  /// Start a new session / conversation
  void createNewSession() {
    final now = DateTime.now();
    final newId = 'session_${now.millisecondsSinceEpoch}';
    final newTask = AgentTask(
      id: newId,
      createdAt: now,
      updatedAt: now,
      prompt: 'New Antigravity Agent Session',
      attachments: [],
      status: 'completed',
      progress: 1.0,
      currentStep: 'Ready to help.',
      logs: [
        AgentLog(
          time: DateFormat('HH:mm:ss').format(now),
          message:
              'A new session has started. Chat with the assistant or ask it to update the code.',
          type: 'info',
        ),
      ],
      comments: [
        AgentComment(
          id: 'c_${now.millisecondsSinceEpoch}',
          sender: 'Antigravity Agent',
          message:
              'Hello! I am your Antigravity autonomous assistant. You can ask questions, review code, or request updates to CloudeX.',
          time: DateFormat('HH:mm').format(now),
        ),
      ],
    );

    _tasks.insert(0, newTask);
    _activeTaskId = newId;
    _saveToLocalCache();
    notifyListeners();
  }

  /// Cancel current ongoing task or generation
  Future<void> cancelCurrentTask(
      {required String repoId, String token = ''}) async {
    final cur = activeTask;
    if (cur == null) return;

    _isSending = false;
    _isGenerating = false;

    final now = DateTime.now();
    final timeStr = DateFormat('HH:mm:ss').format(now);

    final updatedLogs = List<AgentLog>.from(cur.logs)
      ..add(AgentLog(
          time: timeStr,
          message: '⚠️ Task cancelled by user.',
          type: 'warning'));

    final updatedComments = List<AgentComment>.from(cur.comments)
      ..add(AgentComment(
        id: 'c_${now.millisecondsSinceEpoch}',
        sender: 'Antigravity Agent',
        message: 'The task was cancelled at your request.',
        time: DateFormat('HH:mm').format(now),
      ));

    final updated = cur.copyWith(
      status: 'cancelled',
      currentStep: 'Cancelled by user',
      progress: 0.0,
      logs: updatedLogs,
      comments: updatedComments,
      updatedAt: now,
    );

    final index = _tasks.indexWhere((t) => t.id == cur.id);
    if (index != -1) {
      _tasks[index] = updated;
    }

    notifyListeners();
    await _saveToLocalCache();

    if (token.isNotEmpty && repoId.isNotEmpty) {
      unawaited(_commitTasksToHf(repoId: repoId, token: token));
    }
  }

  /// Undo the last message or restore the previous task checkpoint
  Future<void> undoLastAction(
      {required String repoId, String token = ''}) async {
    if (_undoHistory.isNotEmpty) {
      final previous = _undoHistory.removeLast();
      final index = _tasks.indexWhere((t) => t.id == previous.id);
      if (index != -1) {
        _tasks[index] = previous;
      } else {
        _tasks.insert(0, previous);
      }
      _activeTaskId = previous.id;
      notifyListeners();
      await _saveToLocalCache();
      if (token.isNotEmpty && repoId.isNotEmpty) {
        unawaited(_commitTasksToHf(repoId: repoId, token: token));
      }
      return;
    }

    final cur = activeTask;
    if (cur == null || cur.comments.length <= 1) return;

    final updatedComments = List<AgentComment>.from(cur.comments);
    // Remove the last 1 or 2 comments (user + reply)
    updatedComments.removeLast();
    if (updatedComments.isNotEmpty && !updatedComments.last.isAgent) {
      updatedComments.removeLast();
    }

    final now = DateTime.now();
    final updated = cur.copyWith(
      comments: updatedComments,
      updatedAt: now,
    );

    final index = _tasks.indexWhere((t) => t.id == cur.id);
    if (index != -1) {
      _tasks[index] = updated;
    }

    notifyListeners();
    await _saveToLocalCache();
    if (token.isNotEmpty && repoId.isNotEmpty) {
      unawaited(_commitTasksToHf(repoId: repoId, token: token));
    }
  }

  /// Fetch tasks list from Hugging Face dataset
  Future<void> fetchTasks({
    required String repoId,
    String token = '',
    bool silent = false,
    bool checkForPcReply = false,
  }) async {
    if (repoId.isEmpty) return;

    if (!silent) {
      _isLoading = true;
      notifyListeners();
    }

    try {
      final manifestUrl =
          'https://huggingface.co/datasets/$repoId/raw/main/$_tasksFilePath?t=${DateTime.now().millisecondsSinceEpoch}';
      final headers = <String, String>{};
      if (token.isNotEmpty) {
        headers['Authorization'] = 'Bearer ${token.trim()}';
      }

      final res = await http.get(Uri.parse(manifestUrl), headers: headers);
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        List<dynamic> listData = [];
        if (decoded is List) {
          listData = decoded;
        } else if (decoded is Map<String, dynamic> &&
            decoded['tasks'] is List) {
          listData = decoded['tasks'] as List<dynamic>;
          if (decoded['active_task_id'] != null && _activeTaskId == null) {
            _activeTaskId = decoded['active_task_id'] as String;
          }
        }

        final remoteTasks = listData
            .map((e) => AgentTask.fromJson(e as Map<String, dynamic>))
            .toList();

        // Check for newly completed tasks or new agent comments to trigger notifications
        _checkForStatusChanges(remoteTasks);

        // Detect kalau PC dah hantar jawapan balik (burst polling stop)
        if (checkForPcReply &&
            _isWaitingForPcReply &&
            _lastUserCommentId != null) {
          final activeRemote =
              remoteTasks.where((t) => t.id == _activeTaskId).firstOrNull;
          if (activeRemote != null) {
            final lastComment = activeRemote.comments.isNotEmpty
                ? activeRemote.comments.last
                : null;
            if (lastComment != null &&
                lastComment.isAgent &&
                lastComment.id != _lastUserCommentId) {
              // PC dah jawab — hentikan burst polling
              _stopBurstPolling();
              debugPrint(
                  '[AgentBridge] PC reply diterima. Burst polling dihentikan.');
            }
          }
        }

        if (remoteTasks.isNotEmpty) {
          _tasks = remoteTasks;
          await _saveToLocalCache();
        }
      }
    } catch (e) {
      debugPrint('[AgentBridge] Error fetching tasks: $e');
    } finally {
      if (!silent) {
        _isLoading = false;
      }
      notifyListeners();
    }
  }

  void _checkForStatusChanges(List<AgentTask> newTasks) {
    for (final newTask in newTasks) {
      final oldTask = _tasks.where((t) => t.id == newTask.id).firstOrNull;
      if (oldTask != null) {
        // Trigger notification when OTA becomes ready
        if (!oldTask.isOtaReady && newTask.isOtaReady) {
          OtaNotificationService.showUpdateReadyNotification(
            versionName:
                newTask.otaVersion.isNotEmpty ? newTask.otaVersion : 'latest',
            notes: newTask.currentStep.isNotEmpty
                ? newTask.currentStep
                : 'A new update is ready to install!',
          );
        }
        // Trigger notification if new comment from Agent
        if (newTask.comments.length > oldTask.comments.length) {
          final lastComment = newTask.comments.last;
          if (lastComment.isAgent) {
            OtaNotificationService.showAgentMessageNotification(
              title: 'Antigravity Agent',
              message: lastComment.message,
              taskId: newTask.id,
            );
          }
        }
      }
    }
  }

  /// Instant Interactive Chat or Project Task Execution
  Future<void> sendChatMessage({
    required String text,
    List<File> attachments = const [],
    required String repoId,
    required String token,
  }) async {
    final cleanText = text.trim();
    if (cleanText.isEmpty && attachments.isEmpty) return;

    final now = DateTime.now();
    final timeStr = DateFormat('HH:mm:ss').format(now);
    final isNewTaskRequired = attachments.isNotEmpty ||
        cleanText.toLowerCase().contains('update') ||
        cleanText.toLowerCase().contains('tukar') ||
        cleanText.toLowerCase().contains('ubah') ||
        cleanText.toLowerCase().contains('baiki') ||
        cleanText.toLowerCase().contains('buat') ||
        cleanText.toLowerCase().contains('bina');

    // Snapshot current state for undo
    if (activeTask != null) {
      _undoHistory.add(activeTask!);
      if (_undoHistory.length > 10) _undoHistory.removeAt(0);
    }

    _isGenerating = true;
    notifyListeners();

    // 1. Optimistic UI: Add user comment immediately (0 delay)
    final userComment = AgentComment(
      id: 'c_${now.millisecondsSinceEpoch}',
      sender: 'User',
      message: cleanText.isNotEmpty ? cleanText : '(Sending file attachment)',
      time: DateFormat('HH:mm').format(now),
    );

    AgentTask current = activeTask ??
        AgentTask(
          id: 'task_${now.millisecondsSinceEpoch}',
          createdAt: now,
          updatedAt: now,
          prompt: cleanText,
          attachments: [],
          status: 'pending',
          logs: [],
          comments: [],
        );

    final updatedComments = List<AgentComment>.from(current.comments)
      ..add(userComment);
    final updatedLogs = List<AgentLog>.from(current.logs)
      ..add(AgentLog(
          time: timeStr, message: 'User: $cleanText', type: 'info'));

    current = current.copyWith(
      prompt: current.prompt.isEmpty ? cleanText : current.prompt,
      comments: updatedComments,
      logs: updatedLogs,
      status: 'analyzing',
      progress: 0.30,
      currentStep: 'Waiting for response from Antigravity PC...',
      updatedAt: now,
    );

    final idx = _tasks.indexWhere((t) => t.id == current.id);
    if (idx != -1) {
      _tasks[idx] = current;
    } else {
      _tasks.insert(0, current);
      _activeTaskId = current.id;
    }

    _isGenerating = false;
    _isWaitingForPcReply = true;
    notifyListeners();
    await _saveToLocalCache();

    // 2. Background Cloud Sync & Burst Polling for PC response
    if (token.isNotEmpty && repoId.isNotEmpty) {
      _lastUserCommentId = userComment.id;

      unawaited(_backgroundUploadAndCommit(
        task: current,
        attachments: attachments,
        repoId: repoId,
        token: token,
      ));

      // Mula burst polling untuk pantau jawapan dari PC setiap 1 saat
      _startBurstPolling();
    } else {
      // Local fallback / offline assistant response
      final smartReply = _generateSmartResponse(cleanText, isNewTaskRequired);
      final aiComment = AgentComment(
        id: 'c_${DateTime.now().millisecondsSinceEpoch}',
        sender: 'Antigravity Agent',
        message: smartReply,
        time: DateFormat('HH:mm').format(DateTime.now()),
      );
      final withAi = current.copyWith(
        comments: List<AgentComment>.from(current.comments)..add(aiComment),
        status: 'completed',
        progress: 1.0,
        currentStep: 'Completed (Local Mode)',
        updatedAt: DateTime.now(),
      );
      final idx2 = _tasks.indexWhere((t) => t.id == current.id);
      if (idx2 != -1) {
        _tasks[idx2] = withAi;
      }
      _isWaitingForPcReply = false;
      notifyListeners();
      await _saveToLocalCache();
    }
  }

  /// Smart Context-Aware Assistant Engine for mobile chat
  String generateSmartResponse(String prompt, [bool isCodeTask = false]) =>
      _generateSmartResponse(prompt, isCodeTask);

  String _generateSmartResponse(String prompt, bool isCodeTask) {
    final lower = prompt.toLowerCase();

    if (lower.contains('hai') ||
        lower.contains('hello') ||
        lower.contains('salam')) {
      return 'Hello! I am your Antigravity Autonomous Agent. What features or improvements would you like to discuss or build in CloudeX today?';
    }

    if (lower.contains('who are you') || lower.contains('what can you do')) {
      return 'I am the Antigravity Autonomous Agent integrated directly into CloudeX. I can:\n'
          '• Answer technical and architectural questions\n'
          '• Review screenshots of errors and designs\n'
          '• Coordinate Flutter code changes with your PC\n'
          '• Publish new APK builds via 1-tap OTA updates.';
    }

    if (isCodeTask) {
      return 'Understood! Your instruction has been logged in the Antigravity workflow:\n\n'
          '📌 **Action:** Analyzing the related CloudeX components.\n'
          '⚡ **Status:** The PC monitor is preparing the code files. Tap **Cancel** at any time to stop.';
    }

    if (lower.contains('thank') || lower.contains('tq')) {
      return 'You’re welcome! I’m here to help make CloudeX better.';
    }

    return 'Received your message: "$prompt". Processing this request in the Antigravity session. Feel free to ask follow-up questions or provide additional instructions!';
  }

  /// Submit a full development task with image attachments
  Future<AgentTask?> submitTask({
    required String prompt,
    required List<File> attachmentFiles,
    required String repoId,
    required String token,
  }) async {
    await sendChatMessage(
      text: prompt,
      attachments: attachmentFiles,
      repoId: repoId,
      token: token,
    );
    return activeTask;
  }

  /// Add comment to existing task discussion
  Future<void> sendComment({
    required String taskId,
    required String message,
    required String repoId,
    required String token,
    String sender = 'User',
  }) async {
    await sendChatMessage(
      text: message,
      repoId: repoId,
      token: token,
    );
  }

  /// Background upload attachments and commit to Hugging Face
  Future<void> _backgroundUploadAndCommit({
    required AgentTask task,
    required List<File> attachments,
    required String repoId,
    required String token,
  }) async {
    try {
      final List<AgentAttachment> uploaded = List.from(task.attachments);
      final now = DateTime.now();

      for (var i = 0; i < attachments.length; i++) {
        final file = attachments[i];
        final fileName = file.uri.pathSegments.last;
        _uploadStatus = 'Uploading $fileName...';
        _uploadProgress = (i + 1) / attachments.length;
        notifyListeners();

        final cleanName = fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
        final targetPath =
            '$_attachmentsDir/${now.millisecondsSinceEpoch}_$cleanName';

        final ext = cleanName.contains('.')
            ? cleanName.split('.').last.toLowerCase()
            : '';
        final isImage = ['jpg', 'jpeg', 'png', 'webp', 'gif'].contains(ext);
        final isVideo = ['mp4', 'mov', 'webm'].contains(ext);
        final type = isImage ? 'image' : (isVideo ? 'video' : 'file');

        await HfService.uploadFile(
          repoId: repoId,
          token: token,
          file: file,
          targetPath: targetPath,
          commitMessage: 'Agent attachment: $cleanName',
        );

        final url =
            'https://huggingface.co/datasets/$repoId/resolve/main/$targetPath';
        uploaded.add(AgentAttachment(
          name: fileName,
          url: url,
          localPath: file.path,
          type: type,
          size: await file.length(),
        ));
      }

      if (uploaded.length != task.attachments.length) {
        final index = _tasks.indexWhere((t) => t.id == task.id);
        if (index != -1) {
          _tasks[index] = _tasks[index].copyWith(attachments: uploaded);
          notifyListeners();
          await _saveToLocalCache();
        }
      }

      await _commitTasksToHf(repoId: repoId, token: token);
    } catch (e) {
      debugPrint('[AgentBridge] Background sync error: $e');
    }
  }

  /// Update task status/progress
  Future<void> updateTaskProgress({
    required String taskId,
    required String status,
    required double progress,
    required String currentStep,
    String? logMessage,
    String? agentComment,
    String? otaVersion,
    bool isOtaReady = false,
    required String repoId,
    required String token,
  }) async {
    final index = _tasks.indexWhere((t) => t.id == taskId);
    if (index == -1) return;

    final now = DateTime.now();
    final timeStr = DateFormat('HH:mm:ss').format(now);
    final cur = _tasks[index];

    final updatedLogs = List<AgentLog>.from(cur.logs);
    if (logMessage != null && logMessage.isNotEmpty) {
      updatedLogs.add(AgentLog(time: timeStr, message: logMessage));
    }

    final updatedComments = List<AgentComment>.from(cur.comments);
    if (agentComment != null && agentComment.isNotEmpty) {
      updatedComments.add(AgentComment(
        id: 'c_${now.millisecondsSinceEpoch}',
        sender: 'Antigravity Agent',
        message: agentComment,
        time: DateFormat('HH:mm').format(now),
      ));
    }

    _tasks[index] = cur.copyWith(
      status: status,
      progress: progress,
      currentStep: currentStep,
      logs: updatedLogs,
      comments: updatedComments,
      otaVersion: otaVersion ?? cur.otaVersion,
      isOtaReady: isOtaReady || cur.isOtaReady,
      updatedAt: now,
    );

    notifyListeners();
    await _saveToLocalCache();

    if (isOtaReady) {
      OtaNotificationService.showUpdateReadyNotification(
        versionName: otaVersion ?? '1.0.2',
        notes: currentStep,
      );
    }

    if (token.isNotEmpty && repoId.isNotEmpty) {
      unawaited(_commitTasksToHf(repoId: repoId, token: token));
    }
  }

  /// Commit tasks to Hugging Face
  Future<void> _commitTasksToHf(
      {required String repoId, required String token}) async {
    try {
      final payload = {
        'active_task_id': _activeTaskId,
        'updated_at': DateTime.now().toIso8601String(),
        'tasks': _tasks.map((t) => t.toJson()).toList(),
      };

      final jsonStr = const JsonEncoder.withIndent('  ').convert(payload);
      final base64Content = base64Encode(utf8.encode(jsonStr));

      final commitUrl =
          'https://huggingface.co/api/datasets/$repoId/commit/main';
      final headerOp = jsonEncode({
        'key': 'header',
        'value': {'summary': 'Update Antigravity Studio tasks: $_activeTaskId'},
      });

      final fileOp = jsonEncode({
        'key': 'file',
        'value': {
          'content': base64Content,
          'path': _tasksFilePath,
          'encoding': 'base64',
        },
      });

      await http.post(
        Uri.parse(commitUrl),
        headers: {
          'Authorization': 'Bearer ${token.trim()}',
          'Content-Type': 'application/x-ndjson',
        },
        body: utf8.encode('$headerOp\n$fileOp\n'),
      );
    } catch (e) {
      debugPrint('[AgentBridge] Commit error: $e');
    }
  }

  Future<void> _loadFromLocalCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final str = prefs.getString(_localPrefsKey);
      if (str != null && str.isNotEmpty) {
        final decoded = jsonDecode(str) as List<dynamic>;
        _tasks = decoded
            .map((e) => AgentTask.fromJson(e as Map<String, dynamic>))
            .toList();
        if (_tasks.isNotEmpty && _activeTaskId == null) {
          _activeTaskId = _tasks.first.id;
        }
      }
    } catch (_) {}
  }

  Future<void> _saveToLocalCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final str = jsonEncode(_tasks.map((t) => t.toJson()).toList());
      await prefs.setString(_localPrefsKey, str);
    } catch (_) {}
  }

  @override
  void dispose() {
    _pollingTimer?.cancel();
    _burstTimer?.cancel();
    super.dispose();
  }
}
