@echo off
rem Purpose: check the Windows drive; offline repair requires confirmation.
setlocal EnableExtensions DisableDelayedExpansion
set "ERRORLEVEL="
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
cd /d "%SystemRoot%\System32" || exit /b 1
set "WR_SELF=%~f0"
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
call :resolve_powershell
if errorlevel 1 exit /b 1
call :stage_payload
if errorlevel 1 exit /b 1
call :extract_payload
if errorlevel 1 goto :failed_write
"%PSEXE%" -NoLogo -NoProfile -ExecutionPolicy RemoteSigned -File "%WR_PS1%" %WR_LEVEL%
set "RC=%ERRORLEVEL%"
goto :cleanup

:preview
echo Dry run %WR_LEVEL%: check the Windows drive; offline repair requires confirmation. No changes or restart requested.
exit /b 0

rem Honor WINDOWSRESCUE_EXTRACT without running the payload.
:extract
rem The extraction gate requires this caller-supplied path.
rem LINT:IGNORE E006
set "WR_PS1=%WINDOWSRESCUE_EXTRACT%"
set "WR_DIR="
call :resolve_powershell
if errorlevel 1 exit /b 1
call :extract_payload
exit /b %ERRORLEVEL%


rem Resolve 64-bit Windows PowerShell, including Sysnative on WoW64.
:resolve_powershell
set "PSEXE=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if defined PROCESSOR_ARCHITEW6432 set "PSEXE=%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe"
if exist "%PSEXE%" exit /b 0
echo ERROR: Windows PowerShell was not found.
exit /b 1

rem Create a unique staging directory for the extracted payload.
:stage_payload
set "WR_DIR="
set "WR_STAGE_ROOT=%LOCALAPPDATA%\WindowsRescue"
"%SystemRoot%\System32\fltmc.exe" >nul 2>&1
if not errorlevel 1 set "WR_STAGE_ROOT=%SystemRoot%\Logs"
if /i "%WR_STAGE_ROOT%"=="%SystemRoot%\Logs" goto :stage_pick_dir
"%SystemRoot%\System32\net.exe" session >nul 2>&1
if not errorlevel 1 set "WR_STAGE_ROOT=%SystemRoot%\Logs"

:stage_pick_dir
if /i "%WR_STAGE_ROOT%"=="%SystemRoot%\Logs" goto :stage_elevated
if not exist "%WR_STAGE_ROOT%" md "%WR_STAGE_ROOT%"
if exist "%WR_STAGE_ROOT%" goto :stage_user
echo ERROR: Could not create a writable staging directory.
exit /b 1

:stage_user
set "WR_DIR=%WR_STAGE_ROOT%\stage_%RANDOM%_%RANDOM%"
goto :stage_make

:stage_elevated
set "WR_DIR=%WR_STAGE_ROOT%\WindowsRescue_stage_%RANDOM%_%RANDOM%"

:stage_make
md "%WR_DIR%"
if not errorlevel 1 goto :stage_ready
echo ERROR: Could not create a writable staging directory.
exit /b 1

:stage_ready
set "WR_PS1=%WR_DIR%\run.ps1"
exit /b 0


rem Extract the marked payload into WR_PS1 with CreateNew.
:extract_payload
set "WR_SELF=%~f0"
"%PSEXE%" -NoLogo -NoProfile -NonInteractive -Command "$ErrorActionPreference = 'Stop'; $self = $env:WR_SELF; if ([string]::IsNullOrWhiteSpace($self) -or -not [IO.File]::Exists($self)) { throw 'The launcher path is missing.' }; $bytes = [IO.File]::ReadAllBytes($self); for ($i = 0; $i -lt $bytes.Length; $i++) { if ($bytes[$i] -eq 10 -and ($i -eq 0 -or $bytes[$i - 1] -ne 13)) { throw 'The launcher must use CRLF line endings.' } }; $marker = [Text.Encoding]::ASCII.GetBytes([string]([char]13 + [char]10 + ':WR_PAYLOAD' + [char]13 + [char]10)); $offset = -1; for ($i = 0; $i -le ($bytes.Length - $marker.Length); $i++) { $ok = $true; for ($j = 0; $j -lt $marker.Length; $j++) { if ($bytes[$i + $j] -ne $marker[$j]) { $ok = $false; break } }; if ($ok) { $offset = $i } }; if ($offset -lt 0) { throw 'Invalid embedded payload' }; $dest = $env:WR_PS1; if (-not [string]::IsNullOrWhiteSpace($env:WINDOWSRESCUE_EXTRACT)) { $dest = $env:WINDOWSRESCUE_EXTRACT }; if ([string]::IsNullOrWhiteSpace($dest)) { throw 'The payload destination is missing.' }; if ([string]::IsNullOrWhiteSpace($env:WINDOWSRESCUE_EXTRACT) -and -not [string]::IsNullOrWhiteSpace($env:WR_DIR)) { $acl = New-Object System.Security.AccessControl.DirectorySecurity; $acl.SetAccessRuleProtection($true, $false); $inherit = [System.Security.AccessControl.InheritanceFlags]'ContainerInherit,ObjectInherit'; $none = [System.Security.AccessControl.PropagationFlags]::None; $allow = [System.Security.AccessControl.AccessControlType]::Allow; $rights = [System.Security.AccessControl.FileSystemRights]::FullControl; $identity = [Security.Principal.WindowsIdentity]::GetCurrent(); $principal = New-Object Security.Principal.WindowsPrincipal $identity; $ids = @($identity.User.Value); $owner = $identity.User.Value; if ($principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { $ids = @('S-1-5-18', 'S-1-5-32-544'); $owner = 'S-1-5-32-544' }; foreach ($sid in $ids) { $id = New-Object System.Security.Principal.SecurityIdentifier $sid; $acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule($id, $rights, $inherit, $none, $allow))) }; $acl.SetOwner((New-Object System.Security.Principal.SecurityIdentifier $owner)); Set-Acl -LiteralPath $env:WR_DIR -AclObject $acl }; $start = $offset + $marker.Length; $stream = [IO.File]::Open($dest, 'CreateNew', 'Write', 'None'); try { $stream.Write($bytes, $start, $bytes.Length - $start) } finally { $stream.Dispose() }; exit 0"
if errorlevel 1 exit /b 1
if not exist "%WR_PS1%" exit /b 1
exit /b 0

