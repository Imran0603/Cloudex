// Cloudflare Worker edge module for CloudeX Social Media Importer (Option 2)
// Bridges user URLs (YouTube / TikTok / X) to configured yt-dlp + FFmpeg backend
// or resolves TikTok & X directly at the edge when no yt-dlp server is configured yet.

const BROWSER_UA =
  'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';

function detectSocialPlatform(url) {
  const low = url.toLowerCase();
  if (low.includes('youtube.com') || low.includes('youtu.be')) return 'youtube';
  if (low.includes('tiktok.com')) return 'tiktok';
  if (low.includes('x.com') || low.includes('twitter.com') || low.includes('t.co/')) return 'x';
  if (low.includes('facebook.com') || low.includes('fb.watch') || low.includes('fb.com')) return 'facebook';
  if (low.includes('instagram.com') || low.includes('instagr.am')) return 'instagram';
  return 'web';
}

function isSafePublicHttpUrl(raw) {
  try {
    const u = new URL(String(raw || '').trim());
    if (u.protocol !== 'http:' && u.protocol !== 'https:') return false;
    const h = u.hostname.toLowerCase();
    if (
      h === 'localhost' ||
      h === '0.0.0.0' ||
      h === '[::1]' ||
      h === '::1' ||
      h.endsWith('.local') ||
      h.endsWith('.internal') ||
      /^127\./.test(h) ||
      /^10\./.test(h) ||
      /^192\.168\./.test(h) ||
      /^169\.254\./.test(h) ||
      /^172\.(1[6-9]|2\d|3[0-1])\./.test(h)
    ) {
      return false;
    }
    return true;
  } catch (_) {
    return false;
  }
}

function buildBrowserHeaders(refererUrl = '') {
  const h = {
    'User-Agent': BROWSER_UA,
    'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,video/mp4,*/*;q=0.8',
    'Accept-Language': 'en-US,en;q=0.9',
  };
  if (refererUrl && isSafePublicHttpUrl(refererUrl)) {
    try {
      const refOrigin = new URL(refererUrl).origin;
      h.Referer = refererUrl;
      h.Origin = refOrigin;
    } catch (_) {}
  }
  return h;
}

