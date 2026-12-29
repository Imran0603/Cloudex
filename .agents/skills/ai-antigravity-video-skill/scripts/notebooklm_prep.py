"""Prepare any long-form audio (e.g. 10+ min Google NotebookLM podcast) for video generation.

Usage:
  scripts/py scripts/notebooklm_prep.py <audio_file> <out_dir> [--lang auto|ms|en] [--segment-sec 45]

Outputs in <out_dir>:
  - narration.wav          (24 kHz mono normalized audio for video render)
  - words.json             (word-level timestamps [{w, s, e, seg}])
  - transcript.srt         (standard subtitle file)
  - segments.json          (logical 30-60s chapter slices aligned to sentence boundaries)
  - segments/seg_01.wav..  (per-segment audio clips ready for parallel render + FFmpeg stitch)
"""
import argparse
import json
import subprocess
from pathlib import Path
import numpy as np


def fmt_srt_time(sec: float) -> str:
    ms = int(round(max(0.0, sec) * 1000))
    h, rem = divmod(ms, 3_600_000)
    m, rem = divmod(rem, 60_000)
    s, ms = divmod(rem, 1000)
    return f"{h:02d}:{m:02d}:{s:02d},{ms:03d}"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("audio", help="Path to NotebookLM audio (.wav, .mp3, .m4a)")
    ap.add_argument("out_dir", help="Output project directory")
    ap.add_argument("--lang", default="auto", help="Language: auto, ms, or en")
    ap.add_argument("--segment-sec", type=float, default=45.0, help="Target seconds per chapter segment")
    a = ap.parse_args()

    src = Path(a.audio).resolve()
    if not src.is_file():
        raise SystemExit(f"Audio file not found: {src}")

    out = Path(a.out_dir).resolve()
    out.mkdir(parents=True, exist_ok=True)
    seg_dir = out / "segments"
    seg_dir.mkdir(exist_ok=True)

    wav_path = out / "narration.wav"
    subprocess.run(
        ["ffmpeg", "-v", "error", "-y", "-i", str(src), "-ac", "1", "-ar", "24000", str(wav_path)],
        check=True,
    )

    dur = float(
        subprocess.run(
            ["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", str(wav_path)],
            capture_output=True, text=True, check=True,
        ).stdout.strip()
    )

    from faster_whisper import WhisperModel
    model_name = "small.en" if a.lang == "en" else "small"
    model = WhisperModel(model_name, device="cpu", compute_type="int8")

    raw = subprocess.run(
        ["ffmpeg", "-v", "error", "-i", str(wav_path), "-ac", "1", "-ar", "16000", "-f", "f32le", "-"],
        capture_output=True, check=True,
    ).stdout

    tx_kwargs = {"word_timestamps": True, "vad_filter": True}
    if a.lang != "auto":
        tx_kwargs["language"] = a.lang

    segs_iter, info = model.transcribe(np.frombuffer(raw, dtype=np.float32), **tx_kwargs)
    raw_segs = list(segs_iter)

    words = []
    srt_lines = []
    for idx, seg in enumerate(raw_segs, 1):
        text = seg.text.strip()
        if text:
            srt_lines.append(f"{idx}\n{fmt_srt_time(seg.start)} --> {fmt_srt_time(seg.end)}\n{text}\n")
        for w in (seg.words or []):
            tok = w.word.strip()
            if tok:
                words.append({"w": tok, "s": round(w.start, 3), "e": round(w.end, 3)})

    # Group Whisper segments into clean chapter slices (~segment_sec each, aligned on sentence breaks)
    chapters = []
    cur_text, cur_start, cur_end = [], None, 0.0
    for seg in raw_segs:
        t = seg.text.strip()
        if not t:
            continue
        if cur_start is None:
            cur_start = seg.start
        cur_text.append(t)
        cur_end = seg.end
        if (cur_end - cur_start) >= a.segment_sec:
            chapters.append({
                "index": len(chapters) + 1,
                "start": round(cur_start, 3),
                "end": round(cur_end, 3),
                "duration": round(cur_end - cur_start, 3),
                "text": " ".join(cur_text),
            })
            cur_text, cur_start = [], None
    if cur_text and cur_start is not None:
        chapters.append({
            "index": len(chapters) + 1,
            "start": round(cur_start, 3),
            "end": round(cur_end, 3),
            "duration": round(cur_end - cur_start, 3),
            "text": " ".join(cur_text),
        })

    # Export per-segment audio WAVs for segmented rendering + FFmpeg concat
    for ch in chapters:
        seg_wav = seg_dir / f"seg_{ch['index']:02d}.wav"
        subprocess.run(
            [
                "ffmpeg", "-v", "error", "-y", "-i", str(wav_path),
                "-ss", str(ch["start"]), "-to", str(ch["end"]),
                "-c", "copy", str(seg_wav),
            ],
            check=True,
        )
        ch["audio"] = str(seg_wav)

    (out / "words.json").write_text(json.dumps(words, indent=1, ensure_ascii=False), encoding="utf-8")
    (out / "transcript.srt").write_text("\n".join(srt_lines), encoding="utf-8")
    (out / "segments.json").write_text(
        json.dumps(
            {
                "source": str(src),
                "language": getattr(info, "language", a.lang),
                "duration": round(dur, 3),
                "segment_count": len(chapters),
                "segments": chapters,
            },
            indent=2,
            ensure_ascii=False,
        ),
        encoding="utf-8",
    )
    print(f"Prepared {src.name}: {dur:.1f}s ({getattr(info, 'language', a.lang)}) -> {len(chapters)} segments, {len(words)} words")


if __name__ == "__main__":
    main()
