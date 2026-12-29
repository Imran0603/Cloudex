# CloudeX Rust Workspace Setup & Build Script (Windows PowerShell)
# 1. Installs Rust (rustup) + wasm32 target + wasm-pack if missing
# 2. Runs unit tests across cloudex-core
# 3. Builds WebAssembly (.wasm) for Cloudflare Worker / Web
# 4. Builds Axum video-streaming backend server (cloudex-server)
# 5. Builds native Flutter bridge DLL (cloudex_rust_bridge.dll)

$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

if (-not (Get-Command cargo -ErrorAction SilentlyContinue)) {
    Write-Host "[1/5] Rust belum dipasang. Memuat turun rustup-init.exe (100% percuma)..." -ForegroundColor Cyan
    $installer = Join-Path $env:TEMP "rustup-init.exe"
    Invoke-WebRequest -Uri "https://win.rustup.rs/x86_64" -OutFile $installer
    & $installer -y
    $env:PATH = "$env:USERPROFILE\.cargo\bin;$env:PATH"
}

Write-Host "[2/5] Menambah target wasm32-unknown-unknown & wasm-pack..." -ForegroundColor Cyan
rustup target add wasm32-unknown-unknown
if (-not (Get-Command wasm-pack -ErrorAction SilentlyContinue)) {
    cargo install wasm-pack
}

Write-Host "[3/5] Menjalankan ujian unit cloudex-core..." -ForegroundColor Cyan
cargo test -p cloudex-core

Write-Host "[4/5] Membina modul WebAssembly (cloudex-wasm)..." -ForegroundColor Cyan
Push-Location cloudex-wasm
wasm-pack build --target web --out-dir ../../cloudflare-worker/src/pkg
Pop-Location

Write-Host "[5/5] Membina Axum Server & Flutter Native Bridge..." -ForegroundColor Cyan
cargo build --release -p cloudex-server -p cloudex-flutter-bridge

Write-Host "SIAP! Semua 3 modul Rust CloudeX berjaya dibina." -ForegroundColor Green
Write-Host "Jalankan Axum Video Streaming Server: .\target\release\cloudex-server.exe" -ForegroundColor Yellow
