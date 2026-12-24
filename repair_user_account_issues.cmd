@echo off
rem Purpose: report disabled accounts and missing profile folders.
setlocal EnableExtensions DisableDelayedExpansion
set "ERRORLEVEL="
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
cd /d "%SystemRoot%\System32" || exit /b 1
set "WR_SELF=%~f0"
if defined WINDOWSRESCUE_EXTRACT goto :extract
"%SystemRoot%\System32\fltmc.exe" >nul 2>&1
if not errorlevel 1 goto :admin_ok
"%SystemRoot%\System32\net.exe" session >nul 2>&1
if not errorlevel 1 goto :admin_ok
echo ERROR: Administrator privileges required.
exit /b 1

:admin_ok
call :resolve_powershell
if errorlevel 1 exit /b 1
call :stage_payload
if errorlevel 1 exit /b 1
call :extract_payload
if errorlevel 1 goto :failed_write
"%PSEXE%" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File "%WR_PS1%"
set "RC=%ERRORLEVEL%"
goto :cleanup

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

:failed_write
set "RC=1"
goto :cleanup

:cleanup
if defined WR_PS1 if exist "%WR_PS1%" del /f /q "%WR_PS1%"
if defined WR_DIR if exist "%WR_DIR%" rd "%WR_DIR%" || exit /b 1
exit /b %RC%

rem The remaining lines are PowerShell, not batch.
rem LINT:IGNORE S010
:WR_PAYLOAD
# Report local account and profile problems. The only change this script makes
# is starting the User Profile service when it is stopped.
$ErrorActionPreference = 'Stop'

function Start-RescueLog {
    $dir = Join-Path $env:SystemRoot 'Logs\WindowsRescue\UserAccounts'
    if (-not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
    $acl = New-Object System.Security.AccessControl.DirectorySecurity
    $acl.SetAccessRuleProtection($true, $false)
    $inherit = [System.Security.AccessControl.InheritanceFlags]'ContainerInherit,ObjectInherit'
    $none = [System.Security.AccessControl.PropagationFlags]::None
    $allow = [System.Security.AccessControl.AccessControlType]::Allow
    $rights = [System.Security.AccessControl.FileSystemRights]::FullControl
    foreach ($sid in @('S-1-5-18', 'S-1-5-32-544')) {
        $id = New-Object System.Security.Principal.SecurityIdentifier $sid
        $rule = New-Object System.Security.AccessControl.FileSystemAccessRule($id, $rights, $inherit, $none, $allow)
        $acl.AddAccessRule($rule)
    }
    Set-Acl -LiteralPath $dir -AclObject $acl -ErrorAction Stop
    $script:RescueLog = Join-Path $dir ('user_accounts_{0}.log' -f (Get-Date -Format 'yyyyMMdd_HHmmss'))
}

function Write-RescueLog {
    param(
        [Parameter(Mandatory)][string]$Level,
        [Parameter(Mandatory)][string]$Message
    )
    $line = '{0} [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Level, $Message
    Write-Host $line
    if ($script:RescueLog) {
        Add-Content -LiteralPath $script:RescueLog -Value $line -Encoding UTF8
    }
}

function Invoke-AccountRepair {
    Start-RescueLog
    $failed = $false
    Write-RescueLog -Level 'INFO' -Message 'User account check started. Disabled accounts are listed and left disabled. Profiles are not deleted.'

    try {
        $profileService = Get-Service -Name 'ProfSvc' -ErrorAction Stop
        if ($profileService.Status -eq 'Running') {
            Write-RescueLog -Level 'OK' -Message 'User Profile service is running.'
        }
        elseif ($profileService.Status -eq 'Stopped' -and $profileService.StartType -ne 'Disabled') {
            Write-RescueLog -Level 'INFO' -Message 'User Profile service is stopped. Starting it.'
            Start-Service -Name 'ProfSvc' -ErrorAction Stop
            if ((Get-Service -Name 'ProfSvc').Status -ne 'Running') {
                throw 'User Profile service did not reach Running.'
            }
            Write-RescueLog -Level 'OK' -Message 'User Profile service started.'
        }
        else {
            Write-RescueLog -Level 'WARN' -Message ("User Profile service state {0}, startup {1}; left unchanged." -f $profileService.Status, $profileService.StartType)
        }
    }
    catch {
        $failed = $true
        Write-RescueLog -Level 'ERROR' -Message ("User Profile service check failed: {0}" -f $_.Exception.Message)
    }

    try {
        $users = @(Get-LocalUser -ErrorAction Stop)
        $disabled = @($users | Where-Object { -not $_.Enabled })
        if ($disabled.Count -eq 0) {
            Write-RescueLog -Level 'OK' -Message 'No disabled local accounts.'
        }
        else {
            foreach ($account in $disabled) {
                Write-RescueLog -Level 'INFO' -Message ("Disabled account left unchanged: {0} ({1})" -f $account.Name, $account.SID.Value)
            }
        }
    }
    catch {
        $failed = $true
        Write-RescueLog -Level 'ERROR' -Message ("Could not list local accounts: {0}" -f $_.Exception.Message)
    }

    try {
        $profiles = @(Get-CimInstance -ClassName Win32_UserProfile -ErrorAction Stop)
        $missing = 0
        foreach ($userProfile in $profiles) {
            $path = [string]$userProfile.LocalPath
            if ([string]::IsNullOrWhiteSpace($path)) {
                $missing++
                Write-RescueLog -Level 'WARN' -Message ("Registered profile has no folder path: SID {0}." -f $userProfile.SID)
                continue
            }
            if (-not (Test-Path -LiteralPath $path -PathType Container)) {
                $missing++
                Write-RescueLog -Level 'INFO' -Message ("Profile folder is missing and was not deleted: {0} SID {1}" -f $path, $userProfile.SID)
            }
        }
        if ($missing -eq 0) {
            Write-RescueLog -Level 'OK' -Message 'Every registered profile folder is present.'
        }
    }
    catch {
        $failed = $true
        Write-RescueLog -Level 'ERROR' -Message ("Could not read user profiles: {0}" -f $_.Exception.Message)
    }

    Write-RescueLog -Level 'INFO' -Message ("Log: {0}" -f $script:RescueLog)
    if ($failed) {
        return 1
    }
    return 0
}

if ($MyInvocation.InvocationName -ne '.') { exit (Invoke-AccountRepair) }
