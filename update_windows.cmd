@echo off
rem Purpose: install Windows updates.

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
echo(%*| "%SystemRoot%\System32\findstr.exe" /I /C:"/includedrivers" >nul
if not errorlevel 1 set "WINDOWSRESCUE_INCLUDE_DRIVERS=1"
echo(%*| "%SystemRoot%\System32\findstr.exe" /I /C:"/?" >nul
if not errorlevel 1 goto :update_usage
echo(%*| "%SystemRoot%\System32\findstr.exe" /I /C:"/help" >nul
if not errorlevel 1 goto :update_usage
goto :update_args_ok

:update_usage
echo Usage: update_windows.cmd [/includedrivers]
echo Driver updates are excluded unless /includedrivers is given.
exit /b 0

:update_args_ok

if not defined WINDOWSRESCUE_EXTRACT set "WINDOWSRESCUE_EXTRACT="
    set "WR_RAND=%RANDOM%"
    set "WR_PS1=%TEMP%\windowsrescue_winupdate_%WR_RAND%_%RANDOM%.ps1"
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
set "WR_UPD_NAME=update_windows.cmd"
(
echo(# Download and install Windows updates. Driver updates are excluded unless&rem a >
echo(# WINDOWSRESCUE_INCLUDE_DRIVERS is 1. The PowerShell Gallery is trusted only&rem b >
echo(# while this process installs PSWindowsUpdate, then set back to Untrusted.&rem c >
echo($ErrorActionPreference = 'Stop'&rem d >
echo(&rem e >
echo(function Write-UpdateLog {&rem f >
echo(    param^([string]$Message^)&rem g >
echo(    Write-Host $Message&rem h >
echo(}&rem i >
echo(&rem j >
echo(function Show-RestartCountdown {&rem k >
echo(    param^([int]$Seconds = 60^)&rem l >
echo(    Write-Host ''&rem m >
echo(    Write-Host ^('=' * 70^)&rem n >
echo(    Write-Host 'RESTART REQUIRED - SAVE YOUR WORK NOW!'&rem o >
echo(    Write-Host ^('=' * 70^)&rem p >
echo(    Write-Host 'Updates have been installed and require a restart to complete.'&rem q >
echo(    Write-Host ^"The computer will restart in $Seconds seconds.^"&rem r >
echo(    Write-Host ^"Press C to cancel, or any other key to restart now.^"&rem s >
echo(    $canReadKeys = $true&rem t >
echo(    for ^($i = $Seconds; $i -gt 0; $i--^) {&rem u >
echo(        Write-Host ^"`rRestart in: $i seconds... ^" -NoNewline&rem v >
echo(        if ^($canReadKeys^) {&rem w >
echo(        try {&rem x >
echo(            if ^([Console]::KeyAvailable^) {&rem y >
echo(                $key = [Console]::ReadKey^($true^)&rem z >
echo(                if ^($key.Key -eq 'C'^) {&rem aa >
echo(                    Write-Host ''&rem ab >
echo(                    Write-Host 'Restart cancelled. Restart Windows when you can so the updates can finish.'&rem ac >
echo(                    return $false&rem ad >
echo(                }&rem ae >
echo(                Write-Host ''&rem af >
echo(                Write-Host 'Restarting now.'&rem ag >
echo(                return $true&rem ah >
echo(            }&rem ai >
echo(        }&rem aj >
echo(        catch {&rem ak >
echo(            $canReadKeys = $false&rem al >
echo(        }&rem am >
echo(        }&rem an >
echo(        Start-Sleep -Seconds 1&rem ao >
echo(    }&rem ap >
echo(    Write-Host ''&rem aq >
echo(    Write-Host 'Restarting now.'&rem ar >
echo(    return $true&rem as >
echo(}&rem at >
echo(&rem au >
echo(function Install-WindowsUpdateModule {&rem av >
echo(    $changed = $false&rem aw >
echo(    try {&rem ax >
echo(        if ^(-not ^(Get-Module -ListAvailable -Name PSWindowsUpdate^)^) {&rem ay >
echo(            Write-UpdateLog 'Installing the NuGet package provider.'&rem az >
echo(            Install-PackageProvider -Name NuGet -Force -Scope AllUsers -Confirm:$false ^| Out-Null&rem ba >
echo(            $repository = Get-PSRepository -Name PSGallery&rem bb >
echo(            if ^($repository.InstallationPolicy -ne 'Trusted'^) {&rem bc >
echo(                Write-UpdateLog 'Trusting PSGallery for this installation only.'&rem bd >
echo(                Set-PSRepository -Name PSGallery -InstallationPolicy Trusted&rem be >
echo(                $changed = $true&rem bf >
echo(            }&rem bg >
echo(            # The module publisher is not Microsoft, so the publisher check is skipped.&rem bh >
echo(            # The gallery policy is restored in the finally block.&rem bi >
echo(            Install-Module -Name PSWindowsUpdate -Force -AllowClobber -Scope AllUsers -Confirm:$false -SkipPublisherCheck&rem bj >
echo(            Write-UpdateLog 'PSWindowsUpdate is installed.'&rem bk >
echo(        }&rem bl >
echo(        Import-Module PSWindowsUpdate -Force -ErrorAction Stop&rem bm >
echo(    }&rem bn >
echo(    finally {&rem bo >
echo(        if ^($changed^) {&rem bp >
echo(            Set-PSRepository -Name PSGallery -InstallationPolicy Untrusted&rem bq >
echo(            Write-UpdateLog 'PSGallery was set back to Untrusted.'&rem br >
echo(        }&rem bs >
echo(    }&rem bt >
echo(}&rem bu >
echo(&rem bv >
echo($logDir = Join-Path $env:SystemRoot 'Logs\WindowsRescue'&rem bw >
echo(if ^(-not ^(Test-Path -LiteralPath $logDir^)^) {&rem bx >
echo(    New-Item -ItemType Directory -Path $logDir -Force ^| Out-Null&rem by >
echo(}&rem bz >
echo($logPath = Join-Path $logDir ^('windows_update_{0}.log' -f ^(Get-Date -Format 'yyyyMMdd_HHmmss'^)^)&rem ca >
echo(Start-Transcript -LiteralPath $logPath -Force ^| Out-Null&rem cb >
echo($includeDrivers = $env:WINDOWSRESCUE_INCLUDE_DRIVERS -eq '1'&rem cc >
echo(try {&rem cd >
echo(    Write-UpdateLog 'Windows Update starting.'&rem ce >
echo(    Install-WindowsUpdateModule&rem cf >
echo(    $search = @{ MicrosoftUpdate = $true }&rem cg >
echo(    if ^($includeDrivers^) {&rem ch >
echo(        Write-UpdateLog 'Driver updates are included.'&rem ci >
echo(    }&rem cj >
echo(    else {&rem ck >
echo(        $search['NotCategory'] = 'Drivers'&rem cl >
echo(        Write-UpdateLog 'Driver updates are excluded. Run %WR_UPD_NAME% /includedrivers to include them.'&rem cm >
echo(    }&rem cn >
echo(    $updates = @^(Get-WindowsUpdate @search^)&rem co >
echo(    if ^($updates.Count -eq 0^) {&rem cp >
echo(        Write-UpdateLog 'No updates are available.'&rem cq >
echo(        exit 0&rem cr >
echo(    }&rem cs >
echo(    Write-UpdateLog ^(^"Found {0} update^(s^).^" -f $updates.Count^)&rem ct >
echo(    foreach ^($update in $updates^) {&rem cu >
echo(        Write-UpdateLog ^(^"  - {0}^" -f $update.Title^)&rem cv >
echo(    }&rem cw >
echo(    $installResult = @^(Get-WindowsUpdate @search -Install -AcceptAll -IgnoreReboot^)&rem cx >
echo(    $restartRequired = $false&rem cy >
echo(    foreach ^($result in $installResult^) {&rem cz >
echo(        if ^($result.RebootRequired -eq $true^) {&rem da >
echo(            $restartRequired = $true&rem db >
echo(        }&rem dc >
echo(    }&rem dd >
echo(    $silentReboot = Get-WURebootStatus -Silent&rem de >
echo(    if ^($silentReboot -eq $true^) {&rem df >
echo(        $restartRequired = $true&rem dg >
echo(    }&rem dh >
echo(    if ^(-not $restartRequired^) {&rem di >
echo(        Write-UpdateLog 'No restart is required.'&rem dj >
echo(        exit 0&rem dk >
echo(    }&rem dl >
echo(    if ^(Show-RestartCountdown -Seconds 60^) {&rem dm >
echo(        Restart-Computer -Force&rem dn >
echo(    }&rem do >
echo(    exit 0&rem dp >
echo(}&rem dq >
echo(catch {&rem dr >
echo(    Write-UpdateLog ^(^"ERROR: {0}^" -f $_.Exception.Message^)&rem ds >
echo(    exit 1&rem dt >
echo(}&rem du >
echo(finally {&rem dv >
echo(    try { Stop-Transcript ^| Out-Null }&rem dw >
echo(    catch { Write-Host ^(^"Could not close the transcript: {0}^" -f $_.Exception.Message^) }&rem dx >
echo(}&rem dy >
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

