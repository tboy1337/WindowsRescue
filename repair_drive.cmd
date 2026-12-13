@echo off
rem Purpose: check the Windows drive; offline repair requires confirmation.
setlocal EnableExtensions DisableDelayedExpansion
set "ERRORLEVEL="
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
cd /d "%SystemRoot%\System32" || exit /b 1
set "WR_LEVEL=quick"
if /i "%~1"=="quick" (
    set "WR_LEVEL=quick"
    goto :consume_level
)
if /i "%~1"=="mid" (
    set "WR_LEVEL=mid"
    goto :consume_level
)
if /i "%~1"=="max" (
    set "WR_LEVEL=max"
    goto :consume_level
)

goto :options

:consume_level
shift /1

:options
if not "%~2"=="" exit /b 2
if not [%2]==[] exit /b 2
if /i "%~1"=="/dryrun" goto :preview
if /i "%~1"=="-DryRun" goto :preview
if /i "%~1"=="-WhatIf" goto :preview
if not "%~1"=="" exit /b 2
if not [%1]==[] exit /b 2
if defined WINDOWSRESCUE_EXTRACT goto :extract
"%SystemRoot%\System32\fltmc.exe" >nul 2>&1
if not errorlevel 1 goto :admin_ok
"%SystemRoot%\System32\net.exe" session >nul 2>&1
if errorlevel 1 (
    echo ERROR: Administrator privileges required.
    exit /b 1
)

:admin_ok
rem Do not execute elevated helpers from user-writable %TEMP%.
set "WR_DIR=%SystemRoot%\Logs\WindowsRescue_stage_%RANDOM%_%RANDOM%"
md "%WR_DIR%" || exit /b 1
set "WR_PS1=%WR_DIR%\run.ps1"
call :write_ps1
if errorlevel 1 goto :failed_write
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -ExecutionPolicy RemoteSigned -File "%WR_PS1%" %WR_LEVEL%
set "RC=%ERRORLEVEL%"
goto :cleanup

:failed_write
set "RC=1"

:cleanup
if exist "%WR_PS1%" del /f /q "%WR_PS1%"
rd "%WR_DIR%" || exit /b 1
exit /b %RC%

:preview
echo Dry run %WR_LEVEL%: check the Windows drive; offline repair requires confirmation. No changes or restart requested.
exit /b 0

:extract
rem The extraction gate requires this caller-supplied path.
rem LINT:IGNORE E006
set "WR_PS1=%WINDOWSRESCUE_EXTRACT%"
goto :write_ps1