function resolveRelativeUrl(raw, baseUrl) {
  if (!raw) return '';
  let cleaned = String(raw)
    .replace(/\\\//g, '/')
    .replace(/\\u002f/gi, '/')
    .replace(/\\u0026/gi, '&')
    .replace(/\\u003d/gi, '=')
    .replace(/&amp;/g, '&')
    .trim();
  if (!cleaned || cleaned.startsWith('blob:') || cleaned.startsWith('data:') || cleaned.startsWith('javascript:')) {
    return '';
  }
  try {
    const resolved = new URL(cleaned, baseUrl).href;
    return isSafePublicHttpUrl(resolved) ? resolved : '';
  } catch (_) {
    return '';
  }
}

function guessExtFromContentType(ct, fallbackUrl = '') {
  const low = String(ct || '').toLowerCase();
  if (low.includes('video/mp4')) return 'mp4';
  if (low.includes('video/webm')) return 'webm';
  if (low.includes('audio/mpeg')) return 'mp3';
  if (low.includes('audio/mp4') || low.includes('audio/aac')) return 'm4a';
  if (low.includes('image/png')) return 'png';
  if (low.includes('image/webp')) return 'webp';
  if (low.includes('image/gif')) return 'gif';
  if (low.includes('image/jpeg') || low.includes('image/jpg')) return 'jpg';
  if (low.includes('application/pdf')) return 'pdf';
  if (low.includes('application/zip')) return 'zip';
  const m = String(fallbackUrl).split('?')[0].match(/\.([a-z0-9]{2,5})$/i);
  return m ? m[1].toLowerCase() : 'mp4';
}

function extractMetaContent(html, propName) {
  const re1 = new RegExp(`<meta[^>]+(?:property|name)=["']${propName}["'][^>]+content=["']([^"']+)["']`, 'i');
  const re2 = new RegExp(`<meta[^>]+content=["']([^"']+)["'][^>]+(?:property|name)=["']${propName}["']`, 'i');
  const m = html.match(re1) || html.match(re2);
  return m ? m[1].replace(/&amp;/g, '&').trim() : '';
}

function extractTitleTag(html) {
  const m = html.match(/<title[^>]*>([\s\S]*?)<\/title>/i);
  return m ? m[1].replace(/\s+/g, ' ').trim() : '';
}

function extractVideoCandidatesFromHtml(html, baseUrl) {
  const seen = new Set();
  const ordered = [];
  const push = (raw, labelHint = '') => {
    const u = resolveRelativeUrl(raw, baseUrl);
    if (!u || seen.has(u)) return;
    const low = u.toLowerCase();
    if (low.includes('favicon') || low.includes('.css') || low.includes('.js')) return;
    seen.add(u);
    ordered.push({ url: u, labelHint });
  };

  // 1. <video src="..."> and <source src="..."> tags
  const tagRe = /<(?:video|source)\b[^>]*\bsrc=["']([^"']+)["'][^>]*>/gi;
  let m;
  while ((m = tagRe.exec(html)) !== null) {
    push(m[1], 'Video HD (MP4)');
    if (ordered.length >= 12) break;
  }

  // 2. JSON / Script progressive MP4 & WebM URLs (handles escaped slashes/unicode)
  const unescaped = html
    .replace(/\\\//g, '/')
    .replace(/\\u002f/gi, '/')
    .replace(/\\u0026/gi, '&')
    .replace(/\\u003d/gi, '=');

  const jsonVideoRe = /"(?:contentUrl|video_url|videoUrl|mp4Url|mp4_url|hd_src|sd_src|downloadUrl|file)"\s*:\s*"(https?:\/\/[^"]+)"/gi;
  while ((m = jsonVideoRe.exec(unescaped)) !== null) {
    push(m[1], 'Video HD (MP4)');
    if (ordered.length >= 16) break;
  }

  const directFileRe = /https?:\/\/[^\s"'<>\\)]+?\.(?:mp4|webm|m4v)(?:\?[^\s"'<>\\)]*)?/gi;
  while ((m = directFileRe.exec(unescaped)) !== null) {
    push(m[0], 'Video Stream (MP4)');
    if (ordered.length >= 20) break;
  }

  // 3. OpenGraph / Twitter meta tags (checked AFTER direct video links so embed URLs don't shadow MP4)
  for (const prop of ['og:video:secure_url', 'og:video:url', 'og:video', 'twitter:player:stream']) {
    const val = extractMetaContent(html, prop);
    if (val) push(val, 'Video (OpenGraph)');
  }

  return ordered;
}

async function verifyMediaCandidate(candidateUrl, refererUrl) {
  const headers = {
    'User-Agent': BROWSER_UA,
    'Accept': '*/*',
    ...(refererUrl ? { Referer: refererUrl } : {}),
  };
  try {
    let res = await fetch(candidateUrl, { method: 'HEAD', redirect: 'follow', headers });
    if (res.status === 405 || res.status === 403 || res.status === 400) {
      res = await fetch(candidateUrl, {
        method: 'GET',
        redirect: 'follow',
        headers: { ...headers, Range: 'bytes=0-1' },
      });
      try { await res.body?.cancel(); } catch (_) {}
    }
    if (!res.ok) return null;
    const ct = (res.headers.get('content-type') || '').toLowerCase();
    if (ct.includes('text/html') || ct.includes('application/xhtml') || ct.includes('text/plain')) {
      return null;
    }
    return {
      finalUrl: res.url || candidateUrl,
      contentType: ct.split(';')[0].trim() || 'video/mp4',
      contentLength: Number(res.headers.get('content-length') || 0),
    };
  } catch (_) {
    return null;
  }
}

async function resolveOpenGraphOrDirectAtEdge(targetUrl, platform, workerOrigin = '') {
  try {
    if (!isSafePublicHttpUrl(targetUrl)) return null;
    const res = await fetch(targetUrl, {
      method: 'GET',
      redirect: 'follow',
      headers: buildBrowserHeaders(targetUrl),
    });
    if (!res.ok) return null;
    const finalPageUrl = res.url || targetUrl;
    const ct = (res.headers.get('content-type') || '').toLowerCase();
    const cl = Number(res.headers.get('content-length') || 0);

    const makeProxy = (mediaUrl) =>
      workerOrigin
        ? `${workerOrigin}/api/social/proxy?url=${encodeURIComponent(mediaUrl)}&ref=${encodeURIComponent(finalPageUrl)}`
        : '';

    if (
      ct.startsWith('video/') ||
      ct.startsWith('audio/') ||
      ct.startsWith('image/') ||
      ct.includes('application/pdf') ||
      ct.includes('application/zip') ||
      ct.includes('application/octet-stream')
    ) {
      try { await res.body?.cancel(); } catch (_) {}
      const ext = guessExtFromContentType(ct, finalPageUrl);
      const kind = ct.startsWith('image/') ? 'image' : ct.startsWith('audio/') ? 'audio' : 'video';
      return {
        ok: true,
        source: 'edge_direct',
        platform,
        pageUrl: finalPageUrl,
        title: `${platform}_${Date.now()}`.slice(0, 80),
        author: '',
        thumbnailUrl: kind === 'image' ? finalPageUrl : '',
        durationSec: 0,
        items: [
          {
            id: 'direct_0',
            label: `Direct ${ext.toUpperCase()} File`,
            kind,
            ext,
            mimeType: ct.split(';')[0] || 'application/octet-stream',
            width: 0,
            height: 0,
            filesizeBytes: cl,
            directUrl: finalPageUrl,
            proxyUrl: makeProxy(finalPageUrl),
            refererUrl: finalPageUrl,
            needsServerMerge: false,
          },
        ],
      };
    }

    if (ct.includes('text/html') || ct.includes('application/xhtml')) {
      const text = (await res.text()).slice(0, 320000);
      const candidates = extractVideoCandidatesFromHtml(text, finalPageUrl).slice(0, 6);
      const checks = await Promise.all(
        candidates.map(async (c, i) => {
          const v = await verifyMediaCandidate(c.url, finalPageUrl);
          if (!v) return null;
          const ext = guessExtFromContentType(v.contentType, v.finalUrl);
          return {
            id: `edge_vid_${i}`,
            label: i === 0 ? `Video HD (${ext.toUpperCase()})` : `Video ${i + 1} (${ext.toUpperCase()})`,
            kind: 'video',
            ext,
            mimeType: v.contentType.startsWith('video/') ? v.contentType : 'video/mp4',
            width: 0,
            height: 0,
            filesizeBytes: v.contentLength,
            directUrl: v.finalUrl,
            proxyUrl: makeProxy(v.finalUrl),
            refererUrl: finalPageUrl,
            needsServerMerge: false,
          };
        }),
      );

      const items = checks.filter(Boolean);
      const ogImageRaw =
        extractMetaContent(text, 'og:image:secure_url') ||
        extractMetaContent(text, 'og:image');
      const ogImage = resolveRelativeUrl(ogImageRaw, finalPageUrl);
      const ogTitle =
        extractMetaContent(text, 'og:title') ||
        extractMetaContent(text, 'twitter:title') ||
        extractTitleTag(text) ||
        `${platform}_${Date.now()}`;

      if (ogImage) {
        items.push({
          id: 'og_image',
          label: 'Image / Cover (JPG)',
          kind: 'image',
          ext: 'jpg',
          mimeType: 'image/jpeg',
          width: 0,
          height: 0,
          filesizeBytes: 0,
          directUrl: ogImage,
          proxyUrl: makeProxy(ogImage),
          refererUrl: finalPageUrl,
          needsServerMerge: false,
        });
      }
      if (items.length > 0) {
        return {
          ok: true,
          source: 'edge_opengraph',
          platform,
          pageUrl: finalPageUrl,
          title: ogTitle.slice(0, 80),
          author: '',
          thumbnailUrl: ogImage || '',
          durationSec: 0,
          items,
        };
      }
    }
  } catch (_) {}
  return null;
}

function parseTwitterStatus(rawUrl) {
  const m = rawUrl.match(/(?:x\.com|twitter\.com)\/([A-Za-z0-9_]+)\/status\/(\d+)/i);
  if (!m) return null;
  return { user: m[1], id: m[2] };
}

async function resolveTwitterAtEdge(rawUrl) {
  let targetUrl = rawUrl;
  if (rawUrl.toLowerCase().includes('t.co/')) {
    try {
      const head = await fetch(rawUrl, { method: 'GET', redirect: 'follow' });
      if (head.url) targetUrl = head.url;
    } catch (_) {}
  }

  const parsed = parseTwitterStatus(targetUrl);
  if (!parsed) return null;

  const apiUrl = `https://api.fxtwitter.com/${encodeURIComponent(parsed.user)}/status/${parsed.id}`;
  const res = await fetch(apiUrl, {
    headers: { 'User-Agent': 'CloudeX-Cloud-Importer/1.0' },
  });
  if (!res.ok) return null;
  const data = await res.json().catch(() => null);
  const tweet = data && data.tweet;
  if (!tweet) return null;

  const media = tweet.media || {};
  const items = [];
  const videos = Array.isArray(media.videos) ? media.videos : [];
  const photos = Array.isArray(media.photos) ? media.photos : [];

  videos.forEach((v, idx) => {
    const directUrl = v.url || '';
    if (!directUrl) return;
    items.push({
      id: `x_vid_${idx}`,
      label: videos.length > 1 ? `Video ${idx + 1} (${v.height || 'HD'}p MP4)` : `Video (${v.height || 'HD'}p MP4)`,
      kind: 'video',
      ext: 'mp4',
      mimeType: 'video/mp4',
      width: v.width || 0,
      height: v.height || 0,
      filesizeBytes: 0,
      directUrl,
      needsServerMerge: false,
    });
  });

  photos.forEach((p, idx) => {
    const directUrl = p.url || '';
    if (!directUrl) return;
    items.push({
      id: `x_img_${idx}`,
      label: photos.length > 1 ? `Photo ${idx + 1}` : 'Photo HD',
      kind: 'image',
      ext: 'jpg',
      mimeType: 'image/jpeg',
      width: p.width || 0,
      height: p.height || 0,
      filesizeBytes: 0,
      directUrl,
      needsServerMerge: false,
    });
  });

  if (items.length === 0) return null;
  const authorName = (tweet.author && (tweet.author.name || tweet.author.screen_name)) || parsed.user;
  const cleanTitle = (tweet.text || `X post by ${authorName}`).replace(/https?:\/\/\S+/g, '').trim() || `X_${parsed.id}`;

  return {
    ok: true,
    source: 'edge_fxtwitter',
    platform: 'x',
    title: cleanTitle.slice(0, 80),
    author: authorName,
    thumbnailUrl: (videos[0] && videos[0].thumbnail_url) || (photos[0] && photos[0].url) || '',
    durationSec: videos[0] && videos[0].duration ? Math.round(videos[0].duration) : 0,
    items,
  };
}

async function resolveTikTokAtEdge(rawUrl) {
  const apiUrl = `https://www.tikwm.com/api/?url=${encodeURIComponent(rawUrl)}&hd=1`;
  const res = await fetch(apiUrl, {
    headers: { 'User-Agent': 'CloudeX-Cloud-Importer/1.0' },
  });
  if (!res.ok) return null;
  const payload = await res.json().catch(() => null);
  if (!payload || payload.code !== 0 || !payload.data) return null;

  const d = payload.data;
  const items = [];
  const images = Array.isArray(d.images) ? d.images : [];

  if (images.length > 0) {
    images.forEach((imgUrl, idx) => {
      if (!imgUrl) return;
      items.push({
        id: `tt_img_${idx}`,
        label: `Photo ${idx + 1}`,
        kind: 'image',
        ext: 'jpg',
        mimeType: 'image/jpeg',
        width: 0,
        height: 0,
        filesizeBytes: 0,
        directUrl: imgUrl,
        needsServerMerge: false,
      });
    });
  } else {
    if (d.hdplay) {
      items.push({
        id: 'tt_hd',
        label: 'Video HD (No Watermark)',
        kind: 'video',
        ext: 'mp4',
        mimeType: 'video/mp4',
        width: 0,
        height: 1080,
        filesizeBytes: d.hd_size || 0,
        directUrl: d.hdplay,
        needsServerMerge: false,
      });
    }
    if (d.play) {
      items.push({
        id: 'tt_sd',
        label: 'Video SD (No Watermark)',
        kind: 'video',
        ext: 'mp4',
        mimeType: 'video/mp4',
        width: 0,
        height: 720,
        filesizeBytes: d.size || 0,
        directUrl: d.play,
        needsServerMerge: false,
      });
    }
  }

  if (d.music) {
    items.push({
      id: 'tt_audio',
      label: 'Original Audio MP3',
      kind: 'audio',
      ext: 'mp3',
      mimeType: 'audio/mpeg',
      width: 0,
      height: 0,
      filesizeBytes: 0,
      directUrl: d.music,
      needsServerMerge: false,
    });
  }

  if (items.length === 0) return null;
  return {
    ok: true,
    source: 'edge_tikwm',
    platform: 'tiktok',
    title: (d.title || `TikTok_${d.id || 'video'}`).trim().slice(0, 80),
    author: (d.author && (d.author.nickname || d.author.unique_id)) || '',
    thumbnailUrl: d.cover || d.origin_cover || '',
    durationSec: d.duration || 0,
    items,
  };
}

export async function handleSocialApiRequest({ request, url, env, jsonResponse, corsHeaders }) {
  if (url.pathname === '/api/social/resolve' && request.method === 'POST') {
    const body = await request.json().catch(() => ({}));
    const targetUrl = String(body.url || '').trim();
    const overrideEndpoint = String(body.backendUrl || '').trim().replace(/\/+$/, '');
    const configuredEndpoint = String(env.SOCIAL_YTDLP_ENDPOINT || '').trim().replace(/\/+$/, '');
    const ytdlpEndpoint = overrideEndpoint || configuredEndpoint;

    if (!targetUrl.startsWith('http://') && !targetUrl.startsWith('https://')) {
      return jsonResponse({ ok: false, error: 'Valid HTTP/HTTPS link is required' }, 400);
    }

    // 1. Try Option 2 yt-dlp + FFmpeg backend when configured
    if (ytdlpEndpoint) {
      try {
        const backendSecret = String(env.CLOUDEX_SOCIAL_SECRET || '').trim();
        const res = await fetch(`${ytdlpEndpoint}/resolve`, {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
            ...(backendSecret ? { 'X-Cloudex-Secret': backendSecret } : {}),
          },
          body: JSON.stringify({ url: targetUrl }),
        });
        if (res.ok) {
          const data = await res.json();
          if (data && data.ok && Array.isArray(data.items)) {
            data.items = data.items.map((item) => {
              if (!item.directUrl && item.serverDownloadPath) {
                return {
                  ...item,
                  directUrl: `${url.origin}/api/social/download?backend=${encodeURIComponent(ytdlpEndpoint)}&path=${encodeURIComponent(item.serverDownloadPath)}`,
                };
              }
              return item;
            });
            return jsonResponse(data, 200);
          }
        }
      } catch (_) {}
    }

    // 2. Built-in Edge Fallbacks for X, TikTok, FB, IG & direct/OpenGraph links
    const platform = detectSocialPlatform(targetUrl);
    if (platform === 'x') {
      const resolved = await resolveTwitterAtEdge(targetUrl);
      if (resolved) return jsonResponse(resolved, 200);
    } else if (platform === 'tiktok') {
      const resolved = await resolveTikTokAtEdge(targetUrl);
      if (resolved) return jsonResponse(resolved, 200);
    } else {
      const resolved = await resolveOpenGraphOrDirectAtEdge(targetUrl, platform, url.origin);
      if (resolved) return jsonResponse(resolved, 200);
    }

    return jsonResponse({
      ok: false,
      platform,
      needsClientFallback: true,
      error: ytdlpEndpoint
        ? 'Backend could not resolve link; client-side fallback recommended.'
        : 'SOCIAL_YTDLP_ENDPOINT not configured; use client-side resolver.',
    }, 422);
  }

  if (url.pathname === '/api/social/download' && request.method === 'GET') {
    const backend = (url.searchParams.get('backend') || env.SOCIAL_YTDLP_ENDPOINT || '').trim().replace(/\/+$/, '');
    const dlPath = url.searchParams.get('path') || '';
    if (!backend || !dlPath.startsWith('/download')) {
      return jsonResponse({ ok: false, error: 'Invalid backend download parameters' }, 400);
    }
    const backendSecret = String(env.CLOUDEX_SOCIAL_SECRET || '').trim();
    const upstream = await fetch(`${backend}${dlPath}`, {
      headers: backendSecret ? { 'X-Cloudex-Secret': backendSecret } : {},
    });
    if (!upstream.ok) {
      return jsonResponse({ ok: false, error: `Upstream download failed (${upstream.status})` }, upstream.status);
    }
    const headers = new Headers(corsHeaders);
    headers.set('Content-Type', upstream.headers.get('Content-Type') || 'application/octet-stream');
    const disp = upstream.headers.get('Content-Disposition');
    if (disp) headers.set('Content-Disposition', disp);
    return new Response(upstream.body, { status: 200, headers });
  }

  if (url.pathname === '/api/social/proxy' && request.method === 'GET') {
    const mediaUrl = (url.searchParams.get('url') || '').trim();
    const refUrl = (url.searchParams.get('ref') || '').trim();
    if (!isSafePublicHttpUrl(mediaUrl)) {
      return jsonResponse({ ok: false, error: 'Invalid or blocked proxy media URL' }, 400);
    }
    const reqHeaders = {
      'User-Agent': BROWSER_UA,
      'Accept': '*/*',
      'Accept-Language': 'en-US,en;q=0.9',
    };
    const rangeHdr = request.headers.get('Range');
    if (rangeHdr) reqHeaders.Range = rangeHdr;
    if (refUrl && isSafePublicHttpUrl(refUrl)) {
      try {
        reqHeaders.Referer = refUrl;
        reqHeaders.Origin = new URL(refUrl).origin;
      } catch (_) {}
    }

    const upstream = await fetch(mediaUrl, {
      method: 'GET',
      redirect: 'follow',
      headers: reqHeaders,
    });
    if (!upstream.ok && upstream.status !== 206) {
      return jsonResponse({ ok: false, error: `Upstream proxy failed (${upstream.status})` }, upstream.status);
    }
    const headers = new Headers(corsHeaders);
    headers.set('Content-Type', upstream.headers.get('Content-Type') || 'application/octet-stream');
    const cl = upstream.headers.get('Content-Length');
    if (cl) headers.set('Content-Length', cl);
    const cr = upstream.headers.get('Content-Range');
    if (cr) headers.set('Content-Range', cr);
    const ar = upstream.headers.get('Accept-Ranges');
    if (ar) headers.set('Accept-Ranges', ar);
    return new Response(upstream.body, { status: upstream.status, headers });
  }

  return null;
}
