# Decide and run a chkdsk pass for the system volume.
# Get-DriveRepairPlan is pure: it never starts chkdsk and never reboots.
param(
    [Parameter(Position = 0)]
    [ValidateSet('quick', 'mid', 'max')]
    [string]$Level = 'quick'
)

$ErrorActionPreference = 'Stop'
$script:RepairLevel = $Level

function Get-DriveRepairPlan {
    <#
    .SYNOPSIS
        Chooses the next chkdsk action from the file system, repair level, and an optional scan exit code.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$FileSystem,
        [Parameter(Mandatory)][ValidateSet('quick', 'mid', 'max')][string]$Level,
        [int]$ScanExit = -1,
        [bool]$BadClusters = $false
    )
    $normalized = $FileSystem.Trim().ToUpperInvariant()
    $isNtfs = $normalized -eq 'NTFS'
    $isFat = $normalized.StartsWith('FAT')
    if (-not $isNtfs -and -not $isFat) {
        return [pscustomobject]@{
            Action       = 'unsupported'
            Arguments    = @()
            PromptReboot = $false
            Message      = "File system $FileSystem is not repaired by chkdsk in this script."
        }
    }
    $clean = $ScanExit -eq 0 -or $ScanExit -eq 1
    if ($ScanExit -ge 0) {
        if ($clean -or $Level -eq 'quick') {
            $message = if ($clean) {
                'No offline repair is required.'
            }
            else {
                'Problems remain. Run the mid repair to schedule an offline fix. This quick check does not restart the PC.'
            }
            return [pscustomobject]@{
                Action       = 'done'
                Arguments    = @()
                PromptReboot = $false
                Message      = $message
            }
        }
        if ($isNtfs -and $Level -eq 'mid') {
            return [pscustomobject]@{
                Action       = 'chkdsk'
                Arguments    = @('/spotfix')
                PromptReboot = $true
                Message      = 'Offline spot fix of problems found by the scan.'
            }
        }
        return [pscustomobject]@{
            Action       = 'done'
            Arguments    = @()
            PromptReboot = $false
            Message      = "No further chkdsk action for exit code $ScanExit."
        }
    }
    if ($isNtfs -and ($Level -eq 'quick' -or $Level -eq 'mid')) {
        return [pscustomobject]@{
            Action       = 'chkdsk'
            Arguments    = @('/scan')
            PromptReboot = $false
            Message      = 'Online NTFS scan.'
        }
    }
    if ($isNtfs -and $Level -eq 'max') {
        $arguments = if ($BadClusters) { @('/b', '/x') } else { @('/r', '/x') }
        $message = if ($BadClusters) { 'NTFS bad-cluster re-evaluation.' } else { 'NTFS surface repair.' }
        return [pscustomobject]@{
            Action       = 'chkdsk'
            Arguments    = $arguments
            PromptReboot = $true
            Message      = $message
        }
    }
    if ($isFat -and $Level -eq 'quick') {
        return [pscustomobject]@{
            Action       = 'chkdsk'
            Arguments    = @()
            PromptReboot = $false
            Message      = 'Read-only FAT check.'
        }
    }
    if ($isFat -and $Level -eq 'mid') {
        return [pscustomobject]@{
            Action       = 'chkdsk'
            Arguments    = @('/f', '/x')
            PromptReboot = $true
            Message      = 'FAT repair.'
        }
    }
    return [pscustomobject]@{
        Action       = 'chkdsk'
        Arguments    = @('/r', '/x')
        PromptReboot = $true
        Message      = 'FAT surface repair.'
    }
}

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
        if ([Console]::IsInputRedirected) {
            return $false
        }
    }
    catch {
        return $false
    }
    $answer = Read-Host "$Prompt [Y/N]"
    return ($answer -match '^(?i:y(es)?)$')
}

function Invoke-Chkdsk {
    param(
        [Parameter(Mandatory)][string[]]$Arguments,
        [switch]$AnswerYes
    )
    $chkdsk = Join-Path $env:SystemRoot 'System32\chkdsk.exe'
    $yesFile = $null
    try {
        $start = @{
            FilePath     = $chkdsk
            ArgumentList = $Arguments
            Wait         = $true
            PassThru     = $true
            NoNewWindow  = $true
        }
        if ($AnswerYes) {
            $yesFile = Join-Path $env:TEMP ('windowsrescue_chkdsk_yes_{0}.txt' -f [guid]::NewGuid().ToString('N'))
            [IO.File]::WriteAllText($yesFile, "Y`r`n")
            $start['RedirectStandardInput'] = $yesFile
        }
        Write-RescueLog -Level 'INFO' -Message ("Running chkdsk {0}" -f ($Arguments -join ' '))
        $process = Start-Process @start
        return [int]$process.ExitCode
    }
    finally {
        if ($yesFile -and (Test-Path -LiteralPath $yesFile)) {
            Remove-Item -LiteralPath $yesFile -Force -ErrorAction SilentlyContinue
        }
    }
}

