@echo off
rem Purpose: run the default Disk Cleanup pass.

setlocal EnableExtensions DisableDelayedExpansion
set "ERRORLEVEL="
if not "%~2"=="" exit /b 2
rem Bracket form rejects a quoted-empty argument that the tilde modifier strips.
rem LINT:IGNORE SEC014
if not [%2]==[] exit /b 2
if /i "%~1"=="/dryrun" goto :preview
if /i "%~1"=="-DryRun" goto :preview
if /i "%~1"=="-WhatIf" goto :preview
if not "%~1"=="" exit /b 2
rem Bracket form rejects a quoted-empty argument that the tilde modifier strips.
rem LINT:IGNORE SEC014
if not [%1]==[] exit /b 2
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
set "FAILED=0"
echo Freeing space on the Windows drive with the default Disk Cleanup settings...
"%SystemRoot%\System32\cleanmgr.exe" /d "%SystemRoot:~0,1%" /verylowdisk
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" (
    echo ERROR: cleanmgr /verylowdisk failed with exit code %RC%.
    set "FAILED=1"
)
echo Removing files left behind by a Windows upgrade...
"%SystemRoot%\System32\cleanmgr.exe" /d "%SystemRoot:~0,1%" /autoclean
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" (
    echo ERROR: cleanmgr /autoclean failed with exit code %RC%.
    set "FAILED=1"
)
if "%FAILED%"=="1" (
    call :pause_end
    exit /b 1
)
echo Disk Cleanup finished.
call :pause_end
exit /b 0

:preview
echo Dry run: Disk Cleanup defaults and upgrade leftovers on the Windows drive. No files removed.
exit /b 0

rem Wait briefly before returning to the caller.
:pause_end
timeout /t 10 /nobreak >nul 2>&1
if errorlevel 1 ping -n 11 127.0.0.1 >nul
exit /b 0
