/* Cloudearn Standalone Web Application (cloudearn.bytex.work)
   1:1 feature and design parity with Flutter CloudeX Learn:
   - Winding Snake Road + 5-Round Independent Mastery + 3-Star Subtopic Rings
   - Bilingual EN / Malaysian Academic MS / Bilingual EN+MS + KaTeX Math Rendering
   - Multi-type Quiz Engine + Pre-Quiz Primer Cards + Interrupted Session Resume
   - 7 Math Labs + 4 Physics/Logic Simulators + 4 CodeLab/CLI Workspaces + SM-2 Flashcards
   - BTX v1.0 Studio (.btx / .zip / .json Auto-Heal Importer & Exporter) + Prompt v7.3.3
   - Live CloudeX Account Sync (/api/learn/mastery/sync), AI Teacher, and Study Groups */

(() => {
  const api = window.CloudeXApi;
  const $ = (id) => document.getElementById(id);
  const esc = (s) =>
    String(s ?? '').replace(/[&<>"']/g, (c) => ({
      '&': '&amp;',
      '<': '&lt;',
      '>': '&gt;',
      '"': '&quot;',
      "'": '&#39;',
    }[c]));

  const STATS_KEY = 'ce_web_stats_v2';
  const MASTERY_KEY = 'cloudex_duolingo_node_mastery_v1';
  const MISTAKES_KEY = 'ce_web_mistakes_v1';
  const LANG_KEY = 'ce_web_lang_v1';
  const SAVED_KEY = 'ce_web_saved_v1';
  const CUSTOM_COURSES_KEY = 'ce_web_custom_courses_v1';
  const INTERRUPTED_QUIZ_KEY = 'ce_web_interrupted_quiz_v1';
  const AVATAR_KEY = 'ce_web_avatar_v1';
  const READING_KEY = 'ce_web_reading_v1';
  const SM2_KEY = 'ce_web_sm2_v1';

  const SNAKE_OFFSETS_PX = [0, -54, -68, -28, 40, 62, 22];
  const ROUND_NAMES = {
    1: { en: 'Round 1: Foundation', ms: 'Pusingan 1: Asas' },
    2: { en: 'Round 2: Conceptual', ms: 'Pusingan 2: Konsep' },
    3: { en: 'Round 3: Application', ms: 'Pusingan 3: Aplikasi' },
    4: { en: 'Round 4: Analysis', ms: 'Pusingan 4: Analisis' },
    5: { en: 'Round 5: Mastery', ms: 'Pusingan 5: Penguasaan' },
  };

  function loadJson(key, fallback) {
    try {
      const raw = localStorage.getItem(key);
      return raw ? JSON.parse(raw) : fallback;
    } catch (_) {
      return fallback;
    }
  }

  function saveJson(key, value) {
    try {
      localStorage.setItem(key, JSON.stringify(value));
    } catch (_) {}
  }

  const state = {
    lang: localStorage.getItem(LANG_KEY) || 'en', // 'en' | 'ms' | 'bilingual'
    view: 'home', // 'home' | 'subject' | 'subject-detail' | 'play' | 'btx' | 'profile'
    loadingCourses: true,
    loadError: '',
    courses: [],
    customCourses: loadJson(CUSTOM_COURSES_KEY, []),
    selectedEnrolledId: null,
    subjectCategory: 'All',
    subjectSortMode: 0, // 0: Default, 1: Enrolled/Saved, 2: A-Z
    savedCourseIds: new Set(loadJson(SAVED_KEY, [])),
    activeCourse: null,
    materialsChapterIdx: 0,
    materialsFilter: 'all', // 'all' | 'notes' | 'formula' | 'visual' | 'cheatsheet'
    materialsStepTag: '',
    materialsQuery: '',
    ttsSpeaking: false,
    playScope: 'all',
    playDifficulty: 'all',
    activeWorkspace: 'flashcards',
    mathLabTab: 0,
    simTab: 0,
    codeLabTab: 0,
    nodeMastery: loadJson(MASTERY_KEY, {}),
    readingProgress: loadJson(READING_KEY, {}),
    sm2Cards: loadJson(SM2_KEY, {}),
    stats: loadJson(STATS_KEY, {
      xp: 0,
      streak: 1,
      lastStudyDate: '',
      quizzes: 0,
      correct: 0,
      totalQ: 0,
      dailyDoneDate: '',
      bestScores: {},
      completedChapterIds: [],
      history: [],
    }),
    mistakes: loadJson(MISTAKES_KEY, []),
    interruptedQuiz: loadJson(INTERRUPTED_QUIZ_KEY, null),
    studyGroups: [],
    loadingGroups: false,
    pendingBtxCandidate: null,
    promptCacheTxt: '',
    aiContext: {
      courseTitle: 'CloudeX Learn',
      chapterTitle: '',
      subtopicTitle: '',
      sourceContext: '',
    },
    quiz: null,
    quizTimer: null,
  };

  // Language & KaTeX formatting helpers
  function isMsMode() {
    return state.lang === 'ms';
  }

  function txt(val, forceLang) {
    if (val == null) return '';
    if (typeof val === 'string') return val;
    if (typeof val === 'object') {
      const mode = forceLang || state.lang;
      const en = val.en || val.english || '';
      const ms = val.ms || val.bm || val.my || '';
      if (mode === 'bilingual') {
        if (en && ms && en.trim() !== ms.trim()) return `${en} / ${ms}`;
        return en || ms || '';
      }
      if (mode === 'ms') return ms || en || '';
      return en || ms || '';
    }
    return String(val);
  }

  function renderMathAndText(raw) {
    const str = String(raw ?? '');
    if (!str) return '';
    const tokens = [];
    const mathRegex = /\$\$([\s\S]+?)\$\$|\\\[([\s\S]+?)\\\]|\$([^\n$]+?)\$|\\\(([^\n]+?)\\\)/g;
    let lastIdx = 0;
    let match;
    while ((match = mathRegex.exec(str)) !== null) {
      if (match.index > lastIdx) {
        tokens.push({ type: 'text', val: str.slice(lastIdx, match.index) });
      }
      if (match[1] !== undefined || match[2] !== undefined) {
        tokens.push({ type: 'display', val: (match[1] ?? match[2] ?? '').trim() });
      } else {
        tokens.push({ type: 'inline', val: (match[3] ?? match[4] ?? '').trim() });
      }
      lastIdx = mathRegex.lastIndex;
    }
    if (lastIdx < str.length) {
      tokens.push({ type: 'text', val: str.slice(lastIdx) });
    }

    return tokens.map((tok) => {
      if (tok.type === 'text') {
        return esc(tok.val).replace(/\n/g, '<br />');
      }
      if (window.katex && typeof window.katex.renderToString === 'function') {
        try {
          const html = window.katex.renderToString(tok.val, {
            displayMode: tok.type === 'display',
            throwOnError: false,
            strict: 'ignore',
          });
          return tok.type === 'display' ? `<div class="ce-math-block">${html}</div>` : html;
        } catch (_) {}
      }
      return tok.type === 'display'
        ? `<div class="ce-math-block"><code>${esc(tok.val)}</code></div>`
        : `<code>${esc(tok.val)}</code>`;
    }).join('');
  }

  function promoteLegacyEquationLine(rawLine) {
    const line = String(rawLine || '').trim();
    if (!line || line.includes('$')) return line;
    // Skip C/programming code or prose workflow arrows
    if (/(printf|scanf|#include|->|\/\/|%d|%f|%lf|\bSystem Software\b|\bApplication Software\b)/i.test(line)) {
      return line;
    }
    const looksMathematical =
      /(sqrt\s*\(|\\[a-zA-Z]+|\^[0-9a-zA-Z({\-]|_[0-9a-zA-Z({]|[=±×÷∫∑√])/u.test(line) &&
      line.length <= 180;
    if (!looksMathematical) return line;
    let trailingNote = '';
    const bracketNoteMatch = line.match(/^(.*?)(\s*\[[^\]]*[A-Za-z]{2,}\s+[A-Za-z]{2,}[^\]]*\])\s*$/);
    const coreLine = bracketNoteMatch ? bracketNoteMatch[1].trim() : line;
    if (bracketNoteMatch) trailingNote = ` ${bracketNoteMatch[2].trim()}`;
    let tex = coreLine
      .replace(/sqrt\s*\(([^()]+)\)/gi, '\\sqrt{$1}')
      .replace(/\bpi\b/g, '\\pi ')
      .replace(/\btheta\b/g, '\\theta ')
      .replace(/!=/g, '\\neq ')
      .replace(/>=/g, '\\ge ')
      .replace(/<=/g, '\\le ');
    const colonIdx = tex.indexOf(':');
    if (colonIdx > 0 && colonIdx < 36 && /^[A-Za-z0-9\s()/&-]+$/.test(tex.slice(0, colonIdx))) {
      const label = tex.slice(0, colonIdx + 1);
      const expr = tex.slice(colonIdx + 1).trim();
      return expr ? `${label} $${expr}$${trailingNote}` : line;
    }
    return trailingNote ? `$${tex}$${trailingNote}` : `$$${tex}$$`;
  }

  function renderEquationAwareHtml(val, isEquationBlock = false) {
    if (!isEquationBlock) return renderBilingualHtml(val);
    const applyPromo = (s) =>
      String(s || '')
        .split('\n')
        .map(promoteLegacyEquationLine)
        .join('\n');
    if (val && typeof val === 'object') {
      const promoted = {
        ...val,
        ...(val.en ? { en: applyPromo(val.en) } : {}),
        ...(val.ms ? { ms: applyPromo(val.ms) } : {}),
      };
      return renderBilingualHtml(promoted);
    }
    return renderMathAndText(applyPromo(txt(val)));
  }

  function renderBilingualHtml(val) {
    if (val && typeof val === 'object' && state.lang === 'bilingual') {
      const en = val.en || '';
      const ms = val.ms || val.bm || '';
      if (en && ms && en.trim() !== ms.trim()) {
        return `<div>${renderMathAndText(en)}</div><div style="margin-top:4px;font-size:0.92em;color:var(--ce-text-2);">${renderMathAndText(ms)}</div>`;
      }
    }
    return renderMathAndText(txt(val));
  }

  // Theme management (modern-web-guidance dark-mode-toggle)
  function getSystemScheme() {
    return window.matchMedia && window.matchMedia('(prefers-color-scheme: light)').matches
      ? 'light'
      : 'dark';
  }

  function getRenderedScheme() {
    const stored = localStorage.getItem('color-scheme');
    if (stored === 'light' || stored === 'dark') return stored;
    return getSystemScheme();
  }

  function syncThemeDom() {
    const stored = localStorage.getItem('color-scheme');
    const meta = document.querySelector('meta[name="color-scheme"]');
    if (meta) {
      meta.content = (stored === 'light' || stored === 'dark') ? stored : 'light dark';
    }
    const rendered = getRenderedScheme();
    document.documentElement.setAttribute('data-theme', rendered);
    const activeChoice = (stored === 'light' || stored === 'dark') ? stored : 'system';
    document.querySelectorAll('[data-theme-choice]').forEach((btn) => {
      const on = btn.dataset.themeChoice === activeChoice;
      btn.classList.toggle('active', on);
      btn.setAttribute('aria-pressed', String(on));
    });
  }

  function setExplicitThemeChoice(choice) {
    if (choice === 'system') {
      localStorage.removeItem('color-scheme');
    } else if (choice === 'light' || choice === 'dark') {
      localStorage.setItem('color-scheme', choice);
    }
    syncThemeDom();
  }

  function toggleTwoStateComfortTheme() {
    const rendered = getRenderedScheme();
    const target = rendered === 'dark' ? 'light' : 'dark';
    if (target === getSystemScheme()) {
      localStorage.removeItem('color-scheme');
    } else {
      localStorage.setItem('color-scheme', target);
    }
    syncThemeDom();
  }

  // Native <dialog> helpers + light-dismiss fallback (modern-web-guidance dialog)
  function initDialogs() {
    const supportsClosedBy = 'closedBy' in HTMLDialogElement.prototype;
    document.querySelectorAll('dialog.ce-dialog').forEach((dlg) => {
      dlg.addEventListener('close', () => {
        dlg.returnValue = '';
      });
      if (!supportsClosedBy && dlg.getAttribute('closedby') === 'any') {
        const outside = (e) => {
          const r = dlg.getBoundingClientRect();
          return e.clientX < r.left || e.clientX > r.right || e.clientY < r.top || e.clientY > r.bottom;
        };
        let pressedOutside = false;
        dlg.addEventListener('pointerdown', (e) => {
          pressedOutside = e.target === dlg && outside(e);
        });
        dlg.addEventListener('pointerup', (e) => {
          if (pressedOutside && e.target === dlg && outside(e)) dlg.close();
          pressedOutside = false;
        });
      }
    });
    document.querySelectorAll('[data-close-dialog]').forEach((btn) => {
      btn.addEventListener('click', () => {
        const dlg = $(btn.dataset.closeDialog);
        if (dlg && dlg.open) dlg.close();
      });
    });
  }

  function openDialog(id) {
    const dlg = $(id);
    if (!dlg) return;
    if (!dlg.open) dlg.showModal();
  }

  function closeDialog(id) {
    const dlg = $(id);
    if (dlg && dlg.open) dlg.close();
  }

  // Accessible tablists (modern-web-guidance tabs: aria-selected, hidden="until-found", beforematch)
  function wireTablist(tablistId, onSelect) {
    const tablist = $(tablistId);
    if (!tablist) return;
    const tabs = Array.from(tablist.querySelectorAll('[role="tab"]'));
    if (!tabs.length) return;

    const activateTab = (selectedTab, moveFocus = false) => {
      tabs.forEach((tab) => {
        const isSel = tab === selectedTab;
        tab.setAttribute('aria-selected', String(isSel));
        tab.toggleAttribute('focusgroupstart', isSel);
        const panel = $(tab.dataset.panel);
        if (panel) {
          if (isSel) {
            panel.removeAttribute('hidden');
          } else {
            panel.setAttribute('hidden', 'until-found');
          }
        }
      });
      if (moveFocus) selectedTab.focus();
      try {
        selectedTab.scrollIntoView({ block: 'nearest', inline: 'nearest' });
      } catch (_) {}
      if (onSelect) onSelect(selectedTab.dataset.panel, selectedTab);
    };

    tabs.forEach((tab, idx) => {
      tab.addEventListener('click', () => activateTab(tab, false));
      const panel = $(tab.dataset.panel);
      if (panel) {
        panel.addEventListener('beforematch', () => activateTab(tab, false));
      }
      if (!Object.hasOwn(HTMLElement.prototype, 'focusGroup')) {
        tab.addEventListener('keydown', (e) => {
          let nextIdx = -1;
          if (e.key === 'ArrowRight') nextIdx = (idx + 1) % tabs.length;
          else if (e.key === 'ArrowLeft') nextIdx = (idx - 1 + tabs.length) % tabs.length;
          else if (e.key === 'Home') nextIdx = 0;
          else if (e.key === 'End') nextIdx = tabs.length - 1;
          if (nextIdx >= 0) {
            e.preventDefault();
            activateTab(tabs[nextIdx], true);
          }
        });
      }
    });
  }

  // Course & subject cover/color mapping (1:1 LearningHubScreen._draftCoverFor)
  function coverForCourse(c) {
    const hay = `${c?.courseCode || c?.code || ''} ${c?.category || ''} ${txt(c?._rawTitle || c?.title, 'en')}`.toLowerCase();
    if (hay.includes('math') || hay.includes('imq') || hay.includes('calc') || hay.includes('algebra')) {
      return './assets/subjects/subj_math.jpg';
    }
    if (hay.includes('program') || hay.includes('emk11003') || hay.includes('code') || hay.includes('cad') || hay.includes('emk18003')) {
      return './assets/subjects/subj_programming.jpg';
    }
    if (hay.includes('skill') || hay.includes('emk18103') || hay.includes('electr') || hay.includes('circuit') || hay.includes('phys')) {
      return './assets/subjects/subj_electrical.jpg';
    }
    return './assets/subjects/subj_science.jpg';
  }

  function catColorForCourse(c) {
    const hay = `${c?.courseCode || c?.code || ''} ${c?.category || ''} ${txt(c?._rawTitle || c?.title, 'en')}`.toLowerCase();
    if (hay.includes('math') || hay.includes('imq')) return '#C58A35';
    if (hay.includes('program') || hay.includes('emk11003')) return '#625FA8';
    if (hay.includes('science') || hay.includes('emk11103')) return '#278C89';
    if (hay.includes('skill') || hay.includes('emk18103') || hay.includes('cad') || hay.includes('emk18003')) return '#477DB8';
    return '#7057C8';
  }

  function displayChapterNum(ch, idx) {
    const n = Number(ch?.number || 0);
    if (idx > 0 && n <= 1) return idx + 1;
    return n > 0 ? n : idx + 1;
  }

  function cleanChapterTitle(ch) {
    const raw = txt(ch?.title).trim();
    const cleaned = raw.replace(/^(Ch|Chapter|Bab)\s*\d+\s*[:\-–.]?\s*/i, '').trim();
    return cleaned || raw || 'Chapter';
  }

  function stripLeadingSubtopicCode(rawTitle, code) {
    const t = String(rawTitle || '').trim();
    if (code && t.startsWith(code)) {
      const stripped = t.slice(code.length).replace(/^[\s:\-–.]+/, '').trim();
      if (stripped) return stripped;
    }
    const strippedAny = t.replace(/^\d+(?:\.\d+)+\s*[:\-–.]?\s*/, '').trim();
    return strippedAny || t;
  }

  function resolveSubtopics(ch, chNum) {
    const subs = Array.isArray(ch?.subtopics) ? ch.subtopics : [];
    if (subs.length > 0) {
      return subs.map((s, idx) => {
        const code = `${chNum}.${idx + 1}`;
        return {
          code,
          title: stripLeadingSubtopicCode(txt(s), code) || `Subtopic ${code}`,
          raw: s,
        };
      });
    }
    const tagMap = new Map();
    for (const b of (ch?.noteBlocks || [])) {
      const tag = String(b?.stepTag || '').trim();
      const m = tag.match(/^(\d+\.\d+)/);
      if (m && !tagMap.has(m[1])) {
        tagMap.set(m[1], stripLeadingSubtopicCode(txt(b.title), m[1]) || `Subtopic ${m[1]}`);
      }
    }
    if (tagMap.size > 0) {
      return Array.from(tagMap.entries()).map(([code, title]) => ({ code, title, raw: title }));
    }
    return [{
      code: `${chNum}.1`,
      title: cleanChapterTitle(ch),
      raw: ch?.title || '',
    }];
  }

  function masteryKey(courseId, chId, subCode) {
    return `${courseId}::${chId}::${subCode}`;
  }

  function getNodeMastery(courseId, chId, subCode) {
    const rec = state.nodeMastery[masteryKey(courseId, chId, subCode)];
    const completedRounds = Math.max(0, Math.min(5, Number(rec?.r || 0)));
    const scoreSum = Number(rec?.s || 0);
    const attemptCount = Number(rec?.c || 0);
    const avgAccuracy = attemptCount > 0 ? Math.min(100, Math.round(scoreSum / attemptCount)) : 0;
    let stars = 0;
    if (completedRounds >= 5) {
      stars = avgAccuracy >= 88 ? 3 : avgAccuracy >= 65 ? 2 : 1;
    }
    return { completedRounds, scoreSum, attemptCount, avgAccuracy, stars };
  }

  function recordNodeRoundMastery(courseId, chId, subCode, attemptedRound, pct, passingThreshold = 70) {
    const key = masteryKey(courseId, chId, subCode);
    const prev = getNodeMastery(courseId, chId, subCode);
    let nextRounds = prev.completedRounds;
    const passed = pct >= passingThreshold;
    if (passed && attemptedRound >= prev.completedRounds + 1) {
      nextRounds = Math.min(5, attemptedRound);
    }
    state.nodeMastery[key] = {
      r: nextRounds,
      s: prev.scoreSum + pct,
      c: prev.attemptCount + 1,
    };
    saveJson(MASTERY_KEY, state.nodeMastery);
    return { passed, nextRounds };
  }

  function computeCourseProgressPct(course) {
    if (!course) return 0;
    const chapters = course.chapters || [];
    if (!chapters.length) return 0;
    let totalSegments = 0;
    let doneSegments = 0;
    chapters.forEach((ch, idx) => {
      const chNum = displayChapterNum(ch, idx);
      const subs = resolveSubtopics(ch, chNum);
      subs.forEach((sub) => {
        totalSegments += 5;
        doneSegments += getNodeMastery(course.id, ch.id || `ch_${chNum}`, sub.code).completedRounds;
      });
    });
    if (totalSegments === 0) return 0;
    return Math.min(100, Math.round((doneSegments / totalSegments) * 100));
  }

  function collectAllChapterAssessments(ch) {
    const list = [
      ...(Array.isArray(ch?.quizzes) ? ch.quizzes : []),
      ...(Array.isArray(ch?.assessments) ? ch.assessments : []),
      ...(Array.isArray(ch?.practiceExercises) ? ch.practiceExercises : []),
    ];
    if (Array.isArray(ch?.microTopics)) {
      for (const mt of ch.microTopics) {
        if (mt && Array.isArray(mt.questions) && mt.questions.length > 0) {
          list.push({
            id: mt.id || `mt_${mt.code || ''}`,
            title: mt.title,
            targetSubtopic: mt.code || '',
            questions: mt.questions,
          });
        }
      }
    }
    if (ch?.chapterTest && Array.isArray(ch.chapterTest.questions)) {
      list.push({ ...ch.chapterTest, kind: 'chapterTest' });
    }
    return list;
  }

  function collectQuestions(courseId = 'all', difficultyFilter = 'all') {
    const out = [];
    const seen = new Set();
    for (const c of state.courses) {
      if (courseId !== 'all' && c.id !== courseId) continue;
      for (const ch of (c.chapters || [])) {
        for (const a of collectAllChapterAssessments(ch)) {
          for (const q of (a.questions || [])) {
            const qid = q.id || `${c.id}_${ch.id}_${txt(q.question || q.prompt, 'en').slice(0, 40)}`;
            if (seen.has(qid)) continue;
            if (difficultyFilter !== 'all') {
              const d = String(q.difficulty || 'medium').toLowerCase();
              if (difficultyFilter === 'easy' && !/(easy|basic|foundation|senang)/.test(d)) continue;
              if (difficultyFilter === 'medium' && !/(medium|inter|application|sederhana)/.test(d)) continue;
              if (difficultyFilter === 'hard' && !/(hard|adv|expert|mastery|susah)/.test(d)) continue;
            }
            seen.add(qid);
            out.push({ course: c, chapter: ch, assessment: a, q });
          }
        }
        for (const q of (ch.questions || [])) {
          const qid = q.id || `${c.id}_${ch.id}_${txt(q.question || q.prompt, 'en').slice(0, 40)}`;
          if (!seen.has(qid)) {
            seen.add(qid);
            out.push({ course: c, chapter: ch, assessment: null, q });
          }
        }
      }
    }
    return out;
  }

  // Five-Round Independent Question Pool Resolver (1:1 BTX v7.3.3 & FiveRoundQuizEngine)
  function buildSubtopicRoundSession(course, ch, chIdx, subCode, subTitle, roundNumber) {
    const assessments = collectAllChapterAssessments(ch);
    // 1. Exact BTX v1.0 match: targetSubtopic == subCode && roundNumber == 1..5
    const exactQuiz = assessments.find(
      (a) =>
        String(a.targetSubtopic || '').trim() === subCode &&
        Number(a.roundNumber) === roundNumber &&
        Array.isArray(a.questions) &&
        a.questions.length > 0
    );
    if (exactQuiz) {
      return {
        id: exactQuiz.id || `${course.id}_${subCode}_R${roundNumber}`,
        title: `${subCode} ${subTitle}`,
        roundNumber,
        subCode,
        passingPercentage: Number(exactQuiz.config?.passingPercentage || exactQuiz.passingPercentage || 70),
        preQuizCards: Array.isArray(exactQuiz.preQuizCards) ? exactQuiz.preQuizCards : [],
        items: exactQuiz.questions.map((q) => ({ course, chapter: ch, assessment: exactQuiz, q })),
      };
    }

    // 2. Subtopic-filtered or chapter-level progressive 5-slice non-overlapping partition
    const allChapterQs = [];
    const seen = new Set();
    for (const a of assessments) {
      if (a.kind === 'chapterTest') continue;
      for (const q of (a.questions || [])) {
        const k = q.id || txt(q.question || q.prompt, 'en');
        if (!seen.has(k)) {
          seen.add(k);
          allChapterQs.push(q);
        }
      }
    }
    for (const q of (ch.questions || [])) {
      const k = q.id || txt(q.question || q.prompt, 'en');
      if (!seen.has(k)) {
        seen.add(k);
        allChapterQs.push(q);
      }
    }

    let subPool = allChapterQs.filter((q) => {
      const tag = String(q.subtopic || q.stepTag || q.targetSubtopic || '').trim();
      return tag === subCode || tag.startsWith(`${subCode}.`);
    });
    if (subPool.length < 5) subPool = allChapterQs;

    const diffRank = (q) => {
      const d = String(q.difficulty || '').toLowerCase();
      if (/(basic|easy|foundation)/.test(d)) return 0;
      if (/(medium|conceptual|application)/.test(d)) return 1;
      if (/(hard|analysis)/.test(d)) return 2;
      if (/(expert|mastery)/.test(d)) return 3;
      return 1;
    };
    const sorted = [...subPool].sort((a, b) => diffRank(a) - diffRank(b));
    const perRound = Math.max(1, Math.ceil(sorted.length / 5));
    const start = (roundNumber - 1) * perRound;
    let slice = sorted.slice(start, start + perRound);
    if (!slice.length) {
      slice = sorted.filter((_, i) => i % 5 === (roundNumber - 1));
    }
    if (!slice.length) slice = sorted.slice(0, 10);

    // Spaced review: Subtopic 2+ blends up to 2 questions from earlier subtopics
    const subParts = subCode.split('.');
    const subIdxNum = Number(subParts[1] || 1);
    if (subIdxNum > 1) {
      const earlierQs = allChapterQs.filter((q) => {
        const tag = String(q.subtopic || q.stepTag || '').trim();
        return tag && tag < subCode && !slice.includes(q);
      });
      if (earlierQs.length > 0) {
        slice = [...slice, ...earlierQs.slice(0, 2)];
      }
    }

    return {
      id: `${course.id}_${subCode}_R${roundNumber}`,
      title: `${subCode} ${subTitle}`,
      roundNumber,
      subCode,
      passingPercentage: 70,
      preQuizCards: [],
      items: slice.map((q) => ({ course, chapter: ch, assessment: null, q })),
    };
  }

  function extractPrimerCards(course, ch, subCode, explicitCards = []) {
    if (Array.isArray(explicitCards) && explicitCards.length > 0) {
      return explicitCards.map((c) => ({
        title: txt(c.title || c.heading) || `${subCode || 'Topic'} Key Concept`,
        body: txt(c.content || c.body || c.text),
      })).filter((c) => c.body);
    }
    const blocks = [
      ...(Array.isArray(ch?.cheatsheet) ? ch.cheatsheet : []),
      ...(Array.isArray(ch?.noteBlocks) ? ch.noteBlocks : []),
    ].filter((b) => {
      if (!subCode) return true;
      const tag = String(b?.stepTag || '').trim();
      return !tag || tag === subCode || tag.startsWith(`${subCode}.`);
    });
    const out = [];
    for (const b of blocks) {
      const title = txt(b.title || b.heading) || `Chapter ${ch?.number || 1} Note`;
      const body = txt(b.content || b.body || b.formula || b.text) ||
        (Array.isArray(b.items) ? b.items.map((x) => txt(x)).join('\n') : '');
      if (body && body.trim().length > 12) {
        out.push({ title, body: body.slice(0, 700) });
      }
      if (out.length >= 2) break;
    }
    return out;
  }

  // Load live courses from Worker / Hugging Face + merge custom imported .btx packages
  async function loadLiveCourses() {
    state.loadingCourses = true;
    state.loadError = '';
    renderCatalogStatus();
    try {
      const descriptors = await api.listLearnCourses();
      const fetched = await Promise.all(
        descriptors.map(async (desc) => {
          try {
            const json = await api.fetchLearnCourseJson(desc);
            if (!json || typeof json !== 'object') return null;
            const id = json.id || desc.id || desc.name;
            return { ...json, id, _rawTitle: json.title || desc.summary?.title || id };
          } catch (_) {
            return null;
          }
        })
      );
      const remoteList = fetched.filter(Boolean);
      const mergedMap = new Map();
      remoteList.forEach((c) => mergedMap.set(c.id, c));
      state.customCourses.forEach((c) => mergedMap.set(c.id, { ...c, _isCustomBtx: true, _rawTitle: c.title || c.id }));
      state.courses = Array.from(mergedMap.values());
      if (state.courses.length && !state.selectedEnrolledId) {
        state.selectedEnrolledId = state.courses[0].id;
      }
    } catch (err) {
      if (state.customCourses.length > 0) {
        state.courses = state.customCourses.map((c) => ({ ...c, _isCustomBtx: true, _rawTitle: c.title || c.id }));
        state.selectedEnrolledId = state.courses[0].id;
      } else {
        state.loadError = err?.message || 'Unable to reach Cloudearn course catalog.';
      }
    } finally {
      state.loadingCourses = false;
      renderCatalogStatus();
      renderAll();
      handleInitialDeepLink();
    }
  }

  function renderCatalogStatus() {
    const slot = $('catalogStatusSlot');
    if (!slot) return;
    if (state.loadingCourses && state.courses.length === 0) {
      slot.innerHTML = `
        <div class="ce-state-box">
          <h2 class="ce-state-title">Loading CloudeX Learn catalog...</h2>
          <p class="ce-state-desc">Fetching live semester subjects, Winding Snake Road chapters, and BTX question banks.</p>
        </div>
      `;
      return;
    }
    if (state.loadError && state.courses.length === 0) {
      slot.innerHTML = `
        <div class="ce-state-box">
          <h2 class="ce-state-title">Could not load cloud subjects</h2>
          <p class="ce-state-desc">${esc(state.loadError)} Check your internet connection, retry sync, or import a local <code>.btx</code> course file.</p>
          <div style="display:flex;gap:8px;justify-content:center;flex-wrap:wrap;">
            <button type="button" class="ce-btn-primary" id="btnRetryCatalog">Retry Cloud Sync</button>
            <button type="button" class="ce-btn-secondary" id="btnFallbackImportBtx">Import Local .btx</button>
          </div>
        </div>
      `;
      $('btnRetryCatalog')?.addEventListener('click', loadLiveCourses);
      $('btnFallbackImportBtx')?.addEventListener('click', () => openDialog('btxImportDialog'));
      return;
    }
    slot.innerHTML = '';
  }

  // Navigation & URL deep-linking (?tab=..., ?course=..., ?q=..., ?quiz=...)
  function switchView(view, pushUrl = true) {
    if (state.ttsSpeaking && window.speechSynthesis) {
      window.speechSynthesis.cancel();
      state.ttsSpeaking = false;
    }
    state.view = view;
    const views = ['home', 'subject', 'subject-detail', 'play', 'btx', 'profile'];
    views.forEach((v) => {
      const sec = $(`view-${v}`);
      if (sec) sec.hidden = v !== view;
    });

    const activeNavKey = view === 'subject-detail' ? 'subject' : view;
    document.querySelectorAll('.ce-rail-btn[data-nav], .ce-dock-btn[data-nav]').forEach((btn) => {
      const isAct = btn.dataset.nav === activeNavKey;
      btn.classList.toggle('active', isAct);
      if (isAct) btn.setAttribute('aria-current', 'page');
      else btn.removeAttribute('aria-current');
    });

    const titles = {
      home: 'Cloudearn Learning Hub',
      subject: 'Subjects & Courses',
      'subject-detail': txt(state.activeCourse?._rawTitle) || 'Subject Learning Path',
      play: 'Play Arena & Engineering Labs',
      btx: 'BTX v1.0 Studio',
      profile: 'Learner Profile & Settings',
    };
    $('pageMainHeading').textContent = titles[view] || 'Cloudearn';

    if (pushUrl) {
      const url = new URL(window.location.href);
      if (view === 'subject-detail' && state.activeCourse) {
        url.searchParams.set('course', state.activeCourse.id);
        url.searchParams.delete('tab');
      } else {
        url.searchParams.delete('course');
        if (view === 'home') url.searchParams.delete('tab');
        else url.searchParams.set('tab', view);
      }
      window.history.replaceState({}, '', url.toString());
    }

    renderAll();
    window.scrollTo({ top: 0, behavior: 'instant' });
  }

  let deepLinkHandled = false;
  function handleInitialDeepLink() {
    if (deepLinkHandled) return;
    deepLinkHandled = true;
    const params = new URLSearchParams(window.location.search);
    const qParam = params.get('q');
    const courseParam = params.get('course');
    const quizParam = params.get('quiz') || (window.location.pathname.match(/^\/quiz\/([A-Za-z0-9_-]+)/)?.[1] || '');
    const tabParam = params.get('tab');

    if (quizParam) {
      openSharedQuizCode(quizParam);
      return;
    }
    if (courseParam && state.courses.length) {
      const found = state.courses.find(
        (c) => c.id.toLowerCase() === courseParam.toLowerCase() ||
          String(c.courseCode || c.code || '').toLowerCase() === courseParam.toLowerCase()
      );
      if (found) {
        openCourseDetail(found);
        return;
      }
    }
    if (tabParam && ['home', 'subject', 'play', 'btx', 'profile'].includes(tabParam)) {
      switchView(tabParam, false);
    }
    if (qParam) {
      openGlobalSearch(qParam);
    }
  }

  function openCourseDetail(course) {
    if (!course) return;
    state.activeCourse = course;
    state.selectedEnrolledId = course.id;
    state.materialsChapterIdx = 0;
    state.materialsStepTag = '';
    switchView('subject-detail');
  }

  // TAB 1: HOME (1:1 LearningHubScreen._buildHomeTab)
  function renderHome() {
    const session = api.getSession();
    const displayName = session?.displayName || session?.username || 'Student';
    const lvl = Math.floor((state.stats.xp || 0) / 250) + 1;
    $('homeDisplayName').textContent = displayName;
    $('homeLevelBadge').textContent = `LEVEL ${lvl}`;
    $('homeStreakVal').textContent = String(state.stats.streak || 1);
    $('homeXpVal').textContent = String(state.stats.xp || 0);

    const savedAvatar = localStorage.getItem(AVATAR_KEY);
    const homeAv = $('btnHomeAvatar');
    if (savedAvatar && homeAv) {
      homeAv.innerHTML = `<img src="${esc(savedAvatar)}" alt="${esc(displayName)} avatar" width="44" height="44" />`;
    }

    // Interrupted Quiz Resume Banner
    const resumeSlot = $('resumeQuizBannerSlot');
    if (state.interruptedQuiz && state.interruptedQuiz.items?.length) {
      const iq = state.interruptedQuiz;
      resumeSlot.innerHTML = `
        <div class="ce-resume-banner">
          <div>
            <div class="ce-eyebrow-status">${isMsMode() ? 'SAMBUNG SESI KUIZ' : 'RESUME INTERRUPTED QUIZ'}</div>
            <strong>${esc(iq.title)}</strong>
            <div class="ce-sec-sub">Question ${iq.index + 1} of ${iq.items.length} · Score ${iq.score}/${iq.index}</div>
          </div>
          <div style="display:flex;gap:8px;">
            <button type="button" class="ce-btn-secondary ce-btn-compact" id="btnDiscardResume">${isMsMode() ? 'Buang' : 'Discard'}</button>
            <button type="button" class="ce-btn-primary ce-btn-compact" id="btnDoResumeQuiz">${isMsMode() ? 'Sambung' : 'Resume'}</button>
          </div>
        </div>
      `;
      $('btnDiscardResume')?.addEventListener('click', () => {
        state.interruptedQuiz = null;
        localStorage.removeItem(INTERRUPTED_QUIZ_KEY);
        renderHome();
      });
      $('btnDoResumeQuiz')?.addEventListener('click', () => {
        const saved = state.interruptedQuiz;
        state.interruptedQuiz = null;
        localStorage.removeItem(INTERRUPTED_QUIZ_KEY);
        resumeQuizSession(saved);
      });
    } else {
      resumeSlot.innerHTML = '';
    }

    // Continue ProgressCard
    const contCourse = state.courses.find((c) => c.id === state.selectedEnrolledId) || state.courses[0];
    const contSlot = $('continueCardSlot');
    if (contCourse) {
      const chapters = contCourse.chapters || [];
      const ch = chapters[0];
      const cover = coverForCourse(contCourse);
      const pct = computeCourseProgressPct(contCourse);
      const status = pct >= 100
        ? (isMsMode() ? 'Selesai Sepenuhnya' : 'Course Mastered')
        : pct >= 50
          ? (isMsMode() ? 'Hampir Tamat' : 'Halfway Mastered')
          : pct > 0
            ? (isMsMode() ? 'Sedang Belajar' : 'In Progress')
            : (isMsMode() ? 'Sedia Dimulakan' : 'Ready to Start');

      contSlot.innerHTML = `
        <button type="button" class="ce-continue-card" id="btnContinueCourse">
          <img class="ce-continue-bg" src="${cover}" alt="" width="400" height="160" />
          <div class="ce-continue-glass">
            <div class="ce-cover-84">
              <img src="${cover}" alt="${esc(txt(contCourse._rawTitle))} cover" width="84" height="84" />
            </div>
            <div class="ce-continue-body">
              <div class="ce-continue-top">
                <div style="min-width:0;">
                  <div class="ce-continue-title">${isMsMode() ? 'Sambung Belajar' : 'Continue'}</div>
                  <div class="ce-continue-sub">${esc(txt(contCourse._rawTitle))} · ${chapters.length} ${isMsMode() ? 'Bab' : 'Chapters'}</div>
                </div>
                <span class="ce-play-circle-36" aria-hidden="true">
                  <svg viewBox="0 0 24 24" fill="currentColor" width="16" height="16"><path d="M8 5v14l11-7z"/></svg>
                </span>
              </div>
              <div class="ce-prog-row">
                <div class="ce-prog-track"><div class="ce-prog-fill" style="width:${Math.max(5, pct)}%;"></div></div>
                <span class="ce-prog-pct">${pct}%</span>
              </div>
              <div class="ce-prog-status">${esc(status)}${ch ? ` · Ch ${displayChapterNum(ch, 0)}: ${esc(cleanChapterTitle(ch))}` : ''}</div>
            </div>
          </div>
        </button>
      `;
      $('btnContinueCourse')?.addEventListener('click', () => openCourseDetail(contCourse));
    } else {
      contSlot.innerHTML = '';
    }

    // Enrolled Subject Strip
    const strip = $('enrolledStrip');
    if (state.courses.length > 0) {
      strip.innerHTML = state.courses.map((c) => {
        const sel = c.id === state.selectedEnrolledId;
        const col = catColorForCourse(c);
        const shortName = c.courseCode || c.code || txt(c._rawTitle);
        return `
          <button
            type="button"
            role="listitem"
            class="ce-subj-tile ${sel ? 'selected' : ''}"
            data-enr-id="${esc(c.id)}"
            aria-label="${esc(txt(c._rawTitle))} (${sel ? 'Selected, tap again to open path' : 'Select subject'})"
          >
            <span class="ce-subj-box" style="${sel ? `border-color:${col};` : ''}">
              <img src="${coverForCourse(c)}" alt="" width="74" height="74" />
            </span>
            <span class="ce-subj-label">${esc(shortName)}</span>
          </button>
        `;
      }).join('');

      strip.querySelectorAll('[data-enr-id]').forEach((tile) => {
        tile.addEventListener('click', () => {
          const id = tile.dataset.enrId;
          const target = state.courses.find((c) => c.id === id);
          if (state.selectedEnrolledId === id && target) {
            openCourseDetail(target);
          } else {
            state.selectedEnrolledId = id;
            renderHome();
          }
        });
      });
    } else {
      strip.innerHTML = '';
    }

    // Home Quiz Grid for Selected Subject
    const selectedCourse = state.courses.find((c) => c.id === state.selectedEnrolledId) || state.courses[0];
    const openSubBtn = $('btnOpenSelectedSubject');
    if (selectedCourse) {
      $('homeQuizSub').textContent = `${txt(selectedCourse._rawTitle)} (${selectedCourse.courseCode || selectedCourse.code || selectedCourse.id})`;
      openSubBtn.hidden = false;
      openSubBtn.onclick = () => openCourseDetail(selectedCourse);
    } else {
      openSubBtn.hidden = true;
    }

    const cards = [];
    if (selectedCourse) {
      for (let chIdx = 0; chIdx < (selectedCourse.chapters || []).length; chIdx++) {
        const ch = selectedCourse.chapters[chIdx];
        const chNum = displayChapterNum(ch, chIdx);
        const qGroups = collectAllChapterAssessments(ch);
        for (let qIdx = 0; qIdx < qGroups.length; qIdx++) {
          const qz = qGroups[qIdx];
          if (!(qz.questions || []).length) continue;
          cards.push({ course: selectedCourse, ch, chIdx, chNum, qz });
          if (cards.length >= 8) break;
        }
        if (cards.length >= 8) break;
      }
    }

    const qGrid = $('homeQuizGrid');
    if (cards.length > 0) {
      qGrid.innerHTML = cards.map((item, idx) => {
        const code = item.course.courseCode || item.course.code || '';
        const qCount = item.qz.questions.length;
        const qzId = item.qz.id || `${item.course.id}_ch${item.chNum}_${idx}`;
        const best = state.stats.bestScores?.[qzId] || 0;
        const passThresh = Number(item.qz.config?.passingPercentage || 70);
        const isDone = best >= passThresh;
        const roundBadge = item.qz.roundNumber ? `R${item.qz.roundNumber}` : (isDone ? 'DONE' : 'QUIZ');
        const title = txt(item.qz.title) || `Ch ${item.chNum}: ${cleanChapterTitle(item.ch)}`;
        return `
          <button type="button" class="ce-quiz-card" data-launch-card="${idx}">
            <div class="ce-quiz-cover-wrap">
              <img src="${coverForCourse(item.course)}" alt="" width="240" height="78" loading="lazy" />
              <span class="ce-quiz-tag ${isDone ? 'done' : ''}">${esc(isDone ? 'DONE' : roundBadge)}</span>
            </div>
            <div class="ce-quiz-card-title">${esc(title)}</div>
            <div class="ce-quiz-card-meta">Ch ${item.chNum} · ${esc(code)} · ${qCount} Qs</div>
            <div class="ce-quiz-card-foot">
              <div style="flex:1;min-width:0;">
                <div style="display:flex;align-items:center;gap:6px;">
                  <div class="ce-prog-track" style="height:6px;">
                    <div class="ce-prog-fill" style="width:${Math.max(8, best)}%;background:${isDone ? 'var(--ce-success)' : 'var(--ce-primary)'};"></div>
                  </div>
                  <span style="font-size:11px;color:var(--ce-text-2);font-weight:700;">${best}%</span>
                </div>
                <div style="font-size:11px;font-weight:700;margin-top:4px;color:${isDone ? 'var(--ce-success)' : 'var(--ce-primary-ink)'};">
                  ${isDone ? 'Mastered' : best > 0 ? 'Retry to Master' : 'Ready'}
                </div>
              </div>
              <span class="ce-quiz-play-32 ${isDone ? 'done' : ''}" aria-hidden="true">
                <svg viewBox="0 0 24 24" fill="currentColor" width="14" height="14"><path d="M8 5v14l11-7z"/></svg>
              </span>
            </div>
          </button>
        `;
      }).join('');

      qGrid.querySelectorAll('[data-launch-card]').forEach((el) => {
        el.addEventListener('click', () => {
          const item = cards[Number(el.dataset.launchCard)];
          const qzId = item.qz.id || `${item.course.id}_ch${item.chNum}_${el.dataset.launchCard}`;
          promptOrStartQuiz({
            id: qzId,
            title: txt(item.qz.title) || `Ch ${item.chNum}: ${cleanChapterTitle(item.ch)}`,
            items: item.qz.questions.map((q) => ({ course: item.course, chapter: item.ch, assessment: item.qz, q })),
            primerCards: extractPrimerCards(item.course, item.ch, item.qz.targetSubtopic || '', item.qz.preQuizCards),
            roundNumber: Number(item.qz.roundNumber || 0),
            subCode: item.qz.targetSubtopic || '',
            courseId: item.course.id,
            chapterId: item.ch.id || `ch_${item.chNum}`,
            passingPercentage: Number(item.qz.config?.passingPercentage || 70),
            mode: 'chapter',
          });
        });
      });
    } else if (!state.loadingCourses) {
      qGrid.innerHTML = `
        <div class="ce-state-box" style="grid-column:1 / -1;">
          <h3 class="ce-state-title">No quizzes in this subject yet</h3>
          <p class="ce-state-desc">Import a BTX v1.0 package in BTX Studio or select another enrolled subject above.</p>
          <button type="button" class="ce-btn-primary ce-btn-compact" data-open-btx-now>Open BTX Studio</button>
        </div>
      `;
      qGrid.querySelector('[data-open-btx-now]')?.addEventListener('click', () => switchView('btx'));
    }

    // Recent Learning Activity
    const hist = (state.stats.history || []).slice(0, 4);
    const wrap = $('recentActivityWrap');
    if (hist.length > 0) {
      wrap.hidden = false;
      $('recentActivityList').innerHTML = hist.map((h) => {
        const ok = h.pct >= (h.pass || 70);
        return `
          <div class="ce-chapter-card" style="display:flex;align-items:center;gap:12px;padding:12px 14px;">
            <div style="width:38px;height:38px;border-radius:10px;background:${ok ? 'var(--ce-success-soft)' : 'var(--ce-primary-soft)'};color:${ok ? 'var(--ce-success)' : 'var(--ce-primary-ink)'};display:grid;place-items:center;font-weight:800;">
              ${ok ? 'PASS' : 'TRY'}
            </div>
            <div style="flex:1;min-width:0;">
              <div style="font-size:14px;font-weight:700;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;">${esc(h.title)}</div>
              <div style="font-size:12px;color:var(--ce-text-2);">Score: ${h.score}/${h.total} (${h.pct}%)</div>
            </div>
            <span style="padding:4px 10px;border-radius:999px;font-size:11.5px;font-weight:800;background:${ok ? 'var(--ce-success-soft)' : 'var(--ce-primary-soft)'};color:${ok ? 'var(--ce-success)' : 'var(--ce-primary-ink)'};">+${h.xp} XP</span>
          </div>
        `;
      }).join('');
    } else {
      wrap.hidden = true;
    }
  }

  // TAB 2: SUBJECT DIRECTORY
  function renderSubjectDir() {
    const q = ($('subjectSearch')?.value || '').trim().toLowerCase();
    const cat = state.subjectCategory;
    let list = [...state.courses];

    if (cat === 'Saved') {
      list = list.filter((c) => state.savedCourseIds.has(c.id));
    } else if (cat !== 'All') {
      list = list.filter((c) =>
        `${c.courseCode || c.code || ''} ${c.category || ''} ${txt(c._rawTitle, 'en')} ${txt(c._rawTitle, 'ms')}`
          .toLowerCase()
          .includes(cat.toLowerCase())
      );
    }

    if (q) {
      list = list.filter((c) =>
        `${c.courseCode || c.code || ''} ${txt(c._rawTitle, 'en')} ${txt(c._rawTitle, 'ms')} ${txt(c.description)}`
          .toLowerCase()
          .includes(q)
      );
    }

    if (state.subjectSortMode === 1) {
      list.sort((a, b) => Number(state.savedCourseIds.has(b.id)) - Number(state.savedCourseIds.has(a.id)));
    } else if (state.subjectSortMode === 2) {
      list.sort((a, b) => txt(a._rawTitle).localeCompare(txt(b._rawTitle)));
    }

    const grid = $('subjectDirGrid');
    if (!list.length) {
      grid.innerHTML = `
        <div class="ce-state-box" style="grid-column:1 / -1;">
          <h3 class="ce-state-title">${cat === 'Saved' ? 'No saved subjects yet' : 'No matching subjects found'}</h3>
          <p class="ce-state-desc">${cat === 'Saved'
            ? 'Bookmark any course with the Save button so it stays pinned here for fast revision.'
            : 'Clear the search filter or import a new .btx course package.'}</p>
          <div style="display:flex;gap:8px;justify-content:center;flex-wrap:wrap;">
            <button type="button" class="ce-btn-secondary ce-btn-compact" id="btnClearSubjFilter">Reset Filter</button>
            <button type="button" class="ce-btn-primary ce-btn-compact" id="btnEmptySubjImport">Import .btx</button>
          </div>
        </div>
      `;
      $('btnClearSubjFilter')?.addEventListener('click', () => {
        if ($('subjectSearch')) $('subjectSearch').value = '';
        state.subjectCategory = 'All';
        document.querySelectorAll('#subjectCatChips .ce-chip').forEach((ch) => {
          const on = ch.dataset.cat === 'All';
          ch.classList.toggle('active', on);
          ch.setAttribute('aria-pressed', String(on));
        });
        renderSubjectDir();
      });
      $('btnEmptySubjImport')?.addEventListener('click', () => openDialog('btxImportDialog'));
      return;
    }

    grid.innerHTML = list.map((c) => {
      const code = c.courseCode || c.code || c.id;
      const col = catColorForCourse(c);
      const isSaved = state.savedCourseIds.has(c.id);
      const pct = computeCourseProgressPct(c);
      const qTotal = collectQuestions(c.id).length;
      return `
        <article class="ce-course-row-card">
          <div class="ce-course-thumb">
            <img src="${coverForCourse(c)}" alt="${esc(txt(c._rawTitle))} cover" width="78" height="78" loading="lazy" />
          </div>
          <div style="flex:1;min-width:0;">
            <div style="display:flex;align-items:center;justify-content:space-between;gap:8px;margin-bottom:5px;">
              <span style="display:inline-block;padding:3px 8px;border-radius:7px;font-size:11px;font-weight:800;border:1px solid ${col};color:var(--ce-text);background:var(--ce-surface-2);">${esc(code)}</span>
              <button
                type="button"
                class="ce-btn-secondary ce-btn-compact"
                data-save-subj="${esc(c.id)}"
                aria-pressed="${isSaved}"
                style="min-height:34px;padding:4px 10px;font-size:11.5px;"
              >${isSaved ? 'Saved' : 'Save'}</button>
            </div>
            <h3 style="margin:0;font-size:15.5px;font-weight:700;line-height:1.3;">${esc(txt(c._rawTitle))}</h3>
            <div style="font-size:12px;color:var(--ce-text-2);margin-top:4px;">
              ${(c.chapters || []).length} Chapters · ${qTotal} Questions · ${pct}% Mastered
            </div>
            <div style="margin-top:9px;display:flex;gap:8px;align-items:center;">
              <button type="button" class="ce-btn-primary ce-btn-compact" data-open-subj="${esc(c.id)}" style="min-height:36px;padding:6px 14px;">Open Learning Path</button>
            </div>
          </div>
        </article>
      `;
    }).join('');

    grid.querySelectorAll('[data-save-subj]').forEach((btn) => {
      btn.addEventListener('click', () => {
        const id = btn.dataset.saveSubj;
        if (state.savedCourseIds.has(id)) state.savedCourseIds.delete(id);
        else state.savedCourseIds.add(id);
        saveJson(SAVED_KEY, [...state.savedCourseIds]);
        renderSubjectDir();
      });
    });

    grid.querySelectorAll('[data-open-subj]').forEach((btn) => {
      btn.addEventListener('click', () => {
        const target = state.courses.find((c) => c.id === btn.dataset.openSubj);
        openCourseDetail(target);
      });
    });
  }

  // SUB-VIEW: SUBJECT DETAIL (1:1 Winding Snake Road + Study Notes + Chapter/Final Exams)
  function buildFiveSegmentRingSvg(completedRounds, isDone) {
    const r = 37;
    const cx = 43;
    const cy = 43;
    const total = 5;
    const gapDeg = 14;
    const segDeg = (360 - total * gapDeg) / total;
    const activeStroke = isDone || completedRounds >= 5 ? '#27B86A' : 'var(--ce-primary)';
    const trackStroke = 'var(--ce-control-border)';

    const polar = (deg) => {
      const rad = ((deg - 90) * Math.PI) / 180;
      return { x: cx + r * Math.cos(rad), y: cy + r * Math.sin(rad) };
    };

    const arcs = [];
    for (let i = 0; i < total; i++) {
      const startAngle = i * (segDeg + gapDeg) + gapDeg / 2;
      const endAngle = startAngle + segDeg;
      const p1 = polar(startAngle);
      const p2 = polar(endAngle);
      const d = `M ${p1.x.toFixed(2)} ${p1.y.toFixed(2)} A ${r} ${r} 0 0 1 ${p2.x.toFixed(2)} ${p2.y.toFixed(2)}`;
      const filled = isDone || i < completedRounds;
      arcs.push(
        `<path d="${d}" fill="none" stroke="${filled ? activeStroke : trackStroke}" stroke-width="4.5" stroke-linecap="round" />`
      );
    }
    return `<svg class="ce-snake-ring-svg" viewBox="0 0 86 86" aria-hidden="true">${arcs.join('')}</svg>`;
  }

  function renderSubjectDetail() {
    const c = state.activeCourse;
    if (!c) return;
    const chapters = c.chapters || [];
    const code = c.courseCode || c.code || c.id;
    const totalQs = collectQuestions(c.id).length;
    const pct = computeCourseProgressPct(c);

    $('detailCourseCode').textContent = code;
    $('detailCourseTitle').textContent = txt(c._rawTitle);
    $('detailCourseMeta').textContent = `${chapters.length} Chapters · ${totalQs} Questions · ${pct}% Mastered`;

    state.aiContext = {
      courseTitle: txt(c._rawTitle, 'en'),
      chapterTitle: chapters[0] ? cleanChapterTitle(chapters[0]) : '',
      subtopicTitle: code,
      sourceContext: txt(c.description || c.summary || ''),
    };

    renderSnakeRoadPanel(c, chapters);
    renderMaterialsPanel(c, chapters);
    renderExamsPanel(c, chapters);
  }

  function renderSnakeRoadPanel(course, chapters) {
    const box = $('snakeRoadContainer');
    if (!chapters.length) {
      box.innerHTML = `<div class="ce-state-box"><h3 class="ce-state-title">No chapters available</h3><p class="ce-state-desc">This course package does not contain chapter definitions yet.</p></div>`;
      return;
    }

    let foundActivePointer = false;
    let globalNodeIdx = 0;

    box.innerHTML = chapters.map((ch, chIdx) => {
      const chNum = displayChapterNum(ch, chIdx);
      const chId = ch.id || `ch_${chNum}`;
      const chTitle = cleanChapterTitle(ch);
      const subs = resolveSubtopics(ch, chNum);

      const nodesHtml = subs.map((sub) => {
        const offsetPx = SNAKE_OFFSETS_PX[globalNodeIdx % SNAKE_OFFSETS_PX.length];
        globalNodeIdx++;
        const m = getNodeMastery(course.id, chId, sub.code);
        const isDone = m.completedRounds >= 5;
        let isActive = false;
        if (!isDone && !foundActivePointer) {
          isActive = true;
          foundActivePointer = true;
        }
        const starsTxt = isDone
          ? `<div class="ce-snake-stars">${'★'.repeat(m.stars)}${'☆'.repeat(3 - m.stars)} <span>${m.avgAccuracy}%</span></div>`
          : m.completedRounds > 0
            ? `<div class="ce-snake-round-txt">${m.completedRounds}/5 Rounds</div>`
            : '';

        return `
          <div class="ce-snake-row">
            <button
              type="button"
              class="ce-snake-node ${isDone ? 'is-done' : ''} ${isActive ? 'is-active' : ''}"
              style="--snake-x:${offsetPx}px;"
              data-snake-ch="${chIdx}"
              data-snake-sub="${esc(sub.code)}"
              aria-label="Topic ${esc(sub.code)} ${esc(sub.title)}, ${m.completedRounds} of 5 rounds completed"
            >
              ${isActive ? `<span class="ce-snake-start-badge">${isMsMode() ? 'MULA' : 'START'}</span>` : ''}
              <span class="ce-snake-ring-wrap">
                ${buildFiveSegmentRingSvg(m.completedRounds, isDone)}
                <span class="ce-snake-btn-3d">
                  ${isDone
                    ? '<svg viewBox="0 0 24 24" width="24" height="24" fill="none" stroke="currentColor" stroke-width="2.8" aria-hidden="true"><polyline points="20 6 9 17 4 12"/></svg>'
                    : '<svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" stroke-width="2.1" aria-hidden="true"><path d="M4 19.5A2.5 2.5 0 0 1 6.5 17H20"/><path d="M6.5 2H20v20H6.5A2.5 2.5 0 0 1 4 19.5v-15A2.5 2.5 0 0 1 6.5 2z"/></svg>'}
                </span>
              </span>
              ${starsTxt}
              <span class="ce-snake-lbl">${esc(sub.code)} ${esc(sub.title)}</span>
            </button>
          </div>
        `;
      }).join('');

      // Chapter Final Test Checkpoint Node
      const chTestId = `${course.id}_chtest_${chNum}`;
      const chTestScore = state.stats.bestScores?.[chTestId] || 0;
      const chTestDone = chTestScore >= 70;
      const cpOffset = SNAKE_OFFSETS_PX[globalNodeIdx % SNAKE_OFFSETS_PX.length];
      globalNodeIdx++;

      const checkpointHtml = `
        <div class="ce-snake-row">
          <button
            type="button"
            class="ce-snake-node is-checkpoint ${chTestDone ? 'is-done' : ''}"
            style="--snake-x:${cpOffset}px;"
            data-snake-chtest="${chIdx}"
            aria-label="Chapter ${chNum} Test (${chTestDone ? `Passed ${chTestScore}%` : 'Final Checkpoint'})"
          >
            <span class="ce-snake-ring-wrap">
              <span class="ce-snake-btn-3d">
                <svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" stroke-width="2.1" aria-hidden="true"><path d="M8 21h8"/><path d="M12 17v4"/><path d="M7 4h10v5a5 5 0 0 1-10 0V4z"/><path d="M17 6h3a2 2 0 0 1 0 4h-3"/><path d="M7 6H4a2 2 0 0 0 0 4h3"/></svg>
              </span>
            </span>
            ${chTestScore > 0 ? `<div class="ce-snake-round-txt">${chTestScore}%</div>` : ''}
            <span class="ce-snake-lbl">${isMsMode() ? `Ujian Bab ${chNum}` : `Chapter ${chNum} Test`}</span>
          </button>
        </div>
      `;

      return `
        <div class="ce-unit-section">
          <div class="ce-unit-banner ${chIdx === 0 ? 'primary-unit' : ''}">
            <div>
              <div class="ce-unit-eyebrow">${isMsMode() ? `BAB ${chNum}` : `CHAPTER ${chNum}`} · ${subs.length} ${isMsMode() ? 'SUBTOPIK' : 'SUBTOPICS'}</div>
              <h3 class="ce-unit-title">${esc(chTitle)}</h3>
            </div>
            <button
              type="button"
              class="ce-unit-notes-btn"
              data-unit-notes="${chIdx}"
              aria-label="Open Chapter ${chNum} Study Notes"
              title="Open Study Notes"
            >
              <svg viewBox="0 0 24 24" width="19" height="19" fill="none" stroke="currentColor" stroke-width="2.1" aria-hidden="true"><path d="M4 19.5A2.5 2.5 0 0 1 6.5 17H20"/><path d="M6.5 2H20v20H6.5A2.5 2.5 0 0 1 4 19.5v-15A2.5 2.5 0 0 1 6.5 2z"/></svg>
            </button>
          </div>
          <div class="ce-snake-track">
            ${nodesHtml}
            ${checkpointHtml}
          </div>
        </div>
      `;
    }).join('');

    box.querySelectorAll('[data-unit-notes]').forEach((btn) => {
      btn.addEventListener('click', () => {
        state.materialsChapterIdx = Number(btn.dataset.unitNotes);
        state.materialsStepTag = '';
        renderMaterialsPanel(course, chapters);
        $('tabBtnMaterials')?.click();
      });
    });

    box.querySelectorAll('[data-snake-ch]').forEach((btn) => {
      btn.addEventListener('click', () => {
        const chIdx = Number(btn.dataset.snakeCh);
        const subCode = btn.dataset.snakeSub;
        openSubtopicTopicDialog(course, chapters[chIdx], chIdx, subCode);
      });
    });

    box.querySelectorAll('[data-snake-chtest]').forEach((btn) => {
      btn.addEventListener('click', () => {
        const chIdx = Number(btn.dataset.snakeChtest);
        launchChapterFinalTest(course, chapters[chIdx], chIdx);
      });
    });
  }

  function openSubtopicTopicDialog(course, ch, chIdx, subCode) {
    const chNum = displayChapterNum(ch, chIdx);
    const chId = ch.id || `ch_${chNum}`;
    const subs = resolveSubtopics(ch, chNum);
    const sub = subs.find((s) => s.code === subCode) || { code: subCode, title: cleanChapterTitle(ch) };
    const m = getNodeMastery(course.id, chId, subCode);
    const nextRound = Math.min(5, m.completedRounds + 1);

    // Nested mini-subtopics (e.g. 1.1.1, 1.1.2)
    const nested = [];
    const seenTags = new Set();
    for (const b of (ch.noteBlocks || [])) {
      const tag = String(b.stepTag || '').trim();
      if (!tag.startsWith(`${subCode}.`) || seenTags.has(tag)) continue;
      seenTags.add(tag);
      const t = txt(b.title).replace(/^\d+(?:\.\d+)+\s*/, '').trim();
      if (t) nested.push({ tag, title: t });
    }

    $('topicDialogEyebrow').textContent = `${isMsMode() ? 'TOPIK' : 'TOPIC'} ${subCode} · ${isMsMode() ? 'BAB' : 'CH'} ${chNum}`;
    $('topicDialogTitle').textContent = sub.title;

    const roundBtns = [1, 2, 3, 4, 5].map((rNum) => {
      const unlocked = rNum <= m.completedRounds + 1;
      const done = rNum <= m.completedRounds;
      const rName = isMsMode() ? ROUND_NAMES[rNum].ms : ROUND_NAMES[rNum].en;
      return `
        <button
          type="button"
          class="${rNum === nextRound ? 'ce-btn-primary' : 'ce-btn-secondary'}"
          style="width:100%;justify-content:space-between;"
          data-start-round="${rNum}"
          ${unlocked ? '' : 'disabled'}
        >
          <span>${esc(rName)}</span>
          <span>${done ? 'Mastered' : rNum === nextRound ? 'Start Now' : 'Locked'}</span>
        </button>
      `;
    }).join('');

    $('topicDialogBody').innerHTML = `
      ${nested.length ? `
        <div style="margin-bottom:12px;padding:10px 12px;border-radius:12px;background:var(--ce-surface-2);border:1px solid var(--ce-border);">
          <div style="font-size:11px;font-weight:700;color:var(--ce-muted);margin-bottom:5px;">INCLUDED CONCEPTS</div>
          ${nested.slice(0, 5).map((n) => `<div style="font-size:12.5px;margin-bottom:3px;"><code style="color:var(--ce-primary-ink);font-weight:700;">${esc(n.tag)}</code> ${esc(n.title)}</div>`).join('')}
        </div>
      ` : ''}
      <div style="display:flex;align-items:center;justify-content:space-between;margin-bottom:10px;font-size:12.5px;font-weight:700;">
        <span style="color:${m.completedRounds >= 5 ? 'var(--ce-success)' : 'var(--ce-text-2)'};">
          ${m.completedRounds >= 5
            ? `Mastered 5/5 Rounds · Avg ${m.avgAccuracy}%`
            : `Progress: ${m.completedRounds}/5 Rounds (Pass >= 70%)`}
        </span>
        ${Number(subCode.split('.')[1] || 1) > 1 ? `<span style="color:var(--ce-muted);font-size:11.5px;">Includes spaced review</span>` : ''}
      </div>
      <div style="display:flex;flex-direction:column;gap:8px;margin-bottom:14px;">
        ${roundBtns}
      </div>
      <div style="display:grid;grid-template-columns:repeat(3,1fr);gap:8px;">
        <button type="button" class="ce-btn-secondary ce-btn-compact" id="btnTopicOpenNotes">Study Notes</button>
        <button type="button" class="ce-btn-secondary ce-btn-compact" id="btnTopicOpenFormula">Formulas</button>
        <button type="button" class="ce-btn-secondary ce-btn-compact" id="btnTopicAskAi">Ask AI</button>
      </div>
    `;

    $('topicDialogBody').querySelectorAll('[data-start-round]').forEach((b) => {
      b.addEventListener('click', () => {
        const rNum = Number(b.dataset.startRound);
        closeDialog('topicDialog');
        const roundSpec = buildSubtopicRoundSession(course, ch, chIdx, subCode, sub.title, rNum);
        promptOrStartQuiz({
          id: roundSpec.id,
          title: `${roundSpec.title} · R${rNum}`,
          items: roundSpec.items,
          primerCards: extractPrimerCards(course, ch, subCode, roundSpec.preQuizCards),
          roundNumber: rNum,
          subCode,
          courseId: course.id,
          chapterId: chId,
          passingPercentage: roundSpec.passingPercentage,
          mode: 'snake_round',
        });
      });
    });

    $('btnTopicOpenNotes')?.addEventListener('click', () => {
      closeDialog('topicDialog');
      state.materialsChapterIdx = chIdx;
      state.materialsFilter = 'all';
      state.materialsStepTag = subCode;
      renderMaterialsPanel(course, course.chapters || []);
      $('tabBtnMaterials')?.click();
    });

    $('btnTopicOpenFormula')?.addEventListener('click', () => {
      closeDialog('topicDialog');
      state.materialsChapterIdx = chIdx;
      state.materialsFilter = 'cheatsheet';
      state.materialsStepTag = '';
      renderMaterialsPanel(course, course.chapters || []);
      $('tabBtnMaterials')?.click();
    });

    $('btnTopicAskAi')?.addEventListener('click', () => {
      closeDialog('topicDialog');
      openAiTeacherFor(course, ch, subCode, sub.title);
    });

    openDialog('topicDialog');
  }

  function resolveImageSrc(rawUrl) {
    const u = String(rawUrl || '').trim();
    if (!u) return '';
    if (/^https?:\/\//i.test(u) || u.startsWith('data:image/')) return u;
    if (u.startsWith('assets/')) return `https://cloudex.bytex.work/${u}`;
    if (u.startsWith('/assets/')) return `https://cloudex.bytex.work${u}`;
    return u;
  }

  function renderNoteBlockHtml(b) {
    const stepTag = String(b.stepTag || '').trim();
    const origin = String(b.contentOrigin || b.origin || '').trim();
    const title = b.title || b.heading;
    const body = b.content || b.body || b.text || b.formula;
    const items = Array.isArray(b.items) ? b.items : [];
    const rows = Array.isArray(b.tableRows) ? b.tableRows : [];
    const code = b.code || (String(b.type || '').toLowerCase().includes('code') ? txt(body) : '');
    const imgUrl = resolveImageSrc(b.imageUrl || b.mediaUrl || b.diagramUrl || '');

    let inner = '';
    if (stepTag || origin) {
      inner += `<div>${stepTag ? `<span class="ce-note-step-tag">${esc(stepTag)}</span>` : ''}${origin ? `<span class="ce-note-origin-tag">${esc(origin)}</span>` : ''}</div>`;
    }
    if (title) {
      inner += `<h3 class="ce-note-h3">${renderBilingualHtml(title)}</h3>`;
    }
    const isEqBlock = /^(equation|formula)$/i.test(String(b.type || '').trim()) || Boolean(b.formula);
    if (code) {
      inner += `<pre class="ce-code-pre"><code>${esc(code)}</code></pre>`;
    } else if (body) {
      inner += `<div class="ce-note-prose">${renderEquationAwareHtml(body, isEqBlock)}</div>`;
    }
    if (items.length > 0) {
      inner += `<ul class="ce-note-list">${items.map((it) => `<li>${renderBilingualHtml(it)}</li>`).join('')}</ul>`;
    }
    if (rows.length > 0) {
      const head = rows[0];
      const rest = rows.slice(1);
      inner += `
        <div class="ce-note-table-wrap">
          <table class="ce-note-table">
            <thead><tr>${head.map((cell) => `<th>${renderMathAndText(txt(cell))}</th>`).join('')}</tr></thead>
            <tbody>${rest.map((r) => `<tr>${r.map((cell) => `<td>${renderMathAndText(txt(cell))}</td>`).join('')}</tr>`).join('')}</tbody>
          </table>
        </div>
      `;
    }
    if (imgUrl) {
      inner += `
        <figure class="ce-note-figure">
          <img src="${esc(imgUrl)}" alt="${esc(txt(title) || 'Study diagram')}" width="640" height="360" loading="lazy" onerror="this.closest('figure').hidden=true" />
          ${b.caption ? `<figcaption class="ce-note-figcaption">${renderBilingualHtml(b.caption)}</figcaption>` : ''}
        </figure>
      `;
    }
    if (b.sourceReference) {
      inner += `<div style="margin-top:8px;font-size:11.5px;color:var(--ce-muted);">Source: ${esc(txt(b.sourceReference))}</div>`;
    }
    return `<article class="ce-note-card">${inner}</article>`;
  }

  function renderMaterialsPanel(course, chapters) {
    const box = $('materialsContainer');
    if (!chapters.length) {
      box.innerHTML = `<div class="ce-state-box"><h3 class="ce-state-title">No study materials yet</h3></div>`;
      return;
    }
    const chIdx = Math.max(0, Math.min(chapters.length - 1, state.materialsChapterIdx));
    const ch = chapters[chIdx];
    const chNum = displayChapterNum(ch, chIdx);
    const subs = resolveSubtopics(ch, chNum);
    const readKey = `${course.id}::${ch.id || chNum}`;
    const isRead = Boolean(state.readingProgress[readKey]);

    let blocks = Array.isArray(ch.noteBlocks) ? [...ch.noteBlocks] : [];
    const cheats = Array.isArray(ch.cheatsheet)
      ? ch.cheatsheet.map((x) => (typeof x === 'object' ? x : { title: 'Formula / Cheatsheet', content: String(x) }))
      : ch.cheatsheet
        ? [{ title: 'Cheatsheet', content: txt(ch.cheatsheet) }]
        : [];

    if (!blocks.length && (ch.summary || ch.notes || ch.description)) {
      blocks = [{ title: ch.title, content: ch.notes || ch.summary || ch.description }];
    }

    if (state.materialsFilter === 'cheatsheet') {
      blocks = cheats.length ? cheats : blocks;
    } else if (state.materialsFilter === 'formula') {
      blocks = [...cheats, ...blocks].filter((b) => {
        const s = `${txt(b.title)} ${txt(b.content || b.formula || '')}`;
        return s.includes('$') || s.includes('=') || String(b.type || '').toLowerCase().includes('equation');
      });
    } else if (state.materialsFilter === 'visual') {
      blocks = blocks.filter((b) => b.imageUrl || b.mediaUrl || b.diagramUrl || (Array.isArray(b.tableRows) && b.tableRows.length));
    }

    if (state.materialsStepTag) {
      blocks = blocks.filter((b) => {
        const tag = String(b.stepTag || '').trim();
        return !tag || tag === state.materialsStepTag || tag.startsWith(`${state.materialsStepTag}.`);
      });
    }

    if (state.materialsQuery.trim()) {
      const q = state.materialsQuery.trim().toLowerCase();
      blocks = blocks.filter((b) =>
        `${txt(b.title)} ${txt(b.content || b.body || '')} ${(b.items || []).map((i) => txt(i)).join(' ')}`
          .toLowerCase()
          .includes(q)
      );
    }

    box.innerHTML = `
      <div class="ce-materials-toolbar">
        <label for="selMatChapter" class="ce-sr-only">Select chapter</label>
        <select id="selMatChapter" class="ce-select-compact">
          ${chapters.map((item, i) => `<option value="${i}" ${i === chIdx ? 'selected' : ''}>Ch ${displayChapterNum(item, i)}: ${esc(cleanChapterTitle(item))}</option>`).join('')}
        </select>

        <label for="selMatSubtopic" class="ce-sr-only">Filter by subtopic</label>
        <select id="selMatSubtopic" class="ce-select-compact">
          <option value="">All Subtopics</option>
          ${subs.map((s) => `<option value="${esc(s.code)}" ${state.materialsStepTag === s.code ? 'selected' : ''}>${esc(s.code)} ${esc(s.title)}</option>`).join('')}
        </select>

        <button type="button" class="ce-btn-secondary ce-btn-compact" id="btnMatTts">
          ${state.ttsSpeaking ? 'Stop Audio Podcast' : 'Listen (Audio Read-Aloud)'}
        </button>
        <button type="button" class="ce-btn-secondary ce-btn-compact" id="btnMatAiTutor">Ask AI Teacher</button>
        <button type="button" class="${isRead ? 'ce-btn-secondary' : 'ce-btn-primary'} ce-btn-compact" id="btnMarkChRead">
          ${isRead ? 'Chapter Completed' : 'Mark Read (+20 XP)'}
        </button>
      </div>

      <div class="ce-chips" id="matFilterChips" role="group" aria-label="Filter note format">
        ${[
          ['all', 'All Notes'],
          ['formula', 'Formulas & Math'],
          ['cheatsheet', 'Cheatsheet'],
          ['visual', 'Diagrams & Tables'],
        ].map(([k, lbl]) => `<button type="button" class="ce-chip ${state.materialsFilter === k ? 'active' : ''}" data-mfilt="${k}" aria-pressed="${state.materialsFilter === k}">${lbl}</button>`).join('')}
      </div>

      <div class="ce-search-row">
        <label for="inpMatSearch" class="ce-sr-only">Search inside chapter study notes</label>
        <input type="search" id="inpMatSearch" class="ce-search-field" value="${esc(state.materialsQuery)}" placeholder="Search definitions, formulas, or worked examples in Chapter ${chNum}..." />
      </div>

      <div id="matBlocksList">
        ${blocks.length
          ? blocks.map(renderNoteBlockHtml).join('')
          : `<div class="ce-state-box"><h3 class="ce-state-title">No matching note blocks</h3><p class="ce-state-desc">Switch back to All Notes or clear your chapter search filter.</p></div>`}
      </div>
    `;

    $('selMatChapter')?.addEventListener('change', (e) => {
      state.materialsChapterIdx = Number(e.target.value);
      state.materialsStepTag = '';
      renderMaterialsPanel(course, chapters);
    });
    $('selMatSubtopic')?.addEventListener('change', (e) => {
      state.materialsStepTag = e.target.value;
      renderMaterialsPanel(course, chapters);
    });
    $('matFilterChips')?.querySelectorAll('[data-mfilt]').forEach((b) => {
      b.addEventListener('click', () => {
        state.materialsFilter = b.dataset.mfilt;
        renderMaterialsPanel(course, chapters);
      });
    });
    $('inpMatSearch')?.addEventListener('input', (e) => {
      state.materialsQuery = e.target.value;
      const filtered = blocks;
      renderMaterialsPanel(course, chapters);
      const inp = $('inpMatSearch');
      if (inp) {
        inp.focus();
        inp.setSelectionRange(inp.value.length, inp.value.length);
      }
      void filtered;
    });
    $('btnMatAiTutor')?.addEventListener('click', () => {
      openAiTeacherFor(course, ch, state.materialsStepTag || `Ch ${chNum}`, cleanChapterTitle(ch));
    });
    $('btnMarkChRead')?.addEventListener('click', () => {
      if (!state.readingProgress[readKey]) {
        state.readingProgress[readKey] = 1;
        saveJson(READING_KEY, state.readingProgress);
        state.stats.xp = (state.stats.xp || 0) + 20;
        saveJson(STATS_KEY, state.stats);
        syncCloudMasteryQuietly();
        api.showToast('Chapter reading marked complete (+20 XP)');
        renderMaterialsPanel(course, chapters);
        renderHome();
      }
    });
    $('btnMatTts')?.addEventListener('click', () => {
      if (!('speechSynthesis' in window)) {
        api.showToast('Browser speech synthesis is not supported on this device.', 'error');
        return;
      }
      if (state.ttsSpeaking) {
        window.speechSynthesis.cancel();
        state.ttsSpeaking = false;
        renderMaterialsPanel(course, chapters);
        return;
      }
      const plain = blocks
        .map((b) => `${txt(b.title)}. ${txt(b.content || b.body || '')}`)
        .join(' ')
        .replace(/\$+/g, '')
        .slice(0, 3500);
      if (!plain.trim()) return;
      const utter = new SpeechSynthesisUtterance(plain);
      utter.lang = isMsMode() ? 'ms-MY' : 'en-US';
      utter.onend = () => {
        state.ttsSpeaking = false;
        if (state.view === 'subject-detail') renderMaterialsPanel(course, chapters);
      };
      state.ttsSpeaking = true;
      window.speechSynthesis.speak(utter);
      renderMaterialsPanel(course, chapters);
    });
  }

  function launchChapterFinalTest(course, ch, chIdx) {
    const chNum = displayChapterNum(ch, chIdx);
    const assessments = collectAllChapterAssessments(ch);
    const dedicated = assessments.find((a) => a.kind === 'chapterTest' && (a.questions || []).length > 0);
    const pool = dedicated
      ? dedicated.questions
      : assessments.flatMap((a) => a.questions || []).slice(0, 20);
    if (!pool.length) {
      api.showToast('No test questions available for this chapter yet.', 'info');
      return;
    }
    promptOrStartQuiz({
      id: `${course.id}_chtest_${chNum}`,
      title: `Chapter ${chNum} Test: ${cleanChapterTitle(ch)}`,
      items: pool.map((q) => ({ course, chapter: ch, assessment: dedicated || null, q })),
      primerCards: [],
      timedSec: pool.length * 45,
      passingPercentage: Number(dedicated?.config?.passingPercentage || 70),
      bonusXp: 80,
      mode: 'chapter_test',
    });
  }

  function renderExamsPanel(course, chapters) {
    const box = $('examsContainer');
    const allCourseQs = collectQuestions(course.id);

    box.innerHTML = `
      <div class="ce-daily-hero">
        <div class="ce-daily-copy">
          <div class="ce-eyebrow-status">COMPREHENSIVE ASSESSMENT</div>
          <h3 class="ce-daily-title">${esc(txt(course._rawTitle))} Final Exam &amp; Mixed Drill</h3>
          <p class="ce-daily-sub">${allCourseQs.length} total verified questions across ${chapters.length} chapters. Mixes past chapters with new exam-level questions.</p>
        </div>
        <div style="display:flex;gap:8px;flex-wrap:wrap;">
          <button type="button" class="ce-btn-secondary" id="btnStartMixedSubjectQuiz" ${allCourseQs.length ? '' : 'disabled'}>Mixed 12-Q Drill</button>
          <button type="button" class="ce-btn-primary" id="btnStartFinalSubjectExam" ${allCourseQs.length ? '' : 'disabled'}>Timed Final Exam</button>
        </div>
      </div>

      ${chapters.map((ch, idx) => {
        const chNum = displayChapterNum(ch, idx);
        const chId = `${course.id}_chtest_${chNum}`;
        const best = state.stats.bestScores?.[chId] || 0;
        const count = collectAllChapterAssessments(ch).reduce((acc, a) => acc + (a.questions?.length || 0), 0) + (ch.questions?.length || 0);
        return `
          <div class="ce-chapter-card" style="display:flex;align-items:center;justify-content:space-between;gap:12px;flex-wrap:wrap;">
            <div>
              <div class="ce-eyebrow-status">CHAPTER ${chNum} FINAL EXAMINATION</div>
              <strong style="font-size:15.5px;">${esc(cleanChapterTitle(ch))}</strong>
              <div class="ce-sec-sub">${count} questions available ${best > 0 ? `· Best score: ${best}%` : ''}</div>
            </div>
            <button type="button" class="ce-btn-primary ce-btn-compact" data-exam-ch="${idx}" ${count ? '' : 'disabled'}>
              ${best >= 70 ? 'Retake Exam' : 'Start Chapter Test'}
            </button>
          </div>
        `;
      }).join('')}
    `;

    $('btnStartMixedSubjectQuiz')?.addEventListener('click', () => {
      const shuffled = [...allCourseQs].sort(() => Math.random() - 0.5).slice(0, 12);
      startQuizSession({
        id: `${course.id}_mixed_all`,
        title: `${txt(course._rawTitle)} · Mixed Chapters Quiz`,
        items: shuffled,
        bonusXp: 60,
        passingPercentage: 65,
        mode: 'mixed',
      });
    });

    $('btnStartFinalSubjectExam')?.addEventListener('click', () => {
      const finalPool = (course.finalAssessment?.questions?.length
        ? course.finalAssessment.questions.map((q) => ({ course, chapter: chapters[0], assessment: course.finalAssessment, q }))
        : [...allCourseQs].sort(() => Math.random() - 0.5).slice(0, 25));
      startQuizSession({
        id: `${course.id}_final_exam`,
        title: `${txt(course._rawTitle)} · Comprehensive Final Exam`,
        items: finalPool,
        timedSec: 600,
        bonusXp: 100,
        passingPercentage: 70,
        mode: 'exam',
      });
    });

    box.querySelectorAll('[data-exam-ch]').forEach((btn) => {
      btn.addEventListener('click', () => {
        const idx = Number(btn.dataset.examCh);
        launchChapterFinalTest(course, chapters[idx], idx);
      });
    });
  }

  function openAiTeacherFor(course, ch, subCode, subTitle) {
    const notesSnippet = (ch?.noteBlocks || [])
      .filter((b) => !subCode || !b.stepTag || String(b.stepTag).startsWith(subCode))
      .slice(0, 4)
      .map((b) => `${txt(b.title, 'en')}: ${txt(b.content || b.body || '', 'en')}`)
      .join('\n')
      .slice(0, 1600);

    state.aiContext = {
      courseTitle: txt(course?._rawTitle, 'en') || 'CloudeX Learn',
      chapterTitle: ch ? cleanChapterTitle(ch) : '',
      subtopicTitle: `${subCode ? `${subCode} ` : ''}${subTitle || ''}`.trim(),
      sourceContext: notesSnippet,
    };
    $('aiTeacherContextSub').textContent = `${state.aiContext.courseTitle}${state.aiContext.subtopicTitle ? ` · ${state.aiContext.subtopicTitle}` : ''}`;
    $('aiTeacherOutput').innerHTML = 'Select a quick study prompt above or ask your own question.';
    openDialog('aiTeacherDialog');
  }

  // Session chunk chooser when a quiz has > 12 questions (1:1 LearnChapterScreen._openQuizAssessment)
  function promptOrStartQuiz(cfg) {
    const total = cfg.items?.length || 0;
    const chunkSize = 10;
    if (total <= 12 || cfg.mode === 'exam' || cfg.mode === 'chapter_test') {
      startQuizSession(cfg);
      return;
    }

    const setCount = Math.ceil(total / chunkSize);
    $('sessionSetTitle').textContent = `${cfg.title} (${total} Questions)`;
    $('sessionSetBody').innerHTML = `
      <p class="ce-sec-sub" style="margin-bottom:14px;">
        Practice a shuffled bite-sized set of ${chunkSize} questions, pick a specific set, or take all ${total} questions in one sitting.
      </p>
      <button type="button" class="ce-btn-primary" id="btnSetQuick10" style="width:100%;margin-bottom:10px;">
        Quick Session: ${chunkSize} Shuffled Questions
      </button>
      <div style="display:flex;flex-wrap:wrap;gap:8px;margin-bottom:12px;">
        ${Array.from({ length: setCount }, (_, s) => {
          const a = s * chunkSize + 1;
          const b = Math.min((s + 1) * chunkSize, total);
          return `<button type="button" class="ce-btn-secondary ce-btn-compact" data-pick-set="${s}">Set ${s + 1} (${a}-${b})</button>`;
        }).join('')}
      </div>
      <button type="button" class="ce-btn-secondary" id="btnSetTakeAll" style="width:100%;">
        Take All ${total} Questions
      </button>
    `;

    $('btnSetQuick10')?.addEventListener('click', () => {
      closeDialog('sessionSetDialog');
      const pool = [...cfg.items].sort(() => Math.random() - 0.5).slice(0, chunkSize);
      startQuizSession({ ...cfg, title: `${cfg.title} (Quick 10)`, items: pool });
    });
    $('sessionSetBody').querySelectorAll('[data-pick-set]').forEach((b) => {
      b.addEventListener('click', () => {
        const s = Number(b.dataset.pickSet);
        closeDialog('sessionSetDialog');
        const slice = cfg.items.slice(s * chunkSize, (s + 1) * chunkSize);
        startQuizSession({ ...cfg, id: `${cfg.id}_set${s + 1}`, title: `${cfg.title} · Set ${s + 1}`, items: slice, preserveOrder: true });
      });
    });
    $('btnSetTakeAll')?.addEventListener('click', () => {
      closeDialog('sessionSetDialog');
      startQuizSession(cfg);
    });
    openDialog('sessionSetDialog');
  }

  // MULTI-TYPE INTERACTIVE QUIZ ENGINE (1:1 LearnQuizEngineScreen)
  function detectQuestionKind(q) {
    const t = String(q.type || q.questionType || '').toLowerCase();
    if (t === 'multiple_select' || Array.isArray(q.correctOptionIndices) || Array.isArray(q.correctIndices)) {
      return 'multi_select';
    }
    if (t === 'matching' || t === 'drag_to_match' || (Array.isArray(q.pairs) && q.pairs.length) || (q.matchingPairs && typeof q.matchingPairs === 'object')) {
      return 'matching';
    }
    if (['process_sequencing', 'ranking', 'sentence_ordering', 'paragraph_ordering', 'ordering'].includes(t) || Array.isArray(q.correctOrder)) {
      return 'ordering';
    }
    if (t === 'true_false' && (!Array.isArray(q.options) || q.options.length === 0)) {
      return 'true_false';
    }
    if (Array.isArray(q.options) && q.options.length > 0) {
      return 'single_choice';
    }
    if (Array.isArray(q.choices) && q.choices.length > 0) {
      return 'single_choice';
    }
    return 'typed';
  }

  function resolveSingleChoiceCorrectIdx(q, optionsTxt) {
    if (typeof q.correctOptionIndex === 'number') return q.correctOptionIndex;
    if (typeof q.correctIndex === 'number') return q.correctIndex;
    if (typeof q.answerIndex === 'number') return q.answerIndex;
    if (typeof q.correctAnswer === 'boolean') return q.correctAnswer ? 0 : 1;
    const ans = txt(q.answer ?? q.correctAnswer ?? '', 'en').trim().toLowerCase();
    if (!ans) return 0;
    const found = optionsTxt.findIndex((o) => o.trim().toLowerCase() === ans);
    return found >= 0 ? found : 0;
  }

  function startQuizSession({
    id = '',
    title,
    items,
    mode = 'quick_drill',
    timedSec = 0,
    hearts = 0,
    primerCards = [],
    bonusXp = 40,
    passingPercentage = 70,
    roundNumber = 0,
    subCode = '',
    courseId = '',
    chapterId = '',
    preserveOrder = false,
  }) {
    if (!items || !items.length) {
      api.showToast('No questions match this selection yet.', 'info');
      return;
    }
    const ordered = preserveOrder ? [...items] : [...items].sort(() => Math.random() - 0.5);
    state.quiz = {
      id,
      title,
      mode,
      items: ordered,
      index: 0,
      score: 0,
      hearts,
      maxHearts: hearts,
      timedSec,
      timeLeft: timedSec,
      bonusXp,
      passingPercentage,
      roundNumber,
      subCode,
      courseId,
      chapterId,
      answered: false,
      primerCards: Array.isArray(primerCards) ? primerCards : [],
      primerIdx: 0,
      showingPrimer: Array.isArray(primerCards) && primerCards.length > 0,
      reviewLog: [],
    };
    openQuizOverlay();
  }

  function resumeQuizSession(saved) {
    state.quiz = { ...saved, answered: false, showingPrimer: false };
    openQuizOverlay();
  }

  function openQuizOverlay() {
    const qz = state.quiz;
    if (!qz) return;
    $('quizTitle').textContent = qz.title;
    const rPill = $('quizRoundPill');
    if (qz.roundNumber > 0) {
      rPill.hidden = false;
      rPill.textContent = `R${qz.roundNumber}/5`;
    } else {
      rPill.hidden = true;
    }
    $('quizOverlay').hidden = false;
    clearInterval(state.quizTimer);
    if (qz.timeLeft > 0) {
      state.quizTimer = setInterval(() => {
        if (!state.quiz || state.quiz.showingPrimer) return;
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
    const pct = qz.items.length ? Math.round((qz.index / qz.items.length) * 100) : 0;
    $('quizProgBar').style.width = `${pct}%`;
    const parts = [];
    if (qz.maxHearts > 0) parts.push(`${qz.hearts}/${qz.maxHearts} Hearts`);
    if (qz.timeLeft > 0) parts.push(`${qz.timeLeft}s`);
    parts.push(`${Math.min(qz.index + 1, qz.items.length)}/${qz.items.length}`);
    $('quizHudRight').textContent = parts.join(' · ');
  }

  function renderQuizStage() {
    const qz = state.quiz;
    if (!qz) return;
    updateQuizHud();
    const stage = $('quizStage');

    // Paginated Pre-Quiz Primer Cards
    if (qz.showingPrimer && qz.primerCards.length > 0) {
      const card = qz.primerCards[qz.primerIdx];
      const isLast = qz.primerIdx >= qz.primerCards.length - 1;
      stage.innerHTML = `
        <div class="ce-chapter-card">
          <div class="ce-eyebrow-status">PRE-QUIZ STUDY PRIMER (${qz.primerIdx + 1} OF ${qz.primerCards.length})</div>
          <h2 style="margin:4px 0 10px;font-size:19px;">${renderMathAndText(card.title)}</h2>
          <div class="ce-note-prose" style="padding:12px;border-radius:12px;background:var(--ce-surface-2);border:1px solid var(--ce-border);">
            ${renderMathAndText(card.body)}
          </div>
          <div style="display:flex;justify-content:space-between;gap:10px;margin-top:16px;">
            <button type="button" class="ce-btn-secondary" id="btnSkipPrimer">Skip Primer</button>
            <button type="button" class="ce-btn-primary" id="btnNextPrimer">${isLast ? 'Begin Quiz' : 'Next Card'}</button>
          </div>
        </div>
      `;
      $('btnSkipPrimer')?.addEventListener('click', () => {
        qz.showingPrimer = false;
        renderQuizStage();
      });
      $('btnNextPrimer')?.addEventListener('click', () => {
        if (isLast) qz.showingPrimer = false;
        else qz.primerIdx++;
        renderQuizStage();
      });
      return;
    }

    if (qz.index >= qz.items.length) {
      finishQuiz();
      return;
    }

    const item = qz.items[qz.index];
    const q = item.q;
    const kind = detectQuestionKind(q);
    const promptObj = q.question || q.prompt || q.text || 'Question';
    const explanationObj = q.explanation || q.rationale || '';
    const imgSrc = resolveImageSrc(q.imageUrl || q.mediaUrl || q.diagramUrl || '');
    const codeSnippet = q.codeSnippet || q.code || '';

    state.aiContext = {
      courseTitle: txt(item.course?._rawTitle, 'en') || 'CloudeX Learn',
      chapterTitle: item.chapter ? cleanChapterTitle(item.chapter) : '',
      subtopicTitle: q.subtopic || qz.subCode || qz.title,
      sourceContext: `Question: ${txt(promptObj, 'en')}\nConcept: ${txt(q.conceptTested || q.learningObjective || '', 'en')}`,
    };

    let headerMeta = esc(txt(item.course?._rawTitle) || qz.title);
    if (q.isSpacedReview || q.reviewSourceSubtopic) {
      headerMeta += ` · Spaced Review (${esc(q.reviewSourceSubtopic || 'Earlier Topic')})`;
    } else if (q.difficulty) {
      headerMeta += ` · ${esc(String(q.difficulty).toUpperCase())}`;
    }

    let bodyControls = '';
    if (kind === 'single_choice' || kind === 'true_false') {
      const rawOpts = kind === 'true_false'
        ? [{ en: 'True', ms: 'Benar' }, { en: 'False', ms: 'Palsu' }]
        : (q.options || q.choices || []);
      const optsEn = rawOpts.map((o) => (typeof o === 'object' ? txt(o.text || o.label || o, 'en') : String(o)));
      const correctIdx = resolveSingleChoiceCorrectIdx(q, optsEn);

      bodyControls = rawOpts.map((o, i) => {
        const labelVal = typeof o === 'object' && (o.en || o.ms) ? o : (typeof o === 'object' ? (o.text || o.label || o) : String(o));
        return `
          <button type="button" class="ce-option-btn" data-opt="${i}" data-correct="${correctIdx}">
            <span class="ce-opt-key">${String.fromCharCode(65 + i)}</span>
            <span>${renderBilingualHtml(labelVal)}</span>
          </button>
        `;
      }).join('');
    } else if (kind === 'multi_select') {
      const rawOpts = q.options || q.choices || [];
      bodyControls = `
        <div class="ce-sec-sub" style="margin-bottom:10px;">Select all correct options, then tap Check Answer:</div>
        ${rawOpts.map((o, i) => `
          <button type="button" class="ce-option-btn" data-multi-opt="${i}" aria-pressed="false">
            <span class="ce-opt-key">${String.fromCharCode(65 + i)}</span>
            <span>${renderBilingualHtml(typeof o === 'object' && (o.en || o.ms) ? o : (o?.text || o))}</span>
          </button>
        `).join('')}
        <button type="button" class="ce-btn-primary" id="btnSubmitMulti" style="width:100%;margin-top:6px;">Check Answer</button>
      `;
    } else if (kind === 'matching') {
      const pairs = Array.isArray(q.pairs)
        ? q.pairs.map((p) => ({ l: txt(p.left || p.prompt || p.term), r: txt(p.right || p.match || p.definition) }))
        : Object.entries(q.matchingPairs || {}).map(([l, r]) => ({ l, r: txt(r) }));
      const rightShuffled = [...pairs.map((p) => p.r)].sort(() => Math.random() - 0.5);
      qz._matchPairs = pairs;
      qz._matched = {};
      qz._activeLeft = null;
      qz._rightShuffled = rightShuffled;
      bodyControls = `<div id="matchingMount"></div><button type="button" class="ce-btn-primary" id="btnSubmitMatch" style="width:100%;">Check Matches</button>`;
    } else if (kind === 'ordering') {
      const itemsList = (q.items || q.steps || q.options || []).map((x, idx) => ({ idx, label: txt(x.text || x) }));
      qz._orderCurrent = [...itemsList].sort(() => Math.random() - 0.5);
      qz._orderExpected = Array.isArray(q.correctOrder) ? q.correctOrder : itemsList.map((x) => x.idx);
      bodyControls = `<div id="orderingMount"></div><button type="button" class="ce-btn-primary" id="btnSubmitOrder" style="width:100%;margin-top:8px;">Check Sequence</button>`;
    } else {
      bodyControls = `
        <label for="quizTextAns" class="ce-field-label">Your Answer${q.unit ? ` (Unit: ${esc(txt(q.unit))})` : ''}</label>
        <input class="ce-search-field" id="quizTextAns" placeholder="Type numerical value, formula, or answer..." autocomplete="off" />
        <button type="button" class="ce-btn-primary" id="btnCheckTextAns" style="width:100%;margin-top:10px;">Check Answer</button>
      `;
    }

    stage.innerHTML = `
      <div style="font-size:12px;font-weight:700;color:var(--ce-blue);margin-bottom:6px;">${headerMeta}</div>
      <h2 style="margin:0 0 14px;font-size:18.5px;line-height:1.48;">${renderBilingualHtml(promptObj)}</h2>
      ${codeSnippet ? `<pre class="ce-code-pre"><code>${esc(codeSnippet)}</code></pre>` : ''}
      ${imgSrc ? `<figure class="ce-note-figure" style="margin-bottom:14px;"><img src="${esc(imgSrc)}" alt="Question figure" width="560" height="300" onerror="this.closest('figure').hidden=true" /></figure>` : ''}
      <div id="quizControlsWrap">${bodyControls}</div>
      <div id="quizFeedback" class="ce-chapter-card" style="margin-top:14px;" hidden></div>
    `;

    const concludeQuestion = (isOk, userSummary, expectedSummary) => {
      if (qz.answered) return;
      qz.answered = true;
      if (isOk) {
        qz.score++;
      } else {
        if (qz.maxHearts > 0) qz.hearts = Math.max(0, qz.hearts - 1);
        const pKey = txt(promptObj, 'en');
        if (!state.mistakes.some((m) => txt(m.q?.question || m.q?.prompt, 'en') === pKey)) {
          state.mistakes.unshift(item);
          state.mistakes = state.mistakes.slice(0, 80);
          saveJson(MISTAKES_KEY, state.mistakes);
        }
      }

      qz.reviewLog.push({
        prompt: txt(promptObj),
        ok: isOk,
        userAns: userSummary,
        expectedAns: expectedSummary,
        explanation: txt(explanationObj),
      });

      const fb = $('quizFeedback');
      fb.hidden = false;
      fb.innerHTML = `
        <div style="font-weight:800;font-size:15px;color:${isOk ? 'var(--ce-success)' : 'var(--ce-primary-ink)'};margin-bottom:6px;">
          ${isOk ? 'Correct (+15 XP)' : `Incorrect${expectedSummary ? ` · Answer: ${esc(expectedSummary)}` : ''}`}
        </div>
        ${explanationObj ? `<div class="ce-note-prose" style="font-size:13.5px;color:var(--ce-text-2);margin-bottom:12px;">${renderBilingualHtml(explanationObj)}</div>` : ''}
        <button type="button" class="ce-btn-primary" id="btnNextQ" style="width:100%;">Continue</button>
      `;
      $('btnNextQ')?.addEventListener('click', () => {
        if (qz.maxHearts > 0 && qz.hearts <= 0) {
          finishQuiz();
          return;
        }
        qz.index++;
        qz.answered = false;
        renderQuizStage();
      });
      $('btnNextQ')?.focus();
      updateQuizHud();
    };

    if (kind === 'single_choice' || kind === 'true_false') {
      const btns = Array.from(stage.querySelectorAll('.ce-option-btn[data-opt]'));
      btns.forEach((btn) => {
        btn.addEventListener('click', () => {
          const picked = Number(btn.dataset.opt);
          const corr = Number(btn.dataset.correct);
          const ok = picked === corr;
          btns.forEach((b, idx) => {
            b.disabled = true;
            if (idx === corr) b.classList.add('correct');
            else if (idx === picked && !ok) b.classList.add('wrong');
          });
          concludeQuestion(ok, btn.innerText.trim(), btns[corr]?.innerText.trim() || '');
        });
      });
    } else if (kind === 'multi_select') {
      const corrSet = new Set((q.correctOptionIndices || q.correctIndices || [0]).map(Number));
      const pickedSet = new Set();
      const btns = Array.from(stage.querySelectorAll('[data-multi-opt]'));
      btns.forEach((btn) => {
        btn.addEventListener('click', () => {
          if (qz.answered) return;
          const idx = Number(btn.dataset.multiOpt);
          if (pickedSet.has(idx)) pickedSet.delete(idx);
          else pickedSet.add(idx);
          btn.classList.toggle('selected', pickedSet.has(idx));
          btn.setAttribute('aria-pressed', String(pickedSet.has(idx)));
        });
      });
      $('btnSubmitMulti')?.addEventListener('click', () => {
        const ok = pickedSet.size === corrSet.size && [...corrSet].every((x) => pickedSet.has(x));
        btns.forEach((b, i) => {
          b.disabled = true;
          if (corrSet.has(i)) b.classList.add('correct');
          else if (pickedSet.has(i)) b.classList.add('wrong');
        });
        concludeQuestion(
          ok,
          [...pickedSet].map((i) => String.fromCharCode(65 + i)).join(', ') || 'None',
          [...corrSet].map((i) => String.fromCharCode(65 + i)).join(', ')
        );
      });
    } else if (kind === 'matching') {
      const drawMatch = () => {
        const mount = $('matchingMount');
        if (!mount) return;
        mount.innerHTML = `
          <div class="ce-sec-sub" style="margin-bottom:8px;">Tap an item on the left, then tap its matching definition on the right:</div>
          <div class="ce-match-grid">
            <div>
              ${qz._matchPairs.map((p, i) => `
                <button type="button" class="ce-option-btn ${qz._activeLeft === i ? 'selected' : ''}" data-ml="${i}">
                  <span>${renderMathAndText(p.l)}${qz._matched[i] ? `<div style="font-size:11.5px;color:var(--ce-success);margin-top:3px;">-> ${esc(qz._matched[i])}</div>` : ''}</span>
                </button>
              `).join('')}
            </div>
            <div>
              ${qz._rightShuffled.map((r, j) => `
                <button type="button" class="ce-option-btn" data-mr="${j}">
                  <span>${renderMathAndText(r)}</span>
                </button>
              `).join('')}
            </div>
          </div>
        `;
        mount.querySelectorAll('[data-ml]').forEach((b) => {
          b.addEventListener('click', () => {
            if (qz.answered) return;
            qz._activeLeft = Number(b.dataset.ml);
            drawMatch();
          });
        });
        mount.querySelectorAll('[data-mr]').forEach((b) => {
          b.addEventListener('click', () => {
            if (qz.answered || qz._activeLeft == null) return;
            qz._matched[qz._activeLeft] = qz._rightShuffled[Number(b.dataset.mr)];
            qz._activeLeft = null;
            drawMatch();
          });
        });
      };
      drawMatch();
      $('btnSubmitMatch')?.addEventListener('click', () => {
        const ok = qz._matchPairs.every((p, i) => qz._matched[i] === p.r);
        concludeQuestion(ok, `${Object.keys(qz._matched).length}/${qz._matchPairs.length} paired`, 'All pairs matched');
      });
    } else if (kind === 'ordering') {
      const drawOrder = () => {
        const mount = $('orderingMount');
        if (!mount) return;
        mount.innerHTML = `
          <div class="ce-sec-sub" style="margin-bottom:8px;">Arrange the steps in the right sequence using Up and Down:</div>
          ${qz._orderCurrent.map((it, pos) => `
            <div class="ce-order-row">
              <span style="font-weight:700;">${pos + 1}. ${renderMathAndText(it.label)}</span>
              <div style="display:flex;gap:5px;flex-shrink:0;">
                <button type="button" class="ce-btn-secondary ce-btn-compact" data-ord-up="${pos}" aria-label="Move item up" ${pos === 0 ? 'disabled' : ''}>Up</button>
                <button type="button" class="ce-btn-secondary ce-btn-compact" data-ord-dn="${pos}" aria-label="Move item down" ${pos === qz._orderCurrent.length - 1 ? 'disabled' : ''}>Down</button>
              </div>
            </div>
          `).join('')}
        `;
        mount.querySelectorAll('[data-ord-up]').forEach((b) => {
          b.addEventListener('click', () => {
            const p = Number(b.dataset.ordUp);
            if (p > 0) {
              [qz._orderCurrent[p - 1], qz._orderCurrent[p]] = [qz._orderCurrent[p], qz._orderCurrent[p - 1]];
              drawOrder();
            }
          });
        });
        mount.querySelectorAll('[data-ord-dn]').forEach((b) => {
          b.addEventListener('click', () => {
            const p = Number(b.dataset.ordDn);
            if (p < qz._orderCurrent.length - 1) {
              [qz._orderCurrent[p + 1], qz._orderCurrent[p]] = [qz._orderCurrent[p], qz._orderCurrent[p + 1]];
              drawOrder();
            }
          });
        });
      };
      drawOrder();
      $('btnSubmitOrder')?.addEventListener('click', () => {
        const curIds = qz._orderCurrent.map((x) => x.idx);
        const ok = curIds.every((v, i) => v === Number(qz._orderExpected[i] ?? i));
        concludeQuestion(ok, curIds.map((x) => x + 1).join(' -> '), qz._orderExpected.map((x) => Number(x) + 1).join(' -> '));
      });
    } else {
      const checkTyped = () => {
        const rawUser = ($('quizTextAns')?.value || '').trim();
        if (!rawUser) return;
        const expectedTxt = txt(q.numericAnswer ?? q.answer ?? q.correctAnswer ?? '', 'en').trim();
        const acceptable = Array.isArray(q.acceptableAnswers)
          ? q.acceptableAnswers.map((a) => txt(a, 'en').trim().toLowerCase())
          : [];
        let ok = false;

        const userNum = Number(rawUser.replace(/,/g, ''));
        const expNum = Number(String(q.numericAnswer ?? expectedTxt).replace(/[^0-9eE.+\-]/g, ''));
        const tol = Number(q.tolerance ?? 0.02);
        if (Number.isFinite(userNum) && Number.isFinite(expNum) && String(q.numericAnswer ?? expectedTxt).trim() !== '') {
          ok = Math.abs(userNum - expNum) <= Math.max(tol, Math.abs(expNum) * 0.015);
        }
        if (!ok) {
          const low = rawUser.toLowerCase();
          if (expectedTxt && low === expectedTxt.toLowerCase()) ok = true;
          else if (acceptable.includes(low)) ok = true;
          else if (Array.isArray(q.rubricCriteria) && q.rubricCriteria.length > 0) {
            const matched = q.rubricCriteria.filter((rc) => {
              const kw = txt(rc.keyword || rc.criterion || rc, 'en').toLowerCase().split(/\s+/).filter((w) => w.length > 3);
              return kw.some((w) => low.includes(w));
            });
            ok = matched.length >= Math.ceil(q.rubricCriteria.length / 2);
          }
        }
        if ($('quizTextAns')) $('quizTextAns').disabled = true;
        concludeQuestion(ok, rawUser, expectedTxt || 'Reviewed against marking rubric');
      };
      $('btnCheckTextAns')?.addEventListener('click', checkTyped);
      $('quizTextAns')?.addEventListener('keydown', (e) => {
        if (e.key === 'Enter' && !e.isComposing) {
          e.preventDefault();
          checkTyped();
        }
      });
    }
  }

  function pauseAndExitQuiz() {
    clearInterval(state.quizTimer);
    const qz = state.quiz;
    if (qz && Array.isArray(qz.items) && qz.items.length > 0) {
      const nextIdx = qz.answered ? qz.index + 1 : qz.index;
      if (nextIdx < qz.items.length) {
        const slimQuiz = {
          id: qz.id,
          title: qz.title,
          mode: qz.mode,
          index: nextIdx,
          score: qz.score,
          hearts: qz.hearts,
          maxHearts: qz.maxHearts,
          timedSec: qz.timedSec,
          timeLeft: qz.timeLeft,
          bonusXp: qz.bonusXp,
          passingPercentage: qz.passingPercentage,
          roundNumber: qz.roundNumber,
          subCode: qz.subCode,
          courseId: qz.courseId,
          chapterId: qz.chapterId,
          reviewLog: qz.reviewLog || [],
          items: qz.items.map((it) => ({
            course: it.course
              ? {
                  id: it.course.id,
                  courseCode: it.course.courseCode,
                  code: it.course.code,
                  _rawTitle: it.course._rawTitle,
                }
              : null,
            chapter: it.chapter
              ? { id: it.chapter.id, number: it.chapter.number, title: it.chapter.title }
              : null,
            q: it.q,
          })),
        };
        state.interruptedQuiz = slimQuiz;
        saveJson(INTERRUPTED_QUIZ_KEY, slimQuiz);
        api.showToast('Quiz paused. Resume anytime from Home.', 'info');
      }
    }
    $('quizOverlay').hidden = true;
    state.quiz = null;
    renderAll();
  }

  function finishQuiz() {
    clearInterval(state.quizTimer);
    const qz = state.quiz;
    if (!qz) return;
    const total = qz.items.length;
    const acc = total ? Math.round((qz.score / total) * 100) : 0;
    const passed = acc >= (qz.passingPercentage || 70);
    const earned = qz.score * 15 + (passed ? qz.bonusXp : 0);

    const today = new Date().toISOString().slice(0, 10);
    if (state.stats.lastStudyDate && state.stats.lastStudyDate !== today) {
      const prevMs = Date.parse(state.stats.lastStudyDate);
      const diffDays = Math.round((Date.parse(today) - prevMs) / 86400000);
      state.stats.streak = diffDays === 1 ? (state.stats.streak || 1) + 1 : 1;
    }
    state.stats.lastStudyDate = today;
    if (qz.mode === 'daily' && passed) state.stats.dailyDoneDate = today;

    state.stats.xp = (state.stats.xp || 0) + earned;
    state.stats.quizzes = (state.stats.quizzes || 0) + 1;
    state.stats.correct = (state.stats.correct || 0) + qz.score;
    state.stats.totalQ = (state.stats.totalQ || 0) + total;
    state.stats.history = [
      { title: qz.title, score: qz.score, total, pct: acc, pass: qz.passingPercentage || 70, xp: earned, at: Date.now() },
      ...(state.stats.history || []),
    ].slice(0, 20);

    if (qz.id) {
      state.stats.bestScores = state.stats.bestScores || {};
      state.stats.bestScores[qz.id] = Math.max(state.stats.bestScores[qz.id] || 0, acc);
    }

    let roundDecisionMsg = '';
    if (qz.mode === 'snake_round' && qz.courseId && qz.subCode && qz.roundNumber > 0) {
      const dec = recordNodeRoundMastery(qz.courseId, qz.chapterId, qz.subCode, qz.roundNumber, acc, qz.passingPercentage || 70);
      roundDecisionMsg = dec.passed
        ? (dec.nextRounds >= 5
          ? `Subtopic ${qz.subCode} Mastered (5/5 Rounds)!`
          : `Round ${qz.roundNumber} Passed! Round ${qz.roundNumber + 1} is now unlocked.`)
        : `Score ${acc}% is below ${qz.passingPercentage || 70}%. Review the answers below and retry Round ${qz.roundNumber}.`;
    }

    saveJson(STATS_KEY, state.stats);
    syncCloudMasteryQuietly();

    $('quizProgBar').style.width = '100%';
    $('quizStage').innerHTML = `
      <div class="ce-chapter-card" style="text-align:center;padding:24px 18px;">
        <div class="ce-eyebrow-status">${passed ? 'ASSESSMENT PASSED' : 'PRACTICE SUMMARY'}</div>
        <h2 style="margin:4px 0 8px;font-size:24px;">${qz.score} / ${total} (${acc}%)</h2>
        <p style="color:var(--ce-text-2);margin:0 0 10px;">+${earned} XP earned · Passing threshold: ${qz.passingPercentage || 70}%</p>
        ${roundDecisionMsg ? `<p style="font-weight:700;color:${passed ? 'var(--ce-success)' : 'var(--ce-primary-ink)'};margin:0 0 16px;">${esc(roundDecisionMsg)}</p>` : ''}
        <div style="display:flex;gap:10px;justify-content:center;flex-wrap:wrap;">
          <button type="button" class="ce-btn-secondary" id="btnRetrySameQuiz">Retry Set</button>
          <button type="button" class="ce-btn-primary" id="btnFinishClose">Done</button>
        </div>
      </div>

      <h3 class="ce-sec-title" style="margin:18px 0 10px;">Answer Review (${qz.reviewLog.length})</h3>
      ${qz.reviewLog.map((r, i) => `
        <div class="ce-chapter-card">
          <div style="font-size:12px;font-weight:800;color:${r.ok ? 'var(--ce-success)' : 'var(--ce-primary-ink)'};margin-bottom:4px;">
            Q${i + 1} · ${r.ok ? 'CORRECT' : 'INCORRECT'}
          </div>
          <div style="font-weight:700;margin-bottom:6px;">${renderMathAndText(r.prompt)}</div>
          <div style="font-size:12.5px;color:var(--ce-text-2);">Your answer: <strong>${esc(r.userAns)}</strong></div>
          ${!r.ok && r.expectedAns ? `<div style="font-size:12.5px;color:var(--ce-success);margin-top:2px;">Expected: <strong>${esc(r.expectedAns)}</strong></div>` : ''}
          ${r.explanation ? `<div style="font-size:12.5px;color:var(--ce-text-2);margin-top:6px;">${renderMathAndText(r.explanation)}</div>` : ''}
        </div>
      `).join('')}
    `;

    const replayCfg = {
      id: qz.id,
      title: qz.title,
      items: qz.items,
      mode: qz.mode,
      timedSec: qz.timedSec,
      hearts: qz.maxHearts,
      bonusXp: qz.bonusXp,
      passingPercentage: qz.passingPercentage,
      roundNumber: qz.roundNumber,
      subCode: qz.subCode,
      courseId: qz.courseId,
      chapterId: qz.chapterId,
    };

    $('btnRetrySameQuiz')?.addEventListener('click', () => startQuizSession(replayCfg));
    $('btnFinishClose')?.addEventListener('click', () => {
      $('quizOverlay').hidden = true;
      state.quiz = null;
      renderAll();
    });
  }

  // TAB 3: PLAY CENTER + 15 INTERACTIVE WORKSPACES (MathLabs 7 + Simulators 4 + CodeLab 4 + SM-2 + Mistakes)
  function renderPlayView() {
    $('mistakeCountBadge').textContent = String(state.mistakes.length);
    const today = new Date().toISOString().slice(0, 10);
    const dailyDone = state.stats.dailyDoneDate === today;
    $('dailyDoneBadge').textContent = dailyDone ? 'COMPLETED TODAY (+100 XP EARNED)' : 'DAILY GOAL DRILL';
    $('btnPlayDaily').textContent = dailyDone ? 'Practice Again (+20 XP)' : 'Start Daily Drill';

    const chipsEl = $('playScopeChips');
    const scopes = [
      { id: 'all', label: 'All Subjects' },
      ...state.courses.map((c) => ({ id: c.id, label: c.courseCode || c.code || txt(c._rawTitle).slice(0, 16) })),
    ];
    chipsEl.innerHTML = scopes.map((s) => `
      <button type="button" class="ce-chip ${state.playScope === s.id ? 'active' : ''}" data-scope="${esc(s.id)}" aria-pressed="${state.playScope === s.id}">
        ${esc(s.label)}
      </button>
    `).join('');
    chipsEl.querySelectorAll('[data-scope]').forEach((b) => {
      b.addEventListener('click', () => {
        state.playScope = b.dataset.scope;
        renderPlayView();
      });
    });

    document.querySelectorAll('.ce-ws-pill[data-ws]').forEach((b) => {
      b.classList.toggle('active', b.dataset.ws === state.activeWorkspace);
    });
    renderActiveWorkspace();
  }

  function renderActiveWorkspace() {
    const stage = $('playLabStage');
    if (!stage) return;
    if (state.activeWorkspace === 'flashcards') return renderSm2Flashcards(stage);
    if (state.activeWorkspace === 'mistakes') return renderMistakeClinicWorkspace(stage);
    if (state.activeWorkspace === 'mathlabs') return renderMathLabsWorkspace(stage);
    if (state.activeWorkspace === 'simulators') return renderSimulatorsWorkspace(stage);
    if (state.activeWorkspace === 'codelab') return renderCodeLabWorkspace(stage);
  }

  function renderSm2Flashcards(stage) {
    const items = collectQuestions(state.playScope, state.playDifficulty).slice(0, 25);
    if (!items.length) {
      stage.innerHTML = `<div class="ce-state-box"><h3 class="ce-state-title">No flashcards match this scope</h3><p class="ce-state-desc">Switch scope to All Subjects or import a BTX course.</p></div>`;
      return;
    }
    let idx = 0;
    let flipped = false;
    const draw = () => {
      const it = items[idx];
      const qId = it.q.id || `fc_${idx}`;
      const front = it.q.question || it.q.prompt;
      const opts = (it.q.options || []).map((o) => (typeof o === 'object' ? (o.text || o) : o));
      const cIdx = resolveSingleChoiceCorrectIdx(it.q, opts.map((o) => txt(o, 'en')));
      const back = opts[cIdx] || it.q.answer || it.q.correctAnswer || it.q.explanation || 'Review chapter notes';
      const cardMeta = state.sm2Cards[qId];

      stage.innerHTML = `
        <div class="ce-chapter-card">
          <div style="display:flex;justify-content:space-between;align-items:center;">
            <strong>SM-2 Spaced Flashcards (${idx + 1} / ${items.length})</strong>
            <span style="font-size:12px;color:var(--ce-muted);">${cardMeta ? `Interval: ${cardMeta.interval}d` : 'New card'}</span>
          </div>
          <button type="button" class="ce-flashcard" id="btnFlipCard" aria-label="Flip flashcard">
            <span class="ce-eyebrow-status">${flipped ? 'ANSWER & RATIONALE' : 'TAP CARD TO REVEAL ANSWER'}</span>
            <div style="font-size:16.5px;font-weight:700;margin-top:6px;">${renderBilingualHtml(flipped ? back : front)}</div>
            ${flipped && it.q.explanation ? `<div style="font-size:13px;color:var(--ce-text-2);margin-top:10px;">${renderBilingualHtml(it.q.explanation)}</div>` : ''}
          </button>
          <div style="display:flex;gap:8px;justify-content:center;flex-wrap:wrap;">
            <button type="button" class="ce-btn-secondary ce-btn-compact" id="btnFcPrev">Previous</button>
            <button type="button" class="ce-btn-secondary ce-btn-compact" data-sm2="1">Again (1d)</button>
            <button type="button" class="ce-btn-secondary ce-btn-compact" data-sm2="3">Good (3d)</button>
            <button type="button" class="ce-btn-primary ce-btn-compact" data-sm2="7">Easy (7d)</button>
          </div>
        </div>
      `;
      $('btnFlipCard')?.addEventListener('click', () => { flipped = !flipped; draw(); });
      $('btnFcPrev')?.addEventListener('click', () => { idx = (idx - 1 + items.length) % items.length; flipped = false; draw(); });
      stage.querySelectorAll('[data-sm2]').forEach((b) => {
        b.addEventListener('click', () => {
          const interval = Number(b.dataset.sm2);
          state.sm2Cards[qId] = { interval, updatedAtMs: Date.now() };
          saveJson(SM2_KEY, state.sm2Cards);
          idx = (idx + 1) % items.length;
          flipped = false;
          draw();
        });
      });
    };
    draw();
  }

  function renderMistakeClinicWorkspace(stage) {
    if (!state.mistakes.length) {
      stage.innerHTML = `
        <div class="ce-state-box">
          <h3 class="ce-state-title">Zero saved mistakes</h3>
          <p class="ce-state-desc">Any question you miss in a quiz is automatically queued here for targeted remediation.</p>
        </div>
      `;
      return;
    }
    stage.innerHTML = `
      <div class="ce-chapter-card">
        <div style="display:flex;justify-content:space-between;align-items:center;gap:10px;flex-wrap:wrap;margin-bottom:12px;">
          <div>
            <strong>Mistake Clinic (${state.mistakes.length} Queued Questions)</strong>
            <div class="ce-sec-sub">Retake missed questions to build mastery and clear your clinic queue.</div>
          </div>
          <div style="display:flex;gap:8px;">
            <button type="button" class="ce-btn-secondary ce-btn-compact" id="btnClearMistakes">Clear Queue</button>
            <button type="button" class="ce-btn-primary ce-btn-compact" id="btnDrillMistakes">Start Clinic Drill</button>
          </div>
        </div>
        ${state.mistakes.slice(0, 6).map((m, i) => `
          <div style="padding:9px 0;border-top:1px solid var(--ce-border);font-size:13.5px;">
            <strong>${i + 1}.</strong> ${renderMathAndText(txt(m.q?.question || m.q?.prompt))}
          </div>
        `).join('')}
      </div>
    `;
    $('btnClearMistakes')?.addEventListener('click', () => {
      state.mistakes = [];
      saveJson(MISTAKES_KEY, state.mistakes);
      renderPlayView();
    });
    $('btnDrillMistakes')?.addEventListener('click', () => {
      startQuizSession({
        title: `Mistake Clinic (${Math.min(15, state.mistakes.length)} Questions)`,
        items: state.mistakes.slice(0, 15),
        mode: 'mistake_clinic',
        bonusXp: 45,
      });
    });
  }

  // 7 Math & Engineering Labs (1:1 LearnMathLabsScreen)
  function renderMathLabsWorkspace(stage) {
    const tabs = [
      'Complex Numbers',
      'Matrix 2x2',
      'Graph Plotter',
      'Vector 3D',
      'Unit Converter',
      'Statistics',
      'Electrical Circuits',
    ];
    stage.innerHTML = `
      <div class="ce-chapter-card">
        <div class="ce-chips" role="group" aria-label="Math lab tools">
          ${tabs.map((t, i) => `<button type="button" class="ce-chip ${state.mathLabTab === i ? 'active' : ''}" data-mlab="${i}" aria-pressed="${state.mathLabTab === i}">${t}</button>`).join('')}
        </div>
        <div id="mathLabInner"></div>
      </div>
    `;
    stage.querySelectorAll('[data-mlab]').forEach((b) => {
      b.addEventListener('click', () => {
        state.mathLabTab = Number(b.dataset.mlab);
        renderMathLabsWorkspace(stage);
      });
    });
    const box = $('mathLabInner');
    const t = state.mathLabTab;

    if (t === 0) {
      let r1 = 3, i1 = 4, r2 = 1, i2 = -2, op = '+';
      const draw = () => {
        let rr = 0, ri = 0;
        if (op === '+') { rr = r1 + r2; ri = i1 + i2; }
        else if (op === '-') { rr = r1 - r2; ri = i1 - i2; }
        else if (op === '*') { rr = r1 * r2 - i1 * i2; ri = r1 * i2 + i1 * r2; }
        else {
          const den = r2 * r2 + i2 * i2 || 1;
          rr = (r1 * r2 + i1 * i2) / den;
          ri = (i1 * r2 - r1 * i2) / den;
        }
        const mod = Math.hypot(rr, ri);
        const argDeg = (Math.atan2(ri, rr) * 180) / Math.PI;
        box.innerHTML = `
          <div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(130px,1fr));gap:8px;margin-bottom:10px;">
            <label class="ce-field-label">Re(z1)<input type="number" class="ce-search-field" id="cxR1" value="${r1}" /></label>
            <label class="ce-field-label">Im(z1)<input type="number" class="ce-search-field" id="cxI1" value="${i1}" /></label>
            <label class="ce-field-label">Operation
              <select class="ce-select-compact" id="cxOp" style="width:100%;min-height:44px;">
                ${['+', '-', '*', '/'].map((o) => `<option value="${o}" ${op === o ? 'selected' : ''}>z1 ${o} z2</option>`).join('')}
              </select>
            </label>
            <label class="ce-field-label">Re(z2)<input type="number" class="ce-search-field" id="cxR2" value="${r2}" /></label>
            <label class="ce-field-label">Im(z2)<input type="number" class="ce-search-field" id="cxI2" value="${i2}" /></label>
          </div>
          <div style="font-weight:700;margin-bottom:10px;">Result: <code>${rr.toFixed(2)} ${ri >= 0 ? '+' : '-'} ${Math.abs(ri).toFixed(2)}i</code> · |z| = <code>${mod.toFixed(2)}</code> · arg(z) = <code>${argDeg.toFixed(1)} deg</code></div>
          <canvas id="argandCvs" width="480" height="200" class="ce-lab-canvas"></canvas>
        `;
        const cvs = $('argandCvs');
        const ctx = cvs.getContext('2d');
        ctx.clearRect(0, 0, 480, 200);
        ctx.strokeStyle = 'rgba(255,255,255,0.18)';
        ctx.beginPath(); ctx.moveTo(240, 10); ctx.lineTo(240, 190); ctx.moveTo(20, 100); ctx.lineTo(460, 100); ctx.stroke();
        const scale = 80 / Math.max(5, Math.abs(rr), Math.abs(ri), Math.abs(r1), Math.abs(i1));
        const plotVec = (re, im, col) => {
          ctx.strokeStyle = col; ctx.fillStyle = col; ctx.lineWidth = 2.4;
          const x = 240 + re * scale, y = 100 - im * scale;
          ctx.beginPath(); ctx.moveTo(240, 100); ctx.lineTo(x, y); ctx.stroke();
          ctx.beginPath(); ctx.arc(x, y, 4, 0, Math.PI * 2); ctx.fill();
        };
        plotVec(r1, i1, '#58A9F2');
        plotVec(r2, i2, '#F5C438');
        plotVec(rr, ri, '#27B86A');
        ['cxR1', 'cxI1', 'cxR2', 'cxI2', 'cxOp'].forEach((id) => {
          $(id)?.addEventListener('change', () => {
            r1 = parseFloat($('cxR1').value) || 0;
            i1 = parseFloat($('cxI1').value) || 0;
            r2 = parseFloat($('cxR2').value) || 0;
            i2 = parseFloat($('cxI2').value) || 0;
            op = $('cxOp').value;
            draw();
          });
        });
      };
      draw();
    } else if (t === 1) {
      let a11 = 2, a12 = 1, a21 = 4, a22 = 3;
      const draw = () => {
        const det = a11 * a22 - a12 * a21;
        const invTxt = Math.abs(det) < 1e-9
          ? 'Singular matrix (det = 0, no inverse)'
          : `[ ${(a22 / det).toFixed(2)}, ${(-a12 / det).toFixed(2)} ; ${(-a21 / det).toFixed(2)}, ${(a11 / det).toFixed(2)} ]`;
        box.innerHTML = `
          <div style="display:grid;grid-template-columns:1fr 1fr;gap:8px;max-width:280px;margin-bottom:10px;">
            <label class="ce-field-label">a11<input type="number" class="ce-search-field" id="m11" value="${a11}" /></label>
            <label class="ce-field-label">a12<input type="number" class="ce-search-field" id="m12" value="${a12}" /></label>
            <label class="ce-field-label">a21<input type="number" class="ce-search-field" id="m21" value="${a21}" /></label>
            <label class="ce-field-label">a22<input type="number" class="ce-search-field" id="m22" value="${a22}" /></label>
          </div>
          <div style="font-size:13.5px;line-height:1.6;">
            <div>Determinant <code>det(A) = ${det.toFixed(2)}</code> · Trace = <code>${(a11 + a22).toFixed(2)}</code></div>
            <div>Inverse <code>A^-1 = ${esc(invTxt)}</code></div>
          </div>
        `;
        ['m11', 'm12', 'm21', 'm22'].forEach((id) => {
          $(id)?.addEventListener('change', () => {
            a11 = parseFloat($('m11').value) || 0;
            a12 = parseFloat($('m12').value) || 0;
            a21 = parseFloat($('m21').value) || 0;
            a22 = parseFloat($('m22').value) || 0;
            draw();
          });
        });
      };
      draw();
    } else if (t === 2) {
      let fn = 0, a = 1, b = 1, c = 0;
      const draw = () => {
        box.innerHTML = `
          <div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(130px,1fr));gap:8px;margin-bottom:10px;">
            <label class="ce-field-label">Function
              <select id="gpFn" class="ce-select-compact" style="width:100%;min-height:44px;">
                <option value="0" ${fn === 0 ? 'selected' : ''}>y = a*x^2 + b*x + c</option>
                <option value="1" ${fn === 1 ? 'selected' : ''}>y = a*sin(b*x) + c</option>
                <option value="2" ${fn === 2 ? 'selected' : ''}>y = a*cos(b*x) + c</option>
              </select>
            </label>
            <label class="ce-field-label">a = ${a}<input type="range" id="gpA" min="-4" max="4" step="0.5" value="${a}" style="width:100%;" /></label>
            <label class="ce-field-label">b = ${b}<input type="range" id="gpB" min="-4" max="4" step="0.5" value="${b}" style="width:100%;" /></label>
            <label class="ce-field-label">c = ${c}<input type="range" id="gpC" min="-4" max="4" step="0.5" value="${c}" style="width:100%;" /></label>
          </div>
          <canvas id="gpCvs" width="480" height="200" class="ce-lab-canvas"></canvas>
        `;
        const cvs = $('gpCvs');
        const ctx = cvs.getContext('2d');
        ctx.clearRect(0, 0, 480, 200);
        ctx.strokeStyle = 'rgba(255,255,255,0.16)';
        ctx.beginPath(); ctx.moveTo(240, 0); ctx.lineTo(240, 200); ctx.moveTo(0, 100); ctx.lineTo(480, 100); ctx.stroke();
        ctx.strokeStyle = '#D62839'; ctx.lineWidth = 2.5; ctx.beginPath();
        for (let px = 0; px <= 480; px += 3) {
          const x = (px - 240) / 30;
          const y = fn === 0 ? a * x * x + b * x + c : fn === 1 ? a * Math.sin(b * x) + c : a * Math.cos(b * x) + c;
          const py = 100 - y * 18;
          if (px === 0) ctx.moveTo(px, py); else ctx.lineTo(px, py);
        }
        ctx.stroke();
        $('gpFn')?.addEventListener('change', (e) => { fn = Number(e.target.value); draw(); });
        ['gpA', 'gpB', 'gpC'].forEach((id) => {
          $(id)?.addEventListener('input', () => {
            a = parseFloat($('gpA').value); b = parseFloat($('gpB').value); c = parseFloat($('gpC').value); draw();
          });
        });
      };
      draw();
    } else if (t === 3) {
      let x1 = 3, y1 = 4, z1 = 0, x2 = 1, y2 = 2, z2 = 2;
      const draw = () => {
        const dot = x1 * x2 + y1 * y2 + z1 * z2;
        const cx = y1 * z2 - z1 * y2, cy = z1 * x2 - x1 * z2, cz = x1 * y2 - y1 * x2;
        const m1 = Math.hypot(x1, y1, z1), m2 = Math.hypot(x2, y2, z2);
        const deg = m1 && m2 ? (Math.acos(Math.max(-1, Math.min(1, dot / (m1 * m2)))) * 180) / Math.PI : 0;
        box.innerHTML = `
          <div style="display:grid;grid-template-columns:repeat(3,1fr);gap:8px;margin-bottom:10px;">
            <label class="ce-field-label">v1.x<input type="number" class="ce-search-field" id="vx1" value="${x1}" /></label>
            <label class="ce-field-label">v1.y<input type="number" class="ce-search-field" id="vy1" value="${y1}" /></label>
            <label class="ce-field-label">v1.z<input type="number" class="ce-search-field" id="vz1" value="${z1}" /></label>
            <label class="ce-field-label">v2.x<input type="number" class="ce-search-field" id="vx2" value="${x2}" /></label>
            <label class="ce-field-label">v2.y<input type="number" class="ce-search-field" id="vy2" value="${y2}" /></label>
            <label class="ce-field-label">v2.z<input type="number" class="ce-search-field" id="vz2" value="${z2}" /></label>
          </div>
          <div style="font-size:13.5px;line-height:1.6;">
            <div>Dot Product <code>v1 . v2 = ${dot.toFixed(2)}</code> · Angle = <code>${deg.toFixed(1)} deg</code></div>
            <div>Cross Product <code>v1 x v2 = (${cx.toFixed(1)}, ${cy.toFixed(1)}, ${cz.toFixed(1)})</code></div>
          </div>
        `;
        ['vx1', 'vy1', 'vz1', 'vx2', 'vy2', 'vz2'].forEach((id) => {
          $(id)?.addEventListener('change', () => {
            x1 = parseFloat($('vx1').value) || 0; y1 = parseFloat($('vy1').value) || 0; z1 = parseFloat($('vz1').value) || 0;
            x2 = parseFloat($('vx2').value) || 0; y2 = parseFloat($('vy2').value) || 0; z2 = parseFloat($('vz2').value) || 0;
            draw();
          });
        });
      };
      draw();
    } else if (t === 4) {
      let val = 100, cat = 'len';
      const draw = () => {
        const res = cat === 'len'
          ? `${val} m = ${(val / 1000).toFixed(4)} km = ${(val * 100).toFixed(1)} cm = ${(val * 3.28084).toFixed(2)} ft`
          : cat === 'temp'
            ? `${val} C = ${((val * 9) / 5 + 32).toFixed(2)} F = ${(val + 273.15).toFixed(2)} K`
            : `${val} kPa = ${(val / 100).toFixed(3)} bar = ${(val * 0.145038).toFixed(2)} psi`;
        box.innerHTML = `
          <div style="display:flex;gap:8px;flex-wrap:wrap;margin-bottom:10px;">
            <label for="ucCat" class="ce-sr-only">Unit category</label>
            <select id="ucCat" class="ce-select-compact">
              <option value="len" ${cat === 'len' ? 'selected' : ''}>Length (m / km / ft)</option>
              <option value="temp" ${cat === 'temp' ? 'selected' : ''}>Temperature (C / F / K)</option>
              <option value="pres" ${cat === 'pres' ? 'selected' : ''}>Pressure (kPa / bar / psi)</option>
            </select>
            <label for="ucVal" class="ce-sr-only">Input value</label>
            <input type="number" id="ucVal" class="ce-search-field" style="max-width:180px;" value="${val}" />
          </div>
          <div style="font-weight:700;"><code>${esc(res)}</code></div>
        `;
        $('ucCat')?.addEventListener('change', (e) => { cat = e.target.value; draw(); });
        $('ucVal')?.addEventListener('input', (e) => { val = parseFloat(e.target.value) || 0; draw(); });
      };
      draw();
    } else if (t === 5) {
      let raw = '12, 15, 18, 20, 22, 25, 28';
      const draw = () => {
        const nums = raw.split(/[,\s]+/).map(Number).filter(Number.isFinite).sort((a, b) => a - b);
        const n = nums.length || 1;
        const mean = nums.reduce((s, x) => s + x, 0) / n;
        const med = nums.length % 2 === 1 ? nums[Math.floor(n / 2)] : ((nums[n / 2 - 1] || 0) + (nums[n / 2] || 0)) / 2;
        const variance = nums.reduce((s, x) => s + (x - mean) ** 2, 0) / n;
        box.innerHTML = `
          <label for="stData" class="ce-field-label">Dataset (comma separated)</label>
          <input id="stData" class="ce-search-field" value="${esc(raw)}" />
          <div style="margin-top:10px;font-size:13.5px;line-height:1.6;">
            Count <code>n = ${nums.length}</code> · Mean = <code>${mean.toFixed(3)}</code> · Median = <code>${Number(med || 0).toFixed(3)}</code> · Std Dev = <code>${Math.sqrt(variance).toFixed(3)}</code>
          </div>
        `;
        $('stData')?.addEventListener('change', (e) => { raw = e.target.value; draw(); });
      };
      draw();
    } else {
      let v = 12, r1 = 100, r2 = 220, par = false;
      const draw = () => {
        const req = par ? (r1 * r2) / (r1 + r2 || 1) : r1 + r2;
        const iTot = v / (req || 1);
        const pTot = v * iTot;
        box.innerHTML = `
          <div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(130px,1fr));gap:8px;margin-bottom:10px;">
            <label class="ce-field-label">Source V (V)<input type="number" id="elV" class="ce-search-field" value="${v}" /></label>
            <label class="ce-field-label">R1 (Ohm)<input type="number" id="elR1" class="ce-search-field" value="${r1}" /></label>
            <label class="ce-field-label">R2 (Ohm)<input type="number" id="elR2" class="ce-search-field" value="${r2}" /></label>
            <label class="ce-field-label">Topology
              <select id="elTop" class="ce-select-compact" style="width:100%;min-height:44px;">
                <option value="ser" ${!par ? 'selected' : ''}>Series (R1 + R2)</option>
                <option value="par" ${par ? 'selected' : ''}>Parallel (R1 || R2)</option>
              </select>
            </label>
          </div>
          <div style="font-weight:700;"><code>R_eq = ${req.toFixed(2)} Ohm</code> · <code>I_total = ${(iTot * 1000).toFixed(2)} mA</code> · <code>P_total = ${pTot.toFixed(3)} W</code></div>
        `;
        ['elV', 'elR1', 'elR2', 'elTop'].forEach((id) => {
          $(id)?.addEventListener('change', () => {
            v = parseFloat($('elV').value) || 0; r1 = parseFloat($('elR1').value) || 1; r2 = parseFloat($('elR2').value) || 1;
            par = $('elTop').value === 'par';
            draw();
          });
        });
      };
      draw();
    }
  }

  // 4 Engineering & Physics Simulators (1:1 LearnSimulatorsScreen)
  function renderSimulatorsWorkspace(stage) {
    const tabs = ['Logic Gates & Truth Table', 'Waveform Oscilloscope', 'Circuit & LED Breadboard', 'Projectile Kinematics'];
    stage.innerHTML = `
      <div class="ce-chapter-card">
        <div class="ce-chips" role="group" aria-label="Physics and logic simulators">
          ${tabs.map((t, i) => `<button type="button" class="ce-chip ${state.simTab === i ? 'active' : ''}" data-simtab="${i}" aria-pressed="${state.simTab === i}">${t}</button>`).join('')}
        </div>
        <div id="simInner"></div>
      </div>
    `;
    stage.querySelectorAll('[data-simtab]').forEach((b) => {
      b.addEventListener('click', () => { state.simTab = Number(b.dataset.simtab); renderSimulatorsWorkspace(stage); });
    });
    const box = $('simInner');

    if (state.simTab === 0) {
      let a = 1, b = 0, gate = 'AND';
      const evalG = (g, x, y) => g === 'AND' ? x & y : g === 'OR' ? x | y : g === 'NOT' ? (x ? 0 : 1) : g === 'NAND' ? ((x & y) ? 0 : 1) : g === 'NOR' ? ((x | y) ? 0 : 1) : g === 'XOR' ? x ^ y : ((x ^ y) ? 0 : 1);
      const draw = () => {
        const out = evalG(gate, a, b);
        const combos = gate === 'NOT' ? [[0, 0], [1, 0]] : [[0, 0], [0, 1], [1, 0], [1, 1]];
        box.innerHTML = `
          <div class="ce-chips">${['AND', 'OR', 'NOT', 'NAND', 'NOR', 'XOR', 'XNOR'].map((g) => `<button type="button" class="ce-chip ${g === gate ? 'active' : ''}" data-g="${g}">${g}</button>`).join('')}</div>
          <div style="display:flex;align-items:center;justify-content:space-around;padding:14px;border-radius:14px;background:var(--ce-surface-2);margin-bottom:12px;">
            <div style="display:flex;flex-direction:column;gap:8px;">
              <button type="button" class="ce-gate-toggle ${a ? 'high' : ''}" id="btnLgA">A = ${a}</button>
              ${gate !== 'NOT' ? `<button type="button" class="ce-gate-toggle ${b ? 'high' : ''}" id="btnLgB">B = ${b}</button>` : ''}
            </div>
            <div style="padding:12px 20px;border-radius:12px;background:var(--ce-elevated);border:1.5px solid var(--ce-blue);font-weight:800;">${gate}</div>
            <div style="padding:10px 16px;border-radius:12px;background:${out ? 'var(--ce-success)' : 'var(--ce-elevated)'};color:#FFFFFF;font-weight:800;">OUT = ${out}</div>
          </div>
          <div class="ce-note-table-wrap">
            <table class="ce-note-table">
              <thead><tr><th>A</th>${gate !== 'NOT' ? '<th>B</th>' : ''}<th>Output (${gate})</th></tr></thead>
              <tbody>${combos.map(([ca, cb]) => `<tr style="${ca === a && (gate === 'NOT' || cb === b) ? 'background:var(--ce-primary-soft);font-weight:700;' : ''}"><td>${ca}</td>${gate !== 'NOT' ? `<td>${cb}</td>` : ''}<td>${evalG(gate, ca, cb)}</td></tr>`).join('')}</tbody>
            </table>
          </div>
        `;
        box.querySelectorAll('[data-g]').forEach((el) => el.addEventListener('click', () => { gate = el.dataset.g; draw(); }));
        $('btnLgA')?.addEventListener('click', () => { a = a ? 0 : 1; draw(); });
        $('btnLgB')?.addEventListener('click', () => { b = b ? 0 : 1; draw(); });
      };
      draw();
    } else if (state.simTab === 1) {
      let type = 'sine', freq = 2, amp = 3;
      const draw = () => {
        box.innerHTML = `
          <div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(140px,1fr));gap:8px;margin-bottom:10px;">
            <label class="ce-field-label">Waveform
              <select id="oscType" class="ce-select-compact" style="width:100%;min-height:44px;">
                ${['sine', 'square', 'triangle', 'sawtooth'].map((w) => `<option value="${w}" ${type === w ? 'selected' : ''}>${w.toUpperCase()}</option>`).join('')}
              </select>
            </label>
            <label class="ce-field-label">Frequency (${freq} Hz)<input type="range" id="oscF" min="1" max="8" step="0.5" value="${freq}" style="width:100%;" /></label>
            <label class="ce-field-label">Amplitude (${amp} V)<input type="range" id="oscA" min="0.5" max="5" step="0.5" value="${amp}" style="width:100%;" /></label>
          </div>
          <canvas id="oscCvs" width="480" height="190" class="ce-lab-canvas"></canvas>
        `;
        const cvs = $('oscCvs');
        const ctx = cvs.getContext('2d');
        ctx.clearRect(0, 0, 480, 190);
        ctx.strokeStyle = 'rgba(255,255,255,0.14)';
        ctx.beginPath(); ctx.moveTo(0, 95); ctx.lineTo(480, 95); ctx.stroke();
        ctx.strokeStyle = '#27B86A'; ctx.lineWidth = 2.4; ctx.beginPath();
        for (let x = 0; x <= 480; x += 2) {
          const t = (x / 480) * Math.PI * 2 * freq;
          let yv = Math.sin(t);
          if (type === 'square') yv = Math.sin(t) >= 0 ? 1 : -1;
          else if (type === 'triangle') yv = (2 / Math.PI) * Math.asin(Math.sin(t));
          else if (type === 'sawtooth') yv = 2 * ((t / (2 * Math.PI)) - Math.floor(0.5 + t / (2 * Math.PI)));
          const py = 95 - yv * (amp / 5) * 75;
          if (x === 0) ctx.moveTo(x, py); else ctx.lineTo(x, py);
        }
        ctx.stroke();
        $('oscType')?.addEventListener('change', (e) => { type = e.target.value; draw(); });
        $('oscF')?.addEventListener('input', (e) => { freq = parseFloat(e.target.value); draw(); });
        $('oscA')?.addEventListener('input', (e) => { amp = parseFloat(e.target.value); draw(); });
      };
      draw();
    } else if (state.simTab === 2) {
      let v = 9, r = 330, sw = true;
      const vf = 2.0;
      const draw = () => {
        const iMa = sw && v > vf ? ((v - vf) / r) * 1000 : 0;
        const status = !sw ? 'Switch OPEN (0 mA)' : iMa <= 0 ? 'Below LED forward voltage (2.0 V)' : iMa > 30 ? 'OVERCURRENT (> 30 mA): Increase resistor!' : 'SAFE OPERATING CURRENT (5 to 30 mA)';
        box.innerHTML = `
          <div style="display:flex;align-items:center;justify-content:space-around;padding:16px;border-radius:14px;background:var(--ce-surface-2);margin-bottom:12px;flex-wrap:wrap;gap:10px;">
            <div><strong>${v.toFixed(1)} V</strong><div class="ce-sec-sub">DC Supply</div></div>
            <div><strong>${r} Ohm</strong><div class="ce-sec-sub">Series Resistor</div></div>
            <button type="button" class="ce-gate-toggle ${sw ? 'high' : ''}" id="btnLedSw">${sw ? 'SW: CLOSED' : 'SW: OPEN'}</button>
            <div><strong>${iMa.toFixed(1)} mA</strong><div class="ce-sec-sub">${iMa > 30 ? 'Overload' : iMa > 0 ? 'LED Lit' : 'LED Off'}</div></div>
          </div>
          <div style="display:grid;grid-template-columns:1fr 1fr;gap:10px;margin-bottom:8px;">
            <label class="ce-field-label">Voltage (${v} V)<input id="rngLedV" type="range" min="1.5" max="15" step="0.5" value="${v}" style="width:100%;" /></label>
            <label class="ce-field-label">Resistor (${r} Ohm)<input id="rngLedR" type="range" min="100" max="1000" step="10" value="${r}" style="width:100%;" /></label>
          </div>
          <div style="font-weight:700;color:${iMa > 30 ? 'var(--ce-primary-ink)' : 'var(--ce-success)'};">${status}</div>
        `;
        $('btnLedSw')?.addEventListener('click', () => { sw = !sw; draw(); });
        $('rngLedV')?.addEventListener('input', (e) => { v = parseFloat(e.target.value); draw(); });
        $('rngLedR')?.addEventListener('input', (e) => { r = parseInt(e.target.value, 10); draw(); });
      };
      draw();
    } else {
      let v0 = 25, deg = 45, g = 9.81;
      const draw = () => {
        const rad = (deg * Math.PI) / 180;
        const tFlight = (2 * v0 * Math.sin(rad)) / g;
        const range = (v0 * v0 * Math.sin(2 * rad)) / g;
        const hMax = (v0 * v0 * Math.sin(rad) ** 2) / (2 * g);
        box.innerHTML = `
          <div style="font-size:13px;margin-bottom:8px;">Flight time = <code>${tFlight.toFixed(2)} s</code> · Max height = <code>${hMax.toFixed(2)} m</code> · Range = <code>${range.toFixed(2)} m</code></div>
          <canvas id="projCvs" width="480" height="185" class="ce-lab-canvas" style="margin-bottom:10px;"></canvas>
          <div style="display:grid;grid-template-columns:1fr 1fr;gap:10px;">
            <label class="ce-field-label">Launch Speed (${v0} m/s)<input id="rngPv" type="range" min="5" max="50" value="${v0}" style="width:100%;" /></label>
            <label class="ce-field-label">Launch Angle (${deg} deg)<input id="rngPa" type="range" min="10" max="85" value="${deg}" style="width:100%;" /></label>
          </div>
        `;
        const cvs = $('projCvs');
        const ctx = cvs.getContext('2d');
        ctx.clearRect(0, 0, 480, 185);
        ctx.strokeStyle = 'rgba(255,255,255,0.16)';
        ctx.beginPath(); ctx.moveTo(24, 165); ctx.lineTo(460, 165); ctx.stroke();
        ctx.strokeStyle = '#58A9F2'; ctx.lineWidth = 2.6; ctx.beginPath();
        const maxR = Math.max(40, range * 1.1), maxH = Math.max(20, hMax * 1.25);
        for (let s = 0; s <= 50; s++) {
          const ts = (tFlight * s) / 50;
          const x = v0 * Math.cos(rad) * ts;
          const y = Math.max(0, v0 * Math.sin(rad) * ts - 0.5 * g * ts * ts);
          const px = 24 + (x / maxR) * 426;
          const py = 165 - (y / maxH) * 140;
          if (s === 0) ctx.moveTo(px, py); else ctx.lineTo(px, py);
        }
        ctx.stroke();
        $('rngPv')?.addEventListener('input', (e) => { v0 = parseFloat(e.target.value); draw(); });
        $('rngPa')?.addEventListener('input', (e) => { deg = parseFloat(e.target.value); draw(); });
      };
      draw();
    }
  }

  // 4 CodeLab & CLI Studio Workspaces (1:1 LearnCodeLabStudioScreen)
  function renderCodeLabWorkspace(stage) {
    const tabs = ['Pseudocode Tracer', 'C Stdout Predictor', 'Linux CLI Sandbox', '8-Bit Binary & Big-O'];
    stage.innerHTML = `
      <div class="ce-chapter-card">
        <div class="ce-chips" role="group" aria-label="CodeLab tools">
          ${tabs.map((t, i) => `<button type="button" class="ce-chip ${state.codeLabTab === i ? 'active' : ''}" data-clab="${i}" aria-pressed="${state.codeLabTab === i}">${t}</button>`).join('')}
        </div>
        <div id="codeLabInner"></div>
      </div>
    `;
    stage.querySelectorAll('[data-clab]').forEach((b) => {
      b.addEventListener('click', () => { state.codeLabTab = Number(b.dataset.clab); renderCodeLabWorkspace(stage); });
    });
    const box = $('codeLabInner');

    if (state.codeLabTab === 0) {
      const defaultSrc = 'SET total = 0\nSET x = 4\nSET total = total + x * 3\nPRINT total';
      box.innerHTML = `
        <label for="inpPseudo" class="ce-field-label">Pseudocode (supports SET var = expr and PRINT var)</label>
        <textarea id="inpPseudo" class="ce-textarea ce-mono" rows="4">${defaultSrc}</textarea>
        <button type="button" class="ce-btn-primary ce-btn-compact" id="btnRunPseudo" style="margin-top:8px;">Trace Execution</button>
        <div id="pseudoTraceOut" style="margin-top:10px;"></div>
      `;
      const run = () => {
        const vars = {};
        const rows = [];
        const lines = ($('inpPseudo').value || '').split('\n');
        lines.forEach((ln, idx) => {
          const line = ln.trim();
          if (!line) return;
          const m = line.match(/^SET\s+([A-Za-z_]\w*)\s*=\s*(.+)$/i);
          if (m) {
            let expr = m[2];
            Object.entries(vars).forEach(([k, v]) => { expr = expr.replace(new RegExp(`\\b${k}\\b`, 'g'), String(v)); });
            let val = 0;
            if (/^[0-9+\-*/().\s]+$/.test(expr)) {
              try { val = Function(`"use strict"; return (${expr})`)(); } catch (_) { val = 0; }
            }
            vars[m[1]] = val;
            rows.push({ step: `L${idx + 1}`, code: line, state: JSON.stringify(vars) });
          } else if (/^PRINT\s+/i.test(line)) {
            const k = line.replace(/^PRINT\s+/i, '').trim();
            rows.push({ step: `L${idx + 1}`, code: line, state: `STDOUT -> ${k in vars ? vars[k] : k}` });
          }
        });
        $('pseudoTraceOut').innerHTML = `
          <div class="ce-note-table-wrap">
            <table class="ce-note-table">
              <thead><tr><th>Line</th><th>Instruction</th><th>Variable State / Output</th></tr></thead>
              <tbody>${rows.map((r) => `<tr><td><code>${esc(r.step)}</code></td><td><code>${esc(r.code)}</code></td><td><code>${esc(r.state)}</code></td></tr>`).join('')}</tbody>
            </table>
          </div>
        `;
      };
      $('btnRunPseudo')?.addEventListener('click', run);
      run();
    } else if (state.codeLabTab === 1) {
      const tasks = [
        { code: 'int a = 5, b = 3;\nint c = a * 2 + b;\nprintf("%d", c);', ans: '13', hint: '5 * 2 = 10, plus 3 = 13.' },
        { code: 'int sum = 0;\nfor (int i = 1; i <= 4; i++) sum += i;\nprintf("%d", sum);', ans: '10', hint: '1 + 2 + 3 + 4 = 10.' },
        { code: 'int arr[3] = {4, 8, 12};\nint *p = arr + 1;\nprintf("%d", *p + 2);', ans: '10', hint: '*(arr + 1) is 8, plus 2 = 10.' },
      ];
      let idx = 0;
      const draw = () => {
        const t = tasks[idx];
        box.innerHTML = `
          <div style="font-size:12.5px;font-weight:700;margin-bottom:6px;">Challenge ${idx + 1} of ${tasks.length}</div>
          <pre class="ce-code-pre"><code>${esc(t.code)}</code></pre>
          <div style="display:flex;gap:8px;">
            <label for="inpCOut" class="ce-sr-only">Predicted stdout</label>
            <input id="inpCOut" class="ce-search-field" placeholder="Predict exact stdout..." style="flex:1;" />
            <button type="button" class="ce-btn-primary" id="btnVerifyC">Verify</button>
          </div>
          <div id="cFeedback" style="margin-top:8px;font-size:13px;"></div>
        `;
        $('btnVerifyC')?.addEventListener('click', () => {
          const v = ($('inpCOut').value || '').trim();
          if (v === t.ans) {
            $('cFeedback').innerHTML = `<strong style="color:var(--ce-success);">Correct! Output is ${esc(t.ans)}.</strong>`;
            setTimeout(() => { idx = (idx + 1) % tasks.length; draw(); }, 950);
          } else {
            $('cFeedback').innerHTML = `<span style="color:var(--ce-primary-ink);">Not quite. Hint: ${esc(t.hint)}</span>`;
          }
        });
      };
      draw();
    } else if (state.codeLabTab === 2) {
      const files = ['README.md', 'main.c', 'course.btx'];
      const log = ['CloudeX Linux CLI Sandbox (type "help" for commands)'];
      const draw = () => {
        box.innerHTML = `
          <pre class="ce-code-pre" style="min-height:130px;max-height:200px;">${esc(log.join('\n'))}</pre>
          <form id="frmCli" style="display:flex;gap:8px;">
            <label for="inpCli" class="ce-sr-only">Terminal command</label>
            <input id="inpCli" class="ce-search-field ce-mono" placeholder="ls, pwd, cat README.md, touch notes.txt, clear..." style="flex:1;" />
            <button type="submit" class="ce-btn-primary">Run</button>
          </form>
        `;
        $('frmCli')?.addEventListener('submit', (e) => {
          e.preventDefault();
          const cmd = ($('inpCli').value || '').trim();
          if (!cmd) return;
          log.push(`$ ${cmd}`);
          const [op, arg] = cmd.split(/\s+/);
          if (op === 'help') log.push('Commands: help, ls, pwd, echo <txt>, touch <file>, cat <file>, clear');
          else if (op === 'ls') log.push(files.join('  '));
          else if (op === 'pwd') log.push('/home/student/cloudearn');
          else if (op === 'echo') log.push(cmd.slice(5));
          else if (op === 'touch' && arg) { if (!files.includes(arg)) files.push(arg); log.push(`Created ${arg}`); }
          else if (op === 'cat') log.push(arg === 'README.md' ? 'Cloudearn Engineering Sandbox · BTX v1.0' : `File: ${arg || '(none)'}`);
          else if (op === 'clear') log.length = 0;
          else log.push(`${op}: command not recognized (try "help")`);
          draw();
          $('inpCli')?.focus();
        });
      };
      draw();
    } else {
      const bits = [0, 0, 1, 0, 1, 0, 1, 0];
      const draw = () => {
        const dec = parseInt(bits.join(''), 2);
        box.innerHTML = `
          <div style="font-size:13px;margin-bottom:8px;">Toggle bits (MSB -> LSB): Decimal = <code>${dec}</code> · Hex = <code>0x${dec.toString(16).toUpperCase().padStart(2, '0')}</code></div>
          <div style="display:flex;gap:6px;flex-wrap:wrap;">
            ${bits.map((b, i) => `<button type="button" class="ce-gate-toggle ${b ? 'high' : ''}" data-bit="${i}">${b}<div style="font-size:10px;opacity:0.8;">2^${7 - i}</div></button>`).join('')}
          </div>
        `;
        box.querySelectorAll('[data-bit]').forEach((el) => {
          el.addEventListener('click', () => { const i = Number(el.dataset.bit); bits[i] = bits[i] ? 0 : 1; draw(); });
        });
      };
      draw();
    }
  }

  // TAB 4: BTX v1.0 STUDIO & OFFICIAL BTX CREATOR PROMPT v7.3.3
  function autoHealAndInspectBtxCourse(rawCourseObj, fileName = 'course.json') {
    const warnings = [];
    const errors = [];
    if (!rawCourseObj || typeof rawCourseObj !== 'object') {
      return { valid: false, errors: ['Root payload must be a JSON object.'], warnings, course: null };
    }
    const course = JSON.parse(JSON.stringify(rawCourseObj.course || rawCourseObj));
    if (!course.id) {
      course.id = String(course.courseCode || course.code || fileName.replace(/\.(btx|zip|json)$/i, ''))
        .trim()
        .toLowerCase()
        .replace(/[^a-z0-9_-]/g, '_') || `btx_${Date.now()}`;
      warnings.push(`Auto-assigned missing course id "${course.id}".`);
    }
    if (!course.title) {
      errors.push('Missing course "title" field.');
    }
    if (!Array.isArray(course.chapters) || course.chapters.length === 0) {
      errors.push('Course must contain a non-empty "chapters" array.');
    }

    let qTotal = 0;
    let roundPools = 0;
    const seenQIds = new Set();

    (course.chapters || []).forEach((ch, cIdx) => {
      if (!ch.id) ch.id = `${course.id}_ch${cIdx + 1}`;
      if (ch.cheatsheet && !Array.isArray(ch.cheatsheet)) {
        ch.cheatsheet = [ch.cheatsheet];
        warnings.push(`Chapter ${cIdx + 1}: auto-converted object cheatsheet into BTX v1.0 array.`);
      }
      for (const pool of collectAllChapterAssessments(ch)) {
        if (pool.roundNumber) roundPools++;
        (pool.questions || []).forEach((q, qIdx) => {
          qTotal++;
          if (!q.id || seenQIds.has(q.id)) {
            q.id = `${ch.id}_q_${qTotal}_${qIdx + 1}`;
          }
          seenQIds.add(q.id);
          const opts = q.options || q.choices || [];
          if (typeof q.correctOptionIndex === 'string' && /^[A-Da-d]$/.test(q.correctOptionIndex.trim())) {
            q.correctOptionIndex = q.correctOptionIndex.trim().toUpperCase().charCodeAt(0) - 65;
            warnings.push(`Auto-converted letter answer index on ${q.id} to 0-based integer.`);
          } else if (typeof q.correctOptionIndex === 'number' && opts.length > 0 && q.correctOptionIndex === opts.length) {
            q.correctOptionIndex = q.correctOptionIndex - 1;
            warnings.push(`Auto-healed 1-based correctOptionIndex on ${q.id}.`);
          }
        });
      }
    });

    return {
      valid: errors.length === 0,
      errors,
      warnings,
      course,
      stats: {
        chapters: (course.chapters || []).length,
        questions: qTotal,
        roundPools,
      },
    };
  }

  async function inspectUploadedBtxFile(file) {
    const reportEl = $('btxInspectionReport');
    reportEl.innerHTML = `<div class="ce-state-box"><h3 class="ce-state-title">Inspecting ${esc(file.name)}...</h3></div>`;
    try {
      let courseObj = null;
      if (/\.json$/i.test(file.name)) {
        const text = await file.text();
        courseObj = JSON.parse(text.replace(/^```json\s*/i, '').replace(/```\s*$/, ''));
      } else {
        if (!window.JSZip) throw new Error('JSZip library is still loading. Try again in a moment.');
        const zip = await window.JSZip.loadAsync(await file.arrayBuffer());
        const forbidden = Object.keys(zip.files).filter((n) => /\.(exe|dll|bat|cmd|sh|msi|apk)$/i.test(n));
        if (forbidden.length > 0) {
          throw new Error(`Security rejection: forbidden executable in archive (${forbidden.join(', ')}).`);
        }
        const courseEntry =
          zip.file('course.json') ||
          Object.values(zip.files).find((f) => !f.dir && /course\.json$/i.test(f.name)) ||
          Object.values(zip.files).find((f) => !f.dir && /\.json$/i.test(f.name) && !/manifest\.json$/i.test(f.name));
        if (!courseEntry) throw new Error('Archive does not contain course.json.');
        courseObj = JSON.parse(await courseEntry.async('string'));
      }
      presentBtxInspectionResult(autoHealAndInspectBtxCourse(courseObj, file.name));
    } catch (err) {
      reportEl.innerHTML = `<div class="ce-state-box"><h3 class="ce-state-title">Validation Failed</h3><p class="ce-state-desc">${esc(err.message)}</p></div>`;
    }
  }

  function presentBtxInspectionResult(res) {
    const reportEl = $('btxInspectionReport');
    state.pendingBtxCandidate = res.valid ? res.course : null;
    if (!res.valid) {
      reportEl.innerHTML = `
        <div class="ce-chapter-card" style="border-color:var(--ce-primary);">
          <strong style="color:var(--ce-primary-ink);">BTX Validation Errors (${res.errors.length})</strong>
          <ul class="ce-note-list">${res.errors.map((e) => `<li>${esc(e)}</li>`).join('')}</ul>
        </div>
      `;
      return;
    }
    reportEl.innerHTML = `
      <div class="ce-chapter-card" style="border-color:var(--ce-success);">
        <div class="ce-eyebrow-status" style="color:var(--ce-success);">VALID BTX v1.0 PACKAGE</div>
        <h3 style="margin:2px 0 6px;">${esc(txt(res.course.title))} (${esc(res.course.courseCode || res.course.id)})</h3>
        <div class="ce-sec-sub">${res.stats.chapters} Chapters · ${res.stats.questions} Questions · ${res.stats.roundPools} Round Pools</div>
        ${res.warnings.length ? `<ul class="ce-note-list" style="font-size:12px;color:var(--ce-text-2);">${res.warnings.slice(0, 5).map((w) => `<li>${esc(w)}</li>`).join('')}</ul>` : ''}
        <div class="ce-dialog-actions">
          <button type="button" class="ce-btn-primary" id="btnConfirmBtxImport">Import Into Cloudearn</button>
        </div>
      </div>
    `;
    $('btnConfirmBtxImport')?.addEventListener('click', () => {
      const c = state.pendingBtxCandidate;
      if (!c) return;
      state.customCourses = [c, ...state.customCourses.filter((x) => x.id !== c.id)];
      saveJson(CUSTOM_COURSES_KEY, state.customCourses);
      const enriched = { ...c, _isCustomBtx: true, _rawTitle: c.title || c.id };
      state.courses = [enriched, ...state.courses.filter((x) => x.id !== c.id)];
      state.selectedEnrolledId = enriched.id;
      closeDialog('btxImportDialog');
      api.showToast(`Imported "${txt(c.title)}" into Cloudearn!`);
      openCourseDetail(enriched);
    });
  }

  async function exportCourseAsBtx(course) {
    if (!course) return;
    try {
      const cleanCourse = { ...course };
      delete cleanCourse._rawTitle;
      delete cleanCourse._isCustomBtx;
      const manifest = {
        format: 'BTX',
        formatVersion: '1.0',
        packageId: cleanCourse.id,
        courseCode: cleanCourse.courseCode || cleanCourse.code || cleanCourse.id,
        exportedAt: new Date().toISOString(),
        generator: 'Cloudearn Web BTX Studio v1.0',
      };
      let blob;
      let ext = 'btx';
      if (window.JSZip) {
        const zip = new window.JSZip();
        zip.file('manifest.json', JSON.stringify(manifest, null, 2));
        zip.file('course.json', JSON.stringify(cleanCourse, null, 2));
        blob = await zip.generateAsync({ type: 'blob', compression: 'DEFLATE' });
      } else {
        blob = new Blob([JSON.stringify(cleanCourse, null, 2)], { type: 'application/json' });
        ext = 'json';
      }
      const url = URL.createObjectURL(blob);
      const a = document.createElement('a');
      a.href = url;
      a.download = `${(cleanCourse.courseCode || cleanCourse.id || 'course').toLowerCase()}.${ext}`;
      document.body.appendChild(a);
      a.click();
      a.remove();
      URL.revokeObjectURL(url);
      api.showToast(`Exported ${a.download}`);
    } catch (err) {
      api.showToast(`Export failed: ${err.message}`, 'error');
    }
  }

  function renderBtxStudio() {
    const box = $('btxStudioBody');
    if (!box) return;
    box.innerHTML = `
      <div class="ce-daily-hero">
        <div class="ce-daily-copy">
          <div class="ce-eyebrow-status">UNIVERSAL AI WORKFLOW (BTX v1.0 + PROMPT v7.3.3)</div>
          <h3 class="ce-daily-title">Turn Any Lecture PDF or Slides Into a 5-Round Course</h3>
          <p class="ce-daily-sub">1. Copy Official BTX Creator Prompt v7.3.3. 2. Paste it with your lecture PDF into ChatGPT, Gemini, Claude, or NotebookLM. 3. Import the generated .btx, .zip, or course.json here with zero manual conversion.</p>
        </div>
        <div style="display:flex;gap:8px;flex-wrap:wrap;">
          <button type="button" class="ce-btn-secondary" id="btnBtxCardPrompt">View &amp; Copy Prompt v7.3.3</button>
          <button type="button" class="ce-btn-primary" id="btnBtxCardImport">Import Package</button>
        </div>
      </div>

      <div class="ce-sec-head">
        <h3 class="ce-sec-title">Installed BTX Packages (${state.courses.length})</h3>
      </div>
      ${state.courses.map((c) => {
        const qCount = collectQuestions(c.id).length;
        return `
          <div class="ce-chapter-card" style="display:flex;align-items:center;justify-content:space-between;gap:12px;flex-wrap:wrap;">
            <div>
              <div style="display:flex;gap:8px;align-items:center;">
                <span class="ce-code-badge">${esc(c.courseCode || c.code || c.id)}</span>
                <span style="font-size:11.5px;color:var(--ce-muted);">${c._isCustomBtx ? 'Local Imported BTX' : 'Cloud Catalog BTX'}</span>
              </div>
              <strong style="display:block;font-size:15.5px;margin-top:4px;">${esc(txt(c._rawTitle))}</strong>
              <div class="ce-sec-sub">${(c.chapters || []).length} Chapters · ${qCount} Questions</div>
            </div>
            <div style="display:flex;gap:8px;flex-wrap:wrap;">
              <button type="button" class="ce-btn-secondary ce-btn-compact" data-btx-open="${esc(c.id)}">Open Path</button>
              <button type="button" class="ce-btn-secondary ce-btn-compact" data-btx-export="${esc(c.id)}">Export .btx</button>
              ${c._isCustomBtx ? `<button type="button" class="ce-btn-secondary ce-btn-compact ce-btn-danger-text" data-btx-del="${esc(c.id)}">Remove</button>` : ''}
            </div>
          </div>
        `;
      }).join('') || `<div class="ce-state-box"><h3 class="ce-state-title">No BTX packages loaded yet</h3></div>`}
    `;

    $('btnBtxCardPrompt')?.addEventListener('click', openBtxPromptModal);
    $('btnBtxCardImport')?.addEventListener('click', () => openDialog('btxImportDialog'));
    box.querySelectorAll('[data-btx-open]').forEach((b) => {
      b.addEventListener('click', () => openCourseDetail(state.courses.find((c) => c.id === b.dataset.btxOpen)));
    });
    box.querySelectorAll('[data-btx-export]').forEach((b) => {
      b.addEventListener('click', () => exportCourseAsBtx(state.courses.find((c) => c.id === b.dataset.btxExport)));
    });
    box.querySelectorAll('[data-btx-del]').forEach((b) => {
      b.addEventListener('click', () => {
        const id = b.dataset.btxDel;
        state.customCourses = state.customCourses.filter((x) => x.id !== id);
        saveJson(CUSTOM_COURSES_KEY, state.customCourses);
        state.courses = state.courses.filter((x) => x.id !== id);
        renderAll();
      });
    });
  }

  async function openBtxPromptModal() {
    openDialog('btxPromptDialog');
    if (!state.promptCacheTxt) {
      try {
        const res = await fetch('./btx_creator_latest.txt');
        if (res.ok) state.promptCacheTxt = await res.text();
      } catch (_) {}
    }
    if (state.promptCacheTxt) {
      $('txtBtxPromptFull').value = state.promptCacheTxt;
    } else {
      $('txtBtxPromptFull').value = 'Could not load btx_creator_latest.txt. Check your connection and try again.';
    }
  }

  // TAB 5: PROFILE, CLOUD MASTERY SYNC, STUDY GROUPS & LEADERBOARD
  async function syncCloudMasteryQuietly(showNotice = false) {
    const s = api.getSession();
    if (!s?.idToken && !s?.cloudexId) {
      if (showNotice) openAuthModalUI();
      return;
    }
    try {
      const completedQuizIds = Object.entries(state.stats.bestScores || {})
        .filter(([, sc]) => sc >= 70)
        .map(([k]) => k);
      const remote = await api.syncLearnMastery({
        xp: state.stats.xp || 0,
        streakDays: state.stats.streak || 1,
        lastStudyDate: state.stats.lastStudyDate || '',
        completedQuizIds,
        sm2Cards: state.sm2Cards,
      }, s);
      if (remote) {
        state.stats.xp = Math.max(state.stats.xp || 0, Number(remote.xp || 0));
        state.stats.streak = Math.max(state.stats.streak || 1, Number(remote.streakDays || 1));
        saveJson(STATS_KEY, state.stats);
        if (showNotice) api.showToast('Cloud mastery synced with CloudeX Account!');
        renderAll();
      }
    } catch (err) {
      if (showNotice) api.showToast(`Sync failed: ${err.message}`, 'error');
    }
  }

  function renderProfileView() {
    const s = api.getSession();
    const lvl = Math.floor((state.stats.xp || 0) / 250) + 1;
    const rank = lvl >= 10 ? 'MASTER SCHOLAR' : lvl >= 5 ? 'SENIOR LEARNER' : lvl >= 3 ? 'ACTIVE LEARNER' : 'BEGINNER';
    const acc = state.stats.totalQ > 0 ? Math.round((state.stats.correct / state.stats.totalQ) * 100) : 0;
    const name = s?.displayName || s?.username || 'Student';
    const handle = s ? `@${s.username || s.cloudexId} · Cloud Synced` : '@student · Local session (Sign in to sync across devices)';

    $('profLevelBadge').textContent = `LEVEL ${lvl} · ${rank}`;
    $('profName').textContent = name;
    $('profHandle').textContent = handle;
    $('profSummary').textContent = `${state.stats.xp || 0} XP · ${state.stats.streak || 1}d Streak · ${state.stats.quizzes || 0} Quizzes · ${acc}% Accuracy`;

    $('railAccountLabel').textContent = s ? (s.displayName || `@${s.username}`) : 'Sign in to sync';
    $('railSyncDot')?.classList.toggle('online', Boolean(s));

    const langNames = { en: 'English', ms: 'Bahasa Melayu', bilingual: 'EN + MS' };
    $('btnProfLang').textContent = langNames[state.lang] || 'English';
    $('btnSubjLang').textContent = state.lang === 'bilingual' ? 'EN+MS' : state.lang.toUpperCase();
    $('railLangLabel').textContent = state.lang === 'bilingual' ? 'EN+MS' : state.lang.toUpperCase();
    $('profMistakesInfo').textContent = `${state.mistakes.length} saved mistake${state.mistakes.length === 1 ? '' : 's'}`;

    const av = localStorage.getItem(AVATAR_KEY);
    if (av) {
      $('profAvatarImg').src = av;
      $('profAvatarImg').hidden = false;
      $('profAvatarFallback').style.display = 'none';
    }

    // Subject Mastery Breakdown
    const analyticsBox = $('profAnalyticsBody');
    const lvlPct = Math.round((((state.stats.xp || 0) % 250) / 250) * 100);
    const goal = Number(localStorage.getItem('cdx_learn_xp_goal') || 100);
    analyticsBox.innerHTML = `
      <div>
        <div style="display:flex;justify-content:space-between;font-size:13px;margin-bottom:4px;">
          <span>Level ${lvl} Progress (Daily Goal: ${goal} XP)</span>
          <strong>${(state.stats.xp || 0) % 250} / 250 XP</strong>
        </div>
        <div class="ce-prog-track"><div class="ce-prog-fill" style="width:${lvlPct}%;background:var(--ce-primary);"></div></div>
      </div>
      <div>
        <div style="display:flex;justify-content:space-between;font-size:13px;margin-bottom:4px;">
          <span>Overall Quiz Accuracy</span>
          <strong>${acc}% (${state.stats.correct || 0}/${state.stats.totalQ || 0})</strong>
        </div>
        <div class="ce-prog-track"><div class="ce-prog-fill" style="width:${acc}%;background:var(--ce-success);"></div></div>
      </div>
      ${state.courses.map((c) => {
        const p = computeCourseProgressPct(c);
        return `
          <div>
            <div style="display:flex;justify-content:space-between;font-size:12.5px;margin-bottom:3px;">
              <span>${esc(c.courseCode || c.code || c.id)} · ${esc(txt(c._rawTitle))}</span>
              <strong>${p}%</strong>
            </div>
            <div class="ce-prog-track"><div class="ce-prog-fill" style="width:${p}%;background:${catColorForCourse(c)};"></div></div>
          </div>
        `;
      }).join('')}
    `;

    renderCommunityPanels();
  }

  async function refreshStudyGroups() {
    state.loadingGroups = true;
    renderCommunityPanels();
    state.studyGroups = await api.listLearnStudyGroups(api.getSession());
    state.loadingGroups = false;
    renderCommunityPanels();
  }

  function renderCommunityPanels() {
    const gBox = $('studyGroupsBody');
    const lBox = $('leaderboardBody');
    if (gBox) {
      gBox.innerHTML = `
        <div style="display:flex;gap:8px;flex-wrap:wrap;margin-bottom:12px;">
          <button type="button" class="ce-btn-primary ce-btn-compact" id="btnCreateGroup">Create Study Group</button>
          <button type="button" class="ce-btn-secondary ce-btn-compact" id="btnJoinGroupByCode">Join With Code</button>
          <button type="button" class="ce-btn-secondary ce-btn-compact" id="btnRefreshGroups">Refresh</button>
        </div>
        ${state.loadingGroups
          ? `<div class="ce-sec-sub">Loading live study groups...</div>`
          : state.studyGroups.length
            ? state.studyGroups.map((g) => `
                <div style="padding:10px 0;border-top:1px solid var(--ce-border);display:flex;justify-content:space-between;align-items:center;gap:8px;">
                  <div>
                    <strong>${esc(g.name)}</strong>
                    <div class="ce-sec-sub">${esc(g.subjectTitle || 'General Study')} · Code: <code>${esc(g.joinCode || g.id)}</code> · ${(g.members || []).length || 1} member(s)</div>
                  </div>
                </div>
              `).join('')
            : `<div class="ce-sec-sub">No active study groups yet. Sign in with your CloudeX account to create a room and share its join code with classmates.</div>`}
      `;
      $('btnRefreshGroups')?.addEventListener('click', refreshStudyGroups);
      $('btnJoinGroupByCode')?.addEventListener('click', () => openDialog('joinCodeDialog'));
      $('btnCreateGroup')?.addEventListener('click', async () => {
        const s = api.getSession();
        if (!s) return openAuthModalUI();
        const name = window.prompt('Study Group Name (e.g. IMQ11103 Calculus Group):');
        if (!name || !name.trim()) return;
        try {
          await api.createLearnStudyGroup({
            name: name.trim(),
            subjectTitle: txt(state.courses[0]?._rawTitle, 'en') || 'Engineering',
            description: 'Collaborative Cloudearn study room',
          }, s);
          api.showToast('Study group created!');
          refreshStudyGroups();
        } catch (err) {
          api.showToast(err.message, 'error');
        }
      });
    }

    if (lBox) {
      const s = api.getSession();
      const myName = s?.displayName || s?.username || 'You (Local Session)';
      lBox.innerHTML = `
        <div style="padding:10px 12px;border-radius:12px;background:var(--ce-surface-2);border:1px solid var(--ce-border);display:flex;justify-content:space-between;align-items:center;">
          <div>
            <strong>#1 · ${esc(myName)}</strong>
            <div class="ce-sec-sub">${state.stats.quizzes || 0} quizzes completed · ${state.stats.streak || 1}d streak</div>
          </div>
          <strong style="color:var(--ce-warning);">${state.stats.xp || 0} XP</strong>
        </div>
        <div class="ce-sec-sub" style="margin-top:8px;">Sign in with your CloudeX Account and join a Study Group to compare verified group rankings.</div>
      `;
    }
  }

  function openAuthModalUI() {
    const s = api.getSession();
    const body = $('authDialogBody');
    if (s) {
      body.innerHTML = `
        <div class="ce-chapter-card">
          <div class="ce-eyebrow-status" style="color:var(--ce-success);">SIGNED IN</div>
          <strong style="font-size:16px;">${esc(s.displayName || s.username)}</strong>
          <div class="ce-sec-sub">${esc(s.email || s.cloudexId || '')}${s.repoId ? ` · HF Dataset: ${esc(s.repoId)}` : ''}</div>
        </div>
        <div class="ce-dialog-actions">
          <button type="button" class="ce-btn-secondary" id="btnAuthSyncNow">Sync Mastery Now</button>
          <button type="button" class="ce-btn-secondary ce-btn-danger-text" id="btnAuthSignOut">Sign Out</button>
        </div>
      `;
      $('btnAuthSyncNow')?.addEventListener('click', () => syncCloudMasteryQuietly(true));
      $('btnAuthSignOut')?.addEventListener('click', () => {
        api.logout();
        closeDialog('authDialog');
        api.showToast('Signed out of CloudeX Account.');
        renderAll();
      });
    } else {
      body.innerHTML = `
        <form id="formCloudeXLogin" class="ce-form-stack">
          <label for="inpAuthEmail" class="ce-field-label">CloudeX Email</label>
          <input id="inpAuthEmail" type="email" class="ce-search-field" placeholder="you@example.com" autocomplete="email" required />
          <label for="inpAuthPass" class="ce-field-label">Password</label>
          <input id="inpAuthPass" type="password" class="ce-search-field" placeholder="Enter your CloudeX password" autocomplete="current-password" required />
          <div id="authErrMsg" class="ce-form-msg" style="color:var(--ce-primary-ink);" aria-live="polite"></div>
          <button type="submit" class="ce-btn-primary" id="btnSubmitLogin">Sign In &amp; Sync</button>
        </form>
      `;
      $('formCloudeXLogin')?.addEventListener('submit', async (e) => {
        e.preventDefault();
        const btn = $('btnSubmitLogin');
        btn.disabled = true;
        $('authErrMsg').textContent = 'Signing in...';
        try {
          await api.signInWithEmail($('inpAuthEmail').value, $('inpAuthPass').value);
          closeDialog('authDialog');
          api.showToast('Signed in! Syncing your CloudeX Learn progress...');
          await syncCloudMasteryQuietly(false);
          renderAll();
        } catch (err) {
          $('authErrMsg').textContent = err.message || 'Sign in failed.';
          btn.disabled = false;
        }
      });
    }
    openDialog('authDialog');
  }

  // Global Search (Ctrl+K & OpenSearch ?q=...)
  function openGlobalSearch(initialQuery = '') {
    openDialog('globalSearchDialog');
    const inp = $('inpGlobalSearchModal');
    inp.value = initialQuery;
    renderGlobalSearchResults(initialQuery);
    inp.focus();
  }

  function renderGlobalSearchResults(rawQ) {
    const q = String(rawQ || '').trim().toLowerCase();
    const box = $('globalSearchResults');
    const hits = [];

    for (const c of state.courses) {
      const code = c.courseCode || c.code || c.id;
      const cTitle = txt(c._rawTitle);
      if (!q || `${code} ${cTitle}`.toLowerCase().includes(q)) {
        hits.push({
          kind: 'SUBJECT',
          title: `${code} · ${cTitle}`,
          sub: `${(c.chapters || []).length} chapters`,
          act: () => openCourseDetail(c),
        });
      }
      (c.chapters || []).forEach((ch, chIdx) => {
        const chNum = displayChapterNum(ch, chIdx);
        resolveSubtopics(ch, chNum).forEach((s) => {
          if (q && `${s.code} ${s.title}`.toLowerCase().includes(q)) {
            hits.push({
              kind: 'SUBTOPIC',
              title: `${s.code} ${s.title}`,
              sub: `${code} · Chapter ${chNum}`,
              act: () => {
                openCourseDetail(c);
                openSubtopicTopicDialog(c, ch, chIdx, s.code);
              },
            });
          }
        });
      });
      if (hits.length >= 24) break;
    }

    if (!hits.length) {
      box.innerHTML = `<div class="ce-sec-sub">No subjects or subtopics matched "${esc(rawQ)}".</div>`;
      return;
    }

    box.innerHTML = hits.slice(0, 20).map((h, i) => `
      <button type="button" class="ce-option-btn" data-gsearch-hit="${i}" style="margin:0;">
        <span class="ce-code-badge">${esc(h.kind)}</span>
        <span style="flex:1;min-width:0;">
          <strong style="display:block;">${esc(h.title)}</strong>
          <span class="ce-sec-sub">${esc(h.sub)}</span>
        </span>
      </button>
    `).join('');

    box.querySelectorAll('[data-gsearch-hit]').forEach((b) => {
      b.addEventListener('click', () => {
        const h = hits[Number(b.dataset.gsearchHit)];
        closeDialog('globalSearchDialog');
        h?.act();
      });
    });
  }

  async function openSharedQuizCode(rawInput) {
    const code = String(rawInput || '').trim();
    if (!code) return;
    // 1. Match course code directly
    const matchedCourse = state.courses.find(
      (c) => String(c.courseCode || c.code || c.id).toLowerCase() === code.toLowerCase()
    );
    if (matchedCourse) {
      closeDialog('joinCodeDialog');
      openCourseDetail(matchedCourse);
      return;
    }
    // 2. Match Study Group code
    if (/^grp[-_]/i.test(code) && api.getSession()) {
      try {
        await api.joinLearnStudyGroup(code, api.getSession());
        closeDialog('joinCodeDialog');
        api.showToast(`Joined study group ${code}!`);
        switchView('profile');
        refreshStudyGroups();
        return;
      } catch (_) {}
    }
    // 3. Fetch shared quiz from Worker (/api/learn/share-quiz)
    try {
      const data = await api.fetchSharedLearnQuiz(code);
      closeDialog('joinCodeDialog');
      const sharedQ = data.quiz || data.share || data;
      const qs = sharedQ.questions || [];
      if (!qs.length) throw new Error('Shared quiz contains no questions.');
      startQuizSession({
        id: `shared_${code}`,
        title: txt(sharedQ.title) || `Shared Quiz (${code})`,
        items: qs.map((q) => ({ course: null, chapter: null, q })),
        mode: 'shared_quiz',
      });
    } catch (err) {
      const msg = $('joinCodeFeedback');
      if (msg) msg.textContent = err.message;
      else api.showToast(err.message, 'error');
    }
  }

  function initCalculator() {
    const keys = ['7', '8', '9', '/', '4', '5', '6', '*', '1', '2', '3', '-', '0', '.', '=', '+', 'sin(', 'cos(', 'sqrt(', 'C'];
    $('calcKeys').innerHTML = keys.map((k) => `<button type="button" class="ce-btn-secondary" data-ckey="${k}" style="font-weight:700;">${k}</button>`).join('');
    $('calcKeys').querySelectorAll('[data-ckey]').forEach((b) => {
      b.addEventListener('click', () => {
        const k = b.dataset.ckey;
        const inp = $('calcDisplay');
        if (k === 'C') { inp.value = ''; return; }
        if (k === '=') {
          try {
            const safeExpr = inp.value
              .replace(/sin\(/g, 'Math.sin(')
              .replace(/cos\(/g, 'Math.cos(')
              .replace(/tan\(/g, 'Math.tan(')
              .replace(/sqrt\(/g, 'Math.sqrt(')
              .replace(/\^/g, '**');
            const val = Function(`"use strict"; return (${safeExpr})`)();
            inp.value = Number.isFinite(val) ? String(Math.round(val * 1e8) / 1e8) : 'Error';
          } catch (_) {
            inp.value = 'Error';
          }
          return;
        }
        inp.value += k;
      });
    });
  }

  function renderAll() {
    syncThemeDom();
    renderHome();
    renderSubjectDir();
    if (state.view === 'subject-detail') renderSubjectDetail();
    if (state.view === 'play') renderPlayView();
    if (state.view === 'btx') renderBtxStudio();
    renderProfileView();
  }

  function wireEvents() {
    // Primary view switching
    document.querySelectorAll('[data-nav]').forEach((btn) => {
      btn.addEventListener('click', () => switchView(btn.dataset.nav));
    });

    // Collapsible Desktop Sidebar Rail (R-39 aria-expanded)
    const rail = $('desktopRail');
    const collapseBtn = $('btnCollapseRail');
    if (localStorage.getItem('ce_rail_collapsed') === '1') {
      rail?.classList.add('collapsed');
      collapseBtn?.setAttribute('aria-expanded', 'false');
    }
    collapseBtn?.addEventListener('click', () => {
      const collapsed = rail.classList.toggle('collapsed');
      collapseBtn.setAttribute('aria-expanded', String(!collapsed));
      localStorage.setItem('ce_rail_collapsed', collapsed ? '1' : '0');
    });

    // Ecosystem links adapt cleanly when running on cloudearn.bytex.work vs local
    if (window.location.hostname === 'cloudearn.bytex.work') {
      $('linkEcoCloudhat')?.setAttribute('href', 'https://cloudex.bytex.work/web-apps/cloudhat/index.html');
    }

    // Accessible tablists
    wireTablist('subjectDetailTablist');
    wireTablist('communityTablist', (panelId) => {
      if (panelId === 'panelStudyGroups' && !state.studyGroups.length) refreshStudyGroups();
    });

    // Global Search & Ctrl+K shortcut
    $('btnOpenGlobalSearch')?.addEventListener('click', () => openGlobalSearch(''));
    $('inpGlobalSearchModal')?.addEventListener('input', (e) => renderGlobalSearchResults(e.target.value));
    document.addEventListener('keydown', (e) => {
      if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'k') {
        e.preventDefault();
        openGlobalSearch('');
      }
    });

    // Subject directory controls
    $('btnBackSubjects')?.addEventListener('click', () => switchView('subject'));
    $('subjectSearch')?.addEventListener('input', renderSubjectDir);
    $('subjectCatChips')?.querySelectorAll('[data-cat]').forEach((chip) => {
      chip.addEventListener('click', () => {
        state.subjectCategory = chip.dataset.cat;
        $('subjectCatChips').querySelectorAll('[data-cat]').forEach((c) => {
          const on = c === chip;
          c.classList.toggle('active', on);
          c.setAttribute('aria-pressed', String(on));
        });
        renderSubjectDir();
      });
    });

    const sortLabels = ['Sort: Default', 'Sort: Saved First', 'Sort: A-Z'];
    $('btnSubjSort')?.addEventListener('click', () => {
      state.subjectSortMode = (state.subjectSortMode + 1) % 3;
      $('btnSubjSort').textContent = sortLabels[state.subjectSortMode];
      renderSubjectDir();
    });

    // 3-mode Language cycle (EN -> MS -> Bilingual EN+MS)
    const cycleLanguage = () => {
      const order = ['en', 'ms', 'bilingual'];
      state.lang = order[(order.indexOf(state.lang) + 1) % order.length];
      localStorage.setItem(LANG_KEY, state.lang);
      renderAll();
      const msg = state.lang === 'ms'
        ? 'Bahasa Melayu Akademik diaktifkan'
        : state.lang === 'bilingual'
          ? 'Bilingual (EN + MS) enabled'
          : 'English enabled';
      api.showToast(msg, 'info');
    };
    $('btnRailLang')?.addEventListener('click', cycleLanguage);
    $('btnSubjLang')?.addEventListener('click', cycleLanguage);
    $('btnProfLang')?.addEventListener('click', cycleLanguage);

    // Theme controls + cross-tab storage sync
    $('btnRailTheme')?.addEventListener('click', toggleTwoStateComfortTheme);
    document.querySelectorAll('[data-theme-choice]').forEach((btn) => {
      btn.addEventListener('click', () => setExplicitThemeChoice(btn.dataset.themeChoice));
    });
    window.addEventListener('storage', (e) => {
      if (e.key === 'color-scheme') syncThemeDom();
    });
    window.matchMedia?.('(prefers-color-scheme: dark)')?.addEventListener?.('change', syncThemeDom);

    // Join Code Dialog
    $('btnJoinCode')?.addEventListener('click', () => {
      $('joinCodeFeedback').textContent = '';
      openDialog('joinCodeDialog');
    });
    $('formJoinCode')?.addEventListener('submit', (e) => {
      e.preventDefault();
      openSharedQuizCode($('inpJoinCode').value);
    });

    // Account & Cloud Sync
    $('btnRailAccount')?.addEventListener('click', openAuthModalUI);
    $('btnProfileAccount')?.addEventListener('click', openAuthModalUI);
    $('btnSyncMasteryNow')?.addEventListener('click', () => syncCloudMasteryQuietly(true));

    // Avatar upload
    $('btnUploadAvatar')?.addEventListener('click', () => $('inpAvatarFile')?.click());
    $('inpAvatarFile')?.addEventListener('change', (e) => {
      const f = e.target.files?.[0];
      if (!f) return;
      const reader = new FileReader();
      reader.onload = () => {
        if (typeof reader.result === 'string') {
          localStorage.setItem(AVATAR_KEY, reader.result);
          renderAll();
        }
      };
      reader.readAsDataURL(f);
    });

    // BTX Importer & Prompt Library
    $('btnTopImportBtx')?.addEventListener('click', () => openDialog('btxImportDialog'));
    $('btnSubjImportBtx')?.addEventListener('click', () => openDialog('btxImportDialog'));
    $('btnLaunchBtxImporter')?.addEventListener('click', () => openDialog('btxImportDialog'));
    $('inpBtxFile')?.addEventListener('change', (e) => {
      const f = e.target.files?.[0];
      if (f) inspectUploadedBtxFile(f);
    });
    $('btnValidateRawBtx')?.addEventListener('click', () => {
      const raw = ($('inpBtxRawJson')?.value || '').trim();
      if (!raw) return;
      try {
        const parsed = JSON.parse(raw.replace(/^```json\s*/i, '').replace(/```\s*$/, ''));
        presentBtxInspectionResult(autoHealAndInspectBtxCourse(parsed, 'pasted_course.json'));
      } catch (err) {
        $('btxInspectionReport').innerHTML = `<div class="ce-state-box"><h3 class="ce-state-title">Invalid JSON Syntax</h3><p class="ce-state-desc">${esc(err.message)}</p></div>`;
      }
    });

    $('btnOpenPromptLibrary')?.addEventListener('click', openBtxPromptModal);
    $('btnCopyBtxPrompt')?.addEventListener('click', openBtxPromptModal);
    $('btnCopyFullPromptModal')?.addEventListener('click', async () => {
      try {
        await navigator.clipboard.writeText($('txtBtxPromptFull').value);
        api.showToast('Official BTX Creator Prompt v7.3.3 copied!');
      } catch (_) {
        api.showToast('Clipboard blocked. Select all and copy manually.', 'error');
      }
    });
    $('btnDownloadPromptTxt')?.addEventListener('click', () => {
      const blob = new Blob([$('txtBtxPromptFull').value], { type: 'text/plain;charset=utf-8' });
      const url = URL.createObjectURL(blob);
      const a = document.createElement('a');
      a.href = url;
      a.download = 'CloudeX_BTX_Creator_Prompt_v7.3.3.txt';
      a.click();
      URL.revokeObjectURL(url);
    });

    $('btnExportBtx')?.addEventListener('click', () => exportCourseAsBtx(state.activeCourse));
    $('btnDetailAiTeacher')?.addEventListener('click', () => {
      const c = state.activeCourse;
      openAiTeacherFor(c, c?.chapters?.[0], '', txt(c?._rawTitle, 'en'));
    });

    // AI Teacher modal submission
    const submitAiQuestion = async (questionText) => {
      const q = String(questionText || '').trim();
      if (!q) return;
      const out = $('aiTeacherOutput');
      const btn = $('btnAskAiSubmit');
      btn.disabled = true;
      out.innerHTML = 'AI Teacher is preparing a step-by-step explanation...';
      try {
        const reply = await api.askLearnAiTeacher({
          ...state.aiContext,
          question: q,
          lang: state.lang === 'ms' ? 'ms' : 'en',
        }, api.getSession());
        out.innerHTML = `<div class="ce-note-prose">${renderMathAndText(reply)}</div>`;
      } catch (err) {
        out.innerHTML = `<div style="color:var(--ce-primary-ink);">${esc(err.message)}</div>`;
      } finally {
        btn.disabled = false;
      }
    };
    $('formAiTeacher')?.addEventListener('submit', (e) => {
      e.preventDefault();
      submitAiQuestion($('inpAiTeacherQ').value);
    });
    $('aiTeacherQuickChips')?.querySelectorAll('[data-ai-preset]').forEach((chip) => {
      chip.addEventListener('click', () => {
        $('inpAiTeacherQ').value = chip.dataset.aiPreset;
        submitAiQuestion(chip.dataset.aiPreset);
      });
    });

    // Play Center & Workspaces
    $('playDiffSelect')?.addEventListener('change', (e) => {
      state.playDifficulty = e.target.value;
      renderPlayView();
    });
    $('btnPlayDaily')?.addEventListener('click', () => {
      const today = new Date().toISOString().slice(0, 10);
      const already = state.stats.dailyDoneDate === today;
      startQuizSession({
        title: 'Daily Mastery Drill',
        items: collectQuestions('all', state.playDifficulty).slice(0, 10),
        mode: 'daily',
        timedSec: 200,
        bonusXp: already ? 20 : 100,
      });
    });

    document.querySelectorAll('#quickPlayGrid [data-mode]').forEach((card) => {
      card.addEventListener('click', async () => {
        const mode = card.dataset.mode;
        const pool = collectQuestions(state.playScope, state.playDifficulty);
        if (!pool.length) return api.showToast('No questions match this filter.', 'info');
        if (mode === 'quick_drill') startQuizSession({ title: 'Quick Drill', items: pool.slice(0, 10), mode, bonusXp: 35 });
        else if (mode === 'timed_sprint') startQuizSession({ title: 'Timed Sprint (90s)', items: pool.slice(0, 12), mode, timedSec: 90, bonusXp: 60 });
        else if (mode === 'speed_battle') startQuizSession({ title: 'Speed Battle (60s)', items: pool.slice(0, 15), mode, timedSec: 60, bonusXp: 70 });
        else if (mode === 'survival') startQuizSession({ title: 'Survival Mode (3 Hearts)', items: pool.slice(0, 20), mode, hearts: 3, bonusXp: 90 });
        else if (mode === 'boss') startQuizSession({ title: 'Boss Challenge (5 Stages)', items: pool.slice(0, 15), mode, hearts: 3, bonusXp: 120 });
        else if (mode === 'exam') startQuizSession({ title: 'Exam Simulator (10m)', items: pool.slice(0, 20), mode, timedSec: 600, bonusXp: 100 });
        else if (mode === 'duel') {
          const set = [...pool].sort(() => Math.random() - 0.5).slice(0, 10);
          let code = `DUEL-${Math.random().toString(36).slice(2, 6).toUpperCase()}`;
          try {
            const res = await api.publishSharedLearnQuiz({
              title: 'Cloudearn Live Duel',
              questions: set.map((x) => x.q),
            }, api.getSession());
            if (res?.code) code = res.code;
            navigator.clipboard?.writeText?.(`https://cloudearn.bytex.work/?quiz=${code}`).catch(() => {});
            api.showToast(`Share link copied! Code: ${code}`, 'info');
          } catch (_) {
            api.showToast(`Local Duel ${code} ready!`, 'info');
          }
          startQuizSession({ title: `Live Quiz Duel · ${code}`, items: set, mode, timedSec: 120, bonusXp: 90, preserveOrder: true });
        } else {
          const prioritized = [...state.mistakes, ...pool].slice(0, 12);
          startQuizSession({ title: 'Weakness & Random Mix', items: prioritized, mode, bonusXp: 50 });
        }
      });
    });

    document.querySelectorAll('.ce-ws-pill[data-ws]').forEach((btn) => {
      btn.addEventListener('click', () => {
        state.activeWorkspace = btn.dataset.ws;
        renderPlayView();
      });
    });

    // Quiz HUD buttons
    $('btnQuitQuiz')?.addEventListener('click', pauseAndExitQuiz);
    $('btnQuizCalc')?.addEventListener('click', () => openDialog('calcDialog'));
    $('btnQuizAiHint')?.addEventListener('click', () => {
      $('inpAiTeacherQ').value = 'Give me a conceptual hint and the relevant formula to solve this question without giving away the final choice directly.';
      openDialog('aiTeacherDialog');
    });

    // Calculator triggers
    $('btnRailCalc')?.addEventListener('click', () => openDialog('calcDialog'));
    $('btnTopCalcMobile')?.addEventListener('click', () => openDialog('calcDialog'));

    // Profile preferences
    const xpGoals = [50, 100, 200, 300];
    let xpGoalIdx = Math.max(0, xpGoals.indexOf(parseInt(localStorage.getItem('cdx_learn_xp_goal') || '100', 10)));
    if ($('btnDailyXpGoal')) {
      $('btnDailyXpGoal').textContent = `${xpGoals[xpGoalIdx]} XP`;
      $('btnDailyXpGoal').addEventListener('click', () => {
        xpGoalIdx = (xpGoalIdx + 1) % xpGoals.length;
        localStorage.setItem('cdx_learn_xp_goal', String(xpGoals[xpGoalIdx]));
        $('btnDailyXpGoal').textContent = `${xpGoals[xpGoalIdx]} XP`;
        renderProfileView();
      });
    }

    const textSizes = [
      { k: 'Small', px: '14px' },
      { k: 'Default', px: '15.5px' },
      { k: 'Large', px: '17.5px' },
    ];
    let tsIdx = Math.max(0, textSizes.findIndex((x) => x.k === (localStorage.getItem('cdx_learn_text_size') || 'Default')));
    if ($('btnLearnTextSize')) {
      $('btnLearnTextSize').textContent = textSizes[tsIdx].k;
      document.documentElement.style.fontSize = textSizes[tsIdx].px;
      $('btnLearnTextSize').addEventListener('click', () => {
        tsIdx = (tsIdx + 1) % textSizes.length;
        localStorage.setItem('cdx_learn_text_size', textSizes[tsIdx].k);
        $('btnLearnTextSize').textContent = textSizes[tsIdx].k;
        document.documentElement.style.fontSize = textSizes[tsIdx].px;
      });
    }

    if ($('btnLearnFluidFx')) {
      const syncFluid = () => {
        $('btnLearnFluidFx').textContent = (window.CloudeXImmersive?.isFluidEnabled?.() ?? true) ? 'On' : 'Off';
      };
      syncFluid();
      $('btnLearnFluidFx').addEventListener('click', () => {
        const next = !(window.CloudeXImmersive?.isFluidEnabled?.() ?? true);
        window.CloudeXImmersive?.setFluidEnabled?.(next);
        syncFluid();
      });
    }

    $('btnResetProgress')?.addEventListener('click', () => {
      if (!window.confirm('Reset local XP, 5-round mastery rings, and mistake queue?')) return;
      state.stats = { xp: 0, streak: 1, lastStudyDate: '', quizzes: 0, correct: 0, totalQ: 0, dailyDoneDate: '', bestScores: {}, completedChapterIds: [], history: [] };
      state.nodeMastery = {};
      state.mistakes = [];
      saveJson(STATS_KEY, state.stats);
      saveJson(MASTERY_KEY, state.nodeMastery);
      saveJson(MISTAKES_KEY, state.mistakes);
      renderAll();
    });

    // Register PWA Service Worker on cloudearn.bytex.work
    if ('serviceWorker' in navigator && (window.location.hostname === 'cloudearn.bytex.work' || window.location.protocol === 'https:')) {
      navigator.serviceWorker.register('./sw.js').catch(() => {});
    }
  }

  initDialogs();
  initCalculator();
  wireEvents();
  syncThemeDom();
  renderAll();
  loadLiveCourses();
})();
