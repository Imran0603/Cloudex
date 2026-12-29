/**
 * CloudeX Music Studio - AI Enhanced LRC Generator (Cloudflare Workers AI)
 * Uses `@cf/openai/whisper-large-v3-turbo` with true per-chunk multilingual decoding
 * (3+ languages in a single song), stuck-timestamp repair, and musical phrase splitting.
 */

function fmtLrcTime(sec) {
  const safe = Math.max(0, Number.isFinite(sec) ? sec : 0);
  const mins = Math.floor(safe / 60);
  const secs = Math.floor(safe % 60);
  const cs = Math.floor((safe - Math.floor(safe)) * 100);
  return `${String(mins).padStart(2, '0')}:${String(secs).padStart(2, '0')}.${String(cs).padStart(2, '0')}`;
}

function arrayBufferToBase64(buffer) {
  const bytes = new Uint8Array(buffer);
  const chunkSize = 0x8000;
  let binary = '';
  for (let i = 0; i < bytes.length; i += chunkSize) {
    const slice = bytes.subarray(i, i + chunkSize);
    binary += String.fromCharCode.apply(null, slice);
  }
  return btoa(binary);
}

function parseVttTimestamp(raw) {
  const clean = String(raw || '').trim().replace(',', '.');
  const parts = clean.split(':').map((p) => Number(p));
  if (parts.some((n) => !Number.isFinite(n))) return 0;
  if (parts.length === 3) return parts[0] * 3600 + parts[1] * 60 + parts[2];
  if (parts.length === 2) return parts[0] * 60 + parts[1];
  return parts[0] || 0;
}

function stripVttInlineTags(raw) {
  return String(raw || '')
    .replace(/<\/?[a-zA-Z0-9.:_-]+>/g, ' ')
    .replace(/\s+/g, ' ')
    .trim();
}

function parseWebVtt(vttText) {
  const cues = [];
  if (typeof vttText !== 'string' || !vttText.trim()) return cues;
  const blocks = vttText.replace(/\r\n/g, '\n').split(/\n{2,}/);
  for (const block of blocks) {
    const lines = block.split('\n').map((l) => l.trim()).filter(Boolean);
    if (lines.length === 0) continue;
    const timingLineIdx = lines.findIndex((l) => l.includes('-->'));
    if (timingLineIdx < 0) continue;
    const timingLine = lines[timingLineIdx];
    const [startRaw, endRest] = timingLine.split('-->');
    const endRaw = String(endRest || '').trim().split(/\s+/)[0];
    const start = parseVttTimestamp(startRaw);
    const end = parseVttTimestamp(endRaw);
    const rawBody = lines.slice(timingLineIdx + 1).join(' ');
    const cleanText = stripVttInlineTags(rawBody);
    if (!cleanText) continue;

    const inlineWords = [];
    const tagRegex = /<(\d{1,2}:)?\d{2}:\d{2}[.,]\d{2,3}>([^<]*)/g;
    let m;
    while ((m = tagRegex.exec(rawBody)) !== null) {
      const tsStr = m[0].slice(1, m[0].indexOf('>'));
      const chunkText = stripVttInlineTags(m[2] || '');
      if (!chunkText) continue;
      for (const tok of chunkText.split(/\s+/).filter(Boolean)) {
        inlineWords.push({ start: parseVttTimestamp(tsStr), word: tok });
      }
    }

    cues.push({
      start,
      end: end > start ? end : start + 2.2,
      text: cleanText,
      words: inlineWords,
    });
  }
  return cues;
}

function isLikelyHallucination(text) {
  const raw = String(text || '').trim();
  if (!raw) return true;
  const alphaNum = raw.replace(/[\s\p{P}\p{S}]/gu, '');
  if (!alphaNum) return true;

  const lower = raw.toLowerCase();
  const junkPhrases = [
    'thank you for watching',
    'thanks for watching',
    'subscribe to my channel',
    'like and subscribe',
    'please subscribe',
    'subtitles by',
    'amara.org',
    'mbc뉴스',
    'mbc 뉴스',
    '시청해 주셔서 감사합니다',
    '구독과 좋아요',
    'ご視聴ありがとうございました',
    'チャンネル登録',
    'terima kasih kerana menonton',
    'terima kasih telah menonton',
    'jangan lupa subscribe',
  ];
  for (const p of junkPhrases) {
    if (lower.includes(p) && lower.length <= p.length + 18) return true;
  }

  // Only reject extreme unhyphenated single-word Whisper loops (preserve musical hooks like "love-love-love")
  const tokens = lower.split(/\s+/).filter(Boolean);
  if (tokens.length >= 10 && !lower.includes('-')) {
    const uniq = new Set(tokens);
    if (uniq.size === 1) return true;
  }
  return false;
}

