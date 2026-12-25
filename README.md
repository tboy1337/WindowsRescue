# WindowsRescue

![Platform](https://img.shields.io/badge/Platform-Windows-blue?style=flat-square&logo=windows)
![License](https://img.shields.io/badge/License-CRL-green?style=flat-square)
![Version](https://img.shields.io/badge/Version-2.0.0-brightgreen?style=flat-square)

WindowsRescue is a set of standalone `.cmd` repair scripts intended for Windows 10 and Windows 11. Each PowerShell-bodied launcher keeps a readable payload after `:WR_PAYLOAD`, extracts it into a locked-down staging directory, and runs it with Windows PowerShell `-File`.

The repository also keeps a decoded copy of that PowerShell for tests and PSScriptAnalyzer. The full scripts are in `powershell\`. The short commands are under `ps\`. The batch files do not call those copies. After editing a `powershell\` copy, run `sync_embedded_payloads.ps1` so the matching `.cmd` stays byte-identical.

This is not a non-destructive toolkit. Some scripts reset networking, restore the firewall, rename Windows Update caches, delete temporary files, or restart the computer after a confirmation. Read the list below before you run one.

The license is the Commercial Restricted License in [LICENSE.md](LICENSE.md).

## Requirements

- Windows 10 or Windows 11
- Windows PowerShell 5.1, which is included with Windows
- Administrator approval for the repair scripts that change the system
- A writable staging directory: `%SystemRoot%\Logs` when elevated, or `%LOCALAPPDATA%\WindowsRescue` when not
- Script execution that allows `-ExecutionPolicy RemoteSigned`. Group Policy Restricted or AllSigned is unsupported
- [App Installer](https://apps.microsoft.com/detail/9nblggh4nns1) (`winget`) for `update_windows_programs.cmd`

Run `update_windows_programs.cmd` and `update_windows_store.cmd` as the user who owns the packages.

## How to run a script

Right-click a `.cmd` file and choose **Run as administrator** when the script says it needs an administrator. Otherwise double-click it.

`Misc\repair_ubuntu.sh` is for Ubuntu and other Debian-family systems, including Ubuntu on WSL. It is not a Windows script.

The checks in `tests\` compare each checked-in `.ps1` with the PowerShell still embedded in its `.cmd` file, then test the decisions that can be proven without changing this PC. They do not run DISM, chkdsk, Disk Cleanup, the network resets, winget upgrade, or hardening. The same run fails if PSScriptAnalyzer reports an error or a warning.

```powershell
Import-Module Pester -MinimumVersion 5.0
$result = Invoke-Pester -Path .\tests -PassThru
if ($result.Result -ne 'Passed') { throw 'WindowsRescue tests failed' }
blinter . --baseline blinter-baseline.json
```

On Linux or WSL, run `bash tests/repair_ubuntu_tests.sh` for the isolated Ubuntu scenarios and `shellcheck Misc/repair_ubuntu.sh tests/repair_ubuntu_tests.sh` for static analysis. Do not run repair scripts as a substitute for these tests.

## Scripts that restart, reset, or delete

| Script | What it changes |
| --- | --- |
| `repair_drive_mid.cmd`, `repair_drive_max.cmd` | Offline repair requires confirmation. Only a confirmed boot-time repair offers a separate immediate restart without forcing apps closed. Choose N to restart later. Native `/spotfix` and `/b` prompts leave restart manual. |
| `optimize_ntfs.cmd` | Changes NTFS behavior settings. Offers an immediate, non-forced restart only if every change succeeded. Choose N to restart later. |
| `update_windows.cmd` | Installs Windows updates. When a restart is required, press R to authorize it; deferring returns 3010 (restart required). `/includedrivers` also installs drivers. |
| `reset_tcpip.cmd`, `reset_winsock.cmd` | Reset the TCP/IP stack or the Winsock catalog after a confirmation. The reset is used after you restart. The script does not restart for you. |
| `reset_firewall.cmd` | Restores the default firewall policy and rules after a confirmation, then turns every profile on. Custom rules are removed. |
| `reset_windows_update.cmd` | Stops running update services and renames their caches. It preserves unrelated BITS jobs and attempts to restore the prior service state. On failure it retains backups rather than overwriting replacement caches. |
| `free_space_quick.cmd`, `free_space_mid.cmd`, `free_space_max.cmd` | Run a temporary Disk Cleanup profile across drives. Handlers that hang inside Disk Cleanup are skipped, and the same caches are removed directly. Default user and Windows Temp directories are cleaned while skipping reparse points and preserving the roots. |
| `repair_windows.cmd` | Runs DISM and SFC. Component cleanup removes superseded updates so they cannot be uninstalled. |
| `optimize_windows.cmd` | Applies performance tweaks and can undo them with `/undo`. Optional switches are `/mouse`, `/cpu`, `/sysmain`, `/tdr`, and `/all`. |

## Repair

| Script | What it does |
| --- | --- |
| `repair_boot.cmd` | Offline boot repair from Windows Recovery. Refuses ambiguous targets, does not format the EFI partition, and verifies a BCD backup on the selected Windows volume before writing. A BCD backup is not a disk image. |
| `repair_windows.cmd` | Online DISM CheckHealth, ScanHealth, and RestoreHealth when the store is repairable, then SFC. |
| `repair_drive_quick.cmd` | Online scan of the system volume. It does not restart the computer. |
| `repair_drive_mid.cmd` | Online scan, then an offline spot fix only when the scan found problems and you confirm. |
| `repair_drive_max.cmd` | Offline surface repair of the system volume after you confirm. Bad-cluster re-evaluation is a second confirmation. |
| `repair_wmi.cmd` | Verifies the WMI repository and attempts salvage for corruption. Reset requires persistent corruption and separate confirmation. |
| `repair_certificates.cmd` | Syncs the trust lists from Windows Update and repairs private-key links in the computer Personal store. |
| `repair_path.cmd` | Removes empty and duplicate PATH entries. Missing folders are kept. Pass `/y` to apply without a prompt. |
| `repair_user_account_issues.cmd` | Reports disabled accounts and missing profile folders. The only change is starting the User Profile service when it is stopped. |
| `repair_network_issues.cmd` | Starts the DNS client if stopped, flushes DNS, and renews DHCP on eligible connected adapters. Reports ambiguous adapters and connectivity failures. |
| `repair_security_issues.cmd` | Turns on firewall profiles that are off, turns Defender real-time monitoring back on when Tamper Protection allows it, and disables the built-in Guest account. |
| `repair_time_service.cmd` | Menu for resyncing or rebuilding the Windows Time service. On a domain PC, manual NTP peers override the domain time hierarchy. |
| `Misc\repair_volumes.cmd` | Scans fixed NTFS and ReFS volumes that have a drive letter, then spot-fixes only when the scan found errors. The system volume asks first. |

## Updates and cleanup

| Script | What it does |
| --- | --- |
| `update_windows.cmd` | Installs Windows updates using PSWindowsUpdate without changing the PowerShell Gallery trust policy. |
| `update_windows_store.cmd` | Updates Microsoft Store apps, trying the WinRT installer first and WinGet second. |
| `update_windows_programs.cmd` | Runs `winget upgrade --all` for the current user and writes a log under `%LOCALAPPDATA%\WindowsRescue`. |
| `free_space_quick.cmd`, `free_space_mid.cmd`, `free_space_max.cmd` | Disk Cleanup, as described above. |
| `reset_windows_update.cmd` | Renames the update download folders instead of deleting them. |

## Network, disks, and performance

| Script | What it does |
| --- | --- |
| `flush_dns.cmd` | Flushes the DNS resolver cache. |
| `reset_tcpip.cmd` | Resets TCP/IP after a confirmation. |
| `reset_winsock.cmd` | Resets Winsock after a confirmation. |
| `reset_firewall.cmd` | Resets the firewall after a confirmation. |
| `optimize_drives.cmd` | Optimizes eligible fixed volumes with drive letters. Optimize volumes mounted only in folders separately. Boot optimization additionally requires an unambiguous system HDD. |
| `optimize_ntfs.cmd` | Shows the current NTFS settings and applies the values you enter. Q quits. |
| `enable_ultimate_performance.cmd` | Activates the Ultimate Performance power plan. It duplicates the hidden plan only when that plan is missing. It disables power saving, which drains a laptop battery. |
| `optimize_windows.cmd` | Applies the performance tweaks and records an undo baseline. `/dryrun` changes nothing. |
| `harden_windows.cmd` | Preview with `/dryrun`. Apply mode captures pre-change state; hardening rollback is manual. |

## Misc

| Script | What it does |
| --- | --- |
| `Misc\get_system_info.cmd` | Writes one system report next to the script. Memory type comes from the SMBIOS field. `dxdiag` runs once. |
| `Misc\WiFiPasswords.cmd` | Requires interactive confirmation before displaying saved Wi-Fi keys. Do not use in a recorded or shared console. |
| `Misc\print_queue_viewer.cmd` | Interactive print-queue menu. |
| `Misc\tts.cmd` | Speaks the text given as arguments, for example `Misc\tts.cmd "Hello there, I am a machine."`. If no arguments are given, it prompts for the text. |
| `Misc\enable_long_paths.cmd` | Enables long file paths for the system. |
| `Misc\setup_virtual_machine.cmd` | Tunes a Windows 10 or 11 guest. `/dryrun` changes nothing. `/compact` runs DISM ResetBase, so updates cannot be uninstalled afterwards. `/rdp` enables Remote Desktop except on Home. `/force` runs even when no hypervisor is detected. The guest is set not to require a password on wake-up, Remote Desktop session time limits are set to never, the lock screen and workstation lock are disabled, blank passwords are allowed for Enhanced Session Mode, and console automatic logon is left off so a passwordless account can sign in through Enhanced Session Mode without a second session racing at boot. Take a snapshot first. Success returns 3010. |
| `Misc\repair_ubuntu.sh` | Debian/Ubuntu checks and optional repairs. `--dry-run` skips mutations, does not need root, and does not create a persistent log unless requested. |
