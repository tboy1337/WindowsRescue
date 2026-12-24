@echo off
rem Purpose: rename the Windows Update cache folders.

setlocal EnableExtensions DisableDelayedExpansion
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
cd /d "%SystemRoot%\System32" || exit /b 1
if defined WINDOWSRESCUE_EXTRACT goto :extract

fltmc >nul 2>&1
if not errorlevel 1 goto :run
net session >nul 2>&1
if not errorlevel 1 goto :run
echo ERROR: Run this script as administrator.
exit /b 1

:run
set "WR_DIR=%SystemRoot%\Logs\WindowsRescue\wr_%RANDOM%_%RANDOM%"
md "%WR_DIR%" || exit /b 1
set "WR_PS1=%WR_DIR%\run.ps1"
call :write_ps1
if errorlevel 1 goto :failed_write
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -ExecutionPolicy RemoteSigned -File "%WR_PS1%"
set "RC=%ERRORLEVEL%"
goto :cleanup

:failed_write
set "RC=1"

:cleanup
if exist "%WR_PS1%" del /f /q "%WR_PS1%"
rd "%WR_DIR%" || exit /b 1
exit /b %RC%

:extract
rem The extraction gate requires this caller-supplied path.
rem LINT:IGNORE E006
set "WR_PS1=%WINDOWSRESCUE_EXTRACT%"
goto :write_ps1

