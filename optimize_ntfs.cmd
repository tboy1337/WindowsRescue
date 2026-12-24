@echo off
rem Purpose: show and set NTFS behavior values.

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
echo Current NTFS behavior:
fsutil behavior query memoryusage
if errorlevel 1 exit /b 1
fsutil behavior query mftzone
if errorlevel 1 exit /b 1
fsutil behavior query disable8dot3
if errorlevel 1 exit /b 1
echo.
echo Enter Q at any prompt to stop. Settings already written stay written.
echo.
echo NTFS memory usage:
echo   1  default
echo   2  increase NTFS memory usage
"%SystemRoot%\System32\choice.exe" /C 12Q /M "NTFS memory usage"
set "MEMCHOICE=%errorlevel%"
if "%MEMCHOICE%"=="3" goto :quit
if not "%MEMCHOICE%"=="1" if not "%MEMCHOICE%"=="2" exit /b 1
fsutil behavior set memoryusage "%MEMCHOICE%"
if errorlevel 1 (
    echo ERROR: Could not set memory usage.
    set "FAILED=1"
)

echo.
echo MFT zone reservation:
echo Choose reservation level 1, 2, 3 or 4; higher levels reserve more space.
"%SystemRoot%\System32\choice.exe" /C 1234Q /M "MFT zone level"
set "MFTCHOICE=%errorlevel%"
if "%MFTCHOICE%"=="5" goto :quit
rem Numeric LSS/GTR cannot be quoted without turning the comparison into a string compare.
rem LINT:IGNORE W021
if %MFTCHOICE% LSS 1 exit /b 1
rem LINT:IGNORE W021
if %MFTCHOICE% GTR 4 exit /b 1
fsutil behavior set mftzone "%MFTCHOICE%"
if errorlevel 1 (
    echo ERROR: Could not set the MFT zone.
    set "FAILED=1"
)

echo.
echo Short 8.3 file names:
echo   0  create them on all volumes
echo   1  do not create them on any volume
echo   2  use the setting on each volume
echo   3  do not create them except on the system volume

"%SystemRoot%\System32\choice.exe" /C 0123Q /M "Short name creation mode"
set "DOT3CHOICE=%errorlevel%"
if "%DOT3CHOICE%"=="5" goto :quit
rem Numeric LSS/GTR cannot be quoted without turning the comparison into a string compare.
rem LINT:IGNORE W021
if %DOT3CHOICE% LSS 1 exit /b 1
rem LINT:IGNORE W021
if %DOT3CHOICE% GTR 4 exit /b 1
set /a DOT3CHOICE-=1
fsutil behavior set disable8dot3 "%DOT3CHOICE%"
if errorlevel 1 (
    echo ERROR: Could not set 8.3 name creation.
    set "FAILED=1"
)

if "%FAILED%"=="1" (
    echo One or more NTFS settings were not changed. The computer will not restart.
    call :pause_end
    exit /b 1
)
echo.
echo The new NTFS settings are used after a restart.
"%SystemRoot%\System32\choice.exe" /C YN /M "Restart now without forcing apps closed? Choose N to restart later"
set "RC=%errorlevel%"
rem Restart only when choice returns Y; treat unexpected choice codes as failure.
if not "%RC%"=="1" (
    if not "%RC%"=="0" if not "%RC%"=="2" (
        echo ERROR: Restart prompt failed with code %RC%. No restart requested.
        exit /b 1
    )
    echo Restart skipped. Restart Windows before relying on the new settings.
    call :pause_end
    exit /b 0
)
"%SystemRoot%\System32\shutdown.exe" /r /t 0 /c "WindowsRescue is restarting to apply NTFS settings."
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" (
    echo ERROR: Could not schedule the restart. Exit code %RC%.
    call :pause_end
    exit /b %RC%
)
exit /b 0

:quit
echo Stopped. No restart was scheduled.
call :pause_end
exit /b %FAILED%

:preview
echo Dry run: show NTFS settings and prompt for memory, MFT zone, and short names. No settings or restart requested.
exit /b 0

rem Subroutine :pause_end.
:pause_end
timeout /t 10 /nobreak >nul 2>&1
if errorlevel 1 ping -n 11 127.0.0.1 >nul
exit /b 0
