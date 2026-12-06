@echo off
rem Purpose: flush DNS, renew DHCP, and report network blockers.
setlocal EnableExtensions DisableDelayedExpansion
set "ERRORLEVEL="
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
cd /d "%SystemRoot%\System32" || exit /b 1
if defined WINDOWSRESCUE_EXTRACT goto :extract
"%SystemRoot%\System32\fltmc.exe" >nul 2>&1
if not errorlevel 1 goto :admin_ok
"%SystemRoot%\System32\net.exe" session >nul 2>&1
if not errorlevel 1 goto :admin_ok
echo ERROR: Administrator privileges required.
exit /b 1

:admin_ok
rem Never execute an elevated helper from %TEMP%.
set "WR_BASE=%SystemRoot%\Logs"

:stage
set "WR_DIR=%WR_BASE%\WindowsRescue_stage_%RANDOM%_%RANDOM%"
md "%WR_DIR%" || exit /b 1
set "WR_PS1=%WR_DIR%\run.ps1"
call :write_ps1
if errorlevel 1 goto :failed_write
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File "%WR_PS1%"
set "RC=%ERRORLEVEL%"
goto :cleanup

:failed_write
set "RC=1"

:cleanup
if exist "%WR_PS1%" del /f /q "%WR_PS1%"
rd "%WR_DIR%" || exit /b 1
exit /b %RC%

:extract
rem The extraction gate requires this caller-supplied path.
rem LINT:IGNORE E006
set "WR_PS1=%WINDOWSRESCUE_EXTRACT%"
goto :write_ps1

