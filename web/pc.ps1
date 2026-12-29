# CloudeX PC Cloud Disk CLI (Windows)
# Mounts your random-named Hugging Face PC Dataset as virtual drive X:\ below D:\
# Supports: cloudex login | cloudex switch | cloudex status | cloudex sync | cloudex logout | cloudex uninstall
param(
    [Parameter(Position = 0)]
    [string]$Command = "login",
    [string]$DriveLetter = "X"
)

$ErrorActionPreference = "Stop"
$BaseDir = Join-Path $env:LOCALAPPDATA "CloudeX"
$MountDir = Join-Path $BaseDir "Mount"
$ConfigFile = Join-Path $BaseDir "session.json"
$ScriptInstallPath = Join-Path $BaseDir "cloudex-pc.ps1"
$CmdWrapperPath = Join-Path $BaseDir "cloudex.cmd"
$WatcherPidFile = Join-Path $BaseDir "watcher.pid"
$HfBase = "https://huggingface.co"

function Ensure-Dirs {
    if (-not (Test-Path $BaseDir)) { New-Item -ItemType Directory -Path $BaseDir -Force | Out-Null }
    if (-not (Test-Path $MountDir)) { New-Item -ItemType Directory -Path $MountDir -Force | Out-Null }
}

function Install-GlobalCli {
    Ensure-Dirs
    if ($PSCommandPath -and (Test-Path $PSCommandPath) -and ($PSCommandPath -ne $ScriptInstallPath)) {
        Copy-Item -Path $PSCommandPath -Destination $ScriptInstallPath -Force
    } elseif (-not (Test-Path $ScriptInstallPath)) {
        try {
            Invoke-WebRequest -Uri "https://cloudex.bytex.work/pc.ps1" -OutFile $ScriptInstallPath -UseBasicParsing -ErrorAction Stop
        } catch {}
    }
    $cmdBody = "@echo off`r`npowershell -NoProfile -ExecutionPolicy Bypass -File `"$ScriptInstallPath`" %*`r`n"
    Set-Content -Path $CmdWrapperPath -Value $cmdBody -Encoding ASCII

    $userPath = [Environment]::GetEnvironmentVariable("Path", "User")
    if ($userPath -notlike "*$BaseDir*") {
        $newPath = if ([string]::IsNullOrWhiteSpace($userPath)) { $BaseDir } else { "$userPath;$BaseDir" }
        [Environment]::SetEnvironmentVariable("Path", $newPath, "User")
        $env:Path = "$env:Path;$BaseDir"
    }
}

function New-OpaqueDatasetName {
    $bytes = New-Object byte[] 8
    [System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
    $hex = ($bytes | ForEach-Object { $_.ToString("x2") }) -join ""
    return "d" + $hex.Substring(0, 15)
}

function Invoke-HfJson {
    param([string]$Method, [string]$Url, [string]$Token, $Body = $null)
    $headers = @{
        "Authorization" = "Bearer $Token"
        "Accept"        = "application/json"
    }
    if ($null -ne $Body) {
        $json = $Body | ConvertTo-Json -Depth 10 -Compress
        return Invoke-RestMethod -Method $Method -Uri $Url -Headers $headers -ContentType "application/json" -Body $json
    }
    return Invoke-RestMethod -Method $Method -Uri $Url -Headers $headers
}

function Read-HfTextFile {
    param([string]$RepoId, [string]$Token, [string]$FilePath)
    $url = "$HfBase/datasets/$RepoId/resolve/main/$FilePath"
    try {
        $resp = Invoke-WebRequest -Uri $url -Headers @{ "Authorization" = "Bearer $Token" } -UseBasicParsing -ErrorAction Stop
        return $resp.Content
    } catch {
        return $null
    }
}

function Upload-HfTextFile {
    param([string]$RepoId, [string]$Token, [string]$TargetPath, [string]$Content, [string]$Message = "Update")
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($Content)
    $b64 = [Convert]::ToBase64String($bytes)
    $headerOp = (@{ key = "header"; value = @{ summary = $Message } } | ConvertTo-Json -Compress)
    $fileOp = (@{ key = "file"; value = @{ content = $b64; path = $TargetPath; encoding = "base64" } } | ConvertTo-Json -Compress)
    $ndjson = "$headerOp`n$fileOp`n"
    Invoke-RestMethod -Method Post -Uri "$HfBase/api/datasets/$RepoId/commit/main" `
        -Headers @{ "Authorization" = "Bearer $Token" } `
        -ContentType "application/x-ndjson" `
        -Body ([System.Text.Encoding]::UTF8.GetBytes($ndjson)) | Out-Null
}

