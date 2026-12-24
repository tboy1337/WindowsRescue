@echo off
rem Purpose: upgrade installed programs with winget.

setlocal EnableExtensions DisableDelayedExpansion
set "ERRORLEVEL="
set WR_WINGET_NONE=2316632107
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
cd /d "%SystemRoot%\System32" || exit /b 1
echo Run this as your own user account, not as administrator.
echo Using another administrator account targets that account's packages.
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
winget.exe --version >nul 2>&1
if not "%ERRORLEVEL%"=="0" (
    echo ERROR: winget is not installed or is not on PATH.
    echo Install App Installer from the Microsoft Store.
    call :pause_end
    exit /b 1
)
set "LOGDIR=%LOCALAPPDATA%\WindowsRescue"
if not exist "%LOGDIR%\" md "%LOGDIR%" >nul 2>&1
if not exist "%LOGDIR%\" exit /b 1
set "STAMP=%RANDOM%%RANDOM%"
for /f "usebackq delims=" %%T in (`%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe -NoLogo -NoProfile -NonInteractive -Command "Get-Date -Format yyyyMMdd_HHmmss"`) do set "STAMP=%%T"
set /a "WR_LOG_TRIES=0"

:reserve_log
set "WR_RUN=%LOGDIR%\winget_%STAMP%_%RANDOM%"
md "%WR_RUN%" 2>nul && goto :log_owned
if not exist "%WR_RUN%\" exit /b 1
set /a "WR_LOG_TRIES+=1"
rem Numeric LSS cannot be quoted without turning the comparison into a string compare.
rem LINT:IGNORE W021
if %WR_LOG_TRIES% LSS 10 goto :reserve_log
echo ERROR: Could not reserve a unique WinGet log directory.
exit /b 1

:log_owned
set "WINGET_LOG=%WR_RUN%\winget.log"
type nul >"%WINGET_LOG%" || exit /b 1
echo Updating programs with winget. Output is also written to:
echo "%WINGET_LOG%"
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive -Command "try { & winget.exe upgrade --all --accept-package-agreements --accept-source-agreements --disable-interactivity 2>&1 | Tee-Object -FilePath $env:WINGET_LOG -ErrorAction Stop | Out-Host; if ($null -eq $LASTEXITCODE) { throw 'WinGet did not return an exit code.' }; exit $LASTEXITCODE } catch { Write-Output $_.Exception.Message; exit 1 }"
set "WINGET_EXIT=%ERRORLEVEL%"
rem LINT:IGNORE E006
if "%WINGET_EXIT%"=="0" (
    echo All updates completed successfully.
    call :pause_end
    exit /b 0
)
rem LINT:IGNORE E006
if "%WINGET_EXIT%"=="-1978335189" goto :none
rem LINT:IGNORE E006
if "%WINGET_EXIT%"=="%WR_WINGET_NONE%" goto :none
rem LINT:IGNORE E006
echo Update process completed with some issues. Error code %WINGET_EXIT%.
echo Log: "%WINGET_LOG%"
call :pause_end
rem LINT:IGNORE E006
exit /b %WINGET_EXIT%

:none
echo No applicable updates were available.
echo Log: "%WINGET_LOG%"
call :pause_end
exit /b 0

rem Subroutine :pause_end.
:pause_end
timeout /t 10 /nobreak >nul 2>&1
if errorlevel 1 ping -n 11 127.0.0.1 >nul
exit /b 0
