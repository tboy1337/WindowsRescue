@echo off
rem Purpose: activate the Ultimate Performance power scheme.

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
echo WARNING: Ultimate Performance turns off power saving. On a laptop it drains the battery faster.
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive -Command "if (Get-CimInstance -ClassName Win32_Battery -ErrorAction SilentlyContinue) { exit 2 } else { exit 0 }"
if errorlevel 2 echo A battery was detected. Switch back to Balanced when you are on battery power.
set "GUID=e9a42b02-d5df-448d-aa00-03f14749eb61"
powercfg /query "%GUID%" >nul 2>&1
if not errorlevel 1 goto :activate
echo The Ultimate Performance scheme is not installed. Creating it once.
set "NEWGUID="
for /f "tokens=4 delims= " %%G in ('powercfg -duplicatescheme "%GUID%" ^| findstr /I /C:"GUID:"') do set "NEWGUID=%%G"
if not defined NEWGUID (
    echo ERROR: Could not create the Ultimate Performance scheme.
    call :pause_end
    exit /b 1
)
set "GUID=%NEWGUID%"

:activate
powercfg /setactive "%GUID%"
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" (
    echo ERROR: Could not activate Ultimate Performance. Exit code %RC%.
    call :pause_end
    exit /b %RC%
)
echo Ultimate Performance is active. Scheme "%GUID%".
call :pause_end
exit /b 0

rem Subroutine :pause_end.
:pause_end
timeout /t 10 /nobreak >nul 2>&1
if errorlevel 1 ping -n 11 127.0.0.1 >nul
exit /b 0
