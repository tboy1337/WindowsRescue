# Optimize every drive the way Windows Optimize Drives does. Boot optimization
# runs only when the system disk is a hard disk.
$ErrorActionPreference = 'Stop'

function Write-RescueLog {
    param([string]$Level, [string]$Message)
    $line = '{0} [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Level, $Message
    Write-Host $line
    if ($script:RescueLog) {
        Add-Content -LiteralPath $script:RescueLog -Value $line -Encoding UTF8
    }
}

function Get-SystemMediaType {
    $letter = $env:SystemDrive.TrimEnd(':')
    $physical = @(Get-Partition -DriveLetter $letter -ErrorAction Stop | Get-Disk -ErrorAction Stop | Get-PhysicalDisk -ErrorAction Stop)
    if ($physical.Count -eq 0) {
        return 'Unknown'
    }
    return [string]$physical[0].MediaType
}

function Invoke-Defrag {
    param([Parameter(Mandatory)][string[]]$Arguments)
    $defrag = Join-Path $env:SystemRoot 'System32\defrag.exe'
    Write-RescueLog -Level 'INFO' -Message ("defrag {0}" -f ($Arguments -join ' '))
    $process = Start-Process -FilePath $defrag -ArgumentList $Arguments -Wait -PassThru -NoNewWindow
    return [int]$process.ExitCode
}

$dir = Join-Path $env:SystemRoot 'Logs\WindowsRescue'
if (-not (Test-Path -LiteralPath $dir)) {
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
}
$script:RescueLog = Join-Path $dir ('optimize_drives_{0}.log' -f (Get-Date -Format 'yyyyMMdd_HHmmss'))
$failed = $false
try {
    $media = Get-SystemMediaType
}
catch {
    $media = 'Unknown'
    Write-RescueLog -Level 'WARN' -Message ("Could not read the system disk media type: {0}" -f $_.Exception.Message)
}
Write-RescueLog -Level 'INFO' -Message "System drive media type: $media"

$optimize = Invoke-Defrag -Arguments @('/C', '/O', '/H')
if ($optimize -eq 0) {
    Write-RescueLog -Level 'OK' -Message 'Drive optimization finished.'
}
else {
    $failed = $true
    Write-RescueLog -Level 'ERROR' -Message "defrag /C /O failed with exit code $optimize."
}

if ($media -eq 'HDD') {
    $boot = Invoke-Defrag -Arguments @($env:SystemDrive, '/B', '/H')
    if ($boot -eq 0) {
        Write-RescueLog -Level 'OK' -Message 'Boot optimization finished.'
    }
    else {
        $failed = $true
        Write-RescueLog -Level 'ERROR' -Message "Boot optimization failed with exit code $boot."
    }
}
else {
    Write-RescueLog -Level 'INFO' -Message 'Boot optimization was skipped because the system disk is not a confirmed hard disk.'
}

Write-RescueLog -Level 'INFO' -Message ("Log: {0}" -f $script:RescueLog)
if ($failed) { exit 1 }
exit 0
