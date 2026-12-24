@echo off
rem ============================================================================
rem  harden_windows.cmd  -  Windows security hardening (version 2.0.0)
rem
rem  Targets: Windows 10 / 11 and Windows Server 2016 or later (build 10240+).
rem  Must be run from an elevated prompt (or as SYSTEM).
rem
rem  Usage:   harden_windows.cmd [/quiet] [/dryrun] [/skip:NAME ...]
rem
rem    /quiet      Never pause or prompt (use for Intune, SCCM, scheduled tasks).
rem                Quiet mode is also enabled automatically when run as SYSTEM.
rem    /skip:NAME  Skip one section. May be repeated. NAME is one of:
rem                restore update firewall uac defender smb network pslog
rem                guest llmnr netbios services
rem
rem  Exit codes:
rem    0  every step succeeded (or was intentionally skipped)
rem    1  precondition failed (not elevated, unsupported OS, no log folder...)
rem    2  finished, but at least one step failed - see the log
rem
rem  Output:  %SystemRoot%\Logs\WindowsHardening_STAMP_ID\harden.log
rem           %SystemRoot%\Logs\WindowsHardening_STAMP_ID\backup\  (prior values,
rem           firewall export, service and feature state). There is no automatic
rem           rollback; use these files to restore anything you need to revert.
rem ============================================================================
setlocal EnableExtensions DisableDelayedExpansion

rem Capture the script path before the working directory changes.
set "SCRIPT_PATH=%~f0"
set "ERRORLEVEL="
set "SHOW_HELP="
set "DRYRUN="
set "SCRIPT_ARGS="
for %%N in (RESTORE UPDATE FIREWALL UAC DEFENDER SMB NETWORK PSLOG GUEST LLMNR NETBIOS SERVICES) do set "SKIP_%%N="
set "EXITCODE=0"
set "QUIET=0"
set "OK_COUNT=0"
set "WARN_COUNT=0"
set "SKIP_COUNT=0"
set /a SERVICE_NOT_INSTALLED=1060
set /a MIN_BUILD=10240
set "HELP_SWITCH=/?"
set "ARG_COUNT=0"
set "UPDATE_HOUR=3"

rem ---------------------------------------------------------------------------
rem  Trusted execution environment.
rem  cmd.exe searches the current directory before PATH. Never run from a
rem  user-writable directory (the original script moved to the drive root,
rem  which any user can write to), and never let the current directory be
rem  searched for executables.
rem ---------------------------------------------------------------------------
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
rem LINT:IGNORE W067
set "PATH=%SystemRoot%\System32;%SystemRoot%"
cd /d "%SystemRoot%\System32" >nul 2>&1
if errorlevel 1 goto :err_cwd

rem ---------------------------------------------------------------------------
rem  A 32-bit host (some deployment tools) on 64-bit Windows would redirect the
rem  registry and System32. Re-launch under the native 64-bit cmd.exe.
rem ---------------------------------------------------------------------------

rem ---------------------------------------------------------------------------
rem  Arguments
rem ---------------------------------------------------------------------------
:parse_args
if "%~1"=="" goto :args_done
if /i "%~1"=="%HELP_SWITCH%" goto :usage
if /i "%~1"=="/help" goto :usage
if /i "%~1"=="/dryrun" goto :opt_preview
if /i "%~1"=="/quiet" goto :opt_quiet
if /i "%~1"=="/q" goto :opt_quiet
for %%N in (RESTORE UPDATE FIREWALL UAC DEFENDER SMB NETWORK PSLOG GUEST LLMNR NETBIOS SERVICES) do if /i "%~1"=="/skip:%%N" (
    set "SKIP_%%N=1"
rem Only one allowlisted switch is appended per argument.
rem LINT:IGNORE P016
    set "SCRIPT_ARGS=%SCRIPT_ARGS% /skip:%%N"
    goto :next_arg
)
goto :usage_error

:opt_preview
set "DRYRUN=1"
goto :next_arg

:opt_quiet
set "QUIET=1"
set "SCRIPT_ARGS=%SCRIPT_ARGS% /quiet"

:next_arg
set /a ARG_COUNT+=1
shift /1
goto :parse_args

:args_done
if not "%1"=="" goto :usage_error
if defined DRYRUN (
    for %%N in (RESTORE UPDATE FIREWALL UAC DEFENDER SMB NETWORK PSLOG GUEST LLMNR NETBIOS SERVICES) do if not defined SKIP_%%N echo Would run %%N
    exit /b 0
)
if not defined PROCESSOR_ARCHITEW6432 goto :arch_ok
rem The outer quotes delimit the command string and the inner quotes protect the script path.
"%SystemRoot%\Sysnative\cmd.exe" /d /c ""%SCRIPT_PATH%" %SCRIPT_ARGS%"
exit /b %errorlevel%

