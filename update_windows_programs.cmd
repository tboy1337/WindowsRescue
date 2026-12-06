@echo off
rem Purpose: upgrade installed programs with winget.

setlocal EnableExtensions DisableDelayedExpansion
set WR_WINGET_NONE=2316632107
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
echo Run this as your own user account, not as administrator.
echo An elevated winget process does not see packages installed for your user.
fltmc >nul 2>&1
if not errorlevel 1 goto :is_admin
net session >nul 2>&1
if not errorlevel 1 goto :is_admin
goto :not_admin

:is_admin
echo This script must be run as the user who owns the packages.
call :pause_end
exit /b 1

:not_admin
winget --version >nul 2>&1
if errorlevel 1 (
    echo ERROR: winget is not installed or is not on PATH.
    echo Install App Installer from the Microsoft Store.
    call :pause_end
    exit /b 1
)
set "LOGDIR=%LOCALAPPDATA%\WindowsRescue"
if not exist "%LOGDIR%\" md "%LOGDIR%" >nul 2>&1
set "STAMP=%RANDOM%%RANDOM%"
for /f "usebackq delims=" %%T in (`"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive -Command "Get-Date -Format yyyyMMdd_HHmmss"`) do set "STAMP=%%T"
set "WINGET_LOG=%LOGDIR%\winget_%STAMP%.log"
echo Updating programs with winget. Output is also written to:
echo %WINGET_LOG%
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive -Command "& winget.exe upgrade --all --accept-package-agreements --accept-source-agreements --disable-interactivity *>&1 | Tee-Object -FilePath $env:WINGET_LOG | Out-Host; exit $LASTEXITCODE"
set "WINGET_EXIT=%ERRORLEVEL%"
if "%WINGET_EXIT%"=="0" (
    echo All updates completed successfully.
    call :pause_end
    exit /b 0
)
if "%WINGET_EXIT%"=="-1978335189" goto :none
if "%WINGET_EXIT%"=="%WR_WINGET_NONE%" goto :none
echo Update process completed with some issues. Error code %WINGET_EXIT%.
echo Log: %WINGET_LOG%
call :pause_end
exit /b 1

:none
echo No applicable updates were available.
echo Log: %WINGET_LOG%
call :pause_end
exit /b 0

rem Subroutine :pause_end.
:pause_end
timeout /t 10 /nobreak >nul 2>&1
if errorlevel 1 ping -n 11 127.0.0.1 >nul
exit /b 0
