@echo off
rem Purpose: remove empty and duplicate PATH entries.
setlocal EnableExtensions DisableDelayedExpansion
set "ERRORLEVEL="
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
cd /d "%SystemRoot%\System32" || exit /b 1
set "WR_SELF=%~f0"
if defined WINDOWSRESCUE_EXTRACT goto :extract
set "WR_OPT="
if not "%~2"=="" exit /b 2
if not "%2"=="" exit /b 2
if /i "%~1"=="/y" set "WR_OPT=-Yes"
if /i "%~1"=="-Yes" set "WR_OPT=-Yes"
if not "%~1"=="" if not defined WR_OPT exit /b 2
call :resolve_powershell
if errorlevel 1 exit /b 1
call :stage_payload
if errorlevel 1 exit /b 1
call :extract_payload
if errorlevel 1 goto :failed_write
"%PSEXE%" -NoLogo -NoProfile -ExecutionPolicy RemoteSigned -File "%WR_PS1%" %WR_OPT%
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
