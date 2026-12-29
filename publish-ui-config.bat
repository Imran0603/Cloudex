@echo off
title CloudeX - Terbitkan UI Config OTA
set "PATH=d:\flutter\bin;%PATH%"
cd /d "%~dp0"
call dart run tool\publish_ui_config.dart %*
pause