:arch_ok

rem Running as SYSTEM (SCCM, Intune, scheduled task): there is nobody to answer.
if /i "%USERNAME%"=="%COMPUTERNAME%$" set "QUIET=1"

rem ---------------------------------------------------------------------------
rem  Preconditions
rem ---------------------------------------------------------------------------
rem fltmc works without the Server service; net session is the fallback.
fltmc >nul 2>&1
if not errorlevel 1 goto :admin_ok
net session >nul 2>&1
if not errorlevel 1 goto :admin_ok
echo ERROR: This script requires Administrator privileges.
echo Right-click it and select "Run as administrator".
call :pause_if_interactive
exit /b 1

:admin_ok

set "BUILD="
for /f "tokens=3 delims= " %%B in ('reg query "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion" /v CurrentBuildNumber 2^>nul ^| findstr /i "CurrentBuildNumber"') do set "BUILD=%%B"
if not defined BUILD goto :err_os
rem Numeric LSS cannot be quoted without turning the comparison into a string compare.
rem LINT:IGNORE W021
if %BUILD% LSS %MIN_BUILD% goto :err_os

:build_done

set "PS_EXE=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if not exist "%PS_EXE%" goto :err_ps

rem ---------------------------------------------------------------------------
rem  Log and backup folders. %SystemRoot%\Logs is writable by administrators
rem  only, so a standard user cannot pre-create or hijack the folder (unlike
rem  %ProgramData%). Access is then limited to SYSTEM and Administrators.
rem ---------------------------------------------------------------------------
set "STAMP="
rem The doubled outer quotes survive the quote stripping that cmd /c applies inside FOR /F.
for /f "usebackq delims=" %%T in (`""%PS_EXE%" -NoLogo -NoProfile -NonInteractive -Command "Get-Date -Format yyyyMMdd_HHmmss""`) do set "STAMP=%%T"
if not defined STAMP set "STAMP=%RANDOM%%RANDOM%"

set "LOGDIR=%SystemRoot%\Logs\WindowsHardening_%STAMP%_%RANDOM%_%RANDOM%"
md "%LOGDIR%" || goto :err_logdir
"%SystemRoot%\System32\icacls.exe" "%LOGDIR%" /inheritance:r /grant:r "*S-1-5-18:(OI)(CI)F" "*S-1-5-32-544:(OI)(CI)F" >nul
if errorlevel 1 goto :err_logdir
set "LOGFILE=%LOGDIR%\harden.log"
set "BACKUP_DIR=%LOGDIR%\backup"
set "PRIOR_FILE=%BACKUP_DIR%\prior_registry_values.jsonl"
md "%BACKUP_DIR%" || goto :err_logdir
type nul >"%LOGFILE%" || goto :err_logdir

call :log "+===================================+"
set "WR_ARG_1=+ Windows Security Hardening Script +"
call :log "%WR_ARG_1%"
call :log "+===================================+"
set "WR_ARG_2=[*] Version 2.0.0 started on %COMPUTERNAME%, OS build %BUILD%"
call :log "%WR_ARG_2%"
call :log "[*] Log file: %LOGFILE%"
call :log "[*] Command-line arguments processed: %ARG_COUNT%"
call :log "[*] Pre-change backup folder: %BACKUP_DIR%"

rem ---------------------------------------------------------------------------
rem  Pre-change state capture (firewall, service, Defender, SMB, accounts)
rem ---------------------------------------------------------------------------
call :log "[*] Capturing pre-change state..."
if defined SKIP_FIREWALL goto :capture_services
netsh advfirewall export "%BACKUP_DIR%\firewall_before.wfw" >>"%LOGFILE%" 2>&1
if errorlevel 1 (
    set "SKIP_FIREWALL=1"
rem The report subroutine takes three arguments; spaces are inside message strings.
    call :report 1 "" "Firewall backup failed; firewall changes withheld"
)

:capture_services
if defined SKIP_SERVICES goto :capture_ps
sc qc RemoteRegistry >"%BACKUP_DIR%\service_RemoteRegistry_before.txt" 2>&1
if "%errorlevel%"=="%SERVICE_NOT_INSTALLED%" (
    set "SKIP_SERVICES=1"
    goto :capture_ps
)
if errorlevel 1 goto :service_backup_failed
sc query RemoteRegistry >>"%BACKUP_DIR%\service_RemoteRegistry_before.txt" 2>&1
if not errorlevel 1 goto :capture_ps

:service_backup_failed
set "SKIP_SERVICES=1"
rem The report subroutine takes three arguments; spaces are inside message strings.
call :report 1 "" "RemoteRegistry backup failed; service changes withheld"

