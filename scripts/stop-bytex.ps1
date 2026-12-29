$ErrorActionPreference = "SilentlyContinue"
$RepoRoot = Split-Path -Parent $PSScriptRoot
$PidFile = Join-Path $RepoRoot "bytex-pids.json"

if (Test-Path $PidFile) {
  $pids = Get-Content $PidFile | ConvertFrom-Json
  if ($pids.backend_pid) {
    Stop-Process -Id $pids.backend_pid -Force -ErrorAction SilentlyContinue
  }
  if ($pids.desktop_pid) {
    Stop-Process -Id $pids.desktop_pid -Force -ErrorAction SilentlyContinue
  }
  Remove-Item $PidFile -Force -ErrorAction SilentlyContinue
  Write-Host "Stopped BYTEX CyberDeck X background processes."
} else {
  Write-Host "No active pid file found at $PidFile."
}
