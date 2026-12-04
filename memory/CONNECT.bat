@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0memory.ps1" -Action Connect
pause
