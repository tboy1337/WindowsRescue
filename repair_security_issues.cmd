@echo off
rem Purpose: turn firewall, Defender, and Guest protections back on.
setlocal EnableExtensions DisableDelayedExpansion
set "ERRORLEVEL="
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
cd /d "%SystemRoot%\System32" || exit /b 1
if defined WINDOWSRESCUE_EXTRACT goto :extract
"%SystemRoot%\System32\fltmc.exe" >nul 2>&1
if not errorlevel 1 goto :admin_ok
"%SystemRoot%\System32\net.exe" session >nul 2>&1
if not errorlevel 1 goto :admin_ok
echo ERROR: Administrator privileges required.
exit /b 1

:admin_ok
rem Never execute an elevated helper from %TEMP%.
set "WR_BASE=%SystemRoot%\Logs"

:stage
set "WR_DIR=%WR_BASE%\WindowsRescue_stage_%RANDOM%_%RANDOM%"
md "%WR_DIR%" || exit /b 1
set "WR_PS1=%WR_DIR%\run.ps1"
call :write_ps1
if errorlevel 1 goto :failed_write
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File "%WR_PS1%"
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
echo(# Turn the firewall and Defender real-time protection back on when they are off,
echo(# and disable the built-in Guest account. Remote Desktop, shares, certificates,
rem LINT:IGNORE SEC010
echo(# scheduled tasks, and the password policy are reported and not changed.
echo($ErrorActionPreference = 'Stop'
echo(
echo(function Start-RescueLog {
echo(    $dir = Join-Path $env:SystemRoot 'Logs\WindowsRescue'
echo(    if ^(-not ^(Test-Path -LiteralPath $dir^)^) {
echo(        New-Item -ItemType Directory -Path $dir -Force ^| Out-Null
echo(    }
echo(    $script:RescueLog = Join-Path $dir ^('security_{0}.log' -f ^(Get-Date -Format 'yyyyMMdd_HHmmss'^)^)
echo(}
echo(
echo(function Write-RescueLog {
echo(    param^(
echo(        [Parameter^(Mandatory^)][string]$Level,
echo(        [Parameter^(Mandatory^)][string]$Message
echo(    ^)
echo(    $line = '{0} [{1}] {2}' -f ^(Get-Date -Format 'yyyy-MM-dd HH:mm:ss'^), $Level, $Message
echo(    Write-Host $line
echo(    if ^($script:RescueLog^) {
echo(        Add-Content -LiteralPath $script:RescueLog -Value $line -Encoding UTF8
echo(    }
echo(}
echo(
echo(function Invoke-SecurityRepair {
echo(    Start-RescueLog
echo(    $failed = $false
echo(    Write-RescueLog -Level 'INFO' -Message 'Security repair started. Remote Desktop, shares, certificates, tasks, and password policy are not changed.'
echo(
echo(    try {
echo(        $profiles = @^(Get-NetFirewallProfile -PolicyStore ActiveStore -ErrorAction Stop^)
echo(        if ^(-not $profiles.Count^) { throw 'No effective firewall profiles returned.' }
echo(        $disabled = @^($profiles ^| Where-Object { [string]$_.Enabled -ne 'True' }^)
echo(        if ^($disabled.Count -eq 0^) {
echo(            Write-RescueLog -Level 'OK' -Message 'Windows Firewall is already enabled for every profile.'
echo(        }
echo(        else {
echo(            foreach ^($firewallProfile in $disabled^) {
rem LINT:IGNORE S003
echo(                Set-NetFirewallProfile -Name $firewallProfile.Name -Enabled True -ErrorAction Stop
echo(            }
echo(            $enabledNames = @^(Get-NetFirewallProfile -PolicyStore ActiveStore -ErrorAction Stop ^| Where-Object { [string]$_.Enabled -eq 'True' } ^| ForEach-Object { $_.Name }^)
echo(            foreach ^($firewallProfile in $profiles^) {
echo(                if ^($enabledNames -notcontains $firewallProfile.Name^) {
echo(                    throw ^"Firewall profile not verified as enabled: $^($firewallProfile.Name^). Check effective policy.^"
echo(                }
echo(            }
echo(            Write-RescueLog -Level 'OK' -Message 'Windows Firewall enabled for every profile that was off.'
echo(        }
echo(    }
echo(    catch {
echo(        $failed = $true
echo(        Write-RescueLog -Level 'ERROR' -Message ^(^"Firewall repair failed: {0}^" -f $_.Exception.Message^)
echo(    }
echo(
echo(    try {
echo(        $defender = $null
echo(        try {
echo(            $defender = Get-Service -Name 'WinDefend' -ErrorAction Stop
echo(        }
echo(        catch {
echo(            if ^($_.FullyQualifiedErrorId -notlike 'NoServiceFoundForGivenName*'^) { throw }
echo(        }
echo(        if ^(-not $defender -or $defender.Status -ne 'Running'^) {
echo(            Write-RescueLog -Level 'INFO' -Message 'Microsoft Defender service is not running. Real-time protection was not changed.'
echo(        }
echo(        else {
echo(            $status = Get-MpComputerStatus -ErrorAction Stop
echo(            if ^($null -eq $status.RealTimeProtectionEnabled^) { throw 'Defender did not report real-time protection status.' }
echo(            if ^($status.RealTimeProtectionEnabled^) {
echo(                Write-RescueLog -Level 'OK' -Message 'Defender real-time protection is already on.'
echo(            }
echo(            elseif ^($status.AMRunningMode -in 'Passive', 'Passive Mode', 'SxS Passive Mode', 'EDR Block Mode'^) {
echo(                Write-RescueLog -Level 'INFO' -Message ^(^"Defender is in {0}; real-time monitoring left unchanged.^" -f $status.AMRunningMode^)
echo(            }
echo(            else {
rem LINT:IGNORE S003
echo(                Set-MpPreference -DisableRealtimeMonitoring $false -ErrorAction Stop
echo(                $after = Get-MpComputerStatus -ErrorAction Stop
echo(                if ^(-not $after.RealTimeProtectionEnabled^) {
echo(                    throw 'Defender real-time protection is still off. Tamper Protection or policy may be blocking the change.'
echo(                }
echo(                else {
echo(                    Write-RescueLog -Level 'OK' -Message 'Defender real-time protection turned on.'
echo(                }
echo(            }
echo(        }
echo(    }
echo(    catch {
echo(        $failed = $true
echo(        Write-RescueLog -Level 'ERROR' -Message ^(^"Defender check failed: {0}^" -f $_.Exception.Message^)
echo(    }
echo(
echo(    try {
echo(        $guest = Get-LocalUser -ErrorAction Stop ^| Where-Object { $_.SID.Value -like '*-501' } ^| Select-Object -First 1
echo(        if ^(-not $guest^) {
echo(            Write-RescueLog -Level 'INFO' -Message 'Built-in Guest account was not found.'
echo(        }
echo(        elseif ^(-not $guest.Enabled^) {
echo(            Write-RescueLog -Level 'OK' -Message ^(^"Built-in Guest account is already disabled: {0}^" -f $guest.Name^)
echo(        }
echo(        else {
echo(            Disable-LocalUser -SID $guest.SID -ErrorAction Stop
echo(            $check = Get-LocalUser -SID $guest.SID -ErrorAction Stop
echo(            if ^(-not $check -or $null -eq $check.Enabled -or $check.Enabled^) {
echo(                throw 'Could not verify that Guest was disabled.'
echo(            }
echo(            Write-RescueLog -Level 'OK' -Message ^(^"Disabled built-in Guest account: {0}^" -f $guest.Name^)
echo(        }
echo(    }
echo(    catch {
echo(        $failed = $true
echo(        Write-RescueLog -Level 'ERROR' -Message ^(^"Guest account check failed: {0}^" -f $_.Exception.Message^)
echo(    }
echo(
echo(    try {
echo(        $rdp = Get-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server' -Name 'fDenyTSConnections' -ErrorAction Stop
echo(        if ^([int]$rdp.fDenyTSConnections -eq 0^) {
echo(            Write-RescueLog -Level 'INFO' -Message 'Remote Desktop is enabled. It was left enabled.'
echo(        }
echo(        else {
echo(            Write-RescueLog -Level 'OK' -Message 'Remote Desktop is not accepting connections.'
echo(        }
echo(    }
echo(    catch {
echo(        Write-RescueLog -Level 'WARN' -Message ^(^"Could not read Remote Desktop state: {0}^" -f $_.Exception.Message^)
echo(    }
echo(
echo(    try {
echo(        $shareKey = 'HKLM:\SYSTEM\CurrentControlSet\Services\LanmanServer\Parameters'
echo(        $workstation = Get-ItemProperty -Path $shareKey -Name 'AutoShareWks' -ErrorAction SilentlyContinue
echo(        $server = Get-ItemProperty -Path $shareKey -Name 'AutoShareServer' -ErrorAction SilentlyContinue
echo(        $workstationValue = if ^($workstation^) { [string]$workstation.AutoShareWks } else { 'default' }
echo(        $serverValue = if ^($server^) { [string]$server.AutoShareServer } else { 'default' }
echo(        Write-RescueLog -Level 'INFO' -Message ^(^"Admin share policy left unchanged. AutoShareWks={0} AutoShareServer={1}^" -f $workstationValue, $serverValue^)
echo(    }
echo(    catch {
echo(        Write-RescueLog -Level 'WARN' -Message ^(^"Could not read admin share policy: {0}^" -f $_.Exception.Message^)
echo(    }
echo(
echo(    try {
echo(        $volumes = @^(Get-BitLockerVolume -ErrorAction Stop ^| Where-Object { $_.VolumeType -eq 'OperatingSystem' }^)
echo(        if ^($volumes.Count -eq 0^) {
echo(            Write-RescueLog -Level 'INFO' -Message 'No operating-system BitLocker volume was reported.'
echo(        }
echo(        foreach ^($volume in $volumes^) {
echo(            Write-RescueLog -Level 'INFO' -Message ^(^"BitLocker on {0}: {1}. It was not changed.^" -f $volume.MountPoint, $volume.ProtectionStatus^)
echo(        }
echo(    }
echo(    catch {
echo(        Write-RescueLog -Level 'INFO' -Message ^(^"BitLocker status is not available: {0}^" -f $_.Exception.Message^)
echo(    }
echo(
echo(    $policyFile = Join-Path ^(Join-Path $env:SystemRoot 'Logs\WindowsRescue'^) ^('windowsrescue_secpol_{0}.cfg' -f [guid]::NewGuid^(^).ToString^('N'^)^)
echo(    try {
echo(        $export = Start-Process -FilePath ^"$env:SystemRoot\System32\secedit.exe^" -ArgumentList @^('/export', '/cfg', ^('^"{0}^"' -f $policyFile^), '/quiet'^) -Wait -PassThru -WindowStyle Hidden
echo(        if ^($export.ExitCode -ne 0 -or -not ^(Test-Path -LiteralPath $policyFile^)^) {
echo(            Write-RescueLog -Level 'WARN' -Message ^(^"Could not export the local security policy ^(exit {0}^).^" -f $export.ExitCode^)
echo(        }
echo(        else {
echo(            $lengthLine = Get-Content -LiteralPath $policyFile ^| Where-Object { $_ -like 'MinimumPasswordLength*' } ^| Select-Object -First 1
echo(            if ^($lengthLine -match '=\s*^(\d+^)'^) {
echo(                Write-RescueLog -Level 'INFO' -Message ^(^"Minimum password length is {0}. The password policy was not changed.^" -f $Matches[1]^)
echo(            }
echo(            else {
echo(                Write-RescueLog -Level 'WARN' -Message 'Minimum password length was not present in the security policy export.'
echo(            }
echo(        }
echo(    }
echo(    catch {
echo(        Write-RescueLog -Level 'WARN' -Message ^(^"Password policy report failed: {0}^" -f $_.Exception.Message^)
echo(    }
echo(    finally {
echo(        if ^(Test-Path -LiteralPath $policyFile^) {
echo(            try { Remove-Item -LiteralPath $policyFile -Force -ErrorAction Stop }
echo(            catch {
echo(                $failed = $true
echo(                Write-RescueLog -Level 'ERROR' -Message ^(^"Could not remove security policy export {0}: {1}^" -f $policyFile, $_.Exception.Message^)
echo(            }
echo(        }
echo(    }
echo(
echo(    Write-RescueLog -Level 'INFO' -Message ^(^"Log: {0}^" -f $script:RescueLog^)
echo(    if ^($failed^) { return 1 }
echo(    return 0
echo(}
echo(
echo(if ^($MyInvocation.InvocationName -ne '.'^) { exit ^(Invoke-SecurityRepair^) }
) > "%WR_PS1%" || exit /b 1
exit /b 0
