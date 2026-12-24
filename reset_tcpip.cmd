@echo off
rem Purpose: reset the TCP/IP stack after confirmation.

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
echo This resets the TCP/IP stack. Windows must be restarted before the reset is used.
"%SystemRoot%\System32\choice.exe" /C YN /M "Reset TCP/IP now"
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
call :run_tcpip_reset
if "%RESET_OK%"=="1" goto :reset_ok
echo TCP/IP reset did not complete. Repairing Network Store Interface permissions and retrying.
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive -Command "$ErrorActionPreference = 'Stop'; $keys = @('SYSTEM\CurrentControlSet\Control\Nsi\{eb004a00-9b1a-11d4-9123-0050047759bc}\4', 'SYSTEM\CurrentControlSet\Control\Nsi\{eb004a00-9b1a-11d4-9123-0050047759bc}\26', 'SYSTEM\CurrentControlSet\Control\Nsi\{eb004a01-9b1a-11d4-9123-0050047759bc}\4', 'SYSTEM\CurrentControlSet\Control\Nsi\{eb004a01-9b1a-11d4-9123-0050047759bc}\25', 'SYSTEM\CurrentControlSet\Control\Nsi\{eb004a01-9b1a-11d4-9123-0050047759bc}\26', 'SYSTEM\CurrentControlSet\Control\Nsi\{eb004a1c-9b1a-11d4-9123-0050047759bc}\0'); foreach ($sub in $keys) { $rk = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($sub, $true); if ($null -eq $rk) { Write-Host ('NSI key missing: {0}' -f $sub); continue }; try { Write-Host ('Granting Administrators and SYSTEM FullControl on {0}' -f $sub); $acl = $rk.GetAccessControl(); foreach ($identity in @('BUILTIN\Administrators', 'NT AUTHORITY\SYSTEM')) { $rule = New-Object System.Security.AccessControl.RegistryAccessRule($identity, [System.Security.AccessControl.RegistryRights]::FullControl, [System.Security.AccessControl.InheritanceFlags]::ContainerInherit, [System.Security.AccessControl.PropagationFlags]::None, [System.Security.AccessControl.AccessControlType]::Allow); $acl.SetAccessRule($rule) }; $rk.SetAccessControl($acl) } finally { $rk.Close() } }; exit 0"
if errorlevel 1 (
    echo ERROR: Could not repair TCP/IP reset permissions.
    call :pause_end
    exit /b 1
)
call :run_tcpip_reset
if not "%RESET_OK%"=="1" (
    echo ERROR: netsh int ip reset failed with exit code %RC%.
    call :pause_end
    exit /b 1
)

:reset_ok
echo.
echo The TCP/IP reset takes effect after you restart Windows.
call :pause_end
exit /b 0

rem Run netsh and treat a completed reset as success even when netsh returns 1.
:run_tcpip_reset
set "RESET_OK=0"
set "RC=1"
set "WR_RESET_OUT=%TEMP%\WindowsRescue-tcpip-reset.txt"
set "WR_TCPIP_LOGDIR=%SystemRoot%\Logs\WindowsRescue"
if not exist "%WR_TCPIP_LOGDIR%" mkdir "%WR_TCPIP_LOGDIR%" >nul 2>&1
set "WR_TCPIP_LOG=%WR_TCPIP_LOGDIR%\tcpip-resetlog.txt"
"%SystemRoot%\System32\netsh.exe" int ip reset "%WR_TCPIP_LOG%" >"%WR_RESET_OUT%" 2>&1
set "RC=%ERRORLEVEL%"
if exist "%WR_RESET_OUT%" type "%WR_RESET_OUT%"
if "%RC%"=="0" (
    set "RESET_OK=1"
    goto :cleanup_reset_out
)
if not exist "%WR_RESET_OUT%" goto :cleanup_reset_out
"%SystemRoot%\System32\findstr.exe" /C:"Restart the computer to complete this action." "%WR_RESET_OUT%" >nul
if errorlevel 1 goto :cleanup_reset_out
"%SystemRoot%\System32\findstr.exe" /I /C:"Access is denied" /C:"Failed" /C:"requires elevation" "%WR_RESET_OUT%" >nul
if not errorlevel 1 goto :cleanup_reset_out
set "RESET_OK=1"

:cleanup_reset_out
if exist "%WR_RESET_OUT%" del /f /q "%WR_RESET_OUT%" >nul 2>&1
exit /b 0

rem Subroutine :pause_end.
:pause_end
"%SystemRoot%\System32\timeout.exe" /t 10 /nobreak >nul 2>&1
if errorlevel 1 "%SystemRoot%\System32\ping.exe" -n 11 127.0.0.1 >nul
exit /b 0
