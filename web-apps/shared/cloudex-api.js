/* CloudeX Ecosystem Shared Live Backend Bridge:
   Cloudflare Worker Gateway (https://cloudex.bytex.work), Firebase Auth & Firestore (cloudex-bytex),
   and Hugging Face Datasets Storage + Cloudearn Course Repo (6002-30-90/5193048276). */

window.CloudeXApi = (() => {
  const IS_BYTEX_HOST =
    typeof window !== 'undefined' &&
    (window.location.hostname === 'cloudex.bytex.work' ||
      window.location.hostname === 'cloudearn.bytex.work');
  const IS_LOCAL_DEV =
    typeof window !== 'undefined' &&
    (window.location.hostname === '127.0.0.1' || window.location.hostname === 'localhost');
  const WORKER_URL = IS_BYTEX_HOST ? window.location.origin : 'https://cloudex.bytex.work';
  const FIREBASE_PROJECT = 'cloudex-bytex';
  const FIREBASE_API_KEY = 'AIzaSyA_1OiSd8B1xEHvIo19zActtqTId3daQGo';
  const LEARN_REPO = '6002-30-90/5193048276';
  const SESSION_KEY = 'cdx_web_session_v1';

  function getSession() {
    try {
      const raw = localStorage.getItem(SESSION_KEY);
      return raw ? JSON.parse(raw) : null;
    } catch (_) {
      return null;
    }
  }

  function saveSession(session) {
    if (!session) {
      localStorage.removeItem(SESSION_KEY);
      return;
    }
    localStorage.setItem(SESSION_KEY, JSON.stringify(session));
  }

  function logout() {
    localStorage.removeItem(SESSION_KEY);
  }

  function showToast(message, type = 'success') {
    let el = document.getElementById('cdx-global-toast');
    if (!el) {
      el = document.createElement('div');
      el.id = 'cdx-global-toast';
      el.className = 'cdx-toast';
      el.innerHTML = '<span class="dot"></span><span class="txt"></span>';
      document.body.appendChild(el);
    }
    el.className = `cdx-toast ${type}`;
    el.querySelector('.txt').textContent = message;
    requestAnimationFrame(() => el.classList.add('show'));
    clearTimeout(el._t);
    el._t = setTimeout(() => el.classList.remove('show'), 2600);
  }

  // Firebase Email/Password Auth (shares identity with Flutter APK)
  async function signUpWithEmail(email, password, displayName) {
    const cleanEmail = String(email || '').trim();
    const res = await fetch(
      `https://identitytoolkit.googleapis.com/v1/accounts:signUp?key=${FIREBASE_API_KEY}`,
      {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ email: cleanEmail, password, returnSecureToken: true }),
      }
    );
    const data = await res.json();
    if (!res.ok) {
      throw new Error(data?.error?.message || 'Account creation failed');
    }
    const uid = data.localId;
    let idToken = data.idToken;
    const refreshToken = data.refreshToken;
    const cleanName = String(displayName || '').trim() || cleanEmail.split('@')[0];
    if (cleanName) {
      try {
        const upRes = await fetch(
          `https://identitytoolkit.googleapis.com/v1/accounts:update?key=${FIREBASE_API_KEY}`,
          {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ idToken, displayName: cleanName, returnSecureToken: true }),
          }
        );
        const upJson = await upRes.json().catch(() => null);
        if (upRes.ok && upJson?.idToken) idToken = upJson.idToken;
      } catch (_) {}
    }
    const cloudexId = `cdx_${uid.slice(0, 10)}`;
    const username = cleanEmail.split('@')[0].toLowerCase().replace(/[^a-z0-9_]/g, '') || cloudexId;
    const session = {
      uid,
      cloudexId,
      username,
      displayName: cleanName,
      email: cleanEmail,
      idToken,
      refreshToken,
      hfToken: '',
      repoId: '',
      vaultRepoId: '',
      signedInAt: Date.now(),
    };
    saveSession(session);
    return session;
  }

  async function sendPasswordResetEmail(email) {
    const cleanEmail = String(email || '').trim();
    if (!cleanEmail) throw new Error('Enter your CloudeX email address first.');
    const res = await fetch(
      `https://identitytoolkit.googleapis.com/v1/accounts:sendOobCode?key=${FIREBASE_API_KEY}`,
      {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ requestType: 'PASSWORD_RESET', email: cleanEmail }),
      }
    );
    const data = await res.json().catch(() => ({}));
    if (!res.ok) {
      throw new Error(data?.error?.message || 'Could not send password reset email.');
    }
    return true;
  }

  async function signInWithEmail(email, password) {
    const res = await fetch(
      `https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=${FIREBASE_API_KEY}`,
      {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ email: email.trim(), password, returnSecureToken: true }),
      }
    );
    const data = await res.json();
    if (!res.ok) {
      throw new Error(data?.error?.message || 'Sign in failed');
    }

    const uid = data.localId;
    const idToken = data.idToken;
    const refreshToken = data.refreshToken;
    let displayName = data.displayName || email.split('@')[0];
    let cloudexId = `cdx_${uid.slice(0, 10)}`;
    let username = email.split('@')[0].toLowerCase().replace(/[^a-z0-9_]/g, '');
    let hfToken = '';
    let repoId = '';
    let vaultRepoId = '';

    // Fetch saved CloudeX user profile from Cloud Firestore (exact same collection as APK)
    try {
      const listRes = await fetch(
        `https://firestore.googleapis.com/v1/projects/${FIREBASE_PROJECT}/databases/(default)/documents/cloudex_users?pageSize=100`,
        { headers: { Authorization: `Bearer ${idToken}` } }
      );
      if (listRes.ok) {
        const listJson = await listRes.json();
        const docs = listJson.documents || [];
        const matched = docs.find((d) => {
          const f = d.fields || {};
          return (
            f.firebaseUid?.stringValue === uid ||
            (f.email?.stringValue || '').toLowerCase() === email.trim().toLowerCase()
          );
        });
        if (matched && matched.fields) {
          const f = matched.fields;
          cloudexId = f.cloudexId?.stringValue || matched.name.split('/').pop() || cloudexId;
          displayName = f.displayName?.stringValue || displayName;
          username = f.username?.stringValue || username;
          hfToken = f.hfToken?.stringValue || '';
          repoId = f.repoId?.stringValue || '';
          vaultRepoId = f.vaultRepoId?.stringValue || repoId;
        }
      }
    } catch (_) {}

    const session = {
      uid,
      cloudexId,
      username,
      displayName,
      email: email.trim(),
      idToken,
      refreshToken,
      hfToken,
      repoId,
      vaultRepoId,
      signedInAt: Date.now(),
    };
    saveSession(session);
    return session;
  }

  // Direct Hugging Face Storage Connect (matches APK Cloud Connect)
  async function connectHuggingFace({ hfToken, repoId, displayName }) {
    const cleanToken = hfToken.trim();
    const cleanRepo = repoId.trim();
    if (!cleanToken || !cleanRepo) {
      throw new Error('Hugging Face Token and Dataset Repo ID are required.');
    }
    const testRes = await fetch(
      `https://huggingface.co/api/datasets/${encodeURIComponent(cleanRepo).replace('%2F', '/')}`,
      { headers: { Authorization: `Bearer ${cleanToken}` } }
    );
    if (!testRes.ok) {
      throw new Error(`Could not access dataset "${cleanRepo}" (HTTP ${testRes.status}).`);
    }
    const existing = getSession() || {};
    const session = {
      ...existing,
      cloudexId: existing.cloudexId || `cdx_${cleanRepo.replace(/[^a-z0-9]/gi, '').slice(0, 10)}`,
      username: existing.username || cleanRepo.split('/')[0] || 'cloudex',
      displayName: displayName?.trim() || existing.displayName || cleanRepo.split('/')[0] || 'CloudeX User',
      hfToken: cleanToken,
      repoId: cleanRepo,
      vaultRepoId: existing.vaultRepoId || cleanRepo,
      signedInAt: Date.now(),
    };
    saveSession(session);
    return session;
  }

  // Hugging Face Cloud Storage Files
  async function listCloudFiles(session) {
    if (!session?.repoId || !session?.hfToken) return [];
    const res = await fetch(
      `https://huggingface.co/api/datasets/${session.repoId}/tree/main?recursive=true`,
      { headers: { Authorization: `Bearer ${session.hfToken}` } }
    );
    if (!res.ok) throw new Error(`Hugging Face list failed (${res.status})`);
    const tree = await res.json();
    if (!Array.isArray(tree)) return [];

    return tree
      .filter((item) => item.type === 'file' && !item.path.startsWith('.'))
      .filter((item) => !item.path.startsWith('Photos/Thumbnails/') && !item.path.startsWith('Photos/Metadata/'))
      .map((item) => {
        const path = item.path;
        const filename = path.split('/').pop() || path;
        const ext = filename.includes('.') ? filename.split('.').pop().toLowerCase() : '';
        const size = item.lfs?.size || item.size || 0;
        const isVault = path.startsWith('vault/');
        const isTrash = path.startsWith('trash/');
        const parts = path.split('/');
        const folderName = (!isVault && !isTrash && parts.length > 2) ? parts.slice(1, -1).join('/') : '';
        const downloadUrl = `https://huggingface.co/datasets/${session.repoId}/resolve/main/${encodeURI(path)}`;
        return {
          id: `${session.repoId}:${path}`,
          path,
          filename,
          ext,
          size,
          isVault,
          isTrash,
          folderName,
          downloadUrl,
          oid: item.lfs?.oid || item.oid || '',
          category: classifyExt(ext),
          createdAt: item.lastCommit?.date ? new Date(item.lastCommit.date).getTime() : Date.now(),
        };
      });
  }

  function classifyExt(ext) {
    if (['jpg', 'jpeg', 'png', 'webp', 'gif', 'heic', 'avif'].includes(ext)) return 'photo';
    if (['mp4', 'mov', 'mkv', 'webm', 'm4v'].includes(ext)) return 'video';
    if (['mp3', 'm4a', 'flac', 'wav', 'ogg', 'aac', 'opus'].includes(ext)) return 'audio';
    return 'doc';
  }

  function formatBytes(bytes) {
    if (!bytes || bytes <= 0) return '0 B';
    const units = ['B', 'KB', 'MB', 'GB', 'TB'];
    let i = 0;
    let v = bytes;
    while (v >= 1024 && i < units.length - 1) {
      v /= 1024;
      i++;
    }
    return `${v < 10 && i > 0 ? v.toFixed(1) : Math.round(v * 10) / 10} ${units[i]}`;
  }

  async function deleteCloudFile(session, filePath) {
    const ndjson =
      JSON.stringify({ key: 'header', value: { summary: `Delete ${filePath} via CloudeX Web` } }) +
      '\n' +
      JSON.stringify({ key: 'deletedFile', value: { path: filePath } }) +
      '\n';
    const res = await fetch(`https://huggingface.co/api/datasets/${session.repoId}/commit/main`, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${session.hfToken}`,
        'Content-Type': 'application/x-ndjson',
      },
      body: ndjson,
    });
    if (!res.ok) throw new Error(`Delete failed (${res.status})`);
    return true;
  }

  async function moveOrRenameCloudFile(session, oldPath, newPath) {
    if (!oldPath || !newPath || oldPath === newPath) return true;
    let lfsOid = null;
    let lfsSize = 0;
    try {
      const infoRes = await fetch(
        `https://huggingface.co/api/datasets/${session.repoId}/paths-info/main`,
        {
          method: 'POST',
          headers: {
            Authorization: `Bearer ${session.hfToken}`,
            'Content-Type': 'application/json',
          },
          body: JSON.stringify({ paths: [oldPath] }),
        }
      );
      if (infoRes.ok) {
        const arr = await infoRes.json();
        const first = Array.isArray(arr) ? arr[0] : null;
        if (first?.lfs?.oid) {
          lfsOid = first.lfs.oid;
          lfsSize = first.lfs.size || first.size || 0;
        }
      }
    } catch (_) {}

    let createOp;
    if (lfsOid) {
      createOp = {
        key: 'lfsFile',
        value: { path: newPath, algo: 'sha256', oid: lfsOid, size: lfsSize },
      };
    } else {
      const dlRes = await fetch(
        `https://huggingface.co/datasets/${session.repoId}/resolve/main/${encodeURI(oldPath)}`,
        { headers: { Authorization: `Bearer ${session.hfToken}` } }
      );
      if (!dlRes.ok) throw new Error(`Read source failed (${dlRes.status})`);
      const bytes = new Uint8Array(await dlRes.arrayBuffer());
      let bin = '';
      for (let i = 0; i < bytes.length; i += 0x8000) {
        bin += String.fromCharCode.apply(null, bytes.subarray(i, i + 0x8000));
      }
      createOp = {
        key: 'file',
        value: { path: newPath, content: btoa(bin), encoding: 'base64' },
      };
    }

    const ndjson =
      JSON.stringify({ key: 'header', value: { summary: `Move ${oldPath} -> ${newPath}` } }) +
      '\n' +
      JSON.stringify(createOp) +
      '\n' +
      JSON.stringify({ key: 'deletedFile', value: { path: oldPath } }) +
      '\n';

    const res = await fetch(`https://huggingface.co/api/datasets/${session.repoId}/commit/main`, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${session.hfToken}`,
        'Content-Type': 'application/x-ndjson',
      },
      body: ndjson,
    });
    if (!res.ok) throw new Error(`Move failed (${res.status})`);
    return true;
  }

  async function moveToTrash(session, filePath) {
    const clean = filePath.replace(/^\/+/, '');
    if (clean.startsWith('trash/')) return true;
    const trashPath = `trash/${clean}`;
    return moveOrRenameCloudFile(session, clean, trashPath);
  }

  async function restoreFromTrash(session, trashPath) {
    const clean = trashPath.replace(/^\/+/, '');
    if (!clean.startsWith('trash/')) return true;
    const origPath = clean.slice('trash/'.length);
    return moveOrRenameCloudFile(session, clean, origPath);
  }

  async function resolveSocialLink(url) {
    const res = await fetch(`${WORKER_URL}/api/link-preview?url=${encodeURIComponent(url)}`);
    if (!res.ok) throw new Error(`Resolve failed (${res.status})`);
    return res.json();
  }

  async function fetchOtaVersionInfo() {
    const res = await fetch(
      'https://huggingface.co/datasets/6002-30-90/8472916304/resolve/main/app_updates/version.json'
    );
    if (!res.ok) return null;
    return res.json();
  }

  async function uploadCloudFile(session, file, targetPath) {
    const buf = await file.arrayBuffer();
    const bytes = new Uint8Array(buf);
    let binary = '';
    for (let i = 0; i < bytes.length; i += 0x8000) {
      binary += String.fromCharCode.apply(null, bytes.subarray(i, i + 0x8000));
    }
    const base64 = btoa(binary);
    const ndjson =
      JSON.stringify({ key: 'header', value: { summary: `Upload ${targetPath} via CloudeX Web` } }) +
      '\n' +
      JSON.stringify({
        key: 'file',
        value: { path: targetPath, content: base64, encoding: 'base64' },
      }) +
      '\n';
    const res = await fetch(`https://huggingface.co/api/datasets/${session.repoId}/commit/main`, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${session.hfToken}`,
        'Content-Type': 'application/x-ndjson',
      },
      body: ndjson,
    });
    if (!res.ok) throw new Error(`Upload failed (${res.status})`);
    return true;
  }

  // Cloudhat Messenger Live API (Cloudflare Worker + Durable Object)
  async function messengerBootstrap(session) {
    const userId = session.cloudexId || session.uid;
    const res = await fetch(
      `${WORKER_URL}/messenger/bootstrap?userId=${encodeURIComponent(userId)}`,
      {
        headers: session.idToken ? { Authorization: `Bearer ${session.idToken}` } : {},
      }
    );
    if (!res.ok) throw new Error(`Messenger bootstrap failed (${res.status})`);
    return res.json();
  }

  async function messengerGetMessages(session, threadId) {
    const userId = session.cloudexId || session.uid;
    const res = await fetch(
      `${WORKER_URL}/messenger/threads/messages?threadId=${encodeURIComponent(threadId)}&userId=${encodeURIComponent(userId)}&limit=80`,
      {
        headers: session.idToken ? { Authorization: `Bearer ${session.idToken}` } : {},
      }
    );
    if (!res.ok) throw new Error(`Failed to load messages (${res.status})`);
    return res.json();
  }

  async function messengerSendMessage(session, { threadId, body, msgType = 'text', replyToId = null }) {
    const userId = session.cloudexId || session.uid;
    const res = await fetch(`${WORKER_URL}/messenger/messages/send`, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        ...(session.idToken ? { Authorization: `Bearer ${session.idToken}` } : {}),
      },
      body: JSON.stringify({
        threadId,
        senderId: userId,
        senderName: session.displayName || session.username || 'User',
        body,
        msgType,
        replyToId,
      }),
    });
    if (!res.ok) throw new Error(`Send failed (${res.status})`);
    return res.json();
  }

  async function messengerSearchUsers(query) {
    const res = await fetch(
      `${WORKER_URL}/messenger/users/search?q=${encodeURIComponent(query)}`
    );
    if (!res.ok) return [];
    const data = await res.json();
    return data.users || data.results || [];
  }

  async function fetchLinkPreview(url) {
    const res = await fetch(
      `${WORKER_URL}/api/link-preview?url=${encodeURIComponent(url)}`
    );
    if (!res.ok) return null;
    const data = await res.json();
    return data.ok ? data : null;
  }

  function openMessengerSocket(session, onEvent) {
    const userId = session.cloudexId || session.uid;
    const wsUrl = `wss://cloudex.bytex.work/messenger/ws?userId=${encodeURIComponent(userId)}`;
    const ws = new WebSocket(wsUrl);
    ws.onmessage = (ev) => {
      try {
        onEvent(JSON.parse(ev.data));
      } catch (_) {}
    };
    return ws;
  }

  // Cloudearn Live Courses & Mastery Sync (Worker Edge Cache + HF Fallback)
  function learnAuthHeaders(session) {
    const s = session || getSession();
    const h = { 'Content-Type': 'application/json' };
    if (s?.cloudexId || s?.uid) h['X-CloudeX-Id'] = s.cloudexId || s.uid;
    if (s?.idToken) h['Authorization'] = `Bearer ${s.idToken}`;
    return h;
  }

  async function readBundledLearnCourses(localIndexUrl = './assets/courses/index.json') {
    try {
      const idxRes = await fetch(localIndexUrl);
      if (!idxRes.ok) return [];
      const idxData = await idxRes.json();
      const list = Array.isArray(idxData?.courses) ? idxData.courses : [];
      const baseDir = localIndexUrl.replace(/\/index\.json$/i, '');
      return list.map((c) => {
        const id = c.id || c.courseCode || c.code;
        return {
          id,
          summary: c,
          name: id || 'course',
          url: `${baseDir}/${encodeURIComponent(id)}.json`,
          fallbackUrl: `${baseDir}/${encodeURIComponent(id)}.json`,
          fromBundled: true,
        };
      });
    } catch (_) {
      return [];
    }
  }

  async function listLearnCourses() {
    const bundled = await readBundledLearnCourses('./assets/courses/index.json');
    if (IS_LOCAL_DEV && bundled.length > 0) {
      return bundled;
    }

    const bundledMap = new Map(bundled.map((b) => [b.id, b]));

    // 1. Same-origin / Gateway edge-cached index (/api/learn/courses)
    try {
      const wRes = await fetch(`${WORKER_URL}/api/learn/courses`);
      if (wRes.ok) {
        const wData = await wRes.json();
        if (wData?.ok && Array.isArray(wData.courses) && wData.courses.length > 0) {
          const merged = wData.courses.map((c) => {
            const id = c.id || c.courseCode || c.code;
            const localMatch = bundledMap.get(id);
            bundledMap.delete(id);
            return {
              id,
              summary: c,
              name: id || 'course',
              url: `${WORKER_URL}/api/learn/course?id=${encodeURIComponent(id || '')}`,
              fallbackUrl: localMatch?.fallbackUrl || '',
              fromWorker: true,
            };
          });
          for (const extraLocal of bundledMap.values()) {
            merged.push(extraLocal);
          }
          return merged;
        }
      }
    } catch (_) {}

    if (bundled.length > 0) {
      return bundled;
    }

    // 2. Last-resort fallback directly to Hugging Face dataset tree
    const res = await fetch(
      `https://huggingface.co/api/datasets/${LEARN_REPO}/tree/main?recursive=true`
    );
    if (!res.ok) throw new Error(`Failed to fetch courses (${res.status})`);
    const tree = await res.json();
    const jsonFiles = (Array.isArray(tree) ? tree : []).filter(
      (f) => f.type === 'file' && f.path.startsWith('learn/courses/') && f.path.endsWith('.json')
    );
    return jsonFiles.map((f) => ({
      path: f.path,
      id: f.path.split('/').pop().replace('.json', ''),
      name: f.path.split('/').pop().replace('.json', ''),
      url: `https://huggingface.co/datasets/${LEARN_REPO}/resolve/main/${encodeURI(f.path)}`,
      fromWorker: false,
    }));
  }

  async function fetchLearnCourseJson(urlOrDescriptor) {
    const url = typeof urlOrDescriptor === 'string' ? urlOrDescriptor : urlOrDescriptor.url;
    const fallbackUrl = typeof urlOrDescriptor === 'object' ? urlOrDescriptor.fallbackUrl : '';
    try {
      const res = await fetch(url);
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      const data = await res.json();
      return data?.ok && data?.course ? data.course : data;
    } catch (err) {
      if (fallbackUrl && fallbackUrl !== url) {
        const fbRes = await fetch(fallbackUrl);
        if (fbRes.ok) {
          const fbData = await fbRes.json();
          return fbData?.ok && fbData?.course ? fbData.course : fbData;
        }
      }
      throw err;
    }
  }

  async function fetchSharedLearnQuiz(codeOrUrl) {
    const raw = String(codeOrUrl || '').trim();
    if (!raw) throw new Error('Enter a quiz code or link.');
    const m = raw.match(/(?:\/quiz\/|[?&](?:quiz|id|code)=)([A-Za-z0-9_-]+)/);
    const code = m ? m[1] : raw.replace(/[^A-Za-z0-9_-]/g, '');
    const res = await fetch(`${WORKER_URL}/api/learn/share-quiz?id=${encodeURIComponent(code)}&code=${encodeURIComponent(code)}`);
    const data = await res.json().catch(() => ({}));
    if (!res.ok || !data.ok) {
      throw new Error(data.error || `Quiz "${code}" not found.`);
    }
    return data;
  }

  async function publishSharedLearnQuiz(payload, session) {
    const res = await fetch(`${WORKER_URL}/api/learn/share-quiz`, {
      method: 'POST',
      headers: learnAuthHeaders(session),
      body: JSON.stringify(payload),
    });
    const data = await res.json().catch(() => ({}));
    if (!res.ok || !data.ok) throw new Error(data.error || 'Could not share quiz.');
    return { ...data, code: data.code || data.shareId };
  }

  async function submitLearnAttempt(payload, session) {
    const res = await fetch(`${WORKER_URL}/api/learn/submit-attempt`, {
      method: 'POST',
      headers: learnAuthHeaders(session),
      body: JSON.stringify(payload),
    });
    const data = await res.json().catch(() => ({}));
    return res.ok && data?.ok ? data : null;
  }

  async function fetchLearnAttempts() {
    if (IS_LOCAL_DEV) return [];
    try {
      const res = await fetch(`${WORKER_URL}/api/learn/attempts`);
      if (!res.ok) return [];
      const data = await res.json().catch(() => ({}));
      return Array.isArray(data?.attempts) ? data.attempts : [];
    } catch (_) {
      return [];
    }
  }

  async function syncLearnMastery(payload, session) {
    const s = session || getSession();
    if (!s?.idToken && !s?.cloudexId) return null;
    const method = payload ? 'POST' : 'GET';
    const res = await fetch(`${WORKER_URL}/api/learn/mastery/sync`, {
      method,
      headers: learnAuthHeaders(s),
      ...(payload ? { body: JSON.stringify(payload) } : {}),
    });
    if (!res.ok) return null;
    const data = await res.json().catch(() => null);
    return data?.ok ? data.mastery : null;
  }

  async function askLearnAiTeacher({ courseTitle, chapterTitle, subtopicTitle, sourceContext, question, lang }, session) {
    const res = await fetch(`${WORKER_URL}/api/learn/ai-teacher`, {
      method: 'POST',
      headers: learnAuthHeaders(session),
      body: JSON.stringify({
        courseTitle,
        chapterTitle,
        subtopicTitle,
        sourceContext,
        question,
        lang,
      }),
    });
    const data = await res.json().catch(() => ({}));
    if (!res.ok || !data.ok) {
      throw new Error(data.error || `AI Teacher unavailable (${res.status})`);
    }
    return data.answer || '';
  }

  async function listLearnStudyGroups(session) {
    if (IS_LOCAL_DEV && !session) return [];
    try {
      const res = await fetch(`${WORKER_URL}/api/learn/study-groups`, {
        headers: learnAuthHeaders(session),
      });
      if (!res.ok) return [];
      const data = await res.json().catch(() => ({}));
      return Array.isArray(data.groups) ? data.groups : [];
    } catch (_) {
      return [];
    }
  }

  async function createLearnStudyGroup({ name, subjectTitle, description }, session) {
    const res = await fetch(`${WORKER_URL}/api/learn/study-groups/create`, {
      method: 'POST',
      headers: learnAuthHeaders(session),
      body: JSON.stringify({ name, subjectTitle, description }),
    });
    const data = await res.json().catch(() => ({}));
    if (!res.ok || !data.ok) throw new Error(data.error || 'Sign in with CloudeX Account to create a study group.');
    return data.group;
  }

  async function joinLearnStudyGroup(joinCode, session) {
    const res = await fetch(`${WORKER_URL}/api/learn/study-groups/join`, {
      method: 'POST',
      headers: learnAuthHeaders(session),
      body: JSON.stringify({ joinCode }),
    });
    const data = await res.json().catch(() => ({}));
    if (!res.ok || !data.ok) throw new Error(data.error || 'Could not join study group.');
    return data.group;
  }

  const WEB_PUSH_VAPID_PUBLIC_KEY =
    'BN-FmTubzupeFG3oQkdbkeBpwn4kCRkcgB4L-weKac6aeQ-s62aJ1DyE9rrKvBTfEgJlkNazp7qxa0gJURlXoeY';

  function urlBase64ToUint8Array(base64String) {
    const padding = '='.repeat((4 - (base64String.length % 4)) % 4);
    const base64 = (base64String + padding).replace(/-/g, '+').replace(/_/g, '/');
    const raw = atob(base64);
    const out = new Uint8Array(raw.length);
    for (let i = 0; i < raw.length; i++) out[i] = raw.charCodeAt(i);
    return out;
  }

  async function registerWebPush(session) {
    if (!('serviceWorker' in navigator) || !('PushManager' in window)) return null;
    try {
      const reg = await navigator.serviceWorker.register('/sw.js');
      if (Notification.permission === 'default') {
        const perm = await Notification.requestPermission();
        if (perm !== 'granted') return null;
      } else if (Notification.permission !== 'granted') {
        return null;
      }
      let sub = await reg.pushManager.getSubscription();
      if (!sub) {
        sub = await reg.pushManager.subscribe({
          userVisibleOnly: true,
          applicationServerKey: urlBase64ToUint8Array(WEB_PUSH_VAPID_PUBLIC_KEY),
        });
      }
      const userId = session?.cloudexId || session?.uid || '';
      if (userId && sub) {
        await fetch(`${WORKER_URL}/messenger/device-token`, {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
            'X-CloudeX-Id': userId,
            ...(session?.idToken ? { Authorization: `Bearer ${session.idToken}` } : {}),
          },
          body: JSON.stringify({
            userId,
            fcmToken: JSON.stringify(sub.toJSON()),
            platform: 'web',
          }),
        }).catch(() => {});
      }
      return sub;
    } catch (_) {
      return null;
    }
  }

  return {
    WORKER_URL,
    LEARN_REPO,
    WEB_PUSH_VAPID_PUBLIC_KEY,
    registerWebPush,
    getSession,
    saveSession,
    logout,
    showToast,
    signInWithEmail,
    signUpWithEmail,
    sendPasswordResetEmail,
    connectHuggingFace,
    listCloudFiles,
    deleteCloudFile,
    moveOrRenameCloudFile,
    moveToTrash,
    restoreFromTrash,
    resolveSocialLink,
    uploadCloudFile,
    fetchOtaVersionInfo,
    formatBytes,
    messengerBootstrap,
    messengerGetMessages,
    messengerSendMessage,
    messengerSearchUsers,
    fetchLinkPreview,
    openMessengerSocket,
    listLearnCourses,
    fetchLearnCourseJson,
    fetchSharedLearnQuiz,
    publishSharedLearnQuiz,
    submitLearnAttempt,
    fetchLearnAttempts,
    syncLearnMastery,
    askLearnAiTeacher,
    listLearnStudyGroups,
    createLearnStudyGroup,
    joinLearnStudyGroup,
  };
})();
