@echo off
rem Windows: double-click to update W4H.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\w4h.ps1" update
pause
