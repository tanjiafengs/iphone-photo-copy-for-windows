@echo off
if not exist "%~dp0app.ps1" (
  echo Please extract the whole ZIP first, then run this again from the extracted folder.
  pause
  exit /b 1
)
start "" powershell.exe -NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File "%~dp0app.ps1"
