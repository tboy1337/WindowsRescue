@echo off
rem Purpose: tune a fresh, fully updated Windows 10 or 11 install for use as a virtual machine.

setlocal EnableExtensions DisableDelayedExpansion
set "ERRORLEVEL="
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
cd /d "%SystemRoot%\System32" || exit /b 1

set "DRYRUN="
set "COMPACT="
set "RDP="
set "FORCE="
set "NOPAUSE="
set "LOG="
set "FAILED="
set "HELP_OPT=/?"
rem 3010 is the Windows "restart required" exit code.
rem LINT:IGNORE S019
set "REBOOT_REQUIRED=3010"

:options
if "%~1"=="" goto :end_options
if /i "%~1"=="/dryrun" set "DRYRUN=1" & goto :next_option
if /i "%~1"=="/compact" set "COMPACT=1" & goto :next_option
if /i "%~1"=="/rdp" set "RDP=1" & goto :next_option
if /i "%~1"=="/force" set "FORCE=1" & goto :next_option
if /i "%~1"=="/nopause" set "NOPAUSE=1" & goto :next_option
if /i "%~1"=="/help" goto :usage
if "%~1"=="%HELP_OPT%" goto :usage
echo Unknown option. Use /help.
exit /b 2

:next_option
shift /1
goto :options

:end_options
rem A quoted empty token is not the end of the argument list.
if not "%1"=="" exit /b 2
set "PSEXE=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if defined PROCESSOR_ARCHITEW6432 set "PSEXE=%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe"
set "REG=%SystemRoot%\System32\reg.exe"
set "SC=%SystemRoot%\System32\sc.exe"
set "POWERCFG=%SystemRoot%\System32\powercfg.exe"
set "DISM=%SystemRoot%\System32\Dism.exe"
set "DEFRAG=%SystemRoot%\System32\defrag.exe"
if defined PROCESSOR_ARCHITEW6432 set "REG=%SystemRoot%\Sysnative\reg.exe"
if defined PROCESSOR_ARCHITEW6432 set "SC=%SystemRoot%\Sysnative\sc.exe"
if defined PROCESSOR_ARCHITEW6432 set "POWERCFG=%SystemRoot%\Sysnative\powercfg.exe"
if defined PROCESSOR_ARCHITEW6432 set "DISM=%SystemRoot%\Sysnative\Dism.exe"
if defined PROCESSOR_ARCHITEW6432 set "DEFRAG=%SystemRoot%\Sysnative\defrag.exe"
if not exist "%PSEXE%" (
    echo ERROR: Windows PowerShell was not found.
    exit /b 1
)

if defined DRYRUN goto :detect_vm
"%SystemRoot%\System32\fltmc.exe" >nul 2>&1
if not errorlevel 1 goto :admin_ok
"%SystemRoot%\System32\net.exe" session >nul 2>&1
if not errorlevel 1 goto :admin_ok
echo This script requires administrator privileges.
echo Right-click it and select "Run as administrator".
call :pause_end
exit /b 1

:admin_ok
set "STAMP=%RANDOM%%RANDOM%"
for /f "usebackq delims=" %%T in (`%PSEXE% -NoLogo -NoProfile -NonInteractive -Command "Get-Date -Format yyyyMMdd_HHmmss"`) do set "STAMP=%%T"
set "LOG=%SystemRoot%\Logs\WindowsRescue_vm_setup_%STAMP%_%RANDOM%.log"
type nul >"%LOG%" || exit /b 1

:detect_vm
set "VM=Unknown"
for /f "usebackq delims=" %%V in (`%PSEXE% -NoLogo -NoProfile -NonInteractive -Command "try { $c = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop; $s = [string]$c.Manufacturer + ' ' + [string]$c.Model; if ($s -match 'VMware') { 'VMware' } elseif ($s -match 'VirtualBox|innotek') { 'VirtualBox' } elseif ($s -match 'Microsoft Corporation Virtual Machine') { 'Hyper-V' } elseif ($s -match 'QEMU|KVM|Proxmox|oVirt|Red Hat') { 'QEMU' } elseif ($s -match 'Parallels') { 'Parallels' } elseif ($s -match 'Xen|Amazon EC2|Google Compute') { 'Cloud-or-Xen' } else { 'Unknown' } } catch { 'Unknown' }"`) do set "VM=%%V"
call :log "Detected hypervisor: %VM%"
if not "%VM%"=="Unknown" goto :apply
if defined FORCE goto :apply
call :log "ERROR: This does not look like a virtual machine. Nothing was changed."
echo Use /force if you are sure that it is one.
call :pause_end
exit /b 1

