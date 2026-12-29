$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

Write-Host "1. Log masuk ke akaun Cloudflare (klik Allow di browser)..." -ForegroundColor Cyan
npx.cmd wrangler login

Write-Host "2. Menyimpan token Hugging Face (HF_BYTEX_TOKEN) sebagai Cloudflare Secret..." -ForegroundColor Cyan
$hfToken = if ($env:HF_BYTEX_TOKEN) { $env:HF_BYTEX_TOKEN } elseif (Test-Path "..\hf_token.txt") { (Get-Content "..\hf_token.txt" -Raw).Trim() } else { throw "Set HF_BYTEX_TOKEN or create ..\hf_token.txt first." }
$hfToken | npx.cmd wrangler secret put HF_BYTEX_TOKEN

Write-Host "3. Melancarkan Cloudflare Worker ke https://cloudex.bytex.work..." -ForegroundColor Cyan
npx.cmd wrangler deploy

Write-Host "SIAP! Gateway CloudeX kini aktif di https://cloudex.bytex.work" -ForegroundColor Green