:capture_ps
"%PS_EXE%" -NoLogo -NoProfile -NonInteractive -Command "$ErrorActionPreference = 'Stop'; $f = Join-Path $env:BACKUP_DIR 'prior_state_powershell.txt'; $failed = 0; function Save-State($name, $query) { try { $state = & $query; if ($null -eq $state) { throw 'No state returned' }; $markerData = 'ok'; if ($name -eq 'Get-MpPreference') { $captured = @($state.PSObject.Properties | Where-Object { $null -ne $_.Value } | ForEach-Object { $_.Name }); if (-not $captured.Count) { throw 'No supported preferences returned' }; $markerData = $captured -join ',' }; $name, ($state | Format-List | Out-String -Width 4096) | Out-File -LiteralPath $f -Encoding utf8 -Append; [IO.File]::WriteAllText((Join-Path $env:BACKUP_DIR ($name + '.saved')), $markerData); return 0 } catch { ($name + ' unavailable: ' + $_.Exception.Message) | Out-File -LiteralPath $f -Encoding utf8 -Append; return 1 } }; if (-not $env:SKIP_DEFENDER) { $failed += Save-State 'Get-MpPreference' { Get-MpPreference | Select-Object DisableRealtimeMonitoring,DisableBehaviorMonitoring,DisableIOAVProtection,DisableScriptScanning,EnableNetworkProtection,PUAProtection } }; if (-not $env:SKIP_SMB) { $failed += Save-State 'Get-SmbServerConfiguration' { Get-SmbServerConfiguration | Select-Object EnableSMB1Protocol }; $failed += Save-State 'SMB1Protocol optional feature' { Get-WindowsOptionalFeature -Online -FeatureName SMB1Protocol | Select-Object FeatureName,State } }; if (-not $env:SKIP_GUEST) { $failed += Save-State 'Local users' { Get-LocalUser | Select-Object Name,Enabled,SID } }; if ($failed) { exit 1 }; exit 0" >>"%LOGFILE%" 2>&1
if errorlevel 1 call :report 1 "" "Some PowerShell state could not be captured; affected changes withheld"
if not exist "%BACKUP_DIR%\Get-MpPreference.saved" set "SKIP_DEFENDER=1"
if not exist "%BACKUP_DIR%\Local users.saved" set "SKIP_GUEST=1"
if defined SKIP_NETBIOS goto :end_capture
reg export "HKLM\SYSTEM\CurrentControlSet\Services\NetBT\Parameters\Interfaces" "%BACKUP_DIR%\netbios_before.reg" >>"%LOGFILE%" 2>&1
if errorlevel 1 (
    set "SKIP_NETBIOS=1"
rem The report subroutine takes three arguments; spaces are inside message strings.
    call :report 1 "" "NetBIOS backup failed; adapter changes withheld"
)

:end_capture

rem ---------------------------------------------------------------------------
rem  System restore point (client editions only; limited to one per 24 hours;
rem  System Restore is off by default on many installs). Failure is not fatal
rem  because the state capture above is always taken.
rem ---------------------------------------------------------------------------
if defined SKIP_RESTORE (
    call :skip "System restore point"
    goto :end_restore
)
call :log "[*] Creating system restore point..."
"%PS_EXE%" -NoLogo -NoProfile -NonInteractive -Command "$ErrorActionPreference = 'Stop'; try { Checkpoint-Computer -Description 'Pre-Hardening Restore Point' -RestorePointType MODIFY_SETTINGS -WarningAction SilentlyContinue -WarningVariable cw; if ($cw) { Write-Output ('Restore point not created: ' + ($cw -join ' ')); exit 3 }; Write-Output 'Restore point created'; exit 0 } catch { Write-Output ('Restore point not created: ' + $_.Exception.Message); exit 1 }" >>"%LOGFILE%" 2>&1
if errorlevel 1 goto :restore_failed
set "WR_ARG_7=System restore point created"
call :report 0 "%WR_ARG_7%" ""
goto :end_restore

:restore_failed
set "WR_ARG_8=[WARNING] No restore point was created (System Restore disabled, unsupported edition,"
set "WR_ARG_8=%WR_ARG_8% or one already exists from the last 24 hours). The pre-change state"
set "WR_ARG_8=%WR_ARG_8% capture was still taken."
call :log "%WR_ARG_8%"

:end_restore

