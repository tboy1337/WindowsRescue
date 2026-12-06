@echo off
setlocal EnableExtensions DisableDelayedExpansion
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
cd /d "%SystemRoot%\System32" >nul 2>&1
if errorlevel 1 (
    echo ERROR: Could not change to %SystemRoot%\System32.
    exit /b 1
)

if defined WINDOWSRESCUE_EXTRACT goto :admin_ok
fltmc >nul 2>&1
if not errorlevel 1 goto :admin_ok
net session >nul 2>&1
if not errorlevel 1 goto :admin_ok
echo This script requires administrator privileges.
echo Right-click it and select "Run as administrator".
call :pause_end
exit /b 1
:admin_ok


if defined WINDOWSRESCUE_EXTRACT (
    set "WR_PS1=%WINDOWSRESCUE_EXTRACT%"
) else (
    set "WR_PS1=%TEMP%\windowsrescue_drive_%RANDOM%_%RANDOM%.ps1"
)
call :write_ps1
if errorlevel 1 exit /b 1
if defined WINDOWSRESCUE_EXTRACT exit /b 0

"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -ExecutionPolicy RemoteSigned -File "%WR_PS1%" %*
set "RC=%ERRORLEVEL%"
del /f /q "%WR_PS1%" >nul 2>&1
call :pause_end
exit /b %RC%

