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
    set "WR_PS1=%TEMP%\windowsrescue_drives_%RANDOM%_%RANDOM%.ps1"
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
echo(# Optimize every drive the way Windows Optimize Drives does. Boot optimization
echo(# runs only when the system disk is a hard disk.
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
echo(function Get-SystemMediaType {
echo(    $letter = $env:SystemDrive.TrimEnd(':'^)
echo(    $physical = @(Get-Partition -DriveLetter $letter -ErrorAction Stop ^| Get-Disk -ErrorAction Stop ^| Get-PhysicalDisk -ErrorAction Stop^)
echo(    if ($physical.Count -eq 0^) {
echo(        return 'Unknown'
echo(    }
echo(    return [string]$physical[0].MediaType
echo(}
echo(
echo(function Invoke-Defrag {
echo(    param([Parameter(Mandatory^)][string[]]$Arguments^)
echo(    $defrag = Join-Path $env:SystemRoot 'System32\defrag.exe'
echo(    Write-RescueLog -Level 'INFO' -Message (^"defrag {0}^" -f ($Arguments -join ' '^)^)
echo(    $process = Start-Process -FilePath $defrag -ArgumentList $Arguments -Wait -PassThru -NoNewWindow
echo(    return [int]$process.ExitCode
echo(}
echo(
echo($dir = Join-Path $env:SystemRoot 'Logs\WindowsRescue'
echo(if (-not (Test-Path -LiteralPath $dir^)^) {
echo(    New-Item -ItemType Directory -Path $dir -Force ^| Out-Null
echo(}
echo($script:RescueLog = Join-Path $dir ('optimize_drives_{0}.log' -f (Get-Date -Format 'yyyyMMdd_HHmmss'^)^)
echo($failed = $false
echo(try {
echo(    $media = Get-SystemMediaType
echo(}
echo(catch {
echo(    $media = 'Unknown'
echo(    Write-RescueLog -Level 'WARN' -Message (^"Could not read the system disk media type: {0}^" -f $_.Exception.Message^)
echo(}
echo(Write-RescueLog -Level 'INFO' -Message ^"System drive media type: $media^"
echo(
echo($optimize = Invoke-Defrag -Arguments @('/C', '/O', '/H'^)
echo(if ($optimize -eq 0^) {
echo(    Write-RescueLog -Level 'OK' -Message 'Drive optimization finished.'
echo(}
echo(else {
echo(    $failed = $true
echo(    Write-RescueLog -Level 'ERROR' -Message ^"defrag /C /O failed with exit code $optimize.^"
echo(}
echo(
echo(if ($media -eq 'HDD'^) {
echo(    $boot = Invoke-Defrag -Arguments @($env:SystemDrive, '/B', '/H'^)
echo(    if ($boot -eq 0^) {
echo(        Write-RescueLog -Level 'OK' -Message 'Boot optimization finished.'
echo(    }
echo(    else {
echo(        $failed = $true
echo(        Write-RescueLog -Level 'ERROR' -Message ^"Boot optimization failed with exit code $boot.^"
echo(    }
echo(}
echo(else {
echo(    Write-RescueLog -Level 'INFO' -Message 'Boot optimization was skipped because the system disk is not a confirmed hard disk.'
echo(}
echo(
echo(Write-RescueLog -Level 'INFO' -Message (^"Log: {0}^" -f $script:RescueLog^)
echo(if ($failed^) { exit 1 }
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

