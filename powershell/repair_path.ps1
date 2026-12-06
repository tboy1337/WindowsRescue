# Remove empty and duplicate PATH entries. Missing folders are reported and kept.
param(
    [switch]$Yes
)

$ErrorActionPreference = 'Stop'
$script:PathLimit = 32767

function Repair-PathValue {
    <#
    .SYNOPSIS
        Returns a cleaned PATH value. Missing targets are kept. Empty entries and case-insensitive duplicates are removed.
    #>
    [CmdletBinding()]
    param(
        [AllowNull()][AllowEmptyString()][string]$Value
    )
    $entries = New-Object System.Collections.Generic.List[string]
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    $missing = New-Object System.Collections.Generic.List[string]
    $emptyRemoved = 0
    $duplicatesRemoved = 0
    if (-not [string]::IsNullOrEmpty($Value)) {
        # A quoted directory may itself contain a semicolon. Reject malformed
        # quoting rather than splitting a directory into new search locations.
        $parts = [regex]::Matches($Value, '\G(?:\s*"[^"]*"\s*|[^";]*)(?:;|$)')
        $offset = 0
        foreach ($part in $parts) {
            if ($part.Length -eq 0 -and -not $Value.EndsWith(';')) { continue }
            $offset += $part.Length
            $raw = $part.Value -replace ';$', ''
            $entry = $raw.Trim()
            if ($entry.Length -ge 2 -and $entry.StartsWith('"') -and $entry.EndsWith('"')) {
                $entry = $entry.Substring(1, $entry.Length - 2)
            }
            if ([string]::IsNullOrWhiteSpace($entry)) {
                $emptyRemoved++
                continue
            }
            if ($entry -match '^[A-Za-z]:\\.*[^\\]\\+$') {
                $entry = $entry.TrimEnd('\')
            }
            if (-not $seen.Add($entry)) {
                $duplicatesRemoved++
                continue
            }
            $expanded = [Environment]::ExpandEnvironmentVariables($entry)
            if (-not (Test-Path -LiteralPath $expanded -PathType Container -ErrorAction SilentlyContinue)) {
                $missing.Add($entry)
            }
            if ($entry.Contains(';') -or $entry -cne $entry.Trim()) { $entry = '"' + $entry + '"' }
            $entries.Add($entry)
        }
        if ($offset -ne $Value.Length) { throw 'Malformed quotes in PATH; value was not written.' }
    }
    $cleaned = ($entries -join ';')
    return [pscustomobject]@{
        Value              = $cleaned
        Entries            = @($entries)
        EmptyRemoved       = $emptyRemoved
        DuplicatesRemoved  = $duplicatesRemoved
        MissingKept        = @($missing)
        Changed            = ($cleaned -ne $Value)
    }
}

function Write-RescueLog {
    param([string]$Level, [string]$Message)
    $line = '{0} [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Level, $Message
    Write-Host $line
    if ($script:RescueLog) {
        Add-Content -LiteralPath $script:RescueLog -Value $line -Encoding UTF8
    }
}

function Open-PathKey {
    param([Microsoft.Win32.RegistryKey]$Root, [string]$SubKey, [switch]$Writable)
    if ($Writable) { return $Root.CreateSubKey($SubKey) }
    return $Root.OpenSubKey($SubKey, $false)
}

function Read-OpenPathState {
    param($Key)
    if (-not $Key -or @($Key.GetValueNames()) -notcontains 'Path') {
        return [pscustomobject]@{ Present = $false; Kind = [Microsoft.Win32.RegistryValueKind]::ExpandString; Value = '' }
    }
    $kind = $Key.GetValueKind('Path')
    if ($kind -notin 'String', 'ExpandString') { throw "Unsupported PATH registry type: $kind." }
    $value = [string]$Key.GetValue('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
    return [pscustomobject]@{ Present = $true; Kind = $kind; Value = $value }
}

function Assert-PathSnapshot {
    param($Current, $Expected)
    if ($Current.Value -cne $Expected.Value -or $Current.Kind -ne $Expected.Kind -or $Current.Present -ne $Expected.Present) {
        throw 'PATH changed since backup; re-run to review the current value.'
    }
}

function Get-PathState {
    param(
        [Parameter(Mandatory)][Microsoft.Win32.RegistryKey]$Root,
        [Parameter(Mandatory)][string]$SubKey
    )
    $key = Open-PathKey -Root $Root -SubKey $SubKey
    try {
        return Read-OpenPathState $key
    }
    finally {
        if ($key) { $key.Close() }
    }
}

function Set-PathState {
    param(
        [Parameter(Mandatory)][Microsoft.Win32.RegistryKey]$Root,
        [Parameter(Mandatory)][string]$SubKey,
        [Parameter(Mandatory)][Microsoft.Win32.RegistryValueKind]$Kind,
        [Parameter(Mandatory)][string]$Value,
        [psobject]$ExpectedState,
        [hashtable]$CommitState = @{}
    )
    if ($Value.Length -gt $script:PathLimit) {
        throw "The PATH value is $($Value.Length) characters, above the $script:PathLimit character environment limit."
    }
    $key = Open-PathKey -Root $Root -SubKey $SubKey -Writable
    try {
        if ($ExpectedState) { Assert-PathSnapshot (Read-OpenPathState $key) $ExpectedState }
        $key.SetValue('Path', $Value, $Kind)
        $CommitState.Written = $true
        $readBack = [string]$key.GetValue('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
        if ($readBack -cne $Value) {
            throw 'The PATH value read back from the registry does not match what was written.'
        }
    }
    finally {
        $key.Close()
    }
}

function Send-SettingChange {
    $signature = @'
[DllImport("user32.dll", SetLastError = true, CharSet = CharSet.Auto)]
public static extern IntPtr SendMessageTimeout(IntPtr hWnd, uint Msg, UIntPtr wParam, string lParam, uint fuFlags, uint uTimeout, out UIntPtr lpdwResult);
'@
    $type = 'WindowsRescue.Win32SettingChange' -as [type]
    if (-not $type) {
        $type = Add-Type -MemberDefinition $signature -Name 'Win32SettingChange' -Namespace 'WindowsRescue' -PassThru
    }
    $result = [UIntPtr]::Zero
    if ($type::SendMessageTimeout([IntPtr]0xffff, 0x1a, [UIntPtr]::Zero, 'Environment', 2, 5000, [ref]$result) -eq [IntPtr]::Zero) {
        throw 'PATH was written, but Windows did not confirm delivery of the environment change notification.'
    }
}

function Repair-OnePath {
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][Microsoft.Win32.RegistryKey]$Root,
        [Parameter(Mandatory)][string]$SubKey,
        [psobject]$ExpectedState,
        [psobject]$ApprovedPlan,
        [hashtable]$CommitState = @{}
    )
    $state = $ExpectedState
    $cleaned = $ApprovedPlan
    if (-not $cleaned) {
        $state = Get-PathState -Root $Root -SubKey $SubKey
        if ($ExpectedState) { Assert-PathSnapshot $state $ExpectedState }
        $cleaned = Repair-PathValue -Value $state.Value
    }
    Write-RescueLog -Level 'INFO' -Message ("{0} PATH: empty removed {1}, duplicates removed {2}, missing kept {3}." -f $Name, $cleaned.EmptyRemoved, $cleaned.DuplicatesRemoved, $cleaned.MissingKept.Count)
    foreach ($missing in $cleaned.MissingKept) {
        Write-RescueLog -Level 'INFO' -Message ("{0} PATH kept a target that is not present now: {1}" -f $Name, $missing)
    }
    if (-not $cleaned.Changed) {
        Write-RescueLog -Level 'OK' -Message "$Name PATH does not need changes."
        return $false
    }
    if ([string]::IsNullOrEmpty($cleaned.Value) -and -not [string]::IsNullOrEmpty($state.Value)) {
        throw "$Name PATH would be empty after cleaning, so it was not written."
    }
    $kind = if ($state.Present) { $state.Kind } elseif ($cleaned.Value.Contains('%')) { [Microsoft.Win32.RegistryValueKind]::ExpandString } else { [Microsoft.Win32.RegistryValueKind]::String }
    Set-PathState -Root $Root -SubKey $SubKey -Kind $kind -Value $cleaned.Value -ExpectedState $state -CommitState $CommitState
    Write-RescueLog -Level 'OK' -Message "$Name PATH updated as $kind."
    return $true
}

function Test-PathAdministrator {
    return ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Backup-PathState {
    param([string]$Path, [string[]]$Lines)
    [IO.File]::WriteAllLines($Path, $Lines)
}

function Invoke-PathRepair {
    param([switch]$Yes)
    $logDir = Join-Path $env:LOCALAPPDATA 'WindowsRescue'
    if (-not (Test-Path -LiteralPath $logDir)) {
        New-Item -ItemType Directory -Path $logDir -Force | Out-Null
    }
    $script:RescueLog = Join-Path $logDir ('path_{0}.log' -f (Get-Date -Format 'yyyyMMdd_HHmmss'))
    $backupDir = Join-Path $env:USERPROFILE 'PATH_Backup'
    if (-not (Test-Path -LiteralPath $backupDir)) {
        New-Item -ItemType Directory -Path $backupDir -Force | Out-Null
    }
    $backup = Join-Path $backupDir ('PATH_backup_{0}_{1}.txt' -f (Get-Date -Format 'yyyyMMdd_HHmmss'), [guid]::NewGuid().ToString('N'))
    $user = Get-PathState -Root ([Microsoft.Win32.Registry]::CurrentUser) -SubKey 'Environment'
    $machine = $null
    $isAdmin = Test-PathAdministrator
    $lines = @('USER', $user.Kind.ToString(), $user.Value)
    if ($isAdmin) {
        $machine = Get-PathState -Root ([Microsoft.Win32.Registry]::LocalMachine) -SubKey 'SYSTEM\CurrentControlSet\Control\Session Manager\Environment'
        $lines += @('MACHINE', $machine.Kind.ToString(), $machine.Value)
    }
    Backup-PathState -Path $backup -Lines $lines
    Write-RescueLog -Level 'INFO' -Message "Backup: $backup"
    $userClean = Repair-PathValue -Value $user.Value
    $machineClean = $null
    if ($machine) { $machineClean = Repair-PathValue -Value $machine.Value }
    $willChange = $userClean.Changed -or ($machineClean -and $machineClean.Changed)
    if (-not $willChange) {
        Write-RescueLog -Level 'OK' -Message 'No PATH changes are required.'
        return 0
    }
    if (-not $Yes) {
        try {
            if ([Console]::IsInputRedirected) {
                Write-RescueLog -Level 'ERROR' -Message 'Changes are required. Re-run with /y to apply them without a prompt.'
                return 2
            }
        }
        catch {
            return 2
        }
        $answer = Read-Host 'Apply the PATH changes? [Y/N]'
        if ($answer -notmatch '^(?i:y(es)?)$') {
            Write-RescueLog -Level 'INFO' -Message 'No changes were written.'
            return 0
        }
    }
    $commit = @{ Written = $false }
    $errorsFound = [Collections.Generic.List[string]]::new()
    try {
        foreach ($plan in @($userClean, $machineClean)) {
            if ($plan -and $plan.Changed -and ([string]::IsNullOrEmpty($plan.Value) -or $plan.Value.Length -gt $script:PathLimit)) {
                throw 'A planned PATH is empty or over the length limit. No PATH values were written.'
            }
        }
        if ($userClean.Changed) {
            $null = Repair-OnePath -Name 'User' -Root ([Microsoft.Win32.Registry]::CurrentUser) -SubKey 'Environment' -ExpectedState $user -ApprovedPlan $userClean -CommitState $commit
        }
        if ($machineClean -and $machineClean.Changed) {
            $null = Repair-OnePath -Name 'System' -Root ([Microsoft.Win32.Registry]::LocalMachine) -SubKey 'SYSTEM\CurrentControlSet\Control\Session Manager\Environment' -ExpectedState $machine -ApprovedPlan $machineClean -CommitState $commit
        }
    }
    catch {
        $errorsFound.Add($_.Exception.Message)
    }
    finally {
        if ($commit.Written) {
            try { Send-SettingChange }
            catch { $errorsFound.Add("PATH was committed but notification failed: $($_.Exception.Message) Sign out and back in to refresh the session.") }
        }
    }
    if ($errorsFound.Count) {
        $message = ($errorsFound -join ' ') + " Backup: $backup"
        try { Write-RescueLog -Level 'ERROR' -Message $message }
        catch { Write-Warning "$message (Log append failed: $($_.Exception.Message))" }
        return 1
    }
    Write-RescueLog -Level 'OK' -Message 'PATH repair finished. Open a new command prompt to use it.'
    return 0
}

if ($MyInvocation.InvocationName -ne '.') { exit (Invoke-PathRepair -Yes:$Yes) }
