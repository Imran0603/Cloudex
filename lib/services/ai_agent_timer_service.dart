import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class AiAgentTimerJob {
  final String id;
  final String taskDescription;
  final String? checkUrl;
  final Duration duration;
  final DateTime startedAt;
  final DateTime finishesAt;
  bool completed;
  bool cancelled;
  String? resultSummary;

  AiAgentTimerJob({
    required this.id,
    required this.taskDescription,
    this.checkUrl,
    required this.duration,
    required this.startedAt,
    required this.finishesAt,
    this.completed = false,
    this.cancelled = false,
    this.resultSummary,
  });

  int get remainingSeconds {
    if (completed || cancelled) return 0;
    final diff = finishesAt.difference(DateTime.now()).inSeconds;
    return diff < 0 ? 0 : diff;
  }
}

/// Autonomous Background Timer & Check-Back Engine for ALL CloudeX AI modes
/// (Cloud API & Local On-Device AI).
///
/// Allows the AI Agent to pause, schedule a real background timer, perform a
/// verification check when the timer expires (HTTP API status ping, background
/// job check, or reminder/follow-up), and automatically post the verified
/// result back into the active chat.
class AiAgentTimerService extends ChangeNotifier {
  AiAgentTimerService._();
  static final AiAgentTimerService instance = AiAgentTimerService._();

  final List<AiAgentTimerJob> _jobs = [];
  final Map<String, Timer> _timers = {};
  Timer? _ticker;

  List<AiAgentTimerJob> get activeJobs =>
      _jobs.where((j) => !j.completed && !j.cancelled).toList(growable: false);

  List<AiAgentTimerJob> get allJobs => List.unmodifiable(_jobs);

  /// Parses natural Malaysian Malay / English timer requests such as:
  /// - "set timer 30 saat untuk semak https://cloudex.bytex.work/api/ota/version"
  /// - "tunggu 2 minit lepas tu cek balik kerja ni"
  /// - "tunggu 10s dan ingatkan saya hantar laporan"
  static ({Duration duration, String task, String? url})? parseTimerRequest(
    String prompt,
  ) {
    final trimmed = prompt.trim();
    final lower = trimmed.toLowerCase();
    final hasTimerIntent = RegExp(
      r'\b(timer|tunggu|lepas\s+\d+|selepas\s+\d+|ingatkan\s+.*\d+|cek\s+balik|semak\s+balik|wait\s+\d+|remind\s+me\s+in)\b',
      caseSensitive: false,
    ).hasMatch(lower);
    if (!hasTimerIntent) return null;

    final durMatch = RegExp(
      r'(\d+)\s*(saat|sec|secs|second|seconds|s\b|minit|min|mins|minute|minutes|m\b|jam|hour|hours|h\b)',
      caseSensitive: false,
    ).firstMatch(lower);
    if (durMatch == null) return null;

    final value = int.tryParse(durMatch.group(1) ?? '');
    final unit = (durMatch.group(2) ?? '').toLowerCase();
    if (value == null || value <= 0) return null;

    int totalSeconds;
    if (unit.startsWith('jam') || unit.startsWith('h')) {
      totalSeconds = (value * 3600).clamp(1, 7200);
    } else if (unit.startsWith('min') || unit == 'm') {
      totalSeconds = (value * 60).clamp(1, 7200);
    } else {
      totalSeconds = value.clamp(1, 7200);
    }

    final urlMatch =
        RegExp(r'https?://[^\s<>"]+', caseSensitive: false).firstMatch(trimmed);
    final url = urlMatch?.group(0)?.replaceAll(RegExp(r'[),.;]+$'), '');

    return (
      duration: Duration(seconds: totalSeconds),
      task: trimmed,
      url: url,
    );
  }

