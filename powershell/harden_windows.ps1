# Windows security hardening payload. The batch launcher parses switches,
# handles /dryrun, and starts this script with -File.
$ErrorActionPreference = 'Stop'

$script:OkCount = 0
$script:WarnCount = 0
$script:SkipCount = 0
$script:ExitCode = 0
$script:LogFile = $env:LOGFILE
$script:BackupDir = $env:BACKUP_DIR
$script:PriorFile = $env:PRIOR_FILE
$script:Quiet = $env:QUIET -eq '1'
$script:UpdateHour = 3
if ($env:UPDATE_HOUR) { $script:UpdateHour = [int]$env:UPDATE_HOUR }

function Test-HardenSkip {
    param([Parameter(Mandatory)][string]$Name)
    $value = [Environment]::GetEnvironmentVariable(('SKIP_{0}' -f $Name))
    return -not [string]::IsNullOrWhiteSpace($value)
}

function Write-HardenLog {
    param([Parameter(Mandatory)][string]$Message)
    Write-Host $Message
    if ($script:LogFile) {
        $stamp = Get-Date -Format 'ddd MM/dd/yyyy HH:mm:ss.ff'
        Add-Content -LiteralPath $script:LogFile -Value ('[{0}] {1}' -f $stamp, $Message) -Encoding Default
    }
}

function Write-HardenReport {
    param(
        [Parameter(Mandatory)][int]$Code,
        [string]$Success,
        [string]$Failure
    )
    if ($Code -eq 0) {
        $script:OkCount++
        Write-HardenLog ('[OK] {0}' -f $Success)
        return
    }
    $script:WarnCount++
    Write-HardenLog ('[WARNING] {0} (exit code {1})' -f $Failure, $Code)
}

function Convert-HardenStepOutput {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]$Output
    )

    $items = @($Output)
    if ($items.Count -eq 0) {
        throw 'Hardening step returned no status code'
    }
    for ($i = 0; $i -lt ($items.Count - 1); $i++) {
        $text = [string]$items[$i]
        if (-not [string]::IsNullOrWhiteSpace($text)) {
            Write-HardenLog $text
        }
    }
    $codeText = [string]$items[$items.Count - 1]
    $parsed = 0
    if (-not [int]::TryParse($codeText, [ref]$parsed)) {
        throw ('Hardening step returned a non-numeric status: {0}' -f $codeText)
    }
    return $parsed
}

function Add-HardenSkip {
    param([Parameter(Mandatory)][string]$Description)
    $script:SkipCount++
    Write-HardenLog ('[SKIP] {0}' -f $Description)
}

function Test-HardenFullLanguage {
    if ($ExecutionContext.SessionState.LanguageMode -ne 'FullLanguage') {
        throw ('PowerShell is running in {0} mode; hardening needs FullLanguage.' -f $ExecutionContext.SessionState.LanguageMode)
    }
}

function Protect-HardenDirectory {
    param([Parameter(Mandatory)][string]$Path)
    $acl = New-Object System.Security.AccessControl.DirectorySecurity
    $acl.SetAccessRuleProtection($true, $false)
    $inherit = [System.Security.AccessControl.InheritanceFlags]'ContainerInherit,ObjectInherit'
    $none = [System.Security.AccessControl.PropagationFlags]::None
    $allow = [System.Security.AccessControl.AccessControlType]::Allow
    $rights = [System.Security.AccessControl.FileSystemRights]::FullControl
    foreach ($sid in @('S-1-5-18', 'S-1-5-32-544')) {
        $id = New-Object System.Security.Principal.SecurityIdentifier $sid
        $acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule($id, $rights, $inherit, $none, $allow)))
    }
    $acl.SetOwner((New-Object System.Security.Principal.SecurityIdentifier 'S-1-5-32-544'))
    Set-Acl -LiteralPath $Path -AclObject $acl
}

