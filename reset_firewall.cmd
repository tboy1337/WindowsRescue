@echo off
rem Purpose: restore the default Windows Firewall policy.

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
echo This restores the default Windows Firewall policy and rules.
echo Custom firewall rules will be removed. The reset already restores the default DNS and DHCP rules.
"%SystemRoot%\System32\choice.exe" /C YN /M "Reset Windows Firewall now"
if errorlevel 2 (
    echo Reset cancelled.
    call :pause_end
    exit /b 0
)
echo Resetting the firewall...
netsh advfirewall reset
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" (
    echo ERROR: netsh advfirewall reset failed with exit code %RC%.
    call :pause_end
    exit /b %RC%
)
echo Turning on every firewall profile...
netsh advfirewall set allprofiles state on
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" (
    echo ERROR: The firewall was reset, but a profile could not be turned on. Exit code %RC%.
    call :pause_end
    exit /b %RC%
)
echo Firewall reset finished. Every profile is on and the default rules are restored.
call :pause_end
exit /b 0

rem Subroutine :pause_end.
:pause_end
timeout /t 10 /nobreak >nul 2>&1
if errorlevel 1 ping -n 11 127.0.0.1 >nul
exit /b 0
