@echo off
rem Purpose: restore the default Windows Firewall policy.

setlocal EnableExtensions DisableDelayedExpansion
set "ERRORLEVEL="
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
cd /d "%SystemRoot%\System32" >nul 2>&1
if errorlevel 1 (
    echo ERROR: Could not change to %SystemRoot%\System32.
    exit /b 1
)
"%SystemRoot%\System32\fltmc.exe" >nul 2>&1
if not errorlevel 1 goto :admin_ok
"%SystemRoot%\System32\net.exe" session >nul 2>&1
if not errorlevel 1 goto :admin_ok
echo This script requires administrator privileges.
echo Right-click it and select "Run as administrator".
call :pause_end
exit /b 1

:admin_ok
echo This restores the default Windows Firewall policy and rules.
echo Custom firewall rules will be removed. The reset already restores the default DNS and DHCP rules.
"%SystemRoot%\System32\choice.exe" /C YN /M "Reset Windows Firewall now"
set "WR_CHOICE=%ERRORLEVEL%"
if "%WR_CHOICE%"=="2" (
    echo Reset cancelled.
    call :pause_end
    exit /b 0
)
if not "%WR_CHOICE%"=="1" (
    echo ERROR: No affirmative response. Reset not started.
    exit /b 1
)
echo Resetting the firewall...
"%SystemRoot%\System32\netsh.exe" advfirewall reset
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" (
    echo ERROR: netsh advfirewall reset failed with exit code %RC%.
    call :pause_end
    exit /b %RC%
)
echo Turning on every firewall profile...
"%SystemRoot%\System32\netsh.exe" advfirewall set allprofiles state on
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" (
    echo ERROR: The firewall was reset, but a profile could not be turned on. Exit code %RC%.
    call :pause_end
    exit /b %RC%
)
echo Default local rules restored and all local profiles set on. Group Policy may override local settings.
call :pause_end
exit /b 0

rem Subroutine :pause_end.
:pause_end
"%SystemRoot%\System32\timeout.exe" /t 10 /nobreak >nul 2>&1
if errorlevel 1 "%SystemRoot%\System32\ping.exe" -n 11 127.0.0.1 >nul
exit /b 0
