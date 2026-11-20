@echo off
rem Windows: double-click to start W4H.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\w4h.ps1" start
pause
