@echo off
rem Purpose: report disabled accounts and missing profile folders.
setlocal EnableExtensions DisableDelayedExpansion
set "ERRORLEVEL="
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
cd /d "%SystemRoot%\System32" || exit /b 1
if defined WINDOWSRESCUE_EXTRACT goto :extract
"%SystemRoot%\System32\fltmc.exe" >nul 2>&1
if not errorlevel 1 goto :admin_ok
"%SystemRoot%\System32\net.exe" session >nul 2>&1
if not errorlevel 1 goto :admin_ok
echo ERROR: Administrator privileges required.
exit /b 1

:admin_ok
rem Never execute an elevated helper from %TEMP%.
set "WR_BASE=%SystemRoot%\Logs"

:stage
set "WR_DIR=%WR_BASE%\WindowsRescue_stage_%RANDOM%_%RANDOM%"
md "%WR_DIR%" || exit /b 1
set "WR_PS1=%WR_DIR%\run.ps1"
call :write_ps1
if errorlevel 1 goto :failed_write
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File "%WR_PS1%"
set "RC=%ERRORLEVEL%"
goto :cleanup

:failed_write
set "RC=1"

:cleanup
if exist "%WR_PS1%" del /f /q "%WR_PS1%"
rd "%WR_DIR%" || exit /b 1
exit /b %RC%

:extract
rem The extraction gate requires this caller-supplied path.
rem LINT:IGNORE E006
set "WR_PS1=%WINDOWSRESCUE_EXTRACT%"
goto :write_ps1

