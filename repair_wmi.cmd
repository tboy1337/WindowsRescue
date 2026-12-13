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
for /f "usebackq delims=" %%T in (`%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe -NoLogo -NoProfile -NonInteractive -Command "[DateTime]::Now.ToString('yyyyMMdd_HHmmss')"`) do set "STAMP=%%T"
set "LOGFILE=%LOGDIR%\wmi_%STAMP%.log"
>>"%LOGFILE%" echo WMI repair started.

set /a INTERNAL_DB_CORRUPTION=1358
set "HRESULT_DB_CORRUPTION=-2147023538"
echo Verifying the WMI repository...
call :verify_repository
set "RC=%ERRORLEVEL%"
if "%RC%"=="0" goto :consistent
if not "%RC%"=="%INTERNAL_DB_CORRUPTION%" if not "%RC%"=="%HRESULT_DB_CORRUPTION%" goto :failed

echo Salvaging the WMI repository...
"%SystemRoot%\System32\wbem\winmgmt.exe" /salvagerepository >>"%LOGFILE%" 2>&1
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" if not "%RC%"=="%INTERNAL_DB_CORRUPTION%" if not "%RC%"=="%HRESULT_DB_CORRUPTION%" goto :failed
call :verify_repository
set "RC=%ERRORLEVEL%"
if "%RC%"=="0" goto :consistent
if not "%RC%"=="%INTERNAL_DB_CORRUPTION%" if not "%RC%"=="%HRESULT_DB_CORRUPTION%" goto :failed
echo Salvage did not restore consistency. A reset can remove third-party WMI registrations.
"%SystemRoot%\System32\choice.exe" /C YN /M "Reset the repository"
if not "%ERRORLEVEL%"=="1" exit /b 1
"%SystemRoot%\System32\wbem\winmgmt.exe" /resetrepository >>"%LOGFILE%" 2>&1
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" goto :failed
call :verify_repository
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" goto :failed

:consistent
echo The WMI repository is consistent.
echo Log: %LOGFILE%
call :pause_end
exit /b 0

:failed
echo WMI operation failed with code %RC%. See "%LOGFILE%".
call :pause_end
exit /b %RC%

rem Subroutine :pause_end.
:pause_end
timeout /t 10 /nobreak >nul 2>&1
if errorlevel 1 ping -n 11 127.0.0.1 >nul
exit /b 0

rem Return the verification result to the caller after logging the report.
:verify_repository
"%SystemRoot%\System32\wbem\winmgmt.exe" /verifyrepository >>"%LOGFILE%" 2>&1
exit /b %ERRORLEVEL%
