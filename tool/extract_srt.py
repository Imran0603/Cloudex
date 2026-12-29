#!/usr/bin/env python3
"""
CloudeX Local .srt Subtitle Extractor (100% Free & Offline)
Extracts real-time timestamped .srt + CloudeX subtitles.json from any Video or Audio file.

Usage:
    python tools/extract_srt.py path/to/lecture.mp4 --lang ms --model small
    python tools/extract_srt.py path/to/podcast.mp3 --lang auto --model medium
"""

import argparse
import json
import os
import sys
from pathlib import Path


def fmt_srt_timestamp(seconds: float) -> str:
    ms = int(round((seconds - int(seconds)) * 1000))
    total = int(seconds)
    if ms >= 1000:
        total += 1
        ms = 0
    h = total // 3600
    m = (total % 3600) // 60
    s = total % 60
    return f"{h:02d}:{m:02d}:{s:02d},{ms:03d}"


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Extract .srt and CloudeX subtitles.json from any video/audio file locally."
    )
    parser.add_argument("input_file", help="Path to video (.mp4/.mov/.mkv) or audio (.mp3/.m4a/.wav)")
    parser.add_argument("--lang", default="auto", help="Language code: ms, en, or auto (default: auto)")
    parser.add_argument("--model", default="small", help="Whisper model: tiny, base, small, medium, large-v3 (default: small)")
    parser.add_argument("--out-dir", default="", help="Optional output directory (defaults to input file folder)")
    args = parser.parse_args()

    in_path = Path(args.input_file).resolve()
    if not in_path.exists():
        print(f"Error: File not found: {in_path}", file=sys.stderr)
        return 1

    try:
        from faster_whisper import WhisperModel
    except ImportError:
        print(
            "Missing dependency: faster-whisper\n"
            "Install once with:\n"
            "  pip install faster-whisper",
            file=sys.stderr,
        )
        return 2

    out_dir = Path(args.out_dir).resolve() if args.out_dir else in_path.parent
    out_dir.mkdir(parents=True, exist_ok=True)

    srt_path = out_dir / f"{in_path.stem}.srt"
    json_path = out_dir / f"{in_path.stem}.subtitles.json"

    print(f"Loading Whisper model '{args.model}' (CPU int8)...")
    model = WhisperModel(args.model, device="cpu", compute_type="int8")

    lang = None if args.lang == "auto" else args.lang
    print(f"Transcribing: {in_path.name} (lang={args.lang})...")
    segments, info = model.transcribe(str(in_path), language=lang, vad_filter=True)
    print(f"Detected language: {info.language} (prob={info.language_probability:.2f})")

    srt_lines = []
    cloudex_subs = []

    for idx, seg in enumerate(segments, start=1):
        text = seg.text.strip()
        if not text:
            continue
        start_str = fmt_srt_timestamp(seg.start)
        end_str = fmt_srt_timestamp(seg.end)
        srt_lines.append(f"{idx}\n{start_str} --> {end_str}\n{text}\n")
        cloudex_subs.append({
            "startSeconds": int(seg.start),
            "endSeconds": max(int(seg.end), int(seg.start) + 1),
            "text": text,
        })

    srt_path.write_text("\n".join(srt_lines), encoding="utf-8")
    json_path.write_text(json.dumps(cloudex_subs, ensure_ascii=False, indent=2), encoding="utf-8")

    print(f"Done! Extracted {len(cloudex_subs)} subtitle lines.")
    print(f"  SRT  : {srt_path}")
    print(f"  JSON : {json_path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
