/* ============================================================================
   CloudeX Web Application Controller
   1:1 Feature & Layout parity with Flutter CloudeX (Home, Gallery, Library,
   Docs Space, Music Studio, Storage Manager, Folders, Recently Deleted,
   Private Vault, Profile & Settings, App Version).
   ============================================================================ */

(() => {
  const api = window.CloudeXApi;
  const QUOTA_8TB = 8 * 1024 * 1024 * 1024 * 1024;
  const FAV_KEY = 'cdx_web_favorites_v1';
  const RECENT_KEY = 'cdx_web_recent_v1';
  const FOLDERS_KEY = 'cdx_web_folders_v1';
  const VAULT_PIN_KEY = 'cdx_web_vault_pin_v1';
  const THEME_KEY = 'cdx_web_theme_v1';
  const ACCENT_KEY = 'cdx_web_accent_v1';

  const state = {
    session: api.getSession(),
    route: 'home',
    allFiles: [],
    galleryFilter: 'all',
    gallerySelectMode: false,
    selectedIds: new Set(),
    docsCategory: 'all',
    docsGrid: true,
    vaultUnlocked: false,
    favorites: new Set(loadJson(FAV_KEY, [])),
    recentPaths: loadJson(RECENT_KEY, []),
    customFolders: loadJson(FOLDERS_KEY, []),
    viewerList: [],
    viewerIdx: 0,
    audioCtx: null,
    eqFilters: [],
    currentTrack: null,
    otaInfo: null,
  };

  function loadJson(key, fallback) {
    try {
      const raw = localStorage.getItem(key);
      return raw ? JSON.parse(raw) : fallback;
    } catch (_) {
      return fallback;
    }
  }
  function saveJson(key, val) {
    try { localStorage.setItem(key, JSON.stringify(val)); } catch (_) {}
  }

  const $ = (id) => document.getElementById(id);
  const esc = (s) =>
    String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));

  /* ── Theme & Accent Initialization ── */
  function applySavedAppearance() {
    const theme = localStorage.getItem(THEME_KEY) || 'dark';
    document.documentElement.setAttribute('data-theme', theme);
    const btnTheme = $('btnToggleTheme');
    if (btnTheme) btnTheme.textContent = theme === 'dark' ? 'Dark' : 'Light';

    const accent = localStorage.getItem(ACCENT_KEY);
    if (accent) {
      document.documentElement.style.setProperty('--cx-accent', accent);
      document.querySelectorAll('#accentSwatches .cx-swatch').forEach((b) => {
        b.classList.toggle('active', b.dataset.accent === accent);
      });
    }
  }

  /* ── Routing ── */
  const ROUTES = ['home', 'photos', 'library', 'docs', 'music', 'storage', 'folders', 'trash', 'vault', 'profile', 'version'];
  const DOCK_MAP = { home: 0, photos: 1, library: 2 };

  function navigate(route, opts = {}) {
    if (!ROUTES.includes(route)) route = 'home';
    state.route = route;
    if (route === 'docs' && opts.category) state.docsCategory = opts.category;
    if (route === 'photos' && opts.filter) state.galleryFilter = opts.filter;

    ROUTES.forEach((r) => {
      const sec = $(`view-${r}`);
      if (sec) sec.style.display = r === route ? '' : 'none';
    });

    // Update Sidebar Rail active state
    document.querySelectorAll('.cx-rail-item[data-route]').forEach((btn) => {
      btn.classList.toggle('active', btn.dataset.route === route);
    });

    // Update Phone Floating Dock active state & sliding pill
    const dockIdx = DOCK_MAP[route];
    if (dockIdx !== undefined) {
      $('dockIndicator').style.transform = `translateX(${dockIdx * 100}%)`;
      document.querySelectorAll('.cx-dock-tab').forEach((t) => {
        t.classList.toggle('active', Number(t.dataset.dockIdx) === dockIdx);
      });
    }

    // Update Docs category pill highlight if switching to docs
    if (route === 'docs') {
      document.querySelectorAll('#docsCategoryRow .cx-filter-pill').forEach((p) => {
        p.classList.toggle('active', p.dataset.dcat === state.docsCategory);
      });
    }
    if (route === 'photos') {
      document.querySelectorAll('#galleryFilterRow .cx-filter-pill').forEach((p) => {
        p.classList.toggle('active', p.dataset.gfilter === state.galleryFilter);
      });
    }
    if (route === 'version' && !state.otaInfo) loadOtaInfo();

    renderCurrentView();
    window.scrollTo({ top: 0, behavior: 'instant' });
  }

  /* ── Active Files Helpers ── */
  const activeFiles = () => state.allFiles.filter((f) => !f.isVault && !f.isTrash);
  const vaultFiles = () => state.allFiles.filter((f) => f.isVault && !f.isTrash);
  const trashFiles = () => state.allFiles.filter((f) => f.isTrash);
  const mediaFiles = () => activeFiles().filter((f) => f.category === 'photo' || f.category === 'video');
  const audioFiles = () => activeFiles().filter((f) => f.category === 'audio');
  const docFiles = () => activeFiles().filter((f) => f.category === 'doc');

  function setActivityCapsule({ active, title = '', trailing = '', mode = 'upload' }) {
    const slot = $('activityIslandSlot');
    const homeSec = $('view-home');
    if (!active) {
      slot.classList.remove('active');
      homeSec.classList.remove('cx-home-lit');
      return;
    }
    $('islandTitle').textContent = title;
    $('islandTrailing').textContent = trailing;
    slot.classList.add('active');
    homeSec.classList.add('cx-home-lit');
  }

  /* ── Greeting & Session Chrome ── */
  function renderChrome() {
    const hr = new Date().getHours();
    $('greetingSub').textContent = hr < 12 ? 'Good morning' : hr < 18 ? 'Good afternoon' : 'Good evening';

    const s = state.session;
    const isConnected = Boolean(s && s.hfToken && s.repoId);
    const name = s ? (s.username || s.displayName || 'User') : 'Guest';
    $('greetingName').textContent = name;
    $('railUserLabel').textContent = s ? (s.displayName || s.username || 'Account') : 'Sign In';

    const pill = $('btnStatusPill');
    pill.className = `cx-status-pill ${isConnected ? 'connected' : ''}`;
    $('statusLabel').textContent = isConnected ? 'Connected' : 'Offline';

    const avatar = $('btnAppBarAvatar');
    if (s) {
      const initials = name.trim().split(/\s+/).slice(0, 2).map((w) => w[0]?.toUpperCase() || '').join('') || 'U';
      avatar.textContent = initials;
      avatar.classList.add('signed-in');
    } else {
      avatar.classList.remove('signed-in');
      avatar.innerHTML = '<svg viewBox="0 0 24 24" fill="currentColor" width="18" height="18"><path d="M12 12a4.5 4.5 0 1 0-4.5-4.5A4.5 4.5 0 0 0 12 12Zm0 2c-4.2 0-7.5 2.1-7.5 4.8V20h15v-1.2c0-2.7-3.3-4.8-7.5-4.8Z"/></svg>';
    }

    // Profile screen sync
    $('profileCardName').textContent = s ? (s.displayName || s.username) : 'Guest Account';
    $('profileCardSub').textContent = isConnected
      ? `${s.email ? s.email + ' · ' : ''}${s.repoId}`
      : 'Sign in to sync your live CloudeX Cloud Storage';
    $('btnProfileAuth').textContent = s ? 'Switch' : 'Sign In';
    $('profileSignOutGroup').style.display = s ? '' : 'none';
  }

  /* ── Storage Stats Calculation (matches home_screen.dart _buildStorageCard) ── */
  function computeStorageStats() {
    const list = activeFiles();
    let total = 0, photos = 0, videos = 0, docs = 0, audio = 0;
    for (const f of list) {
      total += f.size || 0;
      if (f.category === 'photo') photos += f.size || 0;
      else if (f.category === 'video') videos += f.size || 0;
      else if (f.category === 'audio') audio += f.size || 0;
      else docs += f.size || 0;
    }
    const free = Math.max(0, QUOTA_8TB - total);
    const freeLabel = total <= 0
      ? '8 TB'
      : free >= 1024 ** 4
        ? `${Math.min(7.99, Math.floor((free / 1024 ** 4) * 100) / 100).toFixed(2)} TB`
        : api.formatBytes(free);
    const frac = total > 0 ? Math.max(0.03, Math.min(1, total / QUOTA_8TB)) : 0;
    return { total, photos, videos, docs, audio, count: list.length, freeLabel, frac };
  }

  function renderStorageSummaries() {
    const st = computeStorageStats();
    const totalFmt = api.formatBytes(st.total);
    $('homeUsedStorage').textContent = totalFmt;
    $('homeStorageSub').textContent = `${st.freeLabel} free · ${st.count} ${st.count === 1 ? 'file' : 'files'}`;
    $('homeStorageBar').style.width = `${(st.frac * 100).toFixed(1)}%`;
    $('szPhotos').textContent = api.formatBytes(st.photos);
    $('szVideos').textContent = api.formatBytes(st.videos);
    $('szDocs').textContent = api.formatBytes(st.docs);
    $('szAudio').textContent = api.formatBytes(st.audio);

    $('railStorageUsed').textContent = totalFmt;
    $('railStorageFill').style.width = `${(st.frac * 100).toFixed(1)}%`;
    $('railPhotosCount').textContent = String(mediaFiles().length);
    $('railTrashCount').textContent = String(trashFiles().length);
  }

  /* ── HOME: Shaped Recent Cards (Phone) & Recent Panel (Tablet/PC) ── */
  function getRecentList() {
    const files = activeFiles();
    if (!files.length) return [];
    const byPath = new Map(files.map((f) => [f.path, f]));
    const ordered = [];
    for (const p of state.recentPaths) {
      if (byPath.has(p)) ordered.push(byPath.get(p));
    }
    for (const f of files) {
      if (!ordered.includes(f)) ordered.push(f);
    }
    return ordered.slice(0, 10);
  }

  function recordOpened(file) {
    state.recentPaths = [file.path, ...state.recentPaths.filter((p) => p !== file.path)].slice(0, 20);
    saveJson(RECENT_KEY, state.recentPaths);
  }

  function docBarColor(ext) {
    if (ext === 'pdf') return '#DC2626';
    if (['doc', 'docx'].includes(ext)) return '#2563EB';
    if (['xls', 'xlsx', 'csv'].includes(ext)) return '#16A34A';
    if (['ppt', 'pptx'].includes(ext)) return '#EA580C';
    return '#475569';
  }

  function renderHomeRecent() {
    const recent = getRecentList();
    const phoneEl = $('homeRecentPhone');
    const tabletEl = $('homeRecentTablet');

    if (!recent.length) {
      const emptyMsg = state.session?.repoId
        ? 'Files you open will appear here.'
        : 'Sign in to view your live cloud files.';
      phoneEl.innerHTML = `<div style="color:var(--cx-muted);font-size:13px;padding:8px 0;">${emptyMsg}</div>`;
      tabletEl.innerHTML = `<div style="background:var(--cx-surface-2);border:1px solid var(--cx-border);border-radius:14px;padding:18px 14px;color:var(--cx-text-2);font-size:12.5px;">${emptyMsg}</div>`;
      return;
    }

    // Phone Shaped Cards (exact 5 shapes from home_screen.dart _buildShapedRecentPreview)
    phoneEl.innerHTML = recent.map((f) => {
      const isApk = ['apk', 'aab', 'xapk'].includes(f.ext);
      let typeClass = 'type-doc';
      let thumbHtml = '';
      if (f.category === 'video') {
        typeClass = 'type-video';
        thumbHtml = `<div class="cx-shaped-video"><div style="width:100%;height:100%;display:grid;place-items:center;color:#9CA3AF;"><svg viewBox="0 0 24 24" fill="currentColor" width="32" height="32"><path d="M8 5v14l11-7z"/></svg></div><span class="cx-media-dur">VIDEO</span></div>`;
      } else if (f.category === 'photo') {
        typeClass = 'type-photo';
        thumbHtml = `<div class="cx-shaped-photo"><img src="${esc(f.downloadUrl)}" loading="lazy" alt="${esc(f.filename)}" onerror="this.style.display='none'" /></div>`;
      } else if (f.category === 'audio') {
        typeClass = 'type-audio';
        thumbHtml = `<div class="cx-shaped-vinyl"><div class="cx-shaped-vinyl-core"><svg viewBox="0 0 24 24" fill="currentColor" width="20" height="20"><path d="M9 18a3 3 0 1 1-2-2.83V6l11-2v9.17A3 3 0 1 1 16 16V7.5l-7 1.27V18Z"/></svg></div></div>`;
      } else if (isApk) {
        typeClass = 'type-apk';
        const isCdx = f.filename.toLowerCase().includes('cloudex');
        thumbHtml = `<div class="cx-shaped-apk ${isCdx ? 'is-cloudex' : ''}"><svg viewBox="0 0 24 24" fill="currentColor" width="36" height="36"><path d="M6.5 19h11a4.5 4.5 0 0 0 .9-8.9A6 6 0 0 0 6.7 8.4 4.5 4.5 0 0 0 6.5 19Z"/></svg></div>`;
      } else {
        typeClass = 'type-doc';
        const bar = docBarColor(f.ext);
        thumbHtml = `<div class="cx-shaped-paper"><div class="cx-paper-bar" style="background:${bar};"></div><div class="cx-paper-line" style="width:100%;background:#CBD5E1;"></div><div class="cx-paper-line" style="width:78%;"></div><div class="cx-paper-line" style="width:62%;"></div><div class="cx-paper-ext">${esc((f.ext || 'DOC').toUpperCase().slice(0, 4))}</div></div>`;
      }
      return `
        <div class="cx-shaped-card ${typeClass}" data-open-path="${esc(f.path)}">
          <div class="cx-shaped-thumb">${thumbHtml}</div>
          <div class="cx-shaped-title">${esc(f.filename)}</div>
          <div class="cx-shaped-sub">${api.formatBytes(f.size)} · ${esc((f.ext || 'FILE').toUpperCase())}</div>
        </div>
      `;
    }).join('');

    // Tablet/PC Recent Panel (5 rows, matches _buildTabletRecentPanel)
    tabletEl.innerHTML = recent.slice(0, 5).map((f) => `
      <div class="cx-recent-row" data-open-path="${esc(f.path)}">
        <div class="cx-recent-row-ico">${categorySvg(f.category, 16)}</div>
        <div class="cx-recent-row-info">
          <div class="cx-recent-row-name">${esc(f.filename)}</div>
          <div class="cx-recent-row-meta">${api.formatBytes(f.size)} · ${esc((f.ext || 'FILE').toUpperCase())}</div>
        </div>
        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" width="14" height="14" style="color:var(--cx-muted);"><path d="m9 18 6-6-6-6"/></svg>
      </div>
    `).join('');

    bindOpenHandlers(phoneEl);
    bindOpenHandlers(tabletEl);
  }

  function categorySvg(cat, size = 18) {
    if (cat === 'photo' || cat === 'video') {
      return `<svg viewBox="0 0 24 24" fill="currentColor" width="${size}" height="${size}"><path d="M4 5a2 2 0 0 1 2-2h12a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V5Z"/></svg>`;
    }
    if (cat === 'audio') {
      return `<svg viewBox="0 0 24 24" fill="currentColor" width="${size}" height="${size}"><path d="M9 18a3 3 0 1 1-2-2.83V6l11-2v9.17A3 3 0 1 1 16 16V7.5l-7 1.27V18Z"/></svg>`;
    }
    return `<svg viewBox="0 0 24 24" fill="currentColor" width="${size}" height="${size}"><path d="M6 2h8l5 5v13a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2Z"/></svg>`;
  }

  /* ── GALLERY (Photos Tab — Month-grouped timeline + Multi-select) ── */
  function renderGallery() {
    let list = mediaFiles();
    if (state.galleryFilter === 'photos') list = list.filter((f) => f.category === 'photo');
    else if (state.galleryFilter === 'videos') list = list.filter((f) => f.category === 'video');
    else if (state.galleryFilter === 'favorites') list = list.filter((f) => state.favorites.has(f.id));

    const el = $('galleryTimeline');
    const selBar = $('gallerySelectionBar');
    selBar.classList.toggle('visible', state.gallerySelectMode);
    $('selectionCountTxt').textContent = `${state.selectedIds.size} selected`;
    $('btnToggleSelect').textContent = state.gallerySelectMode ? 'Done' : 'Select';

    if (!list.length) {
      el.innerHTML = `<div class="cx-empty">
        <svg viewBox="0 0 24 24" fill="currentColor"><path d="M4 5a2 2 0 0 1 2-2h12a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V5Z"/></svg>
        <h4>No media found</h4>
        <p>Tap + to upload photos and videos to your cloud gallery.</p>
      </div>`;
      return;
    }

    // Group by Month Year (exact DateFormat('MMMM yyyy'))
    const groups = new Map();
    for (const f of list) {
      const d = new Date(f.createdAt || Date.now());
      const key = d.toLocaleDateString('en-US', { month: 'long', year: 'numeric' });
      if (!groups.has(key)) groups.set(key, []);
      groups.get(key).push(f);
    }

    let html = '';
    for (const [month, items] of groups.entries()) {
      html += `<div class="cx-month-title">${esc(month)}</div><div class="cx-gallery-grid">`;
      for (const f of items) {
        const isFav = state.favorites.has(f.id);
        const isSel = state.selectedIds.has(f.id);
        html += `
          <div class="cx-media-cell ${isSel ? 'selected' : ''}" data-media-id="${esc(f.id)}">
            ${f.category === 'video'
              ? `<video src="${esc(f.downloadUrl)}#t=0.5" preload="metadata" muted playsinline></video><span class="cx-media-dur">VIDEO</span>`
              : `<img src="${esc(f.downloadUrl)}" loading="lazy" alt="${esc(f.filename)}" />`}
            ${isFav && !state.gallerySelectMode ? '<span class="cx-media-fav">♥</span>' : ''}
            ${state.gallerySelectMode ? `<span class="cx-media-check">${isSel ? '✓' : ''}</span>` : ''}
          </div>
        `;
      }
      html += '</div>';
    }
    el.innerHTML = html;

    el.querySelectorAll('.cx-media-cell').forEach((cell) => {
      cell.addEventListener('click', () => {
        const id = cell.dataset.mediaId;
        if (state.gallerySelectMode) {
          if (state.selectedIds.has(id)) state.selectedIds.delete(id);
          else state.selectedIds.add(id);
          renderGallery();
        } else {
          const idx = list.findIndex((x) => x.id === id);
          if (idx >= 0) openMediaViewer(list, idx);
        }
      });
    });
  }

  /* ── LIBRARY (Exact 13 Rows from library_screen.dart) ── */
  function renderLibrary() {
    const files = activeFiles();
    const photosCount = files.filter((f) => f.category === 'photo').length;
    const videosCount = files.filter((f) => f.category === 'video').length;
    const audioCount = audioFiles().length;
    const docsCount = docFiles().length;
    const archivesCount = files.filter((f) => ['zip', 'rar', '7z', 'tar', 'gz'].includes(f.ext)).length;
    const apkCount = files.filter((f) => f.ext === 'apk').length;
    const favCount = files.filter((f) => state.favorites.has(f.id)).length;
    const foldersCount = new Set([...state.customFolders, ...files.map((f) => f.folderName).filter(Boolean)]).size;
    const tCount = trashFiles().length;
    const vCount = vaultFiles().length;

    const itemText = (n, s = 'item', p = 'items') => `${n} ${n === 1 ? s : p}`;

    const rows = [
      { title: 'Folders', count: itemText(foldersCount, 'folder', 'folders'), color: '#38BDF8', action: () => navigate('folders'), ico: 'folder' },
      { title: 'Photos', count: itemText(photosCount), color: '#10B981', action: () => navigate('photos', { filter: 'photos' }), ico: 'photo' },
      { title: 'Videos', count: itemText(videosCount), color: '#3B82F6', action: () => navigate('photos', { filter: 'videos' }), ico: 'video' },
      { title: 'Audio', count: itemText(audioCount), color: '#EC4899', action: () => navigate('music'), ico: 'music' },
      { title: 'Documents', count: itemText(docsCount), color: '#8B5CF6', action: () => navigate('docs', { category: 'all' }), ico: 'doc' },
      { title: 'Archives', count: itemText(archivesCount), color: '#06B6D4', action: () => navigate('docs', { category: 'archives' }), ico: 'archive' },
      { title: 'APK Packages', count: itemText(apkCount), color: '#F59E0B', action: () => navigate('docs', { category: 'apk' }), ico: 'apk' },
      { title: 'Downloads', count: 'In browser', color: '#14B8A6', action: () => api.showToast('Files download directly to your browser Downloads folder.', 'info'), ico: 'download' },
      { title: 'Favorites', count: itemText(favCount), color: '#F43F5E', action: () => navigate('photos', { filter: 'favorites' }), ico: 'heart' },
      { title: 'Friends & Sharing', count: 'Cloudhat Chat', color: '#6366F1', href: '../cloudhat/index.html', ico: 'people' },
      { title: 'Recently Deleted', count: itemText(tCount), color: '#EF4444', action: () => navigate('trash'), ico: 'trash' },
      { title: 'Private Vault', count: state.vaultUnlocked ? itemText(vCount) : '', color: '#64748B', action: () => navigate('vault'), ico: 'vault' },
      { title: 'CloudeX Learn', count: 'Courses & Quizzes', color: '#EAB308', href: '../cloudearn/index.html', ico: 'book' },
    ];

    const grid = $('libraryRowsGrid');
    grid.innerHTML = rows.map((r, i) => {
      const tag = r.href ? `a href="${r.href}"` : `button type="button" data-lib-idx="${i}"`;
      const end = r.href ? '</a>' : '</button>';
      return `
        <${tag} class="cx-lib-row">
          <span class="cx-lib-row-ico" style="color:${r.color};">${libIconSvg(r.ico)}</span>
          <span class="cx-lib-row-title">${r.title}</span>
          ${r.count ? `<span class="cx-lib-row-count">${esc(r.count)}</span>` : ''}
          <span class="cx-lib-row-chev"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" width="16" height="16"><path d="m9 18 6-6-6-6"/></svg></span>
        ${end}
      `;
    }).join('');

    grid.querySelectorAll('button[data-lib-idx]').forEach((btn) => {
      btn.addEventListener('click', () => rows[Number(btn.dataset.libIdx)].action());
    });
  }

  function libIconSvg(k) {
    const m = {
      folder: '&#xf435;',
      photo: '&#xf768;',
      video: '&#xf4cd;',
      music: '&#xf46c;',
      doc: '&#xf639;',
      archive: '&#xf4e2;',
      apk: '&#xf61c;',
      download: '&#xf4ec;',
      heart: '&#xf443;',
      people: '&#xf741;',
      trash: '&#xf4c5;',
      vault: '&#xf6ff;',
      book: '&#xf3e8;',
    };
    return `<i class="ci" style="font-size:23px;">${m[k] || m.doc}</i>`;
  }

  /* ── DOCS SPACE (Grid/List + 9 exact categories from docs_space_screen.dart) ── */
  const DOC_CAT_EXTS = {
    pdf: ['pdf'],
    word: ['doc', 'docx', 'rtf', 'odt'],
    excel: ['xls', 'xlsx', 'csv', 'tsv', 'ods'],
    slides: ['ppt', 'pptx', 'odp', 'key'],
    notes: ['txt', 'md', 'log', 'json'],
    code: ['dart', 'py', 'js', 'ts', 'html', 'css', 'json', 'xml', 'yaml', 'yml', 'sql', 'sh', 'java', 'kt', 'swift', 'c', 'cpp', 'go', 'rs'],
    archives: ['zip', 'rar', '7z', 'tar', 'gz', 'btx'],
    apk: ['apk', 'aab', 'xapk'],
  };

  function renderDocs() {
    let list = docFiles();
    if (state.docsCategory !== 'all') {
      const allowed = DOC_CAT_EXTS[state.docsCategory] || [];
      list = list.filter((f) => allowed.includes(f.ext));
    }
    $('btnDocsToggleLayout').textContent = state.docsGrid ? 'List' : 'Grid';
    const el = $('docsContainer');

    if (!list.length) {
      el.innerHTML = `<div class="cx-empty"><h4>No documents in this category</h4><p>Upload PDF, Word, Excel, Slides, Code, or Archives using +.</p></div>`;
      return;
    }

    if (state.docsGrid) {
      el.innerHTML = `<div class="cx-docs-grid">${list.map((f) => {
        const bar = docBarColor(f.ext);
        return `
          <div class="cx-doc-card" data-open-path="${esc(f.path)}">
            <div style="width:42px;height:42px;border-radius:11px;background:${bar}22;color:${bar};display:grid;place-items:center;font-weight:800;font-size:11px;">${esc((f.ext || 'DOC').toUpperCase().slice(0, 4))}</div>
            <div class="cx-file-name">${esc(f.filename)}</div>
            <div class="cx-file-sub">${api.formatBytes(f.size)}</div>
          </div>
        `;
      }).join('')}</div>`;
    } else {
      el.innerHTML = `<div class="cx-file-list">${list.map(renderStandardFileRow).join('')}</div>`;
    }
    bindOpenHandlers(el);
    bindFileActionHandlers(el);
  }

  function renderStandardFileRow(f) {
    const bar = f.category === 'audio' ? '#EC4899' : f.category === 'photo' ? '#10B981' : f.category === 'video' ? '#3B82F6' : docBarColor(f.ext);
    return `
      <div class="cx-file-row" data-open-path="${esc(f.path)}">
        <div class="cx-file-ico" style="background:${bar}22;color:${bar};">${esc((f.ext || f.category).toUpperCase().slice(0, 4))}</div>
        <div class="cx-file-meta">
          <div class="cx-file-name">${esc(f.filename)}</div>
          <div class="cx-file-sub">${api.formatBytes(f.size)} · ${esc(f.folderName || f.category)}</div>
        </div>
        <div class="cx-file-actions">
          <button class="cx-icon-chip" data-act="rename" data-path="${esc(f.path)}" title="Rename">✎</button>
          <button class="cx-icon-chip" data-act="vault" data-path="${esc(f.path)}" title="Move to Private Vault">🔒</button>
          <button class="cx-icon-chip danger" data-act="trash" data-path="${esc(f.path)}" title="Move to Recently Deleted">🗑</button>
        </div>
      </div>
    `;
  }

  /* ── MUSIC STUDIO + Live 5-Band Web Audio EQ + Floating Mini Player ── */
  function initAudioEq() {
    if (state.audioCtx) return;
    const audio = $('studioAudio');
    const Ctx = window.AudioContext || window.webkitAudioContext;
    if (!Ctx) return;
    const ctx = new Ctx();
    const src = ctx.createMediaElementSource(audio);
    const freqs = [60, 230, 910, 3600, 14000];
    const filters = freqs.map((hz) => {
      const f = ctx.createBiquadFilter();
      f.type = 'peaking';
      f.frequency.value = hz;
      f.Q.value = 1.1;
      f.gain.value = 0;
      return f;
    });
    src.connect(filters[0]);
    for (let i = 0; i < filters.length - 1; i++) filters[i].connect(filters[i + 1]);
    filters[filters.length - 1].connect(ctx.destination);
    state.audioCtx = ctx;
    state.eqFilters = filters;
  }

  let _lyricsLines = [];
  function parseLrc(raw) {
    const out = [];
    for (const line of String(raw || '').split(/\r?\n/)) {
      const m = line.match(/\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?\](.*)/);
      if (m) {
        const sec = parseInt(m[1], 10) * 60 + parseInt(m[2], 10) + (m[3] ? parseInt(m[3].padEnd(3, '0'), 10) / 1000 : 0);
        const text = m[4].trim();
        if (text) out.push({ time: sec, text });
      }
    }
    return out.sort((a, b) => a.time - b.time);
  }

  async function loadLyricsForTrack(file) {
    const stage = $('lyricsSyncedStage');
    if (!stage || !file) return;
    _lyricsLines = [];
    const base = file.path.replace(/\.[^.]+$/, '').toLowerCase();
    const lrcFile = state.allFiles.find((f) => f.path.toLowerCase() === `${base}.lrc` || f.filename.toLowerCase() === `${file.filename.replace(/\.[^.]+$/, '')}.lrc`.toLowerCase());
    if (!lrcFile) {
      stage.innerHTML = `<span style="opacity:0.7;">No synced .lrc found for <strong>${esc(file.filename)}</strong>. Click "Edit / Paste LRC" to add synced lyrics.</span>`;
      return;
    }
    try {
      const res = await fetch(lrcFile.downloadUrl, {
        headers: state.session?.hfToken ? { Authorization: `Bearer ${state.session.hfToken}` } : {},
      });
      const raw = await res.text();
      if ($('lyricsEditorInput')) $('lyricsEditorInput').value = raw;
      _lyricsLines = parseLrc(raw);
      renderSyncedLyrics(0);
    } catch (_) {
      stage.textContent = 'Could not load .lrc file.';
    }
  }

  function renderSyncedLyrics(currentTime) {
    const stage = $('lyricsSyncedStage');
    if (!stage || !_lyricsLines.length) return;
    let activeIdx = 0;
    for (let i = 0; i < _lyricsLines.length; i++) {
      if (currentTime >= _lyricsLines[i].time) activeIdx = i;
    }
    stage.innerHTML = _lyricsLines.map((l, idx) => `
      <div data-lrc-t="${l.time}" style="cursor:pointer;padding:2px 4px;border-radius:6px;transition:all .18s;${idx === activeIdx ? 'color:var(--cx-text);font-weight:700;font-size:15.5px;background:rgba(236,72,153,0.12);' : 'opacity:0.55;'}">${esc(l.text)}</div>
    `).join('');
    stage.querySelectorAll('[data-lrc-t]').forEach((row) => {
      row.addEventListener('click', () => {
        const audio = $('studioAudio');
        if (audio) audio.currentTime = parseFloat(row.dataset.lrcT) || 0;
      });
    });
  }

  function playAudioTrack(file) {
    recordOpened(file);
    state.currentTrack = file;
    const audio = $('studioAudio');
    try { initAudioEq(); if (state.audioCtx?.state === 'suspended') state.audioCtx.resume(); } catch (_) {}
    audio.src = file.downloadUrl;
    audio.play().catch(() => {});
    $('musicNowTitle').textContent = file.filename;
    $('miniTrackTitle').textContent = file.filename;
    $('floatingMiniPlayer').classList.add('visible');
    loadLyricsForTrack(file);
    renderMusic();
  }

  function renderMusic() {
    const tracks = audioFiles();
    const el = $('musicTrackList');
    if (!tracks.length) {
      el.innerHTML = `<div class="cx-empty"><h4>No audio tracks yet</h4><p>Upload MP3, FLAC, WAV, or M4A tracks using +.</p></div>`;
      return;
    }
    el.innerHTML = tracks.map((f) => {
      const playing = state.currentTrack?.id === f.id;
      return `
        <div class="cx-file-row" data-play-path="${esc(f.path)}" style="${playing ? 'border-color:#EC4899;' : ''}">
          <div class="cx-file-ico" style="background:rgba(236,72,153,0.18);color:#EC4899;">${playing ? '▶' : '♪'}</div>
          <div class="cx-file-meta">
            <div class="cx-file-name">${esc(f.filename)}</div>
            <div class="cx-file-sub">${api.formatBytes(f.size)} · ${esc(f.ext.toUpperCase())}</div>
          </div>
          <div class="cx-file-actions">
            <button class="cx-icon-chip danger" data-act="trash" data-path="${esc(f.path)}" title="Delete">🗑</button>
          </div>
        </div>
      `;
    }).join('');

    el.querySelectorAll('[data-play-path]').forEach((row) => {
      row.addEventListener('click', (e) => {
        if (e.target.closest('button')) return;
        const f = tracks.find((x) => x.path === row.dataset.playPath);
        if (f) playAudioTrack(f);
      });
    });
    bindFileActionHandlers(el);
  }

  /* ── STORAGE MANAGER ── */
  function renderStorageManager() {
    const st = computeStorageStats();
    $('storageManagerBody').innerHTML = `
      <div class="liquid-glass cx-storage-card" style="margin-bottom:14px;cursor:default;">
        <div class="cx-storage-label">Total Cloud Usage</div>
        <div class="cx-storage-usage">
          <span class="cx-storage-num">${api.formatBytes(st.total)}</span>
          <span class="cx-storage-cap">of 8 TB</span>
        </div>
        <div class="cx-storage-sub">${st.freeLabel} available · ${st.count} files · ${trashFiles().length} in Recently Deleted</div>
        <div class="cx-storage-track"><div class="cx-storage-fill" style="width:${(st.frac * 100).toFixed(1)}%;"></div></div>
      </div>
      <div class="cx-settings-group">
        <div class="cx-setting-row"><div><h4>Photos</h4><p>${activeFiles().filter((f) => f.category === 'photo').length} items</p></div><strong>${api.formatBytes(st.photos)}</strong></div>
        <div class="cx-setting-row"><div><h4>Videos</h4><p>${activeFiles().filter((f) => f.category === 'video').length} items</p></div><strong>${api.formatBytes(st.videos)}</strong></div>
        <div class="cx-setting-row"><div><h4>Documents &amp; Archives</h4><p>${docFiles().length} items</p></div><strong>${api.formatBytes(st.docs)}</strong></div>
        <div class="cx-setting-row"><div><h4>Audio &amp; Music</h4><p>${audioFiles().length} items</p></div><strong>${api.formatBytes(st.audio)}</strong></div>
        <div class="cx-setting-row" style="cursor:pointer;" id="btnStorageGoTrash"><div><h4 style="color:#EF4444;">Recently Deleted</h4><p>${trashFiles().length} recoverable items</p></div><span style="color:var(--cx-muted);">Open ›</span></div>
      </div>
    `;
    $('btnStorageGoTrash')?.addEventListener('click', () => navigate('trash'));
  }

  /* ── FOLDERS ── */
  function renderFolders() {
    const files = activeFiles();
    const map = new Map();
    for (const name of state.customFolders) map.set(name, []);
    for (const f of files) {
      if (f.folderName) {
        if (!map.has(f.folderName)) map.set(f.folderName, []);
        map.get(f.folderName).push(f);
      }
    }
    const el = $('foldersContainer');
    if (!map.size) {
      el.innerHTML = `<div class="cx-empty"><h4>No folders yet</h4><p>Create a folder to organize your cloud files.</p></div>`;
      return;
    }
    el.innerHTML = [...map.entries()].map(([name, items]) => `
      <div class="cx-file-row">
        <div class="cx-file-ico" style="background:rgba(56,189,248,0.16);color:#38BDF8;">📁</div>
        <div class="cx-file-meta">
          <div class="cx-file-name">${esc(name)}</div>
          <div class="cx-file-sub">${items.length} ${items.length === 1 ? 'item' : 'items'}</div>
        </div>
      </div>
    `).join('');
  }

  /* ── RECENTLY DELETED (Trash — Restore & Permanent Delete) ── */
  function renderTrash() {
    const list = trashFiles();
    const el = $('trashContainer');
    if (!list.length) {
      el.innerHTML = `<div class="cx-empty"><h4>Recently Deleted is empty</h4><p>Deleted files stay here so you can restore them anytime.</p></div>`;
      return;
    }
    el.innerHTML = list.map((f) => `
      <div class="cx-file-row">
        <div class="cx-file-ico" style="background:rgba(239,68,68,0.16);color:#EF4444;">${esc((f.ext || 'FILE').toUpperCase().slice(0, 4))}</div>
        <div class="cx-file-meta">
          <div class="cx-file-name">${esc(f.filename)}</div>
          <div class="cx-file-sub">${api.formatBytes(f.size)} · In Trash</div>
        </div>
        <div class="cx-file-actions">
          <button class="cx-filter-pill" data-restore="${esc(f.path)}" style="padding:6px 12px;font-size:12px;">Restore</button>
          <button class="cx-icon-chip danger" data-purge="${esc(f.path)}" title="Delete Permanently">✕</button>
        </div>
      </div>
    `).join('');

    el.querySelectorAll('[data-restore]').forEach((b) => {
      b.addEventListener('click', async () => {
        try {
          setActivityCapsule({ active: true, title: 'Restoring file…', trailing: '' });
          await api.restoreFromTrash(state.session, b.dataset.restore);
          api.showToast('File restored from Recently Deleted.');
          await syncCloudFiles();
        } catch (err) {
          api.showToast(err.message, 'error');
        } finally {
          setActivityCapsule({ active: false });
        }
      });
    });

    el.querySelectorAll('[data-purge]').forEach((b) => {
      b.addEventListener('click', async () => {
        if (!confirm('Permanently delete this file from Hugging Face?')) return;
        try {
          setActivityCapsule({ active: true, title: 'Deleting permanently…', trailing: '' });
          await api.deleteCloudFile(state.session, b.dataset.purge);
          api.showToast('Deleted permanently.');
          await syncCloudFiles();
        } catch (err) {
          api.showToast(err.message, 'error');
        } finally {
          setActivityCapsule({ active: false });
        }
      });
    });
  }

  /* ── PRIVATE VAULT (PIN Lock / Unlock) ── */
  function renderVault() {
    const savedPin = localStorage.getItem(VAULT_PIN_KEY);
    $('vaultPinHint').textContent = savedPin
      ? 'Enter your PIN to unlock Private Vault.'
      : 'First time? Set a 4-digit PIN to protect Private Vault.';
    $('vaultPinGate').style.display = state.vaultUnlocked ? 'none' : '';
    $('vaultFileList').style.display = state.vaultUnlocked ? '' : 'none';
    $('btnLockVault').style.display = state.vaultUnlocked ? '' : 'none';

    if (!state.vaultUnlocked) return;
    const list = vaultFiles();
    const el = $('vaultFileList');
    if (!list.length) {
      el.innerHTML = `<div class="cx-empty"><h4>Private Vault is empty</h4><p>Move sensitive photos or documents here from Gallery or Docs.</p></div>`;
      return;
    }
    el.innerHTML = list.map((f) => `
      <div class="cx-file-row" data-open-path="${esc(f.path)}">
        <div class="cx-file-ico" style="background:rgba(100,116,139,0.22);color:#94A3B8;">🔒</div>
        <div class="cx-file-meta">
          <div class="cx-file-name">${esc(f.filename)}</div>
          <div class="cx-file-sub">${api.formatBytes(f.size)} · Vault</div>
        </div>
        <div class="cx-file-actions">
          <button class="cx-filter-pill" data-unvault="${esc(f.path)}" style="padding:6px 12px;font-size:12px;">Move Out</button>
        </div>
      </div>
    `).join('');
    bindOpenHandlers(el);
    el.querySelectorAll('[data-unvault]').forEach((b) => {
      b.addEventListener('click', async (e) => {
        e.stopPropagation();
        const oldPath = b.dataset.unvault;
        const newPath = oldPath.replace(/^vault\//, 'uploads/');
        try {
          setActivityCapsule({ active: true, title: 'Moving out of Vault…', trailing: '' });
          await api.moveOrRenameCloudFile(state.session, oldPath, newPath);
          api.showToast('Moved back to Cloud Storage.');
          await syncCloudFiles();
        } catch (err) {
          api.showToast(err.message, 'error');
        } finally {
          setActivityCapsule({ active: false });
        }
      });
    });
  }

  /* ── APP VERSION (HyperOS CloudeX blue eX) ── */
  async function loadOtaInfo() {
    try {
      const info = await api.fetchOtaVersionInfo();
      state.otaInfo = info;
      if (!info) {
        $('otaBuildBadge').textContent = 'CLOUDEX WEB · LIVE';
        $('otaNotesBody').textContent = 'Connected to CloudeX Web production build.';
        return;
      }
      const ver = info.version || '1.0.39';
      const code = info.versionCode || 105;
      $('otaBuildBadge').textContent = `${ver}.B${code}.CDX.STABLE`;
      $('profileVersionSub').textContent = `Latest Android OTA: v${ver} (Build #${code})`;
      const notes = (info.releaseNotes || 'Latest stable CloudeX release.')
        .split('\n')
        .filter((l) => l.trim())
        .map((l) => `<div style="margin-bottom:6px;">• ${esc(l.replace(/^[-*•]\s*/, ''))}</div>`)
        .join('');
      $('otaNotesBody').innerHTML = notes;
      const btn = $('otaActionBtn');
      btn.textContent = `Download Android APK v${ver}`;
      btn.classList.add('has-update');
      btn.onclick = () => {
        if (info.apkUrl) window.open(info.apkUrl, '_blank');
      };
    } catch (_) {
      $('otaBuildBadge').textContent = 'CLOUDEX WEB · STABLE';
      $('otaNotesBody').textContent = 'Unable to reach OTA manifest right now.';
    }
  }

  /* ── FULLSCREEN iOS MEDIA VIEWER ── */
  function openMediaViewer(list, index) {
    state.viewerList = list;
    state.viewerIdx = index;
    $('iosMediaViewer').classList.add('open');
    renderViewerFrame();
  }

  function renderViewerFrame() {
    const f = state.viewerList[state.viewerIdx];
    if (!f) return closeMediaViewer();
    recordOpened(f);
    $('viewerFileName').textContent = f.filename;
    $('viewerFileMeta').textContent = `${api.formatBytes(f.size)} · ${state.viewerIdx + 1} of ${state.viewerList.length}`;
    const isFav = state.favorites.has(f.id);
    $('btnViewerFav').style.color = isFav ? '#EF4444' : '#FFFFFF';
    $('viewerStage').innerHTML = f.category === 'video'
      ? `<video src="${esc(f.downloadUrl)}" controls autoplay playsinline></video>`
      : `<img src="${esc(f.downloadUrl)}" alt="${esc(f.filename)}" />`;
  }

  function closeMediaViewer() {
    $('iosMediaViewer').classList.remove('open');
    $('viewerStage').innerHTML = '';
  }

  /* ── Open Any File (with In-App Document Reader + CloudeX Office Live Editor) ── */
  let _activeDocFile = null;
  let _activeDocText = '';
  let _docEditMode = false;
  async function openDocReader(file) {
    _activeDocFile = file;
    _activeDocText = '';
    _docEditMode = false;
    $('docReaderTitle').textContent = file.filename;
    $('docReaderMeta').textContent = `${api.formatBytes(file.size)} · ${file.ext.toUpperCase()}`;
    const stage = $('docReaderStage');
    const editBtn = $('btnDocEditToggle');
    const saveBtn = $('btnDocSaveCloud');
    if (editBtn) editBtn.style.display = 'none';
    if (saveBtn) saveBtn.style.display = 'none';
    $('docReaderModal').classList.add('open');

    if (file.ext === 'pdf') {
      let pdfScale = 1.0, pdfRot = 0, pdfNight = false;
      stage.innerHTML = `
        <div style="position:relative;height:calc(100vh - 104px);display:flex;flex-direction:column;">
          <div id="webPdfViewport" style="flex:1;overflow:auto;border-radius:16px;border:1px solid var(--cx-border);background:var(--cx-surface);display:grid;place-items:center;">
            <iframe id="webPdfFrame" src="${esc(file.downloadUrl)}#toolbar=1&view=FitH" style="width:100%;height:100%;border:0;border-radius:14px;background:#fff;transform-origin:top center;transition:transform .2s ease,filter .2s ease;"></iframe>
          </div>
          <div class="liquid-glass" style="position:sticky;bottom:10px;margin:10px auto 0;display:inline-flex;align-items:center;gap:6px;padding:6px 12px;border-radius:999px;z-index:5;">
            <button type="button" class="cx-filter-pill" id="btnWebPdfOut">−</button>
            <span id="webPdfZoomLbl" style="font-size:12px;font-weight:700;min-width:44px;text-align:center;">100%</span>
            <button type="button" class="cx-filter-pill" id="btnWebPdfIn">+</button>
            <button type="button" class="cx-filter-pill" id="btnWebPdfRot">↻ 90°</button>
            <button type="button" class="cx-filter-pill" id="btnWebPdfNight">🌙 Night</button>
            <a class="cx-filter-pill" href="${esc(file.downloadUrl)}" target="_blank" rel="noopener" style="text-decoration:none;">↗ Open</a>
          </div>
        </div>
      `;
      const frame = $('webPdfFrame');
      const applyPdfFx = () => {
        if (!frame) return;
        frame.style.transform = `scale(${pdfScale}) rotate(${pdfRot}deg)`;
        frame.style.filter = pdfNight ? 'invert(0.88) hue-rotate(180deg)' : '';
        if ($('webPdfZoomLbl')) $('webPdfZoomLbl').textContent = `${Math.round(pdfScale * 100)}%`;
      };
      $('btnWebPdfOut')?.addEventListener('click', () => { pdfScale = Math.max(0.75, +(pdfScale - 0.25).toFixed(2)); applyPdfFx(); });
      $('btnWebPdfIn')?.addEventListener('click', () => { pdfScale = Math.min(3.0, +(pdfScale + 0.25).toFixed(2)); applyPdfFx(); });
      $('btnWebPdfRot')?.addEventListener('click', () => { pdfRot = (pdfRot + 90) % 360; applyPdfFx(); });
      $('btnWebPdfNight')?.addEventListener('click', () => {
        pdfNight = !pdfNight;
        $('btnWebPdfNight')?.classList.toggle('active', pdfNight);
        applyPdfFx();
      });
      return;
    }
    const textExts = ['txt','md','json','js','ts','html','css','py','c','cpp','dart','yaml','yml','xml','csv','log','sh','sql','lrc'];
    if (textExts.includes(file.ext)) {
      stage.innerHTML = `<div style="color:var(--cx-text-2);font-size:13px;">Loading document…</div>`;
      try {
        const res = await fetch(file.downloadUrl, {
          headers: state.session?.hfToken ? { Authorization: `Bearer ${state.session.hfToken}` } : {},
        });
        _activeDocText = await res.text();
        if (editBtn) { editBtn.style.display = ''; editBtn.textContent = 'Edit'; }
        stage.innerHTML = `<pre style="margin:0;white-space:pre-wrap;word-break:break-word;font:13.5px/1.6 monospace;background:var(--cx-surface);border:1px solid var(--cx-border);border-radius:16px;padding:18px;color:var(--cx-text);">${esc(_activeDocText.slice(0, 120000))}</pre>`;
      } catch (err) {
        stage.innerHTML = `<div style="color:#EF4444;font-size:13.5px;">Could not preview file: ${esc(err.message)}</div>`;
      }
      return;
    }
    stage.innerHTML = `<div class="cx-empty"><h4>${esc(file.filename)}</h4><p>${api.formatBytes(file.size)} · Tap Download above to open on your device.</p></div>`;
  }

  function openCloudFile(file) {
    if (!file) return;
    recordOpened(file);
    if (file.category === 'photo' || file.category === 'video') {
      const mList = mediaFiles();
      const idx = mList.findIndex((x) => x.id === file.id);
      openMediaViewer(idx >= 0 ? mList : [file], idx >= 0 ? idx : 0);
    } else if (file.category === 'audio') {
      navigate('music');
      playAudioTrack(file);
    } else {
      openDocReader(file);
    }
  }

  function bindOpenHandlers(root) {
    root.querySelectorAll('[data-open-path]').forEach((el) => {
      el.addEventListener('click', (e) => {
        if (e.target.closest('button')) return;
        const f = state.allFiles.find((x) => x.path === el.dataset.openPath);
        if (f) openCloudFile(f);
      });
    });
  }

  function bindFileActionHandlers(root) {
    root.querySelectorAll('button[data-act]').forEach((btn) => {
      btn.addEventListener('click', async (e) => {
        e.stopPropagation();
        const act = btn.dataset.act;
        const path = btn.dataset.path;
        if (!state.session?.hfToken) return openAuthModal();
        try {
          if (act === 'rename') {
            const oldName = path.split('/').pop();
            const nextName = prompt('Rename file:', oldName);
            if (!nextName || !nextName.trim() || nextName.trim() === oldName) return;
            const dir = path.includes('/') ? path.slice(0, path.lastIndexOf('/') + 1) : '';
            setActivityCapsule({ active: true, title: 'Renaming file…', trailing: '' });
            await api.moveOrRenameCloudFile(state.session, path, `${dir}${nextName.trim()}`);
            api.showToast(`Renamed to "${nextName.trim()}".`);
          } else if (act === 'trash') {
            setActivityCapsule({ active: true, title: 'Moving to Recently Deleted…', trailing: '' });
            await api.moveToTrash(state.session, path);
            api.showToast('Moved to Recently Deleted.');
          } else if (act === 'vault') {
            const filename = path.split('/').pop();
            setActivityCapsule({ active: true, title: 'Moving to Private Vault…', trailing: '' });
            await api.moveOrRenameCloudFile(state.session, path, `vault/${filename}`);
            api.showToast('Moved to Private Vault.');
          }
          await syncCloudFiles();
        } catch (err) {
          api.showToast(err.message, 'error');
        } finally {
          setActivityCapsule({ active: false });
        }
      });
    });
  }

  /* ── Upload Files to Live Hugging Face Dataset ── */
  async function handleFileUpload(fileList) {
    const files = Array.from(fileList || []);
    if (!files.length) return;
    if (!state.session?.hfToken || !state.session?.repoId) {
      api.showToast('Sign in to upload files to your Cloud Storage.', 'info');
      openAuthModal();
      return;
    }
    for (let i = 0; i < files.length; i++) {
      const f = files[i];
      const pct = Math.round(((i + 0.5) / files.length) * 100);
      setActivityCapsule({ active: true, title: `Uploading ${f.name}`, trailing: `${pct}%` });
      try {
        const ext = f.name.includes('.') ? f.name.split('.').pop().toLowerCase() : '';
        const cat = ['jpg', 'jpeg', 'png', 'webp', 'gif', 'heic'].includes(ext)
          ? 'Photos'
          : ['mp4', 'mov', 'mkv', 'webm'].includes(ext)
            ? 'Videos'
            : ['mp3', 'm4a', 'flac', 'wav', 'ogg'].includes(ext)
              ? 'Music'
              : 'docs';
        await api.uploadCloudFile(state.session, f, `${cat}/${f.name}`);
      } catch (err) {
        api.showToast(`Failed to upload ${f.name}: ${err.message}`, 'error');
      }
    }
    setActivityCapsule({ active: false });
    api.showToast(`Uploaded ${files.length} file${files.length === 1 ? '' : 's'} to CloudeX.`);
    await syncCloudFiles();
  }

  /* ── Sync Live Cloud Files ── */
  async function syncCloudFiles() {
    renderChrome();
    if (!state.session?.hfToken || !state.session?.repoId) {
      state.allFiles = [];
      renderStorageSummaries();
      renderCurrentView();
      return;
    }
    try {
      state.allFiles = await api.listCloudFiles(state.session);
    } catch (err) {
      api.showToast(err.message, 'error');
    }
    renderStorageSummaries();
    renderCurrentView();
  }

  function renderCurrentView() {
    renderStorageSummaries();
    if (state.route === 'home') renderHomeRecent();
    else if (state.route === 'photos') renderGallery();
    else if (state.route === 'library') renderLibrary();
    else if (state.route === 'docs') renderDocs();
    else if (state.route === 'music') renderMusic();
    else if (state.route === 'storage') renderStorageManager();
    else if (state.route === 'folders') renderFolders();
    else if (state.route === 'trash') renderTrash();
    else if (state.route === 'vault') renderVault();
  }

  /* ── Auth Modal ── */
  function openAuthModal() {
    $('authErr').style.display = 'none';
    $('authModal').classList.remove('hidden');
  }
  function closeAuthModal() {
    $('authModal').classList.add('hidden');
  }

  /* ── Event Wiring ── */
  function wireEvents() {
    // Route buttons (Sidebar, Dock, Quick Actions, Back buttons, Settings rows)
    document.querySelectorAll('[data-route]').forEach((el) => {
      el.addEventListener('click', () => navigate(el.dataset.route));
    });

    $('btnAppBarAvatar').addEventListener('click', () => navigate('profile'));
    $('storageCard').addEventListener('click', (e) => {
      if (e.target.closest('button')) return;
      navigate('storage');
    });
    $('btnManageStorage').addEventListener('click', () => navigate('storage'));
    $('btnStatusPill').addEventListener('click', () => {
      if (!state.session?.repoId) openAuthModal();
      else syncCloudFiles().then(() => api.showToast('Cloud Storage synced.'));
    });
    $('btnRefreshCloud')?.addEventListener('click', () => syncCloudFiles().then(() => api.showToast('Refreshed.')));

    // Global Search
    $('btnGlobalSearch').addEventListener('click', () => {
      const d = $('globalSearchDrawer');
      const open = d.style.display === 'none';
      d.style.display = open ? '' : 'none';
      if (open) $('globalSearchInput').focus();
    });
    $('btnCloseSearch').addEventListener('click', () => {
      $('globalSearchDrawer').style.display = 'none';
      $('globalSearchInput').value = '';
      $('globalSearchResults').innerHTML = '';
    });
    $('globalSearchInput').addEventListener('input', (e) => {
      const q = e.target.value.trim().toLowerCase();
      const box = $('globalSearchResults');
      if (!q) { box.innerHTML = ''; return; }
      const hits = activeFiles().filter((f) => f.filename.toLowerCase().includes(q) || f.ext.includes(q)).slice(0, 12);
      if (!hits.length) {
        box.innerHTML = `<div style="padding:14px;text-align:center;font-size:13px;color:var(--cx-muted);">No matching files found.</div>`;
        return;
      }
      box.innerHTML = hits.map(renderStandardFileRow).join('');
      bindOpenHandlers(box);
      bindFileActionHandlers(box);
    });

    // Quick Add Sheet (+)
    $('btnQuickAdd').addEventListener('click', () => $('quickAddSheet').classList.add('open'));
    $('quickAddSheet').addEventListener('click', (e) => {
      if (e.target === $('quickAddSheet')) $('quickAddSheet').classList.remove('open');
    });
    $('quickAddSheet').querySelectorAll('[data-pick]').forEach((btn) => {
      btn.addEventListener('click', () => {
        $('quickAddSheet').classList.remove('open');
        const inp = $('hiddenFileInput');
        inp.accept = btn.dataset.pick;
        inp.click();
      });
    });
    $('hiddenFileInput').addEventListener('change', (e) => {
      handleFileUpload(e.target.files);
      e.target.value = '';
    });
    $('btnSheetNewFolder').addEventListener('click', () => {
      $('quickAddSheet').classList.remove('open');
      const name = prompt('New folder name:');
      if (name && name.trim()) {
        if (!state.customFolders.includes(name.trim())) {
          state.customFolders.push(name.trim());
          saveJson(FOLDERS_KEY, state.customFolders);
        }
        api.showToast(`Folder "${name.trim()}" created.`);
        navigate('folders');
      }
    });

    // Social Media Link Import Sheet
    const openSocialSheet = () => {
      $('quickAddSheet').classList.remove('open');
      $('socialLinkPreview').style.display = 'none';
      $('socialImportSheet').classList.add('open');
    };
    $('btnSheetImportLink').addEventListener('click', openSocialSheet);
    $('btnOpenSocialImport')?.addEventListener('click', openSocialSheet);
    $('btnYtMusicImport')?.addEventListener('click', openSocialSheet);
    $('btnCloseSocialSheet').addEventListener('click', () => $('socialImportSheet').classList.remove('open'));
    $('btnResolveSocialLink').addEventListener('click', async () => {
      const url = $('socialLinkInput').value.trim();
      if (!url) return;
      const btn = $('btnResolveSocialLink');
      btn.disabled = true;
      btn.textContent = 'Resolving…';
      try {
        const res = await api.resolveSocialLink(url);
        const box = $('socialLinkPreview');
        box.style.display = '';
        box.innerHTML = `
          ${res.image ? `<img src="${esc(res.image)}" style="width:100%;max-height:160px;object-fit:cover;border-radius:10px;margin-bottom:8px;" />` : ''}
          <div style="font-size:13.5px;font-weight:700;">${esc(res.title || url)}</div>
          <div style="font-size:12px;color:var(--cx-text-2);margin-top:2px;">${esc(res.siteName || res.domain || 'Web Link')}</div>
        `;
      } catch (err) {
        api.showToast(err.message, 'error');
      } finally {
        btn.disabled = false;
        btn.textContent = 'Resolve Link';
      }
    });

    // Gallery Filters & Selection
    $('galleryFilterRow').querySelectorAll('[data-gfilter]').forEach((p) => {
      p.addEventListener('click', () => {
        state.galleryFilter = p.dataset.gfilter;
        $('galleryFilterRow').querySelectorAll('[data-gfilter]').forEach((x) => x.classList.toggle('active', x === p));
        renderGallery();
      });
    });
    $('btnToggleSelect').addEventListener('click', () => {
      state.gallerySelectMode = !state.gallerySelectMode;
      if (!state.gallerySelectMode) state.selectedIds.clear();
      renderGallery();
    });
    $('btnSelCancel').addEventListener('click', () => {
      state.gallerySelectMode = false;
      state.selectedIds.clear();
      renderGallery();
    });
    $('btnSelDelete').addEventListener('click', async () => {
      if (!state.selectedIds.size) return;
      const targets = state.allFiles.filter((f) => state.selectedIds.has(f.id));
      setActivityCapsule({ active: true, title: `Deleting ${targets.length} items…`, trailing: '' });
      for (const f of targets) {
        try { await api.moveToTrash(state.session, f.path); } catch (_) {}
      }
      state.selectedIds.clear();
      state.gallerySelectMode = false;
      setActivityCapsule({ active: false });
      api.showToast('Moved selected items to Recently Deleted.');
      await syncCloudFiles();
    });
    $('btnSelVault').addEventListener('click', async () => {
      if (!state.selectedIds.size) return;
      const targets = state.allFiles.filter((f) => state.selectedIds.has(f.id));
      setActivityCapsule({ active: true, title: `Moving ${targets.length} to Vault…`, trailing: '' });
      for (const f of targets) {
        try { await api.moveOrRenameCloudFile(state.session, f.path, `vault/${f.filename}`); } catch (_) {}
      }
      state.selectedIds.clear();
      state.gallerySelectMode = false;
      setActivityCapsule({ active: false });
      api.showToast('Moved selected items to Private Vault.');
      await syncCloudFiles();
    });

    // Docs Filters & Layout Toggle
    $('docsCategoryRow').querySelectorAll('[data-dcat]').forEach((p) => {
      p.addEventListener('click', () => {
        state.docsCategory = p.dataset.dcat;
        $('docsCategoryRow').querySelectorAll('[data-dcat]').forEach((x) => x.classList.toggle('active', x === p));
        renderDocs();
      });
    });
    $('btnDocsToggleLayout').addEventListener('click', () => {
      state.docsGrid = !state.docsGrid;
      renderDocs();
    });

    // Music Studio EQ & Mini Player
    document.querySelectorAll('[data-eq]').forEach((slider) => {
      slider.addEventListener('input', () => {
        const idx = Number(slider.dataset.eq);
        if (state.eqFilters[idx]) state.eqFilters[idx].gain.value = Number(slider.value);
      });
    });
    $('btnResetEq').addEventListener('click', () => {
      document.querySelectorAll('[data-eq]').forEach((s, i) => {
        s.value = '0';
        if (state.eqFilters[i]) state.eqFilters[i].gain.value = 0;
      });
    });
    $('floatingMiniPlayer').addEventListener('click', (e) => {
      if (e.target.closest('button')) return;
      navigate('music');
    });
    $('btnMiniPlayPause').addEventListener('click', () => {
      const a = $('studioAudio');
      if (a.paused) a.play().catch(() => {});
      else a.pause();
    });

    // Folders & Trash
    $('btnCreateFolder').addEventListener('click', () => {
      const name = prompt('New folder name:');
      if (name && name.trim()) {
        if (!state.customFolders.includes(name.trim())) {
          state.customFolders.push(name.trim());
          saveJson(FOLDERS_KEY, state.customFolders);
        }
        renderFolders();
      }
    });
    $('btnEmptyTrash').addEventListener('click', async () => {
      const list = trashFiles();
      if (!list.length || !confirm(`Permanently delete all ${list.length} item(s) in Recently Deleted?`)) return;
      setActivityCapsule({ active: true, title: 'Emptying Recently Deleted…', trailing: '' });
      for (const f of list) {
        try { await api.deleteCloudFile(state.session, f.path); } catch (_) {}
      }
      setActivityCapsule({ active: false });
      api.showToast('Recently Deleted emptied.');
      await syncCloudFiles();
    });

    // Private Vault PIN
    $('btnUnlockVault').addEventListener('click', () => {
      const pin = $('vaultPinInput').value.trim();
      if (pin.length < 4) return api.showToast('Enter at least 4 digits.', 'error');
      const saved = localStorage.getItem(VAULT_PIN_KEY);
      if (!saved) {
        localStorage.setItem(VAULT_PIN_KEY, pin);
        state.vaultUnlocked = true;
        api.showToast('Private Vault PIN set & unlocked.');
      } else if (saved === pin) {
        state.vaultUnlocked = true;
      } else {
        return api.showToast('Incorrect PIN.', 'error');
      }
      $('vaultPinInput').value = '';
      renderVault();
    });
    $('btnLockVault').addEventListener('click', () => {
      state.vaultUnlocked = false;
      renderVault();
    });

    // Media Viewer & Doc Reader Controls
    $('btnDocClose')?.addEventListener('click', () => { $('docReaderModal').classList.remove('open'); $('docReaderStage').innerHTML = ''; });
    $('btnDocDownload')?.addEventListener('click', () => { if (_activeDocFile) window.open(_activeDocFile.downloadUrl, '_blank'); });
    $('btnViewerClose').addEventListener('click', closeMediaViewer);
    $('btnViewerPrev').addEventListener('click', () => {
      if (state.viewerIdx > 0) { state.viewerIdx--; renderViewerFrame(); }
    });
    $('btnViewerNext').addEventListener('click', () => {
      if (state.viewerIdx < state.viewerList.length - 1) { state.viewerIdx++; renderViewerFrame(); }
    });
    $('btnViewerDownload').addEventListener('click', () => {
      const f = state.viewerList[state.viewerIdx];
      if (f) window.open(f.downloadUrl, '_blank');
    });
    $('btnViewerFav').addEventListener('click', () => {
      const f = state.viewerList[state.viewerIdx];
      if (!f) return;
      if (state.favorites.has(f.id)) state.favorites.delete(f.id);
      else state.favorites.add(f.id);
      saveJson(FAV_KEY, [...state.favorites]);
      renderViewerFrame();
      renderGallery();
    });
    $('btnViewerVault').addEventListener('click', async () => {
      const f = state.viewerList[state.viewerIdx];
      if (!f || !state.session?.hfToken) return;
      await api.moveOrRenameCloudFile(state.session, f.path, `vault/${f.filename}`);
      closeMediaViewer();
      api.showToast('Moved to Private Vault.');
      await syncCloudFiles();
    });
    $('btnViewerDelete').addEventListener('click', async () => {
      const f = state.viewerList[state.viewerIdx];
      if (!f || !state.session?.hfToken) return;
      await api.moveToTrash(state.session, f.path);
      closeMediaViewer();
      api.showToast('Moved to Recently Deleted.');
      await syncCloudFiles();
    });

    // Profile & Appearance
    $('btnProfileAuth').addEventListener('click', openAuthModal);
    $('btnSignOut').addEventListener('click', () => {
      api.logout();
      state.session = null;
      state.allFiles = [];
      api.showToast('Signed out.');
      syncCloudFiles();
    });
    $('btnToggleTheme').addEventListener('click', () => {
      const cur = document.documentElement.getAttribute('data-theme') || 'dark';
      const next = cur === 'dark' ? 'light' : 'dark';
      localStorage.setItem(THEME_KEY, next);
      applySavedAppearance();
    });
    document.querySelectorAll('#accentSwatches .cx-swatch').forEach((b) => {
      b.addEventListener('click', () => {
        localStorage.setItem(ACCENT_KEY, b.dataset.accent);
        applySavedAppearance();
      });
    });
    $('btnRefreshOta').addEventListener('click', loadOtaInfo);

    // Full Flutter-Parity Profile Settings Wiring (Fluid FX, Reduce Motion, Sync, Linked Devices, Pref Toggles, Clear Cache)
    const syncMotionBtns = () => {
      const fluid = window.CloudeXImmersive?.isFluidEnabled?.() ?? true;
      const rm = window.CloudeXImmersive?.isReduceMotion?.() ?? false;
      if ($('btnToggleFluidFx')) {
        $('btnToggleFluidFx').textContent = fluid ? 'On' : 'Off';
        $('btnToggleFluidFx').classList.toggle('active', fluid);
      }
      if ($('btnToggleReduceMotion')) {
        $('btnToggleReduceMotion').textContent = rm ? 'On' : 'Off';
        $('btnToggleReduceMotion').classList.toggle('active', rm);
      }
    };
    syncMotionBtns();
    $('btnToggleFluidFx')?.addEventListener('click', () => {
      const next = !(window.CloudeXImmersive?.isFluidEnabled?.() ?? true);
      window.CloudeXImmersive?.setFluidEnabled?.(next);
      if (next) window.CloudeXImmersive?.setReduceMotion?.(false);
      syncMotionBtns();
      api.showToast(`Fluid Slime & Touch Glow ${next ? 'enabled' : 'disabled'}.`);
    });
    $('btnToggleReduceMotion')?.addEventListener('click', () => {
      const next = !(window.CloudeXImmersive?.isReduceMotion?.() ?? false);
      window.CloudeXImmersive?.setReduceMotion?.(next);
      syncMotionBtns();
      api.showToast(`Reduce Motion ${next ? 'enabled' : 'disabled'}.`);
    });
    $('btnSettingSyncCloud')?.addEventListener('click', async () => {
      await syncCloudFiles();
      api.showToast('Cloud sync complete.');
    });
    $('btnSettingLinkedDevices')?.addEventListener('click', () => window.openLinkedDevicesModal?.());
    $('btnClearWebCache')?.addEventListener('click', () => {
      localStorage.removeItem(RECENT_KEY);
      api.showToast('Local browser cache cleared.');
      renderCurrentView();
    });
    document.querySelectorAll('[data-pref-toggle]').forEach((btn) => {
      const k = btn.dataset.prefToggle;
      const draw = () => {
        const on = localStorage.getItem(k) !== '0';
        btn.textContent = on ? 'On' : 'Off';
        btn.classList.toggle('active', on);
      };
      draw();
      btn.addEventListener('click', () => {
        const next = localStorage.getItem(k) === '0';
        localStorage.setItem(k, next ? '1' : '0');
        draw();
      });
    });

    // Auth Modal Tabs & Submit
    document.querySelectorAll('[data-auth-tab]').forEach((t) => {
      t.addEventListener('click', () => {
        document.querySelectorAll('[data-auth-tab]').forEach((x) => x.classList.toggle('active', x === t));
        $('formEmailAuth').style.display = t.dataset.authTab === 'email' ? '' : 'none';
        $('formHfAuth').style.display = t.dataset.authTab === 'hf' ? '' : 'none';
      });
    });
    $('btnCloseAuth').addEventListener('click', closeAuthModal);
    $('formEmailAuth').addEventListener('submit', async (e) => {
      e.preventDefault();
      $('authErr').style.display = 'none';
      $('btnEmailSubmit').disabled = true;
      try {
        state.session = await api.signInWithEmail($('inpEmail').value, $('inpPassword').value);
        closeAuthModal();
        api.showToast(`Signed in as ${state.session.username}`);
        await syncCloudFiles();
      } catch (err) {
        $('authErr').textContent = err.message;
        $('authErr').style.display = '';
      } finally {
        $('btnEmailSubmit').disabled = false;
      }
    });
    $('formHfAuth').addEventListener('submit', async (e) => {
      e.preventDefault();
      $('authErr').style.display = 'none';
      $('btnHfSubmit').disabled = true;
      try {
        state.session = await api.connectHuggingFace({
          repoId: $('inpHfRepo').value,
          hfToken: $('inpHfToken').value,
          displayName: $('inpHfName').value,
        });
        closeAuthModal();
        api.showToast(`Connected to ${state.session.repoId}`);
        await syncCloudFiles();
      } catch (err) {
        $('authErr').textContent = err.message;
        $('authErr').style.display = '';
      } finally {
        $('btnHfSubmit').disabled = false;
      }
    });

    // Synced Lyrics timeupdate + LRC editor
    const studioAudio = $('studioAudio');
    if (studioAudio) {
      studioAudio.addEventListener('timeupdate', () => {
        if (_lyricsLines.length) renderSyncedLyrics(studioAudio.currentTime);
      });
    }

    // Swipe-to-dismiss on Floating Mini Music Capsule (left or right)
    const miniPlayer = $('floatingMiniPlayer');
    if (miniPlayer) {
      let startX = 0, dx = 0, dragging = false;
      miniPlayer.style.touchAction = 'pan-y';
      miniPlayer.addEventListener('pointerdown', (e) => {
        if (e.target.closest('button')) return;
        startX = e.clientX;
        dx = 0;
        dragging = true;
        miniPlayer.style.transition = 'none';
      });
      window.addEventListener('pointermove', (e) => {
        if (!dragging) return;
        dx = e.clientX - startX;
        if (Math.abs(dx) > 6) {
          miniPlayer.style.transform = `translateX(${dx}px)`;
          miniPlayer.style.opacity = String(Math.max(0.15, 1 - Math.abs(dx) / 180));
        }
      }, { passive: true });
      const endSwipe = () => {
        if (!dragging) return;
        dragging = false;
        miniPlayer.style.transition = 'transform 0.24s cubic-bezier(0.22,1,0.36,1), opacity 0.24s ease';
        if (Math.abs(dx) > 85) {
          miniPlayer.style.transform = `translateX(${dx > 0 ? 280 : -280}px)`;
          miniPlayer.style.opacity = '0';
          setTimeout(() => {
            if (studioAudio) { studioAudio.pause(); studioAudio.currentTime = 0; }
            state.currentTrack = null;
            miniPlayer.classList.remove('visible');
            miniPlayer.style.transform = '';
            miniPlayer.style.opacity = '';
          }, 220);
        } else {
          miniPlayer.style.transform = '';
          miniPlayer.style.opacity = '';
        }
      };
      window.addEventListener('pointerup', endSwipe, { passive: true });
      window.addEventListener('pointercancel', endSwipe, { passive: true });
    }
    if ($('btnEditLyrics')) {
      $('btnEditLyrics').addEventListener('click', () => {
        const wrap = $('lyricsEditorWrap');
        wrap.style.display = wrap.style.display === 'none' ? '' : 'none';
      });
      $('btnCancelLyrics').addEventListener('click', () => { $('lyricsEditorWrap').style.display = 'none'; });
      $('btnSaveLyrics').addEventListener('click', async () => {
        if (!state.currentTrack) return api.showToast('Play a track first.', 'error');
        const raw = $('lyricsEditorInput').value;
        _lyricsLines = parseLrc(raw);
        renderSyncedLyrics($('studioAudio')?.currentTime || 0);
        $('lyricsEditorWrap').style.display = 'none';
        if (state.session?.hfToken) {
          const lrcPath = state.currentTrack.path.replace(/\.[^.]+$/, '.lrc');
          try {
            await api.uploadCloudFile(state.session, new Blob([raw], { type: 'text/plain' }), lrcPath);
            api.showToast('Synced .lrc saved to Cloud.');
            await syncCloudFiles();
          } catch (err) {
            api.showToast(`Save failed: ${err.message}`, 'error');
          }
        } else {
          api.showToast('Previewing synced lyrics (sign in to save to cloud).');
        }
      });
    }

    // CloudeX Office Live Editor inside Document Reader
    if ($('btnDocEditToggle')) {
      $('btnDocEditToggle').addEventListener('click', () => {
        if (!_activeDocFile) return;
        _docEditMode = !_docEditMode;
        const stage = $('docReaderStage');
        $('btnDocEditToggle').textContent = _docEditMode ? 'Preview' : 'Edit';
        $('btnDocSaveCloud').style.display = _docEditMode ? '' : 'none';
        if (_docEditMode) {
          stage.innerHTML = `<textarea id="docOfficeEditor" style="width:100%;height:calc(100vh - 120px);border:1px solid var(--cx-border);border-radius:16px;padding:18px;background:var(--cx-surface);color:var(--cx-text);font:13.5px/1.6 monospace;resize:none;outline:none;">${esc(_activeDocText)}</textarea>`;
        } else {
          const ed = $('docOfficeEditor');
          if (ed) _activeDocText = ed.value;
          stage.innerHTML = `<pre style="margin:0;white-space:pre-wrap;word-break:break-word;font:13.5px/1.6 monospace;background:var(--cx-surface);border:1px solid var(--cx-border);border-radius:16px;padding:18px;color:var(--cx-text);">${esc(_activeDocText.slice(0, 120000))}</pre>`;
        }
      });
      $('btnDocSaveCloud').addEventListener('click', async () => {
        if (!_activeDocFile) return;
        if (!state.session?.hfToken) return openAuthModal();
        const ed = $('docOfficeEditor');
        if (ed) _activeDocText = ed.value;
        try {
          setActivityCapsule({ active: true, title: `Saving ${_activeDocFile.filename}…`, trailing: '' });
          await api.uploadCloudFile(state.session, new Blob([_activeDocText], { type: 'text/plain' }), _activeDocFile.path);
          api.showToast('Saved changes to Hugging Face Cloud.');
          await syncCloudFiles();
        } catch (err) {
          api.showToast(`Save failed: ${err.message}`, 'error');
        } finally {
          setActivityCapsule({ active: false });
        }
      });
    }

    // Global Search Modal
    let _gsCat = 'all';
    function renderGlobalSearch() {
      const q = ($('globalSearchInput')?.value || '').trim().toLowerCase();
      const box = $('globalSearchResults');
      if (!box) return;
      const list = activeFiles().filter((f) => {
        if (_gsCat !== 'all' && f.category !== _gsCat) return false;
        if (q && !f.filename.toLowerCase().includes(q) && !f.path.toLowerCase().includes(q)) return false;
        return true;
      }).slice(0, 50);
      if (!list.length) {
        box.innerHTML = `<div class="cx-empty"><h4>No matching files</h4><p>Try another keyword or category.</p></div>`;
        return;
      }
      box.innerHTML = list.map((f) => renderStandardFileRow(f)).join('');
      box.querySelectorAll('[data-open-path]').forEach((el) => {
        el.addEventListener('click', (e) => {
          if (e.target.closest('button')) return;
          const f = state.allFiles.find((x) => x.path === el.dataset.openPath);
          if (f) { $('globalSearchModal').classList.remove('open'); openCloudFile(f); }
        });
      });
      bindFileActionHandlers(box);
    }
    if ($('btnOpenSearch')) {
      $('btnOpenSearch').addEventListener('click', () => {
        $('globalSearchModal').classList.add('open');
        $('globalSearchInput').focus();
        renderGlobalSearch();
      });
    }
    if ($('btnCloseGlobalSearch')) {
      $('btnCloseGlobalSearch').addEventListener('click', () => $('globalSearchModal').classList.remove('open'));
      $('globalSearchInput').addEventListener('input', renderGlobalSearch);
      document.querySelectorAll('#globalSearchChips [data-gscat]').forEach((b) => {
        b.addEventListener('click', () => {
          _gsCat = b.dataset.gscat;
          document.querySelectorAll('#globalSearchChips [data-gscat]').forEach((x) => x.classList.toggle('active', x === b));
          renderGlobalSearch();
        });
      });
    }

    // Linked Devices Modal
    function genPairCode() {
      const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
      let code = 'CDX-';
      for (let i = 0; i < 6; i++) code += chars[Math.floor(Math.random() * chars.length)];
      if ($('linkedPairCode')) $('linkedPairCode').textContent = code;
    }
    if ($('btnRegenPairCode')) {
      $('btnRegenPairCode').addEventListener('click', genPairCode);
      $('btnCloseLinkedModal').addEventListener('click', () => $('linkedDevicesModal').classList.remove('open'));
      window.openLinkedDevicesModal = () => {
        genPairCode();
        if ($('linkedSessionDevice')) $('linkedSessionDevice').textContent = `${state.session?.username || 'Guest'} · ${navigator.platform || 'Web'}`;
        $('linkedDevicesModal').classList.add('open');
      };
    }

    // Official Platform / Website Brand Logo Detector on Social Link Input
    function updateWebSocialBrand(raw) {
      const box = $('webSocialBrandLogo');
      const title = $('webSocialBrandTitle');
      const sub = $('webSocialBrandSub');
      if (!box || !title || !sub) return;
      const val = String(raw || '').trim();
      let host = '';
      try { host = new URL(val).hostname.toLowerCase().replace(/^www\./, ''); } catch (_) {}
      const brands = [
        { match: /youtube\.com|youtu\.be/, name: 'YouTube', bg: '#FF0033', svg: '<svg viewBox="0 0 24 24" width="22" height="22"><path fill="#fff" d="M23.5 6.2a3 3 0 0 0-2.1-2.1C19.5 3.5 12 3.5 12 3.5s-7.5 0-9.4.6A3 3 0 0 0 .5 6.2 31.4 31.4 0 0 0 0 12a31.4 31.4 0 0 0 .5 5.8 3 3 0 0 0 2.1 2.1c1.9.6 9.4.6 9.4.6s7.5 0 9.4-.6a3 3 0 0 0 2.1-2.1A31.4 31.4 0 0 0 24 12a31.4 31.4 0 0 0-.5-5.8ZM9.6 15.6V8.4l6.3 3.6-6.3 3.6Z"/></svg>' },
        { match: /tiktok\.com/, name: 'TikTok', bg: '#010101', svg: '<svg viewBox="0 0 24 24" width="22" height="22"><path fill="#25F4EE" d="M16.6 5.8A4.8 4.8 0 0 1 15.2 2h-3v13.2a2.6 2.6 0 1 1-1.8-2.5V9.6a5.6 5.6 0 1 0 4.8 5.6V8.5a7.8 7.8 0 0 0 4.5 1.4V6.9a4.8 4.8 0 0 1-3.1-1.1Z" transform="translate(-0.7,-0.6)"/><path fill="#FE2C55" d="M16.6 5.8A4.8 4.8 0 0 1 15.2 2h-3v13.2a2.6 2.6 0 1 1-1.8-2.5V9.6a5.6 5.6 0 1 0 4.8 5.6V8.5a7.8 7.8 0 0 0 4.5 1.4V6.9a4.8 4.8 0 0 1-3.1-1.1Z" transform="translate(0.7,0.6)"/><path fill="#fff" d="M16.6 5.8A4.8 4.8 0 0 1 15.2 2h-3v13.2a2.6 2.6 0 1 1-1.8-2.5V9.6a5.6 5.6 0 1 0 4.8 5.6V8.5a7.8 7.8 0 0 0 4.5 1.4V6.9a4.8 4.8 0 0 1-3.1-1.1Z"/></svg>' },
        { match: /instagram\.com/, name: 'Instagram', bg: 'linear-gradient(45deg,#F58529,#DD2A7B,#8134AF)', svg: '<svg viewBox="0 0 24 24" width="22" height="22"><rect x="3" y="3" width="18" height="18" rx="5" fill="none" stroke="#fff" stroke-width="2"/><circle cx="12" cy="12" r="4" fill="none" stroke="#fff" stroke-width="2"/><circle cx="17.5" cy="6.5" r="1.2" fill="#fff"/></svg>' },
        { match: /(^|\.)x\.com$|twitter\.com/, name: 'X (Twitter)', bg: '#000', svg: '<svg viewBox="0 0 24 24" width="20" height="20"><path fill="#fff" d="M18.2 2.2h3.3l-7.2 8.2 8.5 11.4h-6.7l-5.2-6.8-6 6.8H1.6l7.7-8.8L1.2 2.2H8l4.7 6.2 5.5-6.2Zm-1.2 17.6h1.8L7.1 4.1H5.2l11.8 15.7Z"/></svg>' },
        { match: /facebook\.com|fb\.watch/, name: 'Facebook', bg: '#1877F2', svg: '<svg viewBox="0 0 24 24" width="22" height="22"><path fill="#fff" d="M14.5 21v-8h2.7l.4-3h-3.1V8.1c0-.9.3-1.6 1.6-1.6h1.7V3.8c-.3 0-1.3-.1-2.5-.1-2.5 0-4.2 1.5-4.2 4.3V10H8.5v3h2.6v8h3.4Z"/></svg>' },
        { match: /reddit\.com|redd\.it/, name: 'Reddit', bg: '#FF4500', svg: '<svg viewBox="0 0 24 24" width="22" height="22"><circle cx="12" cy="13" r="6.5" fill="#fff"/><circle cx="9.6" cy="12.5" r="1.1" fill="#FF4500"/><circle cx="14.4" cy="12.5" r="1.1" fill="#FF4500"/></svg>' },
        { match: /spotify\.com/, name: 'Spotify', bg: '#1DB954', svg: '<svg viewBox="0 0 24 24" width="22" height="22"><path d="M5.5 9.2c4.2-1.2 9.4-.9 13.2 1.2M6.8 13.1c3.4-.9 7.6-.6 10.6 1M8.1 16.8c2.6-.7 5.8-.5 8.1.8" fill="none" stroke="#fff" stroke-width="2" stroke-linecap="round"/></svg>' },
      ];
      const hit = host ? brands.find((b) => b.match.test(host)) : null;
      if (hit) {
        box.style.background = hit.bg;
        box.innerHTML = hit.svg;
        title.textContent = `Import from ${hit.name}`;
        sub.textContent = `${host} · Official App Detected`;
        sub.style.color = '#38BDF8';
      } else if (host) {
        box.style.background = 'var(--cx-surface-2)';
        box.innerHTML = `<img src="https://www.google.com/s2/favicons?domain=${encodeURIComponent(host)}&sz=128" alt="${esc(host)}" style="width:26px;height:26px;object-fit:contain;" />`;
        title.textContent = `Import from ${host}`;
        sub.textContent = 'Website Link Detected';
        sub.style.color = '#38BDF8';
      } else {
        box.style.background = 'rgba(10,132,255,0.16)';
        box.innerHTML = '<svg viewBox="0 0 24 24" fill="currentColor" width="20" height="20"><path d="M12 3v10.5l3.5-3.5 1.4 1.4-5.9 5.9-5.9-5.9 1.4-1.4 3.5 3.5V3h2ZM4 19h16v2H4v-2Z"/></svg>';
        title.textContent = 'Import to CloudeX Cloud';
        sub.textContent = 'YouTube, TikTok, IG, X, FB & Web Links';
        sub.style.color = 'var(--cx-text-2)';
      }
    }
    $('socialLinkInput')?.addEventListener('input', (e) => updateWebSocialBrand(e.target.value));

    // Global Drag & Drop Upload
    let dragCounter = 0;
    window.addEventListener('dragenter', (e) => { e.preventDefault(); dragCounter++; $('dropCurtain').classList.add('active'); });
    window.addEventListener('dragleave', () => { dragCounter--; if (dragCounter <= 0) { dragCounter = 0; $('dropCurtain').classList.remove('active'); } });
    window.addEventListener('dragover', (e) => e.preventDefault());
    window.addEventListener('drop', (e) => {
      e.preventDefault();
      dragCounter = 0;
      $('dropCurtain').classList.remove('active');
      if (e.dataTransfer?.files?.length) handleFileUpload(e.dataTransfer.files);
    });
  }

  /* ── Boot (supports ?route=library / ?route=version / ?route=photos) ── */
  applySavedAppearance();
  wireEvents();
  const initialRoute = new URLSearchParams(window.location.search).get('route') || 'home';
  navigate(initialRoute);
  syncCloudFiles();
})();
