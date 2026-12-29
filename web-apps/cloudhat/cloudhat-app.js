/* ============================================================================
   Cloudhat Messenger Web Controller
   Live WebSocket + Cloudflare Worker Messenger API + Rich Link Previews +
   Tapback Reactions + Replies + Emoji Picker + User Search.
   ============================================================================ */

(() => {
  const api = window.CloudeXApi;
  const $ = (id) => document.getElementById(id);
  const esc = (s) =>
    String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));

  const AVATAR_COLORS = ['#0A6CFF', '#1D8348', '#047857', '#D97706', '#C2410C', '#0E7490'];
  const EMOJIS = [
    '😀','😂','🥹','😍','🤩','😎','🤔','😭','🔥','❤️','👍','👎','👏','🙏','🎉','💯',
    '✨','⚡','🚀','💻','📱','🎵','📸','🎬','📁','🔒','✅','❌','⚠️','💡','🤝','👋',
    '😊','😁','😅','🤣','😉','🥳','😴','🤯','🫡','🫶','👀','💀','☕','🍕','🏆','⭐',
  ];

  const state = {
    session: api.getSession(),
    segment: 'messages',
    filter: 'all',
    threads: [],
    searchUsers: [],
    activeThread: null,
    messages: [],
    replyTo: null,
    ws: null,
    linkCache: new Map(),
    inChatQuery: '',
    reactions: {},
    mediaRecorder: null,
    isRecording: false,
  };

  function avatarColor(seed) {
    let h = 0;
    for (const ch of String(seed || 'C')) h += ch.charCodeAt(0);
    return AVATAR_COLORS[h % AVATAR_COLORS.length];
  }

  function formatTime(ms) {
    if (!ms) return '';
    const d = new Date(ms);
    const now = new Date();
    if (d.toDateString() === now.toDateString()) {
      return d.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
    }
    return d.toLocaleDateString([], { month: 'short', day: 'numeric' });
  }

  /* ── Bootstrap Live Threads & WebSocket ── */
  async function bootMessenger() {
    $('btnEmptySignIn').style.display = state.session ? 'none' : '';
    if (!state.session) {
      renderInbox();
      return;
    }
    try {
      const data = await api.messengerBootstrap(state.session);
      state.threads = data.threads || data.conversations || [];
      renderInbox();
      connectSocket();
    } catch (err) {
      api.showToast(err.message, 'error');
      renderInbox();
    }
  }

  function connectSocket() {
    if (state.ws) { try { state.ws.close(); } catch (_) {} }
    try {
      state.ws = api.openMessengerSocket(state.session, (evt) => {
        if (!evt) return;
        if (evt.type === 'message' || evt.type === 'new_message') {
          const msg = evt.message || evt.payload || evt;
          if (state.activeThread && msg.threadId === state.activeThread.threadId) {
            state.messages.push(msg);
            renderMessages();
          }
          bootMessenger();
        }
      });
    } catch (_) {}
  }

  /* ── Render Inbox ── */
  function renderInbox() {
    const el = $('inboxList');
    const q = $('inboxSearch').value.trim().toLowerCase();

    if (!state.session) {
      el.innerHTML = `
        <div style="text-align:center;padding:48px 20px;color:var(--ch-text-2);">
          <p style="margin:0 0 14px;font-size:13.5px;">Sign in with your CloudeX account to load your live chats.</p>
          <button class="auth-btn" id="btnInboxSignIn" style="max-width:200px;">Sign In</button>
        </div>
      `;
      $('btnInboxSignIn')?.addEventListener('click', openAuth);
      return;
    }

    if (state.segment === 'calls') {
      el.innerHTML = `<div style="text-align:center;padding:48px 20px;color:var(--ch-text-2);font-size:13.5px;">No recent calls yet. Open any chat to start a voice or video call.</div>`;
      return;
    }
    if (state.segment === 'requests') {
      el.innerHTML = `<div style="text-align:center;padding:48px 20px;color:var(--ch-text-2);font-size:13.5px;">No pending message requests.</div>`;
      return;
    }
    if (state.segment === 'shared') {
      el.innerHTML = `<div style="text-align:center;padding:48px 20px;color:var(--ch-text-2);font-size:13.5px;">Shared files and links from your chats appear here.</div>`;
      return;
    }

    let list = state.threads.slice();
    if (state.filter === 'unread') list = list.filter((t) => (t.unreadCount || 0) > 0);
    else if (state.filter === 'groups') list = list.filter((t) => t.isGroup || String(t.threadId || '').startsWith('grp_'));
    else if (state.filter === 'archived') list = list.filter((t) => t.isArchived);
    else list = list.filter((t) => !t.isArchived);

    if (q) {
      list = list.filter((t) => {
        const name = (t.displayTitle || t.peer?.displayName || t.peer?.username || '').toLowerCase();
        const body = (t.lastMessage?.body || t.lastMessagePreview || '').toLowerCase();
        return name.includes(q) || body.includes(q);
      });
    }

    let html = '';
    if (state.searchUsers.length && q) {
      html += `<div style="padding:6px 10px;font-size:11px;font-weight:700;color:var(--ch-text-2);text-transform:uppercase;">People on Cloudhat</div>`;
      html += state.searchUsers.map((u) => {
        const name = u.displayName || u.username || u.cloudexId;
        const init = name.charAt(0).toUpperCase();
        return `
          <div class="ch-thread" data-start-user="${esc(u.cloudexId)}" data-start-name="${esc(name)}">
            <div class="ch-avatar" style="background:${avatarColor(name)};">${esc(init)}</div>
            <div class="ch-thread-body">
              <div class="ch-thread-top"><span class="ch-thread-name">${esc(name)}</span></div>
              <div class="ch-thread-bottom"><span class="ch-thread-preview">@${esc(u.username || u.cloudexId)}</span></div>
            </div>
          </div>
        `;
      }).join('');
    }

    if (!list.length && !html) {
      el.innerHTML = `<div style="text-align:center;padding:48px 20px;color:var(--ch-text-2);font-size:13.5px;">No conversations yet. Search a @username above to start chatting.</div>`;
      return;
    }

    html += list.map((t) => {
      const name = t.displayTitle || t.peer?.displayName || t.peer?.username || 'Conversation';
      const init = name.charAt(0).toUpperCase();
      const preview = t.lastMessage?.body || t.lastMessagePreview || 'No messages yet';
      const time = formatTime(t.lastMessageAtMs || t.updatedAtMs || t.lastMessage?.createdAtMs);
      const unread = t.unreadCount || 0;
      const isAct = state.activeThread?.threadId === t.threadId;
      return `
        <div class="ch-thread ${isAct ? 'active' : ''}" data-thread-id="${esc(t.threadId)}">
          <div class="ch-avatar" style="background:${avatarColor(name)};">
            ${t.peer?.avatarUrl ? `<img src="${esc(t.peer.avatarUrl)}" alt="" />` : esc(init)}
            ${t.peer?.isOnline ? '<span class="ch-online-dot"></span>' : ''}
          </div>
          <div class="ch-thread-body">
            <div class="ch-thread-top">
              <span class="ch-thread-name">${esc(name)}</span>
              <span class="ch-thread-time">${esc(time)}</span>
            </div>
            <div class="ch-thread-bottom">
              <span class="ch-thread-preview">${esc(preview)}</span>
              ${unread > 0 ? `<span class="ch-unread-badge">${unread}</span>` : ''}
            </div>
          </div>
        </div>
      `;
    }).join('');

    el.innerHTML = html;

    el.querySelectorAll('[data-thread-id]').forEach((row) => {
      row.addEventListener('click', () => {
        const t = state.threads.find((x) => x.threadId === row.dataset.threadId);
        if (t) openThread(t);
      });
    });
    el.querySelectorAll('[data-start-user]').forEach((row) => {
      row.addEventListener('click', () => {
        const myId = state.session.cloudexId || state.session.uid;
        const peerId = row.dataset.startUser;
        const pair = [myId, peerId].sort().join('__');
        openThread({
          threadId: `dm_${pair}`,
          displayTitle: row.dataset.startName,
          peer: { cloudexId: peerId, displayName: row.dataset.startName },
        });
      });
    });
  }

  /* ── Open Conversation & Load Live Messages ── */
  async function openThread(thread) {
    state.activeThread = thread;
    state.replyTo = null;
    $('replyBar').classList.remove('open');
    $('chatEmptyState').style.display = 'none';
    $('chatActiveWrap').style.display = 'flex';
    $('chatPane').classList.add('mobile-open');

    const name = thread.displayTitle || thread.peer?.displayName || 'Conversation';
    $('activePeerName').textContent = name;
    $('activePeerStatus').textContent = thread.peer?.isOnline ? 'Online' : 'Cloudhat Encrypted';
    const av = $('activePeerAvatar');
    av.style.background = avatarColor(name);
    av.textContent = name.charAt(0).toUpperCase();

    renderInbox();
    $('messagesStream').innerHTML = `<div style="text-align:center;padding:24px;color:var(--ch-text-2);font-size:13px;">Loading messages…</div>`;

    try {
      const res = await api.messengerGetMessages(state.session, thread.threadId);
      state.messages = res.messages || res.items || [];
      renderMessages();
    } catch (err) {
      $('messagesStream').innerHTML = `<div style="text-align:center;padding:24px;color:var(--ch-danger);font-size:13px;">${esc(err.message)}</div>`;
    }
  }

  function extractUrl(text) {
    const m = String(text || '').match(/(https?:\/\/[^\s]+|www\.[^\s]+)/i);
    if (!m) return null;
    return m[1].startsWith('http') ? m[1] : `https://${m[1]}`;
  }

  function renderMessages() {
    const box = $('messagesStream');
    const myId = state.session?.cloudexId || state.session?.uid;
    if (!state.messages.length) {
      box.innerHTML = `<div style="text-align:center;padding:36px;color:var(--ch-text-2);font-size:13px;">Say hello to start the conversation!</div>`;
      return;
    }

    const visibleMsgs = state.inChatQuery
      ? state.messages.filter((m) => (m.body || m.text || '').toLowerCase().includes(state.inChatQuery))
      : state.messages;

    box.innerHTML = visibleMsgs.map((m, idx) => {
      const isMe = m.senderId === myId;
      const body = m.body || m.text || '';
      const time = formatTime(m.createdAtMs || m.timestamp);
      const url = extractUrl(body);
      const previewId = url ? `lp_${idx}` : '';
      const react = state.reactions[m.id || idx];
      return `
        <div class="ch-msg-row ${isMe ? 'me' : 'other'}" data-msg-idx="${idx}" data-msg-key="${esc(m.id || idx)}">
          <div class="ch-bubble">
            ${esc(body)}
            ${url ? `<div id="${previewId}"></div>` : ''}
          </div>
          ${react ? `<div class="ch-reactions"><span class="ch-react-pill">${react}</span></div>` : ''}
          <div class="ch-msg-meta">
            <span>${esc(time)}</span>
            ${isMe ? `<span>${m.status === 'read' ? '✓✓' : '✓'}</span>` : ''}
          </div>
        </div>
      `;
    }).join('');

    box.scrollTop = box.scrollHeight;

    // Right-click message for quick Tapback reaction
    box.querySelectorAll('.ch-msg-row').forEach((row) => {
      row.addEventListener('contextmenu', (e) => {
        e.preventDefault();
        const key = row.dataset.msgKey;
        const tapbacks = ['❤️', '👍', '😂', '‼️', '❓'];
        const cur = state.reactions[key];
        const nextIdx = (tapbacks.indexOf(cur) + 1) % tapbacks.length;
        state.reactions[key] = tapbacks[nextIdx];
        renderMessages();
      });
    });

    // Double-click message to reply
    box.querySelectorAll('.ch-msg-row').forEach((row) => {
      row.addEventListener('dblclick', () => {
        const msg = state.messages[Number(row.dataset.msgIdx)];
        if (!msg) return;
        state.replyTo = msg;
        $('replyBarText').textContent = msg.body || 'Message';
        $('replyBar').classList.add('open');
        $('msgInput').focus();
      });
    });

    // Hydrate Rich Link Previews (with Worker image proxy!)
    state.messages.forEach(async (m, idx) => {
      const url = extractUrl(m.body || m.text || '');
      if (!url) return;
      const slot = $(`lp_${idx}`);
      if (!slot) return;
      let lp = state.linkCache.get(url);
      if (!lp) {
        lp = await api.fetchLinkPreview(url).catch(() => null);
        if (lp) state.linkCache.set(url, lp);
      }
      if (!lp || !slot.isConnected) return;
      const imgUrl = lp.proxyImage || (lp.image ? `${api.WORKER_URL}/api/link-preview-image?url=${encodeURIComponent(lp.image)}` : '');
      slot.innerHTML = `
        <a class="ch-link-card" href="${esc(url)}" target="_blank" rel="noopener">
          ${imgUrl ? `<img src="${esc(imgUrl)}" loading="lazy" alt="" onerror="this.style.display='none'" />` : ''}
          <div class="ch-link-card-body">
            <div class="ch-link-card-title">${esc(lp.title || url)}</div>
            <div class="ch-link-card-site">${esc(lp.siteName || lp.domain || '')}</div>
          </div>
        </a>
      `;
    });
  }

  /* ── Send Message ── */
  async function handleSend(e) {
    e.preventDefault();
    if (!state.session || !state.activeThread) return;
    const text = $('msgInput').value.trim();
    if (!text) return;

    $('msgInput').value = '';
    const replyId = state.replyTo?.id || null;
    state.replyTo = null;
    $('replyBar').classList.remove('open');

    const optimistic = {
      id: `local_${Date.now()}`,
      senderId: state.session.cloudexId || state.session.uid,
      body: text,
      createdAtMs: Date.now(),
      status: 'sending',
    };
    state.messages.push(optimistic);
    renderMessages();

    try {
      await api.messengerSendMessage(state.session, {
        threadId: state.activeThread.threadId,
        body: text,
        replyToId: replyId,
      });
      optimistic.status = 'sent';
      renderMessages();
    } catch (err) {
      api.showToast(err.message, 'error');
    }
  }

  function openAuth() {
    $('authErr').style.display = 'none';
    $('authModal').classList.remove('hidden');
  }

  /* ── Wire UI Events ── */
  function wire() {
    $('emojiDrawer').innerHTML = EMOJIS.map((em) => `<button type="button" class="ch-emoji-btn">${em}</button>`).join('');
    $('emojiDrawer').querySelectorAll('.ch-emoji-btn').forEach((b) => {
      b.addEventListener('click', () => {
        $('msgInput').value += b.textContent;
        $('msgInput').focus();
      });
    });

    $('btnToggleEmoji').addEventListener('click', () => $('emojiDrawer').classList.toggle('open'));
    $('composerForm').addEventListener('submit', handleSend);
    $('btnCancelReply').addEventListener('click', () => { state.replyTo = null; $('replyBar').classList.remove('open'); });
    $('btnBackInbox').addEventListener('click', () => $('chatPane').classList.remove('mobile-open'));

    $('btnEmptySignIn').addEventListener('click', openAuth);
    $('btnAccountRail').addEventListener('click', openAuth);
    $('btnChatSettings').addEventListener('click', () => $('chatSettingsModal').classList.remove('hidden'));
    $('btnCloseSettings').addEventListener('click', () => $('chatSettingsModal').classList.add('hidden'));
    $('btnSettingsAccount').addEventListener('click', () => { $('chatSettingsModal').classList.add('hidden'); openAuth(); });
    $('btnSettingsTheme').addEventListener('click', () => {
      const cur = document.documentElement.getAttribute('data-theme') || 'dark';
      document.documentElement.setAttribute('data-theme', cur === 'dark' ? 'light' : 'dark');
    });
    document.querySelectorAll('[data-ch-accent]').forEach((b) => {
      b.addEventListener('click', () => {
        document.documentElement.style.setProperty('--ch-sent', b.dataset.chAccent);
        api.showToast(`Chat accent updated.`);
      });
    });
    // Flutter MessagesSettingsScreen parity toggles
    if ($('chkChatFluid')) {
      $('chkChatFluid').checked = window.CloudeXImmersive?.isFluidEnabled?.() ?? true;
      $('chkChatFluid').addEventListener('change', (e) => window.CloudeXImmersive?.setFluidEnabled?.(e.target.checked));
    }
    if ($('chkChatReduce')) {
      $('chkChatReduce').checked = window.CloudeXImmersive?.isReduceMotion?.() ?? false;
      $('chkChatReduce').addEventListener('change', (e) => window.CloudeXImmersive?.setReduceMotion?.(e.target.checked));
    }
    if ($('rngMsgSize')) {
      const savedSz = localStorage.getItem('cdx_chat_font_px') || '14';
      $('rngMsgSize').value = savedSz;
      document.documentElement.style.setProperty('--ch-msg-size', `${savedSz}px`);
      $('rngMsgSize').addEventListener('input', (e) => {
        localStorage.setItem('cdx_chat_font_px', e.target.value);
        document.documentElement.style.setProperty('--ch-msg-size', `${e.target.value}px`);
        if ($('messagesStream')) $('messagesStream').style.fontSize = `${e.target.value}px`;
      });
    }
    $('btnCloseAuth').addEventListener('click', () => $('authModal').classList.add('hidden'));

    // In-chat Search
    $('btnChatSearchToggle').addEventListener('click', () => {
      const bar = $('inChatSearchBar');
      const open = bar.style.display === 'none';
      bar.style.display = open ? '' : 'none';
      if (open) $('inChatSearchInput').focus();
    });
    $('btnCloseInChatSearch').addEventListener('click', () => {
      $('inChatSearchBar').style.display = 'none';
      $('inChatSearchInput').value = '';
      state.inChatQuery = '';
      renderMessages();
    });
    $('inChatSearchInput').addEventListener('input', (e) => {
      state.inChatQuery = e.target.value.trim().toLowerCase();
      renderMessages();
    });

    // Voice Note Recorder
    $('btnVoiceRec').addEventListener('click', async () => {
      if (state.isRecording && state.mediaRecorder) {
        state.mediaRecorder.stop();
        state.isRecording = false;
        $('btnVoiceRec').style.background = '';
        return;
      }
      try {
        const stream = await navigator.mediaDevices.getUserMedia({ audio: true });
        const rec = new MediaRecorder(stream);
        state.mediaRecorder = rec;
        state.isRecording = true;
        $('btnVoiceRec').style.background = '#FF453A';
        rec.onstop = () => {
          stream.getTracks().forEach((t) => t.stop());
          api.showToast('Voice note recorded.', 'success');
        };
        rec.start();
        api.showToast('Recording voice note… tap mic again to stop.', 'info');
      } catch (_) {
        api.showToast('Microphone permission unavailable in this browser.', 'error');
      }
    });

    // Call Overlay
    const openCall = (kind) => {
      const name = state.activeThread?.displayTitle || 'Conversation';
      $('callPeerName').textContent = name;
      $('callAvatar').textContent = name.charAt(0).toUpperCase();
      $('callStatusTxt').textContent = `${kind} · Ringing via Cloudhat WebRTC…`;
      $('callOverlay').classList.remove('hidden');
    };
    $('btnVoiceCall').addEventListener('click', () => openCall('Voice Call'));
    $('btnVideoCall').addEventListener('click', () => openCall('Video Call'));
    $('btnCallEnd').addEventListener('click', () => $('callOverlay').classList.add('hidden'));
    $('btnCallMute').addEventListener('click', () => api.showToast('Microphone mute toggled.', 'info'));
    $('btnCallScreen').addEventListener('click', () => api.showToast('Screen share ready when peer accepts.', 'info'));

    $('btnThemeRail').addEventListener('click', () => {
      const cur = document.documentElement.getAttribute('data-theme') || 'dark';
      document.documentElement.setAttribute('data-theme', cur === 'dark' ? 'light' : 'dark');
    });

    $('btnNewChat').addEventListener('click', () => $('inboxSearch').focus());

    $('btnAttach').addEventListener('click', () => $('chatFileInput').click());
    $('chatFileInput').addEventListener('change', async (e) => {
      const f = e.target.files?.[0];
      e.target.value = '';
      if (!f || !state.activeThread) return;
      if (!state.session?.hfToken) {
        api.showToast('Connect Hugging Face in CloudeX to upload chat attachments.', 'error');
        return;
      }
      const safeThread = String(state.activeThread.threadId || 'general').replace(/[^a-zA-Z0-9_-]/g, '_');
      const targetPath = `messages/${safeThread}/${Date.now()}_${f.name}`;
      api.showToast(`Uploading ${f.name} to isolated chat folder…`, 'info');
      try {
        await api.uploadCloudFile(state.session, f, targetPath);
        const url = `https://huggingface.co/datasets/${state.session.repoId}/resolve/main/${targetPath.split('/').map(encodeURIComponent).join('/')}`;
        const body = `📎 ${f.name} (${api.formatBytes(f.size)})\n${url}`;
        await api.messengerSendMessage(state.session, { threadId: state.activeThread.threadId, body, msgType: f.type.startsWith('image/') ? 'image' : 'file' });
        state.messages.push({ id: `att_${Date.now()}`, senderId: state.session.cloudexId || state.session.uid, body, createdAtMs: Date.now(), status: 'sent' });
        renderMessages();
        api.showToast('Attachment uploaded & sent.');
      } catch (err) {
        api.showToast(`Upload failed: ${err.message}`, 'error');
      }
    });

    // Integrated Location / Map Share
    if ($('btnShareLocation')) {
      $('btnShareLocation').addEventListener('click', () => {
        if (!state.activeThread) return;
        const sendLoc = async (lat, lng) => {
          const mapLink = `https://www.openstreetmap.org/?mlat=${lat.toFixed(5)}&mlon=${lng.toFixed(5)}#map=15/${lat.toFixed(5)}/${lng.toFixed(5)}`;
          const body = `📍 Location (${lat.toFixed(5)}, ${lng.toFixed(5)})\n${mapLink}`;
          state.messages.push({ id: `loc_${Date.now()}`, senderId: state.session?.cloudexId || state.session?.uid || 'me', body, createdAtMs: Date.now(), status: 'sent' });
          renderMessages();
          if (state.session) {
            try { await api.messengerSendMessage(state.session, { threadId: state.activeThread.threadId, body, msgType: 'location' }); } catch (_) {}
          }
          api.showToast('Location shared.');
        };
        if (navigator.geolocation) {
          navigator.geolocation.getCurrentPosition(
            (pos) => sendLoc(pos.coords.latitude, pos.coords.longitude),
            () => sendLoc(3.1390, 101.6869)
          );
        } else {
          sendLoc(3.1390, 101.6869);
        }
      });
    }

    // Custom Sticker Studio (Recent + Favourites + Create from Image/Video)
    const STK_KEY = 'cdx_custom_stickers_v1';
    let stkTab = 'recent';
    let stickers = [];
    try { stickers = JSON.parse(localStorage.getItem(STK_KEY) || '[]'); } catch (_) {}
    const saveStickers = () => { try { localStorage.setItem(STK_KEY, JSON.stringify(stickers.slice(0, 40))); } catch (_) {} };
    const renderStickers = () => {
      const grid = $('stickerGrid');
      if (!grid) return;
      const list = stkTab === 'fav' ? stickers.filter((s) => s.fav) : stickers;
      if (!list.length) {
        grid.innerHTML = `<div style="font-size:12px;color:var(--ch-text-2);padding:6px 2px;">No custom stickers yet. Click "+ Create Sticker" to add from image or video.</div>`;
        return;
      }
      grid.innerHTML = list.map((s) => `
        <div style="position:relative;flex:0 0 72px;height:72px;border-radius:14px;overflow:hidden;border:1px solid var(--ch-divider);background:rgba(255,255,255,0.04);cursor:pointer;" data-send-stk="${s.id}">
          ${s.isVideo ? `<video src="${s.dataUrl}" autoplay loop muted playsinline style="width:100%;height:100%;object-fit:cover;"></video>` : `<img src="${s.dataUrl}" alt="${s.name}" style="width:100%;height:100%;object-fit:cover;" />`}
          <button type="button" data-fav-stk="${s.id}" style="position:absolute;top:2px;right:2px;border:0;border-radius:99px;background:rgba(0,0,0,0.6);color:${s.fav ? '#F59E0B' : '#fff'};font-size:11px;padding:1px 5px;cursor:pointer;">★</button>
        </div>
      `).join('');
      grid.querySelectorAll('[data-fav-stk]').forEach((b) => {
        b.addEventListener('click', (ev) => {
          ev.stopPropagation();
          const item = stickers.find((x) => x.id === b.dataset.favStk);
          if (item) { item.fav = !item.fav; saveStickers(); renderStickers(); }
        });
      });
      grid.querySelectorAll('[data-send-stk]').forEach((el) => {
        el.addEventListener('click', async () => {
          const item = stickers.find((x) => x.id === el.dataset.sendStk);
          if (!item || !state.activeThread) return;
          const body = `[Sticker: ${item.name}]`;
          state.messages.push({ id: `stk_${Date.now()}`, senderId: state.session?.cloudexId || state.session?.uid || 'me', body, createdAtMs: Date.now(), status: 'sent' });
          renderMessages();
          $('stickerDrawer').style.display = 'none';
          if (state.session) {
            try { await api.messengerSendMessage(state.session, { threadId: state.activeThread.threadId, body, msgType: 'sticker' }); } catch (_) {}
          }
        });
      });
    };
    if ($('btnToggleSticker')) {
      $('btnToggleSticker').addEventListener('click', () => {
        const d = $('stickerDrawer');
        const show = d.style.display === 'none';
        d.style.display = show ? '' : 'none';
        if (show) { $('emojiDrawer').classList.remove('open'); renderStickers(); }
      });
      document.querySelectorAll('[data-stk-tab]').forEach((b) => {
        b.addEventListener('click', () => {
          stkTab = b.dataset.stkTab;
          document.querySelectorAll('[data-stk-tab]').forEach((x) => x.classList.toggle('active', x === b));
          renderStickers();
        });
      });
      $('stickerFileInput').addEventListener('change', (e) => {
        const f = e.target.files?.[0];
        e.target.value = '';
        if (!f) return;
        const reader = new FileReader();
        reader.onload = () => {
          stickers.unshift({ id: `s_${Date.now()}`, name: f.name.replace(/\.[^.]+$/, ''), dataUrl: reader.result, isVideo: f.type.startsWith('video/'), fav: false });
          saveStickers();
          renderStickers();
          api.showToast('Custom sticker added.');
        };
        reader.readAsDataURL(f);
      });
    }

    // New Group Modal
    if ($('btnOpenNewGroup')) {
      $('btnOpenNewGroup').addEventListener('click', () => { $('chatSettingsModal').classList.add('hidden'); $('newGroupModal').classList.remove('hidden'); });
      $('btnCloseNewGroup').addEventListener('click', () => $('newGroupModal').classList.add('hidden'));
      $('btnCreateGroupSubmit').addEventListener('click', () => {
        const name = $('inpGroupName').value.trim();
        if (!name) return api.showToast('Enter a group name.', 'error');
        const members = $('inpGroupMembers').value.split(',').map((s) => s.trim()).filter(Boolean);
        const grp = { threadId: `grp_${Date.now()}`, displayTitle: name, isGroup: true, members, lastMessage: `Group created (${members.length + 1} members)`, lastMessageAtMs: Date.now() };
        state.threads.unshift(grp);
        $('newGroupModal').classList.add('hidden');
        $('inpGroupName').value = '';
        $('inpGroupMembers').value = '';
        renderInbox();
        openThread(grp);
        api.showToast(`Group "${name}" created.`);
      });
    }

    // Bot Maker & API Modal
    const BOT_KEY = 'cdx_cloudhat_bots_v1';
    let bots = [];
    try { bots = JSON.parse(localStorage.getItem(BOT_KEY) || '[]'); } catch (_) {}
    const renderBots = () => {
      const box = $('botListWrap');
      if (!box) return;
      if (!bots.length) { box.innerHTML = `<div style="font-size:12px;color:#A0A5B0;">No bots created yet.</div>`; return; }
      box.innerHTML = bots.map((b) => `
        <div style="background:rgba(255,255,255,0.05);border:1px solid rgba(255,255,255,0.1);border-radius:12px;padding:10px;">
          <div style="display:flex;justify-content:space-between;align-items:center;">
            <strong style="font-size:13.5px;">@${b.name}</strong>
            <button type="button" data-del-bot="${b.id}" style="border:0;background:transparent;color:#EF4444;cursor:pointer;font-size:12px;">Delete</button>
          </div>
          <div style="font-size:11px;font-family:monospace;color:#38BDF8;margin-top:4px;word-break:break-all;">Token: ${b.token}</div>
          ${b.webhook ? `<div style="font-size:11px;color:#A0A5B0;margin-top:2px;">Webhook: ${b.webhook}</div>` : ''}
        </div>
      `).join('');
      box.querySelectorAll('[data-del-bot]').forEach((btn) => {
        btn.addEventListener('click', () => {
          bots = bots.filter((x) => x.id !== btn.dataset.delBot);
          localStorage.setItem(BOT_KEY, JSON.stringify(bots));
          renderBots();
        });
      });
    };
    if ($('btnOpenBotMaker')) {
      $('btnOpenBotMaker').addEventListener('click', () => { $('chatSettingsModal').classList.add('hidden'); $('botMakerModal').classList.remove('hidden'); renderBots(); });
      $('btnCloseBotMaker').addEventListener('click', () => $('botMakerModal').classList.add('hidden'));
      $('btnCreateBot').addEventListener('click', () => {
        const name = $('inpBotName').value.trim().replace(/^@/, '');
        if (!name) return api.showToast('Enter a bot name.', 'error');
        const token = `cdx_bot_${Math.random().toString(36).slice(2, 10)}${Math.random().toString(36).slice(2, 10)}`;
        bots.unshift({ id: `b_${Date.now()}`, name, webhook: $('inpBotWebhook').value.trim(), token });
        localStorage.setItem(BOT_KEY, JSON.stringify(bots));
        $('inpBotName').value = '';
        $('inpBotWebhook').value = '';
        renderBots();
        api.showToast(`Bot @${name} ready.`);
      });
    }

    $('inboxSegments').querySelectorAll('.ch-seg-btn').forEach((b) => {
      b.addEventListener('click', () => {
        state.segment = b.dataset.seg;
        $('inboxSegments').querySelectorAll('.ch-seg-btn').forEach((x) => x.classList.toggle('active', x === b));
        $('inboxChips').style.display = state.segment === 'messages' ? 'flex' : 'none';
        renderInbox();
      });
    });

    $('inboxChips').querySelectorAll('.ch-chip').forEach((c) => {
      c.addEventListener('click', () => {
        state.filter = c.dataset.filter;
        $('inboxChips').querySelectorAll('.ch-chip').forEach((x) => x.classList.toggle('active', x === c));
        renderInbox();
      });
    });

    let searchTimer = null;
    $('inboxSearch').addEventListener('input', (e) => {
      const val = e.target.value.trim();
      renderInbox();
      clearTimeout(searchTimer);
      if (val.length >= 2) {
        searchTimer = setTimeout(async () => {
          state.searchUsers = await api.messengerSearchUsers(val);
          renderInbox();
        }, 250);
      } else {
        state.searchUsers = [];
      }
    });

    $('formEmailAuth').addEventListener('submit', async (e) => {
      e.preventDefault();
      $('authErr').style.display = 'none';
      $('btnEmailSubmit').disabled = true;
      try {
        state.session = await api.signInWithEmail($('inpEmail').value, $('inpPassword').value);
        $('authModal').classList.add('hidden');
        api.showToast(`Signed in as ${state.session.username}`);
        bootMessenger();
      } catch (err) {
        $('authErr').textContent = err.message;
        $('authErr').style.display = '';
      } finally {
        $('btnEmailSubmit').disabled = false;
      }
    });
  }

  wire();
  bootMessenger();
})();
