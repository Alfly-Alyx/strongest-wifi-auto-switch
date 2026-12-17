@echo off
title Desinstallation - WiFi meilleur signal
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0desinstaller.ps1"
if errorlevel 1 (
  echo.
  echo La desinstallation a echoue.
  pause
  exit /b 1
)
echo.
pause

