@echo off
rem Purpose: optimize lettered fixed volumes and confirmed system HDD boot files.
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
if not errorlevel 1 goto :admin_ok
echo ERROR: Right-click this script and choose "Run as administrator".
rem Explorer creates a temporary cmd /c console. Other callers return directly.
set "WR_ENTRY=%~f0"
rem Delayed expansion is needed only for comparing literal command-line text.
rem LINT:IGNORE P024
setlocal EnableDelayedExpansion
if /i "!cmdcmdline!"=="!ComSpec! /c ""!WR_ENTRY!" "" "%SystemRoot%\System32\timeout.exe" /t 8 >nul 2>&1
exit /b 1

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
echo Dry run: optimize lettered fixed volumes and confirmed system HDD boot files. No changes or restart requested.
exit /b 0

:extract
rem The extraction gate requires this caller-supplied path.
rem LINT:IGNORE E006
set "WR_PS1=%WINDOWSRESCUE_EXTRACT%"
goto :write_ps1

rem Write the embedded PowerShell script to WR_PS1 and return its write status.
:write_ps1
(
echo(# Optimize lettered fixed drives using Windows' media-specific defaults. Boot optimization
echo(# runs only when the system disk is a hard disk.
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
echo(function Get-SystemMediaType {
echo(    $letter = [IO.Path]::GetPathRoot^([Environment]::SystemDirectory^).Substring^(0, 1^)
echo(    $partitions = @^(Get-Partition -DriveLetter $letter -ErrorAction Stop^)
echo(    if ^($partitions.Count -ne 1^) { return 'Unknown' }
echo(    $disks = @^($partitions[0] ^| Get-Disk -ErrorAction Stop^)
echo(    if ^($disks.Count -ne 1 -or [string]::IsNullOrWhiteSpace^($disks[0].UniqueId^)^) { return 'Unknown' }
echo(    $physical = @^(Get-PhysicalDisk -UniqueId $disks[0].UniqueId -ErrorAction Stop ^| Where-Object { $_.UniqueId -eq $disks[0].UniqueId }^)
echo(    if ^($physical.Count -ne 1^) {
echo(        return 'Unknown'
echo(    }
echo(    return [string]$physical[0].MediaType
echo(}
echo(
echo(function Invoke-Defrag {
echo(    param^([Parameter^(Mandatory^)][string[]]$Arguments^)
echo(    $defrag = Join-Path ^([Environment]::SystemDirectory^) 'defrag.exe'
echo(    Write-RescueLog -Level 'INFO' -Message ^(^"defrag {0}^" -f ^($Arguments -join ' '^)^)
echo(    $process = Start-Process -FilePath $defrag -ArgumentList $Arguments -Wait -PassThru -NoNewWindow
echo(    return [int]$process.ExitCode
echo(}
echo(
echo(function Get-DriveOptimizationTarget {
echo(    Get-Volume -ErrorAction Stop ^| Where-Object {
echo(        $_.DriveType -eq 'Fixed' -and [string]$_.DriveLetter -match '^^[a-z]$' -and
echo(        -not [string]::IsNullOrWhiteSpace^($_.UniqueId^) -and
echo(        $_.FileSystem -in 'NTFS', 'ReFS', 'FAT', 'FAT32'
echo(    } ^| Select-Object DriveLetter, UniqueId, FileSystem ^| Sort-Object DriveLetter -Unique
echo(}
echo(
echo(function Test-OptimizationTarget {
echo(    param^([Parameter^(Mandatory^)]$Expected^)
echo(    try {
echo(        $now = @^(Get-Volume -DriveLetter $Expected.DriveLetter -ErrorAction Stop^)
echo(        return ^($now.Count -eq 1 -and $now[0].UniqueId -ceq $Expected.UniqueId -and
echo(            $now[0].DriveLetter -eq $Expected.DriveLetter -and $now[0].DriveType -eq 'Fixed' -and
echo(            $now[0].FileSystem -eq $Expected.FileSystem^)
echo(    }
echo(    catch {
echo(        Write-RescueLog -Level 'WARN' -Message ^"Could not recheck $^($Expected.DriveLetter^): $^($_.Exception.Message^)^"
echo(        return $false
echo(    }
echo(}
echo(
echo(if ^($MyInvocation.InvocationName -eq '.'^) { return }
echo(if ^($DryRun^) {
echo(    Write-Host 'Dry run: optimize lettered fixed volumes with defrag /O. Boot optimization requires a confirmed system HDD. No optimization started.'
echo(    exit 0
echo(}
echo($dir = Join-Path ^([Environment]::GetFolderPath^('Windows'^)^) 'Logs\WindowsRescue'
echo(if ^(-not ^(Test-Path -LiteralPath $dir^)^) {
echo(    New-Item -ItemType Directory -Path $dir -Force ^| Out-Null
echo(}
echo($script:RescueLog = Join-Path $dir ^('optimize_drives_{0}.log' -f ^(Get-Date -Format 'yyyyMMdd_HHmmss'^)^)
echo($failed = $false
echo(try {
echo(    $media = Get-SystemMediaType
echo(}
echo(catch {
echo(    $media = 'Unknown'
echo(    Write-RescueLog -Level 'WARN' -Message ^(^"Could not read the system disk media type: {0}^" -f $_.Exception.Message^)
echo(}
echo(Write-RescueLog -Level 'INFO' -Message ^"System drive media type: $media^"
echo(
echo($systemDrive = [IO.Path]::GetPathRoot^([Environment]::SystemDirectory^).TrimEnd^('\'^)
echo($targets = @^(Get-DriveOptimizationTarget^)
echo(if ^($targets.Count -eq 0^) { throw 'No supported fixed volumes with drive letters found.' }
echo(foreach ^($selected in $targets^) {
echo(    $target = ^"$^($selected.DriveLetter^):^"
echo(    if ^(-not ^(Test-OptimizationTarget $selected^)^) {
echo(        Write-RescueLog -Level 'ERROR' -Message ^"Skipping $target because its identity or eligibility changed.^"
echo(        $failed = $true
echo(        continue
echo(    }
echo(    $optimize = Invoke-Defrag -Arguments @^($target, '/O', '/H'^)
echo(    if ^($optimize -ne 0^) {
echo(        $failed = $true
echo(        Write-RescueLog -Level 'ERROR' -Message ^"defrag $target /O failed with exit code $optimize.^"
echo(    }
echo(}
echo(
echo($bootTarget = @^($targets ^| Where-Object { ^"$^($_.DriveLetter^):^" -eq $systemDrive }^)
echo(if ^(-not $failed -and $media -eq 'HDD' -and $bootTarget.Count -eq 1^) {
echo(    if ^(^(Get-SystemMediaType^) -ne 'HDD' -or -not ^(Test-OptimizationTarget $bootTarget[0]^)^) {
echo(        Write-RescueLog -Level 'ERROR' -Message 'The system HDD target changed before boot optimization; skipping it.'
echo(        exit 1
echo(    }
echo(    $boot = Invoke-Defrag -Arguments @^($systemDrive, '/B', '/H'^)
echo(    if ^($boot -eq 0^) {
echo(        Write-RescueLog -Level 'OK' -Message 'Boot optimization finished.'
echo(    }
echo(    else {
echo(        $failed = $true
echo(        Write-RescueLog -Level 'ERROR' -Message ^"Boot optimization failed with exit code $boot.^"
echo(    }
echo(}
echo(else {
echo(    Write-RescueLog -Level 'INFO' -Message 'Skipped boot optimization: it requires successful optimization and a confirmed fixed system HDD.'
echo(}
echo(
echo(Write-RescueLog -Level 'INFO' -Message ^(^"Log: {0}^" -f $script:RescueLog^)
echo(if ^($failed^) { exit 1 }
echo(exit 0
) > "%WR_PS1%"
if errorlevel 1 exit /b 1
if not exist "%WR_PS1%" exit /b 1
exit /b 0
