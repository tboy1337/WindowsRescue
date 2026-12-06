@echo off
rem Purpose: flush the DNS resolver cache and report its exit status.

setlocal EnableExtensions DisableDelayedExpansion
set "ERRORLEVEL="
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
cd /d "%SystemRoot%\System32" || exit /b 1

"%SystemRoot%\System32\fltmc.exe" >nul 2>&1
if not errorlevel 1 goto :admin_ok
"%SystemRoot%\System32\net.exe" session >nul 2>&1
if errorlevel 1 (
    echo This script requires administrator privileges.
    echo Please right-click and select "Run as administrator".
    call :pause_end
    exit /b 1
)

:admin_ok
echo Flushing DNS cache...
"%SystemRoot%\System32\ipconfig.exe" /flushdns
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" (
    echo Failed to flush DNS cache. Error code: %RC%
    call :pause_end
    exit /b %RC%
)

call :pause_end
exit /b 0

rem Pause briefly for the interactive status display.
:pause_end
"%SystemRoot%\System32\timeout.exe" /t 10 /nobreak
exit /b 0
