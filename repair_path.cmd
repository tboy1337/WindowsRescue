@echo off
setlocal EnableExtensions DisableDelayedExpansion
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
cd /d "%SystemRoot%\System32" >nul 2>&1
if errorlevel 1 (
    echo ERROR: Could not change to %SystemRoot%\System32.
    exit /b 1
)


if defined WINDOWSRESCUE_EXTRACT (
    set "WR_PS1=%WINDOWSRESCUE_EXTRACT%"
) else (
    set "WR_PS1=%TEMP%\windowsrescue_path_%RANDOM%_%RANDOM%.ps1"
)
call :write_ps1
if errorlevel 1 exit /b 1
if defined WINDOWSRESCUE_EXTRACT exit /b 0

if "%~1"=="" (
    "%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -ExecutionPolicy RemoteSigned -File "%WR_PS1%"
) else (
    "%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -ExecutionPolicy RemoteSigned -File "%WR_PS1%" "%~1"
)
set "RC=%ERRORLEVEL%"
del /f /q "%WR_PS1%" >nul 2>&1
call :pause_end
exit /b %RC%

:write_ps1
setlocal DisableDelayedExpansion
(
echo(# Remove empty and duplicate PATH entries. Missing folders are reported and kept.
echo(param(
echo(    [switch]$Yes
echo(^)
echo(
echo($ErrorActionPreference = 'Stop'
echo($script:PathLimit = 32767
echo(
echo(function Repair-PathValue {
echo(    ^<#
echo(    .SYNOPSIS
echo(        Returns a cleaned PATH value. Missing targets are kept. Empty entries and case-insensitive duplicates are removed.
echo(    #^>
echo(    [CmdletBinding(^)]
echo(    param(
echo(        [AllowNull(^)][AllowEmptyString(^)][string]$Value
echo(    ^)
echo(    $entries = New-Object System.Collections.Generic.List[string]
echo(    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase^)
echo(    $missing = New-Object System.Collections.Generic.List[string]
echo(    $emptyRemoved = 0
echo(    $duplicatesRemoved = 0
echo(    if (-not [string]::IsNullOrEmpty($Value^)^) {
echo(        foreach ($raw in $Value.Split(';'^)^) {
echo(            $entry = $raw.Trim(^)
echo(            if ($entry.Length -ge 2 -and $entry.StartsWith('^"'^) -and $entry.EndsWith('^"'^)^) {
echo(                $entry = $entry.Substring(1, $entry.Length - 2^).Trim(^)
echo(            }
echo(            if ([string]::IsNullOrWhiteSpace($entry^)^) {
echo(                $emptyRemoved++
echo(                continue
echo(            }
echo(            if ($entry.Length -gt 3 -and $entry.EndsWith('\'^)^) {
echo(                $entry = $entry.TrimEnd('\'^)
echo(            }
echo(            if (-not $seen.Add($entry^)^) {
echo(                $duplicatesRemoved++
echo(                continue
echo(            }
echo(            $hasVariable = $entry.Contains('%%'^)
echo(            $expanded = [Environment]::ExpandEnvironmentVariables($entry^)
echo(            if (-not $hasVariable -and -not (Test-Path -LiteralPath $expanded^)^) {
echo(                $missing.Add($entry^)
echo(            }
echo(            elseif ($hasVariable -and -not (Test-Path -LiteralPath $expanded^)^) {
echo(                $missing.Add($entry^)
echo(            }
echo(            $entries.Add($entry^)
echo(        }
echo(    }
echo(    $cleaned = ($entries -join ';'^)
echo(    return [pscustomobject]@{
echo(        Value              = $cleaned
echo(        Entries            = @($entries^)
echo(        EmptyRemoved       = $emptyRemoved
echo(        DuplicatesRemoved  = $duplicatesRemoved
echo(        MissingKept        = @($missing^)
echo(        Changed            = ($cleaned -ne $Value^)
echo(    }
echo(}
echo(
echo(function Write-RescueLog {
echo(    param([string]$Level, [string]$Message^)
echo(    $line = '{0} [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'^), $Level, $Message
echo(    Write-Host $line
echo(    if ($script:RescueLog^) {
echo(        Add-Content -LiteralPath $script:RescueLog -Value $line -Encoding UTF8
echo(    }
echo(}
echo(
echo(function Get-PathState {
echo(    param(
echo(        [Parameter(Mandatory^)][Microsoft.Win32.RegistryKey]$Root,
echo(        [Parameter(Mandatory^)][string]$SubKey
echo(    ^)
echo(    $key = $Root.OpenSubKey($SubKey, $false^)
echo(    if (-not $key^) {
echo(        return [pscustomobject]@{ Present = $false; Kind = [Microsoft.Win32.RegistryValueKind]::ExpandString; Value = '' }
echo(    }
echo(    try {
echo(        if (@($key.GetValueNames(^)^) -notcontains 'Path'^) {
echo(            return [pscustomobject]@{ Present = $false; Kind = [Microsoft.Win32.RegistryValueKind]::ExpandString; Value = '' }
echo(        }
echo(        $kind = $key.GetValueKind('Path'^)
echo(        $value = [string]$key.GetValue('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames^)
echo(        return [pscustomobject]@{ Present = $true; Kind = $kind; Value = $value }
echo(    }
echo(    finally {
echo(        $key.Close(^)
echo(    }
echo(}
echo(
echo(function Set-PathState {
echo(    param(
echo(        [Parameter(Mandatory^)][Microsoft.Win32.RegistryKey]$Root,
echo(        [Parameter(Mandatory^)][string]$SubKey,
echo(        [Parameter(Mandatory^)][Microsoft.Win32.RegistryValueKind]$Kind,
echo(        [Parameter(Mandatory^)][string]$Value
echo(    ^)
echo(    if ($Value.Length -gt $script:PathLimit^) {
echo(        throw ^"The PATH value is $($Value.Length^) characters, above the $script:PathLimit character environment limit.^"
echo(    }
echo(    $key = $Root.CreateSubKey($SubKey^)
echo(    try {
echo(        $key.SetValue('Path', $Value, $Kind^)
echo(        $readBack = [string]$key.GetValue('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames^)
echo(        if ($readBack -ne $Value^) {
echo(            throw 'The PATH value read back from the registry does not match what was written.'
echo(        }
echo(    }
echo(    finally {
echo(        $key.Close(^)
echo(    }
echo(}
echo(
echo(function Send-SettingChange {
echo(    $signature = @'
echo([DllImport(^"user32.dll^", SetLastError = true, CharSet = CharSet.Auto^)]
echo(public static extern IntPtr SendMessageTimeout(IntPtr hWnd, uint Msg, UIntPtr wParam, string lParam, uint fuFlags, uint uTimeout, out UIntPtr lpdwResult^);
echo('@
echo(    $type = Add-Type -MemberDefinition $signature -Name 'Win32SettingChange' -Namespace 'WindowsRescue' -PassThru
echo(    $result = [UIntPtr]::Zero
echo(    [void]$type::SendMessageTimeout([IntPtr]0xffff, 0x1a, [UIntPtr]::Zero, 'Environment', 2, 5000, [ref]$result^)
echo(}
echo(
echo(function Repair-OnePath {
echo(    param(
echo(        [Parameter(Mandatory^)][string]$Name,
echo(        [Parameter(Mandatory^)][Microsoft.Win32.RegistryKey]$Root,
echo(        [Parameter(Mandatory^)][string]$SubKey
echo(    ^)
echo(    $state = Get-PathState -Root $Root -SubKey $SubKey
echo(    $cleaned = Repair-PathValue -Value $state.Value
echo(    Write-RescueLog -Level 'INFO' -Message (^"{0} PATH: empty removed {1}, duplicates removed {2}, missing kept {3}.^" -f $Name, $cleaned.EmptyRemoved, $cleaned.DuplicatesRemoved, $cleaned.MissingKept.Count^)
echo(    foreach ($missing in $cleaned.MissingKept^) {
echo(        Write-RescueLog -Level 'INFO' -Message (^"{0} PATH kept a target that is not present now: {1}^" -f $Name, $missing^)
echo(    }
echo(    if (-not $cleaned.Changed^) {
echo(        Write-RescueLog -Level 'OK' -Message ^"$Name PATH does not need changes.^"
echo(        return $false
echo(    }
echo(    if ([string]::IsNullOrEmpty($cleaned.Value^) -and -not [string]::IsNullOrEmpty($state.Value^)^) {
echo(        throw ^"$Name PATH would be empty after cleaning, so it was not written.^"
echo(    }
echo(    $kind = if ($state.Present^) { $state.Kind } elseif ($cleaned.Value.Contains('%%'^)^) { [Microsoft.Win32.RegistryValueKind]::ExpandString } else { [Microsoft.Win32.RegistryValueKind]::String }
echo(    Set-PathState -Root $Root -SubKey $SubKey -Kind $kind -Value $cleaned.Value
echo(    Write-RescueLog -Level 'OK' -Message ^"$Name PATH updated as $kind.^"
echo(    return $true
echo(}
echo(
echo(if ($MyInvocation.InvocationName -ne '.'^) {
echo(    $logDir = Join-Path $env:LOCALAPPDATA 'WindowsRescue'
echo(    if (-not (Test-Path -LiteralPath $logDir^)^) {
echo(        New-Item -ItemType Directory -Path $logDir -Force ^| Out-Null
echo(    }
echo(    $script:RescueLog = Join-Path $logDir ('path_{0}.log' -f (Get-Date -Format 'yyyyMMdd_HHmmss'^)^)
echo(    $backupDir = Join-Path $env:USERPROFILE 'PATH_Backup'
echo(    if (-not (Test-Path -LiteralPath $backupDir^)^) {
echo(        New-Item -ItemType Directory -Path $backupDir -Force ^| Out-Null
echo(    }
echo(    $backup = Join-Path $backupDir ('PATH_backup_{0}.txt' -f (Get-Date -Format 'yyyyMMdd_HHmmss'^)^)
echo(    $user = Get-PathState -Root ([Microsoft.Win32.Registry]::CurrentUser^) -SubKey 'Environment'
echo(    $machine = $null
echo(    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent(^)^).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator^)
echo(    $lines = @('USER', $user.Kind.ToString(^), $user.Value^)
echo(    if ($isAdmin^) {
echo(        $machine = Get-PathState -Root ([Microsoft.Win32.Registry]::LocalMachine^) -SubKey 'SYSTEM\CurrentControlSet\Control\Session Manager\Environment'
echo(        $lines += @('MACHINE', $machine.Kind.ToString(^), $machine.Value^)
echo(    }
echo(    [IO.File]::WriteAllLines($backup, $lines^)
echo(    Write-RescueLog -Level 'INFO' -Message ^"Backup: $backup^"
echo(    $userClean = Repair-PathValue -Value $user.Value
echo(    $machineClean = $null
echo(    if ($machine^) { $machineClean = Repair-PathValue -Value $machine.Value }
echo(    $willChange = $userClean.Changed -or ($machineClean -and $machineClean.Changed^)
echo(    if (-not $willChange^) {
echo(        Write-RescueLog -Level 'OK' -Message 'No PATH changes are required.'
echo(        exit 0
echo(    }
echo(    if (-not $Yes^) {
echo(        try {
echo(            if ([Console]::IsInputRedirected^) {
echo(                Write-RescueLog -Level 'ERROR' -Message 'Changes are required. Re-run with /y to apply them without a prompt.'
echo(                exit 2
echo(            }
echo(        }
echo(        catch {
echo(            exit 2
echo(        }
echo(        $answer = Read-Host 'Apply the PATH changes? [Y/N]'
echo(        if ($answer -notmatch '^^(?i:y(es^)?^)$'^) {
echo(            Write-RescueLog -Level 'INFO' -Message 'No changes were written.'
echo(            exit 0
echo(        }
echo(    }
echo(    $wrote = $false
echo(    try {
echo(        if ($userClean.Changed^) {
echo(            $wrote = (Repair-OnePath -Name 'User' -Root ([Microsoft.Win32.Registry]::CurrentUser^) -SubKey 'Environment'^) -or $wrote
echo(        }
echo(        if ($machineClean -and $machineClean.Changed^) {
echo(            $wrote = (Repair-OnePath -Name 'System' -Root ([Microsoft.Win32.Registry]::LocalMachine^) -SubKey 'SYSTEM\CurrentControlSet\Control\Session Manager\Environment'^) -or $wrote
echo(        }
echo(        if ($wrote^) {
echo(            Send-SettingChange
echo(            Write-RescueLog -Level 'OK' -Message 'PATH repair finished. Open a new command prompt to use it.'
echo(        }
echo(    }
echo(    catch {
echo(        Write-RescueLog -Level 'ERROR' -Message $_.Exception.Message
echo(        Write-RescueLog -Level 'ERROR' -Message ^"The backup is $backup^"
echo(        exit 1
echo(    }
echo(    exit 0
echo(}
) > "%WR_PS1%"
if not exist "%WR_PS1%" (
    echo ERROR: Could not write the helper script.
    endlocal
    exit /b 1
)
endlocal
exit /b 0

:pause_end
timeout /t 10 /nobreak >nul 2>&1
if errorlevel 1 ping -n 11 127.0.0.1 >nul
exit /b 0

