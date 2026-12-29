@echo off
title CloudeX - Terbitkan Kemas Kini OTA
set "PATH=d:\flutter\bin;%PATH%"
cd /d "%~dp0"
set "DART_BIN=d:\flutter\bin\cache\dart-sdk\bin\dart.exe"
if exist "%DART_BIN%" (
    call "%DART_BIN%" run tool\publish_ota.dart %*
) else (
    call dart run tool\publish_ota.dart %*
)
pause
