@echo off
rem Purpose: flush DNS, renew DHCP, and report network blockers.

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
    set "WR_PS1=%TEMP%\windowsrescue_network_%WR_RAND%_%RANDOM%.ps1"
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
set /a WR_PING_MS=2000
(
echo(# Safe network repairs: flush DNS, start the DNS client if it is stopped, and&rem a >
echo(# renew leases on adapters that are actually using DHCP. Proxy, DNS server,&rem b >
echo(# Winsock, and TCP/IP settings are reported and left alone.&rem c >
echo($ErrorActionPreference = 'Stop'&rem d >
echo(&rem e >
echo(function Start-RescueLog {&rem f >
echo(    $dir = Join-Path $env:SystemRoot 'Logs\WindowsRescue'&rem g >
echo(    if ^(-not ^(Test-Path -LiteralPath $dir^)^) {&rem h >
echo(        New-Item -ItemType Directory -Path $dir -Force ^| Out-Null&rem i >
echo(    }&rem j >
echo(    $script:RescueLog = Join-Path $dir ^('network_{0}.log' -f ^(Get-Date -Format 'yyyyMMdd_HHmmss'^)^)&rem k >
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
echo(function Invoke-Native {&rem z >
echo(    param^(&rem aa >
echo(        [Parameter^(Mandatory^)][string]$FilePath,&rem ab >
echo(        [Parameter^(Mandatory^)][string[]]$ArgumentList&rem ac >
echo(    ^)&rem ad >
echo(    $output = ^& $FilePath @ArgumentList 2^>^&1 ^| ForEach-Object { [string]$_ }
echo(    return [pscustomobject]@{&rem ae >
echo(        ExitCode = $LASTEXITCODE&rem af >
echo(        Output   = ^($output -join [Environment]::NewLine^)&rem ag >
echo(    }&rem ah >
echo(}&rem ai >
echo(&rem aj >
echo(Start-RescueLog&rem ak >
echo($failed = $false&rem al >
echo(Write-RescueLog -Level 'INFO' -Message 'Network repair started. DNS servers, proxy, Winsock, and the TCP/IP stack are not changed.'&rem am >
echo(&rem an >
echo($flush = Invoke-Native -FilePath ^"$env:SystemRoot\System32\ipconfig.exe^" -ArgumentList @^('/flushdns'^)&rem ao >
echo(if ^($flush.ExitCode -eq 0^) {&rem ap >
echo(    Write-RescueLog -Level 'OK' -Message 'DNS resolver cache flushed.'&rem aq >
echo(}&rem ar >
echo(else {&rem as >
echo(    $failed = $true&rem at >
echo(    Write-RescueLog -Level 'ERROR' -Message ^(^"ipconfig /flushdns failed with exit code {0}.^" -f $flush.ExitCode^)&rem au >
echo(}&rem av >
echo(&rem aw >
echo(try {&rem ax >
echo(    $dnsClient = Get-Service -Name 'Dnscache' -ErrorAction Stop&rem ay >
echo(    if ^($dnsClient.Status -eq 'Running'^) {&rem az >
echo(        Write-RescueLog -Level 'OK' -Message 'DNS Client service is running.'&rem ba >
echo(    }&rem bb >
echo(    elseif ^($dnsClient.StartType -eq 'Disabled'^) {&rem bc >
echo(        Write-RescueLog -Level 'WARN' -Message 'DNS Client service is disabled. It was not started.'&rem bd >
echo(    }&rem be >
echo(    else {&rem bf >
echo(        Start-Service -Name 'Dnscache' -ErrorAction Stop&rem bg >
echo(        Write-RescueLog -Level 'OK' -Message 'DNS Client service started.'&rem bh >
echo(    }&rem bi >
echo(}&rem bj >
echo(catch {&rem bk >
echo(    $failed = $true&rem bl >
echo(    Write-RescueLog -Level 'ERROR' -Message ^(^"DNS Client service check failed: {0}^" -f $_.Exception.Message^)&rem bm >
echo(}&rem bn >
echo(&rem bo >
echo(try {&rem bp >
echo(    $dhcpInterfaces = @^(Get-NetIPInterface -AddressFamily IPv4 -ErrorAction Stop ^| Where-Object {&rem bq >
echo(            $_.Dhcp -eq 'Enabled' -and $_.ConnectionState -eq 'Connected'&rem br >
echo(        }^)&rem bs >
echo(    if ^($dhcpInterfaces.Count -eq 0^) {&rem bt >
echo(        Write-RescueLog -Level 'INFO' -Message 'No connected IPv4 adapter is using DHCP. No lease was renewed.'&rem bu >
echo(    }&rem bv >
echo(    foreach ^($iface in $dhcpInterfaces^) {&rem bw >
echo(        $renew = Invoke-Native -FilePath ^"$env:SystemRoot\System32\ipconfig.exe^" -ArgumentList @^('/renew', [string]$iface.InterfaceAlias^)&rem bx >
echo(        if ^($renew.ExitCode -eq 0^) {&rem by >
echo(            Write-RescueLog -Level 'OK' -Message ^(^"Renewed the DHCP lease on {0}.^" -f $iface.InterfaceAlias^)&rem bz >
echo(        }&rem ca >
echo(        else {&rem cb >
echo(            $failed = $true&rem cc >
echo(            Write-RescueLog -Level 'ERROR' -Message ^(^"DHCP renew failed on {0} with exit code {1}.^" -f $iface.InterfaceAlias, $renew.ExitCode^)&rem cd >
echo(        }&rem ce >
echo(    }&rem cf >
echo(}&rem cg >
echo(catch {&rem ch >
echo(    $failed = $true&rem ci >
echo(    Write-RescueLog -Level 'ERROR' -Message ^(^"Could not inspect DHCP adapters: {0}^" -f $_.Exception.Message^)&rem cj >
echo(}&rem ck >
echo(&rem cl >
echo(try {&rem cm >
echo(    $disabledProfiles = @^(Get-NetFirewallProfile -ErrorAction Stop ^| Where-Object { $_.Enabled -ne $true }^)&rem cn >
echo(    if ^($disabledProfiles.Count -eq 0^) {&rem co >
echo(        Write-RescueLog -Level 'OK' -Message 'Windows Firewall is enabled for every profile.'&rem cp >
echo(    }&rem cq >
echo(    else {&rem cr >
echo(        $names = ^($disabledProfiles ^| ForEach-Object { $_.Name }^) -join ', '&rem cs >
echo(        Write-RescueLog -Level 'INFO' -Message ^(^"Firewall profile off ^(not changed^): {0}^" -f $names^)&rem ct >
echo(    }&rem cu >
echo(}&rem cv >
echo(catch {&rem cw >
echo(    Write-RescueLog -Level 'WARN' -Message ^(^"Could not read firewall profiles: {0}^" -f $_.Exception.Message^)&rem cx >
echo(}&rem cy >
echo(&rem cz >
echo(try {&rem da >
echo(    $proxy = Get-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -Name 'ProxyEnable' -ErrorAction SilentlyContinue&rem db >
echo(    if ^($proxy -and [int]$proxy.ProxyEnable -eq 1^) {&rem dc >
echo(        Write-RescueLog -Level 'INFO' -Message 'A user proxy is enabled. It was left in place.'&rem dd >
echo(    }&rem de >
echo(    else {&rem df >
echo(        Write-RescueLog -Level 'OK' -Message 'No user-level proxy is enabled.'&rem dg >
echo(    }&rem dh >
echo(}&rem di >
echo(catch {&rem dj >
echo(    Write-RescueLog -Level 'WARN' -Message ^(^"Could not read proxy settings: {0}^" -f $_.Exception.Message^)&rem dk >
echo(}&rem dl >
echo(&rem dm >
echo($ping = Invoke-Native -FilePath ^"$env:SystemRoot\System32\ping.exe^" -ArgumentList @^('-n', '1', '-w', '%WR_PING_MS%', '1.1.1.1'^)&rem dn >
echo(if ^($ping.ExitCode -eq 0^) {&rem do >
echo(    Write-RescueLog -Level 'OK' -Message 'A test packet reached 1.1.1.1.'&rem dp >
echo(}&rem dq >
echo(else {&rem dr >
echo(    Write-RescueLog -Level 'INFO' -Message '1.1.1.1 did not answer. DNS servers were not changed.'&rem ds >
echo(}&rem dt >
echo(&rem du >
echo(Write-RescueLog -Level 'INFO' -Message ^(^"Log: {0}^" -f $script:RescueLog^)&rem dv >
echo(if ^($failed^) { exit 1 }&rem dw >
echo(exit 0&rem dx >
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

