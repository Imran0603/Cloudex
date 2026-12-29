$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot

Write-Host "1. Verifying Alembic migrations and Backend Pytest Suite..."
Push-Location (Join-Path $RepoRoot "backend")
& ".\.venv\Scripts\alembic.exe" upgrade head
& ".\.venv\Scripts\pytest.exe" -v tests/test_bytex_phase1.py
Pop-Location

Write-Host "2. Verifying Desktop Workstation build..."
Push-Location (Join-Path $RepoRoot "desktop")
node server.mjs --check
Pop-Location

Write-Host "3. Verifying Flutter Mobile Foundation tests..."
Push-Location (Join-Path $RepoRoot "bytex_mobile")
& "d:\flutter\bin\flutter.bat" test
Pop-Location

Write-Host "All BYTEX CyberDeck X Phase 1 verification checks passed."