:failed_write
set "RC=1"
goto :cleanup

:cleanup
if defined WR_PS1 if exist "%WR_PS1%" del /f /q "%WR_PS1%"
if defined WR_DIR if exist "%WR_DIR%" rd "%WR_DIR%" || exit /b 1
exit /b %RC%

rem The remaining lines are PowerShell, not batch.
rem LINT:IGNORE S010
:WR_PAYLOAD
# Decide and run a chkdsk pass for the system volume.
# Get-DriveRepairPlan is pure: it never starts chkdsk and never reboots.
param(
    [Parameter(Position = 0)]
    [ValidateSet('quick', 'mid', 'max')]
    [string]$Level = 'quick',
    [Alias('WhatIf')][switch]$DryRun
)

$ErrorActionPreference = 'Stop'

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
    $isFat = @('FAT', 'FAT16', 'FAT32') -contains $normalized
    if (-not $isNtfs -and -not $isFat) {
        return [pscustomobject]@{
            Action       = 'unsupported'
            Arguments    = @()
            PromptReboot = $false
            Message      = "File system $FileSystem is not repaired by chkdsk in this script."
        }
    }
    $clean = $ScanExit -eq 0 -or $ScanExit -eq 1
    if ($PSBoundParameters.ContainsKey('ScanExit')) {
        if ($clean -or $Level -eq 'quick') {
            $message = if ($clean) {
                'No offline repair is required.'
            }
            else {
                "The scan returned $ScanExit; this is not proof of repairable corruption. Inspect the scan output."
            }
            return [pscustomobject]@{
                Action       = 'done'
                Arguments    = @()
                PromptReboot = $false
                Message      = $message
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
        [Parameter(Mandatory)][string[]]$Arguments
    )
    $chkdsk = Join-Path ([Environment]::SystemDirectory) 'chkdsk.exe'
    Write-RescueLog -Level 'INFO' -Message ("Running chkdsk {0}" -f ($Arguments -join ' '))
    $process = Start-Process -FilePath $chkdsk -ArgumentList $Arguments -Wait -PassThru -NoNewWindow
    return [int]$process.ExitCode
}

function Invoke-DriveRepair {
    param([ValidateSet('quick', 'mid', 'max')][string]$Level, [switch]$DryRun)
    $drive = [IO.Path]::GetPathRoot([Environment]::SystemDirectory).TrimEnd('\')
    if ($drive -notmatch '^[A-Za-z]:$' -or $drive -ne $env:SystemDrive) {
        throw 'Cannot confirm the Windows system drive.'
    }
    if ($DryRun) {
        Write-Host "Dry run: $Level disk check on $drive. No scan, repair, scheduling or restart."
        return 0
    }
    $dir = Join-Path ([Environment]::GetFolderPath('Windows')) 'Logs\WindowsRescue'
    if (-not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
    $script:RescueLog = Join-Path $dir ('drive_{0}_{1}.log' -f $Level, (Get-Date -Format 'yyyyMMdd_HHmmss'))
    $letter = $drive.Substring(0, 1)
    $volume = Get-Volume -DriveLetter $letter -ErrorAction Stop
    $fileSystem = [string]$volume.FileSystem
    if ($volume.DriveType -ne 'Fixed' -or [string]$volume.DriveLetter -ne $letter) {
        throw 'Cannot confirm a fixed system volume.'
    }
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
    if ($Level -eq 'mid' -and $fileSystem -eq 'NTFS') {
        # Unlike chkdsk.exe status 2/3, the Storage provider distinguishes
        # confirmed spot-fix records from incomplete scans and full repairs.
        $results = @(Repair-Volume -InputObject $volume -Scan -ErrorAction Stop)
        if ($results.Count -ne 1) {
            Write-RescueLog -Level 'WARN' -Message "Expected one Storage scan result; received $($results.Count). No repair requested."
            return 1
        }
        $status = [string]$results[0]
        Write-RescueLog -Level 'INFO' -Message "Volume scan returned '$status'."
        if ($status -in 'NoErrorsFound', 'ScanNoErrorsFound', 'ErrorsFixed', 'ScanErrorsFoundAndFixedOnline') { return 0 }
        if ($status -notin 'ScanErrorsFixedOnlineAlsoNeedSpotFix', 'ScanErrorsFoundNeedSpotFix') { return 1 }
        $plan = [pscustomobject]@{ Arguments = @('/spotfix'); PromptReboot = $true }
    }
    if (-not $plan.PromptReboot) {
        $exitCode = Invoke-Chkdsk -Arguments (@($drive) + @($plan.Arguments))
        Write-RescueLog -Level 'INFO' -Message "chkdsk exit code $exitCode. $($plan.Message)"
        $follow = Get-DriveRepairPlan -FileSystem $fileSystem -Level $Level -ScanExit $exitCode
        Write-RescueLog -Level 'INFO' -Message $follow.Message
        if ($exitCode -eq 0 -or $exitCode -eq 1) { return 0 }
        return $exitCode
    }
    $agreed = Confirm-Repair "Request chkdsk $($plan.Arguments -join ' ') on ${drive}? A locked volume may be scheduled for the next restart"
    if (-not $agreed) {
        Write-RescueLog -Level 'INFO' -Message 'Offline repair was not scheduled.'
        return 2
    }
    if ('/b' -in $plan.Arguments -or '/spotfix' -in $plan.Arguments) {
        # These modes have no Win32_Volume.Chkdsk equivalent. Leave the native
        # localized prompt visible; its exit code does not prove scheduling.
        $offlineExit = Invoke-Chkdsk -Arguments (@($drive) + @($plan.Arguments))
        Write-RescueLog -Level 'INFO' -Message "chkdsk returned $offlineExit. Verify scheduling with chkntfs $drive before restarting manually."
        if ($offlineExit -eq 1) { return 0 }
        return $offlineExit
    }
    $target = @(Get-CimInstance -ClassName Win32_Volume -Filter "DriveLetter='$drive'" -ErrorAction Stop)
    if ($target.Count -ne 1 -or -not $volume.Path -or $target[0].DeviceID -ne $volume.Path) { throw 'System volume identity changed.' }
    $result = Invoke-CimMethod -InputObject $target[0] -MethodName Chkdsk -Arguments @{
        FixErrors = $true; VigorousIndexCheck = $true; SkipFolderCycle = $false
        ForceDismount = $false; RecoverBadSectors = '/r' -in $plan.Arguments; OkToRunAtBootUp = $true
    } -ErrorAction Stop
    Write-RescueLog -Level 'INFO' -Message "Win32_Volume.Chkdsk returned '$($result.ReturnValue)'."
    if ($null -eq $result.ReturnValue) { return 1 }
    if ($result.ReturnValue -eq 0) { return 0 }
    if ($result.ReturnValue -ne 1) { return [int]$result.ReturnValue }
    if (-not (Confirm-Repair 'Repair scheduled. Restart now without forcing apps closed? Choose N to restart later')) { return 0 }
    Write-RescueLog -Level 'INFO' -Message 'Requesting immediate, non-forced restart.'
    $shutdownExe = Join-Path ([Environment]::SystemDirectory) 'shutdown.exe'
    $reboot = Start-Process -FilePath $shutdownExe -ArgumentList @(
        '/r', '/t', '0', '/c', '"WindowsRescue scheduled a disk repair."'
    ) -Wait -PassThru -NoNewWindow
    if ($reboot.ExitCode -ne 0) {
        Write-RescueLog -Level 'ERROR' -Message ("shutdown failed with exit code {0}." -f $reboot.ExitCode)
        return [int]$reboot.ExitCode
    }
    return 0
}

if ($MyInvocation.InvocationName -ne '.') {
    try {
        $code = Invoke-DriveRepair -Level $Level -DryRun:$DryRun
    }
    catch {
        Write-Host ("ERROR: {0}" -f $_.Exception.Message)
        $code = 1
    }
    exit $code
}