:write_ps1
setlocal DisableDelayedExpansion
(
echo(# Decide and run a chkdsk pass for the system volume.
echo(# Get-DriveRepairPlan is pure: it never starts chkdsk and never reboots.
echo(param(
echo(    [Parameter(Position = 0^)]
echo(    [ValidateSet('quick', 'mid', 'max'^)]
echo(    [string]$Level = 'quick'
echo(^)
echo(
echo($ErrorActionPreference = 'Stop'
echo($script:RepairLevel = $Level
echo(
echo(function Get-DriveRepairPlan {
echo(    ^<#
echo(    .SYNOPSIS
echo(        Chooses the next chkdsk action from the file system, repair level, and an optional scan exit code.
echo(    #^>
echo(    [CmdletBinding(^)]
echo(    param(
echo(        [Parameter(Mandatory^)][string]$FileSystem,
echo(        [Parameter(Mandatory^)][ValidateSet('quick', 'mid', 'max'^)][string]$Level,
echo(        [int]$ScanExit = -1,
echo(        [bool]$BadClusters = $false
echo(    ^)
echo(    $normalized = $FileSystem.Trim(^).ToUpperInvariant(^)
echo(    $isNtfs = $normalized -eq 'NTFS'
echo(    $isFat = $normalized.StartsWith('FAT'^)
echo(    if (-not $isNtfs -and -not $isFat^) {
echo(        return [pscustomobject]@{
echo(            Action       = 'unsupported'
echo(            Arguments    = @(^)
echo(            PromptReboot = $false
echo(            Message      = ^"File system $FileSystem is not repaired by chkdsk in this script.^"
echo(        }
echo(    }
echo(    $clean = $ScanExit -eq 0 -or $ScanExit -eq 1
echo(    if ($ScanExit -ge 0^) {
echo(        if ($clean -or $Level -eq 'quick'^) {
echo(            $message = if ($clean^) {
echo(                'No offline repair is required.'
echo(            }
echo(            else {
echo(                'Problems remain. Run the mid repair to schedule an offline fix. This quick check does not restart the PC.'
echo(            }
echo(            return [pscustomobject]@{
echo(                Action       = 'done'
echo(                Arguments    = @(^)
echo(                PromptReboot = $false
echo(                Message      = $message
echo(            }
echo(        }
echo(        if ($isNtfs -and $Level -eq 'mid'^) {
echo(            return [pscustomobject]@{
echo(                Action       = 'chkdsk'
echo(                Arguments    = @('/spotfix'^)
echo(                PromptReboot = $true
echo(                Message      = 'Offline spot fix of problems found by the scan.'
echo(            }
echo(        }
echo(        return [pscustomobject]@{
echo(            Action       = 'done'
echo(            Arguments    = @(^)
echo(            PromptReboot = $false
echo(            Message      = ^"No further chkdsk action for exit code $ScanExit.^"
echo(        }
echo(    }
echo(    if ($isNtfs -and ($Level -eq 'quick' -or $Level -eq 'mid'^)^) {
echo(        return [pscustomobject]@{
echo(            Action       = 'chkdsk'
echo(            Arguments    = @('/scan'^)
echo(            PromptReboot = $false
echo(            Message      = 'Online NTFS scan.'
echo(        }
echo(    }
echo(    if ($isNtfs -and $Level -eq 'max'^) {
echo(        $arguments = if ($BadClusters^) { @('/b', '/x'^) } else { @('/r', '/x'^) }
echo(        $message = if ($BadClusters^) { 'NTFS bad-cluster re-evaluation.' } else { 'NTFS surface repair.' }
echo(        return [pscustomobject]@{
echo(            Action       = 'chkdsk'
echo(            Arguments    = $arguments
echo(            PromptReboot = $true
echo(            Message      = $message
echo(        }
echo(    }
echo(    if ($isFat -and $Level -eq 'quick'^) {
echo(        return [pscustomobject]@{
echo(            Action       = 'chkdsk'
echo(            Arguments    = @(^)
echo(            PromptReboot = $false
echo(            Message      = 'Read-only FAT check.'
echo(        }
echo(    }
echo(    if ($isFat -and $Level -eq 'mid'^) {
echo(        return [pscustomobject]@{
echo(            Action       = 'chkdsk'
echo(            Arguments    = @('/f', '/x'^)
echo(            PromptReboot = $true
echo(            Message      = 'FAT repair.'
echo(        }
echo(    }
echo(    return [pscustomobject]@{
echo(        Action       = 'chkdsk'
echo(        Arguments    = @('/r', '/x'^)
echo(        PromptReboot = $true
echo(        Message      = 'FAT surface repair.'
echo(    }
echo(}
echo(
echo(function Write-RescueLog {
echo(    param([string]$Level, [string]$Message^)
echo(    $line = '{0} [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'^), $Level, $Message
echo(    Write-Host $line
echo(    if ($script:RescueLog^) {
echo(        Add-Content -LiteralPath $script:RescueLog -Value $line -Encoding UTF8
echo(    }
echo(}
echo(
echo(function Confirm-Repair {
echo(    param([Parameter(Mandatory^)][string]$Prompt^)
echo(    try {
echo(        if ([Console]::IsInputRedirected^) {
echo(            return $false
echo(        }
echo(    }
echo(    catch {
echo(        return $false
echo(    }
echo(    $answer = Read-Host ^"$Prompt [Y/N]^"
echo(    return ($answer -match '^^(?i:y(es^)?^)$'^)
echo(}
echo(
echo(function Invoke-Chkdsk {
echo(    param(
echo(        [Parameter(Mandatory^)][string[]]$Arguments,
echo(        [switch]$AnswerYes
echo(    ^)
echo(    $chkdsk = Join-Path $env:SystemRoot 'System32\chkdsk.exe'
echo(    $yesFile = $null
echo(    try {
echo(        $start = @{
echo(            FilePath     = $chkdsk
echo(            ArgumentList = $Arguments
echo(            Wait         = $true
echo(            PassThru     = $true
echo(            NoNewWindow  = $true
echo(        }
echo(        if ($AnswerYes^) {
echo(            $yesFile = Join-Path $env:TEMP ('windowsrescue_chkdsk_yes_{0}.txt' -f [guid]::NewGuid(^).ToString('N'^)^)
echo(            [IO.File]::WriteAllText($yesFile, ^"Y`r`n^"^)
echo(            $start['RedirectStandardInput'] = $yesFile
echo(        }
echo(        Write-RescueLog -Level 'INFO' -Message (^"Running chkdsk {0}^" -f ($Arguments -join ' '^)^)
echo(        $process = Start-Process @start
echo(        return [int]$process.ExitCode
echo(    }
echo(    finally {
echo(        if ($yesFile -and (Test-Path -LiteralPath $yesFile^)^) {
echo(            Remove-Item -LiteralPath $yesFile -Force -ErrorAction SilentlyContinue
echo(        }
echo(    }
echo(}
echo(
echo(function Invoke-DriveRepair {
echo(    $dir = Join-Path $env:SystemRoot 'Logs\WindowsRescue'
echo(    if (-not (Test-Path -LiteralPath $dir^)^) {
echo(        New-Item -ItemType Directory -Path $dir -Force ^| Out-Null
echo(    }
echo(    $script:RescueLog = Join-Path $dir ('drive_{0}_{1}.log' -f $Level, (Get-Date -Format 'yyyyMMdd_HHmmss'^)^)
echo(    $letter = $env:SystemDrive.TrimEnd(':'^)
echo(    if ($letter.Length -ne 1^) {
echo(        Write-RescueLog -Level 'ERROR' -Message ^"System drive $($env:SystemDrive^) is not a drive letter.^"
echo(        return 1
echo(    }
echo(    $volume = Get-Volume -DriveLetter $letter -ErrorAction Stop
echo(    $fileSystem = [string]$volume.FileSystem
echo(    Write-RescueLog -Level 'INFO' -Message ^"Level $Level on $($env:SystemDrive^) file system $fileSystem.^"
echo(    $badClusters = $false
echo(    if ($Level -eq 'max' -and $fileSystem.ToUpperInvariant(^) -eq 'NTFS'^) {
echo(        $badClusters = Confirm-Repair 'Also re-evaluate bad clusters with chkdsk /b? It repeats the long surface scan'
echo(    }
echo(    $plan = Get-DriveRepairPlan -FileSystem $fileSystem -Level $Level -BadClusters $badClusters
echo(    if ($plan.Action -eq 'unsupported'^) {
echo(        Write-RescueLog -Level 'ERROR' -Message $plan.Message
echo(        return 1
echo(    }
echo(    if (-not $plan.PromptReboot^) {
echo(        $exitCode = Invoke-Chkdsk -Arguments (@($env:SystemDrive^) + @($plan.Arguments^)^)
echo(        Write-RescueLog -Level 'INFO' -Message ^"chkdsk exit code $exitCode. $($plan.Message^)^"
echo(        $follow = Get-DriveRepairPlan -FileSystem $fileSystem -Level $Level -ScanExit $exitCode
echo(        Write-RescueLog -Level 'INFO' -Message $follow.Message
echo(        if ($follow.Action -ne 'chkdsk'^) {
echo(            if ($exitCode -eq 0 -or $exitCode -eq 1^) { return 0 }
echo(            return $exitCode
echo(        }
echo(        $plan = $follow
echo(    }
echo(    $agreed = Confirm-Repair 'Schedule this offline repair and restart in 60 seconds? shutdown /a cancels the restart'
echo(    if (-not $agreed^) {
echo(        Write-RescueLog -Level 'INFO' -Message 'Offline repair was not scheduled.'
echo(        try {
echo(            if ([Console]::IsInputRedirected^) { return 2 }
echo(        }
echo(        catch {
echo(            return 2
echo(        }
echo(        return 0
echo(    }
echo(    $offlineExit = Invoke-Chkdsk -Arguments (@($env:SystemDrive^) + @($plan.Arguments^)^) -AnswerYes
echo(    Write-RescueLog -Level 'INFO' -Message ^"Offline chkdsk exit code $offlineExit.^"
echo(    if ($offlineExit -ne 0 -and $offlineExit -ne 1^) {
echo(        Write-RescueLog -Level 'ERROR' -Message 'The offline repair was not scheduled. The PC will not restart.'
echo(        return $offlineExit
echo(    }
echo(    Write-RescueLog -Level 'INFO' -Message 'Restarting in 60 seconds. Run shutdown /a to cancel.'
echo(    $shutdown = Join-Path $env:SystemRoot 'System32\shutdown.exe'
echo(    $reboot = Start-Process -FilePath $shutdown -ArgumentList @(
echo(        '/r', '/t', '60', '/c', 'WindowsRescue scheduled a disk repair. Run shutdown /a to cancel.'
echo(    ^) -Wait -PassThru -NoNewWindow
echo(    if ($reboot.ExitCode -ne 0^) {
echo(        Write-RescueLog -Level 'ERROR' -Message (^"shutdown failed with exit code {0}.^" -f $reboot.ExitCode^)
echo(        return [int]$reboot.ExitCode
echo(    }
echo(    return 0
echo(}
echo(
echo(if ($MyInvocation.InvocationName -ne '.'^) {
echo(    try {
echo(        $code = Invoke-DriveRepair
echo(    }
echo(    catch {
echo(        Write-Host (^"ERROR: {0}^" -f $_.Exception.Message^)
echo(        $code = 1
echo(    }
echo(    exit $code
echo(}
) > "%WR_PS1%"
if not exist "%WR_PS1%" (
    echo ERROR: Could not write the helper script.
    endlocal
    exit /b 1
)
endlocal
exit /b 0

:pause_end
timeout /t 10 /nobreak >nul 2>&1
if errorlevel 1 ping -n 11 127.0.0.1 >nul
exit /b 0

