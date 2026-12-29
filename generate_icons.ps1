Add-Type -AssemblyName System.Drawing
$srcPath = "C:\Users\imran\.gemini\antigravity-ide\brain\0fddaa90-a46a-499f-9f90-5587490bb4d3\.user_uploaded\media_1791530064122.jpg"
$srcImg = [System.Drawing.Image]::FromFile($srcPath)

$sizes = @{
    "d:\vscode\CloudeX\android\app\src\main\res\mipmap-mdpi" = 48
    "d:\vscode\CloudeX\android\app\src\main\res\mipmap-hdpi" = 72
    "d:\vscode\CloudeX\android\app\src\main\res\mipmap-xhdpi" = 96
    "d:\vscode\CloudeX\android\app\src\main\res\mipmap-xxhdpi" = 144
    "d:\vscode\CloudeX\android\app\src\main\res\mipmap-xxxhdpi" = 192
}

foreach ($entry in $sizes.GetEnumerator()) {
    $dir = $entry.Key
    $size = $entry.Value
    
    # 1. Standard square/rounded rect icon
    $destBitmap = New-Object System.Drawing.Bitmap $size, $size
    $graphics = [System.Drawing.Graphics]::FromImage($destBitmap)
    $graphics.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
    $graphics.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    $graphics.DrawImage($srcImg, 0, 0, $size, $size)
    $destBitmap.Save("$dir\ic_launcher.png", [System.Drawing.Imaging.ImageFormat]::Png)
    $destBitmap.Save("$dir\ic_launcher_round.png", [System.Drawing.Imaging.ImageFormat]::Png)
    $graphics.Dispose()
    $destBitmap.Dispose()
}

$srcImg.Dispose()
Write-Host "Generated standard and round launcher icons!"