function Save-HardenPowerShellState {
    [CmdletBinding()]
    param()

    $file = Join-Path $env:BACKUP_DIR 'prior_state_powershell.txt'
    $failed = 0
    function Save-State($name, $query) {
        try {
            $state = & $query
            if ($null -eq $state) { throw 'No state returned' }
            $markerData = 'ok'
            if ($name -eq 'Get-MpPreference') {
                $captured = @($state.PSObject.Properties | Where-Object { $null -ne $_.Value } | ForEach-Object { $_.Name })
                if (-not $captured.Count) { throw 'No supported preferences returned' }
                $markerData = $captured -join ','
            }
            $name, ($state | Format-List | Out-String -Width 4096) | Out-File -LiteralPath $file -Encoding utf8 -Append
            [IO.File]::WriteAllText((Join-Path $env:BACKUP_DIR ($name + '.saved')), $markerData)
            return 0
        }
        catch {
            ($name + ' unavailable: ' + $_.Exception.Message) | Out-File -LiteralPath $file -Encoding utf8 -Append
            return 1
        }
    }
    if (-not $env:SKIP_DEFENDER) {
        $failed += Save-State 'Get-MpPreference' {
            Get-MpPreference | Select-Object DisableRealtimeMonitoring, DisableBehaviorMonitoring, DisableIOAVProtection, DisableScriptScanning, EnableNetworkProtection, PUAProtection
        }
    }
    if (-not $env:SKIP_SMB) {
        $failed += Save-State 'Get-SmbServerConfiguration' { Get-SmbServerConfiguration | Select-Object EnableSMB1Protocol }
        $failed += Save-State 'SMB1Protocol optional feature' { Get-WindowsOptionalFeature -Online -FeatureName SMB1Protocol | Select-Object FeatureName, State }
    }
    if (-not $env:SKIP_GUEST) {
        $failed += Save-State 'Local users' { Get-LocalUser | Select-Object Name, Enabled, SID }
    }
    if ($failed) { return 1 }
    return 0
}

function New-HardenRestorePoint {
    [CmdletBinding()]
    param()

    try {
        Checkpoint-Computer -Description 'Pre-Hardening Restore Point' -RestorePointType MODIFY_SETTINGS -WarningAction SilentlyContinue -WarningVariable cw
        if ($cw) {
            Write-Output ('Restore point not created: ' + ($cw -join ' '))
            return 3
        }
        Write-Output 'Restore point created'
        return 0
    }
    catch {
        Write-Output ('Restore point not created: ' + $_.Exception.Message)
        return 1
    }
}

function Set-HardenDefender {
    [CmdletBinding()]
    param()

    try {
        $status = Get-MpComputerStatus
        if ($null -eq $status.AMServiceEnabled) { throw 'Defender status unavailable' }
        if (-not $status.AMServiceEnabled -or ($status.AMRunningMode -and $status.AMRunningMode -ne 'Normal')) {
            Write-Output 'Defender engine disabled or passive; skipping'
            return 3
        }
        $eligible = @('DisableRealtimeMonitoring', 'DisableBehaviorMonitoring', 'DisableIOAVProtection', 'DisableScriptScanning', 'EnableNetworkProtection', 'PUAProtection')
        $missing = [Collections.Generic.HashSet[string]]::new()
        if ($env:WR_DEFENDER_CAPTURE) {
            $captured = [IO.File]::ReadAllText($env:WR_DEFENDER_CAPTURE) -split ','
            foreach ($name in $eligible) {
                if ($name -notin $captured) { [void]$missing.Add($name) }
            }
        }
        function Get-PreferenceChange($preference) {
            $changes = @{}
            foreach ($name in @('DisableRealtimeMonitoring', 'DisableBehaviorMonitoring', 'DisableIOAVProtection', 'DisableScriptScanning')) {
                if ($missing.Contains($name) -or $null -eq $preference.$name) { [void]$missing.Add($name); continue }
                if ($preference.$name) { $changes[$name] = $false }
            }
            foreach ($name in @('EnableNetworkProtection', 'PUAProtection')) {
                if ($missing.Contains($name) -or $null -eq $preference.$name) { [void]$missing.Add($name); continue }
                if (@('1', 'Enabled') -notcontains [string]$preference.$name) { $changes[$name] = 'Enabled' }
            }
            return $changes
        }
        $changes = Get-PreferenceChange (Get-MpPreference)
        if ($changes.Count) { Set-MpPreference @changes }
        $bad = Get-PreferenceChange (Get-MpPreference)
        if ($bad.Count) {
            Write-Output ('Not applied (Tamper Protection or policy?): ' + ($bad.Keys -join ', '))
            return 2
        }
        if ($missing.Count) {
            Write-Output ('Unsupported or uncaptured preferences left unchanged: ' + ($missing -join ', '))
            return 2
        }
        Write-Output 'Defender preferences verified'
        return 0
    }
    catch {
        Write-Output ('Defender configuration failed: ' + $_.Exception.Message)
        return 1
    }
}

