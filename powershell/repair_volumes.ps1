# Scan fixed NTFS and ReFS volumes that have a drive letter. Spot-fix only when
# the scan reports errors, and ask before an offline fix of the system volume.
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

function Confirm-Repair {
    param([Parameter(Mandatory)][string]$Prompt)
    try {
        if ([Console]::IsInputRedirected) { return $false }
    }
    catch {
        return $false
    }
    $answer = Read-Host "$Prompt [Y/N]"
    return ($answer -match '^(?i:y(es)?)$')
}

function Test-ScanNeedsFix {
    param($Result)
    $text = ([string]$Result).Trim()
    if ([string]::IsNullOrWhiteSpace($text)) { return 'empty' }
    if ($text -in 'NoErrorsFound', 'ErrorsFixed', 'ScanNoErrorsFound', 'ScanErrorsFoundAndFixedOnline') { return 'clean' }
    if ($text -in 'ScanErrorsFixedOnlineAlsoNeedSpotFix', 'ScanErrorsFoundNeedSpotFix') { return 'repair' }
    return 'unknown'
}

if ($MyInvocation.InvocationName -ne '.') {
if ($DryRun) {
    Write-Host 'Dry run: scan lettered fixed NTFS/ReFS volumes and spot-fix confirmed NTFS records only. No repair or restart.'
    exit 0
}
$dir = Join-Path ([Environment]::GetFolderPath('Windows')) 'Logs\WindowsRescue'
if (-not (Test-Path -LiteralPath $dir)) {
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
}
$script:RescueLog = Join-Path $dir ('volumes_{0}.log' -f (Get-Date -Format 'yyyyMMdd_HHmmss'))
$systemLetter = [IO.Path]::GetPathRoot([Environment]::SystemDirectory).TrimEnd('\', ':')
if ($systemLetter -notmatch '^[a-z]$') { throw 'Cannot identify system volume.' }
$failed = $false
$volumes = @(Get-Volume -ErrorAction Stop | Where-Object {
        [string]$_.DriveLetter -match '^[a-z]$' -and
        $_.DriveType -eq 'Fixed' -and
        @('NTFS', 'ReFS') -contains [string]$_.FileSystem
    })
if ($volumes.Count -eq 0) {
    Write-RescueLog -Level 'ERROR' -Message 'No fixed NTFS or ReFS volumes with a drive letter were found.'
    exit 1
}

foreach ($volume in $volumes) {
    $letter = ([string]$volume.DriveLetter).ToUpperInvariant()
    Write-RescueLog -Level 'INFO' -Message ("Scanning {0}: ({1})." -f $letter, $volume.FileSystem)
    try {
        $scan = Repair-Volume -InputObject $volume -Scan -ErrorAction Stop
    }
    catch {
        $failed = $true
        Write-RescueLog -Level 'ERROR' -Message ("Scan of {0}: failed: {1}" -f $letter, $_.Exception.Message)
        continue
    }
    $state = Test-ScanNeedsFix -Result $scan
    Write-RescueLog -Level 'INFO' -Message ("Scan of {0}: {1}. Raw result: {2}" -f $letter, $state, (($scan | Out-String).Trim()))
    if ($state -eq 'clean') { continue }
    if ($state -ne 'repair') {
        $failed = $true
        Write-RescueLog -Level 'WARN' -Message ("Scan of {0}: was not recognized, so no spot fix was started." -f $letter)
        continue
    }
    if ($volume.FileSystem -ne 'NTFS') {
        $failed = $true
        Write-RescueLog -Level 'WARN' -Message "Scan of ${letter}: requested a spot fix, but $($volume.FileSystem) is not eligible. Only NTFS spot-fix is supported."
        continue
    }
    if ($letter -eq $systemLetter) {
        $agreed = Confirm-Repair "Spot-fix ${letter}:? The system volume may have to be repaired at the next restart"
        if (-not $agreed) {
            Write-RescueLog -Level 'INFO' -Message "Spot fix of ${letter}: was skipped."
            $failed = $true
            continue
        }
    }
    try {
        $fix = Repair-Volume -InputObject $volume -SpotFix -ErrorAction Stop
        if ([string]$fix -notin 'NoErrorsFound', 'ErrorsFixed', 'MinorErrorsFixedOrCleanup') {
            throw "Repair did not confirm completion (result '$fix')."
        }
        Write-RescueLog -Level 'OK' -Message ("Spot fix of {0}: {1}" -f $letter, (($fix | Out-String).Trim()))
    }
    catch {
        $failed = $true
        Write-RescueLog -Level 'ERROR' -Message ("Spot fix of {0}: failed: {1}" -f $letter, $_.Exception.Message)
    }
}

Write-RescueLog -Level 'INFO' -Message ("Log: {0}" -f $script:RescueLog)
if ($failed) { exit 1 }
exit 0
}
