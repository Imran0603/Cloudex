$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
$BackendDir = Join-Path $RepoRoot "backend"
$DesktopDir = Join-Path $RepoRoot "desktop"
$UvicornExe = Join-Path $BackendDir ".venv\Scripts\uvicorn.exe"
$PidFile = Join-Path $RepoRoot "bytex-pids.json"

Write-Host "Starting BYTEX CyberDeck X Core Server on http://127.0.0.1:8000 ..."
$backendProc = Start-Process -FilePath $UvicornExe -ArgumentList "app.main:app --host 127.0.0.1 --port 8000" -WorkingDirectory $BackendDir -PassThru -WindowStyle Hidden

Write-Host "Starting BYTEX CyberDeck X Desktop Console on http://127.0.0.1:3000 ..."
$desktopProc = Start-Process -FilePath "node" -ArgumentList "server.mjs" -WorkingDirectory $DesktopDir -PassThru -WindowStyle Hidden

$pids = @{
  backend_pid = $backendProc.Id
  desktop_pid = $desktopProc.Id
  started_at = (Get-Date).ToString("o")
}
$pids | ConvertTo-Json | Out-File -FilePath $PidFile -Encoding utf8

Start-Sleep -Seconds 2
Write-Host "BYTEX CyberDeck X is running:"
Write-Host "  - Core Server API & OpenAPI Docs : http://127.0.0.1:8000/docs"
Write-Host "  - Desktop Workstation Console    : http://127.0.0.1:3000"