function Disable-HardenSmb1Server {
    [CmdletBinding()]
    param()

    try {
        $enabled = (Get-SmbServerConfiguration).EnableSMB1Protocol
        if ($enabled -isnot [bool]) { throw 'Cannot determine SMB1 server state' }
        if ($enabled) {
            Set-SmbServerConfiguration -EnableSMB1Protocol $false -Force
            if ((Get-SmbServerConfiguration).EnableSMB1Protocol -ne $false) {
                Write-Output 'Could not verify SMB1 server disable'
                return 2
            }
        }
        return 0
    }
    catch {
        Write-Output $_.Exception.Message
        return 1
    }
}

function Disable-HardenSmb1Feature {
    [CmdletBinding()]
    param()

    try {
        $feature = Get-WindowsOptionalFeature -Online -FeatureName SMB1Protocol
        if ($feature.State -eq 'Enabled') {
            $result = Disable-WindowsOptionalFeature -Online -FeatureName SMB1Protocol -NoRestart
            if ($result.RestartNeeded) {
                Write-Output 'Restart required to finish removing SMB1'
            }
            elseif ((Get-WindowsOptionalFeature -Online -FeatureName SMB1Protocol).State -notin @('Disabled', 'DisabledWithPayloadRemoved', 'DisablePending')) {
                throw 'Could not verify SMB1Protocol disable'
            }
        }
        elseif ($feature.State -in @('Disabled', 'DisabledWithPayloadRemoved', 'DisablePending')) {
            Write-Output 'SMB1Protocol optional feature is not enabled; nothing to do'
        }
        else {
            throw ('Unknown or pending SMB1Protocol state: ' + $feature.State)
        }
        return 0
    }
    catch {
        Write-Output $_.Exception.Message
        return 1
    }
}

function Disable-HardenGuest {
    [CmdletBinding()]
    param()

    try {
        $guest = Get-LocalUser | Where-Object { $_.SID.Value -like '*-501' }
        if (-not $guest) {
            Write-Output 'Built-in Guest account not found'
            return 0
        }
        if ($guest.Enabled) {
            Disable-LocalUser -SID $guest.SID
            Write-Output ('Disabled built-in Guest account: ' + $guest.Name)
        }
        else {
            Write-Output ('Built-in Guest account already disabled: ' + $guest.Name)
        }
        return 0
    }
    catch {
        Write-Output $_.Exception.Message
        return 1
    }
}

function Disable-HardenNetBt {
    [CmdletBinding()]
    param()

    try {
        $fail = 0
        $base = 'HKLM:\SYSTEM\CurrentControlSet\Services\NetBT\Parameters\Interfaces'
        $adapters = @(Get-CimInstance -ClassName Win32_NetworkAdapterConfiguration -Filter 'IPEnabled=True')
        Get-ChildItem -Path $base | Where-Object { $_.PSChildName -like 'Tcpip_*' } | ForEach-Object {
            if ($_.GetValue('NetbiosOptions') -ne 2 -or $_.GetValueKind('NetbiosOptions') -ne 'DWord') {
                Set-ItemProperty -LiteralPath $_.PSPath -Name NetbiosOptions -Value 2 -Type DWord
            }
        }
        $adapters | ForEach-Object {
            $result = Invoke-CimMethod -InputObject $_ -MethodName SetTcpipNetbios -Arguments @{ TcpipNetbiosOptions = [uint32]2 }
            if ($null -eq $result.ReturnValue -or @(0, 1) -notcontains [int]$result.ReturnValue) {
                $fail++
                Write-Output ('SetTcpipNetbios failed on ' + $_.Description + ' with code ' + $result.ReturnValue)
            }
        }
        if ($fail -gt 0) { return 2 }
        return 0
    }
    catch {
        Write-Output $_.Exception.Message
        return 1
    }
}

