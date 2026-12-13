@echo off
rem Purpose: remove empty and duplicate PATH entries.
setlocal EnableExtensions DisableDelayedExpansion
set "ERRORLEVEL="
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
cd /d "%SystemRoot%\System32" || exit /b 1
if defined WINDOWSRESCUE_EXTRACT goto :extract
set "WR_OPT="
if not "%~2"=="" exit /b 2
if not "%2"=="" exit /b 2
if /i "%~1"=="/y" set "WR_OPT=-Yes"
if /i "%~1"=="-Yes" set "WR_OPT=-Yes"
if not "%~1"=="" if not defined WR_OPT exit /b 2
"%SystemRoot%\System32\fltmc.exe" >nul 2>&1
if not errorlevel 1 goto :admin_ok
"%SystemRoot%\System32\net.exe" session >nul 2>&1
if not errorlevel 1 goto :admin_ok
set "WR_BASE=%TEMP%"
goto :stage

:admin_ok
rem Never execute an elevated helper from %TEMP%.
set "WR_BASE=%SystemRoot%\Logs"

:stage
set "WR_DIR=%WR_BASE%\WindowsRescue_stage_%RANDOM%_%RANDOM%"
md "%WR_DIR%" || exit /b 1
set "WR_PS1=%WR_DIR%\run.ps1"
call :write_ps1
if errorlevel 1 goto :failed_write
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -ExecutionPolicy RemoteSigned -File "%WR_PS1%" %WR_OPT%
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
echo(# Remove empty and duplicate PATH entries. Missing folders are reported and kept.
echo(param^(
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
echo(    [CmdletBinding^(^)]
echo(    param^(
echo(        [AllowNull^(^)][AllowEmptyString^(^)][string]$Value
echo(    ^)
echo(    $entries = New-Object System.Collections.Generic.List[string]
echo(    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ^([System.StringComparer]::OrdinalIgnoreCase^)
echo(    $missing = New-Object System.Collections.Generic.List[string]
echo(    $emptyRemoved = 0
echo(    $duplicatesRemoved = 0
echo(    if ^(-not [string]::IsNullOrEmpty^($Value^)^) {
echo(        # A quoted directory may itself contain a semicolon. Reject malformed
echo(        # quoting rather than splitting a directory into new search locations.
echo(        $parts = [regex]::Matches^($Value, '\G^(?:\s*^"[^^^"]*^"\s*^|[^^^";]*^)^(?:;^|$^)'^)
echo(        $offset = 0
echo(        foreach ^($part in $parts^) {
echo(            if ^($part.Length -eq 0 -and -not $Value.EndsWith^(';'^)^) { continue }
echo(            $offset += $part.Length
echo(            $raw = $part.Value -replace ';$', ''
echo(            $entry = $raw.Trim^(^)
echo(            if ^($entry.Length -ge 2 -and $entry.StartsWith^('^"'^) -and $entry.EndsWith^('^"'^)^) {
echo(                $entry = $entry.Substring^(1, $entry.Length - 2^)
echo(            }
echo(            if ^([string]::IsNullOrWhiteSpace^($entry^)^) {
echo(                $emptyRemoved++
echo(                continue
echo(            }
rem LINT:IGNORE SEC020
echo(            if ^($entry -match '^^[A-Za-z]:\\.*[^^\\]\\+$'^) {
echo(                $entry = $entry.TrimEnd^('\'^)
echo(            }
echo(            if ^(-not $seen.Add^($entry^)^) {
echo(                $duplicatesRemoved++
echo(                continue
echo(            }
echo(            $expanded = [Environment]::ExpandEnvironmentVariables^($entry^)
echo(            if ^(-not ^(Test-Path -LiteralPath $expanded -PathType Container -ErrorAction SilentlyContinue^)^) {
echo(                $missing.Add^($entry^)
echo(            }
echo(            if ^($entry.Contains^(';'^) -or $entry -cne $entry.Trim^(^)^) { $entry = '^"' + $entry + '^"' }
echo(            $entries.Add^($entry^)
echo(        }
echo(        if ^($offset -ne $Value.Length^) { throw 'Malformed quotes in PATH; value was not written.' }
echo(    }
echo(    $cleaned = ^($entries -join ';'^)
echo(    return [pscustomobject]@{
echo(        Value              = $cleaned
echo(        Entries            = @^($entries^)
echo(        EmptyRemoved       = $emptyRemoved
echo(        DuplicatesRemoved  = $duplicatesRemoved
echo(        MissingKept        = @^($missing^)
echo(        Changed            = ^($cleaned -ne $Value^)
echo(    }
echo(}
echo(
echo(function Write-RescueLog {
echo(    param^([string]$Level, [string]$Message^)
echo(    $line = '{0} [{1}] {2}' -f ^(Get-Date -Format 'yyyy-MM-dd HH:mm:ss'^), $Level, $Message
echo(    Write-Host $line
echo(    if ^($script:RescueLog^) {
echo(        Add-Content -LiteralPath $script:RescueLog -Value $line -Encoding UTF8
echo(    }
echo(}
echo(
echo(function Open-PathKey {
echo(    param^([Microsoft.Win32.RegistryKey]$Root, [string]$SubKey, [switch]$Writable^)
echo(    if ^($Writable^) { return $Root.CreateSubKey^($SubKey^) }
echo(    return $Root.OpenSubKey^($SubKey, $false^)
echo(}
echo(
echo(function Read-OpenPathState {
echo(    param^($Key^)
echo(    if ^(-not $Key -or @^($Key.GetValueNames^(^)^) -notcontains 'Path'^) {
echo(        return [pscustomobject]@{ Present = $false; Kind = [Microsoft.Win32.RegistryValueKind]::ExpandString; Value = '' }
echo(    }
echo(    $kind = $Key.GetValueKind^('Path'^)
echo(    if ^($kind -notin 'String', 'ExpandString'^) { throw ^"Unsupported PATH registry type: $kind.^" }
echo(    $value = [string]$Key.GetValue^('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames^)
echo(    return [pscustomobject]@{ Present = $true; Kind = $kind; Value = $value }
echo(}
echo(
echo(function Assert-PathSnapshot {
echo(    param^($Current, $Expected^)
echo(    if ^($Current.Value -cne $Expected.Value -or $Current.Kind -ne $Expected.Kind -or $Current.Present -ne $Expected.Present^) {
echo(        throw 'PATH changed since backup; re-run to review the current value.'
echo(    }
echo(}
echo(
echo(function Get-PathState {
echo(    param^(
echo(        [Parameter^(Mandatory^)][Microsoft.Win32.RegistryKey]$Root,
echo(        [Parameter^(Mandatory^)][string]$SubKey
echo(    ^)
echo(    $key = Open-PathKey -Root $Root -SubKey $SubKey
echo(    try {
echo(        return Read-OpenPathState $key
echo(    }
echo(    finally {
echo(        if ^($key^) { $key.Close^(^) }
echo(    }
echo(}
echo(
echo(function Set-PathState {
echo(    param^(
echo(        [Parameter^(Mandatory^)][Microsoft.Win32.RegistryKey]$Root,
echo(        [Parameter^(Mandatory^)][string]$SubKey,
echo(        [Parameter^(Mandatory^)][Microsoft.Win32.RegistryValueKind]$Kind,
echo(        [Parameter^(Mandatory^)][string]$Value,
echo(        [psobject]$ExpectedState,
echo(        [hashtable]$CommitState = @{}
echo(    ^)
echo(    if ^($Value.Length -gt $script:PathLimit^) {
echo(        throw ^"The PATH value is $^($Value.Length^) characters, above the $script:PathLimit character environment limit.^"
echo(    }
echo(    $key = Open-PathKey -Root $Root -SubKey $SubKey -Writable
echo(    try {
echo(        if ^($ExpectedState^) { Assert-PathSnapshot ^(Read-OpenPathState $key^) $ExpectedState }
echo(        $key.SetValue^('Path', $Value, $Kind^)
echo(        $CommitState.Written = $true
echo(        $readBack = [string]$key.GetValue^('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames^)
echo(        if ^($readBack -cne $Value^) {
echo(            throw 'The PATH value read back from the registry does not match what was written.'
echo(        }
echo(    }
echo(    finally {
echo(        $key.Close^(^)
echo(    }
echo(}
echo(
echo(function Send-SettingChange {
echo(    $signature = @'
echo([DllImport^(^"user32.dll^", SetLastError = true, CharSet = CharSet.Auto^)]
echo(public static extern IntPtr SendMessageTimeout^(IntPtr hWnd, uint Msg, UIntPtr wParam, string lParam, uint fuFlags, uint uTimeout, out UIntPtr lpdwResult^);
echo('@
echo(    $type = 'WindowsRescue.Win32SettingChange' -as [type]
echo(    if ^(-not $type^) {
echo(        $type = Add-Type -MemberDefinition $signature -Name 'Win32SettingChange' -Namespace 'WindowsRescue' -PassThru
echo(    }
echo(    $result = [UIntPtr]::Zero
rem LINT:IGNORE S019
echo(    if ^($type::SendMessageTimeout^([IntPtr]0xffff, 0x1a, [UIntPtr]::Zero, 'Environment', 2, 5000, [ref]$result^) -eq [IntPtr]::Zero^) {
echo(        throw 'PATH was written, but Windows did not confirm delivery of the environment change notification.'
echo(    }
echo(}
echo(
echo(function Repair-OnePath {
echo(    param^(
echo(        [Parameter^(Mandatory^)][string]$Name,
echo(        [Parameter^(Mandatory^)][Microsoft.Win32.RegistryKey]$Root,
echo(        [Parameter^(Mandatory^)][string]$SubKey,
echo(        [psobject]$ExpectedState,
echo(        [psobject]$ApprovedPlan,
echo(        [hashtable]$CommitState = @{}
echo(    ^)
echo(    $state = $ExpectedState
echo(    $cleaned = $ApprovedPlan
echo(    if ^(-not $cleaned^) {
echo(        $state = Get-PathState -Root $Root -SubKey $SubKey
echo(        if ^($ExpectedState^) { Assert-PathSnapshot $state $ExpectedState }
echo(        $cleaned = Repair-PathValue -Value $state.Value
echo(    }
echo(    Write-RescueLog -Level 'INFO' -Message ^(^"{0} PATH: empty removed {1}, duplicates removed {2}, missing kept {3}.^" -f $Name, $cleaned.EmptyRemoved, $cleaned.DuplicatesRemoved, $cleaned.MissingKept.Count^)
echo(    foreach ^($missing in $cleaned.MissingKept^) {
echo(        Write-RescueLog -Level 'INFO' -Message ^(^"{0} PATH kept a target that is not present now: {1}^" -f $Name, $missing^)
echo(    }
echo(    if ^(-not $cleaned.Changed^) {
echo(        Write-RescueLog -Level 'OK' -Message ^"$Name PATH does not need changes.^"
echo(        return $false
echo(    }
echo(    if ^([string]::IsNullOrEmpty^($cleaned.Value^) -and -not [string]::IsNullOrEmpty^($state.Value^)^) {
echo(        throw ^"$Name PATH would be empty after cleaning, so it was not written.^"
echo(    }
echo(    $kind = if ^($state.Present^) { $state.Kind } elseif ^($cleaned.Value.Contains^('%%'^)^) { [Microsoft.Win32.RegistryValueKind]::ExpandString } else { [Microsoft.Win32.RegistryValueKind]::String }
rem LINT:IGNORE S003
echo(    Set-PathState -Root $Root -SubKey $SubKey -Kind $kind -Value $cleaned.Value -ExpectedState $state -CommitState $CommitState
echo(    Write-RescueLog -Level 'OK' -Message ^"$Name PATH updated as $kind.^"
echo(    return $true
echo(}
echo(
echo(function Test-PathAdministrator {
echo(    return ^([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent^(^)^).IsInRole^([Security.Principal.WindowsBuiltInRole]::Administrator^)
echo(}
echo(
echo(function Backup-PathState {
echo(    param^([string]$Path, [string[]]$Lines^)
echo(    [IO.File]::WriteAllLines^($Path, $Lines^)
echo(}
echo(
echo(function Invoke-PathRepair {
echo(    param^([switch]$Yes^)
echo(    $logDir = Join-Path $env:LOCALAPPDATA 'WindowsRescue'
echo(    if ^(-not ^(Test-Path -LiteralPath $logDir^)^) {
echo(        New-Item -ItemType Directory -Path $logDir -Force ^| Out-Null
echo(    }
echo(    $script:RescueLog = Join-Path $logDir ^('path_{0}.log' -f ^(Get-Date -Format 'yyyyMMdd_HHmmss'^)^)
echo(    $backupDir = Join-Path $env:USERPROFILE 'PATH_Backup'
echo(    if ^(-not ^(Test-Path -LiteralPath $backupDir^)^) {
echo(        New-Item -ItemType Directory -Path $backupDir -Force ^| Out-Null
echo(    }
echo(    $backup = Join-Path $backupDir ^('PATH_backup_{0}_{1}.txt' -f ^(Get-Date -Format 'yyyyMMdd_HHmmss'^), [guid]::NewGuid^(^).ToString^('N'^)^)
echo(    $user = Get-PathState -Root ^([Microsoft.Win32.Registry]::CurrentUser^) -SubKey 'Environment'
echo(    $machine = $null
echo(    $isAdmin = Test-PathAdministrator
echo(    $lines = @^('USER', $user.Kind.ToString^(^), $user.Value^)
echo(    if ^($isAdmin^) {
echo(        $machine = Get-PathState -Root ^([Microsoft.Win32.Registry]::LocalMachine^) -SubKey 'SYSTEM\CurrentControlSet\Control\Session Manager\Environment'
echo(        $lines += @^('MACHINE', $machine.Kind.ToString^(^), $machine.Value^)
echo(    }
echo(    Backup-PathState -Path $backup -Lines $lines
echo(    Write-RescueLog -Level 'INFO' -Message ^"Backup: $backup^"
echo(    $userClean = Repair-PathValue -Value $user.Value
echo(    $machineClean = $null
echo(    if ^($machine^) { $machineClean = Repair-PathValue -Value $machine.Value }
echo(    $willChange = $userClean.Changed -or ^($machineClean -and $machineClean.Changed^)
echo(    if ^(-not $willChange^) {
echo(        Write-RescueLog -Level 'OK' -Message 'No PATH changes are required.'
echo(        return 0
echo(    }
echo(    if ^(-not $Yes^) {
echo(        try {
echo(            if ^([Console]::IsInputRedirected^) {
echo(                Write-RescueLog -Level 'ERROR' -Message 'Changes are required. Re-run with /y to apply them without a prompt.'
echo(                return 2
echo(            }
echo(        }
echo(        catch {
echo(            return 2
echo(        }
echo(        $answer = Read-Host 'Apply the PATH changes? [Y/N]'
echo(        if ^($answer -notmatch '^^^(?i:y^(es^)?^)$'^) {
echo(            Write-RescueLog -Level 'INFO' -Message 'No changes were written.'
echo(            return 0
echo(        }
echo(    }
echo(    $commit = @{ Written = $false }
echo(    $errorsFound = [Collections.Generic.List[string]]::new^(^)
echo(    try {
echo(        foreach ^($plan in @^($userClean, $machineClean^)^) {
echo(            if ^($plan -and $plan.Changed -and ^([string]::IsNullOrEmpty^($plan.Value^) -or $plan.Value.Length -gt $script:PathLimit^)^) {
echo(                throw 'A planned PATH is empty or over the length limit. No PATH values were written.'
echo(            }
echo(        }
echo(        if ^($userClean.Changed^) {
echo(            $null = Repair-OnePath -Name 'User' -Root ^([Microsoft.Win32.Registry]::CurrentUser^) -SubKey 'Environment' -ExpectedState $user -ApprovedPlan $userClean -CommitState $commit
echo(        }
echo(        if ^($machineClean -and $machineClean.Changed^) {
echo(            $null = Repair-OnePath -Name 'System' -Root ^([Microsoft.Win32.Registry]::LocalMachine^) -SubKey 'SYSTEM\CurrentControlSet\Control\Session Manager\Environment' -ExpectedState $machine -ApprovedPlan $machineClean -CommitState $commit
echo(        }
echo(    }
echo(    catch {
echo(        $errorsFound.Add^($_.Exception.Message^)
echo(    }
echo(    finally {
echo(        if ^($commit.Written^) {
echo(            try { Send-SettingChange }
echo(            catch { $errorsFound.Add^(^"PATH was committed but notification failed: $^($_.Exception.Message^) Sign out and back in to refresh the session.^"^) }
echo(        }
echo(    }
echo(    if ^($errorsFound.Count^) {
echo(        $message = ^($errorsFound -join ' '^) + ^" Backup: $backup^"
echo(        try { Write-RescueLog -Level 'ERROR' -Message $message }
echo(        catch { Write-Warning ^"$message ^(Log append failed: $^($_.Exception.Message^)^)^" }
echo(        return 1
echo(    }
echo(    Write-RescueLog -Level 'OK' -Message 'PATH repair finished. Open a new command prompt to use it.'
echo(    return 0
echo(}
echo(
echo(if ^($MyInvocation.InvocationName -ne '.'^) { exit ^(Invoke-PathRepair -Yes:$Yes^) }
) > "%WR_PS1%" || exit /b 1
exit /b 0