rem Write the embedded PowerShell script to WR_PS1 and return its write status.
:write_ps1
(
echo(# Report local account and profile problems. The only change this script makes
echo(# is starting the User Profile service when it is stopped.
echo($ErrorActionPreference = 'Stop'
echo(
echo(function Start-RescueLog {
echo(    $dir = Join-Path $env:SystemRoot 'Logs\WindowsRescue\UserAccounts'
echo(    if ^(-not ^(Test-Path -LiteralPath $dir^)^) {
echo(        New-Item -ItemType Directory -Path $dir -Force ^| Out-Null
echo(    }
echo(    $acl = New-Object System.Security.AccessControl.DirectorySecurity
echo(    $acl.SetAccessRuleProtection^($true, $false^)
echo(    $inherit = [System.Security.AccessControl.InheritanceFlags]'ContainerInherit,ObjectInherit'
echo(    $none = [System.Security.AccessControl.PropagationFlags]::None
echo(    $allow = [System.Security.AccessControl.AccessControlType]::Allow
echo(    $rights = [System.Security.AccessControl.FileSystemRights]::FullControl
echo(    foreach ^($sid in @^('S-1-5-18', 'S-1-5-32-544'^)^) {
echo(        $id = New-Object System.Security.Principal.SecurityIdentifier $sid
echo(        $rule = New-Object System.Security.AccessControl.FileSystemAccessRule^($id, $rights, $inherit, $none, $allow^)
echo(        $acl.AddAccessRule^($rule^)
echo(    }
rem LINT:IGNORE S003
echo(    Set-Acl -LiteralPath $dir -AclObject $acl -ErrorAction Stop
echo(    $script:RescueLog = Join-Path $dir ^('user_accounts_{0}.log' -f ^(Get-Date -Format 'yyyyMMdd_HHmmss'^)^)
echo(}
echo(
echo(function Write-RescueLog {
echo(    param^(
echo(        [Parameter^(Mandatory^)][string]$Level,
echo(        [Parameter^(Mandatory^)][string]$Message
echo(    ^)
echo(    $line = '{0} [{1}] {2}' -f ^(Get-Date -Format 'yyyy-MM-dd HH:mm:ss'^), $Level, $Message
echo(    Write-Host $line
echo(    if ^($script:RescueLog^) {
echo(        Add-Content -LiteralPath $script:RescueLog -Value $line -Encoding UTF8
echo(    }
echo(}
echo(
echo(function Invoke-AccountRepair {
echo(    Start-RescueLog
echo(    $failed = $false
echo(    Write-RescueLog -Level 'INFO' -Message 'User account check started. Disabled accounts are listed and left disabled. Profiles are not deleted.'
echo(
echo(    try {
echo(        $profileService = Get-Service -Name 'ProfSvc' -ErrorAction Stop
echo(        if ^($profileService.Status -eq 'Running'^) {
echo(            Write-RescueLog -Level 'OK' -Message 'User Profile service is running.'
echo(        }
echo(        elseif ^($profileService.Status -eq 'Stopped' -and $profileService.StartType -ne 'Disabled'^) {
echo(            Write-RescueLog -Level 'INFO' -Message 'User Profile service is stopped. Starting it.'
echo(            Start-Service -Name 'ProfSvc' -ErrorAction Stop
echo(            if ^(^(Get-Service -Name 'ProfSvc'^).Status -ne 'Running'^) {
echo(                throw 'User Profile service did not reach Running.'
echo(            }
echo(            Write-RescueLog -Level 'OK' -Message 'User Profile service started.'
echo(        }
echo(        else {
echo(            Write-RescueLog -Level 'WARN' -Message ^(^"User Profile service state {0}, startup {1}; left unchanged.^" -f $profileService.Status, $profileService.StartType^)
echo(        }
echo(    }
echo(    catch {
echo(        $failed = $true
echo(        Write-RescueLog -Level 'ERROR' -Message ^(^"User Profile service check failed: {0}^" -f $_.Exception.Message^)
echo(    }
echo(
echo(    try {
echo(        $users = @^(Get-LocalUser -ErrorAction Stop^)
echo(        $disabled = @^($users ^| Where-Object { -not $_.Enabled }^)
echo(        if ^($disabled.Count -eq 0^) {
echo(            Write-RescueLog -Level 'OK' -Message 'No disabled local accounts.'
echo(        }
echo(        else {
echo(            foreach ^($account in $disabled^) {
echo(                Write-RescueLog -Level 'INFO' -Message ^(^"Disabled account left unchanged: {0} ^({1}^)^" -f $account.Name, $account.SID.Value^)
echo(            }
echo(        }
echo(    }
echo(    catch {
echo(        $failed = $true
echo(        Write-RescueLog -Level 'ERROR' -Message ^(^"Could not list local accounts: {0}^" -f $_.Exception.Message^)
echo(    }
echo(
echo(    try {
echo(        $profiles = @^(Get-CimInstance -ClassName Win32_UserProfile -ErrorAction Stop^)
echo(        $missing = 0
echo(        foreach ^($userProfile in $profiles^) {
echo(            $path = [string]$userProfile.LocalPath
echo(            if ^([string]::IsNullOrWhiteSpace^($path^)^) {
echo(                $missing++
echo(                Write-RescueLog -Level 'WARN' -Message ^(^"Registered profile has no folder path: SID {0}.^" -f $userProfile.SID^)
echo(                continue
echo(            }
echo(            if ^(-not ^(Test-Path -LiteralPath $path -PathType Container^)^) {
echo(                $missing++
echo(                Write-RescueLog -Level 'INFO' -Message ^(^"Profile folder is missing and was not deleted: {0} SID {1}^" -f $path, $userProfile.SID^)
echo(            }
echo(        }
echo(        if ^($missing -eq 0^) {
echo(            Write-RescueLog -Level 'OK' -Message 'Every registered profile folder is present.'
echo(        }
echo(    }
echo(    catch {
echo(        $failed = $true
echo(        Write-RescueLog -Level 'ERROR' -Message ^(^"Could not read user profiles: {0}^" -f $_.Exception.Message^)
echo(    }
echo(
echo(    Write-RescueLog -Level 'INFO' -Message ^(^"Log: {0}^" -f $script:RescueLog^)
echo(    if ^($failed^) {
echo(        return 1
echo(    }
echo(    return 0
echo(}
echo(
echo(if ^($MyInvocation.InvocationName -ne '.'^) { exit ^(Invoke-AccountRepair^) }
) > "%WR_PS1%" || exit /b 1
exit /b 0
