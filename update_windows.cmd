@echo off
rem Purpose: install Windows updates.

setlocal EnableExtensions DisableDelayedExpansion
set "ERRORLEVEL="
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
cd /d "%SystemRoot%\System32" || exit /b 1
set "WR_SELF=%~f0"
if defined WINDOWSRESCUE_EXTRACT goto :extract

set "SCRIPT_PATH=%~f0"
set "SCRIPT_ARGS="
set "WINDOWSRESCUE_INCLUDE_DRIVERS=0"
set "HELP_SWITCH=/?"
if not "%~2"=="" goto :invalid
if not "%2"=="" goto :invalid
if "%~1"=="" goto :empty_first
if /I "%~1"=="%HELP_SWITCH%" goto :help
if /I "%~1"=="/help" goto :help
if /I not "%~1"=="/includedrivers" goto :invalid
set "SCRIPT_ARGS=/includedrivers"
set "WINDOWSRESCUE_INCLUDE_DRIVERS=1"
goto :check_admin

:empty_first
if not "%1"=="" goto :invalid

:check_admin
fltmc >nul 2>&1
if not errorlevel 1 goto :run
net session >nul 2>&1
if not errorlevel 1 goto :run
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive -Command "try { if ($env:SCRIPT_ARGS -and $env:SCRIPT_ARGS -ne '/includedrivers') { throw 'Unsupported elevation argument.' }; if ($env:SCRIPT_PATH.Contains([char]37)) { throw 'Run this script from an elevated prompt if its path contains a percent sign.' }; $a = '/d /v:off /s /c \"\"{0}\" {1}\"' -f $env:SCRIPT_PATH, $env:SCRIPT_ARGS; $child = Start-Process -FilePath (Join-Path ([Environment]::SystemDirectory) 'cmd.exe') -Verb RunAs -ArgumentList $a -Wait -PassThru -ErrorAction Stop; if ($null -eq $child.ExitCode) { throw 'No elevated exit status.' }; exit $child.ExitCode } catch { $cause = $_.Exception.GetBaseException(); Write-Output $cause.Message; if ($cause -is [ComponentModel.Win32Exception] -and $cause.NativeErrorCode) { exit $cause.NativeErrorCode }; exit 1 }"
exit /b %ERRORLEVEL%

:invalid
echo ERROR: Unsupported argument.
exit /b 1

:help
echo Usage: update_windows.cmd [/includedrivers]
exit /b 0

:run
call :resolve_powershell
if errorlevel 1 exit /b 1
call :stage_payload
if errorlevel 1 exit /b 1
call :extract_payload
if errorlevel 1 goto :failed_write
"%PSEXE%" -NoLogo -NoProfile -ExecutionPolicy RemoteSigned -File "%WR_PS1%"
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
# Download and install Windows updates. Driver updates are excluded unless
# WINDOWSRESCUE_INCLUDE_DRIVERS is 1.
$ErrorActionPreference = 'Stop'

function Write-UpdateLog {
    param([string]$Message)
    Write-Host $Message
}

function Read-RestartKey {
    if ([Console]::IsInputRedirected -or -not [Environment]::UserInteractive) {
        throw 'No interactive console.'
    }
    if ([Console]::KeyAvailable) { return [Console]::ReadKey($true).Key }
}

function Show-RestartCountdown {
    param([int]$Seconds = 60)
    Write-Host ''
    Write-Host ('=' * 70)
    Write-Host 'RESTART REQUIRED - SAVE YOUR WORK NOW!'
    Write-Host ('=' * 70)
    Write-Host 'Updates have been installed and require a restart to complete.'
    Write-Host "Press R within $Seconds seconds to restart now, or C to defer."
    for ($i = $Seconds; $i -gt 0; $i--) {
        Write-Host "`rWaiting for confirmation: $i seconds... " -NoNewline
        try {
            $key = Read-RestartKey
            if ($key -eq 'C') {
                    Write-Host ''
                    Write-Host 'Restart cancelled. Restart Windows when you can so the updates can finish.'
                    return $false
            }
            if ($key -eq 'R') { return $true }
        }
        catch {
            Write-Host 'No cancellation input available. Restart manually.'
            return $false
        }
        Start-Sleep -Seconds 1
    }
    Write-Host ''
    Write-Host 'No confirmation. Restart manually.'
    return $false
}

function Get-UpdateRecordKey {
    param($Record, [hashtable]$Ids)
    if ($Record.Identity.UpdateID) { return [string]$Record.Identity.UpdateID }
    if ($Record.UpdateID) { return [string]$Record.UpdateID }
    if (-not $Record.Title) { throw 'Update record has neither ID nor title.' }
    if ($Ids.ContainsKey($Record.Title)) {
        if (-not $Ids[$Record.Title]) { throw "Ambiguous update title: $($Record.Title)" }
        return $Ids[$Record.Title]
    }
    return ('title:' + $Record.Title)
}