:apply
echo Take a snapshot first. It is the undo for this script.
call :log "Options: dryrun=%DRYRUN% compact=%COMPACT% rdp=%RDP% force=%FORCE%"

rem Power: a guest should never sleep, hibernate, or blank itself.
set "STEP=Activate the High performance power plan"
call :try "%POWERCFG%" /setactive 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c
set "STEP=Never turn off the display"
call :run "%POWERCFG%" /change monitor-timeout-ac 0
set "STEP=Never turn off the display on battery"
call :run "%POWERCFG%" /change monitor-timeout-dc 0
set "STEP=Never sleep"
call :run "%POWERCFG%" /change standby-timeout-ac 0
set "STEP=Never sleep on battery"
call :run "%POWERCFG%" /change standby-timeout-dc 0
set "STEP=Never spin down disks"
call :run "%POWERCFG%" /change disk-timeout-ac 0
set "STEP=Never spin down disks on battery"
call :run "%POWERCFG%" /change disk-timeout-dc 0
set "STEP=Disable hibernation and Fast Startup"
call :run "%POWERCFG%" /hibernate off
set "STEP=Do not require a password on wake-up"
rem Powercfg index writes still trip Blinter's long-parameter style rule.
rem LINT:IGNORE S014
call :run "%POWERCFG%" /setacvalueindex SCHEME_CURRENT SUB_NONE CONSOLELOCK 0
set "STEP=Do not require a password on wake-up on battery"
rem Powercfg index writes still trip Blinter's long-parameter style rule.
rem LINT:IGNORE S014
call :run "%POWERCFG%" /setdcvalueindex SCHEME_CURRENT SUB_NONE CONSOLELOCK 0
set "STEP=Apply the wake-up password setting"
call :run "%POWERCFG%" /setactive SCHEME_CURRENT

rem Background work that costs host disk and network for little gain.
set "STEP=Disable SysMain"
call :try "%SC%" config SysMain start= disabled
set "WR_VM_SERVICE=SysMain"
"%PSEXE%" -NoLogo -NoProfile -NonInteractive -Command "try { if ([string]::IsNullOrWhiteSpace($env:WR_VM_SERVICE)) { throw 'WR_VM_SERVICE is missing.' }; $s = Get-Service -Name $env:WR_VM_SERVICE -ErrorAction Stop; if ($null -eq $s) { exit 3 }; if ($s.Status -eq 'Running') { exit 2 }; exit 0 } catch { if ($_.FullyQualifiedErrorId -like '*NoServiceFoundForGivenName*' -or $_.CategoryInfo.Category -eq 'ObjectNotFound') { exit 3 }; Write-Output $_.Exception.Message; exit 1 }" >nul 2>&1
if "%ERRORLEVEL%"=="2" (
    set "STEP=Stop SysMain"
    call :try "%SC%" stop SysMain
)
set "STEP=Disable peer-to-peer update delivery"
call :dword "HKLM\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization" DODownloadMode 0

rem Per-user settings apply to the account running this script.
set "STEP=Disable transparency effects"
call :dword "HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize" EnableTransparency 0
set "STEP=Disable minimize and maximize animations"
call :string "HKCU\Control Panel\Desktop\WindowMetrics" MinAnimate 0
set "STEP=Disable the screen saver"
call :string "HKCU\Control Panel\Desktop" ScreenSaveActive 0
set "STEP=Stop silent installs of suggested apps"
call :dword "HKCU\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager" SilentInstalledAppsEnabled 0
set "STEP=Show file extensions"
call :dword "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" HideFileExt 0

