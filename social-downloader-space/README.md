---
title: CloudeX Social Downloader (yt-dlp + FFmpeg)
emoji: ⚡
colorFrom: blue
colorTo: indigo
sdk: docker
app_port: 7860
pinned: false
---

# CloudeX Social Media Downloader (Option 2 Backend)

Microservis `yt-dlp` + `ffmpeg` untuk memuat turun video kualiti penuh (YouTube 1080p/4K merged MP4 & MP3, TikTok tanpa watermark & gambar, X/Twitter multi-gambar & HD MP4) terus ke aplikasi CloudeX.

## Cara Deploy Percuma di Hugging Face Spaces
1. Buat Space baharu di [Hugging Face Spaces](https://huggingface.co/new-space) dengan SDK **Docker**.
2. Muat naik folder `social-downloader-space/` (`Dockerfile`, `app.py`, `requirements.txt`, `README.md`) ke repositori Space itu.
3. (Pilihan) Tetapkan Secret `CLOUDEX_SOCIAL_SECRET` dalam Space Settings jika mahu kunci akses peribadi.
4. Salin URL Space anda (contoh: `https://namaanda-cloudex-social.hf.space`) dan masukkan ke dalam:
   - **Tetapan Import Pautan dalam app CloudeX**, ATAU
   - Cloudflare Worker melalui `npx wrangler secret put SOCIAL_YTDLP_ENDPOINT` di folder `cloudflare-worker/`.
