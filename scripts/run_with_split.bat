@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0lib\run_with_split.ps1" %*
pause
