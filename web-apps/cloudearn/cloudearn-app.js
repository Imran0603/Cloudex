/* Cloudearn Standalone Web Application (cloudearn.bytex.work)
   1:1 design, hierarchy, and workflow parity with Flutter CloudeX Learn (glassSkeuoDraft = true). */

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
  const ENROLLED_KEY = 'ce_web_enrolled_v1';
  const BOOKMARK_CH_KEY = 'ce_web_bookmarked_chapters_v1';
  const LOCAL_PROFILE_KEY = 'ce_web_local_profile_v1';
  const CUSTOM_COURSES_KEY = 'ce_web_custom_courses_v1';
  const INTERRUPTED_QUIZ_KEY = 'ce_web_interrupted_quiz_v1';
  const AVATAR_KEY = 'ce_web_avatar_v1';
  const READING_KEY = 'ce_web_reading_v1';
  const SM2_KEY = 'ce_web_sm2_v1';

  const SNAKE_OFFSETS_PX = [0, -52, -66, -26, 38, 60, 22];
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

  const savedEnrolledArr = loadJson(ENROLLED_KEY, null);

  const state = {
    lang: localStorage.getItem(LANG_KEY) || 'en',
    view: 'home',
    notesReturnView: 'chapter-road',
    btxReturnView: 'profile',
    loadingCourses: true,
    loadError: '',
    courses: [],
    customCourses: loadJson(CUSTOM_COURSES_KEY, []),
    enrolledInitialized: Array.isArray(savedEnrolledArr),
    enrolledIds: new Set(Array.isArray(savedEnrolledArr) ? savedEnrolledArr : []),
    bookmarkedChapters: new Set(loadJson(BOOKMARK_CH_KEY, [])),
    localProfile: loadJson(LOCAL_PROFILE_KEY, { displayName: '', username: '' }),
    selectedEnrolledId: null,
    subjectCategory: 'All',
    subjectSortMode: 0,
    savedCourseIds: new Set(loadJson(SAVED_KEY, [])),
    activeCourse: null,
    activeChapterIdx: 0,
    libraryFilter: 'all',
    notesChapterIdx: 0,
    notesFilter: 'all',
    notesStepTag: '',
    notesQuery: '',
    notesMasterMode: false,
    ttsSpeaking: false,
    ttsRate: 1.0,
    playScope: 'all',
    playDifficulty: 'all',
    dailyConfig: { count: 10, timedSec: 200 },
    quickConfig: { count: 10, timedSec: 0 },
    activeWorkspace: 'mathlabs',
    mathLabTab: 0,
    simTab: 0,
    codeLabTab: 0,
    nodeMastery: loadJson(MASTERY_KEY, {}),
    readingProgress: loadJson(READING_KEY, {}),
    sm2Cards: loadJson(SM2_KEY, {}),
    sourceAttachments: [],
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
    cloudAttempts: [],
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

  function getLearnerIdentity() {
    const s = api.getSession();
    const displayName =
      state.localProfile.displayName?.trim() ||
      s?.displayName ||
      s?.username ||
      'Student';
    const rawHandle =
      state.localProfile.username?.trim() ||
      s?.username ||
      s?.cloudexId ||
      'student';
    const handle = rawHandle.startsWith('@') ? rawHandle : `@${rawHandle}`;
    return { session: s, displayName, handle };
  }

  // KaTeX & legacy equation promotion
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

  // Native <dialog> initialization & Safari closedby="any" fallback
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
    document.addEventListener('click', (e) => {
      const closeBtn = e.target.closest('[data-close-dialog]');
      if (closeBtn) {
        const dlg = $(closeBtn.dataset.closeDialog);
        if (dlg && dlg.open) dlg.close();
      }
    });
  }

  function openDialog(id) {
    const dlg = $(id);
    if (dlg && !dlg.open) dlg.showModal();
  }

  function closeDialog(id) {
    const dlg = $(id);
    if (dlg && dlg.open) dlg.close();
  }

  function openUtilitySheet({ eyebrow = 'CLOUDEARN', title = 'Workspace', html = '', onMount = null }) {
    $('utilityDialogEyebrow').textContent = eyebrow;
    $('utilityDialogTitle').textContent = title;
    $('utilityDialogBody').innerHTML = html;
    openDialog('utilityDialog');
    if (typeof onMount === 'function') onMount($('utilityDialogBody'));
  }

  // Accessible tablist wiring (modern-web-guidance tabs & search-hidden-content)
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
          if (isSel) panel.removeAttribute('hidden');
          else panel.setAttribute('hidden', 'until-found');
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

  function selectTabById(tabBtnId) {
    const btn = $(tabBtnId);
    if (btn) btn.click();
  }

  // Course & Chapter domain helpers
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

  function lecturerForCourse(c) {
    return txt(c?.lecturer || c?.instructor || c?.author) || 'UniMAP / CloudeX Faculty';
  }

  function summaryForCourse(c) {
    const desc = txt(c?.description || c?.summary || c?.subtitle).trim();
    if (desc) return desc;
    const chNames = (c?.chapters || []).slice(0, 3).map((ch) => cleanChapterTitle(ch)).join(', ');
    return chNames ? `Covers ${chNames}.` : 'Structured 5-round BTX course with bilingual notes and formulas.';
  }

  function isCourseEnrolled(courseId) {
    return state.enrolledIds.has(courseId);
  }

  function toggleCourseEnrollment(courseId) {
    if (!courseId) return;
    if (state.enrolledIds.has(courseId)) {
      state.enrolledIds.delete(courseId);
      api.showToast('Unenrolled from subject', 'info');
    } else {
      state.enrolledIds.add(courseId);
      state.selectedEnrolledId = courseId;
      api.showToast('Enrolled in subject');
    }
    saveJson(ENROLLED_KEY, [...state.enrolledIds]);
    if (!state.enrolledIds.has(state.selectedEnrolledId)) {
      state.selectedEnrolledId = [...state.enrolledIds][0] || state.courses[0]?.id || null;
    }
    renderAll();
  }

  function getEnrolledCourses() {
    return state.courses.filter((c) => state.enrolledIds.has(c.id));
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

  // Deep Level-3 (1.1.1) Snake Road node resolver matching GlassSkeuoSubjectPathView
  function resolveDeepSnakeSections(ch, chNum) {
    const subs = resolveSubtopics(ch, chNum);
    const level3ByParent = new Map();
    let totalLevel3 = 0;

    for (const b of (ch?.noteBlocks || [])) {
      const tag = String(b?.stepTag || '').trim();
      const m = tag.match(/^((\d+\.\d+)\.\d+)/);
      if (!m) continue;
      const deepCode = m[1];
      const parentCode = m[2];
      if (!level3ByParent.has(parentCode)) level3ByParent.set(parentCode, new Map());
      const bucket = level3ByParent.get(parentCode);
      if (!bucket.has(deepCode)) {
        const label = stripLeadingSubtopicCode(txt(b.title || b.heading), deepCode) || `Concept ${deepCode}`;
        bucket.set(deepCode, label);
        totalLevel3++;
      }
    }

    if (totalLevel3 >= 3) {
      return subs.map((sub) => {
        const deepMap = level3ByParent.get(sub.code);
        const nodes = deepMap && deepMap.size > 0
          ? Array.from(deepMap.entries()).map(([code, title]) => ({
              code,
              parentSubCode: sub.code,
              title,
            }))
          : [{ code: sub.code, parentSubCode: sub.code, title: sub.title }];
        return {
          sectionTitle: `${sub.code} ${sub.title}`,
          hasDivider: true,
          nodes,
        };
      });
    }

    return [{
      sectionTitle: '',
      hasDivider: false,
      nodes: subs.map((sub) => ({
        code: sub.code,
        parentSubCode: sub.code,
        title: sub.title,
      })),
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

  function computeChapterProgressPct(course, ch, chIdx) {
    const chNum = displayChapterNum(ch, chIdx);
    const chId = ch.id || `ch_${chNum}`;
    const sections = resolveDeepSnakeSections(ch, chNum);
    const allNodes = sections.flatMap((s) => s.nodes);
    if (!allNodes.length) return 0;
    let totalSeg = 0;
    let doneSeg = 0;
    allNodes.forEach((n) => {
      totalSeg += 5;
      doneSeg += getNodeMastery(course.id, chId, n.code).completedRounds;
    });
    return totalSeg ? Math.min(100, Math.round((doneSeg / totalSeg) * 100)) : 0;
  }

  function computeCourseProgressPct(course) {
    if (!course) return 0;
    const chapters = course.chapters || [];
    if (!chapters.length) return 0;
    const sum = chapters.reduce((acc, ch, i) => acc + computeChapterProgressPct(course, ch, i), 0);
    return Math.min(100, Math.round(sum / chapters.length));
  }

  function countMasteredNodesTotal() {
    return Object.values(state.nodeMastery).filter((v) => Number(v?.r || 0) >= 5).length;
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

  function buildSubtopicRoundSession(course, ch, chIdx, nodeCode, parentSubCode, nodeTitle, roundNumber) {
    const assessments = collectAllChapterAssessments(ch);
    const lookupSub = parentSubCode || nodeCode;
    const exactQuiz = assessments.find(
      (a) =>
        (String(a.targetSubtopic || '').trim() === nodeCode ||
          String(a.targetSubtopic || '').trim() === lookupSub) &&
        Number(a.roundNumber) === roundNumber &&
        Array.isArray(a.questions) &&
        a.questions.length > 0
    );
    if (exactQuiz) {
      return {
        id: exactQuiz.id || `${course.id}_${nodeCode}_R${roundNumber}`,
        title: `${nodeCode} ${nodeTitle}`,
        roundNumber,
        subCode: nodeCode,
        passingPercentage: Number(exactQuiz.config?.passingPercentage || exactQuiz.passingPercentage || 70),
        preQuizCards: Array.isArray(exactQuiz.preQuizCards) ? exactQuiz.preQuizCards : [],
        items: exactQuiz.questions.map((q) => ({ course, chapter: ch, assessment: exactQuiz, q })),
      };
    }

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
      return tag === nodeCode || tag.startsWith(`${nodeCode}.`) || tag === lookupSub || tag.startsWith(`${lookupSub}.`);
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
    if (!slice.length) slice = sorted.filter((_, i) => i % 5 === (roundNumber - 1));
    if (!slice.length) slice = sorted.slice(0, 10);

    const subParts = lookupSub.split('.');
    const subIdxNum = Number(subParts[1] || 1);
    if (subIdxNum > 1) {
      const earlierQs = allChapterQs.filter((q) => {
        const tag = String(q.subtopic || q.stepTag || '').trim();
        return tag && tag < lookupSub && !slice.includes(q);
      });
      if (earlierQs.length > 0) slice = [...slice, ...earlierQs.slice(0, 2)];
    }

    return {
      id: `${course.id}_${nodeCode}_R${roundNumber}`,
      title: `${nodeCode} ${nodeTitle}`,
      roundNumber,
      subCode: nodeCode,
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
    const parentSub = String(subCode || '').split('.').slice(0, 2).join('.');
    const blocks = [
      ...(Array.isArray(ch?.cheatsheet) ? ch.cheatsheet : []),
      ...(Array.isArray(ch?.noteBlocks) ? ch.noteBlocks : []),
    ].filter((b) => {
      if (!subCode) return true;
      const tag = String(b?.stepTag || '').trim();
      return !tag || tag === subCode || tag.startsWith(`${subCode}.`) || (parentSub && tag.startsWith(parentSub));
    });
    const out = [];
    for (const b of blocks) {
      const title = txt(b.title || b.heading) || `Chapter ${ch?.number || 1} Quick Note`;
      const body = txt(b.content || b.body || b.formula || b.text) ||
        (Array.isArray(b.items) ? b.items.map((x) => txt(x)).join('\n') : '');
      if (body && body.trim().length > 12) {
        out.push({ title, body: body.slice(0, 750) });
      }
      if (out.length >= 2) break;
    }
    return out;
  }

  function resolveImageSrc(rawUrl) {
    const u = String(rawUrl || '').trim();
    if (!u) return '';
    if (/^https?:\/\//i.test(u) || u.startsWith('data:image/')) return u;
    if (u.startsWith('assets/')) return `/${u}`;
    if (u.startsWith('/assets/')) return u;
    return u;
  }

  // Load live courses from Worker / Hugging Face + merge custom .btx packages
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

      if (!state.enrolledInitialized && state.courses.length > 0) {
        state.courses.forEach((c) => state.enrolledIds.add(c.id));
        state.enrolledInitialized = true;
        saveJson(ENROLLED_KEY, [...state.enrolledIds]);
      }
      if (state.courses.length && !state.selectedEnrolledId) {
        const firstEnrolled = getEnrolledCourses()[0] || state.courses[0];
        state.selectedEnrolledId = firstEnrolled.id;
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
          <h2 class="ce-state-title">Loading Cloudearn subjects...</h2>
          <p class="ce-state-desc">Syncing semester courses, Winding Snake Road chapters, and 5-round BTX question pools.</p>
        </div>
      `;
      return;
    }
    if (state.loadError && state.courses.length === 0) {
      slot.innerHTML = `
        <div class="ce-state-box">
          <h2 class="ce-state-title">Could not load cloud subjects</h2>
          <p class="ce-state-desc">${esc(state.loadError)} Check your connection, retry sync, or import a local <code>.btx</code> file.</p>
          <div style="display:flex;gap:8px;justify-content:center;flex-wrap:wrap;">
            <button type="button" class="ce-btn-3d ce-btn-3d-primary" id="btnRetryCatalog">Retry Sync</button>
            <button type="button" class="ce-btn-secondary" id="btnFallbackImportBtx">Import .btx</button>
          </div>
        </div>
      `;
      $('btnRetryCatalog')?.addEventListener('click', loadLiveCourses);
      $('btnFallbackImportBtx')?.addEventListener('click', () => openDialog('btxImportDialog'));
      return;
    }
    slot.innerHTML = '';
  }

  // Navigation & 4-Tab Floating Glass Capsule Glider
  function switchView(view, pushUrl = true) {
    if (state.ttsSpeaking && window.speechSynthesis) {
      window.speechSynthesis.cancel();
      state.ttsSpeaking = false;
    }
    state.view = view;
    const allViews = [
      'home',
      'enrolled-list',
      'subject',
      'subject-detail',
      'chapter-road',
      'study-notes',
      'play',
      'btx',
      'profile',
    ];
    allViews.forEach((v) => {
      const sec = $(`view-${v}`);
      if (sec) sec.hidden = v !== view;
    });

    const dockMap = {
      home: 0,
      'enrolled-list': 0,
      subject: 1,
      'subject-detail': 1,
      'chapter-road': 1,
      'study-notes': 1,
      play: 2,
      profile: 3,
      btx: 3,
    };
    const dockIdx = dockMap[view] ?? 0;
    const dock = $('bottomNavCapsule');
    const glider = $('dockGlider');
    if (dock) dock.dataset.activeIdx = String(dockIdx);
    if (glider) glider.style.setProperty('--dock-idx', String(dockIdx));

    document.querySelectorAll('.ce-dock-tab[data-dock-idx]').forEach((btn) => {
      const isAct = Number(btn.dataset.dockIdx) === dockIdx;
      btn.classList.toggle('active', isAct);
      if (isAct) btn.setAttribute('aria-current', 'page');
      else btn.removeAttribute('aria-current');
    });

    const titles = {
      home: 'Cloudearn Learning Hub',
      'enrolled-list': 'Enrolled Subjects',
      subject: 'Subject Directory',
      'subject-detail': txt(state.activeCourse?._rawTitle) || 'Subject Overview',
      'chapter-road': `Chapter ${state.activeChapterIdx + 1} Path`,
      'study-notes': 'Study Notes & Formulas',
      play: 'Play Center & Engineering Labs',
      btx: 'BTX v1.0 Studio',
      profile: 'Learner Profile & Settings',
    };
    $('pageMainHeading').textContent = titles[view] || 'Cloudearn';

    if (pushUrl) {
      const url = new URL(window.location.href);
      if (['subject-detail', 'chapter-road', 'study-notes'].includes(view) && state.activeCourse) {
        url.searchParams.set('course', state.activeCourse.id);
        url.searchParams.delete('tab');
      } else {
        url.searchParams.delete('course');
        if (view === 'home') url.searchParams.delete('tab');
        else if (['subject', 'play', 'btx', 'profile'].includes(view)) url.searchParams.set('tab', view);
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
    const courseParam = params.get('course') || (window.location.pathname.match(/^\/course\/([A-Za-z0-9_-]+)/)?.[1] || '');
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
    state.activeChapterIdx = 0;
    switchView('subject-detail');
  }

  function openChapterRoad(course, chIdx) {
    if (!course) return;
    state.activeCourse = course;
    state.activeChapterIdx = chIdx;
    switchView('chapter-road');
  }

  function openStudyNotesScreen({ course, chIdx = 0, filter = 'all', stepTag = '', masterMode = false, returnView = 'chapter-road' }) {
    if (!course) return;
    state.activeCourse = course;
    state.notesChapterIdx = chIdx;
    state.notesFilter = filter;
    state.notesStepTag = stepTag;
    state.notesQuery = '';
    state.notesMasterMode = masterMode;
    state.notesReturnView = returnView;
    switchView('study-notes');
  }

  // Shared 1:1 138px CourseCard renderer (used in Subject Directory & Enrolled Subjects Page)
  function renderCourseCardHtml(c) {
    const code = c.courseCode || c.code || c.id;
    const isEnrolled = isCourseEnrolled(c.id);
    const pct = computeCourseProgressPct(c);
    const chCount = (c.chapters || []).length;
    const quizCount = (c.chapters || []).reduce((acc, ch) => acc + collectAllChapterAssessments(ch).length, 0) || chCount;
    const summary = summaryForCourse(c);
    const lecturer = lecturerForCourse(c);

    return `
      <article class="ce-course-card">
        <div class="ce-course-cover-col">
          <button
            type="button"
            class="ce-enroll-overlay-btn ${isEnrolled ? 'is-enrolled' : ''}"
            data-toggle-enroll="${esc(c.id)}"
            aria-pressed="${isEnrolled}"
            aria-label="${isEnrolled ? 'Enrolled, tap to unenroll' : 'Not enrolled, tap to enroll'} ${esc(txt(c._rawTitle))}"
          >
            ${isEnrolled ? 'Enrolled' : 'Not Enrolled'}
          </button>
          <button type="button" class="ce-course-cover-btn" data-open-subj="${esc(c.id)}" tabindex="-1" aria-hidden="true">
            <img src="${coverForCourse(c)}" alt="" width="116" height="138" loading="lazy" />
          </button>
        </div>
        <button type="button" class="ce-course-body-btn" data-open-subj="${esc(c.id)}">
          <div class="ce-course-code-line">
            <span class="ce-code-badge">${esc(code)}</span>
            <span style="font-size:11.5px;font-weight:800;color:${pct >= 100 ? 'var(--ce-success)' : 'var(--ce-text-2)'};">${pct}%</span>
          </div>
          <h3 class="ce-course-title-1l">${esc(txt(c._rawTitle))}</h3>
          <p class="ce-course-desc-2l">${esc(summary)}</p>
          <div class="ce-course-meta-line">${chCount} Ch · ${quizCount} Quiz · Notes · Formula</div>
          <div class="ce-course-lect-line">
            <span style="white-space:nowrap;overflow:hidden;text-overflow:ellipsis;">Lecturer : ${esc(lecturer)}</span>
          </div>
        </button>
      </article>
    `;
  }

  function bindCourseCardEvents(container) {
    if (!container) return;
    container.querySelectorAll('[data-toggle-enroll]').forEach((btn) => {
      btn.addEventListener('click', (e) => {
        e.stopPropagation();
        toggleCourseEnrollment(btn.dataset.toggleEnroll);
      });
    });
    container.querySelectorAll('[data-open-subj]').forEach((btn) => {
      btn.addEventListener('click', () => {
        const target = state.courses.find((c) => c.id === btn.dataset.openSubj);
        openCourseDetail(target);
      });
    });
  }

  // TAB 1: HOME (1:1 LearningHubScreen._buildHomeTab)
  function renderHome() {
    const { displayName } = getLearnerIdentity();
    const lvl = Math.floor((state.stats.xp || 0) / 250) + 1;
    $('homeDisplayName').textContent = displayName;
    $('homeLevelBadge').textContent = `LEVEL ${lvl}`;
    $('homeXpVal').textContent = String(state.stats.xp || 0);

    const savedAvatar = localStorage.getItem(AVATAR_KEY);
    const homeAv = $('btnHomeAvatar');
    if (savedAvatar && homeAv) {
      homeAv.innerHTML = `<img src="${esc(savedAvatar)}" alt="${esc(displayName)} avatar" width="44" height="44" />`;
    }

    const enrolledList = getEnrolledCourses();
    const activeEnrolled =
      enrolledList.find((c) => c.id === state.selectedEnrolledId) ||
      enrolledList[0] ||
      state.courses[0] ||
      null;
    if (activeEnrolled && state.selectedEnrolledId !== activeEnrolled.id) {
      state.selectedEnrolledId = activeEnrolled.id;
    }

    // Unified Continue ProgressCard (Interrupted Quiz OR Active Subject)
    const contSlot = $('continueCardSlot');
    if (state.interruptedQuiz && state.interruptedQuiz.items?.length) {
      const iq = state.interruptedQuiz;
      const iqCourse = state.courses.find((c) => c.id === iq.courseId) || activeEnrolled;
      const cover = coverForCourse(iqCourse);
      const pct = Math.min(99, Math.round((iq.index / iq.items.length) * 100));
      contSlot.innerHTML = `
        <div class="ce-continue-wrap">
          <button type="button" class="ce-discard-resume-btn" id="btnDiscardResume" aria-label="Discard paused quiz">${isMsMode() ? 'Buang' : 'Discard'}</button>
          <button type="button" class="ce-continue-card" id="btnDoResumeQuiz">
            <img class="ce-continue-bg" src="${cover}" alt="" width="400" height="140" fetchpriority="low" />
            <div class="ce-continue-glass">
              <div class="ce-cover-84">
                <img src="${cover}" alt="${esc(iq.title)} cover" width="84" height="84" fetchpriority="high" />
              </div>
              <div class="ce-continue-body">
                <div class="ce-continue-top">
                  <div style="min-width:0;">
                    <div class="ce-continue-title">${isMsMode() ? 'Sambung Kuiz' : 'Continue'}</div>
                    <div class="ce-continue-sub">${esc(iq.title)}</div>
                  </div>
                  <span class="ce-play-circle-38" aria-hidden="true">
                    <svg viewBox="0 0 24 24" fill="currentColor" width="16" height="16"><path d="M8 5v14l11-7z"/></svg>
                  </span>
                </div>
                <div class="ce-prog-row">
                  <div class="ce-prog-track"><div class="ce-prog-fill" style="width:${Math.max(8, pct)}%;"></div></div>
                  <span class="ce-prog-pct">Q${iq.index + 1}/${iq.items.length}</span>
                </div>
                <div class="ce-prog-status">${isMsMode() ? 'Hampir Tamat' : 'Almost There'} · Score ${iq.score}/${iq.index}</div>
              </div>
            </div>
          </button>
        </div>
      `;
      $('btnDiscardResume')?.addEventListener('click', (e) => {
        e.stopPropagation();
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
    } else if (activeEnrolled) {
      const chapters = activeEnrolled.chapters || [];
      const ch = chapters[0];
      const cover = coverForCourse(activeEnrolled);
      const pct = computeCourseProgressPct(activeEnrolled);
      const status = pct >= 100
        ? (isMsMode() ? 'Selesai Sepenuhnya' : 'Course Mastered')
        : pct >= 50
          ? (isMsMode() ? 'Hampir Tamat' : 'Almost There')
          : pct > 0
            ? (isMsMode() ? 'Sedang Belajar' : 'In Progress')
            : (isMsMode() ? 'Sedia Dimulakan' : 'Ready to Start');

      contSlot.innerHTML = `
        <div class="ce-continue-wrap">
          <button type="button" class="ce-continue-card" id="btnContinueCourse">
            <img class="ce-continue-bg" src="${cover}" alt="" width="400" height="140" fetchpriority="low" />
            <div class="ce-continue-glass">
              <div class="ce-cover-84">
                <img src="${cover}" alt="${esc(txt(activeEnrolled._rawTitle))} cover" width="84" height="84" fetchpriority="high" />
              </div>
              <div class="ce-continue-body">
                <div class="ce-continue-top">
                  <div style="min-width:0;">
                    <div class="ce-continue-title">${isMsMode() ? 'Sambung Belajar' : 'Continue'}</div>
                    <div class="ce-continue-sub">${esc(txt(activeEnrolled._rawTitle))}</div>
                  </div>
                  <span class="ce-play-circle-38" aria-hidden="true">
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
        </div>
      `;
      $('btnContinueCourse')?.addEventListener('click', () => openCourseDetail(activeEnrolled));
    } else {
      contSlot.innerHTML = '';
    }

    // Smart Mastery Streak & Mistake Clinic Strip
    const smartSlot = $('homeSmartStripSlot');
    if (state.mistakes.length > 0) {
      smartSlot.innerHTML = `
        <div class="ce-smart-strip">
          <div class="ce-smart-strip-left">
            <span class="ce-smart-ico" style="background:var(--ce-primary-soft);color:var(--ce-primary-ink);" aria-hidden="true">
              <svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" stroke-width="2.1"><circle cx="12" cy="12" r="9"/><line x1="12" y1="8" x2="12" y2="12"/><circle cx="12" cy="16" r="0.8" fill="currentColor"/></svg>
            </span>
            <div style="min-width:0;">
              <strong style="font-size:13.2px;display:block;">Review ${state.mistakes.length} Missed Question${state.mistakes.length === 1 ? '' : 's'}</strong>
              <span style="font-size:11.8px;color:var(--ce-text-2);">Mistake Clinic ready for quick remediation</span>
            </div>
          </div>
          <button type="button" class="ce-btn-3d ce-btn-3d-primary" id="btnHomeClinicPractice" style="min-height:38px;padding:6px 13px;font-size:12px;">Practice</button>
        </div>
      `;
      $('btnHomeClinicPractice')?.addEventListener('click', () => {
        startQuizSession({
          title: `Mistake Clinic (${Math.min(12, state.mistakes.length)} Qs)`,
          items: state.mistakes.slice(0, 12),
          mode: 'mistake_clinic',
          bonusXp: 45,
        });
      });
    } else if (state.courses.length > 0) {
      const goal = Number(localStorage.getItem('cdx_learn_xp_goal') || 100);
      smartSlot.innerHTML = `
        <div class="ce-smart-strip">
          <div class="ce-smart-strip-left">
            <span class="ce-smart-ico" style="background:rgba(255,120,73,0.16);color:var(--ce-streak);" aria-hidden="true">
              <svg viewBox="0 0 24 24" width="18" height="18" fill="currentColor"><path d="M12 2c1.8 3.6 5 5.6 5 9.8a5 5 0 0 1-10 0c0-2.5 1.4-4.5 2.7-6.1.3 1.5 1.2 2.4 2.3 2.7 0-2.3 0-4.4 0-6.4z"/></svg>
            </span>
            <div style="min-width:0;">
              <strong style="font-size:13.2px;display:block;">${state.stats.streak || 1}-Day Study Streak Active</strong>
              <span style="font-size:11.8px;color:var(--ce-text-2);">Daily Goal: ${goal} XP · Tap for Daily Drill</span>
            </div>
          </div>
          <button type="button" class="ce-btn-secondary" id="btnHomeQuickDaily" style="min-height:38px;padding:6px 12px;font-size:12px;">Daily Drill</button>
        </div>
      `;
      $('btnHomeQuickDaily')?.addEventListener('click', launchDailyGoalDrill);
    } else {
      smartSlot.innerHTML = '';
    }

    // Enrolled Subject Strip
    const strip = $('enrolledStrip');
    if (enrolledList.length > 0) {
      strip.innerHTML = enrolledList.map((c) => {
        const sel = c.id === state.selectedEnrolledId;
        const col = catColorForCourse(c);
        const shortName = c.courseCode || c.code || txt(c._rawTitle);
        return `
          <button
            type="button"
            role="listitem"
            class="ce-subj-tile ${sel ? 'selected' : ''}"
            data-enr-id="${esc(c.id)}"
            aria-label="${esc(txt(c._rawTitle))} (${sel ? 'Selected, tap again to open subject' : 'Select subject'})"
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
    } else if (!state.loadingCourses) {
      strip.innerHTML = `
        <div class="ce-state-box" style="width:100%;margin:0;">
          <p class="ce-state-desc" style="margin-bottom:10px;">No enrolled subjects yet. Enroll in any subject from the Subject tab to pin it here.</p>
          <button type="button" class="ce-btn-secondary ce-btn-compact" id="btnEmptyEnrollGoSubj">Browse Subjects</button>
        </div>
      `;
      $('btnEmptyEnrollGoSubj')?.addEventListener('click', () => switchView('subject'));
    }

    // Home Quiz Grid
    const openSubBtn = $('btnOpenSelectedSubject');
    if (activeEnrolled) {
      $('homeQuizSub').textContent = `${txt(activeEnrolled._rawTitle)} (${activeEnrolled.courseCode || activeEnrolled.code || activeEnrolled.id})`;
      openSubBtn.hidden = false;
      openSubBtn.onclick = () => openCourseDetail(activeEnrolled);
    } else {
      openSubBtn.hidden = true;
    }

    const cards = [];
    if (activeEnrolled) {
      for (let chIdx = 0; chIdx < (activeEnrolled.chapters || []).length; chIdx++) {
        const ch = activeEnrolled.chapters[chIdx];
        const chNum = displayChapterNum(ch, chIdx);
        const qGroups = collectAllChapterAssessments(ch);
        for (let qIdx = 0; qIdx < qGroups.length; qIdx++) {
          const qz = qGroups[qIdx];
          if (!(qz.questions || []).length) continue;
          cards.push({ course: activeEnrolled, ch, chIdx, chNum, qz });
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
        const roundBadge = item.qz.roundNumber ? `R${item.qz.roundNumber}` : 'QUIZ';
        const title = txt(item.qz.title) || `Ch ${item.chNum}: ${cleanChapterTitle(item.ch)}`;
        return `
          <button type="button" class="ce-quiz-card" data-launch-card="${idx}">
            <div class="ce-quiz-cover-wrap">
              <img src="${coverForCourse(item.course)}" alt="" width="240" height="76" loading="lazy" />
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
                  ${isDone ? 'Mastered' : best > 0 ? 'Retry' : 'Ready'}
                </div>
              </div>
              <span class="ce-quiz-play-32 ${isDone ? 'done' : ''}" aria-hidden="true">
                <svg viewBox="0 0 24 24" fill="currentColor" width="13" height="13"><path d="M8 5v14l11-7z"/></svg>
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
          <p class="ce-state-desc">Import a BTX v1.0 package in BTX Studio or choose another enrolled subject above.</p>
          <button type="button" class="ce-btn-3d ce-btn-3d-primary" data-open-btx-now>Open BTX Studio</button>
        </div>
      `;
      qGrid.querySelector('[data-open-btx-now]')?.addEventListener('click', () => {
        state.btxReturnView = 'home';
        switchView('btx');
      });
    }

    // Recent Learning Activity
    const hist = (state.stats.history || []).slice(0, 3);
    const wrap = $('recentActivityWrap');
    if (hist.length > 0) {
      wrap.hidden = false;
      $('recentActivityList').innerHTML = hist.map((h) => {
        const ok = h.pct >= (h.pass || 70);
        return `
          <div class="ce-chapter-card" style="display:flex;align-items:center;gap:12px;padding:11px 14px;">
            <div style="width:38px;height:38px;border-radius:10px;background:${ok ? 'var(--ce-success-soft)' : 'var(--ce-primary-soft)'};color:${ok ? 'var(--ce-success)' : 'var(--ce-primary-ink)'};display:grid;place-items:center;font-weight:800;font-size:11px;">
              ${ok ? 'PASS' : 'TRY'}
            </div>
            <div style="flex:1;min-width:0;">
              <div style="font-size:13.8px;font-weight:700;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;">${esc(h.title)}</div>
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

  // Dedicated Enrolled Subjects Sub-View (Home -> View All)
  function renderEnrolledSubjectsPage() {
    const box = $('enrolledListGrid');
    if (!box) return;
    const list = getEnrolledCourses();
    if (!list.length) {
      box.innerHTML = `
        <div class="ce-state-box" style="grid-column:1 / -1;">
          <h3 class="ce-state-title">No enrolled subjects</h3>
          <p class="ce-state-desc">Tap "Not Enrolled" on any course in the Subject Directory to add it to your active semester list.</p>
          <button type="button" class="ce-btn-3d ce-btn-3d-primary" id="btnEnrolledGoSubjectTab">Open Subject Directory</button>
        </div>
      `;
      $('btnEnrolledGoSubjectTab')?.addEventListener('click', () => switchView('subject'));
      return;
    }
    box.innerHTML = list.map(renderCourseCardHtml).join('');
    bindCourseCardEvents(box);
  }

  // TAB 2: SUBJECT DIRECTORY
  function renderSubjectDir() {
    const rawSearch = $('subjectSearch')?.value || '';
    const q = rawSearch.trim().toLowerCase();
    const clearBtn = $('btnClearSubjectSearch');
    if (clearBtn) clearBtn.hidden = rawSearch.length === 0;

    const cat = state.subjectCategory;
    let list = [...state.courses];

    const savedChMount = $('savedChaptersMount');
    if (savedChMount) savedChMount.innerHTML = '';

    if (cat === 'Saved') {
      list = list.filter((c) => state.savedCourseIds.has(c.id) || state.enrolledIds.has(c.id));
      const bookmarkedRows = [];
      state.bookmarkedChapters.forEach((key) => {
        const [cid, idxStr] = String(key).split('::');
        const c = state.courses.find((x) => x.id === cid);
        const chIdx = Number(idxStr);
        const ch = c?.chapters?.[chIdx];
        if (c && ch) {
          bookmarkedRows.push({ c, ch, chIdx, chNum: displayChapterNum(ch, chIdx) });
        }
      });
      if (bookmarkedRows.length > 0 && savedChMount) {
        savedChMount.innerHTML = `
          <div class="ce-sec-head"><h3 class="ce-sec-title">Bookmarked Chapters (${bookmarkedRows.length})</h3></div>
          ${bookmarkedRows.map((item, i) => `
            <button type="button" class="ce-ch-overview-card" data-jump-bm="${i}">
              <span class="ce-ch-num-3d">${String(item.chNum).padStart(2, '0')}</span>
              <span class="ce-ch-overview-copy">
                <span class="ce-ch-overview-eyebrow">${esc(item.c.courseCode || item.c.id)} · CHAPTER ${item.chNum}</span>
                <span class="ce-ch-overview-title" style="display:block;">${esc(cleanChapterTitle(item.ch))}</span>
              </span>
              <span class="ce-row-chev" aria-hidden="true">&rsaquo;</span>
            </button>
          `).join('')}
          <div class="ce-sec-head" style="margin-top:12px;"><h3 class="ce-sec-title">Enrolled &amp; Saved Subjects</h3></div>
        `;
        savedChMount.querySelectorAll('[data-jump-bm]').forEach((b) => {
          b.addEventListener('click', () => {
            const it = bookmarkedRows[Number(b.dataset.jumpBm)];
            openChapterRoad(it.c, it.chIdx);
          });
        });
      }
    } else if (cat !== 'All') {
      list = list.filter((c) =>
        `${c.courseCode || c.code || ''} ${c.category || ''} ${txt(c._rawTitle, 'en')} ${txt(c._rawTitle, 'ms')}`
          .toLowerCase()
          .includes(cat.toLowerCase())
      );
    }

    if (q) {
      list = list.filter((c) =>
        `${c.courseCode || c.code || ''} ${txt(c._rawTitle, 'en')} ${txt(c._rawTitle, 'ms')} ${summaryForCourse(c)}`
          .toLowerCase()
          .includes(q)
      );
    }

    if (state.subjectSortMode === 1) {
      list.sort((a, b) => Number(isCourseEnrolled(b.id)) - Number(isCourseEnrolled(a.id)));
    } else if (state.subjectSortMode === 2) {
      list.sort((a, b) => txt(a._rawTitle).localeCompare(txt(b._rawTitle)));
    }

    const grid = $('subjectDirGrid');
    if (!list.length) {
      grid.innerHTML = `
        <div class="ce-state-box" style="grid-column:1 / -1;">
          <h3 class="ce-state-title">${cat === 'Saved' ? 'No saved subjects yet' : 'No matching subjects found'}</h3>
          <p class="ce-state-desc">${cat === 'Saved'
            ? 'Enroll in a subject or bookmark any chapter on the Snake Road to keep it pinned here.'
            : 'Clear your search query or import a new .btx package.'}</p>
          <div style="display:flex;gap:8px;justify-content:center;flex-wrap:wrap;">
            <button type="button" class="ce-btn-secondary ce-btn-compact" id="btnClearSubjFilter">Reset Filter</button>
            <button type="button" class="ce-btn-3d ce-btn-3d-primary" id="btnEmptySubjImport">Import .btx</button>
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

    grid.innerHTML = list.map(renderCourseCardHtml).join('');
    bindCourseCardEvents(grid);
  }

  // LEVEL 2: SUBJECT OVERVIEW (1:1 GlassSkeuoSubjectPathView: Chapters | Library | Exam)
  function renderSubjectDetail() {
    const c = state.activeCourse;
    if (!c) return;
    const chapters = c.chapters || [];
    const code = c.courseCode || c.code || c.id;
    const pct = computeCourseProgressPct(c);
    const estHours = Math.max(1, (chapters.length * 1.25)).toFixed(1);
    const enrolled = isCourseEnrolled(c.id);

    $('detailCourseCode').textContent = code;
    $('detailCourseTitle').textContent = txt(c._rawTitle);
    $('detailCourseMeta').textContent = `${chapters.length} Chapters · ${estHours} hrs · ${pct}% Mastered`;
    $('detailCourseProgFill').style.width = `${Math.max(4, pct)}%`;
    $('detailCourseProgTxt').textContent = `${pct}%`;

    const enrBtn = $('btnDetailToggleEnroll');
    enrBtn.setAttribute('aria-pressed', String(enrolled));
    enrBtn.textContent = enrolled ? 'Enrolled' : '+ Enroll';

    state.aiContext = {
      courseTitle: txt(c._rawTitle, 'en'),
      chapterTitle: chapters[0] ? cleanChapterTitle(chapters[0]) : '',
      subtopicTitle: code,
      sourceContext: summaryForCourse(c),
    };

    renderSubjectChaptersTab(c, chapters);
    renderSubjectLibraryTab(c, chapters);
    renderSubjectExamTab(c, chapters);
  }

  function renderSubjectChaptersTab(course, chapters) {
    const box = $('subjectChaptersContainer');
    if (!chapters.length) {
      box.innerHTML = `<div class="ce-state-box"><h3 class="ce-state-title">No chapters in package</h3></div>`;
      return;
    }

    box.innerHTML = `
      ${chapters.map((ch, idx) => {
        const chNum = displayChapterNum(ch, idx);
        const subs = resolveSubtopics(ch, chNum);
        const pct = computeChapterProgressPct(course, ch, idx);
        const mins = Math.max(25, subs.length * 15);
        return `
          <button type="button" class="ce-ch-overview-card" data-open-chroad="${idx}">
            <span class="ce-ch-num-3d ${pct >= 100 ? 'done' : ''}">${String(chNum).padStart(2, '0')}</span>
            <span class="ce-ch-overview-copy">
              <span class="ce-ch-overview-eyebrow">CHAPTER ${chNum}</span>
              <span class="ce-ch-overview-title" style="display:block;">${esc(cleanChapterTitle(ch))}</span>
              <span class="ce-ch-overview-meta">${subs.length} subtopics · ${mins} min · ${pct}%</span>
            </span>
            <span class="ce-row-chev" aria-hidden="true">&rsaquo;</span>
          </button>
        `;
      }).join('')}

      <button type="button" class="ce-ch-overview-card" id="btnOpenSubjectSourceFiles" style="margin-top:4px;">
        <span class="ce-ch-num-3d" style="color:var(--ce-blue);">DOC</span>
        <span class="ce-ch-overview-copy">
          <span class="ce-ch-overview-eyebrow">LECTURE REFERENCES</span>
          <span class="ce-ch-overview-title" style="display:block;">Original Subject Files (Slides / PDF / Diagrams)</span>
          <span class="ce-ch-overview-meta">Inspect bundled course figures or open local study slides</span>
        </span>
        <span class="ce-row-chev" aria-hidden="true">&rsaquo;</span>
      </button>
    `;

    box.querySelectorAll('[data-open-chroad]').forEach((btn) => {
      btn.addEventListener('click', () => openChapterRoad(course, Number(btn.dataset.openChroad)));
    });
    $('btnOpenSubjectSourceFiles')?.addEventListener('click', () => openSourceFilesSheet(course));
  }

  function renderSubjectLibraryTab(course, chapters) {
    const box = $('subjectLibraryContainer');
    const pills = [
      ['all', 'All'],
      ['notes', 'Notes'],
      ['formula', 'Formula'],
      ['cheatsheet', 'Cheatsheet'],
      ['video', 'Video'],
      ['podcast', 'Podcast'],
    ];

    box.innerHTML = `
      <div class="ce-chips" id="libFormatPills" role="group" aria-label="Filter library format">
        ${pills.map(([k, lbl]) => `<button type="button" class="ce-chip ce-chip-sm ${state.libraryFilter === k ? 'active' : ''}" data-lfilt="${k}" aria-pressed="${state.libraryFilter === k}">${lbl}</button>`).join('')}
      </div>

      <button type="button" class="ce-ch-overview-card" id="btnOpenMasterFormulaSheet">
        <span class="ce-ch-num-3d" style="color:var(--ce-warning);">FX</span>
        <span class="ce-ch-overview-copy">
          <span class="ce-ch-overview-eyebrow">ALL CHAPTERS MASTER SHEET</span>
          <span class="ce-ch-overview-title" style="display:block;">Complete Formulas &amp; Key Definitions</span>
          <span class="ce-ch-overview-meta">Consolidated KaTeX equations across all ${chapters.length} chapters</span>
        </span>
        <span class="ce-row-chev" aria-hidden="true">&rsaquo;</span>
      </button>

      ${chapters.map((ch, idx) => {
        const chNum = displayChapterNum(ch, idx);
        const subs = resolveSubtopics(ch, chNum);
        return `
          <details class="ce-lib-accordion" ${idx === 0 ? 'open' : ''}>
            <summary class="ce-lib-summary">
              <span><code style="color:var(--ce-primary-ink);margin-right:8px;">${String(chNum).padStart(2, '0')}</code>${esc(cleanChapterTitle(ch))}</span>
              <span style="font-size:12px;color:var(--ce-text-2);">${subs.length} topics</span>
            </summary>
            <div class="ce-lib-body">
              ${['all', 'notes'].includes(state.libraryFilter) ? `
                <button type="button" class="ce-lib-item-btn" data-lib-notes="${idx}" data-lib-tag="">
                  <span><strong>All Chapter ${chNum} Study Notes</strong></span>
                  <span style="color:var(--ce-primary-ink);font-size:12px;">Read &rsaquo;</span>
                </button>
              ` : ''}
              ${['all', 'formula', 'cheatsheet'].includes(state.libraryFilter) ? `
                <button type="button" class="ce-lib-item-btn" data-lib-formula="${idx}">
                  <span>Chapter ${chNum} Formulas &amp; Cheatsheet</span>
                  <span style="color:var(--ce-warning);font-size:12px;">Sheet &rsaquo;</span>
                </button>
              ` : ''}
              ${['all', 'podcast'].includes(state.libraryFilter) ? `
                <button type="button" class="ce-lib-item-btn" data-lib-audio="${idx}">
                  <span>Chapter ${chNum} Audio Podcast Episodes</span>
                  <span style="color:var(--ce-blue);font-size:12px;">Listen &rsaquo;</span>
                </button>
              ` : ''}
              ${['all', 'video'].includes(state.libraryFilter) ? `
                <button type="button" class="ce-lib-item-btn" data-lib-video="${idx}">
                  <span>Chapter ${chNum} Visual Walkthrough Slides</span>
                  <span style="color:var(--ce-success);font-size:12px;">Open &rsaquo;</span>
                </button>
              ` : ''}
              ${['all', 'notes'].includes(state.libraryFilter) ? subs.map((s) => `
                <button type="button" class="ce-lib-item-btn" data-lib-notes="${idx}" data-lib-tag="${esc(s.code)}">
                  <span><code>${esc(s.code)}</code> ${esc(s.title)}</span>
                  <span style="color:var(--ce-muted);font-size:12px;">&rsaquo;</span>
                </button>
              `).join('') : ''}
            </div>
          </details>
        `;
      }).join('')}
    `;

    $('libFormatPills')?.querySelectorAll('[data-lfilt]').forEach((b) => {
      b.addEventListener('click', () => {
        state.libraryFilter = b.dataset.lfilt;
        renderSubjectLibraryTab(course, chapters);
      });
    });

    $('btnOpenMasterFormulaSheet')?.addEventListener('click', () => {
      openStudyNotesScreen({ course, chIdx: 0, filter: 'formula', masterMode: true, returnView: 'subject-detail' });
    });

    box.querySelectorAll('[data-lib-notes]').forEach((b) => {
      b.addEventListener('click', () => {
        openStudyNotesScreen({
          course,
          chIdx: Number(b.dataset.libNotes),
          filter: 'all',
          stepTag: b.dataset.libTag || '',
          returnView: 'subject-detail',
        });
      });
    });
    box.querySelectorAll('[data-lib-formula]').forEach((b) => {
      b.addEventListener('click', () => {
        openStudyNotesScreen({
          course,
          chIdx: Number(b.dataset.libFormula),
          filter: 'cheatsheet',
          returnView: 'subject-detail',
        });
      });
    });
    box.querySelectorAll('[data-lib-audio]').forEach((b) => {
      b.addEventListener('click', () => openAudioPodcastSheet(course, chapters[Number(b.dataset.libAudio)], Number(b.dataset.libAudio)));
    });
    box.querySelectorAll('[data-lib-video]').forEach((b) => {
      b.addEventListener('click', () => openVisualVideoWalkthroughSheet(course, chapters[Number(b.dataset.libVideo)], Number(b.dataset.libVideo)));
    });
  }

  function renderSubjectExamTab(course, chapters) {
    const box = $('subjectExamContainer');
    const allCourseQs = collectQuestions(course.id);
    const subjMistakes = state.mistakes.filter((m) => m.course?.id === course.id);

    box.innerHTML = `
      <div class="ce-skeuo-card" style="border-color:var(--ce-primary);">
        <div class="ce-eyebrow-status">FINAL EXAMINATION</div>
        <h3 style="margin:2px 0 6px;font-size:18.5px;">Comprehensive Subject Exam</h3>
        <p class="ce-sec-sub" style="margin-bottom:13px;">
          ${Math.min(25, allCourseQs.length)} exam-weighted questions across all ${chapters.length} chapters · 15-minute timer · Pass threshold 70%.
        </p>
        <button type="button" class="ce-btn-3d ce-btn-3d-primary" id="btnStartFinalSubjectExam" style="width:100%;" ${allCourseQs.length ? '' : 'disabled'}>
          Start Final Exam
        </button>
      </div>

      <div class="ce-skeuo-card" style="display:flex;align-items:center;justify-content:space-between;gap:12px;flex-wrap:wrap;">
        <div>
          <div class="ce-eyebrow-status">MISTAKE REVIEW &amp; REVISION</div>
          <strong style="font-size:15px;">${subjMistakes.length} Missed Question${subjMistakes.length === 1 ? '' : 's'} in ${esc(course.courseCode || course.id)}</strong>
          <div class="ce-sec-sub">${subjMistakes.length ? 'Review explanations, mark resolved, or retest now.' : 'Zero unresolved mistakes in this subject.'}</div>
        </div>
        <button type="button" class="ce-btn-secondary ce-btn-compact" id="btnOpenSubjectMistakeSheet">
          ${subjMistakes.length ? 'Review & Retest' : 'Open Clinic'}
        </button>
      </div>

      <div style="display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:10px;margin-bottom:14px;">
        <button type="button" class="ce-qp-card" id="btnStartMixedSubjectQuiz" ${allCourseQs.length ? '' : 'disabled'} style="min-height:96px;">
          <strong>Mixed Quiz</strong>
          <span class="ce-mode-desc">12 shuffled questions across all chapters</span>
        </button>
        <button type="button" class="ce-qp-card" id="btnExamOpenMasterSheet" style="min-height:96px;">
          <strong>Master Sheet</strong>
          <span class="ce-mode-desc">All course formulas &amp; quick equations</span>
        </button>
      </div>

      <div class="ce-sec-head"><h3 class="ce-sec-title">Chapter Tests</h3></div>
      ${chapters.map((ch, idx) => {
        const chNum = displayChapterNum(ch, idx);
        const chId = `${course.id}_chtest_${chNum}`;
        const best = state.stats.bestScores?.[chId] || 0;
        const count = collectAllChapterAssessments(ch).reduce((acc, a) => acc + (a.questions?.length || 0), 0) + (ch.questions?.length || 0);
        return `
          <div class="ce-chapter-card" style="display:flex;align-items:center;justify-content:space-between;gap:12px;flex-wrap:wrap;">
            <div style="flex:1;min-width:180px;">
              <div class="ce-eyebrow-status">CHAPTER ${chNum} TEST</div>
              <strong style="font-size:15px;">${esc(cleanChapterTitle(ch))}</strong>
              <div class="ce-sec-sub">${count} questions ${best > 0 ? `· Best: ${best}%` : ''}</div>
            </div>
            <button type="button" class="ce-btn-3d ${best >= 70 ? 'ce-btn-3d-success' : 'ce-btn-3d-primary'}" data-exam-ch="${idx}" ${count ? '' : 'disabled'} style="min-height:40px;padding:7px 14px;">
              ${best >= 70 ? 'Retake' : 'Start Test'}
            </button>
          </div>
        `;
      }).join('')}
    `;

    $('btnStartFinalSubjectExam')?.addEventListener('click', () => {
      const finalPool = (course.finalAssessment?.questions?.length
        ? course.finalAssessment.questions.map((q) => ({ course, chapter: chapters[0], assessment: course.finalAssessment, q }))
        : [...allCourseQs].sort(() => Math.random() - 0.5).slice(0, 25));
      startQuizSession({
        id: `${course.id}_final_exam`,
        title: `${txt(course._rawTitle)} · Final Exam`,
        items: finalPool,
        timedSec: 900,
        bonusXp: 110,
        passingPercentage: 70,
        courseId: course.id,
        mode: 'exam',
      });
    });

    $('btnOpenSubjectMistakeSheet')?.addEventListener('click', () => openMistakeClinicSheet(course.id));

    $('btnStartMixedSubjectQuiz')?.addEventListener('click', () => {
      const shuffled = [...allCourseQs].sort(() => Math.random() - 0.5).slice(0, 12);
      startQuizSession({
        id: `${course.id}_mixed_all`,
        title: `${txt(course._rawTitle)} · Mixed Quiz`,
        items: shuffled,
        bonusXp: 60,
        passingPercentage: 65,
        courseId: course.id,
        mode: 'mixed',
      });
    });

    $('btnExamOpenMasterSheet')?.addEventListener('click', () => {
      openStudyNotesScreen({ course, chIdx: 0, filter: 'formula', masterMode: true, returnView: 'subject-detail' });
    });

    box.querySelectorAll('[data-exam-ch]').forEach((btn) => {
      btn.addEventListener('click', () => {
        const idx = Number(btn.dataset.examCh);
        launchChapterFinalTest(course, chapters[idx], idx);
      });
    });
  }

  function openSubjectInfoDialog(course) {
    if (!course) return;
    const chapters = course.chapters || [];
    const totalQs = collectQuestions(course.id).length;
    const code = course.courseCode || course.code || course.id;
    $('subjectInfoCode').textContent = `${code} · BTX v1.0`;
    $('subjectInfoTitle').textContent = txt(course._rawTitle);
    $('subjectInfoBody').innerHTML = `
      <p style="font-size:13.8px;line-height:1.6;color:var(--ce-text-2);margin:0 0 14px;">${esc(summaryForCourse(course))}</p>
      <div class="ce-grouped-card">
        <div class="ce-grouped-row ce-grouped-static"><span class="ce-row-copy"><strong>Lecturer / Faculty</strong></span><span>${esc(lecturerForCourse(course))}</span></div>
        <div class="ce-grouped-row ce-grouped-static"><span class="ce-row-copy"><strong>Chapters &amp; Scope</strong></span><span>${chapters.length} Chapters · ${(chapters.length * 1.25).toFixed(1)} hrs</span></div>
        <div class="ce-grouped-row ce-grouped-static ce-grouped-row-last"><span class="ce-row-copy"><strong>Verified Question Pool</strong></span><span>${totalQs} Questions (5 Rounds/Topic)</span></div>
      </div>
      <div class="ce-field-label" style="margin-top:10px;">Available Study Formats</div>
      <div class="ce-chips" style="padding-bottom:6px;">
        <span class="ce-chip ce-chip-sm">Bilingual EN/MS Notes</span>
        <span class="ce-chip ce-chip-sm">KaTeX Formulas</span>
        <span class="ce-chip ce-chip-sm">5-Round Snake Road</span>
        <span class="ce-chip ce-chip-sm">Audio Podcast</span>
      </div>
      <div class="ce-dialog-actions">
        <button type="button" class="ce-btn-secondary" id="btnInfoExportBtx">Export .btx Package</button>
        <button type="button" class="ce-btn-3d ce-btn-3d-primary" data-close-dialog="subjectInfoDialog">Done</button>
      </div>
    `;
    $('btnInfoExportBtx')?.addEventListener('click', () => exportCourseAsBtx(course));
    openDialog('subjectInfoDialog');
  }

  // LEVEL 3: DEDICATED SINGLE-CHAPTER WINDING SNAKE ROAD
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

  function renderChapterRoadView() {
    const course = state.activeCourse;
    if (!course) return;
    const chapters = course.chapters || [];
    const chIdx = Math.max(0, Math.min(chapters.length - 1, state.activeChapterIdx));
    const ch = chapters[chIdx];
    if (!ch) return;

    const chNum = displayChapterNum(ch, chIdx);
    const chId = ch.id || `ch_${chNum}`;
    const chTitle = cleanChapterTitle(ch);
    const bmKey = `${course.id}::${chIdx}`;
    const isBookmarked = state.bookmarkedChapters.has(bmKey);

    $('roadAppbarTitle').textContent = `${course.courseCode || course.id} · Chapter ${chNum}`;
    $('btnBookmarkChapter')?.setAttribute('aria-pressed', String(isBookmarked));

    const sections = resolveDeepSnakeSections(ch, chNum);
    const totalNodesCount = sections.reduce((s, sec) => s + sec.nodes.length, 0);
    const mins = Math.max(30, totalNodesCount * 12);

    let foundActivePointer = false;
    let nodeSeq = 0;

    const sectionsHtml = sections.map((sec) => {
      const divider = sec.hasDivider
        ? `<div class="ce-snake-divider"><span>${esc(sec.sectionTitle)}</span></div>`
        : '';
      const rows = sec.nodes.map((node) => {
        const offsetPx = SNAKE_OFFSETS_PX[nodeSeq % SNAKE_OFFSETS_PX.length];
        nodeSeq++;
        const m = getNodeMastery(course.id, chId, node.code);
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
              data-road-node="${esc(node.code)}"
              data-road-parent="${esc(node.parentSubCode)}"
              data-road-title="${esc(node.title)}"
              aria-label="Topic ${esc(node.code)} ${esc(node.title)}, ${m.completedRounds} of 5 rounds completed"
            >
              ${isActive ? `<span class="ce-snake-start-badge">${isMsMode() ? 'MULA' : 'START'}</span>` : ''}
              <span class="ce-snake-ring-wrap">
                ${buildFiveSegmentRingSvg(m.completedRounds, isDone)}
                <span class="ce-snake-btn-3d">
                  ${isDone
                    ? '<svg viewBox="0 0 24 24" width="24" height="24" fill="none" stroke="currentColor" stroke-width="2.8" aria-hidden="true"><polyline points="20 6 9 17 4 12"/></svg>'
                    : '<svg viewBox="0 0 24 24" width="21" height="21" fill="none" stroke="currentColor" stroke-width="2.1" aria-hidden="true"><path d="M4 19.5A2.5 2.5 0 0 1 6.5 17H20"/><path d="M6.5 2H20v20H6.5A2.5 2.5 0 0 1 4 19.5v-15A2.5 2.5 0 0 1 6.5 2z"/></svg>'}
                </span>
              </span>
              ${starsTxt}
              <span class="ce-snake-lbl">${esc(node.code)} ${esc(node.title)}</span>
            </button>
          </div>
        `;
      }).join('');
      return `${divider}${rows}`;
    }).join('');

    const chTestId = `${course.id}_chtest_${chNum}`;
    const chTestScore = state.stats.bestScores?.[chTestId] || 0;
    const chTestDone = chTestScore >= 70;
    const cpOffset = SNAKE_OFFSETS_PX[nodeSeq % SNAKE_OFFSETS_PX.length];

    const mount = $('chapterRoadMount');
    mount.innerHTML = `
      <div class="ce-unit-banner">
        <div>
          <div class="ce-unit-eyebrow">${isMsMode() ? `BAB ${chNum}` : `CHAPTER ${chNum}`} · ${totalNodesCount} TOPICS · ${mins} MIN</div>
          <h2 class="ce-unit-title">${esc(chTitle)}</h2>
        </div>
        <button type="button" class="ce-unit-notes-btn" id="btnBannerGuidebook" aria-label="Open Chapter ${chNum} Guidebook Notes" title="Open Study Notes">
          <svg viewBox="0 0 24 24" width="19" height="19" fill="none" stroke="currentColor" stroke-width="2.2" aria-hidden="true"><path d="M4 19.5A2.5 2.5 0 0 1 6.5 17H20"/><path d="M6.5 2H20v20H6.5A2.5 2.5 0 0 1 4 19.5v-15A2.5 2.5 0 0 1 6.5 2z"/></svg>
        </button>
      </div>

      <!-- 5-Format Quick Study Strip -->
      <div class="ce-5format-strip" role="group" aria-label="Chapter study materials">
        <button type="button" class="ce-5format-btn" data-5fmt="notes">
          <svg viewBox="0 0 24 24" width="17" height="17" fill="none" stroke="currentColor" stroke-width="2" aria-hidden="true"><path d="M4 19.5A2.5 2.5 0 0 1 6.5 17H20"/><path d="M6.5 2H20v20H6.5A2.5 2.5 0 0 1 4 19.5v-15A2.5 2.5 0 0 1 6.5 2z"/></svg>
          <span>Notes</span>
        </button>
        <button type="button" class="ce-5format-btn" data-5fmt="formula">
          <svg viewBox="0 0 24 24" width="17" height="17" fill="none" stroke="currentColor" stroke-width="2" aria-hidden="true"><path d="M4 4h16v3H9l6 5-6 5h11v3H4l7-8z"/></svg>
          <span>Formula</span>
        </button>
        <button type="button" class="ce-5format-btn" data-5fmt="cheat">
          <svg viewBox="0 0 24 24" width="17" height="17" fill="none" stroke="currentColor" stroke-width="2" aria-hidden="true"><rect x="4" y="3" width="16" height="18" rx="2"/><line x1="8" y1="8" x2="16" y2="8"/><line x1="8" y1="12" x2="16" y2="12"/><line x1="8" y1="16" x2="13" y2="16"/></svg>
          <span>Cheat</span>
        </button>
        <button type="button" class="ce-5format-btn" data-5fmt="video">
          <svg viewBox="0 0 24 24" width="17" height="17" fill="none" stroke="currentColor" stroke-width="2" aria-hidden="true"><rect x="2" y="5" width="20" height="14" rx="2"/><polygon points="10 9 15 12 10 15 10 9"/></svg>
          <span>Video</span>
        </button>
        <button type="button" class="ce-5format-btn" data-5fmt="audio">
          <svg viewBox="0 0 24 24" width="17" height="17" fill="none" stroke="currentColor" stroke-width="2" aria-hidden="true"><path d="M3 18v-6a9 9 0 0 1 18 0v6"/><path d="M21 19a2 2 0 0 1-2 2h-1a2 2 0 0 1-2-2v-3a2 2 0 0 1 2-2h3zM3 19a2 2 0 0 0 2 2h1a2 2 0 0 0 2-2v-3a2 2 0 0 0-2-2H3z"/></svg>
          <span>Audio</span>
        </button>
      </div>

      <div class="ce-snake-track">
        ${sectionsHtml}
        <div class="ce-snake-divider"><span>CHAPTER CHECKPOINT</span></div>
        <div class="ce-snake-row">
          <button
            type="button"
            class="ce-snake-node is-checkpoint ${chTestDone ? 'is-done' : ''}"
            style="--snake-x:${cpOffset}px;"
            id="btnRoadChapterTest"
            aria-label="Chapter ${chNum} Final Test (${chTestDone ? `Passed ${chTestScore}%` : 'Final Checkpoint'})"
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
      </div>
    `;

    $('btnBannerGuidebook')?.addEventListener('click', () => {
      openStudyNotesScreen({ course, chIdx, filter: 'all', returnView: 'chapter-road' });
    });

    mount.querySelectorAll('[data-5fmt]').forEach((btn) => {
      btn.addEventListener('click', () => {
        const fmt = btn.getAttribute('data-5fmt');
        if (fmt === 'notes') openStudyNotesScreen({ course, chIdx, filter: 'all', returnView: 'chapter-road' });
        else if (fmt === 'formula') openStudyNotesScreen({ course, chIdx, filter: 'formula', returnView: 'chapter-road' });
        else if (fmt === 'cheat') openStudyNotesScreen({ course, chIdx, filter: 'cheatsheet', returnView: 'chapter-road' });
        else if (fmt === 'video') openVisualVideoWalkthroughSheet(course, ch, chIdx);
        else if (fmt === 'audio') openAudioPodcastSheet(course, ch, chIdx);
      });
    });

    mount.querySelectorAll('[data-road-node]').forEach((btn) => {
      btn.addEventListener('click', () => {
        openSubtopicTopicDialog(
          course,
          ch,
          chIdx,
          btn.dataset.roadNode,
          btn.dataset.roadParent,
          btn.dataset.roadTitle
        );
      });
    });

    $('btnRoadChapterTest')?.addEventListener('click', () => launchChapterFinalTest(course, ch, chIdx));
  }

  function openSubtopicTopicDialog(course, ch, chIdx, nodeCode, parentSubCode, nodeTitle) {
    const chNum = displayChapterNum(ch, chIdx);
    const chId = ch.id || `ch_${chNum}`;
    const m = getNodeMastery(course.id, chId, nodeCode);
    const nextRound = Math.min(5, m.completedRounds + 1);

    const nested = [];
    const seenTags = new Set();
    for (const b of (ch.noteBlocks || [])) {
      const tag = String(b.stepTag || '').trim();
      if (!tag.startsWith(`${nodeCode}.`) || seenTags.has(tag)) continue;
      seenTags.add(tag);
      const t = stripLeadingSubtopicCode(txt(b.title), tag);
      if (t) nested.push({ tag, title: t });
    }

    $('topicDialogEyebrow').textContent = `${isMsMode() ? 'TOPIK' : 'TOPIC'} ${nodeCode} · ${isMsMode() ? 'BAB' : 'CH'} ${chNum}`;
    $('topicDialogTitle').textContent = nodeTitle || cleanChapterTitle(ch);

    const roundBtns = [1, 2, 3, 4, 5].map((rNum) => {
      const unlocked = rNum <= m.completedRounds + 1;
      const done = rNum <= m.completedRounds;
      const rName = isMsMode() ? ROUND_NAMES[rNum].ms : ROUND_NAMES[rNum].en;
      const isPrimary = rNum === nextRound;
      return `
        <button
          type="button"
          class="${isPrimary ? 'ce-btn-3d ce-btn-3d-primary' : 'ce-btn-secondary'}"
          style="width:100%;justify-content:space-between;"
          data-start-round="${rNum}"
          ${unlocked ? '' : 'disabled'}
        >
          <span>${esc(rName)}</span>
          <span>${done ? 'Mastered' : isPrimary ? `Start Round ${rNum}/5` : 'Locked'}</span>
        </button>
      `;
    }).join('');

    $('topicDialogBody').innerHTML = `
      ${nested.length ? `
        <div style="margin-bottom:12px;padding:10px 12px;border-radius:12px;background:var(--ce-surface-2);border:1px solid var(--ce-border);">
          <div style="font-size:11px;font-weight:800;color:var(--ce-muted);margin-bottom:5px;">CONCEPTS COVERED</div>
          ${nested.slice(0, 5).map((n) => `<div style="font-size:12.5px;margin-bottom:3px;"><code style="color:var(--ce-primary-ink);font-weight:700;">${esc(n.tag)}</code> ${esc(n.title)}</div>`).join('')}
        </div>
      ` : ''}
      <div style="display:flex;align-items:center;justify-content:space-between;margin-bottom:10px;font-size:12.5px;font-weight:700;">
        <span style="color:${m.completedRounds >= 5 ? 'var(--ce-success)' : 'var(--ce-text-2)'};">
          ${m.completedRounds >= 5
            ? `Mastered 5/5 Rounds · Avg ${m.avgAccuracy}%`
            : `Round ${nextRound} of 5 · Pass >= 70%`}
        </span>
        ${Number((parentSubCode || nodeCode).split('.')[1] || 1) > 1 ? `<span style="color:var(--ce-muted);font-size:11.5px;">Spaced review active</span>` : ''}
      </div>
      <div style="display:flex;flex-direction:column;gap:8px;margin-bottom:14px;">
        ${roundBtns}
      </div>
      <div style="display:grid;grid-template-columns:repeat(4,1fr);gap:7px;">
        <button type="button" class="ce-btn-secondary ce-btn-compact" id="btnTopicOpenNotes">Notes</button>
        <button type="button" class="ce-btn-secondary ce-btn-compact" id="btnTopicOpenFormula">Formula</button>
        <button type="button" class="ce-btn-secondary ce-btn-compact" id="btnTopicOpenAudio">Audio</button>
        <button type="button" class="ce-btn-secondary ce-btn-compact" id="btnTopicAskAi">Ask AI</button>
      </div>
    `;

    $('topicDialogBody').querySelectorAll('[data-start-round]').forEach((b) => {
      b.addEventListener('click', () => {
        const rNum = Number(b.dataset.startRound);
        closeDialog('topicDialog');
        const roundSpec = buildSubtopicRoundSession(course, ch, chIdx, nodeCode, parentSubCode, nodeTitle, rNum);
        promptOrStartQuiz({
          id: roundSpec.id,
          title: `${roundSpec.title} · R${rNum}`,
          items: roundSpec.items,
          primerCards: extractPrimerCards(course, ch, nodeCode, roundSpec.preQuizCards),
          roundNumber: rNum,
          subCode: nodeCode,
          courseId: course.id,
          chapterId: chId,
          passingPercentage: roundSpec.passingPercentage,
          mode: 'snake_round',
        });
      });
    });

    $('btnTopicOpenNotes')?.addEventListener('click', () => {
      closeDialog('topicDialog');
      openStudyNotesScreen({
        course,
        chIdx,
        filter: 'all',
        stepTag: parentSubCode || nodeCode,
        returnView: state.view === 'chapter-road' ? 'chapter-road' : 'subject-detail',
      });
    });
    $('btnTopicOpenFormula')?.addEventListener('click', () => {
      closeDialog('topicDialog');
      openStudyNotesScreen({
        course,
        chIdx,
        filter: 'cheatsheet',
        returnView: state.view === 'chapter-road' ? 'chapter-road' : 'subject-detail',
      });
    });
    $('btnTopicOpenAudio')?.addEventListener('click', () => {
      closeDialog('topicDialog');
      openAudioPodcastSheet(course, ch, chIdx);
    });
    $('btnTopicAskAi')?.addEventListener('click', () => {
      closeDialog('topicDialog');
      openAiTeacherFor(course, ch, nodeCode, nodeTitle);
    });

    openDialog('topicDialog');
  }

  // DEDICATED STUDY NOTES & FORMULA READER (1:1 LearnStudyNotesScreen)
  function renderNoteBlockHtml(b, idx = 0) {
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
      inner += `<h3 class="ce-note-h3" id="note-sec-${idx}">${renderBilingualHtml(title)}</h3>`;
    }
    const isEqBlock = /^(equation|formula)$/i.test(String(b.type || '').trim()) || Boolean(b.formula);
    if (code) {
      inner += `
        <div class="ce-code-wrap">
          <button type="button" class="ce-code-copy-btn" data-copy-code="${esc(code)}">Copy</button>
          <pre class="ce-code-pre"><code>${esc(code)}</code></pre>
        </div>
      `;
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
      const capTxt = txt(b.caption || title || 'Study diagram');
      inner += `
        <figure class="ce-note-figure">
          <button type="button" class="ce-note-img-btn" data-zoom-img="${esc(imgUrl)}" data-zoom-cap="${esc(capTxt)}" aria-label="Zoom figure: ${esc(capTxt)}">
            <img src="${esc(imgUrl)}" alt="${esc(capTxt)}" width="640" height="360" loading="lazy" onerror="this.closest('figure').hidden=true" />
          </button>
          ${b.caption ? `<figcaption class="ce-note-figcaption">${renderBilingualHtml(b.caption)}</figcaption>` : ''}
        </figure>
      `;
    }
    if (b.sourceReference) {
      inner += `<div style="margin-top:8px;font-size:11.5px;color:var(--ce-muted);">Source: ${esc(txt(b.sourceReference))}</div>`;
    }
    return `<article class="ce-note-card">${inner}</article>`;
  }

  function collectChapterNoteBlocks(ch, filterMode, stepTag = '', query = '') {
    let blocks = Array.isArray(ch?.noteBlocks) ? [...ch.noteBlocks] : [];
    const cheats = Array.isArray(ch?.cheatsheet)
      ? ch.cheatsheet.map((x) => (typeof x === 'object' ? x : { title: 'Formula / Cheatsheet', content: String(x), type: 'formula' }))
      : ch?.cheatsheet
        ? [{ title: 'Cheatsheet', content: txt(ch.cheatsheet), type: 'formula' }]
        : [];

    if (!blocks.length && (ch?.summary || ch?.notes || ch?.description)) {
      blocks = [{ title: ch.title, content: ch.notes || ch.summary || ch.description }];
    }

    if (filterMode === 'cheatsheet') {
      blocks = cheats.length ? cheats : blocks;
    } else if (filterMode === 'formula') {
      const formulaPool = [...cheats, ...blocks].filter((b) => {
        const s = `${txt(b.title)} ${txt(b.content || b.formula || '')}`;
        return s.includes('$') || s.includes('=') || /^(equation|formula)$/i.test(String(b.type || '').trim());
      });
      blocks = formulaPool.length ? formulaPool : (cheats.length ? cheats : blocks);
    } else if (filterMode === 'visual') {
      blocks = blocks.filter((b) => b.imageUrl || b.mediaUrl || b.diagramUrl || (Array.isArray(b.tableRows) && b.tableRows.length));
    }

    if (stepTag) {
      blocks = blocks.filter((b) => {
        const tag = String(b.stepTag || '').trim();
        return !tag || tag === stepTag || tag.startsWith(`${stepTag}.`);
      });
    }

    if (query.trim()) {
      const q = query.trim().toLowerCase();
      blocks = blocks.filter((b) =>
        `${txt(b.title)} ${txt(b.content || b.body || '')} ${(b.items || []).map((i) => txt(i)).join(' ')}`
          .toLowerCase()
          .includes(q)
      );
    }
    return blocks;
  }

  function renderStudyNotesReader() {
    const course = state.activeCourse;
    const mount = $('studyNotesReaderMount');
    if (!course || !mount) return;
    const chapters = course.chapters || [];
    if (!chapters.length) {
      mount.innerHTML = `<div class="ce-state-box"><h3 class="ce-state-title">No study notes available</h3></div>`;
      return;
    }

    const chIdx = Math.max(0, Math.min(chapters.length - 1, state.notesChapterIdx));
    const ch = chapters[chIdx];
    const chNum = displayChapterNum(ch, chIdx);
    const subs = resolveSubtopics(ch, chNum);
    const readKey = `${course.id}::${ch.id || chNum}`;
    const isRead = Boolean(state.readingProgress[readKey]);

    $('notesAppbarTitle').textContent = state.notesMasterMode
      ? `${course.courseCode || course.id} · Master Sheet`
      : `Ch ${chNum} · Study Notes`;

    let blocks = [];
    if (state.notesMasterMode) {
      chapters.forEach((cItem, idx) => {
        const cNum = displayChapterNum(cItem, idx);
        const cBlocks = collectChapterNoteBlocks(cItem, 'formula', '', state.notesQuery);
        cBlocks.forEach((b) => blocks.push({ ...b, stepTag: b.stepTag || `Ch ${cNum}` }));
      });
    } else {
      blocks = collectChapterNoteBlocks(ch, state.notesFilter, state.notesStepTag, state.notesQuery);
    }

    mount.innerHTML = `
      <div style="display:flex;gap:8px;flex-wrap:wrap;align-items:center;margin-bottom:10px;">
        <label for="selReaderChapter" class="ce-sr-only">Select chapter</label>
        <select id="selReaderChapter" class="ce-select-compact" style="flex:1;min-width:190px;">
          <option value="master" ${state.notesMasterMode ? 'selected' : ''}>All Chapters Master Formula Sheet</option>
          ${chapters.map((item, i) => `<option value="${i}" ${!state.notesMasterMode && i === chIdx ? 'selected' : ''}>Ch ${displayChapterNum(item, i)}: ${esc(cleanChapterTitle(item))}</option>`).join('')}
        </select>
        <button type="button" class="${isRead ? 'ce-btn-secondary' : 'ce-btn-3d ce-btn-3d-primary'} ce-btn-compact" id="btnReaderMarkDone">
          ${isRead ? 'Completed' : 'Mark Read (+20 XP)'}
        </button>
      </div>

      ${!state.notesMasterMode ? `
        <div class="ce-chips" id="readerFormatChips" role="group" aria-label="Note view filter">
          ${[
            ['all', 'All Notes'],
            ['formula', 'Formulas'],
            ['cheatsheet', 'Cheatsheet'],
            ['visual', 'Diagrams & Tables'],
          ].map(([k, lbl]) => `<button type="button" class="ce-chip ce-chip-sm ${state.notesFilter === k ? 'active' : ''}" data-rfilt="${k}" aria-pressed="${state.notesFilter === k}">${lbl}</button>`).join('')}
        </div>

        <div class="ce-chips" id="readerSubChips" role="group" aria-label="Filter by subtopic">
          <button type="button" class="ce-chip ce-chip-sm ${!state.notesStepTag ? 'active' : ''}" data-rsub="" aria-pressed="${!state.notesStepTag}">All Topics</button>
          ${subs.map((s) => `<button type="button" class="ce-chip ce-chip-sm ${state.notesStepTag === s.code ? 'active' : ''}" data-rsub="${esc(s.code)}" aria-pressed="${state.notesStepTag === s.code}">${esc(s.code)} ${esc(s.title.slice(0, 24))}</button>`).join('')}
        </div>
      ` : ''}

      <div class="ce-pill-search-wrap" style="margin-bottom:14px;">
        <svg class="ce-pill-search-ico" viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" stroke-width="2" aria-hidden="true"><circle cx="11" cy="11" r="8"/><line x1="21" y1="21" x2="16.65" y2="16.65"/></svg>
        <label for="inpReaderSearch" class="ce-sr-only">Search inside notes</label>
        <input type="search" id="inpReaderSearch" class="ce-pill-search-input" value="${esc(state.notesQuery)}" placeholder="Search concepts, equations, or worked steps..." />
      </div>

      <div id="readerBlocksContainer">
        ${blocks.length
          ? blocks.map((b, i) => renderNoteBlockHtml(b, i)).join('')
          : `<div class="ce-state-box"><h3 class="ce-state-title">No matching note blocks</h3><p class="ce-state-desc">Switch back to All Notes or clear your search filter.</p></div>`}
      </div>

      <div class="ce-skeuo-card" style="display:flex;justify-content:space-between;align-items:center;gap:8px;flex-wrap:wrap;margin-top:16px;">
        <button type="button" class="ce-btn-secondary ce-btn-compact" id="btnReaderPrevCh" ${chIdx === 0 || state.notesMasterMode ? 'disabled' : ''}>Prev Chapter</button>
        <button type="button" class="ce-btn-3d ce-btn-3d-primary" id="btnReaderPracticeQuiz">Practice Chapter ${chNum}</button>
        <button type="button" class="ce-btn-secondary ce-btn-compact" id="btnReaderNextCh" ${chIdx >= chapters.length - 1 || state.notesMasterMode ? 'disabled' : ''}>Next Chapter</button>
      </div>
    `;

    $('selReaderChapter')?.addEventListener('change', (e) => {
      if (e.target.value === 'master') {
        state.notesMasterMode = true;
      } else {
        state.notesMasterMode = false;
        state.notesChapterIdx = Number(e.target.value);
        state.notesStepTag = '';
      }
      renderStudyNotesReader();
    });

    $('readerFormatChips')?.querySelectorAll('[data-rfilt]').forEach((b) => {
      b.addEventListener('click', () => {
        state.notesFilter = b.dataset.rfilt;
        renderStudyNotesReader();
      });
    });

    $('readerSubChips')?.querySelectorAll('[data-rsub]').forEach((b) => {
      b.addEventListener('click', () => {
        state.notesStepTag = b.dataset.rsub;
        renderStudyNotesReader();
      });
    });

    $('inpReaderSearch')?.addEventListener('input', (e) => {
      state.notesQuery = e.target.value;
      renderStudyNotesReader();
      const inp = $('inpReaderSearch');
      if (inp) {
        inp.focus();
        inp.setSelectionRange(inp.value.length, inp.value.length);
      }
    });

    $('btnReaderMarkDone')?.addEventListener('click', () => {
      if (!state.readingProgress[readKey]) {
        state.readingProgress[readKey] = 1;
        saveJson(READING_KEY, state.readingProgress);
        state.stats.xp = (state.stats.xp || 0) + 20;
        saveJson(STATS_KEY, state.stats);
        syncCloudMasteryQuietly();
        api.showToast('Chapter marked complete (+20 XP)');
        renderStudyNotesReader();
      }
    });

    $('btnReaderPrevCh')?.addEventListener('click', () => {
      if (state.notesChapterIdx > 0) {
        state.notesChapterIdx--;
        state.notesStepTag = '';
        renderStudyNotesReader();
        window.scrollTo({ top: 0, behavior: 'instant' });
      }
    });
    $('btnReaderNextCh')?.addEventListener('click', () => {
      if (state.notesChapterIdx < chapters.length - 1) {
        state.notesChapterIdx++;
        state.notesStepTag = '';
        renderStudyNotesReader();
        window.scrollTo({ top: 0, behavior: 'instant' });
      }
    });
    $('btnReaderPracticeQuiz')?.addEventListener('click', () => openChapterRoad(course, chIdx));

    mount.querySelectorAll('[data-copy-code]').forEach((b) => {
      b.addEventListener('click', async () => {
        try {
          await navigator.clipboard.writeText(b.dataset.copyCode);
          api.showToast('Code copied');
        } catch (_) {}
      });
    });

    mount.querySelectorAll('[data-zoom-img]').forEach((b) => {
      b.addEventListener('click', () => {
        openUtilitySheet({
          eyebrow: 'LECTURE DIAGRAM',
          title: b.dataset.zoomCap || 'Figure Preview',
          html: `<figure class="ce-note-figure" style="margin:0;"><img src="${esc(b.dataset.zoomImg)}" alt="${esc(b.dataset.zoomCap)}" width="800" height="480" style="width:100%;height:auto;" /></figure>`,
        });
      });
    });
  }

  // Audio Podcast Player, Visual Video Walkthrough & Source Files Sheets
  function openAudioPodcastSheet(course, ch, chIdx) {
    if (!ch) return;
    const chNum = displayChapterNum(ch, chIdx);
    const subs = resolveSubtopics(ch, chNum);

    const playSubEpisode = (subCode, subTitle) => {
      if (!('speechSynthesis' in window)) {
        api.showToast('Speech synthesis is unavailable in this browser.', 'error');
        return;
      }
      window.speechSynthesis.cancel();
      const blocks = collectChapterNoteBlocks(ch, 'all', subCode, '');
      const script = blocks
        .map((b) => `${txt(b.title)}. ${txt(b.content || b.body || '')}`)
        .join(' ')
        .replace(/\$+/g, '')
        .slice(0, 3600);
      if (!script.trim()) {
        api.showToast('No spoken text in this episode.', 'info');
        return;
      }
      const utter = new SpeechSynthesisUtterance(`${subTitle}. ${script}`);
      utter.lang = isMsMode() ? 'ms-MY' : 'en-US';
      utter.rate = state.ttsRate || 1.0;
      utter.onend = () => { state.ttsSpeaking = false; };
      state.ttsSpeaking = true;
      window.speechSynthesis.speak(utter);
      api.showToast(`Playing: ${subCode || `Ch ${chNum}`} (${state.ttsRate}x)`, 'info');
    };

    openUtilitySheet({
      eyebrow: `AUDIO PODCAST · CHAPTER ${chNum}`,
      title: cleanChapterTitle(ch),
      html: `
        <div style="display:flex;align-items:center;justify-content:space-between;gap:8px;flex-wrap:wrap;margin-bottom:12px;">
          <div class="ce-seg-3" role="group" aria-label="Playback speed">
            ${[0.85, 1.0, 1.25].map((r) => `<button type="button" class="ce-seg-btn ${state.ttsRate === r ? 'active' : ''}" data-tts-rate="${r}">${r}x</button>`).join('')}
          </div>
          <button type="button" class="ce-btn-secondary ce-btn-compact" id="btnStopPodcastNow">Stop Audio</button>
        </div>
        <div class="ce-grouped-card">
          <button type="button" class="ce-grouped-row" data-ep-sub="" data-ep-title="Full Chapter ${chNum} Overview">
            <span class="ce-row-copy"><strong>Episode 0 · Full Chapter ${chNum} Summary</strong><span>Narrates complete chapter notes</span></span>
            <span style="color:var(--ce-primary-ink);font-weight:800;">Play</span>
          </button>
          ${subs.map((s, idx) => `
            <button type="button" class="ce-grouped-row ${idx === subs.length - 1 ? 'ce-grouped-row-last' : ''}" data-ep-sub="${esc(s.code)}" data-ep-title="${esc(`${s.code} ${s.title}`)}">
              <span class="ce-row-copy"><strong>${esc(s.code)} ${esc(s.title)}</strong><span>Subtopic audio lesson</span></span>
              <span style="color:var(--ce-primary-ink);font-weight:800;">Play</span>
            </button>
          `).join('')}
        </div>
      `,
      onMount: (root) => {
        root.querySelectorAll('[data-tts-rate]').forEach((b) => {
          b.addEventListener('click', () => {
            state.ttsRate = Number(b.dataset.ttsRate);
            root.querySelectorAll('[data-tts-rate]').forEach((x) => x.classList.toggle('active', x === b));
          });
        });
        $('btnStopPodcastNow')?.addEventListener('click', () => {
          window.speechSynthesis?.cancel();
          state.ttsSpeaking = false;
        });
        root.querySelectorAll('[data-ep-title]').forEach((b) => {
          b.addEventListener('click', () => playSubEpisode(b.dataset.epSub, b.dataset.epTitle));
        });
      },
    });
  }

  function openVisualVideoWalkthroughSheet(course, ch, chIdx) {
    if (!ch) return;
    const chNum = displayChapterNum(ch, chIdx);
    const blocks = collectChapterNoteBlocks(ch, 'all', '', '');
    let slideIdx = 0;

    openUtilitySheet({
      eyebrow: `VISUAL WALKTHROUGH · CHAPTER ${chNum}`,
      title: cleanChapterTitle(ch),
      html: `<div id="walkthroughStage"></div>`,
      onMount: (root) => {
        const draw = () => {
          const b = blocks[slideIdx] || { title: cleanChapterTitle(ch), content: 'No slides in this chapter.' };
          const searchQ = encodeURIComponent(`${txt(course._rawTitle, 'en')} ${cleanChapterTitle(ch)} ${txt(b.title, 'en')} lecture`);
          root.querySelector('#walkthroughStage').innerHTML = `
            <div style="display:flex;justify-content:space-between;align-items:center;margin-bottom:8px;font-size:12px;font-weight:700;color:var(--ce-text-2);">
              <span>Slide ${slideIdx + 1} of ${Math.max(1, blocks.length)}</span>
              <a href="https://www.youtube.com/results?search_query=${searchQ}" target="_blank" rel="noopener" style="color:var(--ce-blue);">Find Lecture Video &nearr;</a>
            </div>
            ${renderNoteBlockHtml(b, slideIdx)}
            <div style="display:flex;justify-content:space-between;gap:8px;margin-top:10px;">
              <button type="button" class="ce-btn-secondary" id="btnPrevSlide" ${slideIdx === 0 ? 'disabled' : ''}>Previous</button>
              <button type="button" class="ce-btn-3d ce-btn-3d-primary" id="btnNextSlide" ${slideIdx >= blocks.length - 1 ? 'disabled' : ''}>Next Slide</button>
            </div>
          `;
          $('btnPrevSlide')?.addEventListener('click', () => { if (slideIdx > 0) { slideIdx--; draw(); } });
          $('btnNextSlide')?.addEventListener('click', () => { if (slideIdx < blocks.length - 1) { slideIdx++; draw(); } });
        };
        draw();
      },
    });
  }

  function openSourceFilesSheet(course) {
    const figures = [];
    (course.chapters || []).forEach((ch, idx) => {
      const chNum = displayChapterNum(ch, idx);
      for (const b of (ch.noteBlocks || [])) {
        const img = resolveImageSrc(b.imageUrl || b.mediaUrl || b.diagramUrl || '');
        if (img) {
          figures.push({ chNum, title: txt(b.title || b.caption) || `Chapter ${chNum} Diagram`, url: img });
        }
      }
    });

    openUtilitySheet({
      eyebrow: `${course.courseCode || course.id} · SOURCE FILES`,
      title: 'Original Subject Files & Lecture Diagrams',
      html: `
        <div class="ce-btx-dropzone">
          <label for="inpAttachSourceFile" class="ce-field-label">Open a local PDF, Slide Deck, or Image alongside Cloudearn</label>
          <input type="file" id="inpAttachSourceFile" accept=".pdf,image/*,.txt,.md" />
          <div id="localSourcePreview" style="margin-top:10px;"></div>
        </div>
        <div class="ce-field-label">Bundled Course Lecture Diagrams (${figures.length})</div>
        ${figures.length
          ? `<div style="display:grid;grid-template-columns:repeat(auto-fill,minmax(160px,1fr));gap:10px;margin-top:8px;">
              ${figures.slice(0, 24).map((f) => `
                <a href="${esc(f.url)}" target="_blank" rel="noopener" class="ce-chapter-card" style="text-decoration:none;color:inherit;margin:0;padding:8px;">
                  <img src="${esc(f.url)}" alt="${esc(f.title)}" width="200" height="120" loading="lazy" style="width:100%;height:100px;object-fit:cover;border-radius:9px;" />
                  <div style="font-size:11.5px;font-weight:700;margin-top:6px;">Ch ${f.chNum} · ${esc(f.title.slice(0, 38))}</div>
                </a>
              `).join('')}
            </div>`
          : `<div class="ce-sec-sub">No bundled image figures in this course package. Attach a local PDF or image above to inspect it.</div>`}
      `,
      onMount: (root) => {
        root.querySelector('#inpAttachSourceFile')?.addEventListener('change', (e) => {
          const f = e.target.files?.[0];
          if (!f) return;
          const url = URL.createObjectURL(f);
          const box = root.querySelector('#localSourcePreview');
          if (f.type.startsWith('image/')) {
            box.innerHTML = `<img src="${esc(url)}" alt="${esc(f.name)}" width="520" height="320" style="max-width:100%;height:auto;border-radius:10px;" />`;
          } else {
            box.innerHTML = `<a href="${esc(url)}" target="_blank" rel="noopener" class="ce-btn-3d ce-btn-3d-primary">Open ${esc(f.name)} in New Tab</a>`;
          }
        });
      },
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
    startQuizSession({
      id: `${course.id}_chtest_${chNum}`,
      title: `Chapter ${chNum} Test: ${cleanChapterTitle(ch)}`,
      items: pool.map((q) => ({ course, chapter: ch, assessment: dedicated || null, q })),
      primerCards: [],
      timedSec: pool.length * 45,
      passingPercentage: Number(dedicated?.config?.passingPercentage || 70),
      bonusXp: 80,
      courseId: course.id,
      chapterId: ch.id || `ch_${chNum}`,
      mode: 'chapter_test',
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
    $('aiTeacherOutput').innerHTML = 'Select a quick prompt above or ask your own question.';
    openDialog('aiTeacherDialog');
  }

  // Bite-Sized Session Set Chooser (> 12 questions)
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
        Start a shuffled bite-sized set of ${chunkSize} questions, pick a numbered set, or take all ${total} questions.
      </p>
      <button type="button" class="ce-btn-3d ce-btn-3d-primary" id="btnSetQuick10" style="width:100%;margin-bottom:10px;">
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

  // 1:1 TACTILE TWO-STEP QUIZ ENGINE (Select -> Check Answer -> Immediate Feedback Dock)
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
    if (Array.isArray(q.options) && q.options.length > 0) return 'single_choice';
    if (Array.isArray(q.choices) && q.choices.length > 0) return 'single_choice';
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
      startedAtMs: Date.now(),
      bonusXp,
      passingPercentage,
      roundNumber,
      subCode,
      courseId,
      chapterId,
      answered: false,
      selectedSingle: null,
      primerCards: Array.isArray(primerCards) ? primerCards : [],
      primerIdx: 0,
      showingPrimer: Array.isArray(primerCards) && primerCards.length > 0,
      reviewLog: [],
    };
    openQuizOverlay();
  }

  function resumeQuizSession(saved) {
    state.quiz = {
      ...saved,
      startedAtMs: Date.now(),
      answered: false,
      selectedSingle: null,
      showingPrimer: false,
    };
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

  function setQuizBottomDock(html, variant = '') {
    const dock = $('quizBottomDock');
    if (!dock) return;
    dock.className = `ce-quiz-bottomdock ${variant}`.trim();
    dock.innerHTML = `<div class="ce-quiz-bottomdock-inner">${html}</div>`;
  }

  function renderQuizStage() {
    const qz = state.quiz;
    if (!qz) return;
    updateQuizHud();
    const stage = $('quizStage');
    qz.selectedSingle = null;

    // Pre-Round Quick Notes / Primer Cards
    if (qz.showingPrimer && qz.primerCards.length > 0) {
      const card = qz.primerCards[qz.primerIdx];
      const isLast = qz.primerIdx >= qz.primerCards.length - 1;
      const eyebrow = qz.roundNumber > 0
        ? `BEFORE ROUND ${qz.roundNumber} OF 5 · CARD ${qz.primerIdx + 1}/${qz.primerCards.length}`
        : `PRE-QUIZ QUICK NOTES (${qz.primerIdx + 1}/${qz.primerCards.length})`;

      stage.innerHTML = `
        <div class="ce-skeuo-card">
          <div class="ce-eyebrow-status">${esc(eyebrow)}</div>
          <h2 style="margin:4px 0 12px;font-size:19px;">${renderMathAndText(card.title)}</h2>
          <div class="ce-note-prose" style="padding:13px;border-radius:13px;background:var(--ce-surface-2);border:1px solid var(--ce-border);">
            ${renderMathAndText(card.body)}
          </div>
        </div>
      `;
      setQuizBottomDock(`
        <div style="display:flex;justify-content:space-between;gap:10px;">
          <button type="button" class="ce-btn-secondary" id="btnSkipPrimer">Skip Notes</button>
          <button type="button" class="ce-btn-3d ce-btn-3d-primary" id="btnNextPrimer" style="flex:1;">
            ${isLast ? (qz.roundNumber > 0 ? `Ready · Start Quiz (${qz.roundNumber}/5)` : 'Ready · Start Quiz') : 'Next Quick Note'}
          </button>
        </div>
      `);
      $('btnSkipPrimer')?.addEventListener('click', () => { qz.showingPrimer = false; renderQuizStage(); });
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
          <button type="button" class="ce-option-btn" data-opt="${i}" data-correct="${correctIdx}" aria-pressed="false">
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
      `;
    } else if (kind === 'matching') {
      const pairs = Array.isArray(q.pairs)
        ? q.pairs.map((p) => ({ l: txt(p.left || p.prompt || p.term), r: txt(p.right || p.match || p.definition) }))
        : Object.entries(q.matchingPairs || {}).map(([l, r]) => ({ l, r: txt(r) }));
      qz._matchPairs = pairs;
      qz._matched = {};
      qz._activeLeft = 0;
      qz._rightShuffled = [...pairs.map((p) => p.r)].sort(() => Math.random() - 0.5);
      bodyControls = `<div id="matchingMount"></div>`;
    } else if (kind === 'ordering') {
      const itemsList = (q.items || q.steps || q.options || []).map((x, idx) => ({ idx, label: txt(x.text || x) }));
      qz._orderCurrent = [...itemsList].sort(() => Math.random() - 0.5);
      qz._orderExpected = Array.isArray(q.correctOrder) ? q.correctOrder : itemsList.map((x) => x.idx);
      bodyControls = `<div id="orderingMount"></div>`;
    } else {
      const keypadKeys = ['7', '8', '9', '/', '4', '5', '6', '*', '1', '2', '3', '-', '0', '.', 'pi', 'sqrt(', '^', '(', ')', 'DEL'];
      bodyControls = `
        <label for="quizTextAns" class="ce-field-label">Your Answer${q.unit ? ` (Unit: ${esc(txt(q.unit))})` : ''}</label>
        <input class="ce-search-field" id="quizTextAns" placeholder="Enter numerical value, formula, or answer..." autocomplete="off" />
        <div class="ce-math-keypad" role="group" aria-label="Math input keypad">
          ${keypadKeys.map((k) => `<button type="button" class="ce-keypad-btn" data-mkey="${esc(k)}">${esc(k)}</button>`).join('')}
        </div>
      `;
    }

    stage.innerHTML = `
      <div style="font-size:12px;font-weight:800;color:var(--ce-blue);margin-bottom:6px;">${headerMeta}</div>
      <h2 style="margin:0 0 14px;font-size:18.5px;line-height:1.48;">${renderBilingualHtml(promptObj)}</h2>
      ${codeSnippet ? `<pre class="ce-code-pre" style="margin-bottom:12px;"><code>${esc(codeSnippet)}</code></pre>` : ''}
      ${imgSrc ? `<figure class="ce-note-figure" style="margin-bottom:14px;"><img src="${esc(imgSrc)}" alt="Question figure" width="560" height="300" onerror="this.closest('figure').hidden=true" /></figure>` : ''}
      <div id="quizControlsWrap">${bodyControls}</div>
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

      const isLastQ = qz.index >= qz.items.length - 1 || (qz.maxHearts > 0 && qz.hearts <= 0);
      setQuizBottomDock(
        `
          <div style="display:flex;align-items:center;justify-content:space-between;gap:8px;margin-bottom:6px;">
            <strong style="font-size:15.5px;color:${isOk ? 'var(--ce-success)' : 'var(--ce-primary-ink)'};">
              ${isOk ? (isMsMode() ? 'Betul! (+15 XP)' : 'Correct! (+15 XP)') : (isMsMode() ? 'Kurang Tepat' : 'Incorrect')}
            </strong>
            <button type="button" class="ce-btn-secondary" id="btnFeedbackAskAi" style="min-height:34px;padding:4px 10px;font-size:11.5px;">Ask AI Why</button>
          </div>
          ${!isOk && expectedSummary ? `<div style="font-size:13px;font-weight:700;margin-bottom:6px;">${isMsMode() ? 'Jawapan tepat' : 'Correct answer'}: ${esc(expectedSummary)}</div>` : ''}
          ${explanationObj ? `<div class="ce-note-prose" style="font-size:13px;color:var(--ce-text-2);max-height:130px;overflow-y:auto;margin-bottom:10px;">${renderBilingualHtml(explanationObj)}</div>` : ''}
          <button type="button" class="ce-btn-3d ${isOk ? 'ce-btn-3d-success' : 'ce-btn-3d-primary'}" id="btnNextQ" style="width:100%;">
            ${isLastQ ? (isMsMode() ? 'Lihat Keputusan' : 'Finish Quiz') : (isMsMode() ? 'Teruskan' : 'Continue')}
          </button>
        `,
        isOk ? 'is-correct' : 'is-wrong'
      );

      $('btnFeedbackAskAi')?.addEventListener('click', () => {
        $('inpAiTeacherQ').value = `Explain step-by-step why "${expectedSummary}" is the right answer to: ${txt(promptObj, 'en')}`;
        openDialog('aiTeacherDialog');
      });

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

    // Set initial sticky Check Answer dock
    setQuizBottomDock(`
      <button type="button" class="ce-btn-3d ce-btn-3d-navy" id="btnQuizCheck" style="width:100%;" ${kind === 'single_choice' || kind === 'true_false' || kind === 'multi_select' ? 'disabled' : ''}>
        ${isMsMode() ? 'Semak Jawapan' : 'Check Answer'}
      </button>
    `);

    if (kind === 'single_choice' || kind === 'true_false') {
      const btns = Array.from(stage.querySelectorAll('.ce-option-btn[data-opt]'));
      btns.forEach((btn) => {
        btn.addEventListener('click', () => {
          if (qz.answered) return;
          const idx = Number(btn.dataset.opt);
          qz.selectedSingle = idx;
          btns.forEach((b, i) => {
            const sel = i === idx;
            b.classList.toggle('selected', sel);
            b.setAttribute('aria-pressed', String(sel));
          });
          if ($('btnQuizCheck')) $('btnQuizCheck').disabled = false;
        });
      });

      $('btnQuizCheck')?.addEventListener('click', () => {
        if (qz.selectedSingle == null || qz.answered) return;
        const picked = qz.selectedSingle;
        const corr = Number(btns[0]?.dataset.correct || 0);
        const ok = picked === corr;
        btns.forEach((b, idx) => {
          b.disabled = true;
          b.classList.remove('selected');
          if (idx === corr) b.classList.add('correct');
          else if (idx === picked && !ok) b.classList.add('wrong');
        });
        concludeQuestion(ok, btns[picked]?.innerText.trim() || '', btns[corr]?.innerText.trim() || '');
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
          if ($('btnQuizCheck')) $('btnQuizCheck').disabled = pickedSet.size === 0;
        });
      });
      $('btnQuizCheck')?.addEventListener('click', () => {
        if (!pickedSet.size || qz.answered) return;
        const ok = pickedSet.size === corrSet.size && [...corrSet].every((x) => pickedSet.has(x));
        btns.forEach((b, i) => {
          b.disabled = true;
          b.classList.remove('selected');
          if (corrSet.has(i)) b.classList.add('correct');
          else if (pickedSet.has(i)) b.classList.add('wrong');
        });
        concludeQuestion(
          ok,
          [...pickedSet].map((i) => String.fromCharCode(65 + i)).join(', '),
          [...corrSet].map((i) => String.fromCharCode(65 + i)).join(', ')
        );
      });
    } else if (kind === 'matching') {
      const drawMatch = () => {
        const mount = $('matchingMount');
        if (!mount) return;
        const usedVals = new Set(Object.values(qz._matched));
        mount.innerHTML = `
          <div style="display:flex;justify-content:space-between;align-items:center;margin-bottom:8px;">
            <span class="ce-sec-sub">Select a prompt row, then tap its match below:</span>
            <button type="button" class="ce-btn-secondary" id="btnResetMatchPairs" style="min-height:34px;padding:4px 10px;font-size:11.5px;">Reset Pairs</button>
          </div>
          ${qz._matchPairs.map((p, i) => `
            <button type="button" class="ce-match-row ${qz._activeLeft === i ? 'active' : ''}" data-ml="${i}">
              <span style="font-weight:700;">${renderMathAndText(p.l)}</span>
              <span style="font-size:12.5px;color:${qz._matched[i] ? 'var(--ce-success)' : 'var(--ce-muted)'};font-weight:700;">
                ${qz._matched[i] ? esc(qz._matched[i]) : 'Tap to pair...'}
              </span>
            </button>
          `).join('')}
          <div class="ce-field-label" style="margin-top:10px;">Available Matches</div>
          <div class="ce-match-pool">
            ${qz._rightShuffled.map((r, j) => `
              <button type="button" class="ce-match-chip ${usedVals.has(r) ? 'used' : ''}" data-mr="${j}">
                ${renderMathAndText(r)}
              </button>
            `).join('')}
          </div>
        `;
        mount.querySelector('#btnResetMatchPairs')?.addEventListener('click', () => {
          if (qz.answered) return;
          qz._matched = {};
          qz._activeLeft = 0;
          drawMatch();
        });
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
            const nextUnpaired = qz._matchPairs.findIndex((_, idx) => !qz._matched[idx]);
            qz._activeLeft = nextUnpaired >= 0 ? nextUnpaired : null;
            drawMatch();
          });
        });
      };
      drawMatch();
      $('btnQuizCheck')?.addEventListener('click', () => {
        const ok = qz._matchPairs.every((p, i) => qz._matched[i] === p.r);
        concludeQuestion(
          ok,
          `${Object.keys(qz._matched).length}/${qz._matchPairs.length} paired`,
          qz._matchPairs.map((p) => `${p.l} -> ${p.r}`).join('; ')
        );
      });
    } else if (kind === 'ordering') {
      const drawOrder = () => {
        const mount = $('orderingMount');
        if (!mount) return;
        mount.innerHTML = `
          <div class="ce-sec-sub" style="margin-bottom:8px;">Order the steps from first to last using Up and Down:</div>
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
            if (p > 0 && !qz.answered) {
              [qz._orderCurrent[p - 1], qz._orderCurrent[p]] = [qz._orderCurrent[p], qz._orderCurrent[p - 1]];
              drawOrder();
            }
          });
        });
        mount.querySelectorAll('[data-ord-dn]').forEach((b) => {
          b.addEventListener('click', () => {
            const p = Number(b.dataset.ordDn);
            if (p < qz._orderCurrent.length - 1 && !qz.answered) {
              [qz._orderCurrent[p + 1], qz._orderCurrent[p]] = [qz._orderCurrent[p], qz._orderCurrent[p + 1]];
              drawOrder();
            }
          });
        });
      };
      drawOrder();
      $('btnQuizCheck')?.addEventListener('click', () => {
        const curIds = qz._orderCurrent.map((x) => x.idx);
        const ok = curIds.every((v, i) => v === Number(qz._orderExpected[i] ?? i));
        concludeQuestion(ok, curIds.map((x) => x + 1).join(' -> '), qz._orderExpected.map((x) => Number(x) + 1).join(' -> '));
      });
    } else {
      stage.querySelectorAll('[data-mkey]').forEach((btn) => {
        btn.addEventListener('click', () => {
          const inp = $('quizTextAns');
          if (!inp || inp.disabled) return;
          const k = btn.dataset.mkey;
          if (k === 'DEL') inp.value = inp.value.slice(0, -1);
          else inp.value += k;
          inp.focus();
        });
      });

      const checkTyped = () => {
        const rawUser = ($('quizTextAns')?.value || '').trim();
        if (!rawUser || qz.answered) return;
        const expectedTxt = txt(q.numericAnswer ?? q.answer ?? q.correctAnswer ?? '', 'en').trim();
        const acceptable = Array.isArray(q.acceptableAnswers)
          ? q.acceptableAnswers.map((a) => txt(a, 'en').trim().toLowerCase())
          : [];
        let ok = false;

        const normalizedNumStr = rawUser.replace(/,/g, '').replace(/\bpi\b/gi, String(Math.PI));
        const userNum = Number(normalizedNumStr);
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
        concludeQuestion(ok, rawUser, expectedTxt || 'Evaluated against marking criteria');
      };
      $('btnQuizCheck')?.addEventListener('click', checkTyped);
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
              ? { id: it.course.id, courseCode: it.course.courseCode, code: it.course.code, _rawTitle: it.course._rawTitle }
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
    const elapsedSec = Math.max(1, Math.round((Date.now() - (qz.startedAtMs || Date.now())) / 1000));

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
    ].slice(0, 25);

    if (qz.id) {
      state.stats.bestScores = state.stats.bestScores || {};
      state.stats.bestScores[qz.id] = Math.max(state.stats.bestScores[qz.id] || 0, acc);
    }

    let roundDecisionMsg = '';
    if (qz.mode === 'snake_round' && qz.courseId && qz.subCode && qz.roundNumber > 0) {
      const dec = recordNodeRoundMastery(qz.courseId, qz.chapterId, qz.subCode, qz.roundNumber, acc, qz.passingPercentage || 70);
      roundDecisionMsg = dec.passed
        ? (dec.nextRounds >= 5
          ? `Topic ${qz.subCode} Mastered (5/5 Rounds)!`
          : `Round ${qz.roundNumber} Passed! Round ${qz.roundNumber + 1} is now unlocked.`)
        : `Score ${acc}% is below ${qz.passingPercentage || 70}%. Review the answers below and retry Round ${qz.roundNumber}.`;
    }

    saveJson(STATS_KEY, state.stats);
    syncCloudMasteryQuietly();

    const { displayName, session } = getLearnerIdentity();
    api.submitLearnAttempt?.({
      courseId: qz.courseId || '',
      chapterId: qz.chapterId || '',
      assessmentType: qz.mode || 'interactive_quiz',
      quizTitle: qz.title,
      learnerName: displayName,
      score: qz.score,
      total,
      percentage: acc,
      timeTakenSeconds: elapsedSec,
    }, session).catch(() => {});

    $('quizProgBar').style.width = '100%';
    $('quizStage').innerHTML = `
      <div class="ce-skeuo-card" style="text-align:center;padding:22px 16px;">
        <div class="ce-eyebrow-status">${passed ? 'ASSESSMENT PASSED' : 'SESSION COMPLETE'}</div>
        <h2 style="margin:4px 0 8px;font-size:26px;">${qz.score} / ${total} (${acc}%)</h2>
        <p style="color:var(--ce-text-2);margin:0 0 8px;">+${earned} XP earned · Time: ${elapsedSec}s · Target: ${qz.passingPercentage || 70}%</p>
        ${roundDecisionMsg ? `<p style="font-weight:800;color:${passed ? 'var(--ce-success)' : 'var(--ce-primary-ink)'};margin:0;">${esc(roundDecisionMsg)}</p>` : ''}
      </div>

      <h3 class="ce-sec-title" style="margin:16px 0 10px;">Answer Review (${qz.reviewLog.length})</h3>
      ${qz.reviewLog.map((r, i) => `
        <div class="ce-chapter-card">
          <div style="font-size:11.5px;font-weight:800;color:${r.ok ? 'var(--ce-success)' : 'var(--ce-primary-ink)'};margin-bottom:4px;">
            Q${i + 1} · ${r.ok ? 'CORRECT' : 'INCORRECT'}
          </div>
          <div style="font-weight:700;margin-bottom:6px;">${renderMathAndText(r.prompt)}</div>
          <div style="font-size:12.5px;color:var(--ce-text-2);">Your answer: <strong>${esc(r.userAns)}</strong></div>
          ${!r.ok && r.expectedAns ? `<div style="font-size:12.5px;color:var(--ce-success);margin-top:2px;">Correct answer: <strong>${esc(r.expectedAns)}</strong></div>` : ''}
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

    setQuizBottomDock(`
      <div style="display:flex;gap:10px;">
        <button type="button" class="ce-btn-secondary" id="btnRetrySameQuiz" style="flex:1;">Retry Set</button>
        <button type="button" class="ce-btn-3d ce-btn-3d-primary" id="btnFinishClose" style="flex:1;">Done</button>
      </div>
    `);

    $('btnRetrySameQuiz')?.addEventListener('click', () => startQuizSession(replayCfg));
    $('btnFinishClose')?.addEventListener('click', () => {
      $('quizOverlay').hidden = true;
      state.quiz = null;
      renderAll();
    });
  }

  // TAB 3: PLAY CENTER, CONFIG SHEETS, DUEL ARENA & 15 LABS
  function launchDailyGoalDrill() {
    const today = new Date().toISOString().slice(0, 10);
    const already = state.stats.dailyDoneDate === today;
    const pool = collectQuestions(state.playScope, state.playDifficulty);
    startQuizSession({
      title: 'Daily Goal Drill',
      items: pool.slice(0, state.dailyConfig.count),
      mode: 'daily',
      timedSec: state.dailyConfig.timedSec,
      bonusXp: already ? 25 : 100,
    });
  }

  function renderPlayView() {
    const lvl = Math.floor((state.stats.xp || 0) / 250) + 1;
    const acc = state.stats.totalQ > 0 ? Math.round((state.stats.correct / state.stats.totalQ) * 100) : 0;
    $('playHeaderXpPill').textContent = `${state.stats.xp || 0} XP · Lv ${lvl}`;
    $('playStreakTileTxt').textContent = `Streak (${state.stats.streak || 1}d)`;
    $('mistakeCountBadge').textContent = String(state.mistakes.length);
    $('perfXpVal').textContent = String(state.stats.xp || 0);
    $('perfAccVal').textContent = `${acc}%`;
    $('perfQuizzesVal').textContent = String(state.stats.quizzes || 0);

    const pool = collectQuestions(state.playScope, state.playDifficulty);
    $('playPoolCountBadge').textContent = `${pool.length} Qs`;

    const today = new Date().toISOString().slice(0, 10);
    const dailyDone = state.stats.dailyDoneDate === today;
    $('dailyDoneBadge').textContent = dailyDone ? 'COMPLETED TODAY (+100 XP)' : 'DAILY CHALLENGE';
    $('dailyStatusText').textContent = `${state.dailyConfig.count} mixed questions${state.dailyConfig.timedSec ? ` · ${state.dailyConfig.timedSec}s timer` : ''} · +100 Bonus XP.`;
    $('btnPlayDaily').textContent = dailyDone ? 'Practice Again' : 'Start Drill';

    const chipsEl = $('playScopeChips');
    const scopes = [
      { id: 'all', label: 'All Subjects' },
      ...state.courses.map((c) => ({ id: c.id, label: c.courseCode || c.code || txt(c._rawTitle).slice(0, 14) })),
    ];
    chipsEl.innerHTML = scopes.map((s) => `
      <button type="button" class="ce-chip ce-chip-sm ${state.playScope === s.id ? 'active' : ''}" data-scope="${esc(s.id)}" aria-pressed="${state.playScope === s.id}">
        ${esc(s.label)}
      </button>
    `).join('');
    chipsEl.querySelectorAll('[data-scope]').forEach((b) => {
      b.addEventListener('click', () => {
        state.playScope = b.dataset.scope;
        renderPlayView();
      });
    });

    document.querySelectorAll('#playDiffChips [data-pdiff]').forEach((b) => {
      const on = b.dataset.pdiff === state.playDifficulty;
      b.classList.toggle('active', on);
      b.setAttribute('aria-pressed', String(on));
    });

    document.querySelectorAll('.ce-ws-pill[data-ws]').forEach((b) => {
      b.classList.toggle('active', b.dataset.ws === state.activeWorkspace);
    });
    renderActiveWorkspace();
  }

  function openModeConfigSheet(kind = 'daily') {
    const isDaily = kind === 'daily';
    const isExam = kind === 'exam';
    let qCount = isExam ? 20 : isDaily ? state.dailyConfig.count : state.quickConfig.count;
    let timerSec = isExam ? 900 : isDaily ? state.dailyConfig.timedSec : state.quickConfig.timedSec;

    openUtilitySheet({
      eyebrow: isExam ? 'EXAM SIMULATOR CONFIG' : isDaily ? 'DAILY GOAL CONFIG' : 'QUICK DRILL CONFIG',
      title: isExam ? 'Configure Timed Exam Paper' : isDaily ? 'Customize Daily Goal Drill' : 'Customize Quick Drill',
      html: `
        <div class="ce-form-stack">
          <div>
            <div class="ce-field-label">Number of Questions</div>
            <div class="ce-chips" id="cfgCountPills">
              ${[5, 10, 15, 20, 30].map((n) => `<button type="button" class="ce-chip ce-chip-sm ${qCount === n ? 'active' : ''}" data-cfg-n="${n}">${n} Qs</button>`).join('')}
            </div>
          </div>
          <div>
            <div class="ce-field-label">Time Limit</div>
            <div class="ce-chips" id="cfgTimePills">
              ${[
                [0, 'No Timer'],
                [90, '90 sec'],
                [200, '3.3 min'],
                [600, '10 min'],
                [900, '15 min'],
              ].map(([sec, lbl]) => `<button type="button" class="ce-chip ce-chip-sm ${timerSec === sec ? 'active' : ''}" data-cfg-t="${sec}">${lbl}</button>`).join('')}
            </div>
          </div>
          <div class="ce-dialog-actions">
            <button type="button" class="ce-btn-secondary" data-close-dialog="utilityDialog">Cancel</button>
            <button type="button" class="ce-btn-3d ce-btn-3d-primary" id="btnApplyLaunchCfg">Save &amp; Start</button>
          </div>
        </div>
      `,
      onMount: (root) => {
        root.querySelectorAll('[data-cfg-n]').forEach((b) => {
          b.addEventListener('click', () => {
            qCount = Number(b.dataset.cfgN);
            root.querySelectorAll('[data-cfg-n]').forEach((x) => x.classList.toggle('active', x === b));
          });
        });
        root.querySelectorAll('[data-cfg-t]').forEach((b) => {
          b.addEventListener('click', () => {
            timerSec = Number(b.dataset.cfgT);
            root.querySelectorAll('[data-cfg-t]').forEach((x) => x.classList.toggle('active', x === b));
          });
        });
        $('btnApplyLaunchCfg')?.addEventListener('click', () => {
          closeDialog('utilityDialog');
          const pool = collectQuestions(state.playScope, state.playDifficulty);
          if (isDaily) {
            state.dailyConfig = { count: qCount, timedSec: timerSec };
            renderPlayView();
            launchDailyGoalDrill();
          } else if (isExam) {
            startQuizSession({
              title: `Exam Simulator (${qCount} Qs)`,
              items: pool.slice(0, qCount),
              mode: 'exam',
              timedSec: timerSec,
              bonusXp: 100,
            });
          } else {
            state.quickConfig = { count: qCount, timedSec: timerSec };
            startQuizSession({
              title: `Quick Drill (${qCount} Qs)`,
              items: pool.slice(0, qCount),
              mode: 'quick_drill',
              timedSec: timerSec,
              bonusXp: 40,
            });
          }
        });
      },
    });
  }

  function openQuizDuelArenaSheet() {
    const pool = collectQuestions(state.playScope, state.playDifficulty);
    openUtilitySheet({
      eyebrow: '1V1 LIVE QUIZ DUEL',
      title: 'Host or Join a Shared Quiz Duel',
      html: `
        <div class="ce-skeuo-card">
          <div class="ce-eyebrow-status">HOST NEW DUEL</div>
          <p class="ce-sec-sub" style="margin-bottom:12px;">Generate a live cloud share code with 10 questions from your selected subject filter so classmates answer the exact same set.</p>
          <button type="button" class="ce-btn-3d ce-btn-3d-primary" id="btnCreateCloudDuel" style="width:100%;" ${pool.length ? '' : 'disabled'}>Generate Live Duel Code</button>
          <div id="duelCreatedBox" style="margin-top:12px;"></div>
        </div>
        <form id="frmJoinDuelInline" class="ce-skeuo-card" style="margin-bottom:0;">
          <div class="ce-eyebrow-status">JOIN FRIEND'S DUEL CODE</div>
          <div style="display:flex;gap:8px;margin-top:8px;">
            <label for="inpDuelJoinCode" class="ce-sr-only">Duel code</label>
            <input id="inpDuelJoinCode" class="ce-search-field" placeholder="Paste code (e.g. qz_...) or link" required style="flex:1;" />
            <button type="submit" class="ce-btn-secondary">Join</button>
          </div>
        </form>
      `,
      onMount: (root) => {
        let hostedSet = null;
        let hostedCode = '';
        root.querySelector('#btnCreateCloudDuel')?.addEventListener('click', async (e) => {
          const btn = e.currentTarget;
          btn.disabled = true;
          btn.textContent = 'Publishing duel...';
          hostedSet = [...pool].sort(() => Math.random() - 0.5).slice(0, 10);
          hostedCode = `qz_local_${Math.random().toString(36).slice(2, 7)}`;
          try {
            const res = await api.publishSharedLearnQuiz({
              title: 'Cloudearn 1v1 Quiz Duel',
              questions: hostedSet.map((x) => x.q),
            }, api.getSession());
            if (res?.code) hostedCode = res.code;
          } catch (_) {}
          const shareLink = `https://cloudearn.bytex.work/?quiz=${encodeURIComponent(hostedCode)}`;
          navigator.clipboard?.writeText?.(shareLink).catch(() => {});
          root.querySelector('#duelCreatedBox').innerHTML = `
            <div style="padding:12px;border-radius:12px;background:var(--ce-surface-2);border:1px solid var(--ce-success);">
              <div style="font-size:11.5px;color:var(--ce-success);font-weight:800;">LIVE DUEL READY (LINK COPIED)</div>
              <div style="font:800 17px/1.4 var(--font-mono);margin:4px 0;">${esc(hostedCode)}</div>
              <div style="font-size:12px;color:var(--ce-text-2);word-break:break-all;margin-bottom:10px;">${esc(shareLink)}</div>
              <button type="button" class="ce-btn-3d ce-btn-3d-success" id="btnStartHostedDuelRun" style="width:100%;">Start My Duel Run (120s)</button>
            </div>
          `;
          btn.textContent = 'Regenerate Code';
          btn.disabled = false;
          $('btnStartHostedDuelRun')?.addEventListener('click', () => {
            closeDialog('utilityDialog');
            startQuizSession({
              id: `duel_${hostedCode}`,
              title: `1v1 Duel · ${hostedCode}`,
              items: hostedSet,
              mode: 'duel',
              timedSec: 120,
              bonusXp: 90,
              preserveOrder: true,
            });
          });
        });

        root.querySelector('#frmJoinDuelInline')?.addEventListener('submit', (e) => {
          e.preventDefault();
          const val = root.querySelector('#inpDuelJoinCode')?.value;
          closeDialog('utilityDialog');
          openSharedQuizCode(val);
        });
      },
    });
  }

  function openStreakQuestsSheet() {
    const goal = Number(localStorage.getItem('cdx_learn_xp_goal') || 100);
    const today = new Date().toISOString().slice(0, 10);
    const dailyDone = state.stats.dailyDoneDate === today;
    const readCount = Object.keys(state.readingProgress || {}).length;
    const masteredNodes = countMasteredNodesTotal();

    openUtilitySheet({
      eyebrow: 'STREAK & DAILY QUESTS',
      title: `${state.stats.streak || 1}-Day Learning Streak`,
      html: `
        <div class="ce-skeuo-card">
          <div style="display:flex;justify-content:space-between;margin-bottom:6px;font-size:13px;">
            <strong>Daily XP Target (${goal} XP)</strong>
            <span>Total: ${state.stats.xp || 0} XP</span>
          </div>
          <div class="ce-prog-track"><div class="ce-prog-fill" style="width:${Math.min(100, Math.round(((state.stats.xp || 0) % goal) / goal * 100 || (state.stats.xp >= goal ? 100 : 8)))}%;"></div></div>
        </div>
        <div class="ce-grouped-card">
          <div class="ce-grouped-row ce-grouped-static">
            <span class="ce-row-copy"><strong>Complete Today's Daily Goal Drill</strong><span>Earn +100 Bonus XP</span></span>
            <span style="font-weight:800;color:${dailyDone ? 'var(--ce-success)' : 'var(--ce-text-2)'};">${dailyDone ? 'Done' : 'Pending'}</span>
          </div>
          <div class="ce-grouped-row ce-grouped-static">
            <span class="ce-row-copy"><strong>Read &amp; Complete a Chapter Note</strong><span>${readCount} chapter(s) completed</span></span>
            <span style="font-weight:800;color:${readCount > 0 ? 'var(--ce-success)' : 'var(--ce-text-2)'};">${readCount > 0 ? 'Active' : '0/1'}</span>
          </div>
          <div class="ce-grouped-row ce-grouped-static ce-grouped-row-last">
            <span class="ce-row-copy"><strong>Master a 5-Round Subtopic Node</strong><span>${masteredNodes} subtopic(s) at 5/5 rounds</span></span>
            <span style="font-weight:800;color:${masteredNodes > 0 ? 'var(--ce-success)' : 'var(--ce-text-2)'};">${masteredNodes} Done</span>
          </div>
        </div>
      `,
    });
  }

  async function openLeaderboardSheet() {
    const { displayName } = getLearnerIdentity();
    openUtilitySheet({
      eyebrow: 'LIVE RANKINGS',
      title: 'Cloudearn Leaderboard',
      html: `<div class="ce-sec-sub">Loading verified quiz attempts...</div>`,
    });
    const attempts = await api.fetchLearnAttempts();
    const byLearner = new Map();
    byLearner.set(displayName, {
      name: displayName,
      xp: state.stats.xp || 0,
      quizzes: state.stats.quizzes || 0,
      isMe: true,
    });
    attempts.forEach((a) => {
      const nm = String(a.learnerName || a.participantName || '').trim();
      if (!nm || nm === 'Guest') return;
      const cur = byLearner.get(nm) || { name: nm, xp: 0, quizzes: 0, isMe: nm === displayName };
      cur.quizzes += 1;
      cur.xp = Math.max(cur.xp, cur.xp + Number(a.score || 0) * 15);
      byLearner.set(nm, cur);
    });
    const ranked = Array.from(byLearner.values()).sort((a, b) => b.xp - a.xp).slice(0, 15);
    if ($('utilityDialog')?.open && $('utilityDialogTitle')?.textContent === 'Cloudearn Leaderboard') {
      $('utilityDialogBody').innerHTML = `
        <div class="ce-grouped-card">
          ${ranked.map((r, idx) => `
            <div class="ce-grouped-row ce-grouped-static ${idx === ranked.length - 1 ? 'ce-grouped-row-last' : ''}" style="${r.isMe ? 'background:var(--ce-primary-soft);' : ''}">
              <span class="ce-row-copy">
                <strong>#${idx + 1} · ${esc(r.name)}${r.isMe ? ' (You)' : ''}</strong>
                <span>${r.quizzes} quiz session(s)</span>
              </span>
              <strong style="color:var(--ce-warning);">${r.xp} XP</strong>
            </div>
          `).join('')}
        </div>
      `;
    }
  }

  function openFlashcardsSheet() {
    const items = collectQuestions(state.playScope, state.playDifficulty).slice(0, 30);
    if (!items.length) {
      api.showToast('No flashcards available for this filter.', 'info');
      return;
    }
    let idx = 0;
    let flipped = false;

    openUtilitySheet({
      eyebrow: 'SM-2 SPACED REPETITION',
      title: 'Flashcards & Smart Revision',
      html: `<div id="fcModalMount"></div>`,
      onMount: (root) => {
        const draw = () => {
          const it = items[idx];
          const qId = it.q.id || `fc_${idx}`;
          const front = it.q.question || it.q.prompt;
          const opts = (it.q.options || []).map((o) => (typeof o === 'object' ? (o.text || o) : o));
          const cIdx = resolveSingleChoiceCorrectIdx(it.q, opts.map((o) => txt(o, 'en')));
          const back = opts[cIdx] || it.q.answer || it.q.correctAnswer || it.q.explanation || 'Review chapter notes';
          const cardMeta = state.sm2Cards[qId];

          root.querySelector('#fcModalMount').innerHTML = `
            <div style="display:flex;justify-content:space-between;align-items:center;font-size:12.5px;font-weight:700;">
              <span>Card ${idx + 1} of ${items.length}</span>
              <span style="color:var(--ce-muted);">${cardMeta ? `Next review: ${cardMeta.interval}d` : 'New card'}</span>
            </div>
            <button type="button" class="ce-flashcard" id="btnFlipCardModal">
              <span class="ce-eyebrow-status">${flipped ? 'ANSWER & RATIONALE' : 'TAP TO FLIP CARD'}</span>
              <div style="font-size:16.5px;font-weight:700;margin-top:6px;">${renderBilingualHtml(flipped ? back : front)}</div>
              ${flipped && it.q.explanation ? `<div style="font-size:13px;color:var(--ce-text-2);margin-top:10px;">${renderBilingualHtml(it.q.explanation)}</div>` : ''}
            </button>
            <div style="display:grid;grid-template-columns:repeat(4,1fr);gap:8px;">
              <button type="button" class="ce-btn-secondary ce-btn-compact" id="btnFcPrevModal">Prev</button>
              <button type="button" class="ce-btn-secondary ce-btn-compact" data-sm2-m="1">Again 1d</button>
              <button type="button" class="ce-btn-secondary ce-btn-compact" data-sm2-m="3">Good 3d</button>
              <button type="button" class="ce-btn-3d ce-btn-3d-primary" data-sm2-m="7">Easy 7d</button>
            </div>
          `;
          $('btnFlipCardModal')?.addEventListener('click', () => { flipped = !flipped; draw(); });
          $('btnFcPrevModal')?.addEventListener('click', () => { idx = (idx - 1 + items.length) % items.length; flipped = false; draw(); });
          root.querySelectorAll('[data-sm2-m]').forEach((b) => {
            b.addEventListener('click', () => {
              state.sm2Cards[qId] = { interval: Number(b.dataset.sm2M), updatedAtMs: Date.now() };
              saveJson(SM2_KEY, state.sm2Cards);
              idx = (idx + 1) % items.length;
              flipped = false;
              draw();
            });
          });
        };
        draw();
      },
    });
  }

  function openMistakeClinicSheet(filterCourseId = 'all') {
    openUtilitySheet({
      eyebrow: 'TARGETED REMEDIATION',
      title: 'Mistake Clinic',
      html: `<div id="clinicSheetMount"></div>`,
      onMount: (root) => {
        const draw = () => {
          const list = filterCourseId === 'all'
            ? state.mistakes
            : state.mistakes.filter((m) => m.course?.id === filterCourseId);
          const mount = root.querySelector('#clinicSheetMount');
          if (!list.length) {
            mount.innerHTML = `<div class="ce-state-box" style="margin:0;"><h3 class="ce-state-title">Zero unresolved mistakes</h3><p class="ce-state-desc">Any missed quiz question appears here automatically so you can master every weak spot.</p></div>`;
            return;
          }
          mount.innerHTML = `
            <div style="display:flex;justify-content:space-between;gap:8px;flex-wrap:wrap;margin-bottom:12px;">
              <button type="button" class="ce-btn-secondary ce-btn-compact" id="btnClearAllMistakesSheet">Clear All</button>
              <button type="button" class="ce-btn-3d ce-btn-3d-primary" id="btnRetestMistakesSheet">Retest ${list.length} Question${list.length === 1 ? '' : 's'}</button>
            </div>
            ${list.slice(0, 15).map((m, i) => `
              <div class="ce-chapter-card" style="display:flex;justify-content:space-between;align-items:flex-start;gap:10px;">
                <div style="font-size:13.2px;flex:1;"><strong>${i + 1}.</strong> ${renderMathAndText(txt(m.q?.question || m.q?.prompt))}</div>
                <button type="button" class="ce-btn-secondary" data-resolve-m="${i}" style="min-height:34px;padding:4px 9px;font-size:11.5px;">Mark Resolved</button>
              </div>
            `).join('')}
          `;
          $('btnClearAllMistakesSheet')?.addEventListener('click', () => {
            state.mistakes = filterCourseId === 'all' ? [] : state.mistakes.filter((m) => m.course?.id !== filterCourseId);
            saveJson(MISTAKES_KEY, state.mistakes);
            draw();
            renderAll();
          });
          $('btnRetestMistakesSheet')?.addEventListener('click', () => {
            closeDialog('utilityDialog');
            startQuizSession({
              title: `Mistake Clinic (${Math.min(15, list.length)} Qs)`,
              items: list.slice(0, 15),
              mode: 'mistake_clinic',
              bonusXp: 50,
            });
          });
          mount.querySelectorAll('[data-resolve-m]').forEach((b) => {
            b.addEventListener('click', () => {
              const targetItem = list[Number(b.dataset.resolveM)];
              state.mistakes = state.mistakes.filter((x) => x !== targetItem);
              saveJson(MISTAKES_KEY, state.mistakes);
              draw();
              renderAll();
            });
          });
        };
        draw();
      },
    });
  }

  // Hands-on Engineering Workspaces (7 Math Labs + 4 Physics/Logic Simulators + 4 CodeLab + Formula Arcade)
  function renderActiveWorkspace() {
    const stage = $('playLabStage');
    if (!stage) return;
    if (state.activeWorkspace === 'mathlabs') return renderMathLabsWorkspace(stage);
    if (state.activeWorkspace === 'simulators') return renderSimulatorsWorkspace(stage);
    if (state.activeWorkspace === 'codelab') return renderCodeLabWorkspace(stage);
    if (state.activeWorkspace === 'arcade') return renderFormulaArcadeWorkspace(stage);
  }

  function renderFormulaArcadeWorkspace(stage) {
    const pairs = [
      ['Ohm\'s Law', 'V = I * R'],
      ['Derivative of x^n', 'n * x^(n - 1)'],
      ['Quadratic Discriminant', 'b^2 - 4ac'],
      ['Electrical Power', 'P = V * I'],
    ];
    let tiles = pairs.flatMap(([a, b], idx) => [
      { id: `L${idx}`, pair: idx, text: a },
      { id: `R${idx}`, pair: idx, text: b },
    ]).sort(() => Math.random() - 0.5);
    let picked = null;
    const matched = new Set();

    const draw = () => {
      stage.innerHTML = `
        <div style="display:flex;justify-content:space-between;align-items:center;margin-bottom:10px;">
          <strong style="font-size:13.5px;">Formula Speed Match (${matched.size}/${pairs.length} Matched)</strong>
          <button type="button" class="ce-btn-secondary" id="btnResetArcade" style="min-height:36px;padding:5px 11px;font-size:12px;">New Board</button>
        </div>
        <div style="display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:8px;">
          ${tiles.map((t) => {
            const isDone = matched.has(t.pair);
            const isSel = picked?.id === t.id;
            return `
              <button
                type="button"
                class="ce-option-btn ${isSel ? 'selected' : ''} ${isDone ? 'correct' : ''}"
                style="margin:0;min-height:56px;justify-content:center;text-align:center;"
                data-arc-id="${t.id}"
                ${isDone ? 'disabled' : ''}
              >
                <code>${esc(t.text)}</code>
              </button>
            `;
          }).join('')}
        </div>
      `;
      $('btnResetArcade')?.addEventListener('click', () => renderFormulaArcadeWorkspace(stage));
      stage.querySelectorAll('[data-arc-id]').forEach((btn) => {
        btn.addEventListener('click', () => {
          const tile = tiles.find((x) => x.id === btn.dataset.arcId);
          if (!tile) return;
          if (!picked) {
            picked = tile;
            draw();
            return;
          }
          if (picked.id === tile.id) {
            picked = null;
            draw();
            return;
          }
          if (picked.pair === tile.pair) {
            matched.add(tile.pair);
            picked = null;
            if (matched.size === pairs.length) {
              state.stats.xp = (state.stats.xp || 0) + 25;
              saveJson(STATS_KEY, state.stats);
              api.showToast('Board cleared! +25 Arcade XP');
              renderPlayView();
              return;
            }
          } else {
            picked = null;
          }
          draw();
        });
      });
    };
    draw();
  }

  function renderMathLabsWorkspace(stage) {
    const tabs = ['Complex Numbers', 'Matrix 2x2', 'Graph Plotter', 'Vector 3D', 'Unit Converter', 'Statistics', 'DC Circuits'];
    stage.innerHTML = `
      <div class="ce-chips" role="group" aria-label="Math lab tools">
        ${tabs.map((t, i) => `<button type="button" class="ce-chip ce-chip-sm ${state.mathLabTab === i ? 'active' : ''}" data-mlab="${i}" aria-pressed="${state.mathLabTab === i}">${t}</button>`).join('')}
      </div>
      <div id="mathLabInner"></div>
    `;
    stage.querySelectorAll('[data-mlab]').forEach((b) => {
      b.addEventListener('click', () => { state.mathLabTab = Number(b.dataset.mlab); renderMathLabsWorkspace(stage); });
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
        else { const den = r2 * r2 + i2 * i2 || 1; rr = (r1 * r2 + i1 * i2) / den; ri = (i1 * r2 - r1 * i2) / den; }
        const mod = Math.hypot(rr, ri);
        const argDeg = (Math.atan2(ri, rr) * 180) / Math.PI;
        box.innerHTML = `
          <div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(120px,1fr));gap:8px;margin-bottom:10px;">
            <label class="ce-field-label">Re(z1)<input type="number" class="ce-search-field" id="cxR1" value="${r1}" /></label>
            <label class="ce-field-label">Im(z1)<input type="number" class="ce-search-field" id="cxI1" value="${i1}" /></label>
            <label class="ce-field-label">Op
              <select class="ce-select-compact" id="cxOp" style="width:100%;">
                ${['+', '-', '*', '/'].map((o) => `<option value="${o}" ${op === o ? 'selected' : ''}>z1 ${o} z2</option>`).join('')}
              </select>
            </label>
            <label class="ce-field-label">Re(z2)<input type="number" class="ce-search-field" id="cxR2" value="${r2}" /></label>
            <label class="ce-field-label">Im(z2)<input type="number" class="ce-search-field" id="cxI2" value="${i2}" /></label>
          </div>
          <div style="font-weight:700;font-size:13px;margin-bottom:10px;">Result: <code>${rr.toFixed(2)} ${ri >= 0 ? '+' : '-'} ${Math.abs(ri).toFixed(2)}i</code> · |z| = <code>${mod.toFixed(2)}</code> · arg = <code>${argDeg.toFixed(1)} deg</code></div>
          <canvas id="argandCvs" width="480" height="200" class="ce-lab-canvas"></canvas>
        `;
        const ctx = $('argandCvs').getContext('2d');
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
        plotVec(r1, i1, '#58A9F2'); plotVec(r2, i2, '#F5C438'); plotVec(rr, ri, '#27B86A');
        ['cxR1', 'cxI1', 'cxR2', 'cxI2', 'cxOp'].forEach((id) => {
          $(id)?.addEventListener('change', () => {
            r1 = parseFloat($('cxR1').value) || 0; i1 = parseFloat($('cxI1').value) || 0;
            r2 = parseFloat($('cxR2').value) || 0; i2 = parseFloat($('cxI2').value) || 0;
            op = $('cxOp').value; draw();
          });
        });
      };
      draw();
    } else if (t === 1) {
      let a11 = 2, a12 = 1, a21 = 4, a22 = 3;
      const draw = () => {
        const det = a11 * a22 - a12 * a21;
        const invTxt = Math.abs(det) < 1e-9
          ? 'Singular matrix (det = 0)'
          : `[ ${(a22 / det).toFixed(2)}, ${(-a12 / det).toFixed(2)} ; ${(-a21 / det).toFixed(2)}, ${(a11 / det).toFixed(2)} ]`;
        box.innerHTML = `
          <div style="display:grid;grid-template-columns:1fr 1fr;gap:8px;max-width:280px;margin-bottom:10px;">
            <label class="ce-field-label">a11<input type="number" class="ce-search-field" id="m11" value="${a11}" /></label>
            <label class="ce-field-label">a12<input type="number" class="ce-search-field" id="m12" value="${a12}" /></label>
            <label class="ce-field-label">a21<input type="number" class="ce-search-field" id="m21" value="${a21}" /></label>
            <label class="ce-field-label">a22<input type="number" class="ce-search-field" id="m22" value="${a22}" /></label>
          </div>
          <div style="font-size:13px;line-height:1.6;">
            <div><code>det(A) = ${det.toFixed(2)}</code> · Trace = <code>${(a11 + a22).toFixed(2)}</code></div>
            <div><code>A^-1 = ${esc(invTxt)}</code></div>
          </div>
        `;
        ['m11', 'm12', 'm21', 'm22'].forEach((id) => {
          $(id)?.addEventListener('change', () => {
            a11 = parseFloat($('m11').value) || 0; a12 = parseFloat($('m12').value) || 0;
            a21 = parseFloat($('m21').value) || 0; a22 = parseFloat($('m22').value) || 0; draw();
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
              <select id="gpFn" class="ce-select-compact" style="width:100%;">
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
        const ctx = $('gpCvs').getContext('2d');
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
          <div style="font-size:13px;line-height:1.6;">
            <div>Dot <code>v1 . v2 = ${dot.toFixed(2)}</code> · Angle = <code>${deg.toFixed(1)} deg</code></div>
            <div>Cross <code>v1 x v2 = (${cx.toFixed(1)}, ${cy.toFixed(1)}, ${cz.toFixed(1)})</code></div>
          </div>
        `;
        ['vx1', 'vy1', 'vz1', 'vx2', 'vy2', 'vz2'].forEach((id) => {
          $(id)?.addEventListener('change', () => {
            x1 = parseFloat($('vx1').value) || 0; y1 = parseFloat($('vy1').value) || 0; z1 = parseFloat($('vz1').value) || 0;
            x2 = parseFloat($('vx2').value) || 0; y2 = parseFloat($('vy2').value) || 0; z2 = parseFloat($('vz2').value) || 0; draw();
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
          <div style="font-weight:700;font-size:13px;"><code>${esc(res)}</code></div>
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
          <div style="margin-top:10px;font-size:13px;line-height:1.6;">
            <code>n = ${nums.length}</code> · Mean = <code>${mean.toFixed(3)}</code> · Median = <code>${Number(med || 0).toFixed(3)}</code> · Std Dev = <code>${Math.sqrt(variance).toFixed(3)}</code>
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
        box.innerHTML = `
          <div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(120px,1fr));gap:8px;margin-bottom:10px;">
            <label class="ce-field-label">Source V (V)<input type="number" id="elV" class="ce-search-field" value="${v}" /></label>
            <label class="ce-field-label">R1 (Ohm)<input type="number" id="elR1" class="ce-search-field" value="${r1}" /></label>
            <label class="ce-field-label">R2 (Ohm)<input type="number" id="elR2" class="ce-search-field" value="${r2}" /></label>
            <label class="ce-field-label">Topology
              <select id="elTop" class="ce-select-compact" style="width:100%;">
                <option value="ser" ${!par ? 'selected' : ''}>Series</option>
                <option value="par" ${par ? 'selected' : ''}>Parallel</option>
              </select>
            </label>
          </div>
          <div style="font-weight:700;font-size:13px;"><code>R_eq = ${req.toFixed(2)} Ohm</code> · <code>I = ${(iTot * 1000).toFixed(2)} mA</code> · <code>P = ${(v * iTot).toFixed(3)} W</code></div>
        `;
        ['elV', 'elR1', 'elR2', 'elTop'].forEach((id) => {
          $(id)?.addEventListener('change', () => {
            v = parseFloat($('elV').value) || 0; r1 = parseFloat($('elR1').value) || 1; r2 = parseFloat($('elR2').value) || 1;
            par = $('elTop').value === 'par'; draw();
          });
        });
      };
      draw();
    }
  }

  function renderSimulatorsWorkspace(stage) {
    const tabs = ['Logic Gates', 'Oscilloscope', 'LED Breadboard', 'Projectile'];
    stage.innerHTML = `
      <div class="ce-chips" role="group" aria-label="Physics and logic simulators">
        ${tabs.map((t, i) => `<button type="button" class="ce-chip ce-chip-sm ${state.simTab === i ? 'active' : ''}" data-simtab="${i}" aria-pressed="${state.simTab === i}">${t}</button>`).join('')}
      </div>
      <div id="simInner"></div>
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
          <div class="ce-chips">${['AND', 'OR', 'NOT', 'NAND', 'NOR', 'XOR', 'XNOR'].map((g) => `<button type="button" class="ce-chip ce-chip-sm ${g === gate ? 'active' : ''}" data-g="${g}">${g}</button>`).join('')}</div>
          <div style="display:flex;align-items:center;justify-content:space-around;padding:12px;border-radius:14px;background:var(--ce-surface-2);margin-bottom:10px;">
            <div style="display:flex;flex-direction:column;gap:8px;">
              <button type="button" class="ce-gate-toggle ${a ? 'high' : ''}" id="btnLgA">A = ${a}</button>
              ${gate !== 'NOT' ? `<button type="button" class="ce-gate-toggle ${b ? 'high' : ''}" id="btnLgB">B = ${b}</button>` : ''}
            </div>
            <div style="padding:10px 18px;border-radius:11px;background:var(--ce-elevated);border:1.5px solid var(--ce-blue);font-weight:800;">${gate}</div>
            <div style="padding:10px 15px;border-radius:11px;background:${out ? 'var(--ce-success-solid)' : 'var(--ce-elevated)'};color:#FFFFFF;font-weight:800;">OUT = ${out}</div>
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
          <div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(130px,1fr));gap:8px;margin-bottom:10px;">
            <label class="ce-field-label">Wave
              <select id="oscType" class="ce-select-compact" style="width:100%;">
                ${['sine', 'square', 'triangle', 'sawtooth'].map((w) => `<option value="${w}" ${type === w ? 'selected' : ''}>${w.toUpperCase()}</option>`).join('')}
              </select>
            </label>
            <label class="ce-field-label">Freq (${freq} Hz)<input type="range" id="oscF" min="1" max="8" step="0.5" value="${freq}" style="width:100%;" /></label>
            <label class="ce-field-label">Amp (${amp} V)<input type="range" id="oscA" min="0.5" max="5" step="0.5" value="${amp}" style="width:100%;" /></label>
          </div>
          <canvas id="oscCvs" width="480" height="190" class="ce-lab-canvas"></canvas>
        `;
        const ctx = $('oscCvs').getContext('2d');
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
        const status = !sw ? 'Switch OPEN (0 mA)' : iMa <= 0 ? 'Below LED forward voltage (2.0 V)' : iMa > 30 ? 'OVERCURRENT (> 30 mA): Increase R!' : 'SAFE CURRENT (5 to 30 mA)';
        box.innerHTML = `
          <div style="display:flex;align-items:center;justify-content:space-around;padding:12px;border-radius:14px;background:var(--ce-surface-2);margin-bottom:10px;flex-wrap:wrap;gap:8px;">
            <div><strong>${v.toFixed(1)} V</strong><div class="ce-sec-sub">Supply</div></div>
            <div><strong>${r} Ohm</strong><div class="ce-sec-sub">Resistor</div></div>
            <button type="button" class="ce-gate-toggle ${sw ? 'high' : ''}" id="btnLedSw">${sw ? 'CLOSED' : 'OPEN'}</button>
            <div><strong>${iMa.toFixed(1)} mA</strong><div class="ce-sec-sub">${iMa > 30 ? 'Overload' : iMa > 0 ? 'LED On' : 'LED Off'}</div></div>
          </div>
          <div style="display:grid;grid-template-columns:1fr 1fr;gap:10px;margin-bottom:8px;">
            <label class="ce-field-label">Voltage (${v} V)<input id="rngLedV" type="range" min="1.5" max="15" step="0.5" value="${v}" style="width:100%;" /></label>
            <label class="ce-field-label">Resistor (${r} Ohm)<input id="rngLedR" type="range" min="100" max="1000" step="10" value="${r}" style="width:100%;" /></label>
          </div>
          <div style="font-weight:700;font-size:12.8px;color:${iMa > 30 ? 'var(--ce-primary-ink)' : 'var(--ce-success)'};">${status}</div>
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
          <div style="font-size:12.5px;margin-bottom:8px;">Time = <code>${tFlight.toFixed(2)} s</code> · Height = <code>${hMax.toFixed(2)} m</code> · Range = <code>${range.toFixed(2)} m</code></div>
          <canvas id="projCvs" width="480" height="185" class="ce-lab-canvas" style="margin-bottom:10px;"></canvas>
          <div style="display:grid;grid-template-columns:1fr 1fr;gap:10px;">
            <label class="ce-field-label">Speed (${v0} m/s)<input id="rngPv" type="range" min="5" max="50" value="${v0}" style="width:100%;" /></label>
            <label class="ce-field-label">Angle (${deg} deg)<input id="rngPa" type="range" min="10" max="85" value="${deg}" style="width:100%;" /></label>
          </div>
        `;
        const ctx = $('projCvs').getContext('2d');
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

  function renderCodeLabWorkspace(stage) {
    const tabs = ['Pseudocode Tracer', 'C Stdout Predictor', 'Linux CLI Sandbox', '8-Bit Binary'];
    stage.innerHTML = `
      <div class="ce-chips" role="group" aria-label="CodeLab tools">
        ${tabs.map((t, i) => `<button type="button" class="ce-chip ce-chip-sm ${state.codeLabTab === i ? 'active' : ''}" data-clab="${i}" aria-pressed="${state.codeLabTab === i}">${t}</button>`).join('')}
      </div>
      <div id="codeLabInner"></div>
    `;
    stage.querySelectorAll('[data-clab]').forEach((b) => {
      b.addEventListener('click', () => { state.codeLabTab = Number(b.dataset.clab); renderCodeLabWorkspace(stage); });
    });
    const box = $('codeLabInner');

    if (state.codeLabTab === 0) {
      const defaultSrc = 'SET total = 0\nSET x = 4\nSET total = total + x * 3\nPRINT total';
      box.innerHTML = `
        <label for="inpPseudo" class="ce-field-label">Pseudocode (SET var = expr and PRINT var)</label>
        <textarea id="inpPseudo" class="ce-textarea ce-mono" rows="4">${defaultSrc}</textarea>
        <button type="button" class="ce-btn-3d ce-btn-3d-primary" id="btnRunPseudo" style="margin-top:8px;">Trace Execution</button>
        <div id="pseudoTraceOut" style="margin-top:10px;"></div>
      `;
      const run = () => {
        const vars = {};
        const rows = [];
        ($('inpPseudo').value || '').split('\n').forEach((ln, idx) => {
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
              <thead><tr><th>Line</th><th>Instruction</th><th>State / Output</th></tr></thead>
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
          <pre class="ce-code-pre" style="margin-bottom:8px;"><code>${esc(t.code)}</code></pre>
          <div style="display:flex;gap:8px;">
            <label for="inpCOut" class="ce-sr-only">Predicted stdout</label>
            <input id="inpCOut" class="ce-search-field" placeholder="Predict exact stdout..." style="flex:1;" />
            <button type="button" class="ce-btn-3d ce-btn-3d-primary" id="btnVerifyC">Verify</button>
          </div>
          <div id="cFeedback" style="margin-top:8px;font-size:13px;"></div>
        `;
        $('btnVerifyC')?.addEventListener('click', () => {
          const v = ($('inpCOut').value || '').trim();
          if (v === t.ans) {
            $('cFeedback').innerHTML = `<strong style="color:var(--ce-success);">Correct! Output is ${esc(t.ans)}.</strong>`;
            setTimeout(() => { idx = (idx + 1) % tasks.length; draw(); }, 950);
          } else {
            $('cFeedback').innerHTML = `<span style="color:var(--ce-primary-ink);">Hint: ${esc(t.hint)}</span>`;
          }
        });
      };
      draw();
    } else if (state.codeLabTab === 2) {
      const files = ['README.md', 'main.c', 'course.btx'];
      const log = ['CloudeX Linux CLI Sandbox (type "help" for commands)'];
      const draw = () => {
        box.innerHTML = `
          <pre class="ce-code-pre" style="min-height:125px;max-height:190px;margin-bottom:8px;">${esc(log.join('\n'))}</pre>
          <form id="frmCli" style="display:flex;gap:8px;">
            <label for="inpCli" class="ce-sr-only">Terminal command</label>
            <input id="inpCli" class="ce-search-field ce-mono" placeholder="ls, pwd, cat README.md, touch notes.txt, clear..." style="flex:1;" />
            <button type="submit" class="ce-btn-3d ce-btn-3d-primary">Run</button>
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
          <div style="font-size:13px;margin-bottom:8px;">Toggle bits: Decimal = <code>${dec}</code> · Hex = <code>0x${dec.toString(16).toUpperCase().padStart(2, '0')}</code></div>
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

  // BTX v1.0 STUDIO & AUTO-HEAL VALIDATOR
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
    if (!course.title) errors.push('Missing course "title" field.');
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
            q.id = `${ch.id}_q_${qTotal}_${qIdx}`;
          }
          seenQIds.add(q.id);
          if (typeof q.correctOptionIndex === 'string') {
            const letter = q.correctOptionIndex.trim().toUpperCase();
            if (/^[A-F]$/.test(letter)) {
              q.correctOptionIndex = letter.charCodeAt(0) - 65;
              warnings.push(`Auto-converted letter answer "${letter}" to 0-based index.`);
            }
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
    reportEl.innerHTML = `<div class="ce-sec-sub">Validating ${esc(file.name)}...</div>`;
    try {
      let courseObj = null;
      if (/\.json$/i.test(file.name)) {
        courseObj = JSON.parse(await file.text());
      } else {
        if (!window.JSZip) throw new Error('ZIP parser is still loading. Try again in a moment.');
        const zip = await window.JSZip.loadAsync(file);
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
          <button type="button" class="ce-btn-3d ce-btn-3d-primary" id="btnConfirmBtxImport">Import &amp; Enroll</button>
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
      state.enrolledIds.add(enriched.id);
      saveJson(ENROLLED_KEY, [...state.enrolledIds]);
      state.selectedEnrolledId = enriched.id;
      closeDialog('btxImportDialog');
      api.showToast(`Imported "${txt(c.title)}"!`);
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
      <div class="ce-skeuo-card" style="border-color:var(--ce-primary);">
        <div class="ce-eyebrow-status">UNIVERSAL AI WORKFLOW (BTX v1.0 + PROMPT v7.3.3)</div>
        <h3 style="margin:2px 0 6px;font-size:18px;">Turn Any Lecture PDF Into a 5-Round Course</h3>
        <p class="ce-sec-sub" style="margin-bottom:13px;">Copy Official BTX Creator Prompt v7.3.3, paste it with your lecture slides into ChatGPT, Gemini, Claude, or NotebookLM, then import the generated .btx, .zip, or course.json here.</p>
        <div style="display:flex;gap:8px;flex-wrap:wrap;">
          <button type="button" class="ce-btn-secondary" id="btnBtxCardPrompt">Prompt v7.3.3</button>
          <button type="button" class="ce-btn-3d ce-btn-3d-primary" id="btnBtxCardImport">Import .btx / .zip / .json</button>
        </div>
      </div>

      <div class="ce-sec-head"><h3 class="ce-sec-title">Installed BTX Packages (${state.courses.length})</h3></div>
      ${state.courses.map((c) => {
        const qCount = collectQuestions(c.id).length;
        return `
          <div class="ce-chapter-card" style="display:flex;align-items:center;justify-content:space-between;gap:12px;flex-wrap:wrap;">
            <div>
              <div style="display:flex;gap:8px;align-items:center;">
                <span class="ce-code-badge">${esc(c.courseCode || c.code || c.id)}</span>
                <span style="font-size:11.5px;color:var(--ce-muted);">${c._isCustomBtx ? 'Local Imported BTX' : 'Cloud Catalog BTX'}</span>
              </div>
              <strong style="display:block;font-size:15px;margin-top:4px;">${esc(txt(c._rawTitle))}</strong>
              <div class="ce-sec-sub">${(c.chapters || []).length} Chapters · ${qCount} Questions</div>
            </div>
            <div style="display:flex;gap:8px;flex-wrap:wrap;">
              <button type="button" class="ce-btn-secondary ce-btn-compact" data-btx-open="${esc(c.id)}">Open</button>
              <button type="button" class="ce-btn-secondary ce-btn-compact" data-btx-export="${esc(c.id)}">Export</button>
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
    $('txtBtxPromptFull').value = state.promptCacheTxt || 'Could not load btx_creator_latest.txt. Check your connection and try again.';
  }

  // TAB 4: PROFILE, ANALYTICS, STUDY GROUPS, ACCOUNT & HF BINDING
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
        if (showNotice) api.showToast('Cloud mastery synced with CloudeX Account');
        renderAll();
      }
    } catch (err) {
      if (showNotice) api.showToast(`Sync failed: ${err.message}`, 'error');
    }
  }

  function renderProfileView() {
    const { session: s, displayName, handle } = getLearnerIdentity();
    const lvl = Math.floor((state.stats.xp || 0) / 250) + 1;
    const rank = lvl >= 10 ? 'Master Scholar' : lvl >= 5 ? 'Senior Learner' : lvl >= 3 ? 'Active Learner' : 'Beginner';
    const lvlRem = (state.stats.xp || 0) % 250;
    const lvlPct = Math.round((lvlRem / 250) * 100);

    $('profName').textContent = displayName;
    $('profHandle').textContent = s ? `${handle} · Cloud Synced` : `${handle} · Local Session`;
    $('profEnrolledCount').textContent = String(getEnrolledCourses().length);
    $('profMasteredCount').textContent = String(countMasteredNodesTotal());
    $('profStreakCount').textContent = `${state.stats.streak || 1}d`;
    $('profLevelBadge').textContent = `Level ${lvl} · ${rank}`;
    $('profXpNextTxt').textContent = `${lvlRem} / 250 XP`;
    $('profXpFill').style.width = `${Math.max(5, lvlPct)}%`;

    $('profAccountSub').textContent = s
      ? `Signed in as ${s.email || s.displayName || s.cloudexId}`
      : 'Sign in or create account to sync XP and mastery';
    $('profHfSub').textContent = s?.repoId
      ? `Connected: ${s.repoId}`
      : 'Connect personal Hugging Face storage repo';

    const langNames = { en: 'English', ms: 'Bahasa Melayu', bilingual: 'EN + MS' };
    $('btnProfLang').textContent = langNames[state.lang] || 'English';
    $('profMistakesInfo').textContent = `${state.mistakes.length} saved mistake${state.mistakes.length === 1 ? '' : 's'} · ${state.stats.xp || 0} XP`;

    const av = localStorage.getItem(AVATAR_KEY);
    if (av) {
      $('profAvatarImg').src = av;
      $('profAvatarImg').hidden = false;
      $('profAvatarFallback').style.display = 'none';
    } else {
      $('profAvatarImg').hidden = true;
      $('profAvatarFallback').style.display = '';
    }
  }

  function openAnalyticsSheet() {
    const acc = state.stats.totalQ > 0 ? Math.round((state.stats.correct / state.stats.totalQ) * 100) : 0;
    const hist = (state.stats.history || []).slice(0, 12);

    openUtilitySheet({
      eyebrow: 'PERFORMANCE TELEMETRY',
      title: 'Mastery & Quiz Analytics',
      html: `
        <div class="ce-perf-3grid" style="margin-bottom:14px;">
          <div class="ce-perf-card"><div class="ce-perf-val">${state.stats.xp || 0}</div><div class="ce-perf-lbl">Total XP</div></div>
          <div class="ce-perf-card"><div class="ce-perf-val">${acc}%</div><div class="ce-perf-lbl">Accuracy</div></div>
          <div class="ce-perf-card"><div class="ce-perf-val">${state.stats.quizzes || 0}</div><div class="ce-perf-lbl">Quizzes</div></div>
        </div>
        <div class="ce-field-label">Subject Mastery Progress</div>
        <div class="ce-skeuo-card">
          ${state.courses.map((c) => {
            const p = computeCourseProgressPct(c);
            return `
              <div style="margin-bottom:10px;">
                <div style="display:flex;justify-content:space-between;font-size:12.5px;margin-bottom:4px;">
                  <strong>${esc(c.courseCode || c.id)} · ${esc(txt(c._rawTitle))}</strong>
                  <span>${p}%</span>
                </div>
                <div class="ce-prog-track"><div class="ce-prog-fill" style="width:${Math.max(4, p)}%;background:${catColorForCourse(c)};"></div></div>
              </div>
            `;
          }).join('') || '<div class="ce-sec-sub">No subjects loaded.</div>'}
        </div>
        <div class="ce-field-label">Recent Sessions (${hist.length})</div>
        ${hist.length
          ? hist.map((h) => `
              <div class="ce-chapter-card" style="display:flex;justify-content:space-between;align-items:center;gap:8px;padding:10px 12px;">
                <div style="min-width:0;">
                  <strong style="font-size:13.2px;display:block;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;">${esc(h.title)}</strong>
                  <span style="font-size:11.8px;color:var(--ce-text-2);">${h.score}/${h.total} (${h.pct}%)</span>
                </div>
                <strong style="color:var(--ce-success);font-size:12px;">+${h.xp} XP</strong>
              </div>
            `).join('')
          : '<div class="ce-sec-sub">Complete any quiz round to record session telemetry here.</div>'}
      `,
    });
  }

  function openEditProfileSheet() {
    const { displayName, handle } = getLearnerIdentity();
    openUtilitySheet({
      eyebrow: 'LEARNER PROFILE',
      title: 'Edit Display Name & Handle',
      html: `
        <form id="frmEditLocalProfile" class="ce-form-stack">
          <div>
            <label for="inpEditName" class="ce-field-label">Display Name</label>
            <input id="inpEditName" class="ce-search-field" value="${esc(displayName)}" required />
          </div>
          <div>
            <label for="inpEditHandle" class="ce-field-label">Username Handle</label>
            <input id="inpEditHandle" class="ce-search-field" value="${esc(handle.replace(/^@/, ''))}" required />
          </div>
          <div style="display:flex;gap:8px;flex-wrap:wrap;">
            <button type="button" class="ce-btn-secondary ce-btn-compact" id="btnTriggerAvatarFromEdit">Upload Avatar Photo</button>
            <button type="button" class="ce-btn-secondary ce-btn-compact ce-btn-danger-text" id="btnClearAvatarFromEdit">Remove Photo</button>
          </div>
          <div class="ce-dialog-actions">
            <button type="button" class="ce-btn-secondary" data-close-dialog="utilityDialog">Cancel</button>
            <button type="submit" class="ce-btn-3d ce-btn-3d-primary">Save Profile</button>
          </div>
        </form>
      `,
      onMount: (root) => {
        root.querySelector('#btnTriggerAvatarFromEdit')?.addEventListener('click', () => $('inpAvatarFile')?.click());
        root.querySelector('#btnClearAvatarFromEdit')?.addEventListener('click', () => {
          localStorage.removeItem(AVATAR_KEY);
          renderAll();
          api.showToast('Avatar reset');
        });
        root.querySelector('#frmEditLocalProfile')?.addEventListener('submit', (e) => {
          e.preventDefault();
          state.localProfile = {
            displayName: root.querySelector('#inpEditName').value.trim(),
            username: root.querySelector('#inpEditHandle').value.trim().replace(/^@/, ''),
          };
          saveJson(LOCAL_PROFILE_KEY, state.localProfile);
          closeDialog('utilityDialog');
          renderAll();
          api.showToast('Profile updated');
        });
      },
    });
  }

  async function openStudyGroupsSheet() {
    openUtilitySheet({
      eyebrow: 'COLLABORATIVE ROOMS',
      title: 'Study Groups',
      html: `<div id="studyGroupsModalMount" class="ce-sec-sub">Loading live study groups...</div>`,
    });
    state.studyGroups = await api.listLearnStudyGroups(api.getSession());
    const mount = $('studyGroupsModalMount');
    if (!mount) return;
    mount.innerHTML = `
      <form id="frmCreateGroupInline" class="ce-skeuo-card">
        <div class="ce-eyebrow-status">CREATE STUDY GROUP</div>
        <div style="display:flex;gap:8px;margin-top:6px;flex-wrap:wrap;">
          <label for="inpNewGroupName" class="ce-sr-only">Study group name</label>
          <input id="inpNewGroupName" class="ce-search-field" placeholder="e.g. IMQ11103 Calculus Room" required style="flex:1;min-width:180px;" />
          <button type="submit" class="ce-btn-3d ce-btn-3d-primary">Create</button>
        </div>
      </form>
      <div class="ce-field-label">Active Rooms (${state.studyGroups.length})</div>
      ${state.studyGroups.length
        ? state.studyGroups.map((g) => `
            <div class="ce-chapter-card" style="display:flex;justify-content:space-between;align-items:center;gap:8px;">
              <div>
                <strong>${esc(g.name)}</strong>
                <div class="ce-sec-sub">${esc(g.subjectTitle || 'Engineering')} · Code: <code>${esc(g.joinCode || g.id)}</code> · ${(g.members || []).length || 1} member(s)</div>
              </div>
              <button type="button" class="ce-btn-secondary ce-btn-compact" data-copy-grp="${esc(g.joinCode || g.id)}">Copy Code</button>
            </div>
          `).join('')
        : `<div class="ce-sec-sub">No active rooms yet. Sign in with your CloudeX Account above to create the first study group.</div>`}
    `;

    mount.querySelectorAll('[data-copy-grp]').forEach((b) => {
      b.addEventListener('click', () => {
        navigator.clipboard?.writeText?.(b.dataset.copyGrp).catch(() => {});
        api.showToast(`Copied group code ${b.dataset.copyGrp}`);
      });
    });

    mount.querySelector('#frmCreateGroupInline')?.addEventListener('submit', async (e) => {
      e.preventDefault();
      const s = api.getSession();
      if (!s) {
        closeDialog('utilityDialog');
        openAuthModalUI();
        return;
      }
      const nm = mount.querySelector('#inpNewGroupName').value.trim();
      if (!nm) return;
      try {
        await api.createLearnStudyGroup({
          name: nm,
          subjectTitle: txt(state.courses[0]?._rawTitle, 'en') || 'Engineering',
          description: 'Collaborative Cloudearn study room',
        }, s);
        api.showToast('Study group created');
        openStudyGroupsSheet();
      } catch (err) {
        api.showToast(err.message, 'error');
      }
    });
  }

  function openBindHfDatasetSheet() {
    const s = api.getSession();
    openUtilitySheet({
      eyebrow: 'HUGGING FACE STORAGE',
      title: 'Bind Personal HuggingFace Dataset',
      html: `
        <form id="frmBindHf" class="ce-form-stack">
          <p class="ce-sec-sub" style="margin:0;">Connect your Hugging Face dataset repository (same setup as CloudeX Android Settings) to sync personal cloud files and custom BTX backups.</p>
          <div>
            <label for="inpHfRepo" class="ce-field-label">Dataset Repo ID</label>
            <input id="inpHfRepo" class="ce-search-field" placeholder="username/dataset-name" value="${esc(s?.repoId || '')}" required />
          </div>
          <div>
            <label for="inpHfTok" class="ce-field-label">Hugging Face Write Token</label>
            <input id="inpHfTok" type="password" class="ce-search-field" placeholder="hf_..." required />
          </div>
          <div id="hfBindMsg" class="ce-form-msg" aria-live="polite"></div>
          <div class="ce-dialog-actions">
            <button type="button" class="ce-btn-secondary" data-close-dialog="utilityDialog">Cancel</button>
            <button type="submit" class="ce-btn-3d ce-btn-3d-primary" id="btnSubmitHfBind">Verify &amp; Bind</button>
          </div>
        </form>
      `,
      onMount: (root) => {
        root.querySelector('#frmBindHf')?.addEventListener('submit', async (e) => {
          e.preventDefault();
          const btn = root.querySelector('#btnSubmitHfBind');
          const msg = root.querySelector('#hfBindMsg');
          btn.disabled = true;
          msg.textContent = 'Verifying dataset access...';
          try {
            await api.connectHuggingFace({
              repoId: root.querySelector('#inpHfRepo').value,
              hfToken: root.querySelector('#inpHfTok').value,
              displayName: getLearnerIdentity().displayName,
            });
            closeDialog('utilityDialog');
            api.showToast('HuggingFace dataset connected');
            renderAll();
          } catch (err) {
            msg.textContent = err.message;
            btn.disabled = false;
          }
        });
      },
    });
  }

  function openAuthModalUI(initialTab = 'signin') {
    const s = api.getSession();
    const body = $('authDialogBody');
    if (s) {
      body.innerHTML = `
        <div class="ce-skeuo-card">
          <div class="ce-eyebrow-status" style="color:var(--ce-success);">SIGNED IN</div>
          <strong style="font-size:16px;">${esc(s.displayName || s.username)}</strong>
          <div class="ce-sec-sub">${esc(s.email || s.cloudexId || '')}${s.repoId ? ` · HF: ${esc(s.repoId)}` : ''}</div>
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
        api.showToast('Signed out of CloudeX Account');
        renderAll();
      });
      openDialog('authDialog');
      return;
    }

    let mode = initialTab;
    const drawForm = () => {
      body.innerHTML = `
        <div class="ce-seg-3" style="width:100%;display:grid;grid-template-columns:repeat(3,1fr);margin-bottom:12px;">
          <button type="button" class="ce-seg-btn ${mode === 'signin' ? 'active' : ''}" data-amode="signin">Sign In</button>
          <button type="button" class="ce-seg-btn ${mode === 'signup' ? 'active' : ''}" data-amode="signup">Create Account</button>
          <button type="button" class="ce-seg-btn ${mode === 'reset' ? 'active' : ''}" data-amode="reset">Reset Password</button>
        </div>
        <form id="formCloudeXAuth" class="ce-form-stack">
          ${mode === 'signup' ? `
            <div>
              <label for="inpAuthName" class="ce-field-label">Display Name</label>
              <input id="inpAuthName" class="ce-search-field" placeholder="Your Name" autocomplete="name" required />
            </div>
          ` : ''}
          <div>
            <label for="inpAuthEmail" class="ce-field-label">CloudeX Email</label>
            <input id="inpAuthEmail" type="email" class="ce-search-field" placeholder="email@example.com" autocomplete="email" required />
          </div>
          ${mode !== 'reset' ? `
            <div>
              <label for="inpAuthPass" class="ce-field-label">Password</label>
              <input id="inpAuthPass" type="password" class="ce-search-field" placeholder="Minimum 6 characters" autocomplete="${mode === 'signup' ? 'new-password' : 'current-password'}" required />
            </div>
          ` : ''}
          <div id="authErrMsg" class="ce-form-msg" style="color:var(--ce-primary-ink);" aria-live="polite"></div>
          <button type="submit" class="ce-btn-3d ce-btn-3d-primary" id="btnSubmitAuth">
            ${mode === 'signup' ? 'Create Account & Sync' : mode === 'reset' ? 'Send Password Reset Email' : 'Sign In & Sync'}
          </button>
        </form>
      `;

      body.querySelectorAll('[data-amode]').forEach((b) => {
        b.addEventListener('click', () => {
          mode = b.dataset.amode;
          drawForm();
        });
      });

      $('formCloudeXAuth')?.addEventListener('submit', async (e) => {
        e.preventDefault();
        const btn = $('btnSubmitAuth');
        const msg = $('authErrMsg');
        btn.disabled = true;
        msg.textContent = 'Processing...';
        try {
          const email = $('inpAuthEmail').value;
          if (mode === 'reset') {
            await api.sendPasswordResetEmail(email);
            msg.style.color = 'var(--ce-success)';
            msg.textContent = 'Password reset link sent to your email.';
            btn.disabled = false;
            return;
          }
          const pass = $('inpAuthPass').value;
          if (mode === 'signup') {
            await api.signUpWithEmail(email, pass, $('inpAuthName').value);
          } else {
            await api.signInWithEmail(email, pass);
          }
          closeDialog('authDialog');
          api.showToast('Signed in! Syncing mastery...');
          await syncCloudMasteryQuietly(false);
          renderAll();
        } catch (err) {
          msg.style.color = 'var(--ce-primary-ink)';
          msg.textContent = err.message || 'Authentication failed.';
          btn.disabled = false;
        }
      });
    };
    drawForm();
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
              kind: 'TOPIC',
              title: `${s.code} ${s.title}`,
              sub: `${code} · Chapter ${chNum}`,
              act: () => {
                openChapterRoad(c, chIdx);
                openSubtopicTopicDialog(c, ch, chIdx, s.code, s.code, s.title);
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
    const matchedCourse = state.courses.find(
      (c) => String(c.courseCode || c.code || c.id).toLowerCase() === code.toLowerCase()
    );
    if (matchedCourse) {
      closeDialog('joinCodeDialog');
      openCourseDetail(matchedCourse);
      return;
    }
    if (/^grp[-_]/i.test(code) && api.getSession()) {
      try {
        await api.joinLearnStudyGroup(code, api.getSession());
        closeDialog('joinCodeDialog');
        api.showToast(`Joined study group ${code}`);
        openStudyGroupsSheet();
        return;
      } catch (_) {}
    }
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
        preserveOrder: true,
      });
    } catch (err) {
      const msg = $('joinCodeFeedback');
      if (msg && $('joinCodeDialog')?.open) msg.textContent = err.message;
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
    if (state.view === 'enrolled-list') renderEnrolledSubjectsPage();
    renderSubjectDir();
    if (state.view === 'subject-detail') renderSubjectDetail();
    if (state.view === 'chapter-road') renderChapterRoadView();
    if (state.view === 'study-notes') renderStudyNotesReader();
    if (state.view === 'play') renderPlayView();
    if (state.view === 'btx') renderBtxStudio();
    renderProfileView();
  }

  function wireEvents() {
    // Primary 4-tab capsule & data-nav triggers
    document.querySelectorAll('[data-nav]').forEach((btn) => {
      btn.addEventListener('click', () => {
        if (btn.dataset.nav === 'btx') state.btxReturnView = state.view;
        switchView(btn.dataset.nav);
      });
    });

    if (window.location.hostname === 'cloudearn.bytex.work') {
      $('linkEcoCloudhat')?.setAttribute('href', 'https://cloudex.bytex.work/web-apps/cloudhat/index.html');
    }

    wireTablist('subjectDetailTablist');

    // Home & Enrolled Subjects navigation
    $('btnViewAllEnrolled')?.addEventListener('click', () => switchView('enrolled-list'));
    $('btnBackFromEnrolled')?.addEventListener('click', () => switchView('home'));
    $('btnEnrolledBrowseAll')?.addEventListener('click', () => switchView('subject'));
    $('btnHomeXp')?.addEventListener('click', openAnalyticsSheet);
    $('btnHomeOpenAnalytics')?.addEventListener('click', openAnalyticsSheet);

    // Subject Directory, 3-Dots Menu, Search & Clear
    $('btnSubjectMenu')?.addEventListener('click', () => openDialog('subjectMenuDialog'));
    document.querySelectorAll('[data-subj-sort]').forEach((btn) => {
      btn.addEventListener('click', () => {
        state.subjectSortMode = Number(btn.dataset.subjSort);
        document.querySelectorAll('[data-subj-sort]').forEach((x) => x.classList.toggle('active', x === btn));
        renderSubjectDir();
      });
    });
    $('menuActJoinCode')?.addEventListener('click', () => { closeDialog('subjectMenuDialog'); openDialog('joinCodeDialog'); });
    $('menuActImportBtx')?.addEventListener('click', () => { closeDialog('subjectMenuDialog'); openDialog('btxImportDialog'); });
    $('menuActGlobalSearch')?.addEventListener('click', () => { closeDialog('subjectMenuDialog'); openGlobalSearch(''); });
    $('menuActRefreshCatalog')?.addEventListener('click', () => { closeDialog('subjectMenuDialog'); loadLiveCourses(); });
    $('menuActOpenBtxStudio')?.addEventListener('click', () => {
      closeDialog('subjectMenuDialog');
      state.btxReturnView = 'subject';
      switchView('btx');
    });

    $('subjectSearch')?.addEventListener('input', renderSubjectDir);
    $('btnClearSubjectSearch')?.addEventListener('click', () => {
      if ($('subjectSearch')) {
        $('subjectSearch').value = '';
        $('subjectSearch').focus();
      }
      renderSubjectDir();
    });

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

    // Level 2 (Subject Overview) & Level 3 (Chapter Snake Road) & Study Notes Reader
    $('btnBackSubjects')?.addEventListener('click', () => switchView('subject'));
    $('btnSubjectInfo')?.addEventListener('click', () => openSubjectInfoDialog(state.activeCourse));
    $('btnDetailToggleEnroll')?.addEventListener('click', () => {
      if (state.activeCourse) toggleCourseEnrollment(state.activeCourse.id);
    });
    $('btnDetailAiTeacher')?.addEventListener('click', () => {
      const c = state.activeCourse;
      openAiTeacherFor(c, c?.chapters?.[0], '', txt(c?._rawTitle, 'en'));
    });

    $('btnBackToSubjectOverview')?.addEventListener('click', () => {
      switchView('subject-detail');
      selectTabById('tabBtnChapters');
    });
    $('btnBookmarkChapter')?.addEventListener('click', () => {
      const c = state.activeCourse;
      if (!c) return;
      const key = `${c.id}::${state.activeChapterIdx}`;
      if (state.bookmarkedChapters.has(key)) {
        state.bookmarkedChapters.delete(key);
        api.showToast('Removed chapter bookmark', 'info');
      } else {
        state.bookmarkedChapters.add(key);
        api.showToast('Chapter bookmarked to Saved');
      }
      saveJson(BOOKMARK_CH_KEY, [...state.bookmarkedChapters]);
      renderChapterRoadView();
    });

    $('btnBackFromNotes')?.addEventListener('click', () => switchView(state.notesReturnView || 'subject-detail'));
    $('btnNotesToc')?.addEventListener('click', () => {
      const headings = Array.from(document.querySelectorAll('#readerBlocksContainer .ce-note-h3'));
      openUtilitySheet({
        eyebrow: 'CHAPTER OUTLINE',
        title: 'Jump to Section',
        html: headings.length
          ? `<div class="ce-grouped-card">${headings.map((h, i) => `
              <button type="button" class="ce-grouped-row ${i === headings.length - 1 ? 'ce-grouped-row-last' : ''}" data-toc-id="${esc(h.id)}">
                <span class="ce-row-copy"><strong>${esc(h.textContent)}</strong></span>
                <span class="ce-row-chev" aria-hidden="true">&rsaquo;</span>
              </button>
            `).join('')}</div>`
          : `<div class="ce-sec-sub">No section headings in current filter.</div>`,
        onMount: (root) => {
          root.querySelectorAll('[data-toc-id]').forEach((b) => {
            b.addEventListener('click', () => {
              closeDialog('utilityDialog');
              document.getElementById(b.dataset.tocId)?.scrollIntoView({ behavior: 'smooth', block: 'start' });
            });
          });
        },
      });
    });
    $('btnNotesAudio')?.addEventListener('click', () => {
      const c = state.activeCourse;
      const ch = c?.chapters?.[state.notesChapterIdx];
      openAudioPodcastSheet(c, ch, state.notesChapterIdx);
    });
    $('btnNotesAi')?.addEventListener('click', () => {
      const c = state.activeCourse;
      const ch = c?.chapters?.[state.notesChapterIdx];
      openAiTeacherFor(c, ch, state.notesStepTag, cleanChapterTitle(ch));
    });

    window.addEventListener('scroll', () => {
      if (state.view !== 'study-notes') return;
      const doc = document.documentElement;
      const max = Math.max(1, doc.scrollHeight - doc.clientHeight);
      const pct = Math.min(100, Math.max(8, Math.round((window.scrollY / max) * 100)));
      const bar = $('notesScrollFill');
      if (bar) bar.style.width = `${pct}%`;
    }, { passive: true });

    // Global Search (Footer button & Ctrl+K) + Quiz Keyboard Shortcuts
    $('btnFooterSearch')?.addEventListener('click', () => openGlobalSearch(''));
    $('inpGlobalSearchModal')?.addEventListener('input', (e) => renderGlobalSearchResults(e.target.value));
    document.addEventListener('keydown', (e) => {
      if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'k') {
        e.preventDefault();
        openGlobalSearch('');
        return;
      }
      if (state.quiz && !$('quizOverlay')?.hidden && !document.querySelector('dialog[open]')) {
        const tag = document.activeElement?.tagName;
        if (tag === 'INPUT' || tag === 'TEXTAREA') return;
        const optBtns = Array.from(document.querySelectorAll('#quizStage .ce-option-btn[data-opt]'));
        if (!state.quiz.answered && optBtns.length > 0) {
          const kUpper = e.key.toUpperCase();
          const numIdx = ['1', '2', '3', '4', '5', '6'].indexOf(kUpper);
          const letIdx = ['A', 'B', 'C', 'D', 'E', 'F'].indexOf(kUpper);
          const pick = numIdx >= 0 ? numIdx : letIdx;
          if (pick >= 0 && optBtns[pick]) {
            e.preventDefault();
            optBtns[pick].click();
            return;
          }
        }
        if (e.key === 'Enter') {
          const actBtn = state.quiz.answered ? $('btnNextQ') : $('btnQuizCheck');
          if (actBtn && !actBtn.disabled) {
            e.preventDefault();
            actBtn.click();
          }
        }
      }
    });

    // Play Center Controls
    $('btnPlayCalc')?.addEventListener('click', () => openDialog('calcDialog'));
    $('btnPlayStreak')?.addEventListener('click', openStreakQuestsSheet);
    $('btnPlayRanking')?.addEventListener('click', openLeaderboardSheet);

    $('playDiffChips')?.querySelectorAll('[data-pdiff]').forEach((b) => {
      b.addEventListener('click', () => {
        state.playDifficulty = b.dataset.pdiff;
        renderPlayView();
      });
    });

    $('btnConfigDaily')?.addEventListener('click', () => openModeConfigSheet('daily'));
    $('btnConfigQuickPlay')?.addEventListener('click', () => openModeConfigSheet('quick'));
    $('btnPlayDaily')?.addEventListener('click', launchDailyGoalDrill);

    const handlePlayModeLaunch = (mode) => {
      const pool = collectQuestions(state.playScope, state.playDifficulty);
      if (!pool.length) return api.showToast('No questions match this filter.', 'info');
      if (mode === 'quick_drill') startQuizSession({ title: 'Quick Drill', items: pool.slice(0, state.quickConfig.count), mode, timedSec: state.quickConfig.timedSec, bonusXp: 35 });
      else if (mode === 'timed_sprint') startQuizSession({ title: 'Timed Sprint (90s)', items: pool.slice(0, 12), mode, timedSec: 90, bonusXp: 60 });
      else if (mode === 'speed_battle') startQuizSession({ title: 'Speed Battle (60s)', items: pool.slice(0, 15), mode, timedSec: 60, bonusXp: 70 });
      else if (mode === 'survival') startQuizSession({ title: 'Survival (3 Hearts)', items: pool.slice(0, 20), mode, hearts: 3, bonusXp: 90 });
      else if (mode === 'boss') startQuizSession({ title: 'Boss Challenge (5 Stages)', items: pool.slice(0, 15), mode, hearts: 3, bonusXp: 120 });
      else if (mode === 'duel') openQuizDuelArenaSheet();
      else if (mode === 'arcade_match') {
        state.activeWorkspace = 'arcade';
        renderPlayView();
        $('playLabStage')?.scrollIntoView({ behavior: 'smooth', block: 'center' });
      } else {
        const prioritized = [...state.mistakes, ...pool].slice(0, 12);
        startQuizSession({ title: 'Random & Weakness Mix', items: prioritized, mode, bonusXp: 50 });
      }
    };

    document.querySelectorAll('#quickPlayGrid [data-mode], #secondaryPlayPills [data-mode]').forEach((el) => {
      el.addEventListener('click', () => handlePlayModeLaunch(el.dataset.mode));
    });

    document.querySelectorAll('.ce-ws-pill[data-ws]').forEach((btn) => {
      btn.addEventListener('click', () => {
        state.activeWorkspace = btn.dataset.ws;
        renderPlayView();
      });
    });

    $('btnRevFlashcards')?.addEventListener('click', openFlashcardsSheet);
    $('btnRevMistakes')?.addEventListener('click', () => openMistakeClinicSheet('all'));
    $('btnRevWeakTopics')?.addEventListener('click', () => {
      const pool = collectQuestions(state.playScope, 'all');
      const weak = pool.filter((item) => {
        const chId = item.chapter?.id || `ch_${item.chapter?.number || 1}`;
        const sub = item.q?.subtopic || item.q?.stepTag || '';
        return !sub || getNodeMastery(item.course.id, chId, sub).completedRounds < 3;
      });
      startQuizSession({
        title: 'Weak Topics Smart Revision',
        items: (weak.length ? weak : pool).slice(0, 12),
        mode: 'weak_topics',
        bonusXp: 55,
      });
    });
    $('btnRevFormulas')?.addEventListener('click', () => {
      const pool = collectQuestions(state.playScope, 'all');
      const mathQs = pool.filter((it) => {
        const s = `${txt(it.q.question || it.q.prompt, 'en')} ${txt(it.q.explanation, 'en')}`;
        return /[$=+\-*/^]|calculate|hitung|tentukan|solve/i.test(s);
      });
      startQuizSession({
        title: 'Formula & Calculation Challenge',
        items: (mathQs.length ? mathQs : pool).slice(0, 12),
        mode: 'formula_challenge',
        bonusXp: 65,
      });
    });
    $('btnRevExamSim')?.addEventListener('click', () => openModeConfigSheet('exam'));

    // Join Code, Account, Profile & BTX Controls
    $('btnJoinCode')?.addEventListener('click', () => {
      $('joinCodeFeedback').textContent = '';
      openDialog('joinCodeDialog');
    });
    $('formJoinCode')?.addEventListener('submit', (e) => {
      e.preventDefault();
      openSharedQuizCode($('inpJoinCode').value);
    });

    $('btnProfileAccount')?.addEventListener('click', () => openAuthModalUI('signin'));
    $('btnBindHfDataset')?.addEventListener('click', openBindHfDatasetSheet);
    $('btnSyncMasteryNow')?.addEventListener('click', () => syncCloudMasteryQuietly(true));
    $('btnEditProfile')?.addEventListener('click', openEditProfileSheet);
    $('btnProfAnalytics')?.addEventListener('click', openAnalyticsSheet);
    $('btnProfGroups')?.addEventListener('click', openStudyGroupsSheet);
    $('btnOpenStudyGroupsModal')?.addEventListener('click', openStudyGroupsSheet);
    $('btnOpenLeaderboardModal')?.addEventListener('click', openLeaderboardSheet);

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

    // Language cycle
    $('btnProfLang')?.addEventListener('click', () => {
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
    });

    // Theme tri-state control + cross-tab storage sync
    document.querySelectorAll('[data-theme-choice]').forEach((btn) => {
      btn.addEventListener('click', () => setExplicitThemeChoice(btn.dataset.themeChoice));
    });
    window.addEventListener('storage', (e) => {
      if (e.key === 'color-scheme') syncThemeDom();
    });
    window.matchMedia?.('(prefers-color-scheme: dark)')?.addEventListener?.('change', syncThemeDom);

    // BTX Studio back, importer & prompt viewer
    $('btnBackFromBtx')?.addEventListener('click', () => switchView(state.btxReturnView || 'profile'));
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
        api.showToast('Official BTX Creator Prompt v7.3.3 copied');
      } catch (_) {
        api.showToast('Select all and copy manually.', 'error');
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

    // Quiz HUD buttons
    $('btnQuitQuiz')?.addEventListener('click', pauseAndExitQuiz);
    $('btnQuizCalc')?.addEventListener('click', () => openDialog('calcDialog'));
    $('btnQuizAiHint')?.addEventListener('click', () => {
      $('inpAiTeacherQ').value = 'Give me a conceptual hint and the relevant formula to solve this question without revealing the final option directly.';
      openDialog('aiTeacherDialog');
    });

    // Preferences
    const xpGoals = [50, 100, 200, 300];
    let xpGoalIdx = Math.max(0, xpGoals.indexOf(parseInt(localStorage.getItem('cdx_learn_xp_goal') || '100', 10)));
    if ($('btnDailyXpGoal')) {
      $('btnDailyXpGoal').textContent = `${xpGoals[xpGoalIdx]} XP`;
      $('btnDailyXpGoal').addEventListener('click', () => {
        xpGoalIdx = (xpGoalIdx + 1) % xpGoals.length;
        localStorage.setItem('cdx_learn_xp_goal', String(xpGoals[xpGoalIdx]));
        $('btnDailyXpGoal').textContent = `${xpGoals[xpGoalIdx]} XP`;
        renderAll();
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

    // Accessible Reset Local Progress Confirmation Modal (safe Cancel autofocused)
    $('btnResetProgress')?.addEventListener('click', () => {
      openUtilitySheet({
        eyebrow: 'CONFIRM RESET',
        title: 'Reset Local Progress?',
        html: `
          <p class="ce-sec-sub" style="margin:0 0 14px;">This clears local XP, 5-round Snake Road mastery rings, and the local mistake queue on this browser. Cloud-synced account data is not deleted.</p>
          <div class="ce-dialog-actions">
            <button type="button" class="ce-btn-secondary" data-close-dialog="utilityDialog" autofocus>Cancel</button>
            <button type="button" class="ce-btn-3d ce-btn-3d-primary" id="btnConfirmResetNow">Reset Local Data</button>
          </div>
        `,
        onMount: () => {
          $('btnConfirmResetNow')?.addEventListener('click', () => {
            state.stats = { xp: 0, streak: 1, lastStudyDate: '', quizzes: 0, correct: 0, totalQ: 0, dailyDoneDate: '', bestScores: {}, completedChapterIds: [], history: [] };
            state.nodeMastery = {};
            state.mistakes = [];
            state.interruptedQuiz = null;
            localStorage.removeItem(INTERRUPTED_QUIZ_KEY);
            saveJson(STATS_KEY, state.stats);
            saveJson(MASTERY_KEY, state.nodeMastery);
            saveJson(MISTAKES_KEY, state.mistakes);
            closeDialog('utilityDialog');
            api.showToast('Local progress reset', 'info');
            renderAll();
          });
        },
      });
    });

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