rem Enhanced Session Mode uses RDP. Keep a disconnected guest session signed in.
set "STEP=Never end a disconnected Remote Desktop session"
call :dword "HKLM\SOFTWARE\Policies\Microsoft\Windows NT\Terminal Services" MaxDisconnectionTime 0
set "STEP=Never end an idle Remote Desktop session"
call :dword "HKLM\SOFTWARE\Policies\Microsoft\Windows NT\Terminal Services" MaxIdleTime 0
set "STEP=Never end an active Remote Desktop session"
call :dword "HKLM\SOFTWARE\Policies\Microsoft\Windows NT\Terminal Services" MaxConnectionTime 0
set "STEP=Do not log off when Remote Desktop time limits are reached"
call :dword "HKLM\SOFTWARE\Policies\Microsoft\Windows NT\Terminal Services" fResetBroken 0

rem Keep Enhanced Session reconnects on the signed-in desktop.
set "STEP=Do not display the lock screen"
call :dword "HKLM\SOFTWARE\Policies\Microsoft\Windows\Personalization" NoLockScreen 1
set "STEP=Disable workstation locking"
call :dword "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System" DisableLockWorkstation 1
set "STEP=Do not password-protect the screen saver"
call :string "HKCU\Control Panel\Desktop" ScreenSaverIsSecure 0
set "STEP=Allow password sign-in for Enhanced Session Mode"
call :dword "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\PasswordLess\Device" DevicePasswordLessBuildVersion 0
rem Enhanced Session Mode is RDP, which otherwise rejects a blank password.
set "STEP=Allow blank passwords for Enhanced Session Mode"
call :dword "HKLM\SYSTEM\CurrentControlSet\Control\Lsa" LimitBlankPasswordUse 0
set "STEP=Sign in automatically when the account has no password"
if defined DRYRUN (
    call :log "DRY   %STEP%"
    goto :after_autologon
)
"%PSEXE%" -NoLogo -NoProfile -NonInteractive -Command "try { $name = [string]$env:USERNAME; if ([string]::IsNullOrWhiteSpace($name)) { throw 'USERNAME is missing.' }; $user = Get-LocalUser -Name $name -ErrorAction Stop; if ($null -eq $user) { throw 'The local account was not found.' }; $winlogon = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon'; if ([bool]$user.PasswordRequired) { New-ItemProperty -LiteralPath $winlogon -Name AutoAdminLogon -Value '0' -PropertyType String -Force -ErrorAction Stop | Out-Null; New-ItemProperty -LiteralPath $winlogon -Name ForceAutoLogon -Value '0' -PropertyType String -Force -ErrorAction Stop | Out-Null; exit 2 }; $lsa = 'HKLM:\SYSTEM\CurrentControlSet\Control\Lsa'; $domain = [string]$env:COMPUTERNAME; if ([string]::IsNullOrWhiteSpace($domain)) { throw 'COMPUTERNAME is missing.' }; New-ItemProperty -LiteralPath $lsa -Name LimitBlankPasswordUse -Value 0 -PropertyType DWord -Force -ErrorAction Stop | Out-Null; New-ItemProperty -LiteralPath $winlogon -Name AutoAdminLogon -Value '1' -PropertyType String -Force -ErrorAction Stop | Out-Null; New-ItemProperty -LiteralPath $winlogon -Name ForceAutoLogon -Value '1' -PropertyType String -Force -ErrorAction Stop | Out-Null; New-ItemProperty -LiteralPath $winlogon -Name ForceUnlockLogon -Value '1' -PropertyType String -Force -ErrorAction Stop | Out-Null; New-ItemProperty -LiteralPath $winlogon -Name DefaultUserName -Value $name -PropertyType String -Force -ErrorAction Stop | Out-Null; New-ItemProperty -LiteralPath $winlogon -Name DefaultDomainName -Value $domain -PropertyType String -Force -ErrorAction Stop | Out-Null; New-ItemProperty -LiteralPath $winlogon -Name DefaultPassword -Value '' -PropertyType String -Force -ErrorAction Stop | Out-Null; exit 0 } catch { Write-Output $_.Exception.Message; exit 1 }" >nul 2>&1
set "RC=%ERRORLEVEL%"
if "%RC%"=="0" (
    call :log "OK    %STEP%"
    goto :after_autologon
)
if "%RC%"=="2" (
    call :log "WARN  Automatic sign-in was skipped because the account requires a password."
    goto :after_autologon
)
set "FAILED=1"
call :log "ERROR %STEP% - exit code %RC%"

