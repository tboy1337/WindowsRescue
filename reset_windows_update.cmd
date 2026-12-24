@echo off
rem Purpose: rename the Windows Update cache folders.

setlocal EnableExtensions DisableDelayedExpansion
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
cd /d "%SystemRoot%\System32" || exit /b 1
set "WR_SELF=%~f0"
if defined WINDOWSRESCUE_EXTRACT goto :extract

fltmc >nul 2>&1
if not errorlevel 1 goto :run
net session >nul 2>&1
if not errorlevel 1 goto :run
echo ERROR: Run this script as administrator.
exit /b 1

:run
call :resolve_powershell
if errorlevel 1 exit /b 1
call :stage_payload
if errorlevel 1 exit /b 1
call :extract_payload
if errorlevel 1 goto :failed_write
"%PSEXE%" -NoLogo -NoProfile -ExecutionPolicy RemoteSigned -File "%WR_PS1%"
set "RC=%ERRORLEVEL%"
goto :cleanup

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
# Rename the Windows Update download folders instead of deleting them, and put
# them back if a required service cannot be started. A service that is already
# stopped is not an error.
$ErrorActionPreference = 'Stop'

function Write-RescueLog {
    param([string]$Level, [string]$Message)
    $line = '{0} [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Level, $Message
    Write-Host $line
    if ($script:RescueLog) {
        try { Add-Content -LiteralPath $script:RescueLog -Value $line -Encoding UTF8 -ErrorAction Stop }
        catch { Write-Warning "Cannot append to reset log: $_" }
    }
}

function Stop-IfRunning {
    param([Parameter(Mandatory)][string]$Name)
    $service = Get-Service -Name $Name -ErrorAction Stop
    if (-not $service) {
        Write-RescueLog -Level 'INFO' -Message "Service $Name is not installed."
        return
    }
    if ($service.Status -eq 'Stopped') {
        Write-RescueLog -Level 'INFO' -Message "Service $Name is already stopped."
        return
    }
    Stop-Service -Name $Name -Confirm:$false -ErrorAction Stop
    $service.Refresh()
    if ((Get-Service -Name $Name).Status -ne 'Stopped') {
        throw "Service $Name did not stop."
    }
    Write-RescueLog -Level 'OK' -Message "Stopped $Name."
}

function Start-IfAllowed {
    param([Parameter(Mandatory)][string]$Name)
    $service = Get-Service -Name $Name -ErrorAction Stop
    if ($service.Status -eq 'Running') {
        Write-RescueLog -Level 'OK' -Message "Service $Name is already running."
        return $true
    }
    try {
        Start-Service -Name $Name -ErrorAction Stop
    }
    catch {
        Write-RescueLog -Level 'ERROR' -Message ("Could not start {0}: {1}" -f $Name, $_.Exception.Message)
        return $false
    }
    if ((Get-Service -Name $Name).Status -ne 'Running') {
        Write-RescueLog -Level 'ERROR' -Message "Service $Name did not reach Running."
        return $false
    }
    Write-RescueLog -Level 'OK' -Message "Started $Name."
    return $true
}

function Rename-UpdateFolder {
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) {
        Write-RescueLog -Level 'INFO' -Message "Folder is already absent: $Path"
        return $null
    }
    $stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
    $leaf = Split-Path -Path $Path -Leaf
    $destination = '{0}.old_{1}' -f $Path, $stamp
    if (Test-Path -LiteralPath $destination) {
        throw "A backup folder already exists: $destination"
    }
    Rename-Item -LiteralPath $Path -NewName ('{0}.old_{1}' -f $leaf, $stamp) -ErrorAction Stop
    Write-RescueLog -Level 'OK' -Message "Renamed $Path to $destination"
    return $destination
}

