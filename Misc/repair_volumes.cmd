@echo off
rem Purpose: scan lettered fixed volumes and spot-fix confirmed NTFS records.
setlocal EnableExtensions DisableDelayedExpansion
set "ERRORLEVEL="
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
cd /d "%SystemRoot%\System32" || exit /b 1
set "WR_LEVEL="

:options
if not "%~2"=="" exit /b 2
rem Bracket form rejects a quoted-empty argument that the tilde modifier strips.
rem LINT:IGNORE SEC014
if not [%2]==[] exit /b 2
if /i "%~1"=="/dryrun" goto :preview
if /i "%~1"=="-DryRun" goto :preview
if /i "%~1"=="-WhatIf" goto :preview
if not "%~1"=="" exit /b 2
rem Bracket form rejects a quoted-empty argument that the tilde modifier strips.
rem LINT:IGNORE SEC014
if not [%1]==[] exit /b 2
if defined WINDOWSRESCUE_EXTRACT goto :extract
"%SystemRoot%\System32\fltmc.exe" >nul 2>&1
if not errorlevel 1 goto :admin_ok
"%SystemRoot%\System32\net.exe" session >nul 2>&1
if errorlevel 1 (
    echo ERROR: Administrator privileges required.
    exit /b 1
)

:admin_ok
rem Do not execute elevated helpers from user-writable %TEMP%.
set "WR_DIR=%SystemRoot%\Logs\WindowsRescue_stage_%RANDOM%_%RANDOM%"
md "%WR_DIR%" || exit /b 1
set "WR_PS1=%WR_DIR%\run.ps1"
call :write_ps1
if errorlevel 1 goto :failed_write
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -ExecutionPolicy RemoteSigned -File "%WR_PS1%" %WR_LEVEL%
set "RC=%ERRORLEVEL%"
goto :cleanup

:failed_write
set "RC=1"

:cleanup
if exist "%WR_PS1%" del /f /q "%WR_PS1%"
rd "%WR_DIR%" || exit /b 1
exit /b %RC%

:preview
echo Dry run: scan lettered fixed volumes and spot-fix confirmed NTFS records. No changes or restart requested.
exit /b 0

:extract
rem The extraction gate requires this caller-supplied path.
rem LINT:IGNORE E006
set "WR_PS1=%WINDOWSRESCUE_EXTRACT%"
goto :write_ps1

