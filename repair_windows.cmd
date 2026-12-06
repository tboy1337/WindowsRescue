@echo off
rem Purpose: run DISM and SFC against the running Windows image.

setlocal EnableExtensions DisableDelayedExpansion
set /a WR_REBOOT_RC=3010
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
for /f "usebackq delims=" %%T in (`powershell.exe -NoLogo -NoProfile -NonInteractive -Command "Get-Date -Format yyyyMMdd_HHmmss"`) do set "STAMP=%%T"
set "LOGFILE=%LOGDIR%\repair_windows_%STAMP%.log"
set "CHECK_OUT=%TEMP%\windowsrescue_check_%RANDOM%.txt"
set "SCAN_OUT=%TEMP%\windowsrescue_scan_%RANDOM%.txt"
set "FAILED=0"
>>"%LOGFILE%" echo Windows image repair started.

echo Running DISM CheckHealth. This can take several minutes.
dism /Online /Cleanup-Image /CheckHealth > "%CHECK_OUT%" 2>&1
set "CHECK_RC=%ERRORLEVEL%"
>>"%LOGFILE%" type "%CHECK_OUT%"
cmd /c type "%CHECK_OUT%"
set "CHECK_STATE=UNKNOWN"
set "SCAN_STATE=UNKNOWN"
call :classify_dism "%CHECK_OUT%" %CHECK_RC% CHECK_STATE

echo Running DISM ScanHealth. This can take much longer.
dism /Online /Cleanup-Image /ScanHealth > "%SCAN_OUT%" 2>&1
set "SCAN_RC=%ERRORLEVEL%"
>>"%LOGFILE%" type "%SCAN_OUT%"
cmd /c type "%SCAN_OUT%"
call :classify_dism "%SCAN_OUT%" %SCAN_RC% SCAN_STATE

echo CheckHealth=%CHECK_STATE% ^(%CHECK_RC%^)  ScanHealth=%SCAN_STATE% ^(%SCAN_RC%^)
if /I "%CHECK_STATE%"=="CORRUPT" goto :restore
if /I "%SCAN_STATE%"=="CORRUPT" goto :restore
if /I "%CHECK_STATE%"=="HEALTHY" if /I "%SCAN_STATE%"=="HEALTHY" (
    echo DISM found no component store corruption. RestoreHealth was not run.
    goto :sfc
)
echo DISM could not verify the component store, so RestoreHealth was not run.
echo On a localized Windows install the English health text may be missing. Re-run from an English recovery image if a repair is still required.
set "FAILED=1"
goto :sfc

:restore
echo DISM reported a repairable component store. Running RestoreHealth...
dism /Online /Cleanup-Image /RestoreHealth
set "RESTORE_RC=%ERRORLEVEL%"
>>"%LOGFILE%" echo RestoreHealth exit %RESTORE_RC%
if not "%RESTORE_RC%"=="0" if not "%RESTORE_RC%"=="%WR_REBOOT_RC%" (
    echo ERROR: RestoreHealth failed with exit code %RESTORE_RC%.
    set "FAILED=1"
)

:sfc
echo Running SFC. This can take a long time.
sfc /scannow
set "SFC_RC=%ERRORLEVEL%"
>>"%LOGFILE%" echo SFC exit %SFC_RC%
if not "%SFC_RC%"=="0" (
    echo ERROR: SFC failed with exit code %SFC_RC%.
    set "FAILED=1"
)

echo Cleaning the component store. This removes superseded updates, which then cannot be uninstalled.
dism /Online /Cleanup-Image /StartComponentCleanup
set "CLEAN_RC=%ERRORLEVEL%"
>>"%LOGFILE%" echo StartComponentCleanup exit %CLEAN_RC%
if not "%CLEAN_RC%"=="0" (
    echo WARNING: Component cleanup failed with exit code %CLEAN_RC%.
)

del /f /q "%CHECK_OUT%" "%SCAN_OUT%" >nul 2>&1
if errorlevel 1 echo Warning: temporary DISM output files could not be deleted.
echo Log: %LOGFILE%
if "%FAILED%"=="1" (
    call :pause_end
    exit /b 1
)
echo Windows image repair finished.
call :pause_end
exit /b 0

rem Subroutine :classify_dism.
:classify_dism
set "%~3=FAILED"
cmd /c findstr /C:"component store is repairable" /C:"component store is not repairable" "%~1" >nul 2>&1
if not errorlevel 1 (
    set "%~3=CORRUPT"
    exit /b 0
)
if not "%~2"=="0" exit /b 0
cmd /c findstr /C:"No component store corruption detected" "%~1" >nul 2>&1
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