function Invoke-DriveRepair {
    $dir = Join-Path $env:SystemRoot 'Logs\WindowsRescue'
    if (-not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
    $script:RescueLog = Join-Path $dir ('drive_{0}_{1}.log' -f $Level, (Get-Date -Format 'yyyyMMdd_HHmmss'))
    $letter = $env:SystemDrive.TrimEnd(':')
    if ($letter.Length -ne 1) {
        Write-RescueLog -Level 'ERROR' -Message "System drive $($env:SystemDrive) is not a drive letter."
        return 1
    }
    $volume = Get-Volume -DriveLetter $letter -ErrorAction Stop
    $fileSystem = [string]$volume.FileSystem
    Write-RescueLog -Level 'INFO' -Message "Level $Level on $($env:SystemDrive) file system $fileSystem."
    $badClusters = $false
    if ($Level -eq 'max' -and $fileSystem.ToUpperInvariant() -eq 'NTFS') {
        $badClusters = Confirm-Repair 'Also re-evaluate bad clusters with chkdsk /b? It repeats the long surface scan'
    }
    $plan = Get-DriveRepairPlan -FileSystem $fileSystem -Level $Level -BadClusters $badClusters
    if ($plan.Action -eq 'unsupported') {
        Write-RescueLog -Level 'ERROR' -Message $plan.Message
        return 1
    }
    if (-not $plan.PromptReboot) {
        $exitCode = Invoke-Chkdsk -Arguments (@($env:SystemDrive) + @($plan.Arguments))
        Write-RescueLog -Level 'INFO' -Message "chkdsk exit code $exitCode. $($plan.Message)"
        $follow = Get-DriveRepairPlan -FileSystem $fileSystem -Level $Level -ScanExit $exitCode
        Write-RescueLog -Level 'INFO' -Message $follow.Message
        if ($follow.Action -ne 'chkdsk') {
            if ($exitCode -eq 0 -or $exitCode -eq 1) { return 0 }
            return $exitCode
        }
        $plan = $follow
    }
    $agreed = Confirm-Repair 'Schedule this offline repair and restart in 60 seconds? shutdown /a cancels the restart'
    if (-not $agreed) {
        Write-RescueLog -Level 'INFO' -Message 'Offline repair was not scheduled.'
        try {
            if ([Console]::IsInputRedirected) { return 2 }
        }
        catch {
            return 2
        }
        return 0
    }
    $offlineExit = Invoke-Chkdsk -Arguments (@($env:SystemDrive) + @($plan.Arguments)) -AnswerYes
    Write-RescueLog -Level 'INFO' -Message "Offline chkdsk exit code $offlineExit."
    if ($offlineExit -ne 0 -and $offlineExit -ne 1) {
        Write-RescueLog -Level 'ERROR' -Message 'The offline repair was not scheduled. The PC will not restart.'
        return $offlineExit
    }
    Write-RescueLog -Level 'INFO' -Message 'Restarting in 60 seconds. Run shutdown /a to cancel.'
    $shutdown = Join-Path $env:SystemRoot 'System32\shutdown.exe'
    $reboot = Start-Process -FilePath $shutdown -ArgumentList @(
        '/r', '/t', '60', '/c', 'WindowsRescue scheduled a disk repair. Run shutdown /a to cancel.'
    ) -Wait -PassThru -NoNewWindow
    if ($reboot.ExitCode -ne 0) {
        Write-RescueLog -Level 'ERROR' -Message ("shutdown failed with exit code {0}." -f $reboot.ExitCode)
        return [int]$reboot.ExitCode
    }
    return 0
}

if ($MyInvocation.InvocationName -ne '.') {
    try {
        $code = Invoke-DriveRepair
    }
    catch {
        Write-Host ("ERROR: {0}" -f $_.Exception.Message)
        $code = 1
    }
    exit $code
}