rem ---------------------------------------------------------------------------
rem  Windows Update. AUOptions 4 = automatic download and scheduled install and
rem  only takes effect when ScheduledInstallDay/Time exist (0 = every day,
rem  03:00). On devices managed by Intune, WSUS or Group Policy use /skip:update.
rem ---------------------------------------------------------------------------
if defined SKIP_UPDATE (
    call :skip "Windows Update policy"
    goto :end_update
)
call :log "[*] Configuring Windows Update..."
set "WR_ARG_9=Windows Update automatic updates enabled"
call :regadd "HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU" NoAutoUpdate REG_DWORD 0 "%WR_ARG_9%"
set "WR_ARG_10=Windows Update set to automatic download and scheduled install"
call :regadd "HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU" AUOptions REG_DWORD 4 "%WR_ARG_10%"
set "WR_ARG_11=Windows Update install day set to every day"
call :regadd "HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU" ScheduledInstallDay REG_DWORD 0 "%WR_ARG_11%"
set "WR_ARG_12=Windows Update install hour set to %UPDATE_HOUR%"
call :regadd "HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU" ScheduledInstallTime REG_DWORD %UPDATE_HOUR% "%WR_ARG_12%"

:end_update

rem ---------------------------------------------------------------------------
rem  Windows Firewall
rem ---------------------------------------------------------------------------
if defined SKIP_FIREWALL (
    call :skip "Windows Firewall"
    goto :end_firewall
)
set "WR_ARG_13=[*] Verifying Windows Firewall is enabled..."
call :log "%WR_ARG_13%"
netsh advfirewall set allprofiles state on >>"%LOGFILE%" 2>&1
set "RC=%errorlevel%"
set "WR_ARG_14=Windows Firewall enabled for all profiles"
set "WR_ARG_15=Failed to enable Windows Firewall"
call :report %RC% "%WR_ARG_14%" "%WR_ARG_15%"

:end_firewall

rem ---------------------------------------------------------------------------
rem  User Account Control (EnableLUA changes need a restart to take effect)
rem ---------------------------------------------------------------------------
if defined SKIP_UAC (
    call :skip "User Account Control"
    goto :end_uac
)
set "WR_ARG_16=[*] Enabling User Account Control (UAC)..."
call :log "%WR_ARG_16%"
set "WR_ARG_17=UAC enabled (restart required if it was off)"
call :regadd "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System" EnableLUA REG_DWORD 1 "%WR_ARG_17%"
set "WR_ARG_18=UAC admin prompt set to consent on the secure desktop"
call :regadd "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System" ConsentPromptBehaviorAdmin REG_DWORD 2 "%WR_ARG_18%"

:end_uac

rem ---------------------------------------------------------------------------
rem  Microsoft Defender Antivirus. The settings are read back after writing
rem  because Tamper Protection or policy can silently refuse a change.
rem  PowerShell exit codes: 0 ok, 1 error, 2 not applied, 3 skipped.
rem ---------------------------------------------------------------------------
if defined SKIP_DEFENDER (
    call :skip "Microsoft Defender"
    goto :end_defender
)
call :log "[*] Configuring Windows Defender..."
set "WR_DEFENDER_CAPTURE=%BACKUP_DIR%\Get-MpPreference.saved"
"%PS_EXE%" -NoLogo -NoProfile -NonInteractive -Command "$ErrorActionPreference = 'Stop'; try { $s = Get-MpComputerStatus; if ($null -eq $s.AMServiceEnabled) { throw 'Defender status unavailable' }; if (-not $s.AMServiceEnabled -or ($s.AMRunningMode -and $s.AMRunningMode -ne 'Normal')) { Write-Output 'Defender engine disabled or passive; skipping'; exit 3 }; $eligible = @('DisableRealtimeMonitoring','DisableBehaviorMonitoring','DisableIOAVProtection','DisableScriptScanning','EnableNetworkProtection','PUAProtection'); $missing = [Collections.Generic.HashSet[string]]::new(); if ($env:WR_DEFENDER_CAPTURE) { $captured = [IO.File]::ReadAllText($env:WR_DEFENDER_CAPTURE) -split ','; foreach ($name in $eligible) { if ($name -notin $captured) { [void]$missing.Add($name) } } }; function Get-PreferenceChange($p) { $changes = @{}; foreach ($name in @('DisableRealtimeMonitoring','DisableBehaviorMonitoring','DisableIOAVProtection','DisableScriptScanning')) { if ($missing.Contains($name) -or $null -eq $p.$name) { [void]$missing.Add($name); continue }; if ($p.$name) { $changes[$name] = $false } }; foreach ($name in @('EnableNetworkProtection','PUAProtection')) { if ($missing.Contains($name) -or $null -eq $p.$name) { [void]$missing.Add($name); continue }; if (@('1','Enabled') -notcontains [string]$p.$name) { $changes[$name] = 'Enabled' } }; return $changes }; $changes = Get-PreferenceChange (Get-MpPreference); if ($changes.Count) { Set-MpPreference @changes }; $bad = Get-PreferenceChange (Get-MpPreference); if ($bad.Count) { Write-Output ('Not applied (Tamper Protection or policy?): ' + ($bad.Keys -join ', ')); exit 2 }; if ($missing.Count) { Write-Output ('Unsupported or uncaptured preferences left unchanged: ' + ($missing -join ', ')); exit 2 }; Write-Output 'Defender preferences verified'; exit 0 } catch { Write-Output ('Defender configuration failed: ' + $_.Exception.Message); exit 1 }" >>"%LOGFILE%" 2>&1
set "RC=%errorlevel%"
if "%RC%"=="3" goto :defender_passive
set "WR_ARG_19=Windows Defender settings applied and verified"
set "WR_ARG_20=Windows Defender settings were not fully applied (see log)"
call :report %RC% "%WR_ARG_19%" "%WR_ARG_20%"
goto :end_defender

