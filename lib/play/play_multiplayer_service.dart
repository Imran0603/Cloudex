import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:web_socket_channel/web_socket_channel.dart';
import '../models/quiz_learning_model.dart';
import '../services/account_service.dart';
import '../services/backend_gateway_service.dart';
import '../services/learn_service.dart';
import 'play_engine_service.dart';
import 'play_game_models.dart';
import 'play_question_bank.dart';

class DuelPlayerState {
  final String userId;
  final String displayName;
  final int score;
  final int correctCount;
  final int answeredCount;
  final bool finished;

  const DuelPlayerState({
    required this.userId,
    required this.displayName,
    required this.score,
    required this.correctCount,
    required this.answeredCount,
    required this.finished,
  });

  factory DuelPlayerState.fromJson(Map<String, dynamic> json) {
    return DuelPlayerState(
      userId: json['userId']?.toString() ?? '',
      displayName: json['displayName']?.toString() ?? 'Player',
      score: (json['score'] as num?)?.toInt() ?? 0,
      correctCount: (json['correctCount'] as num?)?.toInt() ?? 0,
      answeredCount: (json['answeredCount'] as num?)?.toInt() ?? 0,
      finished: json['finished'] == true,
    );
  }
}

class DuelQuestionItem {
  final String id;
  final String question;
  final List<String> options;
  final String difficulty;
  final String explanation;

  const DuelQuestionItem({
    required this.id,
    required this.question,
    required this.options,
    required this.difficulty,
    required this.explanation,
  });

  factory DuelQuestionItem.fromJson(Map<String, dynamic> json) {
    return DuelQuestionItem(
      id: json['id']?.toString() ?? '',
      question: json['question']?.toString() ?? '',
      options: (json['options'] as List?)?.map((e) => e.toString()).toList() ??
          const [],
      difficulty: json['difficulty']?.toString() ?? 'Medium',
      explanation: json['explanation']?.toString() ?? '',
    );
  }
}

class DuelRoomState {
  final String roomId;
  final String roomCode;
  final String courseId;
  final String courseTitle;
  final int timePerQuestionSec;
  final String status; // waiting, active, completed
  final String? winnerId;
  final List<DuelPlayerState> players;
  final List<DuelQuestionItem> questions;

  const DuelRoomState({
    required this.roomId,
    required this.roomCode,
    required this.courseId,
    required this.courseTitle,
    required this.timePerQuestionSec,
    required this.status,
    this.winnerId,
    required this.players,
    required this.questions,
  });

  factory DuelRoomState.fromJson(Map<String, dynamic> json) {
    final pMap = (json['players'] as Map?) ?? const {};
    final players = pMap.values
        .whereType<Map>()
        .map((m) => DuelPlayerState.fromJson(Map<String, dynamic>.from(m)))
        .toList();
    final qs = (json['questions'] as List? ?? const [])
        .whereType<Map>()
        .map((m) => DuelQuestionItem.fromJson(Map<String, dynamic>.from(m)))
        .toList();
    return DuelRoomState(
      roomId: json['roomId']?.toString() ?? '',
      roomCode: json['roomCode']?.toString() ?? '',
      courseId: json['courseId']?.toString() ?? 'all',
      courseTitle: json['courseTitle']?.toString() ?? 'All Subjects',
      timePerQuestionSec: (json['timePerQuestionSec'] as num?)?.toInt() ?? 20,
      status: json['status']?.toString() ?? 'waiting',
      winnerId: json['winnerId']?.toString(),
      players: players,
      questions: qs,
    );
  }
}

class DuelHistoryEntry {
  final String roomId;
  final String roomCode;
  final String courseTitle;
  final int score;
  final int correctCount;
  final int totalQuestions;
  final String? winnerId;

  const DuelHistoryEntry({
    required this.roomId,
    required this.roomCode,
    required this.courseTitle,
    required this.score,
    required this.correctCount,
    required this.totalQuestions,
    this.winnerId,
  });