function Restore-UpdateFolder {
    param([string]$Backup, [string]$Original)
    if (-not $Backup -or -not (Test-Path -LiteralPath $Backup)) {
        return
    }
    if (Test-Path -LiteralPath $Original) {
        Write-RescueLog -Level 'WARN' -Message "Left the backup in place because $Original already exists: $Backup"
        return
    }
    Rename-Item -LiteralPath $Backup -NewName (Split-Path -Path $Original -Leaf) -ErrorAction Stop
    Write-RescueLog -Level 'OK' -Message "Restored $Original"
}

function Get-CacheStartMode {
    param([string]$Name)
    $service = Get-CimInstance -ClassName Win32_Service -Filter "Name='$Name'" -ErrorAction Stop
    switch ($service.StartMode) {
        'Disabled' { return 'disabled' }
        'Manual' { return 'demand' }
        'Auto' {
            if ($null -eq $service.DelayedAutoStart) { throw "Cannot determine delayed start for $Name." }
            if ($service.DelayedAutoStart) { return 'delayed-auto' }
            return 'auto'
        }
        default { throw "Cannot preserve startup mode for $Name." }
    }
}

function Set-CacheStartMode {
    param([string]$Name, [string]$Mode)
    & (Join-Path ([Environment]::SystemDirectory) 'sc.exe') config $Name start= $Mode | Out-Host
    $code = $LASTEXITCODE
    if ($code -eq 0) { return $true }
    # Windows Installer is owned by TrustedInstaller. Administrators can stop it
    # but cannot change its startup type, so access denied is not a reset failure.
    if ($code -eq 5) {
        Write-RescueLog -Level 'WARN' -Message ("Startup mode of {0} cannot be changed (access denied). Continuing without disabling it." -f $Name)
        return $false
    }
    throw "Cannot set $Name startup to $Mode (sc.exe exit $code)."
}

function Protect-CacheMove {
    param([array]$Services, [hashtable]$Modes, [hashtable]$Held)
    foreach ($name in $Services) {
        $mode = Get-CacheStartMode $name
        if ($mode -eq 'disabled' -and ($Held.ContainsKey($name) -or $Modes[$name] -eq 'disabled')) { continue }
        if ($mode -ne $Modes[$name]) { throw "Concurrent change to startup mode of $name; leaving it alone." }
        $Held[$name] = $true
        if ((Set-CacheStartMode $name 'disabled') -eq $false) {
            $Held.Remove($name)
        }
    }
}

function Restore-CacheStartMode {
    param([hashtable]$Modes, [hashtable]$Held)
    foreach ($name in @($Held.Keys)) {
        try {
            $current = Get-CacheStartMode $name
            if ($current -eq 'disabled') { Set-CacheStartMode $name $Modes[$name] }
            elseif ($current -ne $Modes[$name]) { throw "Startup mode changed independently: $current" }
            $Held.Remove($name)
        }
        catch { Write-Warning "Unable to restore startup mode of ${name}: $_" }
    }
    if ($Held.Count) { throw 'Some service startup modes could not be restored.' }
}

