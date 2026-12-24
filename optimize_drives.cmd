@echo off
rem Purpose: optimize lettered fixed volumes and confirmed system HDD boot files.
setlocal EnableExtensions DisableDelayedExpansion
set "ERRORLEVEL="
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
cd /d "%SystemRoot%\System32" || exit /b 1
set "WR_SELF=%~f0"
set "WR_LEVEL="

:options
if not "%~2"=="" exit /b 2
rem Bracket form rejects a quoted-empty argument that the tilde modifier strips.
rem LINT:IGNORE SEC014
if not [%2]==[] exit /b 2
if /i "%~1"=="/dryrun" goto :preview
if /i "%~1"=="-DryRun" goto :preview
if /i "%~1"=="-WhatIf" goto :preview
if not "%~1"=="" exit /b 2
rem Bracket form rejects a quoted-empty argument that the tilde modifier strips.
rem LINT:IGNORE SEC014
if not [%1]==[] exit /b 2
if defined WINDOWSRESCUE_EXTRACT goto :extract
"%SystemRoot%\System32\fltmc.exe" >nul 2>&1
if not errorlevel 1 goto :admin_ok
"%SystemRoot%\System32\net.exe" session >nul 2>&1
if not errorlevel 1 goto :admin_ok
echo ERROR: Right-click this script and choose "Run as administrator".
rem Explorer creates a temporary cmd /c console. Other callers return directly.
set "WR_ENTRY=%~f0"
rem Delayed expansion is needed only for comparing literal command-line text.
rem LINT:IGNORE P024
setlocal EnableDelayedExpansion
if /i "!cmdcmdline!"=="!ComSpec! /c ""!WR_ENTRY!" "" "%SystemRoot%\System32\timeout.exe" /t 8 >nul 2>&1
exit /b 1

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
echo Dry run: optimize lettered fixed volumes and confirmed system HDD boot files. No changes or restart requested.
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