  factory DuelHistoryEntry.fromJson(Map<String, dynamic> json) {
    return DuelHistoryEntry(
      roomId: json['roomId']?.toString() ?? '',
      roomCode: json['roomCode']?.toString() ?? '',
      courseTitle: json['courseTitle']?.toString() ?? 'All Subjects',
      score: (json['score'] as num?)?.toInt() ?? 0,
      correctCount: (json['correctCount'] as num?)?.toInt() ?? 0,
      totalQuestions: (json['totalQuestions'] as num?)?.toInt() ?? 0,
      winnerId: json['winnerId']?.toString(),
    );
  }
}

class TournamentEntry {
  final String id;
  final String title;
  final String courseTitle;
  final int maxParticipants;
  final int rewardXp;
  final String round;
  final String scheduledAtIso;
  final List<({String userId, String displayName})> participants;
  final List<({String userId, String displayName, int score, int correctCount})>
      standings;
  final List<DuelQuestionItem> questions;

  const TournamentEntry({
    required this.id,
    required this.title,
    required this.courseTitle,
    required this.maxParticipants,
    required this.rewardXp,
    required this.round,
    required this.scheduledAtIso,
    required this.participants,
    required this.standings,
    required this.questions,
  });

  factory TournamentEntry.fromJson(Map<String, dynamic> json) {
    final partList = (json['participants'] as List? ?? const [])
        .whereType<Map>()
        .map((m) => (
              userId: m['userId']?.toString() ?? '',
              displayName: m['displayName']?.toString() ?? 'Learner',
            ))
        .toList();
    final subMap = (json['submissions'] as Map?) ?? const {};
    final standings = subMap.values
        .whereType<Map>()
        .map((m) => (
              userId: m['userId']?.toString() ?? '',
              displayName: m['displayName']?.toString() ?? 'Learner',
              score: (m['score'] as num?)?.toInt() ?? 0,
              correctCount: (m['correctCount'] as num?)?.toInt() ?? 0,
            ))
        .toList()
      ..sort((a, b) => b.score.compareTo(a.score));
    final qs = (json['questions'] as List? ?? const [])
        .whereType<Map>()
        .map((m) => DuelQuestionItem.fromJson(Map<String, dynamic>.from(m)))
        .toList();
    return TournamentEntry(
      id: json['id']?.toString() ?? '',
      title: json['title']?.toString() ?? 'Tournament',
      courseTitle: json['courseTitle']?.toString() ?? 'All Subjects',
      maxParticipants: (json['maxParticipants'] as num?)?.toInt() ?? 32,
      rewardXp: (json['rewardXp'] as num?)?.toInt() ?? 300,
      round: json['round']?.toString() ?? 'qualifiers',
      scheduledAtIso: json['scheduledAtIso']?.toString() ?? '',
      participants: partList,
      standings: standings,
      questions: qs,
    );
  }
}

class PlayArenaLeaderboardRow {
  final String userId;
  final String displayName;
  final int score;
  final int wins;
  final int matches;

  const PlayArenaLeaderboardRow({
    required this.userId,
    required this.displayName,
    required this.score,
    required this.wins,
    required this.matches,
  });