function Invoke-UpdateCacheReset {
    param([Parameter(Mandatory)][string]$WindowsDirectory)
    $services = @('wuauserv', 'bits', 'cryptsvc', 'msiserver')
    $paths = @((Join-Path $WindowsDirectory 'SoftwareDistribution'), (Join-Path $WindowsDirectory 'System32\catroot2'))
    $owned = @()
    $running = @()
    $backups = @{}
    $modes = @{}
    $held = @{}
    $committed = $false
    $keepJournal = $false
    $dir = Join-Path $WindowsDirectory 'Logs\WindowsRescue'
    $null = [IO.Directory]::CreateDirectory($dir)
    $journal = Join-Path $dir 'cache-reset-recovery.json'
    # CreateNew excludes concurrent resets. On abrupt termination the baseline
    # survives for manual recovery; never overwrite it with already-disabled modes.
    try { $stream = [IO.File]::Open($journal, 'CreateNew', 'Write', 'Read') }
    catch {
        if ([IO.File]::Exists($journal)) {
            throw "Another reset is active or was interrupted. Check $journal and restore its service baseline before retrying."
        }
        throw
    }
    try {
        foreach ($name in $services) {
            $service = Get-Service -Name $name -ErrorAction Stop
            $modes[$name] = Get-CacheStartMode $name
            if ($service.Status -eq 'Stopped') { continue }
            if ($service.Status -ne 'Running' -or $modes[$name] -eq 'disabled') {
                throw "Cannot safely restore the initial state of $name."
            }
            $running += $name
        }
        $data = [Text.Encoding]::UTF8.GetBytes((@{ StartModes=$modes; Running=$running } | ConvertTo-Json))
        $stream.Write($data, 0, $data.Length)
        $stream.Flush($true)
        Protect-CacheMove $services $modes $held
        foreach ($name in $running) {
            $owned += $name
            Stop-IfRunning -Name $name
        }
        foreach ($name in $services) {
            if ((Get-Service -Name $name -ErrorAction Stop).Status -ne 'Stopped') {
                throw "$name is not quiescent; caches were not renamed."
            }
        }
        foreach ($path in $paths) { $backups[$path] = Rename-UpdateFolder -Path $path }
        Restore-CacheStartMode $modes $held
        foreach ($name in @('cryptsvc', 'bits', 'wuauserv', 'msiserver')) {
            if ($name -in $owned -and -not (Start-IfAllowed -Name $name)) { throw "Could not restart $name." }
        }
        $committed = $true
    }
    finally {
        if (-not $committed) {
            if (@($backups.Values | Where-Object { $_ }).Count -gt 0) {
                $safe = $true
                try { Protect-CacheMove $services $modes $held }
                catch { $safe = $false; Write-Warning "Cannot guard rollback: $_" }
                foreach ($name in $services) {
                    if (-not $safe) { break }
                    try {
                        if ($name -in $owned) { Stop-IfRunning -Name $name }
                        if ((Get-Service -Name $name -ErrorAction Stop).Status -ne 'Stopped') { throw "$name is not stopped" }
                    }
                    catch { $safe = $false; Write-Warning "Rollback: $_" }
                }
                foreach ($path in $paths) {
                    if (-not $backups[$path]) { continue }
                    if (-not $safe) { Write-Warning "Retaining backup: $($backups[$path])"; continue }
                    try { Restore-UpdateFolder -Backup $backups[$path] -Original $path }
                    catch { Write-Warning "Restore failed for $($backups[$path]): $_" }
                }
            }
            try { Restore-CacheStartMode $modes $held }
            catch { $keepJournal = $true; Write-Warning "$_ Baseline: $journal" }
            foreach ($name in @('cryptsvc', 'bits', 'wuauserv', 'msiserver')) {
                if ($name -notin $owned) { continue }
                try { if (-not (Start-IfAllowed -Name $name)) { throw "$name remains stopped" } }
                catch { $keepJournal = $true; Write-Warning "Service recovery failed: $_ Baseline: $journal" }
            }
        }
        $stream.Dispose()
        if (-not $keepJournal) { [IO.File]::Delete($journal) }
    }
}

$dir = Join-Path $env:SystemRoot 'Logs\WindowsRescue'
if (-not (Test-Path -LiteralPath $dir)) {
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
}
$script:RescueLog = Join-Path $dir ('windowsupdate_reset_{0}.log' -f (Get-Date -Format 'yyyyMMdd_HHmmss'))
Write-RescueLog -Level 'INFO' -Message 'Windows Update reset started. Download folders are renamed, not deleted.'

try {
    Invoke-UpdateCacheReset -WindowsDirectory $env:SystemRoot
    Write-RescueLog -Level 'OK' -Message 'Update caches reset; BITS jobs were preserved.'
    exit 0
}
catch {
    Write-RescueLog -Level 'ERROR' -Message $_.Exception.Message
    exit 1
}
