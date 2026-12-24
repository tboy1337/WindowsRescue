@echo off
rem Purpose: flush DNS, renew DHCP, and report network blockers.
setlocal EnableExtensions DisableDelayedExpansion
set "ERRORLEVEL="
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
cd /d "%SystemRoot%\System32" || exit /b 1
set "WR_SELF=%~f0"
if defined WINDOWSRESCUE_EXTRACT goto :extract
"%SystemRoot%\System32\fltmc.exe" >nul 2>&1
if not errorlevel 1 goto :admin_ok
"%SystemRoot%\System32\net.exe" session >nul 2>&1
if not errorlevel 1 goto :admin_ok
echo ERROR: Administrator privileges required.
exit /b 1

:admin_ok
call :resolve_powershell
if errorlevel 1 exit /b 1
call :stage_payload
if errorlevel 1 exit /b 1
call :extract_payload
if errorlevel 1 goto :failed_write
"%PSEXE%" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File "%WR_PS1%"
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
# Safe network repairs: flush DNS, start the DNS client if it is stopped, and
# renew leases on adapters that are actually using DHCP. Proxy, DNS server,
# Winsock, and TCP/IP settings are reported and left alone.
$ErrorActionPreference = 'Stop'

function Start-RescueLog {
    $dir = Join-Path $env:SystemRoot 'Logs\WindowsRescue'
    if (-not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
    $script:RescueLog = Join-Path $dir ('network_{0}.log' -f (Get-Date -Format 'yyyyMMdd_HHmmss'))
}

function Write-RescueLog {
    param(
        [Parameter(Mandatory)][string]$Level,
        [Parameter(Mandatory)][string]$Message
    )
    $line = '{0} [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Level, $Message
    Write-Host $line
    if ($script:RescueLog) {
        Add-Content -LiteralPath $script:RescueLog -Value $line -Encoding UTF8
    }
}

function Invoke-Native {
    param(
        [Parameter(Mandatory)][string]$FilePath,
        [Parameter(Mandatory)][string[]]$ArgumentList
    )
    # Leave stderr on the console: in Windows PowerShell 5.1, redirecting it
    # into the pipeline under Stop can abort before the exit code is read.
    $output = & $FilePath @ArgumentList
    return [pscustomobject]@{
        ExitCode = $LASTEXITCODE
        Output   = ($output -join [Environment]::NewLine)
    }
}

function Test-RescueConnectivity {
    $probe = New-Object System.Net.NetworkInformation.Ping
    try { return $probe.Send('1.1.1.1', 2000).Status -eq [Net.NetworkInformation.IPStatus]::Success }
    finally { $probe.Dispose() }
}

function Invoke-NetworkRepair {
    Start-RescueLog
    $failed = $false
    Write-RescueLog -Level 'INFO' -Message 'Network repair started. DNS servers, proxy, Winsock, and the TCP/IP stack are not changed.'

    try {
        $dnsClient = Get-Service -Name 'Dnscache' -ErrorAction Stop
        if ($dnsClient.Status -eq 'Running') {
            Write-RescueLog -Level 'OK' -Message 'DNS Client service is running.'
        }
        elseif ($dnsClient.StartType -eq 'Disabled') {
            Write-RescueLog -Level 'WARN' -Message 'DNS Client service is disabled. It was not started.'
        }
        elseif ($dnsClient.Status -eq 'Stopped') {
            Start-Service -Name 'Dnscache' -ErrorAction Stop
            if ((Get-Service -Name 'Dnscache' -ErrorAction Stop).Status -ne 'Running') {
                throw 'DNS Client did not reach Running.'
            }
            Write-RescueLog -Level 'OK' -Message 'DNS Client service started.'
        }
        else {
            Write-RescueLog -Level 'WARN' -Message ("DNS Client is {0}; not starting it." -f $dnsClient.Status)
        }
    }
    catch {
        $failed = $true
        Write-RescueLog -Level 'ERROR' -Message ("DNS Client service check failed: {0}" -f $_.Exception.Message)
    }

    try {
        $flush = Invoke-Native -FilePath "$env:SystemRoot\System32\ipconfig.exe" -ArgumentList @('/flushdns')
        if ($flush.ExitCode -ne 0) { throw "Exit $($flush.ExitCode): $($flush.Output)" }
        Write-RescueLog -Level 'OK' -Message 'DNS resolver cache flushed.'
    }
    catch {
        $failed = $true
        Write-RescueLog -Level 'ERROR' -Message ("DNS flush failed: {0}" -f $_.Exception.Message)
    }

    try {
        $dhcpInterfaces = @(Get-NetIPInterface -AddressFamily IPv4 -ErrorAction Stop | Where-Object {
                $_.Dhcp -eq 'Enabled' -and $_.ConnectionState -eq 'Connected'
            })
        if ($dhcpInterfaces.Count -eq 0) {
            Write-RescueLog -Level 'INFO' -Message 'No connected IPv4 adapter is using DHCP. No lease was renewed.'
        }
        foreach ($iface in $dhcpInterfaces) {
            try {
                $index = [uint32]$iface.InterfaceIndex
                if (-not $index) { throw 'No interface index for DHCP renewal.' }
                try { $live = @(Get-NetIPInterface -InterfaceIndex $index -AddressFamily IPv4 -ErrorAction Stop) }
                catch {
                    if ($_.FullyQualifiedErrorId -notlike 'CmdletizationQuery_NotFound*') { throw }
                    $live = @()
                }
                if ($live.Count -eq 0 -or ($live.Count -eq 1 -and ($live[0].ConnectionState -ne 'Connected' -or $live[0].Dhcp -ne 'Enabled'))) {
                    Write-RescueLog -Level 'INFO' -Message "Interface $index is no longer eligible for renewal."
                    continue
                }
                if ($live.Count -ne 1 -or $live[0].InterfaceIndex -ne $index) { throw "Ambiguous IPv4 interface index $index." }
                $alias = [string]$live[0].InterfaceAlias
                if ([string]::IsNullOrWhiteSpace($alias) -or $alias -match '[*?"]') { throw "Cannot target adapter '$alias' literally with ipconfig." }
                $renew = Invoke-Native -FilePath "$env:SystemRoot\System32\ipconfig.exe" -ArgumentList @('/renew', $alias)
                if ($renew.ExitCode -ne 0) { throw "Exit $($renew.ExitCode): $($renew.Output)" }
                Write-RescueLog -Level 'OK' -Message ("Renewed the DHCP lease on {0}." -f $alias)
            }
            catch {
                $failed = $true
                Write-RescueLog -Level 'ERROR' -Message ("DHCP renew failed on {0}: {1}" -f $iface.InterfaceAlias, $_.Exception.Message)
            }
        }
    }
    catch {
        $failed = $true
        Write-RescueLog -Level 'ERROR' -Message ("Could not inspect DHCP adapters: {0}" -f $_.Exception.Message)
    }

    try {
        $profiles = @(Get-NetFirewallProfile -PolicyStore ActiveStore -ErrorAction Stop)
        if (-not $profiles.Count) { throw 'No effective firewall profiles returned.' }
        $disabledProfiles = @($profiles | Where-Object { [string]$_.Enabled -ne 'True' })
        if ($disabledProfiles.Count -eq 0) {
            Write-RescueLog -Level 'OK' -Message 'Windows Firewall is enabled for every profile.'
        }
        else {
            $names = ($disabledProfiles | ForEach-Object { $_.Name }) -join ', '
            Write-RescueLog -Level 'INFO' -Message ("Firewall profile off (not changed): {0}" -f $names)
        }
    }
    catch {
        Write-RescueLog -Level 'WARN' -Message ("Could not read firewall profiles: {0}" -f $_.Exception.Message)
    }

    try {
        $proxy = Get-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction Stop
        if ($proxy -and [int]$proxy.ProxyEnable -eq 1) {
            Write-RescueLog -Level 'INFO' -Message 'A user proxy is enabled. It was left in place.'
        }
        else {
            Write-RescueLog -Level 'OK' -Message 'The manual proxy is not enabled for the current user.'
        }
    }
    catch {
        Write-RescueLog -Level 'WARN' -Message ("Could not read proxy settings: {0}" -f $_.Exception.Message)
    }

    try {
        if (Test-RescueConnectivity) {
            Write-RescueLog -Level 'OK' -Message '1.1.1.1 answered the test packet.'
        }
        else {
            Write-RescueLog -Level 'INFO' -Message '1.1.1.1 did not answer. DNS servers were not changed.'
        }
    }
    catch {
        Write-RescueLog -Level 'WARN' -Message ("Connectivity test unavailable: {0}" -f $_.Exception.Message)
    }

    Write-RescueLog -Level 'INFO' -Message ("Log: {0}" -f $script:RescueLog)
    if ($failed) { return 1 }
    return 0
}

if ($MyInvocation.InvocationName -ne '.') { exit (Invoke-NetworkRepair) }
