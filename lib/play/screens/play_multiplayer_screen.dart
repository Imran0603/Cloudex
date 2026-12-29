import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/quiz_learning_model.dart';
import '../../services/account_service.dart';
import '../../services/learn_service.dart';
import '../../theme/learn_design_system.dart';
import '../../widgets/formatted_study_text.dart';
import '../play_multiplayer_service.dart';

/// Phase 4 Real-Time Multiplayer Hub:
/// - Quiz Duel (Create Private Room, Join by Code, Random Matchmaking Queue, Live Scoreboard, Rematch, History)
/// - Quiz Tournaments (Qualifiers -> Semi-Finals -> Finals, Role-gated Admin/Instructor Creation)
/// - Arena Leaderboard synced directly from Cloudflare PlayArenaDO
class PlayMultiplayerScreen extends StatefulWidget {
  final int initialTab; // 0 = Quiz Duel, 1 = Tournaments, 2 = Arena Ranking
  final String scopeId;

  const PlayMultiplayerScreen({
    super.key,
    this.initialTab = 0,
    this.scopeId = 'all',
  });

  @override
  State<PlayMultiplayerScreen> createState() => _PlayMultiplayerScreenState();
}

class _PlayMultiplayerScreenState extends State<PlayMultiplayerScreen> {
  final PlayMultiplayerService _mp = PlayMultiplayerService.instance;
  final TextEditingController _codeCtrl = TextEditingController();

  late int _tab;
  DuelRoomState? _activeRoom;
  int _qIdx = 0;
  int? _selectedOpt;
  int _qSecondsLeft = 20;
  Timer? _roomPollTimer;
  Timer? _questionTimer;
  bool _submitting = false;
  bool _loading = false;
  String? _errorMsg;

