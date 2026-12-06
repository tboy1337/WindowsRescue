# Scan fixed NTFS and ReFS volumes that have a drive letter. Spot-fix only when
# the scan reports errors, and ask before an offline fix of the system volume.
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
    $text = (($Result | Out-String).Trim())
    if ([string]::IsNullOrWhiteSpace($text)) { return 'empty' }
    if ($text -match 'NoErrorsFound') { return 'clean' }
    if ($text -match 'ErrorsFound|ScanAndFixRequired|NeedsSpotFix|Dirty') { return 'repair' }
    return 'unknown'
}

if ($MyInvocation.InvocationName -ne '.') {
$dir = Join-Path $env:SystemRoot 'Logs\WindowsRescue'
if (-not (Test-Path -LiteralPath $dir)) {
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
}
$script:RescueLog = Join-Path $dir ('volumes_{0}.log' -f (Get-Date -Format 'yyyyMMdd_HHmmss'))
$systemLetter = $env:SystemDrive.TrimEnd(':').ToUpperInvariant()
$failed = $false
$volumes = @(Get-Volume -ErrorAction Stop | Where-Object {
        $_.DriveLetter -and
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
        $scan = Repair-Volume -DriveLetter $letter -Scan -ErrorAction Stop
    }
    catch {
        $failed = $true
        Write-RescueLog -Level 'ERROR' -Message ("Scan of {0}: failed: {1}" -f $letter, $_.Exception.Message)
        continue
    }
    $state = Test-ScanNeedsFix -Result $scan
    Write-RescueLog -Level 'INFO' -Message ("Scan of {0}: {1}. Raw result: {2}" -f $letter, $state, (($scan | Out-String).Trim()))
    if ($state -eq 'clean') { continue }
    if ($state -eq 'unknown' -or $state -eq 'empty') {
        $failed = $true
        Write-RescueLog -Level 'WARN' -Message ("Scan of {0}: was not recognized, so no spot fix was started." -f $letter)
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
        $fix = Repair-Volume -DriveLetter $letter -SpotFix -ErrorAction Stop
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
