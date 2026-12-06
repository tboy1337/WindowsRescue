@echo off
rem Purpose: scan fixed NTFS and ReFS volumes.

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
    set "WR_PS1=%TEMP%\windowsrescue_volumes_%WR_RAND%_%RANDOM%.ps1"
    if defined WINDOWSRESCUE_EXTRACT set "WR_PS1=%WINDOWSRESCUE_EXTRACT%"
call :write_ps1
if errorlevel 1 exit /b 1
if defined WINDOWSRESCUE_EXTRACT exit /b 0

"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -ExecutionPolicy RemoteSigned -File "%WR_PS1%"
set "RC=%ERRORLEVEL%"
del /f /q "%WR_PS1%" >nul 2>&1
if errorlevel 1 echo Warning: the previous command failed.
call :pause_end
exit /b %RC%

rem Subroutine :write_ps1.
:write_ps1
(
echo(# Scan fixed NTFS and ReFS volumes that have a drive letter. Spot-fix only when&rem a >
echo(# the scan reports errors, and ask before an offline fix of the system volume.&rem b >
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
echo(function Confirm-Repair {&rem n >
echo(    param^([Parameter^(Mandatory^)][string]$Prompt^)&rem o >
echo(    try {&rem p >
echo(        if ^([Console]::IsInputRedirected^) { return $false }&rem q >
echo(    }&rem r >
echo(    catch {&rem s >
echo(        return $false&rem t >
echo(    }&rem u >
echo(    $answer = Read-Host ^"$Prompt [Y/N]^"&rem v >
echo(    return ^($answer -match '^^^(?i:y^(es^)?^)$'^)&rem w >
echo(}&rem x >
echo(&rem y >
echo(function Test-ScanNeedsFix {&rem z >
echo(    param^($Result^)&rem aa >
echo(    $text = ^(^($Result ^| Out-String^).Trim^(^)^)&rem ab >
echo(    if ^([string]::IsNullOrWhiteSpace^($text^)^) { return 'empty' }&rem ac >
echo(    if ^($text -match 'NoErrorsFound'^) { return 'clean' }&rem ad >
echo(    if ^($text -match 'ErrorsFound^|ScanAndFixRequired^|NeedsSpotFix^|Dirty'^) { return 'repair' }&rem ae >
echo(    return 'unknown'&rem af >
echo(}&rem ag >
echo(&rem ah >
echo(if ^($MyInvocation.InvocationName -ne '.'^) {&rem ai >
echo($dir = Join-Path $env:SystemRoot 'Logs\WindowsRescue'&rem aj >
echo(if ^(-not ^(Test-Path -LiteralPath $dir^)^) {&rem ak >
echo(    New-Item -ItemType Directory -Path $dir -Force ^| Out-Null&rem al >
echo(}&rem am >
echo($script:RescueLog = Join-Path $dir ^('volumes_{0}.log' -f ^(Get-Date -Format 'yyyyMMdd_HHmmss'^)^)&rem an >
echo($systemLetter = $env:SystemDrive.TrimEnd^(':'^).ToUpperInvariant^(^)&rem ao >
echo($failed = $false&rem ap >
echo($volumes = @^(Get-Volume -ErrorAction Stop ^| Where-Object {&rem aq >
echo(        $_.DriveLetter -and&rem ar >
echo(        $_.DriveType -eq 'Fixed' -and&rem as >
echo(        @^('NTFS', 'ReFS'^) -contains [string]$_.FileSystem&rem at >
echo(    }^)&rem au >
echo(if ^($volumes.Count -eq 0^) {&rem av >
echo(    Write-RescueLog -Level 'ERROR' -Message 'No fixed NTFS or ReFS volumes with a drive letter were found.'&rem aw >
echo(    exit 1&rem ax >
echo(}&rem ay >
echo(&rem az >
echo(foreach ^($volume in $volumes^) {&rem ba >
echo(    $letter = ^([string]$volume.DriveLetter^).ToUpperInvariant^(^)&rem bb >
echo(    Write-RescueLog -Level 'INFO' -Message ^(^"Scanning {0}: ^({1}^).^" -f $letter, $volume.FileSystem^)&rem bc >
echo(    try {&rem bd >
echo(        $scan = Repair-Volume -DriveLetter $letter -Scan -ErrorAction Stop&rem be >
echo(    }&rem bf >
echo(    catch {&rem bg >
echo(        $failed = $true&rem bh >
echo(        Write-RescueLog -Level 'ERROR' -Message ^(^"Scan of {0}: failed: {1}^" -f $letter, $_.Exception.Message^)&rem bi >
echo(        continue&rem bj >
echo(    }&rem bk >
echo(    $state = Test-ScanNeedsFix -Result $scan&rem bl >
echo(    Write-RescueLog -Level 'INFO' -Message ^(^"Scan of {0}: {1}. Raw result: {2}^" -f $letter, $state, ^(^($scan ^| Out-String^).Trim^(^)^)^)&rem bm >
echo(    if ^($state -eq 'clean'^) { continue }&rem bn >
echo(    if ^($state -eq 'unknown' -or $state -eq 'empty'^) {&rem bo >
echo(        $failed = $true&rem bp >
echo(        Write-RescueLog -Level 'WARN' -Message ^(^"Scan of {0}: was not recognized, so no spot fix was started.^" -f $letter^)&rem bq >
echo(        continue&rem br >
echo(    }&rem bs >
echo(    if ^($letter -eq $systemLetter^) {&rem bt >
echo(        $agreed = Confirm-Repair ^"Spot-fix ${letter}:? The system volume may have to be repaired at the next restart^"&rem bu >
echo(        if ^(-not $agreed^) {&rem bv >
echo(            Write-RescueLog -Level 'INFO' -Message ^"Spot fix of ${letter}: was skipped.^"&rem bw >
echo(            $failed = $true&rem bx >
echo(            continue&rem by >
echo(        }&rem bz >
echo(    }&rem ca >
echo(    try {&rem cb >
echo(        $fix = Repair-Volume -DriveLetter $letter -SpotFix -ErrorAction Stop&rem cc >
echo(        Write-RescueLog -Level 'OK' -Message ^(^"Spot fix of {0}: {1}^" -f $letter, ^(^($fix ^| Out-String^).Trim^(^)^)^)&rem cd >
echo(    }&rem ce >
echo(    catch {&rem cf >
echo(        $failed = $true&rem cg >
echo(        Write-RescueLog -Level 'ERROR' -Message ^(^"Spot fix of {0}: failed: {1}^" -f $letter, $_.Exception.Message^)&rem ch >
echo(    }&rem ci >
echo(}&rem cj >
echo(&rem ck >
echo(Write-RescueLog -Level 'INFO' -Message ^(^"Log: {0}^" -f $script:RescueLog^)&rem cl >
echo(if ^($failed^) { exit 1 }&rem cm >
echo(exit 0&rem cn >
echo(}&rem co >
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