  factory PlayArenaLeaderboardRow.fromJson(Map<String, dynamic> json) {
    return PlayArenaLeaderboardRow(
      userId: json['userId']?.toString() ?? '',
      displayName: json['displayName']?.toString() ?? 'Player',
      score: (json['score'] as num?)?.toInt() ?? 0,
      wins: (json['wins'] as num?)?.toInt() ?? 0,
      matches: (json['matches'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Client for CloudeX Learn server-authoritative Quiz Duels & Tournaments.
class PlayMultiplayerService extends ChangeNotifier {
  static const String _playArenaBase = 'https://cloudex.bytex.work';
  static final PlayMultiplayerService instance =
      PlayMultiplayerService._internal();
  factory PlayMultiplayerService() => instance;
  PlayMultiplayerService._internal();

  WebSocketChannel? _ws;

  String get _baseHttp {
    final gw = BackendGatewayService.instance.cloudflareWorkerUrl.trim();
    return gw.isNotEmpty ? gw : _playArenaBase;
  }

  Map<String, String> _headers() {
    final acc = AccountService.instance.account;
    final idToken =
        (BackendGatewayService.instance.firebaseIdToken ?? '').trim();
    return {
      'Content-Type': 'application/json',
      if (idToken.isNotEmpty) 'Authorization': 'Bearer $idToken',
      if (acc.cloudexId.isNotEmpty) 'X-CloudeX-Id': acc.cloudexId,
    };
  }

  String _uid() {
    final id = AccountService.instance.account.cloudexId.trim();
    return id.isNotEmpty ? id : 'guest_${DateTime.now().millisecondsSinceEpoch % 10000}';
  }

  String _displayName() {
    final name = AccountService.instance.account.displayName.trim();
    return name.isNotEmpty ? name : _uid();
  }

  List<Map<String, dynamic>> _buildQuestionPayload(String courseId, int count) {
    final scoped = PlayQuestionBank(LearnService.instance).queryScopedQuestions(
      scopeId: courseId,
      shuffle: true,
      limit: count,
    );
    return scoped
        .map((s) => {
              'id': s.question.id,
              'question': s.question.question,
              'options': s.question.options,
              'correctOptionIndex': s.question.correctOptionIndex,
              'sampleAnswer': s.question.sampleAnswer,
              'acceptableAnswers': s.question.acceptableAnswers,
              'difficulty': s.question.difficulty,
              'type': s.question.type.name,
              'explanation': s.question.explanation,
            })
        .toList();
  }

  Future<DuelRoomState> createDuelRoom({
    String courseId = 'all',
    int questionCount = 6,
  }) async {
    final qs = _buildQuestionPayload(courseId, questionCount);
    final res = await http
        .post(
          Uri.parse('$_baseHttp/api/learn/duels/create'),
          headers: _headers(),
          body: jsonEncode({
            'hostId': _uid(),
            'hostName': _displayName(),
            'courseId': courseId,
            'courseTitle': PlayQuestionBank().scopeLabel(courseId),
            'timePerQuestionSec': 20,
            'questions': qs,
          }),
        )
        .timeout(const Duration(seconds: 12));
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    if (res.statusCode >= 400 || body['ok'] != true) {
      throw Exception(body['error']?.toString() ?? 'Failed to create duel');
    }
    return DuelRoomState.fromJson(
      Map<String, dynamic>.from(body['room'] as Map),
    );
  }

  Future<({bool matched, DuelRoomState room})> matchmakeDuel({
    String courseId = 'all',
    int questionCount = 6,
  }) async {
    final qs = _buildQuestionPayload(courseId, questionCount);
    final res = await http
        .post(
          Uri.parse('$_baseHttp/api/learn/duels/matchmake'),
          headers: _headers(),
          body: jsonEncode({
            'userId': _uid(),
            'displayName': _displayName(),
            'courseId': courseId,
            'courseTitle': PlayQuestionBank().scopeLabel(courseId),
            'timePerQuestionSec': 20,
            'questions': qs,
          }),
        )
        .timeout(const Duration(seconds: 12));
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    if (res.statusCode >= 400 || body['ok'] != true) {
      throw Exception(body['error']?.toString() ?? 'Matchmaking failed');
    }
    return (
      matched: body['matched'] == true,
      room: DuelRoomState.fromJson(
        Map<String, dynamic>.from(body['room'] as Map),
      ),
    );
  }

  Future<DuelRoomState> joinDuelByCode(String roomCode) async {
    final res = await http
        .post(
          Uri.parse('$_baseHttp/api/learn/duels/join'),
          headers: _headers(),
          body: jsonEncode({
            'userId': _uid(),
            'displayName': _displayName(),
            'roomCode': roomCode.trim().toUpperCase(),
          }),
        )
        .timeout(const Duration(seconds: 12));
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    if (res.statusCode >= 400 || body['ok'] != true) {
      throw Exception(body['error']?.toString() ?? 'Room code not found');
    }
    return DuelRoomState.fromJson(
      Map<String, dynamic>.from(body['room'] as Map),
    );
  }

  Future<DuelRoomState> fetchRoom(String roomId) async {
    final res = await http
        .get(
          Uri.parse('$_baseHttp/api/learn/duels/room?roomId=$roomId'),
          headers: _headers(),
        )
        .timeout(const Duration(seconds: 10));
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    if (res.statusCode >= 400 || body['ok'] != true) {
      throw Exception(body['error']?.toString() ?? 'Room unavailable');
    }
    return DuelRoomState.fromJson(
      Map<String, dynamic>.from(body['room'] as Map),
    );
  }

  Future<({bool isCorrect, int pointsAwarded, DuelRoomState room})> submitAnswer({
    required String roomId,
    required int questionIndex,
    int? selectedOptionIndex,
    String? textAnswer,
    required int remainingSeconds,
  }) async {
    final res = await http
        .post(
          Uri.parse('$_baseHttp/api/learn/duels/answer'),
          headers: _headers(),
          body: jsonEncode({
            'userId': _uid(),
            'roomId': roomId,
            'questionIndex': questionIndex,
            if (selectedOptionIndex != null)
              'selectedOptionIndex': selectedOptionIndex,
            if (textAnswer != null) 'textAnswer': textAnswer,
            'remainingSeconds': remainingSeconds,
          }),
        )
        .timeout(const Duration(seconds: 12));
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    if (res.statusCode >= 400 || body['ok'] != true) {
      throw Exception(body['error']?.toString() ?? 'Failed to submit answer');
    }
    final room = DuelRoomState.fromJson(
      Map<String, dynamic>.from(body['room'] as Map),
    );
    if (room.status == 'completed') {
      final won = room.winnerId == _uid();
      await PlayEngineService.instance.recordModeCompletion(
        mode: PlayGameMode.quizDuel,
        record: QuizAttemptRecord(
          attemptId: 'duel_${room.roomId}',
          courseId: room.courseId,
          chapterId: 'duel',
          assessmentId: room.roomId,
          assessmentTitle: 'Quiz Duel (${room.courseTitle})',
          correctCount: room.players
              .firstWhere((p) => p.userId == _uid(), orElse: () => room.players.first)
              .correctCount,
          totalQuestions: room.questions.length,
          scorePercent: 100,
          xpEarned: won ? 80 : 30,
          durationSeconds: room.questions.length * 15,
          completedAt: DateTime.now(),
        ),
        customScore: won ? 1 : 0,
      );
    }
    return (
      isCorrect: body['isCorrect'] == true,
      pointsAwarded: (body['pointsAwarded'] as num?)?.toInt() ?? 0,
      room: room,
    );
  }

  void connectRoomSocket(
    String roomId,
    void Function(DuelRoomState room) onUpdate,
  ) {
    disconnectRoomSocket();
    try {
      final wsBase = _baseHttp
          .replaceFirst('https://', 'wss://')
          .replaceFirst('http://', 'ws://');
      _ws = WebSocketChannel.connect(
        Uri.parse('$wsBase/api/learn/duels/ws?roomId=$roomId'),
      );
      _ws!.stream.listen((raw) {
        try {
          final map = jsonDecode(raw.toString()) as Map<String, dynamic>;
          if (map['type'] == 'duel_state' && map['room'] is Map) {
            onUpdate(
              DuelRoomState.fromJson(
                Map<String, dynamic>.from(map['room'] as Map),
              ),
            );
          }
        } catch (_) {}
      }, onError: (_) {});
    } catch (_) {}
  }

  void disconnectRoomSocket() {
    try {
      _ws?.sink.close();
    } catch (_) {}
    _ws = null;
  }

  Future<List<DuelHistoryEntry>> fetchDuelHistory() async {
    try {
      final res = await http
          .get(
            Uri.parse('$_baseHttp/api/learn/duels/history?userId=${_uid()}'),
            headers: _headers(),
          )
          .timeout(const Duration(seconds: 10));
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      return (body['history'] as List? ?? const [])
          .whereType<Map>()
          .map((m) => DuelHistoryEntry.fromJson(Map<String, dynamic>.from(m)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<TournamentEntry>> fetchTournaments() async {
    try {
      final res = await http
          .get(
            Uri.parse('$_baseHttp/api/learn/tournaments/list'),
            headers: _headers(),
          )
          .timeout(const Duration(seconds: 10));
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      return (body['tournaments'] as List? ?? const [])
          .whereType<Map>()
          .map((m) => TournamentEntry.fromJson(Map<String, dynamic>.from(m)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<TournamentEntry> createTournament({
    required String title,
    required String courseId,
    int maxParticipants = 32,
    int rewardXp = 300,
    int questionCount = 8,
  }) async {
    final qs = _buildQuestionPayload(courseId, questionCount);
    final res = await http
        .post(
          Uri.parse('$_baseHttp/api/learn/tournaments/create'),
          headers: _headers(),
          body: jsonEncode({
            'title': title,
            'courseId': courseId,
            'courseTitle': PlayQuestionBank().scopeLabel(courseId),
            'maxParticipants': maxParticipants,
            'rewardXp': rewardXp,
            'questions': qs,
          }),
        )
        .timeout(const Duration(seconds: 12));
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    if (res.statusCode >= 400 || body['ok'] != true) {
      throw Exception(
        body['error']?.toString() ?? 'Failed to create tournament',
      );
    }
    return TournamentEntry.fromJson(
      Map<String, dynamic>.from(body['tournament'] as Map),
    );
  }

  Future<TournamentEntry> registerForTournament(String tournamentId) async {
    final res = await http
        .post(
          Uri.parse('$_baseHttp/api/learn/tournaments/register'),
          headers: _headers(),
          body: jsonEncode({
            'tournamentId': tournamentId,
            'userId': _uid(),
            'displayName': _displayName(),
          }),
        )
        .timeout(const Duration(seconds: 10));
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    if (res.statusCode >= 400 || body['ok'] != true) {
      throw Exception(body['error']?.toString() ?? 'Registration failed');
    }
    return TournamentEntry.fromJson(
      Map<String, dynamic>.from(body['tournament'] as Map),
    );
  }

  Future<({int score, int correctCount, TournamentEntry tournament})>
      submitTournamentRound({
    required String tournamentId,
    required List<Map<String, dynamic>> answers,
    required int durationSeconds,
  }) async {
    final res = await http
        .post(
          Uri.parse('$_baseHttp/api/learn/tournaments/submit'),
          headers: _headers(),
          body: jsonEncode({
            'tournamentId': tournamentId,
            'userId': _uid(),
            'displayName': _displayName(),
            'answers': answers,
            'durationSeconds': durationSeconds,
          }),
        )
        .timeout(const Duration(seconds: 12));
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    if (res.statusCode >= 400 || body['ok'] != true) {
      throw Exception(body['error']?.toString() ?? 'Submission failed');
    }
    return (
      score: (body['score'] as num?)?.toInt() ?? 0,
      correctCount: (body['correctCount'] as num?)?.toInt() ?? 0,
      tournament: TournamentEntry.fromJson(
        Map<String, dynamic>.from(body['tournament'] as Map),
      ),
    );
  }

  Future<List<PlayArenaLeaderboardRow>> fetchArenaLeaderboard() async {
    try {
      final res = await http
          .get(
            Uri.parse('$_baseHttp/api/learn/play/leaderboard'),
            headers: _headers(),
          )
          .timeout(const Duration(seconds: 10));
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      return (body['entries'] as List? ?? const [])
          .whereType<Map>()
          .map((m) =>
              PlayArenaLeaderboardRow.fromJson(Map<String, dynamic>.from(m)))
          .toList();
    } catch (_) {
      return const [];
    }
  }
}
