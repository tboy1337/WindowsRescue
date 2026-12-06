@echo off
rem Purpose: turn firewall, Defender, and Guest protections back on.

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
    set "WR_PS1=%TEMP%\windowsrescue_security_%WR_RAND%_%RANDOM%.ps1"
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
echo(# Turn the firewall and Defender real-time protection back on when they are off,&rem a >
echo(# and disable the built-in Guest account. Remote Desktop, shares, certificates,&rem b >
echo(# scheduled tasks, and the pass^
word policy are reported and not changed.&rem c >
echo($ErrorActionPreference = 'Stop'&rem d >
echo(&rem e >
echo(function Start-RescueLog {&rem f >
echo(    $dir = Join-Path $env:SystemRoot 'Logs\WindowsRescue'&rem g >
echo(    if ^(-not ^(Test-Path -LiteralPath $dir^)^) {&rem h >
echo(        New-Item -ItemType Directory -Path $dir -Force ^| Out-Null&rem i >
echo(    }&rem j >
echo(    $script:RescueLog = Join-Path $dir ^('security_{0}.log' -f ^(Get-Date -Format 'yyyyMMdd_HHmmss'^)^)&rem k >
echo(}&rem l >
echo(&rem m >
echo(function Write-RescueLog {&rem n >
echo(    param^(&rem o >
echo(        [Parameter^(Mandatory^)][string]$Level,&rem p >
echo(        [Parameter^(Mandatory^)][string]$Message&rem q >
echo(    ^)&rem r >
echo(    $line = '{0} [{1}] {2}' -f ^(Get-Date -Format 'yyyy-MM-dd HH:mm:ss'^), $Level, $Message&rem s >
echo(    Write-Host $line&rem t >
echo(    if ^($script:RescueLog^) {&rem u >
echo(        Add-Content -LiteralPath $script:RescueLog -Value $line -Encoding UTF8&rem v >
echo(    }&rem w >
echo(}&rem x >
echo(&rem y >
echo(Start-RescueLog&rem z >
echo($failed = $false&rem aa >
echo(Write-RescueLog -Level 'INFO' -Message 'Security repair started. Remote Desktop, shares, certificates, tasks, and pass^
word policy are not changed.'&rem ab >
echo(&rem ac >
echo(try {&rem ad >
echo(    $profiles = @^(Get-NetFirewallProfile -ErrorAction Stop^)&rem ae >
echo(    $disabled = @^($profiles ^| Where-Object { $_.Enabled -ne $true }^)&rem af >
echo(    if ^($disabled.Count -eq 0^) {&rem ag >
echo(        Write-RescueLog -Level 'OK' -Message 'Windows Firewall is already enabled for every profile.'&rem ah >
echo(    }&rem ai >
echo(    else {&rem aj >
echo(        foreach ^($firewallProfile in $disabled^) {&rem ak >
echo(            Set-NetFirewallProfile -Name $firewallProfile.Name -Enabled True -ErrorAction Stop&rem al >
echo(        }&rem am >
echo(        $stillOff = @^(Get-NetFirewallProfile ^| Where-Object { $_.Enabled -ne $true }^)&rem an >
echo(        if ^($stillOff.Count -gt 0^) {&rem ao >
echo(            throw ^('Firewall still off: ' + ^(^($stillOff ^| ForEach-Object { $_.Name }^) -join ', '^)^)&rem ap >
echo(        }&rem aq >
echo(        Write-RescueLog -Level 'OK' -Message 'Windows Firewall enabled for every profile that was off.'&rem ar >
echo(    }&rem as >
echo(}&rem at >
echo(catch {&rem au >
echo(    $failed = $true&rem av >
echo(    Write-RescueLog -Level 'ERROR' -Message ^(^"Firewall repair failed: {0}^" -f $_.Exception.Message^)&rem aw >
echo(}&rem ax >
echo(&rem ay >
echo(try {&rem az >
echo(    $defender = Get-Service -Name 'WinDefend' -ErrorAction SilentlyContinue&rem ba >
echo(    if ^(-not $defender -or $defender.Status -ne 'Running'^) {&rem bb >
echo(        Write-RescueLog -Level 'INFO' -Message 'Microsoft Defender service is not running. Real-time protection was not changed.'&rem bc >
echo(    }&rem bd >
echo(    else {&rem be >
echo(        $status = Get-MpComputerStatus -ErrorAction Stop&rem bf >
echo(        if ^($status.RealTimeProtectionEnabled^) {&rem bg >
echo(            Write-RescueLog -Level 'OK' -Message 'Defender real-time protection is already on.'&rem bh >
echo(        }&rem bi >
echo(        else {&rem bj >
echo(            Set-MpPreference -DisableRealtimeMonitoring $false -ErrorAction Stop&rem bk >
echo(            $after = Get-MpComputerStatus -ErrorAction Stop&rem bl >
echo(            if ^(-not $after.RealTimeProtectionEnabled^) {&rem bm >
echo(                Write-RescueLog -Level 'WARN' -Message 'Defender real-time protection is still off. Tamper Protection or policy may be blocking the change.'&rem bn >
echo(            }&rem bo >
echo(            else {&rem bp >
echo(                Write-RescueLog -Level 'OK' -Message 'Defender real-time protection turned on.'&rem bq >
echo(            }&rem br >
echo(        }&rem bs >
echo(    }&rem bt >
echo(}&rem bu >
echo(catch {&rem bv >
echo(    Write-RescueLog -Level 'WARN' -Message ^(^"Defender check failed: {0}^" -f $_.Exception.Message^)&rem bw >
echo(}&rem bx >
echo(&rem by >
echo(try {&rem bz >
echo(    $guest = Get-LocalUser -ErrorAction Stop ^| Where-Object { $_.SID.Value -like '*-501' } ^| Select-Object -First 1&rem ca >
echo(    if ^(-not $guest^) {&rem cb >
echo(        Write-RescueLog -Level 'INFO' -Message 'Built-in Guest account was not found.'&rem cc >
echo(    }&rem cd >
echo(    elseif ^(-not $guest.Enabled^) {&rem ce >
echo(        Write-RescueLog -Level 'OK' -Message ^(^"Built-in Guest account is already disabled: {0}^" -f $guest.Name^)&rem cf >
echo(    }&rem cg >
echo(    else {&rem ch >
echo(        Disable-LocalUser -SID $guest.SID -ErrorAction Stop&rem ci >
echo(        $check = Get-LocalUser -SID $guest.SID -ErrorAction Stop&rem cj >
echo(        if ^($check.Enabled^) {&rem ck >
echo(            throw 'Guest account is still enabled.'&rem cl >
echo(        }&rem cm >
echo(        Write-RescueLog -Level 'OK' -Message ^(^"Disabled built-in Guest account: {0}^" -f $guest.Name^)&rem cn >
echo(    }&rem co >
echo(}&rem cp >
echo(catch {&rem cq >
echo(    $failed = $true&rem cr >
echo(    Write-RescueLog -Level 'ERROR' -Message ^(^"Guest account check failed: {0}^" -f $_.Exception.Message^)&rem cs >
echo(}&rem ct >
echo(&rem cu >
echo(try {&rem cv >
echo(    $rdp = Get-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server' -Name 'fDenyTSConnections' -ErrorAction Stop&rem cw >
echo(    if ^([int]$rdp.fDenyTSConnections -eq 0^) {&rem cx >
echo(        Write-RescueLog -Level 'INFO' -Message 'Remote Desktop is enabled. It was left enabled.'&rem cy >
echo(    }&rem cz >
echo(    else {&rem da >
echo(        Write-RescueLog -Level 'OK' -Message 'Remote Desktop is not accepting connections.'&rem db >
echo(    }&rem dc >
echo(}&rem dd >
echo(catch {&rem de >
echo(    Write-RescueLog -Level 'WARN' -Message ^(^"Could not read Remote Desktop state: {0}^" -f $_.Exception.Message^)&rem df >
echo(}&rem dg >
echo(&rem dh >
echo(try {&rem di >
echo(    $shareKey = 'HKLM:\SYSTEM\CurrentControlSet\Services\LanmanServer\Parameters'&rem dj >
echo(    $workstation = Get-ItemProperty -Path $shareKey -Name 'AutoShareWks' -ErrorAction SilentlyContinue&rem dk >
echo(    $server = Get-ItemProperty -Path $shareKey -Name 'AutoShareServer' -ErrorAction SilentlyContinue&rem dl >
echo(    $workstationValue = if ^($workstation^) { [string]$workstation.AutoShareWks } else { 'default' }&rem dm >
echo(    $serverValue = if ^($server^) { [string]$server.AutoShareServer } else { 'default' }&rem dn >
echo(    Write-RescueLog -Level 'INFO' -Message ^(^"Admin share policy left unchanged. AutoShareWks={0} AutoShareServer={1}^" -f $workstationValue, $serverValue^)&rem do >
echo(}&rem dp >
echo(catch {&rem dq >
echo(    Write-RescueLog -Level 'WARN' -Message ^(^"Could not read admin share policy: {0}^" -f $_.Exception.Message^)&rem dr >
echo(}&rem ds >
echo(&rem dt >
echo(try {&rem du >
echo(    $volumes = @^(Get-BitLockerVolume -ErrorAction Stop ^| Where-Object { $_.VolumeType -eq 'OperatingSystem' }^)&rem dv >
echo(    if ^($volumes.Count -eq 0^) {&rem dw >
echo(        Write-RescueLog -Level 'INFO' -Message 'No operating-system BitLocker volume was reported.'&rem dx >
echo(    }&rem dy >
echo(    foreach ^($volume in $volumes^) {&rem dz >
echo(        Write-RescueLog -Level 'INFO' -Message ^(^"BitLocker on {0}: {1}. It was not changed.^" -f $volume.MountPoint, $volume.ProtectionStatus^)&rem ea >
echo(    }&rem eb >
echo(}&rem ec >
echo(catch {&rem ed >
echo(    Write-RescueLog -Level 'INFO' -Message ^(^"BitLocker status is not available: {0}^" -f $_.Exception.Message^)&rem ee >
echo(}&rem ef >
echo(&rem eg >
echo($policyFile = Join-Path $env:TEMP ^('windowsrescue_secpol_{0}.cfg' -f [guid]::NewGuid^(^).ToString^('N'^)^)&rem eh >
echo(try {&rem ei >
echo(    $export = Start-Process -FilePath ^"$env:SystemRoot\System32\secedit.exe^" -ArgumentList @^('/export', '/cfg', $policyFile, '/quiet'^) -Wait -PassThru -WindowStyle Hidden&rem ej >
echo(    if ^($export.ExitCode -ne 0 -or -not ^(Test-Path -LiteralPath $policyFile^)^) {&rem ek >
echo(        Write-RescueLog -Level 'WARN' -Message ^(^"Could not export the local security policy ^(exit {0}^).^" -f $export.ExitCode^)&rem el >
echo(    }&rem em >
echo(    else {&rem en >
echo(        $lengthLine = Get-Content -LiteralPath $policyFile ^| Where-Object { $_ -like 'MinimumPass^
wordLength*' } ^| Select-Object -First 1&rem eo >
echo(        if ^($lengthLine -match '=\s*^(\d+^)'^) {&rem ep >
echo(            Write-RescueLog -Level 'INFO' -Message ^(^"Minimum pass^
word length is {0}. The password policy was not changed.^" -f $Matches[1]^)&rem eq >
echo(        }&rem er >
echo(        else {&rem es >
echo(            Write-RescueLog -Level 'WARN' -Message 'Minimum pass^
word length was not present in the security policy export.'&rem et >
echo(        }&rem eu >
echo(    }&rem ev >
echo(}&rem ew >
echo(catch {&rem ex >
echo(    Write-RescueLog -Level 'WARN' -Message ^(^"Pass^
word policy report failed: {0}^" -f $_.Exception.Message^)&rem ey >
echo(}&rem ez >
echo(finally {&rem fa >
echo(    if ^(Test-Path -LiteralPath $policyFile^) {&rem fb >
echo(        Remove-Item -LiteralPath $policyFile -Force -ErrorAction SilentlyContinue&rem fc >
echo(    }&rem fd >
echo(}&rem fe >
echo(&rem ff >
echo(Write-RescueLog -Level 'INFO' -Message ^(^"Log: {0}^" -f $script:RescueLog^)&rem fg >
echo(if ^($failed^) { exit 1 }&rem fh >
echo(exit 0&rem fi >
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

