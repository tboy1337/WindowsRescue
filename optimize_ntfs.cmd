@echo off
rem Purpose: show and set NTFS behavior values.

setlocal EnableExtensions DisableDelayedExpansion
set /a PROMPT_TRY_LIMIT=20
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
fsutil behavior query mftzone
fsutil behavior query disable8dot3
echo.
echo Enter Q at any prompt to stop. Settings already written stay written.
echo.
echo NTFS memory usage:
echo   0  system default
echo   1  balanced
echo   2  high memory, for a computer with 16 GB of RAM or more

set /a MEM_TRIES=0

:mem_prompt
set /p "memchoice=Enter 0, 1, 2, or Q: "
if /I "%memchoice%"=="Q" goto :quit
if not "%memchoice%"=="0" if not "%memchoice%"=="1" if not "%memchoice%"=="2" (
    rem Reject an answer that is not 0, 1, or 2.
    echo Enter 0, 1, 2, or Q.
    set /a MEM_TRIES+=1
    call :mem_tries_left
    if errorlevel 1 goto :prompt_exhausted
    goto :mem_prompt
)
fsutil behavior set memoryusage "%memchoice%"
if errorlevel 1 (
    echo ERROR: Could not set memory usage.
    set "FAILED=1"
)

echo.
echo MFT zone reservation:
echo   1  about 12.5 percent
echo   2  about 25 percent
echo   3  about 37.5 percent
echo   4  about 50 percent

set /a MFT_TRIES=0

:mft_prompt
set /p "mftchoice=Enter 1, 2, 3, 4, or Q: "
if /I "%mftchoice%"=="Q" goto :quit
if not "%mftchoice%"=="1" if not "%mftchoice%"=="2" if not "%mftchoice%"=="3" if not "%mftchoice%"=="4" (
    rem Reject an answer that is not 1, 2, 3, or 4.
    echo Enter 1, 2, 3, 4, or Q.
    set /a MFT_TRIES+=1
    call :mft_tries_left
    if errorlevel 1 goto :prompt_exhausted
    goto :mft_prompt
)
fsutil behavior set mftzone "%mftchoice%"
if errorlevel 1 (
    echo ERROR: Could not set the MFT zone.
    set "FAILED=1"
)

echo.
echo Short 8.3 file names:
echo   0  create them on all volumes
echo   1  do not create them on any volume
echo   2  do not create them on the system volume
echo   3  do not create them except on the system volume

set /a DOT3_TRIES=0

:dot3_prompt
set /p "dot3choice=Enter 0, 1, 2, 3, or Q: "
if /I "%dot3choice%"=="Q" goto :quit
if not "%dot3choice%"=="0" if not "%dot3choice%"=="1" if not "%dot3choice%"=="2" if not "%dot3choice%"=="3" (
    rem Reject an answer that is not 0, 1, 2, or 3.
    echo Enter 0, 1, 2, 3, or Q.
    set /a DOT3_TRIES+=1
    call :dot3_tries_left
    if errorlevel 1 goto :prompt_exhausted
    goto :dot3_prompt
)
fsutil behavior set disable8dot3 "%dot3choice%"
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
"%SystemRoot%\System32\choice.exe" /C YN /M "Restart in 30 seconds? shutdown.exe /a cancels it"
if errorlevel 2 (
    echo Restart skipped. Restart Windows before relying on the new settings.
    call :pause_end
    exit /b 0
)
"%SystemRoot%\System32\shutdown.exe" /r /t 30 /c "WindowsRescue is restarting to apply NTFS settings. Run shutdown.exe /a to cancel."
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" (
    echo ERROR: Could not schedule the restart. Exit code %RC%.
    call :pause_end
    exit /b %RC%
)
exit /b 0

:prompt_exhausted
echo Too many invalid entries.
goto :quit

:quit
echo Stopped. No restart was scheduled.
call :pause_end
exit /b 0

rem Subroutine :mem_tries_left. Returns 1 after too many rejected memory-usage answers.
:mem_tries_left
if %MEM_TRIES% GTR %PROMPT_TRY_LIMIT% exit /b 1
exit /b 0

rem Subroutine :mft_tries_left. Returns 1 after too many rejected MFT-zone answers.
:mft_tries_left
if %MFT_TRIES% GTR %PROMPT_TRY_LIMIT% exit /b 1
exit /b 0

rem Subroutine :dot3_tries_left. Returns 1 after too many rejected 8.3-name answers.
:dot3_tries_left
if %DOT3_TRIES% GTR %PROMPT_TRY_LIMIT% exit /b 1
exit /b 0

rem Subroutine :pause_end.
:pause_end
timeout /t 10 /nobreak >nul 2>&1
if errorlevel 1 ping -n 11 127.0.0.1 >nul
exit /b 0
