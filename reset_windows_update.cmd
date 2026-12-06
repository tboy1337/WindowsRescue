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
    set "WR_PS1=%TEMP%\windowsrescue_update_reset_%RANDOM%_%RANDOM%.ps1"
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
echo(# Rename the Windows Update download folders instead of deleting them, and put
echo(# them back if a required service cannot be started. A service that is already
echo(# stopped is not an error.
echo($ErrorActionPreference = 'Stop'
echo(
echo(function Write-RescueLog {
echo(    param([string]$Level, [string]$Message^)
echo(    $line = '{0} [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'^), $Level, $Message
echo(    Write-Host $line
echo(    if ($script:RescueLog^) {
echo(        Add-Content -LiteralPath $script:RescueLog -Value $line -Encoding UTF8
echo(    }
echo(}
echo(
echo(function Stop-IfRunning {
echo(    param([Parameter(Mandatory^)][string]$Name^)
echo(    $service = Get-Service -Name $Name -ErrorAction SilentlyContinue
echo(    if (-not $service^) {
echo(        Write-RescueLog -Level 'INFO' -Message ^"Service $Name is not installed.^"
echo(        return
echo(    }
echo(    if ($service.Status -eq 'Stopped'^) {
echo(        Write-RescueLog -Level 'INFO' -Message ^"Service $Name is already stopped.^"
echo(        return
echo(    }
echo(    Stop-Service -Name $Name -Force -ErrorAction Stop
echo(    $service.Refresh(^)
echo(    if ((Get-Service -Name $Name^).Status -ne 'Stopped'^) {
echo(        throw ^"Service $Name did not stop.^"
echo(    }
echo(    Write-RescueLog -Level 'OK' -Message ^"Stopped $Name.^"
echo(}
echo(
echo(function Start-IfAllowed {
echo(    param([Parameter(Mandatory^)][string]$Name^)
echo(    $service = Get-Service -Name $Name -ErrorAction SilentlyContinue
echo(    if (-not $service^) {
echo(        return $true
echo(    }
echo(    if ($service.StartType -eq 'Disabled'^) {
echo(        Write-RescueLog -Level 'WARN' -Message ^"Service $Name is disabled, so it was not started.^"
echo(        return $true
echo(    }
echo(    if ($service.Status -eq 'Running'^) {
echo(        Write-RescueLog -Level 'OK' -Message ^"Service $Name is already running.^"
echo(        return $true
echo(    }
echo(    try {
echo(        Start-Service -Name $Name -ErrorAction Stop
echo(    }
echo(    catch {
echo(        Write-RescueLog -Level 'ERROR' -Message (^"Could not start {0}: {1}^" -f $Name, $_.Exception.Message^)
echo(        return $false
echo(    }
echo(    if ((Get-Service -Name $Name^).Status -ne 'Running'^) {
echo(        Write-RescueLog -Level 'ERROR' -Message ^"Service $Name did not reach Running.^"
echo(        return $false
echo(    }
echo(    Write-RescueLog -Level 'OK' -Message ^"Started $Name.^"
echo(    return $true
echo(}
echo(
echo(function Rename-UpdateFolder {
echo(    param([Parameter(Mandatory^)][string]$Path^)
echo(    if (-not (Test-Path -LiteralPath $Path^)^) {
echo(        Write-RescueLog -Level 'INFO' -Message ^"Folder is already absent: $Path^"
echo(        return $null
echo(    }
echo(    $stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
echo(    $leaf = Split-Path -Path $Path -Leaf
echo(    $destination = '{0}.old_{1}' -f $Path, $stamp
echo(    if (Test-Path -LiteralPath $destination^) {
echo(        throw ^"A backup folder already exists: $destination^"
echo(    }
echo(    Rename-Item -LiteralPath $Path -NewName ('{0}.old_{1}' -f $leaf, $stamp^) -ErrorAction Stop
echo(    Write-RescueLog -Level 'OK' -Message ^"Renamed $Path to $destination^"
echo(    return $destination
echo(}
echo(
echo(function Restore-UpdateFolder {
echo(    param([string]$Backup, [string]$Original^)
echo(    if (-not $Backup -or -not (Test-Path -LiteralPath $Backup^)^) {
echo(        return
echo(    }
echo(    if (Test-Path -LiteralPath $Original^) {
echo(        Write-RescueLog -Level 'WARN' -Message ^"Left the backup in place because $Original already exists: $Backup^"
echo(        return
echo(    }
echo(    Rename-Item -LiteralPath $Backup -NewName (Split-Path -Path $Original -Leaf^) -ErrorAction Stop
echo(    Write-RescueLog -Level 'OK' -Message ^"Restored $Original^"
echo(}
echo(
echo($dir = Join-Path $env:SystemRoot 'Logs\WindowsRescue'
echo(if (-not (Test-Path -LiteralPath $dir^)^) {
echo(    New-Item -ItemType Directory -Path $dir -Force ^| Out-Null
echo(}
echo($script:RescueLog = Join-Path $dir ('windowsupdate_reset_{0}.log' -f (Get-Date -Format 'yyyyMMdd_HHmmss'^)^)
echo(Write-RescueLog -Level 'INFO' -Message 'Windows Update reset started. Download folders are renamed, not deleted.'
echo(
echo(try {
echo(    $jobs = @(Get-BitsTransfer -AllUsers -ErrorAction SilentlyContinue^)
echo(    foreach ($job in $jobs^) {
echo(        Remove-BitsTransfer -BitsJob $job -Confirm:$false -ErrorAction SilentlyContinue
echo(    }
echo(    Write-RescueLog -Level 'INFO' -Message (^"BITS jobs removed: {0}^" -f $jobs.Count^)
echo(}
echo(catch {
echo(    Write-RescueLog -Level 'WARN' -Message (^"BITS job cleanup failed: {0}^" -f $_.Exception.Message^)
echo(}
echo(
echo($services = @('wuauserv', 'bits', 'cryptsvc', 'msiserver'^)
echo(try {
echo(    foreach ($serviceName in $services^) {
echo(        Stop-IfRunning -Name $serviceName
echo(    }
echo(}
echo(catch {
echo(    Write-RescueLog -Level 'ERROR' -Message (^"A service could not be stopped, so no folders were renamed: {0}^" -f $_.Exception.Message^)
echo(    foreach ($serviceName in $services^) {
echo(        [void](Start-IfAllowed -Name $serviceName^)
echo(    }
echo(    exit 1
echo(}
echo(
echo($queue = Join-Path $env:ALLUSERSPROFILE 'Microsoft\Network\Downloader'
echo(if (Test-Path -LiteralPath $queue^) {
echo(    Get-ChildItem -LiteralPath $queue -Filter 'qmgr*.dat' -Force -ErrorAction SilentlyContinue ^| ForEach-Object {
echo(        try {
echo(            Remove-Item -LiteralPath $_.FullName -Force -ErrorAction Stop
echo(            Write-RescueLog -Level 'OK' -Message (^"Removed {0}^" -f $_.FullName^)
echo(        }
echo(        catch {
echo(            Write-RescueLog -Level 'WARN' -Message (^"Could not remove {0}: {1}^" -f $_.FullName, $_.Exception.Message^)
echo(        }
echo(    }
echo(}
echo(
echo($software = Join-Path $env:SystemRoot 'SoftwareDistribution'
echo($catalog = Join-Path $env:SystemRoot 'System32\catroot2'
echo($softwareBackup = $null
echo($catalogBackup = $null
echo(try {
echo(    $softwareBackup = Rename-UpdateFolder -Path $software
echo(    $catalogBackup = Rename-UpdateFolder -Path $catalog
echo(}
echo(catch {
echo(    Write-RescueLog -Level 'ERROR' -Message (^"Rename failed: {0}^" -f $_.Exception.Message^)
echo(    Restore-UpdateFolder -Backup $catalogBackup -Original $catalog
echo(    Restore-UpdateFolder -Backup $softwareBackup -Original $software
echo(    foreach ($serviceName in $services^) {
echo(        [void](Start-IfAllowed -Name $serviceName^)
echo(    }
echo(    exit 1
echo(}
echo(
echo($startFailed = $false
echo(foreach ($serviceName in @('cryptsvc', 'bits', 'wuauserv', 'msiserver'^)^) {
echo(    if (-not (Start-IfAllowed -Name $serviceName^)^) {
echo(        $startFailed = $true
echo(    }
echo(}
echo(if ($startFailed^) {
echo(    Write-RescueLog -Level 'ERROR' -Message 'A required service did not start. Restoring the renamed folders.'
echo(    foreach ($serviceName in $services^) {
echo(        try {
echo(            Stop-IfRunning -Name $serviceName
echo(        }
echo(        catch {
echo(            Write-RescueLog -Level 'WARN' -Message (^"Could not stop {0} before restoring the update folders: {1}^" -f $serviceName, $_.Exception.Message^)
echo(        }
echo(    }
echo(    Restore-UpdateFolder -Backup $catalogBackup -Original $catalog
echo(    Restore-UpdateFolder -Backup $softwareBackup -Original $software
echo(    foreach ($serviceName in @('cryptsvc', 'bits', 'wuauserv', 'msiserver'^)^) {
echo(        [void](Start-IfAllowed -Name $serviceName^)
echo(    }
echo(    exit 1
echo(}
echo(
echo(Write-RescueLog -Level 'OK' -Message 'Windows Update components were reset. Restart Windows before the next update check.'
echo(Write-RescueLog -Level 'INFO' -Message (^"Log: {0}^" -f $script:RescueLog^)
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

