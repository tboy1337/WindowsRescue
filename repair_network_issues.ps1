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
    $output = & $FilePath @ArgumentList 2>&1 | ForEach-Object { [string]$_ }
    return [pscustomobject]@{
        ExitCode = $LASTEXITCODE
        Output   = ($output -join [Environment]::NewLine)
    }
}

Start-RescueLog
$failed = $false
Write-RescueLog -Level 'INFO' -Message 'Network repair started. DNS servers, proxy, Winsock, and the TCP/IP stack are not changed.'

$flush = Invoke-Native -FilePath "$env:SystemRoot\System32\ipconfig.exe" -ArgumentList @('/flushdns')
if ($flush.ExitCode -eq 0) {
    Write-RescueLog -Level 'OK' -Message 'DNS resolver cache flushed.'
}
else {
    $failed = $true
    Write-RescueLog -Level 'ERROR' -Message ("ipconfig /flushdns failed with exit code {0}." -f $flush.ExitCode)
}

try {
    $dnsClient = Get-Service -Name 'Dnscache' -ErrorAction Stop
    if ($dnsClient.Status -eq 'Running') {
        Write-RescueLog -Level 'OK' -Message 'DNS Client service is running.'
    }
    elseif ($dnsClient.StartType -eq 'Disabled') {
        Write-RescueLog -Level 'WARN' -Message 'DNS Client service is disabled. It was not started.'
    }
    else {
        Start-Service -Name 'Dnscache' -ErrorAction Stop
        Write-RescueLog -Level 'OK' -Message 'DNS Client service started.'
    }
}
catch {
    $failed = $true
    Write-RescueLog -Level 'ERROR' -Message ("DNS Client service check failed: {0}" -f $_.Exception.Message)
}

try {
    $dhcpInterfaces = @(Get-NetIPInterface -AddressFamily IPv4 -ErrorAction Stop | Where-Object {
            $_.Dhcp -eq 'Enabled' -and $_.ConnectionState -eq 'Connected'
        })
    if ($dhcpInterfaces.Count -eq 0) {
        Write-RescueLog -Level 'INFO' -Message 'No connected IPv4 adapter is using DHCP. No lease was renewed.'
    }
    foreach ($iface in $dhcpInterfaces) {
        $renew = Invoke-Native -FilePath "$env:SystemRoot\System32\ipconfig.exe" -ArgumentList @('/renew', [string]$iface.InterfaceAlias)
        if ($renew.ExitCode -eq 0) {
            Write-RescueLog -Level 'OK' -Message ("Renewed the DHCP lease on {0}." -f $iface.InterfaceAlias)
        }
        else {
            $failed = $true
            Write-RescueLog -Level 'ERROR' -Message ("DHCP renew failed on {0} with exit code {1}." -f $iface.InterfaceAlias, $renew.ExitCode)
        }
    }
}
catch {
    $failed = $true
    Write-RescueLog -Level 'ERROR' -Message ("Could not inspect DHCP adapters: {0}" -f $_.Exception.Message)
}

try {
    $disabledProfiles = @(Get-NetFirewallProfile -ErrorAction Stop | Where-Object { $_.Enabled -ne $true })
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
    $proxy = Get-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -Name 'ProxyEnable' -ErrorAction SilentlyContinue
    if ($proxy -and [int]$proxy.ProxyEnable -eq 1) {
        Write-RescueLog -Level 'INFO' -Message 'A user proxy is enabled. It was left in place.'
    }
    else {
        Write-RescueLog -Level 'OK' -Message 'No user-level proxy is enabled.'
    }
}
catch {
    Write-RescueLog -Level 'WARN' -Message ("Could not read proxy settings: {0}" -f $_.Exception.Message)
}

$ping = Invoke-Native -FilePath "$env:SystemRoot\System32\ping.exe" -ArgumentList @('-n', '1', '-w', '2000', '1.1.1.1')
if ($ping.ExitCode -eq 0) {
    Write-RescueLog -Level 'OK' -Message 'A test packet reached 1.1.1.1.'
}
else {
    Write-RescueLog -Level 'INFO' -Message '1.1.1.1 did not answer. DNS servers were not changed.'
}

Write-RescueLog -Level 'INFO' -Message ("Log: {0}" -f $script:RescueLog)
if ($failed) { exit 1 }
exit 0
