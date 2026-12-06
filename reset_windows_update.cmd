@echo off
rem Purpose: rename the Windows Update cache folders.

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
    set "WR_PS1=%TEMP%\windowsrescue_update_reset_%WR_RAND%_%RANDOM%.ps1"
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
echo(# Rename the Windows Update download folders instead of deleting them, and put&rem a >
echo(# them back if a required service cannot be started. A service that is already&rem b >
echo(# stopped is not an error.&rem c >
echo($ErrorActionPreference = 'Stop'&rem d >
echo(&rem e >
echo(function Write-RescueLog {&rem f >
echo(    param^([string]$Level, [string]$Message^)&rem g >
echo(    $line = '{0} [{1}] {2}' -f ^(Get-Date -Format 'yyyy-MM-dd HH:mm:ss'^), $Level, $Message&rem h >
echo(    Write-Host $line&rem i >
echo(    if ^($script:RescueLog^) {&rem j >
echo(        Add-Content -LiteralPath $script:RescueLog -Value $line -Encoding UTF8&rem k >
echo(    }&rem l >
echo(}&rem m >
echo(&rem n >
echo(function Stop-IfRunning {&rem o >
echo(    param^([Parameter^(Mandatory^)][string]$Name^)&rem p >
echo(    $service = Get-Service -Name $Name -ErrorAction SilentlyContinue&rem q >
echo(    if ^(-not $service^) {&rem r >
echo(        Write-RescueLog -Level 'INFO' -Message ^"Service $Name is not installed.^"&rem s >
echo(        return&rem t >
echo(    }&rem u >
echo(    if ^($service.Status -eq 'Stopped'^) {&rem v >
echo(        Write-RescueLog -Level 'INFO' -Message ^"Service $Name is already stopped.^"&rem w >
echo(        return&rem x >
echo(    }&rem y >
echo(    Stop-Service -Name $Name -Force -ErrorAction Stop&rem z >
echo(    $service.Refresh^(^)&rem aa >
echo(    if ^(^(Get-Service -Name $Name^).Status -ne 'Stopped'^) {&rem ab >
echo(        throw ^"Service $Name did not stop.^"&rem ac >
echo(    }&rem ad >
echo(    Write-RescueLog -Level 'OK' -Message ^"Stopped $Name.^"&rem ae >
echo(}&rem af >
echo(&rem ag >
echo(function Start-IfAllowed {&rem ah >
echo(    param^([Parameter^(Mandatory^)][string]$Name^)&rem ai >
echo(    $service = Get-Service -Name $Name -ErrorAction SilentlyContinue&rem aj >
echo(    if ^(-not $service^) {&rem ak >
echo(        return $true&rem al >
echo(    }&rem am >
echo(    if ^($service.StartType -eq 'Disabled'^) {&rem an >
echo(        Write-RescueLog -Level 'WARN' -Message ^"Service $Name is disabled, so it was not started.^"&rem ao >
echo(        return $true&rem ap >
echo(    }&rem aq >
echo(    if ^($service.Status -eq 'Running'^) {&rem ar >
echo(        Write-RescueLog -Level 'OK' -Message ^"Service $Name is already running.^"&rem as >
echo(        return $true&rem at >
echo(    }&rem au >
echo(    try {&rem av >
echo(        Start-Service -Name $Name -ErrorAction Stop&rem aw >
echo(    }&rem ax >
echo(    catch {&rem ay >
echo(        Write-RescueLog -Level 'ERROR' -Message ^(^"Could not start {0}: {1}^" -f $Name, $_.Exception.Message^)&rem az >
echo(        return $false&rem ba >
echo(    }&rem bb >
echo(    if ^(^(Get-Service -Name $Name^).Status -ne 'Running'^) {&rem bc >
echo(        Write-RescueLog -Level 'ERROR' -Message ^"Service $Name did not reach Running.^"&rem bd >
echo(        return $false&rem be >
echo(    }&rem bf >
echo(    Write-RescueLog -Level 'OK' -Message ^"Started $Name.^"&rem bg >
echo(    return $true&rem bh >
echo(}&rem bi >
echo(&rem bj >
echo(function Rename-UpdateFolder {&rem bk >
echo(    param^([Parameter^(Mandatory^)][string]$Path^)&rem bl >
echo(    if ^(-not ^(Test-Path -LiteralPath $Path^)^) {&rem bm >
echo(        Write-RescueLog -Level 'INFO' -Message ^"Folder is already absent: $Path^"&rem bn >
echo(        return $null&rem bo >
echo(    }&rem bp >
echo(    $stamp = Get-Date -Format 'yyyyMMdd_HHmmss'&rem bq >
echo(    $leaf = Split-Path -Path $Path -Leaf&rem br >
echo(    $destination = '{0}.old_{1}' -f $Path, $stamp&rem bs >
echo(    if ^(Test-Path -LiteralPath $destination^) {&rem bt >
echo(        throw ^"A backup folder already exists: $destination^"&rem bu >
echo(    }&rem bv >
echo(    Rename-Item -LiteralPath $Path -NewName ^('{0}.old_{1}' -f $leaf, $stamp^) -ErrorAction Stop&rem bw >
echo(    Write-RescueLog -Level 'OK' -Message ^"Renamed $Path to $destination^"&rem bx >
echo(    return $destination&rem by >
echo(}&rem bz >
echo(&rem ca >
echo(function Restore-UpdateFolder {&rem cb >
echo(    param^([string]$Backup, [string]$Original^)&rem cc >
echo(    if ^(-not $Backup -or -not ^(Test-Path -LiteralPath $Backup^)^) {&rem cd >
echo(        return&rem ce >
echo(    }&rem cf >
echo(    if ^(Test-Path -LiteralPath $Original^) {&rem cg >
echo(        Write-RescueLog -Level 'WARN' -Message ^"Left the backup in place because $Original already exists: $Backup^"&rem ch >
echo(        return&rem ci >
echo(    }&rem cj >
echo(    Rename-Item -LiteralPath $Backup -NewName ^(Split-Path -Path $Original -Leaf^) -ErrorAction Stop&rem ck >
echo(    Write-RescueLog -Level 'OK' -Message ^"Restored $Original^"&rem cl >
echo(}&rem cm >
echo(&rem cn >
echo($dir = Join-Path $env:SystemRoot 'Logs\WindowsRescue'&rem co >
echo(if ^(-not ^(Test-Path -LiteralPath $dir^)^) {&rem cp >
echo(    New-Item -ItemType Directory -Path $dir -Force ^| Out-Null&rem cq >
echo(}&rem cr >
echo($script:RescueLog = Join-Path $dir ^('windowsupdate_reset_{0}.log' -f ^(Get-Date -Format 'yyyyMMdd_HHmmss'^)^)&rem cs >
echo(Write-RescueLog -Level 'INFO' -Message 'Windows Update reset started. Download folders are renamed, not deleted.'&rem ct >
echo(&rem cu >
echo(try {&rem cv >
echo(    $jobs = @^(Get-BitsTransfer -AllUsers -ErrorAction SilentlyContinue^)&rem cw >
echo(    foreach ^($job in $jobs^) {&rem cx >
echo(        Remove-BitsTransfer -BitsJob $job -Confirm:$false -ErrorAction SilentlyContinue&rem cy >
echo(    }&rem cz >
echo(    Write-RescueLog -Level 'INFO' -Message ^(^"BITS jobs removed: {0}^" -f $jobs.Count^)&rem da >
echo(}&rem db >
echo(catch {&rem dc >
echo(    Write-RescueLog -Level 'WARN' -Message ^(^"BITS job cleanup failed: {0}^" -f $_.Exception.Message^)&rem dd >
echo(}&rem de >
echo(&rem df >
echo($services = @^('wuauserv', 'bits', 'cryptsvc', 'msiserver'^)&rem dg >
echo(try {&rem dh >
echo(    foreach ^($serviceName in $services^) {&rem di >
echo(        Stop-IfRunning -Name $serviceName&rem dj >
echo(    }&rem dk >
echo(}&rem dl >
echo(catch {&rem dm >
echo(    Write-RescueLog -Level 'ERROR' -Message ^(^"A service could not be stopped, so no folders were renamed: {0}^" -f $_.Exception.Message^)&rem dn >
echo(    foreach ^($serviceName in $services^) {&rem do >
echo(        [void]^(Start-IfAllowed -Name $serviceName^)&rem dp >
echo(    }&rem dq >
echo(    exit 1&rem dr >
echo(}&rem ds >
echo(&rem dt >
echo($queue = Join-Path $env:ALLUSERSPROFILE 'Microsoft\Network\Downloader'&rem du >
echo(if ^(Test-Path -LiteralPath $queue^) {&rem dv >
echo(    Get-ChildItem -LiteralPath $queue -Filter 'qmgr*.dat' -Force -ErrorAction SilentlyContinue ^| ForEach-Object {&rem dw >
echo(        try {&rem dx >
echo(            Remove-Item -LiteralPath $_.FullName -Force -ErrorAction Stop&rem dy >
echo(            Write-RescueLog -Level 'OK' -Message ^(^"Removed {0}^" -f $_.FullName^)&rem dz >
echo(        }&rem ea >
echo(        catch {&rem eb >
echo(            Write-RescueLog -Level 'WARN' -Message ^(^"Could not remove {0}: {1}^" -f $_.FullName, $_.Exception.Message^)&rem ec >
echo(        }&rem ed >
echo(    }&rem ee >
echo(}&rem ef >
echo(&rem eg >
echo($software = Join-Path $env:SystemRoot 'SoftwareDistribution'&rem eh >
echo($catalog = Join-Path $env:SystemRoot 'System32\catroot2'&rem ei >
echo($softwareBackup = $null&rem ej >
echo($catalogBackup = $null&rem ek >
echo(try {&rem el >
echo(    $softwareBackup = Rename-UpdateFolder -Path $software&rem em >
echo(    $catalogBackup = Rename-UpdateFolder -Path $catalog&rem en >
echo(}&rem eo >
echo(catch {&rem ep >
echo(    Write-RescueLog -Level 'ERROR' -Message ^(^"Rename failed: {0}^" -f $_.Exception.Message^)&rem eq >
echo(    Restore-UpdateFolder -Backup $catalogBackup -Original $catalog&rem er >
echo(    Restore-UpdateFolder -Backup $softwareBackup -Original $software&rem es >
echo(    foreach ^($serviceName in $services^) {&rem et >
echo(        [void]^(Start-IfAllowed -Name $serviceName^)&rem eu >
echo(    }&rem ev >
echo(    exit 1&rem ew >
echo(}&rem ex >
echo(&rem ey >
echo($startFailed = $false&rem ez >
echo(foreach ^($serviceName in @^('cryptsvc', 'bits', 'wuauserv', 'msiserver'^)^) {&rem fa >
echo(    if ^(-not ^(Start-IfAllowed -Name $serviceName^)^) {&rem fb >
echo(        $startFailed = $true&rem fc >
echo(    }&rem fd >
echo(}&rem fe >
echo(if ^($startFailed^) {&rem ff >
echo(    Write-RescueLog -Level 'ERROR' -Message 'A required service did not start. Restoring the renamed folders.'&rem fg >
echo(    foreach ^($serviceName in $services^) {&rem fh >
echo(        try {&rem fi >
echo(            Stop-IfRunning -Name $serviceName&rem fj >
echo(        }&rem fk >
echo(        catch {&rem fl >
echo(            Write-RescueLog -Level 'WARN' -Message ^(^"Could not stop {0} before restoring the update folders: {1}^" -f $serviceName, $_.Exception.Message^)&rem fm >
echo(        }&rem fn >
echo(    }&rem fo >
echo(    Restore-UpdateFolder -Backup $catalogBackup -Original $catalog&rem fp >
echo(    Restore-UpdateFolder -Backup $softwareBackup -Original $software&rem fq >
echo(    foreach ^($serviceName in @^('cryptsvc', 'bits', 'wuauserv', 'msiserver'^)^) {&rem fr >
echo(        [void]^(Start-IfAllowed -Name $serviceName^)&rem fs >
echo(    }&rem ft >
echo(    exit 1&rem fu >
echo(}&rem fv >
echo(&rem fw >
echo(Write-RescueLog -Level 'OK' -Message 'Windows Update components were reset. Restart Windows before the next update check.'&rem fx >
echo(Write-RescueLog -Level 'INFO' -Message ^(^"Log: {0}^" -f $script:RescueLog^)&rem fy >
echo(exit 0&rem fz >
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

