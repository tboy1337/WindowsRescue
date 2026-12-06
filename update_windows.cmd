@echo off
setlocal EnableExtensions DisableDelayedExpansion
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
cd /d "%SystemRoot%\System32" >nul 2>&1
if errorlevel 1 (
    echo ERROR: Could not change to %SystemRoot%\System32.
    exit /b 1
)

set "SCRIPT_PATH=%~f0"
set "SCRIPT_ARGS=%*"
fltmc >nul 2>&1
if not errorlevel 1 goto :admin_ok
net session >nul 2>&1
if not errorlevel 1 goto :admin_ok
if defined WINDOWSRESCUE_EXTRACT goto :admin_ok
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive -Command "try { $a = @('/d','/c', ('call \"{0}\" {1}' -f $env:SCRIPT_PATH, $env:SCRIPT_ARGS)); Start-Process -FilePath $env:ComSpec -Verb RunAs -ArgumentList $a -ErrorAction Stop; exit 0 } catch { Write-Output $_.Exception.Message; exit 1 }"
if errorlevel 1 (
    echo ERROR: Administrator permission was denied.
    exit /b 1
)
exit /b 0
:admin_ok

set "WINDOWSRESCUE_INCLUDE_DRIVERS=0"
echo %* | findstr /I /C:"/includedrivers" >nul && set "WINDOWSRESCUE_INCLUDE_DRIVERS=1"
echo %* | findstr /I /C:"/?" >nul && goto :update_usage
echo %* | findstr /I /C:"/help" >nul && goto :update_usage
goto :update_args_ok
:update_usage
echo Usage: update_windows.cmd [/includedrivers]
echo Driver updates are excluded unless /includedrivers is given.
exit /b 0
:update_args_ok

