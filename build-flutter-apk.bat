@echo off
title CloudeX Flutter - Build Release APK
set "JAVA_HOME=C:\Program Files\Microsoft\jdk-21.0.12.101-hotspot"
set "PATH=d:\flutter\bin;%JAVA_HOME%\bin;C:\Users\imran\AppData\Local\Android\Sdk\platform-tools;%PATH%"

cd /d "%~dp0"

echo ===================================================
echo [CloudeX] Membina Production Flutter APK...
echo ===================================================

call flutter build apk --release

copy /Y "build\app\outputs\flutter-apk\app-release.apk" "CloudeX.apk"
copy /Y "build\app\outputs\flutter-apk\app-release.apk" "..\CloudeX.apk"

echo.
echo ===================================================
echo BERJAYA! APK Flutter siap di:
echo D:\vscode\CloudeX\CloudeX.apk
echo D:\vscode\CloudeX.apk
echo ===================================================
echo.
set "DART_BIN=d:\flutter\bin\cache\dart-sdk\bin\dart.exe"
if exist "%DART_BIN%" (
    call "%DART_BIN%" run tool\publish_ota.dart
) else (
    call dart run tool\publish_ota.dart
)

echo.
pause
