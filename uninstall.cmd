@echo off
setlocal
rem PowerShell 7 can leave a module path here that breaks Windows PowerShell 5.1.
set "PSModulePath="
if not exist "%~dp0src\install.ps1" (
    echo Please extract the whole zip file first, then run uninstall.cmd again.
    pause
    exit /b 1
)
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0src\install.ps1" -Uninstall
set "result=%errorlevel%"
echo.
pause
exit /b %result%
