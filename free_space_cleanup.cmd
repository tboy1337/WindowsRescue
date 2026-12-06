@echo off
rem Purpose: run a saved Disk Cleanup profile.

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
    set "WR_PS1=%TEMP%\windowsrescue_freespace_%WR_RAND%_%RANDOM%.ps1"
    if defined WINDOWSRESCUE_EXTRACT set "WR_PS1=%WINDOWSRESCUE_EXTRACT%"
call :write_ps1
if errorlevel 1 exit /b 1
if defined WINDOWSRESCUE_EXTRACT exit /b 0

"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File "%WR_PS1%" %*
set "RC=%ERRORLEVEL%"
del /f /q "%WR_PS1%" >nul 2>&1
if errorlevel 1 echo Warning: the previous command failed.
call :pause_end
exit /b %RC%

rem Subroutine :write_ps1.
:write_ps1
set /a WR_SAGERUN=9999
(
echo(# Disk Cleanup for a saved profile. Rollback, previous versions, and driver packages are not selected.&rem a >
echo(param^(&rem b >
echo(    [Parameter^(Position = 0^)]&rem c >
echo(    [ValidateSet^('mid', 'max'^)]&rem d >
echo(    [string]$Level = 'mid'&rem e >
echo(^)&rem f >
echo(&rem g >
echo($ErrorActionPreference = 'Stop'&rem h >
echo(&rem i >
echo(function Write-RescueLog {&rem j >
echo(    param^([string]$LevelName, [string]$Message^)&rem k >
echo(    $line = '{0} [{1}] {2}' -f ^(Get-Date -Format 'yyyy-MM-dd HH:mm:ss'^), $LevelName, $Message&rem l >
echo(    Write-Host $line&rem m >
echo(    if ^($script:RescueLog^) {&rem n >
echo(        Add-Content -LiteralPath $script:RescueLog -Value $line -Encoding UTF8&rem o >
echo(    }&rem p >
echo(}&rem q >
echo(&rem r >
echo(function Remove-TempContent {&rem s >
echo(    param^([Parameter^(Mandatory^)][string]$Path^)&rem t >
echo(    if ^(-not ^(Test-Path -LiteralPath $Path^)^) {&rem u >
echo(        Write-RescueLog -LevelName 'INFO' -Message ^"Temp folder is not present: $Path^"&rem v >
echo(        return&rem w >
echo(    }&rem x >
echo(    $failed = 0&rem y >
echo(    foreach ^($entry in @^(Get-ChildItem -LiteralPath $Path -Force -ErrorAction SilentlyContinue^)^) {&rem z >
echo(        try {&rem aa >
echo(            Remove-Item -LiteralPath $entry.FullName -Recurse -Force -ErrorAction Stop&rem ab >
echo(        }&rem ac >
echo(        catch {&rem ad >
echo(            $failed++&rem ae >
echo(            Write-RescueLog -LevelName 'WARN' -Message ^(^"Could not delete {0}: {1}^" -f $entry.FullName, $_.Exception.Message^)&rem af >
echo(        }&rem ag >
echo(    }&rem ah >
echo(    Write-RescueLog -LevelName 'INFO' -Message ^"Finished $Path. $failed item^(s^) were in use or protected. The folder itself was kept.^"&rem ai >
echo(}&rem aj >
echo(&rem ak >
echo($dir = Join-Path $env:SystemRoot 'Logs\WindowsRescue'&rem al >
echo(if ^(-not ^(Test-Path -LiteralPath $dir^)^) {&rem am >
echo(    New-Item -ItemType Directory -Path $dir -Force ^| Out-Null&rem an >
echo(}&rem ao >
echo($script:RescueLog = Join-Path $dir ^('freespace_{0}_{1}.log' -f $Level, ^(Get-Date -Format 'yyyyMMdd_HHmmss'^)^)&rem ap >
echo(&rem aq >
echo($categories = @^(&rem ar >
echo(    'Active Setup Temp Folders',&rem as >
echo(    'BranchCache',&rem at >
echo(    'D3D Shader Cache',&rem au >
echo(    'Delivery Optimization Files',&rem av >
echo(    'Diagnostic Data Viewer database files',&rem aw >
echo(    'Downloaded Program Files',&rem ax >
echo(    'Internet Cache Files',&rem ay >
echo(    'Language Pack',&rem az >
echo(    'Old ChkDsk Files',&rem ba >
echo(    'Recycle Bin',&rem bb >
echo(    'RetailDemo Offline Content',&rem bc >
echo(    'Service Pack Cleanup',&rem bd >
echo(    'Setup Log Files',&rem be >
echo(    'System error memory dump files',&rem bf >
echo(    'System error minidump files',&rem bg >
echo(    'Temporary Files',&rem bh >
echo(    'Temporary Setup Files',&rem bi >
echo(    'Temporary Sync Files',&rem bj >
echo(    'Thumbnail Cache',&rem bk >
echo(    'Update Cleanup',&rem bl >
echo(    'Windows Defender',&rem bm >
echo(    'Windows Error Reporting Files',&rem bn >
echo(    'Windows Upgrade Log Files'&rem bo >
echo(^)&rem bp >
echo($base = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches'&rem bq >
echo($flag = 'StateFlags%WR_SAGERUN%'&rem br >
echo($enabled = 0&rem bs >
echo(foreach ^($category in $categories^) {&rem bt >
echo(    $key = Join-Path $base $category&rem bu >
echo(    if ^(-not ^(Test-Path -LiteralPath $key^)^) {&rem bv >
echo(        Write-RescueLog -LevelName 'INFO' -Message ^"Cleanup handler is not installed: $category^"&rem bw >
echo(        continue&rem bx >
echo(    }&rem by >
echo(    New-ItemProperty -LiteralPath $key -Name $flag -PropertyType DWord -Value 2 -Force ^| Out-Null&rem bz >
echo(    $enabled++&rem ca >
echo(}&rem cb >
echo(Write-RescueLog -LevelName 'INFO' -Message ^"Enabled $enabled Disk Cleanup handlers for sagerun %WR_SAGERUN%. Windows rollback, previous versions, and driver packages were not selected.^"&rem cc >
echo(&rem cd >
echo($cleanmgr = Join-Path $env:SystemRoot 'System32\cleanmgr.exe'&rem ce >
echo($process = Start-Process -FilePath $cleanmgr -ArgumentList @^('/sagerun:%WR_SAGERUN%'^) -Wait -PassThru -NoNewWindow&rem cf >
echo(if ^($process.ExitCode -ne 0^) {&rem cg >
echo(    Write-RescueLog -LevelName 'ERROR' -Message ^(^"cleanmgr /sagerun:%WR_SAGERUN% failed with exit code {0}.^" -f $process.ExitCode^)&rem ch >
echo(    exit [int]$process.ExitCode&rem ci >
echo(}&rem cj >
echo(Write-RescueLog -LevelName 'OK' -Message 'Disk Cleanup profile %WR_SAGERUN% finished.'&rem ck >
echo(&rem cl >
echo(if ^($Level -eq 'max'^) {&rem cm >
echo(    Remove-TempContent -Path $env:TEMP&rem cn >
echo(    Remove-TempContent -Path ^(Join-Path $env:SystemRoot 'Temp'^)&rem co >
echo(}&rem cp >
echo(&rem cq >
echo(Write-RescueLog -LevelName 'INFO' -Message ^(^"Log: {0}^" -f $script:RescueLog^)&rem cr >
echo(exit 0&rem cs >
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

