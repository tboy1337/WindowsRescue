# Turn the firewall and Defender real-time protection back on when they are off,
# and disable the built-in Guest account. Remote Desktop, shares, certificates,
# scheduled tasks, and the password policy are reported and not changed.
$ErrorActionPreference = 'Stop'

function Start-RescueLog {
    $dir = Join-Path $env:SystemRoot 'Logs\WindowsRescue'
    if (-not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
    $script:RescueLog = Join-Path $dir ('security_{0}.log' -f (Get-Date -Format 'yyyyMMdd_HHmmss'))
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

Start-RescueLog
$failed = $false
Write-RescueLog -Level 'INFO' -Message 'Security repair started. Remote Desktop, shares, certificates, tasks, and password policy are not changed.'

try {
    $profiles = @(Get-NetFirewallProfile -ErrorAction Stop)
    $disabled = @($profiles | Where-Object { $_.Enabled -ne $true })
    if ($disabled.Count -eq 0) {
        Write-RescueLog -Level 'OK' -Message 'Windows Firewall is already enabled for every profile.'
    }
    else {
        foreach ($firewallProfile in $disabled) {
            Set-NetFirewallProfile -Name $firewallProfile.Name -Enabled True -ErrorAction Stop
        }
        $stillOff = @(Get-NetFirewallProfile | Where-Object { $_.Enabled -ne $true })
        if ($stillOff.Count -gt 0) {
            throw ('Firewall still off: ' + (($stillOff | ForEach-Object { $_.Name }) -join ', '))
        }
        Write-RescueLog -Level 'OK' -Message 'Windows Firewall enabled for every profile that was off.'
    }
}
catch {
    $failed = $true
    Write-RescueLog -Level 'ERROR' -Message ("Firewall repair failed: {0}" -f $_.Exception.Message)
}

try {
    $defender = Get-Service -Name 'WinDefend' -ErrorAction SilentlyContinue
    if (-not $defender -or $defender.Status -ne 'Running') {
        Write-RescueLog -Level 'INFO' -Message 'Microsoft Defender service is not running. Real-time protection was not changed.'
    }
    else {
        $status = Get-MpComputerStatus -ErrorAction Stop
        if ($status.RealTimeProtectionEnabled) {
            Write-RescueLog -Level 'OK' -Message 'Defender real-time protection is already on.'
        }
        else {
            Set-MpPreference -DisableRealtimeMonitoring $false -ErrorAction Stop
            $after = Get-MpComputerStatus -ErrorAction Stop
            if (-not $after.RealTimeProtectionEnabled) {
                Write-RescueLog -Level 'WARN' -Message 'Defender real-time protection is still off. Tamper Protection or policy may be blocking the change.'
            }
            else {
                Write-RescueLog -Level 'OK' -Message 'Defender real-time protection turned on.'
            }
        }
    }
}
catch {
    Write-RescueLog -Level 'WARN' -Message ("Defender check failed: {0}" -f $_.Exception.Message)
}

try {
    $guest = Get-LocalUser -ErrorAction Stop | Where-Object { $_.SID.Value -like '*-501' } | Select-Object -First 1
    if (-not $guest) {
        Write-RescueLog -Level 'INFO' -Message 'Built-in Guest account was not found.'
    }
    elseif (-not $guest.Enabled) {
        Write-RescueLog -Level 'OK' -Message ("Built-in Guest account is already disabled: {0}" -f $guest.Name)
    }
    else {
        Disable-LocalUser -SID $guest.SID -ErrorAction Stop
        $check = Get-LocalUser -SID $guest.SID -ErrorAction Stop
        if ($check.Enabled) {
            throw 'Guest account is still enabled.'
        }
        Write-RescueLog -Level 'OK' -Message ("Disabled built-in Guest account: {0}" -f $guest.Name)
    }
}
catch {
    $failed = $true
    Write-RescueLog -Level 'ERROR' -Message ("Guest account check failed: {0}" -f $_.Exception.Message)
}

try {
    $rdp = Get-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server' -Name 'fDenyTSConnections' -ErrorAction Stop
    if ([int]$rdp.fDenyTSConnections -eq 0) {
        Write-RescueLog -Level 'INFO' -Message 'Remote Desktop is enabled. It was left enabled.'
    }
    else {
        Write-RescueLog -Level 'OK' -Message 'Remote Desktop is not accepting connections.'
    }
}
catch {
    Write-RescueLog -Level 'WARN' -Message ("Could not read Remote Desktop state: {0}" -f $_.Exception.Message)
}

try {
    $shareKey = 'HKLM:\SYSTEM\CurrentControlSet\Services\LanmanServer\Parameters'
    $workstation = Get-ItemProperty -Path $shareKey -Name 'AutoShareWks' -ErrorAction SilentlyContinue
    $server = Get-ItemProperty -Path $shareKey -Name 'AutoShareServer' -ErrorAction SilentlyContinue
    $workstationValue = if ($workstation) { [string]$workstation.AutoShareWks } else { 'default' }
    $serverValue = if ($server) { [string]$server.AutoShareServer } else { 'default' }
    Write-RescueLog -Level 'INFO' -Message ("Admin share policy left unchanged. AutoShareWks={0} AutoShareServer={1}" -f $workstationValue, $serverValue)
}
catch {
    Write-RescueLog -Level 'WARN' -Message ("Could not read admin share policy: {0}" -f $_.Exception.Message)
}

try {
    $volumes = @(Get-BitLockerVolume -ErrorAction Stop | Where-Object { $_.VolumeType -eq 'OperatingSystem' })
    if ($volumes.Count -eq 0) {
        Write-RescueLog -Level 'INFO' -Message 'No operating-system BitLocker volume was reported.'
    }
    foreach ($volume in $volumes) {
        Write-RescueLog -Level 'INFO' -Message ("BitLocker on {0}: {1}. It was not changed." -f $volume.MountPoint, $volume.ProtectionStatus)
    }
}
catch {
    Write-RescueLog -Level 'INFO' -Message ("BitLocker status is not available: {0}" -f $_.Exception.Message)
}

$policyFile = Join-Path $env:TEMP ('windowsrescue_secpol_{0}.cfg' -f [guid]::NewGuid().ToString('N'))
try {
    $export = Start-Process -FilePath "$env:SystemRoot\System32\secedit.exe" -ArgumentList @('/export', '/cfg', $policyFile, '/quiet') -Wait -PassThru -WindowStyle Hidden
    if ($export.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $policyFile)) {
        Write-RescueLog -Level 'WARN' -Message ("Could not export the local security policy (exit {0})." -f $export.ExitCode)
    }
    else {
        $lengthLine = Get-Content -LiteralPath $policyFile | Where-Object { $_ -like 'MinimumPasswordLength*' } | Select-Object -First 1
        if ($lengthLine -match '=\s*(\d+)') {
            Write-RescueLog -Level 'INFO' -Message ("Minimum password length is {0}. The password policy was not changed." -f $Matches[1])
        }
        else {
            Write-RescueLog -Level 'WARN' -Message 'Minimum password length was not present in the security policy export.'
        }
    }
}
catch {
    Write-RescueLog -Level 'WARN' -Message ("Password policy report failed: {0}" -f $_.Exception.Message)
}
finally {
    if (Test-Path -LiteralPath $policyFile) {
        Remove-Item -LiteralPath $policyFile -Force -ErrorAction SilentlyContinue
    }
}

Write-RescueLog -Level 'INFO' -Message ("Log: {0}" -f $script:RescueLog)
if ($failed) { exit 1 }
exit 0
