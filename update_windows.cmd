@echo off
rem Purpose: install Windows updates.

setlocal EnableExtensions DisableDelayedExpansion
set "ERRORLEVEL="
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
cd /d "%SystemRoot%\System32" || exit /b 1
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
set "WR_DIR=%SystemRoot%\Logs\WindowsRescue\wr_%RANDOM%_%RANDOM%"
md "%WR_DIR%" || exit /b 1
set "WR_PS1=%WR_DIR%\run.ps1"
call :write_ps1
if errorlevel 1 goto :failed_write
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -ExecutionPolicy RemoteSigned -File "%WR_PS1%"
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
echo(# Download and install Windows updates. Driver updates are excluded unless
echo(# WINDOWSRESCUE_INCLUDE_DRIVERS is 1.
echo($ErrorActionPreference = 'Stop'
echo(
echo(function Write-UpdateLog {
echo(    param^([string]$Message^)
echo(    Write-Host $Message
echo(}
echo(
echo(function Read-RestartKey {
echo(    if ^([Console]::IsInputRedirected -or -not [Environment]::UserInteractive^) {
echo(        throw 'No interactive console.'
echo(    }
echo(    if ^([Console]::KeyAvailable^) { return [Console]::ReadKey^($true^).Key }
echo(}
echo(
echo(function Show-RestartCountdown {
echo(    param^([int]$Seconds = 60^)
echo(    Write-Host ''
echo(    Write-Host ^('=' * 70^)
echo(    Write-Host 'RESTART REQUIRED - SAVE YOUR WORK NOW!'
echo(    Write-Host ^('=' * 70^)
echo(    Write-Host 'Updates have been installed and require a restart to complete.'
echo(    Write-Host ^"Press R within $Seconds seconds to restart now, or C to defer.^"
echo(    for ^($i = $Seconds; $i -gt 0; $i--^) {
echo(        Write-Host ^"`rWaiting for confirmation: $i seconds... ^" -NoNewline
echo(        try {
echo(            $key = Read-RestartKey
echo(            if ^($key -eq 'C'^) {
echo(                    Write-Host ''
echo(                    Write-Host 'Restart cancelled. Restart Windows when you can so the updates can finish.'
echo(                    return $false
echo(            }
echo(            if ^($key -eq 'R'^) { return $true }
echo(        }
echo(        catch {
echo(            Write-Host 'No cancellation input available. Restart manually.'
echo(            return $false
echo(        }
echo(        Start-Sleep -Seconds 1
echo(    }
echo(    Write-Host ''
echo(    Write-Host 'No confirmation. Restart manually.'
echo(    return $false
echo(}
echo(
echo(function Get-UpdateRecordKey {
echo(    param^($Record, [hashtable]$Ids^)
echo(    if ^($Record.Identity.UpdateID^) { return [string]$Record.Identity.UpdateID }
echo(    if ^($Record.UpdateID^) { return [string]$Record.UpdateID }
echo(    if ^(-not $Record.Title^) { throw 'Update record has neither ID nor title.' }
echo(    if ^($Ids.ContainsKey^($Record.Title^)^) {
echo(        if ^(-not $Ids[$Record.Title]^) { throw ^"Ambiguous update title: $^($Record.Title^)^" }
echo(        return $Ids[$Record.Title]
echo(    }
echo(    return ^('title:' + $Record.Title^)
echo(}
echo(
echo(function Assert-UpdateInstalled {
echo(    param^([array]$Updates, [array]$Results^)
echo(    # PSWindowsUpdate emits multiple records per update ^(accept, download, install^).
echo(    $installed = @{}
echo(    $seen = @{}
echo(    $ids = @{}
echo(    foreach ^($record in ^(@^($Updates^) + @^($Results^)^)^) {
echo(        $id = $record.Identity.UpdateID
echo(        if ^(-not $id^) { $id = $record.UpdateID }
echo(        if ^($id -and $record.Title^) {
echo(            if ^(-not $ids.ContainsKey^($record.Title^)^) { $ids[$record.Title] = [string]$id }
echo(            elseif ^($ids[$record.Title] -ne [string]$id^) { $ids[$record.Title] = $null }
echo(        }
echo(    }
echo(    foreach ^($result in $Results^) {
echo(        $key = Get-UpdateRecordKey -Record $result -Ids $ids
echo(        if ^(-not $key -or $result.Result -notin @^('Accepted', 'Downloaded', 'Installed'^)^) {
echo(            throw ^"Update not confirmed: $^($result.Title^) [$^($result.Result^)]^"
echo(        }
echo(        $seen[$key] = $true
echo(        if ^($result.Result -eq 'Installed'^) { $installed[$key] = 1 + [int]$installed[$key] }
echo(    }
echo(    foreach ^($key in $seen.Keys^) {
echo(        if ^(-not $installed[$key]^) { throw ^"Update never reached Installed: $key^" }
echo(    }
echo(    foreach ^($update in $Updates^) {
echo(        $key = Get-UpdateRecordKey -Record $update -Ids $ids
echo(        if ^(-not $key -or -not $installed[$key]^) { throw ^"Missing install confirmation: $^($update.Title^)^" }
echo(        $installed[$key]--
echo(    }
echo(}
echo(
echo(function Install-WindowsUpdateModule {
echo(    if ^(-not ^(Get-Module -ListAvailable -Name PSWindowsUpdate^)^) {
echo(        Write-UpdateLog 'Installing the NuGet package provider.'
echo(        Install-PackageProvider -Name NuGet -Force -Scope AllUsers -Confirm:$false ^| Out-Null
echo(        Install-Module -Name PSWindowsUpdate -Repository PSGallery -Force -AllowClobber -Scope AllUsers -Confirm:$false
echo(        Write-UpdateLog 'PSWindowsUpdate is installed.'
echo(    }
echo(    Import-Module PSWindowsUpdate -Force -ErrorAction Stop
echo(}
echo(
echo($logDir = Join-Path $env:SystemRoot 'Logs\WindowsRescue'
echo(if ^(-not ^(Test-Path -LiteralPath $logDir^)^) {
echo(    New-Item -ItemType Directory -Path $logDir -Force ^| Out-Null
echo(}
echo($logPath = Join-Path $logDir ^('windows_update_{0}.log' -f ^(Get-Date -Format 'yyyyMMdd_HHmmss'^)^)
echo(Start-Transcript -LiteralPath $logPath -Force ^| Out-Null
echo($includeDrivers = $env:WINDOWSRESCUE_INCLUDE_DRIVERS -eq '1'
echo($installAttempted = $false
echo($installStatus = @{ RestartRequired = $false }
echo(try {
echo(    Write-UpdateLog 'Windows Update starting.'
echo(    Install-WindowsUpdateModule
echo(    $search = @{ MicrosoftUpdate = $true }
echo(    if ^($includeDrivers^) {
echo(        Write-UpdateLog 'Driver updates are included.'
echo(    }
echo(    else {
echo(        $search['NotCategory'] = 'Drivers'
echo(        Write-UpdateLog 'Driver updates are excluded. Run update_windows.cmd /includedrivers to include them.'
echo(    }
echo(    $updates = @^(Get-WindowsUpdate @search^)
echo(    if ^($updates.Count -eq 0^) {
echo(        Write-UpdateLog 'No updates are available.'
echo(        if ^(^(Get-WURebootStatus -Silent^) -eq $true^) {
echo(            Write-UpdateLog 'Windows already requires a restart. Restart manually.'
rem LINT:IGNORE S019
echo(            exit 3010
echo(        }
echo(        exit 0
echo(    }
echo(    Write-UpdateLog ^(^"Found {0} update^(s^).^" -f $updates.Count^)
echo(    foreach ^($update in $updates^) {
echo(        Write-UpdateLog ^(^"  - {0}^" -f $update.Title^)
echo(    }
echo(    $installAttempted = $true
echo(    $installResult = @^(Get-WindowsUpdate @search -Install -AcceptAll -IgnoreReboot ^| ForEach-Object {
echo(        if ^($_.RebootRequired -eq $true^) { $installStatus.RestartRequired = $true }
echo(        $_
echo(    }^)
echo(    Assert-UpdateInstalled -Updates $updates -Results $installResult
echo(    $silentReboot = Get-WURebootStatus -Silent
echo(    if ^($silentReboot -eq $true^) {
echo(        $installStatus.RestartRequired = $true
echo(    }
echo(    if ^(-not $installStatus.RestartRequired^) {
echo(        Write-UpdateLog 'No restart is required.'
echo(        exit 0
echo(    }
echo(    if ^(Show-RestartCountdown -Seconds 60^) {
echo(        Restart-Computer
echo(    }
echo(    else { exit 3010 }
echo(    exit 0
echo(}
echo(catch {
echo(    Write-UpdateLog ^(^"ERROR: {0}^" -f $_.Exception.Message^)
echo(    if ^($installAttempted^) {
echo(        try { if ^(^(Get-WURebootStatus -Silent^) -eq $true^) { $installStatus.RestartRequired = $true } }
echo(        catch { Write-UpdateLog ^(^"Could not query restart status: {0}^" -f $_.Exception.Message^) }
echo(        if ^($installStatus.RestartRequired^) {
echo(            Write-UpdateLog 'Windows requires a restart despite the failed update. Restart manually.'
rem LINT:IGNORE S019
echo(            exit 3010
echo(        }
echo(    }
echo(    exit 1
echo(}
echo(finally {
echo(    try { Stop-Transcript ^| Out-Null }
echo(    catch { Write-Host ^(^"Could not close the transcript: {0}^" -f $_.Exception.Message^) }
echo(}
) > "%WR_PS1%"
if errorlevel 1 exit /b 1
if not exist "%WR_PS1%" exit /b 1
exit /b 0
