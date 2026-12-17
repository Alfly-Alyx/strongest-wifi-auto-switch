@echo off
title Desinstallation - Strongest WiFi Auto Switch
cd /d "%SystemRoot%"
(
  "%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0desinstaller.ps1" || echo La desinstallation a echoue.
  pause
  exit /b
)