rem Write the embedded PowerShell script to WR_PS1 and return its write status.
:write_ps1
(
echo(# Scan fixed NTFS and ReFS volumes that have a drive letter. Spot-fix only when
echo(# the scan reports errors, and ask before an offline fix of the system volume.
echo(param^([Alias^('WhatIf'^)][switch]$DryRun^)
echo($ErrorActionPreference = 'Stop'
echo(
echo(function Write-RescueLog {
echo(    param^([string]$Level, [string]$Message^)
echo(    $line = '{0} [{1}] {2}' -f ^(Get-Date -Format 'yyyy-MM-dd HH:mm:ss'^), $Level, $Message
echo(    Write-Host $line
echo(    if ^($script:RescueLog^) {
echo(        Add-Content -LiteralPath $script:RescueLog -Value $line -Encoding UTF8
echo(    }
echo(}
echo(
echo(function Confirm-Repair {
echo(    param^([Parameter^(Mandatory^)][string]$Prompt^)
echo(    try {
echo(        if ^([Console]::IsInputRedirected^) { return $false }
echo(    }
echo(    catch {
echo(        return $false
echo(    }
echo(    $answer = Read-Host ^"$Prompt [Y/N]^"
echo(    return ^($answer -match '^^^(?i:y^(es^)?^)$'^)
echo(}
echo(
echo(function Test-ScanNeedsFix {
echo(    param^($Result^)
echo(    $text = ^([string]$Result^).Trim^(^)
echo(    if ^([string]::IsNullOrWhiteSpace^($text^)^) { return 'empty' }
echo(    if ^($text -in 'NoErrorsFound', 'ErrorsFixed', 'ScanNoErrorsFound', 'ScanErrorsFoundAndFixedOnline'^) { return 'clean' }
echo(    if ^($text -in 'ScanErrorsFixedOnlineAlsoNeedSpotFix', 'ScanErrorsFoundNeedSpotFix'^) { return 'repair' }
echo(    return 'unknown'
echo(}
echo(
echo(if ^($MyInvocation.InvocationName -ne '.'^) {
echo(if ^($DryRun^) {
echo(    Write-Host 'Dry run: scan lettered fixed NTFS/ReFS volumes and spot-fix confirmed NTFS records only. No repair or restart.'
echo(    exit 0
echo(}
echo($dir = Join-Path ^([Environment]::GetFolderPath^('Windows'^)^) 'Logs\WindowsRescue'
echo(if ^(-not ^(Test-Path -LiteralPath $dir^)^) {
echo(    New-Item -ItemType Directory -Path $dir -Force ^| Out-Null
echo(}
echo($script:RescueLog = Join-Path $dir ^('volumes_{0}.log' -f ^(Get-Date -Format 'yyyyMMdd_HHmmss'^)^)
echo($systemLetter = [IO.Path]::GetPathRoot^([Environment]::SystemDirectory^).TrimEnd^('\', ':'^)
echo(if ^($systemLetter -notmatch '^^[a-z]$'^) { throw 'Cannot identify system volume.' }
echo($failed = $false
echo($volumes = @^(Get-Volume -ErrorAction Stop ^| Where-Object {
echo(        [string]$_.DriveLetter -match '^^[a-z]$' -and
echo(        $_.DriveType -eq 'Fixed' -and
echo(        @^('NTFS', 'ReFS'^) -contains [string]$_.FileSystem
echo(    }^)
echo(if ^($volumes.Count -eq 0^) {
echo(    Write-RescueLog -Level 'ERROR' -Message 'No fixed NTFS or ReFS volumes with a drive letter were found.'
echo(    exit 1
echo(}
echo(
echo(foreach ^($volume in $volumes^) {
echo(    $letter = ^([string]$volume.DriveLetter^).ToUpperInvariant^(^)
echo(    Write-RescueLog -Level 'INFO' -Message ^(^"Scanning {0}: ^({1}^).^" -f $letter, $volume.FileSystem^)
echo(    try {
echo(        $scan = Repair-Volume -InputObject $volume -Scan -ErrorAction Stop
echo(    }
echo(    catch {
echo(        $failed = $true
echo(        Write-RescueLog -Level 'ERROR' -Message ^(^"Scan of {0}: failed: {1}^" -f $letter, $_.Exception.Message^)
echo(        continue
echo(    }
echo(    $state = Test-ScanNeedsFix -Result $scan
echo(    Write-RescueLog -Level 'INFO' -Message ^(^"Scan of {0}: {1}. Raw result: {2}^" -f $letter, $state, ^(^($scan ^| Out-String^).Trim^(^)^)^)
echo(    if ^($state -eq 'clean'^) { continue }
echo(    if ^($state -ne 'repair'^) {
echo(        $failed = $true
echo(        Write-RescueLog -Level 'WARN' -Message ^(^"Scan of {0}: was not recognized, so no spot fix was started.^" -f $letter^)
echo(        continue
echo(    }
echo(    if ^($volume.FileSystem -ne 'NTFS'^) {
echo(        $failed = $true
echo(        Write-RescueLog -Level 'WARN' -Message ^"Scan of ${letter}: requested a spot fix, but $^($volume.FileSystem^) is not eligible. Only NTFS spot-fix is supported.^"
echo(        continue
echo(    }
echo(    if ^($letter -eq $systemLetter^) {
echo(        $agreed = Confirm-Repair ^"Spot-fix ${letter}:? The system volume may have to be repaired at the next restart^"
echo(        if ^(-not $agreed^) {
echo(            Write-RescueLog -Level 'INFO' -Message ^"Spot fix of ${letter}: was skipped.^"
echo(            $failed = $true
echo(            continue
echo(        }
echo(    }
echo(    try {
echo(        $fix = Repair-Volume -InputObject $volume -SpotFix -ErrorAction Stop
echo(        if ^([string]$fix -notin 'NoErrorsFound', 'ErrorsFixed', 'MinorErrorsFixedOrCleanup'^) {
echo(            throw ^"Repair did not confirm completion ^(result '$fix'^).^"
echo(        }
echo(        Write-RescueLog -Level 'OK' -Message ^(^"Spot fix of {0}: {1}^" -f $letter, ^(^($fix ^| Out-String^).Trim^(^)^)^)
echo(    }
echo(    catch {
echo(        $failed = $true
echo(        Write-RescueLog -Level 'ERROR' -Message ^(^"Spot fix of {0}: failed: {1}^" -f $letter, $_.Exception.Message^)
echo(    }
echo(}
echo(
echo(Write-RescueLog -Level 'INFO' -Message ^(^"Log: {0}^" -f $script:RescueLog^)
echo(if ^($failed^) { exit 1 }
echo(exit 0
echo(}
) > "%WR_PS1%"
if errorlevel 1 exit /b 1
if not exist "%WR_PS1%" exit /b 1
exit /b 0