:defender_passive
set "WR_ARG_21=Microsoft Defender (engine disabled or passive because another antivirus is active)"
call :skip "%WR_ARG_21%"
goto :end_defender

:end_defender

rem ---------------------------------------------------------------------------
rem  SMB1. Server side first; the registry value is only a fallback (and needs
rem  a restart). The SMB1Protocol optional feature is removed for the client
rem  side; -NoRestart stops Windows rebooting the machine mid-script.
rem ---------------------------------------------------------------------------
if defined SKIP_SMB (
    call :skip "SMB1 hardening"
    goto :end_smb
)
call :log "[*] Hardening SMB protocol..."
if not exist "%BACKUP_DIR%\Get-SmbServerConfiguration.saved" goto :smb_registry
"%PS_EXE%" -NoLogo -NoProfile -NonInteractive -Command "$ErrorActionPreference = 'Stop'; try { $enabled = (Get-SmbServerConfiguration).EnableSMB1Protocol; if ($enabled -isnot [bool]) { throw 'Cannot determine SMB1 server state' }; if ($enabled) { Set-SmbServerConfiguration -EnableSMB1Protocol $false -Force; if ((Get-SmbServerConfiguration).EnableSMB1Protocol -ne $false) { Write-Output 'Could not verify SMB1 server disable'; exit 2 } }; exit 0 } catch { Write-Output $_.Exception.Message; exit 1 }" >>"%LOGFILE%" 2>&1
set "RC=%errorlevel%"
if "%RC%"=="0" goto :smb_server_ok
set "WR_ARG_23=[WARNING] Set-SmbServerConfiguration failed (exit code %RC%); trying registry"
set "WR_ARG_23=%WR_ARG_23% fallback..."
rem LINT:IGNORE E006
call :log "%WR_ARG_23%"

:smb_registry
set "WR_ARG_24=SMB1 server disabled via registry (restart required)"
call :regadd "HKLM\SYSTEM\CurrentControlSet\Services\LanmanServer\Parameters" SMB1 REG_DWORD 0 "%WR_ARG_24%"
goto :smb_client

:smb_server_ok
set "WR_ARG_25=SMB1 server protocol disabled"
call :report 0 "%WR_ARG_25%" ""

:smb_client
if not exist "%BACKUP_DIR%\SMB1Protocol optional feature.saved" goto :end_smb
set "WR_ARG_26=[*] Checking the SMB1Protocol optional feature (this can take a minute)..."
call :log "%WR_ARG_26%"
"%PS_EXE%" -NoLogo -NoProfile -NonInteractive -Command "$ErrorActionPreference = 'Stop'; try { $f = Get-WindowsOptionalFeature -Online -FeatureName SMB1Protocol; if ($f.State -eq 'Enabled') { $r = Disable-WindowsOptionalFeature -Online -FeatureName SMB1Protocol -NoRestart; if ($r.RestartNeeded) { Write-Output 'Restart required to finish removing SMB1' } elseif ((Get-WindowsOptionalFeature -Online -FeatureName SMB1Protocol).State -notin @('Disabled','DisabledWithPayloadRemoved','DisablePending')) { throw 'Could not verify SMB1Protocol disable' } } elseif ($f.State -in @('Disabled','DisabledWithPayloadRemoved','DisablePending')) { Write-Output 'SMB1Protocol optional feature is not enabled; nothing to do' } else { throw ('Unknown or pending SMB1Protocol state: ' + $f.State) }; exit 0 } catch { Write-Output $_.Exception.Message; exit 1 }" >>"%LOGFILE%" 2>&1
set "RC=%errorlevel%"
set "WR_ARG_27=SMB1 client feature checked (disabled if it was present)"
set "WR_ARG_28=Could not check or disable the SMB1Protocol optional feature (see log)"
rem LINT:IGNORE E006
call :report %RC% "%WR_ARG_27%" "%WR_ARG_28%"

:end_smb

