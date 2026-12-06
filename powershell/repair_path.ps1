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
        foreach ($raw in $Value.Split(';')) {
            $entry = $raw.Trim()
            if ($entry.Length -ge 2 -and $entry.StartsWith('"') -and $entry.EndsWith('"')) {
                $entry = $entry.Substring(1, $entry.Length - 2).Trim()
            }
            if ([string]::IsNullOrWhiteSpace($entry)) {
                $emptyRemoved++
                continue
            }
            if ($entry.Length -gt 3 -and $entry.EndsWith('\')) {
                $entry = $entry.TrimEnd('\')
            }
            if (-not $seen.Add($entry)) {
                $duplicatesRemoved++
                continue
            }
            $hasVariable = $entry.Contains('%')
            $expanded = [Environment]::ExpandEnvironmentVariables($entry)
            if (-not $hasVariable -and -not (Test-Path -LiteralPath $expanded)) {
                $missing.Add($entry)
            }
            elseif ($hasVariable -and -not (Test-Path -LiteralPath $expanded)) {
                $missing.Add($entry)
            }
            $entries.Add($entry)
        }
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

function Get-PathState {
    param(
        [Parameter(Mandatory)][Microsoft.Win32.RegistryKey]$Root,
        [Parameter(Mandatory)][string]$SubKey
    )
    $key = $Root.OpenSubKey($SubKey, $false)
    if (-not $key) {
        return [pscustomobject]@{ Present = $false; Kind = [Microsoft.Win32.RegistryValueKind]::ExpandString; Value = '' }
    }
    try {
        if (@($key.GetValueNames()) -notcontains 'Path') {
            return [pscustomobject]@{ Present = $false; Kind = [Microsoft.Win32.RegistryValueKind]::ExpandString; Value = '' }
        }
        $kind = $key.GetValueKind('Path')
        $value = [string]$key.GetValue('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
        return [pscustomobject]@{ Present = $true; Kind = $kind; Value = $value }
    }
    finally {
        $key.Close()
    }
}

function Set-PathState {
    param(
        [Parameter(Mandatory)][Microsoft.Win32.RegistryKey]$Root,
        [Parameter(Mandatory)][string]$SubKey,
        [Parameter(Mandatory)][Microsoft.Win32.RegistryValueKind]$Kind,
        [Parameter(Mandatory)][string]$Value
    )
    if ($Value.Length -gt $script:PathLimit) {
        throw "The PATH value is $($Value.Length) characters, above the $script:PathLimit character environment limit."
    }
    $key = $Root.CreateSubKey($SubKey)
    try {
        $key.SetValue('Path', $Value, $Kind)
        $readBack = [string]$key.GetValue('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
        if ($readBack -ne $Value) {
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
    $type = Add-Type -MemberDefinition $signature -Name 'Win32SettingChange' -Namespace 'WindowsRescue' -PassThru
    $result = [UIntPtr]::Zero
    [void]$type::SendMessageTimeout([IntPtr]0xffff, 0x1a, [UIntPtr]::Zero, 'Environment', 2, 5000, [ref]$result)
}

function Repair-OnePath {
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][Microsoft.Win32.RegistryKey]$Root,
        [Parameter(Mandatory)][string]$SubKey
    )
    $state = Get-PathState -Root $Root -SubKey $SubKey
    $cleaned = Repair-PathValue -Value $state.Value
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
    Set-PathState -Root $Root -SubKey $SubKey -Kind $kind -Value $cleaned.Value
    Write-RescueLog -Level 'OK' -Message "$Name PATH updated as $kind."
    return $true
}

if ($MyInvocation.InvocationName -ne '.') {
    $logDir = Join-Path $env:LOCALAPPDATA 'WindowsRescue'
    if (-not (Test-Path -LiteralPath $logDir)) {
        New-Item -ItemType Directory -Path $logDir -Force | Out-Null
    }
    $script:RescueLog = Join-Path $logDir ('path_{0}.log' -f (Get-Date -Format 'yyyyMMdd_HHmmss'))
    $backupDir = Join-Path $env:USERPROFILE 'PATH_Backup'
    if (-not (Test-Path -LiteralPath $backupDir)) {
        New-Item -ItemType Directory -Path $backupDir -Force | Out-Null
    }
    $backup = Join-Path $backupDir ('PATH_backup_{0}.txt' -f (Get-Date -Format 'yyyyMMdd_HHmmss'))
    $user = Get-PathState -Root ([Microsoft.Win32.Registry]::CurrentUser) -SubKey 'Environment'
    $machine = $null
    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    $lines = @('USER', $user.Kind.ToString(), $user.Value)
    if ($isAdmin) {
        $machine = Get-PathState -Root ([Microsoft.Win32.Registry]::LocalMachine) -SubKey 'SYSTEM\CurrentControlSet\Control\Session Manager\Environment'
        $lines += @('MACHINE', $machine.Kind.ToString(), $machine.Value)
    }
    [IO.File]::WriteAllLines($backup, $lines)
    Write-RescueLog -Level 'INFO' -Message "Backup: $backup"
    $userClean = Repair-PathValue -Value $user.Value
    $machineClean = $null
    if ($machine) { $machineClean = Repair-PathValue -Value $machine.Value }
    $willChange = $userClean.Changed -or ($machineClean -and $machineClean.Changed)
    if (-not $willChange) {
        Write-RescueLog -Level 'OK' -Message 'No PATH changes are required.'
        exit 0
    }
    if (-not $Yes) {
        try {
            if ([Console]::IsInputRedirected) {
                Write-RescueLog -Level 'ERROR' -Message 'Changes are required. Re-run with /y to apply them without a prompt.'
                exit 2
            }
        }
        catch {
            exit 2
        }
        $answer = Read-Host 'Apply the PATH changes? [Y/N]'
        if ($answer -notmatch '^(?i:y(es)?)$') {
            Write-RescueLog -Level 'INFO' -Message 'No changes were written.'
            exit 0
        }
    }
    $wrote = $false
    try {
        if ($userClean.Changed) {
            $wrote = (Repair-OnePath -Name 'User' -Root ([Microsoft.Win32.Registry]::CurrentUser) -SubKey 'Environment') -or $wrote
        }
        if ($machineClean -and $machineClean.Changed) {
            $wrote = (Repair-OnePath -Name 'System' -Root ([Microsoft.Win32.Registry]::LocalMachine) -SubKey 'SYSTEM\CurrentControlSet\Control\Session Manager\Environment') -or $wrote
        }
        if ($wrote) {
            Send-SettingChange
            Write-RescueLog -Level 'OK' -Message 'PATH repair finished. Open a new command prompt to use it.'
        }
    }
    catch {
        Write-RescueLog -Level 'ERROR' -Message $_.Exception.Message
        Write-RescueLog -Level 'ERROR' -Message "The backup is $backup"
        exit 1
    }
    exit 0
}
