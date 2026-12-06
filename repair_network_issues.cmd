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
    set "WR_PS1=%TEMP%\windowsrescue_network_%RANDOM%_%RANDOM%.ps1"
)
call :write_ps1
if errorlevel 1 exit /b 1
if defined WINDOWSRESCUE_EXTRACT exit /b 0

"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File "%WR_PS1%"
set "RC=%ERRORLEVEL%"
del /f /q "%WR_PS1%" >nul 2>&1
call :pause_end
exit /b %RC%

:write_ps1
setlocal DisableDelayedExpansion
(
echo(# Safe network repairs: flush DNS, start the DNS client if it is stopped, and
echo(# renew leases on adapters that are actually using DHCP. Proxy, DNS server,
echo(# Winsock, and TCP/IP settings are reported and left alone.
echo($ErrorActionPreference = 'Stop'
echo(
echo(function Start-RescueLog {
echo(    $dir = Join-Path $env:SystemRoot 'Logs\WindowsRescue'
echo(    if (-not (Test-Path -LiteralPath $dir^)^) {
echo(        New-Item -ItemType Directory -Path $dir -Force ^| Out-Null
echo(    }
echo(    $script:RescueLog = Join-Path $dir ('network_{0}.log' -f (Get-Date -Format 'yyyyMMdd_HHmmss'^)^)
echo(}
echo(
echo(function Write-RescueLog {
echo(    param(
echo(        [Parameter(Mandatory^)][string]$Level,
echo(        [Parameter(Mandatory^)][string]$Message
echo(    ^)
echo(    $line = '{0} [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'^), $Level, $Message
echo(    Write-Host $line
echo(    if ($script:RescueLog^) {
echo(        Add-Content -LiteralPath $script:RescueLog -Value $line -Encoding UTF8
echo(    }
echo(}
echo(
echo(function Invoke-Native {
echo(    param(
echo(        [Parameter(Mandatory^)][string]$FilePath,
echo(        [Parameter(Mandatory^)][string[]]$ArgumentList
echo(    ^)
echo(    $output = ^& $FilePath @ArgumentList 2^>^&1 ^| ForEach-Object { [string]$_ }
echo(    return [pscustomobject]@{
echo(        ExitCode = $LASTEXITCODE
echo(        Output   = ($output -join [Environment]::NewLine^)
echo(    }
echo(}
echo(
echo(Start-RescueLog
echo($failed = $false
echo(Write-RescueLog -Level 'INFO' -Message 'Network repair started. DNS servers, proxy, Winsock, and the TCP/IP stack are not changed.'
echo(
echo($flush = Invoke-Native -FilePath ^"$env:SystemRoot\System32\ipconfig.exe^" -ArgumentList @('/flushdns'^)
echo(if ($flush.ExitCode -eq 0^) {
echo(    Write-RescueLog -Level 'OK' -Message 'DNS resolver cache flushed.'
echo(}
echo(else {
echo(    $failed = $true
echo(    Write-RescueLog -Level 'ERROR' -Message (^"ipconfig /flushdns failed with exit code {0}.^" -f $flush.ExitCode^)
echo(}
echo(
echo(try {
echo(    $dnsClient = Get-Service -Name 'Dnscache' -ErrorAction Stop
echo(    if ($dnsClient.Status -eq 'Running'^) {
echo(        Write-RescueLog -Level 'OK' -Message 'DNS Client service is running.'
echo(    }
echo(    elseif ($dnsClient.StartType -eq 'Disabled'^) {
echo(        Write-RescueLog -Level 'WARN' -Message 'DNS Client service is disabled. It was not started.'
echo(    }
echo(    else {
echo(        Start-Service -Name 'Dnscache' -ErrorAction Stop
echo(        Write-RescueLog -Level 'OK' -Message 'DNS Client service started.'
echo(    }
echo(}
echo(catch {
echo(    $failed = $true
echo(    Write-RescueLog -Level 'ERROR' -Message (^"DNS Client service check failed: {0}^" -f $_.Exception.Message^)
echo(}
echo(
echo(try {
echo(    $dhcpInterfaces = @(Get-NetIPInterface -AddressFamily IPv4 -ErrorAction Stop ^| Where-Object {
echo(            $_.Dhcp -eq 'Enabled' -and $_.ConnectionState -eq 'Connected'
echo(        }^)
echo(    if ($dhcpInterfaces.Count -eq 0^) {
echo(        Write-RescueLog -Level 'INFO' -Message 'No connected IPv4 adapter is using DHCP. No lease was renewed.'
echo(    }
echo(    foreach ($iface in $dhcpInterfaces^) {
echo(        $renew = Invoke-Native -FilePath ^"$env:SystemRoot\System32\ipconfig.exe^" -ArgumentList @('/renew', [string]$iface.InterfaceAlias^)
echo(        if ($renew.ExitCode -eq 0^) {
echo(            Write-RescueLog -Level 'OK' -Message (^"Renewed the DHCP lease on {0}.^" -f $iface.InterfaceAlias^)
echo(        }
echo(        else {
echo(            $failed = $true
echo(            Write-RescueLog -Level 'ERROR' -Message (^"DHCP renew failed on {0} with exit code {1}.^" -f $iface.InterfaceAlias, $renew.ExitCode^)
echo(        }
echo(    }
echo(}
echo(catch {
echo(    $failed = $true
echo(    Write-RescueLog -Level 'ERROR' -Message (^"Could not inspect DHCP adapters: {0}^" -f $_.Exception.Message^)
echo(}
echo(
echo(try {
echo(    $disabledProfiles = @(Get-NetFirewallProfile -ErrorAction Stop ^| Where-Object { $_.Enabled -ne $true }^)
echo(    if ($disabledProfiles.Count -eq 0^) {
echo(        Write-RescueLog -Level 'OK' -Message 'Windows Firewall is enabled for every profile.'
echo(    }
echo(    else {
echo(        $names = ($disabledProfiles ^| ForEach-Object { $_.Name }^) -join ', '
echo(        Write-RescueLog -Level 'INFO' -Message (^"Firewall profile off (not changed^): {0}^" -f $names^)
echo(    }
echo(}
echo(catch {
echo(    Write-RescueLog -Level 'WARN' -Message (^"Could not read firewall profiles: {0}^" -f $_.Exception.Message^)
echo(}
echo(
echo(try {
echo(    $proxy = Get-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -Name 'ProxyEnable' -ErrorAction SilentlyContinue
echo(    if ($proxy -and [int]$proxy.ProxyEnable -eq 1^) {
echo(        Write-RescueLog -Level 'INFO' -Message 'A user proxy is enabled. It was left in place.'
echo(    }
echo(    else {
echo(        Write-RescueLog -Level 'OK' -Message 'No user-level proxy is enabled.'
echo(    }
echo(}
echo(catch {
echo(    Write-RescueLog -Level 'WARN' -Message (^"Could not read proxy settings: {0}^" -f $_.Exception.Message^)
echo(}
echo(
echo($ping = Invoke-Native -FilePath ^"$env:SystemRoot\System32\ping.exe^" -ArgumentList @('-n', '1', '-w', '2000', '1.1.1.1'^)
echo(if ($ping.ExitCode -eq 0^) {
echo(    Write-RescueLog -Level 'OK' -Message 'A test packet reached 1.1.1.1.'
echo(}
echo(else {
echo(    Write-RescueLog -Level 'INFO' -Message '1.1.1.1 did not answer. DNS servers were not changed.'
echo(}
echo(
echo(Write-RescueLog -Level 'INFO' -Message (^"Log: {0}^" -f $script:RescueLog^)
echo(if ($failed^) { exit 1 }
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