function Assert-UpdateInstalled {
    param([array]$Updates, [array]$Results)
    # PSWindowsUpdate emits multiple records per update (accept, download, install).
    $installed = @{}
    $seen = @{}
    $ids = @{}
    foreach ($record in (@($Updates) + @($Results))) {
        $id = $record.Identity.UpdateID
        if (-not $id) { $id = $record.UpdateID }
        if ($id -and $record.Title) {
            if (-not $ids.ContainsKey($record.Title)) { $ids[$record.Title] = [string]$id }
            elseif ($ids[$record.Title] -ne [string]$id) { $ids[$record.Title] = $null }
        }
    }
    foreach ($result in $Results) {
        $key = Get-UpdateRecordKey -Record $result -Ids $ids
        if (-not $key -or $result.Result -notin @('Accepted', 'Downloaded', 'Installed')) {
            throw "Update not confirmed: $($result.Title) [$($result.Result)]"
        }
        $seen[$key] = $true
        if ($result.Result -eq 'Installed') { $installed[$key] = 1 + [int]$installed[$key] }
    }
    foreach ($key in $seen.Keys) {
        if (-not $installed[$key]) { throw "Update never reached Installed: $key" }
    }
    foreach ($update in $Updates) {
        $key = Get-UpdateRecordKey -Record $update -Ids $ids
        if (-not $key -or -not $installed[$key]) { throw "Missing install confirmation: $($update.Title)" }
        $installed[$key]--
    }
}

function Install-WindowsUpdateModule {
    if (-not (Get-Module -ListAvailable -Name PSWindowsUpdate)) {
        Write-UpdateLog 'Installing the NuGet package provider.'
        Install-PackageProvider -Name NuGet -Force -Scope AllUsers -Confirm:$false | Out-Null
        Install-Module -Name PSWindowsUpdate -Repository PSGallery -Force -AllowClobber -Scope AllUsers -Confirm:$false
        Write-UpdateLog 'PSWindowsUpdate is installed.'
    }
    Import-Module PSWindowsUpdate -Force -ErrorAction Stop
}

$logDir = Join-Path $env:SystemRoot 'Logs\WindowsRescue'
if (-not (Test-Path -LiteralPath $logDir)) {
    New-Item -ItemType Directory -Path $logDir -Force | Out-Null
}
$logPath = Join-Path $logDir ('windows_update_{0}.log' -f (Get-Date -Format 'yyyyMMdd_HHmmss'))
Start-Transcript -LiteralPath $logPath -Force | Out-Null
$includeDrivers = $env:WINDOWSRESCUE_INCLUDE_DRIVERS -eq '1'
$installAttempted = $false
$installStatus = @{ RestartRequired = $false }
try {
    Write-UpdateLog 'Windows Update starting.'
    Install-WindowsUpdateModule
    $search = @{ MicrosoftUpdate = $true }
    if ($includeDrivers) {
        Write-UpdateLog 'Driver updates are included.'
    }
    else {
        $search['NotCategory'] = 'Drivers'
        Write-UpdateLog 'Driver updates are excluded. Run update_windows.cmd /includedrivers to include them.'
    }
    $updates = @(Get-WindowsUpdate @search)
    if ($updates.Count -eq 0) {
        Write-UpdateLog 'No updates are available.'
        if ((Get-WURebootStatus -Silent) -eq $true) {
            Write-UpdateLog 'Windows already requires a restart. Restart manually.'
            exit 3010
        }
        exit 0
    }
    Write-UpdateLog ("Found {0} update(s)." -f $updates.Count)
    foreach ($update in $updates) {
        Write-UpdateLog ("  - {0}" -f $update.Title)
    }
    $installAttempted = $true
    $installResult = @(Get-WindowsUpdate @search -Install -AcceptAll -IgnoreReboot | ForEach-Object {
        if ($_.RebootRequired -eq $true) { $installStatus.RestartRequired = $true }
        $_
    })
    Assert-UpdateInstalled -Updates $updates -Results $installResult
    $silentReboot = Get-WURebootStatus -Silent
    if ($silentReboot -eq $true) {
        $installStatus.RestartRequired = $true
    }
    if (-not $installStatus.RestartRequired) {
        Write-UpdateLog 'No restart is required.'
        exit 0
    }
    if (Show-RestartCountdown -Seconds 60) {
        Restart-Computer
    }
    else { exit 3010 }
    exit 0
}
catch {
    Write-UpdateLog ("ERROR: {0}" -f $_.Exception.Message)
    if ($installAttempted) {
        try { if ((Get-WURebootStatus -Silent) -eq $true) { $installStatus.RestartRequired = $true } }
        catch { Write-UpdateLog ("Could not query restart status: {0}" -f $_.Exception.Message) }
        if ($installStatus.RestartRequired) {
            Write-UpdateLog 'Windows requires a restart despite the failed update. Restart manually.'
            exit 3010
        }
    }
    exit 1
}
finally {
    try { Stop-Transcript | Out-Null }
    catch { Write-Host ("Could not close the transcript: {0}" -f $_.Exception.Message) }
}