function Disable-HardenRemoteRegistry {
    [CmdletBinding()]
    param()

    try {
        $service = Get-CimInstance -ClassName Win32_Service -Filter 'Name=''RemoteRegistry'''
        if (-not $service) { throw 'RemoteRegistry state unavailable' }
        if ($service.StartMode -ne 'Disabled') { Set-Service -Name RemoteRegistry -StartupType Disabled }
        if ($service.State -ne 'Stopped') { Stop-Service -Name RemoteRegistry }
        $service = Get-CimInstance -ClassName Win32_Service -Filter 'Name=''RemoteRegistry'''
        if ($service.StartMode -ne 'Disabled' -or $service.State -ne 'Stopped') {
            throw 'RemoteRegistry is not disabled and stopped'
        }
        return 0
    }
    catch {
        Write-Output $_.Exception.Message
        return 1
    }
}

function Save-HardenRegistryValue {
    [CmdletBinding()]
    param()

    $key = $null
    try {
        $path = $env:WR_REG_KEY.Substring(5)
        $key = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($path)
        $exists = $key -and $key.GetValueNames() -contains $env:WR_REG_NAME
        $entry = [ordered]@{ Key = $env:WR_REG_KEY; Name = $env:WR_REG_NAME; Existed = [bool]$exists }
        if ($exists) {
            $entry.Kind = $key.GetValueKind($env:WR_REG_NAME).ToString()
            $entry.Value = $key.GetValue($env:WR_REG_NAME, $null, 'DoNotExpandEnvironmentNames')
            if ($null -eq $entry.Value -or $entry.Kind -eq 'Unknown') {
                throw ('Unsupported registry value: ' + $entry.Kind)
            }
        }
        $entry | ConvertTo-Json -Compress | Out-File -LiteralPath $env:PRIOR_FILE -Encoding utf8 -Append
        if ($exists -and (('REG_' + $entry.Kind) -eq $env:WR_REG_TYPE -or ($entry.Kind -eq 'String' -and $env:WR_REG_TYPE -eq 'REG_SZ')) -and [string]$entry.Value -ceq $env:WR_REG_DATA) {
            return 3
        }
        return 0
    }
    catch {
        Write-Output ('Registry backup failed: ' + $_.Exception.Message)
        return 1
    }
    finally {
        if ($key) { $key.Close() }
    }
}

function Set-HardenRegistryValue {
    param(
        [Parameter(Mandatory)][string]$Key,
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$Type,
        [Parameter(Mandatory)][string]$Data,
        [Parameter(Mandatory)][string]$Success
    )

    $env:WR_REG_KEY = $Key
    $env:WR_REG_NAME = $Name
    $env:WR_REG_TYPE = $Type
    $env:WR_REG_DATA = $Data
    $backup = Convert-HardenStepOutput -Output @(Save-HardenRegistryValue)
    if ($backup -eq 3) {
        Add-HardenSkip ($Name + ' already set')
        return
    }
    if ($backup -ne 0) {
        Write-HardenReport -Code 1 -Failure ('Could not back up {0}; registry value left unchanged' -f $Name)
        return
    }
    $reg = Join-Path $env:SystemRoot 'System32\reg.exe'
    & $reg add $Key /v $Name /t $Type /d $Data /f | Out-Null
    Write-HardenReport -Code $LASTEXITCODE -Success $Success -Failure ('Failed to set {0} under {1}' -f $Name, $Key)
}

function Invoke-HardenNative {
    param(
        [Parameter(Mandatory)][string]$FilePath,
        [Parameter(Mandatory)][string[]]$ArgumentList
    )
    $output = & $FilePath @ArgumentList 2>&1 | Out-String
    if ($script:LogFile -and $output) {
        Add-Content -LiteralPath $script:LogFile -Value $output.TrimEnd() -Encoding Default
    }
    return $LASTEXITCODE
}

