@echo off
setlocal EnableExtensions DisableDelayedExpansion
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
cd /d "%SystemRoot%\System32" >nul 2>&1
if errorlevel 1 (
    echo ERROR: Could not change to %SystemRoot%\System32.
    exit /b 1
)

if defined WINDOWSRESCUE_EXTRACT goto :admin_ok
fltmc >nul 2>&1
if not errorlevel 1 goto :admin_ok
net session >nul 2>&1
if not errorlevel 1 goto :admin_ok
echo This script requires administrator privileges.
echo Right-click it and select "Run as administrator".
call :pause_end
exit /b 1
:admin_ok


if defined WINDOWSRESCUE_EXTRACT (
    set "WR_PS1=%WINDOWSRESCUE_EXTRACT%"
) else (
    set "WR_PS1=%TEMP%\windowsrescue_user_accounts_%RANDOM%_%RANDOM%.ps1"
)
call :write_ps1
if errorlevel 1 exit /b 1
if defined WINDOWSRESCUE_EXTRACT exit /b 0

"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File "%WR_PS1%"
set "RC=%ERRORLEVEL%"
del /f /q "%WR_PS1%" >nul 2>&1
call :pause_end
exit /b %RC%

:write_ps1
setlocal DisableDelayedExpansion
(
echo(# Report local account and profile problems. The only change this script makes
echo(# is starting the User Profile service when it is stopped.
echo($ErrorActionPreference = 'Stop'
echo(
echo(function Start-RescueLog {
echo(    $dir = Join-Path $env:SystemRoot 'Logs\WindowsRescue'
echo(    if (-not (Test-Path -LiteralPath $dir^)^) {
echo(        New-Item -ItemType Directory -Path $dir -Force ^| Out-Null
echo(    }
echo(    $acl = New-Object System.Security.AccessControl.DirectorySecurity
echo(    $acl.SetAccessRuleProtection($true, $false^)
echo(    $inherit = [System.Security.AccessControl.InheritanceFlags]'ContainerInherit,ObjectInherit'
echo(    $none = [System.Security.AccessControl.PropagationFlags]::None
echo(    $allow = [System.Security.AccessControl.AccessControlType]::Allow
echo(    $rights = [System.Security.AccessControl.FileSystemRights]::FullControl
echo(    foreach ($sid in @('S-1-5-18', 'S-1-5-32-544'^)^) {
echo(        $id = New-Object System.Security.Principal.SecurityIdentifier $sid
echo(        $rule = New-Object System.Security.AccessControl.FileSystemAccessRule($id, $rights, $inherit, $none, $allow^)
echo(        $acl.AddAccessRule($rule^)
echo(    }
echo(    try {
echo(        Set-Acl -LiteralPath $dir -AclObject $acl
echo(    }
echo(    catch {
echo(        Write-Host (^"WARNING: Could not restrict the log folder: {0}^" -f $_.Exception.Message^)
echo(    }
echo(    $script:RescueLog = Join-Path $dir ('user_accounts_{0}.log' -f (Get-Date -Format 'yyyyMMdd_HHmmss'^)^)
echo(}
echo(
echo(function Write-RescueLog {
echo(    param(
echo(        [Parameter(Mandatory^)][string]$Level,
echo(        [Parameter(Mandatory^)][string]$Message
echo(    ^)
echo(    $line = '{0} [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'^), $Level, $Message
echo(    Write-Host $line
echo(    if ($script:RescueLog^) {
echo(        Add-Content -LiteralPath $script:RescueLog -Value $line -Encoding UTF8
echo(    }
echo(}
echo(
echo(Start-RescueLog
echo($failed = $false
echo(Write-RescueLog -Level 'INFO' -Message 'User account check started. Disabled accounts are listed and left disabled. Profiles are not deleted.'
echo(
echo(try {
echo(    $profileService = Get-Service -Name 'ProfSvc' -ErrorAction Stop
echo(    if ($profileService.Status -eq 'Running'^) {
echo(        Write-RescueLog -Level 'OK' -Message 'User Profile service is running.'
echo(    }
echo(    else {
echo(        Write-RescueLog -Level 'INFO' -Message 'User Profile service is stopped. Starting it.'
echo(        Start-Service -Name 'ProfSvc' -ErrorAction Stop
echo(        $profileService.Refresh(^)
echo(        if ((Get-Service -Name 'ProfSvc'^).Status -ne 'Running'^) {
echo(            throw 'User Profile service did not reach Running.'
echo(        }
echo(        Write-RescueLog -Level 'OK' -Message 'User Profile service started.'
echo(    }
echo(}
echo(catch {
echo(    $failed = $true
echo(    Write-RescueLog -Level 'ERROR' -Message (^"User Profile service check failed: {0}^" -f $_.Exception.Message^)
echo(}
echo(
echo(try {
echo(    $users = @(Get-LocalUser -ErrorAction Stop^)
echo(    $disabled = @($users ^| Where-Object { -not $_.Enabled }^)
echo(    if ($disabled.Count -eq 0^) {
echo(        Write-RescueLog -Level 'OK' -Message 'No disabled local accounts.'
echo(    }
echo(    else {
echo(        foreach ($account in $disabled^) {
echo(            Write-RescueLog -Level 'INFO' -Message (^"Disabled account left unchanged: {0} ({1}^)^" -f $account.Name, $account.SID.Value^)
echo(        }
echo(    }
echo(}
echo(catch {
echo(    $failed = $true
echo(    Write-RescueLog -Level 'ERROR' -Message (^"Could not list local accounts: {0}^" -f $_.Exception.Message^)
echo(}
echo(
echo(try {
echo(    $profiles = @(Get-CimInstance -ClassName Win32_UserProfile -ErrorAction Stop^)
echo(    $missing = 0
echo(    foreach ($userProfile in $profiles^) {
echo(        $path = [string]$userProfile.LocalPath
echo(        if ([string]::IsNullOrWhiteSpace($path^)^) {
echo(            continue
echo(        }
echo(        if (-not (Test-Path -LiteralPath $path^)^) {
echo(            $missing++
echo(            Write-RescueLog -Level 'INFO' -Message (^"Profile folder is missing and was not deleted: {0} SID {1}^" -f $path, $userProfile.SID^)
echo(        }
echo(    }
echo(    if ($missing -eq 0^) {
echo(        Write-RescueLog -Level 'OK' -Message 'Every registered profile folder is present.'
echo(    }
echo(}
echo(catch {
echo(    $failed = $true
echo(    Write-RescueLog -Level 'ERROR' -Message (^"Could not read user profiles: {0}^" -f $_.Exception.Message^)
echo(}
echo(
echo(Write-RescueLog -Level 'INFO' -Message (^"Log: {0}^" -f $script:RescueLog^)
echo(if ($failed^) {
echo(    exit 1
echo(}
echo(exit 0
) > "%WR_PS1%"
if not exist "%WR_PS1%" (
    echo ERROR: Could not write the helper script.
    endlocal
    exit /b 1
)
endlocal
exit /b 0

:pause_end
timeout /t 10 /nobreak >nul 2>&1
if errorlevel 1 ping -n 11 127.0.0.1 >nul
exit /b 0

