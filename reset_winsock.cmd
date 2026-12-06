@echo off
rem Purpose: reset the Winsock catalog after confirmation.

setlocal EnableExtensions DisableDelayedExpansion
set "ERRORLEVEL="
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
cd /d "%SystemRoot%\System32" >nul 2>&1
if errorlevel 1 (
    echo ERROR: Could not change to %SystemRoot%\System32.
    exit /b 1
)
"%SystemRoot%\System32\fltmc.exe" >nul 2>&1
if not errorlevel 1 goto :admin_ok
"%SystemRoot%\System32\net.exe" session >nul 2>&1
if not errorlevel 1 goto :admin_ok
echo This script requires administrator privileges.
echo Right-click it and select "Run as administrator".
call :pause_end
exit /b 1

:admin_ok
echo This resets the Winsock catalog. Windows must be restarted before the reset is used.
"%SystemRoot%\System32\choice.exe" /C YN /M "Reset Winsock now"
set "WR_CHOICE=%ERRORLEVEL%"
if "%WR_CHOICE%"=="2" (
    echo Reset cancelled.
    call :pause_end
    exit /b 0
)
if not "%WR_CHOICE%"=="1" (
    echo ERROR: No affirmative response. Reset not started.
    exit /b 1
)
"%SystemRoot%\System32\netsh.exe" winsock reset
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" (
    echo ERROR: netsh winsock reset failed with exit code %RC%.
    call :pause_end
    exit /b %RC%
)
echo.
echo The Winsock reset takes effect after you restart Windows.
call :pause_end
exit /b 0

rem Subroutine :pause_end.
:pause_end
"%SystemRoot%\System32\timeout.exe" /t 10 /nobreak >nul 2>&1
if errorlevel 1 "%SystemRoot%\System32\ping.exe" -n 11 127.0.0.1 >nul
exit /b 0
