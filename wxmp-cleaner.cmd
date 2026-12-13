@echo off
setlocal
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0wxmp-cleaner.ps1" %*
endlocal