rem ---------------------------------------------------------------------------
rem  TCP/IP hardening (IPv4 and IPv6)
rem ---------------------------------------------------------------------------
if defined SKIP_NETWORK (
    call :skip "Network security settings"
    goto :end_network
)
call :log "[*] Configuring network security settings..."
set "WR_ARG_29=ICMP redirects disabled"
call :regadd "HKLM\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters" EnableICMPRedirect REG_DWORD 0 "%WR_ARG_29%"
set "WR_ARG_30=IPv4 source routing disabled"
call :regadd "HKLM\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters" DisableIPSourceRouting REG_DWORD 2 "%WR_ARG_30%"
set "WR_ARG_31=IPv6 source routing disabled"
call :regadd "HKLM\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters" DisableIPSourceRouting REG_DWORD 2 "%WR_ARG_31%"

:end_network

rem ---------------------------------------------------------------------------
rem  PowerShell logging (Windows PowerShell 5.1). Module logging only records
rem  anything when ModuleNames contains the value * (added below). The
rem  PowerShell Operational event log is small by default; consider enlarging it.
rem ---------------------------------------------------------------------------
if defined SKIP_PSLOG (
    call :skip "PowerShell logging"
    goto :end_pslog
)
call :log "[*] Configuring PowerShell security..."
set "WR_ARG_32=PowerShell script block logging enabled"
call :regadd "HKLM\SOFTWARE\Policies\Microsoft\Windows\PowerShell\ScriptBlockLogging" EnableScriptBlockLogging REG_DWORD 1 "%WR_ARG_32%"
set "WR_ARG_33=PowerShell module logging enabled"
call :regadd "HKLM\SOFTWARE\Policies\Microsoft\Windows\PowerShell\ModuleLogging" EnableModuleLogging REG_DWORD 1 "%WR_ARG_33%"
set "WR_ARG_34=PowerShell module logging set to cover all modules"
call :regadd "HKLM\SOFTWARE\Policies\Microsoft\Windows\PowerShell\ModuleLogging\ModuleNames" "*" REG_SZ "*" "%WR_ARG_34%"

:end_pslog

rem ---------------------------------------------------------------------------
rem  Built-in Guest account, found by its well-known SID (RID 501) so the
rem  script also works on non-English Windows where the account is renamed.
rem ---------------------------------------------------------------------------
if defined SKIP_GUEST (
    call :skip "Guest account"
    goto :end_guest
)
call :log "[*] Disabling Guest account..."
"%PS_EXE%" -NoLogo -NoProfile -NonInteractive -Command "$ErrorActionPreference = 'Stop'; try { $g = Get-LocalUser | Where-Object { $_.SID.Value -like '*-501' }; if (-not $g) { Write-Output 'Built-in Guest account not found'; exit 0 }; if ($g.Enabled) { Disable-LocalUser -SID $g.SID; Write-Output ('Disabled built-in Guest account: ' + $g.Name) } else { Write-Output ('Built-in Guest account already disabled: ' + $g.Name) }; exit 0 } catch { Write-Output $_.Exception.Message; exit 1 }" >>"%LOGFILE%" 2>&1
set "RC=%errorlevel%"
set "WR_ARG_35=Guest account disabled (or already disabled)"
set "WR_ARG_36=Failed to disable the Guest account (not supported on domain controllers)"
rem LINT:IGNORE E006
call :report %RC% "%WR_ARG_35%" "%WR_ARG_36%"

:end_guest

rem ---------------------------------------------------------------------------
rem  LLMNR
rem ---------------------------------------------------------------------------
if defined SKIP_LLMNR (
    call :skip "LLMNR"
    goto :end_llmnr
)
call :log "[*] Disabling LLMNR..."
set "WR_ARG_37=HKLM\SOFTWARE\Policies\Microsoft\Windows NT\DNSClient"
set "WR_ARG_38=LLMNR disabled"
call :regadd "%WR_ARG_37%" EnableMulticast REG_DWORD 0 "%WR_ARG_38%"

:end_llmnr

