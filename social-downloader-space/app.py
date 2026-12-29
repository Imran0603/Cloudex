import os
import re
import shutil
import subprocess
import tempfile
import json
from pathlib import Path
from typing import Any, Dict, List, Optional
from urllib.parse import quote

from fastapi import FastAPI, Header, HTTPException, Query
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import FileResponse, JSONResponse
from pydantic import BaseModel
from starlette.background import BackgroundTask

app = FastAPI(title="CloudeX Social Downloader", version="1.0.0")

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_methods=["*"],
    allow_headers=["*"],
)

API_SECRET = os.environ.get("CLOUDEX_SOCIAL_SECRET", "").strip()


class ResolveRequest(BaseModel):
    url: str


def _verify_secret(x_cloudex_secret: Optional[str]) -> None:
    if API_SECRET and (x_cloudex_secret or "").strip() != API_SECRET:
        raise HTTPException(status_code=401, detail="Unauthorized social backend secret")


def _detect_platform(url: str) -> str:
    low = url.lower()
    if "youtube.com" in low or "youtu.be" in low:
        return "youtube"
    if "tiktok.com" in low:
        return "tiktok"
    if "x.com" in low or "twitter.com" in low or "t.co/" in low:
        return "x"
    return "web"


def _safe_filename(name: str, fallback: str = "cloudex_media") -> str:
    cleaned = re.sub(r'[\\/:*?"<>|\r\n]+', "_", (name or "").strip())
    cleaned = re.sub(r"\s+", " ", cleaned).strip(" .")
    return (cleaned[:90] if cleaned else fallback)


@app.get("/health")
def health() -> Dict[str, Any]:
    ver = "unknown"
    try:
        out = subprocess.check_output(["yt-dlp", "--version"], text=True, timeout=5)
        ver = out.strip()
    except Exception:
        pass
    return {"ok": True, "service": "cloudex-social-ytdlp", "yt_dlp": ver}


@app.post("/resolve")
def resolve_media(
    payload: ResolveRequest,
    x_cloudex_secret: Optional[str] = Header(default=None),
) -> JSONResponse:
    _verify_secret(x_cloudex_secret)
    url = payload.url.strip()
    if not url.startswith("http://") and not url.startswith("https://"):
        raise HTTPException(status_code=400, detail="Valid HTTP/HTTPS URL required")

    platform = _detect_platform(url)
    cmd = [
        "yt-dlp",
        "--dump-single-json",
        "--no-warnings",
        "--no-playlist",
        "--skip-download",
        url,
    ]
    try:
        proc = subprocess.run(cmd, capture_output=True, text=True, timeout=40)
    except subprocess.TimeoutExpired:
        raise HTTPException(status_code=504, detail="yt-dlp timed out resolving link")

    if proc.returncode != 0 or not proc.stdout.strip():
        err = (proc.stderr or "Failed to resolve media URL").strip().splitlines()[-1]
        raise HTTPException(status_code=422, detail=err)

    info = json.loads(proc.stdout)
    entries = info.get("entries") or [info]
    first = entries[0] if entries else info

    title = _safe_filename(
        first.get("title") or info.get("title") or "CloudeX Media",
        fallback=f"{platform}_media",
    )
    author = (
        first.get("uploader")
        or first.get("channel")
        or info.get("uploader")
        or ""
    )
    thumb = first.get("thumbnail") or info.get("thumbnail") or ""
    duration_sec = int(first.get("duration") or 0)

    items: List[Dict[str, Any]] = []

    for idx, entry in enumerate(entries):
        formats = entry.get("formats") or []
        entry_url = entry.get("webpage_url") or url
        entry_title = _safe_filename(entry.get("title") or title, fallback=f"{title}_{idx+1}")

        # Collect video presets (merged via server ffmpeg for crisp HD/4K)
        seen_heights = set()
        video_formats = [
            f for f in formats
            if (f.get("vcodec") or "none") != "none" and (f.get("height") or 0) > 0
        ]
        video_formats.sort(key=lambda f: (f.get("height") or 0, f.get("tbr") or 0), reverse=True)

        for f in video_formats:
            h = int(f.get("height") or 0)
            if h in seen_heights or len(seen_heights) >= 4:
                continue
            if h not in (2160, 1440, 1080, 720, 480, 360) and len(seen_heights) >= 2:
                continue
            seen_heights.add(h)
            fid = str(f.get("format_id") or "")
            has_audio = (f.get("acodec") or "none") != "none"
            direct_url = f.get("url") if has_audio and str(f.get("protocol", "")).startswith("http") else None
            dl_query = (
                f"/download?url={quote(entry_url, safe='')}"
                f"&mode=video&format_id={quote(fid, safe='')}"
                f"&filename={quote(f'{entry_title}_{h}p.mp4', safe='')}"
            )
            items.append({
                "id": f"vid_{idx}_{h}",
                "label": f"Video {h}p MP4",
                "kind": "video",
                "ext": "mp4",
                "mimeType": "video/mp4",
                "width": f.get("width") or 0,
                "height": h,
                "filesizeBytes": f.get("filesize") or f.get("filesize_approx") or 0,
                "directUrl": direct_url,
                "serverDownloadPath": dl_query,
                "needsServerMerge": not has_audio,
            })

        # Fallback single video entry if format list had no height metadata (some TikTok/X posts)
        if not seen_heights and entry.get("url"):
            dl_query = (
                f"/download?url={quote(entry_url, safe='')}"
                f"&mode=video&filename={quote(f'{entry_title}.mp4', safe='')}"
            )
            items.append({
                "id": f"vid_{idx}_best",
                "label": "Video HD MP4",
                "kind": "video",
                "ext": "mp4",
                "mimeType": "video/mp4",
                "width": entry.get("width") or 0,
                "height": entry.get("height") or 0,
                "filesizeBytes": entry.get("filesize") or 0,
                "directUrl": entry.get("url") if str(entry.get("url", "")).startswith("http") else None,
                "serverDownloadPath": dl_query,
                "needsServerMerge": False,
            })

        # Audio extraction option (MP3 / M4A)
        if items and any(i["kind"] == "video" for i in items):
            items.append({
                "id": f"aud_{idx}_mp3",
                "label": "Audio MP3",
                "kind": "audio",
                "ext": "mp3",
                "mimeType": "audio/mpeg",
                "width": 0,
                "height": 0,
                "filesizeBytes": 0,
                "directUrl": None,
                "serverDownloadPath": (
                    f"/download?url={quote(entry_url, safe='')}"
                    f"&mode=audio&filename={quote(f'{entry_title}.mp3', safe='')}"
                ),
                "needsServerMerge": True,
            })

        # Photo thumbnails / image entries (e.g. X image posts or cover photo)
        entry_ext = (entry.get("ext") or "").lower()
        if entry_ext in ("jpg", "jpeg", "png", "webp") and entry.get("url"):
            items.append({
                "id": f"img_{idx}",
                "label": f"Photo {idx + 1} ({entry_ext.upper()})",
                "kind": "image",
                "ext": entry_ext,
                "mimeType": f"image/{'jpeg' if entry_ext == 'jpg' else entry_ext}",
                "width": entry.get("width") or 0,
                "height": entry.get("height") or 0,
                "filesizeBytes": 0,
                "directUrl": entry.get("url"),
                "serverDownloadPath": None,
                "needsServerMerge": False,
            })

    return JSONResponse({
        "ok": True,
        "source": "ytdlp_server",
        "platform": platform,
        "title": title,
        "author": author,
        "thumbnailUrl": thumb,
        "durationSec": duration_sec,
        "items": items,
    })