rem Write the embedded PowerShell script to WR_PS1 and return its write status.
:write_ps1
(
echo(# Safe network repairs: flush DNS, start the DNS client if it is stopped, and
echo(# renew leases on adapters that are actually using DHCP. Proxy, DNS server,
echo(# Winsock, and TCP/IP settings are reported and left alone.
echo($ErrorActionPreference = 'Stop'
echo(
echo(function Start-RescueLog {
echo(    $dir = Join-Path $env:SystemRoot 'Logs\WindowsRescue'
echo(    if ^(-not ^(Test-Path -LiteralPath $dir^)^) {
echo(        New-Item -ItemType Directory -Path $dir -Force ^| Out-Null
echo(    }
echo(    $script:RescueLog = Join-Path $dir ^('network_{0}.log' -f ^(Get-Date -Format 'yyyyMMdd_HHmmss'^)^)
echo(}
echo(
echo(function Write-RescueLog {
echo(    param^(
echo(        [Parameter^(Mandatory^)][string]$Level,
echo(        [Parameter^(Mandatory^)][string]$Message
echo(    ^)
echo(    $line = '{0} [{1}] {2}' -f ^(Get-Date -Format 'yyyy-MM-dd HH:mm:ss'^), $Level, $Message
echo(    Write-Host $line
echo(    if ^($script:RescueLog^) {
echo(        Add-Content -LiteralPath $script:RescueLog -Value $line -Encoding UTF8
echo(    }
echo(}
echo(
echo(function Invoke-Native {
echo(    param^(
echo(        [Parameter^(Mandatory^)][string]$FilePath,
echo(        [Parameter^(Mandatory^)][string[]]$ArgumentList
echo(    ^)
echo(    # Leave stderr on the console: in Windows PowerShell 5.1, redirecting it
echo(    # into the pipeline under Stop can abort before the exit code is read.
echo(    $output = ^& $FilePath @ArgumentList
echo(    return [pscustomobject]@{
echo(        ExitCode = $LASTEXITCODE
echo(        Output   = ^($output -join [Environment]::NewLine^)
echo(    }
echo(}
echo(
echo(function Test-RescueConnectivity {
echo(    $probe = New-Object System.Net.NetworkInformation.Ping
rem LINT:IGNORE S019
echo(    try { return $probe.Send^('1.1.1.1', 2000^).Status -eq [Net.NetworkInformation.IPStatus]::Success }
echo(    finally { $probe.Dispose^(^) }
echo(}
echo(
echo(function Invoke-NetworkRepair {
echo(    Start-RescueLog
echo(    $failed = $false
echo(    Write-RescueLog -Level 'INFO' -Message 'Network repair started. DNS servers, proxy, Winsock, and the TCP/IP stack are not changed.'
echo(
echo(    try {
echo(        $dnsClient = Get-Service -Name 'Dnscache' -ErrorAction Stop
echo(        if ^($dnsClient.Status -eq 'Running'^) {
echo(            Write-RescueLog -Level 'OK' -Message 'DNS Client service is running.'
echo(        }
echo(        elseif ^($dnsClient.StartType -eq 'Disabled'^) {
echo(            Write-RescueLog -Level 'WARN' -Message 'DNS Client service is disabled. It was not started.'
echo(        }
echo(        elseif ^($dnsClient.Status -eq 'Stopped'^) {
echo(            Start-Service -Name 'Dnscache' -ErrorAction Stop
echo(            if ^(^(Get-Service -Name 'Dnscache' -ErrorAction Stop^).Status -ne 'Running'^) {
echo(                throw 'DNS Client did not reach Running.'
echo(            }
echo(            Write-RescueLog -Level 'OK' -Message 'DNS Client service started.'
echo(        }
echo(        else {
echo(            Write-RescueLog -Level 'WARN' -Message ^(^"DNS Client is {0}; not starting it.^" -f $dnsClient.Status^)
echo(        }
echo(    }
echo(    catch {
echo(        $failed = $true
echo(        Write-RescueLog -Level 'ERROR' -Message ^(^"DNS Client service check failed: {0}^" -f $_.Exception.Message^)
echo(    }
echo(
echo(    try {
echo(        $flush = Invoke-Native -FilePath ^"$env:SystemRoot\System32\ipconfig.exe^" -ArgumentList @^('/flushdns'^)
echo(        if ^($flush.ExitCode -ne 0^) { throw ^"Exit $^($flush.ExitCode^): $^($flush.Output^)^" }
echo(        Write-RescueLog -Level 'OK' -Message 'DNS resolver cache flushed.'
echo(    }
echo(    catch {
echo(        $failed = $true
echo(        Write-RescueLog -Level 'ERROR' -Message ^(^"DNS flush failed: {0}^" -f $_.Exception.Message^)
echo(    }
echo(
echo(    try {
echo(        $dhcpInterfaces = @^(Get-NetIPInterface -AddressFamily IPv4 -ErrorAction Stop ^| Where-Object {
echo(                $_.Dhcp -eq 'Enabled' -and $_.ConnectionState -eq 'Connected'
echo(            }^)
echo(        if ^($dhcpInterfaces.Count -eq 0^) {
echo(            Write-RescueLog -Level 'INFO' -Message 'No connected IPv4 adapter is using DHCP. No lease was renewed.'
echo(        }
echo(        foreach ^($iface in $dhcpInterfaces^) {
echo(            try {
echo(                $index = [uint32]$iface.InterfaceIndex
echo(                if ^(-not $index^) { throw 'No interface index for DHCP renewal.' }
echo(                try { $live = @^(Get-NetIPInterface -InterfaceIndex $index -AddressFamily IPv4 -ErrorAction Stop^) }
echo(                catch {
echo(                    if ^($_.FullyQualifiedErrorId -notlike 'CmdletizationQuery_NotFound*'^) { throw }
echo(                    $live = @^(^)
echo(                }
echo(                if ^($live.Count -eq 0 -or ^($live.Count -eq 1 -and ^($live[0].ConnectionState -ne 'Connected' -or $live[0].Dhcp -ne 'Enabled'^)^)^) {
echo(                    Write-RescueLog -Level 'INFO' -Message ^"Interface $index is no longer eligible for renewal.^"
echo(                    continue
echo(                }
echo(                if ^($live.Count -ne 1 -or $live[0].InterfaceIndex -ne $index^) { throw ^"Ambiguous IPv4 interface index $index.^" }
echo(                $alias = [string]$live[0].InterfaceAlias
echo(                if ^([string]::IsNullOrWhiteSpace^($alias^) -or $alias -match '[*?^"]'^) { throw ^"Cannot target adapter '$alias' literally with ipconfig.^" }
echo(                $renew = Invoke-Native -FilePath ^"$env:SystemRoot\System32\ipconfig.exe^" -ArgumentList @^('/renew', $alias^)
echo(                if ^($renew.ExitCode -ne 0^) { throw ^"Exit $^($renew.ExitCode^): $^($renew.Output^)^" }
echo(                Write-RescueLog -Level 'OK' -Message ^(^"Renewed the DHCP lease on {0}.^" -f $alias^)
echo(            }
echo(            catch {
echo(                $failed = $true
echo(                Write-RescueLog -Level 'ERROR' -Message ^(^"DHCP renew failed on {0}: {1}^" -f $iface.InterfaceAlias, $_.Exception.Message^)
echo(            }
echo(        }
echo(    }
echo(    catch {
echo(        $failed = $true
echo(        Write-RescueLog -Level 'ERROR' -Message ^(^"Could not inspect DHCP adapters: {0}^" -f $_.Exception.Message^)
echo(    }
echo(
echo(    try {
echo(        $profiles = @^(Get-NetFirewallProfile -PolicyStore ActiveStore -ErrorAction Stop^)
echo(        if ^(-not $profiles.Count^) { throw 'No effective firewall profiles returned.' }
echo(        $disabledProfiles = @^($profiles ^| Where-Object { [string]$_.Enabled -ne 'True' }^)
echo(        if ^($disabledProfiles.Count -eq 0^) {
echo(            Write-RescueLog -Level 'OK' -Message 'Windows Firewall is enabled for every profile.'
echo(        }
echo(        else {
echo(            $names = ^($disabledProfiles ^| ForEach-Object { $_.Name }^) -join ', '
echo(            Write-RescueLog -Level 'INFO' -Message ^(^"Firewall profile off ^(not changed^): {0}^" -f $names^)
echo(        }
echo(    }
echo(    catch {
echo(        Write-RescueLog -Level 'WARN' -Message ^(^"Could not read firewall profiles: {0}^" -f $_.Exception.Message^)
echo(    }
echo(
echo(    try {
echo(        $proxy = Get-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction Stop
echo(        if ^($proxy -and [int]$proxy.ProxyEnable -eq 1^) {
echo(            Write-RescueLog -Level 'INFO' -Message 'A user proxy is enabled. It was left in place.'
echo(        }
echo(        else {
echo(            Write-RescueLog -Level 'OK' -Message 'The manual proxy is not enabled for the current user.'
echo(        }
echo(    }
echo(    catch {
echo(        Write-RescueLog -Level 'WARN' -Message ^(^"Could not read proxy settings: {0}^" -f $_.Exception.Message^)
echo(    }
echo(
echo(    try {
echo(        if ^(Test-RescueConnectivity^) {
echo(            Write-RescueLog -Level 'OK' -Message '1.1.1.1 answered the test packet.'
echo(        }
echo(        else {
echo(            Write-RescueLog -Level 'INFO' -Message '1.1.1.1 did not answer. DNS servers were not changed.'
echo(        }
echo(    }
echo(    catch {
echo(        Write-RescueLog -Level 'WARN' -Message ^(^"Connectivity test unavailable: {0}^" -f $_.Exception.Message^)
echo(    }
echo(
echo(    Write-RescueLog -Level 'INFO' -Message ^(^"Log: {0}^" -f $script:RescueLog^)
echo(    if ^($failed^) { return 1 }
echo(    return 0
echo(}
echo(
echo(if ^($MyInvocation.InvocationName -ne '.'^) { exit ^(Invoke-NetworkRepair^) }
) > "%WR_PS1%" || exit /b 1
exit /b 0
