@echo off
title Installation - WiFi meilleur signal
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0installer.ps1"
if errorlevel 1 (
  echo.
  echo L'installation a echoue.
  pause
  exit /b 1
)
exit /b 0
