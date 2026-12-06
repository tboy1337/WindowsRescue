# Download and install Windows updates. Driver updates are excluded unless
# WINDOWSRESCUE_INCLUDE_DRIVERS is 1.
$ErrorActionPreference = 'Stop'

function Write-UpdateLog {
    param([string]$Message)
    Write-Host $Message
}

function Read-RestartKey {
    if ([Console]::IsInputRedirected -or -not [Environment]::UserInteractive) {
        throw 'No interactive console.'
    }
    if ([Console]::KeyAvailable) { return [Console]::ReadKey($true).Key }
}

function Show-RestartCountdown {
    param([int]$Seconds = 60)
    Write-Host ''
    Write-Host ('=' * 70)
    Write-Host 'RESTART REQUIRED - SAVE YOUR WORK NOW!'
    Write-Host ('=' * 70)
    Write-Host 'Updates have been installed and require a restart to complete.'
    Write-Host "Press R within $Seconds seconds to restart now, or C to defer."
    for ($i = $Seconds; $i -gt 0; $i--) {
        Write-Host "`rWaiting for confirmation: $i seconds... " -NoNewline
        try {
            $key = Read-RestartKey
            if ($key -eq 'C') {
                    Write-Host ''
                    Write-Host 'Restart cancelled. Restart Windows when you can so the updates can finish.'
                    return $false
            }
            if ($key -eq 'R') { return $true }
        }
        catch {
            Write-Host 'No cancellation input available. Restart manually.'
            return $false
        }
        Start-Sleep -Seconds 1
    }
    Write-Host ''
    Write-Host 'No confirmation. Restart manually.'
    return $false
}

function Get-UpdateRecordKey {
    param($Record, [hashtable]$Ids)
    if ($Record.Identity.UpdateID) { return [string]$Record.Identity.UpdateID }
    if ($Record.UpdateID) { return [string]$Record.UpdateID }
    if (-not $Record.Title) { throw 'Update record has neither ID nor title.' }
    if ($Ids.ContainsKey($Record.Title)) {
        if (-not $Ids[$Record.Title]) { throw "Ambiguous update title: $($Record.Title)" }
        return $Ids[$Record.Title]
    }
    return ('title:' + $Record.Title)
}

function Assert-UpdateInstalled {
    param([array]$Updates, [array]$Results)
    # PSWindowsUpdate emits multiple records per update (accept, download, install).
    $installed = @{}
    $seen = @{}
    $ids = @{}
    foreach ($record in (@($Updates) + @($Results))) {
        $id = $record.Identity.UpdateID
        if (-not $id) { $id = $record.UpdateID }
        if ($id -and $record.Title) {
            if (-not $ids.ContainsKey($record.Title)) { $ids[$record.Title] = [string]$id }
            elseif ($ids[$record.Title] -ne [string]$id) { $ids[$record.Title] = $null }
        }
    }
    foreach ($result in $Results) {
        $key = Get-UpdateRecordKey -Record $result -Ids $ids
        if (-not $key -or $result.Result -notin @('Accepted', 'Downloaded', 'Installed')) {
            throw "Update not confirmed: $($result.Title) [$($result.Result)]"
        }
        $seen[$key] = $true
        if ($result.Result -eq 'Installed') { $installed[$key] = 1 + [int]$installed[$key] }
    }
    foreach ($key in $seen.Keys) {
        if (-not $installed[$key]) { throw "Update never reached Installed: $key" }
    }
    foreach ($update in $Updates) {
        $key = Get-UpdateRecordKey -Record $update -Ids $ids
        if (-not $key -or -not $installed[$key]) { throw "Missing install confirmation: $($update.Title)" }
        $installed[$key]--
    }
}

function Install-WindowsUpdateModule {
    if (-not (Get-Module -ListAvailable -Name PSWindowsUpdate)) {
        Write-UpdateLog 'Installing the NuGet package provider.'
        Install-PackageProvider -Name NuGet -Force -Scope AllUsers -Confirm:$false | Out-Null
        Install-Module -Name PSWindowsUpdate -Repository PSGallery -Force -AllowClobber -Scope AllUsers -Confirm:$false
        Write-UpdateLog 'PSWindowsUpdate is installed.'
    }
    Import-Module PSWindowsUpdate -Force -ErrorAction Stop
}

$logDir = Join-Path $env:SystemRoot 'Logs\WindowsRescue'
if (-not (Test-Path -LiteralPath $logDir)) {
    New-Item -ItemType Directory -Path $logDir -Force | Out-Null
}
$logPath = Join-Path $logDir ('windows_update_{0}.log' -f (Get-Date -Format 'yyyyMMdd_HHmmss'))
Start-Transcript -LiteralPath $logPath -Force | Out-Null
$includeDrivers = $env:WINDOWSRESCUE_INCLUDE_DRIVERS -eq '1'
$installAttempted = $false
$installStatus = @{ RestartRequired = $false }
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
        if ((Get-WURebootStatus -Silent) -eq $true) {
            Write-UpdateLog 'Windows already requires a restart. Restart manually.'
            exit 3010
        }
        exit 0
    }
    Write-UpdateLog ("Found {0} update(s)." -f $updates.Count)
    foreach ($update in $updates) {
        Write-UpdateLog ("  - {0}" -f $update.Title)
    }
    $installAttempted = $true
    $installResult = @(Get-WindowsUpdate @search -Install -AcceptAll -IgnoreReboot | ForEach-Object {
        if ($_.RebootRequired -eq $true) { $installStatus.RestartRequired = $true }
        $_
    })
    Assert-UpdateInstalled -Updates $updates -Results $installResult
    $silentReboot = Get-WURebootStatus -Silent
    if ($silentReboot -eq $true) {
        $installStatus.RestartRequired = $true
    }
    if (-not $installStatus.RestartRequired) {
        Write-UpdateLog 'No restart is required.'
        exit 0
    }
    if (Show-RestartCountdown -Seconds 60) {
        Restart-Computer
    }
    else { exit 3010 }
    exit 0
}
catch {
    Write-UpdateLog ("ERROR: {0}" -f $_.Exception.Message)
    if ($installAttempted) {
        try { if ((Get-WURebootStatus -Silent) -eq $true) { $installStatus.RestartRequired = $true } }
        catch { Write-UpdateLog ("Could not query restart status: {0}" -f $_.Exception.Message) }
        if ($installStatus.RestartRequired) {
            Write-UpdateLog 'Windows requires a restart despite the failed update. Restart manually.'
            exit 3010
        }
    }
    exit 1
}
finally {
    try { Stop-Transcript | Out-Null }
    catch { Write-Host ("Could not close the transcript: {0}" -f $_.Exception.Message) }
}
