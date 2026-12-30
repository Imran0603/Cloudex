import { WEB_PORTAL_CSS } from './web_styles.js';
import {
  BTX_61_TYPES,
  BTX_TYPE_ALIASES,
  normalizeBtxType,
  getSampleQuestionForType,
  validateBtxCoursePackage,
  analyzeMergeConflicts,
} from './btx_engine.js';

export function renderWebPortalHtml({ origin, firebaseApiKey, firebaseProjectId }) {
  const safeApiKey = JSON.stringify(firebaseApiKey || '');
  const safeProjectId = JSON.stringify(firebaseProjectId || 'cloudex-bytex');
  const safeOrigin = JSON.stringify(origin || 'https://cloudex.bytex.work');
  const btxTypesJson = JSON.stringify(BTX_61_TYPES);
  const btxAliasesJson = JSON.stringify(BTX_TYPE_ALIASES);

  const svg = (paths, cls = 'ico') =>
    `<svg class="${cls}" viewBox="0 0 24 24">${paths}</svg>`;

  const ICONS = {
    home: svg('<path d="M3 9l9-7 9 7v11a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"/><polyline points="9 22 9 12 15 12 15 22"/>'),
    book: svg('<path d="M4 19.5A2.5 2.5 0 0 1 6.5 17H20"/><path d="M6.5 2H20v20H6.5A2.5 2.5 0 0 1 4 19.5v-15A2.5 2.5 0 0 1 6.5 2z"/>'),
    play: svg('<polygon points="5 3 19 12 5 21 5 3"/>'),
    chart: svg('<line x1="18" y1="20" x2="18" y2="10"/><line x1="12" y1="20" x2="12" y2="4"/><line x1="6" y1="20" x2="6" y2="14"/>'),
    folder: svg('<path d="M22 19a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h5l2 3h9a2 2 0 0 1 2 2z"/>'),
    edit: svg('<path d="M11 4H4a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2v-7"/><path d="M18.5 2.5a2.121 2.121 0 0 1 3 3L12 15l-4 1 1-4 9.5-9.5z"/>'),
    db: svg('<ellipse cx="12" cy="5" rx="9" ry="3"/><path d="M21 12c0 1.66-4 3-9 3s-9-1.34-9-3"/><path d="M3 5v14c0 1.66 4 3 9 3s9-1.34 9-3V5"/>'),
    link: svg('<path d="M10 13a5 5 0 0 0 7.54.54l3-3a5 5 0 0 0-7.07-7.07l-1.72 1.71"/><path d="M14 11a5 5 0 0 0-7.54-.54l-3 3a5 5 0 0 0 7.07 7.07l1.71-1.71"/>'),
    pkg: svg('<path d="M21 16V8a2 2 0 0 0-1-1.73l-7-4a2 2 0 0 0-2 0l-7 4A2 2 0 0 0 3 8v8a2 2 0 0 0 1 1.73l7 4a2 2 0 0 0 2 0l7-4A2 2 0 0 0 21 16z"/><polyline points="3.27 6.96 12 12.01 20.73 6.96"/><line x1="12" y1="22.08" x2="12" y2="12"/>'),
    shield: svg('<path d="M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z"/>'),
    users: svg('<path d="M17 21v-2a4 4 0 0 0-4-4H5a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M23 21v-2a4 4 0 0 0-3-3.87"/><path d="M16 3.13a4 4 0 0 1 0 7.75"/>'),
    settings: svg('<circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 0 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 0 1-4 0v-.09A1.65 1.65 0 0 0 9 19.4a1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 0 1-2.83-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 0 1 0-4h.09A1.65 1.65 0 0 0 4.6 9a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 0 1 2.83-2.83l.06.06a1.65 1.65 0 0 0 1.82.33H9a1.65 1.65 0 0 0 1-1.51V3a2 2 0 0 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 0 1 2.83 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82V9a1.65 1.65 0 0 0 1.51 1H21a2 2 0 0 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1z"/>'),
    user: svg('<path d="M20 21v-2a4 4 0 0 0-4-4H8a4 4 0 0 0-4 4v2"/><circle cx="12" cy="7" r="4"/>'),
    search: svg('<circle cx="11" cy="11" r="8"/><line x1="21" y1="21" x2="16.65" y2="16.65"/>'),
    sun: svg('<circle cx="12" cy="12" r="5"/><line x1="12" y1="1" x2="12" y2="3"/><line x1="12" y1="21" x2="12" y2="23"/><line x1="4.22" y1="4.22" x2="5.64" y2="5.64"/><line x1="18.36" y1="18.36" x2="19.78" y2="19.78"/><line x1="1" y1="12" x2="3" y2="12"/><line x1="21" y1="12" x2="23" y2="12"/>'),
    moon: svg('<path d="M21 12.79A9 9 0 1 1 11.21 3 7 7 0 0 0 21 12.79z"/>'),
    eye: svg('<path d="M1 12s4-8 11-8 11 8 11 8-4 8-11 8-11-8-11-8z"/><circle cx="12" cy="12" r="3"/>'),
    upload: svg('<path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4"/><polyline points="17 8 12 3 7 8"/><line x1="12" y1="3" x2="12" y2="15"/>'),
    plus: svg('<line x1="12" y1="5" x2="12" y2="19"/><line x1="5" y1="12" x2="19" y2="12"/>'),
    chevron: svg('<polyline points="9 18 15 12 9 6"/>'),
    menu: svg('<line x1="3" y1="12" x2="21" y2="12"/><line x1="3" y1="6" x2="21" y2="6"/><line x1="3" y1="18" x2="21" y2="18"/>'),
    flask: svg('<path d="M9 3h6"/><path d="M10 3v6l-5 9a2 2 0 0 0 1.7 3h10.6a2 2 0 0 0 1.7-3l-5-9V3"/>'),
    bell: svg('<path d="M18 8A6 6 0 0 0 6 8c0 7-3 9-3 9h18s-3-2-3-9"/><path d="M13.73 21a2 2 0 0 1-3.46 0"/>'),
    clip: svg('<path d="M16 4h2a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2h2"/><rect x="8" y="2" width="8" height="4" rx="1" ry="1"/>'),
    image: svg('<rect x="3" y="3" width="18" height="18" rx="2" ry="2"/><circle cx="8.5" cy="8.5" r="1.5"/><polyline points="21 15 16 10 5 21"/>'),
    clock: svg('<circle cx="12" cy="12" r="10"/><polyline points="12 6 12 12 16 14"/>'),
  };

  return `<!DOCTYPE html>
<html lang="en" data-theme="dark">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0, viewport-fit=cover" />
  <title>CloudeX Learn | Platform Kuiz Interaktif &amp; eLearning LMS</title>
  <meta name="description" content="CloudeX Learn (cloudex.bytex.work) ialah platform pembelajaran interaktif, pembina kuiz 61 jenis soalan, simulasi 2D/3D, dan pengurusan kursus LMS untuk pensyarah dan pelajar." />
  <meta name="keywords" content="CloudeX, CloudeX Learn, cloudex.bytex.work, kuiz interaktif, platform eLearning, LMS Malaysia, BTX quiz, simulasi pembelajaran" />
  <meta name="robots" content="index, follow, max-image-preview:large" />
  <link rel="canonical" href="https://cloudex.bytex.work/" />
  <meta property="og:type" content="website" />
  <meta property="og:site_name" content="CloudeX Learn" />
  <meta property="og:title" content="CloudeX Learn | Platform Kuiz Interaktif &amp; eLearning LMS" />
  <meta property="og:description" content="Bina kursus, jalankan kuiz interaktif 61 jenis soalan, simulasi 2D/3D, dan jejak prestasi pelajar di CloudeX Web &amp; App." />
  <meta property="og:url" content="https://cloudex.bytex.work/" />
  <meta name="twitter:card" content="summary_large_image" />
  <meta name="twitter:title" content="CloudeX Learn | Platform Kuiz Interaktif &amp; eLearning LMS" />
  <meta name="twitter:description" content="Platform pembelajaran moden untuk pensyarah dan pelajar: kuiz interaktif, BTX Studio, dan makmal 2D/3D." />
  <script type="application/ld+json">{"@context":"https://schema.org","@type":"WebApplication","name":"CloudeX Learn","alternateName":"CloudeX Web","url":"https://cloudex.bytex.work/","applicationCategory":"EducationalApplication","operatingSystem":"Web, Android","description":"Interactive Teaching, Learning & Assessment Platform with 61 BTX quiz question types, 2D/3D simulations, and course management for lecturers and students."}</script>
  <link rel="preconnect" href="https://fonts.googleapis.com" />
  <link rel="preconnect" href="https://fonts.gstatic.com" crossorigin />
  <link href="https://fonts.googleapis.com/css2?family=Inter:wght@400;500;600;700&family=JetBrains+Mono:wght@400;600&family=Plus+Jakarta+Sans:wght@600;700;800&display=swap" rel="stylesheet" />
  <link rel="stylesheet" href="https://cdn.jsdelivr.net/npm/katex@0.16.11/dist/katex.min.css" />
  <script src="https://cdn.jsdelivr.net/npm/katex@0.16.11/dist/katex.min.js"></script>
  <script src="https://cdn.jsdelivr.net/npm/jszip@3.10.1/dist/jszip.min.js"></script>
  <script src="https://cdn.jsdelivr.net/npm/three@0.160.0/build/three.min.js"></script>
  <style>${WEB_PORTAL_CSS}</style>
</head>
<body>
<div class="app-shell">
  <div class="sidebar-backdrop" id="sidebarBackdrop" onclick="toggleSidebar(false)"></div>
  <aside class="sidebar" id="sidebar">
    <div class="brand">
      <div class="brand-shapes" aria-hidden="true">
        <span class="shape-sq"></span>
        <span class="shape-ci"></span>
        <span class="shape-tr"></span>
      </div>
      <div class="brand-text">
        <div style="font-weight:700;font-size:15px;letter-spacing:-0.02em">CloudeX</div>
        <div style="font-size:11px;color:var(--text-muted);font-weight:500">bytex.work</div>
      </div>
      <button class="sidebar-collapse-btn" id="sidebarCollapseBtn" aria-label="Collapse sidebar" title="Collapse / Expand sidebar (Ctrl+B)" onclick="toggleSidebarCollapse()">
        <svg class="ico" style="width:15px;height:15px" viewBox="0 0 24 24"><polyline points="15 18 9 12 15 6"/></svg>
      </button>
    </div>

    <div class="mode-switcher hidden" id="modeSwitcher">
      <button class="mode-btn active" data-mode="student" onclick="setMode('student')">Student</button>
      <button class="mode-btn" data-mode="instructor" onclick="setMode('instructor')">Lecturer</button>
      <button class="mode-btn" data-mode="admin" onclick="setMode('admin')">Admin</button>
    </div>

    <div id="learningNav">
      <div class="nav-section-label">LEARNING</div>
      <button class="nav-btn active" title="Home" data-tab="dashboard" onclick="nav('dashboard')">${ICONS.home}<span>Home</span></button>
      <button class="nav-btn" title="Courses" data-tab="courses" onclick="nav('courses')">${ICONS.book}<span>Courses</span></button>
      <button class="nav-btn auth-only hidden" title="My Quizzes" data-tab="my-quizzes" onclick="nav('my-quizzes')">${ICONS.edit}<span>My Quizzes</span></button>
      <button class="nav-btn" title="Quiz Templates" data-tab="test-sandbox" onclick="nav('test-sandbox')">${ICONS.flask}<span>Quiz Templates</span></button>
      <a class="nav-btn" href="https://cloudearn.bytex.work/" title="Open Cloudearn Standalone Web App" style="text-decoration:none;color:inherit">${ICONS.link}<span>Cloudearn Web</span></a>
      <button class="nav-btn auth-only hidden" title="Practice" data-tab="play" onclick="nav('play')">${ICONS.play}<span>Practice</span></button>

      <details class="nav-more auth-only hidden">
        <summary><span>More Tools</span><span class="nav-more-caret">&#9662;</span></summary>
        <div style="display:flex;flex-direction:column;gap:2px;margin-top:4px">
          <button class="nav-btn" title="Assignments" data-tab="assignments" onclick="nav('assignments')">${ICONS.clip}<span>Assignments</span></button>
          <button class="nav-btn" title="Live Classroom" data-tab="classroom" onclick="nav('classroom')">${ICONS.users}<span>Live Classroom</span></button>
          <button class="nav-btn" title="Study Tools" data-tab="tools" onclick="nav('tools')">${ICONS.flask}<span>Study Tools</span></button>
          <button class="nav-btn" title="Discussions" data-tab="discussions" onclick="nav('discussions')">${ICONS.link}<span>Discussions</span></button>
          <button class="nav-btn" title="My Progress" data-tab="progress" onclick="nav('progress')">${ICONS.chart}<span>My Progress</span></button>
          <button class="nav-btn" title="Notifications" data-tab="notifications" onclick="nav('notifications')">${ICONS.bell}<span>Notifications</span></button>
        </div>
      </details>
    </div>

    <div id="workspaceNav" class="hidden">
      <div class="nav-section-label">LECTURER STUDIO</div>
      <button class="nav-btn" title="Public Courses" data-tab="my-courses" onclick="nav('my-courses')">${ICONS.folder}<span>Public Courses</span></button>
      <button class="nav-btn" title="Live Classroom" data-tab="classroom" onclick="nav('classroom')">${ICONS.users}<span>Live Classroom</span></button>
      <button class="nav-btn" title="Quiz Assignments" data-tab="assignments" onclick="nav('assignments')">${ICONS.clip}<span>Assignments</span></button>
      <button class="nav-btn" title="Question Bank" data-tab="question-bank" onclick="nav('question-bank')">${ICONS.db}<span>Question Bank</span></button>
      <button class="nav-btn" title="Media Library" data-tab="media-library" onclick="nav('media-library')">${ICONS.image}<span>Media Library</span></button>
      <button class="nav-btn" title="Discussions" data-tab="discussions" onclick="nav('discussions')">${ICONS.link}<span>Discussions</span></button>
      <button class="nav-btn" title="Shared Quizzes" data-tab="shared-quizzes" onclick="nav('shared-quizzes')">${ICONS.link}<span>Shared Quizzes</span></button>
      <button class="nav-btn" title="Course Analytics" data-tab="analytics" onclick="nav('analytics')">${ICONS.chart}<span>Analytics</span></button>
    </div>

    <div id="adminNav" class="hidden">
      <div class="nav-section-label">ADMINISTRATION</div>
      <button class="nav-btn" title="BTX Studio" data-tab="btx-studio" onclick="nav('btx-studio')">${ICONS.pkg}<span>BTX Studio</span></button>
      <button class="nav-btn" title="Validation Centre" data-tab="validation" onclick="nav('validation')">${ICONS.shield}<span>Validation Centre</span></button>
      <button class="nav-btn" title="Users & Requests" data-tab="users" onclick="nav('users')">${ICONS.users}<span>Users &amp; Requests</span></button>
      <button class="nav-btn" title="Quiz Analytics" data-tab="analytics" onclick="nav('analytics')">${ICONS.chart}<span>Quiz Analytics</span></button>
      <button class="nav-btn" title="Audit & System Health" data-tab="audit-health" onclick="nav('audit-health')">${ICONS.clock}<span>Audit &amp; Health</span></button>
      <button class="nav-btn" title="Storage Management" data-tab="storage" onclick="nav('storage')">${ICONS.db}<span>Storage Management</span></button>
    </div>

    <div class="nav-section-label">ACCOUNT</div>
    <button class="nav-btn auth-only hidden" title="Profile & Verify" data-tab="profile" onclick="nav('profile')">${ICONS.user}<span>Profile &amp; Verify</span></button>
    <button class="nav-btn" title="Settings" data-tab="settings" onclick="nav('settings')">${ICONS.settings}<span>Settings</span></button>

    <div class="sidebar-promo">
      <div class="sidebar-promo-details">
        <div style="font-size:12.5px;font-weight:600;margin-bottom:4px" id="sidebarUser">Guest</div>
        <div style="margin-bottom:12px"><span id="roleBadge" class="pill pill-muted">guest</span></div>
      </div>
      <button class="btn btn-primary" style="width:100%" id="sidebarAuthBtn" title="Sign In / Account" onclick="openAuthModal()">Sign In / Sync</button>
    </div>
  </aside>

  <main class="main">
    <header class="topbar">
      <div class="topbar-left">
        <button class="btn btn-icon mobile-menu-btn" aria-label="Open navigation menu" title="Menu" onclick="toggleSidebar()">${ICONS.menu}</button>
        <strong style="font-family:'Plus Jakarta Sans','Inter',sans-serif;font-size:18px;font-weight:700;letter-spacing:-0.02em" id="pageTitle">Overview</strong>
        <span class="portal-status-pill" id="modeTopPillWrap"><span class="portal-status-dot"></span><span id="modeTopPill">Student Portal</span></span>
      </div>
      <div class="topbar-center">
        <div class="search-box">
          ${ICONS.search}
          <input id="globalSearch" aria-label="Search courses, quizzes or codes" placeholder="Search courses, quizzes or codes..." oninput="onGlobalSearch(this.value)" />
          <span class="kbd">&#8984;K</span>
        </div>
      </div>
      <div class="topbar-right">
        <div class="lang-segment" role="group" aria-label="Language switch">
          <button type="button" class="lang-seg-btn active" id="langBtnEn" onclick="setLang('en')">EN</button>
          <button type="button" class="lang-seg-btn" id="langBtnMs" onclick="setLang('ms')">MS</button>
        </div>
        <button class="btn btn-icon auth-only hidden" onclick="nav('notifications')" id="notifBellBtn" aria-label="Notifications" title="Notification Centre">${ICONS.bell}</button>
        <button class="btn btn-icon" onclick="toggleTheme()" id="themeBtn" aria-label="Toggle theme" title="Toggle theme">${ICONS.moon}</button>
        <button class="btn btn-primary" style="min-height:38px;padding:7px 15px;border-radius:12px" onclick="openAuthModal()" id="topAuthBtn">
          <svg class="ico" style="width:15px;height:15px" viewBox="0 0 24 24"><path d="M15 3h4a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2h-4"/><polyline points="10 17 15 12 10 7"/><line x1="15" y1="12" x2="3" y2="12"/></svg>
          <span id="topAuthLabel">Sign In</span>
        </button>
      </div>
    </header>

    <div class="content" id="appContent">
      <div class="card">
        <h1 class="h1" style="font-size:24px;margin:0 0 8px">CloudeX Learn: Platform Kuiz Interaktif &amp; eLearning LMS</h1>
        <p class="muted" style="margin:0">Memuatkan portal pembelajaran CloudeX (cloudex.bytex.work) untuk kursus, kuiz interaktif 61 jenis soalan, dan makmal simulasi 2D/3D...</p>
      </div>
    </div>
  </main>
</div>

<nav class="mobile-nav" aria-label="Mobile Navigation">
  <button class="active" data-tab="dashboard" onclick="nav('dashboard')">${ICONS.home}<span>Home</span></button>
  <button data-tab="courses" onclick="nav('courses')">${ICONS.book}<span>Courses</span></button>
  <button data-tab="test-sandbox" onclick="nav('test-sandbox')">${ICONS.flask}<span>Studio</span></button>
  <button class="auth-only hidden" data-tab="play" onclick="nav('play')">${ICONS.play}<span>Play</span></button>
  <button onclick="toggleSidebar()">${ICONS.menu}<span>Menu</span></button>
</nav>

<div class="modal-backdrop hidden" id="authModal" onclick="if(event.target===this)closeAuthModal()">
  <div class="modal" role="dialog" aria-modal="true" aria-labelledby="authModalTitle">
    <div class="space-between" style="margin-bottom:14px">
      <div>
        <h2 class="h2" id="authModalTitle" style="margin:0">CloudeX Account</h2>
        <div class="muted" style="font-size:12px">Sign in to sync courses, quizzes, and progress</div>
      </div>
      <button class="btn btn-sm" onclick="closeAuthModal()" aria-label="Close modal">Close</button>
    </div>
    <div id="authErrorBox" class="alert-box alert-error hidden"></div>
    <div id="authSignedInBox" class="hidden">
      <div class="card-elevated" style="margin-bottom:14px">
        <p class="muted" id="authUserInfo" style="margin:0"></p>
      </div>
      <div class="row" style="margin-top:12px">
        <button class="btn" id="btnResetPass" onclick="sendPasswordReset(this)">Reset Password</button>
        <button class="btn btn-danger" id="btnSignOut" onclick="doSignOut(this)">Sign Out</button>
      </div>
    </div>
    <div id="authFormBox">
      <button class="btn btn-primary" id="btnGoogleAuth" style="width:100%;margin-bottom:14px" onclick="signInGoogle(this)">Continue with Google</button>
      <div class="tabs">
        <button class="tab-pill active" id="authTabEmail" onclick="switchAuthTab('email')">Email &amp; Password</button>
        <button class="tab-pill" id="authTabPhone" onclick="switchAuthTab('phone')">Phone OTP</button>
      </div>
      <div id="emailAuthPane">
        <div class="field"><label for="authEmail">Email</label><input id="authEmail" type="email" autocomplete="email" placeholder="you@example.com" /></div>
        <div class="field">
          <label for="authPass">Password</label>
          <div class="input-with-action">
            <input id="authPass" type="password" autocomplete="current-password" placeholder="Enter your password" />
            <button type="button" class="input-action-btn" aria-label="Toggle password visibility" title="Show or hide password" onclick="togglePasswordVisibility()">${ICONS.eye}</button>
          </div>
        </div>
        <div class="row">
          <button class="btn btn-primary" id="btnEmailSignIn" style="flex:1" onclick="signInEmail(this)">Sign In</button>
          <button class="btn" id="btnEmailSignUp" style="flex:1" onclick="signUpEmail(this)">Sign Up</button>
        </div>
      </div>
      <div id="phoneAuthPane" class="hidden">
        <div class="field"><label for="authPhone">Phone Number (+60...)</label><input id="authPhone" placeholder="+60123456789" /></div>
        <div id="recaptcha-container" style="margin-bottom:10px"></div>
        <button class="btn btn-primary" id="btnSendOtp" style="width:100%;margin-bottom:10px" onclick="sendPhoneOtp(this)">Send OTP</button>
        <div class="field"><label for="authOtp">6-Digit OTP</label><input id="authOtp" placeholder="123456" /></div>
        <button class="btn btn-success" id="btnVerifyOtp" style="width:100%" onclick="verifyPhoneOtp(this)">Verify OTP</button>
      </div>
    </div>
  </div>
</div>

<div class="modal-backdrop hidden" id="genericModal" onclick="if(event.target===this)closeGenericModal()">
  <div class="modal" style="max-width:680px" id="genericModalBody"></div>
</div>

<div id="toast" class="toast hidden"></div>

<script type="module">
  import { initializeApp } from 'https://www.gstatic.com/firebasejs/10.14.1/firebase-app.js';
  import {
    getAuth,
    onAuthStateChanged,
    GoogleAuthProvider,
    signInWithPopup,
    signInWithEmailAndPassword,
    createUserWithEmailAndPassword,
    sendPasswordResetEmail,
    RecaptchaVerifier,
    signInWithPhoneNumber,
    signOut
  } from 'https://www.gstatic.com/firebasejs/10.14.1/firebase-auth.js';

  const BTX_61_TYPES = ${btxTypesJson};
  const BTX_TYPE_MAP = Object.fromEntries(BTX_61_TYPES.map(t => [t.id, t]));
  const BTX_TYPE_ALIASES = ${btxAliasesJson};
  const ORIGIN = ${safeOrigin};
  const ICO = ${JSON.stringify(ICONS)};

  const normalizeBtxType = ${normalizeBtxType.toString()};
  const getSampleQuestionForType = ${getSampleQuestionForType.toString()};
  const validateBtxCoursePackage = ${validateBtxCoursePackage.toString()};
  const analyzeMergeConflicts = ${analyzeMergeConflicts.toString()};

  const firebaseConfig = {
    apiKey: ${safeApiKey},
    authDomain: ${safeProjectId} + '.firebaseapp.com',
    projectId: ${safeProjectId},
    storageBucket: ${safeProjectId} + '.firebasestorage.app',
    messagingSenderId: '7183875842',
    appId: '1:7183875842:web:8cd0f8126b990536a74c1b',
  };
  const fbApp = initializeApp(firebaseConfig);
  const auth = getAuth(fbApp);

  let currentUser = null;
  let idToken = '';
  let confirmationResult = null;
  let recaptchaVerifier = null;
  let quizTimerHandle = null;

  const COURSE_ACCENTS = ['#55A69A', '#E6AD55', '#8A76C6', '#648FD0'];

  const state = {
    tab: 'dashboard',
    lang: localStorage.getItem('cx_lang') || 'en',
    theme: localStorage.getItem('cx_theme') || 'dark',
    search: '',
    courseFilter: 'all',
    categoryFilter: 'all',
    role: 'guest',
    verified: false,
    profileCompleted: true,
    userProfile: null,
    onboardingMode: false,
    onboardingType: 'student',
    institution: '',
    myRoleRequest: null,
    roleRequests: [],
    mode: localStorage.getItem('cx_mode') || 'student',
    courses: [],
    packages: [],
    shares: [],
    attempts: [],
    users: [],
    storageBuckets: [],
    questionBank: [],
    assignments: [],
    mediaLibrary: [],
    notifications: [],
    classrooms: [],
    activeClassroom: null,
    discussions: [],
    toolsSubtab: 'calculator',
    calcExpr: '',
    calcResult: '0',
    calcDeg: true,
    calcHistory: [],
    mathInput: 'V = I \\\\cdot R \\\\\\\\ P = \\\\frac{V^2}{R}',
    flashIdx: 0,
    flashFlipped: false,
    readNotifIds: JSON.parse(localStorage.getItem('cx_read_notifs') || '[]'),
    auditLogs: [],
    systemHealth: null,
    qbSubtab: 'bank',
    notesPreviewMode: false,
    textScale: localStorage.getItem('cx_text_scale') || 'default',
    reducedMotion: localStorage.getItem('cx_reduced_motion') === '1',
    personalQuizzes: JSON.parse(localStorage.getItem('cx_personal_quizzes') || '[]'),
    editingPersonalQuiz: null,
    progress: JSON.parse(localStorage.getItem('cx_progress') || '{"xp":0,"dailyGoal":100,"streak":0,"completedChapters":[],"mistakes":[]}'),
    activeCourse: null,
    activeChapterIdx: 0,
    activeVideoSegIdx: 0,
    workspaceSubtab: 'notes',
    activeQuiz: null,
    matchLeftIdx: null,
    editingCourse: null,
    editingChapterIdx: 0,
    editingQuizIdx: 0,
    editingQuestionIdx: -1,
    btxSubtab: 'dashboard',
    uploadProgress: null,
    lastValidationReport: null,
    pendingImportCourse: null,
    pendingImportPkgMeta: null,
    demoLabCategory: 'all',
    demoLabActiveType: 'multiple_choice',
    pseudocodeInput: 'SET x = 4\\nSET y = 6\\nSET sum = x + y\\nPRINT sum',
    pseudocodeOutput: '',
  };

  document.documentElement.setAttribute('data-theme', state.theme);
  const syncThemeIcon = () => {
    const tb = document.getElementById('themeBtn');
    if (tb) tb.innerHTML = state.theme === 'dark' ? ICO.moon : ICO.sun;
  };
  const syncLangButtons = () => {
    document.getElementById('langBtnEn')?.classList.toggle('active', state.lang !== 'ms');
    document.getElementById('langBtnMs')?.classList.toggle('active', state.lang === 'ms');
  };
  syncThemeIcon();
  syncLangButtons();
  document.addEventListener('keydown', (e) => {
    if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'k') {
      e.preventDefault();
      document.getElementById('globalSearch')?.focus();
    } else if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'b') {
      e.preventDefault();
      toggleSidebarCollapse();
    } else if (e.key === 'Escape') {
      closeAuthModal();
      closeGenericModal();
      toggleSidebar(false);
    }
  });

  function esc(s) {
    return String(s ?? '').replace(/&/g,'&amp;').replace(/</g,'&lt;').replace(/>/g,'&gt;').replace(/"/g,'&quot;');
  }

  function loc(val) {
    if (val == null) return '';
    if (typeof val === 'string') {
      const m = val.match(/\\{en:\\s*([\\s\\S]*?),\\s*ms:\\s*([\\s\\S]*?)\\}/);
      if (m) return state.lang === 'ms' ? m[2].trim() : m[1].trim();
      return val;
    }
    if (typeof val === 'object') return val[state.lang] || val.en || val.ms || Object.values(val)[0] || '';
    return String(val);
  }

  function resolveMediaUrl(u) {
    const s = String(u || '').trim();
    if (!s) return '';
    if (s.startsWith('http://') || s.startsWith('https://') || s.startsWith('data:') || s.startsWith('/')) return s;
    if (s.startsWith('assets/')) return '/' + s;
    return s;
  }

  function renderNoteBlockWeb(nb) {
    if (!nb || typeof nb !== 'object') return \`<div style="margin-bottom:12px;line-height:1.65">\${renderRichText(nb)}</div>\`;
    const t = String(nb.type || 'paragraph');
    const title = loc(nb.title);
    const content = loc(nb.content || nb.text || '');
    const items = Array.isArray(nb.items) ? nb.items : [];
    const imgSrc = resolveMediaUrl(nb.imageUrl);
    if (t === 'heading') return \`<h3 class="h2" style="margin:14px 0 6px;border-bottom:1px solid var(--border);padding-bottom:6px">\${esc(title || content)}</h3>\`;
    if (t === 'subheading') return \`<h4 style="margin:12px 0 4px;font-size:15.5px;font-weight:700;color:var(--accent)">\${esc(title || content)}</h4>\`;
    if (t === 'equation' || t === 'formula') return \`<div class="card-elevated" style="margin-bottom:10px;border-left:3px solid var(--sky)"><div class="eyebrow" style="margin-bottom:4px">\${esc(title || 'Formula')}</div><div style="line-height:1.65">\${renderRichText(content)}</div></div>\`;
    if (t === 'calloutHighlight' || t === 'worked_example' || t === 'callout') return \`<div class="card-elevated" style="margin-bottom:10px;border-left:3px solid var(--green)"><strong style="color:var(--green);display:block;margin-bottom:4px">\${esc(title || 'Worked Example')}</strong><div style="line-height:1.65">\${renderRichText(content)}</div></div>\`;
    if (t === 'definition') return \`<div class="card-elevated" style="margin-bottom:10px;border-left:3px solid var(--purple)"><strong style="color:var(--purple);display:block;margin-bottom:4px">\${esc(title || 'Definition')}</strong><div style="line-height:1.65">\${renderRichText(content)}</div></div>\`;
    if (t === 'keyTakeaways' || t === 'summary') return \`<div class="card-elevated" style="margin-bottom:10px;border-left:3px solid var(--orange)"><strong style="color:var(--orange);display:block;margin-bottom:4px">\${esc(title || 'Key Takeaways')}</strong>\${content ? \`<div style="line-height:1.6">\${renderRichText(content)}</div>\` : ''}\${items.length ? \`<ul style="margin:6px 0 0 18px;line-height:1.6">\${items.map(it => \`<li>\${renderRichText(it)}</li>\`).join('')}</ul>\` : ''}</div>\`;
    if (t === 'codeSnippet' || t === 'code') return \`<div class="card-elevated" style="margin-bottom:10px">\${title ? \`<div class="eyebrow" style="margin-bottom:6px">\${esc(title)}</div>\` : ''}<pre class="mono" style="margin:0;overflow-x:auto;font-size:12.5px;line-height:1.5">\${esc(content)}</pre></div>\`;
    if ((t === 'image' || t === 'diagram') && imgSrc) return \`<div class="card-elevated" style="margin-bottom:12px">\${title ? \`<strong style="display:block;margin-bottom:6px">\${esc(title)}</strong>\` : ''}<img src="\${esc(imgSrc)}" alt="\${esc(title || 'Diagram')}" style="max-width:100%;max-height:320px;border-radius:10px;display:block;background:#fff;padding:4px" />\${nb.caption || content ? \`<div class="muted" style="font-size:12px;margin-top:6px">\${renderRichText(nb.caption || content)}</div>\` : ''}</div>\`;
    if (t === 'table' && Array.isArray(nb.tableRows) && nb.tableRows.length) return \`<div class="card-elevated" style="margin-bottom:12px;overflow-x:auto">\${title ? \`<strong style="display:block;margin-bottom:6px">\${esc(title)}</strong>\` : ''}<table style="width:100%;border-collapse:collapse;font-size:13px">\${nb.tableRows.map((row, ri) => \`<tr>\${(Array.isArray(row)?row:[]).map(cell => ri===0 ? \`<th style="text-align:left;padding:6px 8px;border-bottom:1px solid var(--border)">\${esc(loc(cell))}</th>\` : \`<td style="padding:6px 8px;border-bottom:1px solid rgba(148,163,184,0.16)">\${esc(loc(cell))}</td>\`).join('')}</tr>\`).join('')}</table></div>\`;
    if ((t === 'bulletList' || t === 'numberedList') && items.length) return \`<div style="margin-bottom:10px">\${title ? \`<strong style="display:block;margin-bottom:4px">\${esc(title)}</strong>\` : ''}<\${t==='numberedList'?'ol':'ul'} style="margin:4px 0 0 18px;line-height:1.6">\${items.map(it => \`<li>\${renderRichText(it)}</li>\`).join('')}</\${t==='numberedList'?'ol':'ul'}></div>\`;
    return \`<div style="margin-bottom:10px;line-height:1.65">\${title ? \`<strong style="display:block;margin-bottom:4px">\${esc(title)}</strong>\` : ''}\${renderRichText(content)}</div>\`;
  }

  function renderRichText(text) {
    let s = esc(loc(text));
    s = s.replace(/\\$\\$([\\s\\S]*?)\\$\\$/g, (_, tex) => {
      try { return katex.renderToString(tex, { displayMode: true, throwOnError: false }); } catch { return tex; }
    });
    s = s.replace(/\\$([^$\\n]+?)\\$/g, (_, tex) => {
      try { return katex.renderToString(tex, { displayMode: false, throwOnError: false }); } catch { return tex; }
    });
    s = s.replace(/\\*\\*(.+?)\\*\\*/g, '<strong>$1</strong>');
    s = s.replace(/\\*(.+?)\\*/g, '<em>$1</em>');
    s = s.replace(/\`([^\`]+)\`/g, '<code style="background:var(--surface-elevated);padding:2px 5px;border-radius:5px">$1</code>');
    return s.replace(/\\n/g, '<br/>');
  }

  function formatBytes(bytes) {
    const b = Number(bytes || 0);
    if (b < 1024) return b + ' B';
    if (b < 1024 * 1024) return (b / 1024).toFixed(1) + ' KB';
    return (b / (1024 * 1024)).toFixed(2) + ' MB';
  }

  function showToast(msg, kind = 'info') {
    const el = document.getElementById('toast');
    el.textContent = msg;
    el.className = 'toast' + (kind === 'success' ? ' toast-success' : kind === 'error' ? ' toast-error' : '');
    clearTimeout(window.__toastT);
    window.__toastT = setTimeout(() => el.classList.add('hidden'), 3400);
  }
  window.showToast = showToast;

  function setBtnLoading(btn, loading, label) {
    if (!btn) return;
    if (loading) {
      if (!btn.dataset.origHtml) btn.dataset.origHtml = btn.innerHTML;
      btn.classList.add('is-loading');
      btn.disabled = true;
      btn.innerHTML = '<span class="btn-spinner"></span><span>' + esc(label || 'Processing...') + '</span>';
    } else {
      btn.classList.remove('is-loading');
      btn.disabled = false;
      if (btn.dataset.origHtml) {
        btn.innerHTML = btn.dataset.origHtml;
        delete btn.dataset.origHtml;
      }
    }
  }

  function setAuthError(msg) {
    const box = document.getElementById('authErrorBox');
    if (!box) return;
    if (!msg) { box.classList.add('hidden'); box.textContent = ''; }
    else { box.textContent = msg; box.classList.remove('hidden'); }
  }

  async function apiFetch(path, opts = {}) {
    const headers = { 'Content-Type': 'application/json', ...(opts.headers || {}) };
    if (idToken) headers['Authorization'] = 'Bearer ' + idToken;
    if (currentUser?.uid) headers['X-CloudeX-Id'] = currentUser.uid;
    const res = await fetch(path, { ...opts, headers });
    return res.json();
  }

  function saveProgressLocal() {
    localStorage.setItem('cx_progress', JSON.stringify(state.progress));
    if (idToken) apiFetch('/api/learn/progress', { method: 'POST', body: JSON.stringify(state.progress) }).catch(() => {});
  }

  function updateRoleVisibility() {
    const isSignedIn = Boolean(currentUser);
    const isInst = isSignedIn && (state.role === 'instructor' || state.role === 'admin');
    const isAdmin = isSignedIn && state.role === 'admin';
    if (!isSignedIn) state.mode = 'student';
    if (state.mode === 'admin' && !isAdmin) state.mode = isInst ? 'instructor' : 'student';
    if (state.mode === 'instructor' && !isInst) state.mode = 'student';
    localStorage.setItem('cx_mode', state.mode);

    document.querySelectorAll('.auth-only').forEach(el => el.classList.toggle('hidden', !isSignedIn));
    document.getElementById('learningNav').classList.toggle('hidden', state.mode !== 'student');
    document.getElementById('workspaceNav').classList.toggle('hidden', state.mode !== 'instructor' || !isInst);
    document.getElementById('adminNav').classList.toggle('hidden', state.mode !== 'admin' || !isAdmin);

    document.querySelectorAll('#modeSwitcher .mode-btn').forEach(btn => {
      const m = btn.dataset.mode;
      const allowed = m === 'student' || (m === 'instructor' && isInst) || (m === 'admin' && isAdmin);
      btn.classList.toggle('hidden', !allowed);
      btn.classList.toggle('active', m === state.mode);
    });
    document.getElementById('modeSwitcher').classList.toggle('hidden', !isInst);
    document.getElementById('modeTopPill').textContent =
      !isSignedIn
        ? 'Guest Preview'
        : state.mode === 'admin'
          ? 'Admin Studio'
          : state.mode === 'instructor'
            ? 'Verified Lecturer'
            : 'Student Portal';
    const rb = document.getElementById('roleBadge');
    if (rb) {
      if (state.role === 'admin') { rb.textContent = 'Admin (Verified)'; rb.className = 'pill pill-success'; }
      else if (state.role === 'instructor') { rb.textContent = state.verified ? 'Verified Lecturer' : 'Lecturer'; rb.className = 'pill pill-info'; }
      else if (state.role === 'student') { rb.textContent = state.verified ? 'Verified Student' : 'Student'; rb.className = 'pill pill-muted'; }
      else { rb.textContent = 'Guest'; rb.className = 'pill pill-muted'; }
    }
  }

  window.setMode = (mode) => {
    const isInst = state.role === 'instructor' || state.role === 'admin';
    const isAdmin = state.role === 'admin';
    if (mode === 'admin' && !isAdmin) return showToast('Admin role required');
    if (mode === 'instructor' && !isInst) return showToast('Instructor role required');
    state.mode = mode;
    localStorage.setItem('cx_mode', mode);
    state.activeCourse = null;
    state.editingCourse = null;
    state.activeQuiz = null;
    updateRoleVisibility();
    if (mode === 'student') nav('dashboard');
    else if (mode === 'instructor') nav('my-courses');
    else if (mode === 'admin') nav('btx-studio');
  };

  onAuthStateChanged(auth, async (user) => {
    currentUser = user;
    idToken = user ? await user.getIdToken() : '';
    document.getElementById('sidebarUser').textContent = user ? (user.displayName || user.email || user.phoneNumber) : 'Guest';
    const topAuthLbl = document.getElementById('topAuthLabel');
    if (topAuthLbl) topAuthLbl.textContent = user ? (user.displayName || 'Account') : 'Sign In';
    document.getElementById('sidebarAuthBtn').textContent = user ? 'Account Settings' : 'Sign In / Sign Up';
    document.getElementById('authSignedInBox').classList.toggle('hidden', !user);
    document.getElementById('authFormBox').classList.toggle('hidden', !!user);
    if (user) {
      document.getElementById('authUserInfo').textContent = 'Signed in as ' + (user.email || user.phoneNumber || user.uid);
      const me = await apiFetch('/api/learn/me');
      state.role = me.role || 'student';
      state.verified = Boolean(me.verified);
      state.profileCompleted = Boolean(me.profileCompleted);
      state.userProfile = me.profile || null;
      state.institution = me.institution || '';
      state.myRoleRequest = me.myRequest || null;
      if (!state.profileCompleted) {
        state.onboardingMode = true;
      }
      const prog = await apiFetch('/api/learn/progress');
      if (prog.progress) {
        state.progress = { ...state.progress, ...prog.progress };
        if (Array.isArray(prog.progress.personalQuizzes) && prog.progress.personalQuizzes.length && !state.personalQuizzes.length) {
          state.personalQuizzes = prog.progress.personalQuizzes;
          localStorage.setItem('cx_personal_quizzes', JSON.stringify(state.personalQuizzes));
        }
      }
    } else {
      state.role = 'guest';
      state.verified = false;
      state.profileCompleted = true;
      state.userProfile = null;
      state.onboardingMode = false;
      state.institution = '';
      state.myRoleRequest = null;
    }
    updateRoleVisibility();
    await loadAllData();
    render();
  });

  async function loadAllData() {
    const [cRes, aRes, pRes, asgRes, ntfRes, clsRes, discRes] = await Promise.all([
      apiFetch('/api/learn/courses?includeArchived=1'),
      apiFetch('/api/learn/attempts'),
      apiFetch('/api/learn/packages'),
      apiFetch('/api/learn/assignments').catch(() => ({ assignments: [] })),
      apiFetch('/api/learn/notifications').catch(() => ({ notifications: [] })),
      apiFetch('/api/learn/classrooms').catch(() => ({ sessions: [] })),
      apiFetch('/api/learn/discussions').catch(() => ({ threads: [] })),
    ]);
    state.courses = cRes.courses || [];
    state.attempts = aRes.attempts || [];
    state.packages = pRes.packages || [];
    state.assignments = asgRes.assignments || [];
    state.notifications = ntfRes.notifications || [];
    state.classrooms = clsRes.sessions || [];
    state.discussions = discRes.threads || [];
    if (state.role === 'instructor' || state.role === 'admin') {
      const [sRes, qbRes, medRes] = await Promise.all([
        apiFetch('/api/learn/shares').catch(() => ({ shares: [] })),
        apiFetch('/api/learn/question-bank').catch(() => ({ questions: [] })),
        apiFetch('/api/learn/media').catch(() => ({ media: [] })),
      ]);
      state.shares = sRes.shares || [];
      state.questionBank = qbRes.questions || [];
      state.mediaLibrary = medRes.media || [];
    }
    if (state.role === 'admin') {
      const [uRes, stRes, rqRes, audRes, hlthRes] = await Promise.all([
        apiFetch('/api/learn/users').catch(() => ({ users: [] })),
        apiFetch('/api/learn/storage').catch(() => ({ buckets: [] })),
        apiFetch('/api/learn/role-requests').catch(() => ({ requests: [] })),
        apiFetch('/api/learn/audit').catch(() => ({ logs: [] })),
        apiFetch('/api/learn/system-health').catch(() => ({ health: null })),
      ]);
      state.users = uRes.users || [];
      state.storageBuckets = stRes.buckets || [];
      state.roleRequests = rqRes.requests || [];
      state.auditLogs = audRes.logs || [];
      state.systemHealth = hlthRes.health || null;
    }
  }

  // Auth
  window.openAuthModal = () => { setAuthError(''); document.getElementById('authModal').classList.remove('hidden'); };
  window.closeAuthModal = () => { setAuthError(''); document.getElementById('authModal').classList.add('hidden'); };
  window.togglePasswordVisibility = () => {
    const inp = document.getElementById('authPass');
    if (!inp) return;
    inp.type = inp.type === 'password' ? 'text' : 'password';
  };
  window.switchAuthTab = (t) => {
    setAuthError('');
    document.getElementById('authTabEmail').classList.toggle('active', t === 'email');
    document.getElementById('authTabPhone').classList.toggle('active', t === 'phone');
    document.getElementById('emailAuthPane').classList.toggle('hidden', t !== 'email');
    document.getElementById('phoneAuthPane').classList.toggle('hidden', t !== 'phone');
  };
  window.signInGoogle = async (btn) => {
    setAuthError('');
    setBtnLoading(btn, true, 'Connecting...');
    try { await signInWithPopup(auth, new GoogleAuthProvider()); closeAuthModal(); showToast('Signed in with Google', 'success'); }
    catch (e) { setAuthError(e.message); showToast(e.message, 'error'); }
    finally { setBtnLoading(btn, false); }
  };
  window.signInEmail = async (btn) => {
    const email = document.getElementById('authEmail').value.trim();
    const pass = document.getElementById('authPass').value;
    if (!email || !pass) return setAuthError('Please enter both email and password.');
    setAuthError('');
    setBtnLoading(btn, true, 'Signing in...');
    try { await signInWithEmailAndPassword(auth, email, pass); closeAuthModal(); showToast('Signed in successfully', 'success'); }
    catch (e) { setAuthError(e.message); showToast(e.message, 'error'); }
    finally { setBtnLoading(btn, false); }
  };
  window.signUpEmail = async (btn) => {
    const email = document.getElementById('authEmail').value.trim();
    const pass = document.getElementById('authPass').value;
    if (!email || pass.length < 6) return setAuthError('Enter a valid email and a password of at least 6 characters.');
    setAuthError('');
    setBtnLoading(btn, true, 'Creating...');
    try {
      await createUserWithEmailAndPassword(auth, email, pass);
      state.onboardingMode = true;
      closeAuthModal();
      showToast('Account created. Complete your profile details.', 'success');
    } catch (e) { setAuthError(e.message); showToast(e.message, 'error'); }
    finally { setBtnLoading(btn, false); }
  };

  window.submitOnboarding = async (btn) => {
    if (!currentUser) return openAuthModal();
    const accountType = state.onboardingType === 'lecturer' ? 'lecturer' : 'student';
    const fullName = document.getElementById('obFullName')?.value.trim() || '';
    const username = document.getElementById('obUsername')?.value.trim() || '';
    const institution = document.getElementById('obInstitution')?.value.trim() || '';
    if (!fullName || !username) return showToast('Please enter your Full Name and Username', 'error');

    const payload = { accountType, fullName, username, institution };
    if (accountType === 'student') {
      payload.programName = document.getElementById('obProgram')?.value.trim() || '';
      payload.studyDurationYears = document.getElementById('obDuration')?.value.trim() || '';
      payload.startYear = document.getElementById('obStartYear')?.value.trim() || '';
      payload.endYear = document.getElementById('obEndYear')?.value.trim() || '';
      if (!payload.programName) return showToast('Please enter your field of study / program', 'error');
    } else {
      payload.teachingSubject = document.getElementById('obSubject')?.value.trim() || '';
      payload.subjectCode = document.getElementById('obSubjectCode')?.value.trim() || '';
      payload.staffId = document.getElementById('obStaffId')?.value.trim() || '';
      if (!payload.teachingSubject || !payload.subjectCode) {
        return showToast('Please enter the subject you teach and subject code', 'error');
      }
    }

    setBtnLoading(btn, true, accountType === 'lecturer' ? 'Submitting Verification...' : 'Saving Profile...');
    try {
      const res = await apiFetch('/api/learn/profile/onboarding', {
        method: 'POST',
        body: JSON.stringify(payload),
      });
      if (!res.ok) return showToast(res.error || 'Failed to save profile', 'error');
      state.profileCompleted = true;
      state.onboardingMode = false;
      state.userProfile = res.profile || null;
      state.institution = institution;
      if (res.request) state.myRoleRequest = res.request;
      showToast(
        accountType === 'lecturer'
          ? 'Profile saved! Verified Lecturer request sent to Admin.'
          : 'Welcome to CloudeX Learn! Your student profile is ready.',
        'success'
      );
      render();
    } finally {
      setBtnLoading(btn, false);
    }
  };

  function renderOnboardingPage() {
    const isLec = state.onboardingType === 'lecturer';
    const defName = currentUser?.displayName || state.userProfile?.fullName || '';
    const defUser = (currentUser?.email?.split('@')[0] || '').replace(/[^a-zA-Z0-9_.]/g, '').toLowerCase();
    return \`<div style="max-width:720px;margin:10px auto">
      <div class="card" style="padding:28px">
        <span class="hero-env-pill" style="margin-bottom:12px"><span class="hero-env-dot"></span><span>First-Time Account Setup</span></span>
        <h1 class="h1" style="font-size:26px;margin-bottom:6px">Complete Your CloudeX Profile</h1>
        <p class="muted" style="margin:0 0 20px">Tell us whether you are a Student or a Lecturer so we can configure your workspace properly.</p>

        <div class="grid-2" style="margin-bottom:20px">
          <button type="button" class="action-tile \${!isLec ? 'tile-coral' : ''}" style="border-color:\${!isLec ? 'var(--sky)' : 'var(--glass-border)'};background:\${!isLec ? 'var(--sky-soft)' : 'var(--glass-card)'}" onclick="state.onboardingType='student';render()">
            <div class="action-tile-head"><span class="action-tile-kicker">Student</span><span class="action-tile-ico">\${ICO.book}</span></div>
            <div class="action-tile-title">I am a Student</div>
            <div class="action-tile-sub">Study courses &amp; create private self-quizzes</div>
          </button>
          <button type="button" class="action-tile \${isLec ? 'tile-violet' : ''}" style="border-color:\${isLec ? 'var(--purple)' : 'var(--glass-border)'};background:\${isLec ? 'var(--purple-soft)' : 'var(--glass-card)'}" onclick="state.onboardingType='lecturer';render()">
            <div class="action-tile-head"><span class="action-tile-kicker">Lecturer</span><span class="action-tile-ico">\${ICO.shield}</span></div>
            <div class="action-tile-title">I am a Lecturer</div>
            <div class="action-tile-sub">Request Verified Badge to publish public courses</div>
          </button>
        </div>

        <div class="grid-2">
          <div class="field"><label>Full Name (Nama Penuh) *</label><input id="obFullName" value="\${esc(defName)}" placeholder="e.g. Ahmad Danish / Dr. Aisyah" /></div>
          <div class="field"><label>Username *</label><input id="obUsername" value="\${esc(defUser)}" placeholder="e.g. ahmad_danish" /></div>
        </div>
        <div class="field"><label>University / College / School (Institusi)</label><input id="obInstitution" placeholder="e.g. UTM / Politeknik / Kolej Matrikulasi" /></div>

        \${!isLec ? \`<div class="card-elevated" style="margin:12px 0 18px">
          <h3 class="h3" style="margin-bottom:10px">Student Academic Details</h3>
          <div class="field"><label>Field of Study / Program (Pengajian apa?) *</label><input id="obProgram" placeholder="e.g. Diploma Kejuruteraan Elektrik / Sains Komputer" /></div>
          <div class="grid-4" style="grid-template-columns:repeat(3,minmax(0,1fr))">
            <div class="field"><label>Duration (Berapa tahun?)</label><input id="obDuration" placeholder="e.g. 3 Tahun" /></div>
            <div class="field"><label>Start Year (Mula bila?)</label><input id="obStartYear" placeholder="e.g. 2024" /></div>
            <div class="field"><label>End Year (Habis bila?)</label><input id="obEndYear" placeholder="e.g. 2027" /></div>
          </div>
        </div>\` : \`<div class="card-elevated" style="margin:12px 0 18px">
          <h3 class="h3" style="margin-bottom:10px">Lecturer Verification Details</h3>
          <div class="grid-2">
            <div class="field"><label>Subject Taught (Ajar subjek apa?) *</label><input id="obSubject" placeholder="e.g. Engineering Science / Circuit Analysis" /></div>
            <div class="field"><label>Subject Code (Kod pelajaran) *</label><input id="obSubjectCode" placeholder="e.g. EE101 / DJJ10013" /></div>
          </div>
          <div class="field"><label>Staff ID (Optional)</label><input id="obStaffId" placeholder="e.g. LEC-2041" /></div>
          <div class="dim">Submitting this form will automatically send your Verified Lecturer request to the CloudeX Admin for approval.</div>
        </div>\`}

        <div class="space-between">
          <button type="button" class="btn btn-sm" onclick="state.onboardingMode=false;render()">Skip for now</button>
          <button type="button" class="btn btn-primary" onclick="submitOnboarding(this)">
            \${isLec ? 'Submit &amp; Request Verified Lecturer Account' : 'Complete Student Registration'}
          </button>
        </div>
      </div>
    </div>\`;
  }
  window.sendPasswordReset = async (btn) => {
    if (!currentUser?.email) return showToast('No email on account', 'error');
    setBtnLoading(btn, true, 'Sending...');
    try { await sendPasswordResetEmail(auth, currentUser.email); showToast('Password reset email sent', 'success'); }
    catch (e) { setAuthError(e.message); showToast(e.message, 'error'); }
    finally { setBtnLoading(btn, false); }
  };
  window.sendPhoneOtp = async (btn) => {
    const phone = document.getElementById('authPhone').value.trim();
    if (!phone) return setAuthError('Enter a valid phone number starting with +.');
    setAuthError('');
    setBtnLoading(btn, true, 'Sending OTP...');
    try {
      if (!recaptchaVerifier) recaptchaVerifier = new RecaptchaVerifier(auth, 'recaptcha-container', { size: 'normal' });
      confirmationResult = await signInWithPhoneNumber(auth, phone, recaptchaVerifier);
      showToast('OTP sent to ' + phone, 'success');
    } catch (e) { setAuthError(e.message); showToast(e.message, 'error'); }
    finally { setBtnLoading(btn, false); }
  };
  window.verifyPhoneOtp = async (btn) => {
    if (!confirmationResult) return setAuthError('Send OTP first before verifying.');
    setAuthError('');
    setBtnLoading(btn, true, 'Verifying...');
    try { await confirmationResult.confirm(document.getElementById('authOtp').value.trim()); closeAuthModal(); showToast('Phone verified', 'success'); }
    catch (e) { setAuthError(e.message); showToast(e.message, 'error'); }
    finally { setBtnLoading(btn, false); }
  };
  window.doSignOut = async (btn) => {
    setBtnLoading(btn, true, 'Signing out...');
    try { await signOut(auth); closeAuthModal(); showToast('Signed out'); }
    finally { setBtnLoading(btn, false); }
  };

  // Global UI
  window.toggleSidebarCollapse = (force) => {
    const sb = document.getElementById('sidebar');
    if (!sb) return;
    const next = typeof force === 'boolean' ? force : !sb.classList.contains('collapsed');
    sb.classList.toggle('collapsed', next);
    localStorage.setItem('cx_sidebar_collapsed', next ? '1' : '0');
  };
  if (localStorage.getItem('cx_sidebar_collapsed') === '1') {
    document.getElementById('sidebar')?.classList.add('collapsed');
  }
  window.toggleSidebar = (force) => {
    const sb = document.getElementById('sidebar');
    const bd = document.getElementById('sidebarBackdrop');
    const next = typeof force === 'boolean' ? force : !sb.classList.contains('open');
    sb.classList.toggle('open', next);
    bd?.classList.toggle('open', next);
  };
  window.setLang = (lang) => {
    state.lang = lang === 'ms' ? 'ms' : 'en';
    localStorage.setItem('cx_lang', state.lang);
    syncLangButtons();
    showToast('Language: ' + state.lang.toUpperCase());
    render();
  };
  window.toggleLang = () => setLang(state.lang === 'en' ? 'ms' : 'en');
  window.toggleTheme = () => { state.theme = state.theme === 'dark' ? 'light' : 'dark'; localStorage.setItem('cx_theme', state.theme); document.documentElement.setAttribute('data-theme', state.theme); syncThemeIcon(); render(); };
  window.onGlobalSearch = (val) => { state.search = val.toLowerCase(); render(); };

  window.nav = (tab) => {
    state.tab = tab;
    state.activeCourse = null;
    state.activeQuiz = null;
    state.editingCourse = null;
    state.editingPersonalQuiz = null;
    toggleSidebar(false);
    document.querySelectorAll('.nav-btn, .mobile-nav button').forEach(b => b.classList.toggle('active', b.dataset.tab === tab));
    const titles = {
      dashboard: 'Overview', courses: 'Courses & Quizzes', assignments: 'Quiz Assignments', classroom: 'Interactive Classroom', 'my-quizzes': 'My Quiz Studio', play: 'Play & Drills', tools: 'Interactive Study Tools', discussions: 'Course Discussions', progress: 'My Progress', notifications: 'Notification Centre',
      'my-courses': 'Public Courses', 'quiz-manager': 'Quiz Manager', 'question-bank': 'Question Bank', 'media-library': 'Media Library', 'shared-quizzes': 'Shared Quizzes',
      'btx-studio': 'BTX Studio', validation: 'Validation Centre', users: 'Users & Verification Requests', analytics: 'Quiz Analytics', 'audit-health': 'Audit & System Health', storage: 'Storage Management',
      settings: 'Settings', profile: 'Profile & Verification',
    };
    document.getElementById('pageTitle').textContent = titles[tab] || 'CloudeX Learn';
    render();
  };

  window.openCourse = async (id, subtab = 'notes') => {
    const res = await apiFetch('/api/learn/course?id=' + encodeURIComponent(id));
    if (!res.ok) return showToast(res.error || 'Failed to load course');
    state.activeCourse = res.course;
    state.activeChapterIdx = 0;
    state.workspaceSubtab = subtab;
    render();
  };

  // Quiz Engine
  function shuffleArr(arr) {
    const a = [...arr];
    for (let i = a.length - 1; i > 0; i--) { const j = Math.floor(Math.random() * (i + 1)); [a[i], a[j]] = [a[j], a[i]]; }
    return a;
  }

  window.startQuiz = (questions, title, courseId, shareId = null, opts = {}) => {
    if (!questions || !questions.length) return showToast('No questions in this quiz');
    clearInterval(quizTimerHandle);
    const orderedQs = opts.preserveOrder ? [...questions] : shuffleArr(questions);
    const prepared = orderedQs.map(q => {
      const copy = JSON.parse(JSON.stringify(q));
      if (Array.isArray(copy.options) && copy.options.length > 1 && typeof copy.correctIndex === 'number') {
        const indexed = copy.options.map((o, i) => ({ o, isCorrect: i === copy.correctIndex }));
        const shuf = shuffleArr(indexed);
        copy.options = shuf.map(x => x.o);
        copy.correctIndex = shuf.findIndex(x => x.isCorrect);
      }
      return copy;
    });
    const limitSec = Number(opts.timeLimitMinutes || 0) * 60;
    state.matchLeftIdx = null;
    state.activeQuiz = {
      title, courseId, shareId,
      assessmentType: opts.assessmentType || 'interactive_quiz',
      questions: prepared,
      idx: 0, answers: {}, checked: false, score: 0, results: [],
      startedAt: Date.now(), remainingSec: limitSec, completed: false,
      teachCard: opts.teachCard || null,
      teachVisual: opts.teachVisual || null,
      teachTitle: opts.teachTitle || title,
      showingTeachCard: Boolean(opts.teachCard),
      microTopicId: opts.microTopicId || null,
      nextMicroTopic: opts.nextMicroTopic || null,
      reviewMixCount: Number(opts.reviewMixCount || 0),
    };
    localStorage.setItem('cx_resume_quiz', JSON.stringify(state.activeQuiz));
    if (limitSec > 0) {
      quizTimerHandle = setInterval(() => {
        if (!state.activeQuiz || state.activeQuiz.completed) { clearInterval(quizTimerHandle); return; }
        state.activeQuiz.remainingSec--;
        if (state.activeQuiz.remainingSec <= 0) { clearInterval(quizTimerHandle); finishQuiz(); }
        else {
          const tEl = document.getElementById('quizTimerText');
          if (tEl) tEl.textContent = Math.floor(state.activeQuiz.remainingSec / 60) + ':' + String(state.activeQuiz.remainingSec % 60).padStart(2, '0');
        }
      }, 1000);
    }
    render();
  };

  window.startMicroTopicQuiz = (chIdx, mtIdx) => {
    const c = state.activeCourse;
    if (!c) return;
    const chapters = c.chapters || [];
    const ch = chapters[chIdx];
    const mts = (ch && ch.microTopics) || [];
    const mt = mts[mtIdx];
    if (!mt) return showToast('Subtopic not found', 'error');

    const newQs = shuffleArr(mt.questions || []).map((q) => ({
      ...JSON.parse(JSON.stringify(q)),
      reviewTag: 'new',
      subtopicCode: mt.code || '',
    }));

    // Gather previous micro-topics for interleaved review (same chapter first, then previous chapter)
    const prevPool = [];
    for (let i = 0; i < mtIdx; i++) {
      const pmt = mts[i];
      (pmt.questions || []).forEach((q) => {
        prevPool.push({ ...JSON.parse(JSON.stringify(q)), reviewTag: 'review', subtopicCode: pmt.code || '' });
      });
    }
    if (!prevPool.length && chIdx > 0) {
      const prevCh = chapters[chIdx - 1];
      ((prevCh && prevCh.microTopics) || []).forEach((pmt) => {
        (pmt.questions || []).forEach((q) => {
          prevPool.push({ ...JSON.parse(JSON.stringify(q)), reviewTag: 'review', subtopicCode: pmt.code || '' });
        });
      });
    }

    const reviewQs = shuffleArr(prevPool).slice(0, prevPool.length >= 3 ? 3 : prevPool.length);
    // Teach new topic first (2-3 new Qs), then mix in old topic review Qs, then remaining new Qs
    const leadNew = newQs.slice(0, 2);
    const tailMixed = shuffleArr([...newQs.slice(2), ...reviewQs]);
    const finalSession = [...leadNew, ...tailMixed];

    let nextMt = null;
    if (mtIdx + 1 < mts.length) {
      nextMt = { chIdx, mtIdx: mtIdx + 1, label: (mts[mtIdx + 1].code ? mts[mtIdx + 1].code + ' ' : '') + loc(mts[mtIdx + 1].title) };
    } else if (chIdx + 1 < chapters.length && (chapters[chIdx + 1].microTopics || []).length) {
      const firstNext = chapters[chIdx + 1].microTopics[0];
      nextMt = { chIdx: chIdx + 1, mtIdx: 0, label: (firstNext.code ? firstNext.code + ' ' : '') + loc(firstNext.title) };
    }

    const doneList = state.progress.completedMicroTopics || [];
    if (!doneList.includes(mt.id)) {
      state.progress.completedMicroTopics = [...doneList, mt.id];
      localStorage.setItem('cx_progress', JSON.stringify(state.progress));
    }

    startQuiz(
      finalSession,
      (mt.code ? mt.code + ' ' : '') + loc(mt.title),
      c.id,
      null,
      {
        preserveOrder: true,
        assessmentType: 'micro_topic_adaptive',
        teachCard: mt.teachCard || null,
        teachVisual: mt.visualEngine ? { id: mt.id + '_teach', visualEngine: mt.visualEngine, visualPreset: mt.visualPreset } : null,
        teachTitle: (mt.code ? mt.code + ' ' : '') + loc(mt.title),
        microTopicId: mt.id,
        nextMicroTopic: nextMt,
        reviewMixCount: reviewQs.length,
      }
    );
  };

  window.resumeInterruptedQuiz = () => {
    const raw = localStorage.getItem('cx_resume_quiz');
    if (!raw) return showToast('No interrupted quiz found');
    state.activeQuiz = JSON.parse(raw);
    render();
  };

  window.setQuizAnswer = (val) => {
    if (!state.activeQuiz || state.activeQuiz.checked) return;
    state.activeQuiz.answers[state.activeQuiz.idx] = val;
    render();
  };

  window.selectMatchLeft = (li) => {
    if (state.activeQuiz?.checked) return;
    state.matchLeftIdx = li;
    render();
  };

  window.selectMatchRight = (rightText) => {
    if (state.activeQuiz?.checked || state.matchLeftIdx == null) return;
    const cur = [...(state.activeQuiz.answers[state.activeQuiz.idx] || [])];
    cur[state.matchLeftIdx] = rightText;
    state.activeQuiz.answers[state.activeQuiz.idx] = cur;
    state.matchLeftIdx = null;
    render();
  };

  window.checkQuizAnswer = () => {
    const qz = state.activeQuiz;
    const q = qz.questions[qz.idx];
    const ans = qz.answers[qz.idx];
    let ok = false;
    const normType = normalizeBtxType(q.type) || 'multiple_choice';

    if (Array.isArray(q.options) && typeof q.correctIndex === 'number') ok = ans === q.correctIndex;
    else if (Array.isArray(q.correctIndices) && Array.isArray(ans)) ok = JSON.stringify([...ans].sort()) === JSON.stringify([...q.correctIndices].sort());
    else if (Array.isArray(q.pairs)) ok = JSON.stringify(ans || []) === JSON.stringify(q.pairs.map(p => loc(p.right)));
    else if (q.correctAnswer != null) {
      const aStr = String(ans || '').trim().toLowerCase();
      const cStr = String(q.correctAnswer).trim().toLowerCase();
      ok = aStr === cStr || (Array.isArray(q.acceptedAnswers) && q.acceptedAnswers.map(x => String(x).toLowerCase()).includes(aStr));
    } else ok = String(ans || '').trim().length > 0;

    if (ok) qz.score++;
    else if (q.id && !state.progress.mistakes.includes(q.id)) state.progress.mistakes.push(q.id);
    qz.results.push({ id: q.id, type: normType, ok });
    qz.checked = true;
    localStorage.setItem('cx_resume_quiz', JSON.stringify(qz));
    render();
  };

  window.nextQuizQuestion = () => {
    const qz = state.activeQuiz;
    if (qz.idx + 1 < qz.questions.length) { qz.idx++; qz.checked = false; state.matchLeftIdx = null; render(); }
    else finishQuiz();
  };

  async function finishQuiz() {
    clearInterval(quizTimerHandle);
    const qz = state.activeQuiz;
    qz.completed = true;
    const total = qz.questions.length;
    const pct = total ? Math.round((qz.score / total) * 100) : 0;
    qz.percentage = pct;
    const elapsed = Math.round((Date.now() - qz.startedAt) / 1000);
    localStorage.removeItem('cx_resume_quiz');
    state.progress.xp += qz.score * 15 + 20;
    saveProgressLocal();
    await apiFetch('/api/learn/submit-attempt', {
      method: 'POST',
      body: JSON.stringify({
        shareId: qz.shareId, courseId: qz.courseId, assessmentType: qz.assessmentType, quizTitle: qz.title,
        learnerName: currentUser ? (currentUser.displayName || currentUser.email || 'Student') : 'Guest Learner',
        score: qz.score, total, percentage: pct, timeTakenSeconds: elapsed, answers: qz.answers, questionResults: qz.results,
      }),
    });
    const aRes = await apiFetch('/api/learn/attempts');
    state.attempts = aRes.attempts || [];
    render();
  }

  // BTX Import, Validation & Export
  window.handleBtxFiles = async (fileList) => {
    if (!fileList || !fileList.length) return;
    for (const file of fileList) {
      try {
        state.uploadProgress = { name: file.name, size: file.size, pct: 25, stage: 'Reading archive...' };
        render();
        const buf = await file.arrayBuffer();
        state.uploadProgress = { name: file.name, size: file.size, pct: 55, stage: 'Extracting BTX manifest & quizzes...' };
        render();
        const parseBtxJson = (rawStr) => {
          let txt = String(rawStr || '').replace(/^\uFEFF/, '').trim();
          const f3 = String.fromCharCode(96, 96, 96);
          const fStart = txt.indexOf(f3);
          if (fStart >= 0) {
            const after = txt.indexOf('\n', fStart);
            const fEnd = txt.indexOf(f3, after >= 0 ? after : fStart + 3);
            if (after >= 0 && fEnd > after) txt = txt.slice(after + 1, fEnd).trim();
          }
          txt = txt.replace(/,\s*([}\]])/g, '$1');
          return JSON.parse(txt);
        };
        const zip = await JSZip.loadAsync(buf);
        const filesList = Object.keys(zip.files).filter(k => !zip.files[k].dir && !k.startsWith('__MACOSX/'));
        let manifestJson = null, courseJson = null;
        const sidecarQuizzes = {};
        const sidecarLessons = {};
        for (const name of filesList) {
          const clean = name.replace(/\\/g, '/').replace(/^\.\//, '');
          if (clean === 'manifest.json' || clean.endsWith('/manifest.json')) manifestJson = parseBtxJson(await zip.files[name].async('string'));
          else if (clean === 'course.json' || clean.endsWith('/course.json')) courseJson = parseBtxJson(await zip.files[name].async('string'));
          else if ((clean.includes('quizzes/') || clean.startsWith('quizzes/')) && clean.endsWith('.json')) {
            const q = parseBtxJson(await zip.files[name].async('string'));
            const qid = q?.quizId || q?.id;
            if (qid) sidecarQuizzes[qid] = q;
          } else if ((clean.includes('lessons/') || clean.startsWith('lessons/')) && clean.endsWith('.json')) {
            const l = parseBtxJson(await zip.files[name].async('string'));
            const lid = l?.lessonId || l?.id;
            if (lid) sidecarLessons[lid] = l;
          }
        }
        state.uploadProgress = { name: file.name, size: file.size, pct: 85, stage: 'Validating 61 BTX question schemas...' };
        render();
        const report = validateBtxCoursePackage({ fileName: file.name, fileSizeBytes: file.size, filesList, manifestJson, courseJson, sidecarQuizzes, sidecarLessons });
        state.lastValidationReport = report;
        if (courseJson) {
          const cid = courseJson.id || courseJson.courseId || file.name.replace(/\\.(zip|btx)$/i, '');
          state.pendingImportCourse = { ...courseJson, id: cid };
          state.pendingImportPkgMeta = {
            id: 'pkg_' + cid + '_' + Date.now().toString(36), fileName: file.name, courseId: cid,
            courseCode: courseJson.courseCode || courseJson.code || cid.toUpperCase(),
            title: courseJson.title || file.name, version: manifestJson?.contentVersion || courseJson.version || '1.0.0',
            fileSizeBytes: file.size, chapters: report.stats.chapters, lessons: report.stats.lessons,
            quizzes: report.stats.quizzes, questions: report.stats.validQuestions, validationStatus: report.status, validationReport: report,
          };
          showToast('Validated ' + file.name + ' (' + report.stats.validQuestions + ' valid / ' + report.stats.rejectedQuestions + ' rejected)', 'success');
        } else showToast('Validation failed: missing course.json', 'error');
        state.uploadProgress = null;
        state.btxSubtab = 'validation';
        render();
      } catch (e) {
        state.uploadProgress = null;
        showToast('Error reading ' + file.name + ': ' + e.message, 'error');
        render();
      }
    }
  };

  window.commitPendingImport = async (status = 'published', btn = null) => {
    if (!state.pendingImportCourse) return showToast('No package staged', 'error');
    setBtnLoading(btn, true, status === 'published' ? 'Publishing...' : 'Saving Draft...');
    try {
      const mergeId = document.getElementById('importMergeSelect')?.value || '';
      const mergeMode = document.getElementById('importMergeMode')?.value || 'append_skip_duplicates';
      const payload = { ...state.pendingImportCourse, status };
      if (mergeId) { payload.mergeTargetId = mergeId; payload.mergeMode = mergeMode; }
      const res = await apiFetch('/api/learn/course', { method: 'POST', body: JSON.stringify(payload) });
      if (!res.ok) return showToast(res.error || 'Import failed', 'error');
      if (state.pendingImportPkgMeta) await apiFetch('/api/learn/packages', { method: 'POST', body: JSON.stringify({ ...state.pendingImportPkgMeta, status }) });
      state.pendingImportCourse = null;
      await loadAllData();
      showToast('Package saved (' + status + ')', 'success');
      nav('btx-studio');
    } catch (e) {
      showToast('Upload error: ' + e.message, 'error');
    } finally {
      setBtnLoading(btn, false);
    }
  };

  window.exportCourseAsBtx = async (courseId) => {
    const res = await apiFetch('/api/learn/course?id=' + encodeURIComponent(courseId));
    if (!res.ok) return showToast('Could not load course');
    const c = res.course;
    const zip = new JSZip();
    zip.file('manifest.json', JSON.stringify({ format: 'btx', formatVersion: '1.0', packageId: c.id, title: loc(c.title), subject: c.category || 'General', author: c.ownerEmail || 'CloudeX Studio', createdAt: new Date().toISOString() }, null, 2));
    zip.file('course.json', JSON.stringify(c, null, 2));
    const blob = await zip.generateAsync({ type: 'blob' });
    const a = document.createElement('a');
    a.href = URL.createObjectURL(blob);
    a.download = (c.courseCode || c.id) + '.btx';
    a.click();
    showToast('Exported ' + (c.courseCode || c.id) + '.btx');
  };

  window.createShareLink = async (questions, title, courseId) => {
    const res = await apiFetch('/api/learn/share-quiz', { method: 'POST', body: JSON.stringify({ questions, title, courseId }) });
    if (!res.ok) return showToast(res.error || 'Failed to create share link');
    await loadAllData();
    navigator.clipboard?.writeText(res.shareUrl).catch(() => {});
    showToast('Share link copied');
    render();
  };

  window.toggleShareEnabled = async (shareId, enabled) => {
    const full = await apiFetch('/api/learn/share-quiz?id=' + encodeURIComponent(shareId)).catch(() => null);
    if (!full?.quiz) return showToast('Cannot load share');
    await apiFetch('/api/learn/share-quiz', { method: 'POST', body: JSON.stringify({ ...full.quiz, enabled }) });
    await loadAllData();
    render();
  };

  window.showQrModal = (shareUrl) => {
    const qrSrc = 'https://api.qrserver.com/v1/create-qr-code/?size=200x200&data=' + encodeURIComponent(shareUrl);
    document.getElementById('genericModalBody').innerHTML = \`
      <div class="space-between" style="margin-bottom:12px"><h2 class="h2">Share Quiz Link &amp; QR</h2><button class="btn btn-sm" onclick="closeGenericModal()">Close</button></div>
      <div style="text-align:center;padding:12px">
        <img src="\${qrSrc}" alt="QR Code" style="border-radius:10px;background:#fff;padding:8px" />
        <p class="mono" style="font-size:12px;word-break:break-all;margin-top:12px">\${esc(shareUrl)}</p>
        <button class="btn btn-primary" onclick="navigator.clipboard.writeText('\${esc(shareUrl)}');showToast('Copied!')">Copy Link</button>
      </div>\`;
    document.getElementById('genericModal').classList.remove('hidden');
  };
  window.closeGenericModal = () => document.getElementById('genericModal').classList.add('hidden');

  function courseCardHtml(c, idx = 0) {
    const accent = COURSE_ACCENTS[idx % COURSE_ACCENTS.length];
    return \`<div class="card card-hover course-card" onclick="openCourse('\${c.id}')">
      <div class="course-cover" style="--course-accent:\${accent}">
        <span class="pill pill-muted">\${esc(c.category || 'Course')}</span>
        <span class="mono dim" style="font-size:11px">\${esc(c.courseCode || c.code)}</span>
      </div>
      <div class="course-body">
        <h3 class="h3" style="margin-bottom:4px">\${esc(loc(c.title))}</h3>
        <div class="dim" style="margin-bottom:14px">\${c.chapterCount || 0} Chapters · \${c.questionCount || 0} Questions</div>
        <div style="margin-top:auto">
          <div class="progress-track"><div class="progress-fill" style="width:100%;background:\${accent}"></div></div>
        </div>
      </div>
    </div>\`;
  }

  function renderGuestDashboard() {
    const filtered = state.courses.filter(c => !state.search || (c.courseCode + ' ' + loc(c.title)).toLowerCase().includes(state.search));
    return \`<div style="max-width:960px;margin:0 auto">
      <div class="ref-hero-card" style="padding:30px 32px;margin-bottom:20px">
        <span class="hero-env-pill"><span class="hero-env-dot"></span><span>Guest Preview Mode</span></span>
        <div style="max-width:560px;position:relative;z-index:1">
          <h1 class="h1" style="font-size:30px;margin-bottom:8px">Welcome to CloudeX Learn</h1>
          <p class="muted" style="margin:0 0 20px;font-size:14px">Browse public courses as a guest. Sign in to unlock your full workspace including My Quiz Studio, Play Drills, XP tracking, and Verified Lecturer tools.</p>
          <div class="row" style="gap:10px">
            <button class="btn btn-primary" style="border-radius:12px;padding:10px 20px" onclick="openAuthModal()">Sign In / Create Account</button>
            <button class="btn btn-white" style="border-radius:12px;padding:10px 18px" onclick="nav(&apos;courses&apos;)">
              <span>Browse Public Courses</span>
              <span>&rarr;</span>
            </button>
          </div>
        </div>
      </div>

      <div class="grid-2">
        <div class="card">
          <div class="space-between" style="margin-bottom:10px">
            <h2 class="h2" style="margin:0">Public Courses</h2>
            <span class="pill pill-muted num">\${filtered.length} Available</span>
          </div>
          \${filtered.length
            ? \`<div style="display:flex;flex-direction:column;gap:10px">\${filtered.slice(0, 3).map(c => \`<button class="activity-row" style="border:1px solid var(--border-subtle);padding:12px 14px;margin:0" onclick="openCourse(&apos;\${c.id}&apos;)">
                <div>
                  <div style="font-weight:600;font-size:13.5px">\${esc(loc(c.title))}</div>
                  <div class="dim">\${esc(c.courseCode || c.code || 'COURSE')} &bull; \${c.chapterCount || 0} Chapters</div>
                </div>
                <span class="pill pill-info">Open</span>
              </button>\`).join('')}</div>\`
            : '<p class="muted" style="margin:8px 0 0">No public courses published yet. Sign in to create your own private practice quizzes or publish courses as a Verified Lecturer.</p>'}
        </div>

        <div class="card">
          <h2 class="h2" style="margin-bottom:10px">Unlock Full Features</h2>
          <div style="display:flex;flex-direction:column;gap:10px;margin-bottom:16px">
            <div class="row"><span class="legend-dot" style="background:var(--pink)"></span><span class="muted"><strong>My Quiz Studio:</strong> Build private practice quizzes for self-study</span></div>
            <div class="row"><span class="legend-dot" style="background:var(--sky)"></span><span class="muted"><strong>Play &amp; Drills:</strong> Timed sprints, daily drills &amp; mistake review</span></div>
            <div class="row"><span class="legend-dot" style="background:var(--purple)"></span><span class="muted"><strong>Progress &amp; Sync:</strong> Save XP, study streaks &amp; quiz scores</span></div>
            <div class="row"><span class="legend-dot" style="background:var(--green)"></span><span class="muted"><strong>Verified Account:</strong> Apply as a Verified Lecturer or Student</span></div>
          </div>
          <button class="btn btn-primary" style="width:100%" onclick="openAuthModal()">Sign In to Unlock Everything</button>
        </div>
      </div>
    </div>\`;
  }

  function renderSignInGate(featureName) {
    return \`<div class="empty-state" style="max-width:540px;margin:32px auto">
      <div class="empty-art">\${ICO.user}</div>
      <h2 class="h2" style="font-size:20px;margin-bottom:6px">Sign In Required</h2>
      <p class="muted" style="max-width:420px;margin:0 0 18px">Sign in to your CloudeX account to access <strong>\${esc(featureName)}</strong> and sync your progress across devices.</p>
      <div class="row" style="justify-content:center">
        <button class="btn btn-primary" onclick="openAuthModal()">Sign In / Sign Up</button>
        <button class="btn" onclick="nav(&apos;dashboard&apos;)">Back to Overview</button>
      </div>
    </div>\`;
  }

  function renderDashboard() {
    if (!currentUser) return renderGuestDashboard();
    const name = currentUser ? (currentUser.displayName || currentUser.email?.split('@')[0] || 'Learner') : 'Guest';
    const goal = Math.max(1, Number(state.progress.dailyGoal || 100));
    const xpVal = Number(state.progress.xp || 0);
    const pct = Math.min(100, Math.round((xpVal % goal) / goal * 100));
    const resumeObj = (() => { try { return JSON.parse(localStorage.getItem('cx_resume_quiz') || 'null'); } catch { return null; } })();
    const filtered = state.courses.filter(c => !state.search || (c.courseCode + ' ' + loc(c.title)).toLowerCase().includes(state.search));
    const isAdminOrInst = state.role === 'admin' || state.role === 'instructor';
    const attempts = state.attempts || [];
    const avgScore = attempts.length
      ? Math.round(attempts.reduce((s, a) => s + Number(a.percentage || 0), 0) / attempts.length)
      : 0;
    const latestScore = attempts.length ? Number(attempts[0].percentage || 0) : avgScore;

    // Smooth SVG polyline for real quiz attempt scores (flat baseline if 0 attempts)
    const chartPts = attempts.length > 1
      ? attempts.slice(0, 8).reverse().map((a, i, arr) => {
          const x = 14 + (i / (arr.length - 1)) * 232;
          const y = 96 - (Math.min(100, Math.max(0, Number(a.percentage || 0))) * 0.78);
          return x.toFixed(1) + ',' + y.toFixed(1);
        }).join(' ')
      : '14,88 72,88 130,88 188,88 246,88';
    const lastPt = chartPts.split(' ').pop().split(',');

    const primaryAction = state.courses.length
      ? \`openCourse(&apos;\${state.courses[0].id}&apos;)\`
      : (isAdminOrInst ? 'nav(&apos;btx-studio&apos;)' : 'nav(&apos;courses&apos;)');

    const c1 = filtered[0] || null;
    const c2 = filtered[1] || null;

    // Donut ring circumference = 2 * pi * 54 = 339.3
    const ringC = 339.3;
    const blueLen = Math.max(16, (pct / 100) * 180);
    const purpleLen = Math.min(80, Math.max(14, state.courses.length * 18));
    const orangeLen = Math.min(60, Math.max(12, state.progress.streak * 10));

    return \`<div class="dash-grid">
      <div>
        <div class="space-between" style="margin-bottom:18px;align-items:flex-end">
          <div>
            <div class="row" style="gap:7px;margin-bottom:4px">
              <span style="font-size:11px;font-weight:800;letter-spacing:0.08em;text-transform:uppercase;color:var(--sky)">CLOUDEX LEARN &bull; \${isAdminOrInst ? 'VERIFIED LECTURER' : 'STUDENT TRACK'}</span>
              \${state.verified && (state.role === 'instructor' || state.role === 'admin') ? '<span class="pill pill-info">Verified</span>' : ''}
            </div>
            <h1 class="h1" style="font-size:30px">Ready to study, \${esc(name)}</h1>
          </div>
          <button class="btn btn-primary" style="border-radius:14px;padding:9px 18px" onclick="nav(&apos;my-quizzes&apos;)">
            \${ICO.plus}
            <span>Create Self-Quiz</span>
          </button>
        </div>

        <div class="ref-hero-card">
          <span class="hero-env-pill"><span class="hero-env-dot"></span><span>Interactive Practice Environment</span></span>
          <div style="max-width:520px;position:relative;z-index:1">
            <h2 class="h1" style="font-size:26px;margin-bottom:8px">\${state.courses.length ? 'Continue Your Enrolled Courses' : 'Build Your Own Practice Quizzes'}</h2>
            <p class="muted" style="margin:0 0 18px;font-size:13.5px">\${state.courses.length ? state.courses.length + ' published course(s) and ' + state.personalQuizzes.length + ' personal self-quiz(zes) ready in CloudeX Cloud.' : 'Transform your study notes into personalized practice drills, timed simulations, and self-check quizzes inside your private workspace.'}</p>
            <div class="row" style="gap:10px">
              <button class="btn btn-white" style="border-radius:12px;padding:9px 18px" onclick="\${primaryAction}">
                <span>\${state.courses.length ? 'Open Courses' : (isAdminOrInst ? 'Publish Course' : 'Open Courses')}</span>
                <span>&rarr;</span>
              </button>
              <button class="btn" style="border-radius:12px;padding:9px 16px" onclick="nav(&apos;my-quizzes&apos;)">
                \${ICO.flask}
                <span>My Quiz Studio</span>
              </button>
            </div>
          </div>
        </div>

        <div class="dash-mid-split">
          <div class="card">
            <div class="space-between">
              <h2 class="h2" style="margin:0">Study Shortcuts</h2>
              <span class="dim">Student Hub</span>
            </div>
            <div class="activity-list">
              <button class="activity-row" onclick="resumeInterruptedQuiz()">
                <div>
                  <div style="font-weight:600;font-size:13.5px">Resume Quiz</div>
                  <div class="dim">\${resumeObj ? esc(resumeObj.title) : 'No interrupted session'}</div>
                </div>
                <div class="activity-circle" style="background:linear-gradient(135deg,#56CCF2,#2D9CDB)">\${resumeObj ? 'LIVE' : '0%'}</div>
              </button>
              <button class="activity-row" onclick="nav(&apos;my-quizzes&apos;)">
                <div>
                  <div style="font-weight:600;font-size:13.5px">My Self-Quizzes</div>
                  <div class="dim">Private practice builder</div>
                </div>
                <div class="activity-circle" style="background:linear-gradient(135deg,#C084FC,#9333EA)">\${state.personalQuizzes.length}</div>
              </button>
              <button class="activity-row" onclick="nav(&apos;play&apos;)">
                <div>
                  <div style="font-weight:600;font-size:13.5px">Play &amp; Drills</div>
                  <div class="dim">Timed sprint &amp; mistakes</div>
                </div>
                <div class="activity-circle" style="background:linear-gradient(135deg,#FB923C,#EA580C)">GO</div>
              </button>
              <button class="activity-row" onclick="nav(&apos;progress&apos;)">
                <div>
                  <div style="font-weight:600;font-size:13.5px">Quiz Accuracy</div>
                  <div class="dim">\${attempts.length} attempt(s)</div>
                </div>
                <div class="activity-circle" style="background:linear-gradient(135deg,#4ADE80,#16A34A)">\${avgScore}%</div>
              </button>
            </div>
          </div>

          <div class="vivid-stack">
            <div class="vivid-card vivid-pink" onclick="nav(&apos;my-quizzes&apos;)">
              <div class="space-between" style="position:relative;z-index:1">
                <span class="vivid-badge">Private Practice</span>
                <span class="vivid-icon-circle" aria-hidden="true">
                  <svg class="ico" style="width:16px;height:16px" viewBox="0 0 24 24"><rect x="3" y="11" width="18" height="11" rx="2" ry="2"/><path d="M7 11V7a5 5 0 0 1 10 0v4"/></svg>
                </span>
              </div>
              <div style="position:relative;z-index:1">
                <div class="vivid-card-title">My Self-Quiz Studio</div>
                <div class="vivid-card-desc">Build private multiple-choice questions and practise mock tests at your own pace without public rankings.</div>
              </div>
              <div class="vivid-card-footer">
                <span class="vivid-cta">Launch Studio <span>&rarr;</span></span>
                <span class="vivid-count-pill num">\${state.personalQuizzes.length} Quizzes</span>
              </div>
            </div>

            <div class="vivid-card vivid-sky" onclick="\${c1 ? \`openCourse(&apos;\${c1.id}&apos;)\` : 'nav(&apos;courses&apos;)'}">
              <div class="space-between" style="position:relative;z-index:1">
                <span class="vivid-badge">Curated Content</span>
                <span class="vivid-icon-circle" aria-hidden="true">
                  <svg class="ico" style="width:16px;height:16px" viewBox="0 0 24 24"><path d="M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z"/><polyline points="9 12 11 14 15 10"/></svg>
                </span>
              </div>
              <div style="position:relative;z-index:1">
                <div class="vivid-card-title">\${c1 ? esc(loc(c1.title)) : 'Courses &amp; Quizzes'}</div>
                <div class="vivid-card-desc">\${c1 ? (c1.chapterCount || 0) + ' chapters and ' + (c1.questionCount || 0) + ' questions ready to study.' : 'Published directly by Verified Lecturers with structured chapters, notes, formulas, and quizzes.'}</div>
              </div>
              <div class="vivid-card-footer">
                <span class="vivid-cta">\${c1 ? 'Open Course' : 'Browse Catalog'} <span>&rarr;</span></span>
                <span class="vivid-count-pill num">\${filtered.length} Active</span>
              </div>
            </div>
          </div>
        </div>
      </div>

      <aside class="right-rail">
        <div class="card">
          <div class="space-between" style="margin-bottom:10px">
            <h2 class="h2" style="margin:0">Quiz Performance</h2>
            <span class="pill pill-muted">Avg \${avgScore}%</span>
          </div>
          <div style="position:relative">
            <svg viewBox="0 0 260 112" style="width:100%;height:112px;overflow:visible">
              <defs>
                <linearGradient id="refLineGlow" x1="0" y1="0" x2="0" y2="1">
                  <stop offset="0%" stop-color="#FFFFFF" stop-opacity="0.22"/>
                  <stop offset="100%" stop-color="#FFFFFF" stop-opacity="0"/>
                </linearGradient>
              </defs>
              <polygon fill="url(#refLineGlow)" points="14,104 \${chartPts} 246,104"/>
              <polyline fill="none" stroke="#FFFFFF" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round" points="\${chartPts}"/>
              <circle cx="\${lastPt[0]}" cy="\${lastPt[1]}" r="5.5" fill="#F97316" stroke="#FFFFFF" stroke-width="2"/>
            </svg>
            <div class="space-between dim" style="font-size:11px;margin-top:4px">
              <span>Latest: \${latestScore}%</span>
              <span>\${attempts.length} attempt(s)</span>
            </div>
          </div>
        </div>

        <div class="card">
          <div class="space-between">
            <h2 class="h2" style="margin:0">Study Goal</h2>
            <span class="dim">\${xpVal} / \${goal} XP</span>
          </div>
          <div class="donut-wrap">
            <svg width="144" height="144" viewBox="0 0 144 144" style="transform:rotate(-90deg)">
              <circle cx="72" cy="72" r="54" fill="none" stroke="rgba(255,255,255,0.08)" stroke-width="14"/>
              <circle cx="72" cy="72" r="54" fill="none" stroke="#45B7F8" stroke-width="14" stroke-dasharray="\${blueLen} \${ringC}" stroke-linecap="round"/>
              <circle cx="72" cy="72" r="54" fill="none" stroke="#A855F7" stroke-width="14" stroke-dasharray="\${purpleLen} \${ringC}" stroke-dashoffset="\${-blueLen - 6}" stroke-linecap="round"/>
              <circle cx="72" cy="72" r="54" fill="none" stroke="#F97316" stroke-width="14" stroke-dasharray="\${orangeLen} \${ringC}" stroke-dashoffset="\${-blueLen - purpleLen - 12}" stroke-linecap="round"/>
            </svg>
            <div class="donut-center num">\${pct}%</div>
          </div>
          <div class="legend-list">
            <div class="legend-row">
              <div class="row"><span class="legend-dot" style="background:var(--sky)"></span><span class="muted">Total XP</span></div>
              <strong class="num">\${xpVal} XP</strong>
            </div>
            <div class="legend-row">
              <div class="row"><span class="legend-dot" style="background:var(--purple)"></span><span class="muted">My Self-Quizzes</span></div>
              <strong class="num">\${state.personalQuizzes.length}</strong>
            </div>
            <div class="legend-row">
              <div class="row"><span class="legend-dot" style="background:var(--orange)"></span><span class="muted">Study Streak</span></div>
              <strong class="num">\${state.progress.streak} days</strong>
            </div>
          </div>
        </div>
      </aside>
    </div>\`;
  }

  function renderCoursesCatalog() {
    const cats = ['all', ...new Set(state.courses.map(c => c.category || 'General'))];
    const list = state.courses.filter(c => {
      if (state.categoryFilter !== 'all' && (c.category || 'General') !== state.categoryFilter) return false;
      if (state.search && !(c.courseCode + ' ' + loc(c.title)).toLowerCase().includes(state.search)) return false;
      return true;
    });
    return \`<div>
      <div class="tabs">\${cats.map(cat => \`<button class="tab-pill \${state.categoryFilter===cat?'active':''}" onclick="state.categoryFilter='\${esc(cat)}';render()">\${esc(cat==='all'?'All Categories':cat)}</button>\`).join('')}</div>
      \${list.length
        ? \`<div class="grid">\${list.map((c, i) => courseCardHtml(c, i)).join('')}</div>\`
        : \`<div class="empty-state">
            <div class="empty-art">\${ICO.book}</div>
            <h3 class="h2" style="margin-bottom:6px">No published courses available</h3>
            <p class="muted" style="max-width:440px;margin:0 auto">Administrators and instructors can publish courses or upload .btx packages in Admin Studio to make them appear here.</p>
          </div>\`}
    </div>\`;
  }

  window.advanceVideoSegment = (total) => {
    if (state.activeVideoSegIdx + 1 < total) {
      state.activeVideoSegIdx++;
      render();
      setTimeout(() => document.getElementById('chapterVideoPlayer')?.play().catch(() => {}), 80);
    }
  };

  function renderCourseWorkspace() {
    const c = state.activeCourse;
    const chapters = c.chapters || [];
    const ch = chapters[state.activeChapterIdx] || chapters[0] || {};
    const vLesson = (ch.videoLessons || [])[0] || {};
    const vSegments = Array.isArray(vLesson.videoSegments) && vLesson.videoSegments.length
      ? vLesson.videoSegments
      : (vLesson.videoUrl ? [vLesson.videoUrl] : (ch.videoUrl ? [ch.videoUrl] : []));
    const activeVidSrc = vSegments[Math.min(state.activeVideoSegIdx, Math.max(0, vSegments.length - 1))] || '';
    const audioList = (ch.audioLessons || []).length ? ch.audioLessons : (ch.audioUrl ? [{ title: { en: 'Audio Lesson', ms: 'Pelajaran Audio' }, audioUrl: ch.audioUrl }] : []);
    const pools = [
      { label: 'Interactive Quizzes', type: 'interactive_quiz', list: ch.quizzes || [] },
      { label: 'Practice Exercises', type: 'practice_exercise', list: ch.practiceExercises || [] },
      { label: 'Chapter Tests', type: 'chapter_test', list: ch.chapterTest ? [ch.chapterTest] : [] },
    ];
    return \`<div>
      <div class="space-between" style="margin-bottom:14px">
        <div class="row">
          <button class="btn btn-sm" onclick="state.activeCourse=null;render()">Back</button>
          <span class="pill">\${esc(c.courseCode || c.code)}</span>
          <h2 class="h2" style="margin:0">\${esc(loc(c.title))}</h2>
          \${c.educationLevel ? \`<span class="pill pill-muted">\${esc(c.educationLevel)}</span>\` : ''}
          \${c.semester ? \`<span class="pill pill-muted">\${esc(c.semester)} \${esc(c.academicYear || '')}</span>\` : ''}
          \${c.author ? \`<span class="muted" style="font-size:12px">by \${esc(c.author)}</span>\` : ''}
        </div>
        <div class="row">
          <button class="btn btn-sm btn-primary" onclick="startQuiz(state.activeCourse.chapters.flatMap(x=>[...(x.quizzes||[]),...(x.practiceExercises||[]),x.chapterTest].filter(Boolean).flatMap(q=>q.questions||[])).slice(0,15), 'Mixed All-Chapters Quiz', '\${c.id}')">Mixed All-Chapters Quiz</button>
          <button class="btn btn-sm" onclick="exportCourseAsBtx('\${c.id}')">Export .btx</button>
        </div>
      </div>
      <div class="row" style="margin-bottom:12px">\${chapters.map((chap, idx) => \`<button class="tab-pill \${idx===state.activeChapterIdx?'active':''}" onclick="state.activeChapterIdx=\${idx};state.activeVideoSegIdx=0;render()">Ch \${idx+1}: \${esc(loc(chap.title))}</button>\`).join('')}</div>
      \${(ch.microTopics || []).length ? \`<div class="card" style="margin-bottom:14px;border-color:rgba(117,118,216,0.32)">
        <div class="space-between" style="margin-bottom:12px;flex-wrap:wrap;gap:10px">
          <div>
            <div class="eyebrow">Step-by-Step Learning Path</div>
            <h3 class="h2" style="margin:2px 0 0">\${esc(loc(ch.title))}</h3>
            <div class="muted" style="font-size:12.5px">Each subtopic teaches the concept first, quizzes the new topic, then mixes in review questions from earlier subtopics.</div>
          </div>
          \${ch.chapterTest ? \`<button class="btn btn-sm btn-primary" onclick='startQuiz(\${JSON.stringify(ch.chapterTest.questions || [])}, \${JSON.stringify(loc(ch.chapterTest.title))}, \${JSON.stringify(c.id)}, null, { assessmentType: "chapter_test" })'>Chapter Exam Mix (\${(ch.chapterTest.questions || []).length} Qs)</button>\` : ''}
        </div>
        <div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(240px,1fr));gap:10px">
          \${ch.microTopics.map((mt, mIdx) => {
            const done = (state.progress.completedMicroTopics || []).includes(mt.id);
            const hasReview = mIdx > 0 || state.activeChapterIdx > 0;
            return \`<div class="card-elevated" style="display:flex;flex-direction:column;justify-content:space-between;gap:10px;border-left:3px solid \${done ? 'var(--green)' : 'var(--accent)'}">
              <div>
                <div class="space-between" style="margin-bottom:6px">
                  <span class="pill \${done ? 'pill-success' : 'pill-info'}">\${esc(mt.code || (state.activeChapterIdx + 1) + '.' + (mIdx + 1))}</span>
                  <span class="dim" style="font-size:11.5px">\${(mt.questions || []).length} Qs \${hasReview ? '+ Review Mix' : ''}</span>
                </div>
                <strong style="font-size:14px;display:block;line-height:1.35">\${esc(loc(mt.title))}</strong>
              </div>
              <button class="btn btn-sm \${done ? '' : 'btn-primary'}" style="width:100%" onclick="startMicroTopicQuiz(\${state.activeChapterIdx}, \${mIdx})">\${done ? 'Review Subtopic' : 'Learn &amp; Quiz &rarr;'}</button>
            </div>\`;
          }).join('')}
        </div>
      </div>\` : ''}
      <div class="tabs">
        <button class="tab-pill \${state.workspaceSubtab==='notes'?'active':''}" onclick="state.workspaceSubtab='notes';render()">Study Notes, Video &amp; Audio</button>
        <button class="tab-pill \${state.workspaceSubtab==='cheatsheet'?'active':''}" onclick="state.workspaceSubtab='cheatsheet';render()">Cheatsheet &amp; Formulas</button>
        <button class="tab-pill \${state.workspaceSubtab==='quizzes'?'active':''}" onclick="state.workspaceSubtab='quizzes';render()">Assessments (3 Pools)</button>
      </div>
      \${state.workspaceSubtab === 'notes' ? \`<div class="card">
        <h2 class="h2">\${esc(loc(ch.title))}</h2>
        <p class="muted">\${esc(loc(ch.description || ch.summary))}</p>
        \${(ch.subtopics || []).length ? \`<div class="row" style="margin:10px 0">\${ch.subtopics.map(st => \`<span class="pill pill-muted">\${esc(loc(st))}</span>\`).join('')}</div>\` : ''}
        \${activeVidSrc ? \`<div class="card-elevated" style="margin:12px 0">
          <div class="space-between" style="margin-bottom:8px">
            <strong>\${esc(loc(vLesson.title) || 'Video Lesson')}</strong>
            \${vSegments.length > 1 ? \`<span class="pill">Part \${state.activeVideoSegIdx + 1} / \${vSegments.length}</span>\` : ''}
          </div>
          <video id="chapterVideoPlayer" controls onended="advanceVideoSegment(\${vSegments.length})" style="width:100%;max-height:360px;border-radius:10px;background:#000" src="\${esc(activeVidSrc)}"></video>
          \${vSegments.length > 1 ? \`<div class="row" style="margin-top:8px">\${vSegments.map((_, si) => \`<button class="tab-pill \${si===state.activeVideoSegIdx?'active':''}" onclick="state.activeVideoSegIdx=\${si};render()">Part \${si+1}</button>\`).join('')}</div>\` : ''}
        </div>\` : ''}
        \${audioList.map(au => \`<div class="card-elevated" style="margin:12px 0">
          <div class="space-between" style="margin-bottom:6px"><strong>\${esc(loc(au.title) || 'Audio Overview')}</strong>\${au.durationLabel ? \`<span class="pill pill-muted">\${esc(au.durationLabel)}</span>\` : ''}</div>
          <audio controls style="width:100%" src="\${esc(au.audioUrl)}"></audio>
        </div>\`).join('')}
        <div style="margin-top:14px">\${(ch.noteBlocks || []).map(renderNoteBlockWeb).join('') || ''}</div>
        \${(c.sourceMaterials || []).length ? \`<div class="card-elevated" style="margin-top:14px"><strong style="display:block;margin-bottom:6px">\${state.lang === 'ms' ? 'Bahan Asal Subjek' : 'Original Source Materials'}</strong><div class="row" style="flex-wrap:wrap;gap:6px">\${c.sourceMaterials.map(sm => \`<span class="pill pill-muted">\${esc(sm.title)} (\${esc(sm.type || sm.extension || 'PDF')})</span>\`).join('')}</div></div>\` : ''}
        \${(ch.lessonBlocks || []).length ? \`<div style="display:flex;flex-direction:column;gap:12px;margin-top:16px">\${ch.lessonBlocks.map(b => {
          if (b.type === 'heading') return \`<h3 class="h2" style="margin:6px 0 0">\${esc(b.title || b.content)}</h3>\`;
          if (b.type === 'formula') return \`<div class="card-elevated" style="border-left:3px solid var(--sky)"><div class="eyebrow" style="margin-bottom:4px">\${esc(b.title || 'Formula')}</div><div>\${renderRichText('$$' + (b.content || '') + '$$')}</div></div>\`;
          if (b.type === 'worked_example') return \`<div class="card-elevated" style="border-left:3px solid var(--green)"><div class="eyebrow" style="color:var(--green);margin-bottom:4px">\${esc(b.title || 'Worked Example')}</div><div style="line-height:1.6">\${renderRichText(b.content)}</div></div>\`;
          if (b.type === 'callout') return \`<div class="card-elevated" style="border-left:3px solid var(--orange)"><strong style="color:var(--orange)">\${esc(b.title || 'Important Note')}</strong><div style="margin-top:4px;line-height:1.6">\${renderRichText(b.content)}</div></div>\`;
          if (b.type === 'code') return \`<div class="card-elevated"><div class="eyebrow" style="margin-bottom:6px">\${esc(b.title || 'Code Block')}</div><pre class="mono" style="margin:0;overflow-x:auto;font-size:12.5px">\${esc(b.content)}</pre></div>\`;
          if (b.type === 'flashcard') return \`<div class="card-elevated" style="border-left:3px solid var(--purple)"><div class="eyebrow" style="color:var(--purple);margin-bottom:4px">Flashcard</div><strong>\${esc(b.title || 'Front')}</strong><div class="muted" style="margin-top:6px">\${renderRichText(b.content)}</div></div>\`;
          if (b.type === 'summary') return \`<div class="card-elevated" style="border-left:3px solid var(--lavender)"><div class="eyebrow" style="margin-bottom:4px">\${esc(b.title || 'Lesson Summary')}</div><div style="line-height:1.6">\${renderRichText(b.content)}</div></div>\`;
          return \`<div style="line-height:1.65">\${renderRichText(b.content)}</div>\`;
        }).join('')}</div>\` : (!(ch.noteBlocks || []).length ? '<div class="muted">No study notes or lesson blocks in this chapter yet.</div>' : '')}
      </div>\` : ''}
      \${state.workspaceSubtab === 'cheatsheet' ? \`<div class="grid-2">
        <div class="card"><h2 class="h2">Key Formulas to Remember</h2>\${(ch.cheatsheet || []).filter(x => x.type === 'formula' || !x.type).map(item => \`<div class="card-elevated" style="margin-bottom:10px"><strong>\${esc(loc(item.title))}</strong><div style="margin-top:6px">\${renderRichText(item.content || item.formula)}</div></div>\`).join('') || '<div class="muted">No formulas recorded.</div>'}</div>
        <div class="card"><h2 class="h2">Key Points &amp; All-Chapters Summary</h2>\${chapters.flatMap(x => x.cheatsheet || []).filter(x => x.type !== 'formula').map(item => \`<div class="card-elevated" style="margin-bottom:10px"><strong>\${esc(loc(item.title))}</strong><div style="margin-top:6px">\${renderRichText(item.content)}</div></div>\`).join('') || '<div class="muted">No key points recorded.</div>'}</div>
      </div>\` : ''}
      \${state.workspaceSubtab === 'quizzes' ? \`<div class="grid">\${pools.map(pool => \`<div class="card"><h3 class="h3">\${pool.label}</h3>\${pool.list.map(qz => \`<div class="card-elevated space-between" style="margin-top:10px"><div><strong>\${esc(loc(qz.title || pool.label))}</strong><div class="muted" style="font-size:12px">\${(qz.questions || []).length} Questions</div></div><div class="row"><button class="btn btn-sm btn-primary" onclick='startQuiz(\${JSON.stringify(qz.questions || [])}, \${JSON.stringify(loc(qz.title || pool.label))}, \${JSON.stringify(c.id)}, null, { assessmentType: \${JSON.stringify(pool.type)} })'>Start</button>\${state.role !== 'student' && state.role !== 'guest' ? \`<button class="btn btn-sm" onclick='createShareLink(\${JSON.stringify(qz.questions || [])}, \${JSON.stringify(loc(qz.title || pool.label))}, \${JSON.stringify(c.id)})'>Share</button>\` : ''}</div></div>\`).join('') || '<div class="muted" style="margin-top:8px">Empty pool</div>'}</div>\`).join('')}</div>\` : ''}
    </div>\`;
  }

  function renderQuizEngine() {
    const qz = state.activeQuiz;
    if (qz.showingTeachCard && qz.teachCard) {
      const tc = qz.teachCard;
      return \`<div class="tactile-quiz-shell">
        <div class="tactile-topbar">
          <button class="tactile-close-btn" aria-label="Exit Quiz" onclick="state.activeQuiz=null;render()">&times;</button>
          <div class="tactile-progress-track"><div class="tactile-progress-fill" style="width:8%"></div></div>
          <span class="pill pill-info">Teach First</span>
        </div>
        <div class="card" style="padding:24px;display:flex;flex-direction:column;gap:14px">
          <div class="row" style="justify-content:space-between;flex-wrap:wrap;gap:8px">
            <span class="tactile-topic-pill">\${esc(qz.teachTitle || qz.title)}</span>
            \${qz.reviewMixCount > 0 ? \`<span class="pill pill-warning">Includes \${qz.reviewMixCount} Review Mix Qs</span>\` : '<span class="pill pill-info">New Concept</span>'}
          </div>
          <h2 class="h2" style="margin:0;font-size:20px">\${state.lang === 'ms' ? 'Fahami Konsep Dahulu' : 'Quick Concept Guide'}</h2>
          <div style="font-size:14.5px;line-height:1.68">\${renderRichText(tc)}</div>
          \${tc.code ? \`<div class="card-solid" style="padding:14px;border-radius:12px;border:1px solid var(--border)"><div class="eyebrow" style="margin-bottom:6px">C Syntax / Pattern</div><pre class="mono" style="margin:0;overflow-x:auto;font-size:13px;line-height:1.55">\${esc(tc.code)}</pre></div>\` : ''}
          \${qz.teachVisual ? renderQuestionVisualStage(qz.teachVisual) : ''}
          \${tc.tip ? \`<div class="card-elevated" style="border-left:3px solid var(--orange);padding:12px 14px"><strong style="color:var(--orange);font-size:13px">\${state.lang === 'ms' ? 'Tip Peperiksaan' : 'Exam Tip'}</strong><div style="margin-top:4px;font-size:13.5px;line-height:1.55">\${renderRichText(tc.tip)}</div></div>\` : ''}
          <button class="tactile-cta-btn" style="margin-top:4px" onclick="state.activeQuiz.showingTeachCard=false;render()">\${state.lang === 'ms' ? 'Faham, Mula Soalan (' + qz.questions.length + ') &rarr;' : 'Got It, Start Questions (' + qz.questions.length + ') &rarr;'}</button>
        </div>
      </div>\`;
    }
    if (qz.completed) {
      return \`<div class="tactile-quiz-shell">
        <div class="card" style="text-align:center;padding:34px 24px">
          <span class="tactile-xp-pill">Assessment Complete &bull; +\${qz.score * 15 + 20} XP</span>
          <h1 class="h1" style="font-size:48px;margin:14px 0 4px">\${qz.percentage}%</h1>
          <p class="muted">Score: \${qz.score} / \${qz.questions.length} correct answers</p>
          <div style="display:flex;gap:12px;justify-content:center;margin-top:22px;flex-wrap:wrap">
            \${qz.nextMicroTopic ? \`<button class="tactile-cta-btn success" style="max-width:300px" onclick="state.activeChapterIdx=\${qz.nextMicroTopic.chIdx};startMicroTopicQuiz(\${qz.nextMicroTopic.chIdx}, \${qz.nextMicroTopic.mtIdx})">Next: \${esc(qz.nextMicroTopic.label)} &rarr;</button>\` : ''}
            <button class="tactile-cta-btn" style="max-width:220px" onclick="startQuiz(state.activeQuiz.questions, state.activeQuiz.title, state.activeQuiz.courseId, state.activeQuiz.shareId)">Retry (Shuffled)</button>
            <button class="btn" style="height:46px;padding:0 22px;border-radius:12px" onclick="state.activeQuiz=null;render()">Exit</button>
          </div>
        </div>
      </div>\`;
    }
    const q = qz.questions[qz.idx];
    const ans = qz.answers[qz.idx];
    const hasOpts = Array.isArray(q.options) && q.options.length > 0;
    const isMulti = hasOpts && Array.isArray(q.correctIndices) && q.correctIndices.length > 0;
    const isPairs = Array.isArray(q.pairs) && q.pairs.length > 0;
    const isOrder = !hasOpts && !isPairs && Array.isArray(q.items) && q.items.length > 0;
    const rights = isPairs ? q.pairs.map(x => loc(x.right)) : [];
    const curMatch = Array.isArray(ans) ? ans : [];
    const curMulti = Array.isArray(ans) ? ans : [];
    const curOrder = isOrder ? (Array.isArray(ans) ? ans : q.items.map((_, i) => i)) : [];
    const pct = Math.max(6, Math.round(((qz.idx + (qz.checked ? 1 : 0)) / Math.max(1, qz.questions.length)) * 100));
    const isCorrectNow = qz.checked && (
      isMulti ? (JSON.stringify([...curMulti].sort()) === JSON.stringify([...q.correctIndices].sort()))
      : hasOpts ? ans === q.correctIndex
      : isOrder ? (JSON.stringify(curOrder) === JSON.stringify(q.correctOrder || q.items.map((_, i) => i)))
      : true
    );
    const streakVal = (state.progress && state.progress.streak) || 1;
    const heartsVal = qz.hearts != null ? qz.hearts : 5;

    return \`<div class="tactile-quiz-shell">
      <div class="tactile-topbar">
        <button class="tactile-close-btn" aria-label="Exit Quiz" onclick="state.activeQuiz=null;render()">&times;</button>
        <div class="tactile-progress-track">
          <div class="tactile-progress-fill" style="width:\${pct}%"></div>
        </div>
        <div class="tactile-stat-group">
          \${qz.remainingSec > 0 ? \`<span class="pill pill-warning" id="quizTimerText">\${Math.floor(qz.remainingSec/60)}:\${String(qz.remainingSec%60).padStart(2,'0')}</span>\` : ''}
          <span class="tactile-stat-streak" title="Streak">\${streakVal}d</span>
          <span class="tactile-stat-hearts" title="Hearts">&#10084; \${heartsVal}</span>
        </div>
      </div>

      <div class="tactile-topic-row">
        <div class="row" style="gap:8px;flex-wrap:wrap">
          <span class="tactile-topic-pill">\${esc(qz.title || 'CloudeX Quiz')} &bull; Question \${qz.idx + 1} of \${qz.questions.length}</span>
          \${q.reviewTag === 'review' ? \`<span class="pill pill-warning">Review Mix (\${esc(q.subtopicCode || 'Prev')})</span>\` : (q.reviewTag === 'new' ? \`<span class="pill pill-info">New Subtopic</span>\` : '')}
        </div>
        <span class="tactile-xp-pill">+\${q.points || 15} XP</span>
      </div>

      <h2 class="h2" style="margin:0;font-size:19px">\${esc(loc(q.displayTitle || q.title || (hasOpts ? 'Select the best answer' : 'Solve this question')))}</h2>

      <div class="tactile-speech-bubble">
        \${renderRichText(q.questionText || q.question || q.prompt)}
        \${renderQuestionVisualStage(q)}
        \${q.imageUrl ? \`<img src="\${esc(resolveMediaUrl(q.imageUrl))}" alt="Question visual" style="max-width:100%;max-height:260px;border-radius:12px;margin-top:12px;border:1px solid var(--border);display:block;background:#fff;padding:4px" />\` : ''}
        \${q.videoUrl ? \`<video controls src="\${esc(q.videoUrl)}" style="width:100%;max-height:260px;border-radius:12px;margin-top:12px;background:#000"></video>\` : ''}
        \${q.audioUrl ? \`<audio controls src="\${esc(q.audioUrl)}" style="width:100%;margin-top:12px"></audio>\` : ''}
      </div>

      <div>
        \${hasOpts ? q.options.map((opt, idx) => {
          let cls = 'option-btn';
          let mark = '';
          const picked = isMulti ? curMulti.includes(idx) : (idx === ans);
          if (qz.checked) {
            const isRight = isMulti ? q.correctIndices.includes(idx) : (idx === q.correctIndex);
            if (isRight) { cls += ' correct'; mark = '&#10003;'; }
            else if (picked) { cls += ' wrong'; mark = '&times;'; }
          } else if (picked) {
            cls += ' selected'; mark = '&#10003;';
          }
          const fn = isMulti ? \`toggleQuizMulti(\${idx})\` : \`setQuizAnswer(\${idx})\`;
          return \`<button class="\${cls}" onclick="\${fn}"><span class="opt-num-badge">\${String.fromCharCode(65 + idx)}</span><span style="flex:1">\${renderRichText(opt)}</span><span class="radio-dot">\${mark}</span></button>\`;
        }).join('') : isPairs ? \`<div>
          <div class="muted" style="margin-bottom:10px;font-size:13px">Select a left item, then click its matching right option.</div>
          <div class="match-grid">
            <div>\${q.pairs.map((p, pi) => \`<div class="match-node \${state.matchLeftIdx===pi?'active':''}" onclick="selectMatchLeft(\${pi})"><span>\${esc(loc(p.left))}\${curMatch[pi] ? \` <span class="pill" style="margin-left:6px">\${esc(curMatch[pi])}</span>\` : ''}</span><span class="match-dot \${curMatch[pi]?'filled':''}"></span></div>\`).join('')}</div>
            <div>\${rights.map(r => \`<div class="match-node" onclick="selectMatchRight(&apos;\${esc(r)}&apos;)"><span class="match-dot \${curMatch.includes(r)?'filled':''}"></span><span>\${esc(r)}</span></div>\`).join('')}</div>
          </div>
        </div>\` : isOrder ? \`<div>
          <div class="muted" style="margin-bottom:10px;font-size:13px">Use the Up/Down buttons to arrange all steps in the right order.</div>
          \${curOrder.map((itemIdx, pos) => \`<div class="option-btn" style="cursor:default">
            <span class="opt-num-badge">\${pos + 1}</span>
            <span style="flex:1">\${esc(loc(q.items[itemIdx]))}</span>
            \${!qz.checked ? \`<div class="row" style="gap:6px"><button class="btn btn-sm" onclick="moveOrderItem(\${pos},-1)">&uarr;</button><button class="btn btn-sm" onclick="moveOrderItem(\${pos},1)">&darr;</button></div>\` : ''}
          </div>\`).join('')}
        </div>\` : \`<div class="field"><input value="\${esc(ans || '')}" placeholder="Type your answer..." \${qz.checked?'disabled':''} oninput="state.activeQuiz.answers[state.activeQuiz.idx]=this.value" /></div>\`}
      </div>

      \${!qz.checked ? \`<div>
        <button class="tactile-cta-btn" onclick="checkQuizAnswer()">Check Answer</button>
      </div>\` : \`<div class="tactile-feedback-drawer \${isCorrectNow ? '' : 'wrong'}">
        <strong style="font-size:15px">\${isCorrectNow ? 'Correct answer' : 'Not quite right'}</strong>
        \${q.explanation ? \`<div style="font-size:13.5px;line-height:1.5">\${renderRichText(q.explanation)}</div>\` : ''}
        <button class="tactile-cta-btn \${isCorrectNow ? 'success' : 'danger'}" onclick="nextQuizQuestion()">\${qz.idx + 1 < qz.questions.length ? 'Continue &rarr;' : 'Finish Quiz &rarr;'}</button>
      </div>\`}
    </div>\`;
  }

  function renderPlayHub() {
    return \`<div>
      <div class="editorial-header" style="padding-bottom:16px;margin-bottom:20px">
        <div>
          <div class="eyebrow">Practice Arena</div>
          <h1 class="h1" style="font-size:24px;margin-top:4px">Play &amp; Quick Drills</h1>
          <p class="muted" style="margin:4px 0 0">Sharpen mastery with timed sprints, daily challenges, and targeted mistake review.</p>
        </div>
      </div>
      <div class="grid-4">
        <button class="action-tile tile-coral" onclick="launchQuickPlay('quick')">
          <div class="action-tile-head"><span class="action-tile-kicker">10 Questions</span><span class="action-tile-ico">\${ICO.play}</span></div>
          <div class="action-tile-title">Quick Quiz</div>
          <div class="action-tile-sub">Random mix from courses</div>
        </button>
        <button class="action-tile tile-amber" onclick="launchQuickPlay('sprint')">
          <div class="action-tile-head"><span class="action-tile-kicker">3 Minutes</span><span class="action-tile-ico">\${ICO.flask}</span></div>
          <div class="action-tile-title">Timed Sprint</div>
          <div class="action-tile-sub">Beat the countdown</div>
        </button>
        <button class="action-tile tile-violet" onclick="launchQuickPlay('daily')">
          <div class="action-tile-head"><span class="action-tile-kicker">Bonus XP</span><span class="action-tile-ico">\${ICO.book}</span></div>
          <div class="action-tile-title">Daily Challenge</div>
          <div class="action-tile-sub">Focused daily practice</div>
        </button>
        <button class="action-tile tile-green" onclick="launchQuickPlay('mistakes')">
          <div class="action-tile-head"><span class="action-tile-kicker">Review (\${state.progress.mistakes.length})</span><span class="action-tile-ico">\${ICO.shield}</span></div>
          <div class="action-tile-title">Mistake Clinic</div>
          <div class="action-tile-sub">Retry missed questions</div>
        </button>
      </div>
      <div class="card" style="margin-top:16px">
        <div class="space-between" style="flex-wrap:wrap;gap:12px">
          <div>
            <div class="eyebrow">Interactive Template Builder</div>
            <h2 class="h2" style="margin:4px 0 2px">Quiz Type Studio (61 Playable Templates)</h2>
            <div class="muted">Test live playable quiz UIs, select the types you want, and apply them straight into your own quiz or course.</div>
          </div>
          <button class="btn btn-primary" onclick="nav(&apos;test-sandbox&apos;)">Open Quiz Type Studio &rarr;</button>
        </div>
      </div>
    </div>\`;
  }

  function renderTestSandbox() {
    const q = (state.sandboxSearch || '').trim().toLowerCase();
    const catLabels = {
      all: 'All Question Styles (61)',
      selection: 'Multiple Choice & Selection',
      matchingAndOrdering: 'Matching & Ordering',
      completion: 'Fill in the Blank',
      visual: 'Visual & Diagrams',
      mathAndEngineering: 'Math & Science',
      programming: 'Coding & Logic',
      audioAndVideo: 'Audio & Video',
      openEnded: 'Short Answer & Essay',
    };
    const cats = ['all', ...new Set(BTX_61_TYPES.map(t => t.cat))];
    const list = BTX_61_TYPES.filter(t => {
      const catOk = state.demoLabCategory === 'all' || t.cat === state.demoLabCategory;
      const qOk = !q || t.name.toLowerCase().includes(q) || t.id.toLowerCase().includes(q);
      return catOk && qOk;
    });
    const selectedIds = Array.isArray(state.studioSelectedTypes) ? state.studioSelectedTypes : (state.studioSelectedTypes = []);
    const activeId = state.studioActiveType || (list[0] && list[0].id) || 'multiple_choice';
    const activeMeta = BTX_TYPE_MAP[activeId] || BTX_61_TYPES[0];
    const sample = getSampleQuestionForType(activeMeta.id);
    const defaultEng = activeMeta.id === 'simulation_based' ? 'three3d'
      : (activeMeta.cat === 'visual' || activeMeta.cat === 'mathAndEngineering') ? 'canvas2d'
      : (activeMeta.cat === 'programming' || activeMeta.id === 'scenario_based') ? 'svg' : 'none';
    const activeVisualEng = state.studioVisualEngine !== undefined ? state.studioVisualEngine : defaultEng;
    if (activeVisualEng && activeVisualEng !== 'none') {
      sample.visualEngine = activeVisualEng;
      if (activeVisualEng === 'three3d' && state.studio3dPreset && state.studio3dPreset !== 'auto') {
        sample.visualPreset = state.studio3dPreset;
      }
    }

    if (!state.studioPreview || state.studioPreview.typeId !== activeMeta.id) {
      state.studioPreview = { typeId: activeMeta.id, answer: null, checked: false, matchLeft: null };
    }
    const pv = state.studioPreview;
    const hasOpts = Array.isArray(sample.options) && sample.options.length > 0;
    const isMulti = hasOpts && Array.isArray(sample.correctIndices) && sample.correctIndices.length > 0;
    const isPairs = Array.isArray(sample.pairs) && sample.pairs.length > 0;
    const isOrder = !hasOpts && !isPairs && Array.isArray(sample.items) && sample.items.length > 0;
    const curMulti = Array.isArray(pv.answer) ? pv.answer : [];
    const curMatch = Array.isArray(pv.answer) ? pv.answer : [];
    const curOrder = isOrder ? (Array.isArray(pv.answer) ? pv.answer : sample.items.map((_, i) => i)) : [];
    const rights = isPairs ? sample.pairs.map(x => loc(x.right)) : [];
    const pvCorrect = pv.checked && (
      isMulti ? (JSON.stringify([...curMulti].sort()) === JSON.stringify([...sample.correctIndices].sort()))
      : hasOpts ? pv.answer === sample.correctIndex
      : isOrder ? (JSON.stringify(curOrder) === JSON.stringify(sample.correctOrder || sample.items.map((_, i) => i)))
      : isPairs ? sample.pairs.every((p, pi) => curMatch[pi] === loc(p.right))
      : String(pv.answer || '').trim().toLowerCase() === String(sample.correctAnswer || '').trim().toLowerCase()
    );
    const canCourse = Boolean(currentUser) && (state.role === 'instructor' || state.role === 'admin');
    const showJson = state.studioPreviewMode === 'json';

    return \`<div style="max-width:1060px;margin:0 auto">
      <div class="editorial-header" style="padding-bottom:14px;margin-bottom:16px">
        <div>
          <h1 class="h1" style="font-size:23px;margin:0">Quiz Templates</h1>
          <p class="muted" style="margin:4px 0 0;font-size:13.5px">1. Pick a question style on the left &nbsp;&bull;&nbsp; 2. Try it on the right &nbsp;&bull;&nbsp; 3. Add it to your quiz.</p>
        </div>
        <button class="btn" onclick="openDemoStoryboard()">Preview All Screens</button>
      </div>

      \${selectedIds.length ? \`<div class="qts-cart-bar">
        <span style="font-size:13px;font-weight:700">\${selectedIds.length} template(s) selected</span>
        <div class="row" style="gap:8px;flex-wrap:wrap">
          <button class="btn btn-sm btn-primary" onclick="applyStudioToPersonalQuiz()">Add to My Quiz</button>
          \${canCourse ? '<button class="btn btn-sm btn-primary" onclick="applyStudioToCourseEditor()">Add to Course</button>' : ''}
          <button class="btn btn-sm" onclick="state.studioSelectedTypes=[];render()">Clear</button>
        </div>
      </div>\` : ''}

      <div class="qts-layout">
        <div class="card" style="padding:14px">
          <div style="display:flex;flex-direction:column;gap:8px;margin-bottom:12px">
            <input value="\${esc(state.sandboxSearch || '')}" placeholder="Search question style..." oninput="state.sandboxSearch=this.value;render()" style="width:100%;padding:8px 11px;border-radius:10px;border:1px solid var(--border);background:var(--surface-solid);color:var(--text);font-size:13px" />
            <select class="clean-select" style="width:100%" onchange="state.demoLabCategory=this.value;render()">
              \${cats.map(c => \`<option value="\${esc(c)}" \${state.demoLabCategory===c?'selected':''}>\${esc(catLabels[c] || c)}</option>\`).join('')}
            </select>
          </div>
          <div class="qts-list">
            \${list.map((t, i) => {
              const isAct = t.id === activeMeta.id;
              const isSel = selectedIds.includes(t.id);
              return \`<div class="qts-row \${isAct ? 'active' : ''}" onclick="selectStudioPreview(&apos;\${esc(t.id)}&apos;)">
                <div style="min-width:0">
                  <div style="font-size:13px;font-weight:700;white-space:nowrap;overflow:hidden;text-overflow:ellipsis">\${i + 1}. \${esc(t.name)}</div>
                  <div class="dim" style="font-size:11px">\${esc(catLabels[t.cat] || t.cat)}</div>
                </div>
                <button class="btn btn-sm \${isSel ? 'btn-primary' : ''}" style="flex-shrink:0;padding:4px 9px;font-size:11.5px" onclick="event.stopPropagation();toggleStudioType(&apos;\${esc(t.id)}&apos;)">\${isSel ? '&#10003;' : '+ Add'}</button>
              </div>\`;
            }).join('') || '<div class="muted" style="padding:16px;text-align:center">No matching styles.</div>'}
          </div>
        </div>

        <div class="card" style="padding:20px">
          <div class="space-between" style="flex-wrap:wrap;gap:10px;margin-bottom:16px">
            <div>
              <div class="dim" style="font-size:11.5px;font-weight:600">\${esc(catLabels[activeMeta.cat] || activeMeta.cat)}</div>
              <h2 class="h2" style="margin:2px 0 0;font-size:19px">\${esc(activeMeta.name)}</h2>
            </div>
            <div class="row" style="gap:8px;flex-wrap:wrap">
              <select class="clean-select" aria-label="Visual Style" onchange="state.studioVisualEngine=this.value;render()">
                <option value="none" \${activeVisualEng==='none'?'selected':''}>Visual: Text Only</option>
                <option value="svg" \${activeVisualEng==='svg'?'selected':''}>Visual: 2D Diagram (SVG)</option>
                <option value="canvas2d" \${activeVisualEng==='canvas2d'?'selected':''}>Visual: Live Graph (Canvas 2D)</option>
                <option value="three3d" \${activeVisualEng==='three3d'?'selected':''}>Visual: 3D Model (Three.js)</option>
              </select>
              \${activeVisualEng === 'three3d' ? \`<select class="clean-select" aria-label="3D Model" onchange="state.studio3dPreset=this.value;render()">
                \${[['auto','3D: Auto Match'],['stack_3d','3D: Stack LIFO'],['circuit_3d','3D: Electric Circuit'],['network_3d','3D: Cloud Network'],['atom_3d','3D: Atom / Energy'],['bars_3d','3D: Big-O Bars'],['vector_3d','3D: 3D Vectors']].map(([k, lbl]) => \`<option value="\${k}" \${(state.studio3dPreset||'auto')===k?'selected':''}>\${lbl}</option>\`).join('')}
              </select>\` : ''}
            </div>
          </div>

          \${showJson ? \`<pre class="card-solid mono" style="max-height:360px;overflow:auto;font-size:12px;line-height:1.5;padding:14px">\${esc(JSON.stringify(sample, null, 2))}</pre>\` : \`<div style="display:flex;flex-direction:column;gap:14px">
            <div class="tactile-speech-bubble">
              \${renderRichText(sample.questionText)}
              \${renderQuestionVisualStage(sample)}
            </div>

            <div>
              \${hasOpts ? sample.options.map((opt, idx) => {
                let cls = 'option-btn';
                let mark = '';
                const picked = isMulti ? curMulti.includes(idx) : (idx === pv.answer);
                if (pv.checked) {
                  const isRight = isMulti ? sample.correctIndices.includes(idx) : (idx === sample.correctIndex);
                  if (isRight) { cls += ' correct'; mark = '&#10003;'; }
                  else if (picked) { cls += ' wrong'; mark = '&times;'; }
                } else if (picked) {
                  cls += ' selected'; mark = '&#10003;';
                }
                const fn = isMulti ? \`studioToggleMulti(\${idx})\` : \`studioPickOpt(\${idx})\`;
                return \`<button class="\${cls}" onclick="\${fn}"><span class="opt-num-badge">\${String.fromCharCode(65 + idx)}</span><span style="flex:1">\${renderRichText(opt)}</span><span class="radio-dot">\${mark}</span></button>\`;
              }).join('') : isPairs ? \`<div>
                <div class="muted" style="margin-bottom:8px;font-size:12.5px">Click a left item, then click its matching right answer.</div>
                <div class="match-grid">
                  <div>\${sample.pairs.map((p, pi) => \`<div class="match-node \${pv.matchLeft===pi?'active':''}" onclick="studioMatchLeft(\${pi})"><span>\${esc(loc(p.left))}\${curMatch[pi] ? \` <span class="pill" style="margin-left:6px">\${esc(curMatch[pi])}</span>\` : ''}</span><span class="match-dot \${curMatch[pi]?'filled':''}"></span></div>\`).join('')}</div>
                  <div>\${rights.map(r => \`<div class="match-node" onclick="studioMatchRight(&apos;\${esc(r)}&apos;)"><span class="match-dot \${curMatch.includes(r)?'filled':''}"></span><span>\${esc(r)}</span></div>\`).join('')}</div>
                </div>
              </div>\` : isOrder ? \`<div>
                <div class="muted" style="margin-bottom:8px;font-size:12.5px">Use Up/Down to arrange the steps in order.</div>
                \${curOrder.map((itemIdx, pos) => \`<div class="option-btn" style="cursor:default">
                  <span class="opt-num-badge">\${pos + 1}</span>
                  <span style="flex:1">\${esc(loc(sample.items[itemIdx]))}</span>
                  \${!pv.checked ? \`<div class="row" style="gap:6px"><button class="btn btn-sm" onclick="studioMoveOrder(\${pos},-1)">&uarr;</button><button class="btn btn-sm" onclick="studioMoveOrder(\${pos},1)">&darr;</button></div>\` : ''}
                </div>\`).join('')}
              </div>\` : \`<div class="field"><input value="\${esc(pv.answer || '')}" placeholder="Type your answer..." \${pv.checked?'disabled':''} oninput="state.studioPreview.answer=this.value" /></div>\`}
            </div>

            \${!pv.checked ? \`<button class="tactile-cta-btn" onclick="studioCheckPreview()">Check Answer</button>\` : \`<div class="tactile-feedback-drawer \${pvCorrect ? '' : 'wrong'}">
              <strong style="font-size:14.5px">\${pvCorrect ? 'Correct answer!' : 'Not quite right.'}</strong>
              \${sample.explanation ? \`<div style="font-size:13px;line-height:1.5">\${renderRichText(sample.explanation)}</div>\` : ''}
              <button class="btn btn-sm" style="align-self:flex-start" onclick="studioResetPreview()">Try Again</button>
            </div>\`}
          </div>\`}

          <hr style="border:none;border-top:1px solid var(--border);margin:18px 0 14px" />
          <div class="space-between" style="flex-wrap:wrap;gap:10px">
            <button class="btn btn-sm" style="background:transparent;border-color:transparent;color:var(--text-muted)" onclick="state.studioPreviewMode=(state.studioPreviewMode==='json'?'playable':'json');render()">\${showJson ? 'Back to Preview' : 'View JSON'}</button>
            <div class="row" style="gap:8px;flex-wrap:wrap">
              <button class="btn btn-primary" onclick="applyStudioToPersonalQuiz(&apos;\${esc(activeMeta.id)}&apos;)">Use in My Quiz</button>
              \${canCourse ? \`<button class="btn" onclick="applyStudioToCourseEditor(&apos;\${esc(activeMeta.id)}&apos;)">Use in Course</button>\` : ''}
            </div>
          </div>
        </div>
      </div>
    </div>\`;
  }

  window.selectStudioPreview = (typeId) => {
    state.studioActiveType = typeId;
    state.studioPreview = { typeId, answer: null, checked: false, matchLeft: null };
    render();
  };
  window.toggleStudioType = (typeId) => {
    const arr = Array.isArray(state.studioSelectedTypes) ? [...state.studioSelectedTypes] : [];
    const idx = arr.indexOf(typeId);
    if (idx >= 0) arr.splice(idx, 1); else arr.push(typeId);
    state.studioSelectedTypes = arr;
    render();
  };
  window.studioPickOpt = (idx) => { if (state.studioPreview?.checked) return; state.studioPreview.answer = idx; render(); };
  window.studioToggleMulti = (idx) => {
    if (state.studioPreview?.checked) return;
    const cur = Array.isArray(state.studioPreview.answer) ? [...state.studioPreview.answer] : [];
    const p = cur.indexOf(idx); if (p >= 0) cur.splice(p, 1); else cur.push(idx);
    state.studioPreview.answer = cur; render();
  };
  window.studioMatchLeft = (pi) => { if (state.studioPreview?.checked) return; state.studioPreview.matchLeft = pi; render(); };
  window.studioMatchRight = (r) => {
    if (state.studioPreview?.checked || state.studioPreview.matchLeft == null) return;
    const cur = Array.isArray(state.studioPreview.answer) ? [...state.studioPreview.answer] : [];
    cur[state.studioPreview.matchLeft] = r;
    state.studioPreview.answer = cur; state.studioPreview.matchLeft = null; render();
  };
  window.studioMoveOrder = (pos, delta) => {
    if (state.studioPreview?.checked) return;
    const sample = getSampleQuestionForType(state.studioActiveType || 'sentence_ordering');
    const arr = Array.isArray(state.studioPreview.answer) ? [...state.studioPreview.answer] : (sample.items || []).map((_, i) => i);
    const t = pos + delta; if (t < 0 || t >= arr.length) return;
    const tmp = arr[pos]; arr[pos] = arr[t]; arr[t] = tmp;
    state.studioPreview.answer = arr; render();
  };
  window.studioCheckPreview = () => { if (state.studioPreview) { state.studioPreview.checked = true; render(); } };
  window.studioResetPreview = () => { state.studioPreview = { typeId: state.studioActiveType || 'multiple_choice', answer: null, checked: false, matchLeft: null }; render(); };
  window.playSelectedStudioTypes = () => {
    const ids = (state.studioSelectedTypes && state.studioSelectedTypes.length) ? state.studioSelectedTypes : [state.studioActiveType || 'multiple_choice'];
    startQuiz(ids.map(id => getSampleQuestionForType(id)), 'Selected Templates (' + ids.length + ')', 'quiz_type_studio');
  };
  window.copyStudioSelectedJson = () => {
    const ids = (state.studioSelectedTypes && state.studioSelectedTypes.length) ? state.studioSelectedTypes : [state.studioActiveType || 'multiple_choice'];
    const payload = JSON.stringify(ids.map(id => getSampleQuestionForType(id)), null, 2);
    navigator.clipboard?.writeText(payload);
    showToast('Copied ' + ids.length + ' BTX template(s) JSON!', 'success');
  };
  window.applyStudioToPersonalQuiz = (singleTypeId) => {
    if (!currentUser) { openAuthModal('signin'); return showToast('Sign in to apply templates to My Quiz Studio', 'info'); }
    const ids = singleTypeId ? [singleTypeId] : ((state.studioSelectedTypes && state.studioSelectedTypes.length) ? state.studioSelectedTypes : [state.studioActiveType || 'multiple_choice']);
    const added = ids.map((id, i) => {
      const s = getSampleQuestionForType(id);
      return {
        id: 'q_' + Date.now() + '_' + i,
        type: s.type,
        questionText: loc(s.questionText),
        options: Array.isArray(s.options) ? s.options.map(o => loc(o)) : ['Option A', 'Option B', 'Option C', 'Option D'],
        correctIndex: typeof s.correctIndex === 'number' ? s.correctIndex : 0,
        explanation: loc(s.explanation || ''),
        pairs: s.pairs, items: s.items, correctOrder: s.correctOrder, correctIndices: s.correctIndices, correctAnswer: s.correctAnswer,
        imageUrl: '', videoUrl: '', audioUrl: '',
      };
    });
    const base = state.editingPersonalQuiz || { id: 'pq_' + Date.now(), title: 'My Custom Quiz', subject: 'Custom', updatedAt: new Date().toISOString(), questions: [] };
    state.editingPersonalQuiz = { ...base, questions: [...(base.questions || []), ...added], updatedAt: new Date().toISOString() };
    state.tab = 'my-quizzes';
    document.querySelectorAll('.nav-btn, .mobile-nav button').forEach(b => b.classList.toggle('active', b.dataset.tab === 'my-quizzes'));
    showToast('Applied ' + added.length + ' template(s) into My Quiz Studio!', 'success');
    render();
  };
  window.applyStudioToCourseEditor = (singleTypeId) => {
    if (!currentUser || (state.role !== 'instructor' && state.role !== 'admin')) return showToast('Verified Lecturer access required for Course Editor', 'error');
    const ids = singleTypeId ? [singleTypeId] : ((state.studioSelectedTypes && state.studioSelectedTypes.length) ? state.studioSelectedTypes : [state.studioActiveType || 'multiple_choice']);
    if (!state.editingCourse) openCourseEditorNew();
    const ch = state.editingCourse.chapters[state.editingChapterIdx || 0] || state.editingCourse.chapters[0];
    ch.quizzes = ch.quizzes && ch.quizzes.length ? ch.quizzes : [{ id: 'qz_1', kind: 'interactiveQuiz', title: { en: 'Chapter Quiz', ms: 'Kuiz Bab' }, questions: [] }];
    const qz = ch.quizzes[state.editingQuizIdx || 0] || ch.quizzes[0];
    qz.questions = qz.questions || [];
    ids.forEach((id, i) => {
      const s = getSampleQuestionForType(id);
      qz.questions.push({ ...s, id: 'q_' + Date.now() + '_' + i });
    });
    showToast('Applied ' + ids.length + ' template(s) into Course Editor!', 'success');
    render();
  };

  window.runAll61SandboxQuiz = () => {
    const qs = BTX_61_TYPES.map(t => getSampleQuestionForType(t.id));
    startQuiz(qs, 'All 61 BTX Types Sandbox', 'test_sandbox');
  };
  window.runSingleSandboxType = (typeId) => {
    const meta = BTX_TYPE_MAP[typeId] || { name: typeId };
    const q = getSampleQuestionForType(typeId);
    startQuiz([q], 'Test: ' + meta.name, 'test_sandbox');
  };
  window.toggleQuizMulti = (idx) => {
    const qz = state.activeQuiz;
    if (!qz || qz.checked) return;
    const cur = Array.isArray(qz.answers[qz.idx]) ? [...qz.answers[qz.idx]] : [];
    const pos = cur.indexOf(idx);
    if (pos >= 0) cur.splice(pos, 1); else cur.push(idx);
    qz.answers[qz.idx] = cur;
    render();
  };
  window.moveOrderItem = (pos, delta) => {
    const qz = state.activeQuiz;
    if (!qz || qz.checked) return;
    const q = qz.questions[qz.idx];
    const arr = Array.isArray(qz.answers[qz.idx]) ? [...qz.answers[qz.idx]] : q.items.map((_, i) => i);
    const target = pos + delta;
    if (target < 0 || target >= arr.length) return;
    const tmp = arr[pos]; arr[pos] = arr[target]; arr[target] = tmp;
    qz.answers[qz.idx] = arr;
    render();
  };

  window.launchQuickPlay = async (mode) => {
    if (!state.courses.length) return showToast('No courses available yet');
    const cRes = await apiFetch('/api/learn/course?id=' + encodeURIComponent(state.courses[0].id));
    if (!cRes.ok) return showToast('Could not load course');
    const qs = (cRes.course.chapters || []).flatMap(x => [...(x.quizzes || []), ...(x.practiceExercises || [])].flatMap(q => q.questions || []));
    if (!qs.length) return showToast('No questions found');
    const pool = mode === 'mistakes' && state.progress.mistakes.length ? qs.filter(q => state.progress.mistakes.includes(q.id)) : qs.slice(0, 10);
    startQuiz(pool.length ? pool : qs.slice(0, 10), mode.toUpperCase() + ' Mode', cRes.course.id, null, { timeLimitMinutes: mode === 'sprint' ? 3 : 0 });
  };

  function renderBtxStudio() {
    return \`<div>
      <div class="tabs">
        <button class="tab-pill \${state.btxSubtab==='dashboard'?'active':''}" onclick="state.btxSubtab='dashboard';render()">Dashboard</button>
        <button class="tab-pill \${state.btxSubtab==='packages'?'active':''}" onclick="state.btxSubtab='packages';render()">Package Manager (\${state.packages.length})</button>
        <button class="tab-pill \${state.btxSubtab==='upload'?'active':''}" onclick="state.btxSubtab='upload';render()">Upload &amp; Import</button>
        <button class="tab-pill \${state.btxSubtab==='validation'?'active':''}" onclick="state.btxSubtab='validation';render()">Validation Report</button>
        <button class="tab-pill \${state.btxSubtab==='demolab'?'active':''}" onclick="state.btxSubtab='demolab';render()">Quiz Demo Lab (61 Types)</button>
      </div>
      \${state.btxSubtab === 'dashboard' ? \`<div class="grid-4" style="margin-bottom:16px">
        <div class="card"><div class="muted">Packages</div><div class="h1">\${state.packages.length}</div></div>
        <div class="card"><div class="muted">Valid</div><div class="h1" style="color:var(--success)">\${state.packages.filter(p=>p.validationStatus==='valid').length}</div></div>
        <div class="card"><div class="muted">Invalid</div><div class="h1" style="color:var(--error)">\${state.packages.filter(p=>p.validationStatus==='invalid').length}</div></div>
        <div class="card"><div class="muted">Draft</div><div class="h1" style="color:var(--warning)">\${state.packages.filter(p=>p.status==='draft').length}</div></div>
      </div>\` : ''}
      \${state.btxSubtab === 'packages' || state.btxSubtab === 'dashboard' ? \`<div class="card">
        <div class="space-between" style="margin-bottom:12px"><h2 class="h2" style="margin:0">Package Manager</h2><button class="btn btn-sm btn-primary" onclick="state.btxSubtab='upload';render()">Import .btx / .zip</button></div>
        <div class="table-wrap"><table class="data-table">
          <thead><tr><th>Package</th><th>Code</th><th>Version</th><th>Ch / Qs</th><th>Size</th><th>Validation</th><th>Actions</th></tr></thead>
          <tbody>\${state.packages.map(p => \`<tr>
            <td><strong>\${esc(p.fileName)}</strong></td><td class="mono">\${esc(p.courseCode)}</td><td>\${esc(p.version)}</td><td>\${p.chapters} / \${p.questions}</td><td>\${formatBytes(p.fileSizeBytes)}</td>
            <td><span class="pill \${p.validationStatus==='valid'?'pill-success':'pill-warning'}">\${esc(p.validationStatus)}</span></td>
            <td><div class="row"><button class="btn btn-sm" onclick="exportCourseAsBtx('\${esc(p.courseId)}')">Export</button><button class="btn btn-sm btn-danger" onclick="deletePkg('\${esc(p.id)}')">Delete</button></div></td>
          </tr>\`).join('') || '<tr><td colspan="7" class="muted">No packages imported yet.</td></tr>'}</tbody>
        </table></div>
      </div>\` : ''}
      \${state.btxSubtab === 'upload' ? \`<div class="card">
        <div class="space-between" style="margin-bottom:12px">
          <div>
            <h2 class="h2" style="margin:0">Upload &amp; Import Centre (.btx / .zip)</h2>
            <div class="muted">Accepted formats: .btx and compatible .zip packages with schema validation</div>
          </div>
          <button class="btn btn-sm btn-orange" onclick="document.getElementById('btxFileInput').click()">Browse File</button>
        </div>
        <div class="dropzone" onclick="document.getElementById('btxFileInput').click()" ondragover="event.preventDefault();this.classList.add('dragover')" ondragleave="this.classList.remove('dragover')" ondrop="event.preventDefault();this.classList.remove('dragover');handleBtxFiles(event.dataTransfer.files)">
          <div class="empty-art" style="margin:0 auto 12px;color:var(--coral)">\${ICO.upload}</div>
          <div><strong>Drag &amp; Drop .btx or .zip packages here</strong></div>
          <div class="muted" style="margin-top:4px">Supports multi-file upload, ZIP integrity verification, and 61-type normalization</div>
          <input type="file" id="btxFileInput" multiple accept=".zip,.btx" class="hidden" onchange="handleBtxFiles(this.files)" />
        </div>
        \${state.uploadProgress ? \`<div class="card-elevated" style="margin-top:14px">
          <div class="space-between" style="margin-bottom:6px">
            <strong>\${esc(state.uploadProgress.name)} (\${formatBytes(state.uploadProgress.size)})</strong>
            <span class="pill pill-orange">\${state.uploadProgress.pct}%</span>
          </div>
          <div class="muted" style="margin-bottom:8px">\${esc(state.uploadProgress.stage)}</div>
          <div class="progress-track"><div class="progress-fill" style="width:\${state.uploadProgress.pct}%"></div></div>
        </div>\` : ''}
      </div>\` : ''}
      \${state.btxSubtab === 'validation' ? renderValidationCentre() : ''}
      \${state.btxSubtab === 'demolab' ? renderQuizDemoLab() : ''}
    </div>\`;
  }

  window.deletePkg = async (id) => { if (!confirm('Delete package record?')) return; await apiFetch('/api/learn/packages?id=' + encodeURIComponent(id), { method: 'DELETE' }); await loadAllData(); render(); };

  function renderValidationCentre() {
    const r = state.lastValidationReport;
    if (!r) return '<div class="card muted">Upload a .btx or .zip package in BTX Studio to inspect its validation report.</div>';
    return \`<div class="card">
      <div class="space-between" style="margin-bottom:12px">
        <div><h2 class="h2" style="margin:0">\${esc(r.fileName)} (\${formatBytes(r.fileSizeBytes)})</h2><div class="muted">\${r.stats.chapters} chapters · \${r.stats.validQuestions} valid · \${r.stats.rejectedQuestions} rejected</div></div>
        <span class="pill \${r.status==='valid'?'pill-success':'pill-error'}">\${esc(r.status.toUpperCase())}</span>
      </div>
      \${state.pendingImportCourse ? \`<div class="card-elevated" style="margin-bottom:14px">
        <div class="grid-2">
          <div class="field"><label>Destination</label><select id="importMergeSelect"><option value="">Create New Course</option>\${state.courses.map(c => \`<option value="\${esc(c.id)}">Merge into: \${esc(c.courseCode)} - \${esc(loc(c.title))}</option>\`).join('')}</select></div>
          <div class="field"><label>Merge Strategy</label><select id="importMergeMode"><option value="append_skip_duplicates">Append new chapters (skip duplicate IDs)</option><option value="rename_duplicates">Append &amp; rename duplicate IDs</option><option value="replace_matching">Replace matching chapter IDs</option></select></div>
        </div>
        <div class="row"><button class="btn btn-primary" onclick="commitPendingImport('published', this)">Publish to CloudeX Cloud</button><button class="btn" onclick="commitPendingImport('draft', this)">Save as Draft</button></div>
      </div>\` : ''}
      \${r.rejectedQuestions.length ? \`<h3 class="h3">Rejected Questions (\${r.rejectedQuestions.length})</h3><div class="table-wrap"><table class="data-table"><thead><tr><th>Question ID</th><th>Type</th><th>Rejected Field</th><th>Reason</th></tr></thead><tbody>\${r.rejectedQuestions.map(rq => \`<tr><td class="mono">\${esc(rq.questionId)}</td><td class="mono">\${esc(rq.type)}</td><td class="mono">\${esc(rq.rejectedField)}</td><td>\${esc(rq.reason)}</td></tr>\`).join('')}</tbody></table></div>\` : '<span class="pill pill-success">Zero rejected questions: all checks passed</span>'}
    </div>\`;
  }

  function renderQuizDemoLab() {
    const cats = ['all', ...new Set(BTX_61_TYPES.map(t => t.cat))];
    const list = BTX_61_TYPES.filter(t => state.demoLabCategory === 'all' || t.cat === state.demoLabCategory);
    const activeQ = getSampleQuestionForType(state.demoLabActiveType);
    const meta = BTX_TYPE_MAP[state.demoLabActiveType] || BTX_61_TYPES[0];
    return \`<div class="split-layout">
      <div class="card">
        <h2 class="h2">Official 61 BTX Question Types</h2>
        <div class="row" style="margin-bottom:12px">\${cats.map(c => \`<button class="tab-pill \${state.demoLabCategory===c?'active':''}" onclick="state.demoLabCategory='\${c}';render()">\${c}</button>\`).join('')}</div>
        <div style="max-height:460px;overflow-y:auto;display:flex;flex-direction:column;gap:6px">
          \${list.map(t => \`<div class="card-elevated space-between" style="cursor:pointer;border-color:\${t.id===state.demoLabActiveType?'var(--accent)':'var(--border)'}" onclick="state.demoLabActiveType='\${t.id}';render()"><div><strong class="mono" style="font-size:12px">\${t.id}</strong><div class="muted" style="font-size:11.5px">\${t.name}</div></div><span class="pill \${t.status==='supported'?'pill-success':'pill-warning'}">\${t.status}</span></div>\`).join('')}
        </div>
      </div>
      <div class="card">
        <div class="space-between" style="margin-bottom:10px"><h2 class="h2" style="margin:0">\${esc(meta.name)}</h2><span class="pill \${meta.status==='supported'?'pill-success':'pill-warning'}">\${meta.status}</span></div>
        <div class="mono muted" style="font-size:12px;margin-bottom:10px">Official ID: \${esc(meta.id)} · Family: \${esc(meta.family)}</div>
        <p>\${renderRichText(activeQ.questionText)}</p>
        <button class="btn btn-primary btn-sm" onclick='startQuiz([\${JSON.stringify(activeQ)}], \${JSON.stringify("Demo: " + meta.name)}, "demo_lab")'>Run Interactive Test</button>
        <hr style="border:none;border-top:1px solid var(--border);margin:18px 0" />
        <h3 class="h3">Pseudocode Playground</h3>
        <div class="field"><textarea rows="4" class="mono" oninput="state.pseudocodeInput=this.value">\${esc(state.pseudocodeInput)}</textarea></div>
        <button class="btn btn-sm btn-primary" onclick="runPseudocode()">Run Pseudocode</button>
        \${state.pseudocodeOutput ? \`<pre class="card-elevated mono" style="margin-top:10px;font-size:12px">\${esc(state.pseudocodeOutput)}</pre>\` : ''}
      </div>
    </div>\`;
  }

  window.runPseudocode = () => {
    const vars = {}, out = [];
    for (const raw of state.pseudocodeInput.split('\\n')) {
      const line = raw.trim();
      if (!line) continue;
      const setM = line.match(/^SET\\s+([a-zA-Z_]\\w*)\\s*=\\s*(.+)$/i);
      if (setM) {
        try { const expr = setM[2].replace(/\\b([a-zA-Z_]\\w*)\\b/g, k => (k in vars ? vars[k] : k)); vars[setM[1]] = Function('"use strict";return (' + expr + ')')(); }
        catch (e) { out.push('Error: ' + e.message); }
      } else if (/^PRINT\\s+/i.test(line)) {
        const key = line.replace(/^PRINT\\s+/i, '').trim();
        out.push(key in vars ? String(vars[key]) : key);
      }
    }
    state.pseudocodeOutput = out.join('\\n') || '(no output)';
    render();
  };

  function renderMyCourses() {
    return \`<div class="card">
      <div class="space-between" style="margin-bottom:14px"><h2 class="h2" style="margin:0">My Courses (\${state.courses.length})</h2><button class="btn btn-primary btn-sm" onclick="openCourseEditorNew()">Create Course</button></div>
      <div class="table-wrap"><table class="data-table">
        <thead><tr><th>Course</th><th>Code</th><th>Category</th><th>Ch / Qs</th><th>Status</th><th>Actions</th></tr></thead>
        <tbody>\${state.courses.map(c => \`<tr>
          <td><strong>\${esc(loc(c.title))}</strong></td><td class="mono">\${esc(c.courseCode || c.code)}</td><td>\${esc(c.category)}</td><td>\${c.chapterCount || 0} / \${c.questionCount || 0}</td>
          <td><span class="pill \${c.status==='archived'?'pill-muted':'pill-success'}">\${esc(c.status || 'published')}</span></td>
          <td><div class="row"><button class="btn btn-sm" onclick="openCourse('\${c.id}')">Preview</button><button class="btn btn-sm" onclick="openCourseEditor('\${c.id}')">Edit</button><button class="btn btn-sm" onclick="openCourseVersions('\${c.id}')">Versions</button><button class="btn btn-sm" onclick="exportCourseAsBtx('\${c.id}')">Export</button><button class="btn btn-sm btn-danger" onclick="deleteCourse('\${c.id}')">Delete</button></div></td>
        </tr>\`).join('') || '<tr><td colspan="6" class="muted">No courses yet.</td></tr>'}</tbody>
      </table></div>
    </div>\`;
  }

  window.openCourseEditorNew = () => {
    state.editingCourse = {
      id: 'course_' + Date.now(), courseCode: 'NEW-101', title: { en: 'New Course', ms: 'Kursus Baru' },
      description: { en: 'Course description', ms: 'Penerangan kursus' }, category: 'General', status: 'published',
      chapters: [{ id: 'ch_1', number: 1, title: { en: 'Chapter 1', ms: 'Bab 1' }, description: { en: '', ms: '' }, subtopics: [{ en: '1.1 Overview', ms: '1.1 Pengenalan' }], noteBlocks: [{ type: 'paragraph', content: { en: 'Write study notes here...', ms: 'Tulis nota di sini...' } }], cheatsheet: [], quizzes: [{ id: 'qz_1', title: { en: 'Chapter 1 Quiz', ms: 'Kuiz Bab 1' }, questions: [] }], practiceExercises: [] }],
    };
    state.editingChapterIdx = 0;
    render();
  };

  window.openCourseEditor = async (id) => { const res = await apiFetch('/api/learn/course?id=' + encodeURIComponent(id)); if (!res.ok) return showToast('Failed to load course'); state.editingCourse = res.course; state.editingChapterIdx = 0; render(); };
  window.saveEditedCourse = async () => { const res = await apiFetch('/api/learn/course', { method: 'POST', body: JSON.stringify(state.editingCourse) }); if (!res.ok) return showToast(res.error || 'Save failed'); await loadAllData(); showToast('Course saved'); state.editingCourse = null; render(); };
  window.deleteCourse = async (id) => { if (!confirm('Delete this course?')) return; await apiFetch('/api/learn/course?id=' + encodeURIComponent(id), { method: 'DELETE' }); await loadAllData(); render(); };

  window.insertEditorSnippet = (kind) => {
    const map = { bold: '**bold**', italic: '*italic*', code: '\`code\`', latex: '$$E = mc^2$$' };
    const snippet = map[kind] || kind;
    const ta = document.getElementById('notesEditorTextarea');
    if (!ta) return;
    const start = ta.selectionStart, end = ta.selectionEnd;
    ta.value = ta.value.slice(0, start) + snippet + ta.value.slice(end);
    state.editingCourse.chapters[state.editingChapterIdx].noteBlocks = [{ type: 'paragraph', content: { en: ta.value, ms: ta.value } }];
  };

  window.addEditorQuiz = () => {
    const ch = state.editingCourse?.chapters?.[state.editingChapterIdx];
    if (!ch) return;
    ch.quizzes = ch.quizzes || [];
    ch.quizzes.push({ id: 'qz_' + Date.now(), kind: 'interactiveQuiz', title: { en: 'New Quiz', ms: 'Kuiz Baru' }, questions: [] });
    state.editingQuizIdx = ch.quizzes.length - 1;
    state.editingQuestionIdx = -1;
    render();
  };

  window.addEditorQuestion = () => {
    const ch = state.editingCourse?.chapters?.[state.editingChapterIdx];
    if (!ch) return;
    ch.quizzes = ch.quizzes || [{ id: 'qz_1', kind: 'interactiveQuiz', title: { en: 'Chapter Quiz', ms: 'Kuiz Bab' }, questions: [] }];
    const qz = ch.quizzes[state.editingQuizIdx] || ch.quizzes[0];
    qz.questions = qz.questions || [];
    qz.questions.push({
      id: 'q_' + Date.now(),
      type: 'multiple_choice',
      difficulty: 'medium',
      points: 10,
      questionText: { en: 'New question?', ms: 'Soalan baru?' },
      options: [{ en: 'Option A', ms: 'Pilihan A' }, { en: 'Option B', ms: 'Pilihan B' }, { en: 'Option C', ms: 'Pilihan C' }, { en: 'Option D', ms: 'Pilihan D' }],
      correctIndex: 0,
      explanation: { en: '', ms: '' },
      imageUrl: '', videoUrl: '', audioUrl: ''
    });
    state.editingQuestionIdx = qz.questions.length - 1;
    render();
  };

  window.deleteEditorQuestion = (qi) => {
    const qz = state.editingCourse?.chapters?.[state.editingChapterIdx]?.quizzes?.[state.editingQuizIdx];
    if (!qz) return;
    qz.questions.splice(qi, 1);
    state.editingQuestionIdx = -1;
    render();
  };

  function ensureLoc(obj, field) {
    if (!obj[field] || typeof obj[field] !== 'object') {
      const v = String(obj[field] || '');
      obj[field] = { en: v, ms: v };
    }
    return obj[field];
  }
  window.setEdLoc = (obj, field, langKey, val) => {
    ensureLoc(obj, field)[langKey] = val;
  };

  // Full-Function BTX Paste/Load & Media Upload Helpers for Course & Quiz Editors
  function readFileAsDataUrl(file) {
    return new Promise((resolve, reject) => {
      const reader = new FileReader();
      reader.onload = () => resolve(String(reader.result || ''));
      reader.onerror = () => reject(new Error('Failed to read file'));
      reader.readAsDataURL(file);
    });
  }

  window.uploadMediaToCourseField = async (inputEl, target, extraIdx = -1) => {
    const file = inputEl?.files?.[0];
    if (!file || !state.editingCourse) return;
    if (file.size > 12 * 1024 * 1024) {
      return showToast('File too large for inline upload (max 12 MB). Paste a cloud URL for larger videos.', 'error');
    }
    try {
      const dataUrl = await readFileAsDataUrl(file);
      const ch = state.editingCourse.chapters?.[state.editingChapterIdx];
      if (target === 'courseCover') {
        state.editingCourse.coverImageUrl = dataUrl;
      } else if (target === 'chapterVideo' && ch) {
        ch.videoUrl = dataUrl;
        ch.videoLessons = [{ ...(ch.videoLessons?.[0] || {}), id: 'vid_' + ch.id, title: ch.videoLessons?.[0]?.title || { en: 'Video Lesson', ms: 'Video Pembelajaran' }, videoUrl: dataUrl, videoSegments: [dataUrl] }];
      } else if (target === 'chapterAudio' && ch) {
        ch.audioUrl = dataUrl;
        ch.audioLessons = [{ id: 'aud_' + ch.id, title: { en: 'Audio Overview', ms: 'Ringkasan Audio' }, audioUrl: dataUrl }];
      } else if (ch && extraIdx >= 0) {
        const q = ch.quizzes?.[state.editingQuizIdx]?.questions?.[extraIdx];
        if (q) {
          if (target === 'qImage') q.imageUrl = dataUrl;
          else if (target === 'qVideo') q.videoUrl = dataUrl;
          else if (target === 'qAudio') q.audioUrl = dataUrl;
        }
      }
      showToast('Attached ' + file.name, 'success');
      render();
    } catch (e) {
      showToast('Media load error: ' + e.message, 'error');
    }
  };

  window.uploadPersonalMedia = async (inputEl, qIdx, kind) => {
    const file = inputEl?.files?.[0];
    if (!file || !state.editingPersonalQuiz) return;
    if (file.size > 8 * 1024 * 1024) {
      return showToast('File too large (max 8 MB). Use a direct URL for large videos.', 'error');
    }
    try {
      const dataUrl = await readFileAsDataUrl(file);
      const q = state.editingPersonalQuiz.questions?.[qIdx];
      if (!q) return;
      if (kind === 'image') q.imageUrl = dataUrl;
      else if (kind === 'video') q.videoUrl = dataUrl;
      else if (kind === 'audio') q.audioUrl = dataUrl;
      showToast('Attached ' + file.name, 'success');
      render();
    } catch (e) {
      showToast('Media error: ' + e.message, 'error');
    }
  };

  async function extractCourseFromBtxFile(file) {
    const parseBtxJson = (rawStr) => {
      let txt = String(rawStr || '').replace(/^\uFEFF/, '').trim();
      const f3 = String.fromCharCode(96, 96, 96);
      const fStart = txt.indexOf(f3);
      if (fStart >= 0) {
        const after = txt.indexOf('\n', fStart);
        const fEnd = txt.indexOf(f3, after >= 0 ? after : fStart + 3);
        if (after >= 0 && fEnd > after) txt = txt.slice(after + 1, fEnd).trim();
      }
      txt = txt.replace(/,\s*([}\]])/g, '$1');
      return JSON.parse(txt);
    };
    const buf = await file.arrayBuffer();
    const zip = await JSZip.loadAsync(buf);
    const filesList = Object.keys(zip.files).filter(k => !zip.files[k].dir && !k.startsWith('__MACOSX/'));
    let courseJson = null;
    for (const name of filesList) {
      const clean = name.replace(/\\/g, '/').replace(/^\.\//, '');
      if (clean === 'course.json' || clean.endsWith('/course.json')) {
        courseJson = parseBtxJson(await zip.files[name].async('string'));
        break;
      }
    }
    if (!courseJson) throw new Error('No course.json found inside .btx/.zip');
    return courseJson.course && !courseJson.chapters ? courseJson.course : courseJson;
  }

  window.loadBtxFileIntoCourseEditor = async (fileList) => {
    const file = fileList?.[0];
    if (!file) return;
    try {
      const parsed = file.name.toLowerCase().endsWith('.json')
        ? JSON.parse(await file.text())
        : await extractCourseFromBtxFile(file);
      if (!parsed.chapters || !Array.isArray(parsed.chapters) || !parsed.chapters.length) {
        parsed.chapters = [{ id: 'ch_1', number: 1, title: { en: 'Chapter 1', ms: 'Bab 1' }, description: { en: '', ms: '' }, noteBlocks: [], quizzes: [{ id: 'qz_1', title: { en: 'Quiz 1', ms: 'Kuiz 1' }, questions: parsed.questions || [] }] }];
      }
      state.editingCourse = { ...parsed, id: parsed.id || parsed.courseId || ('course_' + Date.now()) };
      state.editingChapterIdx = 0;
      state.editingQuizIdx = 0;
      state.editingQuestionIdx = -1;
      showToast('Loaded ' + file.name + ' into editor! You can edit everything before saving.', 'success');
      render();
    } catch (e) {
      showToast('Failed to load BTX: ' + e.message, 'error');
    }
  };

  window.loadBtxFileIntoPersonalQuiz = async (fileList) => {
    const file = fileList?.[0];
    if (!file) return;
    try {
      const parsed = file.name.toLowerCase().endsWith('.json')
        ? JSON.parse(await file.text())
        : await extractCourseFromBtxFile(file);
      const extractedQs = [];
      if (Array.isArray(parsed.questions)) extractedQs.push(...parsed.questions);
      for (const ch of (parsed.chapters || [])) {
        for (const qz of [...(ch.quizzes || []), ...(ch.practiceExercises || []), ch.chapterTest].filter(Boolean)) {
          if (Array.isArray(qz.questions)) extractedQs.push(...qz.questions);
        }
      }
      if (!extractedQs.length) throw new Error('No questions found inside file');
      const normalized = extractedQs.map((q, idx) => ({
        id: q.id || ('pq_q_' + Date.now() + '_' + idx),
        type: q.type || 'multiple_choice',
        questionText: loc(q.questionText || q.question || q.prompt || 'Question ' + (idx + 1)),
        options: Array.isArray(q.options) ? q.options.map(o => loc(o)) : ['Option A', 'Option B', 'Option C', 'Option D'],
        correctIndex: typeof q.correctIndex === 'number' ? q.correctIndex : (typeof q.correctOptionIndex === 'number' ? q.correctOptionIndex : 0),
        explanation: loc(q.explanation || ''),
        imageUrl: q.imageUrl || '',
        videoUrl: q.videoUrl || '',
        audioUrl: q.audioUrl || '',
      }));
      state.editingPersonalQuiz = {
        id: state.editingPersonalQuiz?.id || ('pq_' + Date.now()),
        title: loc(parsed.title || file.name.replace(/\\.(btx|zip|json)$/i, '')),
        subject: parsed.courseCode || parsed.category || 'BTX Import',
        updatedAt: new Date().toISOString(),
        questions: normalized,
      };
      showToast('Loaded ' + normalized.length + ' questions into Self-Quiz Builder!', 'success');
      render();
    } catch (e) {
      showToast('Failed to load BTX: ' + e.message, 'error');
    }
  };

  window.openPasteBtxJsonModal = (targetMode = 'course') => {
    document.getElementById('genericModalBody').innerHTML = \`
      <div class="space-between" style="margin-bottom:12px">
        <h2 class="h2" style="margin:0">Paste BTX JSON into Editor</h2>
        <button class="btn btn-sm" onclick="closeGenericModal()">Close</button>
      </div>
      <p class="muted" style="margin:0 0 10px">Paste your BTX course.json or quiz JSON below. It will load into the full visual editor so you can edit text, images, videos, and questions before submitting.</p>
      <div class="field"><textarea id="pasteBtxJsonArea" rows="10" class="mono" placeholder='{"title":"My Course","chapters":[...]}'></textarea></div>
      <div class="row" style="justify-content:flex-end">
        <button class="btn" onclick="closeGenericModal()">Cancel</button>
        <button class="btn btn-primary" onclick="applyPastedBtxJson(&apos;\${targetMode}&apos;)">Load into Visual Editor</button>
      </div>\`;
    document.getElementById('genericModal').classList.remove('hidden');
  };

  window.applyPastedBtxJson = (targetMode) => {
    const raw = document.getElementById('pasteBtxJsonArea')?.value.trim() || '';
    if (!raw) return showToast('Paste JSON first', 'error');
    try {
      const parsed = JSON.parse(raw);
      closeGenericModal();
      const fakeFile = new File([JSON.stringify(parsed)], 'pasted.json', { type: 'application/json' });
      if (targetMode === 'personal') loadBtxFileIntoPersonalQuiz([fakeFile]);
      else loadBtxFileIntoCourseEditor([fakeFile]);
    } catch (e) {
      showToast('Invalid JSON: ' + e.message, 'error');
    }
  };

  function renderCourseEditor() {
    const c = state.editingCourse;
    const ch = c.chapters[state.editingChapterIdx] || c.chapters[0];
    const quizzes = ch ? (ch.quizzes = ch.quizzes || []) : [];
    const qz = quizzes[state.editingQuizIdx] || quizzes[0];
    const questions = qz ? (qz.questions = qz.questions || []) : [];
    const eq = state.editingQuestionIdx >= 0 ? questions[state.editingQuestionIdx] : null;
    const vLesson = (ch?.videoLessons || [])[0] || {};
    const vSegsText = (Array.isArray(vLesson.videoSegments) ? vLesson.videoSegments : (ch?.videoUrl ? [ch.videoUrl] : [])).join('\\n');
    const aLesson = (ch?.audioLessons || [])[0] || {};

    return \`<div class="card">
      <div class="space-between" style="margin-bottom:14px">
        <div class="row">
          <button class="btn btn-sm" onclick="state.editingCourse=null;render()">Back</button>
          <h2 class="h2" style="margin:0">Full Course &amp; Quiz Creator</h2>
        </div>
        <div class="row" style="flex-wrap:wrap">
          <button type="button" class="btn btn-sm" onclick="document.getElementById('courseEditorBtxInput').click()">Load .btx / .zip</button>
          <button type="button" class="btn btn-sm" onclick="openPasteBtxJsonModal('course')">Paste BTX JSON</button>
          <button type="button" class="btn btn-sm" onclick="openStoryboardBoard(&apos;course&apos;)">Preview All Screens</button>
          <button type="button" class="btn btn-primary btn-sm" onclick="saveEditedCourse()">Publish / Save Course</button>
          <input type="file" id="courseEditorBtxInput" accept=".btx,.zip,.json" class="hidden" onchange="loadBtxFileIntoCourseEditor(this.files)" />
        </div>
      </div>

      <div class="card-elevated" style="margin-bottom:14px">
        <div class="space-between" style="margin-bottom:8px">
          <strong style="font-size:13px">Course Cover Image</strong>
          <div class="row">
            <button type="button" class="btn btn-sm" onclick="document.getElementById('courseCoverFileInput').click()">Upload Image</button>
            \${c.coverImageUrl ? '<button type="button" class="btn btn-sm btn-danger" onclick="state.editingCourse.coverImageUrl=&apos;&apos;;render()">Remove</button>' : ''}
            <input type="file" id="courseCoverFileInput" accept="image/*" class="hidden" onchange="uploadMediaToCourseField(this,'courseCover')" />
          </div>
        </div>
        <div class="field" style="margin-bottom:8px"><input placeholder="Or paste Cover Image URL..." value="\${esc(c.coverImageUrl || '')}" oninput="state.editingCourse.coverImageUrl=this.value" /></div>
        \${c.coverImageUrl ? \`<img src="\${esc(c.coverImageUrl)}" alt="Course cover" style="max-height:140px;border-radius:10px;border:1px solid var(--border)" />\` : ''}
      </div>
      <div class="grid-2">
        <div class="field"><label>Title (EN)</label><input value="\${esc(typeof c.title==='object'?c.title.en:c.title)}" oninput="setEdLoc(state.editingCourse,'title','en',this.value)" /></div>
        <div class="field"><label>Title (MS)</label><input value="\${esc(typeof c.title==='object'?c.title.ms:c.title)}" oninput="setEdLoc(state.editingCourse,'title','ms',this.value)" /></div>
        <div class="field"><label>Course Code</label><input value="\${esc(c.courseCode || c.code)}" oninput="state.editingCourse.courseCode=this.value" /></div>
        <div class="field"><label>Category</label><input value="\${esc(c.category || 'General')}" oninput="state.editingCourse.category=this.value" /></div>
        <div class="field"><label>Author / Lecturer</label><input value="\${esc(c.author || '')}" oninput="state.editingCourse.author=this.value" /></div>
        <div class="field"><label>Education Level (Tahap Pengajian)</label><input placeholder="Diploma / Degree / SPM" value="\${esc(c.educationLevel || '')}" oninput="state.editingCourse.educationLevel=this.value" /></div>
        <div class="field"><label>Semester</label><input placeholder="Semester 1" value="\${esc(c.semester || '')}" oninput="state.editingCourse.semester=this.value" /></div>
        <div class="field"><label>Academic Year</label><input placeholder="2026/2027" value="\${esc(c.academicYear || '')}" oninput="state.editingCourse.academicYear=this.value" /></div>
      </div>
      <div class="field"><label>Course Description (EN)</label><input value="\${esc(typeof c.description==='object'?c.description.en:c.description)}" oninput="setEdLoc(state.editingCourse,'description','en',this.value)" /></div>

      <div class="row" style="margin:12px 0">
        \${c.chapters.map((x, i) => \`<button class="tab-pill \${i===state.editingChapterIdx?'active':''}" onclick="state.editingChapterIdx=\${i};state.editingQuizIdx=0;state.editingQuestionIdx=-1;render()">Ch \${i+1}</button>\`).join('')}
        <button class="btn btn-sm" onclick="state.editingCourse.chapters.push({id:'ch_'+(state.editingCourse.chapters.length+1),number:state.editingCourse.chapters.length+1,title:{en:'New Chapter',ms:'Bab Baru'},description:{en:'',ms:''},noteBlocks:[],videoLessons:[],audioLessons:[],cheatsheet:[],quizzes:[{id:'qz_'+Date.now(),kind:'interactiveQuiz',title:{en:'Chapter Quiz',ms:'Kuiz Bab'},questions:[]}]});state.editingChapterIdx=state.editingCourse.chapters.length-1;state.editingQuizIdx=0;state.editingQuestionIdx=-1;render()">+ Chapter</button>
        \${c.chapters.length > 1 ? \`<button class="btn btn-sm" onclick="moveEditorChapter(-1)">Move Left</button><button class="btn btn-sm" onclick="moveEditorChapter(1)">Move Right</button>\` : ''}
        <button class="btn btn-sm" onclick="duplicateEditorChapter()">Duplicate Ch</button>
        \${c.chapters.length > 1 ? '<button class="btn btn-sm btn-danger" onclick="deleteEditorChapter()">Delete Ch</button>' : ''}
      </div>

      \${ch ? \`<div class="card-elevated">
        <div class="grid-2">
          <div class="field"><label>Chapter Title (EN)</label><input value="\${esc(typeof ch.title==='object'?ch.title.en:ch.title)}" oninput="setEdLoc(state.editingCourse.chapters[state.editingChapterIdx],'title','en',this.value)" /></div>
          <div class="field"><label>Chapter Title (MS)</label><input value="\${esc(typeof ch.title==='object'?ch.title.ms:ch.title)}" oninput="setEdLoc(state.editingCourse.chapters[state.editingChapterIdx],'title','ms',this.value)" /></div>
        </div>
        <div class="field"><label>Chapter Description / Penerangan (EN)</label><input value="\${esc(typeof ch.description==='object'?ch.description.en:(ch.description||''))}" oninput="setEdLoc(state.editingCourse.chapters[state.editingChapterIdx],'description','en',this.value)" /></div>
        <div class="field">
          <div class="space-between" style="margin-bottom:4px">
            <label style="margin:0">Study Notes (Markdown + KaTeX LaTeX)</label>
            <button type="button" class="btn btn-sm" style="min-height:24px;padding:2px 9px;font-size:11px" onclick="state.notesPreviewMode=!state.notesPreviewMode;render()">\${state.notesPreviewMode ? 'Edit Notes' : 'Live Preview'}</button>
          </div>
          \${state.notesPreviewMode
            ? \`<div class="card-solid" style="min-height:110px;line-height:1.65">\${renderRichText((ch.noteBlocks||[]).map(n=>loc(n.content||n)).join('\\n')) || '<span class="dim">Nothing to preview yet.</span>'}</div>\`
            : \`<div class="editor-toolbar">
                <button type="button" onclick="insertEditorSnippet('bold')">B</button>
                <button type="button" onclick="insertEditorSnippet('italic')">I</button>
                <button type="button" onclick="insertEditorSnippet('code')">&lt;/&gt;</button>
                <button type="button" onclick="insertEditorSnippet('latex')">LaTeX</button>
              </div>
              <textarea id="notesEditorTextarea" rows="5" style="border-radius:0 0 9px 9px" oninput="state.editingCourse.chapters[state.editingChapterIdx].noteBlocks=[{type:'paragraph',content:{en:this.value,ms:this.value}}]">\${esc((ch.noteBlocks||[]).map(n=>loc(n.content||n)).join('\\n'))}</textarea>\`}
        </div>

        <div class="grid-2" style="margin-top:8px">
          <div class="field">
            <div class="space-between"><label>Video Lesson (URL or Upload)</label><button type="button" class="btn btn-sm" style="min-height:24px;padding:2px 8px;font-size:11px" onclick="document.getElementById('chVideoUpload').click()">Upload Video</button></div>
            <input type="file" id="chVideoUpload" accept="video/*" class="hidden" onchange="uploadMediaToCourseField(this,'chapterVideo')" />
            <input value="\${esc(vLesson.videoUrl || ch.videoUrl || '')}" oninput="const cur=state.editingCourse.chapters[state.editingChapterIdx]; cur.videoUrl=this.value; cur.videoLessons=[{...(cur.videoLessons?.[0]||{}), id:'vid_'+cur.id, title:cur.videoLessons?.[0]?.title||{en:'Video Lesson',ms:'Video Pembelajaran'}, videoUrl:this.value, videoSegments:cur.videoLessons?.[0]?.videoSegments||[this.value]}]" />
            \${(vLesson.videoUrl || ch.videoUrl) ? \`<video controls src="\${esc(vLesson.videoUrl || ch.videoUrl)}" style="width:100%;max-height:150px;border-radius:9px;margin-top:6px;background:#000"></video>\` : ''}
          </div>
          <div class="field">
            <div class="space-between"><label>Audio Overview (URL or Upload)</label><button type="button" class="btn btn-sm" style="min-height:24px;padding:2px 8px;font-size:11px" onclick="document.getElementById('chAudioUpload').click()">Upload Audio</button></div>
            <input type="file" id="chAudioUpload" accept="audio/*" class="hidden" onchange="uploadMediaToCourseField(this,'chapterAudio')" />
            <input value="\${esc(aLesson.audioUrl || ch.audioUrl || '')}" oninput="const cur=state.editingCourse.chapters[state.editingChapterIdx]; cur.audioUrl=this.value; cur.audioLessons=this.value?[{id:'aud_'+cur.id, title:{en:'Audio Overview',ms:'Ringkasan Audio'}, audioUrl:this.value}]:[]" />
            \${(aLesson.audioUrl || ch.audioUrl) ? \`<audio controls src="\${esc(aLesson.audioUrl || ch.audioUrl)}" style="width:100%;margin-top:6px"></audio>\` : ''}
          </div>
        </div>
        <div class="field">
          <label>Sequential Video Clips (1 URL/path per line for multi-clip 5s AI videos)</label>
          <textarea rows="2" class="mono" placeholder="media/videos/ch01_part1.mp4&#10;media/videos/ch01_part2.mp4" oninput="const segs=this.value.split('\\n').map(s=>s.trim()).filter(Boolean); const cur=state.editingCourse.chapters[state.editingChapterIdx]; cur.videoLessons=[{...(cur.videoLessons?.[0]||{}), id:'vid_'+cur.id, title:cur.videoLessons?.[0]?.title||{en:'Video Lesson',ms:'Video Pembelajaran'}, videoUrl:segs[0]||cur.videoUrl||'', videoSegments:segs}];">\${esc(vSegsText)}</textarea>
        </div>

        <div class="field">
          <div class="space-between" style="margin-bottom:6px">
            <label style="margin:0">Interactive Lesson Blocks (\${(ch.lessonBlocks || []).length})</label>
            <div class="row">
              <select id="newLessonBlockType" style="width:auto;padding:4px 8px;font-size:11.5px">
                <option value="heading">Heading</option>
                <option value="text">Rich Text</option>
                <option value="formula">Math Formula (KaTeX)</option>
                <option value="worked_example">Worked Example</option>
                <option value="callout">Important Note</option>
                <option value="code">Code Block</option>
                <option value="flashcard">Flashcard (Front / Back)</option>
                <option value="summary">Lesson Summary</option>
              </select>
              <button type="button" class="btn btn-sm btn-primary" onclick="addLessonBlock()">+ Add Block</button>
            </div>
          </div>
          \${(ch.lessonBlocks || []).map((blk, bi) => \`<div class="q-editor-card" style="margin-top:6px">
            <div class="space-between" style="margin-bottom:6px">
              <span class="pill pill-info mono">\${esc(blk.type)}</span>
              <div class="row">
                <button type="button" class="btn btn-sm" onclick="moveLessonBlock(\${bi},-1)">Up</button>
                <button type="button" class="btn btn-sm" onclick="moveLessonBlock(\${bi},1)">Down</button>
                <button type="button" class="btn btn-sm btn-danger" onclick="deleteLessonBlock(\${bi})">Delete</button>
              </div>
            </div>
            <div class="field" style="margin-bottom:6px"><input placeholder="Block title / Front label..." value="\${esc(blk.title || '')}" oninput="state.editingCourse.chapters[state.editingChapterIdx].lessonBlocks[\${bi}].title=this.value" /></div>
            <div class="field" style="margin-bottom:0"><textarea rows="2" placeholder="Block content / LaTeX formula / Code / Back answer..." oninput="state.editingCourse.chapters[state.editingChapterIdx].lessonBlocks[\${bi}].content=this.value">\${esc(blk.content || '')}</textarea></div>
          </div>\`).join('')}
        </div>

        <hr style="border:none;border-top:1px solid var(--border);margin:14px 0" />
        <div class="space-between">
          <h3 class="h3" style="margin:0">Quizzes &amp; Questions Editor</h3>
          <div class="row">
            <button type="button" class="btn btn-sm" onclick="addEditorQuiz()">+ Quiz</button>
            <button type="button" class="btn btn-sm btn-primary" onclick="addEditorQuestion()">+ Add Question</button>
          </div>
        </div>
        <div class="row" style="margin:10px 0">
          \${quizzes.map((qItem, qi) => \`<button type="button" class="tab-pill \${qi===state.editingQuizIdx?'active':''}" onclick="state.editingQuizIdx=\${qi};state.editingQuestionIdx=-1;render()">\${esc(loc(qItem.title))} (\${(qItem.questions||[]).length})</button>\`).join('') || '<span class="muted">No quizzes yet. Click + Quiz.</span>'}
        </div>

        \${questions.map((item, qi) => \`<div class="q-editor-card">
          <div class="space-between">
            <div class="row">
              <span class="pill">Q\${qi+1}</span>
              <span class="pill pill-muted mono">\${esc(item.type || 'multiple_choice')}</span>
              <strong style="font-size:13px">\${esc(loc(item.questionText || item.question || '').slice(0, 72))}</strong>
            </div>
            <div class="row">
              <button type="button" class="btn btn-sm" onclick="state.editingQuestionIdx=\${state.editingQuestionIdx===qi?-1:qi};render()">\${state.editingQuestionIdx===qi?'Close':'Edit'}</button>
              <button type="button" class="btn btn-sm btn-danger" onclick="deleteEditorQuestion(\${qi})">Delete</button>
            </div>
          </div>
          \${state.editingQuestionIdx === qi ? \`<div style="margin-top:12px">
            <div class="grid-2">
              <div class="field"><label>Question Type (61 BTX Types)</label>
                <select onchange="state.editingCourse.chapters[state.editingChapterIdx].quizzes[state.editingQuizIdx].questions[\${qi}].type=this.value">
                  \${BTX_61_TYPES.map(t => \`<option value="\${t.id}" \${(item.type||'multiple_choice')===t.id?'selected':''}>\${t.id} (\${t.name})</option>\`).join('')}
                </select>
              </div>
              <div class="field"><label>Difficulty &amp; Marks</label>
                <div class="row">
                  <select style="flex:1" onchange="state.editingCourse.chapters[state.editingChapterIdx].quizzes[state.editingQuizIdx].questions[\${qi}].difficulty=this.value">
                    <option value="easy" \${item.difficulty==='easy'?'selected':''}>Easy</option>
                    <option value="medium" \${(!item.difficulty||item.difficulty==='medium')?'selected':''}>Medium</option>
                    <option value="hard" \${item.difficulty==='hard'?'selected':''}>Hard</option>
                  </select>
                  <input type="number" style="width:90px" value="\${Number(item.points||10)}" oninput="state.editingCourse.chapters[state.editingChapterIdx].quizzes[state.editingQuizIdx].questions[\${qi}].points=Number(this.value||10)" />
                </div>
              </div>
              <div class="field"><label>Question Text (EN)</label><textarea rows="2" oninput="setEdLoc(state.editingCourse.chapters[state.editingChapterIdx].quizzes[state.editingQuizIdx].questions[\${qi}],'questionText','en',this.value)">\${esc(typeof item.questionText==='object'?item.questionText.en:(item.questionText||item.question||''))}</textarea></div>
              <div class="field"><label>Question Text (MS)</label><textarea rows="2" oninput="setEdLoc(state.editingCourse.chapters[state.editingChapterIdx].quizzes[state.editingQuizIdx].questions[\${qi}],'questionText','ms',this.value)">\${esc(typeof item.questionText==='object'?item.questionText.ms:(item.questionText||item.question||''))}</textarea></div>
            </div>
            \${Array.isArray(item.options) ? \`<div class="field"><label>Options (select correct radio)</label>
              \${item.options.map((opt, oi) => \`<div class="row" style="margin-bottom:6px">
                <input type="radio" name="correct_\${qi}" \${item.correctIndex===oi?'checked':''} onchange="state.editingCourse.chapters[state.editingChapterIdx].quizzes[state.editingQuizIdx].questions[\${qi}].correctIndex=\${oi}" style="width:auto" />
                <input placeholder="EN" value="\${esc(typeof opt==='object'?opt.en:opt)}" oninput="const opts=state.editingCourse.chapters[state.editingChapterIdx].quizzes[state.editingQuizIdx].questions[\${qi}].options; if(typeof opts[\${oi}]!=='object')opts[\${oi}]={en:this.value,ms:this.value}; else opts[\${oi}].en=this.value" style="flex:1" />
                <input placeholder="MS" value="\${esc(typeof opt==='object'?opt.ms:opt)}" oninput="const opts=state.editingCourse.chapters[state.editingChapterIdx].quizzes[state.editingQuizIdx].questions[\${qi}].options; if(typeof opts[\${oi}]!=='object')opts[\${oi}]={en:this.value,ms:this.value}; else opts[\${oi}].ms=this.value" style="flex:1" />
              </div>\`).join('')}
            </div>\` : \`<div class="field"><label>Correct Answer</label><input value="\${esc(item.correctAnswer || '')}" oninput="state.editingCourse.chapters[state.editingChapterIdx].quizzes[state.editingQuizIdx].questions[\${qi}].correctAnswer=this.value" /></div>\`}
            <div class="grid-2">
              <div class="field">
                <div class="space-between"><label>Question Image</label><button type="button" class="btn btn-sm" style="min-height:24px;padding:2px 8px;font-size:11px" onclick="document.getElementById('qImgUp_\${qi}').click()">Upload Image</button></div>
                <input type="file" id="qImgUp_\${qi}" accept="image/*" class="hidden" onchange="uploadMediaToCourseField(this,'qImage',\${qi})" />
                <input value="\${esc(item.imageUrl || '')}" placeholder="Image URL or uploaded file" oninput="state.editingCourse.chapters[state.editingChapterIdx].quizzes[state.editingQuizIdx].questions[\${qi}].imageUrl=this.value" />
                \${item.imageUrl ? \`<img src="\${esc(item.imageUrl)}" alt="Question preview" style="max-height:110px;border-radius:8px;margin-top:6px;border:1px solid var(--border)" />\` : ''}
              </div>
              <div class="field">
                <div class="space-between"><label>Question Video</label><button type="button" class="btn btn-sm" style="min-height:24px;padding:2px 8px;font-size:11px" onclick="document.getElementById('qVidUp_\${qi}').click()">Upload Video</button></div>
                <input type="file" id="qVidUp_\${qi}" accept="video/*" class="hidden" onchange="uploadMediaToCourseField(this,'qVideo',\${qi})" />
                <input value="\${esc(item.videoUrl || '')}" placeholder="Video URL or uploaded file" oninput="state.editingCourse.chapters[state.editingChapterIdx].quizzes[state.editingQuizIdx].questions[\${qi}].videoUrl=this.value" />
                \${item.videoUrl ? \`<video controls src="\${esc(item.videoUrl)}" style="width:100%;max-height:110px;border-radius:8px;margin-top:6px;background:#000"></video>\` : ''}
              </div>
              <div class="field">
                <div class="space-between"><label>Question Audio</label><button type="button" class="btn btn-sm" style="min-height:24px;padding:2px 8px;font-size:11px" onclick="document.getElementById('qAudUp_\${qi}').click()">Upload Audio</button></div>
                <input type="file" id="qAudUp_\${qi}" accept="audio/*" class="hidden" onchange="uploadMediaToCourseField(this,'qAudio',\${qi})" />
                <input value="\${esc(item.audioUrl || '')}" placeholder="Audio URL or uploaded file" oninput="state.editingCourse.chapters[state.editingChapterIdx].quizzes[state.editingQuizIdx].questions[\${qi}].audioUrl=this.value" />
              </div>
              <div class="field"><label>Explanation (EN / MS)</label><input value="\${esc(loc(item.explanation || ''))}" oninput="setEdLoc(state.editingCourse.chapters[state.editingChapterIdx].quizzes[state.editingQuizIdx].questions[\${qi}],'explanation','en',this.value);setEdLoc(state.editingCourse.chapters[state.editingChapterIdx].quizzes[state.editingQuizIdx].questions[\${qi}],'explanation','ms',this.value)" /></div>
            </div>
          </div>\` : ''}
        </div>\`).join('')}
      </div>\` : ''}
    </div>\`;
  }

  function renderSharedQuizzes() {
    return \`<div class="card">
      <div class="space-between" style="margin-bottom:12px"><h2 class="h2" style="margin:0">Shared Quiz Links (\${state.shares.length})</h2><span class="mono muted" style="font-size:11.5px">\${esc(ORIGIN)}/quiz/&lt;shareId&gt;</span></div>
      <div class="table-wrap"><table class="data-table">
        <thead><tr><th>Title</th><th>Questions</th><th>Status</th><th>Share Link</th><th>Actions</th></tr></thead>
        <tbody>\${state.shares.map(s => \`<tr>
          <td><strong>\${esc(loc(s.title))}</strong></td><td>\${s.questionCount}</td>
          <td><span class="pill \${s.enabled!==false?'pill-success':'pill-error'}">\${s.enabled!==false?'Enabled':'Disabled'}</span></td>
          <td class="mono" style="font-size:11.5px">\${esc(s.shareUrl)}</td>
          <td><div class="row"><button class="btn btn-sm" onclick="showQrModal('\${esc(s.shareUrl)}')">QR &amp; Copy</button><button class="btn btn-sm" onclick="toggleShareEnabled('\${esc(s.shareId)}', \${s.enabled===false})">\${s.enabled===false?'Enable':'Disable'}</button></div></td>
        </tr>\`).join('') || '<tr><td colspan="5" class="muted">No shared links created yet.</td></tr>'}</tbody>
      </table></div>
    </div>\`;
  }

  function renderAnalytics() {
    const list = state.attempts;
    const total = list.length;
    const unique = new Set(list.map(a => a.learnerName || a.participantName)).size;
    const avg = total ? Math.round(list.reduce((s, a) => s + Number(a.percentage || 0), 0) / total) : 0;
    const pass = total ? Math.round((list.filter(a => Number(a.percentage || 0) >= 50).length / total) * 100) : 0;
    const pts = list.slice(0, 12).reverse().map((a, i, arr) => {
      const x = arr.length > 1 ? (i / (arr.length - 1)) * 560 + 20 : 300;
      const y = 110 - (Number(a.percentage || 0) * 0.9);
      return x + ',' + y;
    }).join(' ');

    return \`<div>
      <div class="grid-4" style="margin-bottom:16px">
        <div class="card"><div class="muted">Total Attempts</div><div class="h1">\${total}</div></div>
        <div class="card"><div class="muted">Average Score</div><div class="h1" style="color:var(--success)">\${avg}%</div></div>
        <div class="card"><div class="muted">Pass Rate</div><div class="h1" style="color:var(--amber)">\${pass}%</div></div>
        <div class="card"><div class="muted">Participants</div><div class="h1" style="color:var(--info)">\${unique}</div></div>
      </div>
      \${list.length > 1 ? \`<div class="card" style="margin-bottom:16px"><h2 class="h2">Score Trend</h2><svg viewBox="0 0 600 130" style="width:100%;height:130px"><defs><linearGradient id="cxArea" x1="0" y1="0" x2="0" y2="1"><stop offset="0%" stop-color="#F07862" stop-opacity="0.34"/><stop offset="100%" stop-color="#F07862" stop-opacity="0.0"/></linearGradient></defs><polygon fill="url(#cxArea)" points="20,120 \${pts} 580,120"/><polyline fill="none" stroke="var(--coral)" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round" points="\${pts}"/></svg></div>\` : ''}
      <div class="card-solid">
        <div class="space-between" style="margin-bottom:12px"><h2 class="h2" style="margin:0">Recent Attempts</h2><a class="btn btn-sm btn-primary" href="/api/learn/analytics/csv" target="_blank">Export CSV</a></div>
        <div class="table-wrap"><table class="data-table">
          <thead><tr><th>Learner</th><th>Quiz</th><th>Score</th><th>Percentage</th><th>Submitted</th></tr></thead>
          <tbody>\${list.map(a => \`<tr><td><strong>\${esc(a.learnerName || a.participantName)}</strong></td><td>\${esc(loc(a.quizTitle))}</td><td>\${a.score} / \${a.total}</td><td><span class="pill \${a.percentage>=70?'pill-success':'pill-warning'}">\${a.percentage}%</span></td><td class="muted">\${esc((a.submittedAt || '').slice(0, 16).replace('T', ' '))}</td></tr>\`).join('') || '<tr><td colspan="5" class="muted">No quiz attempts recorded yet.</td></tr>'}</tbody>
        </table></div>
      </div>
    </div>\`;
  }

  // Student Personal Self-Quiz Studio (Private Practice Only)
  function persistPersonalQuizzes() {
    localStorage.setItem('cx_personal_quizzes', JSON.stringify(state.personalQuizzes));
    state.progress.personalQuizzes = state.personalQuizzes;
    saveProgressLocal();
  }

  window.openNewPersonalQuiz = () => {
    state.editingPersonalQuiz = {
      id: 'pq_' + Date.now(),
      title: 'My Practice Quiz',
      subject: 'General',
      updatedAt: new Date().toISOString(),
      questions: [
        {
          id: 'pq_q1_' + Date.now(),
          type: 'multiple_choice',
          questionText: 'Write your first study question here...',
          options: ['Option A', 'Option B', 'Option C', 'Option D'],
          correctIndex: 0,
          explanation: '',
        },
      ],
    };
    render();
  };

  window.editPersonalQuiz = (id) => {
    const found = state.personalQuizzes.find(q => q.id === id);
    if (!found) return;
    state.editingPersonalQuiz = JSON.parse(JSON.stringify(found));
    render();
  };

  window.addPersonalQuestion = () => {
    if (!state.editingPersonalQuiz) return;
    state.editingPersonalQuiz.questions.push({
      id: 'pq_q_' + Date.now() + '_' + state.editingPersonalQuiz.questions.length,
      type: 'multiple_choice',
      questionText: 'New question...',
      options: ['Option A', 'Option B', 'Option C', 'Option D'],
      correctIndex: 0,
      explanation: '',
    });
    render();
  };

  window.deletePersonalQuestion = (idx) => {
    if (!state.editingPersonalQuiz) return;
    state.editingPersonalQuiz.questions.splice(idx, 1);
    render();
  };

  window.savePersonalQuiz = () => {
    const pq = state.editingPersonalQuiz;
    if (!pq || !pq.title.trim()) return showToast('Enter a quiz title first', 'error');
    if (!pq.questions.length) return showToast('Add at least 1 question', 'error');
    pq.updatedAt = new Date().toISOString();
    const idx = state.personalQuizzes.findIndex(x => x.id === pq.id);
    if (idx >= 0) state.personalQuizzes[idx] = pq;
    else state.personalQuizzes.unshift(pq);
    persistPersonalQuizzes();
    state.editingPersonalQuiz = null;
    showToast('Personal quiz saved', 'success');
    render();
  };

  window.deletePersonalQuiz = (id) => {
    if (!confirm('Delete this personal practice quiz?')) return;
    state.personalQuizzes = state.personalQuizzes.filter(x => x.id !== id);
    persistPersonalQuizzes();
    showToast('Personal quiz deleted');
    render();
  };

  window.playPersonalQuiz = (id) => {
    const pq = state.personalQuizzes.find(x => x.id === id);
    if (!pq || !pq.questions?.length) return showToast('No questions in this quiz', 'error');
    startQuiz(pq.questions, pq.title + ' (Self-Quiz)', 'personal_' + pq.id);
  };

  function renderPersonalQuizStudio() {
    if (state.editingPersonalQuiz) {
      const pq = state.editingPersonalQuiz;
      return \`<div class="card">
        <div class="space-between" style="margin-bottom:14px">
          <div class="row">
            <button class="btn btn-sm" onclick="state.editingPersonalQuiz=null;render()">Back</button>
            <h2 class="h2" style="margin:0">Self-Quiz Builder</h2>
            <span class="pill pill-muted">Private (Personal Only)</span>
          </div>
          <div class="row" style="flex-wrap:wrap">
            <button type="button" class="btn btn-sm" onclick="document.getElementById('pqBtxInput').click()">Load .btx / .zip</button>
            <button type="button" class="btn btn-sm" onclick="openPasteBtxJsonModal('personal')">Paste BTX JSON</button>
            <button type="button" class="btn btn-sm" onclick="openStoryboardBoard(&apos;personal&apos;)">Preview All Screens</button>
            <button class="btn btn-primary btn-sm" onclick="savePersonalQuiz()">Save My Quiz</button>
            <input type="file" id="pqBtxInput" accept=".btx,.zip,.json" class="hidden" onchange="loadBtxFileIntoPersonalQuiz(this.files)" />
          </div>
        </div>
        <div class="grid-2">
          <div class="field"><label>Quiz Title</label><input value="\${esc(pq.title)}" oninput="state.editingPersonalQuiz.title=this.value" /></div>
          <div class="field"><label>Subject / Topic</label><input value="\${esc(pq.subject)}" oninput="state.editingPersonalQuiz.subject=this.value" /></div>
        </div>
        <div class="space-between" style="margin:10px 0">
          <h3 class="h3" style="margin:0">Questions (\${pq.questions.length})</h3>
          <button class="btn btn-sm btn-primary" onclick="addPersonalQuestion()">+ Add Question</button>
        </div>
        \${pq.questions.map((q, qi) => \`<div class="q-editor-card">
          <div class="space-between" style="margin-bottom:8px">
            <span class="pill">Question \${qi + 1}</span>
            <button class="btn btn-sm btn-danger" onclick="deletePersonalQuestion(\${qi})">Remove</button>
          </div>
          <div class="field"><label>Question</label><textarea rows="2" oninput="state.editingPersonalQuiz.questions[\${qi}].questionText=this.value">\${esc(q.questionText)}</textarea></div>
          <div class="grid-2">
            <div class="field">
              <div class="space-between"><label>Image (URL or Upload)</label><button type="button" class="btn btn-sm" style="min-height:24px;padding:2px 8px;font-size:11px" onclick="document.getElementById('pqImg_\${qi}').click()">Upload Image</button></div>
              <input type="file" id="pqImg_\${qi}" accept="image/*" class="hidden" onchange="uploadPersonalMedia(this,\${qi},'image')" />
              <input value="\${esc(q.imageUrl || '')}" placeholder="Image URL..." oninput="state.editingPersonalQuiz.questions[\${qi}].imageUrl=this.value" />
              \${q.imageUrl ? \`<img src="\${esc(q.imageUrl)}" alt="Preview" style="max-height:100px;border-radius:8px;margin-top:6px;border:1px solid var(--border)" />\` : ''}
            </div>
            <div class="field">
              <div class="space-between"><label>Video (URL or Upload)</label><button type="button" class="btn btn-sm" style="min-height:24px;padding:2px 8px;font-size:11px" onclick="document.getElementById('pqVid_\${qi}').click()">Upload Video</button></div>
              <input type="file" id="pqVid_\${qi}" accept="video/*" class="hidden" onchange="uploadPersonalMedia(this,\${qi},'video')" />
              <input value="\${esc(q.videoUrl || '')}" placeholder="Video URL..." oninput="state.editingPersonalQuiz.questions[\${qi}].videoUrl=this.value" />
              \${q.videoUrl ? \`<video controls src="\${esc(q.videoUrl)}" style="width:100%;max-height:100px;border-radius:8px;margin-top:6px;background:#000"></video>\` : ''}
            </div>
          </div>
          <div class="field"><label>Answer Options (tick the correct answer)</label>
            \${(q.options || []).map((opt, oi) => \`<div class="row" style="margin-bottom:6px">
              <input type="radio" name="pq_corr_\${qi}" \${q.correctIndex===oi?'checked':''} onchange="state.editingPersonalQuiz.questions[\${qi}].correctIndex=\${oi}" style="width:auto" />
              <input value="\${esc(opt)}" oninput="state.editingPersonalQuiz.questions[\${qi}].options[\${oi}]=this.value" style="flex:1" />
            </div>\`).join('')}
          </div>
          <div class="field"><label>Study Note / Explanation (Optional)</label><input value="\${esc(q.explanation || '')}" oninput="state.editingPersonalQuiz.questions[\${qi}].explanation=this.value" placeholder="Why is this answer correct?" /></div>
        </div>\`).join('')}
      </div>\`;
    }

    return \`<div>
      <div class="ref-hero-card">
        <div>
          <div class="row" style="margin-bottom:6px">
            <span class="pill pill-info">Student Personal Studio</span>
            <span class="pill pill-muted">Private Practice Only</span>
          </div>
          <h2 class="h2" style="font-size:20px;margin-bottom:4px">My Quiz Studio</h2>
          <p class="muted" style="margin:0">Create your own study questions for self-revision. Only Verified Lecturers can publish courses to the public catalog.</p>
        </div>
        <button class="btn btn-primary" onclick="openNewPersonalQuiz()">+ New Self-Quiz</button>
      </div>

      \${state.personalQuizzes.length
        ? \`<div class="grid">\${state.personalQuizzes.map(pq => \`<div class="card">
            <div class="space-between" style="margin-bottom:8px">
              <span class="pill pill-muted">\${esc(pq.subject || 'Personal')}</span>
              <span class="dim">\${(pq.questions || []).length} Qs</span>
            </div>
            <h3 class="h3" style="font-size:15.5px;margin-bottom:12px">\${esc(pq.title)}</h3>
            <div class="row">
              <button class="btn btn-sm btn-primary" onclick="playPersonalQuiz(&apos;\${esc(pq.id)}&apos;)">Practise Now</button>
              <button class="btn btn-sm" onclick="editPersonalQuiz(&apos;\${esc(pq.id)}&apos;)">Edit</button>
              <button class="btn btn-sm btn-danger" onclick="deletePersonalQuiz(&apos;\${esc(pq.id)}&apos;)">Delete</button>
            </div>
          </div>\`).join('')}</div>\`
        : \`<div class="empty-state">
            <div class="empty-art">\${ICO.edit}</div>
            <h3 class="h2" style="margin-bottom:6px">No personal quizzes yet</h3>
            <p class="muted" style="max-width:440px;margin:0 0 16px">Build your own flashcards and multiple-choice questions to revise before exams. Your quizzes stay private to your account.</p>
            <button class="btn btn-primary" onclick="openNewPersonalQuiz()">Create Your First Self-Quiz</button>
          </div>\`}
    </div>\`;
  }

  window.submitRoleRequest = async (btn) => {
    if (!currentUser) return openAuthModal();
    const requestedRole = document.getElementById('reqRoleSelect')?.value || 'instructor';
    const fullName = document.getElementById('reqFullName')?.value.trim() || '';
    const institution = document.getElementById('reqInstitution')?.value.trim() || '';
    const idNumber = document.getElementById('reqIdNumber')?.value.trim() || '';
    const note = document.getElementById('reqNote')?.value.trim() || '';
    if (!fullName || !institution) return showToast('Enter your full name and institution', 'error');
    setBtnLoading(btn, true, 'Submitting...');
    try {
      const res = await apiFetch('/api/learn/role-request', {
        method: 'POST',
        body: JSON.stringify({ requestedRole, fullName, institution, idNumber, note }),
      });
      if (!res.ok) return showToast(res.error || 'Failed to submit request', 'error');
      state.myRoleRequest = res.request;
      showToast('Verification request sent to Admin', 'success');
      render();
    } finally {
      setBtnLoading(btn, false);
    }
  };

  window.reviewRoleRequest = async (requestId, action, btn) => {
    setBtnLoading(btn, true, action === 'approve' ? 'Approving...' : 'Rejecting...');
    try {
      const res = await apiFetch('/api/learn/role-requests/review', {
        method: 'POST',
        body: JSON.stringify({ requestId, action }),
      });
      if (!res.ok) return showToast(res.error || 'Action failed', 'error');
      showToast('Request ' + action + 'd', 'success');
      await loadAllData();
      render();
    } finally {
      setBtnLoading(btn, false);
    }
  };

  function renderUsers() {
    const pendingCount = state.roleRequests.filter(r => r.status === 'pending').length;
    return \`<div style="display:flex;flex-direction:column;gap:18px">
      <div class="card">
        <div class="space-between" style="margin-bottom:12px">
          <div>
            <h2 class="h2" style="margin:0">Account Classification &amp; Lecturer Verification Requests</h2>
            <div class="dim">Approve lecturers to grant a Verified Lecturer badge and public publishing access</div>
          </div>
          <span class="pill \${pendingCount ? 'pill-warning' : 'pill-success'}">\${pendingCount} Pending</span>
        </div>
        <div class="table-wrap"><table class="data-table">
          <thead><tr><th>Applicant</th><th>Requested Role</th><th>Institution &amp; ID</th><th>Note</th><th>Status</th><th>Action</th></tr></thead>
          <tbody>\${state.roleRequests.map(r => \`<tr>
            <td><strong>\${esc(r.fullName)}</strong><div class="dim">\${esc(r.email || r.uid)}</div></td>
            <td><span class="pill \${r.requestedRole==='instructor'?'pill-info':'pill-muted'}">\${r.requestedRole==='instructor'?'Verified Lecturer':'Verified Student'}</span></td>
            <td>\${esc(r.institution)}<div class="dim mono">\${esc(r.idNumber || '-')}</div></td>
            <td class="muted">\${esc(r.note || '-')}</td>
            <td><span class="pill \${r.status==='approved'?'pill-success':r.status==='rejected'?'pill-error':'pill-warning'}">\${esc(r.status)}</span></td>
            <td>\${r.status==='pending' ? \`<div class="row"><button class="btn btn-sm btn-success" onclick="reviewRoleRequest(&apos;\${esc(r.id)}&apos;,&apos;approve&apos;,this)">Approve</button><button class="btn btn-sm btn-danger" onclick="reviewRoleRequest(&apos;\${esc(r.id)}&apos;,&apos;reject&apos;,this)">Reject</button></div>\` : '<span class="dim">Reviewed</span>'}</td>
          </tr>\`).join('') || '<tr><td colspan="6" class="muted">No verification requests yet.</td></tr>'}</tbody>
        </table></div>
      </div>

      <div class="card">
        <h2 class="h2">All Registered Accounts (\${state.users.length})</h2>
        <div class="table-wrap"><table class="data-table">
          <thead><tr><th>User ID</th><th>Email</th><th>Role &amp; Status</th><th>Change Role</th><th>Account</th></tr></thead>
          <tbody>\${state.users.map(u => \`<tr><td class="mono" style="font-size:12px">\${esc(u.uid)}</td><td>\${esc(u.email || '-')}</td><td><span class="pill \${u.accountStatus==='suspended'?'pill-error':u.verified?'pill-success':''}">\${esc(u.role)}\${u.verified?' (Verified)':''}\${u.accountStatus==='suspended'?' [Suspended]':''}</span></td><td><select onchange="updateUserRole(&apos;\${esc(u.uid)}&apos;, this.value)" style="padding:5px 8px;border-radius:8px;background:var(--surface-solid);color:var(--text);border:1px solid var(--border)"><option value="student" \${u.role==='student'?'selected':''}>student</option><option value="instructor" \${u.role==='instructor'?'selected':''}>lecturer (instructor)</option><option value="admin" \${u.role==='admin'?'selected':''}>admin</option></select></td><td><button class="btn btn-sm \${u.accountStatus==='suspended'?'btn-success':'btn-danger'}" onclick="toggleUserStatus(&apos;\${esc(u.uid)}&apos;,&apos;\${esc(u.accountStatus||'active')}&apos;)">\${u.accountStatus==='suspended'?'Restore':'Suspend'}</button></td></tr>\`).join('') || '<tr><td colspan="5" class="muted">No users registered yet.</td></tr>'}</tbody>
        </table></div>
      </div>
    </div>\`;
  }
  window.updateUserRole = async (uid, role) => { const res = await apiFetch('/api/learn/users/role', { method: 'POST', body: JSON.stringify({ uid, role }) }); if (res.ok) { showToast('Updated role', 'success'); await loadAllData(); render(); } else showToast(res.error || 'Failed', 'error'); };

  function renderStorage() {
    return \`<div class="card"><h2 class="h2">Storage Management (CloudeX Cloud)</h2><div class="table-wrap"><table class="data-table"><thead><tr><th>Folder</th><th>Files</th><th>Size</th></tr></thead><tbody>\${state.storageBuckets.map(b => \`<tr><td class="mono">\${esc(b.folder)}</td><td>\${b.files}</td><td>\${formatBytes(b.bytes)}</td></tr>\`).join('') || '<tr><td colspan="3" class="muted">No telemetry available.</td></tr>'}</tbody></table></div></div>\`;
  }

  function renderProgressOrProfile() {
    if (state.tab === 'progress') {
      return \`<div><div class="grid-4" style="margin-bottom:16px"><div class="card"><div class="muted">Total XP</div><div class="h1" style="color:var(--sky)">\${state.progress.xp}</div></div><div class="card"><div class="muted">Streak</div><div class="h1" style="color:var(--orange)">\${state.progress.streak} Days</div></div><div class="card"><div class="muted">Attempts</div><div class="h1">\${state.attempts.length}</div></div><div class="card"><div class="muted">Mistakes</div><div class="h1" style="color:var(--error)">\${state.progress.mistakes.length}</div></div></div>\${renderAnalytics()}</div>\`;
    }
    const roleLabel = state.role === 'admin' ? 'Admin (Verified)' : state.role === 'instructor' ? (state.verified ? 'Verified Lecturer' : 'Lecturer') : state.role === 'student' ? (state.verified ? 'Verified Student' : 'Student') : 'Guest';
    const myReq = state.myRoleRequest;
    return \`<div class="grid-2">
      <div class="card">
        <div class="space-between" style="margin-bottom:10px">
          <h2 class="h2" style="margin:0">\${state.tab === 'settings' ? 'Platform Settings' : 'My Account'}</h2>
          <span class="pill \${state.verified ? 'pill-info' : 'pill-muted'}">\${esc(roleLabel)}</span>
        </div>
        <p class="muted">Account: <strong>\${currentUser ? esc(currentUser.email || currentUser.phoneNumber || currentUser.uid) : 'Guest'}</strong></p>
        \${state.institution ? \`<p class="dim">Institution: \${esc(state.institution)}</p>\` : ''}
        <div class="row" style="margin-top:14px">
          <button class="btn" onclick="toggleLang()">Language: \${state.lang.toUpperCase()}</button>
          <button class="btn" onclick="toggleTheme()">Theme: \${state.theme}</button>
          <button class="btn" onclick="setTextScale(state.textScale==='default'?'large':state.textScale==='large'?'small':'default')">Text Size: \${esc(state.textScale)}</button>
          <button class="btn btn-primary" onclick="openAuthModal()">Account &amp; Security</button>
        </div>
      </div>

      <div class="card">
        <h2 class="h2" style="margin-bottom:4px">Request Student / Lecturer Verification</h2>
        <p class="muted" style="margin:0 0 14px">Verified Lecturers receive a Verified Account badge and permission to publish public courses &amp; quizzes. Requests are reviewed directly by the CloudeX Admin.</p>
        \${myReq ? \`<div class="alert-box \${myReq.status==='approved'?'alert-success':myReq.status==='rejected'?'alert-error':''}" style="background:var(--surface-elevated);border-color:var(--border)">
          <strong>Latest Request (\${esc(myReq.requestedRole === 'instructor' ? 'Verified Lecturer' : 'Verified Student')}):</strong> \${esc(myReq.status.toUpperCase())} - \${esc(myReq.institution)}
        </div>\` : ''}
        \${!currentUser
          ? '<button class="btn btn-primary" onclick="openAuthModal()">Sign In to Request Verification</button>'
          : \`<div>
              <div class="field"><label>Account Type</label>
                <select id="reqRoleSelect">
                  <option value="instructor">Lecturer (Can publish public courses + Verified Badge)</option>
                  <option value="student">Student (Verified Student account)</option>
                </select>
              </div>
              <div class="grid-2">
                <div class="field"><label>Full Name</label><input id="reqFullName" placeholder="e.g. Dr. Ahmad / Nurul Iman" value="\${esc(currentUser.displayName || '')}" /></div>
                <div class="field"><label>University / College / School</label><input id="reqInstitution" placeholder="e.g. UTM / Politeknik" /></div>
              </div>
              <div class="field"><label>Staff / Student ID (Optional)</label><input id="reqIdNumber" placeholder="e.g. LEC-2041 or STU-1092" /></div>
              <div class="field"><label>Note to Admin</label><textarea id="reqNote" rows="2" placeholder="Briefly describe the subject you teach or study..."></textarea></div>
              <button class="btn btn-primary" onclick="submitRoleRequest(this)">Submit Request to Admin</button>
            </div>\`}
      </div>
    </div>\`;
  }

  // Chapter Reorder / Duplicate / Delete + Course Version History
  window.moveEditorChapter = (dir) => {
    const chs = state.editingCourse?.chapters;
    if (!chs) return;
    const i = state.editingChapterIdx;
    const j = i + dir;
    if (j < 0 || j >= chs.length) return;
    [chs[i], chs[j]] = [chs[j], chs[i]];
    chs.forEach((c, idx) => { c.number = idx + 1; });
    state.editingChapterIdx = j;
    render();
  };

  window.duplicateEditorChapter = () => {
    const chs = state.editingCourse?.chapters;
    if (!chs || !chs[state.editingChapterIdx]) return;
    const copy = JSON.parse(JSON.stringify(chs[state.editingChapterIdx]));
    copy.id = 'ch_' + Date.now();
    copy.number = chs.length + 1;
    chs.push(copy);
    state.editingChapterIdx = chs.length - 1;
    showToast('Chapter duplicated', 'success');
    render();
  };

  window.deleteEditorChapter = () => {
    const chs = state.editingCourse?.chapters;
    if (!chs || chs.length <= 1) return;
    if (!confirm('Delete this chapter?')) return;
    chs.splice(state.editingChapterIdx, 1);
    chs.forEach((c, idx) => { c.number = idx + 1; });
    state.editingChapterIdx = Math.max(0, state.editingChapterIdx - 1);
    render();
  };

  window.openCourseVersions = async (courseId) => {
    const res = await apiFetch('/api/learn/course/versions?id=' + encodeURIComponent(courseId));
    const versions = res.versions || [];
    document.getElementById('genericModalBody').innerHTML = \`
      <div class="space-between" style="margin-bottom:12px">
        <h2 class="h2" style="margin:0">Course Version History</h2>
        <button class="btn btn-sm" onclick="closeGenericModal()">Close</button>
      </div>
      \${versions.length
        ? \`<div class="table-wrap"><table class="data-table"><thead><tr><th>Version</th><th>Editor</th><th>Note</th><th>Saved</th><th>Action</th></tr></thead><tbody>\${versions.map(v => \`<tr>
            <td class="mono">\${esc(v.versionNumber)}</td>
            <td class="dim">\${esc(v.editor)}</td>
            <td>\${esc(v.changeNote)}</td>
            <td class="dim">\${esc((v.timestamp || '').slice(0, 16).replace('T', ' '))}</td>
            <td><button class="btn btn-sm btn-primary" onclick="restoreCourseVersion(&apos;\${esc(courseId)}&apos;,&apos;\${esc(v.versionId)}&apos;,this)">Restore</button></td>
          </tr>\`).join('')}</tbody></table></div>\`
        : '<div class="muted">No previous snapshots yet. Snapshots are created automatically whenever a course is edited.</div>'}\`;
    document.getElementById('genericModal').classList.remove('hidden');
  };

  window.restoreCourseVersion = async (courseId, versionId, btn) => {
    if (!confirm('Restore this previous version of the course?')) return;
    setBtnLoading(btn, true, 'Restoring...');
    try {
      const res = await apiFetch('/api/learn/course/restore', { method: 'POST', body: JSON.stringify({ courseId, versionId }) });
      if (!res.ok) return showToast(res.error || 'Restore failed', 'error');
      closeGenericModal();
      await loadAllData();
      showToast('Course version restored', 'success');
      render();
    } finally { setBtnLoading(btn, false); }
  };

  // Centralized Question Bank (Reusable + 61-Type Demo Lab)
  window.saveQuestionBankItem = async (btn) => {
    const text = document.getElementById('qbText')?.value.trim() || '';
    if (!text) return showToast('Enter question text', 'error');
    const type = document.getElementById('qbType')?.value || 'multiple_choice';
    const subject = document.getElementById('qbSubject')?.value.trim() || 'General';
    const courseCode = document.getElementById('qbCode')?.value.trim() || '';
    const difficulty = document.getElementById('qbDiff')?.value || 'medium';
    const marks = Number(document.getElementById('qbMarks')?.value || 10);
    const optsRaw = document.getElementById('qbOpts')?.value || '';
    const options = optsRaw.split('\\n').map(s => s.trim()).filter(Boolean).map(s => ({ en: s, ms: s }));
    const correctIndex = Number(document.getElementById('qbCorrectIdx')?.value || 0);
    const explanation = document.getElementById('qbExp')?.value.trim() || '';
    setBtnLoading(btn, true, 'Saving...');
    try {
      const res = await apiFetch('/api/learn/question-bank', {
        method: 'POST',
        body: JSON.stringify({ type, subject, courseCode, difficulty, marks, questionText: { en: text, ms: text }, options, correctIndex, explanation: { en: explanation, ms: explanation } }),
      });
      if (!res.ok) return showToast(res.error || 'Save failed', 'error');
      await loadAllData();
      showToast('Added to Question Bank', 'success');
      render();
    } finally { setBtnLoading(btn, false); }
  };

  window.deleteQuestionBankItem = async (id) => {
    if (!confirm('Delete this Question Bank item?')) return;
    await apiFetch('/api/learn/question-bank?id=' + encodeURIComponent(id), { method: 'DELETE' });
    await loadAllData();
    showToast('Question removed');
    render();
  };

  function renderQuestionBankHub() {
    return \`<div>
      <div class="tabs">
        <button class="tab-pill \${state.qbSubtab==='bank'?'active':''}" onclick="state.qbSubtab='bank';render()">Centralized Question Bank (\${state.questionBank.length})</button>
        <button class="tab-pill \${state.qbSubtab==='demolab'?'active':''}" onclick="state.qbSubtab='demolab';render()">61 BTX Types Lab &amp; Pseudocode</button>
      </div>
      \${state.qbSubtab === 'demolab' ? renderQuizDemoLab() : \`<div class="split-layout">
        <div class="card">
          <h2 class="h2">Reusable Questions (\${state.questionBank.length})</h2>
          <div class="table-wrap"><table class="data-table">
            <thead><tr><th>Question</th><th>Type</th><th>Subject</th><th>Difficulty</th><th>Rev</th><th>Actions</th></tr></thead>
            <tbody>\${state.questionBank.map(q => \`<tr>
              <td><strong>\${esc(loc(q.questionText).slice(0, 68))}</strong></td>
              <td class="mono">\${esc(q.type)}</td>
              <td>\${esc(q.courseCode || q.subject)}</td>
              <td><span class="pill pill-muted">\${esc(q.difficulty)}</span></td>
              <td class="mono">v\${q.revision || 1}</td>
              <td><div class="row"><button class="btn btn-sm" onclick='startQuiz([\${JSON.stringify(q)}], "Question Preview", "qb_preview")'>Preview</button><button class="btn btn-sm btn-danger" onclick="deleteQuestionBankItem(&apos;\${esc(q.id)}&apos;)">Delete</button></div></td>
            </tr>\`).join('') || '<tr><td colspan="6" class="muted">No questions in Question Bank yet. Create one on the right.</td></tr>'}</tbody>
          </table></div>
        </div>
        <div class="card">
          <h2 class="h2">Add to Question Bank</h2>
          <div class="field"><label>Canonical BTX Type (61 Types)</label><select id="qbType">\${BTX_61_TYPES.map(t => \`<option value="\${t.id}">\${t.id} (\${t.name})</option>\`).join('')}</select></div>
          <div class="grid-2">
            <div class="field"><label>Subject</label><input id="qbSubject" placeholder="e.g. Engineering" /></div>
            <div class="field"><label>Course Code</label><input id="qbCode" placeholder="e.g. EE101" /></div>
          </div>
          <div class="grid-2">
            <div class="field"><label>Difficulty</label><select id="qbDiff"><option value="easy">Easy</option><option value="medium" selected>Medium</option><option value="hard">Hard</option></select></div>
            <div class="field"><label>Marks</label><input id="qbMarks" type="number" value="10" /></div>
          </div>
          <div class="field"><label>Question Text</label><textarea id="qbText" rows="2" placeholder="Write reusable question..."></textarea></div>
          <div class="field"><label>Options (1 per line)</label><textarea id="qbOpts" rows="3" placeholder="Option A&#10;Option B&#10;Option C&#10;Option D"></textarea></div>
          <div class="field"><label>Correct Option Index (0 = first)</label><input id="qbCorrectIdx" type="number" value="0" /></div>
          <div class="field"><label>Explanation</label><input id="qbExp" placeholder="Optional explanation..." /></div>
          <button class="btn btn-primary" style="width:100%" onclick="saveQuestionBankItem(this)">Save to Question Bank</button>
        </div>
      </div>\`}
    </div>\`;
  }

  // Quiz Assignment System
  window.createAssignmentAction = async (btn) => {
    const title = document.getElementById('asgTitle')?.value.trim() || '';
    const courseId = document.getElementById('asgCourse')?.value || '';
    const dueAt = document.getElementById('asgDue')?.value || '';
    const timeLimitMinutes = Number(document.getElementById('asgTime')?.value || 15);
    const attemptLimit = Number(document.getElementById('asgAttempts')?.value || 1);
    const status = document.getElementById('asgStatus')?.value || 'open';
    if (!title) return showToast('Enter assignment title', 'error');
    const courseObj = state.courses.find(c => c.id === courseId);
    let questions = [];
    if (courseId) {
      const full = await apiFetch('/api/learn/course?id=' + encodeURIComponent(courseId)).catch(() => null);
      questions = (full?.course?.chapters || []).flatMap(ch => [...(ch.quizzes || []), ...(ch.practiceExercises || [])].flatMap(q => q.questions || [])).slice(0, 15);
    }
    if (!questions.length && state.questionBank.length) questions = state.questionBank.slice(0, 10);
    setBtnLoading(btn, true, 'Publishing...');
    try {
      const res = await apiFetch('/api/learn/assignments', {
        method: 'POST',
        body: JSON.stringify({
          title, courseId, courseTitle: courseObj ? loc(courseObj.title) : 'General',
          questions, dueAt: dueAt || null, timeLimitMinutes, attemptLimit, status,
        }),
      });
      if (!res.ok) return showToast(res.error || 'Failed to save assignment', 'error');
      await loadAllData();
      showToast('Assignment published', 'success');
      render();
    } finally { setBtnLoading(btn, false); }
  };

  window.deleteAssignmentAction = async (id) => {
    if (!confirm('Delete this assignment?')) return;
    await apiFetch('/api/learn/assignments?id=' + encodeURIComponent(id), { method: 'DELETE' });
    await loadAllData();
    showToast('Assignment deleted');
    render();
  };

  window.startAssignmentQuiz = (id) => {
    const asg = state.assignments.find(a => a.id === id);
    if (!asg) return;
    if (!asg.questions || !asg.questions.length) return showToast('This assignment has no questions attached yet.', 'error');
    startQuiz(asg.questions, asg.title, asg.courseId || 'assignment', null, { timeLimitMinutes: asg.timeLimitMinutes || 0, assessmentType: 'assignment' });
  };

  function renderAssignmentsHub() {
    const canManage = state.role === 'instructor' || state.role === 'admin';
    return \`<div class="\${canManage ? 'split-layout' : ''}">
      <div class="card">
        <div class="space-between" style="margin-bottom:12px">
          <h2 class="h2" style="margin:0">\${canManage ? 'Managed Quiz Assignments' : 'My Quiz Assignments'} (\${state.assignments.length})</h2>
        </div>
        \${state.assignments.length
          ? \`<div class="table-wrap"><table class="data-table">
              <thead><tr><th>Assignment</th><th>Course</th><th>Due Date</th><th>Limit</th><th>Status</th><th>Action</th></tr></thead>
              <tbody>\${state.assignments.map(a => \`<tr>
                <td><strong>\${esc(a.title)}</strong><div class="dim">\${(a.questions||[]).length} Qs &bull; \${esc(a.lecturerName || 'Lecturer')}</div></td>
                <td>\${esc(a.courseTitle || 'General')}</td>
                <td class="mono dim">\${a.dueAt ? esc(a.dueAt.slice(0, 10)) : 'No deadline'}</td>
                <td>\${a.timeLimitMinutes ? a.timeLimitMinutes + 'm' : 'Untimed'} / \${a.attemptLimit || 1}x</td>
                <td><span class="pill \${a.status==='open'||a.status==='published'?'pill-success':'pill-muted'}">\${esc(a.status)}</span></td>
                <td><div class="row"><button class="btn btn-sm btn-primary" onclick="startAssignmentQuiz(&apos;\${esc(a.id)}&apos;)">Start</button>\${canManage ? \`<button class="btn btn-sm btn-danger" onclick="deleteAssignmentAction(&apos;\${esc(a.id)}&apos;)">Delete</button>\` : ''}</div></td>
              </tr>\`).join('')}</tbody>
            </table></div>\`
          : '<div class="empty-state"><div class="empty-art">' + ICO.clip + '</div><h3 class="h2">No assignments yet</h3><p class="muted">Published quiz assignments from Verified Lecturers will appear here with deadlines and attempt limits.</p></div>'}
      </div>
      \${canManage ? \`<div class="card">
        <h2 class="h2">Create Quiz Assignment</h2>
        <div class="field"><label>Assignment Title</label><input id="asgTitle" placeholder="e.g. Week 6 Circuit Assessment" /></div>
        <div class="field"><label>Linked Course (pulls questions)</label><select id="asgCourse"><option value="">Use Question Bank</option>\${state.courses.map(c => \`<option value="\${esc(c.id)}">\${esc(c.courseCode || c.code)} - \${esc(loc(c.title))}</option>\`).join('')}</select></div>
        <div class="field"><label>Closing Date</label><input id="asgDue" type="date" /></div>
        <div class="grid-2">
          <div class="field"><label>Time Limit (min)</label><input id="asgTime" type="number" value="20" /></div>
          <div class="field"><label>Attempt Limit</label><input id="asgAttempts" type="number" value="1" /></div>
        </div>
        <div class="field"><label>Status</label><select id="asgStatus"><option value="open">Open / Published</option><option value="scheduled">Scheduled</option><option value="draft">Draft</option><option value="closed">Closed</option></select></div>
        <button class="btn btn-primary" style="width:100%" onclick="createAssignmentAction(this)">Publish Assignment</button>
      </div>\` : ''}
    </div>\`;
  }

  // Centralized Media Library
  window.addMediaLibraryAsset = async (btn) => {
    const name = document.getElementById('medName')?.value.trim() || '';
    const mediaType = document.getElementById('medType')?.value || 'image';
    const category = document.getElementById('medCat')?.value.trim() || 'General';
    const url = document.getElementById('medUrl')?.value.trim() || '';
    if (!name || !url) return showToast('Enter media name and URL', 'error');
    setBtnLoading(btn, true, 'Saving...');
    try {
      const res = await apiFetch('/api/learn/media', { method: 'POST', body: JSON.stringify({ name, mediaType, category, url }) });
      if (!res.ok) return showToast(res.error || 'Failed to save media', 'error');
      await loadAllData();
      showToast('Saved to Media Library', 'success');
      render();
    } finally { setBtnLoading(btn, false); }
  };

  window.deleteMediaAsset = async (id) => {
    if (!confirm('Delete this media asset?')) return;
    await apiFetch('/api/learn/media?id=' + encodeURIComponent(id), { method: 'DELETE' });
    await loadAllData();
    showToast('Media deleted');
    render();
  };

  function renderMediaLibrary() {
    return \`<div class="split-layout">
      <div class="card">
        <h2 class="h2">Media Library (\${state.mediaLibrary.length})</h2>
        \${state.mediaLibrary.length
          ? \`<div class="grid">\${state.mediaLibrary.map(m => \`<div class="card-elevated">
              <div class="space-between" style="margin-bottom:8px"><span class="pill pill-info">\${esc(m.mediaType)}</span><span class="dim">\${esc(m.category)}</span></div>
              \${m.mediaType === 'image' ? \`<img src="\${esc(m.url)}" alt="\${esc(m.name)}" style="width:100%;height:110px;object-fit:cover;border-radius:8px;margin-bottom:8px" />\` : ''}
              <strong style="font-size:13.5px">\${esc(m.name)}</strong>
              <div class="row" style="margin-top:10px">
                <button class="btn btn-sm" onclick="navigator.clipboard?.writeText(&apos;\${esc(m.url)}&apos;);showToast('URL copied','success')">Copy URL</button>
                <button class="btn btn-sm btn-danger" onclick="deleteMediaAsset(&apos;\${esc(m.id)}&apos;)">Delete</button>
              </div>
            </div>\`).join('')}</div>\`
          : '<div class="empty-state"><div class="empty-art">' + ICO.image + '</div><h3 class="h2">Media Library is empty</h3><p class="muted">Register reusable image, video, audio, or diagram URLs to insert across chapters and quizzes.</p></div>'}
      </div>
      <div class="card">
        <h2 class="h2">Add Media Asset</h2>
        <div class="field"><label>Asset Name</label><input id="medName" placeholder="e.g. Ohms Law Diagram" /></div>
        <div class="field"><label>Media Type</label><select id="medType"><option value="image">Image</option><option value="video">Video</option><option value="audio">Audio</option><option value="diagram">Diagram</option><option value="document">Document</option></select></div>
        <div class="field"><label>Category</label><input id="medCat" placeholder="e.g. Engineering" /></div>
        <div class="field"><label>Media URL</label><input id="medUrl" placeholder="https://..." /></div>
        <button class="btn btn-primary" style="width:100%" onclick="addMediaLibraryAsset(this)">Save Asset</button>
      </div>
    </div>\`;
  }

  // Notification Centre
  window.markAllNotifsRead = () => {
    state.readNotifIds = state.notifications.map(n => n.id);
    localStorage.setItem('cx_read_notifs', JSON.stringify(state.readNotifIds));
    showToast('All notifications marked as read');
    render();
  };

  function renderNotifications() {
    return \`<div class="card" style="max-width:820px">
      <div class="space-between" style="margin-bottom:14px">
        <h2 class="h2" style="margin:0">Notification Centre (\${state.notifications.length})</h2>
        <button class="btn btn-sm" onclick="markAllNotifsRead()">Mark All as Read</button>
      </div>
      \${state.notifications.length
        ? \`<div style="display:flex;flex-direction:column;gap:10px">\${state.notifications.map(n => {
            const isRead = state.readNotifIds.includes(n.id);
            return \`<div class="card-elevated space-between" style="border-color:\${isRead ? 'var(--border-subtle)' : 'var(--lavender)'}">
              <div>
                <div class="row" style="margin-bottom:4px"><strong>\${esc(n.title)}</strong>\${!isRead ? '<span class="pill pill-info">New</span>' : ''}<span class="dim">\${esc((n.createdAt || '').slice(0, 16).replace('T', ' '))}</span></div>
                <div class="muted">\${esc(n.message)}</div>
              </div>
              <button class="btn btn-sm" onclick="nav(&apos;\${esc(n.linkTab || 'dashboard')}&apos;)">Open</button>
            </div>\`;
          }).join('')}</div>\`
        : '<div class="muted">No notifications yet. Real events such as published courses, assignments, and verification updates will appear here.</div>'}
    </div>\`;
  }

  // Admin: Audit Logs & System Health
  function renderAuditAndHealth() {
    const h = state.systemHealth;
    return \`<div style="display:flex;flex-direction:column;gap:18px">
      \${h ? \`<div class="grid-4">
        <div class="card"><div class="dim">Platform Status</div><div class="h2" style="color:var(--green);margin-top:4px">\${esc(h.status.toUpperCase())}</div><div class="dim">\${esc(h.runtime)}</div></div>
        <div class="card"><div class="dim">Users / Verified Lecturers</div><div class="h1 num">\${h.totalUsers} <span class="dim">/ \${h.verifiedLecturers}</span></div><div class="dim">\${h.pendingVerifications} pending verification</div></div>
        <div class="card"><div class="dim">Courses / Assignments</div><div class="h1 num">\${h.publishedCourses} <span class="dim">/ \${h.assignmentCount}</span></div><div class="dim">\${h.draftCourses} drafts</div></div>
        <div class="card"><div class="dim">Question Bank / Attempts</div><div class="h1 num">\${h.questionBankCount} <span class="dim">/ \${h.totalAttempts}</span></div><div class="dim">\${h.mediaCount} media assets</div></div>
      </div>\` : ''}
      <div class="card">
        <h2 class="h2">Administrative Audit Trail (\${state.auditLogs.length})</h2>
        <div class="table-wrap"><table class="data-table">
          <thead><tr><th>Timestamp</th><th>Event</th><th>Actor</th><th>Target</th><th>Result</th><th>Detail</th></tr></thead>
          <tbody>\${state.auditLogs.map(l => \`<tr>
            <td class="mono dim">\${esc((l.timestamp || '').slice(0, 19).replace('T', ' '))}</td>
            <td><span class="pill pill-muted mono">\${esc(l.eventType)}</span></td>
            <td>\${esc(l.actor)}</td>
            <td class="mono">\${esc(l.target)}</td>
            <td><span class="pill \${l.result==='success'?'pill-success':'pill-error'}">\${esc(l.result)}</span></td>
            <td class="muted">\${esc(l.detail || '-')}</td>
          </tr>\`).join('') || '<tr><td colspan="6" class="muted">No audit events recorded yet.</td></tr>'}</tbody>
        </table></div>
      </div>
    </div>\`;
  }

  window.toggleUserStatus = async (uid, currentStatus) => {
    const next = currentStatus === 'suspended' ? 'active' : 'suspended';
    if (!confirm('Set this user account to ' + next + '?')) return;
    const res = await apiFetch('/api/learn/users/status', { method: 'POST', body: JSON.stringify({ uid, status: next }) });
    if (res.ok) { showToast('Account ' + next, 'success'); await loadAllData(); render(); }
    else showToast(res.error || 'Failed', 'error');
  };

  window.setTextScale = (val) => {
    state.textScale = val;
    localStorage.setItem('cx_text_scale', val);
    document.documentElement.style.fontSize = val === 'large' ? '112%' : val === 'small' ? '92%' : '100%';
    showToast('Text size: ' + val);
    render();
  };

  // Interactive Lesson Blocks Builder Helpers
  window.addLessonBlock = () => {
    const ch = state.editingCourse?.chapters?.[state.editingChapterIdx];
    if (!ch) return;
    const type = document.getElementById('newLessonBlockType')?.value || 'text';
    ch.lessonBlocks = Array.isArray(ch.lessonBlocks) ? ch.lessonBlocks : [];
    ch.lessonBlocks.push({
      id: 'blk_' + Date.now(),
      type,
      title: type === 'formula' ? 'Key Formula' : type === 'worked_example' ? 'Worked Example' : type === 'flashcard' ? 'Question / Term' : type === 'summary' ? 'Key Takeaways' : '',
      content: type === 'formula' ? 'V = I \\\\cdot R' : '',
    });
    render();
  };
  window.moveLessonBlock = (idx, dir) => {
    const blks = state.editingCourse?.chapters?.[state.editingChapterIdx]?.lessonBlocks;
    if (!blks) return;
    const j = idx + dir;
    if (j < 0 || j >= blks.length) return;
    [blks[idx], blks[j]] = [blks[j], blks[idx]];
    render();
  };
  window.deleteLessonBlock = (idx) => {
    const blks = state.editingCourse?.chapters?.[state.editingChapterIdx]?.lessonBlocks;
    if (!blks) return;
    blks.splice(idx, 1);
    render();
  };

  // Interactive Classroom & Live Polling Engine
  let classroomPollTimer = null;
  function stopClassroomPolling() {
    if (classroomPollTimer) { clearInterval(classroomPollTimer); classroomPollTimer = null; }
  }
  function startClassroomPolling(code) {
    stopClassroomPolling();
    classroomPollTimer = setInterval(async () => {
      if (state.tab !== 'classroom' || !state.activeClassroom || state.activeClassroom.code !== code) {
        stopClassroomPolling();
        return;
      }
      const res = await apiFetch('/api/learn/classroom?code=' + encodeURIComponent(code)).catch(() => null);
      if (res?.ok && res.session) {
        state.activeClassroom = res.session;
        render();
      }
    }, 4500);
  }

  window.createLiveClassroom = async (btn) => {
    const title = document.getElementById('clsTitle')?.value.trim() || '';
    const courseId = document.getElementById('clsCourse')?.value || '';
    const allowGuest = Boolean(document.getElementById('clsGuest')?.checked);
    if (!title) return showToast('Enter a session title', 'error');
    const cObj = state.courses.find(c => c.id === courseId);
    setBtnLoading(btn, true, 'Starting...');
    try {
      const res = await apiFetch('/api/learn/classroom/create', {
        method: 'POST',
        body: JSON.stringify({ title, courseId, courseTitle: cObj ? loc(cObj.title) : 'Live Class', allowGuest }),
      });
      if (!res.ok) return showToast(res.error || 'Failed to start class', 'error');
      state.activeClassroom = res.session;
      await loadAllData();
      startClassroomPolling(res.session.code);
      showToast('Live Classroom started: ' + res.session.code, 'success');
      render();
    } finally { setBtnLoading(btn, false); }
  };

  window.joinLiveClassroom = async (codeOverride) => {
    const raw = (codeOverride || document.getElementById('clsJoinCode')?.value || '').trim().toUpperCase();
    if (!raw) return showToast('Enter a classroom code (e.g. CLS4829)', 'error');
    const res = await apiFetch('/api/learn/classroom?code=' + encodeURIComponent(raw));
    if (!res.ok) return showToast(res.error || 'Classroom not found', 'error');
    state.activeClassroom = res.session;
    startClassroomPolling(res.session.code);
    showToast('Joined live class ' + res.session.code, 'success');
    render();
  };

  window.leaveLiveClassroom = () => {
    stopClassroomPolling();
    state.activeClassroom = null;
    render();
  };

  window.classroomAction = async (action, extra = {}, btn = null) => {
    if (!state.activeClassroom) return;
    setBtnLoading(btn, true, 'Sending...');
    try {
      const res = await apiFetch('/api/learn/classroom/action', {
        method: 'POST',
        body: JSON.stringify({ code: state.activeClassroom.code, action, ...extra }),
      });
      if (!res.ok) return showToast(res.error || 'Action failed', 'error');
      state.activeClassroom = res.session;
      if (action === 'end_session') stopClassroomPolling();
      showToast('Updated live classroom', 'success');
      render();
    } finally { setBtnLoading(btn, false); }
  };

  window.launchClassroomPoll = (btn) => {
    const prompt = document.getElementById('pollPrompt')?.value.trim() || '';
    const opts = (document.getElementById('pollOpts')?.value || '').split('\\n').map(s => s.trim()).filter(Boolean);
    const correctIndex = Number(document.getElementById('pollCorrect')?.value ?? -1);
    const anonymous = Boolean(document.getElementById('pollAnon')?.checked);
    if (!prompt || opts.length < 2) return showToast('Enter a prompt and at least 2 options', 'error');
    classroomAction('launch_poll', { prompt, options: opts, correctIndex, anonymous }, btn);
  };

  function renderClassroomHub() {
    const canHost = state.role === 'instructor' || state.role === 'admin';
    const sess = state.activeClassroom;
    if (sess) {
      const poll = sess.activePoll;
      const totalVotes = poll ? (poll.counts || []).reduce((a, b) => a + b, 0) : 0;
      const shareUrl = ORIGIN + '/?classroom=' + encodeURIComponent(sess.code);
      return \`<div>
        <div class="ref-hero-card" style="padding:20px 24px">
          <div class="space-between" style="width:100%">
            <div>
              <div class="row" style="margin-bottom:6px">
                <span class="pill \${sess.status==='live'?'pill-success':'pill-muted'}">\${sess.status==='live'?'LIVE SESSION':'ENDED'}</span>
                <span class="pill pill-info mono">\${esc(sess.code)}</span>
                <span class="dim">\${esc(sess.courseTitle)}</span>
              </div>
              <h2 class="h1" style="font-size:22px">\${esc(sess.title)}</h2>
              <div class="dim">Host: \${esc(sess.lecturerName)}</div>
            </div>
            <div class="row">
              <button class="btn btn-sm" onclick="showQrModal(&apos;\${esc(shareUrl)}&apos;)">QR &amp; Code</button>
              \${canHost && sess.status === 'live' ? '<button class="btn btn-sm btn-danger" onclick="classroomAction(&apos;end_session&apos;,{},this)">End Class</button>' : ''}
              <button class="btn btn-sm" onclick="leaveLiveClassroom()">Leave Room</button>
            </div>
          </div>
        </div>

        <div class="split-layout">
          <div style="display:flex;flex-direction:column;gap:16px">
            <div class="card">
              <div class="space-between" style="margin-bottom:10px">
                <h2 class="h2" style="margin:0">Live Poll / Quick Check</h2>
                \${poll ? \`<span class="pill pill-muted">\${totalVotes} vote(s) \${poll.anonymous ? '&bull; Anonymous' : ''}</span>\` : ''}
              </div>
              \${poll ? \`<div>
                <p style="font-size:15px;font-weight:600;margin:0 0 12px">\${renderRichText(poll.prompt)}</p>
                \${poll.options.map((opt, oi) => {
                  const cnt = (poll.counts || [])[oi] || 0;
                  const pct = totalVotes ? Math.round((cnt / totalVotes) * 100) : 0;
                  const isCorrect = poll.revealed && poll.correctIndex === oi;
                  return \`<button class="option-btn \${isCorrect ? 'correct' : ''}" \${poll.revealed ? 'disabled' : ''} onclick="classroomAction(&apos;vote_poll&apos;,{optionIndex:\${oi}})">
                    <div style="flex:1">
                      <div class="space-between" style="margin-bottom:4px"><span>\${esc(opt)} \${isCorrect ? '<strong>(Correct)</strong>' : ''}</span><span class="mono dim">\${pct}% (\${cnt})</span></div>
                      <div class="progress-track"><div class="progress-fill" style="width:\${pct}%"></div></div>
                    </div>
                  </button>\`;
                }).join('')}
                \${canHost && !poll.revealed ? '<button class="btn btn-sm btn-primary" style="margin-top:8px" onclick="classroomAction(&apos;reveal_poll&apos;,{},this)">Close Poll &amp; Reveal Answer</button>' : ''}
              </div>\` : '<div class="muted">No active poll right now. Wait for the lecturer to launch a question.</div>'}

              \${canHost && sess.status === 'live' ? \`<hr style="border:none;border-top:1px solid var(--border);margin:16px 0" />
                <h3 class="h3">Launch New Live Poll</h3>
                <div class="field"><label>Question / Poll Prompt</label><input id="pollPrompt" placeholder="e.g. What is the unit of electrical resistance?" /></div>
                <div class="field"><label>Options (1 per line)</label><textarea id="pollOpts" rows="3" placeholder="Ohm&#10;Volt&#10;Ampere&#10;Watt"></textarea></div>
                <div class="grid-2">
                  <div class="field"><label>Correct Index (-1 for opinion poll)</label><input id="pollCorrect" type="number" value="-1" /></div>
                  <div class="field"><label style="display:flex;align-items:center;gap:8px;margin-top:22px"><input type="checkbox" id="pollAnon" checked style="width:auto" /> Anonymous responses</label></div>
                </div>
                <button class="btn btn-primary btn-sm" onclick="launchClassroomPoll(this)">Push Live Poll to Class</button>\` : ''}
            </div>

            <div class="card">
              <h2 class="h2">Student Q&amp;A Queue (\${(sess.questions || []).length})</h2>
              <div class="row" style="margin-bottom:12px">
                <input id="clsAskInput" placeholder="Ask the lecturer a question..." style="flex:1;padding:9px 12px;border-radius:10px;border:1px solid var(--border);background:rgba(18,19,30,0.5);color:var(--text)" />
                <button class="btn btn-primary btn-sm" onclick="const t=document.getElementById('clsAskInput').value.trim(); if(t) classroomAction('ask_question',{text:t},this)">Ask</button>
              </div>
              \${(sess.questions || []).map(q => \`<div class="card-elevated" style="margin-bottom:8px"><strong>\${esc(q.author)}</strong><div class="muted" style="margin-top:3px">\${esc(q.text)}</div></div>\`).join('') || '<div class="dim">No student questions yet.</div>'}
            </div>
          </div>

          <div class="card">
            <h2 class="h2">Live Announcements</h2>
            \${canHost && sess.status === 'live' ? \`<div class="row" style="margin-bottom:12px">
              <input id="clsAnnInput" placeholder="Post announcement..." style="flex:1;padding:8px 10px;border-radius:9px;border:1px solid var(--border);background:rgba(18,19,30,0.5);color:var(--text)" />
              <button class="btn btn-sm btn-primary" onclick="const t=document.getElementById('clsAnnInput').value.trim(); if(t) classroomAction('announcement',{text:t},this)">Send</button>
            </div>\` : ''}
            \${(sess.announcements || []).map(a => \`<div class="card-elevated" style="margin-bottom:8px"><div class="dim">\${esc((a.createdAt||'').slice(11,16))}</div><div style="margin-top:3px">\${esc(a.text)}</div></div>\`).join('') || '<div class="dim">No announcements posted yet.</div>'}
          </div>
        </div>
      </div>\`;
    }

    return \`<div class="\${canHost ? 'split-layout' : ''}">
      <div class="card">
        <h2 class="h2">Join Live Classroom</h2>
        <p class="muted" style="margin:0 0 12px">Enter the 7-character session code shared by your lecturer to participate in live polls and Q&amp;A.</p>
        <div class="row" style="margin-bottom:18px">
          <input id="clsJoinCode" placeholder="e.g. CLS4829" style="max-width:240px;padding:10px 12px;border-radius:11px;border:1px solid var(--border);background:rgba(18,19,30,0.5);color:var(--text);text-transform:uppercase;font-weight:700" />
          <button class="btn btn-primary" onclick="joinLiveClassroom()">Join Live Class</button>
        </div>
        <h3 class="h3" style="margin-bottom:10px">Recent &amp; Active Sessions (\${state.classrooms.length})</h3>
        \${state.classrooms.length
          ? \`<div style="display:flex;flex-direction:column;gap:8px">\${state.classrooms.map(s => \`<div class="card-elevated space-between">
              <div>
                <div class="row"><span class="pill \${s.status==='live'?'pill-success':'pill-muted'}">\${esc(s.status.toUpperCase())}</span><span class="mono" style="font-weight:700">\${esc(s.code)}</span><strong>\${esc(s.title)}</strong></div>
                <div class="dim">\${esc(s.courseTitle)} &bull; \${esc(s.lecturerName)}</div>
              </div>
              <button class="btn btn-sm btn-primary" onclick="joinLiveClassroom(&apos;\${esc(s.code)}&apos;)">Join</button>
            </div>\`).join('')}</div>\`
          : '<div class="dim">No classroom sessions started yet.</div>'}
      </div>
      \${canHost ? \`<div class="card">
        <h2 class="h2">Start Live Classroom</h2>
        <div class="field"><label>Session Title</label><input id="clsTitle" placeholder="e.g. Lecture 4: Ohms Law &amp; Circuits" /></div>
        <div class="field"><label>Linked Course</label><select id="clsCourse"><option value="">General Session</option>\${state.courses.map(c => \`<option value="\${esc(c.id)}">\${esc(c.courseCode || c.code)} - \${esc(loc(c.title))}</option>\`).join('')}</select></div>
        <div class="field"><label style="display:flex;align-items:center;gap:8px"><input type="checkbox" id="clsGuest" style="width:auto" /> Allow guests to join by code</label></div>
        <button class="btn btn-primary" style="width:100%" onclick="createLiveClassroom(this)">Start Live Session</button>
      </div>\` : ''}
    </div>\`;
  }

  // Interactive Study Tools (Scientific Calculator + KaTeX Math Studio + Flashcards)
  window.calcAppend = (tok) => { state.calcExpr += tok; render(); };
  window.calcClear = () => { state.calcExpr = ''; state.calcResult = '0'; render(); };
  window.calcBack = () => { state.calcExpr = state.calcExpr.slice(0, -1); render(); };
  window.calcEval = () => {
    const raw = state.calcExpr.trim();
    if (!raw) return;
    try {
      const toRad = state.calcDeg ? '(Math.PI/180)*' : '';
      let jsExpr = raw
        .replace(/\\^/g, '**')
        .replace(/pi/gi, 'Math.PI')
        .replace(/\\be\\b/g, 'Math.E')
        .replace(/sqrt\\(/g, 'Math.sqrt(')
        .replace(/log\\(/g, 'Math.log10(')
        .replace(/ln\\(/g, 'Math.log(')
        .replace(/sin\\(/g, 'Math.sin(' + toRad)
        .replace(/cos\\(/g, 'Math.cos(' + toRad)
        .replace(/tan\\(/g, 'Math.tan(' + toRad);
      if (/[^0-9+\\-*/().,\\sMathPIEsincotalgrq*]/.test(jsExpr.replace(/Math\\.(PI|E|sqrt|log10|log|sin|cos|tan)/g, ''))) {
        throw new Error('Invalid expression');
      }
      const val = Function('"use strict";return (' + jsExpr + ')')();
      const formatted = Number.isFinite(val) ? String(Number(val.toPrecision(10))) : 'Error';
      state.calcResult = formatted;
      state.calcHistory.unshift({ expr: raw, res: formatted });
      state.calcHistory = state.calcHistory.slice(0, 8);
    } catch (_) {
      state.calcResult = 'Error';
    }
    render();
  };

  window.insertMathToken = (tex) => {
    state.mathInput = (state.mathInput || '') + tex;
    render();
  };

  function collectStudyFlashcards() {
    const deck = [];
    for (const pq of state.personalQuizzes) {
      for (const q of (pq.questions || [])) {
        const ans = Array.isArray(q.options) && typeof q.correctIndex === 'number' ? q.options[q.correctIndex] : (q.correctAnswer || '');
        deck.push({ deck: pq.title, front: q.questionText, back: (ans ? 'Answer: ' + ans + '\\n' : '') + (q.explanation || '') });
      }
    }
    return deck;
  }

  function renderStudyToolsHub() {
    const deck = collectStudyFlashcards();
    const curCard = deck.length ? deck[state.flashIdx % deck.length] : null;
    const calcKeys = ['7','8','9','/','sin(','4','5','6','*','cos(','1','2','3','-','tan(','0','.','(',')','+','sqrt(','^','log(','ln(','pi'];
    return \`<div>
      <div class="tabs">
        <button class="tab-pill \${state.toolsSubtab==='calculator'?'active':''}" onclick="state.toolsSubtab='calculator';render()">Scientific Calculator</button>
        <button class="tab-pill \${state.toolsSubtab==='complex'?'active':''}" onclick="state.toolsSubtab='complex';render()">Complex &amp; Argand Lab</button>
        <button class="tab-pill \${state.toolsSubtab==='logic'?'active':''}" onclick="state.toolsSubtab='logic';render()">Logic Gate Simulator</button>
        <button class="tab-pill \${state.toolsSubtab==='math'?'active':''}" onclick="state.toolsSubtab='math';render()">KaTeX Math Studio</button>
        <button class="tab-pill \${state.toolsSubtab==='flashcards'?'active':''}" onclick="state.toolsSubtab='flashcards';render()">Flashcards (\${deck.length})</button>
      </div>

      \${state.toolsSubtab === 'calculator' ? \`<div class="split-layout">
        <div class="card">
          <div class="space-between" style="margin-bottom:10px">
            <h2 class="h2" style="margin:0">Scientific Calculator</h2>
            <button class="btn btn-sm" onclick="state.calcDeg=!state.calcDeg;render()">Mode: \${state.calcDeg ? 'DEG' : 'RAD'}</button>
          </div>
          <div class="card-solid" style="margin-bottom:12px;text-align:right">
            <div class="mono dim" style="min-height:20px;font-size:13px">\${esc(state.calcExpr || '0')}</div>
            <div class="mono h1" style="font-size:28px;margin-top:4px">\${esc(state.calcResult)}</div>
          </div>
          <div style="display:grid;grid-template-columns:repeat(5,1fr);gap:8px;margin-bottom:10px">
            \${calcKeys.map(k => \`<button class="btn btn-sm mono" onclick="calcAppend(&apos;\${k}&apos;)">\${k}</button>\`).join('')}
          </div>
          <div class="row">
            <button class="btn btn-danger" style="flex:1" onclick="calcClear()">Clear</button>
            <button class="btn" style="flex:1" onclick="calcBack()">Backspace</button>
            <button class="btn btn-primary" style="flex:2" onclick="calcEval()">=</button>
          </div>
        </div>
        <div class="card">
          <h2 class="h2">History</h2>
          \${state.calcHistory.length
            ? state.calcHistory.map(h => \`<div class="card-elevated space-between" style="margin-bottom:8px;cursor:pointer" onclick="state.calcExpr=&apos;\${esc(h.expr)}&apos;;render()"><span class="mono dim">\${esc(h.expr)}</span><strong class="mono">\${esc(h.res)}</strong></div>\`).join('')
            : '<div class="dim">Calculations will appear here.</div>'}
        </div>
      </div>\` : ''}

      \${state.toolsSubtab === 'complex' ? (() => {
        const cx = state.cxLab || (state.cxLab = { a: 3, b: 4, c: 1, d: -2, op: '+' });
        let re = 0, im = 0;
        if (cx.op === '+') { re = cx.a + cx.c; im = cx.b + cx.d; }
        else if (cx.op === '-') { re = cx.a - cx.c; im = cx.b - cx.d; }
        else if (cx.op === '*') { re = cx.a * cx.c - cx.b * cx.d; im = cx.a * cx.d + cx.b * cx.c; }
        else { const dn = cx.c * cx.c + cx.d * cx.d || 1; re = (cx.a * cx.c + cx.b * cx.d) / dn; im = (cx.b * cx.c - cx.a * cx.d) / dn; }
        const mod = Math.hypot(re, im);
        const deg = (Math.atan2(im, re) * 180 / Math.PI).toFixed(1);
        const rad = Math.atan2(im, re).toFixed(2);
        const maxV = Math.max(5, Math.abs(cx.a), Math.abs(cx.b), Math.abs(cx.c), Math.abs(cx.d), Math.abs(re), Math.abs(im));
        const sc = 78 / maxV;
        const p1x = 120 + cx.a * sc, p1y = 100 - cx.b * sc;
        const p2x = 120 + cx.c * sc, p2y = 100 - cx.d * sc;
        const prx = 120 + re * sc, pry = 100 - im * sc;
        return \`<div class="split-layout">
          <div class="card">
            <h2 class="h2">Kalkulator Nombor Kompleks</h2>
            <div class="grid-2">
              <div class="field"><label>z1 Real (a): \${cx.a}</label><input type="range" min="-8" max="8" step="0.5" value="\${cx.a}" oninput="state.cxLab.a=Number(this.value);render()" /></div>
              <div class="field"><label>z1 Imag (b): \${cx.b}i</label><input type="range" min="-8" max="8" step="0.5" value="\${cx.b}" oninput="state.cxLab.b=Number(this.value);render()" /></div>
              <div class="field"><label>z2 Real (c): \${cx.c}</label><input type="range" min="-8" max="8" step="0.5" value="\${cx.c}" oninput="state.cxLab.c=Number(this.value);render()" /></div>
              <div class="field"><label>z2 Imag (d): \${cx.d}i</label><input type="range" min="-8" max="8" step="0.5" value="\${cx.d}" oninput="state.cxLab.d=Number(this.value);render()" /></div>
            </div>
            <div class="row" style="margin-top:8px">
              \${['+','-','*','/'].map(o => \`<button class="btn btn-sm \${cx.op===o?'btn-primary':''}" onclick="state.cxLab.op=&apos;\${o}&apos;;render()">\${o}</button>\`).join('')}
            </div>
            <div class="card-solid" style="margin-top:14px">
              <div class="eyebrow">Hasil Pengiraan</div>
              <div class="h2 mono" style="margin:6px 0;color:#58cc02">z = \${re.toFixed(2)} \${im >= 0 ? '+' : '-'} \${Math.abs(im).toFixed(2)}i</div>
              <div class="dim mono" style="font-size:12.5px">|z| = \${mod.toFixed(3)} &bull; Arg = \${deg} deg &bull; Polar: \${mod.toFixed(2)} e^(\${rad}i)</div>
            </div>
          </div>
          <div class="card" style="text-align:center">
            <h2 class="h2">Rajah Argand (Langsung)</h2>
            <svg viewBox="0 0 240 200" style="width:100%;max-width:340px;background:var(--surface-solid);border-radius:14px;border:1px solid var(--border)">
              <line x1="0" y1="100" x2="240" y2="100" stroke="rgba(148,163,184,0.45)" stroke-width="1.2"/>
              <line x1="120" y1="0" x2="120" y2="200" stroke="rgba(148,163,184,0.45)" stroke-width="1.2"/>
              <line x1="120" y1="100" x2="\${p1x}" y2="\${p1y}" stroke="#1cb0f6" stroke-width="2.5"/>
              <circle cx="\${p1x}" cy="\${p1y}" r="4.5" fill="#1cb0f6"/>
              <line x1="120" y1="100" x2="\${p2x}" y2="\${p2y}" stroke="#ff9600" stroke-width="2.5"/>
              <circle cx="\${p2x}" cy="\${p2y}" r="4.5" fill="#ff9600"/>
              <line x1="120" y1="100" x2="\${prx}" y2="\${pry}" stroke="#58cc02" stroke-width="3.5"/>
              <circle cx="\${prx}" cy="\${pry}" r="5.5" fill="#58cc02"/>
            </svg>
            <div class="row" style="justify-content:center;margin-top:10px;font-size:12px">
              <span style="color:#1cb0f6;font-weight:800">&bull; z1</span>
              <span style="color:#ff9600;font-weight:800">&bull; z2</span>
              <span style="color:#58cc02;font-weight:800">&bull; Hasil (z)</span>
            </div>
          </div>
        </div>\`;
      })() : ''}

      \${state.toolsSubtab === 'logic' ? (() => {
        const lg = state.logicLab || (state.logicLab = { a: 1, b: 0, gate: 'AND' });
        const evalG = (g, a, b) => g==='AND'?(a&&b):g==='OR'?(a||b):g==='XOR'?(a!==b):g==='NAND'?!(a&&b):g==='NOR'?!(a||b):(a===b);
        const out = evalG(lg.gate, !!lg.a, !!lg.b) ? 1 : 0;
        const rows = [[0,0],[0,1],[1,0],[1,1]];
        return \`<div class="split-layout">
          <div class="card">
            <h2 class="h2">Digital Logic Gate Simulator</h2>
            <div class="row" style="margin-bottom:14px">
              \${['AND','OR','XOR','NAND','NOR','XNOR'].map(g => \`<button class="btn btn-sm \${lg.gate===g?'btn-primary':''}" onclick="state.logicLab.gate=&apos;\${g}&apos;;render()">\${g}</button>\`).join('')}
            </div>
            <div class="row" style="gap:14px;align-items:center">
              <button class="btn \${lg.a?'btn-primary':''}" onclick="state.logicLab.a=state.logicLab.a?0:1;render()">Input A: \${lg.a}</button>
              <button class="btn \${lg.b?'btn-primary':''}" onclick="state.logicLab.b=state.logicLab.b?0:1;render()">Input B: \${lg.b}</button>
              <span class="pill \${out?'pill-success':'pill-error'}" style="font-size:14px;padding:7px 14px">Output Q = \${out}</span>
            </div>
          </div>
          <div class="card">
            <h2 class="h2">Truth Table (\${lg.gate})</h2>
            <table class="data-table">
              <thead><tr><th>A</th><th>B</th><th>Q</th></tr></thead>
              <tbody>\${rows.map(([ra,rb]) => {
                const rq = evalG(lg.gate, !!ra, !!rb) ? 1 : 0;
                const active = ra === lg.a && rb === lg.b;
                return \`<tr style="\${active?'background:rgba(28,176,246,0.16);font-weight:800':''}"><td>\${ra}</td><td>\${rb}</td><td style="color:\${rq?'#58cc02':'#ff4b4b'};font-weight:900">\${rq}</td></tr>\`;
              }).join('')}</tbody>
            </table>
          </div>
        </div>\`;
      })() : ''}

      \${state.toolsSubtab === 'math' ? \`<div class="card">
        <div class="space-between" style="margin-bottom:10px">
          <h2 class="h2" style="margin:0">KaTeX Mathematical Expression Editor</h2>
          <button class="btn btn-sm btn-primary" onclick="navigator.clipboard?.writeText(state.mathInput);showToast('LaTeX copied','success')">Copy LaTeX</button>
        </div>
        <div class="row" style="margin-bottom:10px">
          <button class="btn btn-sm mono" onclick="insertMathToken('\\\\frac{a}{b}')">a/b</button>
          <button class="btn btn-sm mono" onclick="insertMathToken('\\\\sqrt{x}')">&radic;x</button>
          <button class="btn btn-sm mono" onclick="insertMathToken('\\\\int_{0}^{1} x^2 dx')">&int;</button>
          <button class="btn btn-sm mono" onclick="insertMathToken('\\\\sum_{i=1}^{n} i')">&Sigma;</button>
          <button class="btn btn-sm mono" onclick="insertMathToken('\\\\theta')">&theta;</button>
          <button class="btn btn-sm mono" onclick="insertMathToken('\\\\Omega')">&Omega;</button>
          <button class="btn btn-sm mono" onclick="insertMathToken('\\\\pi')">&pi;</button>
        </div>
        <div class="field"><textarea rows="3" class="mono" oninput="state.mathInput=this.value;render()">\${esc(state.mathInput)}</textarea></div>
        <div class="card-solid" style="padding:20px;text-align:center;font-size:18px">\${renderRichText('$$' + state.mathInput + '$$')}</div>
      </div>\` : ''}

      \${state.toolsSubtab === 'flashcards' ? \`<div class="card" style="max-width:640px;margin:0 auto;text-align:center">
        \${curCard ? \`<div>
          <div class="space-between" style="margin-bottom:14px"><span class="pill pill-info">\${esc(curCard.deck)}</span><span class="dim">\${(state.flashIdx % deck.length) + 1} / \${deck.length}</span></div>
          <div class="card-solid" style="min-height:180px;display:grid;place-items:center;cursor:pointer;padding:24px" onclick="state.flashFlipped=!state.flashFlipped;render()">
            <div>
              <div class="eyebrow" style="margin-bottom:8px">\${state.flashFlipped ? 'Answer / Explanation' : 'Question (Click to Flip)'}</div>
              <div style="font-size:16px;line-height:1.6">\${renderRichText(state.flashFlipped ? curCard.back : curCard.front)}</div>
            </div>
          </div>
          <div class="row" style="justify-content:center;margin-top:16px">
            <button class="btn" onclick="state.flashFlipped=false;state.flashIdx=(state.flashIdx-1+deck.length)%deck.length;render()">Previous</button>
            <button class="btn btn-primary" onclick="state.flashFlipped=!state.flashFlipped;render()">Flip Card</button>
            <button class="btn" onclick="state.flashFlipped=false;state.flashIdx=(state.flashIdx+1)%deck.length;render()">Next</button>
          </div>
        </div>\` : '<div class="empty-state"><div class="empty-art">' + ICO.book + '</div><h3 class="h2">No flashcards yet</h3><p class="muted">Create questions in My Quiz Studio to automatically practise them here as interactive flashcards.</p><button class="btn btn-primary btn-sm" onclick="nav(&apos;my-quizzes&apos;)">Open My Quiz Studio</button></div>'}
      </div>\` : ''}
    </div>\`;
  }

  // Course Discussions & Q&A Community
  window.postDiscussionThread = async (btn) => {
    const title = document.getElementById('discTitle')?.value.trim() || '';
    const message = document.getElementById('discMsg')?.value.trim() || '';
    const courseId = document.getElementById('discCourse')?.value || 'general';
    const cObj = state.courses.find(c => c.id === courseId);
    if (!title || !message) return showToast('Enter title and message', 'error');
    setBtnLoading(btn, true, 'Posting...');
    try {
      const res = await apiFetch('/api/learn/discussions', {
        method: 'POST',
        body: JSON.stringify({ action: 'create_thread', title, message, courseId, courseTitle: cObj ? loc(cObj.title) : 'General' }),
      });
      if (!res.ok) return showToast(res.error || 'Failed to post', 'error');
      state.discussions = res.threads || [];
      showToast('Discussion posted', 'success');
      render();
    } finally { setBtnLoading(btn, false); }
  };

  window.replyDiscussion = async (threadId, btn) => {
    const text = document.getElementById('rep_' + threadId)?.value.trim() || '';
    if (!text) return showToast('Enter a reply first', 'error');
    setBtnLoading(btn, true, 'Sending...');
    try {
      const res = await apiFetch('/api/learn/discussions', { method: 'POST', body: JSON.stringify({ action: 'reply', threadId, text }) });
      if (!res.ok) return showToast(res.error || 'Reply failed', 'error');
      state.discussions = res.threads || [];
      render();
    } finally { setBtnLoading(btn, false); }
  };

  window.moderateDiscussion = async (threadId, action) => {
    if (action === 'delete') {
      if (!confirm('Delete this discussion thread?')) return;
      await apiFetch('/api/learn/discussions?id=' + encodeURIComponent(threadId), { method: 'DELETE' });
      await loadAllData();
      render();
      return;
    }
    const res = await apiFetch('/api/learn/discussions', { method: 'POST', body: JSON.stringify({ action, threadId }) });
    if (res.ok) { state.discussions = res.threads || []; render(); }
  };

  function renderDiscussionsHub() {
    const isMod = state.role === 'instructor' || state.role === 'admin';
    return \`<div class="split-layout">
      <div style="display:flex;flex-direction:column;gap:14px">
        \${state.discussions.length ? state.discussions.map(t => \`<div class="card">
          <div class="space-between" style="margin-bottom:6px">
            <div class="row">
              \${t.pinned ? '<span class="pill pill-warning">Pinned</span>' : ''}
              \${t.closed ? '<span class="pill pill-error">Closed</span>' : ''}
              <span class="pill pill-muted">\${esc(t.courseTitle || 'General')}</span>
            </div>
            \${isMod ? \`<div class="row">
              <button class="btn btn-sm" onclick="moderateDiscussion(&apos;\${esc(t.id)}&apos;,&apos;toggle_pin&apos;)">\${t.pinned?'Unpin':'Pin'}</button>
              <button class="btn btn-sm" onclick="moderateDiscussion(&apos;\${esc(t.id)}&apos;,&apos;toggle_close&apos;)">\${t.closed?'Reopen':'Close'}</button>
              <button class="btn btn-sm btn-danger" onclick="moderateDiscussion(&apos;\${esc(t.id)}&apos;,&apos;delete&apos;)">Delete</button>
            </div>\` : ''}
          </div>
          <h3 class="h2" style="margin:4px 0">\${esc(t.title)}</h3>
          <div class="dim" style="margin-bottom:8px">by <strong>\${esc(t.authorName)}</strong> \${(t.authorRole==='instructor'||t.authorRole==='admin')?'<span class="pill pill-info">Verified Lecturer</span>':''} &bull; \${esc((t.createdAt||'').slice(0,16).replace('T',' '))}</div>
          <p class="muted" style="margin:0 0 12px">\${renderRichText(t.message)}</p>
          \${(t.replies || []).map(r => \`<div class="card-elevated" style="margin-bottom:6px">
            <div class="row" style="margin-bottom:3px"><strong style="font-size:12.5px">\${esc(r.authorName)}</strong>\${(r.authorRole==='instructor'||r.authorRole==='admin')?'<span class="pill pill-info">Verified Lecturer</span>':''}<span class="dim">\${esc((r.createdAt||'').slice(0,16).replace('T',' '))}</span></div>
            <div class="muted">\${renderRichText(r.text)}</div>
          </div>\`).join('')}
          \${!t.closed || isMod ? \`<div class="row" style="margin-top:10px">
            <input id="rep_\${esc(t.id)}" placeholder="Write a reply..." style="flex:1;padding:8px 10px;border-radius:9px;border:1px solid var(--border);background:rgba(18,19,30,0.5);color:var(--text)" />
            <button class="btn btn-sm btn-primary" onclick="replyDiscussion(&apos;\${esc(t.id)}&apos;,this)">Reply</button>
          </div>\` : ''}
        </div>\`).join('') : '<div class="empty-state"><div class="empty-art">' + ICO.link + '</div><h3 class="h2">No discussions yet</h3><p class="muted">Start a Q&amp;A thread on the right to discuss chapters, formulas, or exam topics with classmates and Verified Lecturers.</p></div>'}
      </div>

      <div class="card">
        <h2 class="h2">Start New Discussion</h2>
        <div class="field"><label>Course</label><select id="discCourse"><option value="general">General Study</option>\${state.courses.map(c => \`<option value="\${esc(c.id)}">\${esc(c.courseCode || c.code)} - \${esc(loc(c.title))}</option>\`).join('')}</select></div>
        <div class="field"><label>Topic / Question Title</label><input id="discTitle" placeholder="e.g. How to apply Kirchoffs Voltage Law?" /></div>
        <div class="field"><label>Message (supports LaTeX $...$)</label><textarea id="discMsg" rows="4" placeholder="Describe your question clearly..."></textarea></div>
        <button class="btn btn-primary" style="width:100%" onclick="postDiscussionThread(this)">Post Discussion</button>
      </div>
    </div>\`;
  }

  window.__cxSimCleanups = window.__cxSimCleanups || [];
  function cleanupSimulators() {
    while (window.__cxSimCleanups.length) {
      try { window.__cxSimCleanups.pop()(); } catch (_) {}
    }
  }

  function renderQuestionVisualStage(q) {
    const eng = q && q.visualEngine;
    if (!eng || eng === 'none') return '';
    const stageId = 'sim_' + String(q.id || 'q').replace(/[^a-zA-Z0-9_]/g, '') + '_' + eng;
    if (eng === 'svg') {
      return \`<div class="sim-stage">
        <div class="sim-stage-head"><strong>2D SVG Animated Diagram</strong><span class="pill pill-info">SVG Vector</span></div>
        <div class="sim-stage-body" style="padding:10px">
          <svg viewBox="0 0 420 180" style="width:100%;height:100%;max-width:440px">
            <rect x="18" y="62" width="92" height="56" rx="12" fill="rgba(117,118,216,0.16)" stroke="#7576D8" stroke-width="2"/>
            <text x="64" y="88" text-anchor="middle" fill="currentColor" font-size="11.5" font-weight="700">Input / Source</text>
            <text x="64" y="104" text-anchor="middle" fill="#94a3b8" font-size="10">12V / Request</text>
            <path class="svg-flow-path" d="M 110 90 L 168 90" stroke="#38BDF8" stroke-width="3" fill="none"/>
            <rect x="168" y="54" width="96" height="72" rx="14" fill="rgba(56,189,248,0.16)" stroke="#38BDF8" stroke-width="2"/>
            <text x="216" y="86" text-anchor="middle" fill="currentColor" font-size="11.5" font-weight="700">Processor</text>
            <text x="216" y="103" text-anchor="middle" fill="#38BDF8" font-size="10">Live Flow</text>
            <path class="svg-flow-path" d="M 264 90 L 316 90" stroke="#10B981" stroke-width="3" fill="none"/>
            <rect x="316" y="62" width="88" height="56" rx="12" fill="rgba(16,185,129,0.16)" stroke="#10B981" stroke-width="2"/>
            <text x="360" y="88" text-anchor="middle" fill="currentColor" font-size="11.5" font-weight="700">Output</text>
            <text x="360" y="104" text-anchor="middle" fill="#10B981" font-size="10">Verified</text>
          </svg>
        </div>
      </div>\`;
    }
    if (eng === 'canvas2d') {
      return \`<div class="sim-stage">
        <div class="sim-stage-head"><strong>Canvas 2D Live Physics &amp; Wave Simulation</strong><span class="pill pill-info">HTML5 Canvas 60fps</span></div>
        <div class="sim-stage-body"><canvas id="\${stageId}" data-sim-engine="canvas2d"></canvas></div>
      </div>\`;
    }
    if (eng === 'three3d') {
      const txt = (String(q.type || '') + ' ' + loc(q.questionText || q.question || '')).toLowerCase();
      const preset = q.visualPreset || (
        txt.includes('pointer') || txt.includes('vptr') || txt.includes('address') || txt.includes('dereferenc') ? 'pointer_3d'
        : txt.includes('function') || txt.includes('prototype') || txt.includes('call by') || txt.includes('cubeby') ? 'func_3d'
        : txt.includes('while') || txt.includes('switch') || txt.includes('loop') || txt.includes('if-else') || txt.includes('ternary') ? 'loop_3d'
        : txt.includes('cpu') || txt.includes('alu') || txt.includes('ram') || txt.includes('rom') || txt.includes('compiler') ? 'cpu_3d'
        : txt.includes('stack') || txt.includes('lifo') || txt.includes('code') ? 'stack_3d'
        : txt.includes('ohm') || txt.includes('volt') || txt.includes('circuit') || txt.includes('resistor') || txt.includes('capacitance') || txt.includes('copper') || txt.includes('wiring') || txt.includes('electrical') ? 'circuit_3d'
        : txt.includes('osi') || txt.includes('https') || txt.includes('cloud') || txt.includes('api') || txt.includes('gateway') ? 'network_3d'
        : txt.includes('kinetic') || txt.includes('energy') || txt.includes('atom') || txt.includes('force') ? 'atom_3d'
        : txt.includes('o(') || txt.includes('sort') || txt.includes('order') || txt.includes('rank') || txt.includes('sequence') ? 'bars_3d'
        : 'vector_3d'
      );
      const presetLabels = {
        cpu_3d: '3D CPU (CU / ALU / Registers) & RAM Cycle',
        loop_3d: '3D Control Flow Decision & Loop Ring',
        func_3d: '3D Function Stack & Call-by-Reference Link',
        pointer_3d: '3D Pointer Addressing Contiguous Memory Cells',
        stack_3d: '3D LIFO Stack Blocks',
        circuit_3d: '3D Electric Circuit & Charge Flow',
        network_3d: '3D Cloud Network Topology',
        atom_3d: '3D Kinetic Orbital Model',
        bars_3d: '3D Complexity / Sequence Bars',
        vector_3d: '3D Cartesian Vector Axes',
      };
      return \`<div class="sim-stage">
        <div class="sim-stage-head"><strong>\${presetLabels[preset] || '3D Three.js Scene'} (Drag to Rotate)</strong><span class="pill pill-success">Three.js 3D</span></div>
        <div class="sim-stage-body" id="\${stageId}" data-sim-engine="three3d" data-sim-preset="\${preset}"></div>
      </div>\`;
    }
    return '';
  }

  function mountQuizVisualizers() {
    cleanupSimulators();
    document.querySelectorAll('[data-sim-engine="canvas2d"]').forEach((canvas) => {
      const ctx = canvas.getContext && canvas.getContext('2d');
      if (!ctx) return;
      let raf = 0, t = 0;
      const draw = () => {
        const w = canvas.clientWidth || 420, h = canvas.clientHeight || 220;
        if (canvas.width !== w || canvas.height !== h) { canvas.width = w; canvas.height = h; }
        ctx.clearRect(0, 0, w, h);
        ctx.strokeStyle = 'rgba(148,163,184,0.16)';
        ctx.lineWidth = 1;
        for (let x = 0; x < w; x += 32) { ctx.beginPath(); ctx.moveTo(x, 0); ctx.lineTo(x, h); ctx.stroke(); }
        for (let y = 0; y < h; y += 32) { ctx.beginPath(); ctx.moveTo(0, y); ctx.lineTo(w, y); ctx.stroke(); }
        ctx.strokeStyle = '#38BDF8';
        ctx.lineWidth = 2.5;
        ctx.beginPath();
        for (let x = 0; x <= w; x += 3) {
          const y = h / 2 + Math.sin((x * 0.028) + t) * (h * 0.28);
          if (x === 0) ctx.moveTo(x, y); else ctx.lineTo(x, y);
        }
        ctx.stroke();
        const px = ((t * 45) % (w - 40)) + 20;
        const py = h / 2 + Math.sin((px * 0.028) + t) * (h * 0.28);
        ctx.fillStyle = '#10B981';
        ctx.beginPath(); ctx.arc(px, py, 6, 0, Math.PI * 2); ctx.fill();
        t += 0.04;
        raf = requestAnimationFrame(draw);
      };
      raf = requestAnimationFrame(draw);
      window.__cxSimCleanups.push(() => cancelAnimationFrame(raf));
    });

    document.querySelectorAll('[data-sim-engine="three3d"]').forEach((host) => {
      if (typeof THREE === 'undefined') {
        host.innerHTML = '<div class="muted" style="font-size:12.5px">3D Three.js engine loading...</div>';
        return;
      }
      try {
        const w = host.clientWidth || 420, h = host.clientHeight || 220;
        const scene = new THREE.Scene();
        const camera = new THREE.PerspectiveCamera(45, w / h, 0.1, 100);
        camera.position.set(0, 1.2, 4.2);
        const renderer = new THREE.WebGLRenderer({ antialias: true, alpha: true });
        renderer.setSize(w, h);
        renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2));
        host.innerHTML = '';
        host.appendChild(renderer.domElement);

        const preset = host.getAttribute('data-sim-preset') || 'vector_3d';
        const group = new THREE.Group();
        let animateFn = (t) => { group.rotation.y += 0.006; };

        if (preset === 'cpu_3d') {
          const board = new THREE.Mesh(new THREE.BoxGeometry(3.5, 0.14, 2.0), new THREE.MeshStandardMaterial({ color: 0x111827, roughness: 0.5 }));
          board.position.y = -0.55; group.add(board);
          const cu = new THREE.Mesh(new THREE.BoxGeometry(0.95, 0.45, 0.72), new THREE.MeshStandardMaterial({ color: 0x6366f1, roughness: 0.3 }));
          cu.position.set(-0.95, -0.15, -0.35); group.add(cu);
          const alu = new THREE.Mesh(new THREE.BoxGeometry(0.95, 0.45, 0.72), new THREE.MeshStandardMaterial({ color: 0x10b981, roughness: 0.3 }));
          alu.position.set(-0.95, -0.15, 0.48); group.add(alu);
          const reg = new THREE.Mesh(new THREE.BoxGeometry(0.55, 0.35, 1.3), new THREE.MeshStandardMaterial({ color: 0xf59e0b, roughness: 0.3 }));
          reg.position.set(0.05, -0.2, 0.06); group.add(reg);
          const ram = new THREE.Mesh(new THREE.BoxGeometry(0.85, 0.55, 1.45), new THREE.MeshStandardMaterial({ color: 0x38bdf8, roughness: 0.25 }));
          ram.position.set(1.15, -0.1, 0.06); group.add(ram);
          const pulse = new THREE.Mesh(new THREE.SphereGeometry(0.13, 14, 14), new THREE.MeshStandardMaterial({ color: 0xfbbf24, emissive: 0xf59e0b, emissiveIntensity: 0.8 }));
          group.add(pulse);
          animateFn = (t) => {
            group.rotation.y = Math.sin(t * 0.4) * 0.32;
            const p = (t * 0.85) % 4;
            if (p < 1) pulse.position.set(1.15 - p * 2.1, 0.32, 0.06 - p * 0.4);
            else if (p < 2) pulse.position.set(-0.95, 0.32, -0.35 + (p - 1) * 0.83);
            else if (p < 3) pulse.position.set(-0.95 + (p - 2) * 1.0, 0.32, 0.48 - (p - 2) * 0.42);
            else pulse.position.set(0.05 + (p - 3) * 1.1, 0.32, 0.06);
          };
        } else if (preset === 'loop_3d') {
          const diamond = new THREE.Mesh(new THREE.OctahedronGeometry(0.55, 0), new THREE.MeshStandardMaterial({ color: 0xf59e0b, roughness: 0.28, metalness: 0.2 }));
          diamond.position.set(0, 0.65, 0); group.add(diamond);
          const ring = new THREE.Mesh(new THREE.TorusGeometry(1.1, 0.08, 16, 48), new THREE.MeshStandardMaterial({ color: 0x38bdf8, roughness: 0.3 }));
          ring.rotation.x = Math.PI / 2.2; ring.position.y = -0.25; group.add(ring);
          const trueExit = new THREE.Mesh(new THREE.BoxGeometry(0.55, 0.32, 0.55), new THREE.MeshStandardMaterial({ color: 0x10b981 }));
          trueExit.position.set(1.35, -0.25, 0); group.add(trueExit);
          const falseExit = new THREE.Mesh(new THREE.BoxGeometry(0.55, 0.32, 0.55), new THREE.MeshStandardMaterial({ color: 0xf43f5e }));
          falseExit.position.set(-1.35, -0.25, 0); group.add(falseExit);
          const token = new THREE.Mesh(new THREE.SphereGeometry(0.16, 16, 16), new THREE.MeshStandardMaterial({ color: 0x10b981, emissive: 0x059669, emissiveIntensity: 0.7 }));
          group.add(token);
          animateFn = (t) => {
            group.rotation.y += 0.005;
            diamond.rotation.y = t * 1.4;
            const a = t * 2.2;
            token.position.set(Math.cos(a) * 1.1, -0.25 + Math.sin(a) * 0.16, Math.sin(a) * 1.0);
          };
        } else if (preset === 'func_3d') {
          const mainFrame = new THREE.Mesh(new THREE.BoxGeometry(1.15, 1.25, 0.75), new THREE.MeshStandardMaterial({ color: 0x6366f1, roughness: 0.3 }));
          mainFrame.position.set(-1.2, 0, 0); group.add(mainFrame);
          const fnFrame = new THREE.Mesh(new THREE.BoxGeometry(1.15, 1.25, 0.75), new THREE.MeshStandardMaterial({ color: 0x38bdf8, roughness: 0.3 }));
          fnFrame.position.set(1.2, 0, 0); group.add(fnFrame);
          const beam = new THREE.Mesh(new THREE.CylinderGeometry(0.055, 0.055, 1.6, 14), new THREE.MeshStandardMaterial({ color: 0x10b981, emissive: 0x059669 }));
          beam.rotation.z = Math.PI / 2; group.add(beam);
          const ptrPacket = new THREE.Mesh(new THREE.SphereGeometry(0.18, 16, 16), new THREE.MeshStandardMaterial({ color: 0xfbbf24, emissive: 0xf59e0b, emissiveIntensity: 0.7 }));
          group.add(ptrPacket);
          animateFn = (t) => {
            group.rotation.y = Math.sin(t * 0.45) * 0.35;
            ptrPacket.position.set(Math.sin(t * 2.2) * 0.9, 0.25, 0);
          };
        } else if (preset === 'pointer_3d') {
          const cellCols = [0x6366f1, 0x38bdf8, 0x10b981, 0x8b5cf6];
          const cells = [];
          cellCols.forEach((col, i) => {
            const c = new THREE.Mesh(new THREE.BoxGeometry(0.62, 0.62, 0.62), new THREE.MeshStandardMaterial({ color: col, roughness: 0.28, metalness: 0.15 }));
            c.position.set(-1.2 + i * 0.8, -0.35, 0);
            group.add(c);
            cells.push(c);
          });
          const cone = new THREE.Mesh(new THREE.ConeGeometry(0.22, 0.48, 16), new THREE.MeshStandardMaterial({ color: 0xf59e0b, emissive: 0xd97706, emissiveIntensity: 0.5 }));
          cone.rotation.z = Math.PI;
          const shaft = new THREE.Mesh(new THREE.CylinderGeometry(0.08, 0.08, 0.45, 12), new THREE.MeshStandardMaterial({ color: 0xfbbf24 }));
          shaft.position.y = 0.42;
          const ptrArrow = new THREE.Group();
          ptrArrow.add(cone); ptrArrow.add(shaft);
          ptrArrow.position.set(-1.2, 0.55, 0);
          group.add(ptrArrow);
          animateFn = (t) => {
            group.rotation.y = Math.sin(t * 0.4) * 0.3;
            const step = Math.floor((t * 0.9) % 4);
            const targetX = -1.2 + step * 0.8;
            ptrArrow.position.x += (targetX - ptrArrow.position.x) * 0.12;
            ptrArrow.position.y = 0.55 + Math.sin(t * 4) * 0.08;
            cells.forEach((c, idx) => { c.scale.setScalar(idx === step ? 1.12 : 0.96); });
          };
        } else if (preset === 'stack_3d') {
          const cols = [0x6366f1, 0x38bdf8, 0x10b981, 0xf59e0b];
          const blocks = [];
          cols.forEach((col, idx) => {
            const b = new THREE.Mesh(
              new THREE.BoxGeometry(1.8, 0.36, 1.1),
              new THREE.MeshStandardMaterial({ color: col, roughness: 0.3, metalness: 0.2 })
            );
            b.position.y = -0.9 + idx * 0.48;
            group.add(b);
            blocks.push(b);
          });
          animateFn = (t) => {
            group.rotation.y += 0.005;
            blocks[3].position.y = 0.54 + Math.abs(Math.sin(t * 2.2)) * 0.45;
          };
        } else if (preset === 'circuit_3d') {
          const pcb = new THREE.Mesh(new THREE.BoxGeometry(3.2, 0.14, 2.0), new THREE.MeshStandardMaterial({ color: 0x0f2922, roughness: 0.6 }));
          pcb.position.y = -0.5; group.add(pcb);
          const batt = new THREE.Mesh(new THREE.CylinderGeometry(0.28, 0.28, 0.8, 20), new THREE.MeshStandardMaterial({ color: 0xf59e0b }));
          batt.position.set(-1.1, -0.05, 0); group.add(batt);
          const res = new THREE.Mesh(new THREE.CylinderGeometry(0.16, 0.16, 0.9, 16), new THREE.MeshStandardMaterial({ color: 0x38bdf8 }));
          res.rotation.z = Math.PI / 2; res.position.set(0, 0.05, -0.55); group.add(res);
          const led = new THREE.Mesh(new THREE.SphereGeometry(0.3, 20, 20), new THREE.MeshStandardMaterial({ color: 0x10b981, emissive: 0x10b981, emissiveIntensity: 0.6 }));
          led.position.set(1.1, 0.05, 0); group.add(led);
          const charge = new THREE.Mesh(new THREE.SphereGeometry(0.11, 12, 12), new THREE.MeshStandardMaterial({ color: 0xfbbf24, emissive: 0xf59e0b }));
          group.add(charge);
          animateFn = (t) => {
            group.rotation.y = Math.sin(t * 0.4) * 0.35;
            const ang = t * 2.4;
            charge.position.set(Math.cos(ang) * 1.1, 0.05, Math.sin(ang) * 0.55);
            led.material.emissiveIntensity = 0.35 + Math.abs(Math.sin(t * 3)) * 0.65;
          };
        } else if (preset === 'network_3d') {
          const hub = new THREE.Mesh(new THREE.OctahedronGeometry(0.55, 0), new THREE.MeshStandardMaterial({ color: 0x6366f1, metalness: 0.3, roughness: 0.25 }));
          group.add(hub);
          const nodes = [];
          for (let i = 0; i < 5; i++) {
            const a = (i / 5) * Math.PI * 2;
            const nd = new THREE.Mesh(new THREE.SphereGeometry(0.22, 16, 16), new THREE.MeshStandardMaterial({ color: i % 2 ? 0x38bdf8 : 0x10b981 }));
            nd.position.set(Math.cos(a) * 1.55, Math.sin(a * 2) * 0.35, Math.sin(a) * 1.55);
            group.add(nd); nodes.push(nd);
            const lg = new THREE.BufferGeometry().setFromPoints([new THREE.Vector3(0, 0, 0), nd.position]);
            group.add(new THREE.Line(lg, new THREE.LineBasicMaterial({ color: 0x38bdf8 })));
          }
          animateFn = (t) => { group.rotation.y += 0.007; hub.rotation.x += 0.01; };
        } else if (preset === 'atom_3d') {
          const nuc = new THREE.Mesh(new THREE.SphereGeometry(0.42, 24, 24), new THREE.MeshStandardMaterial({ color: 0xf43f5e, emissive: 0x881337 }));
          group.add(nuc);
          const electrons = [];
          [0, 1.05, 2.1].forEach((rot, i) => {
            const ring = new THREE.Mesh(new THREE.TorusGeometry(1.35, 0.025, 10, 48), new THREE.MeshBasicMaterial({ color: 0x38bdf8 }));
            ring.rotation.x = Math.PI / 2.4; ring.rotation.y = rot; group.add(ring);
            const e = new THREE.Mesh(new THREE.SphereGeometry(0.13, 14, 14), new THREE.MeshStandardMaterial({ color: 0x10b981, emissive: 0x059669 }));
            group.add(e); electrons.push({ mesh: e, rot, offset: i * 2.1 });
          });
          animateFn = (t) => {
            group.rotation.y += 0.005;
            electrons.forEach((elObj) => {
              const a = t * 2.4 + elObj.offset;
              elObj.mesh.position.set(Math.cos(a) * 1.35, Math.sin(a) * 0.7 * Math.cos(elObj.rot), Math.sin(a) * 1.15);
            });
          };
        } else if (preset === 'bars_3d') {
          const heights = [0.35, 0.75, 1.25, 2.0];
          const cols = [0x10b981, 0x38bdf8, 0xf59e0b, 0xf43f5e];
          const bars = [];
          heights.forEach((bh, i) => {
            const m = new THREE.Mesh(new THREE.BoxGeometry(0.42, bh, 0.42), new THREE.MeshStandardMaterial({ color: cols[i], roughness: 0.3 }));
            m.position.set(-1.05 + i * 0.7, bh / 2 - 0.9, 0);
            group.add(m); bars.push({ m, bh });
          });
          animateFn = (t) => {
            group.rotation.y = Math.sin(t * 0.5) * 0.45;
            bars.forEach((b, i) => { b.m.scale.y = 0.85 + Math.sin(t * 2.2 + i) * 0.15; });
          };
        } else {
          const axes = new THREE.AxesHelper(1.8);
          group.add(axes);
          const v1 = new THREE.ArrowHelper(new THREE.Vector3(0.8, 0.6, 0).normalize(), new THREE.Vector3(0, 0, 0), 1.5, 0x38bdf8);
          const v2 = new THREE.ArrowHelper(new THREE.Vector3(-0.3, 0.7, 0.65).normalize(), new THREE.Vector3(0, 0, 0), 1.4, 0xf59e0b);
          const v3 = new THREE.ArrowHelper(new THREE.Vector3(0.4, 0.9, 0.4).normalize(), new THREE.Vector3(0, 0, 0), 1.75, 0x10b981);
          group.add(v1); group.add(v2); group.add(v3);
          animateFn = () => { group.rotation.y += 0.006; };
        }
        scene.add(group);

        const light1 = new THREE.DirectionalLight(0xffffff, 1.3); light1.position.set(4, 5, 4); scene.add(light1);
        scene.add(new THREE.AmbientLight(0x8899ff, 0.65));

        let dragging = false, lx = 0, ly = 0, raf = 0, simT = 0;
        const onDown = (e) => { dragging = true; lx = e.clientX || 0; ly = e.clientY || 0; };
        const onMove = (e) => {
          if (!dragging) return;
          const dx = (e.clientX || 0) - lx, dy = (e.clientY || 0) - ly;
          lx = e.clientX || 0; ly = e.clientY || 0;
          group.rotation.y += dx * 0.012; group.rotation.x += dy * 0.012;
        };
        const onUp = () => { dragging = false; };
        renderer.domElement.addEventListener('pointerdown', onDown);
        window.addEventListener('pointermove', onMove);
        window.addEventListener('pointerup', onUp);

        const tick = () => {
          simT += 0.016;
          if (!dragging) animateFn(simT);
          renderer.render(scene, camera);
          raf = requestAnimationFrame(tick);
        };
        raf = requestAnimationFrame(tick);
        window.__cxSimCleanups.push(() => {
          cancelAnimationFrame(raf);
          window.removeEventListener('pointermove', onMove);
          window.removeEventListener('pointerup', onUp);
          renderer.dispose();
        });
      } catch (e) {
        host.innerHTML = '<div class="muted" style="font-size:12.5px">WebGL 3D unavailable on this browser.</div>';
      }
    });
  }

  window.openDemoStoryboard = () => {
    const demoTypes = ['multiple_choice', 'multiple_select', 'true_false', 'matching', 'sentence_ordering', 'predict_output', 'formula_selection', 'numerical'];
    const demoEngs = ['three3d', 'three3d', 'three3d', 'three3d', 'three3d', 'svg', 'three3d', 'canvas2d'];
    state.demoStoryboardQuiz = {
      title: 'CloudeX All-Screens Storyboard Demo (8 Screens)',
      questions: demoTypes.map((id, i) => ({ ...getSampleQuestionForType(id), visualEngine: demoEngs[i] })),
    };
    state.storyboardSource = 'demo';
    state.storyboardEditMode = false;
    state.storyboardEditingIdx = -1;
    render();
  };

  window.openStoryboardBoard = (source) => {
    state.storyboardSource = source;
    state.storyboardEditMode = false;
    state.storyboardEditingIdx = -1;
    render();
  };

  function getStoryboardContext() {
    if (state.storyboardSource === 'demo' && state.demoStoryboardQuiz) {
      return { source: 'demo', title: state.demoStoryboardQuiz.title, questions: state.demoStoryboardQuiz.questions };
    }
    if (state.storyboardSource === 'course' && state.editingCourse) {
      const ch = state.editingCourse.chapters?.[state.editingChapterIdx || 0] || state.editingCourse.chapters?.[0];
      if (!ch) return null;
      ch.quizzes = ch.quizzes && ch.quizzes.length ? ch.quizzes : [{ id: 'qz_1', title: { en: 'Chapter Quiz', ms: 'Kuiz Bab' }, questions: [] }];
      const qz = ch.quizzes[state.editingQuizIdx || 0] || ch.quizzes[0];
      qz.questions = qz.questions || [];
      return { source: 'course', title: loc(state.editingCourse.title) + ' - ' + loc(qz.title), questions: qz.questions };
    }
    if (state.storyboardSource === 'personal' && state.editingPersonalQuiz) {
      state.editingPersonalQuiz.questions = state.editingPersonalQuiz.questions || [];
      return { source: 'personal', title: state.editingPersonalQuiz.title || 'My Custom Quiz', questions: state.editingPersonalQuiz.questions };
    }
    return null;
  }

  window.sbSetText = (qi, val) => {
    const ctx = getStoryboardContext(); if (!ctx || !ctx.questions[qi]) return;
    const q = ctx.questions[qi];
    if (typeof q.questionText === 'object' && q.questionText !== null) { q.questionText.en = val; q.questionText.ms = val; }
    else q.questionText = val;
  };
  window.sbSetOpt = (qi, oi, val) => {
    const ctx = getStoryboardContext(); if (!ctx || !ctx.questions[qi]) return;
    const q = ctx.questions[qi];
    q.options = Array.isArray(q.options) ? q.options : ['', '', '', ''];
    if (typeof q.options[oi] === 'object' && q.options[oi] !== null) { q.options[oi].en = val; q.options[oi].ms = val; }
    else q.options[oi] = val;
  };
  window.sbSetCorrect = (qi, oi) => {
    const ctx = getStoryboardContext(); if (!ctx || !ctx.questions[qi]) return;
    ctx.questions[qi].correctIndex = oi; render();
  };
  window.sbSetVisual = (qi, eng) => {
    const ctx = getStoryboardContext(); if (!ctx || !ctx.questions[qi]) return;
    ctx.questions[qi].visualEngine = eng === 'none' ? '' : eng; render();
  };
  window.sbSetExplain = (qi, val) => {
    const ctx = getStoryboardContext(); if (!ctx || !ctx.questions[qi]) return;
    const q = ctx.questions[qi];
    if (typeof q.explanation === 'object' && q.explanation !== null) { q.explanation.en = val; q.explanation.ms = val; }
    else q.explanation = val;
  };
  window.sbMove = (qi, delta) => {
    const ctx = getStoryboardContext(); if (!ctx) return;
    const t = qi + delta; if (t < 0 || t >= ctx.questions.length) return;
    const tmp = ctx.questions[qi]; ctx.questions[qi] = ctx.questions[t]; ctx.questions[t] = tmp; render();
  };
  window.sbDuplicate = (qi) => {
    const ctx = getStoryboardContext(); if (!ctx || !ctx.questions[qi]) return;
    const copy = JSON.parse(JSON.stringify(ctx.questions[qi]));
    copy.id = 'q_' + Date.now();
    ctx.questions.splice(qi + 1, 0, copy); render();
  };
  window.sbDelete = (qi) => {
    const ctx = getStoryboardContext(); if (!ctx) return;
    ctx.questions.splice(qi, 1); render();
  };
  window.sbAddQuestion = () => {
    const ctx = getStoryboardContext(); if (!ctx) return;
    ctx.questions.push({
      id: 'q_' + Date.now(), type: 'multiple_choice', points: 15,
      questionText: ctx.source === 'course' ? { en: 'New question...', ms: 'Soalan baharu...' } : 'New question...',
      options: ctx.source === 'course'
        ? [{ en: 'Option A', ms: 'Pilihan A' }, { en: 'Option B', ms: 'Pilihan B' }, { en: 'Option C', ms: 'Pilihan C' }, { en: 'Option D', ms: 'Pilihan D' }]
        : ['Option A', 'Option B', 'Option C', 'Option D'],
      correctIndex: 0, explanation: '', visualEngine: '',
    });
    render();
  };
  window.sbPublishNow = async () => {
    const src = state.storyboardSource;
    state.storyboardSource = null;
    if (src === 'course') await saveEditedCourse();
    else if (src === 'personal') savePersonalQuiz();
  };
  window.sbPlayAll = () => {
    const ctx = getStoryboardContext(); if (!ctx || !ctx.questions.length) return showToast('Add at least 1 question first');
    startQuiz(ctx.questions, ctx.title, 'storyboard_preview');
  };
  window.sbPlayOne = (qi) => {
    const ctx = getStoryboardContext(); if (!ctx || !ctx.questions[qi]) return;
    startQuiz([ctx.questions[qi]], ctx.title + ' (#' + (qi + 1) + ')', 'storyboard_preview');
  };

  function renderQuizStoryboardBoard() {
    const ctx = getStoryboardContext();
    if (!ctx) { state.storyboardSource = null; return '<div class="card muted">No active quiz to preview.</div>'; }
    const qs = ctx.questions;
    const bulkEdit = Boolean(state.storyboardEditMode);
    const editIdx = typeof state.storyboardEditingIdx === 'number' ? state.storyboardEditingIdx : -1;

    return \`<div class="stitch-board-wrap">
      <div class="stitch-board-bar">
        <div class="row" style="gap:10px;flex-wrap:wrap">
          <button class="btn btn-sm" onclick="state.storyboardSource=null;render()">&larr; Back</button>
          <div>
            <strong style="font-size:15px">\${esc(ctx.title)}</strong>
            <div class="dim" style="font-size:11.5px">Live Student UI Preview Canvas &bull; \${qs.length} screen(s)</div>
          </div>
        </div>
        <div class="row" style="gap:8px;flex-wrap:wrap">
          <button class="tab-pill \${!bulkEdit?'active':''}" onclick="state.storyboardEditMode=false;state.storyboardEditingIdx=-1;render()">Live Quiz UI</button>
          <button class="tab-pill \${bulkEdit?'active':''}" onclick="state.storyboardEditMode=true;render()">Bulk Edit All</button>
          <button class="btn btn-sm" onclick="sbPlayAll()">Play Full Quiz</button>
          \${ctx.source !== 'demo' ? \`<button class="btn btn-sm btn-primary" onclick="sbPublishNow()">\${ctx.source==='course'?'Publish / Save Course':'Save My Quiz'}</button>\` : ''}
        </div>
      </div>

      <div class="stitch-board-grid">
        \${qs.map((q, qi) => {
          const pct = Math.max(10, Math.round(((qi + 1) / Math.max(1, qs.length)) * 100));
          const opts = Array.isArray(q.options) && q.options.length ? q.options : [];
          const isPairs = Array.isArray(q.pairs) && q.pairs.length > 0;
          const isOrder = !opts.length && !isPairs && Array.isArray(q.items) && q.items.length > 0;
          const eng = q.visualEngine || 'none';
          const isEditingThis = bulkEdit || editIdx === qi;
          const metaName = (BTX_TYPE_MAP[q.type] && BTX_TYPE_MAP[q.type].name) || q.displayTitle || q.type || 'Multiple Choice';

          return \`<div class="stitch-frame-col">
            <div class="stitch-frame-meta">
              <div class="row" style="gap:6px">
                <span class="tactile-xp-pill" style="padding:3px 9px;font-size:11px">#\${qi + 1}</span>
                <strong style="font-size:12.5px">\${esc(metaName)}</strong>
              </div>
              <div class="row" style="gap:6px">
                <button class="btn btn-sm \${isEditingThis && !bulkEdit ? 'btn-primary' : ''}" style="padding:4px 10px;font-size:11.5px" onclick="state.storyboardEditingIdx=(state.storyboardEditingIdx===\${qi}?-1:\${qi});render()">\${isEditingThis && !bulkEdit ? 'Done' : 'Edit'}</button>
                <button class="btn btn-sm" style="padding:4px 8px;font-size:11.5px" title="Delete screen" onclick="sbDelete(\${qi})">&times;</button>
              </div>
            </div>

            <div class="stitch-screen-card">
              \${isEditingThis ? \`
                <div class="row" style="justify-content:space-between">
                  <strong style="font-size:12.5px">Editing Screen #\${qi + 1}</strong>
                  <select style="padding:4px 8px;border-radius:8px;border:1px solid var(--border);background:var(--surface-solid);color:var(--text);font-size:11.5px" onchange="sbSetVisual(\${qi},this.value)">
                    <option value="none" \${eng==='none'?'selected':''}>Text Only</option>
                    <option value="svg" \${eng==='svg'?'selected':''}>2D SVG</option>
                    <option value="canvas2d" \${eng==='canvas2d'?'selected':''}>Canvas 2D</option>
                    <option value="three3d" \${eng==='three3d'?'selected':''}>3D Three.js</option>
                  </select>
                </div>
                <textarea rows="4" style="width:100%;padding:10px 11px;border-radius:11px;border:1px solid var(--border);background:var(--surface-solid);color:var(--text);font-family:inherit;font-size:13px;line-height:1.45;resize:vertical" oninput="sbSetText(\${qi},this.value)">\${esc(loc(q.questionText || q.question || ''))}</textarea>
                \${opts.map((opt, oi) => \`<div class="stitch-opt-row \${q.correctIndex===oi?'is-correct':''}">
                  <input type="radio" name="sb_cor_\${qi}" \${q.correctIndex===oi?'checked':''} onchange="sbSetCorrect(\${qi},\${oi})" title="Mark correct answer" />
                  <span class="mono dim" style="font-size:11px;font-weight:800">\${String.fromCharCode(65 + oi)}</span>
                  <input type="text" value="\${esc(loc(opt))}" oninput="sbSetOpt(\${qi},\${oi},this.value)" />
                </div>\`).join('')}
                <input type="text" placeholder="Explanation (optional)..." value="\${esc(loc(q.explanation || ''))}" oninput="sbSetExplain(\${qi},this.value)" style="padding:7px 10px;border-radius:10px;border:1px solid var(--border);background:var(--surface-solid);color:var(--text-muted);font-size:12px" />
              \` : \`
                <div class="tactile-topbar">
                  <span class="tactile-close-btn" style="cursor:default">&times;</span>
                  <div class="tactile-progress-track"><div class="tactile-progress-fill" style="width:\${pct}%"></div></div>
                  <div class="tactile-stat-group" style="font-size:11.5px;gap:6px">
                    <span class="tactile-stat-streak">4d</span>
                    <span class="tactile-stat-hearts">&#10084; 5</span>
                  </div>
                </div>

                <div class="tactile-topic-row">
                  <span class="tactile-topic-pill" style="font-size:10px;padding:3px 9px">\${esc(metaName)} &bull; \${qi + 1}/\${qs.length}</span>
                  <span class="tactile-xp-pill" style="font-size:10.5px;padding:3px 9px">+\${q.points || 15} XP</span>
                </div>

                <div class="tactile-speech-bubble">
                  \${renderRichText(q.questionText || q.question || '')}
                  \${renderQuestionVisualStage(q)}
                </div>

                <div>
                  \${opts.length ? opts.map((opt, oi) => {
                    const isRight = Array.isArray(q.correctIndices) ? q.correctIndices.includes(oi) : (q.correctIndex === oi);
                    return \`<div class="option-btn \${isRight ? 'correct' : ''}" style="cursor:default">
                      <span class="opt-num-badge">\${String.fromCharCode(65 + oi)}</span>
                      <span style="flex:1">\${renderRichText(opt)}</span>
                      <span class="radio-dot">\${isRight ? '&#10003;' : ''}</span>
                    </div>\`;
                  }).join('') : isPairs ? \`<div class="match-grid" style="gap:8px">
                    <div>\${q.pairs.map(p => \`<div class="match-node" style="padding:8px 10px;font-size:12px;margin-bottom:6px"><span>\${esc(loc(p.left))}</span><span class="match-dot filled"></span></div>\`).join('')}</div>
                    <div>\${q.pairs.map(p => \`<div class="match-node" style="padding:8px 10px;font-size:12px;margin-bottom:6px"><span class="match-dot filled"></span><span>\${esc(loc(p.right))}</span></div>\`).join('')}</div>
                  </div>\` : isOrder ? q.items.map((it, pos) => \`<div class="option-btn" style="cursor:default"><span class="opt-num-badge">\${pos + 1}</span><span style="flex:1">\${esc(loc(it))}</span></div>\`).join('') : \`<div class="field" style="margin:0"><input disabled placeholder="Student answer input..." value="\${esc(q.correctAnswer || '')}" /></div>\`}
                </div>

                <button class="tactile-cta-btn" type="button" onclick="sbPlayOne(\${qi})">Check Answer</button>
              \`}
            </div>
          </div>\`;
        }).join('')}

        <div class="stitch-add-card" style="min-height:420px;margin-top:32px" onclick="sbAddQuestion()">
          <strong style="font-size:32px;line-height:1">+</strong>
          <strong style="font-size:14px">Add New Screen</strong>
          <span style="font-size:12px">Append a new live quiz card</span>
        </div>
      </div>
    </div>\`;
  }

  function render() {
    window.state = state;
    const root = document.getElementById('appContent');
    let html = '';
    if (currentUser && state.onboardingMode) html = renderOnboardingPage();
    else if (state.activeQuiz) html = renderQuizEngine();
    else if (state.storyboardSource) html = renderQuizStoryboardBoard();
    else if (state.editingCourse) html = renderCourseEditor();
    else if (state.activeCourse) html = renderCourseWorkspace();
    else {
      const authLocked = ['my-quizzes', 'play', 'progress', 'profile', 'assignments', 'notifications', 'classroom', 'tools', 'discussions'];
      if (!currentUser && authLocked.includes(state.tab)) {
        html = renderSignInGate(document.getElementById('pageTitle')?.textContent || 'this feature');
      } else {
        switch (state.tab) {
          case 'dashboard': html = renderDashboard(); break;
          case 'courses': html = renderCoursesCatalog(); break;
          case 'assignments': html = renderAssignmentsHub(); break;
          case 'classroom': html = renderClassroomHub(); break;
          case 'tools': html = renderStudyToolsHub(); break;
          case 'discussions': html = renderDiscussionsHub(); break;
          case 'my-quizzes': html = renderPersonalQuizStudio(); break;
          case 'play': html = renderPlayHub(); break;
          case 'test-sandbox': html = renderTestSandbox(); break;
          case 'my-courses': case 'quiz-manager': html = renderMyCourses(); break;
          case 'question-bank': html = renderQuestionBankHub(); break;
          case 'media-library': html = renderMediaLibrary(); break;
          case 'shared-quizzes': html = renderSharedQuizzes(); break;
          case 'btx-studio': html = renderBtxStudio(); break;
          case 'validation': html = renderValidationCentre(); break;
          case 'users': html = renderUsers(); break;
          case 'analytics': html = renderAnalytics(); break;
          case 'audit-health': html = renderAuditAndHealth(); break;
          case 'notifications': html = renderNotifications(); break;
          case 'storage': html = renderStorage(); break;
          case 'progress': case 'settings': case 'profile': html = renderProgressOrProfile(); break;
          default: html = renderDashboard();
        }
      }
    }
    root.innerHTML = '<div class="page-enter">' + html + '</div>';
    mountQuizVisualizers();
  }
  window.render = render;

  async function init() {
    const sp = new URLSearchParams(location.search);
    if (sp.get('studioQuizBoard') === '1') {
      document.body.innerHTML = '<div style="padding:20px;background:var(--bg-canvas);min-height:100vh"><div style="display:grid;grid-template-columns:repeat(auto-fill,minmax(340px,1fr));gap:18px">' +
        BTX_61_TYPES.map((t, idx) => {
          const q = getSampleQuestionForType(t.id);
          const opts = Array.isArray(q.options) ? q.options : [];
          return '<div class="card" style="display:flex;flex-direction:column;gap:10px;padding:16px">' +
            '<div class="space-between"><div><strong style="font-size:13.5px">' + (idx + 1) + '. ' + esc(t.name) + '</strong><div class="dim" style="font-size:11px">@WebQuiz_' + esc(t.id) + ' &bull; ' + esc(t.category) + '</div></div>' +
            '<button class="btn btn-sm" onclick="window.parent&&window.parent.postMessage({type:&apos;studio_mention&apos;,id:&apos;WebQuiz_' + esc(t.id) + '&apos;},&apos;*&apos;)">@Mention</button></div>' +
            '<div class="tactile-speech-bubble" style="padding:12px;font-size:13px">' + renderRichText(q.questionText || q.question || '') + '</div>' +
            (opts.length ? opts.slice(0, 4).map((o, oi) => '<div class="option-btn' + (oi === q.correctIndex ? ' correct' : '') + '" style="padding:8px 10px;font-size:12px;margin:0"><span class="opt-num-badge">' + String.fromCharCode(65 + oi) + '</span><span>' + renderRichText(o) + '</span></div>').join('') : '<div class="muted" style="font-size:12px">Interactive ' + esc(t.name) + ' input UI</div>') +
          '</div>';
        }).join('') +
      '</div></div>';
      return;
    }
    if (sp.get('studioMode')) state.mode = sp.get('studioMode');
    if (sp.get('studioTab')) state.tab = sp.get('studioTab');
    if (sp.get('studioCourse')) {
      const cRes = await apiFetch('/api/learn/course?id=' + encodeURIComponent(sp.get('studioCourse'))).catch(() => null);
      if (cRes && cRes.ok && cRes.course) {
        state.activeCourse = cRes.course;
        state.tab = 'courses';
      }
    }
    const m = location.pathname.match(/^\\/quiz\\/([a-zA-Z0-9_-]+)$/);
    if (m) {
      const data = await apiFetch('/api/learn/share-quiz?id=' + encodeURIComponent(m[1]));
      if (data.ok && data.quiz) { startQuiz(data.quiz.questions || [], loc(data.quiz.title) || 'Shared Quiz', data.quiz.courseId || 'shared', m[1], data.quiz.settings || {}); return; }
      else showToast(data.error || 'Shared quiz unavailable');
    }
    render();
  }
  init();
</script>
</body>
</html>`;
}
