# Download and install Windows updates. Driver updates are excluded unless
# WINDOWSRESCUE_INCLUDE_DRIVERS is 1. The PowerShell Gallery is trusted only
# while this process installs PSWindowsUpdate, then set back to Untrusted.
$ErrorActionPreference = 'Stop'

function Write-UpdateLog {
    param([string]$Message)
    Write-Host $Message
}

function Show-RestartCountdown {
    param([int]$Seconds = 60)
    Write-Host ''
    Write-Host ('=' * 70)
    Write-Host 'RESTART REQUIRED - SAVE YOUR WORK NOW!'
    Write-Host ('=' * 70)
    Write-Host 'Updates have been installed and require a restart to complete.'
    Write-Host "The computer will restart in $Seconds seconds."
    Write-Host "Press C to cancel, or any other key to restart now."
    $canReadKeys = $true
    for ($i = $Seconds; $i -gt 0; $i--) {
        Write-Host "`rRestart in: $i seconds... " -NoNewline
        if ($canReadKeys) {
        try {
            if ([Console]::KeyAvailable) {
                $key = [Console]::ReadKey($true)
                if ($key.Key -eq 'C') {
                    Write-Host ''
                    Write-Host 'Restart cancelled. Restart Windows when you can so the updates can finish.'
                    return $false
                }
                Write-Host ''
                Write-Host 'Restarting now.'
                return $true
            }
        }
        catch {
            $canReadKeys = $false
        }
        }
        Start-Sleep -Seconds 1
    }
    Write-Host ''
    Write-Host 'Restarting now.'
    return $true
}

function Install-WindowsUpdateModule {
    $changed = $false
    try {
        if (-not (Get-Module -ListAvailable -Name PSWindowsUpdate)) {
            Write-UpdateLog 'Installing the NuGet package provider.'
            Install-PackageProvider -Name NuGet -Force -Scope AllUsers -Confirm:$false | Out-Null
            $repository = Get-PSRepository -Name PSGallery
            if ($repository.InstallationPolicy -ne 'Trusted') {
                Write-UpdateLog 'Trusting PSGallery for this installation only.'
                Set-PSRepository -Name PSGallery -InstallationPolicy Trusted
                $changed = $true
            }
            # The module publisher is not Microsoft, so the publisher check is skipped.
            # The gallery policy is restored in the finally block.
            Install-Module -Name PSWindowsUpdate -Force -AllowClobber -Scope AllUsers -Confirm:$false -SkipPublisherCheck
            Write-UpdateLog 'PSWindowsUpdate is installed.'
        }
        Import-Module PSWindowsUpdate -Force -ErrorAction Stop
    }
    finally {
        if ($changed) {
            Set-PSRepository -Name PSGallery -InstallationPolicy Untrusted
            Write-UpdateLog 'PSGallery was set back to Untrusted.'
        }
    }
}

$logDir = Join-Path $env:SystemRoot 'Logs\WindowsRescue'
if (-not (Test-Path -LiteralPath $logDir)) {
    New-Item -ItemType Directory -Path $logDir -Force | Out-Null
}
$logPath = Join-Path $logDir ('windows_update_{0}.log' -f (Get-Date -Format 'yyyyMMdd_HHmmss'))
Start-Transcript -LiteralPath $logPath -Force | Out-Null
$includeDrivers = $env:WINDOWSRESCUE_INCLUDE_DRIVERS -eq '1'
try {
    Write-UpdateLog 'Windows Update starting.'
    Install-WindowsUpdateModule
    $search = @{ MicrosoftUpdate = $true }
    if ($includeDrivers) {
        Write-UpdateLog 'Driver updates are included.'
    }
    else {
        $search['NotCategory'] = 'Drivers'
        Write-UpdateLog 'Driver updates are excluded. Run update_windows.cmd /includedrivers to include them.'
    }
    $updates = @(Get-WindowsUpdate @search)
    if ($updates.Count -eq 0) {
        Write-UpdateLog 'No updates are available.'
        exit 0
    }
    Write-UpdateLog ("Found {0} update(s)." -f $updates.Count)
    foreach ($update in $updates) {
        Write-UpdateLog ("  - {0}" -f $update.Title)
    }
    $installResult = @(Get-WindowsUpdate @search -Install -AcceptAll -IgnoreReboot)
    $restartRequired = $false
    foreach ($result in $installResult) {
        if ($result.RebootRequired -eq $true) {
            $restartRequired = $true
        }
    }
    $silentReboot = Get-WURebootStatus -Silent
    if ($silentReboot -eq $true) {
        $restartRequired = $true
    }
    if (-not $restartRequired) {
        Write-UpdateLog 'No restart is required.'
        exit 0
    }
    if (Show-RestartCountdown -Seconds 60) {
        Restart-Computer -Force
    }
    exit 0
}
catch {
    Write-UpdateLog ("ERROR: {0}" -f $_.Exception.Message)
    exit 1
}
finally {
    try { Stop-Transcript | Out-Null }
    catch { Write-Host ("Could not close the transcript: {0}" -f $_.Exception.Message) }
}
