/**
 * Server-authoritative Multiplayer Arena Durable Object for CloudeX Learn:
 * - Real-time 1v1 Quiz Duels (private rooms, matchmaking queue, WebSocket sync, rematch, match history)
 * - Structured Quiz Tournaments (Qualifiers -> Semi-Finals -> Finals, role-gated creation, server scoring)
 */
export class PlayArenaDO {
  constructor(state, env) {
    this.state = state;
    this.env = env;
    this.roomSockets = new Map(); // roomId -> Set<WebSocket>
  }

  _json(data, status = 200) {
    return new Response(JSON.stringify(data), {
      status,
      headers: {
        'Content-Type': 'application/json',
        'Access-Control-Allow-Origin': '*',
      },
    });
  }

  _generateRoomCode() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    let code = '';
    for (let i = 0; i < 6; i++) {
      code += chars[Math.floor(Math.random() * chars.length)];
    }
    return code;
  }

  _sanitizeRoom(room) {
    if (!room) return null;
    const { answerKeys, ...safeRoom } = room;
    return safeRoom;
  }

  _sanitizeTournament(t) {
    if (!t) return null;
    const { answerKeys, ...safeT } = t;
    return safeT;
  }

  async _broadcastRoom(roomId, payload) {
    const set = this.roomSockets.get(roomId);
    if (!set || set.size === 0) return;
    const encoded = JSON.stringify(payload);
    for (const ws of Array.from(set)) {
      try {
        ws.send(encoded);
      } catch (_) {
        set.delete(ws);
      }
    }
  }

  _stripQuestionAnswers(rawQuestions) {
    const sanitized = [];
    const answerKeys = {};
    for (let i = 0; i < (rawQuestions || []).length; i++) {
      const q = rawQuestions[i] || {};
      const qId = String(q.id || `q_${i}`);
      answerKeys[String(i)] = {
        correctOptionIndex:
          typeof q.correctOptionIndex === 'number' ? q.correctOptionIndex : -1,
        sampleAnswer: String(q.sampleAnswer || '').trim().toLowerCase(),
        acceptableAnswers: Array.isArray(q.acceptableAnswers)
          ? q.acceptableAnswers.map((a) => String(a).trim().toLowerCase())
          : [],
      };
      sanitized.push({
        id: qId,
        question: String(q.question || ''),
        options: Array.isArray(q.options) ? q.options : [],
        difficulty: String(q.difficulty || 'Medium'),
        type: String(q.type || 'multipleChoice'),
        explanation: String(q.explanation || ''),
      });
    }
    return { sanitized, answerKeys };
  }

  _evaluateAnswer(key, selectedOptionIndex, textAnswer) {
    if (!key) return false;
    if (
      typeof key.correctOptionIndex === 'number' &&
      key.correctOptionIndex >= 0 &&
      typeof selectedOptionIndex === 'number'
    ) {
      return selectedOptionIndex === key.correctOptionIndex;
    }
    const cleanText = String(textAnswer || '').trim().toLowerCase();
    if (!cleanText) return false;
    if (key.sampleAnswer && cleanText === key.sampleAnswer) return true;
    return (key.acceptableAnswers || []).includes(cleanText);
  }

  async _recordLeaderboardScore(userId, displayName, xpDelta, won) {
    if (!userId) return;
    const board = (await this.state.storage.get('play_leaderboard')) || {};
    const cur = board[userId] || {
      userId,
      displayName: displayName || userId,
      score: 0,
      wins: 0,
      matches: 0,
      updatedAtMs: 0,
    };
    board[userId] = {
      userId,
      displayName: displayName || cur.displayName,
      score: cur.score + Math.max(0, Number(xpDelta || 0)),
      wins: cur.wins + (won ? 1 : 0),
      matches: cur.matches + 1,
      updatedAtMs: Date.now(),
    };
    await this.state.storage.put('play_leaderboard', board);
  }

  async fetch(request) {
    const url = new URL(request.url);
    const path = url.pathname;

    // WebSocket upgrade for live duel updates
    if (path === '/duels/ws' && request.headers.get('Upgrade') === 'websocket') {
      const roomId = url.searchParams.get('roomId') || '';
      if (!roomId) return new Response('Missing roomId', { status: 400 });
      const pair = new WebSocketPair();
      const [client, server] = Object.values(pair);
      server.accept();
      let set = this.roomSockets.get(roomId);
      if (!set) {
        set = new Set();
        this.roomSockets.set(roomId, set);
      }
      set.add(server);
      server.addEventListener('close', () => set.delete(server));
      server.addEventListener('error', () => set.delete(server));

      const room = await this.state.storage.get(`duel:${roomId}`);
      if (room) {
        try {
          server.send(JSON.stringify({ type: 'duel_state', room: this._sanitizeRoom(room) }));
        } catch (_) {}
      }
      return new Response(null, { status: 101, webSocket: client });
    }

    const userId = request.headers.get('X-Verified-CloudeX-Id') || '';
    const userRole = request.headers.get('X-Verified-Role') || 'student';
    const userName = request.headers.get('X-Verified-Name') || '';

    // 1. Create Private Duel Room
    if (path === '/duels/create' && request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      const hostId = userId || String(body.hostId || '').trim();
      if (!hostId) return this._json({ ok: false, error: 'Authentication required' }, 401);

      const { sanitized, answerKeys } = this._stripQuestionAnswers(body.questions);
      if (sanitized.length === 0) {
        return this._json({ ok: false, error: 'Duel requires at least 1 valid question' }, 400);
      }

      const roomId = `duel_${Date.now()}_${Math.random().toString(36).slice(2, 7)}`;
      const roomCode = this._generateRoomCode();
      const room = {
        roomId,
        roomCode,
        courseId: String(body.courseId || 'all'),
        courseTitle: String(body.courseTitle || 'All Subjects'),
        timePerQuestionSec: Math.min(45, Math.max(10, Number(body.timePerQuestionSec || 20))),
        status: 'waiting', // waiting -> active -> completed
        createdAtMs: Date.now(),
        startedAtMs: null,
        winnerId: null,
        players: {
          [hostId]: {
            userId: hostId,
            displayName: userName || String(body.hostName || hostId),
            score: 0,
            correctCount: 0,
            answeredCount: 0,
            finished: false,
          },
        },
        answers: { [hostId]: {} },
        questions: sanitized,
        answerKeys,
      };

      await this.state.storage.put(`duel:${roomId}`, room);
      await this.state.storage.put(`code:${roomCode}`, roomId);
      return this._json({ ok: true, room: this._sanitizeRoom(room) });
    }

    // 2. Real Matchmaking Queue (no fake local bots)
    if (path === '/duels/matchmake' && request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      const uid = userId || String(body.userId || '').trim();
      if (!uid) return this._json({ ok: false, error: 'Authentication required' }, 401);

      const courseId = String(body.courseId || 'all');
      const queueKey = `queue:${courseId}`;
      const waitingRoomId = await this.state.storage.get(queueKey);
      if (waitingRoomId) {
        const existing = await this.state.storage.get(`duel:${waitingRoomId}`);
        if (
          existing &&
          existing.status === 'waiting' &&
          !existing.players[uid] &&
          Object.keys(existing.players).length === 1
        ) {
          existing.players[uid] = {
            userId: uid,
            displayName: userName || String(body.displayName || uid),
            score: 0,
            correctCount: 0,
            answeredCount: 0,
            finished: false,
          };
          existing.answers[uid] = {};
          existing.status = 'active';
          existing.startedAtMs = Date.now();
          await this.state.storage.delete(queueKey);
          await this.state.storage.put(`duel:${existing.roomId}`, existing);
          const safe = this._sanitizeRoom(existing);
          await this._broadcastRoom(existing.roomId, { type: 'duel_state', room: safe });
          return this._json({ ok: true, matched: true, room: safe });
        }
      }

      // Otherwise create waiting room and enqueue
      const { sanitized, answerKeys } = this._stripQuestionAnswers(body.questions);
      if (sanitized.length === 0) {
        return this._json({ ok: false, error: 'Questions required for matchmaking' }, 400);
      }
      const roomId = `duel_${Date.now()}_${Math.random().toString(36).slice(2, 7)}`;
      const roomCode = this._generateRoomCode();
      const room = {
        roomId,
        roomCode,
        courseId,
        courseTitle: String(body.courseTitle || 'All Subjects'),
        timePerQuestionSec: Math.min(45, Math.max(10, Number(body.timePerQuestionSec || 20))),
        status: 'waiting',
        createdAtMs: Date.now(),
        startedAtMs: null,
        winnerId: null,
        players: {
          [uid]: {
            userId: uid,
            displayName: userName || String(body.displayName || uid),
            score: 0,
            correctCount: 0,
            answeredCount: 0,
            finished: false,
          },
        },
        answers: { [uid]: {} },
        questions: sanitized,
        answerKeys,
      };
      await this.state.storage.put(`duel:${roomId}`, room);
      await this.state.storage.put(`code:${roomCode}`, roomId);
      await this.state.storage.put(queueKey, roomId);
      return this._json({ ok: true, matched: false, room: this._sanitizeRoom(room) });
    }

    // 3. Join Private Room by Code
    if (path === '/duels/join' && request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      const uid = userId || String(body.userId || '').trim();
      const code = String(body.roomCode || '').trim().toUpperCase();
      if (!uid || !code) return this._json({ ok: false, error: 'Missing roomCode or userId' }, 400);

      const roomId = await this.state.storage.get(`code:${code}`);
      if (!roomId) return this._json({ ok: false, error: 'Duel room code not found' }, 404);
      const room = await this.state.storage.get(`duel:${roomId}`);
      if (!room) return this._json({ ok: false, error: 'Duel room expired' }, 404);

      if (!room.players[uid]) {
        if (Object.keys(room.players).length >= 2) {
          return this._json({ ok: false, error: 'Duel room is already full' }, 409);
        }
        room.players[uid] = {
          userId: uid,
          displayName: userName || String(body.displayName || uid),
          score: 0,
          correctCount: 0,
          answeredCount: 0,
          finished: false,
        };
        room.answers[uid] = {};
      }
      if (Object.keys(room.players).length >= 2 && room.status === 'waiting') {
        room.status = 'active';
        room.startedAtMs = Date.now();
      }

      await this.state.storage.put(`duel:${roomId}`, room);
      const safe = this._sanitizeRoom(room);
      await this._broadcastRoom(roomId, { type: 'duel_state', room: safe });
      return this._json({ ok: true, room: safe });
    }

    // 4. Server-Authoritative Answer Evaluation
    if (path === '/duels/answer' && request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      const uid = userId || String(body.userId || '').trim();
      const roomId = String(body.roomId || '').trim();
      const qIdx = Number(body.questionIndex);
      if (!uid || !roomId || Number.isNaN(qIdx)) {
        return this._json({ ok: false, error: 'Invalid submission payload' }, 400);
      }
      const room = await this.state.storage.get(`duel:${roomId}`);
      if (!room) return this._json({ ok: false, error: 'Room not found' }, 404);
      if (!room.players[uid]) return this._json({ ok: false, error: 'Not a participant' }, 403);
      if (room.status !== 'active') {
        return this._json({ ok: false, error: 'Duel is not currently active' }, 409);
      }

      const playerAnswers = room.answers[uid] || {};
      if (playerAnswers[String(qIdx)] !== undefined) {
        return this._json({
          ok: true,
          duplicateBlocked: true,
          room: this._sanitizeRoom(room),
        });
      }

      const key = room.answerKeys?.[String(qIdx)];
      const isCorrect = this._evaluateAnswer(
        key,
        body.selectedOptionIndex,
        body.textAnswer
      );
      const remainingSec = Math.min(
        room.timePerQuestionSec,
        Math.max(0, Number(body.remainingSeconds || 0))
      );
      const points = isCorrect ? 100 + remainingSec * 5 : 0;

      playerAnswers[String(qIdx)] = {
        correct: isCorrect,
        points,
        submittedAtMs: Date.now(),
      };
      room.answers[uid] = playerAnswers;

      const p = room.players[uid];
      p.score += points;
      p.answeredCount += 1;
      if (isCorrect) p.correctCount += 1;
      if (p.answeredCount >= room.questions.length) {
        p.finished = true;
      }

      const allPlayers = Object.values(room.players);
      if (allPlayers.length >= 2 && allPlayers.every((pl) => pl.finished)) {
        room.status = 'completed';
        const sorted = [...allPlayers].sort((a, b) => {
          if (b.score !== a.score) return b.score - a.score;
          return b.correctCount - a.correctCount;
        });
        room.winnerId =
          sorted[0].score === sorted[1].score ? 'draw' : sorted[0].userId;

        for (const pl of allPlayers) {
          const histKey = `history:${pl.userId}`;
          const hist = (await this.state.storage.get(histKey)) || [];
          hist.unshift({
            roomId: room.roomId,
            roomCode: room.roomCode,
            courseTitle: room.courseTitle,
            score: pl.score,
            correctCount: pl.correctCount,
            totalQuestions: room.questions.length,
            winnerId: room.winnerId,
            completedAtMs: Date.now(),
          });
          await this.state.storage.put(histKey, hist.slice(0, 25));
          await this._recordLeaderboardScore(
            pl.userId,
            pl.displayName,
            pl.score,
            room.winnerId === pl.userId
          );
        }
      }

      await this.state.storage.put(`duel:${roomId}`, room);
      const safe = this._sanitizeRoom(room);
      await this._broadcastRoom(roomId, { type: 'duel_state', room: safe });
      return this._json({
        ok: true,
        isCorrect,
        pointsAwarded: points,
        room: safe,
      });
    }

    // 5. Get Room State & History
    if (path === '/duels/room' && request.method === 'GET') {
      const roomId = url.searchParams.get('roomId') || '';
      const room = await this.state.storage.get(`duel:${roomId}`);
      if (!room) return this._json({ ok: false, error: 'Room not found' }, 404);
      return this._json({ ok: true, room: this._sanitizeRoom(room) });
    }

    if (path === '/duels/history' && request.method === 'GET') {
      const uid = userId || url.searchParams.get('userId') || '';
      const hist = uid ? ((await this.state.storage.get(`history:${uid}`)) || []) : [];
      return this._json({ ok: true, history: hist });
    }

    // 6. Tournaments (Role-gated creation, registration, rounds & rankings)
    if (path === '/tournaments/list' && request.method === 'GET') {
      const list = (await this.state.storage.get('tournaments:list')) || [];
      return this._json({
        ok: true,
        tournaments: list.map((t) => this._sanitizeTournament(t)),
      });
    }

    if (path === '/tournaments/create' && request.method === 'POST') {
      if (userRole !== 'admin' && userRole !== 'instructor') {
        return this._json(
          { ok: false, error: 'Only admins or authorized instructors can create tournaments' },
          403
        );
      }
      const body = await request.json().catch(() => ({}));
      const { sanitized, answerKeys } = this._stripQuestionAnswers(body.questions);
      if (sanitized.length === 0) {
        return this._json({ ok: false, error: 'Tournament requires at least 1 question' }, 400);
      }
      const tId = `trn_${Date.now()}_${Math.random().toString(36).slice(2, 6)}`;
      const tournament = {
        id: tId,
        title: String(body.title || 'CloudeX Academic Cup').trim(),
        courseId: String(body.courseId || 'all'),
        courseTitle: String(body.courseTitle || 'All Subjects'),
        maxParticipants: Math.min(128, Math.max(4, Number(body.maxParticipants || 32))),
        rewardXp: Math.min(2000, Math.max(50, Number(body.rewardXp || 300))),
        round: 'qualifiers', // qualifiers -> semifinals -> finals -> completed
        scheduledAtIso: String(body.scheduledAtIso || new Date().toISOString()),
        createdBy: userId || 'admin',
        participants: [],
        submissions: {}, // uid -> { round, score, correctCount, durationSec, submittedAtMs }
        questions: sanitized,
        answerKeys,
      };
      const list = (await this.state.storage.get('tournaments:list')) || [];
      list.unshift(tournament);
      await this.state.storage.put('tournaments:list', list.slice(0, 30));
      return this._json({ ok: true, tournament: this._sanitizeTournament(tournament) });
    }

    if (path === '/tournaments/register' && request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      const uid = userId || String(body.userId || '').trim();
      const tId = String(body.tournamentId || '').trim();
      if (!uid || !tId) return this._json({ ok: false, error: 'Missing parameters' }, 400);

      const list = (await this.state.storage.get('tournaments:list')) || [];
      const idx = list.findIndex((t) => t.id === tId);
      if (idx < 0) return this._json({ ok: false, error: 'Tournament not found' }, 404);
      const t = list[idx];
      if (!t.participants.some((p) => p.userId === uid)) {
        if (t.participants.length >= t.maxParticipants) {
          return this._json({ ok: false, error: 'Tournament participant limit reached' }, 409);
        }
        t.participants.push({
          userId: uid,
          displayName: userName || String(body.displayName || uid),
          joinedAtMs: Date.now(),
        });
        list[idx] = t;
        await this.state.storage.put('tournaments:list', list);
      }
      return this._json({ ok: true, tournament: this._sanitizeTournament(t) });
    }

    if (path === '/tournaments/submit' && request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      const uid = userId || String(body.userId || '').trim();
      const tId = String(body.tournamentId || '').trim();
      if (!uid || !tId) return this._json({ ok: false, error: 'Missing parameters' }, 400);

      const list = (await this.state.storage.get('tournaments:list')) || [];
      const idx = list.findIndex((t) => t.id === tId);
      if (idx < 0) return this._json({ ok: false, error: 'Tournament not found' }, 404);
      const t = list[idx];
      const roundKey = `${uid}:${t.round}`;
      if (t.submissions[roundKey]) {
        return this._json({
          ok: true,
          duplicateBlocked: true,
          tournament: this._sanitizeTournament(t),
        });
      }

      const submittedAnswers = Array.isArray(body.answers) ? body.answers : [];
      let correctCount = 0;
      for (let i = 0; i < t.questions.length; i++) {
        const key = t.answerKeys?.[String(i)];
        const ans = submittedAnswers[i] || {};
        if (this._evaluateAnswer(key, ans.selectedOptionIndex, ans.textAnswer)) {
          correctCount++;
        }
      }
      const durationSec = Math.max(1, Number(body.durationSeconds || 60));
      const score = correctCount * 150 + Math.max(0, 300 - durationSec);

      t.submissions[roundKey] = {
        userId: uid,
        displayName: userName || String(body.displayName || uid),
        round: t.round,
        score,
        correctCount,
        totalQuestions: t.questions.length,
        durationSeconds: durationSec,
        submittedAtMs: Date.now(),
      };
      await this._recordLeaderboardScore(uid, userName || String(body.displayName || uid), score, false);
      list[idx] = t;
      await this.state.storage.put('tournaments:list', list);
      return this._json({
        ok: true,
        score,
        correctCount,
        tournament: this._sanitizeTournament(t),
      });
    }

    if (path === '/play/leaderboard' && request.method === 'GET') {
      const board = (await this.state.storage.get('play_leaderboard')) || {};
      const rows = Object.values(board).sort((a, b) => b.score - a.score);
      return this._json({ ok: true, entries: rows.slice(0, 50) });
    }

    return this._json({ ok: false, error: 'PlayArenaDO route not found' }, 404);
  }
}