:after_autologon
if not defined RDP goto :after_rdp
"%PSEXE%" -NoLogo -NoProfile -NonInteractive -Command "try { $id = [string](Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -Name EditionID -ErrorAction Stop).EditionID; if ([string]::IsNullOrWhiteSpace($id)) { throw 'EditionID is empty.' }; if ($id -like 'Core*') { exit 2 }; exit 0 } catch { Write-Output $_.Exception.Message; exit 1 }" >nul 2>&1
set "RC=%ERRORLEVEL%"
if "%RC%"=="2" (
    call :log "WARN  Windows Home cannot accept Remote Desktop connections. Skipped."
    goto :after_rdp
)
if not "%RC%"=="0" (
    call :log "WARN  Could not read the Windows edition. Remote Desktop was not enabled."
    goto :after_rdp
)

:enable_rdp
set "STEP=Require Network Level Authentication for Remote Desktop"
call :dword "HKLM\SYSTEM\CurrentControlSet\Control\Terminal Server\WinStations\RDP-Tcp" UserAuthentication 1
set "STEP=Allow Remote Desktop connections"
call :dword "HKLM\SYSTEM\CurrentControlSet\Control\Terminal Server" fDenyTSConnections 0
set "STEP=Open the Remote Desktop firewall rules"
call :run "%PSEXE%" -NoLogo -NoProfile -NonInteractive -Command "try { Enable-NetFirewallRule -Group '@FirewallAPI.dll,-28752' -ErrorAction Stop; exit 0 } catch { Write-Output $_.Exception.Message; exit 1 }"

:after_rdp
if not defined COMPACT goto :checks
call :log "Compacting. Installed updates can no longer be uninstalled afterwards."
set "STEP=Clean up superseded update components"
call :run "%DISM%" /Online /Cleanup-Image /StartComponentCleanup /ResetBase
set "STEP=Disable reserved storage"
call :try "%DISM%" /Online /Set-ReservedStorageState /State:Disabled
set "STEP=Disable System Restore, use VM snapshots instead"
call :try "%PSEXE%" -NoLogo -NoProfile -NonInteractive -Command "try { Disable-ComputerRestore -Drive ($env:SystemDrive + '\') -ErrorAction Stop; exit 0 } catch { Write-Output $_.Exception.Message; exit 1 }"
set "STEP=Clear the Delivery Optimization cache"
call :try "%PSEXE%" -NoLogo -NoProfile -NonInteractive -Command "try { Delete-DeliveryOptimizationCache -Force -ErrorAction Stop; exit 0 } catch { Write-Output $_.Exception.Message; exit 1 }"
set "STEP=TRIM the system drive so the host can reclaim space"
call :try "%DEFRAG%" %SystemDrive% /L

:checks
"%PSEXE%" -NoLogo -NoProfile -NonInteractive -Command "try { $v = Get-CimInstance -Namespace 'root\cimv2\Security\MicrosoftVolumeEncryption' -ClassName Win32_EncryptableVolume -ErrorAction Stop | Where-Object { $_.DriveLetter -eq $env:SystemDrive }; if ($v -and (Invoke-CimMethod -InputObject $v -MethodName GetConversionStatus -ErrorAction Stop).ConversionStatus -ne 0) { exit 3 }; exit 0 } catch { exit 1 }" >nul 2>&1
set "RC=%ERRORLEVEL%"
if "%RC%"=="3" call :log "WARN  The system drive is encrypted, so the virtual disk will not compact well. To decrypt: manage-bde -off %SystemDrive%"
if "%RC%"=="1" call :log "WARN  Could not read the drive encryption state."

