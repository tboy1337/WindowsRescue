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
    set "WR_PS1=%TEMP%\windowsrescue_volumes_%RANDOM%_%RANDOM%.ps1"
)
call :write_ps1
if errorlevel 1 exit /b 1
if defined WINDOWSRESCUE_EXTRACT exit /b 0

"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -ExecutionPolicy RemoteSigned -File "%WR_PS1%"
set "RC=%ERRORLEVEL%"
del /f /q "%WR_PS1%" >nul 2>&1
call :pause_end
exit /b %RC%

:write_ps1
setlocal DisableDelayedExpansion
(
echo(# Scan fixed NTFS and ReFS volumes that have a drive letter. Spot-fix only when
echo(# the scan reports errors, and ask before an offline fix of the system volume.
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
echo(function Confirm-Repair {
echo(    param([Parameter(Mandatory^)][string]$Prompt^)
echo(    try {
echo(        if ([Console]::IsInputRedirected^) { return $false }
echo(    }
echo(    catch {
echo(        return $false
echo(    }
echo(    $answer = Read-Host ^"$Prompt [Y/N]^"
echo(    return ($answer -match '^^(?i:y(es^)?^)$'^)
echo(}
echo(
echo(function Test-ScanNeedsFix {
echo(    param($Result^)
echo(    $text = (($Result ^| Out-String^).Trim(^)^)
echo(    if ([string]::IsNullOrWhiteSpace($text^)^) { return 'empty' }
echo(    if ($text -match 'NoErrorsFound'^) { return 'clean' }
echo(    if ($text -match 'ErrorsFound^|ScanAndFixRequired^|NeedsSpotFix^|Dirty'^) { return 'repair' }
echo(    return 'unknown'
echo(}
echo(
echo(if ($MyInvocation.InvocationName -ne '.'^) {
echo($dir = Join-Path $env:SystemRoot 'Logs\WindowsRescue'
echo(if (-not (Test-Path -LiteralPath $dir^)^) {
echo(    New-Item -ItemType Directory -Path $dir -Force ^| Out-Null
echo(}
echo($script:RescueLog = Join-Path $dir ('volumes_{0}.log' -f (Get-Date -Format 'yyyyMMdd_HHmmss'^)^)
echo($systemLetter = $env:SystemDrive.TrimEnd(':'^).ToUpperInvariant(^)
echo($failed = $false
echo($volumes = @(Get-Volume -ErrorAction Stop ^| Where-Object {
echo(        $_.DriveLetter -and
echo(        $_.DriveType -eq 'Fixed' -and
echo(        @('NTFS', 'ReFS'^) -contains [string]$_.FileSystem
echo(    }^)
echo(if ($volumes.Count -eq 0^) {
echo(    Write-RescueLog -Level 'ERROR' -Message 'No fixed NTFS or ReFS volumes with a drive letter were found.'
echo(    exit 1
echo(}
echo(
echo(foreach ($volume in $volumes^) {
echo(    $letter = ([string]$volume.DriveLetter^).ToUpperInvariant(^)
echo(    Write-RescueLog -Level 'INFO' -Message (^"Scanning {0}: ({1}^).^" -f $letter, $volume.FileSystem^)
echo(    try {
echo(        $scan = Repair-Volume -DriveLetter $letter -Scan -ErrorAction Stop
echo(    }
echo(    catch {
echo(        $failed = $true
echo(        Write-RescueLog -Level 'ERROR' -Message (^"Scan of {0}: failed: {1}^" -f $letter, $_.Exception.Message^)
echo(        continue
echo(    }
echo(    $state = Test-ScanNeedsFix -Result $scan
echo(    Write-RescueLog -Level 'INFO' -Message (^"Scan of {0}: {1}. Raw result: {2}^" -f $letter, $state, (($scan ^| Out-String^).Trim(^)^)^)
echo(    if ($state -eq 'clean'^) { continue }
echo(    if ($state -eq 'unknown' -or $state -eq 'empty'^) {
echo(        $failed = $true
echo(        Write-RescueLog -Level 'WARN' -Message (^"Scan of {0}: was not recognized, so no spot fix was started.^" -f $letter^)
echo(        continue
echo(    }
echo(    if ($letter -eq $systemLetter^) {
echo(        $agreed = Confirm-Repair ^"Spot-fix ${letter}:? The system volume may have to be repaired at the next restart^"
echo(        if (-not $agreed^) {
echo(            Write-RescueLog -Level 'INFO' -Message ^"Spot fix of ${letter}: was skipped.^"
echo(            $failed = $true
echo(            continue
echo(        }
echo(    }
echo(    try {
echo(        $fix = Repair-Volume -DriveLetter $letter -SpotFix -ErrorAction Stop
echo(        Write-RescueLog -Level 'OK' -Message (^"Spot fix of {0}: {1}^" -f $letter, (($fix ^| Out-String^).Trim(^)^)^)
echo(    }
echo(    catch {
echo(        $failed = $true
echo(        Write-RescueLog -Level 'ERROR' -Message (^"Spot fix of {0}: failed: {1}^" -f $letter, $_.Exception.Message^)
echo(    }
echo(}
echo(
echo(Write-RescueLog -Level 'INFO' -Message (^"Log: {0}^" -f $script:RescueLog^)
echo(if ($failed^) { exit 1 }
echo(exit 0
echo(}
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