function detectScript(token) {
  const s = String(token || '');
  if (/[\uAC00-\uD7AF\u1100-\u11FF\u3130-\u318F]/.test(s)) return 'hangul';
  if (/[\u3040-\u30FF]/.test(s)) return 'kana';
  if (/[\u4E00-\u9FFF]/.test(s)) return 'cjk';
  if (/[\u0600-\u06FF]/.test(s)) return 'arabic';
  if (/[\u0400-\u04FF]/.test(s)) return 'cyrillic';
  return 'latin';
}

function wordWeight(token) {
  const s = String(token || '').trim();
  const hyphenCount = (s.match(/-/g) || []).length;
  return Math.max(1, Math.min(8, s.replace(/[^\p{L}\p{N}]/gu, '').length * 0.4 + hyphenCount * 0.8 + 0.6));
}

/**
 * Repairs Whisper's clamped/duplicate or backwards word timestamps using monotonic anchor
 * interpolation weighted by token length/syllable density.
 */
function repairWordTimings(rawWords, minAnchorSec = 0) {
  if (!Array.isArray(rawWords) || rawWords.length === 0) return [];
  const words = rawWords
    .map((w) => ({
      text: String(w.text || w.word || '').trim(),
      start: Math.max(minAnchorSec, Number(w.start ?? minAnchorSec) || 0),
      end: Number(w.end ?? 0) || 0,
    }))
    .filter((w) => w.text.length > 0);

  if (words.length === 0) return [];

  // Forward pass: find indices whose start strictly advances from previous anchor
  const anchors = [0];
  let lastAnchorStart = words[0].start;
  for (let i = 1; i < words.length; i++) {
    if (words[i].start > lastAnchorStart + 0.025) {
      anchors.push(i);
      lastAnchorStart = words[i].start;
    }
  }

  for (let a = 0; a < anchors.length; a++) {
    const startIdx = anchors[a];
    const startSec = words[startIdx].start;
    const hasNext = a + 1 < anchors.length;
    const nextIdx = hasNext ? anchors[a + 1] : words.length;
    const count = nextIdx - startIdx;
    if (count <= 1) continue;

    let totalW = 0;
    for (let k = startIdx; k < nextIdx; k++) {
      totalW += wordWeight(words[k].text);
    }

    const span = hasNext
      ? Math.max(0.18 * count, words[nextIdx].start - startSec)
      : Math.max(0.28 * count, (words[nextIdx - 1].end > startSec ? words[nextIdx - 1].end - startSec : 0.28 * count));

    let accumW = 0;
    for (let k = startIdx; k < nextIdx; k++) {
      const frac = totalW > 0 ? accumW / totalW : (k - startIdx) / count;
      words[k].start = startSec + span * frac;
      accumW += wordWeight(words[k].text);
    }
  }

  // Ensure strictly non-decreasing starts and valid end estimates
  for (let i = 0; i < words.length; i++) {
    if (i > 0 && words[i].start <= words[i - 1].start + 0.02) {
      words[i].start = words[i - 1].start + 0.14;
    }
    const nextStart = i + 1 < words.length ? words[i + 1].start : words[i].start + 0.36;
    const estEnd = words[i].end > words[i].start + 0.08 ? words[i].end : Math.min(nextStart, words[i].start + 0.42);
    words[i].end = Math.max(words[i].start + 0.08, estEnd);
  }
  return words;
}

/**
 * Splits continuous words into musical LRC lines using pause gaps, script shifts,
 * punctuation boundaries, and line length limits, adding blank break lines on >= 2.2s gaps.
 */
function splitWordsIntoLyricLines(words) {
  if (!Array.isArray(words) || words.length === 0) return [];
  const buckets = [];
  let current = [];

  const flushCurrent = () => {
    if (current.length === 0) return;
    const text = current.map((w) => w.text).join(' ').trim();
    if (!isLikelyHallucination(text)) {
      const start = current[0].start;
      const end = Math.max(start + 0.35, current[current.length - 1].end);
      buckets.push({
        start: Number(start.toFixed(3)),
        end: Number(end.toFixed(3)),
        text,
        isBreak: false,
        words: current.map((w) => ({
          start: Number(w.start.toFixed(3)),
          end: Number(w.end.toFixed(3)),
          text: w.text,
        })),
      });
    }
    current = [];
  };

  for (let i = 0; i < words.length; i++) {
    const w = words[i];
    if (current.length > 0) {
      const prev = current[current.length - 1];
      const gap = w.start - prev.end;
      const lineDur = w.start - current[0].start;
      const curTextLen = current.reduce((acc, item) => acc + item.text.length + 1, 0);
      const prevScript = detectScript(prev.text);
      const curScript = detectScript(w.text);
      const sentenceEnd = /[.?!]$/.test(prev.text);
      const clauseComma = /,$/.test(prev.text) && current.length >= 4;
      const scriptSwitchSplit = prevScript !== curScript && current.length >= 2 && gap >= 0.22;

      if (
        gap >= 0.55 ||
        sentenceEnd ||
        clauseComma ||
        scriptSwitchSplit ||
        current.length >= 9 ||
        curTextLen >= 42 ||
        lineDur >= 4.0
      ) {
        flushCurrent();
        if (gap >= 2.2 && buckets.length > 0) {
          buckets.push({
            start: Number((prev.end + 0.05).toFixed(3)),
            end: Number(w.start.toFixed(3)),
            text: '',
            isBreak: true,
            words: [],
          });
        }
      }
    }
    current.push(w);
  }
  flushCurrent();
  return buckets;
}