rem ---------------------------------------------------------------------------
rem  NetBIOS over TCP/IP. The per-interface registry value covers every adapter,
rem  including disconnected ones; the WMI method applies it to live adapters.
rem  WMI success codes are 0 and 1 (1 = restart required).
rem ---------------------------------------------------------------------------
if defined SKIP_NETBIOS (
    call :skip "NetBIOS over TCP/IP"
    goto :end_netbios
)
call :log "[*] Disabling NetBIOS over TCP/IP..."
"%PS_EXE%" -NoLogo -NoProfile -NonInteractive -Command "$ErrorActionPreference = 'Stop'; try { $fail = 0; $base = 'HKLM:\SYSTEM\CurrentControlSet\Services\NetBT\Parameters\Interfaces'; $adapters = @(Get-CimInstance -ClassName Win32_NetworkAdapterConfiguration -Filter 'IPEnabled=True'); Get-ChildItem -Path $base | Where-Object { $_.PSChildName -like 'Tcpip_*' } | ForEach-Object { if ($_.GetValue('NetbiosOptions') -ne 2 -or $_.GetValueKind('NetbiosOptions') -ne 'DWord') { Set-ItemProperty -LiteralPath $_.PSPath -Name NetbiosOptions -Value 2 -Type DWord } }; $adapters | ForEach-Object { $r = Invoke-CimMethod -InputObject $_ -MethodName SetTcpipNetbios -Arguments @{ TcpipNetbiosOptions = [uint32]2 }; if ($null -eq $r.ReturnValue -or @(0,1) -notcontains [int]$r.ReturnValue) { $fail++; Write-Output ('SetTcpipNetbios failed on ' + $_.Description + ' with code ' + $r.ReturnValue) } }; if ($fail -gt 0) { exit 2 }; exit 0 } catch { Write-Output $_.Exception.Message; exit 1 }" >>"%LOGFILE%" 2>&1
set "RC=%errorlevel%"
set "WR_ARG_39=NetBIOS over TCP/IP disabled on all interfaces (adapters added later keep their DHCP"
set "WR_ARG_39=%WR_ARG_39% default)"
set "WR_ARG_40=Failed to disable NetBIOS on one or more adapters (see log)"
rem LINT:IGNORE E006
call :report %RC% "%WR_ARG_39%" "%WR_ARG_40%"

:end_netbios

rem ---------------------------------------------------------------------------
rem  Services
rem ---------------------------------------------------------------------------
if defined SKIP_SERVICES (
    call :skip "Service hardening"
    goto :end_services
)
call :log "[*] Disabling unnecessary services..."
"%PS_EXE%" -NoLogo -NoProfile -NonInteractive -Command "$ErrorActionPreference = 'Stop'; try { $s = Get-CimInstance -ClassName Win32_Service -Filter 'Name=''RemoteRegistry'''; if (-not $s) { throw 'RemoteRegistry state unavailable' }; if ($s.StartMode -ne 'Disabled') { Set-Service -Name RemoteRegistry -StartupType Disabled }; if ($s.State -ne 'Stopped') { Stop-Service -Name RemoteRegistry }; $s = Get-CimInstance -ClassName Win32_Service -Filter 'Name=''RemoteRegistry'''; if ($s.StartMode -ne 'Disabled' -or $s.State -ne 'Stopped') { throw 'RemoteRegistry is not disabled and stopped' }; exit 0 } catch { Write-Output $_.Exception.Message; exit 1 }" >>"%LOGFILE%" 2>&1
rem The report subroutine takes three arguments; spaces are inside message strings.
call :report %errorlevel% "RemoteRegistry is disabled and stopped" "Could not disable and stop RemoteRegistry"

:end_services

rem ---------------------------------------------------------------------------
rem  Summary
rem ---------------------------------------------------------------------------
rem Numeric GTR cannot be quoted without turning the comparison into a string compare.
rem LINT:IGNORE W021
if %WARN_COUNT% GTR 0 set "EXITCODE=2"
call :log "+=====================+"
call :log "+ Hardening Complete! +"
call :log "+=====================+"
set "WR_ARG_46=[*] Result: %OK_COUNT% succeeded, %WARN_COUNT% failed, %SKIP_COUNT% skipped. Exit"
set "WR_ARG_46=%WR_ARG_46% code %EXITCODE%."
call :log "%WR_ARG_46%"
call :log "[*] Log: %LOGFILE%"
set "WR_ARG_47=[*] Prior values and exports: %BACKUP_DIR%"
call :log "%WR_ARG_47%"
set "WR_ARG_48=IMPORTANT: Restart the computer for all changes to take effect (UAC, SMB1, NetBIOS)."
call :log "%WR_ARG_48%"
call :pause_if_interactive
exit /b %EXITCODE%

rem ============================================================================
rem  Subroutines
rem ============================================================================

