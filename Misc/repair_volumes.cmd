@echo off
rem Purpose: scan lettered fixed volumes and spot-fix confirmed NTFS records.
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
echo Dry run: scan lettered fixed volumes and spot-fix confirmed NTFS records. No changes or restart requested.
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
