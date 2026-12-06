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
    set "WR_PS1=%TEMP%\windowsrescue_freespace_%RANDOM%_%RANDOM%.ps1"
)
call :write_ps1
if errorlevel 1 exit /b 1
if defined WINDOWSRESCUE_EXTRACT exit /b 0

"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File "%WR_PS1%" %*
set "RC=%ERRORLEVEL%"
del /f /q "%WR_PS1%" >nul 2>&1
call :pause_end
exit /b %RC%

:write_ps1
setlocal DisableDelayedExpansion
(
echo(# Disk Cleanup for a saved profile. Rollback, previous versions, and driver packages are not selected.
echo(param(
echo(    [Parameter(Position = 0^)]
echo(    [ValidateSet('mid', 'max'^)]
echo(    [string]$Level = 'mid'
echo(^)
echo(
echo($ErrorActionPreference = 'Stop'
echo(
echo(function Write-RescueLog {
echo(    param([string]$LevelName, [string]$Message^)
echo(    $line = '{0} [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'^), $LevelName, $Message
echo(    Write-Host $line
echo(    if ($script:RescueLog^) {
echo(        Add-Content -LiteralPath $script:RescueLog -Value $line -Encoding UTF8
echo(    }
echo(}
echo(
echo(function Remove-TempContent {
echo(    param([Parameter(Mandatory^)][string]$Path^)
echo(    if (-not (Test-Path -LiteralPath $Path^)^) {
echo(        Write-RescueLog -LevelName 'INFO' -Message ^"Temp folder is not present: $Path^"
echo(        return
echo(    }
echo(    $failed = 0
echo(    foreach ($entry in @(Get-ChildItem -LiteralPath $Path -Force -ErrorAction SilentlyContinue^)^) {
echo(        try {
echo(            Remove-Item -LiteralPath $entry.FullName -Recurse -Force -ErrorAction Stop
echo(        }
echo(        catch {
echo(            $failed++
echo(            Write-RescueLog -LevelName 'WARN' -Message (^"Could not delete {0}: {1}^" -f $entry.FullName, $_.Exception.Message^)
echo(        }
echo(    }
echo(    Write-RescueLog -LevelName 'INFO' -Message ^"Finished $Path. $failed item(s^) were in use or protected. The folder itself was kept.^"
echo(}
echo(
echo($dir = Join-Path $env:SystemRoot 'Logs\WindowsRescue'
echo(if (-not (Test-Path -LiteralPath $dir^)^) {
echo(    New-Item -ItemType Directory -Path $dir -Force ^| Out-Null
echo(}
echo($script:RescueLog = Join-Path $dir ('freespace_{0}_{1}.log' -f $Level, (Get-Date -Format 'yyyyMMdd_HHmmss'^)^)
echo(
echo($categories = @(
echo(    'Active Setup Temp Folders',
echo(    'BranchCache',
echo(    'D3D Shader Cache',
echo(    'Delivery Optimization Files',
echo(    'Diagnostic Data Viewer database files',
echo(    'Downloaded Program Files',
echo(    'Internet Cache Files',
echo(    'Language Pack',
echo(    'Old ChkDsk Files',
echo(    'Recycle Bin',
echo(    'RetailDemo Offline Content',
echo(    'Service Pack Cleanup',
echo(    'Setup Log Files',
echo(    'System error memory dump files',
echo(    'System error minidump files',
echo(    'Temporary Files',
echo(    'Temporary Setup Files',
echo(    'Temporary Sync Files',
echo(    'Thumbnail Cache',
echo(    'Update Cleanup',
echo(    'Windows Defender',
echo(    'Windows Error Reporting Files',
echo(    'Windows Upgrade Log Files'
echo(^)
echo($base = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches'
echo($flag = 'StateFlags9999'
echo($enabled = 0
echo(foreach ($category in $categories^) {
echo(    $key = Join-Path $base $category
echo(    if (-not (Test-Path -LiteralPath $key^)^) {
echo(        Write-RescueLog -LevelName 'INFO' -Message ^"Cleanup handler is not installed: $category^"
echo(        continue
echo(    }
echo(    New-ItemProperty -LiteralPath $key -Name $flag -PropertyType DWord -Value 2 -Force ^| Out-Null
echo(    $enabled++
echo(}
echo(Write-RescueLog -LevelName 'INFO' -Message ^"Enabled $enabled Disk Cleanup handlers for sagerun 9999. Windows rollback, previous versions, and driver packages were not selected.^"
echo(
echo($cleanmgr = Join-Path $env:SystemRoot 'System32\cleanmgr.exe'
echo($process = Start-Process -FilePath $cleanmgr -ArgumentList @('/sagerun:9999'^) -Wait -PassThru -NoNewWindow
echo(if ($process.ExitCode -ne 0^) {
echo(    Write-RescueLog -LevelName 'ERROR' -Message (^"cleanmgr /sagerun:9999 failed with exit code {0}.^" -f $process.ExitCode^)
echo(    exit [int]$process.ExitCode
echo(}
echo(Write-RescueLog -LevelName 'OK' -Message 'Disk Cleanup profile 9999 finished.'
echo(
echo(if ($Level -eq 'max'^) {
echo(    Remove-TempContent -Path $env:TEMP
echo(    Remove-TempContent -Path (Join-Path $env:SystemRoot 'Temp'^)
echo(}
echo(
echo(Write-RescueLog -LevelName 'INFO' -Message (^"Log: {0}^" -f $script:RescueLog^)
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

