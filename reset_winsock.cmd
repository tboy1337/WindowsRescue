@echo off
rem Purpose: reset the Winsock catalog after confirmation.

setlocal EnableExtensions DisableDelayedExpansion
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
cd /d "%SystemRoot%\System32" >nul 2>&1
if errorlevel 1 (
    echo ERROR: Could not change to %SystemRoot%\System32.
    exit /b 1
)
fltmc >nul 2>&1
if not errorlevel 1 goto :admin_ok
net session >nul 2>&1
if not errorlevel 1 goto :admin_ok
echo This script requires administrator privileges.
echo Right-click it and select "Run as administrator".
call :pause_end
exit /b 1

:admin_ok
echo This resets the Winsock catalog. Windows must be restarted before the reset is used.
"%SystemRoot%\System32\choice.exe" /C YN /M "Reset Winsock now"
if errorlevel 2 (
    echo Reset cancelled.
    call :pause_end
    exit /b 0
)
netsh winsock reset
set "RC=%ERRORLEVEL%"
echo.
echo The Winsock reset takes effect after you restart Windows.
if not "%RC%"=="0" (
    echo ERROR: netsh winsock reset failed with exit code %RC%.
    call :pause_end
    exit /b %RC%
)
call :pause_end
exit /b 0

rem Subroutine :pause_end.
:pause_end
timeout /t 10 /nobreak >nul 2>&1
if errorlevel 1 ping -n 11 127.0.0.1 >nul
exit /b 0
