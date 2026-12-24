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
set "WR_SELF=%~f0"
if defined WINDOWSRESCUE_EXTRACT goto :extract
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
call :resolve_powershell
if errorlevel 1 (
    echo ERROR: Could not repair TCP/IP reset permissions.
    call :pause_end
    exit /b 1
)
call :stage_payload
if errorlevel 1 (
    echo ERROR: Could not repair TCP/IP reset permissions.
    call :pause_end
    exit /b 1
)
call :extract_payload
rem Extraction failure must not leave a staged payload behind.
if errorlevel 1 (
    echo ERROR: Could not repair TCP/IP reset permissions.
    if defined WR_PS1 if exist "%WR_PS1%" del /f /q "%WR_PS1%"
    if defined WR_DIR if exist "%WR_DIR%" rd "%WR_DIR%"
    call :pause_end
    exit /b 1
)
"%PSEXE%" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File "%WR_PS1%"
set "WR_ACL=%ERRORLEVEL%"
if defined WR_PS1 if exist "%WR_PS1%" del /f /q "%WR_PS1%"
if defined WR_DIR if exist "%WR_DIR%" rd "%WR_DIR%"
if not "%WR_ACL%"=="0" (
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

rem Honor WINDOWSRESCUE_EXTRACT without running the payload.
:extract
rem The extraction gate requires this caller-supplied path.
rem LINT:IGNORE E006
set "WR_PS1=%WINDOWSRESCUE_EXTRACT%"
set "WR_DIR="
call :resolve_powershell
if errorlevel 1 exit /b 1
call :extract_payload
exit /b %ERRORLEVEL%


rem Resolve 64-bit Windows PowerShell, including Sysnative on WoW64.
:resolve_powershell
set "PSEXE=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if defined PROCESSOR_ARCHITEW6432 set "PSEXE=%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe"
if exist "%PSEXE%" exit /b 0
echo ERROR: Windows PowerShell was not found.
exit /b 1

rem Create a unique staging directory for the extracted payload.
:stage_payload
set "WR_DIR="
set "WR_STAGE_ROOT=%LOCALAPPDATA%\WindowsRescue"
"%SystemRoot%\System32\fltmc.exe" >nul 2>&1
if not errorlevel 1 set "WR_STAGE_ROOT=%SystemRoot%\Logs"
if /i "%WR_STAGE_ROOT%"=="%SystemRoot%\Logs" goto :stage_pick_dir
"%SystemRoot%\System32\net.exe" session >nul 2>&1
if not errorlevel 1 set "WR_STAGE_ROOT=%SystemRoot%\Logs"

:stage_pick_dir
if /i "%WR_STAGE_ROOT%"=="%SystemRoot%\Logs" goto :stage_elevated
if not exist "%WR_STAGE_ROOT%" md "%WR_STAGE_ROOT%"
if exist "%WR_STAGE_ROOT%" goto :stage_user
echo ERROR: Could not create a writable staging directory.
exit /b 1

:stage_user
set "WR_DIR=%WR_STAGE_ROOT%\stage_%RANDOM%_%RANDOM%"
goto :stage_make

:stage_elevated
set "WR_DIR=%WR_STAGE_ROOT%\WindowsRescue_stage_%RANDOM%_%RANDOM%"

:stage_make
md "%WR_DIR%"
if not errorlevel 1 goto :stage_ready
echo ERROR: Could not create a writable staging directory.
exit /b 1

:stage_ready
set "WR_PS1=%WR_DIR%\run.ps1"
exit /b 0


rem Extract the marked payload into WR_PS1 with CreateNew.
:extract_payload
set "WR_SELF=%~f0"
"%PSEXE%" -NoLogo -NoProfile -NonInteractive -Command "$ErrorActionPreference = 'Stop'; $self = $env:WR_SELF; if ([string]::IsNullOrWhiteSpace($self) -or -not [IO.File]::Exists($self)) { throw 'The launcher path is missing.' }; $bytes = [IO.File]::ReadAllBytes($self); for ($i = 0; $i -lt $bytes.Length; $i++) { if ($bytes[$i] -eq 10 -and ($i -eq 0 -or $bytes[$i - 1] -ne 13)) { throw 'The launcher must use CRLF line endings.' } }; $marker = [Text.Encoding]::ASCII.GetBytes([string]([char]13 + [char]10 + ':WR_PAYLOAD' + [char]13 + [char]10)); $offset = -1; for ($i = 0; $i -le ($bytes.Length - $marker.Length); $i++) { $ok = $true; for ($j = 0; $j -lt $marker.Length; $j++) { if ($bytes[$i + $j] -ne $marker[$j]) { $ok = $false; break } }; if ($ok) { $offset = $i } }; if ($offset -lt 0) { throw 'Invalid embedded payload' }; $dest = $env:WR_PS1; if (-not [string]::IsNullOrWhiteSpace($env:WINDOWSRESCUE_EXTRACT)) { $dest = $env:WINDOWSRESCUE_EXTRACT }; if ([string]::IsNullOrWhiteSpace($dest)) { throw 'The payload destination is missing.' }; if ([string]::IsNullOrWhiteSpace($env:WINDOWSRESCUE_EXTRACT) -and -not [string]::IsNullOrWhiteSpace($env:WR_DIR)) { $acl = New-Object System.Security.AccessControl.DirectorySecurity; $acl.SetAccessRuleProtection($true, $false); $inherit = [System.Security.AccessControl.InheritanceFlags]'ContainerInherit,ObjectInherit'; $none = [System.Security.AccessControl.PropagationFlags]::None; $allow = [System.Security.AccessControl.AccessControlType]::Allow; $rights = [System.Security.AccessControl.FileSystemRights]::FullControl; $identity = [Security.Principal.WindowsIdentity]::GetCurrent(); $principal = New-Object Security.Principal.WindowsPrincipal $identity; $ids = @($identity.User.Value); $owner = $identity.User.Value; if ($principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { $ids = @('S-1-5-18', 'S-1-5-32-544'); $owner = 'S-1-5-32-544' }; foreach ($sid in $ids) { $id = New-Object System.Security.Principal.SecurityIdentifier $sid; $acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule($id, $rights, $inherit, $none, $allow))) }; $acl.SetOwner((New-Object System.Security.Principal.SecurityIdentifier $owner)); Set-Acl -LiteralPath $env:WR_DIR -AclObject $acl }; $start = $offset + $marker.Length; $stream = [IO.File]::Open($dest, 'CreateNew', 'Write', 'None'); try { $stream.Write($bytes, $start, $bytes.Length - $start) } finally { $stream.Dispose() }; exit 0"
if errorlevel 1 exit /b 1
if not exist "%WR_PS1%" exit /b 1
exit /b 0

rem The remaining lines are PowerShell, not batch.
rem LINT:IGNORE S010
:WR_PAYLOAD
# Repair Network Store Interface permissions so a TCP/IP reset can finish.
$ErrorActionPreference = 'Stop'

function Repair-NsiResetAcl {
    [CmdletBinding()]
    param()

    if ($ExecutionContext.SessionState.LanguageMode -ne 'FullLanguage') {
        throw ('PowerShell is running in {0} mode; this repair needs FullLanguage.' -f $ExecutionContext.SessionState.LanguageMode)
    }

    $keys = @(
        'SYSTEM\CurrentControlSet\Control\Nsi\{eb004a00-9b1a-11d4-9123-0050047759bc}\4',
        'SYSTEM\CurrentControlSet\Control\Nsi\{eb004a00-9b1a-11d4-9123-0050047759bc}\26',
        'SYSTEM\CurrentControlSet\Control\Nsi\{eb004a01-9b1a-11d4-9123-0050047759bc}\4',
        'SYSTEM\CurrentControlSet\Control\Nsi\{eb004a01-9b1a-11d4-9123-0050047759bc}\25',
        'SYSTEM\CurrentControlSet\Control\Nsi\{eb004a01-9b1a-11d4-9123-0050047759bc}\26',
        'SYSTEM\CurrentControlSet\Control\Nsi\{eb004a1c-9b1a-11d4-9123-0050047759bc}\0'
    )
    foreach ($sub in $keys) {
        $rk = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($sub, $true)
        if ($null -eq $rk) {
            Write-Host ('NSI key missing: {0}' -f $sub)
            continue
        }
        try {
            Write-Host ('Granting Administrators and SYSTEM FullControl on {0}' -f $sub)
            $acl = $rk.GetAccessControl()
            foreach ($identity in @('BUILTIN\Administrators', 'NT AUTHORITY\SYSTEM')) {
                $rule = New-Object System.Security.AccessControl.RegistryAccessRule(
                    $identity,
                    [System.Security.AccessControl.RegistryRights]::FullControl,
                    [System.Security.AccessControl.InheritanceFlags]::ContainerInherit,
                    [System.Security.AccessControl.PropagationFlags]::None,
                    [System.Security.AccessControl.AccessControlType]::Allow)
                $acl.SetAccessRule($rule)
            }
            $rk.SetAccessControl($acl)
        }
        finally {
            $rk.Close()
        }
    }
}

if ($MyInvocation.InvocationName -ne '.') {
    Repair-NsiResetAcl
    exit 0
}
