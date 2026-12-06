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
call :pause_end
exit /b 1

:admin_ok
set /a MENU_VISITS=0
set /a MENU_VISIT_LIMIT=200

:MAIN_MENU
cls
echo ===============================================================
echo              Windows Time Service Repair
echo ===============================================================
echo.
echo Current Date/Time: %date% %time%
echo.
echo 1. Quick Time Sync (Resync)
echo 2. Force Time Resync with Network Rediscovery
echo 3. Complete Time Service Repair (Stop/Restart/Configure)
echo 4. Configure Reliable Time Servers (pool.ntp.org)
echo 0. Exit
echo.
set /p "choice=Select an option (0-4): "

if "%choice%"=="0" goto :EXIT
if "%choice%"=="1" goto :QUICK_SYNC
if "%choice%"=="2" goto :FORCE_SYNC
if "%choice%"=="3" goto :FIX_SERVICE
if "%choice%"=="4" goto :CONFIGURE_RELIABLE

echo Invalid selection. Please try again.
timeout /t 2 /nobreak >nul 2>&1
set /a MENU_VISITS+=1
call :menu_visits_left
if errorlevel 1 goto :menu_limit
goto :MAIN_MENU

:QUICK_SYNC
echo Performing quick time synchronization...
w32tm /resync /nowait
if errorlevel 1 (
    echo ERROR: Failed to initiate time synchronization. Error code %ERRORLEVEL%.
) else (
    echo SUCCESS: Time synchronization initiated.
)
echo Current time after sync: %time%
timeout /t 5 /nobreak >nul 2>&1
set /a MENU_VISITS+=1
call :menu_visits_left
if errorlevel 1 goto :menu_limit
goto :MAIN_MENU

:FORCE_SYNC
echo Performing forced time synchronization with network rediscovery...
w32tm /resync /rediscover
if errorlevel 1 (
    echo ERROR: Failed to complete forced synchronization. Error code %ERRORLEVEL%.
) else (
    echo SUCCESS: Forced time synchronization with rediscovery completed.
)
echo Current time after sync: %time%
timeout /t 5 /nobreak >nul 2>&1
set /a MENU_VISITS+=1
call :menu_visits_left
if errorlevel 1 goto :menu_limit
goto :MAIN_MENU

:FIX_SERVICE
echo This rebuilds the Windows Time service registration and starts it again.
set /p "confirm=Are you sure you want to continue? (Y/N): "
if /I not "%confirm%"=="Y" (
    set /a MENU_VISITS+=1
    call :menu_visits_left
    if errorlevel 1 goto :menu_limit
    goto :MAIN_MENU
)
echo Stopping Windows Time...
net stop w32time
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" if not "%RC%"=="2" echo WARNING: Could not stop Windows Time. Exit code %RC%.
echo Unregistering Windows Time...
w32tm /unregister
set "RC=%ERRORLEVEL%"
rem Registration failed, so start the service again and return to the menu.
if not "%RC%"=="0" (
    echo ERROR: Could not unregister Windows Time. Exit code %RC%.
    net start w32time >nul 2>&1
    if errorlevel 1 echo Warning: the previous command failed.
    timeout /t 5 /nobreak >nul 2>&1
    set /a MENU_VISITS+=1
    call :menu_visits_left
    if errorlevel 1 goto :menu_limit
    goto :MAIN_MENU
)
echo Registering Windows Time...
w32tm /register
set "RC=%ERRORLEVEL%"
if "%RC%"=="0" goto :time_registered
echo Register failed with exit code %RC%. Trying once more.
w32tm /register
set "RC=%ERRORLEVEL%"
if "%RC%"=="0" goto :time_registered
if not "%RC%"=="0" (
    rem The service is still unregistered, so do not continue without it.
    echo ERROR: Windows Time is unregistered and could not be registered again. Exit code %RC%.
    echo Run this repair again. Do not leave the computer without the time service.
    timeout /t 5 /nobreak >nul 2>&1
    set /a MENU_VISITS+=1
    call :menu_visits_left
    if errorlevel 1 goto :menu_limit
    goto :MAIN_MENU
)