if defined WINDOWSRESCUE_EXTRACT (
    set "WR_PS1=%WINDOWSRESCUE_EXTRACT%"
) else (
    set "WR_PS1=%TEMP%\windowsrescue_winupdate_%RANDOM%_%RANDOM%.ps1"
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
echo(# Download and install Windows updates. Driver updates are excluded unless
echo(# WINDOWSRESCUE_INCLUDE_DRIVERS is 1. The PowerShell Gallery is trusted only
echo(# while this process installs PSWindowsUpdate, then set back to Untrusted.
echo($ErrorActionPreference = 'Stop'
echo(
echo(function Write-UpdateLog {
echo(    param([string]$Message^)
echo(    Write-Host $Message
echo(}
echo(
echo(function Show-RestartCountdown {
echo(    param([int]$Seconds = 60^)
echo(    Write-Host ''
echo(    Write-Host ('=' * 70^)
echo(    Write-Host 'RESTART REQUIRED - SAVE YOUR WORK NOW!'
echo(    Write-Host ('=' * 70^)
echo(    Write-Host 'Updates have been installed and require a restart to complete.'
echo(    Write-Host ^"The computer will restart in $Seconds seconds.^"
echo(    Write-Host ^"Press C to cancel, or any other key to restart now.^"
echo(    $canReadKeys = $true
echo(    for ($i = $Seconds; $i -gt 0; $i--^) {
echo(        Write-Host ^"`rRestart in: $i seconds... ^" -NoNewline
echo(        if ($canReadKeys^) {
echo(        try {
echo(            if ([Console]::KeyAvailable^) {
echo(                $key = [Console]::ReadKey($true^)
echo(                if ($key.Key -eq 'C'^) {
echo(                    Write-Host ''
echo(                    Write-Host 'Restart cancelled. Restart Windows when you can so the updates can finish.'
echo(                    return $false
echo(                }
echo(                Write-Host ''
echo(                Write-Host 'Restarting now.'
echo(                return $true
echo(            }
echo(        }
echo(        catch {
echo(            $canReadKeys = $false
echo(        }
echo(        }
echo(        Start-Sleep -Seconds 1
echo(    }
echo(    Write-Host ''
echo(    Write-Host 'Restarting now.'
echo(    return $true
echo(}
echo(
echo(function Install-WindowsUpdateModule {
echo(    $changed = $false
echo(    try {
echo(        if (-not (Get-Module -ListAvailable -Name PSWindowsUpdate^)^) {
echo(            Write-UpdateLog 'Installing the NuGet package provider.'
echo(            Install-PackageProvider -Name NuGet -Force -Scope AllUsers -Confirm:$false ^| Out-Null
echo(            $repository = Get-PSRepository -Name PSGallery
echo(            if ($repository.InstallationPolicy -ne 'Trusted'^) {
echo(                Write-UpdateLog 'Trusting PSGallery for this installation only.'
echo(                Set-PSRepository -Name PSGallery -InstallationPolicy Trusted
echo(                $changed = $true
echo(            }
echo(            # The module publisher is not Microsoft, so the publisher check is skipped.
echo(            # The gallery policy is restored in the finally block.
echo(            Install-Module -Name PSWindowsUpdate -Force -AllowClobber -Scope AllUsers -Confirm:$false -SkipPublisherCheck
echo(            Write-UpdateLog 'PSWindowsUpdate is installed.'
echo(        }
echo(        Import-Module PSWindowsUpdate -Force -ErrorAction Stop
echo(    }
echo(    finally {
echo(        if ($changed^) {
echo(            Set-PSRepository -Name PSGallery -InstallationPolicy Untrusted
echo(            Write-UpdateLog 'PSGallery was set back to Untrusted.'
echo(        }
echo(    }
echo(}
echo(
echo($logDir = Join-Path $env:SystemRoot 'Logs\WindowsRescue'
echo(if (-not (Test-Path -LiteralPath $logDir^)^) {
echo(    New-Item -ItemType Directory -Path $logDir -Force ^| Out-Null
echo(}
echo($logPath = Join-Path $logDir ('windows_update_{0}.log' -f (Get-Date -Format 'yyyyMMdd_HHmmss'^)^)
echo(Start-Transcript -LiteralPath $logPath -Force ^| Out-Null
echo($includeDrivers = $env:WINDOWSRESCUE_INCLUDE_DRIVERS -eq '1'
echo(try {
echo(    Write-UpdateLog 'Windows Update starting.'
echo(    Install-WindowsUpdateModule
echo(    $search = @{ MicrosoftUpdate = $true }
echo(    if ($includeDrivers^) {
echo(        Write-UpdateLog 'Driver updates are included.'
echo(    }
echo(    else {
echo(        $search['NotCategory'] = 'Drivers'
echo(        Write-UpdateLog 'Driver updates are excluded. Run update_windows.cmd /includedrivers to include them.'
echo(    }
echo(    $updates = @(Get-WindowsUpdate @search^)
echo(    if ($updates.Count -eq 0^) {
echo(        Write-UpdateLog 'No updates are available.'
echo(        exit 0
echo(    }
echo(    Write-UpdateLog (^"Found {0} update(s^).^" -f $updates.Count^)
echo(    foreach ($update in $updates^) {
echo(        Write-UpdateLog (^"  - {0}^" -f $update.Title^)
echo(    }
echo(    $installResult = @(Get-WindowsUpdate @search -Install -AcceptAll -IgnoreReboot^)
echo(    $restartRequired = $false
echo(    foreach ($result in $installResult^) {
echo(        if ($result.RebootRequired -eq $true^) {
echo(            $restartRequired = $true
echo(        }
echo(    }
echo(    $silentReboot = Get-WURebootStatus -Silent
echo(    if ($silentReboot -eq $true^) {
echo(        $restartRequired = $true
echo(    }
echo(    if (-not $restartRequired^) {
echo(        Write-UpdateLog 'No restart is required.'
echo(        exit 0
echo(    }
echo(    if (Show-RestartCountdown -Seconds 60^) {
echo(        Restart-Computer -Force
echo(    }
echo(    exit 0
echo(}
echo(catch {
echo(    Write-UpdateLog (^"ERROR: {0}^" -f $_.Exception.Message^)
echo(    exit 1
echo(}
echo(finally {
echo(    try { Stop-Transcript ^| Out-Null }
echo(    catch { Write-Host (^"Could not close the transcript: {0}^" -f $_.Exception.Message^) }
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

