@echo off
title CloudeX Flutter - Live Hot Reload
set "JAVA_HOME=C:\Program Files\Microsoft\jdk-21.0.12.101-hotspot"
set "PATH=d:\flutter\bin;%JAVA_HOME%\bin;C:\Users\imran\AppData\Local\Android\Sdk\platform-tools;%PATH%"

cd /d "%~dp0"

echo ===================================================
echo [CloudeX] Memulakan Flutter Live Reload ke Telefon...
echo ===================================================

flutter run
pause