  /// Parses an AI-emitted `[[CX_ACTION:agent_timer|<seconds>|<task>]]` tag.
  static ({Duration duration, String task, String? url})? parseActionTag(
    String aiReply,
  ) {
    final m = RegExp(
      r'\[\[CX_ACTION:agent_timer\|(\d+)\|([^\]]+)\]\]',
      caseSensitive: false,
    ).firstMatch(aiReply);
    if (m == null) return null;
    final secs = (int.tryParse(m.group(1) ?? '') ?? 0).clamp(1, 7200);
    final task = (m.group(2) ?? '').trim();
    if (task.isEmpty) return null;
    final urlMatch =
        RegExp(r'https?://[^\s<>"]+', caseSensitive: false).firstMatch(task);
    return (
      duration: Duration(seconds: secs),
      task: task,
      url: urlMatch?.group(0)?.replaceAll(RegExp(r'[),.;]+$'), ''),
    );
  }

  AiAgentTimerJob scheduleTimer({
    required Duration duration,
    required String taskDescription,
    String? checkUrl,
    required Future<void> Function(AiAgentTimerJob job, String checkReport)
        onCompleted,
  }) {
    final now = DateTime.now();
    final job = AiAgentTimerJob(
      id: 'tmr_${now.microsecondsSinceEpoch}',
      taskDescription: taskDescription,
      checkUrl: checkUrl,
      duration: duration,
      startedAt: now,
      finishesAt: now.add(duration),
    );
    _jobs.insert(0, job);
    _ensureTicker();
    notifyListeners();

    _timers[job.id] = Timer(duration, () async {
      _timers.remove(job.id);
      if (job.cancelled) return;
      final report = await _runBackgroundCheck(job);
      job.completed = true;
      job.resultSummary = report;
      _stopTickerIfIdle();
      notifyListeners();
      await onCompleted(job, report);
    });

    return job;
  }

  void cancelJob(String id) {
    _timers.remove(id)?.cancel();
    for (final j in _jobs) {
      if (j.id == id && !j.completed) {
        j.cancelled = true;
      }
    }
    _stopTickerIfIdle();
    notifyListeners();
  }

  void cancelAll() {
    for (final t in _timers.values) {
      t.cancel();
    }
    _timers.clear();
    for (final j in _jobs) {
      if (!j.completed) j.cancelled = true;
    }
    _stopTickerIfIdle();
    notifyListeners();
  }

  Future<String> _runBackgroundCheck(AiAgentTimerJob job) async {
    final url = job.checkUrl;
    if (url != null && url.isNotEmpty) {
      try {
        final sw = Stopwatch()..start();
        final res = await http
            .get(Uri.parse(url))
            .timeout(const Duration(seconds: 8));
        sw.stop();
        final ok = res.statusCode >= 200 && res.statusCode < 400;
        final snippet = res.body.trim().replaceAll(RegExp(r'\s+'), ' ');
        final preview =
            snippet.length > 180 ? '${snippet.substring(0, 180)}...' : snippet;
        return 'Semakan latar belakang selesai untuk `$url`:\n'
            '- **Status:** ${ok ? 'OK (Aktif)' : 'Ralat'} (HTTP ${res.statusCode} · ${sw.elapsedMilliseconds}ms)\n'
            '- **Respons:** `$preview`';
      } catch (e) {
        return 'Semakan latar belakang untuk `$url` gagal dihubungi: $e';
      }
    }
    return 'Timer **${formatDuration(job.duration)}** telah tamat. Semakan susulan untuk tugasan **"${job.taskDescription}"** sedia diteruskan.';
  }

  void _ensureTicker() {
    _ticker ??= Timer.periodic(const Duration(seconds: 1), (_) {
      if (activeJobs.isEmpty) {
        _stopTickerIfIdle();
      } else {
        notifyListeners();
      }
    });
  }

  void _stopTickerIfIdle() {
    if (activeJobs.isEmpty) {
      _ticker?.cancel();
      _ticker = null;
    }
  }

  static String formatDuration(Duration d) {
    final total = d.inSeconds;
    if (total < 60) return '$total saat';
    final mins = total ~/ 60;
    final rem = total % 60;
    return rem == 0 ? '$mins minit' : '$mins minit $rem saat';
  }
}
