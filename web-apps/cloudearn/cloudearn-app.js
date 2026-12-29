/* ============================================================================
   Cloudearn eLearning Web Controller — 1:1 Flutter LearningHubScreen Parity
   - Exact Home: Profile/LEVEL/JoinCode/XPBadge + Blurred Continue ProgressCard
     + Expanding Enrolled Subject Strip (74x74 / 58x58) + 2/3/4-col QuizCard Grid
   - Exact Subject Directory + Chapters + Study Notes + Cheatsheets
   - Exact Play Center + Pre-Quiz Primer + Quiz Engine + Mistake Clinic + Labs
   ============================================================================ */

(() => {
  const api = window.CloudeXApi;
  const $ = (id) => document.getElementById(id);
  const esc = (s) =>
    String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));

  const STATS_KEY = 'ce_web_stats_v1';
  const MISTAKES_KEY = 'ce_web_mistakes_v1';
  const LANG_KEY = 'ce_web_lang_v1';
  const SAVED_KEY = 'ce_web_saved_v1';

  const state = {
    lang: localStorage.getItem(LANG_KEY) || 'en',
    tab: 'home',
    courses: [],
    selectedEnrolledId: null,
    subjectCategory: 'All',
    subjectSortAZ: false,
    savedCourseIds: new Set(loadJson(SAVED_KEY, [])),
    activeCourse: null,
    detailTab: 'chapters',
    playScope: 'all',
    stats: loadJson(STATS_KEY, { xp: 0, streak: 1, quizzes: 0, correct: 0, totalQ: 0, dailyDoneDate: '', bestScores: {}, history: [] }),
    mistakes: loadJson(MISTAKES_KEY, []),
    quiz: null,
    quizTimer: null,
  };

  function loadJson(k, fb) {
    try { const r = localStorage.getItem(k); return r ? JSON.parse(r) : fb; } catch (_) { return fb; }
  }
  function saveJson(k, v) {
    try { localStorage.setItem(k, JSON.stringify(v)); } catch (_) {}
  }

  function txt(val) {
    if (val == null) return '';
    if (typeof val === 'string') return val;
    if (typeof val === 'object') {
      if (state.lang === 'ms') return val.ms || val.bm || val.my || val.en || '';
      return val.en || val.ms || val.bm || '';
    }
    return String(val);
  }

  /* Exact Flutter _draftCoverFor(course) mapping (learning_hub_screen.dart L610-623) */
  function coverForCourse(c) {
    const hay = `${c?.courseCode || c?.code || ''} ${c?.category || ''} ${txt(c?._rawTitle)}`.toLowerCase();
    if (hay.includes('math') || hay.includes('imq') || hay.includes('calc')) return './assets/subjects/subj_math.jpg';
    if (hay.includes('program') || hay.includes('emk11003') || hay.includes('code') || hay.includes('cad') || hay.includes('emk18003')) return './assets/subjects/subj_programming.jpg';
    if (hay.includes('skill') || hay.includes('emk18103') || hay.includes('electr') || hay.includes('circuit')) return './assets/subjects/subj_electrical.jpg';
    return './assets/subjects/subj_science.jpg';
  }

  /* Exact Flutter LearnSubjectPalette.forKey border color */
  function catColorForCourse(c) {
    const hay = `${c?.courseCode || c?.code || ''} ${c?.category || ''} ${txt(c?._rawTitle)}`.toLowerCase();
    if (hay.includes('math') || hay.includes('imq')) return '#C58A35';
    if (hay.includes('program') || hay.includes('emk11003')) return '#625FA8';
    if (hay.includes('science') || hay.includes('emk11103')) return '#278C89';
    if (hay.includes('skill') || hay.includes('emk18103')) return '#477DB8';
    return '#7057C8';
  }

  function collectQuestions(courseId = 'all') {
    const out = [];
    for (const c of state.courses) {
      if (courseId !== 'all' && c.id !== courseId) continue;
      for (const ch of (c.chapters || [])) {
        for (const a of [...(ch.quizzes || []), ...(ch.assessments || [])]) {
          for (const q of (a.questions || [])) out.push({ course: c, chapter: ch, q });
        }
        for (const q of (ch.questions || [])) out.push({ course: c, chapter: ch, q });
      }
    }
    return out;
  }

  function extractChapterNotes(ch) {
    const parts = [];
    if (ch.summary) parts.push(txt(ch.summary));
    if (Array.isArray(ch.noteBlocks)) {
      for (const b of ch.noteBlocks) {
        const h = txt(b.title || b.heading || '');
        const body = txt(b.content || b.body || b.text || '');
        if (h || body) parts.push((h ? `${h}\n` : '') + body);
      }
    }
    if (ch.notes) parts.push(txt(ch.notes));
    return parts.filter(Boolean).join('\n\n') || 'No notes provided for this chapter.';
  }

  async function loadLiveCourses() {
    try {
      const files = await api.listLearnCourses();
      const loaded = await Promise.all(
        files.map(async (f) => {
          try {
            const json = await api.fetchLearnCourseJson(f.url);
            const id = json.id || f.name;
            return { ...json, id, _rawTitle: json.title || f.name };
          } catch (_) { return null; }
        })
      );
      state.courses = loaded.filter(Boolean);
      if (state.courses.length && !state.selectedEnrolledId) {
        state.selectedEnrolledId = state.courses[0].id;
      }
    } catch (err) {
      api.showToast(`Failed to load courses: ${err.message}`, 'error');
    }
    renderAll();
  }

  function switchTab(tab) {
    state.tab = tab;
    ['home', 'subject', 'subject-detail', 'play', 'profile'].forEach((t) => {
      const sec = $(`tab-${t}`);
      if (sec) sec.style.display = t === tab ? '' : 'none';
    });
    document.querySelectorAll('.ce-rail-btn[data-tab], .ce-dock-btn[data-tab]').forEach((b) => {
      b.classList.toggle('active', b.dataset.tab === (tab === 'subject-detail' ? 'subject' : tab));
    });
    renderAll();
    window.scrollTo({ top: 0, behavior: 'instant' });
  }

  /* ── Render Home (Exact 1:1 Flutter Layout) ── */
  function renderHome() {
    const s = api.getSession();
    const name = s?.displayName || s?.username || 'Student';
    const lvl = Math.floor((state.stats.xp || 0) / 250) + 1;
    $('homeDisplayName').textContent = name;
    $('homeLevelBadge').textContent = `LEVEL ${lvl}`;
    $('homeXpVal').textContent = String(state.stats.xp || 0);

    // 1. Continue ProgressCard
    const contCourse = state.courses.find((c) => c.id === state.selectedEnrolledId) || state.courses[0];
    const contSlot = $('continueCardSlot');
    if (contCourse) {
      const ch = (contCourse.chapters || [])[0];
      const cover = coverForCourse(contCourse);
      const pct = Math.min(100, (state.stats.quizzes || 0) * 10);
      const status = pct >= 100 ? 'Completed' : pct >= 50 ? 'Almost There' : pct > 0 ? 'In Progress' : 'Ready to Start';
      contSlot.innerHTML = `
        <div class="ce-continue-card" id="btnContinueCourse">
          <img class="ce-continue-bg" src="${cover}" alt="" />
          <div class="ce-continue-glass">
            <div class="ce-cover-84"><img src="${cover}" alt="${esc(txt(contCourse._rawTitle))}" /></div>
            <div class="ce-continue-body">
              <div class="ce-continue-top">
                <div style="min-width:0;">
                  <div class="ce-continue-title">Continue</div>
                  <div class="ce-continue-sub">${esc(txt(contCourse._rawTitle))} · Ch ${ch?.number || 1}</div>
                </div>
                <div class="ce-play-circle-36">
                  <svg viewBox="0 0 24 24" fill="currentColor" width="15" height="15"><path d="M8 5v14l11-7z"/></svg>
                </div>
              </div>
              <div class="ce-prog-row">
                <div class="ce-prog-track"><div class="ce-prog-fill" style="width:${Math.max(6, pct)}%;"></div></div>
                <span class="ce-prog-pct">${pct}%</span>
              </div>
              <div class="ce-prog-status">${status}</div>
            </div>
          </div>
        </div>
      `;
      $('btnContinueCourse').addEventListener('click', () => {
        state.activeCourse = contCourse;
        state.detailTab = 'chapters';
        switchTab('subject-detail');
      });
    } else {
      contSlot.innerHTML = '';
    }

    // 2. Enrolled Subject Horizontal Strip (Exact 74x74 selected / 58x58 unselected)
    const strip = $('enrolledStrip');
    strip.innerHTML = state.courses.map((c) => {
      const sel = c.id === state.selectedEnrolledId;
      const col = catColorForCourse(c);
      const shortName = c.code || c.courseCode || txt(c._rawTitle);
      return `
        <div class="ce-subj-tile ${sel ? 'selected' : ''}" data-enr-id="${esc(c.id)}">
          <div class="ce-subj-box" style="${sel ? `border-color:${col};` : ''}">
            <img src="${coverForCourse(c)}" alt="${esc(shortName)}" />
          </div>
          <div class="ce-subj-label">${esc(shortName)}</div>
        </div>
      `;
    }).join('');
    strip.querySelectorAll('[data-enr-id]').forEach((tile) => {
      tile.addEventListener('click', () => {
        const id = tile.dataset.enrId;
        if (state.selectedEnrolledId === id) {
          state.activeCourse = state.courses.find((c) => c.id === id);
          state.detailTab = 'chapters';
          switchTab('subject-detail');
        } else {
          state.selectedEnrolledId = id;
          renderHome();
        }
      });
    });

    // 3. Quiz 2/3/4-Column Grid for Selected Subject (Exact QuizCard)
    const selectedCourse = state.courses.find((c) => c.id === state.selectedEnrolledId) || state.courses[0];
    const openSubBtn = $('btnOpenSelectedSubject');
    if (selectedCourse) {
      $('homeQuizSub').textContent = txt(selectedCourse._rawTitle);
      openSubBtn.style.display = '';
      openSubBtn.onclick = () => { state.activeCourse = selectedCourse; state.detailTab = 'chapters'; switchTab('subject-detail'); };
    }

    const cards = [];
    if (selectedCourse) {
      for (let chIdx = 0; chIdx < (selectedCourse.chapters || []).length; chIdx++) {
        const ch = selectedCourse.chapters[chIdx];
        const qGroups = [...(ch.quizzes || []), ...(ch.assessments || [])];
        for (let qIdx = 0; qIdx < qGroups.length; qIdx++) {
          const qz = qGroups[qIdx];
          if (!(qz.questions || []).length) continue;
          cards.push({ course: selectedCourse, ch, chIdx, qz, qIdx });
          if (cards.length >= 8) break;
        }
        if (cards.length >= 8) break;
      }
    }

    const qGrid = $('homeQuizGrid');
    qGrid.innerHTML = cards.map((item, idx) => {
      const chNum = item.ch.number || item.chIdx + 1;
      const code = item.course.code || item.course.courseCode || '';
      const qCount = item.qz.questions.length;
      const best = state.stats.bestScores?.[item.qz.id] || 0;
      const isDone = best >= 80;
      const title = txt(item.qz.title) || `Ch ${chNum} · ${txt(item.ch.title)}`;
      return `
        <div class="ce-quiz-card" data-launch-card="${idx}">
          <div class="ce-quiz-cover-wrap">
            <img src="${coverForCourse(item.course)}" alt="" />
            <span class="ce-quiz-tag ${isDone ? 'done' : ''}">${isDone ? 'DONE' : 'QUIZ'}</span>
          </div>
          <div class="ce-quiz-card-title">${esc(title)}</div>
          <div class="ce-quiz-card-meta">Ch ${chNum} · ${esc(code)} · ${qCount} Qs</div>
          <div class="ce-quiz-card-foot">
            <div style="flex:1;min-width:0;">
              <div style="display:flex;align-items:center;gap:5px;">
                <div class="ce-prog-track" style="height:6px;"><div class="ce-prog-fill" style="width:${Math.max(8, best)}%;background:${isDone ? 'var(--ce-success)' : 'var(--ce-primary)'};"></div></div>
                ${!isDone ? `<span style="font-size:10.5px;color:var(--ce-text-2);font-weight:600;">${best}%</span>` : ''}
              </div>
              <div style="font-size:10.5px;font-weight:600;margin-top:4px;color:${isDone ? 'var(--ce-success)' : 'var(--ce-primary)'};">${isDone ? 'COMPLETE' : best > 0 ? 'Almost' : 'Ready'}</div>
            </div>
            <div class="ce-quiz-play-32 ${isDone ? 'done' : ''}">
              <svg viewBox="0 0 24 24" fill="currentColor" width="14" height="14"><path d="M8 5v14l11-7z"/></svg>
            </div>
          </div>
        </div>
      `;
    }).join('');

    qGrid.querySelectorAll('[data-launch-card]').forEach((el) => {
      el.addEventListener('click', () => {
        const item = cards[Number(el.dataset.launchCard)];
        startQuizSession({
          id: item.qz.id,
          title: txt(item.qz.title) || txt(item.ch.title),
          items: item.qz.questions.map((q) => ({ course: item.course, chapter: item.ch, q })),
          primerText: extractChapterNotes(item.ch),
          mode: 'chapter',
        });
      });
    });

    // 4. Recent Learning Activity (last 3 attempts)
    const hist = (state.stats.history || []).slice(0, 3);
    const wrap = $('recentActivityWrap');
    if (hist.length) {
      wrap.style.display = '';
      $('recentActivityList').innerHTML = hist.map((h) => {
        const ok = h.pct >= 80;
        return `
          <div class="ce-chapter-card" style="display:flex;align-items:center;gap:12px;padding:12px 14px;">
            <div style="width:38px;height:38px;border-radius:10px;background:${ok ? 'rgba(39,184,106,0.16)' : 'var(--ce-elevated)'};color:${ok ? 'var(--ce-success)' : 'var(--ce-primary)'};display:grid;place-items:center;font-weight:800;">${ok ? '✓' : '◷'}</div>
            <div style="flex:1;min-width:0;">
              <div style="font-size:14px;font-weight:600;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;">${esc(h.title)}</div>
              <div style="font-size:12px;color:var(--ce-text-2);">Score: ${h.score}/${h.total} (${h.pct}%)</div>
            </div>
            <span style="padding:4px 9px;border-radius:999px;font-size:11px;font-weight:700;background:${ok ? 'rgba(39,184,106,0.16)' : 'var(--ce-primary-soft)'};color:${ok ? 'var(--ce-success)' : '#FF6B78'};">+${h.xp} XP</span>
          </div>
        `;
      }).join('');
    } else {
      wrap.style.display = 'none';
    }
  }

  /* ── Render Subject Directory ── */
  function renderSubjectDir() {
    const q = ($('subjectSearch')?.value || '').trim().toLowerCase();
    const cat = state.subjectCategory;
    let list = [...state.courses];
    if (cat === 'Saved') {
      list = list.filter((c) => state.savedCourseIds.has(c.id));
    } else if (cat !== 'All') {
      list = list.filter((c) => `${c.code || ''} ${c.category || ''} ${txt(c._rawTitle)}`.toLowerCase().includes(cat.toLowerCase()));
    }
    if (q) {
      list = list.filter((c) => `${c.code || ''} ${txt(c._rawTitle)} ${txt(c.description)}`.toLowerCase().includes(q));
    }
    if (state.subjectSortAZ) {
      list.sort((a, b) => txt(a._rawTitle).localeCompare(txt(b._rawTitle)));
    }
    const grid = $('subjectDirGrid');
    grid.innerHTML = list.map((c) => {
      const code = c.code || c.courseCode || c.id;
      const col = catColorForCourse(c);
      const isSaved = state.savedCourseIds.has(c.id);
      return `
        <div class="ce-course-row-card" data-open-subj="${esc(c.id)}">
          <div class="ce-course-thumb"><img src="${coverForCourse(c)}" alt="" /></div>
          <div style="flex:1;min-width:0;">
            <div style="display:flex;align-items:center;justify-content:space-between;gap:8px;margin-bottom:4px;">
              <span style="display:inline-block;padding:3px 8px;border-radius:7px;font-size:10.5px;font-weight:800;background:${col}26;color:${col};">${esc(code)}</span>
              <button class="ce-btn-secondary" data-save-subj="${esc(c.id)}" style="padding:4px 9px;font-size:11px;border-radius:8px;${isSaved ? 'color:#27B86A;border-color:#27B86A;' : ''}">${isSaved ? '★ Saved' : '☆ Save'}</button>
            </div>
            <div style="font-size:15.5px;font-weight:700;line-height:1.25;">${esc(txt(c._rawTitle))}</div>
            <div style="font-size:12px;color:var(--ce-text-2);margin-top:4px;">${(c.chapters || []).length} Chapters · ${collectQuestions(c.id).length} Questions</div>
          </div>
        </div>
      `;
    }).join('') || `<div style="color:var(--ce-text-2);padding:20px 0;">No matching subjects.</div>`;

    grid.querySelectorAll('[data-save-subj]').forEach((btn) => {
      btn.addEventListener('click', (e) => {
        e.stopPropagation();
        const id = btn.dataset.saveSubj;
        if (state.savedCourseIds.has(id)) state.savedCourseIds.delete(id);
        else state.savedCourseIds.add(id);
        saveJson(SAVED_KEY, [...state.savedCourseIds]);
        renderSubjectDir();
      });
    });
    grid.querySelectorAll('[data-open-subj]').forEach((el) => {
      el.addEventListener('click', () => {
        state.activeCourse = state.courses.find((c) => c.id === el.dataset.openSubj);
        state.detailTab = 'chapters';
        switchTab('subject-detail');
      });
    });
  }

  /* ── Render Subject Detail ── */
  function renderSubjectDetail() {
    const c = state.activeCourse;
    if (!c) return;
    $('detailCourseTitle').textContent = txt(c._rawTitle);
    const chapters = c.chapters || [];
    $('detailCourseMeta').textContent = `${chapters.length} Chapters · ${collectQuestions(c.id).length} Questions`;
    document.querySelectorAll('#detailTabs .ce-chip').forEach((ch) => ch.classList.toggle('active', ch.dataset.dtab === state.detailTab));

    const body = $('detailBody');
    if (state.detailTab === 'chapters') {
      body.innerHTML = chapters.map((ch, idx) => {
        const chQs = [...(ch.questions || []), ...((ch.quizzes || []).flatMap((a) => a.questions || [])), ...((ch.assessments || []).flatMap((a) => a.questions || []))];
        return `
          <div class="ce-chapter-card">
            <div style="display:flex;align-items:center;justify-content:space-between;gap:12px;">
              <div>
                <div style="font-size:11px;font-weight:800;color:var(--ce-blue);">CHAPTER ${ch.number || idx + 1}</div>
                <div style="font-size:15.5px;font-weight:700;margin-top:2px;">${esc(txt(ch.title))}</div>
                <div style="font-size:12px;color:var(--ce-text-2);margin-top:2px;">${chQs.length} interactive questions</div>
              </div>
              <button class="ce-btn-primary" data-start-ch="${idx}" style="padding:9px 14px;font-size:12.5px;" ${chQs.length ? '' : 'disabled'}>Start Quiz</button>
            </div>
          </div>
        `;
      }).join('');
      body.querySelectorAll('[data-start-ch]').forEach((btn) => {
        btn.addEventListener('click', () => {
          const ch = chapters[Number(btn.dataset.startCh)];
          const chQs = [...(ch.questions || []), ...((ch.quizzes || []).flatMap((a) => a.questions || [])), ...((ch.assessments || []).flatMap((a) => a.questions || []))]
            .map((q) => ({ course: c, chapter: ch, q }));
          startQuizSession({ id: ch.id, title: txt(ch.title), items: chQs, primerText: extractChapterNotes(ch), mode: 'chapter' });
        });
      });
    } else if (state.detailTab === 'notes') {
      body.innerHTML = chapters.map((ch, idx) => `
        <div class="ce-chapter-card">
          <div style="font-size:15px;font-weight:700;">Chapter ${ch.number || idx + 1}: ${esc(txt(ch.title))}</div>
          <div class="ce-note-box">${esc(extractChapterNotes(ch))}</div>
        </div>
      `).join('');
    } else {
      const sheets = chapters.map((ch, idx) => ({ ch, idx, cs: ch.cheatsheet })).filter((x) => x.cs);
      body.innerHTML = sheets.length ? sheets.map(({ ch, idx, cs }) => {
        const content = typeof cs === 'string' ? cs : Array.isArray(cs) ? cs.map((x) => txt(x.formula || x.content || x.title || x)).join('\n') : txt(cs.content || cs.summary || JSON.stringify(cs, null, 2));
        return `<div class="ce-chapter-card"><div style="font-size:14px;font-weight:700;color:var(--ce-warning);">Ch ${ch.number || idx + 1} · ${esc(txt(ch.title))}</div><div class="ce-note-box" style="font-family:monospace;">${esc(content)}</div></div>`;
      }).join('') : `<div class="ce-chapter-card" style="color:var(--ce-text-2);">Formula sheets are integrated inside each chapter's Study Notes.</div>`;
    }
  }

  /* ── Play Scope & Profile Stats ── */
  function renderPlayAndProfile() {
    const lvl = Math.floor((state.stats.xp || 0) / 250) + 1;
    const acc = state.stats.totalQ > 0 ? Math.round((state.stats.correct / state.stats.totalQ) * 100) : 0;
    const s = api.getSession();
    $('playStreakVal').textContent = String(state.stats.streak || 1);
    $('profLevelBadge').textContent = `LEVEL ${lvl} · ENGINEERING LEARNER`;
    $('profName').textContent = s?.displayName || s?.username || 'Student';
    $('profSummary').textContent = `${state.stats.xp} XP · ${state.stats.quizzes} Quizzes · ${acc}% Accuracy`;
    $('btnProfLang').textContent = state.lang === 'ms' ? 'Bahasa Melayu' : 'English';
    $('btnSubjLang').textContent = state.lang === 'ms' ? 'BM' : 'EN';
    $('mistakeCountSub').textContent = `${state.mistakes.length} saved mistake${state.mistakes.length === 1 ? '' : 's'}`;
    $('profMistakesInfo').textContent = `${state.mistakes.length} question(s) queued`;

    const el = $('playScopeChips');
    const chips = [{ id: 'all', label: 'All Subjects' }, ...state.courses.map((c) => ({ id: c.id, label: c.code || txt(c._rawTitle).slice(0, 14) }))];
    el.innerHTML = chips.map((c) => `<button class="ce-chip ${state.playScope === c.id ? 'active' : ''}" data-scope="${esc(c.id)}">${esc(c.label)}</button>`).join('');
    el.querySelectorAll('[data-scope]').forEach((b) => b.addEventListener('click', () => { state.playScope = b.dataset.scope; renderPlayAndProfile(); }));
  }

  /* ── Quiz Engine ── */
  function startQuizSession({ id = '', title, items, mode = 'quick_drill', timedSec = 0, hearts = 0, primerText = '', bonusXp = 40 }) {
    if (!items || !items.length) return api.showToast('No questions available yet.', 'info');
    state.quiz = {
      id, title, mode, items: [...items].sort(() => Math.random() - 0.5),
      index: 0, score: 0, hearts, timeLeft: timedSec, bonusXp, answered: false,
      showPrimer: Boolean(primerText && primerText.trim().length > 20), primerText,
    };
    $('quizTitle').textContent = title;
    $('quizOverlay').classList.add('open');
    clearInterval(state.quizTimer);
    if (timedSec > 0) {
      state.quizTimer = setInterval(() => {
        if (!state.quiz || state.quiz.showPrimer) return;
        state.quiz.timeLeft--;
        updateQuizHud();
        if (state.quiz.timeLeft <= 0) finishQuiz();
      }, 1000);
    }
    renderQuizStage();
  }

  function updateQuizHud() {
    const qz = state.quiz;
    if (!qz) return;
    $('quizProgBar').style.width = `${qz.items.length ? Math.round((qz.index / qz.items.length) * 100) : 0}%`;
    const p = [];
    if (qz.hearts > 0) p.push('❤️'.repeat(qz.hearts));
    if (qz.timeLeft > 0) p.push(`⏱ ${qz.timeLeft}s`);
    p.push(`${Math.min(qz.index + 1, qz.items.length)}/${qz.items.length}`);
    $('quizHudRight').textContent = p.join(' · ');
  }

  function renderQuizStage() {
    const qz = state.quiz;
    if (!qz) return;
    updateQuizHud();
    const stage = $('quizStage');
    if (qz.showPrimer) {
      stage.innerHTML = `
        <div class="ce-chapter-card">
          <div style="font-size:11px;font-weight:800;color:#FF6B78;margin-bottom:6px;">QUICK STUDY PRIMER · READ BEFORE QUIZ</div>
          <h2 style="margin:0 0 10px;">${esc(qz.title)}</h2>
          <div class="ce-note-box">${esc(qz.primerText.slice(0, 1200))}</div>
          <button class="ce-btn-primary" id="btnBeginAfterPrimer" style="margin-top:16px;width:100%;">Start Quiz</button>
        </div>
      `;
      $('btnBeginAfterPrimer').addEventListener('click', () => { qz.showPrimer = false; renderQuizStage(); });
      return;
    }
    if (qz.index >= qz.items.length) return finishQuiz();
    const item = qz.items[qz.index];
    const q = item.q;
    const prompt = txt(q.question || q.prompt || q.text || 'Question');
    const options = (q.options || q.choices || []).map((o) => (typeof o === 'object' ? txt(o.text || o.label || o) : String(o)));
    const correctIndex = typeof q.correctIndex === 'number' ? q.correctIndex : typeof q.answerIndex === 'number' ? q.answerIndex : options.findIndex((o) => o.trim().toLowerCase() === txt(q.answer || q.correctAnswer).trim().toLowerCase());
    const explanation = txt(q.explanation || q.rationale || '');

    stage.innerHTML = `
      <div style="font-size:12px;font-weight:700;color:var(--ce-blue);margin-bottom:6px;">${esc(txt(item.course?._rawTitle) || '')}</div>
      <h2 style="margin:0 0 16px;font-size:18.5px;line-height:1.45;">${esc(prompt)}</h2>
      ${options.length
        ? options.map((opt, i) => `<button class="ce-option-btn" data-opt="${i}"><span style="width:26px;height:26px;border-radius:8px;background:var(--ce-elevated);display:grid;place-items:center;font-size:12px;flex-shrink:0;">${String.fromCharCode(65 + i)}</span><span>${esc(opt)}</span></button>`).join('')
        : `<input class="ce-search-field" id="quizTextAns" placeholder="Type your answer…" /><button class="ce-btn-primary" id="btnCheckTextAns" style="width:100%;">Submit</button>`}
      <div id="quizFeedback" style="display:none;margin-top:12px;" class="ce-chapter-card"></div>
    `;

    const evaluate = (ok, btn) => {
      if (qz.answered) return;
      qz.answered = true;
      if (ok) { qz.score++; if (btn) btn.classList.add('correct'); }
      else {
        if (btn) btn.classList.add('wrong');
        if (qz.hearts > 0) qz.hearts--;
        if (!state.mistakes.some((m) => txt(m.q?.question) === prompt)) {
          state.mistakes.unshift(item);
          state.mistakes = state.mistakes.slice(0, 60);
          saveJson(MISTAKES_KEY, state.mistakes);
        }
      }
      stage.querySelectorAll('.ce-option-btn').forEach((b, i) => { b.disabled = true; if (i === correctIndex) b.classList.add('correct'); });
      const fb = $('quizFeedback');
      fb.style.display = '';
      fb.innerHTML = `
        <div style="font-weight:800;color:${ok ? 'var(--ce-success)' : 'var(--ce-primary)'};margin-bottom:6px;">${ok ? '✓ Correct! +15 XP' : '✕ Incorrect'}</div>
        ${explanation ? `<div style="font-size:13px;color:var(--ce-text-2);line-height:1.5;margin-bottom:12px;">${esc(explanation)}</div>` : ''}
        <button class="ce-btn-primary" id="btnNextQ" style="width:100%;">Continue</button>
      `;
      $('btnNextQ').addEventListener('click', () => {
        if (qz.mode === 'survival' && qz.hearts <= 0) return finishQuiz();
        qz.index++; qz.answered = false; renderQuizStage();
      });
      updateQuizHud();
    };
    stage.querySelectorAll('.ce-option-btn').forEach((b) => b.addEventListener('click', () => evaluate(Number(b.dataset.opt) === correctIndex, b)));
    $('btnCheckTextAns')?.addEventListener('click', () => evaluate($('quizTextAns').value.trim().toLowerCase() === txt(q.answer || q.correctAnswer || '').trim().toLowerCase(), null));
  }

  function finishQuiz() {
    clearInterval(state.quizTimer);
    const qz = state.quiz;
    if (!qz) return;
    const total = qz.items.length;
    const acc = total ? Math.round((qz.score / total) * 100) : 0;
    const earned = qz.score * 15 + (acc >= 60 ? qz.bonusXp : 0);
    state.stats.xp += earned;
    state.stats.quizzes += 1;
    state.stats.correct += qz.score;
    state.stats.totalQ += total;
    state.stats.history = [{ title: qz.title, score: qz.score, total, pct: acc, xp: earned, at: Date.now() }, ...(state.stats.history || [])].slice(0, 15);
    if (qz.id) {
      state.stats.bestScores = state.stats.bestScores || {};
      state.stats.bestScores[qz.id] = Math.max(state.stats.bestScores[qz.id] || 0, acc);
    }
    saveJson(STATS_KEY, state.stats);
    $('quizProgBar').style.width = '100%';
    $('quizStage').innerHTML = `
      <div class="ce-chapter-card" style="text-align:center;padding:28px 18px;">
        <div style="font-size:42px;margin-bottom:8px;">${acc >= 80 ? '🏆' : '🎯'}</div>
        <h2 style="margin:0 0 6px;">${acc >= 60 ? 'Session Complete!' : 'Keep Practising!'}</h2>
        <p style="color:var(--ce-text-2);margin:0 0 18px;">${qz.score}/${total} (${acc}%) · +${earned} XP</p>
        <button class="ce-btn-primary" id="btnFinishClose" style="min-width:160px;">Done</button>
      </div>
    `;
    $('btnFinishClose').addEventListener('click', () => { $('quizOverlay').classList.remove('open'); state.quiz = null; renderAll(); });
  }

  /* ── Labs ── */
  function openFlashcards() {
    const items = collectQuestions(state.playScope).slice(0, 20);
    if (!items.length) return api.showToast('No flashcards yet.', 'info');
    let idx = 0, flipped = false;
    const stage = $('playLabStage');
    const draw = () => {
      const it = items[idx];
      const front = txt(it.q.question || it.q.prompt);
      const opts = (it.q.options || []).map((o) => txt(o));
      const ans = typeof it.q.correctIndex === 'number' && opts[it.q.correctIndex] ? opts[it.q.correctIndex] : txt(it.q.answer || it.q.explanation || 'See notes');
      stage.innerHTML = `<div class="ce-chapter-card"><strong>Flashcard (${idx + 1}/${items.length})</strong><div class="ce-flashcard" id="fcCard"><div style="font-size:11px;font-weight:700;color:var(--ce-warning);margin-bottom:8px;">${flipped ? 'ANSWER' : 'QUESTION'}</div><div style="font-size:16px;font-weight:700;">${esc(flipped ? ans : front)}</div></div><div style="display:flex;gap:8px;justify-content:center;"><button class="ce-btn-secondary" id="fcPrev">‹ Prev</button><button class="ce-btn-primary" id="fcNext">Next ›</button></div></div>`;
      $('fcCard').addEventListener('click', () => { flipped = !flipped; draw(); });
      $('fcPrev').addEventListener('click', () => { idx = (idx - 1 + items.length) % items.length; flipped = false; draw(); });
      $('fcNext').addEventListener('click', () => { idx = (idx + 1) % items.length; flipped = false; draw(); });
    };
    draw();
  }

  function openLogicGateLab() {
    let a = 1, b = 0, gate = 'AND';
    const evalGate = (g, x, y) => g === 'AND' ? x & y : g === 'OR' ? x | y : g === 'NOT' ? (x ? 0 : 1) : g === 'NAND' ? ((x & y) ? 0 : 1) : g === 'NOR' ? ((x | y) ? 0 : 1) : g === 'XOR' ? x ^ y : ((x ^ y) ? 0 : 1);
    const stage = $('playLabStage');
    const draw = () => {
      const out = evalGate(gate, a, b);
      stage.innerHTML = `<div class="ce-chapter-card"><strong>Interactive Logic Gate Lab</strong><div class="ce-chips" style="margin-top:10px;">${['AND','OR','NOT','NAND','NOR','XOR','XNOR'].map((g) => `<button class="ce-chip ${g === gate ? 'active' : ''}" data-gate="${g}">${g}</button>`).join('')}</div><div style="display:flex;align-items:center;justify-content:space-around;padding:16px;background:var(--ce-surface-2);border-radius:14px;"><div style="display:flex;flex-direction:column;gap:8px;"><button class="ce-gate-toggle ${a ? 'high' : ''}" id="btnInA">A=${a}</button>${gate !== 'NOT' ? `<button class="ce-gate-toggle ${b ? 'high' : ''}" id="btnInB">B=${b}</button>` : ''}</div><div style="padding:12px 20px;border-radius:12px;background:var(--ce-elevated);border:1.5px solid var(--ce-blue);font-weight:800;">${gate}</div><div style="width:44px;height:44px;border-radius:999px;background:${out ? '#27B86A' : '#2D3543'};color:#fff;display:grid;place-items:center;font-weight:800;">${out}</div></div></div>`;
      stage.querySelectorAll('[data-gate]').forEach((btn) => btn.addEventListener('click', () => { gate = btn.dataset.gate; draw(); }));
      $('btnInA').addEventListener('click', () => { a = a ? 0 : 1; draw(); });
      $('btnInB')?.addEventListener('click', () => { b = b ? 0 : 1; draw(); });
    };
    draw();
  }

  function openCircuitLab() {
    let v = 9, r = 330, sw = true;
    const vf = 2.0; // Red LED forward voltage
    const stage = $('playLabStage');
    const draw = () => {
      const iMa = sw && v > vf ? ((v - vf) / r) * 1000 : 0;
      const status = !sw ? 'Switch OPEN (0 mA)' : iMa <= 0 ? 'Voltage below LED Vf (2.0V)' : iMa > 30 ? 'WARNING: LED Overcurrent (>30 mA)!' : 'SAFE: LED Lit Normally (5–25 mA)';
      const ledColor = !sw || iMa <= 0 ? '#374151' : iMa > 30 ? '#EF4444' : '#22C55E';
      stage.innerHTML = `
        <div class="ce-chapter-card">
          <strong>2D Circuit Builder (Ohm's Law &amp; LED Lab)</strong>
          <div style="font-size:12px;color:var(--ce-text-2);margin:4px 0 12px;">Goal: Keep LED current between 10 mA and 25 mA using I = (V − Vf) / R.</div>
          <div style="display:flex;align-items:center;justify-content:space-around;padding:18px;border-radius:14px;background:var(--ce-surface-2);margin-bottom:12px;">
            <div style="text-align:center;"><div style="font-weight:800;font-size:18px;color:#60A5FA;">${v.toFixed(1)} V</div><div style="font-size:11px;color:var(--ce-text-2);">Battery</div></div>
            <div style="text-align:center;"><div style="font-weight:800;font-size:18px;color:#FBBF24;">${r} Ω</div><div style="font-size:11px;color:var(--ce-text-2);">Resistor</div></div>
            <button class="ce-gate-toggle ${sw ? 'high' : ''}" id="btnCircSw">${sw ? 'SW: ON' : 'SW: OFF'}</button>
            <div style="text-align:center;">
              <div style="width:42px;height:42px;border-radius:999px;margin:0 auto 4px;background:${ledColor};box-shadow:${sw && iMa > 0 ? `0 0 18px ${ledColor}` : 'none'};"></div>
              <div style="font-size:11px;font-weight:700;">${iMa.toFixed(1)} mA</div>
            </div>
          </div>
          <div style="display:grid;grid-template-columns:1fr 1fr;gap:10px;margin-bottom:10px;">
            <label style="font-size:12px;">Supply Voltage (${v}V)<input id="rngCircV" type="range" min="1.5" max="12" step="0.5" value="${v}" style="width:100%;" /></label>
            <label style="font-size:12px;">Resistor (${r}Ω)<input id="rngCircR" type="range" min="100" max="1000" step="10" value="${r}" style="width:100%;" /></label>
          </div>
          <div style="font-size:12.5px;font-weight:700;color:${iMa > 30 ? '#EF4444' : iMa >= 10 && iMa <= 25 ? '#22C55E' : 'var(--ce-text-2)'};">${status}</div>
        </div>`;
      $('btnCircSw').addEventListener('click', () => { sw = !sw; draw(); });
      $('rngCircV').addEventListener('input', (e) => { v = parseFloat(e.target.value); draw(); });
      $('rngCircR').addEventListener('input', (e) => { r = parseInt(e.target.value, 10); draw(); });
    };
    draw();
  }

  function openCodeLab() {
    const tasks = [
      { code: 'int a = 5, b = 3;\nint c = a * 2 + b;\nprintf("%d", c);', ans: '13', hint: 'Multiplication happens first: 5*2 = 10, then + 3 = 13.' },
      { code: 'int sum = 0;\nfor(int i=1; i<=4; i++) sum += i;\nprintf("%d", sum);', ans: '10', hint: '1 + 2 + 3 + 4 = 10.' },
      { code: 'int x = 10;\nif(x % 2 == 0) printf("EVEN");\nelse printf("ODD");', ans: 'EVEN', hint: '10 modulo 2 is 0, so the if-branch runs.' },
    ];
    let idx = 0;
    const stage = $('playLabStage');
    const draw = () => {
      const t = tasks[idx];
      stage.innerHTML = `
        <div class="ce-chapter-card">
          <strong>C Programming Code Lab (${idx + 1}/${tasks.length})</strong>
          <pre style="margin:10px 0;padding:12px;border-radius:12px;background:#0B0E14;border:1px solid var(--ce-border);color:#E2E8F0;font:13px/1.6 monospace;overflow-x:auto;">${esc(t.code)}</pre>
          <div style="display:flex;gap:8px;">
            <input class="auth-field" id="inpCodeOut" placeholder="Predict exact stdout…" style="margin:0;flex:1;" />
            <button class="ce-btn-primary" id="btnCheckCode">Run Check</button>
          </div>
          <div id="codeLabFeedback" style="margin-top:8px;font-size:12.5px;color:var(--ce-text-2);"></div>
        </div>`;
      $('btnCheckCode').addEventListener('click', () => {
        const val = $('inpCodeOut').value.trim();
        if (val.toUpperCase() === t.ans.toUpperCase()) {
          $('codeLabFeedback').innerHTML = `<span style="color:#22C55E;font-weight:700;">✓ Correct! Output is ${esc(t.ans)}.</span>`;
          setTimeout(() => { idx = (idx + 1) % tasks.length; draw(); }, 1100);
        } else {
          $('codeLabFeedback').innerHTML = `<span style="color:#EF4444;">✗ Not quite. Hint: ${esc(t.hint)}</span>`;
        }
      });
    };
    draw();
  }

  function openPhysicsLab() {
    let u = 4, a = 2, t = 5;
    const stage = $('playLabStage');
    const draw = () => {
      const v = u + a * t;
      const s = u * t + 0.5 * a * t * t;
      stage.innerHTML = `
        <div class="ce-chapter-card">
          <strong>Physics Kinematics Simulator</strong>
          <div style="font-size:12px;color:var(--ce-text-2);margin:4px 0 10px;">v = u + at = <strong>${v.toFixed(1)} m/s</strong> · s = ut + ½at² = <strong>${s.toFixed(1)} m</strong></div>
          <canvas id="physCanvas" width="460" height="150" style="width:100%;height:150px;background:#0B0E14;border-radius:12px;border:1px solid var(--ce-border);margin-bottom:10px;"></canvas>
          <div style="display:grid;grid-template-columns:repeat(3,1fr);gap:8px;">
            <label style="font-size:11.5px;">u = ${u} m/s<input id="rngPhysU" type="range" min="0" max="20" value="${u}" style="width:100%;" /></label>
            <label style="font-size:11.5px;">a = ${a} m/s²<input id="rngPhysA" type="range" min="-4" max="10" step="0.5" value="${a}" style="width:100%;" /></label>
            <label style="font-size:11.5px;">t = ${t} s<input id="rngPhysT" type="range" min="1" max="10" value="${t}" style="width:100%;" /></label>
          </div>
        </div>`;
      const cvs = $('physCanvas');
      const ctx = cvs.getContext('2d');
      ctx.clearRect(0, 0, cvs.width, cvs.height);
      ctx.strokeStyle = 'rgba(255,255,255,0.12)';
      ctx.beginPath(); ctx.moveTo(32, 12); ctx.lineTo(32, 130); ctx.lineTo(445, 130); ctx.stroke();
      ctx.strokeStyle = '#38BDF8'; ctx.lineWidth = 2.5;
      ctx.beginPath();
      const maxV = Math.max(25, Math.abs(v), u);
      for (let step = 0; step <= 40; step++) {
        const ts = (t * step) / 40;
        const vs = u + a * ts;
        const x = 32 + (step / 40) * 400;
        const y = 130 - Math.max(0, Math.min(1, vs / maxV)) * 112;
        if (step === 0) ctx.moveTo(x, y); else ctx.lineTo(x, y);
      }
      ctx.stroke();
      $('rngPhysU').addEventListener('input', (e) => { u = parseFloat(e.target.value); draw(); });
      $('rngPhysA').addEventListener('input', (e) => { a = parseFloat(e.target.value); draw(); });
      $('rngPhysT').addEventListener('input', (e) => { t = parseFloat(e.target.value); draw(); });
    };
    draw();
  }

  function renderProfileAnalytics() {
    const body = $('profAnalyticsBody');
    if (!body) return;
    const acc = state.stats.totalQ ? Math.round((state.stats.correct / state.stats.totalQ) * 100) : 0;
    const lvl = Math.floor(state.stats.xp / 250) + 1;
    const lvlPct = Math.round(((state.stats.xp % 250) / 250) * 100);
    body.innerHTML = `
      <div>
        <div style="display:flex;justify-content:space-between;margin-bottom:4px;"><span>Level ${lvl} Progress</span><strong>${state.stats.xp % 250} / 250 XP</strong></div>
        <div class="ce-prog-track"><div class="ce-prog-fill" style="width:${lvlPct}%;background:var(--ce-primary);"></div></div>
      </div>
      <div>
        <div style="display:flex;justify-content:space-between;margin-bottom:4px;"><span>Overall Accuracy</span><strong>${acc}% (${state.stats.correct}/${state.stats.totalQ})</strong></div>
        <div class="ce-prog-track"><div class="ce-prog-fill" style="width:${acc}%;background:#22C55E;"></div></div>
      </div>
      <div style="display:flex;justify-content:space-between;"><span>Subjects Loaded</span><strong>${state.courses.length} Sem 1 Courses</strong></div>
      <div style="display:flex;justify-content:space-between;"><span>Quizzes Completed</span><strong>${state.stats.quizzes}</strong></div>
    `;
  }

  function initCalc() {
    const keys = ['7','8','9','/','4','5','6','*','1','2','3','-','0','.','=','+','sin(','cos(','sqrt(','C'];
    $('calcKeys').innerHTML = keys.map((k) => `<button class="ce-btn-secondary" data-ckey="${k}" style="padding:11px 0;font-weight:700;">${k}</button>`).join('');
    $('calcKeys').querySelectorAll('[data-ckey]').forEach((b) => {
      b.addEventListener('click', () => {
        const k = b.dataset.ckey, inp = $('calcDisplay');
        if (k === 'C') { inp.value = ''; return; }
        if (k === '=') { try { inp.value = String(Function(`"use strict"; return (${inp.value.replace(/sin\(/g,'Math.sin(').replace(/cos\(/g,'Math.cos(').replace(/sqrt\(/g,'Math.sqrt(')})`)()); } catch (_) { inp.value = 'Error'; } return; }
        inp.value += k;
      });
    });
  }

  function renderAll() {
    renderHome();
    renderSubjectDir();
    if (state.tab === 'subject-detail') renderSubjectDetail();
    renderPlayAndProfile();
    renderProfileAnalytics();
  }

  function wire() {
    document.querySelectorAll('[data-tab]').forEach((b) => b.addEventListener('click', () => switchTab(b.dataset.tab)));
    $('btnBackSubjects').addEventListener('click', () => switchTab('subject'));
    $('subjectSearch').addEventListener('input', renderSubjectDir);
    $('subjectCatChips').querySelectorAll('[data-cat]').forEach((c) => {
      c.addEventListener('click', () => {
        state.subjectCategory = c.dataset.cat;
        $('subjectCatChips').querySelectorAll('[data-cat]').forEach((x) => x.classList.toggle('active', x === c));
        renderSubjectDir();
      });
    });
    $('detailTabs').querySelectorAll('[data-dtab]').forEach((b) => b.addEventListener('click', () => { state.detailTab = b.dataset.dtab; renderSubjectDetail(); }));

    $('btnSubjSort')?.addEventListener('click', () => {
      state.subjectSortAZ = !state.subjectSortAZ;
      $('btnSubjSort').textContent = state.subjectSortAZ ? 'Sort: A-Z' : 'Sort: Default';
      renderSubjectDir();
    });

    const toggleLang = () => {
      state.lang = state.lang === 'en' ? 'ms' : 'en';
      localStorage.setItem(LANG_KEY, state.lang);
      renderAll();
      api.showToast(state.lang === 'ms' ? 'Bahasa Melayu diaktifkan' : 'Switched to English', 'info');
    };
    $('btnRailLang').addEventListener('click', toggleLang);
    $('btnSubjLang').addEventListener('click', toggleLang);
    $('btnProfLang').addEventListener('click', toggleLang);

    $('btnJoinCode').addEventListener('click', () => {
      const code = prompt('Enter Quiz or Course Join Code:');
      if (code && code.trim()) api.showToast(`Searching code "${code.trim()}"…`, 'info');
    });

    $('btnToggleLearnTheme').addEventListener('click', () => {
      const cur = document.documentElement.getAttribute('data-theme') || 'dark';
      document.documentElement.setAttribute('data-theme', cur === 'dark' ? 'light' : 'dark');
    });
    // Flutter LearnProfileScreen parity controls (Daily XP Goal, Text Size, Fluid FX, BTX Creator Prompt)
    const xpGoals = [50, 100, 200, 300];
    let xpGoalIdx = Math.max(0, xpGoals.indexOf(parseInt(localStorage.getItem('cdx_learn_xp_goal') || '100', 10)));
    if ($('btnDailyXpGoal')) {
      $('btnDailyXpGoal').textContent = `${xpGoals[xpGoalIdx]} XP`;
      $('btnDailyXpGoal').addEventListener('click', () => {
        xpGoalIdx = (xpGoalIdx + 1) % xpGoals.length;
        localStorage.setItem('cdx_learn_xp_goal', String(xpGoals[xpGoalIdx]));
        $('btnDailyXpGoal').textContent = `${xpGoals[xpGoalIdx]} XP`;
        api.showToast(`Daily XP Goal set to ${xpGoals[xpGoalIdx]} XP/day.`);
      });
    }
    const textSizes = [{ k: 'Small', px: '13.5px' }, { k: 'Standard', px: '15px' }, { k: 'Large', px: '17px' }];
    let tsIdx = Math.max(0, textSizes.findIndex((x) => x.k === (localStorage.getItem('cdx_learn_text_size') || 'Standard')));
    if ($('btnLearnTextSize')) {
      $('btnLearnTextSize').textContent = textSizes[tsIdx].k;
      document.body.style.fontSize = textSizes[tsIdx].px;
      $('btnLearnTextSize').addEventListener('click', () => {
        tsIdx = (tsIdx + 1) % textSizes.length;
        localStorage.setItem('cdx_learn_text_size', textSizes[tsIdx].k);
        $('btnLearnTextSize').textContent = textSizes[tsIdx].k;
        document.body.style.fontSize = textSizes[tsIdx].px;
      });
    }
    if ($('btnLearnFluidFx')) {
      const syncLF = () => { $('btnLearnFluidFx').textContent = (window.CloudeXImmersive?.isFluidEnabled?.() ?? true) ? 'On' : 'Off'; };
      syncLF();
      $('btnLearnFluidFx').addEventListener('click', () => {
        const next = !(window.CloudeXImmersive?.isFluidEnabled?.() ?? true);
        window.CloudeXImmersive?.setFluidEnabled?.(next);
        syncLF();
      });
    }
    $('btnCopyBtxPrompt')?.addEventListener('click', async () => {
      const promptTxt = 'Act as a Master Teacher (Cikgu Pakar). Convert the attached chapter PDF into a valid CloudeX BTX bilingual JSON (English & Bahasa Melayu Malaysia DBP, no Indonesian words). Teach from zero basics: first show every step using the exact method taught in the material, and directly below it teach an easier/alternative method not taught in the notes. Wrap ALL math, physics, chemistry, and engineering formulas/variables/working in $$...$$ (display) or $...$ (inline) for KaTeX math font—NEVER use backticks or plain text for formulas. Include concise preQuizCards, progressive Tap-First to Type-Later quizzes, and cheatsheet.';
      try { await navigator.clipboard.writeText(promptTxt); api.showToast('BTX Creator Prompt copied!'); } catch (_) { api.showToast('Copy failed.', 'error'); }
    });
    $('btnResetProgress').addEventListener('click', () => {
      if (!confirm('Reset XP and stats?')) return;
      state.stats = { xp: 0, streak: 1, quizzes: 0, correct: 0, totalQ: 0, dailyDoneDate: '', bestScores: {} };
      state.mistakes = [];
      saveJson(STATS_KEY, state.stats);
      saveJson(MISTAKES_KEY, state.mistakes);
      renderAll();
    });

    $('btnPlayDaily').addEventListener('click', () => startQuizSession({ title: 'Daily Goal Drill', items: collectQuestions('all').slice(0, 10), mode: 'daily', timedSec: 200, bonusXp: 100 }));
    document.querySelectorAll('[data-mode]').forEach((card) => {
      card.addEventListener('click', () => {
        const mode = card.dataset.mode, pool = collectQuestions(state.playScope);
        if (mode === 'quick_drill') startQuizSession({ title: 'Quick Drill', items: pool.slice(0, 10), mode });
        else if (mode === 'timed_sprint') startQuizSession({ title: 'Timed Sprint', items: pool.slice(0, 12), mode, timedSec: 90 });
        else if (mode === 'speed_battle') startQuizSession({ title: 'Speed Battle', items: pool.slice(0, 15), mode, timedSec: 60, bonusXp: 70 });
        else if (mode === 'survival') startQuizSession({ title: 'Survival Mode', items: pool.slice(0, 20), mode, hearts: 3 });
        else if (mode === 'boss') startQuizSession({ title: 'Boss Challenge (5 Stages)', items: pool.slice(0, 15), mode, hearts: 3, bonusXp: 120 });
        else if (mode === 'exam') startQuizSession({ title: 'Exam Simulator', items: pool.slice(0, 20), mode, timedSec: 600, bonusXp: 100 });
        else if (mode === 'duel') {
          const code = `DUEL-${Math.random().toString(36).slice(2, 6).toUpperCase()}`;
          api.showToast(`Duel Room ${code} created! Starting synchronized 10-Q match.`, 'info');
          startQuizSession({ title: `Quiz Duel · ${code}`, items: pool.slice(0, 10), mode, timedSec: 120, bonusXp: 90 });
        }
        else startQuizSession({ title: 'Random Mix', items: collectQuestions('all').slice(0, 12), mode });
      });
    });

    $('btnOpenFlashcards').addEventListener('click', openFlashcards);
    $('btnOpenLogicLab').addEventListener('click', openLogicGateLab);
    $('btnOpenCircuitLab')?.addEventListener('click', openCircuitLab);
    $('btnOpenCodeLab')?.addEventListener('click', openCodeLab);
    $('btnOpenPhysicsLab')?.addEventListener('click', openPhysicsLab);
    $('btnOpenMistakes').addEventListener('click', () => {
      if (!state.mistakes.length) return api.showToast('No mistakes saved yet!', 'info');
      startQuizSession({ title: 'Mistake Clinic', items: state.mistakes.slice(0, 15), mode: 'mistake_clinic' });
    });
    $('btnQuitQuiz').addEventListener('click', () => { clearInterval(state.quizTimer); $('quizOverlay').classList.remove('open'); state.quiz = null; });

    const openCalc = () => $('calcModal').classList.remove('hidden');
    $('btnRailCalc').addEventListener('click', openCalc);
    $('btnPlayCalc').addEventListener('click', openCalc);
    $('btnCloseCalc').addEventListener('click', () => $('calcModal').classList.add('hidden'));
  }

  initCalc();
  wire();
  const initTab = new URLSearchParams(window.location.search).get('tab') || 'home';
  switchTab(initTab);
  loadLiveCourses();
})();