rem Write the embedded PowerShell script to WR_PS1 and return its write status.
:write_ps1
(
echo(# Rename the Windows Update download folders instead of deleting them, and put
echo(# them back if a required service cannot be started. A service that is already
echo(# stopped is not an error.
echo($ErrorActionPreference = 'Stop'
echo(
echo(function Write-RescueLog {
echo(    param^([string]$Level, [string]$Message^)
echo(    $line = '{0} [{1}] {2}' -f ^(Get-Date -Format 'yyyy-MM-dd HH:mm:ss'^), $Level, $Message
echo(    Write-Host $line
echo(    if ^($script:RescueLog^) {
echo(        try { Add-Content -LiteralPath $script:RescueLog -Value $line -Encoding UTF8 -ErrorAction Stop }
echo(        catch { Write-Warning ^"Cannot append to reset log: $_^" }
echo(    }
echo(}
echo(
echo(function Stop-IfRunning {
echo(    param^([Parameter^(Mandatory^)][string]$Name^)
echo(    $service = Get-Service -Name $Name -ErrorAction Stop
echo(    if ^(-not $service^) {
echo(        Write-RescueLog -Level 'INFO' -Message ^"Service $Name is not installed.^"
echo(        return
echo(    }
echo(    if ^($service.Status -eq 'Stopped'^) {
echo(        Write-RescueLog -Level 'INFO' -Message ^"Service $Name is already stopped.^"
echo(        return
echo(    }
echo(    Stop-Service -Name $Name -Confirm:$false -ErrorAction Stop
echo(    $service.Refresh^(^)
echo(    if ^(^(Get-Service -Name $Name^).Status -ne 'Stopped'^) {
echo(        throw ^"Service $Name did not stop.^"
echo(    }
echo(    Write-RescueLog -Level 'OK' -Message ^"Stopped $Name.^"
echo(}
echo(
echo(function Start-IfAllowed {
echo(    param^([Parameter^(Mandatory^)][string]$Name^)
echo(    $service = Get-Service -Name $Name -ErrorAction Stop
echo(    if ^($service.Status -eq 'Running'^) {
echo(        Write-RescueLog -Level 'OK' -Message ^"Service $Name is already running.^"
echo(        return $true
echo(    }
echo(    try {
echo(        Start-Service -Name $Name -ErrorAction Stop
echo(    }
echo(    catch {
echo(        Write-RescueLog -Level 'ERROR' -Message ^(^"Could not start {0}: {1}^" -f $Name, $_.Exception.Message^)
echo(        return $false
echo(    }
echo(    if ^(^(Get-Service -Name $Name^).Status -ne 'Running'^) {
echo(        Write-RescueLog -Level 'ERROR' -Message ^"Service $Name did not reach Running.^"
echo(        return $false
echo(    }
echo(    Write-RescueLog -Level 'OK' -Message ^"Started $Name.^"
echo(    return $true
echo(}
echo(
echo(function Rename-UpdateFolder {
echo(    param^([Parameter^(Mandatory^)][string]$Path^)
echo(    if ^(-not ^(Test-Path -LiteralPath $Path^)^) {
echo(        Write-RescueLog -Level 'INFO' -Message ^"Folder is already absent: $Path^"
echo(        return $null
echo(    }
echo(    $stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
echo(    $leaf = Split-Path -Path $Path -Leaf
echo(    $destination = '{0}.old_{1}' -f $Path, $stamp
echo(    if ^(Test-Path -LiteralPath $destination^) {
echo(        throw ^"A backup folder already exists: $destination^"
echo(    }
echo(    Rename-Item -LiteralPath $Path -NewName ^('{0}.old_{1}' -f $leaf, $stamp^) -ErrorAction Stop
echo(    Write-RescueLog -Level 'OK' -Message ^"Renamed $Path to $destination^"
echo(    return $destination
echo(}
echo(
echo(function Restore-UpdateFolder {
echo(    param^([string]$Backup, [string]$Original^)
echo(    if ^(-not $Backup -or -not ^(Test-Path -LiteralPath $Backup^)^) {
echo(        return
echo(    }
echo(    if ^(Test-Path -LiteralPath $Original^) {
echo(        Write-RescueLog -Level 'WARN' -Message ^"Left the backup in place because $Original already exists: $Backup^"
echo(        return
echo(    }
echo(    Rename-Item -LiteralPath $Backup -NewName ^(Split-Path -Path $Original -Leaf^) -ErrorAction Stop
echo(    Write-RescueLog -Level 'OK' -Message ^"Restored $Original^"
echo(}
echo(
echo(function Get-CacheStartMode {
echo(    param^([string]$Name^)
echo(    $service = Get-CimInstance -ClassName Win32_Service -Filter ^"Name='$Name'^" -ErrorAction Stop
echo(    switch ^($service.StartMode^) {
echo(        'Disabled' { return 'disabled' }
echo(        'Manual' { return 'demand' }
echo(        'Auto' {
echo(            if ^($null -eq $service.DelayedAutoStart^) { throw ^"Cannot determine delayed start for $Name.^" }
echo(            if ^($service.DelayedAutoStart^) { return 'delayed-auto' }
echo(            return 'auto'
echo(        }
echo(        default { throw ^"Cannot preserve startup mode for $Name.^" }
echo(    }
echo(}
echo(
echo(function Set-CacheStartMode {
echo(    param^([string]$Name, [string]$Mode^)
echo(    ^& ^(Join-Path ^([Environment]::SystemDirectory^) 'sc.exe'^) config $Name start= $Mode ^| Out-Host
echo(    $code = $LASTEXITCODE
echo(    if ^($code -eq 0^) { return $true }
echo(    # Windows Installer is owned by TrustedInstaller. Administrators can stop it
echo(    # but cannot change its startup type, so access denied is not a reset failure.
echo(    if ^($code -eq 5^) {
echo(        Write-RescueLog -Level 'WARN' -Message ^(^"Startup mode of {0} cannot be changed ^(access denied^). Continuing without disabling it.^" -f $Name^)
echo(        return $false
echo(    }
echo(    throw ^"Cannot set $Name startup to $Mode ^(sc.exe exit $code^).^"
echo(}
echo(
echo(function Protect-CacheMove {
echo(    param^([array]$Services, [hashtable]$Modes, [hashtable]$Held^)
echo(    foreach ^($name in $Services^) {
echo(        $mode = Get-CacheStartMode $name
echo(        if ^($mode -eq 'disabled' -and ^($Held.ContainsKey^($name^) -or $Modes[$name] -eq 'disabled'^)^) { continue }
echo(        if ^($mode -ne $Modes[$name]^) { throw ^"Concurrent change to startup mode of $name; leaving it alone.^" }
echo(        $Held[$name] = $true
echo(        if ^(^(Set-CacheStartMode $name 'disabled'^) -eq $false^) {
echo(            $Held.Remove^($name^)
echo(        }
echo(    }
echo(}
echo(
echo(function Restore-CacheStartMode {
echo(    param^([hashtable]$Modes, [hashtable]$Held^)
echo(    foreach ^($name in @^($Held.Keys^)^) {
echo(        try {
echo(            $current = Get-CacheStartMode $name
echo(            if ^($current -eq 'disabled'^) { Set-CacheStartMode $name $Modes[$name] }
echo(            elseif ^($current -ne $Modes[$name]^) { throw ^"Startup mode changed independently: $current^" }
echo(            $Held.Remove^($name^)
echo(        }
echo(        catch { Write-Warning ^"Unable to restore startup mode of ${name}: $_^" }
echo(    }
echo(    if ^($Held.Count^) { throw 'Some service startup modes could not be restored.' }
echo(}
echo(
echo(function Invoke-UpdateCacheReset {
echo(    param^([Parameter^(Mandatory^)][string]$WindowsDirectory^)
echo(    $services = @^('wuauserv', 'bits', 'cryptsvc', 'msiserver'^)
echo(    $paths = @^(^(Join-Path $WindowsDirectory 'SoftwareDistribution'^), ^(Join-Path $WindowsDirectory 'System32\catroot2'^)^)
echo(    $owned = @^(^)
echo(    $running = @^(^)
echo(    $backups = @{}
echo(    $modes = @{}
echo(    $held = @{}
echo(    $committed = $false
echo(    $keepJournal = $false
echo(    $dir = Join-Path $WindowsDirectory 'Logs\WindowsRescue'
echo(    $null = [IO.Directory]::CreateDirectory^($dir^)
echo(    $journal = Join-Path $dir 'cache-reset-recovery.json'
echo(    # CreateNew excludes concurrent resets. On abrupt termination the baseline
echo(    # survives for manual recovery; never overwrite it with already-disabled modes.
echo(    try { $stream = [IO.File]::Open^($journal, 'CreateNew', 'Write', 'Read'^) }
echo(    catch {
echo(        if ^([IO.File]::Exists^($journal^)^) {
echo(            throw ^"Another reset is active or was interrupted. Check $journal and restore its service baseline before retrying.^"
echo(        }
echo(        throw
echo(    }
echo(    try {
echo(        foreach ^($name in $services^) {
echo(            $service = Get-Service -Name $name -ErrorAction Stop
echo(            $modes[$name] = Get-CacheStartMode $name
echo(            if ^($service.Status -eq 'Stopped'^) { continue }
echo(            if ^($service.Status -ne 'Running' -or $modes[$name] -eq 'disabled'^) {
echo(                throw ^"Cannot safely restore the initial state of $name.^"
echo(            }
echo(            $running += $name
echo(        }
echo(        $data = [Text.Encoding]::UTF8.GetBytes^(^(@{ StartModes=$modes; Running=$running } ^| ConvertTo-Json^)^)
echo(        $stream.Write^($data, 0, $data.Length^)
echo(        $stream.Flush^($true^)
echo(        Protect-CacheMove $services $modes $held
echo(        foreach ^($name in $running^) {
echo(            $owned += $name
echo(            Stop-IfRunning -Name $name
echo(        }
echo(        foreach ^($name in $services^) {
echo(            if ^(^(Get-Service -Name $name -ErrorAction Stop^).Status -ne 'Stopped'^) {
echo(                throw ^"$name is not quiescent; caches were not renamed.^"
echo(            }
echo(        }
echo(        foreach ^($path in $paths^) { $backups[$path] = Rename-UpdateFolder -Path $path }
echo(        Restore-CacheStartMode $modes $held
echo(        foreach ^($name in @^('cryptsvc', 'bits', 'wuauserv', 'msiserver'^)^) {
echo(            if ^($name -in $owned -and -not ^(Start-IfAllowed -Name $name^)^) { throw ^"Could not restart $name.^" }
echo(        }
echo(        $committed = $true
echo(    }
echo(    finally {
echo(        if ^(-not $committed^) {
echo(            if ^(@^($backups.Values ^| Where-Object { $_ }^).Count -gt 0^) {
echo(                $safe = $true
echo(                try { Protect-CacheMove $services $modes $held }
echo(                catch { $safe = $false; Write-Warning ^"Cannot guard rollback: $_^" }
echo(                foreach ^($name in $services^) {
echo(                    if ^(-not $safe^) { break }
echo(                    try {
echo(                        if ^($name -in $owned^) { Stop-IfRunning -Name $name }
echo(                        if ^(^(Get-Service -Name $name -ErrorAction Stop^).Status -ne 'Stopped'^) { throw ^"$name is not stopped^" }
echo(                    }
echo(                    catch { $safe = $false; Write-Warning ^"Rollback: $_^" }
echo(                }
echo(                foreach ^($path in $paths^) {
echo(                    if ^(-not $backups[$path]^) { continue }
echo(                    if ^(-not $safe^) { Write-Warning ^"Retaining backup: $^($backups[$path]^)^"; continue }
echo(                    try { Restore-UpdateFolder -Backup $backups[$path] -Original $path }
echo(                    catch { Write-Warning ^"Restore failed for $^($backups[$path]^): $_^" }
echo(                }
echo(            }
echo(            try { Restore-CacheStartMode $modes $held }
echo(            catch { $keepJournal = $true; Write-Warning ^"$_ Baseline: $journal^" }
echo(            foreach ^($name in @^('cryptsvc', 'bits', 'wuauserv', 'msiserver'^)^) {
echo(                if ^($name -notin $owned^) { continue }
echo(                try { if ^(-not ^(Start-IfAllowed -Name $name^)^) { throw ^"$name remains stopped^" } }
echo(                catch { $keepJournal = $true; Write-Warning ^"Service recovery failed: $_ Baseline: $journal^" }
echo(            }
echo(        }
echo(        $stream.Dispose^(^)
echo(        if ^(-not $keepJournal^) { [IO.File]::Delete^($journal^) }
echo(    }
echo(}
echo(
echo($dir = Join-Path $env:SystemRoot 'Logs\WindowsRescue'
echo(if ^(-not ^(Test-Path -LiteralPath $dir^)^) {
echo(    New-Item -ItemType Directory -Path $dir -Force ^| Out-Null
echo(}
echo($script:RescueLog = Join-Path $dir ^('windowsupdate_reset_{0}.log' -f ^(Get-Date -Format 'yyyyMMdd_HHmmss'^)^)
echo(Write-RescueLog -Level 'INFO' -Message 'Windows Update reset started. Download folders are renamed, not deleted.'
echo(
echo(try {
echo(    Invoke-UpdateCacheReset -WindowsDirectory $env:SystemRoot
echo(    Write-RescueLog -Level 'OK' -Message 'Update caches reset; BITS jobs were preserved.'
echo(    exit 0
echo(}
echo(catch {
echo(    Write-RescueLog -Level 'ERROR' -Message $_.Exception.Message
echo(    exit 1
echo(}
) > "%WR_PS1%"
if errorlevel 1 exit /b 1
if not exist "%WR_PS1%" exit /b 1
exit /b 0