function Invoke-WindowsHardening {
    [CmdletBinding()]
    param()

    Test-HardenFullLanguage
    $stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
    $logDir = Join-Path $env:SystemRoot ('Logs\WindowsHardening_{0}_{1}_{2}' -f $stamp, (Get-Random -Maximum 32768), (Get-Random -Maximum 32768))
    $null = New-Item -ItemType Directory -Path $logDir -Force
    Protect-HardenDirectory -Path $logDir
    $script:LogFile = Join-Path $logDir 'harden.log'
    $script:BackupDir = Join-Path $logDir 'backup'
    $script:PriorFile = Join-Path $script:BackupDir 'prior_registry_values.jsonl'
    $null = New-Item -ItemType Directory -Path $script:BackupDir -Force
    [IO.File]::WriteAllText($script:LogFile, '')
    $env:BACKUP_DIR = $script:BackupDir
    $env:PRIOR_FILE = $script:PriorFile
    $env:LOGFILE = $script:LogFile

    Write-HardenLog '+===================================+'
    Write-HardenLog '+ Windows Security Hardening Script +'
    Write-HardenLog '+===================================+'
    $build = $env:BUILD
    Write-HardenLog ('[*] Version 2.0.0 started on {0}, OS build {1}' -f $env:COMPUTERNAME, $build)
    Write-HardenLog ('[*] Log file: {0}' -f $script:LogFile)
    Write-HardenLog ('[*] Command-line arguments processed: {0}' -f $env:ARG_COUNT)
    Write-HardenLog ('[*] Pre-change backup folder: {0}' -f $script:BackupDir)

    Write-HardenLog '[*] Capturing pre-change state...'
    if (-not (Test-HardenSkip 'FIREWALL')) {
        $export = Join-Path $script:BackupDir 'firewall_before.wfw'
        $netsh = Join-Path $env:SystemRoot 'System32\netsh.exe'
        $code = Invoke-HardenNative -FilePath $netsh -ArgumentList @('advfirewall', 'export', $export)
        if ($code -ne 0) {
            $env:SKIP_FIREWALL = '1'
            Write-HardenReport -Code 1 -Failure 'Firewall backup failed; firewall changes withheld'
        }
    }
    if (-not (Test-HardenSkip 'SERVICES')) {
        $sc = Join-Path $env:SystemRoot 'System32\sc.exe'
        $serviceBackup = Join-Path $script:BackupDir 'service_RemoteRegistry_before.txt'
        $qc = & $sc qc RemoteRegistry 2>&1 | Out-String
        [IO.File]::WriteAllText($serviceBackup, $qc)
        if ($LASTEXITCODE -eq 1060) {
            $env:SKIP_SERVICES = '1'
        }
        elseif ($LASTEXITCODE -ne 0) {
            $env:SKIP_SERVICES = '1'
            Write-HardenReport -Code 1 -Failure 'RemoteRegistry backup failed; service changes withheld'
        }
        else {
            $query = & $sc query RemoteRegistry 2>&1 | Out-String
            Add-Content -LiteralPath $serviceBackup -Value $query -Encoding Default
            if ($LASTEXITCODE -ne 0) {
                $env:SKIP_SERVICES = '1'
                Write-HardenReport -Code 1 -Failure 'RemoteRegistry backup failed; service changes withheld'
            }
        }
    }

    $capture = Convert-HardenStepOutput -Output @(Save-HardenPowerShellState)
    if ($capture -ne 0) {
        Write-HardenReport -Code 1 -Failure 'Some PowerShell state could not be captured; affected changes withheld'
    }
    if (-not (Test-Path -LiteralPath (Join-Path $script:BackupDir 'Get-MpPreference.saved'))) { $env:SKIP_DEFENDER = '1' }
    if (-not (Test-Path -LiteralPath (Join-Path $script:BackupDir 'Local users.saved'))) { $env:SKIP_GUEST = '1' }
    if (-not (Test-HardenSkip 'NETBIOS')) {
        $reg = Join-Path $env:SystemRoot 'System32\reg.exe'
        $netbiosBackup = Join-Path $script:BackupDir 'netbios_before.reg'
        $code = Invoke-HardenNative -FilePath $reg -ArgumentList @('export', 'HKLM\SYSTEM\CurrentControlSet\Services\NetBT\Parameters\Interfaces', $netbiosBackup, '/y')
        if ($code -ne 0) {
            $env:SKIP_NETBIOS = '1'
            Write-HardenReport -Code 1 -Failure 'NetBIOS backup failed; adapter changes withheld'
        }
    }

    if (Test-HardenSkip 'RESTORE') {
        Add-HardenSkip 'System restore point'
    }
    else {
        Write-HardenLog '[*] Creating system restore point...'
        $restore = Convert-HardenStepOutput -Output @(New-HardenRestorePoint)
        if ($restore -eq 0) {
            Write-HardenReport -Code 0 -Success 'System restore point created'
        }
        else {
            Write-HardenLog '[WARNING] No restore point was created (System Restore disabled, unsupported edition,'
            Write-HardenLog 'or one already exists from the last 24 hours). The pre-change state'
            Write-HardenLog 'capture was still taken.'
        }
    }

    if (Test-HardenSkip 'UPDATE') {
        Add-HardenSkip 'Windows Update policy'
    }
    else {
        Write-HardenLog '[*] Configuring Windows Update...'
        Set-HardenRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU' 'NoAutoUpdate' 'REG_DWORD' '0' 'Windows Update automatic updates enabled'
        Set-HardenRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU' 'AUOptions' 'REG_DWORD' '4' 'Windows Update set to automatic download and scheduled install'
        Set-HardenRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU' 'ScheduledInstallDay' 'REG_DWORD' '0' 'Windows Update install day set to every day'
        Set-HardenRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU' 'ScheduledInstallTime' 'REG_DWORD' ([string]$script:UpdateHour) ('Windows Update install hour set to {0}' -f $script:UpdateHour)
    }

    if (Test-HardenSkip 'FIREWALL') {
        Add-HardenSkip 'Windows Firewall'
    }
    else {
        Write-HardenLog '[*] Verifying Windows Firewall is enabled...'
        $netsh = Join-Path $env:SystemRoot 'System32\netsh.exe'
        $code = Invoke-HardenNative -FilePath $netsh -ArgumentList @('advfirewall', 'set', 'allprofiles', 'state', 'on')
        Write-HardenReport -Code $code -Success 'Windows Firewall enabled for all profiles' -Failure 'Failed to enable Windows Firewall'
    }

    if (Test-HardenSkip 'UAC') {
        Add-HardenSkip 'User Account Control'
    }
    else {
        Write-HardenLog '[*] Enabling User Account Control (UAC)...'
        Set-HardenRegistryValue 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' 'EnableLUA' 'REG_DWORD' '1' 'UAC enabled (restart required if it was off)'
        Set-HardenRegistryValue 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' 'ConsentPromptBehaviorAdmin' 'REG_DWORD' '2' 'UAC admin prompt set to consent on the secure desktop'
    }

    if (Test-HardenSkip 'DEFENDER') {
        Add-HardenSkip 'Microsoft Defender'
    }
    else {
        Write-HardenLog '[*] Configuring Windows Defender...'
        $env:WR_DEFENDER_CAPTURE = Join-Path $script:BackupDir 'Get-MpPreference.saved'
        $defender = Convert-HardenStepOutput -Output @(Set-HardenDefender)
        if ($defender -eq 3) {
            Add-HardenSkip 'Microsoft Defender (engine disabled or passive because another antivirus is active)'
        }
        else {
            Write-HardenReport -Code $defender -Success 'Windows Defender settings applied and verified' -Failure 'Windows Defender settings were not fully applied (see log)'
        }
    }

    if (Test-HardenSkip 'SMB') {
        Add-HardenSkip 'SMB1 hardening'
    }
    else {
        Write-HardenLog '[*] Hardening SMB protocol...'
        $smbSaved = Join-Path $script:BackupDir 'Get-SmbServerConfiguration.saved'
        $smbCode = 1
        if (Test-Path -LiteralPath $smbSaved) {
            $smbCode = Convert-HardenStepOutput -Output @(Disable-HardenSmb1Server)
        }
        if ($smbCode -eq 0) {
            Write-HardenReport -Code 0 -Success 'SMB1 server protocol disabled'
        }
        else {
            if (Test-Path -LiteralPath $smbSaved) {
                Write-HardenLog ('[WARNING] Set-SmbServerConfiguration failed (exit code {0}); trying registry fallback...' -f $smbCode)
            }
            Set-HardenRegistryValue 'HKLM\SYSTEM\CurrentControlSet\Services\LanmanServer\Parameters' 'SMB1' 'REG_DWORD' '0' 'SMB1 server disabled via registry (restart required)'
        }
        $featureSaved = Join-Path $script:BackupDir 'SMB1Protocol optional feature.saved'
        if (Test-Path -LiteralPath $featureSaved) {
            Write-HardenLog '[*] Checking the SMB1Protocol optional feature (this can take a minute)...'
            $feature = Convert-HardenStepOutput -Output @(Disable-HardenSmb1Feature)
            Write-HardenReport -Code $feature -Success 'SMB1 client feature checked (disabled if it was present)' -Failure 'Could not check or disable the SMB1Protocol optional feature (see log)'
        }
    }

    if (Test-HardenSkip 'NETWORK') {
        Add-HardenSkip 'Network security settings'
    }
    else {
        Write-HardenLog '[*] Configuring network security settings...'
        Set-HardenRegistryValue 'HKLM\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters' 'EnableICMPRedirect' 'REG_DWORD' '0' 'ICMP redirects disabled'
        Set-HardenRegistryValue 'HKLM\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters' 'DisableIPSourceRouting' 'REG_DWORD' '2' 'IPv4 source routing disabled'
        Set-HardenRegistryValue 'HKLM\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters' 'DisableIPSourceRouting' 'REG_DWORD' '2' 'IPv6 source routing disabled'
    }

    if (Test-HardenSkip 'PSLOG') {
        Add-HardenSkip 'PowerShell logging'
    }
    else {
        Write-HardenLog '[*] Configuring PowerShell security...'
        Set-HardenRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\PowerShell\ScriptBlockLogging' 'EnableScriptBlockLogging' 'REG_DWORD' '1' 'PowerShell script block logging enabled'
        Set-HardenRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\PowerShell\ModuleLogging' 'EnableModuleLogging' 'REG_DWORD' '1' 'PowerShell module logging enabled'
        Set-HardenRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows\PowerShell\ModuleLogging\ModuleNames' '*' 'REG_SZ' '*' 'PowerShell module logging set to cover all modules'
    }

    if (Test-HardenSkip 'GUEST') {
        Add-HardenSkip 'Guest account'
    }
    else {
        Write-HardenLog '[*] Disabling Guest account...'
        $guest = Convert-HardenStepOutput -Output @(Disable-HardenGuest)
        Write-HardenReport -Code $guest -Success 'Guest account disabled (or already disabled)' -Failure 'Failed to disable the Guest account (not supported on domain controllers)'
    }

    if (Test-HardenSkip 'LLMNR') {
        Add-HardenSkip 'LLMNR'
    }
    else {
        Write-HardenLog '[*] Disabling LLMNR...'
        Set-HardenRegistryValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows NT\DNSClient' 'EnableMulticast' 'REG_DWORD' '0' 'LLMNR disabled'
    }

    if (Test-HardenSkip 'NETBIOS') {
        Add-HardenSkip 'NetBIOS over TCP/IP'
    }
    else {
        Write-HardenLog '[*] Disabling NetBIOS over TCP/IP...'
        $netbios = Convert-HardenStepOutput -Output @(Disable-HardenNetBt)
        Write-HardenReport -Code $netbios -Success 'NetBIOS over TCP/IP disabled on all interfaces (adapters added later keep their DHCP default)' -Failure 'Failed to disable NetBIOS on one or more adapters (see log)'
    }

    if (Test-HardenSkip 'SERVICES') {
        Add-HardenSkip 'Service hardening'
    }
    else {
        Write-HardenLog '[*] Disabling unnecessary services...'
        $remote = Convert-HardenStepOutput -Output @(Disable-HardenRemoteRegistry)
        Write-HardenReport -Code $remote -Success 'RemoteRegistry is disabled and stopped' -Failure 'Could not disable and stop RemoteRegistry'
    }

    if ($script:WarnCount -gt 0) { $script:ExitCode = 2 }
    Write-HardenLog '+=====================+'
    Write-HardenLog '+ Hardening Complete! +'
    Write-HardenLog '+=====================+'
    Write-HardenLog ('[*] Result: {0} succeeded, {1} failed, {2} skipped. Exit code {3}.' -f $script:OkCount, $script:WarnCount, $script:SkipCount, $script:ExitCode)
    Write-HardenLog ('[*] Log: {0}' -f $script:LogFile)
    Write-HardenLog ('[*] Prior values and exports: {0}' -f $script:BackupDir)
    Write-HardenLog 'IMPORTANT: Restart the computer for all changes to take effect (UAC, SMB1, NetBIOS).'
    return $script:ExitCode
}

if ($MyInvocation.InvocationName -ne '.') {
    try {
        exit (Invoke-WindowsHardening)
    }
    catch {
        Write-Host ('ERROR: {0}' -f $_.Exception.Message)
        exit 1
    }
}
