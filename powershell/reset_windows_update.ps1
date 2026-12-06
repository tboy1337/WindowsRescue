# Rename the Windows Update download folders instead of deleting them, and put
# them back if a required service cannot be started. A service that is already
# stopped is not an error.
$ErrorActionPreference = 'Stop'

function Write-RescueLog {
    param([string]$Level, [string]$Message)
    $line = '{0} [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Level, $Message
    Write-Host $line
    if ($script:RescueLog) {
        Add-Content -LiteralPath $script:RescueLog -Value $line -Encoding UTF8
    }
}

function Stop-IfRunning {
    param([Parameter(Mandatory)][string]$Name)
    $service = Get-Service -Name $Name -ErrorAction SilentlyContinue
    if (-not $service) {
        Write-RescueLog -Level 'INFO' -Message "Service $Name is not installed."
        return
    }
    if ($service.Status -eq 'Stopped') {
        Write-RescueLog -Level 'INFO' -Message "Service $Name is already stopped."
        return
    }
    Stop-Service -Name $Name -Force -ErrorAction Stop
    $service.Refresh()
    if ((Get-Service -Name $Name).Status -ne 'Stopped') {
        throw "Service $Name did not stop."
    }
    Write-RescueLog -Level 'OK' -Message "Stopped $Name."
}

function Start-IfAllowed {
    param([Parameter(Mandatory)][string]$Name)
    $service = Get-Service -Name $Name -ErrorAction SilentlyContinue
    if (-not $service) {
        return $true
    }
    if ($service.StartType -eq 'Disabled') {
        Write-RescueLog -Level 'WARN' -Message "Service $Name is disabled, so it was not started."
        return $true
    }
    if ($service.Status -eq 'Running') {
        Write-RescueLog -Level 'OK' -Message "Service $Name is already running."
        return $true
    }
    try {
        Start-Service -Name $Name -ErrorAction Stop
    }
    catch {
        Write-RescueLog -Level 'ERROR' -Message ("Could not start {0}: {1}" -f $Name, $_.Exception.Message)
        return $false
    }
    if ((Get-Service -Name $Name).Status -ne 'Running') {
        Write-RescueLog -Level 'ERROR' -Message "Service $Name did not reach Running."
        return $false
    }
    Write-RescueLog -Level 'OK' -Message "Started $Name."
    return $true
}

function Rename-UpdateFolder {
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) {
        Write-RescueLog -Level 'INFO' -Message "Folder is already absent: $Path"
        return $null
    }
    $stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
    $leaf = Split-Path -Path $Path -Leaf
    $destination = '{0}.old_{1}' -f $Path, $stamp
    if (Test-Path -LiteralPath $destination) {
        throw "A backup folder already exists: $destination"
    }
    Rename-Item -LiteralPath $Path -NewName ('{0}.old_{1}' -f $leaf, $stamp) -ErrorAction Stop
    Write-RescueLog -Level 'OK' -Message "Renamed $Path to $destination"
    return $destination
}

function Restore-UpdateFolder {
    param([string]$Backup, [string]$Original)
    if (-not $Backup -or -not (Test-Path -LiteralPath $Backup)) {
        return
    }
    if (Test-Path -LiteralPath $Original) {
        Write-RescueLog -Level 'WARN' -Message "Left the backup in place because $Original already exists: $Backup"
        return
    }
    Rename-Item -LiteralPath $Backup -NewName (Split-Path -Path $Original -Leaf) -ErrorAction Stop
    Write-RescueLog -Level 'OK' -Message "Restored $Original"
}

$dir = Join-Path $env:SystemRoot 'Logs\WindowsRescue'
if (-not (Test-Path -LiteralPath $dir)) {
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
}
$script:RescueLog = Join-Path $dir ('windowsupdate_reset_{0}.log' -f (Get-Date -Format 'yyyyMMdd_HHmmss'))
Write-RescueLog -Level 'INFO' -Message 'Windows Update reset started. Download folders are renamed, not deleted.'

try {
    $jobs = @(Get-BitsTransfer -AllUsers -ErrorAction SilentlyContinue)
    foreach ($job in $jobs) {
        Remove-BitsTransfer -BitsJob $job -Confirm:$false -ErrorAction SilentlyContinue
    }
    Write-RescueLog -Level 'INFO' -Message ("BITS jobs removed: {0}" -f $jobs.Count)
}
catch {
    Write-RescueLog -Level 'WARN' -Message ("BITS job cleanup failed: {0}" -f $_.Exception.Message)
}

$services = @('wuauserv', 'bits', 'cryptsvc', 'msiserver')
try {
    foreach ($serviceName in $services) {
        Stop-IfRunning -Name $serviceName
    }
}
catch {
    Write-RescueLog -Level 'ERROR' -Message ("A service could not be stopped, so no folders were renamed: {0}" -f $_.Exception.Message)
    foreach ($serviceName in $services) {
        [void](Start-IfAllowed -Name $serviceName)
    }
    exit 1
}

$queue = Join-Path $env:ALLUSERSPROFILE 'Microsoft\Network\Downloader'
if (Test-Path -LiteralPath $queue) {
    Get-ChildItem -LiteralPath $queue -Filter 'qmgr*.dat' -Force -ErrorAction SilentlyContinue | ForEach-Object {
        try {
            Remove-Item -LiteralPath $_.FullName -Force -ErrorAction Stop
            Write-RescueLog -Level 'OK' -Message ("Removed {0}" -f $_.FullName)
        }
        catch {
            Write-RescueLog -Level 'WARN' -Message ("Could not remove {0}: {1}" -f $_.FullName, $_.Exception.Message)
        }
    }
}

$software = Join-Path $env:SystemRoot 'SoftwareDistribution'
$catalog = Join-Path $env:SystemRoot 'System32\catroot2'
$softwareBackup = $null
$catalogBackup = $null
try {
    $softwareBackup = Rename-UpdateFolder -Path $software
    $catalogBackup = Rename-UpdateFolder -Path $catalog
}
catch {
    Write-RescueLog -Level 'ERROR' -Message ("Rename failed: {0}" -f $_.Exception.Message)
    Restore-UpdateFolder -Backup $catalogBackup -Original $catalog
    Restore-UpdateFolder -Backup $softwareBackup -Original $software
    foreach ($serviceName in $services) {
        [void](Start-IfAllowed -Name $serviceName)
    }
    exit 1
}

$startFailed = $false
foreach ($serviceName in @('cryptsvc', 'bits', 'wuauserv', 'msiserver')) {
    if (-not (Start-IfAllowed -Name $serviceName)) {
        $startFailed = $true
    }
}
if ($startFailed) {
    Write-RescueLog -Level 'ERROR' -Message 'A required service did not start. Restoring the renamed folders.'
    foreach ($serviceName in $services) {
        try {
            Stop-IfRunning -Name $serviceName
        }
        catch {
            Write-RescueLog -Level 'WARN' -Message ("Could not stop {0} before restoring the update folders: {1}" -f $serviceName, $_.Exception.Message)
        }
    }
    Restore-UpdateFolder -Backup $catalogBackup -Original $catalog
    Restore-UpdateFolder -Backup $softwareBackup -Original $software
    foreach ($serviceName in @('cryptsvc', 'bits', 'wuauserv', 'msiserver')) {
        [void](Start-IfAllowed -Name $serviceName)
    }
    exit 1
}

Write-RescueLog -Level 'OK' -Message 'Windows Update components were reset. Restart Windows before the next update check.'
Write-RescueLog -Level 'INFO' -Message ("Log: {0}" -f $script:RescueLog)
exit 0