/**
 * Converts Whisper output (`segments` / `vtt` / `words` / `text`) into Standard LRC,
 * Enhanced LRC, flat repaired words, and structured musical lines shifted by `offsetSec`.
 */
function buildLrcFromWhisper(result, offsetSec = 0) {
  const offset = Number.isFinite(offsetSec) ? Math.max(0, offsetSec) : 0;
  const rawSegments = Array.isArray(result?.segments) ? result.segments : [];
  const topWords = Array.isArray(result?.words) ? result.words : [];

  let segments = [];
  for (const seg of rawSegments) {
    const segText = String(seg?.text || '').trim();
    if (segText) {
      segments.push(seg);
    } else if (typeof seg?.vtt === 'string' && seg.vtt.trim()) {
      segments.push(...parseWebVtt(seg.vtt));
    }
  }
  if (segments.length === 0 && typeof result?.vtt === 'string' && result.vtt.trim()) {
    segments = parseWebVtt(result.vtt);
  }

  let flatWords = [];
  if (segments.length > 0) {
    for (const seg of segments) {
      const text = stripVttInlineTags(seg?.text || '');
      if (isLikelyHallucination(text)) continue;

      const rawStart = Number(seg?.start ?? 0);
      const rawEnd = Number(seg?.end ?? rawStart + 2.2);
      const segStart = Math.max(0, rawStart) + offset;
      const segEnd = Math.max(segStart + 0.35, rawEnd + offset);

      let segWords = Array.isArray(seg?.words) && seg.words.length > 0
        ? seg.words.map((w) => ({
            text: String(w?.word || w?.text || '').trim(),
            start: Math.max(segStart, Number(w?.start ?? rawStart) + offset),
            end: Number(w?.end ?? 0) > 0 ? Number(w.end) + offset : 0,
          }))
        : topWords
            .filter((w) => {
              const ws = Number(w?.start ?? -1);
              return ws >= rawStart - 0.18 && ws <= rawEnd + 0.18;
            })
            .map((w) => ({
              text: String(w?.word || w?.text || '').trim(),
              start: Math.max(segStart, Number(w?.start ?? rawStart) + offset),
              end: Number(w?.end ?? 0) > 0 ? Number(w.end) + offset : 0,
            }));

      segWords = segWords.filter((w) => w.text.length > 0);
      if (segWords.length > 0) {
        flatWords.push(...segWords);
      } else {
        const tokens = text.split(/\s+/).filter(Boolean);
        const span = Math.max(0.4, segEnd - segStart);
        tokens.forEach((tok, idx) => {
          flatWords.push({
            start: segStart + (span * idx) / Math.max(1, tokens.length),
            end: segStart + (span * (idx + 1)) / Math.max(1, tokens.length),
            text: tok,
          });
        });
      }
    }
  } else if (topWords.length > 0) {
    flatWords = topWords
      .map((w) => ({
        text: String(w?.word || w?.text || '').trim(),
        start: Math.max(0, Number(w?.start ?? 0)) + offset,
        end: Number(w?.end ?? 0) > 0 ? Number(w.end) + offset : 0,
      }))
      .filter((w) => w.text.length > 0);
  } else if (typeof result?.text === 'string' && !isLikelyHallucination(result.text)) {
    const clean = result.text.trim();
    const tokens = clean.split(/\s+/).filter(Boolean);
    flatWords = tokens.map((tok, i) => ({
      start: offset + i * 0.36,
      end: offset + (i + 1) * 0.36,
      text: tok,
    }));
  }

  const repairedWords = repairWordTimings(flatWords, offset);
  const structuredLines = splitWordsIntoLyricLines(repairedWords);

  const standardLines = [];
  const enhancedLines = [];
  let totalWords = 0;

  for (const line of structuredLines) {
    const tag = `[${fmtLrcTime(line.start)}]`;
    if (line.isBreak || line.words.length === 0) {
      standardLines.push(tag);
      enhancedLines.push(tag);
      continue;
    }
    standardLines.push(`${tag}${line.text}`);
    const wordSeq = line.words
      .map((w, idx) => (idx === 0 ? w.text : `<${fmtLrcTime(w.start)}>${w.text}`))
      .join(' ');
    enhancedLines.push(`${tag}${wordSeq}`);
    totalWords += line.words.length;
  }

  return {
    standardLrc: standardLines.join('\n'),
    enhancedLrc: enhancedLines.join('\n'),
    lines: structuredLines,
    words: repairedWords.map((w) => ({
      start: Number(w.start.toFixed(3)),
      end: Number(w.end.toFixed(3)),
      text: w.text,
    })),
    lineCount: structuredLines.filter((l) => !l.isBreak).length,
    wordCount: totalWords,
  };
}