:time_registered
echo Starting Windows Time...
net start w32time
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" if not "%RC%"=="2" (
    rem Windows Time did not start after it was registered again.
    echo ERROR: Could not start Windows Time. Exit code %RC%.
    timeout /t 5 /nobreak >nul 2>&1
    set /a MENU_VISITS+=1
    call :menu_visits_left
    if errorlevel 1 goto :menu_limit
    goto :MAIN_MENU
)
w32tm /resync /rediscover
if errorlevel 1 (
    echo WARNING: The service was rebuilt, but synchronization failed. Error code %ERRORLEVEL%.
) else (
    echo SUCCESS: Time service rebuilt and synchronized.
)
timeout /t 5 /nobreak >nul 2>&1
set /a MENU_VISITS+=1
call :menu_visits_left
if errorlevel 1 goto :menu_limit
goto :MAIN_MENU

:CONFIGURE_RELIABLE
echo Manual NTP peers replace the time source this computer is using now.
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive -Command "if ((Get-CimInstance -ClassName Win32_ComputerSystem).PartOfDomain) { exit 2 } else { exit 0 }"
if errorlevel 2 (
    rem A domain member should confirm before local NTP peers replace the domain hierarchy.
    echo WARNING: This computer is joined to a domain. Manual NTP peers override the domain time hierarchy.
    "%SystemRoot%\System32\choice.exe" /C YN /M "Continue with pool.ntp.org"
    if errorlevel 2 (
        set /a MENU_VISITS+=1
        call :menu_visits_left
        if errorlevel 1 goto :menu_limit
        goto :MAIN_MENU
    )
)
echo Making sure Windows Time is running before the configuration is applied...
sc query w32time | findstr /I /C:"RUNNING" >nul
if not errorlevel 1 goto :time_running
net start w32time
set "RC=%ERRORLEVEL%"
if "%RC%"=="0" goto :time_running
if "%RC%"=="2" goto :time_running
echo ERROR: Could not start Windows Time, so the peer list was not changed. Exit code %RC%.
timeout /t 5 /nobreak >nul 2>&1
set /a MENU_VISITS+=1
call :menu_visits_left
if errorlevel 1 goto :menu_limit
goto :MAIN_MENU

:time_running
echo Configuring pool.ntp.org...
w32tm /config /manualpeerlist:"0.pool.ntp.org,1.pool.ntp.org,2.pool.ntp.org,3.pool.ntp.org" /syncfromflags:manual /reliable:NO /update
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" (
    rem The peer list was not saved, so leave the running service as it is.
    echo ERROR: Could not configure the time servers. Exit code %RC%.
    echo The service was left running.
    timeout /t 5 /nobreak >nul 2>&1
    set /a MENU_VISITS+=1
    call :menu_visits_left
    if errorlevel 1 goto :menu_limit
    goto :MAIN_MENU
)
echo Restarting Windows Time so the new peers are loaded...
net stop w32time
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" if not "%RC%"=="2" echo WARNING: Could not stop Windows Time. Exit code %RC%.
net start w32time
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" if not "%RC%"=="2" (
    rem The new peers are saved, but Windows Time did not start again.
    echo ERROR: Could not start Windows Time after configuring it. Exit code %RC%.
    timeout /t 5 /nobreak >nul 2>&1
    set /a MENU_VISITS+=1
    call :menu_visits_left
    if errorlevel 1 goto :menu_limit
    goto :MAIN_MENU
)
w32tm /resync /rediscover
if errorlevel 1 (
    echo WARNING: The peers were saved, but synchronization failed. Error code %ERRORLEVEL%.
) else (
    echo SUCCESS: Time servers configured and synchronized.
)
timeout /t 5 /nobreak >nul 2>&1
set /a MENU_VISITS+=1
call :menu_visits_left
if errorlevel 1 goto :menu_limit
goto :MAIN_MENU

:menu_limit
echo Stopped after too many menu repeats.
goto :EXIT

:EXIT
echo Thank you for using Windows Time Service Repair.
call :pause_end
exit /b 0

rem Subroutine :menu_visits_left. Returns 1 when the menu has been repeated too many times.
:menu_visits_left
if %MENU_VISITS% GTR %MENU_VISIT_LIMIT% exit /b 1
exit /b 0

rem Subroutine :pause_end.
:pause_end
timeout /t 10 /nobreak >nul 2>&1
if errorlevel 1 ping -n 11 127.0.0.1 >nul
exit /b 0
