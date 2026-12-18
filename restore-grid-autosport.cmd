@echo off
setlocal
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0restore-grid-autosport.ps1" %*
set "EGONET_EXIT=%ERRORLEVEL%"
pause
exit /b %EGONET_EXIT%
