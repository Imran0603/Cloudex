# CloudeX — BYTEX Cloudflare Worker & Firebase Setup Guide

This folder contains the production Cloudflare Worker gateway for **CloudeX** (`Part 10`, `Part 11 Repository C`, and `Part 15`).

## 1. Deploy the Cloudflare Worker (Takes ~1 Minute)

Open a terminal in `d:\vscode\CloudeX\cloudflare-worker` and run:

```powershell
# 1. Sign in to your Cloudflare account (opens browser)
npx.cmd wrangler login

# 2. Store your central Hugging Face Write Token as an encrypted Cloudflare Secret
npx.cmd wrangler secret put HF_BYTEX_TOKEN

# 3. Deploy the Worker to Cloudflare's global edge network
npx.cmd wrangler deploy
```

After deployment, Wrangler will print your Worker URL, for example:
`https://cloudex-bytex-gateway.<your-subdomain>.workers.dev`

## 2. Configure Firebase (Authentication + Cloud Firestore)

1. Go to [Firebase Console](https://console.firebase.google.com/) and create or select your project.
2. Enable **Authentication → Sign-in method → Email/Password** (and **Google** if desired).
3. Enable **Cloud Firestore** in Production or Test mode.
4. Copy your **Web API Key** and **Project ID** from **Project Settings → General** (or download `google-services.json`).
5. Paste the **Cloudflare Worker URL**, **Firebase Project ID**, and **Firebase Web API Key** inside CloudeX under:
   **Profile & Settings → Cloud Storage → Firebase & Cloudflare Gateway** (or paste `google-services.json` directly into the dialog).

