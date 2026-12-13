@echo off
rem Purpose: run DISM and SFC against the running Windows image.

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
for /f "usebackq delims=" %%T in (`powershell.exe -NoLogo -NoProfile -NonInteractive -Command "[DateTime]::Now.ToString('yyyyMMdd_HHmmss')"`) do set "STAMP=%%T"
set "LOGFILE=%LOGDIR%\repair_windows_%STAMP%.log"
set "WORK=%LOGDIR%\dism_%STAMP%_%RANDOM%"
md "%WORK%" || exit /b 1
set "CHECK_OUT=%WORK%\check.txt"
set "SCAN_OUT=%WORK%\scan.txt"
set /a ERROR_SUCCESS_REBOOT_REQUIRED=3010
set "FAILED=0"
>>"%LOGFILE%" echo Windows image repair started. || goto :log_failure

echo Running DISM CheckHealth. This can take several minutes.
dism /English /Online /Cleanup-Image /CheckHealth > "%CHECK_OUT%" 2>&1
set "CHECK_RC=%ERRORLEVEL%"
>>"%LOGFILE%" type "%CHECK_OUT%"
rem Operator diagnostics also go to the log.
rem LINT:IGNORE P014
type "%CHECK_OUT%"
set "CHECK_STATE=UNKNOWN"
set "SCAN_STATE=UNKNOWN"
call :classify_dism "%CHECK_OUT%" %CHECK_RC% CHECK_STATE
if "%CHECK_RC%"=="%ERROR_SUCCESS_REBOOT_REQUIRED%" goto :return_reboot_status
if not "%CHECK_RC%"=="0" (
    set "FAILED=%CHECK_RC%"
    goto :unverified
)

echo Running DISM ScanHealth. This can take much longer.
dism /English /Online /Cleanup-Image /ScanHealth > "%SCAN_OUT%" 2>&1
set "SCAN_RC=%ERRORLEVEL%"
>>"%LOGFILE%" type "%SCAN_OUT%"
rem Operator diagnostics also go to the log.
rem LINT:IGNORE P014
type "%SCAN_OUT%"
call :classify_dism "%SCAN_OUT%" %SCAN_RC% SCAN_STATE

echo CheckHealth=%CHECK_STATE% ^(%CHECK_RC%^)  ScanHealth=%SCAN_STATE% ^(%SCAN_RC%^)
if "%SCAN_RC%"=="%ERROR_SUCCESS_REBOOT_REQUIRED%" goto :return_reboot_status
if not "%SCAN_RC%"=="0" (
    set "FAILED=%SCAN_RC%"
    goto :unverified
)
if "%SCAN_STATE%"=="NONREPAIRABLE" goto :unverified
if "%CHECK_STATE%"=="NONREPAIRABLE" goto :unverified
if "%SCAN_STATE%"=="UNVERIFIED" goto :unverified
if "%CHECK_STATE%"=="UNVERIFIED" goto :unverified
if /I "%CHECK_STATE%"=="CORRUPT" goto :restore
if /I "%SCAN_STATE%"=="CORRUPT" goto :restore
if /I "%CHECK_STATE%"=="HEALTHY" if /I "%SCAN_STATE%"=="HEALTHY" (
    echo DISM found no component store corruption. RestoreHealth was not run.
    goto :run_sfc
)

:unverified
echo DISM failed or did not confirm a serviceable image. Skipping further servicing.
if "%FAILED%"=="0" set "FAILED=1"
goto :finish

:restore
echo DISM reported a repairable component store. Running RestoreHealth...
dism /Online /Cleanup-Image /RestoreHealth
set "RESTORE_RC=%ERRORLEVEL%"
>>"%LOGFILE%" echo RestoreHealth exit %RESTORE_RC%
if "%RESTORE_RC%"=="%ERROR_SUCCESS_REBOOT_REQUIRED%" goto :return_reboot_status
if not "%RESTORE_RC%"=="0" (
    echo ERROR: RestoreHealth failed with exit code %RESTORE_RC%.
    set "FAILED=%RESTORE_RC%"
    goto :finish
)

:run_sfc
echo Running SFC. This can take a long time.
sfc /scannow
set "SFC_RC=%ERRORLEVEL%"
>>"%LOGFILE%" echo SFC exit %SFC_RC%
if not "%SFC_RC%"=="0" (
    echo ERROR: SFC failed with exit code %SFC_RC%.
    set "FAILED=%SFC_RC%"
    goto :finish
)

echo Cleaning the component store. This removes superseded updates, which then cannot be uninstalled.
dism /Online /Cleanup-Image /StartComponentCleanup
set "CLEAN_RC=%ERRORLEVEL%"
>>"%LOGFILE%" echo StartComponentCleanup exit %CLEAN_RC%
if "%CLEAN_RC%"=="%ERROR_SUCCESS_REBOOT_REQUIRED%" goto :return_reboot_status
if not "%CLEAN_RC%"=="0" (
    echo ERROR: Component cleanup failed with exit code %CLEAN_RC%.
    set "FAILED=%CLEAN_RC%"
)
goto :finish

:return_reboot_status
echo Servicing requires a restart. Restart manually and rerun to finish.
set "FAILED=%ERROR_SUCCESS_REBOOT_REQUIRED%"
goto :finish

:log_failure
echo Cannot write the repair log.
set "FAILED=1"

:finish
if exist "%CHECK_OUT%" del /f /q "%CHECK_OUT%"
if exist "%SCAN_OUT%" del /f /q "%SCAN_OUT%"
rd "%WORK%" || exit /b 1
echo Log: %LOGFILE%
if not "%FAILED%"=="0" (
    call :pause_end
    exit /b %FAILED%
)
echo Servicing commands finished. Review SFC's integrity report for unresolved files.
call :pause_end
exit /b 0

rem Subroutine :classify_dism.
:classify_dism
set "%~3=FAILED"
if not "%~2"=="0" exit /b 0
rem DISM /English emits these fixed English status phrases.
rem LINT:IGNORE W011
findstr /I /C:"component store is not repairable" /C:"component store cannot be repaired" "%~1" >nul 2>&1
if not errorlevel 1 (
    set "%~3=NONREPAIRABLE"
    exit /b 0
)
rem DISM /English emits these fixed English status phrases.
rem LINT:IGNORE W011
findstr /I /C:"component store is repairable" "%~1" >nul 2>&1
if not errorlevel 1 (
    set "%~3=CORRUPT"
    exit /b 0
)
rem DISM /English emits these fixed English status phrases.
rem LINT:IGNORE W011
findstr /I /C:"No component store corruption detected" "%~1" >nul 2>&1
if not errorlevel 1 (
    set "%~3=HEALTHY"
    exit /b 0
)
set "%~3=UNVERIFIED"
exit /b 0

rem Subroutine :pause_end.
:pause_end
timeout /t 10 /nobreak >nul 2>&1
if errorlevel 1 ping -n 11 127.0.0.1 >nul
exit /b 0
