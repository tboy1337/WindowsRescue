# Safe network repairs: flush DNS, start the DNS client if it is stopped, and
# renew leases on adapters that are actually using DHCP. Proxy, DNS server,
# Winsock, and TCP/IP settings are reported and left alone.
$ErrorActionPreference = 'Stop'

function Start-RescueLog {
    $dir = Join-Path $env:SystemRoot 'Logs\WindowsRescue'
    if (-not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
    $script:RescueLog = Join-Path $dir ('network_{0}.log' -f (Get-Date -Format 'yyyyMMdd_HHmmss'))
}

function Write-RescueLog {
    param(
        [Parameter(Mandatory)][string]$Level,
        [Parameter(Mandatory)][string]$Message
    )
    $line = '{0} [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Level, $Message
    Write-Host $line
    if ($script:RescueLog) {
        Add-Content -LiteralPath $script:RescueLog -Value $line -Encoding UTF8
    }
}

function Invoke-Native {
    param(
        [Parameter(Mandatory)][string]$FilePath,
        [Parameter(Mandatory)][string[]]$ArgumentList
    )
    # Leave stderr on the console: in Windows PowerShell 5.1, redirecting it
    # into the pipeline under Stop can abort before the exit code is read.
    $output = & $FilePath @ArgumentList
    return [pscustomobject]@{
        ExitCode = $LASTEXITCODE
        Output   = ($output -join [Environment]::NewLine)
    }
}

function Test-RescueConnectivity {
    $probe = New-Object System.Net.NetworkInformation.Ping
    try { return $probe.Send('1.1.1.1', 2000).Status -eq [Net.NetworkInformation.IPStatus]::Success }
    finally { $probe.Dispose() }
}

function Invoke-NetworkRepair {
    Start-RescueLog
    $failed = $false
    Write-RescueLog -Level 'INFO' -Message 'Network repair started. DNS servers, proxy, Winsock, and the TCP/IP stack are not changed.'

    try {
        $dnsClient = Get-Service -Name 'Dnscache' -ErrorAction Stop
        if ($dnsClient.Status -eq 'Running') {
            Write-RescueLog -Level 'OK' -Message 'DNS Client service is running.'
        }
        elseif ($dnsClient.StartType -eq 'Disabled') {
            Write-RescueLog -Level 'WARN' -Message 'DNS Client service is disabled. It was not started.'
        }
        elseif ($dnsClient.Status -eq 'Stopped') {
            Start-Service -Name 'Dnscache' -ErrorAction Stop
            if ((Get-Service -Name 'Dnscache' -ErrorAction Stop).Status -ne 'Running') {
                throw 'DNS Client did not reach Running.'
            }
            Write-RescueLog -Level 'OK' -Message 'DNS Client service started.'
        }
        else {
            Write-RescueLog -Level 'WARN' -Message ("DNS Client is {0}; not starting it." -f $dnsClient.Status)
        }
    }
    catch {
        $failed = $true
        Write-RescueLog -Level 'ERROR' -Message ("DNS Client service check failed: {0}" -f $_.Exception.Message)
    }

    try {
        $flush = Invoke-Native -FilePath "$env:SystemRoot\System32\ipconfig.exe" -ArgumentList @('/flushdns')
        if ($flush.ExitCode -ne 0) { throw "Exit $($flush.ExitCode): $($flush.Output)" }
        Write-RescueLog -Level 'OK' -Message 'DNS resolver cache flushed.'
    }
    catch {
        $failed = $true
        Write-RescueLog -Level 'ERROR' -Message ("DNS flush failed: {0}" -f $_.Exception.Message)
    }

    try {
        $dhcpInterfaces = @(Get-NetIPInterface -AddressFamily IPv4 -ErrorAction Stop | Where-Object {
                $_.Dhcp -eq 'Enabled' -and $_.ConnectionState -eq 'Connected'
            })
        if ($dhcpInterfaces.Count -eq 0) {
            Write-RescueLog -Level 'INFO' -Message 'No connected IPv4 adapter is using DHCP. No lease was renewed.'
        }
        foreach ($iface in $dhcpInterfaces) {
            try {
                $index = [uint32]$iface.InterfaceIndex
                if (-not $index) { throw 'No interface index for DHCP renewal.' }
                try { $live = @(Get-NetIPInterface -InterfaceIndex $index -AddressFamily IPv4 -ErrorAction Stop) }
                catch {
                    if ($_.FullyQualifiedErrorId -notlike 'CmdletizationQuery_NotFound*') { throw }
                    $live = @()
                }
                if ($live.Count -eq 0 -or ($live.Count -eq 1 -and ($live[0].ConnectionState -ne 'Connected' -or $live[0].Dhcp -ne 'Enabled'))) {
                    Write-RescueLog -Level 'INFO' -Message "Interface $index is no longer eligible for renewal."
                    continue
                }
                if ($live.Count -ne 1 -or $live[0].InterfaceIndex -ne $index) { throw "Ambiguous IPv4 interface index $index." }
                $alias = [string]$live[0].InterfaceAlias
                if ([string]::IsNullOrWhiteSpace($alias) -or $alias -match '[*?"]') { throw "Cannot target adapter '$alias' literally with ipconfig." }
                $renew = Invoke-Native -FilePath "$env:SystemRoot\System32\ipconfig.exe" -ArgumentList @('/renew', $alias)
                if ($renew.ExitCode -ne 0) { throw "Exit $($renew.ExitCode): $($renew.Output)" }
                Write-RescueLog -Level 'OK' -Message ("Renewed the DHCP lease on {0}." -f $alias)
            }
            catch {
                $failed = $true
                Write-RescueLog -Level 'ERROR' -Message ("DHCP renew failed on {0}: {1}" -f $iface.InterfaceAlias, $_.Exception.Message)
            }
        }
    }
    catch {
        $failed = $true
        Write-RescueLog -Level 'ERROR' -Message ("Could not inspect DHCP adapters: {0}" -f $_.Exception.Message)
    }

    try {
        $profiles = @(Get-NetFirewallProfile -PolicyStore ActiveStore -ErrorAction Stop)
        if (-not $profiles.Count) { throw 'No effective firewall profiles returned.' }
        $disabledProfiles = @($profiles | Where-Object { [string]$_.Enabled -ne 'True' })
        if ($disabledProfiles.Count -eq 0) {
            Write-RescueLog -Level 'OK' -Message 'Windows Firewall is enabled for every profile.'
        }
        else {
            $names = ($disabledProfiles | ForEach-Object { $_.Name }) -join ', '
            Write-RescueLog -Level 'INFO' -Message ("Firewall profile off (not changed): {0}" -f $names)
        }
    }
    catch {
        Write-RescueLog -Level 'WARN' -Message ("Could not read firewall profiles: {0}" -f $_.Exception.Message)
    }

    try {
        $proxy = Get-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction Stop
        if ($proxy -and [int]$proxy.ProxyEnable -eq 1) {
            Write-RescueLog -Level 'INFO' -Message 'A user proxy is enabled. It was left in place.'
        }
        else {
            Write-RescueLog -Level 'OK' -Message 'The manual proxy is not enabled for the current user.'
        }
    }
    catch {
        Write-RescueLog -Level 'WARN' -Message ("Could not read proxy settings: {0}" -f $_.Exception.Message)
    }

    try {
        if (Test-RescueConnectivity) {
            Write-RescueLog -Level 'OK' -Message '1.1.1.1 answered the test packet.'
        }
        else {
            Write-RescueLog -Level 'INFO' -Message '1.1.1.1 did not answer. DNS servers were not changed.'
        }
    }
    catch {
        Write-RescueLog -Level 'WARN' -Message ("Connectivity test unavailable: {0}" -f $_.Exception.Message)
    }

    Write-RescueLog -Level 'INFO' -Message ("Log: {0}" -f $script:RescueLog)
    if ($failed) { return 1 }
    return 0
}

if ($MyInvocation.InvocationName -ne '.') { exit (Invoke-NetworkRepair) }