rem Write the embedded PowerShell script to WR_PS1 and return its write status.
:write_ps1
(
echo(# Decide and run a chkdsk pass for the system volume.
echo(# Get-DriveRepairPlan is pure: it never starts chkdsk and never reboots.
echo(param^(
echo(    [Parameter^(Position = 0^)]
echo(    [ValidateSet^('quick', 'mid', 'max'^)]
echo(    [string]$Level = 'quick',
echo(    [Alias^('WhatIf'^)][switch]$DryRun
echo(^)
echo(
echo($ErrorActionPreference = 'Stop'
echo(
echo(function Get-DriveRepairPlan {
echo(    ^<#
echo(    .SYNOPSIS
echo(        Chooses the next chkdsk action from the file system, repair level, and an optional scan exit code.
echo(    #^>
echo(    [CmdletBinding^(^)]
echo(    param^(
echo(        [Parameter^(Mandatory^)][string]$FileSystem,
echo(        [Parameter^(Mandatory^)][ValidateSet^('quick', 'mid', 'max'^)][string]$Level,
echo(        [int]$ScanExit = -1,
echo(        [bool]$BadClusters = $false
echo(    ^)
echo(    $normalized = $FileSystem.Trim^(^).ToUpperInvariant^(^)
echo(    $isNtfs = $normalized -eq 'NTFS'
echo(    $isFat = @^('FAT', 'FAT16', 'FAT32'^) -contains $normalized
echo(    if ^(-not $isNtfs -and -not $isFat^) {
echo(        return [pscustomobject]@{
echo(            Action       = 'unsupported'
echo(            Arguments    = @^(^)
echo(            PromptReboot = $false
echo(            Message      = ^"File system $FileSystem is not repaired by chkdsk in this script.^"
echo(        }
echo(    }
echo(    $clean = $ScanExit -eq 0 -or $ScanExit -eq 1
echo(    if ^($PSBoundParameters.ContainsKey^('ScanExit'^)^) {
echo(        if ^($clean -or $Level -eq 'quick'^) {
echo(            $message = if ^($clean^) {
echo(                'No offline repair is required.'
echo(            }
echo(            else {
echo(                ^"The scan returned $ScanExit; this is not proof of repairable corruption. Inspect the scan output.^"
echo(            }
echo(            return [pscustomobject]@{
echo(                Action       = 'done'
echo(                Arguments    = @^(^)
echo(                PromptReboot = $false
echo(                Message      = $message
echo(            }
echo(        }
echo(        return [pscustomobject]@{
echo(            Action       = 'done'
echo(            Arguments    = @^(^)
echo(            PromptReboot = $false
echo(            Message      = ^"No further chkdsk action for exit code $ScanExit.^"
echo(        }
echo(    }
echo(    if ^($isNtfs -and ^($Level -eq 'quick' -or $Level -eq 'mid'^)^) {
echo(        return [pscustomobject]@{
echo(            Action       = 'chkdsk'
echo(            Arguments    = @^('/scan'^)
echo(            PromptReboot = $false
echo(            Message      = 'Online NTFS scan.'
echo(        }
echo(    }
echo(    if ^($isNtfs -and $Level -eq 'max'^) {
echo(        $arguments = if ^($BadClusters^) { @^('/b', '/x'^) } else { @^('/r', '/x'^) }
echo(        $message = if ^($BadClusters^) { 'NTFS bad-cluster re-evaluation.' } else { 'NTFS surface repair.' }
echo(        return [pscustomobject]@{
echo(            Action       = 'chkdsk'
echo(            Arguments    = $arguments
echo(            PromptReboot = $true
echo(            Message      = $message
echo(        }
echo(    }
echo(    if ^($isFat -and $Level -eq 'quick'^) {
echo(        return [pscustomobject]@{
echo(            Action       = 'chkdsk'
echo(            Arguments    = @^(^)
echo(            PromptReboot = $false
echo(            Message      = 'Read-only FAT check.'
echo(        }
echo(    }
echo(    if ^($isFat -and $Level -eq 'mid'^) {
echo(        return [pscustomobject]@{
echo(            Action       = 'chkdsk'
echo(            Arguments    = @^('/f', '/x'^)
echo(            PromptReboot = $true
echo(            Message      = 'FAT repair.'
echo(        }
echo(    }
echo(    return [pscustomobject]@{
echo(        Action       = 'chkdsk'
echo(        Arguments    = @^('/r', '/x'^)
echo(        PromptReboot = $true
echo(        Message      = 'FAT surface repair.'
echo(    }
echo(}
echo(
echo(function Write-RescueLog {
echo(    param^([string]$Level, [string]$Message^)
echo(    $line = '{0} [{1}] {2}' -f ^(Get-Date -Format 'yyyy-MM-dd HH:mm:ss'^), $Level, $Message
echo(    Write-Host $line
echo(    if ^($script:RescueLog^) {
echo(        Add-Content -LiteralPath $script:RescueLog -Value $line -Encoding UTF8
echo(    }
echo(}
echo(
echo(function Confirm-Repair {
echo(    param^([Parameter^(Mandatory^)][string]$Prompt^)
echo(    try {
echo(        if ^([Console]::IsInputRedirected^) {
echo(            return $false
echo(        }
echo(    }
echo(    catch {
echo(        return $false
echo(    }
echo(    $answer = Read-Host ^"$Prompt [Y/N]^"
echo(    return ^($answer -match '^^^(?i:y^(es^)?^)$'^)
echo(}
echo(
echo(function Invoke-Chkdsk {
echo(    param^(
echo(        [Parameter^(Mandatory^)][string[]]$Arguments
echo(    ^)
echo(    $chkdsk = Join-Path ^([Environment]::SystemDirectory^) 'chkdsk.exe'
echo(    Write-RescueLog -Level 'INFO' -Message ^(^"Running chkdsk {0}^" -f ^($Arguments -join ' '^)^)
echo(    $process = Start-Process -FilePath $chkdsk -ArgumentList $Arguments -Wait -PassThru -NoNewWindow
echo(    return [int]$process.ExitCode
echo(}
echo(
echo(function Invoke-DriveRepair {
echo(    param^([ValidateSet^('quick', 'mid', 'max'^)][string]$Level, [switch]$DryRun^)
echo(    $drive = [IO.Path]::GetPathRoot^([Environment]::SystemDirectory^).TrimEnd^('\'^)
echo(    if ^($drive -notmatch '^^[A-Za-z]:$' -or $drive -ne $env:SystemDrive^) {
echo(        throw 'Cannot confirm the Windows system drive.'
echo(    }
echo(    if ^($DryRun^) {
echo(        Write-Host ^"Dry run: $Level disk check on $drive. No scan, repair, scheduling or restart.^"
echo(        return 0
echo(    }
echo(    $dir = Join-Path ^([Environment]::GetFolderPath^('Windows'^)^) 'Logs\WindowsRescue'
echo(    if ^(-not ^(Test-Path -LiteralPath $dir^)^) {
echo(        New-Item -ItemType Directory -Path $dir -Force ^| Out-Null
echo(    }
echo(    $script:RescueLog = Join-Path $dir ^('drive_{0}_{1}.log' -f $Level, ^(Get-Date -Format 'yyyyMMdd_HHmmss'^)^)
echo(    $letter = $drive.Substring^(0, 1^)
echo(    $volume = Get-Volume -DriveLetter $letter -ErrorAction Stop
echo(    $fileSystem = [string]$volume.FileSystem
echo(    if ^($volume.DriveType -ne 'Fixed' -or [string]$volume.DriveLetter -ne $letter^) {
echo(        throw 'Cannot confirm a fixed system volume.'
echo(    }
echo(    Write-RescueLog -Level 'INFO' -Message ^"Level $Level on $^($env:SystemDrive^) file system $fileSystem.^"
echo(    $badClusters = $false
echo(    if ^($Level -eq 'max' -and $fileSystem.ToUpperInvariant^(^) -eq 'NTFS'^) {
echo(        $badClusters = Confirm-Repair 'Also re-evaluate bad clusters with chkdsk /b? It repeats the long surface scan'
echo(    }
echo(    $plan = Get-DriveRepairPlan -FileSystem $fileSystem -Level $Level -BadClusters $badClusters
echo(    if ^($plan.Action -eq 'unsupported'^) {
echo(        Write-RescueLog -Level 'ERROR' -Message $plan.Message
echo(        return 1
echo(    }
echo(    if ^($Level -eq 'mid' -and $fileSystem -eq 'NTFS'^) {
echo(        # Unlike chkdsk.exe status 2/3, the Storage provider distinguishes
echo(        # confirmed spot-fix records from incomplete scans and full repairs.
echo(        $results = @^(Repair-Volume -InputObject $volume -Scan -ErrorAction Stop^)
echo(        if ^($results.Count -ne 1^) {
echo(            Write-RescueLog -Level 'WARN' -Message ^"Expected one Storage scan result; received $^($results.Count^). No repair requested.^"
echo(            return 1
echo(        }
echo(        $status = [string]$results[0]
echo(        Write-RescueLog -Level 'INFO' -Message ^"Volume scan returned '$status'.^"
echo(        if ^($status -in 'NoErrorsFound', 'ScanNoErrorsFound', 'ErrorsFixed', 'ScanErrorsFoundAndFixedOnline'^) { return 0 }
echo(        if ^($status -notin 'ScanErrorsFixedOnlineAlsoNeedSpotFix', 'ScanErrorsFoundNeedSpotFix'^) { return 1 }
echo(        $plan = [pscustomobject]@{ Arguments = @^('/spotfix'^); PromptReboot = $true }
echo(    }
echo(    if ^(-not $plan.PromptReboot^) {
echo(        $exitCode = Invoke-Chkdsk -Arguments ^(@^($drive^) + @^($plan.Arguments^)^)
echo(        Write-RescueLog -Level 'INFO' -Message ^"chkdsk exit code $exitCode. $^($plan.Message^)^"
echo(        $follow = Get-DriveRepairPlan -FileSystem $fileSystem -Level $Level -ScanExit $exitCode
echo(        Write-RescueLog -Level 'INFO' -Message $follow.Message
echo(        if ^($exitCode -eq 0 -or $exitCode -eq 1^) { return 0 }
echo(        return $exitCode
echo(    }
echo(    $agreed = Confirm-Repair ^"Request chkdsk $^($plan.Arguments -join ' '^) on ${drive}? A locked volume may be scheduled for the next restart^"
echo(    if ^(-not $agreed^) {
echo(        Write-RescueLog -Level 'INFO' -Message 'Offline repair was not scheduled.'
echo(        return 2
echo(    }
echo(    if ^('/b' -in $plan.Arguments -or '/spotfix' -in $plan.Arguments^) {
echo(        # These modes have no Win32_Volume.Chkdsk equivalent. Leave the native
echo(        # localized prompt visible; its exit code does not prove scheduling.
echo(        $offlineExit = Invoke-Chkdsk -Arguments ^(@^($drive^) + @^($plan.Arguments^)^)
echo(        Write-RescueLog -Level 'INFO' -Message ^"chkdsk returned $offlineExit. Verify scheduling with chkntfs $drive before restarting manually.^"
echo(        if ^($offlineExit -eq 1^) { return 0 }
echo(        return $offlineExit
echo(    }
echo(    $target = @^(Get-CimInstance -ClassName Win32_Volume -Filter ^"DriveLetter='$drive'^" -ErrorAction Stop^)
echo(    if ^($target.Count -ne 1 -or -not $volume.Path -or $target[0].DeviceID -ne $volume.Path^) { throw 'System volume identity changed.' }
echo(    $result = Invoke-CimMethod -InputObject $target[0] -MethodName Chkdsk -Arguments @{
echo(        FixErrors = $true; VigorousIndexCheck = $true; SkipFolderCycle = $false
echo(        ForceDismount = $false; RecoverBadSectors = '/r' -in $plan.Arguments; OkToRunAtBootUp = $true
echo(    } -ErrorAction Stop
echo(    Write-RescueLog -Level 'INFO' -Message ^"Win32_Volume.Chkdsk returned '$^($result.ReturnValue^)'.^"
echo(    if ^($null -eq $result.ReturnValue^) { return 1 }
echo(    if ^($result.ReturnValue -eq 0^) { return 0 }
echo(    if ^($result.ReturnValue -ne 1^) { return [int]$result.ReturnValue }
echo(    if ^(-not ^(Confirm-Repair 'Repair scheduled. Restart now without forcing apps closed? Choose N to restart later'^)^) { return 0 }
echo(    Write-RescueLog -Level 'INFO' -Message 'Requesting immediate, non-forced restart.'
echo(    $shutdownExe = Join-Path ^([Environment]::SystemDirectory^) 'shutdown.exe'
echo(    $reboot = Start-Process -FilePath $shutdownExe -ArgumentList @^(
echo(        '/r', '/t', '0', '/c', '^"WindowsRescue scheduled a disk repair.^"'
echo(    ^) -Wait -PassThru -NoNewWindow
echo(    if ^($reboot.ExitCode -ne 0^) {
echo(        Write-RescueLog -Level 'ERROR' -Message ^(^"shutdown failed with exit code {0}.^" -f $reboot.ExitCode^)
echo(        return [int]$reboot.ExitCode
echo(    }
echo(    return 0
echo(}
echo(
echo(if ^($MyInvocation.InvocationName -ne '.'^) {
echo(    try {
echo(        $code = Invoke-DriveRepair -Level $Level -DryRun:$DryRun
echo(    }
echo(    catch {
echo(        Write-Host ^(^"ERROR: {0}^" -f $_.Exception.Message^)
echo(        $code = 1
echo(    }
echo(    exit $code
echo(}
) > "%WR_PS1%"
if errorlevel 1 exit /b 1
if not exist "%WR_PS1%" exit /b 1
exit /b 0
