@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0memory\memory.ps1" -Action Setup
if errorlevel 1 goto done
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0memory\server.ps1"
:done
pause