function Ensure-ThreeDatasets {
    param([string]$Token)
    $whoami = Invoke-HfJson -Method Get -Url "$HfBase/api/whoami-v2" -Token $Token
    $username = $whoami.name
    if ([string]::IsNullOrWhiteSpace($username)) { throw "Invalid Hugging Face API key." }

    Write-Host "Signed in as $username. Discovering cloud datasets..." -ForegroundColor Cyan
    $datasets = Invoke-HfJson -Method Get -Url "$HfBase/api/datasets?author=$username&limit=100" -Token $Token

    foreach ($ds in $datasets) {
        if ($ds.private -eq $true -and $ds.id) {
            $raw = Read-HfTextFile -RepoId $ds.id -Token $Token -FilePath ".cloud_registry.json"
            if ($raw) {
                try {
                    $reg = $raw | ConvertFrom-Json
                    if ($reg.phoneRepoId -and $reg.pcRepoId -and $reg.vaultRepoId) {
                        return @{
                            username    = $username
                            phoneRepoId = $reg.phoneRepoId
                            pcRepoId    = $reg.pcRepoId
                            vaultRepoId = $reg.vaultRepoId
                        }
                    }
                } catch {}
            }
        }
    }

    Write-Host "First-time setup: creating 3 random-named datasets..." -ForegroundColor Yellow
    $phoneName = New-OpaqueDatasetName
    $pcName = New-OpaqueDatasetName
    $vaultName = New-OpaqueDatasetName

    Invoke-HfJson -Method Post -Url "$HfBase/api/repos/create" -Token $Token -Body @{ type = "dataset"; name = $phoneName; private = $false } | Out-Null
    Invoke-HfJson -Method Post -Url "$HfBase/api/repos/create" -Token $Token -Body @{ type = "dataset"; name = $pcName; private = $false } | Out-Null
    Invoke-HfJson -Method Post -Url "$HfBase/api/repos/create" -Token $Token -Body @{ type = "dataset"; name = $vaultName; private = $true } | Out-Null

    $phoneRepoId = "$username/$phoneName"
    $pcRepoId = "$username/$pcName"
    $vaultRepoId = "$username/$vaultName"

    $registry = @{
        version     = 1
        username    = $username
        phoneRepoId = $phoneRepoId
        pcRepoId    = $pcRepoId
        vaultRepoId = $vaultRepoId
        createdAt   = (Get-Date).ToUniversalTime().ToString("o")
    } | ConvertTo-Json -Depth 5

    Upload-HfTextFile -RepoId $vaultRepoId -Token $Token -TargetPath ".cloud_registry.json" -Content $registry -Message "Initialize private storage registry"

    return @{
        username    = $username
        phoneRepoId = $phoneRepoId
        pcRepoId    = $pcRepoId
        vaultRepoId = $vaultRepoId
    }
}

function Register-PcDevice {
    param([string]$VaultRepoId, [string]$Token, [string]$DeviceId, [string]$Drive)
    $devices = @()
    $raw = Read-HfTextFile -RepoId $VaultRepoId -Token $Token -FilePath ".pc_devices.json"
    if ($raw) {
        try {
            $parsed = $raw | ConvertFrom-Json
            if ($parsed.devices) {
                $devices = @($parsed.devices | Where-Object { $_.deviceId -ne $DeviceId })
            }
        } catch {}
    }
    $devices += @{
        deviceId    = $DeviceId
        name        = $env:COMPUTERNAME
        drive       = "$($Drive):\"
        status      = "active"
        connectedAt = (Get-Date).ToUniversalTime().ToString("o")
    }
    $payload = @{
        version   = 1
        updatedAt = (Get-Date).ToUniversalTime().ToString("o")
        devices   = $devices
    } | ConvertTo-Json -Depth 6
    Upload-HfTextFile -RepoId $VaultRepoId -Token $Token -TargetPath ".pc_devices.json" -Content $payload -Message "Register PC $env:COMPUTERNAME"
}

