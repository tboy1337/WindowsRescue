@echo off
rem Purpose: resync or rebuild the Windows Time service.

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
exit /b 1

:admin_ok
set "FAILED=0"

:menu
rem Every path back here waits for CHOICE and offers an explicit exit.
echo 1. Quick time sync
echo 2. Resync with rediscovery
echo 3. Rebuild Windows Time registration
echo 4. Set manual NTP peers
echo 0. Exit
"%SystemRoot%\System32\choice.exe" /C 12340 /N /M "Select 0-4: "
set "RC=%ERRORLEVEL%"
if "%RC%"=="5" exit /b %FAILED%
if "%RC%"=="1" goto :quick
if "%RC%"=="2" goto :rediscover
if "%RC%"=="3" goto :rebuild
if "%RC%"=="4" goto :peers
exit /b 1

:quick
call :ensure_running
if errorlevel 1 goto :failed
w32tm /resync /nowait
if not "%ERRORLEVEL%"=="0" goto :failed
echo Sync requested.
goto :menu

:rediscover
call :ensure_running
if errorlevel 1 goto :failed
w32tm /resync /rediscover
if not "%ERRORLEVEL%"=="0" goto :failed
echo Time synchronization completed.
goto :menu

:rebuild
echo Re-registration removes existing Windows Time settings.
"%SystemRoot%\System32\choice.exe" /C YN /M "Rebuild Windows Time"
if not "%ERRORLEVEL%"=="1" goto :menu
set "WR_TIME_TARGET=Stopped"
call :set_state
set "STOP_RC=%ERRORLEVEL%"
if "%STOP_RC%"=="3" goto :register
if not "%STOP_RC%"=="0" if not "%STOP_RC%"=="2" goto :failed
set "WR_BACKUP=%SystemRoot%\Logs\WindowsRescue\w32time_%RANDOM%_%RANDOM%.reg"
if not exist "%SystemRoot%\Logs\WindowsRescue\" md "%SystemRoot%\Logs\WindowsRescue"
if not exist "%SystemRoot%\Logs\WindowsRescue\" goto :unregister_failed
if exist "%WR_BACKUP%" goto :unregister_failed
reg export "HKLM\SYSTEM\CurrentControlSet\Services\W32Time" "%WR_BACKUP%" <nul
if not "%ERRORLEVEL%"=="0" goto :unregister_failed
echo Previous Windows Time settings: "%WR_BACKUP%"
w32tm /unregister
if not "%ERRORLEVEL%"=="0" goto :unregister_failed

:register
w32tm /register
if "%ERRORLEVEL%"=="0" goto :registered
w32tm /register
if not "%ERRORLEVEL%"=="0" goto :failed

:registered
set "WR_TIME_TARGET=Running"
call :set_state
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" if not "%RC%"=="2" goto :failed
goto :rediscover

:unregister_failed
if not "%STOP_RC%"=="0" goto :failed
set "WR_TIME_TARGET=Running"
call :set_state
goto :failed

:peers
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive -Command "try { $joined = (Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop).PartOfDomain; if ($null -eq $joined) { throw 'Unknown domain membership.' }; if ($joined) { exit 2 }; exit 0 } catch { Write-Output $_.Exception.Message; exit 1 }"
set "RC=%ERRORLEVEL%"
if "%RC%"=="0" goto :configure
if not "%RC%"=="2" goto :failed
echo This overrides the domain time hierarchy.
"%SystemRoot%\System32\choice.exe" /C YN /M "Apply manual peers"
if not "%ERRORLEVEL%"=="1" goto :menu

:configure
set "WR_TIME_TARGET=Running"
call :set_state
set "START_RC=%ERRORLEVEL%"
if not "%START_RC%"=="0" if not "%START_RC%"=="2" goto :failed
w32tm /config /manualpeerlist:"0.pool.ntp.org,0x8 1.pool.ntp.org,0x8 2.pool.ntp.org,0x8 3.pool.ntp.org,0x8" /syncfromflags:manual /reliable:NO /update
if "%ERRORLEVEL%"=="0" goto :rediscover
if not "%START_RC%"=="0" goto :failed
set "WR_TIME_TARGET=Stopped"
call :set_state

:failed
echo ERROR: Time service operation failed. See preceding diagnostics.
set "FAILED=1"
goto :menu

rem Apply WR_TIME_TARGET and return the service transition status.
:set_state
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive -Command "try { $s = Get-Service -Name w32time -ErrorAction Stop; $target = $env:WR_TIME_TARGET; if ($s.Status -eq $target) { exit 2 }; if ($target -eq 'Running') { $s.Start() } elseif ($target -eq 'Stopped') { Stop-Service -InputObject $s -NoWait -Confirm:$false -ErrorAction Stop } else { throw 'Invalid time service target.' }; $s.WaitForStatus($target, [TimeSpan]::FromSeconds(30)); exit 0 } catch { Write-Output $_.Exception.Message; if ($_.FullyQualifiedErrorId -like 'NoServiceFoundForGivenName,*') { exit 3 }; exit 1 }"
exit /b %ERRORLEVEL%

rem Start Windows Time when a sync is requested and the service is stopped.
:ensure_running
set "WR_TIME_TARGET=Running"
call :set_state
set "RC=%ERRORLEVEL%"
if "%RC%"=="0" exit /b 0
if "%RC%"=="2" exit /b 0
exit /b 1
