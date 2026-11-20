@echo off
rem Windows: double-click to backup W4H.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\w4h.ps1" backup
pause
