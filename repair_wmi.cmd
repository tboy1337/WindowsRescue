@echo off
rem Purpose: verify, salvage, or reset the WMI repository.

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
set "LOGDIR=%SystemRoot%\Logs\WindowsRescue"
if not exist "%LOGDIR%\" md "%LOGDIR%" >nul 2>&1
set "STAMP=%RANDOM%%RANDOM%"
for /f "usebackq delims=" %%T in (`"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive -Command "Get-Date -Format yyyyMMdd_HHmmss"`) do set "STAMP=%%T"
set "LOGFILE=%LOGDIR%\wmi_%STAMP%.log"
>>"%LOGFILE%" echo WMI repair started.

echo Stopping the WMI service and services that depend on it...
net stop winmgmt /y >>"%LOGFILE%" 2>&1
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" if not "%RC%"=="2" (
    echo ERROR: Could not stop the WMI service. Exit code %RC%.
    echo Services that were already stopped are not an error. Any other stop failure is.
    call :pause_end
    exit /b 1
)

echo Verifying the WMI repository...
winmgmt /verifyrepository >>"%LOGFILE%" 2>&1
set "RC=%ERRORLEVEL%"
if "%RC%"=="0" (
    echo The WMI repository is consistent.
    goto :start_service
)

echo Salvaging the WMI repository...
winmgmt /salvagerepository >>"%LOGFILE%" 2>&1
set "RC=%ERRORLEVEL%"
if "%RC%"=="0" goto :start_service

echo Salvage failed with exit code %RC%. Resetting the repository as a last resort...
winmgmt /resetrepository >>"%LOGFILE%" 2>&1
set "RC=%ERRORLEVEL%"
rem The repository could not be reset, so start WMI again and stop.
if not "%RC%"=="0" (
    echo ERROR: Could not reset the WMI repository. Exit code %RC%.
    net start winmgmt >>"%LOGFILE%" 2>&1
    if errorlevel 1 echo Warning: the previous command failed.
    call :pause_end
    exit /b 1
)

:start_service
echo Starting the WMI service...
net start winmgmt >>"%LOGFILE%" 2>&1
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" if not "%RC%"=="2" (
    echo ERROR: Could not start the WMI service. Exit code %RC%.
    call :pause_end
    exit /b 1
)
sc query winmgmt | findstr /I /C:"RUNNING" >nul
if errorlevel 1 (
    echo ERROR: The WMI service is not running after the repair.
    call :pause_end
    exit /b 1
)
echo WMI repair finished.
echo Dependent services that were stopped can be started again by restarting Windows.
echo Log: %LOGFILE%
call :pause_end
exit /b 0

rem Subroutine :pause_end.
:pause_end
timeout /t 10 /nobreak >nul 2>&1
if errorlevel 1 ping -n 11 127.0.0.1 >nul
exit /b 0