  List<DuelHistoryEntry> _history = const [];
  List<TournamentEntry> _tournaments = const [];
  List<PlayArenaLeaderboardRow> _leaderboard = const [];

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab.clamp(0, 2);
    _refreshLists();
  }

  @override
  void dispose() {
    _roomPollTimer?.cancel();
    _questionTimer?.cancel();
    _mp.disconnectRoomSocket();
    _codeCtrl.dispose();
    super.dispose();
  }

  Future<void> _refreshLists() async {
    final hist = await _mp.fetchDuelHistory();
    final tourns = await _mp.fetchTournaments();
    final board = await _mp.fetchArenaLeaderboard();
    if (!mounted) return;
    setState(() {
      _history = hist;
      _tournaments = tourns;
      _leaderboard = board;
    });
  }

  void _enterRoom(DuelRoomState room) {
    setState(() {
      _activeRoom = room;
      _qIdx = 0;
      _selectedOpt = null;
      _qSecondsLeft = room.timePerQuestionSec;
      _errorMsg = null;
    });
    _mp.connectRoomSocket(room.roomId, (updated) {
      if (!mounted) return;
      final becameActive =
          _activeRoom?.status != 'active' && updated.status == 'active';
      setState(() => _activeRoom = updated);
      if (becameActive) _startDuelClock();
    });
    _roomPollTimer?.cancel();
    _roomPollTimer = Timer.periodic(const Duration(seconds: 3), (_) async {
      final r = _activeRoom;
      if (!mounted || r == null || r.status == 'completed') return;
      try {
        final fresh = await _mp.fetchRoom(r.roomId);
        if (!mounted) return;
        final becameActive =
            _activeRoom?.status != 'active' && fresh.status == 'active';
        setState(() => _activeRoom = fresh);
        if (becameActive) _startDuelClock();
      } catch (_) {}
    });
    if (room.status == 'active') {
      _startDuelClock();
    }
  }

  void _startDuelClock() {
    _questionTimer?.cancel();
    _questionTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      final r = _activeRoom;
      if (!mounted || r == null || r.status != 'active') {
        t.cancel();
        return;
      }
      setState(() {
        if (_qSecondsLeft <= 1) {
          _qSecondsLeft = 0;
          _submitCurrentAnswer();
        } else {
          _qSecondsLeft--;
        }
      });
    });
  }

  Future<void> _submitCurrentAnswer() async {
    final r = _activeRoom;
    if (r == null || _submitting || _qIdx >= r.questions.length) return;
    setState(() => _submitting = true);
    try {
      final res = await _mp.submitAnswer(
        roomId: r.roomId,
        questionIndex: _qIdx,
        selectedOptionIndex: _selectedOpt ?? -1,
        remainingSeconds: _qSecondsLeft,
      );
      if (!mounted) return;
      setState(() {
        _activeRoom = res.room;
        _submitting = false;
        if (_qIdx + 1 < res.room.questions.length) {
          _qIdx++;
          _selectedOpt = null;
          _qSecondsLeft = res.room.timePerQuestionSec;
        } else {
          _questionTimer?.cancel();
        }
      });
      if (res.room.status == 'completed') {
        await _refreshLists();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _submitting = false;
          _errorMsg = e.toString();
        });
      }
    }
  }

  Future<void> _createPrivateDuel() async {
    setState(() {
      _loading = true;
      _errorMsg = null;
    });
    try {
      final room = await _mp.createDuelRoom(courseId: widget.scopeId);
      if (mounted) {
        setState(() => _loading = false);
        _enterRoom(room);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _errorMsg = e.toString();
        });
      }
    }
  }

  Future<void> _startMatchmaking() async {
    setState(() {
      _loading = true;
      _errorMsg = null;
    });
    try {
      final res = await _mp.matchmakeDuel(courseId: widget.scopeId);
      if (mounted) {
        setState(() => _loading = false);
        _enterRoom(res.room);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _errorMsg = e.toString();
        });
      }
    }
  }

  Future<void> _joinByCode() async {
    final code = _codeCtrl.text.trim();
    if (code.isEmpty) return;
    setState(() {
      _loading = true;
      _errorMsg = null;
    });
    try {
      final room = await _mp.joinDuelByCode(code);
      if (mounted) {
        setState(() => _loading = false);
        _enterRoom(room);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _errorMsg = e.toString();
        });
      }
    }
  }

  void _openCreateTournamentSheet() {
    final c = LearnColors.of(context);
    final titleCtrl = TextEditingController(text: 'CloudeX Weekly Cup');
    int maxP = 32;
    int rewardXp = 300;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: c.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
          18,
          18,
          18,
          MediaQuery.viewInsetsOf(ctx).bottom + 20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Create Tournament', style: LearnTypography.sectionTitle(c)),
            const SizedBox(height: 12),
            TextField(
              controller: titleCtrl,
              style: TextStyle(color: c.textPrimary),
              decoration: InputDecoration(
                labelText: 'Tournament Title',
                labelStyle: TextStyle(color: c.textSecondary),
                filled: true,
                fillColor: c.surfaceElevated,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
            const SizedBox(height: 14),
            CloudeXPrimaryButton(
              label: 'Launch Official Tournament',
              expand: true,
              onPressed: () async {
                final nav = Navigator.of(ctx);
                try {
                  await _mp.createTournament(
                    title: titleCtrl.text.trim().isEmpty
                        ? 'CloudeX Cup'
                        : titleCtrl.text.trim(),
                    courseId: widget.scopeId,
                    maxParticipants: maxP,
                    rewardXp: rewardXp,
                  );
                  nav.pop();
                  await _refreshLists();
                } catch (e) {
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('$e')),
                    );
                  }
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    if (_activeRoom != null) {
      return _buildActiveDuelScreen(c, _activeRoom!);
    }

    const tabs = ['Quiz Duel', 'Tournaments', 'Arena Ranking'];
    return Scaffold(
      backgroundColor: c.background,
      appBar: AppBar(
        backgroundColor: c.background,
        elevation: 0,
        leading: IconButton(
          icon: Icon(CupertinoIcons.back, color: c.textPrimary),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          'Competition & Arena',
          style: TextStyle(color: c.textPrimary, fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            icon: Icon(CupertinoIcons.refresh, color: c.textPrimary, size: 19),
            onPressed: _refreshLists,
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            SizedBox(
              height: 44,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                scrollDirection: Axis.horizontal,
                itemCount: tabs.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (_, idx) {
                  final sel = _tab == idx;
                  return Material(
                    color: sel ? c.primary : c.surface,
                    borderRadius: BorderRadius.circular(11),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(11),
                      onTap: () => setState(() => _tab = idx),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 9,
                        ),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(color: sel ? c.primary : c.border),
                        ),
                        child: Text(
                          tabs[idx],
                          style: TextStyle(
                            color: sel ? c.onPrimary : c.textPrimary,
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: switch (_tab) {
                0 => _buildDuelLobby(c),
                1 => _buildTournamentLobby(c),
                _ => _buildLeaderboardTab(c),
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDuelLobby(LearnColors c) {
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        if (_errorMsg != null) ...[
          LearnSurface(
            backgroundColor: c.dangerSoft,
            borderColor: c.danger,
            padding: const EdgeInsets.all(12),
            child: Text(_errorMsg!, style: TextStyle(color: c.danger)),
          ),
          const SizedBox(height: 12),
        ],
        LearnSurface(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Live 1v1 Quiz Duel', style: LearnTypography.sectionTitle(c)),
              const SizedBox(height: 4),
              Text(
                'Server-authoritative scoring on shared questions with WebSocket live updates.',
                style: LearnTypography.caption(c),
              ),
              const SizedBox(height: 14),
              CloudeXPrimaryButton(
                label: _loading ? 'Connecting...' : 'Find Real Opponent',
                expand: true,
                onPressed: _loading ? null : _startMatchmaking,
              ),
              const SizedBox(height: 8),
              CloudeXSecondaryButton(
                label: 'Create Private Room',
                expand: true,
                onPressed: _loading ? null : _createPrivateDuel,
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _codeCtrl,
                      textCapitalization: TextCapitalization.characters,
                      style: TextStyle(color: c.textPrimary),
                      decoration: InputDecoration(
                        hintText: 'Enter Room Code',
                        hintStyle: TextStyle(color: c.textMuted),
                        filled: true,
                        fillColor: c.surfaceElevated,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(11),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  CloudeXPrimaryButton(
                    label: 'Join',
                    onPressed: _loading ? null : _joinByCode,
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        Text('Match History', style: LearnTypography.sectionTitle(c)),
        const SizedBox(height: 8),
        if (_history.isEmpty)
          const LearnEmptyState(
            icon: CupertinoIcons.clock,
            title: 'No Duels Played Yet',
            message: 'Completed 1v1 duels appear here with verified scores.',
          )
        else
          for (final h in _history)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: LearnSurface(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${h.courseTitle} · ${h.roomCode}',
                            style: TextStyle(
                              color: c.textPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            'Score ${h.score} · ${h.correctCount}/${h.totalQuestions} correct',
                            style: LearnTypography.caption(c),
                          ),
                        ],
                      ),
                    ),
                    StatusBadge(
                      label: h.winnerId == AccountService.instance.account.cloudexId
                          ? 'WON'
                          : (h.winnerId == 'draw' ? 'DRAW' : 'PLAYED'),
                      kind: h.winnerId == AccountService.instance.account.cloudexId
                          ? LearnStatusKind.completed
                          : LearnStatusKind.info,
                    ),
                  ],
                ),
              ),
            ),
      ],
    );
  }

  Widget _buildActiveDuelScreen(LearnColors c, DuelRoomState room) {
    final myId = AccountService.instance.account.cloudexId;
    final me = room.players.where((p) => p.userId == myId).isNotEmpty
        ? room.players.firstWhere((p) => p.userId == myId)
        : (room.players.isNotEmpty ? room.players.first : null);
    final opp = room.players.where((p) => p.userId != me?.userId).isNotEmpty
        ? room.players.firstWhere((p) => p.userId != me?.userId)
        : null;

    return Scaffold(
      backgroundColor: c.background,
      appBar: AppBar(
        backgroundColor: c.background,
        elevation: 0,
        leading: IconButton(
          icon: Icon(CupertinoIcons.xmark, color: c.textPrimary),
          onPressed: () {
            _roomPollTimer?.cancel();
            _questionTimer?.cancel();
            _mp.disconnectRoomSocket();
            setState(() => _activeRoom = null);
          },
        ),
        title: Text(
          'Duel · ${room.roomCode}',
          style: TextStyle(color: c.textPrimary, fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            icon: Icon(CupertinoIcons.doc_on_doc, color: c.primary, size: 18),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: room.roomCode));
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('Room code ${room.roomCode} copied')),
              );
            },
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            Row(
              children: [
                Expanded(
                  child: LearnSurface(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      children: [
                        Text(me?.displayName ?? 'You',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                color: c.textPrimary,
                                fontWeight: FontWeight.w700)),
                        const SizedBox(height: 4),
                        Text('${me?.score ?? 0}',
                            style: TextStyle(
                                color: c.primary,
                                fontSize: 22,
                                fontWeight: FontWeight.w800)),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: LearnSurface(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      children: [
                        Text(opp?.displayName ?? 'Waiting...',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                color: c.textPrimary,
                                fontWeight: FontWeight.w700)),
                        const SizedBox(height: 4),
                        Text('${opp?.score ?? 0}',
                            style: TextStyle(
                                color: c.secondaryBlue,
                                fontSize: 22,
                                fontWeight: FontWeight.w800)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (room.status == 'waiting')
              LearnEmptyState(
                icon: CupertinoIcons.hourglass,
                title: 'Waiting for Opponent',
                message:
                    'Share room code ${room.roomCode} with a friend, or wait for another player searching in ${room.courseTitle}.',
              )
            else if (room.status == 'completed' ||
                (me?.finished == true)) ...[
              LearnSurface(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    Text(
                      room.status != 'completed'
                          ? 'Waiting for opponent to finish...'
                          : room.winnerId == me?.userId
                              ? 'You Won the Duel!'
                              : room.winnerId == 'draw'
                                  ? 'Match Draw!'
                                  : 'Opponent Won',
                      style: TextStyle(
                        color: c.textPrimary,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 12),
                    CloudeXPrimaryButton(
                      label: 'Rematch (${room.courseTitle})',
                      expand: true,
                      onPressed: () {
                        _mp.disconnectRoomSocket();
                        _createPrivateDuel();
                      },
                    ),
                  ],
                ),
              ),
            ] else ...[
              Builder(builder: (context) {
                final q = room.questions[_qIdx];
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text('Q${_qIdx + 1}/${room.questions.length}',
                            style: LearnTypography.title(c)),
                        const Spacer(),
                        StatusBadge(
                          label: '${_qSecondsLeft}s',
                          kind: _qSecondsLeft <= 5
                              ? LearnStatusKind.error
                              : LearnStatusKind.inProgress,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    LearnSurface(
                      padding: const EdgeInsets.all(16),
                      child: FormattedStudyText(
                        text: q.question,
                        baseStyle: TextStyle(
                          color: c.textPrimary,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w600,
                        ),
                        colors: c,
                      ),
                    ),
                    const SizedBox(height: 12),
                    for (int i = 0; i < q.options.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Material(
                          color: _selectedOpt == i
                              ? c.surfaceElevated
                              : c.surface,
                          borderRadius: BorderRadius.circular(13),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(13),
                            onTap: () => setState(() => _selectedOpt = i),
                            child: Container(
                              constraints: const BoxConstraints(minHeight: 48),
                              padding: const EdgeInsets.all(13),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(13),
                                border: Border.all(
                                  color: _selectedOpt == i ? c.primary : c.border,
                                ),
                              ),
                              child: FormattedStudyText(
                                text: q.options[i],
                                baseStyle: TextStyle(color: c.textPrimary),
                                colors: c,
                              ),
                            ),
                          ),
                        ),
                      ),
                    const SizedBox(height: 8),
                    CloudeXPrimaryButton(
                      label: _submitting ? 'Verifying...' : 'Submit Answer',
                      expand: true,
                      onPressed: (_selectedOpt == null || _submitting)
                          ? null
                          : _submitCurrentAnswer,
                    ),
                  ],
                );
              }),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildTournamentLobby(LearnColors c) {
    final canCreate = LearnService.instance.currentRole.canManageCourses;
    final myId = AccountService.instance.account.cloudexId;
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        if (canCreate) ...[
          CloudeXPrimaryButton(
            label: '+ Create Official Tournament',
            expand: true,
            onPressed: _openCreateTournamentSheet,
          ),
          const SizedBox(height: 14),
        ],
        if (_tournaments.isEmpty)
          const LearnEmptyState(
            icon: CupertinoIcons.flag_fill,
            title: 'No Tournaments Scheduled',
            message:
                'Administrators and instructors can organize scheduled academic tournaments with Qualifiers, Semi-Finals & Finals.',
          )
        else
          for (final t in _tournaments) ...[
            Builder(builder: (context) {
              final isRegistered = t.participants.any((p) => p.userId == myId);
              final alreadySubmitted =
                  t.standings.any((s) => s.userId == myId);
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: LearnSurface(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(t.title, style: LearnTypography.title(c)),
                          ),
                          StatusBadge(
                            label: t.round.toUpperCase(),
                            kind: LearnStatusKind.inProgress,
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${t.courseTitle} · ${t.participants.length}/${t.maxParticipants} entrants · Prize +${t.rewardXp} XP',
                        style: LearnTypography.caption(c),
                      ),
                      const SizedBox(height: 12),
                      if (!isRegistered)
                        CloudeXSecondaryButton(
                          label: 'Register for Tournament',
                          expand: true,
                          onPressed: () async {
                            final messenger = ScaffoldMessenger.of(context);
                            try {
                              await _mp.registerForTournament(t.id);
                              await _refreshLists();
                              if (!mounted) return;
                              messenger.showSnackBar(
                                SnackBar(
                                  content: Text('Registered in ${t.title}!'),
                                ),
                              );
                            } catch (e) {
                              if (!mounted) return;
                              messenger.showSnackBar(
                                SnackBar(content: Text('$e')),
                              );
                            }
                          },
                        )
                      else if (!alreadySubmitted && t.questions.isNotEmpty)
                        CloudeXPrimaryButton(
                          label:
                              'Play ${t.round.toUpperCase()} (${t.questions.length} Qs)',
                          expand: true,
                          onPressed: () => _openTournamentRoundRunner(t),
                        )
                      else
                        StatusBadge(
                          label: alreadySubmitted
                              ? 'Round Score Submitted'
                              : 'Registered · Awaiting Round Questions',
                          kind: alreadySubmitted
                              ? LearnStatusKind.completed
                              : LearnStatusKind.info,
                        ),
                      if (t.standings.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        for (final s in t.standings.take(3))
                          Text(
                            '${s.displayName}: ${s.score} pts (${s.correctCount} correct)',
                            style: LearnTypography.caption(c),
                          ),
                      ],
                    ],
                  ),
                ),
              );
            }),
          ],
      ],
    );
  }

  Future<void> _openTournamentRoundRunner(TournamentEntry tournament) async {
    final c = LearnColors.of(context);
    final startedAt = DateTime.now();
    final answers = <Map<String, dynamic>>[];
    int idx = 0;
    int? chosenOpt;
    bool submitting = false;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dlgCtx) => StatefulBuilder(
        builder: (_, setDlgState) {
          final q = tournament.questions[idx];
          return AlertDialog(
            backgroundColor: c.surface,
            title: Text(
              '${tournament.title} · Q${idx + 1}/${tournament.questions.length}',
              style: TextStyle(color: c.textPrimary, fontSize: 15, fontWeight: FontWeight.w700),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FormattedStudyText(
                    text: q.question,
                    baseStyle: TextStyle(
                      color: c.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                    colors: c,
                  ),
                  const SizedBox(height: 12),
                  for (int i = 0; i < q.options.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: InkWell(
                        onTap: submitting
                            ? null
                            : () => setDlgState(() => chosenOpt = i),
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: chosenOpt == i
                                ? c.surfaceElevated
                                : c.background,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: chosenOpt == i ? c.primary : c.border,
                            ),
                          ),
                          child: FormattedStudyText(
                            text: q.options[i],
                            baseStyle: TextStyle(color: c.textPrimary, fontSize: 13),
                            colors: c,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: submitting ? null : () => Navigator.of(dlgCtx).pop(),
                child: const Text('Cancel'),
              ),
              CloudeXPrimaryButton(
                label: submitting
                    ? 'Submitting...'
                    : (idx + 1 >= tournament.questions.length
                        ? 'Submit Round'
                        : 'Next'),
                onPressed: (chosenOpt == null || submitting)
                    ? null
                    : () async {
                        answers.add({
                          'questionId': q.id,
                          'selectedIndex': chosenOpt,
                        });
                        if (idx + 1 < tournament.questions.length) {
                          setDlgState(() {
                            idx++;
                            chosenOpt = null;
                          });
                          return;
                        }
                        setDlgState(() => submitting = true);
                        try {
                          final dur = DateTime.now()
                              .difference(startedAt)
                              .inSeconds
                              .clamp(1, 3600);
                          final res = await _mp.submitTournamentRound(
                            tournamentId: tournament.id,
                            answers: answers,
                            durationSeconds: dur,
                          );
                          await _refreshLists();
                          if (dlgCtx.mounted) Navigator.of(dlgCtx).pop();
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  'Submitted! Verified Score: ${res.score} pts (${res.correctCount}/${tournament.questions.length} correct)',
                                ),
                              ),
                            );
                          }
                        } catch (e) {
                          setDlgState(() => submitting = false);
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('$e')),
                            );
                          }
                        }
                      },
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildLeaderboardTab(LearnColors c) {
    if (_leaderboard.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(20),
        child: LearnEmptyState(
          icon: CupertinoIcons.chart_bar_fill,
          title: 'Arena Leaderboard Empty',
          message:
              'Complete Quiz Duels or Tournaments to post server-verified scores.',
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.all(18),
      itemCount: _leaderboard.length,
      itemBuilder: (_, idx) {
        final row = _leaderboard[idx];
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: LearnSurface(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Text(
                  '#${idx + 1}',
                  style: TextStyle(
                    color: idx == 0 ? c.xpGold : c.primary,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(row.displayName,
                          style: TextStyle(
                            color: c.textPrimary,
                            fontWeight: FontWeight.w700,
                          )),
                      Text('${row.wins} wins · ${row.matches} matches',
                          style: LearnTypography.caption(c)),
                    ],
                  ),
                ),
                Text('${row.score} pts',
                    style: TextStyle(
                      color: c.textPrimary,
                      fontWeight: FontWeight.w800,
                    )),
              ],
            ),
          ),
        );
      },
    );
  }
}