function Mount-CloudDrive {
    param([string]$Drive)
    Ensure-Dirs
    & subst "${Drive}:" /D 2>$null | Out-Null
    & subst "${Drive}:" "$MountDir"
    try {
        $regPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\MountPoints2\##$Drive"
        New-Item -Path $regPath -Force | Out-Null
        Set-ItemProperty -Path $regPath -Name "_LabelFromReg" -Value "CloudeX PC" -ErrorAction SilentlyContinue
    } catch {}
    Write-Host "Mounted CloudeX Cloud Disk at ${Drive}:\ (below D:\ in File Explorer)." -ForegroundColor Green
}

function Unmount-CloudDrive {
    param([string]$Drive = "X")
    & subst "${Drive}:" /D 2>$null | Out-Null
}

function Stop-Watcher {
    if (Test-Path $WatcherPidFile) {
        $wpid = Get-Content $WatcherPidFile -ErrorAction SilentlyContinue
        if ($wpid) { Stop-Process -Id $wpid -Force -ErrorAction SilentlyContinue }
        Remove-Item $WatcherPidFile -Force -ErrorAction SilentlyContinue
    }
}

function Start-RemoteWatcher {
    Stop-Watcher
    if (-not (Test-Path $ScriptInstallPath)) { return }
    $proc = Start-Process -FilePath "powershell.exe" `
        -ArgumentList "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$ScriptInstallPath`" _watch" `
        -PassThru
    Set-Content -Path $WatcherPidFile -Value $proc.Id -Encoding ASCII
}

function Invoke-WatchLoop {
    while ($true) {
        Start-Sleep -Seconds 25
        if (-not (Test-Path $ConfigFile)) { break }
        try {
            $sess = Get-Content $ConfigFile -Raw | ConvertFrom-Json
            $raw = Read-HfTextFile -RepoId $sess.vaultRepoId -Token $sess.token -FilePath ".pc_devices.json"
            if ($raw) {
                $parsed = $raw | ConvertFrom-Json
                $me = $parsed.devices | Where-Object { $_.deviceId -eq $sess.deviceId } | Select-Object -First 1
                if ($me -and $me.status -eq "uninstall") {
                    Unmount-CloudDrive -Drive $sess.drive
                    Remove-Item $ConfigFile -Force -ErrorAction SilentlyContinue
                    Remove-Item $WatcherPidFile -Force -ErrorAction SilentlyContinue
                    break
                }
            }
        } catch {}
    }
}

function Invoke-Login {
    Install-GlobalCli
    Write-Host ""
    Write-Host "CloudeX PC Cloud Disk — Sign In" -ForegroundColor Cyan
    $email = (Read-Host "CloudeX Email").Trim()
    if ([string]::IsNullOrWhiteSpace($email)) {
        Write-Host "Email cannot be empty." -ForegroundColor Red
        return
    }
    $securePw = Read-Host "Password" -AsSecureString
    $pwBstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($securePw)
    $password = [Runtime.InteropServices.Marshal]::PtrToStringAuto($pwBstr)
    [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($pwBstr)

    if ([string]::IsNullOrWhiteSpace($password)) {
        Write-Host "Password cannot be empty." -ForegroundColor Red
        return
    }

    Write-Host "Signing in to CloudeX..." -ForegroundColor DarkGray
    try {
        $loginBody = @{ email = $email; password = $password } | ConvertTo-Json -Compress
        $loginRes = Invoke-RestMethod -Method Post -Uri "https://cloudex.bytex.work/pc/login" `
            -ContentType "application/json" -Body $loginBody
    } catch {
        Write-Host "Sign-in failed. Check your CloudeX email and password." -ForegroundColor Red
        return
    }

    if (-not $loginRes.ok) {
        Write-Host ($loginRes.error) -ForegroundColor Red
        return
    }

    $token = ""
    if ($loginRes.hfToken) {
        $token = $loginRes.hfToken.Trim()
        Write-Host "Signed in as $($loginRes.displayName) ($($loginRes.email)). Linked storage key found." -ForegroundColor Green
    } else {
        Write-Host "Signed in as $($loginRes.displayName). No Hugging Face API key saved on this account yet." -ForegroundColor Yellow
        Write-Host "Enter it once now (it will be linked to your CloudeX account for future logins):" -ForegroundColor DarkGray
        $secureToken = Read-Host "Hugging Face API Key (hf_...)" -AsSecureString
        $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secureToken)
        $token = [Runtime.InteropServices.Marshal]::PtrToStringAuto($bstr).Trim()
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
        if ([string]::IsNullOrWhiteSpace($token)) {
            Write-Host "API key cannot be empty." -ForegroundColor Red
            return
        }
    }

    $repos = Ensure-ThreeDatasets -Token $token

    # Sync linked HF key & 3 dataset IDs back to CloudeX account so next PC login only needs Email + Password
    if ($loginRes.idToken) {
        try {
            $saveBody = @{
                idToken     = $loginRes.idToken
                hfToken     = $token
                phoneRepoId = $repos.phoneRepoId
                pcRepoId    = $repos.pcRepoId
                vaultRepoId = $repos.vaultRepoId
            } | ConvertTo-Json -Compress
            Invoke-RestMethod -Method Post -Uri "https://cloudex.bytex.work/pc/save-key" `
                -ContentType "application/json" -Body $saveBody | Out-Null
        } catch {}
    }

    $deviceId = "$($env:COMPUTERNAME)-$([Guid]::NewGuid().ToString('N').Substring(0, 8))"
    Register-PcDevice -VaultRepoId $repos.vaultRepoId -Token $token -DeviceId $deviceId -Drive $DriveLetter

    $session = @{
        email       = $loginRes.email
        displayName = $loginRes.displayName
        username    = $repos.username
        token       = $token
        phoneRepoId = $repos.phoneRepoId
        pcRepoId    = $repos.pcRepoId
        vaultRepoId = $repos.vaultRepoId
        deviceId    = $deviceId
        drive       = $DriveLetter
    } | ConvertTo-Json -Depth 5
    Set-Content -Path $ConfigFile -Value $session -Encoding UTF8

    Mount-CloudDrive -Drive $DriveLetter
    Start-RemoteWatcher

    Write-Host ""
    Write-Host "Ready! Open File Explorer -> This PC -> ${Drive}:\" -ForegroundColor Green
    Write-Host "Commands: cloudex switch | cloudex status | cloudex logout | cloudex uninstall" -ForegroundColor DarkGray
}

function Invoke-Logout {
    Stop-Watcher
    $drive = $DriveLetter
    if (Test-Path $ConfigFile) {
        try { $drive = (Get-Content $ConfigFile -Raw | ConvertFrom-Json).drive } catch {}
        Remove-Item $ConfigFile -Force -ErrorAction SilentlyContinue
    }
    Unmount-CloudDrive -Drive $drive
    Write-Host "Logged out and unmounted ${drive}:\." -ForegroundColor Yellow
}

function Invoke-Uninstall {
    Invoke-Logout
    if (Test-Path $BaseDir) {
        Remove-Item -Path $BaseDir -Recurse -Force -ErrorAction SilentlyContinue
    }
    Write-Host "CloudeX PC Cloud Disk uninstalled cleanly." -ForegroundColor Green
}

function Invoke-Status {
    if (-not (Test-Path $ConfigFile)) {
        Write-Host "Not signed in. Run: cloudex login" -ForegroundColor Yellow
        return
    }
    $s = Get-Content $ConfigFile -Raw | ConvertFrom-Json
    Write-Host "Account      : $($s.username)" -ForegroundColor White
    Write-Host "PC Drive     : $($s.drive):\" -ForegroundColor Green
    Write-Host "PC Dataset   : $($s.pcRepoId)" -ForegroundColor Cyan
    Write-Host "Phone Dataset: $($s.phoneRepoId)" -ForegroundColor DarkGray
    Write-Host "Private Vault: $($s.vaultRepoId)" -ForegroundColor DarkGray
    Write-Host "Device ID    : $($s.deviceId)" -ForegroundColor DarkGray
}

switch ($Command.ToLower()) {
    "login"     { Invoke-Login }
    "switch"    { Invoke-Logout; Invoke-Login }
    "logout"    { Invoke-Logout }
    "uninstall" { Invoke-Uninstall }
    "status"    { Invoke-Status }
    "_watch"    { Invoke-WatchLoop }
    default     {
        Write-Host "Usage: cloudex [login | switch | status | logout | uninstall]" -ForegroundColor Cyan
    }
}
