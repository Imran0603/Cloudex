param (
    [string]$Title = "Antigravity Bridge",
    [string]$Message = "Permintaan baharu diterima daripada telefon."
)

Add-Type -AssemblyName System.Windows.Forms
$notification = New-Object System.Windows.Forms.NotifyIcon
$notification.Icon = [System.Drawing.SystemIcons]::Information
$notification.BalloonTipTitle = $Title
$notification.BalloonTipText = $Message
$notification.Visible = $true
$notification.ShowBalloonTip(5000)
Start-Sleep -Seconds 2
$notification.Dispose()