export async function handleMusicLyricsAiRequest({ request, url, env, jsonResponse }) {
  if (url.pathname !== '/api/music/enhanced-lrc' || request.method !== 'POST') {
    return null;
  }

  if (!env.AI) {
    return jsonResponse(
      { ok: false, error: 'Workers AI binding (env.AI) is not configured on this gateway.' },
      503
    );
  }

  try {
    const contentType = (request.headers.get('content-type') || '').toLowerCase();
    let audioBase64 = '';
    let language = '';
    let prompt = '';
    let offsetSec = 0;

    if (contentType.includes('application/json')) {
      const body = await request.json();
      language = String(body.language || '').trim();
      prompt = String(body.prompt || '').trim();
      offsetSec = Number(body.offsetSec ?? url.searchParams.get('offsetSec') ?? 0) || 0;
      if (body.audioBase64) {
        audioBase64 = String(body.audioBase64).trim();
      } else if (body.audioUrl) {
        const res = await fetch(String(body.audioUrl));
        if (!res.ok) {
          return jsonResponse({ ok: false, error: `Failed to fetch audioUrl (${res.status})` }, 400);
        }
        const buf = await res.arrayBuffer();
        if (buf.byteLength > 18 * 1024 * 1024) {
          return jsonResponse({ ok: false, error: 'Audio exceeds 18 MB Workers AI limit.' }, 413);
        }
        audioBase64 = arrayBufferToBase64(buf);
      }
    } else {
      const buf = await request.arrayBuffer();
      if (buf.byteLength > 18 * 1024 * 1024) {
        return jsonResponse({ ok: false, error: 'Audio exceeds 18 MB Workers AI limit.' }, 413);
      }
      audioBase64 = arrayBufferToBase64(buf);
      language = (url.searchParams.get('language') || '').trim();
      prompt = (url.searchParams.get('prompt') || '').trim();
      offsetSec = Number(url.searchParams.get('offsetSec') ?? 0) || 0;
    }

    if (!audioBase64) {
      return jsonResponse({ ok: false, error: 'Missing audio payload (binary body, audioBase64, or audioUrl).' }, 400);
    }

    const normalizedLang = language.toLowerCase();
    const isMultilingual = !normalizedLang || normalizedLang === 'auto' || normalizedLang === 'multi' || normalizedLang === 'multilingual';

    const aiInput = {
      audio: audioBase64,
      task: 'transcribe',
      vad_filter: false,
      condition_on_previous_text: false,
    };
    if (!isMultilingual) {
      aiInput.language = normalizedLang;
    }
    if (prompt) {
      aiInput.initial_prompt = prompt.slice(0, 320);
    }

    let whisperResult;
    try {
      whisperResult = await env.AI.run('@cf/openai/whisper-large-v3-turbo', {
        ...aiInput,
        temperature: 0,
        beam_size: 5,
        no_speech_threshold: 0.85,
        compression_ratio_threshold: 2.6,
      });
    } catch {
      whisperResult = await env.AI.run('@cf/openai/whisper-large-v3-turbo', aiInput);
    }

    const lrc = buildLrcFromWhisper(whisperResult, offsetSec);

    if (lrc.lineCount === 0) {
      return jsonResponse({
        ok: true,
        emptyChunk: true,
        engine: '@cf/openai/whisper-large-v3-turbo',
        language: whisperResult?.transcription_info?.language || language || 'auto',
        standardLrc: '',
        enhancedLrc: '',
        lines: [],
        words: [],
        lineCount: 0,
        wordCount: 0,
      });
    }

    return jsonResponse({
      ok: true,
      engine: '@cf/openai/whisper-large-v3-turbo',
      language: whisperResult?.transcription_info?.language || language || 'auto',
      standardLrc: lrc.standardLrc,
      enhancedLrc: lrc.enhancedLrc,
      lines: lrc.lines,
      words: lrc.words,
      lineCount: lrc.lineCount,
      wordCount: lrc.wordCount,
    });
  } catch (err) {
    return jsonResponse(
      { ok: false, error: `Enhanced LRC generation failed: ${err?.message || String(err)}` },
      500
    );
  }
}