set "TOOLS="
if "%VM%"=="VMware" set "TOOLS=VMTools"
if "%VM%"=="VirtualBox" set "TOOLS=VBoxService"
if "%VM%"=="QEMU" set "TOOLS=QEMU-GA"
if "%VM%"=="Hyper-V" set "TOOLS=vmicheartbeat"
if "%VM%"=="Parallels" set "TOOLS=prl_tools_service"
if not defined TOOLS goto :summary
set "WR_VM_SERVICE=%TOOLS%"
"%PSEXE%" -NoLogo -NoProfile -NonInteractive -Command "try { if ([string]::IsNullOrWhiteSpace($env:WR_VM_SERVICE)) { throw 'WR_VM_SERVICE is missing.' }; $s = Get-Service -Name $env:WR_VM_SERVICE -ErrorAction Stop; if ($null -eq $s) { exit 3 }; if ($s.Status -eq 'Running') { exit 2 }; exit 0 } catch { if ($_.FullyQualifiedErrorId -like '*NoServiceFoundForGivenName*' -or $_.CategoryInfo.Category -eq 'ObjectNotFound') { exit 3 }; Write-Output $_.Exception.Message; exit 1 }" >nul 2>&1
set "RC=%ERRORLEVEL%"
if "%RC%"=="0" call :log "OK    Guest tools service %TOOLS% is installed."
if "%RC%"=="2" call :log "OK    Guest tools service %TOOLS% is installed."
if "%RC%"=="3" call :log "WARN  Guest tools service %TOOLS% is missing. Install your hypervisor's guest tools."
if not "%RC%"=="0" if not "%RC%"=="2" if not "%RC%"=="3" call :log "WARN  Could not query guest tools service %TOOLS%."

:summary
if defined DRYRUN goto :dry_done
if defined FAILED goto :had_failures
call :log "Finished. Restart the virtual machine to apply everything."
echo Log: "%LOG%"
call :pause_end
exit /b %REBOOT_REQUIRED%

:had_failures
call :log "ERROR: One or more steps failed. Check the log, then restart."
echo Log: "%LOG%"
call :pause_end
exit /b 1

:dry_done
echo Dry run only. Nothing was changed.
call :pause_end
exit /b 0

:usage
echo Usage: setup_virtual_machine.cmd [options]
echo   /dryrun    Show what would run; change nothing.
echo   /compact   Also shrink the install. Updates cannot be uninstalled afterwards.
echo   /rdp       Also enable Remote Desktop. Not available on Windows Home.
echo   /force     Run even if no hypervisor is detected.
echo   /nopause   Do not wait 10 seconds at the end.
echo Run as administrator. Success asks for a restart of the guest.
echo Per-user settings apply to the account that runs the script.
exit /b 0

rem Subroutine :run. A failure here makes the script exit 1.
:run
set "LEVEL=ERROR"
goto :execute

rem Subroutine :try. For optional steps, where a failure is only a warning.
:try
set "LEVEL=WARN "

:execute
if not defined DRYRUN goto :execute_now
call :log "DRY   %STEP%"
exit /b 0

:execute_now
>>"%LOG%" echo Command: %*
%* >>"%LOG%" 2>&1
set "RC=%ERRORLEVEL%"
if "%RC%"=="%REBOOT_REQUIRED%" set "RC=0"
if not "%RC%"=="0" goto :execute_failed
call :log "OK    %STEP%"
exit /b 0

:execute_failed
if "%LEVEL%"=="ERROR" set "FAILED=1"
call :log "%LEVEL% %STEP% - exit code %RC%"
exit /b 0

rem Subroutine :dword. Arguments: key, value name, data.
:dword
rem Quoted registry writes still trip Blinter's long-parameter style rule.
rem LINT:IGNORE S014
call :run "%REG%" add "%~1" /v "%~2" /t REG_DWORD /d %~3 /f
exit /b 0

rem Subroutine :string. Arguments: key, value name, data.
:string
rem Quoted registry writes still trip Blinter's long-parameter style rule.
rem LINT:IGNORE S014
call :run "%REG%" add "%~1" /v "%~2" /t REG_SZ /d %~3 /f
exit /b 0

rem Subroutine :log. Writes to the console and, when one is open, the log.
:log
echo %~1
if defined LOG >>"%LOG%" echo %DATE% %TIME: =0% %~1
exit /b 0

rem Subroutine :pause_end.
:pause_end
if defined NOPAUSE exit /b 0
timeout /t 10 /nobreak >nul 2>&1
if errorlevel 1 ping -n 11 127.0.0.1 >nul
exit /b 0
