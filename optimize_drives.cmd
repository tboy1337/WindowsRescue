@echo off
rem Purpose: optimize fixed drives.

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


if not defined WINDOWSRESCUE_EXTRACT set "WINDOWSRESCUE_EXTRACT="
    set "WR_RAND=%RANDOM%"
    set "WR_PS1=%TEMP%\windowsrescue_drives_%WR_RAND%_%RANDOM%.ps1"
    if defined WINDOWSRESCUE_EXTRACT set "WR_PS1=%WINDOWSRESCUE_EXTRACT%"
call :write_ps1
if errorlevel 1 exit /b 1
if defined WINDOWSRESCUE_EXTRACT exit /b 0

"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File "%WR_PS1%"
set "RC=%ERRORLEVEL%"
del /f /q "%WR_PS1%" >nul 2>&1
if errorlevel 1 echo Warning: the previous command failed.
call :pause_end
exit /b %RC%

rem Subroutine :write_ps1.
:write_ps1
(
echo(# Optimize every drive the way Windows Optimize Drives does. Boot optimization&rem a >
echo(# runs only when the system disk is a hard disk.&rem b >
echo($ErrorActionPreference = 'Stop'&rem c >
echo(&rem d >
echo(function Write-RescueLog {&rem e >
echo(    param^([string]$Level, [string]$Message^)&rem f >
echo(    $line = '{0} [{1}] {2}' -f ^(Get-Date -Format 'yyyy-MM-dd HH:mm:ss'^), $Level, $Message&rem g >
echo(    Write-Host $line&rem h >
echo(    if ^($script:RescueLog^) {&rem i >
echo(        Add-Content -LiteralPath $script:RescueLog -Value $line -Encoding UTF8&rem j >
echo(    }&rem k >
echo(}&rem l >
echo(&rem m >
echo(function Get-SystemMediaType {&rem n >
echo(    $letter = $env:SystemDrive.TrimEnd^(':'^)&rem o >
echo(    $physical = @^(Get-Partition -DriveLetter $letter -ErrorAction Stop ^| Get-Disk -ErrorAction Stop ^| Get-PhysicalDisk -ErrorAction Stop^)&rem p >
echo(    if ^($physical.Count -eq 0^) {&rem q >
echo(        return 'Unknown'&rem r >
echo(    }&rem s >
echo(    return [string]$physical[0].MediaType&rem t >
echo(}&rem u >
echo(&rem v >
echo(function Invoke-Defrag {&rem w >
echo(    param^([Parameter^(Mandatory^)][string[]]$Arguments^)&rem x >
echo(    $defrag = Join-Path $env:SystemRoot 'System32\defrag.exe'&rem y >
echo(    Write-RescueLog -Level 'INFO' -Message ^(^"defrag {0}^" -f ^($Arguments -join ' '^)^)&rem z >
echo(    $process = Start-Process -FilePath $defrag -ArgumentList $Arguments -Wait -PassThru -NoNewWindow&rem aa >
echo(    return [int]$process.ExitCode&rem ab >
echo(}&rem ac >
echo(&rem ad >
echo($dir = Join-Path $env:SystemRoot 'Logs\WindowsRescue'&rem ae >
echo(if ^(-not ^(Test-Path -LiteralPath $dir^)^) {&rem af >
echo(    New-Item -ItemType Directory -Path $dir -Force ^| Out-Null&rem ag >
echo(}&rem ah >
echo($script:RescueLog = Join-Path $dir ^('optimize_drives_{0}.log' -f ^(Get-Date -Format 'yyyyMMdd_HHmmss'^)^)&rem ai >
echo($failed = $false&rem aj >
echo(try {&rem ak >
echo(    $media = Get-SystemMediaType&rem al >
echo(}&rem am >
echo(catch {&rem an >
echo(    $media = 'Unknown'&rem ao >
echo(    Write-RescueLog -Level 'WARN' -Message ^(^"Could not read the system disk media type: {0}^" -f $_.Exception.Message^)&rem ap >
echo(}&rem aq >
echo(Write-RescueLog -Level 'INFO' -Message ^"System drive media type: $media^"&rem ar >
echo(&rem as >
echo($optimize = Invoke-Defrag -Arguments @^('/C', '/O', '/H'^)&rem at >
echo(if ^($optimize -eq 0^) {&rem au >
echo(    Write-RescueLog -Level 'OK' -Message 'Drive optimization finished.'&rem av >
echo(}&rem aw >
echo(else {&rem ax >
echo(    $failed = $true&rem ay >
echo(    Write-RescueLog -Level 'ERROR' -Message ^"defrag /C /O failed with exit code $optimize.^"&rem az >
echo(}&rem ba >
echo(&rem bb >
echo(if ^($media -eq 'HDD'^) {&rem bc >
echo(    $boot = Invoke-Defrag -Arguments @^($env:SystemDrive, '/B', '/H'^)&rem bd >
echo(    if ^($boot -eq 0^) {&rem be >
echo(        Write-RescueLog -Level 'OK' -Message 'Boot optimization finished.'&rem bf >
echo(    }&rem bg >
echo(    else {&rem bh >
echo(        $failed = $true&rem bi >
echo(        Write-RescueLog -Level 'ERROR' -Message ^"Boot optimization failed with exit code $boot.^"&rem bj >
echo(    }&rem bk >
echo(}&rem bl >
echo(else {&rem bm >
echo(    Write-RescueLog -Level 'INFO' -Message 'Boot optimization was skipped because the system disk is not a confirmed hard disk.'&rem bn >
echo(}&rem bo >
echo(&rem bp >
echo(Write-RescueLog -Level 'INFO' -Message ^(^"Log: {0}^" -f $script:RescueLog^)&rem bq >
echo(if ^($failed^) { exit 1 }&rem br >
echo(exit 0&rem bs >
) > "%WR_PS1%"
if not exist "%WR_PS1%" (
    echo ERROR: Could not write the helper script.
    exit /b 1
)
exit /b 0

rem Subroutine :pause_end.
:pause_end
timeout /t 10 /nobreak >nul 2>&1
if errorlevel 1 ping -n 11 127.0.0.1 >nul
exit /b 0