@app.get("/download")
def download_media(
    url: str = Query(...),
    mode: str = Query("video"),
    format_id: str = Query(""),
    filename: str = Query("cloudex_media.mp4"),
    x_cloudex_secret: Optional[str] = Header(default=None),
) -> FileResponse:
    _verify_secret(x_cloudex_secret)
    tmp_dir = tempfile.mkdtemp(prefix="cdx_dl_")

    try:
        out_tpl = str(Path(tmp_dir) / "media.%(ext)s")
        cmd = ["yt-dlp", "--no-warnings", "--no-playlist", "-o", out_tpl]

        if mode == "audio":
            cmd += ["-x", "--audio-format", "mp3", "--audio-quality", "0"]
            media_type = "audio/mpeg"
            ext_fallback = "mp3"
        else:
            fmt = (
                f"{format_id}+bestaudio[ext=m4a]/bestvideo+bestaudio/best"
                if format_id
                else "bv*[ext=mp4]+ba[ext=m4a]/b[ext=mp4]/bv*+ba/b"
            )
            cmd += ["-f", fmt, "--merge-output-format", "mp4"]
            media_type = "video/mp4"
            ext_fallback = "mp4"

        cmd.append(url)
        proc = subprocess.run(cmd, capture_output=True, text=True, timeout=180)
        if proc.returncode != 0:
            raise HTTPException(
                status_code=422,
                detail=(proc.stderr or "Download failed").strip().splitlines()[-1],
            )

        files = [p for p in Path(tmp_dir).iterdir() if p.is_file()]
        if not files:
            raise HTTPException(status_code=404, detail="Output file missing after merge")

        result_file = max(files, key=lambda p: p.stat().st_size)
        safe_out_name = _safe_filename(Path(filename).stem, "cloudex_media") + f".{result_file.suffix.lstrip('.') or ext_fallback}"

        return FileResponse(
            path=str(result_file),
            media_type=media_type,
            filename=safe_out_name,
            background=BackgroundTask(shutil.rmtree, tmp_dir, True),
        )
    except HTTPException:
        shutil.rmtree(tmp_dir, ignore_errors=True)
        raise
    except Exception as exc:
        shutil.rmtree(tmp_dir, ignore_errors=True)
        raise HTTPException(status_code=500, detail=str(exc))