rem :log - print a message and append it, timestamped, to the log file.
rem   %1 = message. It must not contain metacharacters or literal percent signs.
rem   Returns 0.
:log
rem Capture literal exclamation marks before enabling expansion in a nested scope.
rem LINT:IGNORE P024
setlocal DisableDelayedExpansion
set "MESSAGE=%~1"
setlocal EnableDelayedExpansion
echo(!MESSAGE!
>>"!LOGFILE!" echo [!date! !time: =0!] !MESSAGE!
endlocal
endlocal
exit /b 0

rem :report - count and log the outcome of one step.
rem   %1 = exit code (0 = success), %2 = success message, %3 = failure message.
rem   Increments OK_COUNT or WARN_COUNT. Returns 0.
:report
if "%~1"=="0" goto :report_ok
set /a WARN_COUNT+=1
call :log "[WARNING] %~3 (exit code %~1)"
exit /b 0

rem :report_ok - success branch of :report. %2 = success message. Returns 0.
:report_ok
set /a OK_COUNT+=1
call :log "[OK] %~2"
exit /b 0

rem :skip - count and log a section that was intentionally not run.
rem   %1 = description. Increments SKIP_COUNT. Returns 0.
:skip
set /a SKIP_COUNT+=1
call :log "[SKIP] %~1"
exit /b 0

rem :regadd - back up the current value, set a new one, and report the result.
rem   %1 = key, %2 = value name, %3 = type, %4 = data, %5 = success message.
rem   Returns 0; the outcome is recorded through :report.
:regadd
set "WR_REG_KEY=%~1"
set "WR_REG_NAME=%~2"
set "WR_REG_TYPE=%~3"
set "WR_REG_DATA=%~4"
"%PS_EXE%" -NoLogo -NoProfile -NonInteractive -Command "$ErrorActionPreference = 'Stop'; try { $path = $env:WR_REG_KEY.Substring(5); $key = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($path); $exists = $key -and $key.GetValueNames() -contains $env:WR_REG_NAME; $entry = [ordered]@{ Key = $env:WR_REG_KEY; Name = $env:WR_REG_NAME; Existed = [bool]$exists }; if ($exists) { $entry.Kind = $key.GetValueKind($env:WR_REG_NAME).ToString(); $entry.Value = $key.GetValue($env:WR_REG_NAME, $null, 'DoNotExpandEnvironmentNames'); if ($null -eq $entry.Value -or $entry.Kind -eq 'Unknown') { throw ('Unsupported registry value: ' + $entry.Kind) } }; $entry | ConvertTo-Json -Compress | Out-File -LiteralPath $env:PRIOR_FILE -Encoding utf8 -Append; if ($exists -and (('REG_' + $entry.Kind) -eq $env:WR_REG_TYPE -or ($entry.Kind -eq 'String' -and $env:WR_REG_TYPE -eq 'REG_SZ')) -and [string]$entry.Value -ceq $env:WR_REG_DATA) { exit 3 }; exit 0 } catch { Write-Output ('Registry backup failed: ' + $_.Exception.Message); exit 1 } finally { if ($key) { $key.Close() } }" >>"%LOGFILE%" 2>&1
if "%errorlevel%"=="3" (
    call :skip "%~2 already set"
    exit /b 0
)
rem The quoted diagnostic is a single argument to report.
if errorlevel 1 (
    call :report 1 "" "Could not back up %~2; registry value left unchanged"
    exit /b 0
)
reg add "%~1" /v "%~2" /t "%~3" /d "%~4" /f >>"%LOGFILE%" 2>&1
set "RC=%errorlevel%"
set "WR_ARG_49=Failed to set %~2 under %~1"
call :report %RC% "%~5" "%WR_ARG_49%"
exit /b 0

rem :pause_if_interactive - wait for a key unless /quiet or SYSTEM was detected.
rem   Returns 0.
:pause_if_interactive
if "%QUIET%"=="0" pause
exit /b 0

rem ============================================================================
rem  Early exits (before logging exists)
rem ============================================================================

rem :err_cwd - the trusted working directory could not be entered. Exits 1.
:err_cwd
echo ERROR: Could not change to %SystemRoot%\System32.
exit /b 1

rem :err_os - the Windows build is older than MIN_BUILD. Exits 1.
:err_os
echo ERROR: Windows build %BUILD% is not supported. Windows 10 (build %MIN_BUILD%) or later is required.
call :pause_if_interactive
exit /b 1

rem :err_ps - Windows PowerShell is missing. Exits 1.
:err_ps
echo ERROR: Windows PowerShell was not found at the expected location.
call :pause_if_interactive
exit /b 1

rem :err_logdir - the log or backup folder could not be created. Exits 1.
:err_logdir
echo ERROR: Could not create and secure a fresh hardening log directory under %SystemRoot%\Logs.
call :pause_if_interactive
exit /b 1

rem :usage_error - report an invalid argument, then show the usage text. Exits 1.
:usage_error
echo ERROR: Unknown or invalid argument.
echo.
call :usage_text
exit /b 1

rem :usage - show the usage text. Exits 0.
:usage
call :usage_text
exit /b 0

rem :usage_text - print the command-line help. Returns 0.
:usage_text
echo Usage: harden_windows.cmd [/quiet] [/dryrun] [/skip:NAME ...]
echo.
echo   /quiet       Never pause (for unattended deployment).
echo   /dryrun      List selected sections; create no logs or backups and make no changes.
echo   /skip:NAME   Skip one section; may be repeated. NAME is one of:
echo                restore update firewall uac defender smb network pslog
echo                guest llmnr netbios services
echo.
echo Exit codes: 0 success, 1 precondition failed, 2 completed with failures.
exit /b 0
