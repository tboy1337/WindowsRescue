# Optimize lettered fixed drives using Windows' media-specific defaults. Boot optimization
# runs only when the system disk is a hard disk.
param([Alias('WhatIf')][switch]$DryRun)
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
    $letter = [IO.Path]::GetPathRoot([Environment]::SystemDirectory).Substring(0, 1)
    $partitions = @(Get-Partition -DriveLetter $letter -ErrorAction Stop)
    if ($partitions.Count -ne 1) { return 'Unknown' }
    $disks = @($partitions[0] | Get-Disk -ErrorAction Stop)
    if ($disks.Count -ne 1 -or [string]::IsNullOrWhiteSpace($disks[0].UniqueId)) { return 'Unknown' }
    $physical = @(Get-PhysicalDisk -UniqueId $disks[0].UniqueId -ErrorAction Stop | Where-Object { $_.UniqueId -eq $disks[0].UniqueId })
    if ($physical.Count -ne 1) {
        return 'Unknown'
    }
    return [string]$physical[0].MediaType
}

function Invoke-Defrag {
    param([Parameter(Mandatory)][string[]]$Arguments)
    $defrag = Join-Path ([Environment]::SystemDirectory) 'defrag.exe'
    Write-RescueLog -Level 'INFO' -Message ("defrag {0}" -f ($Arguments -join ' '))
    $process = Start-Process -FilePath $defrag -ArgumentList $Arguments -Wait -PassThru -NoNewWindow
    return [int]$process.ExitCode
}

function Get-DriveOptimizationTarget {
    Get-Volume -ErrorAction Stop | Where-Object {
        $_.DriveType -eq 'Fixed' -and [string]$_.DriveLetter -match '^[a-z]$' -and
        -not [string]::IsNullOrWhiteSpace($_.UniqueId) -and
        $_.FileSystem -in 'NTFS', 'ReFS', 'FAT', 'FAT32'
    } | Select-Object DriveLetter, UniqueId, FileSystem | Sort-Object DriveLetter -Unique
}

function Test-OptimizationTarget {
    param([Parameter(Mandatory)]$Expected)
    try {
        $now = @(Get-Volume -DriveLetter $Expected.DriveLetter -ErrorAction Stop)
        return ($now.Count -eq 1 -and $now[0].UniqueId -ceq $Expected.UniqueId -and
            $now[0].DriveLetter -eq $Expected.DriveLetter -and $now[0].DriveType -eq 'Fixed' -and
            $now[0].FileSystem -eq $Expected.FileSystem)
    }
    catch {
        Write-RescueLog -Level 'WARN' -Message "Could not recheck $($Expected.DriveLetter): $($_.Exception.Message)"
        return $false
    }
}

if ($MyInvocation.InvocationName -eq '.') { return }
if ($DryRun) {
    Write-Host 'Dry run: optimize lettered fixed volumes with defrag /O. Boot optimization requires a confirmed system HDD. No optimization started.'
    exit 0
}
$dir = Join-Path ([Environment]::GetFolderPath('Windows')) 'Logs\WindowsRescue'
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

$systemDrive = [IO.Path]::GetPathRoot([Environment]::SystemDirectory).TrimEnd('\')
$targets = @(Get-DriveOptimizationTarget)
if ($targets.Count -eq 0) { throw 'No supported fixed volumes with drive letters found.' }
foreach ($selected in $targets) {
    $target = "$($selected.DriveLetter):"
    if (-not (Test-OptimizationTarget $selected)) {
        Write-RescueLog -Level 'ERROR' -Message "Skipping $target because its identity or eligibility changed."
        $failed = $true
        continue
    }
    $optimize = Invoke-Defrag -Arguments @($target, '/O', '/H')
    if ($optimize -ne 0) {
        $failed = $true
        Write-RescueLog -Level 'ERROR' -Message "defrag $target /O failed with exit code $optimize."
    }
}

$bootTarget = @($targets | Where-Object { "$($_.DriveLetter):" -eq $systemDrive })
if (-not $failed -and $media -eq 'HDD' -and $bootTarget.Count -eq 1) {
    if ((Get-SystemMediaType) -ne 'HDD' -or -not (Test-OptimizationTarget $bootTarget[0])) {
        Write-RescueLog -Level 'ERROR' -Message 'The system HDD target changed before boot optimization; skipping it.'
        exit 1
    }
    $boot = Invoke-Defrag -Arguments @($systemDrive, '/B', '/H')
    if ($boot -eq 0) {
        Write-RescueLog -Level 'OK' -Message 'Boot optimization finished.'
    }
    else {
        $failed = $true
        Write-RescueLog -Level 'ERROR' -Message "Boot optimization failed with exit code $boot."
    }
}
else {
    Write-RescueLog -Level 'INFO' -Message 'Skipped boot optimization: it requires successful optimization and a confirmed fixed system HDD.'
}

Write-RescueLog -Level 'INFO' -Message ("Log: {0}" -f $script:RescueLog)
if ($failed) { exit 1 }
exit 0
