@echo off
setlocal
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0install-grid-autosport-mod.ps1" %*
set "EGONET_EXIT=%ERRORLEVEL%"
pause
exit /b %EGONET_EXIT%
