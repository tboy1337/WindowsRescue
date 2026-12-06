# WindowsRescue

![Platform](https://img.shields.io/badge/Platform-Windows-blue?style=flat-square&logo=windows)
![License](https://img.shields.io/badge/License-CRL-green?style=flat-square)
![Version](https://img.shields.io/badge/Version-2.0.0-brightgreen?style=flat-square)

WindowsRescue is a set of double-click Windows 10 and Windows 11 repair scripts. Each script is a `.cmd` file. Scripts that need PowerShell keep that PowerShell in the `.cmd` file, write a temporary `.ps1` under `%TEMP%`, run it, and delete it.

The repository also keeps a decoded copy of that PowerShell for tests and PSScriptAnalyzer. Those copies are the `.ps1` files next to the batch files, plus the short commands under `ps\` and `Misc\Invoke-SpeechMessage.ps1`. The batch files do not call those copies.

This is not a non-destructive toolkit. Some scripts reset networking, restore the firewall, rename Windows Update caches, delete temporary files, or restart the computer after a confirmation. Read the list below before you run one.

The license is the Commercial Restricted License in [LICENSE.md](LICENSE.md).

## Requirements

- Windows 10 or Windows 11
- Windows PowerShell 5.1, which is included with Windows
- Administrator approval for the repair scripts that change the system
- [App Installer](https://apps.microsoft.com/detail/9nblggh4nns1) (`winget`) for `update_windows_programs.cmd`

Run `update_windows_programs.cmd` as the user who owns the packages. An elevated `winget` process does not see per-user packages.

## How to run a script

Right-click a `.cmd` file and choose **Run as administrator** when the script says it needs an administrator. Otherwise double-click it.

`Misc\repair_ubuntu.sh` is for Ubuntu and other Debian-family systems, including Ubuntu on WSL. It is not a Windows script.

The checks in `tests\` compare each checked-in `.ps1` with the PowerShell still embedded in its `.cmd` file, then test the decisions that can be proven without changing this PC. They do not run DISM, chkdsk, Disk Cleanup, the network resets, winget upgrade, or hardening. The same run fails if PSScriptAnalyzer reports an error or a warning.

```powershell
Import-Module Pester -MinimumVersion 5.0
Invoke-Pester -Path .\tests\WindowsRescue.Tests.ps1
```

## Scripts that restart, reset, or delete

| Script | What it changes |
| --- | --- |
| `repair_drive_mid.cmd`, `repair_drive_max.cmd` | May schedule an offline disk repair and restart in 60 seconds after you confirm. `shutdown /a` cancels that restart. |
| `optimize_ntfs.cmd` | Changes NTFS behavior settings. Restarts in 30 seconds only if you confirm and every change succeeded. |
| `update_windows.cmd` | Installs Windows updates. Restarts after a 60 second countdown when Windows Update reports a reboot is required. Press C to cancel. `/includedrivers` also installs drivers. |
| `reset_tcpip.cmd`, `reset_winsock.cmd` | Reset the TCP/IP stack or the Winsock catalog after a confirmation. The reset is used after you restart. The script does not restart for you. |
| `reset_firewall.cmd` | Restores the default firewall policy and rules after a confirmation, then turns every profile on. Custom rules are removed. |
| `reset_windows_update.cmd` | Stops the update services, renames `SoftwareDistribution` and `catroot2` to timestamped `.old` folders, and clears BITS jobs. The folders are put back if a required service does not start. |
| `free_space_quick.cmd` | Runs Disk Cleanup `/verylowdisk` and `/autoclean`. |
| `free_space_mid.cmd`, `free_space_max.cmd` | Run a saved Disk Cleanup profile. Rollback images, previous versions, and driver packages are not selected. The max script also deletes files inside the current user's Temp folder and `Windows\Temp`. It does not delete those folders or other users' files. |
| `repair_windows.cmd` | Runs DISM and SFC. Component cleanup removes superseded updates so they cannot be uninstalled. |
| `optimize_windows.cmd` | Applies performance tweaks and can undo them with `/undo`. Optional switches are `/mouse`, `/cpu`, `/sysmain`, `/tdr`, and `/all`. |

## Repair

| Script | What it does |
| --- | --- |
| `repair_boot.cmd` | Offline boot repair from Windows Recovery, including disk and image repair when you confirm the steps. |
| `repair_windows.cmd` | Online DISM CheckHealth, ScanHealth, and RestoreHealth when the store is repairable, then SFC. |
| `repair_drive_quick.cmd` | Online scan of the system volume. It does not restart the computer. |
| `repair_drive_mid.cmd` | Online scan, then an offline spot fix only when the scan found problems and you confirm. |
| `repair_drive_max.cmd` | Offline surface repair of the system volume after you confirm. Bad-cluster re-evaluation is a second confirmation. |
| `repair_wmi.cmd` | Verifies the WMI repository, salvages it if needed, and resets it only if salvage fails. |
| `repair_certificates.cmd` | Syncs the trust lists from Windows Update and repairs private-key links in the computer Personal store. |
| `repair_path.cmd` | Removes empty and duplicate PATH entries. Missing folders are kept. Pass `/y` to apply without a prompt. |
| `repair_user_account_issues.cmd` | Reports disabled accounts and missing profile folders. The only change is starting the User Profile service when it is stopped. |
| `repair_network_issues.cmd` | Flushes DNS, starts the DNS client if it is stopped, and renews DHCP on connected adapters. It reports a disabled firewall, a proxy, or a failed connectivity check. |
| `repair_security_issues.cmd` | Turns on firewall profiles that are off, turns Defender real-time monitoring back on when Tamper Protection allows it, and disables the built-in Guest account. |
| `repair_time_service.cmd` | Menu for resyncing or rebuilding the Windows Time service. On a domain PC, manual NTP peers override the domain time hierarchy. |
| `Misc\repair_volumes.cmd` | Scans fixed NTFS and ReFS volumes that have a drive letter, then spot-fixes only when the scan found errors. The system volume asks first. |

## Updates and cleanup

| Script | What it does |
| --- | --- |
| `update_windows.cmd` | Installs Windows updates with PSWindowsUpdate. The PowerShell Gallery is trusted only while that module is installed. |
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
| `optimize_drives.cmd` | Runs `defrag /C /O`. Boot optimization runs only when the system disk is a hard disk. |
| `optimize_ntfs.cmd` | Shows the current NTFS settings and applies the values you enter. Q quits. |
| `enable_ultimate_performance.cmd` | Activates the Ultimate Performance power plan. It duplicates the hidden plan only when that plan is missing. It disables power saving, which drains a laptop battery. |
| `optimize_windows.cmd` | Applies the performance tweaks and records an undo baseline. `/dryrun` changes nothing. |
| `harden_windows.cmd` | Applies the hardening choices in that script. Read it before you run it. |

## Misc

| Script | What it does |
| --- | --- |
| `Misc\get_system_info.cmd` | Writes one system report next to the script. Memory type comes from the SMBIOS field. `dxdiag` runs once. |
| `Misc\WiFiPasswords.cmd` | Prints saved Wi-Fi keys on the console. It does not write them to a file. |
| `Misc\print_queue_viewer.cmd` | Interactive print-queue menu. |
| `Misc\tts.cmd` | Speaks the text in the `TTS_MESSAGE` environment variable. |
| `Misc\enable_long_paths.cmd` | Enables long file paths for the system. |
| `Misc\repair_ubuntu.sh` | Filesystem and package checks for Ubuntu. |
